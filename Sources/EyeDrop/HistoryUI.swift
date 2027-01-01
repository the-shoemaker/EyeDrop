import AppKit
import SwiftUI

private typealias ViewState<Value> = SwiftUI.State<Value>

enum HistoryTab: String, CaseIterable, Identifiable {
    case recent, contrast
    var id: String { rawValue }
    var title: String { self == .recent ? String(localized: "Recent") : String(localized: "Contrast") }
}

@MainActor
final class HistoryNavigation: ObservableObject {
    static let shared = HistoryNavigation()
    @Published var tab: HistoryTab = .recent
}

// MARK: - Presenting: menu bar popover, or a floating window when the icon is hidden

@MainActor
enum HistoryPresenter {
    static func show(tab: HistoryTab? = nil) {
        HistoryStore.shared.expire()
        if let tab { HistoryNavigation.shared.tab = tab }
        if StatusItemController.shared.isVisible {
            StatusItemController.shared.showPopover()
        } else {
            FloatingHistoryPanel.shared.show()
        }
    }

    static func toggle() {
        if StatusItemController.shared.isPopoverShown || FloatingHistoryPanel.shared.isVisible {
            StatusItemController.shared.closePopover()
            FloatingHistoryPanel.shared.close()
        } else {
            show()
        }
    }
}

