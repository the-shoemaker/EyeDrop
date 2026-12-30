import AppKit
import SwiftUI

/// `EyeDrop --selftest <report path>`: draws known colors on screen, picks them through the real
/// capture + conversion pipeline and reports the error. Used to verify color accuracy.
@MainActor
enum SelfTest {
    static let patches: [(name: String, space: CGColorSpace, rgb: (Double, Double, Double))] = {
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
        return [
            ("sRGB #3B82F6", srgb, (59 / 255, 130 / 255, 246 / 255)),
            ("sRGB #FF0000", srgb, (1, 0, 0)),
            ("sRGB #00FF00", srgb, (0, 1, 0)),
            ("sRGB #1A2B3C", srgb, (26 / 255, 43 / 255, 60 / 255)),
            ("sRGB #F5E6D3", srgb, (245 / 255, 230 / 255, 211 / 255)),
            ("sRGB #808080", srgb, (128 / 255, 128 / 255, 128 / 255)),
            ("sRGB #FFFFFF", srgb, (1, 1, 1)),
            ("sRGB #000000", srgb, (0, 0, 0)),
            ("P3 #FF0000 (outside sRGB)", p3, (1, 0, 0)),
            ("P3 #4C8A3E", p3, (76 / 255, 138 / 255, 62 / 255)),
        ]
    }()

    static var window: NSWindow?
    static let capture = ScreenCaptureManager()

    static func run(reportPath: String) {
        let cell: CGFloat = 60
        guard let screen = NSScreen.main else { exit(2) }
        let size = NSSize(width: cell * CGFloat(patches.count), height: cell)
        let w = NSWindow(contentRect: NSRect(origin: NSPoint(x: screen.frame.midX - size.width / 2, y: screen.frame.midY - size.height / 2), size: size),
                         styleMask: [.borderless], backing: .buffered, defer: false)
        w.level = .screenSaver
        let v = NSView(frame: NSRect(origin: .zero, size: size))
        v.wantsLayer = true
        for (i, p) in patches.enumerated() {
            let l = CALayer()
            l.frame = CGRect(x: CGFloat(i) * cell, y: 0, width: cell, height: cell)
            l.backgroundColor = CGColor(colorSpace: p.space, components: [p.rgb.0, p.rgb.1, p.rgb.2, 1])
            v.layer!.addSublayer(l)
        }
        w.contentView = v
        w.orderFrontRegardless()
        window = w

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            Task { @MainActor in
                var report = ""
                do {
                    try await capture.start(excludingWindowNumbers: [], firstDisplay: screen.displayID) {}
                    try await Task.sleep(nanoseconds: 700_000_000)
                    guard let frame = capture.frame(for: screen.displayID) else { throw NSError(domain: "no frame", code: 1) }
                    let scale = CGFloat(CVPixelBufferGetWidth(frame.buffer)) / screen.frame.width
                    let fmt = CVPixelBufferGetPixelFormatType(frame.buffer)
                    let cs = frame.colorSpace ?? screen.colorSpace!.cgColorSpace!
                    report += "display: \(screen.localizedName) scale \(scale) buffer \(CVPixelBufferGetWidth(frame.buffer))x\(CVPixelBufferGetHeight(frame.buffer))\n"
                    report += "pixel format: \(fmt == kCVPixelFormatType_ARGB2101010LEPacked ? "10-bit l10r" : "8-bit BGRA")\n"
                    report += "frame colorspace attachment: \(frame.colorSpace.map { String(describing: $0.name ?? "unnamed ICC" as CFString) } ?? "none (using NSScreen)")\n"
                    report += "screen profile: \(screen.colorSpace?.localizedName ?? "?")\n\n"
                    var worst = 0
                    for (i, p) in patches.enumerated() {
                        let pt = NSPoint(x: w.frame.minX + (CGFloat(i) + 0.5) * cell, y: w.frame.midY)
                        let px = Int(floor((pt.x - screen.frame.minX) * scale)), py = Int(floor((screen.frame.maxY - pt.y) * scale))
                        let r = FrameReader.read(frame.buffer, cx: px, cy: py, n: 0, sample: 1, colorSpace: cs)
                        let target: OutputColorSpace = p.space.name == CGColorSpace.displayP3 ? .displayP3 : .sRGB
                        let picked = PickedColor(components: r.rgb, source: cs, space: target)
                        let srgbPicked = PickedColor(components: r.rgb, source: cs, space: .sRGB)
                        let exp = (Int((p.rgb.0 * 255).rounded()), Int((p.rgb.1 * 255).rounded()), Int((p.rgb.2 * 255).rounded()))
                        let err = max(abs(picked.r8 - exp.0), abs(picked.g8 - exp.1), abs(picked.b8 - exp.2))
                        worst = max(worst, err)
                        report += String(format: "%-28@ raw %.4f %.4f %.4f → %@ %@  (sRGB: %@%@)  err %d\n",
                                         p.name as NSString, r.rgb.0, r.rgb.1, r.rgb.2, target.title as NSString,
                                         ColorFormat.hex.string(picked, lowercaseHex: false) as NSString,
                                         ColorFormat.hex.string(srgbPicked, lowercaseHex: false) as NSString,
                                         srgbPicked.outOfGamut ? " (out of gamut)" : "", err)
                    }
                    report += "\nWORST ERROR: \(worst) / 255\n"
                } catch {
                    report += "FAILED: \(error)\n"
                }
                try? report.write(toFile: reportPath, atomically: true, encoding: .utf8)
                print(report)
                capture.stop()
                exit(0)
            }
        }
    }
}

