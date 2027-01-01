import AppKit

/// Runs a picking session: hides the cursor, shows the loupe, handles zoom, precision movement and copy.
@MainActor
final class PickerController {
    static let shared = PickerController()

    private(set) var isActive = false
    private(set) var lastPicked: PickedColor?

    private let settings = Settings.shared
    private let capture = ScreenCaptureManager()
    let loupeWindow = LoupeWindow()
    private var catchers: [CatcherWindow] = []
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var timer: Timer?
    private var resignObserver: NSObjectProtocol?

    private var pos = NSPoint.zero
    private var zoom: Double = Settings.defaultZoom
    private var scrollAccum: CGFloat = 0
    private var precision = false
    /// Set by arrow keys: our exact sub-point position wins over the (rounded) system cursor until the mouse moves.
    private var pinned = false
    private var pinnedDrift = CGPoint.zero
    private var modifiers: NSEvent.ModifierFlags = []
    private var previousApp: NSRunningApplication?
    private var current: PickedColor?
    private var zoomBadgeUntil: Date = .distantPast
    private var becameActive = false
    private var renderKey: RenderKey?
    private var statusText: String?

    /// What a click does in this session.
    enum Mode: Equatable {
        case copy
        /// Pick text color, then background, then show the contrast checker.
        case contrastPair
        /// Pick one color for the contrast checker.
        case contrastSlot(ContrastModel.Slot)
        /// Compare the live color with the last pick (split ring + ΔE).
        case compare
    }
    private(set) var mode: Mode = .copy
    private(set) var compareReference: PickedColor?
    private(set) var beganAt = Date.distantPast
    /// Why the last session ended (diagnostics for tests).
    private(set) var lastEndReason = ""
    /// Zoom actually drawn; eases toward `zoom` when smooth zoom is on.
    private var displayZoom: Double = Settings.defaultZoom
    private var pairStep = 0
    private var frozen: [CGDirectDisplayID: CapturedFrame]?
    private var flashText: String?
    private var flashUntil: Date = .distantPast
    /// Drag to average: where the button went down, and whether it has become a drag.
    private var pressPoint: NSPoint?
    private(set) var areaDragging = false
    private var lastTickPixel: (CGDirectDisplayID, Int, Int)?
    private var lastTickTime: TimeInterval = 0
    private var areaColor: PickedColor?
    private var areaRect: NSRect?

    private struct RenderKey: Equatable {
        var display: CGDirectDisplayID, px: Int, py: Int, gen: Int, zoom: Double, label: String
    }

    func toggle() { isActive ? cancel() : begin() }

    /// From a button or menu of EyeDrop, right after closing what it sits in. Only the click itself has to be over: nothing waits for a window
    /// that is still fading, because the capture leaves out all of EyeDrop's windows.
    func beginNext(mode: Mode = .copy) { DispatchQueue.main.async { self.begin(mode: mode) } }

    func begin(mode: Mode) {
        guard !isActive else { return }
        begin()
        guard isActive else { return }
        self.mode = mode
        pairStep = 0
        if mode == .contrastPair { flash(String(localized: "Pick the text color"), seconds: 1.6) }
        if mode == .compare {
            compareReference = lastPicked ?? HistoryStore.shared.entries.first?.color
            if compareReference == nil { self.mode = .copy; flash(String(localized: "Pick a color first, then compare"), seconds: 1.6) }
        }
    }

    private func flash(_ text: String, seconds: Double = 0.9) {
        flashText = text
        flashUntil = Date().addingTimeInterval(seconds)
        render(force: true)
    }

    // MARK: Session

