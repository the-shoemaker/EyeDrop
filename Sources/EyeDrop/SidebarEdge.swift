import AppKit

/// The settings sidebar can be dragged wider or narrower. A double click on its edge glides back to the usual width;
/// the system would make it as wide as it may get.
@MainActor
final class SidebarEdge {
    nonisolated static let narrowest: CGFloat = 180, usual: CGFloat = 200, widest: CGFloat = 300

    private var monitor: Any?
    private var glide: Task<Void, Never>?

    func watch(_ window: NSWindow) {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self, weak window] event in
            let taken = MainActor.assumeIsolated {
                guard let self, let window, event.window === window else { return false }
                return self.takes(event, in: window)
            }
            return taken ? nil : event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        glide?.cancel()
    }

    private func takes(_ event: NSEvent, in window: NSWindow) -> Bool {
        glide?.cancel()
        guard event.clickCount == 2, let split = Self.split(in: window), let side = split.arrangedSubviews.first,
              !split.isSubviewCollapsed(side) else { return false }
        // Only where the pointer turns into the arrows, and not up in the title bar.
        guard abs(split.convert(event.locationInWindow, from: nil).x - side.frame.maxX) <= 5,
              window.contentLayoutRect.contains(event.locationInWindow) else { return false }
        reset(split, from: side.frame.width)
        return true
    }

    func reset(_ split: NSSplitView, from: CGFloat) {
        guard abs(from - Self.usual) > 1 else { return }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { split.setPosition(Self.usual, ofDividerAt: 0); return }
        glide = Task {
            let start = CACurrentMediaTime(), length = 0.28
            while !Task.isCancelled {
                let t = min((CACurrentMediaTime() - start) / length, 1), eased = 1 - pow(1 - t, 3)
                split.setPosition(from + (Self.usual - from) * eased, ofDividerAt: 0)
                if t >= 1 { break }
                try? await Task.sleep(nanoseconds: 8_000_000)
            }
        }
    }

    static func split(in window: NSWindow) -> NSSplitView? { window.contentView.flatMap(find) }
    private static func find(_ view: NSView) -> NSSplitView? {
        if let split = view as? NSSplitView, split.isVertical { return split }
        return view.subviews.lazy.compactMap(find).first
    }
}
