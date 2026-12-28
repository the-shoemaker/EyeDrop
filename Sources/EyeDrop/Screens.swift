import AppKit
import SwiftUI

/// EyeDrop's texts for the shared welcome, permission, update and news screens (Parts/AppScreens.swift).
@MainActor
enum Screens {
    static let shared = AppScreens(about: about, defaults: .app)

    static let about = AppScreensAbout(
        id: "eyedrop", name: "EyeDrop", icon: Image(nsImage: Bundle.main.image(forResource: "AppIcon") ?? NSApp.applicationIconImage),
        line: String(localized: "Picks any color on your screen, down to the pixel."),
        points: [
            .init("keyboard", String(localized: "Press \(Settings.shared.shortcut?.displayString ?? String(localized: "your shortcut")) in any app"), String(localized: "A loupe opens. Click a pixel, and its color is on your clipboard.")),
            .init("clock.arrow.circlepath", String(localized: "Your colors stay around"), String(localized: "The history shows each one in every format, from HEX to SwiftUI.")),
            .init("circle.lefthalf.filled", String(localized: "Check the contrast"), String(localized: "See whether people can read a text on its background.")),
        ],
        permissions: [screenRecording],
        update: { Updater.shared.checkForUpdates() },
        mayShow: { !PickerController.shared.isActive },
        // Test runs never talk to the network.
        mayFetch: { UserDefaults.testSuite == nil && Updater.shared.automaticallyChecks },
        // The welcome asks new users. The updater must have started before `start(isNewUser:)`, or the answer is lost.
        automaticUpdates: ({ Updater.shared.automaticallyChecks }, { Updater.shared.automaticallyChecks = $0 }))

    static let screenRecording = AppPermission(
        id: "screen-recording", symbol: "rectangle.dashed.badge.record", title: String(localized: "Screen Recording"),
        reason: String(localized: "Lets EyeDrop see the pixels under the loupe. It only looks while the loupe is open."), pane: "Privacy_ScreenCapture",
        status: { Permissions.screenRecording ? .allowed : .notAsked },
        request: { Permissions.requestScreenRecording() })

    static let accessibility = AppPermission.accessibility(reason: String(localized: "Lets EyeDrop paste the color into the app you're in."), isOptional: true)

    private static var askedForPasting = false
    /// Pasting was switched on, but macOS doesn't allow it yet. Asked once per launch, not after every pick.
    static func askForPasting() {
        guard !askedForPasting else { return }
        askedForPasting = true
        shared.ask(for: accessibility) { _ in }
    }
}