@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    static let shared = StatusItemController()
    private var item: NSStatusItem?
    /// The open one. One that is fading away is in `leaving` and no longer counts, so the next can open at once.
    private(set) var popover: NSPopover?
    private var leaving: [NSPopover] = []
    private var closedAt: TimeInterval = 0
    /// Tests only: what the popover hangs on instead of the menu bar icon.
    var testAnchor: NSView?

    var isVisible: Bool { item != nil || testAnchor != nil }
    var isPopoverShown: Bool { popover?.isShown == true }

    func setVisible(_ visible: Bool) {
        if visible, item == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = NSImage(systemSymbolName: "eyedropper.halffull", accessibilityDescription: "EyeDrop")
            item.button?.target = self
            item.button?.action = #selector(clicked(_:))
            item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
            self.item = item
        } else if !visible, let item {
            closePopover()
            NSStatusBar.system.removeStatusItem(item)
            self.item = nil
        }
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(withTitle: String(localized: "Pick Color"), action: #selector(pick), keyEquivalent: "").target = self
            menu.addItem(withTitle: String(localized: "Settings…"), action: #selector(settings), keyEquivalent: ",").target = self
            let update = Updater.shared.availableVersion.map { String(localized: "Update to \($0)…") } ?? String(localized: "Check for Updates…")
            menu.addItem(withTitle: update, action: #selector(Updater.checkForUpdates), keyEquivalent: "").target = Updater.shared
            menu.addItem(.separator())
            menu.addItem(withTitle: String(localized: "Quit EyeDrop"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            item?.menu = menu
            item?.button?.performClick(nil)
            item?.menu = nil
            return
        }
        if isPopoverShown { closePopover() } else if !closedByThisClick { showPopover() }
    }

    /// Pressing the icon while the popover is open already closes it, before the button hears of the click. It must not open again then.
    private var closedByThisClick: Bool {
        guard NSApp.currentEvent?.type == .leftMouseUp else { return false }
        let pressed = ProcessInfo.processInfo.systemUptime - CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown)
        return closedAt >= pressed
    }

    @objc private func pick() { PickerController.shared.beginNext() }
    @objc private func settings() { SettingsWindowController.shared.show() }

    func showPopover() {
        guard let button = testAnchor ?? item?.button else { FloatingHistoryPanel.shared.show(); return }
        if popover == nil {
            let p = NSPopover()
            p.behavior = testAnchor == nil ? .transient : .applicationDefined
            p.animates = true
            p.delegate = self
            p.contentViewController = NSHostingController(rootView: HistoryCompactView(onDismiss: { StatusItemController.shared.closePopover() }))
            popover = p
        }
        if testAnchor == nil { NSApp.activate(ignoringOtherApps: true) }
        popover?.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        Screens.shared.check()
    }

    func closePopover() { popover?.performClose(nil) }

    func popoverWillClose(_ notification: Notification) {
        guard let gone = notification.object as? NSPopover, gone === popover else { return }
        closedAt = ProcessInfo.processInfo.systemUptime
        leaving.append(gone)
        popover = nil
    }

    func popoverDidClose(_ notification: Notification) {
        guard let gone = notification.object as? NSPopover else { return }
        gone.contentViewController = nil   // nothing stays alive in the background
        leaving.removeAll { $0 === gone }
    }
}

/// History as a small floating window (used when the menu bar icon is hidden).
@MainActor
final class FloatingHistoryPanel: NSObject, NSWindowDelegate {
    static let shared = FloatingHistoryPanel()
    private var panel: NSPanel?
    var isVisible: Bool { panel?.isVisible == true }
    var window: NSWindow? { panel }

    func show() {
        if panel == nil {
            let p = CompactPanel(rootView: HistoryCompactView(floating: true, onDismiss: { FloatingHistoryPanel.shared.close() }))
            p.isFloatingPanel = true
            p.level = .floating
            p.hidesOnDeactivate = false
            p.isReleasedWhenClosed = false
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.delegate = self
            p.layoutIfNeeded()
            // Open next to the mouse, kept on screen.
            let m = NSEvent.mouseLocation
            let screen = NSScreen.screens.first { NSMouseInRect(m, $0.frame, false) } ?? NSScreen.main!
            var origin = NSPoint(x: m.x + 16, y: m.y - p.frame.height / 2)
            let v = screen.visibleFrame
            origin.x = min(max(origin.x, v.minX + 8), v.maxX - p.frame.width - 8)
            origin.y = min(max(origin.y, v.minY + 8), v.maxY - p.frame.height - 8)
            p.setFrameOrigin(origin)
            panel = p
        }
        panel?.present()
        Screens.shared.check()
        // SwiftUI settles the final size a moment later; keep the whole window on screen.
        DispatchQueue.main.async { self.keepOnScreen() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.keepOnScreen() }
    }

    private func keepOnScreen() {
        guard let p = panel else { return }
        let screen = p.screen ?? NSScreen.main!
        let v = screen.visibleFrame
        var f = p.frame
        f.origin.x = min(max(f.origin.x, v.minX + 8), v.maxX - f.width - 8)
        f.origin.y = min(max(f.origin.y, v.minY + 8), v.maxY - f.height - 8)
        if f != p.frame { p.setFrame(f, display: true) }
    }

    func close() { panel?.performClose(nil) }

    func windowWillClose(_ notification: Notification) {
        panel?.contentViewController = nil
        panel = nil
    }
}

// MARK: - Shared helpers

@MainActor
enum ColorActions {
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        if Settings.shared.playSound { SoundPlayer.play(Settings.shared.copySound, volume: 0.35) }
    }

    /// The formats offered for a color: the four configured ones first, then every other format.
    static func formats() -> [FormatID] {
        let s = Settings.shared
        var list: [FormatID] = [s.primaryFormat.resolved]
        for f in [s.optionFormat, s.commandFormat, s.controlFormat].compactMap({ $0?.resolved }) where !list.contains(f) { list.append(f) }
        for f in FormatID.all where !list.contains(f) { list.append(f) }
        return list
    }

    static func parseHex(_ text: String) -> (Double, Double, Double)? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("#") { t.removeFirst() }
        if t.count == 3 { t = t.map { "\($0)\($0)" }.joined() }
        guard t.count == 6, let v = UInt32(t, radix: 16) else { return nil }
        return (Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }
}

extension PickedColor {
    var swiftUIColor: Color { Color(nsColor: nsColor) }
    var readableText: Color { readableTextIsDark ? .black.opacity(0.85) : .white }
}