import ScreenCaptureKit

/// `EyeDrop --snapshot-screens <dir>`: welcome, permissions, update and news, in a window behind the desktop.
/// The shared code would open a real one in front of everything.
@MainActor
enum ScreensSnapshot {
    static func run(dir: String) {
        if let look = ProcessInfo.processInfo.environment["EYEDROP_LOOK"] { NSApp.appearance = NSAppearance(named: look == "light" ? .aqua : .darkAqua) }
        let json = """
        {"format": 1, "update": {"mac": {"recommended": "9.0.0"}}, "news": [{"id": "test", "platforms": ["mac"], "since": "1.0.0", "from": "2026-01-01", "until": "2099-01-01",
        "title": {"en": "A test", "de": "Ein Test"}, "text": {"en": "Only for this picture.", "de": "Nur für dieses Bild."}}]}
        """
        Task { @MainActor in
            guard let messages = try? JSONDecoder().decode(AppMessages.self, from: Data(json.utf8)), let update = messages.update["mac"], let news = messages.news.first else { exit(1) }
            let all: [(String, AppScreens.Screen, CGFloat)] = [("welcome", .welcome, 600), ("accessibility", .permission(Screens.accessibility), 420),
                ("update", .update(update, required: false), 420), ("required", .update(update, required: true), 420), ("news", .news(news, picture: nil), 420)]
            Updater.shared.automaticallyChecks = false   // as for a new user, so the welcome asks about it
            for (name, screen, height) in all {
                let w = SnapshotWindow(contentRect: NSRect(x: 100, y: 100, width: 480, height: height), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
                w.titleVisibility = .hidden; w.titlebarAppearsTransparent = true; w.isReleasedWhenClosed = false
                w.contentView = NSHostingView(rootView: AppScreenView(screens: Screens.shared, screen: screen))
                w.present()
                try? await Task.sleep(nanoseconds: 700_000_000)
                await SettingsSnapshot.capture(name: name, dir: dir, window: w)
                if name == "welcome" {
                    for page in ["updates", "permissions"] {
                        guard let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) else { break }
                        _ = w.performKeyEquivalent(with: key)
                        try? await Task.sleep(nanoseconds: 800_000_000)
                        await SettingsSnapshot.capture(name: page, dir: dir, window: w)
                    }
                    try? "updates on after yes: \(Updater.shared.automaticallyChecks)\n".write(toFile: dir + "/log.txt", atomically: true, encoding: .utf8)
                }
                w.orderOut(nil)
            }
            exit(0)
        }
    }
    private final class SnapshotWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var isMainWindow: Bool { true }
    }
}

