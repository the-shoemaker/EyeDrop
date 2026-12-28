import AppKit
import SwiftUI

/// What About says about EyeDrop. The page itself comes from Parts.
struct AboutPage: View {
    let page: String
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        PartAbout(Self.app, page: page, updates: PartUpdates(
            available: updater.availableVersion, lastChecked: updater.lastChecked, problem: updater.problem, isChecking: updater.isChecking,
            automatic: $updater.automaticallyChecks, installs: $updater.automaticallyDownloads, check: { updater.checkForUpdates() }))
    }

    private static let repository = URL(string: "https://github.com/the-shoemaker/EyeDrop")!
    private static let app = PartApp(
        name: "EyeDrop",
        // From the file: the running app's own icon image is only sharp at small sizes.
        icon: Image(nsImage: Bundle.main.image(forResource: "AppIcon") ?? NSApp.applicationIconImage),
        // Blood on one side, iris on the other.
        glow: [Color(red: 0.80, green: 0.10, blue: 0.15), Color(red: 0.42, green: 0.36, blue: 0.85)],
        privacy: [
            .init("On your Mac", "EyeDrop has no accounts, no analytics and no tracking."),
            .init("Your screen", "It reads the screen only while the loupe is open. The pictures stay in memory and are never saved or sent anywhere."),
            .init("Your colors", "Your color history and settings stay on this Mac. You can clear the history or turn it off in the settings."),
            .init("What it connects to", "EyeDrop connects to two places. It looks for updates on GitHub and downloads them there. And when you open its window or menu, it looks for notices on nsbmedia.ch, once a day at most. That server receives your IP address and the name of the file, like with any website, and nothing else about you. “Check Automatically” under Updates turns both on or off."),
        ],
        policy: URL(string: "https://nsbmedia.ch/datenschutz/eyedrop"),
        credits: [
            .init("Sparkle", "Finds and installs EyeDrop's updates.", terms: "MIT License", url: URL(string: "https://sparkle-project.org"),
                  licence: Bundle.main.url(forResource: "Sparkle", withExtension: "txt", subdirectory: "Licenses").flatMap { try? String(contentsOf: $0, encoding: .utf8) }),
        ],
        releases: Release.all,
        support: repository.appendingPathComponent("issues"), website: URL(string: "https://nsbmedia.ch/apps/eyedrop"), source: repository)
}
