import AppKit
import ServiceManagement
import SwiftUI

// The settings pages. Window, sidebar, search, cards, rows and About come from Parts, which all apps share.

// Property-wrapper spelling avoids the SDK's optional State macro plugin (not in the Command Line Tools).
private typealias ViewState<Value> = SwiftUI.State<Value>

// MARK: - Window

@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    static let maxWidth: CGFloat = 1400

    let nav = PartNav(start: "general", defaults: .app, key: "settingsPane") { SettingsEntries.all }
    private var part: PartWindow?
    var currentWindow: NSWindow? { part?.window }

    /// A page such as "history", or one opened from it such as "history/all". Without one: where it was.
    func show(_ page: String? = nil) {
        let part = part ?? make()
        self.part = part
        HistoryStore.shared.expire()
        part.show(page)
        Screens.shared.check()
    }

    private func make() -> PartWindow {
        let isTest = UserDefaults.testSuite != nil
        let part = PartWindow(title: String(localized: "EyeDrop Settings"), nav: nav, defaults: .app, maxWidth: Self.maxWidth, kind: isTest ? TestWindow.self : NSWindow.self) { SettingsRoot() }
        if isTest { part.present = { $0.present() } }
        // Nothing of the settings stays alive while EyeDrop idles in the background.
        part.closed = { [weak self] in
            DispatchQueue.main.async { if let self, self.currentWindow?.isVisible != true { self.part = nil; self.nav.path = [] } }
        }
        return part
    }
}

extension NSWindow {
    /// Comes to the front. In test and screenshot runs it stays behind the desktop picture instead, where it can
    /// still be captured without getting in the way of whoever is using the Mac.
    func present() {
        if UserDefaults.testSuite != nil {
            level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
            orderFrontRegardless()
        } else {
            NSApp.activate(ignoringOtherApps: true)
            makeKeyAndOrderFront(nil)
        }
    }
}

/// Test captures sit behind everything, but should look like the front window.
final class TestWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
}

struct SettingsRoot: View {
    /// One plain list. About is added by itself, at the bottom.
    static let pages: [PartTab] = [
        PartTab("general", "General", "gearshape"), PartTab("loupe", "Loupe", "magnifyingglass.circle"), PartTab("color", "Color", "paintpalette"),
        PartTab("copy", "Copying", "doc.on.clipboard"), PartTab("history", "History", "clock.arrow.circlepath"),
        PartTab("contrast", "Contrast", "circle.lefthalf.filled"), PartTab("permissions", "Permissions", "hand.raised"),
    ]

    var body: some View {
        PartSettings(nav: SettingsWindowController.shared.nav, groups: [Self.pages], defaults: .app) { id in
            switch id {
            case "loupe": LoupePage()
            case "color": ColorPage()
            case "copy": CopyPage()
            case "history": HistoryPage()
            case "history/all": AllColorsPage()
            case "contrast": ContrastPage()
            case "permissions": PermissionsPage()
            case _ where PartAbout.pages.contains(id): AboutPage(page: id)
            default: GeneralPage()
            }
        }
    }
}

@MainActor private func startPicking() {
    SettingsWindowController.shared.currentWindow?.orderOut(nil)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { PickerController.shared.begin() }
}

/// "20%" or "20 %", "1.6" or "1,6": as the language writes it.
private func percent(_ value: Double) -> String { value.formatted(.percent.precision(.fractionLength(0))) }
private func decimal(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1))) }

// MARK: - General

private struct GeneralPage: View {
    @ObservedObject private var s = Settings.shared
    @ViewState private var loginEnabled = SMAppService.mainApp.status == .enabled
    @ViewState private var loginError: String?