/// `EyeDrop --snapshot-settings <dir>`: renders every Settings pane to PNGs (for visual checks).
@MainActor
enum SettingsSnapshot {
    static func run(dir: String) {
        if ProcessInfo.processInfo.environment["EYEDROP_HISTORY_FILE"] != nil {
            let demo: [(Double, Double, Double)] = [(0.231, 0.510, 0.965), (0.937, 0.267, 0.267), (0.133, 0.773, 0.369), (0.98, 0.8, 0.08),
                (0.545, 0.361, 0.965), (0.06, 0.09, 0.16), (0.96, 0.62, 0.04), (0.93, 0.29, 0.6), (0.02, 0.71, 0.83), (0.4, 0.45, 0.53),
                (0.99, 0.95, 0.88), (0.5, 0.13, 0.2)]
            for c in demo.reversed() {
                let p = PickedColor.fromSRGB(c, space: .sRGB)
                HistoryStore.shared.add(p, copied: ColorFormat.hex.string(p, lowercaseHex: false))
            }
            // EYEDROP_MANY=1: more than fit on the History page.
            if ProcessInfo.processInfo.environment["EYEDROP_MANY"] != nil {
                for i in 0..<60 { let c = NSColor(hue: CGFloat(i) / 60, saturation: 0.55, brightness: 0.85, alpha: 1).usingColorSpace(.sRGB)!
                    HistoryStore.shared.add(PickedColor.fromSRGB((c.redComponent, c.greenComponent, c.blueComponent), space: .sRGB), copied: "#\(i)") }
            }
            HistoryStore.shared.togglePin(HistoryStore.shared.entries[3].id)
            HistoryStore.shared.selection = HistoryStore.shared.entries.first?.id
        }
        // EYEDROP_LOOK=light or dark, EYEDROP_SMALL=1 for the smallest window, EYEDROP_SIDEBAR=300 for the width of the sidebar.
        let env = ProcessInfo.processInfo.environment
        if let look = env["EYEDROP_LOOK"] { NSApp.appearance = NSAppearance(named: look == "light" ? .aqua : .darkAqua) }
        if let width = env["EYEDROP_SIDEBAR"].flatMap(Double.init) { UserDefaults.app.set(width, forKey: "settingsSidebarWidth") }
        let settings = SettingsWindowController.shared, nav = settings.nav
        settings.show("general")
        guard let w = settings.currentWindow else { exit(1) }
        func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
        // Real wheel events: scrolling by code doesn't show everything a finger does.
        @MainActor func scroll(_ by: Int32, _ times: Int) async {
            @MainActor func all(_ v: NSView) -> [NSScrollView] { ((v as? NSScrollView).map { [$0] } ?? []) + v.subviews.flatMap(all) }
            // The page is the widest one, and a page opened from another one lies on top.
            guard let page = all(w.contentView!).filter({ $0.frame.width > 320 }).last else { return }
            for _ in 0..<times {
                if let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: by, wheel2: 0, wheel3: 0), let event = NSEvent(cgEvent: e) { page.scrollWheel(with: event) }
                await wait(0.016)
            }
            await wait(0.6)
        }
        Task { @MainActor in
            await wait(0.8)
            if env["EYEDROP_SMALL"] != nil { w.setContentSize(w.contentMinSize); await wait(0.5) }
            var log = "window \(w.frame.size), limits \(w.contentMinSize) to \(w.contentMaxSize.width)\n"
            for page in SettingsRoot.pages.map(\.id) + ["history/all"] + PartAbout.pages {
                nav.open(page); await wait(0.7)
                let name = page.replacingOccurrences(of: "/", with: "-")
                await capture(name: name, dir: dir)
                // The rest of a long page, and the top again: nothing may stay behind there.
                for part in 2...4 {
                    let before = position(in: w)
                    await scroll(-60, 7)
                    guard position(in: w) != before else { break }
                    await capture(name: "\(name)-\(part)", dir: dir)
                }
                if page == "about" || page == "general" { await scroll(60, 60); await capture(name: name + "-back", dir: dir) }
            }

            // The search: what it finds, and whether every row can be reached.
            for (name, text) in [("search", "zoom"), ("search-none", "xyzzy")] {
                nav.text = text; await wait(0.4)
                await capture(name: name, dir: dir)
            }
            nav.text = "haptic"; nav.openChosen(); await wait(0.9)
            await capture(name: "search-opened", dir: dir)
            nav.text = ""
            var missing: [String] = []
            let entries = SettingsEntries.all
            for entry in entries {
                nav.open(entry); await wait(0.75)
                let spot = entry.needs?.spot ?? entry.spot
                if nav.page != entry.page || spot.map({ !nav.sees($0) || nav.lit != $0 }) == true { missing.append(entry.id) }
            }
            // The way from a result to the last row of a long page, picture by picture: into a page that opens for it, and down one that is open already.
            if let last = entries.last(where: { $0.page == "general" && $0.spot == "welcome" }) {
                for (way, start) in [("new", "history"), ("open", "general")] {
                    nav.open(start == "general" ? "history" : "about"); await wait(0.6)
                    nav.open(start); await wait(0.9)
                    var pictures: [CGImage] = [], steps: [String] = []
                    let began = Date()
                    nav.open(last)
                    while Date().timeIntervalSince(began) < 1.1 {
                        let time = Int(Date().timeIntervalSince(began) * 1000)
                        if let picture = picture(of: w) { pictures.append(picture); steps.append("\(time):\(Int(position(in: w)))\(nav.lit == nil ? "" : "*")") }
                        await wait(0.012)
                    }
                    for (i, picture) in pictures.enumerated() { save(picture, "search-way-\(way)-\(String(format: "%02d", i))", dir) }
                    log += "way to a row, \(way) page (ms:position, * lit): \(steps.joined(separator: " "))\n"
                    await wait(1.5)
                }
            }
            let doubles = Dictionary(grouping: entries, by: \.id).filter { $0.value.count > 1 }.keys
            log += "\(entries.count) entries, \(missing.count) not reached \(missing), double \(Array(doubles))\n"

            // ⌃⌘S, and ⌘F while the sidebar is closed.
            nav.open("general"); await wait(0.5)
            toggleSidebar(); await wait(0.8)
            await capture(name: "sidebar-closed", dir: dir)
            log += "closed, remembered \(UserDefaults.app.bool(forKey: "settingsSidebarClosed"))\n"
            if let f = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: "f", charactersIgnoringModifiers: "f", isARepeat: false, keyCode: 3) { _ = w.performKeyEquivalent(with: f) }
            await wait(0.8)
            log += "after ⌘F: remembered as closed \(UserDefaults.app.bool(forKey: "settingsSidebarClosed")), typing goes to the field \(w.firstResponder is NSText)\n"

