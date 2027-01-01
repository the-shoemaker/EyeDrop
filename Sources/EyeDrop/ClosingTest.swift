import AppKit

/// `EyeDrop --test-closing <file>`: whatever is closing can be opened again at once, and nothing it leaves behind hits the new one.
/// Everything stays behind the desktop picture.
@MainActor
enum ClosingTest {
    private static let hidden = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)

    static func run(path: String) {
        guard UserDefaults.testSuite != nil else { exit(2) }
        var lines: [String] = [], failed = 0
        func check(_ name: String, _ ok: Bool, _ note: String = "") { lines.append("\(ok ? "PASS" : "FAIL")  \(name)\(note.isEmpty ? "" : "  (\(note))")"); if !ok { failed += 1 } }
        func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
        func color(_ v: Double) -> PickedColor { .fromSRGB((v, 0.4, 0.6), space: .sRGB) }
        HistoryStore.shared.add(color(0.2), copied: "#336699")

        Task { @MainActor in
            // The floating window.
            let floating = FloatingHistoryPanel.shared
            for gap in [0.0, 0.05, 0.15] {
                HistoryPresenter.show(); await wait(0.4)
                let began = Date(); HistoryPresenter.toggle(); let took = Date().timeIntervalSince(began)
                check("closing holds nothing up", took < 0.05, "\(Int(took * 1000)) ms"); await wait(gap)
                check("floating window gone \(gap) s after closing", !floating.isVisible)
                HistoryPresenter.toggle(); await wait(0.6)
                check("floating window open again after \(gap) s", floating.isVisible && floating.window?.contentViewController != nil)
                floating.close(); floating.close(); await wait(0.1)
                check("closed twice, stays closed", !floating.isVisible)
            }

            // The popover of the menu bar icon.
            let anchor = TestWindow(contentRect: NSRect(x: 400, y: 600, width: 60, height: 24), styleMask: [.borderless], backing: .buffered, defer: false)
            anchor.isReleasedWhenClosed = false
            anchor.present()
            let status = StatusItemController.shared
            status.testAnchor = anchor.contentView
            @MainActor func popoverWindow() -> NSWindow? { status.popover?.contentViewController?.view.window }
            for gap in [0.0, 0.05, 0.15] {
                HistoryPresenter.show()
                guard let w = popoverWindow(), w.level <= hidden else { check("popover stays behind the desktop picture", false, "level \(popoverWindow()?.level.rawValue ?? 0)"); break }
                await wait(0.6)
                HistoryPresenter.toggle(); await wait(gap)
                HistoryPresenter.toggle(); await wait(0.8)
                check("popover open again after \(gap) s", status.isPopoverShown && popoverWindow()?.isVisible == true)
                if status.isPopoverShown { status.closePopover(); status.closePopover() }
                await wait(0.6)
                check("popover closed twice, stays closed", !status.isPopoverShown && !(popoverWindow()?.isVisible ?? false))
                // Closed while it's still opening.
                HistoryPresenter.show(); await wait(0.05); status.closePopover(); await wait(0.8)
                check("popover closed while it opens", !status.isPopoverShown)
            }
            anchor.orderOut(nil)
            status.testAnchor = nil

            // The pill: a new one while the last one fades away.
            let pill = PillPresenter.shared
            pill.window.level = hidden
            for gap in [0.02, 0.1, 0.2, 0.28] {
                pill.show(color: color(0.3), text: "#4D6699", at: NSPoint(x: 400, y: 400), duration: 0.1)
                await wait(0.1 + gap)
                pill.show(color: color(0.9), text: "#E66699", at: NSPoint(x: 500, y: 400), duration: 1.2)
                var lowest = 1.0
                for _ in 0..<40 { await wait(0.02); lowest = min(lowest, pill.window.isVisible ? pill.window.alphaValue : 0) }
                check("new pill \(gap) s into the fade stays", lowest > 0.99, "lowest \(String(format: "%.2f", lowest))")
                await wait(1.2)
                check("and goes by itself", !pill.window.isVisible)
            }
            lines.append(failed == 0 ? "ALL PASSED" : "\(failed) FAILED")
            try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
            exit(failed == 0 ? 0 : 1)
        }
    }
}
