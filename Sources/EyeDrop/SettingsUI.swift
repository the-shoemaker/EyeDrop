import AppKit
import Combine
import ServiceManagement
import SwiftUI

// Property-wrapper spelling avoids the SDK's optional State macro plugin (not in the Command Line Tools).
private typealias ViewState<Value> = SwiftUI.State<Value>

/// The panes in the Settings sidebar.
enum SettingsSection: String, CaseIterable, Identifiable {
    case general, loupe, color, copy, history, contrast, permissions, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .loupe: "Loupe"
        case .color: "Color"
        case .copy: "Copying"
        case .history: "History"
        case .contrast: "Contrast"
        case .permissions: "Permissions"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .loupe: "magnifyingglass.circle"
        case .color: "paintpalette"
        case .copy: "doc.on.clipboard"
        case .history: "clock.arrow.circlepath"
        case .contrast: "circle.lefthalf.filled"
        case .permissions: "hand.raised"
        case .about: "info.circle"
        }
    }
}

@MainActor
final class SettingsNavigation: ObservableObject {
    static let shared = SettingsNavigation()
    @Published var pane: SettingsSection {
        didSet { UserDefaults.app.set(pane.rawValue, forKey: "settingsPane") }
    }
    @Published var columns: NavigationSplitViewVisibility = .all
    private init() {
        pane = SettingsSection(rawValue: UserDefaults.app.string(forKey: "settingsPane") ?? "") ?? .general
    }
}

// MARK: - Window

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()
    static let minWidth: CGFloat = 760, maxWidth: CGFloat = 1400

    private var window: NSWindow?
    private var paneWatch: AnyCancellable?
    private let edge = SidebarEdge()
    var currentWindow: NSWindow? { window }

    func show(section: SettingsSection? = nil) {
        if let section { SettingsNavigation.shared.pane = section }
        if window == nil {
            let w = SettingsWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 640),
                                   styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                   backing: .buffered, defer: false)
            w.delegate = self
            w.title = "EyeDrop Settings"
            w.titleVisibility = .visible
            w.titlebarAppearsTransparent = false
            w.isOpaque = true
            w.backgroundColor = .windowBackgroundColor
            w.toolbar = nil
            w.hidesOnDeactivate = false
            w.isReleasedWhenClosed = false
            w.contentMinSize = NSSize(width: Self.minWidth, height: 420)
            w.contentMaxSize = NSSize(width: Self.maxWidth, height: CGFloat.greatestFiniteMagnitude)
            let host = NSHostingView(rootView: SettingsRoot())
            host.sizingOptions = [.minSize, .maxSize]
            w.contentView = host
            w.center()
            if UserDefaults.testSuite == nil { w.setFrameAutosaveName("SettingsWindow") }
            window = w
            if let width = UserDefaults.app.object(forKey: "sidebarWidth") as? Double {
                DispatchQueue.main.async { SidebarEdge.split(in: w)?.setPosition(width, ofDividerAt: 0) }
            }
            edge.watch(w)
            // About's glow goes on under the title bar. With the bar's own background there'd be an edge.
            paneWatch = SettingsNavigation.shared.$pane.sink { [weak w] pane in
                DispatchQueue.main.async {
                    w?.titlebarAppearsTransparent = pane == .about
                    w?.titlebarSeparatorStyle = pane == .about ? .none : .automatic
                }
            }
        }
        window?.present()
    }

    func toggleSidebarForTesting() {
        let nav = SettingsNavigation.shared
        nav.columns = nav.columns == .detailOnly ? .all : .detailOnly
    }

    func windowWillClose(_ notification: Notification) {
        if let window, let split = SidebarEdge.split(in: window), let side = split.arrangedSubviews.first, !split.isSubviewCollapsed(side) {
            UserDefaults.app.set(Double(side.frame.width), forKey: "sidebarWidth")
        }
        // Release the view tree: nothing of Settings stays alive while EyeDrop idles in the background.
        window?.contentView = nil
        window = nil
        paneWatch = nil
        edge.stop()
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

/// SwiftUI may rewrite the window's advertised limits while rebuilding its toolbar; keep the frame bounded.
private final class SettingsWindow: NSWindow {
    // Test captures sit behind everything, but should look like the front window.
    override var isKeyWindow: Bool { UserDefaults.testSuite != nil || super.isKeyWindow }
    override var isMainWindow: Bool { UserDefaults.testSuite != nil || super.isMainWindow }
    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        var f = frameRect
        f.size.width = min(SettingsWindowController.maxWidth, max(SettingsWindowController.minWidth, f.width))
        super.setFrame(f, display: flag)
    }
    override func setFrame(_ frameRect: NSRect, display flag: Bool, animate animateFlag: Bool) {
        var f = frameRect
        f.size.width = min(SettingsWindowController.maxWidth, max(SettingsWindowController.minWidth, f.width))
        super.setFrame(f, display: flag, animate: animateFlag)
    }
}