            // As wide as it gets, with another page.
            w.setContentSize(NSSize(width: SettingsWindowController.maxWidth, height: 640)); nav.open("history"); await wait(0.6)
            await capture(name: "large-history", dir: dir)
            try? log.write(toFile: dir + "/log.txt", atomically: true, encoding: .utf8)
            w.orderOut(nil)
            FloatingHistoryPanel.shared.show()
            try? await Task.sleep(nanoseconds: 900_000_000)
            try? "panel: \(String(describing: FloatingHistoryPanel.shared.window?.frame)) visible: \(FloatingHistoryPanel.shared.isVisible)".write(toFile: dir + "/panel.txt", atomically: true, encoding: .utf8)
            await capture(name: "floating-recent", dir: dir, window: FloatingHistoryPanel.shared.window)
            HistoryNavigation.shared.tab = .contrast
            try? await Task.sleep(nanoseconds: 700_000_000)
            await capture(name: "floating-contrast", dir: dir, window: FloatingHistoryPanel.shared.window)
            exit(0)
        }
    }

    /// The button beside the window buttons, as a click would.
    static func toggleSidebar() {
        (SettingsWindowController.shared.currentWindow?.titlebarAccessoryViewControllers.first?.view.subviews.first as? NSButton)?.performClick(nil)
    }
    private static func position(in window: NSWindow) -> CGFloat {
        func all(_ v: NSView) -> [NSScrollView] { ((v as? NSScrollView).map { [$0] } ?? []) + v.subviews.flatMap(all) }
        return all(window.contentView!).filter { $0.frame.width > 320 }.last?.contentView.bounds.minY ?? 0
    }

    /// The app's own window, which needs no permission. ScreenCaptureKit does, and macOS gives that to the installed app only,
    /// not to a build with another signature. The SDK hides this older function, the system still has it.
    static func capture(name: String, dir: String, window: NSWindow? = nil) async {
        guard let w = window ?? SettingsWindowController.shared.currentWindow else { return }
        guard let picture = picture(of: w) else { NSLog("snapshot failed: \(name)"); return }
        save(picture, name, dir)
    }
    private static func picture(of w: NSWindow) -> CGImage? {
        typealias WindowImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        return unsafeBitCast(symbol, to: WindowImage.self)(.null, 1 << 3, UInt32(w.windowNumber), 1 << 0 | 1 << 3)?.takeRetainedValue()   // only this window, no shadow, full resolution
    }
    private static func save(_ picture: CGImage, _ name: String, _ dir: String) {
        try? NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }
}

