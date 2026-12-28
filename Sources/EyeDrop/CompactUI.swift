import AppKit
import SwiftUI

private typealias ViewState<Value> = SwiftUI.State<Value>

/// The floating window and the menu bar popover. The color fills the whole top, with the controls on it.
struct HistoryCompactView: View {
    /// The floating window has no title bar, so it draws its own background and close button.
    var floating = false
    var onDismiss: () -> Void = {}
    @ObservedObject private var store = HistoryStore.shared
    @ObservedObject private var nav = HistoryNavigation.shared
    @ObservedObject private var contrast = ContrastModel.shared

    var body: some View {
        VStack(spacing: 0) {
            switch nav.tab {
            case .recent:
                if let entry = store.selected { recent(entry) } else {
                    CompactHeader(ink: .primary, floating: floating, onDismiss: onDismiss)
                    EmptyHistory().padding(.bottom, 20)
                }
            case .contrast: checker
            }
        }
        .frame(width: 340)
        .background { if floating { PanelMaterial() } }
    }

    // MARK: Recent

    @ViewBuilder private func recent(_ entry: HistoryEntry) -> some View {
        let color = entry.color, ink = color.readableText
        VStack(alignment: .leading, spacing: 0) {
            CompactHeader(ink: ink, floating: floating, onDismiss: onDismiss)
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(color.displayName).font(.system(size: 24, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                    Text(Settings.shared.primaryFormat.resolved.string(color)).font(.system(size: 13, weight: .medium, design: .monospaced))
                        .lineLimit(1).truncationMode(.middle).opacity(0.75)
                }
                Spacer(minLength: 0)
                InkButton(symbol: entry.pinned ? "pin.fill" : "pin", ink: ink, help: entry.pinned ? String(localized: "Unpin") : String(localized: "Pin")) { store.togglePin(entry.id) }
            }
            .foregroundStyle(ink)
            .padding(.horizontal, 16).padding(.bottom, 14)
        }
        .frame(height: 168)
        .background { TopColor(color: color.swiftUIColor) }
        .animation(.easeOut(duration: 0.18), value: entry.id)

        VStack(spacing: 1) {
            ForEach(ColorActions.formats().prefix(4), id: \.self) { CompactValueRow(title: $0.title, value: $0.string(color)) }
        }
        .padding(.horizontal, 8).padding(.top, 8)

        PartFadingScroll {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 8), spacing: 4) {
                ForEach(store.entries.prefix(64)) { e in
                    Swatch(entry: e, size: 28, radius: 9, selected: e.id == entry.id,
                           onSelect: { store.selection = e.id },
                           onDelete: { store.remove(e.id) })
                        .contextMenu { HistoryContextMenu(entry: e) }
                }
            }
            .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 14)
        }
        .frame(height: min(CGFloat((min(store.entries.count, 64) + 7) / 8), 4) * 38 + 20)
    }

    // MARK: Contrast

    @ViewBuilder private var checker: some View {
        let ratio = contrast.ratio, lc = contrast.apca
        VStack(alignment: .leading, spacing: 0) {
            CompactHeader(ink: contrast.backgroundColor.readableText, floating: floating, onDismiss: onDismiss)
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 1) {
                Text("Aa").font(.system(size: 40, weight: .bold))
                Text("The quick brown fox jumps over the lazy dog.").font(.system(size: 13))
            }
            .foregroundStyle(contrast.textColor.swiftUIColor)
            .padding(.horizontal, 16).padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity, alignment: .leading).frame(height: 168)
        .background { TopColor(color: contrast.backgroundColor.swiftUIColor) }

        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .bottom, spacing: 6) {
                ContrastWell(title: String(localized: "Text"), slot: .text, compact: true, onPick: onDismiss)
                Button { withAnimation(.snappy(duration: 0.2)) { contrast.swap() } } label: {
                    Image(systemName: "arrow.left.arrow.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                        .frame(width: 24, height: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Swap").accessibilityLabel("Swap")
                ContrastWell(title: String(localized: "Background"), slot: .background, compact: true, onPick: onDismiss)
            }

            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    score(String(format: "%.2f", ratio), "WCAG 2")
                    HStack(spacing: 4) {
                        ForEach(Contrast.wcagRatings(ratio).filter { !$0.isLarge }, id: \.label) { chip($0.label, $0.passes ? .green : .red, $0.passes) }
                        if ratio < 4.5 { chip(String(localized: "Large"), ratio >= 3 ? .green : .red, ratio >= 3) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 5) {
                    score(String(format: "%.0f", abs(lc)), "APCA")
                    Text(Contrast.apcaUse(lc)).font(.system(size: 11, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(abs(lc) >= 60 ? Color.green : abs(lc) >= 45 ? Color.orange : Color.red)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button {
                onDismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { PickerController.shared.begin(mode: .contrastPair) }
            } label: {
                Label("Pick Both Colors", systemImage: "eyedropper").font(.system(size: 13, weight: .medium))
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .background(.primary.opacity(0.08), in: Capsule()).contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(16)
    }

    private func score(_ value: String, _ title: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(value).font(.system(size: 26, weight: .bold)).monospacedDigit().contentTransition(.numericText())
            Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
        }
    }

    private func chip(_ text: String, _ color: Color, _ passes: Bool) -> some View {
        HStack(spacing: 3) {
            Image(systemName: passes ? "checkmark" : "xmark").font(.system(size: 8, weight: .bold))
            Text(text).font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 7).padding(.vertical, 2.5).background(color.opacity(0.14), in: Capsule())
        .accessibilityElement(children: .ignore).accessibilityLabel(passes ? String(localized: "\(text) passes") : String(localized: "\(text) fails"))
    }
}

/// Tabs on the left, buttons on the right, in whatever ink is readable on the color below.
private struct CompactHeader: View {
    let ink: Color
    let floating: Bool
    let onDismiss: () -> Void
    @ObservedObject private var nav = HistoryNavigation.shared
    @Namespace private var space

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 0) {
                ForEach(HistoryTab.allCases) { tab in
                    Button { withAnimation(.snappy(duration: 0.22)) { nav.tab = tab } } label: {
                        Text(tab.title).font(.system(size: 12, weight: .semibold)).opacity(nav.tab == tab ? 1 : 0.65)
                            .padding(.horizontal, 11).frame(height: 24)
                            .background { if nav.tab == tab { Capsule().fill(ink.opacity(0.16)).matchedGeometryEffect(id: "tab", in: space) } }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(nav.tab == tab ? .isSelected : [])
                }
            }
            .padding(2).background(ink.opacity(0.09), in: Capsule())
            Spacer(minLength: 0)
            InkButton(symbol: "eyedropper", ink: ink, help: String(localized: "Pick a color")) {
                onDismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { PickerController.shared.begin() }
            }
            InkButton(symbol: "gearshape", ink: ink, help: String(localized: "Open in Settings")) {
                onDismiss()
                SettingsWindowController.shared.show(nav.tab == .recent ? "history" : "contrast")
            }
            if floating { InkButton(symbol: "xmark", ink: ink, help: String(localized: "Close (Esc)"), action: onDismiss) }
        }
        .foregroundStyle(ink)
        .padding(12)
    }
}

/// A round button on top of a color.
private struct InkButton: View {
    let symbol: String, ink: Color, help: String
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(ink)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 28, height: 28)
                .background(ink.opacity(hovering ? 0.18 : 0.09), in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .help(help).accessibilityLabel(help)
    }
}

