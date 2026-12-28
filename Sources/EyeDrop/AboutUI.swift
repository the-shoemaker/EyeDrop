import AppKit
import SwiftUI

private typealias ViewState<Value> = SwiftUI.State<Value>

/// The icon, the version, updates, and what every version brought.
struct AboutPane: View {
    static let repository = URL(string: "https://github.com/the-shoemaker/EyeDrop")!
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev" }
    static var build: String { Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "" }

    /// From the file: the running app's own icon image is only sharp at small sizes.
    private static let icon = Bundle.main.image(forResource: "AppIcon") ?? NSApp.applicationIconImage!

    private enum Page: Hashable { case privacy, licenses, releases }
    @ViewState private var path: [Page] = []
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        NavigationStack(path: $path) {
            main.navigationTitle("About").navigationDestination(for: Page.self) { page in
                switch page {
                case .privacy: TextPage(text: Self.privacy, monospaced: false).navigationTitle("Privacy")
                case .licenses: TextPage(text: Self.licenses, monospaced: true).navigationTitle("Acknowledgements")
                case .releases:
                    SoftBarScroll {
                        VStack(spacing: 14) { ForEach(Release.all) { ReleaseCard(release: $0) } }.modifier(AboutColumn())
                    }
                    .navigationTitle("Release Notes")
                }
            }
        }
    }

    private var main: some View {
        SoftBarScroll {
            VStack(spacing: 30) {
                VStack(spacing: 5) {
                    Image(nsImage: Self.icon).resizable().interpolation(.high)
                        .frame(width: 156, height: 156).padding(.bottom, 4)
                        .accessibilityHidden(true)
                    Text("EyeDrop").font(.system(size: 28, weight: .bold)).accessibilityAddTraits(.isHeader)
                    Text("Version \(Self.version)").font(.system(size: 15, weight: .medium)).monospacedDigit()
                        .textSelection(.enabled).help("Build \(Self.build)")
                    if let date = Release.all.first?.date {
                        Text("Released \(date.formatted(date: .long, time: .omitted))").font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)

                VStack(spacing: 14) {
                    updates
                    links
                }

                VStack(alignment: .leading, spacing: 14) {
                    Text("What’s New").font(.system(size: 19, weight: .bold)).accessibilityAddTraits(.isHeader)
                    // Only the newest two here, so the page doesn't grow with every version.
                    ForEach(Release.all.prefix(2)) { ReleaseCard(release: $0) }
                    if Release.all.count > 2 {
                        Button { path.append(.releases) } label: { row("All Release Notes", "clock.arrow.circlepath", "chevron.right") }
                            .buttonStyle(.plain).modifier(AboutCard())
                    }
                }
            }
            .modifier(AboutColumn())
            .background(alignment: .top) { glow }
        }
    }

    private var updates: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 15)).frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(updater.availableVersion.map { "Version \($0) is available" } ?? "Updates").font(.system(size: 14))
                    Text(updater.problem ?? updater.lastChecked.map { "Last checked \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Not checked yet")
                        .font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                Button(updater.availableVersion == nil ? "Check Now" : "Show Update") { updater.checkForUpdates() }
                    .disabled(!updater.canCheck && updater.availableVersion == nil)
            }
            .padding(.horizontal, 14).frame(minHeight: 52)
            divider
            toggle("Check automatically", $updater.automaticallyChecks)
            divider
            toggle("Download and install automatically", $updater.automaticallyDownloads).disabled(!updater.automaticallyChecks)
        }
        .modifier(AboutCard())
    }

    private func toggle(_ title: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) { Text(title).font(.system(size: 14)).frame(maxWidth: .infinity, alignment: .leading) }
            .toggleStyle(.switch).controlSize(.small)
            .padding(.leading, 50).padding(.trailing, 14).frame(minHeight: 42)
    }

    private var links: some View {
        VStack(spacing: 0) {
            Button { path.append(.privacy) } label: { row("Privacy", "hand.raised", "chevron.right") }
            divider
            Button { path.append(.licenses) } label: { row("Acknowledgements", "heart.text.square", "chevron.right") }
            divider
            Link(destination: Self.repository.appendingPathComponent("issues")) { row("Help and Feedback", "questionmark.bubble", "arrow.up.right") }
            divider
            Link(destination: Self.repository) { row("Source Code", "chevron.left.forwardslash.chevron.right", "arrow.up.right") }
            divider
            Button { NSApp.terminate(nil) } label: { row("Quit EyeDrop", "power", nil) }
        }
        .buttonStyle(.plain)
        .modifier(AboutCard())
    }

    private var divider: some View { Divider().padding(.leading, 50) }

    private func row(_ title: String, _ symbol: String, _ end: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 15)).frame(width: 24)
            Text(title).font(.system(size: 14))
            Spacer(minLength: 12)
            if let end { Image(systemName: end).font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary) }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 14).frame(minHeight: 42).contentShape(Rectangle())
    }

    /// The colors of the icon as light behind it: blood on one side, iris on the other.
    private var glow: some View {
        ZStack {
            RadialGradient(colors: [Color(red: 0.80, green: 0.10, blue: 0.15).opacity(0.42), .clear], center: .init(x: 0.40, y: 0.42), startRadius: 0, endRadius: 270)
            RadialGradient(colors: [Color(red: 0.42, green: 0.36, blue: 0.85).opacity(0.34), .clear], center: .init(x: 0.62, y: 0.28), startRadius: 0, endRadius: 250)
        }
        .frame(height: 460)
        .mask { LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom) }
        .padding(.top, -120)
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private static let privacy = """
    EyeDrop has no accounts, no analytics and no tracking.

    It reads the screen only while the loupe is open. The pictures stay in memory and are never saved or sent anywhere.

    Your color history and settings stay on this Mac. You can clear the history or turn it off in Settings.

    The only thing EyeDrop connects to is GitHub, to look for updates and download them. You can turn that off here under Updates.
    """

    private static var licenses: String {
        let text = Bundle.main.url(forResource: "Sparkle", withExtension: "txt", subdirectory: "Licenses")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "License text missing."
        return "Sparkle installs EyeDrop's updates.\nhttps://sparkle-project.org\n\n" + text
    }
}