    var body: some View {
        PartPage("General") {
            PartCard("Shortcut") {
                shortcut("Pick color", s.hotKeyError ?? String(localized: "Works in any app. Press it again to cancel."), $s.shortcut).partSpot("pick")
                shortcut("Show history", s.showMenuBarIcon ? String(localized: "Opens the menu bar popover.") : String(localized: "Opens a floating window."), $s.historyShortcut).partSpot("showHistory")
                shortcut("Compare with last pick", String(localized: "Split ring: your last color vs. the live one, with ΔE difference."), $s.compareShortcut).partSpot("compare")
                shortcut("Pick text and background", String(localized: "Picks two colors, then shows the contrast checker."), $s.contrastShortcut).partSpot("pickBoth")
                LabeledContent("Pick a color now") { Button("Pick Color") { startPicking() } }.partSpot("pickNow")
            }
            PartCard("Startup", note: "EyeDrop has no Dock icon. Open it again from Spotlight or Finder to show these settings.") {
                Toggle(isOn: Binding(get: { loginEnabled }, set: setLogin)) {
                    Text("Open at login")
                    if let loginError { Text(loginError) }
                }
                .partSpot("login")
                Toggle(isOn: $s.showMenuBarIcon) {
                    Text("Show in menu bar")
                    Text("Click the icon for history and contrast; right-click for the menu.")
                }
                .partSpot("menuBar")
                LabeledContent("Welcome") { Button("Show Welcome Again") { Screens.shared.show(.welcome) } }.partSpot("welcome")
            }
            PartCard("While picking") {
                ForEach(PickingKey.all) { key in LabeledContent { Text(key.keys) } label: { Text(key.title) }.partSpot(key.id) }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginEnabled = SMAppService.mainApp.status == .enabled
        }
    }

    private func shortcut(_ title: LocalizedStringKey, _ note: String, _ value: Binding<Shortcut?>) -> some View {
        LabeledContent { ShortcutRecorder(shortcut: value) } label: { Text(title); Text(note) }
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch { loginError = error.localizedDescription }
        loginEnabled = SMAppService.mainApp.status == .enabled
    }
}

/// What the keys do while picking, and other words for it.
struct PickingKey: Identifiable {
    let id: String, title: LocalizedStringResource, keys: String, also: String
    static let all = [
        PickingKey(id: "key.copy", title: "Copy color", keys: String(localized: "Click or Return"), also: "enter, kopieren, Eingabetaste, Klick"),
        PickingKey(id: "key.precise", title: "Move slowly and precisely", keys: String(localized: "Hold ⇧"), also: "shift, fine, Umschalttaste, fein, genau"),
        PickingKey(id: "key.pixel", title: "Move one pixel", keys: String(localized: "Arrow keys"), also: "nudge, Pfeiltasten"),
        PickingKey(id: "key.zoom", title: "Zoom", keys: String(localized: "Scroll, or + and −"), also: "magnify, plus, minus, vergrössern, verkleinern"),
        PickingKey(id: "key.average", title: "Average an area", keys: String(localized: "Click and drag"), also: "area, region, drag, Bereich, Fläche, Mittelwert, ziehen"),
        PickingKey(id: "key.freeze", title: "Freeze the screen", keys: "F", also: "still, pause, anhalten, Standbild"),
        PickingKey(id: "key.cancel", title: "Cancel", keys: String(localized: "Esc or right-click"), also: "escape, stop, abbrechen, schliessen"),
        PickingKey(id: "key.settings", title: "Open settings", keys: "⌘,", also: "preferences, Einstellungen öffnen"),
    ]
}

// MARK: - Loupe

private struct LoupePage: View {
    @ObservedObject private var s = Settings.shared
    @ViewState private var confirmReset = false