struct SettingsRoot: View {
    @ObservedObject private var nav = SettingsNavigation.shared

    var body: some View {
        NavigationSplitView(columnVisibility: $nav.columns) {
            SettingsSidebar()
            .navigationSplitViewColumnWidth(min: SidebarEdge.narrowest, ideal: SidebarEdge.usual, max: SidebarEdge.widest)
        } detail: {
            Group {
                switch nav.pane {
                case .general: GeneralPane()
                case .loupe: LoupePane()
                case .color: ColorPane()
                case .copy: CopyPane()
                case .history: HistoryPane()
                case .contrast: ContrastPane()
                case .permissions: PermissionsPane()
                case .about: AboutPane()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
            .modifier(SettingsScrollEdge())
            .navigationTitle(nav.pane.title)
            // About fades its own bar in, so its glow reaches the top edge of the window.
            .toolbarBackground(nav.pane == .about ? .hidden : .visible, for: .windowToolbar)
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: SettingsWindowController.minWidth, maxWidth: SettingsWindowController.maxWidth, minHeight: 420)
        .animation(nil, value: nav.pane)
    }
}

// MARK: - Sidebar

/// Drawn here instead of with List: quiet grey icons and a soft highlight that doesn't turn blue.
private struct SettingsSidebar: View {
    @ObservedObject private var nav = SettingsNavigation.shared
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(SettingsSection.allCases.filter { $0 != .about }) { row($0) }
            }
            .padding(.horizontal, 10).padding(.top, 4).padding(.bottom, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.never)
        // Rows fade out above About instead of running into it. At the top the title bar does that.
        .mask {
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 30)
            }
            .padding(.top, -300)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { row(.about).padding(.horizontal, 10).padding(.bottom, 10) }
        .background { SettingsSidebarMaterial().ignoresSafeArea() }
        .focusable().focused($focused).focusEffectDisabled()
        .onMoveCommand { way in
            let all = SettingsSection.allCases, i = all.firstIndex(of: nav.pane) ?? 0
            if way == .up, i > 0 { nav.pane = all[i - 1] }
            if way == .down, i < all.count - 1 { nav.pane = all[i + 1] }
        }
        .onAppear { focused = true }
    }

    private func row(_ pane: SettingsSection) -> some View {
        SidebarRow(pane: pane, chosen: nav.pane == pane) { nav.pane = pane; focused = true }
    }
}

private struct SidebarRow: View {
    let pane: SettingsSection, chosen: Bool, choose: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 9) {
                // Every icon gets the same width, so the titles line up.
                Image(systemName: pane.symbol).font(.system(size: 13)).foregroundStyle(.secondary).frame(width: 20)
                Text(pane.title).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 30, maxHeight: 30)
            .background(.primary.opacity(chosen ? 0.1 : hovering ? 0.045 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

@MainActor private func startPicking() {
    SettingsWindowController.shared.currentWindow?.orderOut(nil)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { PickerController.shared.begin() }
}

/// A secondary line under a control's label.
private struct Detail: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.caption).foregroundStyle(.secondary) }
}

// MARK: - General