extension HistoryEntry {
    /// Cheap to draw: straight from the stored (extended) sRGB values, no ColorSync round-trip.
    var fill: Color { Color(nsColor: nsColor) }
    var isLight: Bool {
        let c = (min(max(r, 0), 1), min(max(g, 0), 1), min(max(b, 0), 1))
        let L = Contrast.luminance(c)
        return (L + 0.05) / 0.05 > 1.05 / (L + 0.05)
    }
    var hex: String {
        func v(_ x: Double) -> Int { Int((min(max(x, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", v(r), v(g), v(b))
    }
}

/// A color tile used across the history UI.
struct Swatch: View {
    let entry: HistoryEntry
    var size: CGFloat = 44
    var radius: CGFloat = 10
    var selected = false
    var onSelect: () -> Void = {}
    /// Shows a remove button in the top-right corner on hover.
    var onDelete: (() -> Void)? = nil
    @ViewState private var hovering = false
    @StateObject private var flash = CopyFlash()

    var body: some View {
        let ink: Color = entry.isLight ? .black.opacity(0.75) : .white
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(entry.fill)
            .frame(width: size, height: size)
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
            .overlay(alignment: .bottomTrailing) {
                if entry.pinned {
                    Image(systemName: "pin.fill").font(.system(size: max(8, size * 0.18), weight: .semibold))
                        .foregroundStyle(ink.opacity(0.85))
                        .padding(size * 0.1)
                }
            }
            .padding(3)
            .overlay(RoundedRectangle(cornerRadius: radius + 3, style: .continuous)
                .strokeBorder(Color.primary.opacity(selected ? 0.85 : 0), lineWidth: 2))
            .overlay {
                if flash.copied {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: size * 0.42, weight: .semibold))
                        .foregroundStyle(ink)
                        .shadow(color: .black.opacity(0.25), radius: 2)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
            }
            .overlay(alignment: .topTrailing) {
                if hovering, let onDelete {
                    Button(action: onDelete) {
                        Image(systemName: "xmark")
                            .font(.system(size: max(7, size * 0.16), weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: max(14, size * 0.34), height: max(14, size * 0.34))
                            .background(Circle().fill(Color.black.opacity(0.7)))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                    .offset(x: 4, y: -4)
                    .help("Remove")
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
                }
            }
            .scaleEffect(flash.copied ? 0.92 : hovering ? 1.05 : 1)
            .shadow(color: .black.opacity(hovering ? 0.25 : 0.1), radius: hovering ? 5 : 2, y: hovering ? 2 : 1)
            .animation(.snappy(duration: 0.15), value: hovering)
            .animation(.spring(response: 0.25, dampingFraction: 0.55), value: flash.copied)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            // Single click acts at once; a double click additionally copies.
            .onTapGesture { onSelect() }
            .simultaneousGesture(TapGesture(count: 2).onEnded {
                ColorActions.copy(entry.copied)
                flash.trigger()
            })
            .help(entry.hex)
    }
}

/// Large color card: the color itself, with its name and value on top (always readable).
struct ColorHero: View {
    let color: PickedColor
    var height: CGFloat = 120
    var trailing: AnyView? = nil

    var body: some View {
        let fg = color.readableText
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(color.swiftUIColor)
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(LinearGradient(colors: [.white.opacity(0.10), .clear], startPoint: .top, endPoint: .center))
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(color.displayName).font(.system(size: height > 100 ? 20 : 15, weight: .semibold))
                    Text(Settings.shared.primaryFormat.resolved.string(color))
                        .font(.system(size: height > 100 ? 13 : 12, weight: .medium, design: .monospaced))
                        .opacity(0.8)
                        .textSelection(.enabled)
                }
                Spacer()
                if let trailing { trailing }
            }
            .foregroundStyle(fg)
            .padding(14)
        }
        .frame(height: height)
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
    }
}

/// A round button that sits on top of a color (readable on any color).
struct OnColorButton: View {
    let symbol: String
    let help: String
    let color: PickedColor
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                .frame(width: 28, height: 28)
                .background(Circle().fill(color.readableTextIsDark ? Color.black.opacity(0.12) : Color.white.opacity(0.2)))
        }
        .buttonStyle(.plain)
        .foregroundStyle(color.readableText)
        .help(help)
    }
}

/// Copy icon that turns into a green checkmark with a little bounce.
struct CopyFeedbackIcon: View {
    let copied: Bool
    var size: CGFloat = 13
    var idleColor: Color = .secondary