    var body: some View {
        PartPage("Loupe") {
            PartCard("Preview") {
                PartPicker("Shape", segmented: true, selection: $s.loupeShape) { ForEach(LoupeShape.allCases) { Text($0.title).tag($0) } }
                    .partSpot("shape")
                LoupePreview(zoom: s.defaultZoom, grid: s.showGrid, sample: s.sampleSize.rawValue, label: s.showLabel, shape: s.loupeShape)
                    .frame(width: CGFloat(s.loupeSize) * 0.45, height: CGFloat(s.loupeSize) * 0.45 + (s.showLabel ? 32 : 0))
                    .frame(maxWidth: .infinity).frame(height: 480 * 0.45 + 48)
                    .transaction { $0.animation = nil }
                    .accessibilityHidden(true)
            }
            PartCard("Look") {
                PartSlider("Size", value: $s.loupeSize, in: 120...480, step: 10) { "\(Int($0)) pt" }.partSpot("size")
                PartPicker("Starting zoom", selection: $s.defaultZoom) { ForEach(Settings.zoomLevels, id: \.self) { Text(verbatim: "\(Int($0))×").tag($0) } }.partSpot("startZoom")
                Toggle("Remember last zoom", isOn: $s.rememberZoom).partSpot("rememberZoom")
                Toggle("Show pixel grid", isOn: $s.showGrid).partSpot("grid")
                Toggle("Show color value below loupe", isOn: $s.showLabel).partSpot("label")
                Toggle("Include the color's name", isOn: $s.showNameInLoupe).disabled(!s.showLabel).partSpot("name")
                PartPicker("Sample", note: "Averaging helps on gradients and anti-aliased edges.", selection: $s.sampleSize) { ForEach(SampleSize.allCases) { Text($0.title).tag($0) } }.partSpot("sample")
            }
            PartCard("Zoom", note: "Scroll up to zoom in. Trackpad momentum is ignored, so zooming stops when your fingers do.") {
                PartPicker("Scroll to zoom", selection: $s.zoomModifier) { ForEach(ZoomModifier.allCases) { Text($0.title).tag($0) } }.partSpot("scrollZoom")
                PartSlider("Zoom speed", value: $s.zoomSpeed, in: 0.3...2.5, step: 0.1) { decimal($0) + "×" }.partSpot("zoomSpeed")
                Toggle(isOn: $s.smoothZoom) {
                    Text("Smooth zoom")
                    Text("The loupe glides between zoom levels instead of jumping.")
                }
                .partSpot("smoothZoom")
                Toggle("Invert scroll direction", isOn: $s.invertScroll).partSpot("invertScroll")
            }
            PartCard("Precision", note: "Hold ⇧ while moving for fine control. Arrow keys move one pixel, ⇧ + arrow moves ten.") {
                PartSlider("Precision speed", value: $s.precisionSpeed, in: 0.05...0.5, step: 0.01) { percent($0) }.partSpot("precision")
                PartPicker("Haptic ticks", note: "A light tick on the trackpad for every pixel the loupe crosses. Needs a Force Touch trackpad.", selection: $s.hapticTicks) {
                    ForEach(HapticTicks.allCases) { Text($0.title).tag($0) }
                }
                .partSpot("haptic")
            }
            PartCard {
                LabeledContent {
                    Button("Restore Defaults…") { confirmReset = true }.disabled(s.loupeIsDefault)
                        .confirmationDialog("Restore the loupe's default settings?", isPresented: $confirmReset) {
                            Button("Restore Defaults") { s.resetLoupeToDefaults() }
                        }
                } label: {
                    Text("Loupe settings")
                    Text("Size 220 pt, circle, 16× zoom, grid and color value on, haptic ticks while holding ⇧.")
                }
                .partSpot("resetLoupe")
            }
        }
    }
}

/// Outline shared with the real loupe.
struct LoupeOutline: Shape {
    var shape: LoupeShape
    func path(in rect: CGRect) -> Path { Path(LoupeGeometry.path(in: rect, shape: shape)) }
}

/// A live miniature of the loupe.
private struct LoupePreview: View {
    let zoom: Double, grid: Bool, sample: Int, label: Bool, shape: LoupeShape

