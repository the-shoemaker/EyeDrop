import AppKit
import ApplicationServices

/// Pastes the clipboard into the frontmost app by sending ⌘V. Needs Accessibility permission.
@MainActor
enum Paster {
    static var isAllowed: Bool { AXIsProcessTrusted() }

    /// Shows the system prompt (and lists EyeDrop under Accessibility).
    static func requestAccess() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func openAccessibilitySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    /// Returns false when permission is missing (nothing was pasted).
    @discardableResult
    static func pasteIntoFrontApp(after delay: TimeInterval = 0.12) -> Bool {
        guard isAllowed else { Screens.askForPasting(); return false }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            let src = CGEventSource(stateID: .combinedSessionState)
            let vKey: CGKeyCode = 9
            let down = CGEvent(keyboardEventSource: src, virtualKey: vKey, keyDown: true)
            let up = CGEvent(keyboardEventSource: src, virtualKey: vKey, keyDown: false)
            down?.flags = .maskCommand
            up?.flags = .maskCommand
            down?.post(tap: .cghidEventTap)
            up?.post(tap: .cghidEventTap)
        }
        return true
    }
}
