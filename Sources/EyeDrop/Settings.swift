import AppKit
import Combine

enum ZoomModifier: String, CaseIterable, Identifiable {
    case none, option, command, control
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return String(localized: "Always")
        case .option: return String(localized: "While holding ⌥")
        case .command: return String(localized: "While holding ⌘")
        case .control: return String(localized: "While holding ⌃")
        }
    }
    var flags: NSEvent.ModifierFlags {
        switch self {
        case .none: return []
        case .option: return .option
        case .command: return .command
        case .control: return .control
        }
    }
}

/// A modifier key the user can assign to a behavior.
enum ModKey: String, CaseIterable, Identifiable {
    case function, option, command, control
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .function: return "fn"
        case .option: return "⌥"
        case .command: return "⌘"
        case .control: return "⌃"
        }
    }
    var flags: NSEvent.ModifierFlags {
        switch self {
        case .function: return .function
        case .option: return .option
        case .command: return .command
        case .control: return .control
        }
    }
}

enum HapticTicks: String, CaseIterable, Identifiable {
    case off, precision, always
    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: return String(localized: "Off")
        case .precision: return String(localized: "While holding ⇧")
        case .always: return String(localized: "Always")
        }
    }
}

enum PasteMode: String, CaseIterable, Identifiable {
    case off, always, modifier
    var id: String { rawValue }
}

enum LoupeShape: String, CaseIterable, Identifiable {
    case circle, squircle
    var id: String { rawValue }
    var title: String { self == .circle ? String(localized: "Circle") : String(localized: "Squircle") }
}

/// Shared outline for the loupe: a circle, or an Apple-style squircle (superellipse).
enum LoupeGeometry {
    static func path(in r: CGRect, shape: LoupeShape) -> CGPath {
        guard shape == .squircle else { return CGPath(ellipseIn: r, transform: nil) }
        let n: CGFloat = 5, steps = 240
        let path = CGMutablePath()
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps) * 2 * .pi
            let c = cos(t), s = sin(t)
            let x = r.midX + r.width / 2 * copysign(pow(abs(c), 2 / n), c)
            let y = r.midY + r.height / 2 * copysign(pow(abs(s), 2 / n), s)
            if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
        }
        path.closeSubpath()
        return path
    }
}

enum SampleSize: Int, CaseIterable, Identifiable {
    case one = 1, three = 3, five = 5
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .one: return String(localized: "Single pixel")
        case .three: return String(localized: "3 × 3 average")
        case .five: return String(localized: "5 × 5 average")
        }
    }
}

/// All user preferences, persisted in UserDefaults.
final class Settings: ObservableObject {
    static let shared = Settings()

    /// Magnification levels: how many *physical* pixels one captured pixel is drawn with.
    static let zoomLevels: [Double] = [2, 3, 4, 6, 8, 10, 12, 16, 20, 24, 32, 40, 48, 64]
    static let defaultZoom: Double = 16
    static let recommendedColorSpace: OutputColorSpace = .sRGB
    static let defaultShortcut = Shortcut(keyCode: 8 /* C */, modifiers: [.control, .option, .command])

    private let d = UserDefaults.app

    @Published var shortcut: Shortcut? { didSet {
        d.set(shortcut.flatMap { try? JSONEncoder().encode($0) } ?? Data(), forKey: "shortcut")
    } }
    /// Shortcuts that macOS or another app already has.
    @Published var takenShortcuts: Set<HotKeyAction> = []

    @Published var showMenuBarIcon: Bool { didSet { d.set(showMenuBarIcon, forKey: "showMenuBarIcon") } }
    @Published var hasLaunchedBefore: Bool { didSet { d.set(hasLaunchedBefore, forKey: "hasLaunchedBefore") } }