    var body: some View {
        Image(systemName: copied ? "checkmark" : "doc.on.doc")
            .font(.system(size: size, weight: copied ? .bold : .regular))
            .foregroundStyle(copied ? Color.green : idleColor)
            .contentTransition(.symbolEffect(.replace))
            .symbolEffect(.bounce, value: copied)
            .frame(width: size + 6, height: size + 6)
    }
}

/// Holds the "just copied" flag and resets it after a moment.
final class CopyFlash: ObservableObject {
    @Published private(set) var copied = false
    private var reset: DispatchWorkItem?

    func trigger() {
        reset?.cancel()
        withAnimation(.snappy(duration: 0.25)) { copied = true }
        let work = DispatchWorkItem { [weak self] in withAnimation(.easeOut(duration: 0.3)) { self?.copied = false } }
        reset = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }
}

/// Copy button for use on top of a color: pops, flashes, and says "Copied".
struct OnColorCopyButton: View {
    let text: () -> String
    let color: PickedColor
    @StateObject private var flash = CopyFlash()

    var body: some View {
        Button {
            ColorActions.copy(text())
            flash.trigger()
        } label: {
            Image(systemName: flash.copied ? "checkmark" : "doc.on.doc")
                .font(.system(size: 12, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: flash.copied)
                .frame(width: 28, height: 28)
                .background(Circle().fill(color.readableTextIsDark ? Color.black.opacity(flash.copied ? 0.22 : 0.12)
                                                                   : Color.white.opacity(flash.copied ? 0.34 : 0.2)))
        }
        .buttonStyle(.plain)
        .foregroundStyle(color.readableText)
        .help("Copy")
    }
}

/// One format and its value, with a copy button that confirms. A row on a card.
struct FormatValueRow: View {
    let format: FormatID
    let color: PickedColor
    @StateObject private var flash = CopyFlash()

    var body: some View {
        let value = format.string(color)
        HStack(spacing: 10) {
            Text(format.title).lineLimit(1).truncationMode(.middle).frame(width: 152, alignment: .leading)
            Text(value).font(.system(.callout, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                .textSelection(.enabled)
            Spacer(minLength: 0)
            if flash.copied {
                Text("Copied").font(.caption.weight(.semibold)).foregroundStyle(.green).fixedSize()
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            Button {
                ColorActions.copy(value)
                flash.trigger()
            } label: {
                CopyFeedbackIcon(copied: flash.copied)
            }
            .buttonStyle(.borderless)
            .help("Copy").accessibilityLabel("Copy")
        }
    }
}

struct EmptyHistory: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "eyedropper.halffull").font(.system(size: 30)).foregroundStyle(.tertiary)
            Text("No colors yet").font(.headline)
            Text("Colors you pick show up here.").font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }
}

struct HistoryContextMenu: View {
    let entry: HistoryEntry
    var body: some View {
        Button("Copy \(entry.copied)") { ColorActions.copy(entry.copied) }
        Menu("Copy As") {
            ForEach(FormatID.all, id: \.self) { f in
                Button(f.title) { ColorActions.copy(f.string(entry.color)) }
            }
        }
        Divider()
        Button("Use as Text Color") { ContrastModel.shared.set(.text, entry.color); HistoryNavigation.shared.tab = .contrast }
        Button("Use as Background") { ContrastModel.shared.set(.background, entry.color); HistoryNavigation.shared.tab = .contrast }
        Divider()
        Button(entry.pinned ? String(localized: "Unpin") : String(localized: "Pin")) { HistoryStore.shared.togglePin(entry.id) }
        Button("Delete", role: .destructive) { HistoryStore.shared.remove(entry.id) }
    }
}

// MARK: - Contrast checker

struct ContrastView: View {
    var onPick: () -> Void = {}
    @ObservedObject private var model = ContrastModel.shared

    var body: some View {
        let ratio = model.ratio
        let lc = model.apca
        VStack(spacing: 14) {
            VStack(spacing: 14) {
                // Side by side if there's room.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .bottom, spacing: 8) { text; swap.padding(.bottom, 6); background }
                    VStack(alignment: .leading, spacing: 10) { text; background; swap }
                }
                // Live preview
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "Aa").font(.system(size: 44, weight: .semibold))
                    Text("The quick brown fox jumps over the lazy dog.").font(.system(size: 14))
                    Text("Small print, 11 pt").font(.system(size: 11))
                }
                .foregroundStyle(model.textColor.swiftUIColor)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(model.backgroundColor.swiftUIColor, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
            }
            .padding(PartStyle.inset).partCard()

