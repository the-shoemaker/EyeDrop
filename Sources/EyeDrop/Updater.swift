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

    /// Sparkle is at work, or its window is open.
    @Published private(set) var isChecking = false
    @Published private(set) var lastChecked: Date?
    /// Set when a scheduled check found an update that waits in the menu bar menu instead of opening a window.
    @Published private(set) var availableVersion: String? {
        didSet { SettingsWindowController.shared.nav.dots = availableVersion == nil ? [] : ["about"] }   // the dot next to About
    }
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
                DispatchQueue.main.async { self?.isChecking = !u.canCheckForUpdates }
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

/// The version history, from the `release-notes` folder bundled with the app.
typealias Release = PartApp.Release

extension PartApp.Release {
    /// EYEDROP_NOTES shows other notes in test runs, to see how the pages look with many versions.
    static let all: [Release] = load(from: UserDefaults.testSuite == nil ? bundled : ProcessInfo.processInfo.environment["EYEDROP_NOTES"].map { URL(fileURLWithPath: $0) } ?? bundled)
    private static let bundled = Bundle.main.resourceURL?.appendingPathComponent("ReleaseNotes")

    /// Newest first. `releases.txt` has a line per version (`1.0.0 2026-12-28T17:59 Headline`, Swiss time), `<version>.md` its notes:
    /// bullets under `### New`, `### Better` and `### Fixed`. The same files in the folder `de` are the German ones;
    /// a version that isn't there stays English.
    static func load(from dir: URL?, language: String = AppScreenWords.language) -> [Release] {
        guard let dir else { return [] }
        func lines(_ file: String, in folder: URL) -> [String]? {
            (try? String(contentsOf: folder.appendingPathComponent(file), encoding: .utf8))?.split(separator: "\n").map(String.init)
        }
        func headlines(in folder: URL) -> [String: (day: String, headline: String)] {
            Dictionary((lines("releases.txt", in: folder) ?? []).compactMap { line in
                let parts = line.split(separator: " ", maxSplits: 2).map(String.init)
                return parts.count == 3 ? (parts[0], (parts[1], parts[2])) : nil
            }) { first, _ in first }
        }
        let own = dir.appendingPathComponent(language), translated = headlines(in: own)
        return headlines(in: dir).compactMap { version, line -> Release? in
            guard let text = (translated[version] == nil ? nil : lines(version + ".md", in: own)) ?? lines(version + ".md", in: dir) else { return nil }
            var notes: [String: [String]] = [:], group = ""
            for line in text {
                if line.hasPrefix("### ") { group = String(line.dropFirst(4)) } else if line.hasPrefix("- ") { notes[group, default: []].append(String(line.dropFirst(2))) }
            }
            return Release(version, day: line.day, headline: translated[version]?.headline ?? line.headline, new: notes["New"] ?? [], better: notes["Better"] ?? [], fixed: notes["Fixed"] ?? [])
        }
        .sorted { $0.version.compare($1.version, options: .numeric) == .orderedDescending }
    }
}