    // Loupe
    @Published var loupeSize: Double { didSet { d.set(loupeSize, forKey: "loupeSize") } }
    @Published var defaultZoom: Double { didSet { d.set(defaultZoom, forKey: "defaultZoom") } }
    @Published var rememberZoom: Bool { didSet { d.set(rememberZoom, forKey: "rememberZoom") } }
    @Published var lastZoom: Double { didSet { d.set(lastZoom, forKey: "lastZoom") } }
    @Published var zoomSpeed: Double { didSet { d.set(zoomSpeed, forKey: "zoomSpeed") } }
    @Published var zoomModifier: ZoomModifier { didSet { d.set(zoomModifier.rawValue, forKey: "zoomModifier") } }
    @Published var invertScroll: Bool { didSet { d.set(invertScroll, forKey: "invertScroll") } }
    @Published var precisionSpeed: Double { didSet { d.set(precisionSpeed, forKey: "precisionSpeed") } }
    @Published var sampleSize: SampleSize { didSet { d.set(sampleSize.rawValue, forKey: "sampleSize") } }
    @Published var showGrid: Bool { didSet { d.set(showGrid, forKey: "showGrid") } }
    @Published var showLabel: Bool { didSet { d.set(showLabel, forKey: "showLabel") } }
    @Published var loupeShape: LoupeShape { didSet { d.set(loupeShape.rawValue, forKey: "loupeShape") } }

    // Color
    @Published var colorSpace: OutputColorSpace { didSet { d.set(colorSpace.rawValue, forKey: "colorSpace") } }
    @Published var warnOutOfGamut: Bool { didSet { d.set(warnOutOfGamut, forKey: "warnOutOfGamut") } }

    // Copy
    @Published var primaryFormat: FormatID { didSet { d.set(primaryFormat.rawValue, forKey: "primaryFormat") } }
    /// nil = "None": the modifier does nothing special and the click format is used.
    @Published var optionFormat: FormatID? { didSet { d.set(optionFormat?.rawValue ?? "none", forKey: "optionFormat") } }
    /// nil = "None": the modifier does nothing special and the click format is used.
    @Published var commandFormat: FormatID? { didSet { d.set(commandFormat?.rawValue ?? "none", forKey: "commandFormat") } }
    /// nil = "None": the modifier does nothing special and the click format is used.
    @Published var controlFormat: FormatID? { didSet { d.set(controlFormat?.rawValue ?? "none", forKey: "controlFormat") } }
    @Published var lowercaseHex: Bool { didSet { d.set(lowercaseHex, forKey: "lowercaseHex") } }
    @Published var showPill: Bool { didSet { d.set(showPill, forKey: "showPill") } }
    @Published var pillDuration: Double { didSet { d.set(pillDuration, forKey: "pillDuration") } }
    @Published var playSound: Bool { didSet { d.set(playSound, forKey: "playSound") } }
    @Published var copySound: CopySound { didSet { d.set(copySound.rawValue, forKey: "copySound") } }
    @Published var customFormats: [CustomFormat] { didSet { d.set(try? JSONEncoder().encode(customFormats), forKey: "customFormats") } }
    @Published var pasteMode: PasteMode { didSet { d.set(pasteMode.rawValue, forKey: "pasteMode") } }
    @Published var pasteModifier: ModKey { didSet { d.set(pasteModifier.rawValue, forKey: "pasteModifier") } }
    @Published var keepPickerOpen: Bool { didSet { d.set(keepPickerOpen, forKey: "keepPickerOpen") } }
    @Published var smoothZoom: Bool { didSet { d.set(smoothZoom, forKey: "smoothZoom") } }
    @Published var hapticTicks: HapticTicks { didSet { d.set(hapticTicks.rawValue, forKey: "hapticTicks") } }