private struct GeneralPane: View {
    @ObservedObject private var s = Settings.shared
    @ViewState private var loginEnabled = SMAppService.mainApp.status == .enabled
    @ViewState private var loginError: String?

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    ShortcutRecorder(shortcut: $s.shortcut)
                } label: {
                    Text("Pick color")
                    Detail(s.hotKeyError ?? "Works in any app. Press it again to cancel.")
                }
                LabeledContent {
                    ShortcutRecorder(shortcut: $s.historyShortcut)
                } label: {
                    Text("Show history")
                    Detail(s.showMenuBarIcon ? "Opens the menu bar popover." : "Opens a floating window.")
                }
                LabeledContent {
                    ShortcutRecorder(shortcut: $s.compareShortcut)
                } label: {
                    Text("Compare with last pick")
                    Detail("Split ring: your last color vs. the live one, with ΔE difference.")
                }
                LabeledContent {
                    ShortcutRecorder(shortcut: $s.contrastShortcut)
                } label: {
                    Text("Pick text and background")
                    Detail("Picks two colors, then shows the contrast checker.")
                }
                LabeledContent("Pick a color now") {
                    Button("Pick Color") { startPicking() }
                }
            } header: { Text("Shortcut") }

            Section {
                Toggle("Open at login", isOn: Binding(get: { loginEnabled }, set: { on in
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        loginError = nil
                    } catch { loginError = error.localizedDescription }
                    loginEnabled = SMAppService.mainApp.status == .enabled
                }))
                if let loginError { Text(loginError).font(.caption).foregroundStyle(.secondary) }
                Toggle(isOn: $s.showMenuBarIcon) {
                    Text("Show in menu bar")
                    Detail("Click the icon for history and contrast; right-click for the menu.")
                }
            } header: {
                Text("Startup")
            } footer: {
                Text("EyeDrop has no Dock icon. Open it again from Spotlight or Finder to show these settings.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("While picking") {
                LabeledContent("Copy color", value: "Click or Return")
                LabeledContent("Move slowly and precisely", value: "Hold ⇧")
                LabeledContent("Move one pixel", value: "Arrow keys")
                LabeledContent("Zoom", value: "Scroll, or + and −")
                LabeledContent("Average an area", value: "Click and drag")
                LabeledContent("Freeze the screen", value: "F")
                LabeledContent("Cancel", value: "Esc or right-click")
                LabeledContent("Open settings", value: "⌘,")
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginEnabled = SMAppService.mainApp.status == .enabled
        }
    }
}

// MARK: - Loupe

private struct LoupePane: View {
    @ObservedObject private var s = Settings.shared

