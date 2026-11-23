import SwiftUI
import WebKit

enum KeyModelAngle: String, CaseIterable, Identifiable {
    case front, rear, left, right

    var id: String { rawValue }
    var title: String {
        switch self {
        case .front: return "正面"
        case .rear: return "背面"
        case .left: return "左侧"
        case .right: return "右侧"
        }
    }
}

struct KeyModelView: NSViewRepresentable {
    @Binding var selection: KPBKey
    let angle: KeyModelAngle
    let cameraRequest: UUID
    let held: [KPBKey]
    let pulse: KeyPreviewPulse?
    let onLoad: (String?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeNSView(context: Context) -> WKWebView {
        let bridge = context.coordinator
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(bridge, name: "keyModel")
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = bridge
        if let directory = bridge.directory {
            view.loadFileURL(directory.appendingPathComponent("index.html"), allowingReadAccessTo: directory)
        } else {
            DispatchQueue.main.async {
                bridge.parent.onLoad("未找到 3D 模型资源，可切换到简图。")
            }
        }
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.sync(view)
    }

    static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) {
        coordinator.loadTask?.cancel()
        view.configuration.userContentController.removeScriptMessageHandler(forName: "keyModel")
        view.navigationDelegate = nil
        view.stopLoading()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: KeyModelView
        let directory = Bundle.main.resourceURL?.appendingPathComponent("KeyModel", isDirectory: true)
        var loadTask: Task<Void, Never>?
        private var ready = false
        private var lastSelection: KPBKey?
        private var lastCamera: UUID?
        private var lastHeld: [KPBKey]?
        private var lastPulse: UUID?

        init(parent: KeyModelView) { self.parent = parent }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard let directory else { return }
            let modelURL = directory.appendingPathComponent("model.glb")
            loadTask?.cancel()
            loadTask = Task { [weak self, weak webView] in
                do {
                    let encoded = try await Task.detached(priority: .userInitiated) {
                        try Data(contentsOf: modelURL, options: .mappedIfSafe).base64EncodedString()
                    }.value
                    try Task.checkCancellation()
                    guard let self, let webView else { return }
                    let result: Any? = try await webView.callAsyncJavaScript(
                        "return await window.kpbViewer.load(model)",
                        arguments: ["model": encoded], contentWorld: .page
                    )
                    try Task.checkCancellation()
                    guard (result as? NSNumber)?.intValue == KPBKey.allCases.count else {
                        self.parent.onLoad("3D 键位数据不完整，可切换到简图。")
                        return
                    }
                    self.ready = true
                    self.sync(webView)
                    self.parent.onLoad(nil)
                } catch is CancellationError {
                    return
                } catch {
                    self?.parent.onLoad("无法加载 3D 模型，可切换到简图。")
                }
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let entry = directory?.appendingPathComponent("index.html").standardizedFileURL
            decisionHandler(action.request.url?.standardizedFileURL == entry ? .allow : .cancel)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: Error) {
            parent.onLoad("无法打开 3D 视图，可切换到简图。")
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            ready = false
            parent.onLoad("3D 视图已中断，可切换到简图。")
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let body = message.body as? [String: Any] else { return }
            if body["type"] as? String == "error", let reason = body["message"] as? String {
                ready = false
                parent.onLoad(reason)
            }
            if ready, body["type"] as? String == "select", let raw = body["id"] as? UInt8,
               let key = KPBKey(rawValue: raw) {
                parent.selection = key
            }
        }

        func sync(_ webView: WKWebView) {
            guard ready else { return }
            var script: [String] = []
            if lastSelection != parent.selection {
                lastSelection = parent.selection
                script.append("window.kpbViewer.select(\(parent.selection.rawValue))")
            }
            if lastCamera != parent.cameraRequest {
                lastCamera = parent.cameraRequest
                script.append("window.kpbViewer.setView('\(parent.angle.rawValue)')")
            }
            if lastHeld != parent.held {
                lastHeld = parent.held
                let ids = parent.held.map { String($0.rawValue) }.joined(separator: ",")
                script.append("window.kpbViewer.setHeld([\(ids)])")
            }
            if let pulse = parent.pulse, lastPulse != pulse.id {
                lastPulse = pulse.id
                script.append("window.kpbViewer.pulse(\(pulse.key.rawValue))")
            }
            if !script.isEmpty { webView.evaluateJavaScript(script.joined(separator: ";")) }
        }
    }
}