    // History
    @Published var historyShortcut: Shortcut? { didSet { d.set(historyShortcut.flatMap { try? JSONEncoder().encode($0) } ?? Data(), forKey: "historyShortcut") } }
    @Published var compareShortcut: Shortcut? { didSet { d.set(compareShortcut.flatMap { try? JSONEncoder().encode($0) } ?? Data(), forKey: "compareShortcut") } }
    @Published var contrastShortcut: Shortcut? { didSet { d.set(contrastShortcut.flatMap { try? JSONEncoder().encode($0) } ?? Data(), forKey: "contrastShortcut") } }
    @Published var saveHistory: Bool { didSet { d.set(saveHistory, forKey: "saveHistory") } }
    /// Days until a color that isn't pinned disappears. 0 keeps them all.
    @Published var historyDays: Int { didSet { d.set(historyDays, forKey: "historyDays") } }
    @Published var showNameInLoupe: Bool { didSet { d.set(showNameInLoupe, forKey: "showNameInLoupe") } }

    private init() {
        d.register(defaults: [
            "showMenuBarIcon": false,
            "hasLaunchedBefore": false,
            "loupeSize": 220.0,
            "defaultZoom": Settings.defaultZoom,
            "rememberZoom": true,
            "lastZoom": Settings.defaultZoom,
            "zoomSpeed": 1.0,
            "zoomModifier": ZoomModifier.none.rawValue,
            "invertScroll": false,
            "precisionSpeed": 0.2,
            "sampleSize": 1,
            "showGrid": true,
            "showLabel": true,
            "loupeShape": LoupeShape.circle.rawValue,
            "colorSpace": Settings.recommendedColorSpace.rawValue,
            "warnOutOfGamut": true,
            "primaryFormat": ColorFormat.hex.rawValue,
            "optionFormat": ColorFormat.rgb.rawValue,
            "commandFormat": ColorFormat.hsl.rawValue,
            "controlFormat": ColorFormat.swiftUI.rawValue,
            "lowercaseHex": false,
            "showPill": true,
            "pillDuration": 1.6,
            "playSound": true,
            "copySound": CopySound.drop.rawValue,
            "pasteMode": PasteMode.off.rawValue,
            "pasteModifier": ModKey.function.rawValue,
            "keepPickerOpen": false,
            "hapticTicks": HapticTicks.precision.rawValue,
            "smoothZoom": true,
            "saveHistory": true,
            "historyDays": 30,
            "showNameInLoupe": false,
        ])
        if let data = d.data(forKey: "shortcut") {
            shortcut = data.isEmpty ? nil : (try? JSONDecoder().decode(Shortcut.self, from: data))
        } else {
            shortcut = Settings.defaultShortcut
        }
        showMenuBarIcon = d.bool(forKey: "showMenuBarIcon")
        hasLaunchedBefore = d.bool(forKey: "hasLaunchedBefore")
        loupeSize = d.double(forKey: "loupeSize")
        defaultZoom = d.double(forKey: "defaultZoom")
        rememberZoom = d.bool(forKey: "rememberZoom")
        lastZoom = d.double(forKey: "lastZoom")
        zoomSpeed = d.double(forKey: "zoomSpeed")
        zoomModifier = ZoomModifier(rawValue: d.string(forKey: "zoomModifier") ?? "") ?? .none
        invertScroll = d.bool(forKey: "invertScroll")
        precisionSpeed = d.double(forKey: "precisionSpeed")
        sampleSize = SampleSize(rawValue: d.integer(forKey: "sampleSize")) ?? .one
        showGrid = d.bool(forKey: "showGrid")
        showLabel = d.bool(forKey: "showLabel")
        loupeShape = LoupeShape(rawValue: d.string(forKey: "loupeShape") ?? "") ?? .circle
        colorSpace = OutputColorSpace(rawValue: d.string(forKey: "colorSpace") ?? "") ?? Settings.recommendedColorSpace
        warnOutOfGamut = d.bool(forKey: "warnOutOfGamut")
        primaryFormat = FormatID(rawValue: d.string(forKey: "primaryFormat") ?? "hex")
        optionFormat = d.string(forKey: "optionFormat") == "none" ? nil : FormatID(rawValue: d.string(forKey: "optionFormat") ?? "rgb")
        commandFormat = d.string(forKey: "commandFormat") == "none" ? nil : FormatID(rawValue: d.string(forKey: "commandFormat") ?? "hsl")
        controlFormat = d.string(forKey: "controlFormat") == "none" ? nil : FormatID(rawValue: d.string(forKey: "controlFormat") ?? "swiftUI")
        lowercaseHex = d.bool(forKey: "lowercaseHex")
        showPill = d.bool(forKey: "showPill")
        pillDuration = d.double(forKey: "pillDuration")
        playSound = d.bool(forKey: "playSound")
        copySound = CopySound(rawValue: d.string(forKey: "copySound") ?? "") ?? .drop
        customFormats = d.data(forKey: "customFormats").flatMap { try? JSONDecoder().decode([CustomFormat].self, from: $0) } ?? []
        pasteMode = PasteMode(rawValue: d.string(forKey: "pasteMode") ?? "") ?? .off
        pasteModifier = ModKey(rawValue: d.string(forKey: "pasteModifier") ?? "") ?? .function
        keepPickerOpen = d.bool(forKey: "keepPickerOpen")
        hapticTicks = HapticTicks(rawValue: d.string(forKey: "hapticTicks") ?? "") ?? .precision
        smoothZoom = d.bool(forKey: "smoothZoom")
        if let data = d.data(forKey: "historyShortcut") {
            historyShortcut = data.isEmpty ? nil : (try? JSONDecoder().decode(Shortcut.self, from: data))
        } else {
            historyShortcut = Shortcut(keyCode: 4 /* H */, modifiers: [.control, .option, .command])
        }
        if let data = d.data(forKey: "compareShortcut") {
            compareShortcut = data.isEmpty ? nil : (try? JSONDecoder().decode(Shortcut.self, from: data))
        } else {
            compareShortcut = Shortcut(keyCode: 2 /* D */, modifiers: [.control, .option, .command])
        }
        if let data = d.data(forKey: "contrastShortcut") {
            contrastShortcut = data.isEmpty ? nil : (try? JSONDecoder().decode(Shortcut.self, from: data))
        } else {
            contrastShortcut = nil
        }
        saveHistory = d.bool(forKey: "saveHistory")
        historyDays = d.integer(forKey: "historyDays")
        showNameInLoupe = d.bool(forKey: "showNameInLoupe")
    }