    var body: some View {
        Form {
            Section {
                VStack(spacing: 12) {
                    HStack {
                        Text("Preview").font(.callout.weight(.medium))
                        Spacer()
                        Picker("Shape", selection: $s.loupeShape) {
                            ForEach(LoupeShape.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                    }
                    ZStack {
                        LoupePreview(zoom: s.defaultZoom, grid: s.showGrid, sample: s.sampleSize.rawValue, label: s.showLabel, shape: s.loupeShape)
                            .frame(width: CGFloat(s.loupeSize) * 0.45, height: CGFloat(s.loupeSize) * 0.45 + (s.showLabel ? 32 : 0))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 480 * 0.45 + 48)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                    .transaction { $0.animation = nil }
                }
                .padding(.vertical, 4)
            }

            Section("Loupe") {
                LabeledContent("Size") {
                    HStack {
                        Slider(value: Binding(get: { s.loupeSize }, set: { s.loupeSize = ($0 / 10).rounded() * 10 }), in: 120...480)
                            .frame(width: 220)
                        Text("\(Int(s.loupeSize)) pt").monospacedDigit().foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
                    }
                }
                Picker("Starting zoom", selection: $s.defaultZoom) {
                    ForEach(Settings.zoomLevels, id: \.self) { Text("\(Int($0))×").tag($0) }
                }
                Toggle("Remember last zoom", isOn: $s.rememberZoom)
                Toggle("Show pixel grid", isOn: $s.showGrid)
                Toggle("Show color value below loupe", isOn: $s.showLabel)
                Toggle("Include the color's name", isOn: $s.showNameInLoupe)
                    .disabled(!s.showLabel)
                Picker(selection: $s.sampleSize) {
                    ForEach(SampleSize.allCases) { Text($0.title).tag($0) }
                } label: {
                    Text("Sample")
                    Detail("Averaging helps on gradients and anti-aliased edges.")
                }
            }

            Section {
                Picker("Scroll to zoom", selection: $s.zoomModifier) {
                    ForEach(ZoomModifier.allCases) { Text($0.title).tag($0) }
                }
                LabeledContent("Zoom speed") {
                    HStack {
                        Text("Slow").font(.caption).foregroundStyle(.secondary)
                        Slider(value: $s.zoomSpeed, in: 0.3...2.5).frame(width: 200)
                        Text("Fast").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle(isOn: $s.smoothZoom) {
                    Text("Smooth zoom")
                    Detail("The loupe glides between zoom levels instead of jumping.")
                }
                Toggle("Invert scroll direction", isOn: $s.invertScroll)
            } header: {
                Text("Zoom")
            } footer: {
                Text("Scroll up to zoom in. Trackpad momentum is ignored, so zooming stops when your fingers do.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Precision speed") {
                    HStack {
                        Slider(value: $s.precisionSpeed, in: 0.05...0.5).frame(width: 220)
                        Text("\(Int((s.precisionSpeed * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
                    }
                }
                Picker(selection: $s.hapticTicks) {
                    ForEach(HapticTicks.allCases) { Text($0.title).tag($0) }
                } label: {
                    Text("Haptic ticks")
                    Detail("A light tick on the trackpad for every pixel the loupe crosses. Needs a Force Touch trackpad.")
                }
            } header: {
                Text("Precision")
            } footer: {
                Text("Hold ⇧ while moving for fine control. Arrow keys move one pixel, ⇧ + arrow moves ten.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Loupe settings") {
                    Button("Restore Defaults") { s.resetLoupeToDefaults() }
                        .disabled(s.loupeIsDefault)
                }
            } footer: {
                Text("Size 220 pt, circle, 16× zoom, grid and color value on, haptic ticks while holding ⇧.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

/// Outline shared with the real loupe.
struct LoupeOutline: Shape {
    var shape: LoupeShape
    func path(in rect: CGRect) -> Path { Path(LoupeGeometry.path(in: rect, shape: shape)) }
}

/// A colorful, blurred "desktop" behind the preview.
private struct PreviewBackdrop: View {
    var body: some View { Color.primary.opacity(0.04) }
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

private struct ColorPane: View {
    @ObservedObject private var s = Settings.shared
    @ViewState private var screens = NSScreen.screens

    var body: some View {
        Form {
            Section {
                Picker("Color space", selection: $s.colorSpace) {
                    ForEach(OutputColorSpace.allCases) { cs in
                        Text(cs == Settings.recommendedColorSpace ? "\(cs.title) (Recommended)" : cs.title).tag(cs)
                    }
                }
                Toggle(isOn: $s.warnOutOfGamut) {
                    Text("Warn when a color is out of gamut")
                    Detail("Shows ⚠︎ in the loupe when a wide-gamut color is clipped.")
                }
                LabeledContent("Recommended settings") {
                    Button("Reset") { s.resetColorToRecommended() }
                        .disabled(s.colorSpace == Settings.recommendedColorSpace && s.warnOutOfGamut)
                }
            } header: {
                Text("Output")
            } footer: {
                Text(s.colorSpace.detail).font(.caption).foregroundStyle(.secondary)
            }

            Section {
                ForEach(screens, id: \.displayID) { screen in
                    LabeledContent(screen.localizedName, value: screen.colorSpace?.localizedName ?? "Unknown profile")
                }
            } header: {
                Text("Displays")
            } footer: {
                Text("EyeDrop reads the framebuffer at 10-bit precision and converts it from each display's ICC profile with ColorSync, the same conversion macOS uses to draw colors.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            screens = NSScreen.screens
        }
    }
}

// MARK: - Copying

private struct CopyPane: View {
    @ObservedObject private var s = Settings.shared
    @ViewState private var accessibility = Paster.isAllowed

    var body: some View {
        let sample: PickedColor = PickerController.shared.lastPicked
            ?? HistoryStore.shared.entries.first?.color
            ?? PickedColor.sample(space: s.colorSpace)
        let all = FormatID.all

        Form {
            Section {
                Picker(selection: $s.primaryFormat) {
                    ForEach(all, id: \.self) { Text($0.title).tag($0) }
                } label: {
                    Text("Click")
                    Detail(s.primaryFormat.resolved.string(sample)).monospaced()
                }
                modifierPicker("Option-click", $s.optionFormat, sample, all)
                modifierPicker("Command-click", $s.commandFormat, sample, all)
                modifierPicker("Control-click", $s.controlFormat, sample, all)
                Toggle("Lowercase hex", isOn: $s.lowercaseHex)
            } header: {
                Text("Formats")
            } footer: {
                Text("Hold a modifier while clicking or pressing Return to copy in that format. Choose None to make a modifier copy the Click format.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                ForEach($s.customFormats) { $f in
                    CustomFormatRow(format: $f, sample: sample) {
                        s.customFormats.removeAll { $0.id == f.id }
                    }
                }
                HStack {
                    Button("Add Format") { s.customFormats.append(CustomFormat(name: "My format", template: "#{HEX}")) }
                    Menu("Add Example") {
                        ForEach(CustomFormat.examples, id: \.name) { ex in
                            Button("\(ex.name)  \(ex.template)") { s.customFormats.append(CustomFormat(name: ex.name, template: ex.template)) }
                        }
                    }
                    .fixedSize()
                }
            } header: {
                Text("Your formats")
            } footer: {
                Text("Placeholders: " + CustomFormat.tokens.map { "\($0.0) \($0.1)" }.joined(separator: " · ") + ". Your formats appear in every format menu.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Picker("Paste into the app you're in", selection: $s.pasteMode) {
                    Text("Never").tag(PasteMode.off)
                    Text("Always").tag(PasteMode.always)
                    Text("While holding a key").tag(PasteMode.modifier)
                }
                if s.pasteMode == .modifier {
                    Picker("Key", selection: $s.pasteModifier) {
                        ForEach(ModKey.allCases) { Text($0.symbol).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                if s.pasteMode != .off && !accessibility {
                    LabeledContent {
                        Button("Allow…") { Paster.requestAccess(); Paster.openAccessibilitySettings() }
                    } label: {
                        Text("Accessibility access needed")
                        Detail("macOS only lets EyeDrop press ⌘V for you with this permission.")
                    }
                }
            } header: {
                Text("Paste")
            } footer: {
                Text("After copying, EyeDrop switches back to your app and pastes the color right where your cursor is.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("After copying") {
                Toggle(isOn: $s.keepPickerOpen) {
                    Text("Keep picking")
                    Detail("The loupe stays open so you can copy several colors. Press Esc when done.")
                }
                Toggle(isOn: $s.showPill) {
                    Text("Show copied pill")
                    Detail("Marks the spot you picked and shows what was copied.")
                }
                LabeledContent("Show for") {
                    HStack {
                        Slider(value: $s.pillDuration, in: 0.6...4).frame(width: 220)
                        Text(String(format: "%.1f s", s.pillDuration)).monospacedDigit().foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
                    }
                }
                .disabled(!s.showPill)
                Toggle("Play sound", isOn: $s.playSound)
                LabeledContent("Sound") {
                    HStack(spacing: 8) {
                        Button { SoundPlayer.play(s.copySound) } label: { Image(systemName: "play") }
                            .buttonStyle(.borderless).help("Play")
                        Picker("Sound", selection: $s.copySound) {
                            ForEach(CopySound.allCases) { Text($0.title).tag($0) }
                        }
                        .labelsHidden().fixedSize()
                    }
                }
                .disabled(!s.playSound)
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            accessibility = Paster.isAllowed
        }
    }

    private func modifierPicker(_ title: String, _ selection: Binding<FormatID?>, _ sample: PickedColor, _ all: [FormatID]) -> some View {
        Picker(selection: selection) {
            Text("None").tag(FormatID?.none)
            Divider()
            ForEach(all, id: \.self) { Text($0.title).tag(FormatID?.some($0)) }
        } label: {
            Text(title)
            if let f = selection.wrappedValue { Detail(f.resolved.string(sample)).monospaced() } else { Detail("Same as Click") }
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
                TextField("Name", text: $format.name).textFieldStyle(.roundedBorder).frame(width: 150)
                TextField("Template", text: $format.template).textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                Button(action: onDelete) { Image(systemName: "minus.circle").foregroundStyle(.secondary) }
                    .buttonStyle(.borderless).help("Remove format")
            }
            Detail(CustomFormat.render(format.template, sample)).monospaced()
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Permissions

private struct PermissionsPane: View {
    @ViewState private var allowed = Permissions.screenRecording
    @ViewState private var accessibilityAllowed = Paster.isAllowed

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    if allowed {
                        Text("Allowed").foregroundStyle(.secondary)
                    } else {
                        Button("Allow…") { Permissions.requestScreenRecording(); Permissions.openScreenRecordingSettings() }
                    }
                } label: {
                    Label {
                        Text("Screen Recording")
                        Detail("Needed to read colors from the screen. Pixels are only read while the loupe is open.")
                    } icon: {
                        Image(systemName: allowed ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .foregroundStyle(allowed ? .green : .orange)
                    }
                }
                LabeledContent {
                    if accessibilityAllowed {
                        Text("Allowed").foregroundStyle(.secondary)
                    } else {
                        Button("Allow…") { Paster.requestAccess(); Paster.openAccessibilitySettings() }
                    }
                } label: {
                    Label {
                        Text("Accessibility")
                        Detail("Optional. Only needed to paste colors into other apps for you.")
                    } icon: {
                        Image(systemName: accessibilityAllowed ? "checkmark.circle.fill" : "circle.dashed")
                            .foregroundStyle(accessibilityAllowed ? Color.green : Color.secondary)
                    }
                }
            } header: {
                Text("Permissions")
            } footer: {
                HStack {
                    Button("Check Again") { allowed = Permissions.screenRecording; accessibilityAllowed = Paster.isAllowed }
                    Button("Restart EyeDrop") { relaunch() }
                }
                .padding(.top, 8)
                .padding(.leading, -10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        .onAppear { allowed = Permissions.screenRecording; accessibilityAllowed = Paster.isAllowed }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            allowed = Permissions.screenRecording
            accessibilityAllowed = Paster.isAllowed
        }
    }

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
                Button(shortcut?.displayString ?? "Record Shortcut") { model.start { shortcut = $0 } }
                    .font(.system(.callout, design: .monospaced))
                if shortcut != nil {
                    Button { shortcut = nil } label: { Image(systemName: "minus.circle").foregroundStyle(.secondary) }
                        .buttonStyle(.borderless)
                        .help("Remove shortcut")
                }
            }
        }
        .onDisappear { if model.recording { model.stop() } }
    }

    private var liveLabel: String {
        let m = Shortcut(keyCode: 0, modifiers: model.liveModifiers).modifierSymbols
        return m.isEmpty ? "Press shortcut" : m + "…"
    }
}

// MARK: - Native chrome helpers (as in Dynamite)

private struct SettingsScrollEdge: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            content
        }
    }
}

/// The system's sidebar material, thinned out toward the page.
private struct SettingsSidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = StableSidebarMaterialView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .active
        view.maskImage = Self.mask
        return view
    }
    /// The desktop's colors are denser at the window's edge and thinner toward the page. Eased, so no edge shows.
    private static let mask: NSImage = {
        let image = NSImage(size: NSSize(width: 200, height: 4), flipped: false) { rect in
            let colors = (0...10).map { i -> NSColor in
                let x = CGFloat(i) / 10, t = x * x * (3 - 2 * x)
                return NSColor.black.withAlphaComponent(0.72 - 0.30 * t)
            }
            NSGradient(colors: colors)?.draw(in: rect, angle: 0)
            return true
        }
        image.resizingMode = .stretch
        return image
    }()
    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        (view as? StableSidebarMaterialView)?.preserveSidebar()
    }
}

/// Keep the native sidebar toggle, but never collapse the sidebar just because the window got narrower.
private final class StableSidebarMaterialView: NSVisualEffectView {
    private weak var splitController: NSSplitViewController?
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        DispatchQueue.main.async { [weak self] in self?.preserveSidebar() }
    }
    func preserveSidebar() {
        if let splitController { configure(splitController); return }
        guard let root = window?.contentView else { return }
        func find(in view: NSView) -> NSSplitViewController? {
            if let split = view as? NSSplitView, let owner = split.delegate as? NSSplitViewController { return owner }
            for child in view.subviews { if let s = find(in: child) { return s } }
            return nil
        }
        if let owner = find(in: root) { configure(owner) }
    }
    private func configure(_ controller: NSSplitViewController) {
        splitController = controller
        for item in controller.splitViewItems where item.behavior == .sidebar {
            item.minimumThickness = SidebarEdge.narrowest
            item.maximumThickness = SidebarEdge.widest
            item.canCollapseFromWindowResize = false
            item.collapseBehavior = .preferResizingSiblingsWithFixedSplitView
        }
    }
}