/// `EyeDrop --snapshot-loupe <path>`: opens the picker over a known test pattern and saves the loupe.
@MainActor
enum LoupeSnapshot {
    static var pattern: NSWindow?
    static func run(path: String) {
        guard let screen = NSScreen.main else { exit(2) }
        let size = NSSize(width: 400, height: 400)
        let w = NSWindow(contentRect: NSRect(origin: NSPoint(x: screen.frame.midX - 200, y: screen.frame.midY - 200), size: size),
                         styleMask: [.borderless], backing: .buffered, defer: false)
        w.level = .floating
        let v = NSView(frame: NSRect(origin: .zero, size: size)); v.wantsLayer = true
        for i in 0..<20 { for j in 0..<20 {
            let l = CALayer(); l.frame = CGRect(x: i * 20, y: j * 20, width: 20, height: 20)
            l.backgroundColor = NSColor(hue: CGFloat(i) / 20, saturation: 0.7, brightness: 0.4 + CGFloat(j) / 40, alpha: 1).cgColor
            v.layer!.addSublayer(l)
        } }
        let t = NSTextField(labelWithString: "EyeDrop"); t.font = .boldSystemFont(ofSize: 22); t.textColor = .white
        t.frame = NSRect(x: 150, y: 190, width: 140, height: 30); v.addSubview(t)
        w.contentView = v; w.orderFrontRegardless(); pattern = w
        CGWarpMouseCursorPosition(CGPoint(x: screen.frame.midX + 2, y: (NSScreen.screens[0].frame.maxY - screen.frame.midY) + 3))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            PickerController.shared.loupeWindow.sharingType = .readOnly
            PickerController.shared.begin()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                Task { @MainActor in
                    let lw = PickerController.shared.loupeWindow
                    let dbg = "window \(lw.frame) view \(lw.loupe.frame) bounds \(lw.loupe.bounds) center \(lw.loupe.loupeCenter) layer \(String(describing: lw.loupe.layer?.frame)) contentView \(String(describing: lw.contentView?.frame))"
                    try? dbg.write(toFile: path + ".txt", atomically: true, encoding: .utf8)
                    do {
                        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                        if let scw = content.windows.first(where: { Int($0.windowID) == lw.windowNumber }) {
                            let filter = SCContentFilter(desktopIndependentWindow: scw)
                            let cfg = SCStreamConfiguration()
                            cfg.width = Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
                            cfg.height = Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
                            cfg.ignoreShadowsSingleWindow = false
                            let img = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
                            try NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                        }
                    } catch { NSLog("loupe snapshot failed: \(error)") }
                    // Full-display capture around the cursor: shows where the loupe really sits.
                    if let screen = NSScreen.main {
                        do {
                            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                            if let display = content.displays.first(where: { $0.displayID == screen.displayID }) {
                                let filter = SCContentFilter(display: display, excludingWindows: [])
                                let cfg = SCStreamConfiguration()
                                let m = NSEvent.mouseLocation
                                let r = CGRect(x: m.x - screen.frame.minX - 300, y: screen.frame.maxY - m.y - 300, width: 600, height: 600)
                                cfg.sourceRect = r
                                cfg.width = 1200; cfg.height = 1200
                                cfg.showsCursor = false
                                let img = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
                                try NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path + "-display.png"))
                            }
                        } catch { NSLog("display snapshot failed: \(error)") }
                    }
                    PickerController.shared.cancel()
                    exit(0)
                }
            }
        }
    }
}