            HStack(alignment: .top, spacing: 14) {
                score("WCAG 2", String(format: "%.2f : 1", ratio)) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), alignment: .leading)], alignment: .leading, spacing: 4) {
                        ForEach(Contrast.wcagRatings(ratio), id: \.label) { r in
                            Label(r.label, systemImage: r.passes ? "checkmark.circle.fill" : "xmark.circle.fill").font(.partSmall)
                                .foregroundStyle(r.passes ? Color.green : Color.red)
                                .accessibilityLabel(r.spoken)
                        }
                    }
                }
                score("APCA", String(format: "Lc %.1f", lc)) {
                    Text(Contrast.apcaUse(lc)).font(.partSmall).fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(abs(lc) >= 60 ? Color.green : abs(lc) >= 45 ? Color.orange : Color.red)
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            Button {
                onPick()
                PickerController.shared.beginNext(mode: .contrastPair)
            } label: {
                Label("Pick text and background", systemImage: "eyedropper.full").frame(maxWidth: .infinity)
            }
            .controlSize(.large)
        }
    }

    private var text: some View { ContrastWell(title: String(localized: "Text"), slot: .text, onPick: onPick) }
    private var background: some View { ContrastWell(title: String(localized: "Background"), slot: .background, onPick: onPick) }
    private var swap: some View {
        Button { withAnimation(.snappy(duration: 0.2)) { model.swap() } } label: { Image(systemName: "arrow.left.arrow.right") }
            .buttonStyle(.borderless).help("Swap").accessibilityLabel("Swap")
    }
    private func score(_ title: String, _ value: String, @ViewBuilder _ more: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.partSmall).foregroundStyle(.secondary)
            Text(value).font(.system(size: 26, weight: .semibold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            more()
        }
        .padding(PartStyle.inset).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).partCard()
    }
}

struct ContrastWell: View {
    let title: String
    let slot: ContrastModel.Slot
    /// In the floating window: one soft field instead of a bordered one.
    var compact = false
    var onPick: () -> Void
    @ObservedObject private var model = ContrastModel.shared
    @ObservedObject private var store = HistoryStore.shared
    @ViewState private var draft = ""

    var body: some View {
        let color = slot == .text ? model.textColor : model.backgroundColor
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 7, style: .continuous).fill(color.swiftUIColor)
                    .frame(width: compact ? 22 : 30, height: compact ? 22 : 30)
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.primary.opacity(0.15)))
                Group {
                    if compact { TextField(text: $draft, prompt: Text(verbatim: "#000000")) { Text(title) }.textFieldStyle(.plain) } else { TextField(text: $draft, prompt: Text(verbatim: "#000000")) { Text(title) }.textFieldStyle(.roundedBorder).frame(minWidth: 70) }
                }
                .font(.system(.callout, design: .monospaced))
                .onSubmit { apply() }
                Menu {
                    Button {
                        onPick()
                        PickerController.shared.beginNext(mode: .contrastSlot(slot))
                    } label: { Label("Pick from Screen", systemImage: "eyedropper") }
                    if !store.entries.isEmpty {
                        Divider()
                        ForEach(store.entries.prefix(12)) { e in
                            Button("\(ColorFormat.hex.string(e.color))  \(e.color.displayName)") { model.set(slot, e.color) }
                        }
                    }
                } label: { Image(systemName: "eyedropper") }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Pick or choose from history")
            }
            .padding(compact ? 5 : 0)
            .background { if compact { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.primary.opacity(0.07)) } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { draft = ColorFormat.hex.string(color, lowercaseHex: false) }
        .onChange(of: ColorFormat.hex.string(color, lowercaseHex: false)) { _, v in draft = v }
    }

    private func apply() {
        if let c = ColorActions.parseHex(draft) { model.set(slot, .fromSRGB(c)) }
        draft = ColorFormat.hex.string(slot == .text ? model.textColor : model.backgroundColor, lowercaseHex: false)
    }
}

// MARK: - Settings: History page

