import AppKit
import Combine

@main
enum EyeDropMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMainMenu()

        HotKeyManager.shared.install { action in
            switch action {
            case .pick: PickerController.shared.toggle()
            case .history: HistoryPresenter.toggle()
            case .compare:
                if PickerController.shared.isActive { PickerController.shared.cancel() } else { PickerController.shared.begin(mode: .compare) }
            case .contrastPair:
                if PickerController.shared.isActive { PickerController.shared.cancel() } else { PickerController.shared.begin(mode: .contrastPair) }
            }
        }
        Settings.shared.$shortcut.sink { HotKeyManager.shared.register($0, for: .pick) }.store(in: &cancellables)
        Settings.shared.$historyShortcut.sink { HotKeyManager.shared.register($0, for: .history) }.store(in: &cancellables)
        Settings.shared.$compareShortcut.sink { HotKeyManager.shared.register($0, for: .compare) }.store(in: &cancellables)
        Settings.shared.$contrastShortcut.sink { HotKeyManager.shared.register($0, for: .contrastPair) }.store(in: &cancellables)
        Settings.shared.$showMenuBarIcon
            .sink { StatusItemController.shared.setVisible($0) }
            .store(in: &cancellables)

        Updater.shared.start()

        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--selftest") {
            SelfTest.run(reportPath: i + 1 < args.count ? args[i + 1] : "/dev/stdout")
            return
        }
        if let i = args.firstIndex(of: "--flow-tests"), i + 1 < args.count {
            FlowTests.run(path: args[i + 1])
            return
        }
        if let i = args.firstIndex(of: "--unit-tests"), i + 1 < args.count {
            UnitTests.run(path: args[i + 1])
            return
        }
        if let i = args.firstIndex(of: "--snapshot-app"), i + 2 < args.count {
            AppWindowSnapshot.run(app: args[i + 1], path: args[i + 2])
            return
        }
        if let i = args.firstIndex(of: "--test-arrows"), i + 1 < args.count {
            ArrowTest.run(path: args[i + 1])
            return
        }
        if let i = args.firstIndex(of: "--test-pick"), i + 1 < args.count {
            PickFlowTest.run(path: args[i + 1])
            return
        }
        if let i = args.firstIndex(of: "--render-loupe"), i + 5 < args.count {
            LoupeRender.run(source: args[i + 1], cx: Int(args[i + 2]) ?? 0, cy: Int(args[i + 3]) ?? 0, pixels: Int(args[i + 4]) ?? 21, path: args[i + 5])
            return
        }
        if let i = args.firstIndex(of: "--snapshot-pill"), i + 1 < args.count {
            PillSnapshot.run(path: args[i + 1])
            return
        }
        if let i = args.firstIndex(of: "--snapshot-loupe"), i + 1 < args.count {
            LoupeSnapshot.run(path: args[i + 1])
            return
        }
        if let i = args.firstIndex(of: "--snapshot-settings"), i + 1 < args.count {
            SettingsSnapshot.run(dir: args[i + 1], collapsed: true)
            return
        }
        if CommandLine.arguments.contains("--pick") {
            PickerController.shared.begin()
        } else if !Settings.shared.hasLaunchedBefore || CommandLine.arguments.contains("--settings") {
            Settings.shared.hasLaunchedBefore = true
            SettingsWindowController.shared.show()
        }
    }

    /// Opening the app again while it's already running (Finder, Spotlight, `open`) shows Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if PickerController.shared.isActive { PickerController.shared.cancel() }
        SettingsWindowController.shared.show()
        return false
    }

    /// eyedrop://pick, eyedrop://history, eyedrop://contrast, eyedrop://pick-contrast, eyedrop://settings
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme?.lowercased() == "eyedrop" {
            switch (url.host ?? url.path).lowercased() {
            case "pick": PickerController.shared.begin()
            case "history": HistoryPresenter.show(tab: .recent)
            case "contrast": HistoryPresenter.show(tab: .contrast)
            case "pick-contrast": PickerController.shared.begin(mode: .contrastPair)
            case "compare": PickerController.shared.begin(mode: .compare)
            case "settings": SettingsWindowController.shared.show()
            default: break
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        if PickerController.shared.isActive { PickerController.shared.cancel() }
    }

    // MARK: Menus

    private func buildMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About EyeDrop", action: #selector(showAbout), keyEquivalent: "")
        appMenu.addItem(withTitle: "Check for Updates…", action: #selector(Updater.checkForUpdates), keyEquivalent: "").target = Updater.shared
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit EyeDrop", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let editItem = NSMenuItem()
        main.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit

        let windowItem = NSMenuItem()
        main.addItem(windowItem)
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = window

        NSApp.mainMenu = main
    }

    @objc func showAbout() { SettingsWindowController.shared.show(section: .about) }
    @objc func showSettings() { SettingsWindowController.shared.show() }
    @objc func pickColor() {
        // Let the menu finish closing first.
        DispatchQueue.main.async { PickerController.shared.begin() }
    }
}