    var body: some View {
        VStack(spacing: 9) {
            GeometryReader { geo in
                let d = min(geo.size.width, geo.size.height)
                let outline = LoupeOutline(shape: shape)
                Canvas { ctx, sz in
                    let cell = max(2, CGFloat(zoom) / 2 * 0.45)
                    let cols = Int(ceil(sz.width / cell)) + 2
                    let ox = sz.width / 2 - (CGFloat(cols / 2) + 0.5) * cell
                    for row in 0..<cols {
                        for col in 0..<cols {
                            let x = ox + CGFloat(col) * cell, y = ox + CGFloat(row) * cell
                            let t = (Double(col) + Double(row) * 0.6) / Double(cols)
                            let r = CGRect(x: x, y: y, width: cell, height: cell)
                            ctx.fill(Path(r), with: .color(Color(hue: 0.52 + t * 0.4, saturation: 0.55, brightness: 0.92)))
                            if grid && cell >= 3 {
                                ctx.stroke(Path(r), with: .color(.black.opacity(0.13)), lineWidth: 0.5)
                            }
                        }
                    }
                    let box = cell * CGFloat(sample) + 3
                    let b = CGRect(x: sz.width / 2 - box / 2, y: sz.height / 2 - box / 2, width: box, height: box)
                    ctx.stroke(Path(roundedRect: b, cornerRadius: 1.5), with: .color(.white), lineWidth: 2.5)
                    ctx.stroke(Path(roundedRect: b, cornerRadius: 1.5), with: .color(.black), lineWidth: 1)
                }
                .frame(width: d, height: d)
                .clipShape(outline)
                .overlay(LoupeOutline(shape: shape).path(in: CGRect(x: 2, y: 2, width: d - 4, height: d - 4))
                    .stroke(Color(hue: 0.74, saturation: 0.45, brightness: 0.95), lineWidth: 4))
                .overlay(LoupeOutline(shape: shape).path(in: CGRect(x: 4.5, y: 4.5, width: d - 9, height: d - 9))
                    .stroke(.white.opacity(0.8), lineWidth: 0.75))
                .overlay(outline.stroke(.black.opacity(0.4), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.28), radius: 10, y: 5)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if label {
                Text("#8E7CF0").font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Capsule().fill(Color.black.opacity(0.8)))
                .overlay(Capsule().strokeBorder(.white.opacity(0.15), lineWidth: 0.5))
                .fixedSize()
                .frame(width: 10)
            }
        }
    }
}

// MARK: - Color

private struct ColorPage: View {
    @ObservedObject private var s = Settings.shared
    @ViewState private var screens = NSScreen.screens
    @ViewState private var confirmReset = false

    var body: some View {
        PartPage("Color") {
            PartCard(String(localized: "Output"), note: s.colorSpace.detail) {
                PartPicker("Color space", selection: $s.colorSpace) {
                    ForEach(OutputColorSpace.allCases) { cs in
                        Text(cs == Settings.recommendedColorSpace ? String(localized: "\(cs.title) (Recommended)") : cs.title).tag(cs)
                    }
                }
                .partSpot("colorSpace")
                Toggle(isOn: $s.warnOutOfGamut) {
                    Text("Warn when a color is out of gamut")
                    Text("Shows a warning sign in the loupe when a wide-gamut color is clipped.")
                }
                .partSpot("gamut")
                LabeledContent("Recommended settings") {
                    Button("Reset…") { confirmReset = true }
                        .disabled(s.colorSpace == Settings.recommendedColorSpace && s.warnOutOfGamut)
                        .confirmationDialog("Reset to the recommended color settings?", isPresented: $confirmReset) {
                            Button("Reset") { s.resetColorToRecommended() }
                        }
                }
                .partSpot("resetColor")
            }
            PartCard("Displays", note: "EyeDrop reads the framebuffer at 10-bit precision and converts it from each display's ICC profile with ColorSync, the same conversion macOS uses to draw colors.") {
                ForEach(screens, id: \.displayID) { screen in
                    LabeledContent(screen.localizedName, value: screen.colorSpace?.localizedName ?? String(localized: "Unknown profile"))
                }
            }
            .partSpot("displays")
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            screens = NSScreen.screens
        }
    }
}

// MARK: - Copying

private struct CopyPage: View {
    @ObservedObject private var s = Settings.shared
    @ViewState private var accessibility = Paster.isAllowed