private struct AboutCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.primary.opacity(0.06)) }
    }
}

private struct ReleaseCard: View {
    let release: Release

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(release.headline).font(.system(size: 17, weight: .semibold))
                    Spacer(minLength: 12)
                    Text(release.version).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                        .padding(.horizontal, 9).padding(.vertical, 3).background(.primary.opacity(0.1), in: Capsule())
                }
                if let date = release.date {
                    Text(date.formatted(date: .long, time: .omitted)).font(.system(size: 12.5)).foregroundStyle(.secondary)
                }
            }
            ForEach(release.groups) { group in
                VStack(alignment: .leading, spacing: 9) {
                    Label(group.title, systemImage: group.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                    ForEach(group.notes, id: \.self) { note in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Circle().fill(.tertiary).frame(width: 4, height: 4).offset(y: -4)
                            Text(note).font(.system(size: 13.5)).lineSpacing(2.5).fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(AboutCard())
    }
}

private struct TextPage: View {
    let text: String, monospaced: Bool
    var body: some View {
        SoftBarScroll {
            Text(text).font(monospaced ? .system(size: 11, design: .monospaced) : .system(size: 14)).lineSpacing(monospaced ? 0 : 3.5)
                .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                .padding(18).modifier(AboutCard()).modifier(AboutColumn())
        }
    }
}

private struct AboutColumn: ViewModifier {
    func body(content: Content) -> some View {
        content.frame(maxWidth: 540).padding(.horizontal, 24).padding(.top, 10).padding(.bottom, 34).frame(maxWidth: .infinity)
    }
}

/// Scrolls under a title bar that is clear at the top of the page and fades in with the first points scrolled.
/// The window's own title bar stays transparent meanwhile (see SettingsWindowController), because it can't fade.
private struct SoftBarScroll<Content: View>: View {
    @ViewBuilder let content: Content
    @ViewState private var scrolled: CGFloat = 0

    var body: some View {
        GeometryReader { outer in
            ScrollView { content.modifier(ReadsScroll(top: outer.frame(in: .global).minY, scrolled: $scrolled)) }
                .modifier(ReadsScrollGeometry(scrolled: $scrolled))
                .overlay(alignment: .top) {
                    Rectangle().fill(.bar)
                        .overlay(alignment: .bottom) { Divider() }
                        .frame(height: outer.safeAreaInsets.top)
                        .offset(y: -outer.safeAreaInsets.top)
                        .opacity(min(max(scrolled / 28, 0), 1))
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
        }
    }
}

private struct ReadsScrollGeometry: ViewModifier {
    @Binding var scrolled: CGFloat
    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in scrolled = y }
        } else { content }
    }
}

/// macOS 14: where the content is, compared with where it starts.
private struct ReadsScroll: ViewModifier {
    let top: CGFloat
    @Binding var scrolled: CGFloat
    func body(content: Content) -> some View {
        if #available(macOS 15, *) { content } else {
            content.background { GeometryReader { g in
                Color.clear.onChange(of: g.frame(in: .global).minY) { _, y in scrolled = top - y }
            } }
        }
    }
}
