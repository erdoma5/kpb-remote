import ApplicationServices
import Foundation

final class ComposerShortcuts {
    private final class FocusPress {
        let target: DesktopInput.Target
        let editor: AXUIElement
        let time = ProcessInfo.processInfo.systemUptime
        var observed: AgentControl.CodexComposer?

        init(target: DesktopInput.Target, editor: AXUIElement) {
            self.target = target
            self.editor = editor
        }
    }

    private var focusPress: FocusPress?

    func focusOrAcceptPrediction(allowPrediction: Bool) -> String? {
        let previous = focusPress
        focusPress = nil
        if allowPrediction, let previous, ProcessInfo.processInfo.systemUptime - previous.time <= 1.4,
           let current = previous.observed ?? AgentControl.focusedCodexComposer(),
           current.matches(previous.target, editor: previous.editor), current.draft() != nil {
            return current.pressTab() ? "已按 Tab 填入推荐问句" : "无法发送 Tab"
        }
        return DesktopInput.focusInput(preferCodexComposer: allowPrediction, onFocus: allowPrediction ? { [self] target, editor in
            guard AgentControl.codexComposer(in: target, editor: editor) != nil else { return }
            let press = FocusPress(target: target, editor: editor)
            self.focusPress = press
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self, weak press] in
                guard let self, let press, self.focusPress === press,
                      let composer = AgentControl.focusedCodexComposer(),
                      composer.matches(press.target, editor: press.editor), composer.draft() != nil else { return }
                press.observed = composer
            }
        } : nil)
    }

    func cancel() { focusPress = nil }
}