/// `EyeDrop --snapshot-pill <path>`: shows the copied pill at screen center and captures that area.
@MainActor
enum PillSnapshot {
    static func run(path: String) {
        guard let screen = NSScreen.main else { exit(2) }
        let point = NSPoint(x: screen.frame.midX, y: screen.frame.midY)
        let colors: [(Double, Double, Double)] = [(0.231, 0.510, 0.965), (0.98, 0.85, 0.25)]
        Task { @MainActor in
            for (i, c) in colors.enumerated() {
                let color = PickedColor(components: c, source: CGColorSpace(name: CGColorSpace.sRGB)!, space: .sRGB)
                PillPresenter.shared.show(color: color, text: ColorFormat.hex.string(color), at: point, duration: 3)
                try? await Task.sleep(nanoseconds: 600_000_000)
                do {
                    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                    guard let display = content.displays.first(where: { $0.displayID == screen.displayID }) else { continue }
                    let cfg = SCStreamConfiguration()
                    cfg.sourceRect = CGRect(x: point.x - screen.frame.minX - 120, y: screen.frame.maxY - point.y - 60, width: 240, height: 120)
                    cfg.width = 480; cfg.height = 240
                    let img = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, excludingWindows: []), configuration: cfg)
                    try NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(path)-\(i).png"))
                } catch { NSLog("pill snapshot failed: \(error)") }
            }
            exit(0)
        }
    }
}

/// `EyeDrop --test-pick <path>`: runs a real picking session, picks at the cursor, and captures the result.
@MainActor
enum PickFlowTest {
    static func run(path: String) {
        guard let screen = NSScreen.main else { exit(2) }
        let point = NSPoint(x: screen.frame.midX, y: screen.frame.midY)
        CGWarpMouseCursorPosition(CGPoint(x: point.x, y: NSScreen.screens[0].frame.maxY - point.y))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            PickerController.shared.begin()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                PickerController.shared.pick(with: [])
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    do {
                        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                        if let display = content.displays.first(where: { $0.displayID == screen.displayID }) {
                            let cfg = SCStreamConfiguration()
                            cfg.sourceRect = CGRect(x: point.x - screen.frame.minX - 120, y: screen.frame.maxY - point.y - 60, width: 240, height: 120)
                            cfg.width = 480; cfg.height = 240
                            let img = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, excludingWindows: []), configuration: cfg)
                            try NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                        }
                    } catch { NSLog("pick test capture failed: \(error)") }
                    let clip = NSPasteboard.general.string(forType: .string) ?? "nil"
                    try? "clipboard: \(clip)".write(toFile: path + ".txt", atomically: true, encoding: .utf8)
                    exit(0)
                }
            }
        }
    }
}