    /// Everything on the Loupe page back to how EyeDrop ships.
    func resetLoupeToDefaults() {
        loupeSize = 220
        loupeShape = .circle
        defaultZoom = Settings.defaultZoom
        lastZoom = Settings.defaultZoom
        rememberZoom = true
        showGrid = true
        showLabel = true
        sampleSize = .one
        zoomModifier = .none
        zoomSpeed = 1
        invertScroll = false
        precisionSpeed = 0.2
        hapticTicks = .precision
        smoothZoom = true
    }

    var loupeIsDefault: Bool {
        loupeSize == 220 && loupeShape == .circle && defaultZoom == Settings.defaultZoom && rememberZoom && showGrid && showLabel
            && sampleSize == .one && zoomModifier == .none && zoomSpeed == 1 && !invertScroll && precisionSpeed == 0.2 && hapticTicks == .precision && smoothZoom
    }

    func resetColorToRecommended() {
        colorSpace = Settings.recommendedColorSpace
        warnOutOfGamut = true
    }

    /// The copy format for the modifier keys currently held (⇧ is ignored: it's precision mode).
    func format(for flags: NSEvent.ModifierFlags) -> FormatID {
        let f = flags.intersection([.option, .command, .control])
        if f.contains(.option), let fmt = optionFormat { return fmt.resolved }
        if f.contains(.command), let fmt = commandFormat { return fmt.resolved }
        if f.contains(.control), let fmt = controlFormat { return fmt.resolved }
        return primaryFormat.resolved
    }

    /// Whether a pick with these modifiers should also paste into the frontmost app.
    func shouldPaste(for flags: NSEvent.ModifierFlags) -> Bool {
        switch pasteMode {
        case .off: return false
        case .always: return true
        case .modifier: return flags.contains(pasteModifier.flags)
        }
    }
}