/// The swatches of both history pages, on one card.
private struct SwatchGrid: View {
    let entries: [HistoryEntry]
    @ObservedObject private var store = HistoryStore.shared

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 58, maximum: 64), spacing: 8)], spacing: 8) {
            ForEach(entries) { e in
                Swatch(entry: e, size: 52, radius: 12, selected: e.id == store.selected?.id,
                       onSelect: { store.selection = e.id },
                       onDelete: { withAnimation(.snappy(duration: 0.2)) { store.remove(e.id) } })
                    .contextMenu { HistoryContextMenu(entry: e) }
            }
        }
        .padding(12).partCard()
    }

    /// How many the grid puts into a row: 58 pt each, 8 between them, 12 at both sides.
    static func columns(in width: CGFloat) -> Int { width > 0 ? max(1, Int((width - 24 + 8) / 66)) : 8 }
}

/// How many colors there are, all or only pinned ones, and clearing them.
private struct HistoryControls: View {
    @Binding var pinnedOnly: Bool
    @ObservedObject private var store = HistoryStore.shared
    @ViewState private var confirmClear = false

    var body: some View {
        // Side by side if there's room.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { count; Spacer(minLength: 12); choice; clear }
            VStack(alignment: .leading, spacing: 8) { count; HStack(spacing: 8) { choice; clear } }
        }
        .padding(.leading, PartStyle.inset)
    }
    private var count: some View {
        HStack(spacing: 8) {
            Text("Colors").font(.headline).accessibilityAddTraits(.isHeader)
            Text(verbatim: "\(pinnedOnly ? store.entries.filter(\.pinned).count : store.entries.count)").foregroundStyle(.secondary).monospacedDigit()
        }
        .fixedSize()
    }
    private var choice: some View {
        Picker("Colors", selection: $pinnedOnly) {
            Text("All").tag(false)
            Text("Pinned").tag(true)
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize()
    }
    private var clear: some View {
        Button("Clear…") { confirmClear = true }.fixedSize()
            .disabled(store.entries.allSatisfy(\.pinned))
            .confirmationDialog("Clear history?", isPresented: $confirmClear) {
                Button("Clear History", role: .destructive) { store.clearUnpinned() }
            } message: { Text("Pinned colors are kept.") }
    }
}

struct HistoryPage: View {
    @ObservedObject private var store = HistoryStore.shared
    @ObservedObject private var s = Settings.shared
    @ViewState private var pinnedOnly = false
    @ViewState private var width: CGFloat = 0
    @EnvironmentObject private var nav: PartNav
    /// More than this, and the rest is on a page of its own.
    private static let rows = 3