/// `EyeDrop --test-arrows <path>`: steps the loupe with the arrow-key logic and logs the pixel after each step.
@MainActor
enum ArrowTest {
    static func run(path: String) {
        PickerController.shared.begin()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            var log = "start \(PickerController.shared.currentPixel)\n"
            let steps: [(Int, Int, String)] = [(1, 0, "→"), (1, 0, "→"), (1, 0, "→"), (-1, 0, "←"), (-1, 0, "←"), (0, 1, "↓"), (0, -1, "↑"), (-1, 0, "←")]
            for (dx, dy, name) in steps {
                PickerController.shared.stepPixel(dx: dx, dy: dy, big: false)
                try? await Task.sleep(nanoseconds: 150_000_000)   // let the 120 Hz tick run several times
                log += "\(name) \(PickerController.shared.currentPixel)\n"
            }
            PickerController.shared.cancel()
            try? log.write(toFile: path, atomically: true, encoding: .utf8)
            exit(0)
        }
    }
}

/// `EyeDrop --snapshot-app <app name> <path>`: captures the frontmost on-screen window of another app (for comparisons).
@MainActor
enum AppWindowSnapshot {
    static func run(app: String, path: String) {
        Task { @MainActor in
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
                let wins = content.windows.filter { $0.owningApplication?.applicationName == app && $0.windowLayer < 20 && $0.frame.width > 300 }
                guard let w = wins.first else {
                    let names = content.windows.map { "\($0.owningApplication?.applicationName ?? "?") L\($0.windowLayer) \(Int($0.frame.width))x\(Int($0.frame.height)) '\($0.title ?? "")'" }
                    try? names.joined(separator: "\n").write(toFile: path + ".txt", atomically: true, encoding: .utf8)
                    exit(1)
                }
                let filter = SCContentFilter(desktopIndependentWindow: w)
                let cfg = SCStreamConfiguration()
                cfg.width = Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
                cfg.height = Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
                let img = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
                try NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            } catch { NSLog("app snapshot failed: \(error)") }
            exit(0)
        }
    }
}

/// `EyeDrop --render-loupe <image> <x> <y> <pixels across> <out.png>`: the real loupe over a picture instead of
/// the screen, for README images. Like the other captures it stays behind the desktop when EYEDROP_PREFS_SUITE is set.
@MainActor
enum LoupeRender {
    static func run(source: String, cx: Int, cy: Int, pixels: Int, path: String) {
        guard let src = NSBitmapImageRep(data: (try? Data(contentsOf: URL(fileURLWithPath: source))) ?? Data())?.cgImage else { exit(2) }
        let d: CGFloat = 220, n = pixels | 1, ppp = d / CGFloat(n - 2)
        guard let crop = src.cropping(to: CGRect(x: cx - n / 2, y: cy - n / 2, width: n, height: n)) else { exit(2) }
        // Not colorAt(x:y:): it reads the numbers as calibrated RGB, and the label then shows a different color.
        var px: [UInt8] = [0, 0, 0, 0]
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let one = src.cropping(to: CGRect(x: cx, y: cy, width: 1, height: 1)),
              let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: srgb,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(2) }
        ctx.draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let ring = CGColor(colorSpace: srgb, components: [CGFloat(px[0]) / 255, CGFloat(px[1]) / 255, CGFloat(px[2]) / 255, 1])!
        let label = String(format: "#%02X%02X%02X", px[0], px[1], px[2])
        let w = PickerController.shared.loupeWindow
        w.sharingType = .readOnly
        w.configure(diameter: d, shape: Settings.shared.loupeShape)
        if let f = NSScreen.main?.frame { w.center(on: NSPoint(x: f.midX, y: f.midY)) }
        w.loupe.update(image: crop, n: n, ppp: ppp, sample: 1, showGrid: true, ringColor: ring,
                       symbols: ProcessInfo.processInfo.environment["EYEDROP_SYMBOLS"]?.split(separator: ",").map(String.init) ?? [], label: label)
        w.present()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 700_000_000)
            await SettingsSnapshot.capture(name: URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent,
                                           dir: URL(fileURLWithPath: path).deletingLastPathComponent().path, window: w)
            exit(0)
        }
    }
}