    var body: some View {
        let sample: PickedColor = PickerController.shared.lastPicked
            ?? HistoryStore.shared.entries.first?.color
            ?? PickedColor.sample(space: s.colorSpace)
        let all = FormatID.all

        PartPage("Copying") {
            PartCard("Formats", note: "Hold a modifier while clicking or pressing Return to copy in that format. Choose None to make a modifier copy the Click format.") {
                PartPicker(String(localized: "Click"), note: s.primaryFormat.resolved.string(sample), selection: $s.primaryFormat) {
                    ForEach(all, id: \.self) { Text($0.title).tag($0) }
                }
                .partSpot("click")
                modifierPicker(String(localized: "Option-click"), $s.optionFormat, sample, all).partSpot("optionClick")
                modifierPicker(String(localized: "Command-click"), $s.commandFormat, sample, all).partSpot("commandClick")
                modifierPicker(String(localized: "Control-click"), $s.controlFormat, sample, all).partSpot("controlClick")
                Toggle("Lowercase hex", isOn: $s.lowercaseHex).partSpot("lowercase")
            }
            PartCard(String(localized: "Your formats"), note: String(localized: "Placeholders: \(CustomFormat.tokens.map { "\($0.0) \($0.1)" }.joined(separator: " · ")). Your formats appear in every format menu.")) {
                ForEach($s.customFormats) { $f in
                    CustomFormatRow(format: $f, sample: sample) { s.customFormats.removeAll { $0.id == f.id } }
                }
                HStack {
                    Button("Add Format") { s.customFormats.append(CustomFormat(name: String(localized: "My format"), template: "#{HEX}")) }
                    Menu("Add Example") {
                        ForEach(CustomFormat.examples, id: \.name) { ex in
                            Button("\(ex.name)  \(ex.template)") { s.customFormats.append(CustomFormat(name: ex.name, template: ex.template)) }
                        }
                    }
                }
                .partSpot("ownFormats")
            }
            PartCard("Paste", note: "After copying, EyeDrop switches back to your app and pastes the color right where your cursor is.") {
                PartPicker("Paste into the app you're in", selection: $s.pasteMode) {
                    Text("Never").tag(PasteMode.off)
                    Text("Always").tag(PasteMode.always)
                    Text("While holding a key").tag(PasteMode.modifier)
                }
                .partSpot("paste")
                if s.pasteMode == .modifier {
                    PartPicker("Key", segmented: true, selection: $s.pasteModifier) { ForEach(ModKey.allCases) { Text(verbatim: $0.symbol).tag($0) } }
                        .partSpot("pasteKey")
                }
                if s.pasteMode != .off && !accessibility {
                    LabeledContent {
                        Button("Allow…") { Paster.requestAccess(); Paster.openAccessibilitySettings() }
                    } label: {
                        Text("Accessibility access needed")
                        Text("macOS only lets EyeDrop press ⌘V for you with this permission.")
                    }
                }
            }
            PartCard("After copying") {
                Toggle(isOn: $s.keepPickerOpen) {
                    Text("Keep picking")
                    Text("The loupe stays open so you can copy several colors. Press Esc when done.")
                }
                .partSpot("keepPicking")
                Toggle(isOn: $s.showPill) {
                    Text("Show copied pill")
                    Text("Marks the spot you picked and shows what was copied.")
                }
                .partSpot("pill")
                PartSlider("Show for", value: $s.pillDuration, in: 0.6...4, step: 0.1) { decimal($0) + " s" }.disabled(!s.showPill).partSpot("pillDuration")
                Toggle("Play sound", isOn: $s.playSound).partSpot("playSound")
                LabeledContent("Sound") {
                    HStack(spacing: 8) {
                        Button { SoundPlayer.play(s.copySound) } label: { Image(systemName: "play") }
                            .buttonStyle(.borderless).help("Play").accessibilityLabel("Play")
                        Picker("Sound", selection: $s.copySound) { ForEach(CopySound.allCases) { Text($0.title).tag($0) } }
                            .labelsHidden().fixedSize()
                    }
                }
                .disabled(!s.playSound).partSpot("sound")
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            accessibility = Paster.isAllowed
        }
    }

    private func modifierPicker(_ title: String, _ selection: Binding<FormatID?>, _ sample: PickedColor, _ all: [FormatID]) -> some View {
        PartPicker(title, note: selection.wrappedValue?.resolved.string(sample) ?? String(localized: "Same as Click"), selection: selection) {
            Text("None").tag(FormatID?.none)
            Divider()
            ForEach(all, id: \.self) { Text($0.title).tag(FormatID?.some($0)) }
        }
    }
}

private struct CustomFormatRow: View {
    @Binding var format: CustomFormat
    let sample: PickedColor
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("Name", text: $format.name).textFieldStyle(.roundedBorder).frame(minWidth: 70, maxWidth: 150)
                TextField("Template", text: $format.template).textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                Button(action: onDelete) { Image(systemName: "minus.circle").foregroundStyle(.secondary) }
                    .buttonStyle(.borderless).help("Remove format").accessibilityLabel("Remove format")
            }
            Text(CustomFormat.render(format.template, sample)).font(.partSmall.monospaced()).foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
    }
}

// MARK: - Permissions

