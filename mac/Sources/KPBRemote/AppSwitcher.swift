import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation

final class AppSwitcher {
    private(set) var isActive = false
    private var closeTask: DispatchWorkItem?
    private var heldKeys: Set<KPBKey> = []
    private var originalApp: pid_t?
    var onCommit: ((pid_t) -> Void)?

    @discardableResult
    func step(_ key: KPBKey, backwards: Bool, held: Bool) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        closeTask?.cancel()
        closeTask = nil
        if !isActive {
            originalApp = NSWorkspace.shared.frontmostApplication?.processIdentifier
            guard postKey(kVK_Command, down: true, flags: .maskCommand) else { return false }
            isActive = true
        }
        if held { heldKeys.insert(key) }
        if heldKeys.isEmpty { commitSoon() }
        return keyTap(kVK_Tab, flags: backwards ? [.maskCommand, .maskShift] : .maskCommand)
    }

    func updateHeld(_ keys: Set<KPBKey>) {
        guard !heldKeys.isEmpty else { return }
        heldKeys.formIntersection(keys)
        if heldKeys.isEmpty { commitSoon() }
    }

    func finish(cancel: Bool = false) {
        closeTask?.cancel()
        closeTask = nil
        heldKeys.removeAll()
        guard isActive else { return }
        if cancel { _ = keyTap(kVK_Escape, flags: .maskCommand) }
        _ = postKey(kVK_Command, down: false)
        isActive = false
        if let originalApp, !cancel { onCommit?(originalApp) }
        originalApp = nil
    }

    private func commitSoon() {
        closeTask?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.finish() }
        closeTask = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28, execute: work)
    }
}
