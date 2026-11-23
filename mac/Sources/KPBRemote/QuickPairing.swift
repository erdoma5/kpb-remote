import Combine
import CryptoKit
import Foundation
import Network

// Commit to the controller's full ephemeral share before revealing the Mac's share.
// The owner compares the second sequence on both screens before either side trusts the pairing.
final class QuickPairing: ObservableObject {
    static let serviceType = "_kpbremote._tcp"
    static let port: UInt16 = 38388
    @Published private(set) var sequence: [String] = []
    @Published private(set) var verification: [String] = []
    @Published private(set) var status = ""
    @Published private(set) var finished = false

    private var listener: NWListener?
    private var peer: NWConnection?
    private var key: SymmetricKey?
    private var confirmation: [String] = []
    private let magic = Data("KPP1".utf8)
    private let commitmentLabel = Data("KPB pair commitment v1".utf8)
    private let shareSize = 97 // Uncompressed P-256 public key and 32 random bytes.

    func start() {
        stop()
        finished = false
        status = "正在等待掌机发起配对…"
        do {
            let parameters = NWParameters.tcp
            parameters.allowLocalEndpointReuse = true
            let listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: Self.port)!)
            self.listener = listener
            listener.newConnectionHandler = { [weak self, weak listener] connection in
                guard let self, self.listener === listener, self.peer == nil else { connection.cancel(); return }
                self.accept(connection)
            }
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                guard let self, self.listener === listener else { return }
                if case .failed = state { self.fail("配对服务无法启动，请重试") }
            }
            listener.start(queue: .main)
            DispatchQueue.main.asyncAfter(deadline: .now() + 120) { [weak self, weak listener] in
                guard let self, self.listener === listener, listener != nil else { return }
                self.fail("配对已过期，请重试")
            }
        } catch {
            fail("配对服务无法启动，请重试")
        }
    }

    func stop() {
        let connection = peer
        peer = nil
        connection?.cancel()
        let oldListener = listener
        listener = nil
        oldListener?.cancel()
        key = nil
        sequence = []
        confirmation = []
        verification = []
    }

    func approve(credential: Data) {
        guard let peer, let key, !verification.isEmpty else { return }
        verification = []
        status = "正在保存配对…"
        do {
            let sealed = try Self.seal(credential, key: key, counter: 1)
            peer.send(content: sealed, completion: .contentProcessed { [weak self, weak peer] error in
                guard let self, let peer, self.peer === peer else { return }
                if error != nil { self.fail("掌机已断开，请重试"); return }
                self.read(17, from: peer) { [weak self] response in
                    guard let self, Self.open(response, key: key, counter: 2) == Data([1]) else {
                        self?.fail("掌机未确认收到凭据，请重试")
                        return
                    }
                    self.stop()
                    self.finished = true
                    self.status = "配对完成"
                }
            })
        } catch {
            fail("无法加密配对凭据，请重试")
        }
    }

    private func accept(_ connection: NWConnection) {
        peer = connection
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self, let connection, self.peer === connection else { return }
            switch state {
            case .ready: self.beginExchange(connection)
            case .failed, .cancelled: self.fail("掌机已断开，请重试")
            default: break
            }
        }
        connection.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self, weak connection] in
            guard let self, self.peer === connection, self.key == nil else { return }
            self.fail("掌机连接超时，请重试")
        }
    }

    private func beginExchange(_ connection: NWConnection) {
        read(magic.count + 32, from: connection) { [weak self, weak connection] message in
            guard let self, let connection else { return }
            guard message.starts(with: self.magic) else { self.fail("配对版本不匹配"); return }
            let commitment = Data(message.dropFirst(self.magic.count))
            let privateKey = P256.KeyAgreement.PrivateKey()
            let random = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
            let share = privateKey.publicKey.x963Representation + random
            connection.send(content: share, completion: .contentProcessed { [weak self, weak connection] error in
                guard let self, let connection, self.peer === connection, error != nil else { return }
                self.fail("掌机已断开，请重试")
            })
            self.read(self.shareSize, from: connection) { [weak self, weak connection] received in
                guard let self, let connection else { return }
                self.completeExchange(connection, commitment: commitment, clientShare: received,
                                      macShare: share, privateKey: privateKey)
            }
        }
    }

    private func completeExchange(_ connection: NWConnection, commitment: Data, clientShare: Data,
                                  macShare: Data, privateKey: P256.KeyAgreement.PrivateKey) {
        guard Data(SHA256.hash(data: commitmentLabel + clientShare)) == commitment else {
            fail("掌机校验失败，请重试")
            return
        }
        do {
            let publicKey = try P256.KeyAgreement.PublicKey(x963Representation: clientShare.prefix(65))
            let shared = try privateKey.sharedSecretFromKeyAgreement(with: publicKey)
            let salt = SHA256.hash(data: commitment + clientShare + macShare)
            let material = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(salt),
                                                          sharedInfo: Data("KPB pair v1".utf8), outputByteCount: 35)
            let bytes = material.withUnsafeBytes { Array($0) }
            let key = SymmetricKey(data: bytes.prefix(32))
            self.key = key
            let alphabet = ["A", "B", "X", "Y"]
            let buttons = bytes.suffix(3).flatMap { value in [6, 4, 2, 0].map { alphabet[(Int(value) >> $0) & 3] } }
            confirmation = Array(buttons.suffix(6))
            sequence = Array(buttons.prefix(6))
            status = "请按顺序在掌机上输入"
            read(17, from: connection) { [weak self] sealed in
                guard let self else { return }
                guard Self.open(sealed, key: key, counter: 0) == Data([1]) else {
                    self.fail("掌机校验失败，请重试")
                    return
                }
                self.sequence = []
                self.verification = self.confirmation
                self.status = "对照掌机上的校验序列，两边一致后确认。"
            }
        } catch {
            fail("掌机校验失败，请重试")
        }
    }

    private func read(_ size: Int, from connection: NWConnection, handle: @escaping (Data) -> Void) {
        connection.receive(minimumIncompleteLength: size, maximumLength: size) { [weak self, weak connection] bytes, _, _, error in
            guard let self, let connection, self.peer === connection else { return }
            guard error == nil, let bytes, bytes.count == size else {
                self.fail("掌机已断开，请重试")
                return
            }
            handle(bytes)
        }
    }

    private func fail(_ message: String) {
        stop()
        status = message
    }

    private static func nonce(_ last: UInt8) throws -> AES.GCM.Nonce {
        try AES.GCM.Nonce(data: Data(repeating: 0, count: 11) + Data([last]))
    }

    private static func seal(_ content: Data, key: SymmetricKey, counter: UInt8) throws -> Data {
        let box = try AES.GCM.seal(content, using: key, nonce: nonce(counter))
        return box.ciphertext + box.tag
    }

    private static func open(_ sealed: Data, key: SymmetricKey, counter: UInt8) -> Data? {
        guard let box = try? AES.GCM.SealedBox(nonce: nonce(counter), ciphertext: sealed.dropLast(16),
                                               tag: sealed.suffix(16)) else { return nil }
        return try? AES.GCM.open(box, using: key)
    }
}