    func begin() {
        guard !isActive else { return }
        guard Permissions.screenRecording else {
            Permissions.requestScreenRecording()
            SettingsWindowController.shared.show("permissions")
            return
        }
        isActive = true
        mode = .copy
        lastTickPixel = nil
        frozen = nil
        pressPoint = nil
        areaDragging = false
        flashText = nil
        becameActive = false
        precision = false
        pinned = false
        renderKey = nil
        current = nil
        statusText = nil
        scrollAccum = 0
        beganAt = Date()
        zoom = settings.rememberZoom ? settings.lastZoom : settings.defaultZoom
        if !Settings.zoomLevels.contains(zoom) { zoom = Settings.defaultZoom }
        displayZoom = zoom

        if let front = NSWorkspace.shared.frontmostApplication, front != NSRunningApplication.current {
            previousApp = front
        } else {
            previousApp = nil
        }
        pos = NSEvent.mouseLocation
        modifiers = NSEvent.modifierFlags

        catchers = NSScreen.screens.map { CatcherWindow(screen: $0) }
        catchers.forEach { $0.orderFrontRegardless() }
        loupeWindow.configure(diameter: CGFloat(settings.loupeSize), shape: settings.loupeShape)
        loupeWindow.center(on: pos)
        loupeWindow.loupe.update(image: nil, n: 1, ppp: 1, sample: 1, showGrid: false, ringColor: nil, label: nil)
        loupeWindow.alphaValue = 0
        loupeWindow.orderFrontRegardless()

        NSApp.activate(ignoringOtherApps: true)
        (catchers.first { NSMouseInRect(pos, $0.frame, false) } ?? catchers.first)?.makeKeyAndOrderFront(nil)
        CursorHider.hide()

        installMonitors()
        let t = Timer(timeInterval: 1.0 / 120.0, repeats: true) { _ in
            MainActor.assumeIsolated { PickerController.shared.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t

        let excluded = Set([loupeWindow.windowNumber] + catchers.map(\.windowNumber) + [PillPresenter.shared.windowNumber])
        let firstDisplay = screen(for: pos).displayID
        Task { @MainActor in
            do {
                try await capture.start(excludingWindowNumbers: excluded, firstDisplay: firstDisplay) {
                    MainActor.assumeIsolated { PickerController.shared.render(force: true) }
                }
            } catch {
                NSLog("EyeDrop: could not start capture: \(error)")
                guard isActive else { return }
                cancel()
                let alert = NSAlert()
                alert.messageText = String(localized: "EyeDrop can't capture the screen")
                alert.informativeText = String(localized: "Allow EyeDrop under System Settings → Privacy & Security → Screen & System Audio Recording, then try again.") + "\n\n" + error.localizedDescription
                alert.addButton(withTitle: String(localized: "Open System Settings"))
                alert.addButton(withTitle: String(localized: "Cancel"))
                NSApp.activate(ignoringOtherApps: true)
                if alert.runModal() == .alertFirstButtonReturn { Permissions.openScreenRecordingSettings() }
            }
        }
    }

    /// Without `restoreFocus` if a window of EyeDrop comes next, or the app from before would be brought to the front over it.
    func cancel(restoreFocus: Bool = true) { lastEndReason = "cancel"; end(restoreFocus: restoreFocus) }

    private func end(restoreFocus: Bool) {
        guard isActive else { return }
        isActive = false
        timer?.invalidate(); timer = nil
        if let m = localMonitor { NSEvent.removeMonitor(m) }
        if let m = globalMonitor { NSEvent.removeMonitor(m) }
        if let o = resignObserver { NotificationCenter.default.removeObserver(o) }
        localMonitor = nil; globalMonitor = nil; resignObserver = nil
        setPrecision(false)
        catchers.forEach { $0.setSelection(nil); $0.setAreaChip(color: nil, text: nil, near: .zero) }
        pressPoint = nil
        areaDragging = false
        capture.stop()
        loupeWindow.orderOut(nil)
        catchers.forEach { $0.orderOut(nil) }
        catchers.removeAll()
        CursorHider.show()
        if settings.rememberZoom { settings.lastZoom = zoom }
        if restoreFocus, let app = previousApp, !app.isTerminated {
            app.activate()
        } else if restoreFocus {
            NSApp.hide(nil)
        }
        previousApp = nil
    }

    func pick(with flags: NSEvent.ModifierFlags, color override: PickedColor? = nil, at point: NSPoint? = nil) {
        guard let color = override ?? current else { return }
        lastPicked = color
        switch mode {
        case .contrastPair:
            if pairStep == 0 {
                ContrastModel.shared.set(.text, color)
                pairStep = 1
                if settings.playSound { SoundPlayer.play(settings.copySound, volume: 0.35) }
                flash(String(localized: "Now pick the background"), seconds: 1.6)
            } else {
                ContrastModel.shared.set(.background, color)
                end(restoreFocus: false)
                if settings.playSound { SoundPlayer.play(settings.copySound) }
                HistoryPresenter.show(tab: .contrast)
            }
            return
        case .contrastSlot(let slot):
            ContrastModel.shared.set(slot, color)
            end(restoreFocus: false)
            if settings.playSound { SoundPlayer.play(settings.copySound) }
            HistoryPresenter.show(tab: .contrast)
            return
        case .copy, .compare:
            break
        }

        let format = settings.format(for: flags)
        let text = format.string(color)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        HistoryStore.shared.add(color, copied: text)
        if settings.playSound { SoundPlayer.play(settings.copySound) }

        if mode == .compare { compareReference = color }
        if settings.keepPickerOpen || keepOpenOverride {
            // Stay open for the next pick; confirm inside the loupe (a pill would sit under it).
            flash(String(localized: "Copied \(format.isCompact ? text : format.title)"))
            return
        }
        let at = point ?? pos
        let paste = settings.shouldPaste(for: flags)
        end(restoreFocus: true)
        if settings.showPill {
            PillPresenter.shared.show(color: color, text: text, at: at, duration: settings.pillDuration)
        }
        if paste { Paster.pasteIntoFrontApp() }
    }

    /// Pixel rectangle on the display under `start` spanning to the current position.
    private func areaPixels(from start: NSPoint) -> (screen: NSScreen, frame: CapturedFrame, x0: Int, y0: Int, x1: Int, y1: Int, rect: NSRect)? {
        let s = screen(for: start)
        guard let fr = frozen?[s.displayID] ?? capture.frame(for: s.displayID) else { return nil }
        let scale = pixelScale(for: s, frame: fr), f = s.frame
        let end = NSPoint(x: min(max(pos.x, f.minX), f.maxX - 0.01), y: min(max(pos.y, f.minY + 0.01), f.maxY))
        func px(_ p: NSPoint) -> (Int, Int) { (Int(floor((p.x - f.minX) * scale)), Int(floor((f.maxY - p.y) * scale))) }
        let a = px(start), b = px(end)
        let x0 = min(a.0, b.0), x1 = max(a.0, b.0), y0 = min(a.1, b.1), y1 = max(a.1, b.1)
        // Back to points, snapped to whole pixels, for drawing the selection.
        let rect = NSRect(x: f.minX + CGFloat(x0) / scale, y: f.maxY - CGFloat(y1 + 1) / scale,
                          width: CGFloat(x1 - x0 + 1) / scale, height: CGFloat(y1 - y0 + 1) / scale)
        return (s, fr, x0, y0, x1, y1, rect)
    }

    private func areaColorFor(_ a: (screen: NSScreen, frame: CapturedFrame, x0: Int, y0: Int, x1: Int, y1: Int, rect: NSRect), maxSamples: Int) -> PickedColor {
        let cs = a.frame.colorSpace ?? a.screen.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let rgb = FrameReader.average(a.frame.buffer, x0: a.x0, y0: a.y0, x1: a.x1, y1: a.y1, maxSamples: maxSamples)
        return PickedColor(components: rgb, source: cs, space: settings.colorSpace)
    }

    /// Final, full-precision average when the button is released.
    private func finishArea(from start: NSPoint) -> (color: PickedColor, center: NSPoint)? {
        catchers.forEach { $0.setSelection(nil); $0.setAreaChip(color: nil, text: nil, near: .zero) }
        areaDragging = false
        guard let a = areaPixels(from: start) else { return nil }
        let c = areaColorFor(a, maxSamples: 4_000_000)
        return (c, NSPoint(x: a.rect.midX, y: a.rect.midY))
    }

    /// Freeze the image (to catch hover states and menus) or unfreeze.
    var isFrozen: Bool { frozen != nil }
    /// Tests only: behave as if "Keep picking" were on, without touching the user's settings.
    var keepOpenOverride = false

    func toggleFreeze() {
        if frozen != nil {
            frozen = nil
            flash(String(localized: "Live"))
        } else {
            var f: [CGDirectDisplayID: CapturedFrame] = [:]
            for s in NSScreen.screens { if let fr = capture.frame(for: s.displayID) { f[s.displayID] = fr } }
            frozen = f
            flash(String(localized: "Frozen · press F to resume"), seconds: 1.4)
        }
    }

    // MARK: Input

    private func installMonitors() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
                                           .scrollWheel, .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
                                           .otherMouseDown, .otherMouseUp, .keyDown, .keyUp, .flagsChanged]
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { event in
            MainActor.assumeIsolated { PickerController.shared.handle(event) }
            return nil
        }
        // Fallback in case activation was refused and events go elsewhere.
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .flagsChanged, .scrollWheel]) { event in
            MainActor.assumeIsolated { PickerController.shared.handle(event) }
        }
        resignObserver = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let c = PickerController.shared
                guard c.isActive else { return }
                // Right after opening, macOS may still be handing focus back to the app from a previous pick.
                if Date().timeIntervalSince(c.beganAt) < 1.0 {
                    NSApp.activate(ignoringOtherApps: true)
                    return
                }
                if c.becameActive { c.lastEndReason = "resigned active (frontmost: \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"))"; c.end(restoreFocus: false) }
            }
        }
    }

    func handle(_ event: NSEvent) {
        guard isActive else { return }
        if NSApp.isActive { becameActive = true }
        switch event.type {
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            let moved = event.deltaX != 0 || event.deltaY != 0
            if precision {
                let f = CGFloat(settings.precisionSpeed)
                if moved { movePosition(to: NSPoint(x: pos.x + event.deltaX * f, y: pos.y - event.deltaY * f), warp: true) }
            } else if pinned {
                // Ignore tiny jitter from a resting hand; real movement takes over again.
                pinnedDrift.x += event.deltaX; pinnedDrift.y += event.deltaY
                if abs(pinnedDrift.x) + abs(pinnedDrift.y) > 2 {
                    pinned = false
                    movePosition(to: NSPoint(x: pos.x + pinnedDrift.x, y: pos.y - pinnedDrift.y), warp: true)
                }
            } else {
                pos = NSEvent.mouseLocation
            }
            if event.type == .leftMouseDragged, let start = pressPoint, !areaDragging,
               hypot(pos.x - start.x, pos.y - start.y) > 3 {
                areaDragging = true
            }
            render()
        case .scrollWheel:
            handleScroll(event)
        case .leftMouseDown:
            pressPoint = pos
            areaDragging = false
        case .leftMouseUp:
            guard let start = pressPoint else { break }
            pressPoint = nil
            if areaDragging, let avg = finishArea(from: start) {
                pick(with: event.modifierFlags, color: avg.color, at: avg.center)
            } else {
                pick(with: event.modifierFlags)
            }
        case .rightMouseDown, .otherMouseDown:
            cancel()
        case .keyDown:
            handleKey(event)
        case .flagsChanged:
            modifiers = event.modifierFlags
            setPrecision(event.modifierFlags.contains(.shift))
            render()
        default:
            break
        }
    }

    private func handleKey(_ e: NSEvent) {
        if e.keyCode == 43 && e.modifierFlags.contains(.command) {   // ⌘, → Settings
            cancel(restoreFocus: false)
            SettingsWindowController.shared.show()
            return
        }
        switch e.keyCode {
        case 53: cancel()                                   // Esc
        case 3: toggleFreeze()                              // F
        case 36, 76, 49: pick(with: e.modifierFlags)        // Return, Enter, Space
        case 123: stepPixel(dx: -1, dy: 0, big: e.modifierFlags.contains(.shift))
        case 124: stepPixel(dx: 1, dy: 0, big: e.modifierFlags.contains(.shift))
        case 125: stepPixel(dx: 0, dy: 1, big: e.modifierFlags.contains(.shift))
        case 126: stepPixel(dx: 0, dy: -1, big: e.modifierFlags.contains(.shift))
        case 24, 69: stepZoom(1)                            // = / keypad +
        case 27, 78: stepZoom(-1)                           // - / keypad -
        default: break
        }
    }

    private func handleScroll(_ e: NSEvent) {
        let need = settings.zoomModifier.flags
        if !need.isEmpty && !e.modifierFlags.contains(need) { return }
        // Ignore inertial scrolling so zoom stops exactly when your fingers do.
        if !e.momentumPhase.isEmpty { return }
        var dy = e.scrollingDeltaY
        if abs(e.scrollingDeltaX) > abs(dy) * 2 { return }
        if e.isDirectionInvertedFromDevice { dy = -dy }
        if settings.invertScroll { dy = -dy }
        let speed = CGFloat(settings.zoomSpeed)
        if e.hasPreciseScrollingDeltas {
            if e.phase == .began { scrollAccum = 0 }
            scrollAccum += dy * speed
            let threshold: CGFloat = 26
            while abs(scrollAccum) >= threshold {
                let dir = scrollAccum > 0 ? 1 : -1
                stepZoom(dir)
                scrollAccum -= CGFloat(dir) * threshold
            }
        } else if dy != 0 {
            scrollAccum += (dy > 0 ? 1 : -1) * speed
            while abs(scrollAccum) >= 1 {
                let dir = scrollAccum > 0 ? 1 : -1
                stepZoom(dir)
                scrollAccum -= CGFloat(dir)
            }
        }
    }

    private func stepZoom(_ dir: Int) {
        let levels = Settings.zoomLevels
        let idx = levels.firstIndex(of: zoom) ?? levels.firstIndex(of: Settings.defaultZoom)!
        let next = min(max(idx + dir, 0), levels.count - 1)
        guard next != idx else { return }
        zoom = levels[next]
        zoomBadgeUntil = Date().addingTimeInterval(0.7)
        render()
    }

    /// Arrow keys: move exactly one captured pixel (⇧: 10 pixels).
    func stepPixel(dx: Int, dy: Int, big: Bool) {
        let s = screen(for: pos)
        let scale = pixelScale(for: s)
        let mult = big ? 10 : 1
        let f = s.frame
        let px = floor((pos.x - f.minX) * scale) + CGFloat(dx * mult)
        let py = floor((f.maxY - pos.y) * scale) + CGFloat(dy * mult)
        movePosition(to: NSPoint(x: f.minX + (px + 0.5) / scale, y: f.maxY - (py + 0.5) / scale), warp: true)
        pinned = true
        pinnedDrift = .zero
        render()
    }

    private func setPrecision(_ on: Bool) {
        guard on != precision else { return }
        precision = on
        // Decouple the hardware from the cursor so we can apply our own (slowed-down) deltas.
        CGAssociateMouseAndMouseCursorPosition(on ? 0 : 1)
        if !on { CGWarpMouseCursorPosition(cgPoint(pos)); pinned = true; pinnedDrift = .zero }
    }

    private func movePosition(to p: NSPoint, warp: Bool) {
        pos = clampToScreens(p)
        if warp {
            if let src = CGEventSource(stateID: .combinedSessionState) { src.localEventsSuppressionInterval = 0 }
            CGWarpMouseCursorPosition(cgPoint(pos))
        }
    }

    // MARK: Rendering

    private func tick() {
        guard isActive else { return }
        if NSApp.isActive { becameActive = true }
        if !precision && !pinned { pos = NSEvent.mouseLocation }
        if displayZoom != zoom {
            if settings.smoothZoom {
                // Ease in log space so every step feels equally fast.
                let next = exp(log(displayZoom) + (log(zoom) - log(displayZoom)) * 0.28)
                displayZoom = abs(next - zoom) < 0.02 ? zoom : next
            } else {
                displayZoom = zoom
            }
        }
        render()
    }

    func render(force: Bool = false) {
        guard isActive else { return }
        let s = screen(for: pos)
        loupeWindow.center(on: pos)

        guard let frame = frozen?[s.displayID] ?? capture.frame(for: s.displayID) else { return }

        let scale = pixelScale(for: s, frame: frame)
        let f = s.frame
        let w = CVPixelBufferGetWidth(frame.buffer), h = CVPixelBufferGetHeight(frame.buffer)
        let px = min(max(Int(floor((pos.x - f.minX) * scale)), 0), w - 1)
        let py = min(max(Int(floor((f.maxY - pos.y) * scale)), 0), h - 1)

        tickIfNeeded(display: s.displayID, px: px, py: py)

        let flags = modifiers
        let showBadge = Date() < zoomBadgeUntil
        let labelFormat = settings.format(for: flags)
        let flashing = flashText != nil && Date() < flashUntil
        let labelKey = "\(labelFormat.rawValue)|\(showBadge)|\(settings.colorSpace.rawValue)|\(flashing ? flashText! : "")|\(pairStep)|\(areaDragging)|\(pressPoint.map { "\($0.x),\($0.y)" } ?? "")"
        let key = RenderKey(display: s.displayID, px: px, py: py, gen: frame.generation, zoom: (displayZoom * 100).rounded() / 100, label: labelKey)
        if !force && key == renderKey { return }
        renderKey = key

        // Points per captured pixel: `zoom` physical pixels per captured pixel.
        let ppp = CGFloat(displayZoom) / s.backingScaleFactor
        let d = CGFloat(settings.loupeSize)
        var n = Int(ceil(d / ppp)) + 2
        if n % 2 == 0 { n += 1 }

        let colorSpace = frame.colorSpace ?? s.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let sample = settings.sampleSize.rawValue
        let result = FrameReader.read(frame.buffer, cx: px, cy: py, n: n, sample: sample, colorSpace: colorSpace)
        let color = PickedColor(components: result.rgb, source: colorSpace, space: settings.colorSpace)
        current = color

        var label: String?, symbols: [String] = []
        if flashing {
            label = flashText
        } else if settings.showLabel || showBadge || mode != .copy {
            if showBadge {
                label = "\(Int(zoom))×"
            } else {
                let fmt = labelFormat.isCompact ? labelFormat : .hex
                var text = fmt.string(color)
                switch mode {
                case .copy:
                    if labelFormat != settings.primaryFormat.resolved { text = "\(labelFormat.title): " + text }
                case .compare:
                    if let ref = compareReference {
                        let dE = ColorDifference.deltaE(ref, color)
                        text = String(format: "ΔE %.1f · %@ · ", dE, ColorDifference.verdict(dE)) + ColorFormat.hex.string(color)
                    }
                case .contrastPair:
                    text = (pairStep == 0 ? String(localized: "Text") : String(localized: "Background")) + ": " + ColorFormat.hex.string(color)
                case .contrastSlot(let slot):
                    text = (slot == .text ? String(localized: "Text") : String(localized: "Background")) + ": " + ColorFormat.hex.string(color)
                }
                if settings.showNameInLoupe { text += " · " + color.displayName }
                if frozen != nil { symbols.append("snowflake") }
                if settings.warnOutOfGamut && color.outOfGamut {
                    symbols.insert("exclamationmark.triangle", at: 0)
                    // Show the exact wide-gamut value the clipped one stands in for.
                    if settings.colorSpace != .displayP3 && settings.colorSpace != .displayNative {
                        text += " · P3 " + ColorFormat.hex.string(color.inSpace(.displayP3))
                    }
                }
                label = text
            }
        }
        var ring = color.displayColor
        if areaDragging, let start = pressPoint, let a = areaPixels(from: start) {
            let avg = areaColorFor(a, maxSamples: 40_000)
            areaColor = avg
            current = avg
            ring = avg.displayColor
            let fmt = labelFormat.isCompact ? labelFormat : .hex
            let chipText = fmt.string(avg) + "  \(a.x1 - a.x0 + 1)×\(a.y1 - a.y0 + 1) px"
            for c in catchers {
                let mine = c.screen == a.screen
                c.setSelection(mine ? a.rect : nil)
                c.setAreaChip(color: mine ? avg.displayColor : nil, text: mine ? chipText : nil, near: pos)
            }
            label = String(localized: "Average") + " · " + fmt.string(avg)
        }
        // While selecting an area the loupe steps aside so the whole selection stays visible.
        let wantAlpha: CGFloat = areaDragging ? 0 : 1
        if loupeWindow.alphaValue != wantAlpha { loupeWindow.alphaValue = wantAlpha }
        loupeWindow.loupe.update(image: result.image, n: n, ppp: ppp, sample: sample, showGrid: settings.showGrid,
                                 ringColor: ring, compareColor: mode == .compare ? compareReference?.displayColor : nil, symbols: symbols, label: label)
    }

    /// A light trackpad tick each time the loupe lands on a new pixel (Force Touch trackpads only).
    private func tickIfNeeded(display: CGDirectDisplayID, px: Int, py: Int) {
        defer { lastTickPixel = (display, px, py) }
        guard let last = lastTickPixel, last != (display, px, py) else { return }
        switch settings.hapticTicks {
        case .off: return
        case .precision: guard precision || pinned else { return }
        case .always: break
        }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastTickTime > 0.012 else { return }   // fast moves would otherwise buzz
        lastTickTime = now
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    /// The captured pixel under the loupe (for tests).
    var currentPixel: (Int, Int) {
        let s = screen(for: pos), scale = pixelScale(for: s), f = s.frame
        return (Int(floor((pos.x - f.minX) * scale)), Int(floor((f.maxY - pos.y) * scale)))
    }

    // MARK: Geometry helpers

    private func screen(for p: NSPoint) -> NSScreen {
        if let s = NSScreen.screens.first(where: { NSMouseInRect(p, $0.frame, false) }) { return s }
        return NSScreen.screens.min { distance(p, $0.frame) < distance(p, $1.frame) } ?? NSScreen.main!
    }

    private func distance(_ p: NSPoint, _ r: NSRect) -> CGFloat {
        let dx = max(r.minX - p.x, 0, p.x - r.maxX), dy = max(r.minY - p.y, 0, p.y - r.maxY)
        return dx * dx + dy * dy
    }

    private func clampToScreens(_ p: NSPoint) -> NSPoint {
        if NSScreen.screens.contains(where: { NSMouseInRect(p, $0.frame, false) }) { return p }
        let r = screen(for: p).frame
        return NSPoint(x: min(max(p.x, r.minX), r.maxX - 0.01), y: min(max(p.y, r.minY + 0.01), r.maxY))
    }

    private func pixelScale(for s: NSScreen, frame: CapturedFrame? = nil) -> CGFloat {
        if let fr = frame ?? capture.frame(for: s.displayID) {
            return CGFloat(CVPixelBufferGetWidth(fr.buffer)) / s.frame.width
        }
        return s.backingScaleFactor
    }

    private func cgPoint(_ p: NSPoint) -> CGPoint {
        let primaryHeight = NSScreen.screens.first?.frame.maxY ?? 0
        return CGPoint(x: p.x, y: primaryHeight - p.y)
    }
}

/// Hides the cursor reliably, even if macOS hasn't finished activating us yet.
enum CursorHider {
    private static var hidden = false

    static func hide() {
        guard !hidden else { return }
        allowBackgroundCursorControl()
        CGDisplayHideCursor(CGMainDisplayID())
        hidden = true
    }

    static func show() {
        guard hidden else { return }
        CGDisplayShowCursor(CGMainDisplayID())
        hidden = false
    }

    private static var didAllow = false
    private static func allowBackgroundCursorControl() {
        guard !didAllow else { return }
        didAllow = true
        typealias ConnFn = @convention(c) () -> Int32
        typealias SetFn = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        guard let h = dlopen(nil, RTLD_LAZY),
              let c = dlsym(h, "_CGSDefaultConnection"),
              let s = dlsym(h, "CGSSetConnectionProperty") else { return }
        let conn = unsafeBitCast(c, to: ConnFn.self)()
        _ = unsafeBitCast(s, to: SetFn.self)(conn, conn, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }
}
