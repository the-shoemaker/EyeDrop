import AppKit
import Combine
import Sparkle

extension UserDefaults {
    static let testSuite = ProcessInfo.processInfo.environment["EYEDROP_PREFS_SUITE"]
    /// The app's preferences. EYEDROP_PREFS_SUITE points tests and screenshots at a scratch suite,
    /// so they never touch the user's real settings.
    static let app: UserDefaults = testSuite.flatMap { UserDefaults(suiteName: $0) } ?? .standard
}

/// In-app updates via Sparkle: GitHub releases plus a signed appcast.
@MainActor
final class Updater: NSObject, ObservableObject, @preconcurrency SPUStandardUserDriverDelegate {
    static let shared = Updater()

    @Published private(set) var canCheck = false
    @Published private(set) var lastChecked: Date?
    /// Set when a scheduled check found an update that waits in the menu bar menu instead of opening a window.
    @Published private(set) var availableVersion: String?
    @Published private(set) var problem: String?
    @Published var automaticallyChecks = true { didSet { controller?.updater.automaticallyChecksForUpdates = automaticallyChecks } }
    @Published var automaticallyDownloads = false { didSet { controller?.updater.automaticallyDownloadsUpdates = automaticallyDownloads } }

    private var controller: SPUStandardUpdaterController?
    private var observations: [NSKeyValueObservation] = []

    func start() {
        // Test and screenshot runs never talk to the network.
        guard controller == nil, UserDefaults.testSuite == nil else { return }
        let c = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: self)
        do { try c.updater.start() } catch {
            problem = error.localizedDescription
            return
        }
        automaticallyChecks = c.updater.automaticallyChecksForUpdates
        automaticallyDownloads = c.updater.automaticallyDownloadsUpdates
        controller = c
        observations = [
            c.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] u, _ in
                DispatchQueue.main.async { self?.canCheck = u.canCheckForUpdates }
            },
            c.updater.observe(\.lastUpdateCheckDate, options: [.initial, .new]) { [weak self] u, _ in
                DispatchQueue.main.async { self?.lastChecked = u.lastUpdateCheckDate }
            },
        ]
    }

    @objc func checkForUpdates() {
        NSApp.activate(ignoringOtherApps: true)
        controller?.checkForUpdates(nil)
    }

    // MARK: Gentle reminders

    var supportsGentleScheduledUpdateReminders: Bool { true }

    /// With a menu bar icon, a scheduled update waits in its menu. Without one, Sparkle shows its window in the background.
    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        immediateFocus || !StatusItemController.shared.isVisible
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        if !handleShowingUpdate { availableVersion = update.displayVersionString }
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) { availableVersion = nil }
    func standardUserDriverWillFinishUpdateSession() { availableVersion = nil }
}

/// One entry of the version history, from the `release-notes` folder bundled with the app.
struct Release: Identifiable {
    struct Group: Identifiable {
        let title: String
        var notes: [String]
        var id: String { title }
        var symbol: String {
            switch title {
            case "New": "sparkles"
            case "Better": "wand.and.rays"
            case "Fixed": "checkmark.circle"
            default: "circle"
            }
        }
    }
    let version: String
    let date: Date?
    let headline: String
    let groups: [Group]
    var id: String { version }

    static let all: [Release] = load(from: Bundle.main.resourceURL?.appendingPathComponent("ReleaseNotes"))

    /// Newest first. `releases.txt` has a line per version (`1.0.0 2026-12-28 Headline`), `<version>.md` its notes:
    /// bullets under `### New`, `### Better` and `### Fixed`.
    static func load(from dir: URL?) -> [Release] {
        guard let dir, let index = try? String(contentsOf: dir.appendingPathComponent("releases.txt"), encoding: .utf8) else { return [] }
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        return index.split(separator: "\n").compactMap { line -> Release? in
            let parts = line.split(separator: " ", maxSplits: 2).map(String.init)
            guard parts.count == 3, let text = try? String(contentsOf: dir.appendingPathComponent(parts[0] + ".md"), encoding: .utf8) else { return nil }
            var groups: [Group] = []
            for line in text.split(separator: "\n") {
                if line.hasPrefix("### ") {
                    groups.append(Group(title: String(line.dropFirst(4)), notes: []))
                } else if line.hasPrefix("- "), !groups.isEmpty {
                    groups[groups.count - 1].notes.append(String(line.dropFirst(2)))
                }
            }
            return Release(version: parts[0], date: parser.date(from: parts[1]), headline: parts[2], groups: groups)
        }
        .sorted { $0.version.compare($1.version, options: .numeric) == .orderedDescending }
    }
}
