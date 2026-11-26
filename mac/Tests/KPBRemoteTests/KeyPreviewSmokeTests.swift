import Foundation
import Network
import SwiftUI
import WebKit
import XCTest
@testable import KPBRemote

final class KeyPreviewSmokeTests: XCTestCase {
    @MainActor
    func testShouldersAcrossSourceChangePageExitAndDisconnect() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let classes = environment["KPB_KEY_PREVIEW_FIXTURE"], let java = environment["JAVA_HOME"] else {
            throw XCTSkip("Run scripts/smoke-key-preview.sh for the loopback and WebKit smoke test")
        }

        let suite = "app.kpb.smoke.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let server = RemoteServer(localEndpoint: .hostPort(host: "127.0.0.1", port: .any))
        let model = RemoteModel(defaults: defaults, server: server)
        defer { server.stop() }
        try await eventually("loopback listener") { model.listening }
        let port = try XCTUnwrap(server.listeningPort)
        let fixture = Process()
        let commands = Pipe()
        fixture.executableURL = URL(fileURLWithPath: java).appendingPathComponent("bin/java")
        fixture.arguments = ["-cp", classes, "app.kpb.remote.KeyPreviewFixture", String(port), model.pairingCode]
        fixture.standardInput = commands
        try fixture.run()
        defer { if fixture.isRunning { fixture.terminate() } }
        func send(_ command: String) throws {
            try commands.fileHandleForWriting.write(contentsOf: Data("\(command)\n".utf8))
        }

        try await eventually("authenticated fixture") { model.connected }
        try send("subscription 0")
        try send("offer")
        let directory = try makeViewerFixture()
        defer { try? FileManager.default.removeItem(at: directory) }
        let loaded = expectation(description: "actual GLB loaded in WebKit")
        func viewState() -> KeyModelView {
            KeyModelView(selection: .constant(.l2), finish: .atomsWhite, angle: .rear, cameraRequest: cameraRequest,
                         held: model.keyPreview.held.sorted { $0.rawValue < $1.rawValue }, pulses: model.keyPreview.pulses,
                         keysReset: model.keyPreview.resetID, onLoad: { error in
                             XCTAssertNil(error)
                             loaded.fulfill()
                         })
        }
        let cameraRequest = UUID()
        let coordinator = KeyModelView.Coordinator(parent: viewState(), directory: directory)
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.add(coordinator, name: "keyModel")
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 420, height: 480), configuration: configuration)
        web.navigationDelegate = coordinator
        defer { configuration.userContentController.removeScriptMessageHandler(forName: "keyModel") }
        web.loadFileURL(directory.appendingPathComponent("index.html"), allowingReadAccessTo: directory)
        await fulfillment(of: [loaded], timeout: 12)

        func checkTravel(_ expected: [Double]) async throws {
            coordinator.parent = viewState()
            coordinator.sync(web)
            try await eventually("L2/R2 travel \(expected)") {
                let travel = try await web.evaluateJavaScript("window.kpbViewer.smokeTravel([11, 12])") as? [Double]
                return travel?.count == expected.count && zip(travel ?? [], expected).allSatisfy { abs($0 - $1) < 0.01 }
            }
        }

        model.setKeyPreviewVisible(true)
        try send("subscription 1")
        try send("L2+")
        try send("R2+")
        try await eventually("both shoulder snapshots") { model.keyPreview.held == [.l2, .r2] }
        try await checkTravel([0.86, 0.86])

        // Use the real source-invalidation callback with simulated capture.
        model.screen.onControlInvalidated?()
        try await checkTravel([0.86, 0.86])
        try send("L2-")
        try send("R2-")
        try await eventually("released after source change") { model.keyPreview.held.isEmpty }
        try await checkTravel([0, 0])

        try send("L2+")
        try await eventually("held before leaving 3D") { model.keyPreview.held == [.l2] }
        try await checkTravel([0.86, 0])
        model.setKeyPreviewVisible(false)
        try send("subscription 0")
        try send("hidden")
        try await checkTravel([0, 0])

        model.setKeyPreviewVisible(true)
        try send("subscription 2")
        try send("stale")
        try send("R2+")
        try await eventually("new subscription received") { model.keyPreview.held == [.r2] }
        XCTAssertNil(model.keyPreview.pulses[.l2])
        try await checkTravel([0, 0.86])

        try commands.fileHandleForWriting.close()
        try await eventually("fixture disconnected") { !fixture.isRunning && !model.connected }
        XCTAssertEqual(fixture.terminationStatus, 0)
        XCTAssertTrue(model.keyPreview.held.isEmpty)
        XCTAssertTrue(model.keyPreview.pulses.isEmpty)
        try await checkTravel([0, 0])
    }

    @MainActor
    private func eventually(_ description: String, _ check: () async throws -> Bool) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(6))
        repeat {
            if try await check() { return }
            try await Task.sleep(for: .milliseconds(35))
        } while clock.now < deadline
        XCTFail("Timed out waiting for \(description)")
        throw CancellationError()
    }

    private func makeViewerFixture() throws -> URL {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let resources = root.appendingPathComponent("mac/Resources/KeyModel")
        try FileManager.default.copyItem(at: resources, to: directory)
        do {
            try FileManager.default.copyItem(at: root.appendingPathComponent("assets/kpb/KPB_Pocket_Block.glb"),
                                             to: directory.appendingPathComponent("model.glb"))
            let viewer = directory.appendingPathComponent("viewer.js")
            let source = try String(contentsOf: viewer, encoding: .utf8)
            let marker = "window.kpbViewer = { load,"
            XCTAssertTrue(source.contains(marker))
            // A detached WKWebView can throttle animation frames. Drive the production
            // frame function and read mesh positions in this temporary test copy.
            let instrumentation = """
            window.kpbViewer = { smokeTravel(ids) {
                frame(performance.now());
                return ids.map(id => keys.get(id).node.position.distanceTo(keys.get(id).rest) * 1000);
            }, load,
            """
            try source.replacingOccurrences(of: marker, with: instrumentation)
                .write(to: viewer, atomically: true, encoding: .utf8)
            return directory
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }
}
