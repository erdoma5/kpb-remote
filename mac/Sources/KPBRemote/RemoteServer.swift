import CryptoKit
import Foundation
import Network

enum Wire {
    static let port: UInt16 = 38387
    static let magic = Data("KPB1".utf8)
    static let maxFrame = 64 * 1024

    static let hello: UInt8 = 1
    static let keyTap: UInt8 = 2
    static let voiceStart: UInt8 = 3
    static let audio: UInt8 = 4
    static let voiceStop: UInt8 = 5
    static let voiceCancel: UInt8 = 6
    static let screenOffer: UInt8 = 7
    static let screenStop: UInt8 = 8
    static let heldKeys: UInt8 = 9
    static let keyRelease: UInt8 = 10
    static let viewportSupported: UInt8 = 11
    static let touchClick: UInt8 = 12
    static let ping: UInt8 = 13
    static let viewportZoom: UInt8 = 14
    static let voiceReleased: UInt8 = 15
    static let voiceKeyDown: UInt8 = 16
    static let configuration: UInt8 = 17
    static let status: UInt8 = 18
    static let screenAnswer: UInt8 = 19
    static let screenStatus: UInt8 = 20
    static let deviceAction: UInt8 = 21
    static let screenViewport: UInt8 = 22
    static let pong: UInt8 = 23
    static let voiceKeyTap: UInt8 = 24
    static let videoDetail: UInt8 = 25
    static let actionFeedback: UInt8 = 26
    static let keyPreviewState: UInt8 = 27
    static let screenSession: UInt8 = 28

    struct ScreenSessionTag: Equatable {
        let id: UInt32
        let type: UInt8

        init(id: UInt32, type: UInt8) {
            self.id = id
            self.type = type
        }

        init?(_ packet: Data) {
            guard packet.count >= 6, packet.first == Wire.screenSession else { return nil }
            let id = packet.dropFirst().prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
            guard id != 0, let type = packet.dropFirst(5).first else { return nil }
            self.init(id: id, type: type)
        }

        var payload: Data {
            Data([UInt8(truncatingIfNeeded: id >> 24), UInt8(truncatingIfNeeded: id >> 16),
                  UInt8(truncatingIfNeeded: id >> 8), UInt8(truncatingIfNeeded: id), type])
        }
    }

    enum FeedbackPhase: UInt8 {
        case pulse, held, ended
    }

    enum DeviceAction: UInt8 {
        case keyGuide = 1, streamControls, startMenuConfiguration, equalKeySetup, voiceTapConfiguration, keyPreviewConfiguration
    }

    enum Status: UInt8 {
        case info, stopCapture, voiceFinished, inputPaused
    }

    enum ScreenStatus: UInt8 {
        // Older receivers treat every nonzero status as terminal.
        case info = 0, ended = 1, detailFailed = 2
    }

    static func secret() -> Data {
        SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
    }

    static func key(secret: Data, challenge: Data, direction: String) -> SymmetricKey {
        let input = magic + challenge + Data(direction.utf8)
        return SymmetricKey(data: HMAC<SHA256>.authenticationCode(for: input, using: SymmetricKey(data: secret)))
    }

    static func nonce(_ counter: UInt64) throws -> AES.GCM.Nonce {
        var sequence = counter.bigEndian
        return try AES.GCM.Nonce(data: Data(repeating: 0, count: 4) + withUnsafeBytes(of: &sequence) { Data($0) })
    }
}

// All listener, connection and message callbacks are delivered on the main queue.
final class RemoteServer {
    var onListening: ((NWListener.State) -> Void)?
    var onConnection: ((Bool) -> Void)?
    var onPacket: ((Data) -> Void)?

    private var listener: NWListener?
    private var attempts: [UUID: RemotePeer] = [:]
    private var active: RemotePeer?
    private var secret = Data()
    private let localEndpoint: NWEndpoint?

    var listeningPort: UInt16? { listener?.port?.rawValue }

    init(localEndpoint: NWEndpoint? = nil) {
        self.localEndpoint = localEndpoint
    }

