import AppKit

/// `EyeDrop --unit-tests <report path>`: checks the color math, formats, names and history store.
/// Never touches the user's settings or history file.
@MainActor
enum UnitTests {
    private static var log = ""
    private static var failures = 0

    private static func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        log += (ok ? "PASS  " : "FAIL  ") + name + (ok ? "" : ": " + detail()) + "\n"
        if !ok { failures += 1 }
    }
    private static func near(_ a: Double, _ b: Double, _ tol: Double) -> Bool { abs(a - b) <= tol }

    static func run(path: String) {
        // Settings search: the first hit for what people would type, in both languages whatever the system speaks
        for (typed, goal) in [("xyzzy", ""), ("srgb", "colorSpace"), ("autostart", "login"), ("menubar", "menuBar"), ("vibration", "haptic"), ("licenses", "about/credits"), ("changelog", "news"),
                              ("presicion", "precision"), ("quit", "quit"), ("Menüleiste", "menuBar"), ("beenden", "quit"), ("Datenschutz", "about/privacy"), ("Farbraum", "colorSpace"), ("color space", "colorSpace"), ("Verlauf", "history"), ("smooth zoom", "smoothZoom"), ("zurücksetzen", "resetLoupe"),
                              ("30 Tage", "keepFor"), ("mehrere Farben", "keepPicking"), ("Tastenkürzel", "general")] {
            let first = PartHit.find(typed, in: SettingsEntries.all).first?.entry
            check("Search “\(typed)”", (first?.spot ?? first?.page ?? "") == goal, "found \(first?.id ?? "nothing")")
        }
        check("Search entries are unique", Set(SettingsEntries.all.map(\.id)).count == SettingsEntries.all.count)
        // Languages
        let german = Bundle.main.path(forResource: "de", ofType: "lproj").flatMap(Bundle.init(path:))
        check("German texts are in the app", german?.localizedString(forKey: "Permissions", value: nil, table: nil) == "Berechtigungen")
        check("Every color has a German name", ColorNames.all.allSatisfy { german?.localizedString(forKey: $0, value: "", table: "ColorNames").isEmpty == false })
        check("Templates keep the English color name", CustomFormat.render("{name}", .fromSRGB((1, 0, 0), space: .sRGB)) == "Red")
        // Messages from the server: when the update and the news show up
        if let scratch = UserDefaults(suiteName: "eyedrop.unit.screens") {
            scratch.removePersistentDomain(forName: "eyedrop.unit.screens")
            let screens = AppScreens(about: Screens.about, version: "1.0.0", defaults: scratch, source: URL(fileURLWithPath: "/nowhere.json"))
            screens.start(isNewUser: false)
            check("Someone who knows EyeDrop gets no welcome", screens.screen == nil)
            func shows(_ json: String) -> String { (try? JSONDecoder().decode(AppMessages.self, from: Data(json.utf8))).flatMap { screens.choose(from: $0)?.id } ?? "nothing" }
            check("Older version is told about an update", shows(#"{"format":1,"update":{"mac":{"recommended":"1.1.0"}}}"#) == "update")
            check("Current version isn't", shows(#"{"format":1,"update":{"mac":{"recommended":"1.0.0"}}}"#) == "nothing")
            check("A message for iPhone isn't shown", shows(#"{"format":1,"update":{"ios":{"recommended":"9.0"}}}"#) == "nothing")
            check("A broken message shows nothing", shows("{") == "nothing")
            scratch.removePersistentDomain(forName: "eyedrop.unit.screens")
        }
        // Contrast: WCAG 2
        check("WCAG black/white = 21", near(Contrast.wcag((0, 0, 0), (1, 1, 1)), 21, 0.001), "\(Contrast.wcag((0, 0, 0), (1, 1, 1)))")
        check("WCAG same color = 1", near(Contrast.wcag((0.4, 0.5, 0.6), (0.4, 0.5, 0.6)), 1, 0.0001))
        let g777 = 119.0 / 255
        check("WCAG #777 on white ≈ 4.48", near(Contrast.wcag((g777, g777, g777), (1, 1, 1)), 4.48, 0.01), "\(Contrast.wcag((g777, g777, g777), (1, 1, 1)))")
        check("AA passes at 4.5", Contrast.wcagRatings(4.5).first { $0.level == "AA" && !$0.isLarge }?.passes == true)
        check("AAA fails at 6.9", Contrast.wcagRatings(6.9).first { $0.level == "AAA" && !$0.isLarge }?.passes == false)
        // Contrast: APCA reference values (APCA-W3 0.0.98G)
        let blackOnWhite = Contrast.apca(text: (0, 0, 0), background: (1, 1, 1))
        let whiteOnBlack = Contrast.apca(text: (1, 1, 1), background: (0, 0, 0))
        check("APCA black on white ≈ Lc 106.04", near(blackOnWhite, 106.04, 0.05), "\(blackOnWhite)")
        check("APCA white on black ≈ Lc −107.88", near(whiteOnBlack, -107.88, 0.05), "\(whiteOnBlack)")
        let midGray = 0x88 / 255.0
        let apcaMid = Contrast.apca(text: (midGray, midGray, midGray), background: (1, 1, 1))
        check("APCA #888 on white ≈ Lc 63.06", near(apcaMid, 63.06, 0.1), "\(apcaMid)")

        // CIEDE2000 (Sharma et al. reference data)
        let d1 = ColorDifference.deltaE2000((50, 2.6772, -79.7751), (50, 0, -82.7485))
        let d2 = ColorDifference.deltaE2000((50, 3.1571, -77.2803), (50, 0, -82.7485))
        let d3 = ColorDifference.deltaE2000((50, -1.3802, -84.2814), (50, 0, -82.7485))
        check("ΔE2000 pair 1 = 2.0425", near(d1, 2.0425, 0.0005), "\(d1)")
        check("ΔE2000 pair 2 = 2.8615", near(d2, 2.8615, 0.0005), "\(d2)")
        check("ΔE2000 pair 3 = 1.0000", near(d3, 1.0000, 0.0005), "\(d3)")
        check("ΔE of a color with itself = 0", near(ColorDifference.deltaE2000((40, 20, -10), (40, 20, -10)), 0, 1e-9))

        // Names
        check("Name of pure red", ColorNames.name(r: 1, g: 0, b: 0) == "Red", ColorNames.name(r: 1, g: 0, b: 0))
        check("Name of #4169E1", ColorNames.name(r: 0x41 / 255.0, g: 0x69 / 255.0, b: 0xE1 / 255.0) == "Royal Blue", ColorNames.name(r: 0x41 / 255.0, g: 0x69 / 255.0, b: 0xE1 / 255.0))
        check("Name of near-white", ColorNames.name(r: 0.999, g: 0.999, b: 0.999) == "White")

        // Formats
        let blue = PickedColor.fromSRGB((59 / 255.0, 130 / 255.0, 246 / 255.0), space: .sRGB)
        check("HEX round-trips", ColorFormat.hex.string(blue, lowercaseHex: false) == "#3B82F6", ColorFormat.hex.string(blue, lowercaseHex: false))
        check("Template Flutter", CustomFormat.render("Color(0xFF{HEX})", blue) == "Color(0xFF3B82F6)", CustomFormat.render("Color(0xFF{HEX})", blue))
        check("Template tokens", CustomFormat.render("{r},{g},{b} {hex}", blue) == "59,130,246 3b82f6", CustomFormat.render("{r},{g},{b} {hex}", blue))
        let red = PickedColor.fromSRGB((1, 0, 0), space: .sRGB)
        check("CMYK of red", ColorFormat.cmyk.string(red) == "cmyk(0%, 100%, 100%, 0%)", ColorFormat.cmyk.string(red))
        let white = PickedColor.fromSRGB((1, 1, 1), space: .sRGB)
        let lab = ColorMath.cieLab(white)
        check("Lab of white ≈ (100, 0, 0)", near(lab.0, 100, 0.5) && near(lab.1, 0, 0.5) && near(lab.2, 0, 0.5), "\(lab)")
        check("Missing custom format falls back to HEX", FormatID(custom: UUID()).resolved == .hex)
        check("Parse #abc", ColorActions.parseHex("#abc").map { near($0.0, 0xAA / 255.0, 0.0001) && near($0.2, 0xCC / 255.0, 0.0001) } == true)
        check("Parse garbage", ColorActions.parseHex("#zzzzzz") == nil)
        check("P3 red is out of sRGB gamut", PickedColor(components: (1, 0, 0), source: CGColorSpace(name: CGColorSpace.displayP3)!, space: .sRGB).outOfGamut)
        check("Extended sRGB keeps P3 red", PickedColor(components: (1, 0, 0), source: CGColorSpace(name: CGColorSpace.displayP3)!, space: .sRGB).extendedSRGB.0 > 1.0)
        let p3red = PickedColor(components: (1, 0, 0), source: CGColorSpace(name: CGColorSpace.displayP3)!, space: .sRGB)
        check("Exact P3 value of P3 red", ColorFormat.displayP3.string(p3red) == "color(display-p3 1.000 0.000 0.000)", ColorFormat.displayP3.string(p3red))
        check("P3 hex of P3 red stays #FF0000", ColorFormat.hex.string(p3red.inSpace(.displayP3), lowercaseHex: false) == "#FF0000")
        check("sRGB blue in P3 is inside 0…1", { let p = blue.inSpace(.displayP3); return p.r >= 0 && p.b <= 1 && !p.outOfGamut }())
        check("Readable text on yellow is dark", PickedColor.fromSRGB((0.98, 0.85, 0.25)).readableTextIsDark)
        check("Readable text on navy is light", !PickedColor.fromSRGB((0.05, 0.08, 0.3)).readableTextIsDark)

        // Drag-to-average on synthetic frames
        func makeBuffer(_ format: OSType, _ fill: (Int, Int) -> UInt32) -> CVPixelBuffer {
            var pb: CVPixelBuffer?
            CVPixelBufferCreate(nil, 20, 10, format, nil, &pb)
            CVPixelBufferLockBaseAddress(pb!, [])
            let base = CVPixelBufferGetBaseAddress(pb!)!, bpr = CVPixelBufferGetBytesPerRow(pb!)
            for y in 0..<10 { for x in 0..<20 { base.advanced(by: y * bpr + x * 4).storeBytes(of: fill(x, y), as: UInt32.self) } }
            CVPixelBufferUnlockBaseAddress(pb!, [])
            return pb!
        }
        let bw8 = makeBuffer(kCVPixelFormatType_32BGRA) { x, _ in x < 10 ? 0xFF000000 : 0xFFFFFFFF }
        let avg8 = FrameReader.average(bw8, x0: 0, y0: 0, x1: 19, y1: 9, maxSamples: 1000)
        check("Black+white averages in linear light (≈ #BCBCBC)", Int((avg8.0 * 255).rounded()) == 188 && near(avg8.0, avg8.2, 0.0001), "\(avg8)")
        let solid10 = makeBuffer(kCVPixelFormatType_ARGB2101010LEPacked) { _, _ in (3 << 30) | (512 << 20) | (256 << 10) | 1023 }
        let avg10 = FrameReader.average(solid10, x0: 2, y0: 1, x1: 15, y1: 8, maxSamples: 1000)
        check("10-bit solid area averages to itself", near(avg10.0, 512 / 1023.0, 0.0005) && near(avg10.1, 256 / 1023.0, 0.0005) && near(avg10.2, 1, 0.0005), "\(avg10)")
        let rightHalf = FrameReader.average(bw8, x0: 12, y0: 0, x1: 19, y1: 9, maxSamples: 1000)
        check("Area inside one half is exact", near(rightHalf.0, 1, 0.0001), "\(rightHalf)")
        let sparse = FrameReader.average(bw8, x0: 0, y0: 0, x1: 19, y1: 9, maxSamples: 20)
        check("Sampled grid stays close on large areas", abs(sparse.0 - avg8.0) < 0.12, "\(sparse) vs \(avg8)")
        check("Reversed corners work", FrameReader.average(bw8, x0: 19, y0: 9, x1: 12, y1: 0, maxSamples: 1000) == rightHalf)

        // History store (temporary file)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("eyedrop-history-test-\(UUID().uuidString).json")
        let store = HistoryStore(url: tmp)
        if Settings.shared.saveHistory {
            store.add(blue, copied: "#3B82F6")
            store.add(red, copied: "#FF0000")
            store.add(white, copied: "#FFFFFF")
            check("History newest first", store.entries.first?.copied == "#FFFFFF")
            store.add(blue, copied: "#3B82F6")
            check("Re-pick moves to top without duplicating", store.entries.count == 3 && store.entries.first?.copied == "#3B82F6", "\(store.entries.map(\.copied))")
            store.togglePin(store.entries.last!.id)   // pin the oldest
            store.trim(limit: 1); store.save()
            check("Trim keeps pinned + newest", store.entries.count == 2 && store.entries.contains { $0.pinned }, "\(store.entries.map(\.copied))")
            let reloaded = HistoryStore(url: tmp)
            check("History persists", reloaded.entries.map(\.copied) == store.entries.map(\.copied))
            let e = reloaded.entries.first!
            check("Stored color round-trips exactly", ColorFormat.hex.string(e.color, lowercaseHex: false) == "#3B82F6")
            // After 30 days: only pinned ones and the ones unpinned a short time ago
            let later = Date().addingTimeInterval(31 * 86400), old = HistoryStore(url: tmp)
            old.expire(days: 30, now: Date().addingTimeInterval(29 * 86400))
            check("Nothing goes before 30 days", old.entries.count == 2, "\(old.entries.count)")
            old.expire(days: 0, now: later)
            check("Forever keeps everything", old.entries.count == 2)
            old.expire(days: 30, now: later)
            check("After 30 days only pinned colors are left", old.entries.count == 1 && old.entries[0].pinned, "\(old.entries.map(\.copied))")
            check("What expired is gone from the file too", HistoryStore(url: tmp).entries.count == 1)
            var aged = HistoryEntry(date: Date().addingTimeInterval(-60 * 86400), r: 0, g: 0, b: 0, copied: "#000000")
            check("Old colors are in the last group", HistoryGroup.make([aged]).first?.id == .older)
            aged.date = Date()
            check("New colors are under Today", HistoryGroup.make([aged]).first?.id == .today)
            store.save()
            store.clearUnpinned()
            check("Clear keeps pinned", store.entries.count == 1 && store.entries[0].pinned)
        } else {
            log += "SKIP  history store (saving is off in Settings)\n"
        }
        try? FileManager.default.removeItem(at: tmp)

        // Version history
        let rn = FileManager.default.temporaryDirectory.appendingPathComponent("eyedrop-notes-\(UUID())")
        try? FileManager.default.createDirectory(at: rn, withIntermediateDirectories: true)
        for v in ["1.2.0", "1.10.0", "1.9.1"] {
            try? "### New\n- One\n- Two\n\n### Fixed\n- Three \(v)\n".write(to: rn.appendingPathComponent("\(v).md"), atomically: true, encoding: .utf8)
        }
        try? "1.2.0 2026-12-01 A\n1.10.0 2026-12-28T17:59 Two words\n1.9.1 2026-12-02 B\n".write(to: rn.appendingPathComponent("releases.txt"), atomically: true, encoding: .utf8)
        try? FileManager.default.createDirectory(at: rn.appendingPathComponent("de"), withIntermediateDirectories: true)
        try? "1.10.0 2026-12-28T17:59 Zwei Worte\n".write(to: rn.appendingPathComponent("de/releases.txt"), atomically: true, encoding: .utf8)
        try? "### Fixed\n- Drei\n".write(to: rn.appendingPathComponent("de/1.10.0.md"), atomically: true, encoding: .utf8)
        let releases = Release.load(from: rn, language: "en"), translated = Release.load(from: rn, language: "de")
        check("Version history sorts by number", releases.map(\.version) == ["1.10.0", "1.9.1", "1.2.0"], "\(releases.map(\.version))")
        check("Version history reads headline, date and groups", releases.first?.headline == "Two words" && releases.first?.day == ISO8601DateFormatter().date(from: "2026-12-28T16:59:00Z")
              && releases.first?.new == ["One", "Two"] && releases.first?.better == [] && releases.first?.fixed == ["Three 1.10.0"])
        check("A version shows its time if it is known", releases.map(\.hasTime) == [true, false, false])
        check("German notes, and English where there are none", translated.map(\.headline) == ["Zwei Worte", "B", "A"] && translated.first?.fixed == ["Drei"] && translated.first?.new == [], "\(translated.map(\.headline))")
        try? FileManager.default.removeItem(at: rn)
        let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        check("Every bundled version has day and time", Release.all.allSatisfy(\.hasTime))
        check("Bundled notes cover this version", Release.all.first?.version == current && Release.all.first.map { $0.new + $0.better + $0.fixed }?.isEmpty == false, "\(Release.all.map(\.version))")

        log += "\n\(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")\n"
        try? log.write(toFile: path, atomically: true, encoding: .utf8)
        exit(failures == 0 ? 0 : 1)
    }
}

/// `EyeDrop --flow-tests <path>` (run with EYEDROP_HISTORY_FILE): drives real picking sessions end to end.
@MainActor
enum FlowTests {
    private static var log = ""
    private static var failures = 0
    private static func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        log += (ok ? "PASS  " : "FAIL  ") + name + (ok ? "" : ": " + detail()) + "\n"
        if !ok { failures += 1 }
    }
    private static func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }

    static func run(path: String) {
        guard ProcessInfo.processInfo.environment["EYEDROP_HISTORY_FILE"] != nil else {
            try? "Refusing to run without EYEDROP_HISTORY_FILE (would touch the real history).".write(toFile: path, atomically: true, encoding: .utf8)
            exit(2)
        }
        let savedClipboard = NSPasteboard.general.string(forType: .string)
        let contrast = ContrastModel.shared
        let savedText = contrast.text, savedBackground = contrast.background
        let picker = PickerController.shared
        let store = HistoryStore.shared

        Task { @MainActor in
            await wait(1.0)   // let launch-time activation settle
            // 1. Plain copy
            let before = store.entries.count
            picker.begin()
            await wait(1.3)
            check("Loupe opens", picker.isActive, picker.lastEndReason)
            picker.pick(with: [])
            await wait(0.4)
            let clip = NSPasteboard.general.string(forType: .string) ?? ""
            check("Copies to clipboard", clip.hasPrefix("#") && clip.count == 7, clip)
            check("Closes after copy", !picker.isActive)
            check("Adds to history", store.entries.count == before + 1 && store.entries.first?.copied == clip, "\(store.entries.count) entries")
            await wait(0.3)

            // 2. Keep picking
            picker.keepOpenOverride = true
            picker.begin()
            await wait(1.3)
            picker.pick(with: [])
            await wait(0.3)
            check("Keep picking stays open", picker.isActive, picker.lastEndReason)
            picker.stepPixel(dx: 40, dy: 0, big: true)
            await wait(0.3)
            picker.pick(with: [])
            await wait(0.3)
            let keepClip = NSPasteboard.general.string(forType: .string) ?? ""
            check("Keep picking records each pick", store.entries.first?.copied == keepClip && picker.isActive, keepClip)
            // 3. Freeze
            picker.toggleFreeze()
            check("Freeze on", picker.isFrozen)
            picker.toggleFreeze()
            check("Freeze off", !picker.isFrozen)
            picker.cancel()
            picker.keepOpenOverride = false
            check("Esc/cancel closes", !picker.isActive)
            await wait(0.3)

            // 4. Drag to average
            let countBeforeDrag = store.entries.count
            picker.begin()
            await wait(1.3)
            func mouse(_ type: NSEvent.EventType) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                   context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            }
            picker.handle(mouse(.leftMouseDown))
            picker.stepPixel(dx: 4, dy: 3, big: true)          // move 40 × 30 px while "holding"
            picker.handle(mouse(.leftMouseDragged))
            await wait(0.3)
            check("Dragging switches to area mode", picker.areaDragging, "active: \(picker.isActive) ended: \(picker.lastEndReason)")
            check("Loupe steps aside while selecting", picker.loupeWindow.alphaValue == 0)
            picker.handle(mouse(.leftMouseUp))
            await wait(0.4)
            let areaClip = NSPasteboard.general.string(forType: .string) ?? ""
            check("Area pick copies", areaClip.hasPrefix("#") && areaClip.count == 7, areaClip)
            check("Area pick closes and records to history", !picker.isActive && store.entries.first?.copied == areaClip && store.entries.count >= countBeforeDrag, areaClip)
            await wait(0.3)
            // A press without moving is still a normal single-pixel pick.
            picker.begin()
            await wait(1.3)
            picker.handle(mouse(.leftMouseDown))
            picker.handle(mouse(.leftMouseUp))
            await wait(0.3)
            check("Click without drag picks one pixel", !picker.isActive && !picker.areaDragging)
            await wait(0.3)

            // 5. Compare with last
            picker.begin(mode: .compare)
            await wait(1.3)
            check("Compare mode has the last pick as reference", picker.mode == .compare && picker.compareReference != nil)
            picker.cancel()
            await wait(0.3)

            // 6. Contrast pair
            contrast.text = (0.5, 0.5, 0.5); contrast.background = (0.5, 0.5, 0.5)
            picker.begin(mode: .contrastPair)
            await wait(1.3)
            check("Contrast mode active", picker.isActive && picker.mode == .contrastPair)
            picker.pick(with: [])
            await wait(0.3)
            check("Stays open for the background", picker.isActive)
            picker.stepPixel(dx: -60, dy: 30, big: true)
            await wait(0.3)
            picker.pick(with: [])
            await wait(0.6)
            check("Closes after the second pick", !picker.isActive)
            check("Text color set", contrast.text != (0.5, 0.5, 0.5) || contrast.background != (0.5, 0.5, 0.5))
            check("Contrast checker shown", FloatingHistoryPanel.shared.isVisible || StatusItemController.shared.isPopoverShown)
            check("Contrast pair does not touch history", store.entries.first?.copied == NSPasteboard.general.string(forType: .string))
            FloatingHistoryPanel.shared.close()
            StatusItemController.shared.closePopover()

            // Restore what we borrowed.
            contrast.text = savedText; contrast.background = savedBackground
            NSPasteboard.general.clearContents()
            if let savedClipboard { NSPasteboard.general.setString(savedClipboard, forType: .string) }

            log += "\n\(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")\n"
            try? log.write(toFile: path, atomically: true, encoding: .utf8)
            exit(failures == 0 ? 0 : 1)
        }
    }
}
