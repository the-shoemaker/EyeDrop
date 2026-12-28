import AppKit
import Carbon.HIToolbox

struct Shortcut: Codable, Equatable {
    var keyCode: UInt16
    var modifierRaw: UInt

    init(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) {
        self.keyCode = keyCode
        self.modifierRaw = modifiers.intersection([.command, .option, .control, .shift]).rawValue
    }

    var modifiers: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifierRaw) }

    var carbonModifiers: UInt32 {
        var m: UInt32 = 0
        if modifiers.contains(.command) { m |= UInt32(cmdKey) }
        if modifiers.contains(.option) { m |= UInt32(optionKey) }
        if modifiers.contains(.control) { m |= UInt32(controlKey) }
        if modifiers.contains(.shift) { m |= UInt32(shiftKey) }
        return m
    }

    var modifierSymbols: String {
        var s = ""
        if modifiers.contains(.control) { s += "⌃" }
        if modifiers.contains(.option) { s += "⌥" }
        if modifiers.contains(.shift) { s += "⇧" }
        if modifiers.contains(.command) { s += "⌘" }
        return s
    }

    var keyName: String { KeyNames.name(for: keyCode) }
    var displayString: String { modifierSymbols + keyName }
}

enum KeyNames {
    static let special: [UInt16: String] = [
        36: "↩", 48: "⇥", 49: String(localized: "Space"), 51: "⌫", 53: "⎋", 117: "⌦", 115: "↖", 119: "↘",
        116: "⇞", 121: "⇟", 123: "←", 124: "→", 125: "↓", 126: "↑", 76: "⌤",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15",
        106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
    ]
    static let functionKeys: Set<UInt16> = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90]

    static func name(for keyCode: UInt16) -> String {
        if let s = special[keyCode] { return s }
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "#\(keyCode)" }
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return "#\(keyCode)" }
        return bytes.withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1) { layout in
            var dead: UInt32 = 0
            var chars = [UniChar](repeating: 0, count: 4)
            var len = 0
            let status = UCKeyTranslate(layout, keyCode, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &len, &chars)
            guard status == noErr, len > 0 else { return "#\(keyCode)" }
            return String(utf16CodeUnits: chars, count: len).uppercased()
        }
    }
}

enum HotKeyAction: UInt32, CaseIterable {
    case pick = 1, history = 2, contrastPair = 3, compare = 4
}

/// Global hotkeys via Carbon's RegisterEventHotKey: no Accessibility permission needed.
@MainActor
final class HotKeyManager {
    static let shared = HotKeyManager()
    private var refs: [HotKeyAction: EventHotKeyRef] = [:]
    private var shortcuts: [HotKeyAction: Shortcut] = [:]
    private var handlerRef: EventHandlerRef?
    private var suspended = false
    fileprivate var handler: ((HotKeyAction) -> Void)?

    func install(handler: @escaping (HotKeyAction) -> Void) {
        self.handler = handler
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), hotKeyHandler, 1, &spec, nil, &handlerRef)
    }

    func register(_ shortcut: Shortcut?, for action: HotKeyAction) {
        shortcuts[action] = shortcut
        apply()
    }

    /// Temporarily disable while the user is recording a new shortcut.
    func setSuspended(_ s: Bool) {
        suspended = s
        apply()
    }

    private func apply() {
        for ref in refs.values { UnregisterEventHotKey(ref) }
        refs.removeAll()
        Settings.shared.hotKeyError = nil
        guard !suspended else { return }
        for action in HotKeyAction.allCases {
            guard let s = shortcuts[action] else { continue }
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x4559_4450), id: action.rawValue) // 'EYDP'
            let status = RegisterEventHotKey(UInt32(s.keyCode), s.carbonModifiers, id, GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                refs[action] = ref
            } else {
                Settings.shared.hotKeyError = String(localized: "\(s.displayString) is already used by another app or shortcut. Choose a different one.")
            }
        }
    }
}

private func hotKeyHandler(_ next: EventHandlerCallRef?, _ event: EventRef?, _ user: UnsafeMutableRawPointer?) -> OSStatus {
    var id = EventHotKeyID()
    GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                      MemoryLayout<EventHotKeyID>.size, nil, &id)
    let action = HotKeyAction(rawValue: id.id) ?? .pick
    DispatchQueue.main.async { MainActor.assumeIsolated { HotKeyManager.shared.handler?(action) } }
    return noErr
}