    var body: some View {
        let entries = pinnedOnly ? store.entries.filter(\.pinned) : store.entries
        let room = SwatchGrid.columns(in: width) * Self.rows
        PartPage("History") {
            if let entry = store.selected { hero(entry) }
            VStack(alignment: .leading, spacing: 10) {
                HistoryControls(pinnedOnly: $pinnedOnly).partSpot("colors")
                if entries.isEmpty { EmptyHistory().partCard() } else {
                    SwatchGrid(entries: Array(entries.prefix(room))).onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                    HStack(alignment: .firstTextBaseline) {
                        Text("Click to inspect, double-click to copy, point at one to remove it, right-click for more.").font(.partSmall).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 12)
                        if entries.count > room { Button("Show All \(entries.count)") { nav.open("history/all") }.fixedSize() }
                    }
                    .padding(.leading, PartStyle.inset)
                }
            }
            if let entry = store.selected { details(entry) }
            PartCard("Options") {
                Toggle("Save picked colors", isOn: $s.saveHistory).partSpot("saveHistory")
                PartPicker("Keep colors for", note: "Pinned colors stay until you remove them.", selection: $s.historyDays) {
                    Text("7 days").tag(7)
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                    Text("1 year").tag(365)
                    Divider()
                    Text("Forever").tag(0)
                }
                .disabled(!s.saveHistory).partSpot("keepFor")
            }
        }
    }

    private func hero(_ entry: HistoryEntry) -> some View {
        let color = entry.color
        return ColorHero(color: color, height: 140, trailing: AnyView(HStack(spacing: 8) {
            OnColorButton(symbol: entry.pinned ? "pin.slash" : "pin", help: entry.pinned ? String(localized: "Unpin") : String(localized: "Pin"), color: color) { store.togglePin(entry.id) }
            OnColorCopyButton(text: { Settings.shared.primaryFormat.resolved.string(color) }, color: color)
            OnColorButton(symbol: "trash", help: String(localized: "Delete"), color: color) { store.remove(entry.id) }
        }))
    }

    @ViewBuilder private func details(_ entry: HistoryEntry) -> some View {
        let color = entry.color
        PartCard("Details") {
            LabeledContent("Picked", value: PartDate.recent(entry.date))
            contrast(color, on: (1, 1, 1), "On white")
            contrast(color, on: (0, 0, 0), "On black")
        }
        PartCard("In every format") {
            ForEach(ColorActions.formats(), id: \.self) { FormatValueRow(format: $0, color: color) }
        }
    }

    private func contrast(_ c: PickedColor, on bg: (Double, Double, Double), _ title: LocalizedStringKey) -> some View {
        let ratio = Contrast.wcag(c.srgb, bg)
        let pass = ratio >= 4.5 ? "AA" : ratio >= 3 ? String(localized: "AA Large") : String(localized: "Fails")
        return LabeledContent {
            Text(verbatim: String(format: "%.1f : 1 · %@", ratio, pass)).monospacedDigit()
        } label: {
            HStack(spacing: 10) {
                Text(verbatim: "Aa").font(.system(size: 13, weight: .semibold)).foregroundStyle(c.swiftUIColor).frame(width: 30, height: 26)
                    .background(Color(.sRGB, red: bg.0, green: bg.1, blue: bg.2), in: .rect(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
                    .accessibilityHidden(true)
                Text(title)
            }
        }
    }
}

/// Everything there is, by when it was picked.
struct AllColorsPage: View {
    @ObservedObject private var store = HistoryStore.shared
    @ViewState private var pinnedOnly = false

    var body: some View {
        let groups = HistoryGroup.make(pinnedOnly ? store.entries.filter(\.pinned) : store.entries)
        PartPage("All Colors") {
            HistoryControls(pinnedOnly: $pinnedOnly)
            if groups.isEmpty { EmptyHistory().partCard() }
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 8) {
                    Text(group.title).font(.headline).padding(.leading, PartStyle.inset).accessibilityAddTraits(.isHeader)
                    SwatchGrid(entries: group.entries)
                }
            }
            Text("Double-click to copy, right-click for more. Click one and go back to see it in every format.")
                .font(.partSmall).foregroundStyle(.secondary).padding(.horizontal, PartStyle.inset)
        }
    }
}

/// The colors on the page with all of them, by when they were picked.
struct HistoryGroup: Identifiable {
    enum Span: Int { case today, yesterday, week, month, older }
    let id: Span
    var entries: [HistoryEntry]
    var title: String {
        switch id {
        case .today: String(localized: "Today")
        case .yesterday: String(localized: "Yesterday")
        case .week: String(localized: "Last 7 Days")
        case .month: String(localized: "Last 30 Days")
        case .older: String(localized: "Older")
        }
    }

    static func make(_ all: [HistoryEntry], now: Date = Date(), calendar: Calendar = .current) -> [HistoryGroup] {
        var groups: [HistoryGroup] = []
        for e in all {
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: e.date), to: calendar.startOfDay(for: now)).day ?? 0
            let span: Span = days <= 0 ? .today : days == 1 ? .yesterday : days < 7 ? .week : days < 30 ? .month : .older
            if let i = groups.firstIndex(where: { $0.id == span }) { groups[i].entries.append(e) } else { groups.append(HistoryGroup(id: span, entries: [e])) }
        }
        return groups
    }
}

// MARK: - Settings: Contrast page

struct ContrastPage: View {
    var body: some View {
        PartPage("Contrast") {
            ContrastView(onPick: { SettingsWindowController.shared.currentWindow?.orderOut(nil) })
            Text("WCAG 2 is the current legal standard. APCA is the newer, perception-based method planned for WCAG 3; Lc 75 suits body text, 60 content text, 45 large text.")
                .font(.partSmall).foregroundStyle(.secondary).padding(.horizontal, PartStyle.inset)
        }
    }
}