    func start(secret: Data, bonjourID: String? = nil) throws {
        stop()
        self.secret = secret
        let parameters = NWParameters.tcp
        if let tcp = parameters.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options {
            tcp.noDelay = true
            tcp.enableKeepalive = true
            tcp.keepaliveIdle = 6
            tcp.keepaliveInterval = 3
            tcp.keepaliveCount = 3
        }
        parameters.requiredLocalEndpoint = localEndpoint
        let port = localEndpoint == nil ? NWEndpoint.Port(rawValue: Wire.port)! : .any
        let listener = try NWListener(using: parameters, on: port)
        if localEndpoint == nil, let bonjourID {
            listener.service = NWListener.Service(name: Host.current().localizedName ?? "Mac",
                                                  type: QuickPairing.serviceType,
                                                  txtRecord: NWTXTRecord(["id": bonjourID, "pair": String(QuickPairing.port)]))
        }
        self.listener = listener
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard let self, let listener, self.listener === listener else { return }
            self.onListening?(state)
        }
        listener.newConnectionHandler = { [weak self, weak listener] connection in
            guard let self, let listener, self.listener === listener else { connection.cancel(); return }
            self.accept(connection, secret: self.secret)
        }
        listener.start(queue: .main)
    }

    func send(_ type: UInt8, _ payload: Data = Data()) {
        active?.send(Data([type]) + payload)
    }

    func updateSecret(_ secret: Data) {
        self.secret = secret
        closePeers()
    }

    func stop() {
        listener?.cancel()
        listener = nil
        closePeers()
    }

    private func closePeers() {
        let peers = Array(attempts.values)
        attempts.removeAll()
        if active != nil {
            active = nil
            onConnection?(false)
        }
        peers.forEach { $0.close() }
    }

    private func accept(_ connection: NWConnection, secret: Data) {
        guard attempts.count < 4 else { connection.cancel(); return }
        let peer = RemotePeer(connection: connection, secret: secret)
        attempts[peer.id] = peer
        peer.onPacket = { [weak self, weak peer] packet in
            guard let self, let peer else { return }
            if !peer.authenticated {
                guard packet == Data([Wire.hello]), self.active?.recentlyActive != true else { peer.close(); return }
                peer.authenticated = true
                // Clear the old session only after the new connection proves the saved credential.
                self.active?.close()
                self.active = peer
                self.onConnection?(true)
            } else if self.active === peer {
                if packet == Data([Wire.ping]) { peer.send(Data([Wire.pong])) }
                else { self.onPacket?(packet) }
            }
        }
        peer.onClose = { [weak self, weak peer] in
            guard let self, let peer else { return }
            self.attempts.removeValue(forKey: peer.id)
            if self.active === peer {
                self.active = nil
                self.onConnection?(false)
            }
        }
        peer.start()
    }
}

private final class RemotePeer {
    let id = UUID()
    var onPacket: ((Data) -> Void)?
    var onClose: (() -> Void)?
    var authenticated = false

    private let connection: NWConnection
    private let challenge = Wire.secret()
    private let incoming: SymmetricKey
    private let outgoing: SymmetricKey
    private var received: UInt64 = 0
    private var sent: UInt64 = 0
    private var closed = false
    private var lastPacket = ProcessInfo.processInfo.systemUptime
    var recentlyActive: Bool { ProcessInfo.processInfo.systemUptime - lastPacket < 7 }

    init(connection: NWConnection, secret: Data) {
        self.connection = connection
        incoming = Wire.key(secret: secret, challenge: challenge, direction: "c2s")
        outgoing = Wire.key(secret: secret, challenge: challenge, direction: "s2c")
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.write(Wire.magic + self.challenge)
                self.receiveFrame()
            case .failed, .cancelled:
                self.close()
            default:
                break
            }
        }
        connection.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, !self.authenticated else { return }
            self.close()
        }
    }

    func send(_ packet: Data) {
        guard !closed, packet.count + 16 <= Wire.maxFrame else { return }
        do {
            let box = try AES.GCM.seal(packet, using: outgoing, nonce: Wire.nonce(sent))
            sent += 1
            var length = UInt32(box.ciphertext.count + box.tag.count).bigEndian
            let header = withUnsafeBytes(of: &length) { Data($0) }
            write(header + box.ciphertext + box.tag)
        } catch {
            close()
        }
    }

    func close() {
        guard !closed else { return }
        closed = true
        connection.cancel()
        onClose?()
    }

    private func write(_ bytes: Data) {
        connection.send(content: bytes, completion: .contentProcessed { [weak self] error in
            if error != nil { self?.close() }
        })
    }

    private func read(_ count: Int, completion: @escaping (Data) -> Void) {
        guard !closed else { return }
        connection.receive(minimumIncompleteLength: count, maximumLength: count) { [weak self] data, _, _, error in
            guard let self, !self.closed else { return }
            guard error == nil, let data, data.count == count else { self.close(); return }
            completion(data)
        }
    }

    private func receiveFrame() {
        read(4) { [weak self] header in
            guard let self else { return }
            let length = header.reduce(0) { ($0 << 8) | Int($1) }
            guard (17...Wire.maxFrame).contains(length) else { self.close(); return }
            self.read(length) { [weak self] body in
                guard let self else { return }
                do {
                    let box = try AES.GCM.SealedBox(
                        nonce: Wire.nonce(self.received), ciphertext: body.dropLast(16), tag: body.suffix(16)
                    )
                    let packet = try AES.GCM.open(box, using: self.incoming)
                    self.lastPacket = ProcessInfo.processInfo.systemUptime
                    self.received += 1
                    self.onPacket?(packet)
                    self.receiveFrame()
                } catch {
                    self.close()
                }
            }
        }
    }
}
