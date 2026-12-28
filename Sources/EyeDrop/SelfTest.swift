import AppKit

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
                                         srgbPicked.outOfGamut ? " ⚠︎out of gamut" : "", err)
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

/// `EyeDrop --snapshot-settings <dir>`: renders every Settings pane to PNGs (for visual checks).
@MainActor
enum SettingsSnapshot {
    static func run(dir: String, collapsed: Bool) {
        if ProcessInfo.processInfo.environment["EYEDROP_HISTORY_FILE"] != nil {
            let demo: [(Double, Double, Double)] = [(0.231, 0.510, 0.965), (0.937, 0.267, 0.267), (0.133, 0.773, 0.369), (0.98, 0.8, 0.08),
                (0.545, 0.361, 0.965), (0.06, 0.09, 0.16), (0.96, 0.62, 0.04), (0.93, 0.29, 0.6), (0.02, 0.71, 0.83), (0.4, 0.45, 0.53),
                (0.99, 0.95, 0.88), (0.5, 0.13, 0.2)]
            for c in demo.reversed() {
                let p = PickedColor.fromSRGB(c, space: .sRGB)
                HistoryStore.shared.add(p, copied: ColorFormat.hex.string(p, lowercaseHex: false))
            }
            HistoryStore.shared.togglePin(HistoryStore.shared.entries[3].id)
            HistoryStore.shared.selection = HistoryStore.shared.entries.first?.id
        }
        SettingsWindowController.shared.show()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            for section in SettingsSection.allCases {
                SettingsWindowController.shared.show(section: section)
                try? await Task.sleep(nanoseconds: 700_000_000)
                await capture(name: section.rawValue, dir: dir)
            }
            // About's title bar: just opened, scrolled, back at the top, after switching pages.
            @MainActor func scrollAbout(to y: CGFloat) async {
                @MainActor func all(_ v: NSView) -> [NSScrollView] { ((v as? NSScrollView).map { [$0] } ?? []) + v.subviews.flatMap(all) }
                guard let root = SettingsWindowController.shared.currentWindow?.contentView,
                      let page = all(root).filter({ $0.frame.width > 350 }).max(by: { $0.frame.width < $1.frame.width }) else { return }
                page.contentView.scroll(to: NSPoint(x: 0, y: y - page.contentInsets.top)); page.reflectScrolledClipView(page.contentView)
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
            await scrollAbout(to: 330); await capture(name: "about-scrolled", dir: dir)
            await scrollAbout(to: 0); await capture(name: "about-top-again", dir: dir)
            await scrollAbout(to: 330)
            SettingsWindowController.shared.show(section: .general); try? await Task.sleep(nanoseconds: 500_000_000)
            await scrollAbout(to: 200); await capture(name: "general-scrolled", dir: dir)
            SettingsWindowController.shared.show(section: .about); try? await Task.sleep(nanoseconds: 500_000_000)
            await capture(name: "about-reopened", dir: dir)

            // The sidebar at its widest and narrowest, and how the double click brings it back.
            if let w = SettingsWindowController.shared.currentWindow, let split = SidebarEdge.split(in: w), let side = split.arrangedSubviews.first {
                SettingsWindowController.shared.show(section: .loupe)
                w.setContentSize(NSSize(width: SettingsWindowController.minWidth, height: 640))
                var log = ""
                for (name, x) in [("widest", CGFloat(900)), ("narrowest", 10)] {
                    split.setPosition(x, ofDividerAt: 0)
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    log += "\(name) \(side.frame.width)\n"
                    await capture(name: "sidebar-" + name, dir: dir)
                }
                let edge = SidebarEdge()
                edge.reset(split, from: side.frame.width)
                try? await Task.sleep(nanoseconds: 600_000_000)
                log += "after double click \(side.frame.width)\n"
                try? log.write(toFile: dir + "/sidebar.txt", atomically: true, encoding: .utf8)
                w.orderOut(nil)
            }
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

    static func capture(name: String, dir: String, window: NSWindow? = nil) async {
        guard let w = window ?? SettingsWindowController.shared.currentWindow else { return }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let scw = content.windows.first(where: { Int($0.windowID) == w.windowNumber }) else { return }
            let filter = SCContentFilter(desktopIndependentWindow: scw)
            let cfg = SCStreamConfiguration()
            cfg.showsCursor = false
            cfg.width = Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
            cfg.height = Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
            let img = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
            let rep = NSBitmapImageRep(cgImage: img)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
        } catch {
            NSLog("snapshot failed: \(error)")
        }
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
        guard let color = NSBitmapImageRep(cgImage: src).colorAt(x: cx, y: cy)?.usingColorSpace(.sRGB) else { exit(2) }
        let ring = color.cgColor
        let label = String(format: "#%02X%02X%02X", Int((color.redComponent * 255).rounded()), Int((color.greenComponent * 255).rounded()), Int((color.blueComponent * 255).rounded()))
        let w = PickerController.shared.loupeWindow
        w.sharingType = .readOnly
        w.configure(diameter: d, shape: Settings.shared.loupeShape)
        if let f = NSScreen.main?.frame { w.center(on: NSPoint(x: f.midX, y: f.midY)) }
        w.loupe.update(image: crop, n: n, ppp: ppp, sample: 1, showGrid: true, ringColor: ring, label: label)
        w.present()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 700_000_000)
            await SettingsSnapshot.capture(name: URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent,
                                           dir: URL(fileURLWithPath: path).deletingLastPathComponent().path, window: w)
            exit(0)
        }
    }
}