/// Click anywhere on the row to copy the value.
private struct CompactValueRow: View {
    let title: String, value: String
    @StateObject private var flash = CopyFlash()
    @ViewState private var hovering = false

    var body: some View {
        Button { ColorActions.copy(value); flash.trigger() } label: {
            HStack(spacing: 10) {
                Text(title).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).frame(width: 84, alignment: .leading)
                Text(value).font(.system(size: 12.5, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                CopyFeedbackIcon(copied: flash.copied, size: 11).opacity(hovering || flash.copied ? 1 : 0)
            }
            .padding(.horizontal, 8).frame(height: 30)
            .background(.primary.opacity(hovering ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .help("Copy").accessibilityLabel(Text(verbatim: "\(title), \(value)")).accessibilityHint("Copies the value")
    }
}

/// The color itself stays untouched, since it's what people compare against. Only a hairline separates it from the rest.
private struct TopColor: View {
    let color: Color
    var body: some View {
        color.overlay(alignment: .bottom) { Color.primary.opacity(0.08).frame(height: 1) }
    }
}

private struct PanelMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// No title bar, movable by its background, closes with Esc.
final class CompactPanel: NSPanel {
    convenience init(rootView: some View) {
        self.init(contentRect: NSRect(x: 0, y: 0, width: 340, height: 420), styleMask: [.titled, .closable, .fullSizeContentView],
                  backing: .buffered, defer: false)
        title = "EyeDrop"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        isOpaque = false
        backgroundColor = .clear
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { standardWindowButton(b)?.isHidden = true }
        let host = NSHostingController(rootView: rootView)
        host.sizingOptions = [.preferredContentSize]
        host.safeAreaRegions = []   // otherwise the hidden title bar still takes room at the top
        contentViewController = host
    }
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { performClose(sender) }
}