private struct PermissionsPage: View {
    @ViewState private var allowed = Permissions.screenRecording
    @ViewState private var accessibilityAllowed = Paster.isAllowed

    var body: some View {
        PartPage("Permissions") {
            PartCard {
                LabeledContent {
                    status(allowed) { Permissions.requestScreenRecording(); Permissions.openScreenRecordingSettings() }
                } label: {
                    Text("Screen Recording")
                    Text("Needed to read colors from the screen. Pixels are only read while the loupe is open.")
                }
                .partSpot("screenRecording")
                LabeledContent {
                    status(accessibilityAllowed) { Paster.requestAccess(); Paster.openAccessibilitySettings() }
                } label: {
                    Text("Accessibility")
                    Text("Optional. Only needed to paste colors into other apps for you.")
                }
                .partSpot("accessibility")
            }
            PartCard {
                LabeledContent {
                    HStack(spacing: 8) {
                        Button("Check Again", action: check)
                        Button("Restart") { relaunch() }
                    }
                } label: {
                    Text("Just allowed something?")
                    Text("Sometimes EyeDrop only notices after a restart.")
                }
                .partSpot("restart")
            }
        }
        .onAppear(perform: check)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in check() }
    }

    @ViewBuilder private func status(_ allowed: Bool, ask: @escaping () -> Void) -> some View {
        if allowed {
            HStack(spacing: 5) { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityHidden(true); Text("Allowed") }
        } else { Button("Allow…", action: ask) }
    }

    private func check() { allowed = Permissions.screenRecording; accessibilityAllowed = Paster.isAllowed }

    private func relaunch() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.5; open \"$0\" --args --settings", Bundle.main.bundlePath]
        try? task.run()
        NSApp.terminate(nil)
    }
}

// MARK: - Shortcut recorder

final class RecorderModel: ObservableObject {
    @Published var recording = false
    @Published var liveModifiers: NSEvent.ModifierFlags = []
    @Published var hovering = false
    private var monitor: Any?

    func start(onRecord: @escaping (Shortcut?) -> Void) {
        guard !recording else { return }
        recording = true
        liveModifiers = []
        MainActor.assumeIsolated { HotKeyManager.shared.setSuspended(true) }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged, .leftMouseDown]) { [weak self] e in
            guard let self else { return e }
            switch e.type {
            case .leftMouseDown:
                self.stop(); return e
            case .flagsChanged:
                self.liveModifiers = e.modifierFlags.intersection([.command, .option, .control, .shift])
                return nil
            default:
                let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
                if e.keyCode == 53 && mods.isEmpty { self.stop(); return nil }                                       // esc
                if (e.keyCode == 51 || e.keyCode == 117) && mods.isEmpty { onRecord(nil); self.stop(); return nil } // ⌫ clears
                if mods.subtracting(.shift).isEmpty && !KeyNames.functionKeys.contains(e.keyCode) { NSSound.beep(); return nil }
                onRecord(Shortcut(keyCode: e.keyCode, modifiers: mods))
                self.stop()
                return nil
            }
        }
    }

    func stop() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        recording = false
        MainActor.assumeIsolated { HotKeyManager.shared.setSuspended(false) }
    }
}

struct ShortcutRecorder: View {
    @Binding var shortcut: Shortcut?
    @StateObject private var model = RecorderModel()

    var body: some View {
        HStack(spacing: 6) {
            if model.recording {
                Text(liveLabel).foregroundStyle(.secondary)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                Button("Cancel") { model.stop() }
            } else {
                Button(shortcut?.displayString ?? String(localized: "Record Shortcut")) { model.start { shortcut = $0 } }
                    .font(.system(.callout, design: .monospaced))
                if shortcut != nil {
                    Button { shortcut = nil } label: { Image(systemName: "minus.circle").foregroundStyle(.secondary) }
                        .buttonStyle(.borderless)
                        .help("Remove shortcut").accessibilityLabel("Remove shortcut")
                }
            }
        }
        .fixedSize()
        .onDisappear { if model.recording { model.stop() } }
    }

    private var liveLabel: String {
        let m = Shortcut(keyCode: 0, modifiers: model.liveModifiers).modifierSymbols
        return m.isEmpty ? String(localized: "Press shortcut") : m + "…"
    }
}
