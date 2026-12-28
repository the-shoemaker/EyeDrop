import AppKit
import QuartzCore

/// After copying: a small target marker on the exact spot you picked, and a pill just below it
/// filled with the picked color, showing what was copied.
@MainActor
final class PillPresenter {
    static let shared = PillPresenter()

    private let window: NSWindow
    private let root = CALayer()
    private let marker = CAShapeLayer()
    private let markerOutline = CAShapeLayer()
    private let markerDot = CALayer()
    private let pill = CALayer()
    private let text = CATextLayer()
    private var hideWork: DispatchWorkItem?

    private let font = NSFont.monospacedSystemFont(ofSize: 13, weight: .semibold)
    private let pad: CGFloat = 20          // room for shadows
    private let markerRadius: CGFloat = 7
    private let gap: CGFloat = 8            // marker → pill
    private let pillHeight: CGFloat = 28

    var windowNumber: Int { window.windowNumber }

    private init() {
        window = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.hidesOnDeactivate = false

        let view = NSView()
        view.wantsLayer = true
        view.layer!.addSublayer(root)
        window.contentView = view
        root.anchorPoint = .zero

        markerOutline.fillColor = nil
        markerOutline.strokeColor = NSColor(white: 0, alpha: 0.55).cgColor
        markerOutline.lineWidth = 3.5
        marker.fillColor = nil
        marker.strokeColor = NSColor.white.cgColor
        marker.lineWidth = 2
        markerDot.cornerRadius = 1.5
        markerDot.backgroundColor = NSColor.white.cgColor
        markerDot.borderColor = NSColor(white: 0, alpha: 0.5).cgColor
        markerDot.borderWidth = 0.5

        pill.cornerRadius = pillHeight / 2
        pill.cornerCurve = .continuous
        pill.borderWidth = 1
        pill.shadowColor = NSColor.black.cgColor
        pill.shadowOpacity = 0.28
        pill.shadowRadius = 8
        pill.shadowOffset = CGSize(width: 0, height: -2)
        text.font = font
        text.fontSize = font.pointSize
        text.alignmentMode = .center

        for l in [markerOutline, marker, markerDot, pill] as [CALayer] { root.addSublayer(l) }
        pill.addSublayer(text)
        for l in [root, marker, markerOutline, markerDot, pill, text] as [CALayer] {
            l.actions = ["position": NSNull(), "bounds": NSNull(), "path": NSNull(), "backgroundColor": NSNull(),
                         "string": NSNull(), "foregroundColor": NSNull(), "borderColor": NSNull(), "frame": NSNull()]
        }
    }

    func show(color: PickedColor, text label: String, at point: NSPoint, duration: Double) {
        hideWork?.cancel()
        let scale = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) })?.backingScaleFactor ?? 2
        let textWidth = ceil((label as NSString).size(withAttributes: [.font: font]).width)
        let pillWidth = textWidth + 28
        // Window: marker on one side, pill beside it (right by default, left when the right edge is too close).
        let width = pad + markerRadius * 2 + gap + pillWidth + pad
        let height = pad + max(pillHeight, markerRadius * 2) + pad
        var pillOnRight = true
        if let screen = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }),
           point.x + markerRadius + gap + pillWidth + 6 > screen.frame.maxX {
            pillOnRight = false
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.frame = CGRect(x: 0, y: 0, width: width, height: height)
        let mc = CGPoint(x: pillOnRight ? pad + markerRadius : width - pad - markerRadius, y: height / 2)
        let pillX = pillOnRight ? mc.x + markerRadius + gap : mc.x - markerRadius - gap - pillWidth
        var pillY = mc.y - pillHeight / 2
        // Near the top/bottom edge, slide the pill (not the marker) back onto the screen.
        if let screen = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }) {
            let margin: CGFloat = 6
            let top = point.y + pillHeight / 2, bottom = point.y - pillHeight / 2
            if top > screen.frame.maxY - margin { pillY -= top - (screen.frame.maxY - margin) }
            if bottom < screen.frame.minY + margin { pillY += (screen.frame.minY + margin) - bottom }
        }
        let origin = NSPoint(x: point.x - mc.x, y: point.y - mc.y)
        let ring = CGPath(ellipseIn: CGRect(x: mc.x - markerRadius + 1, y: mc.y - markerRadius + 1,
                                            width: markerRadius * 2 - 2, height: markerRadius * 2 - 2), transform: nil)
        for l in [marker, markerOutline] { l.frame = root.bounds; l.path = ring; l.contentsScale = scale }
        markerDot.frame = CGRect(x: mc.x - 1.5, y: mc.y - 1.5, width: 3, height: 3)

        let readable = color.readableTextIsDark ? NSColor(white: 0, alpha: 0.88) : NSColor.white
        pill.frame = CGRect(x: pillX.rounded(), y: pillY.rounded(), width: pillWidth, height: pillHeight)
        pill.backgroundColor = color.displayColor
        pill.borderColor = (color.readableTextIsDark ? NSColor(white: 0, alpha: 0.18) : NSColor(white: 1, alpha: 0.28)).cgColor
        text.string = label
        text.foregroundColor = readable.cgColor
        text.contentsScale = scale
        let th = ceil(font.ascender - font.descender)
        text.frame = CGRect(x: 0, y: ((pillHeight - th) / 2).rounded(), width: pillWidth, height: th)
        CATransaction.commit()

        window.setFrame(NSRect(origin: origin, size: CGSize(width: width, height: height)).integral, display: false)
        window.alphaValue = 1
        window.orderFrontRegardless()

        // Pop in: fade + settle toward the marker.
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0; fade.toValue = 1; fade.duration = 0.14
        root.add(fade, forKey: "fade")
        let slide = CASpringAnimation(keyPath: "position.x")
        slide.fromValue = pill.position.x + (pillOnRight ? -6 : 6)
        slide.toValue = pill.position.x
        slide.damping = 16; slide.stiffness = 300
        slide.duration = slide.settlingDuration
        pill.add(slide, forKey: "slide")

        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.3
                self.window.animator().alphaValue = 0
            }, completionHandler: {
                MainActor.assumeIsolated {
                    if self.window.alphaValue < 0.01 { self.window.orderOut(nil) }
                }
            })
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }
}

extension PickedColor {
    /// WCAG: pick whichever text color (near-black or white) has the higher contrast on this color.
    var readableTextIsDark: Bool {
        guard let srgb = displayColor.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .relativeColorimetric, options: nil)?.components,
              srgb.count >= 3 else { return isLight }
        func lin(_ v: CGFloat) -> Double { let v = Double(v); return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let L = 0.2126 * lin(srgb[0]) + 0.7152 * lin(srgb[1]) + 0.0722 * lin(srgb[2])
        let contrastWhite = 1.05 / (L + 0.05)
        let contrastBlack = (L + 0.05) / 0.05
        return contrastBlack > contrastWhite
    }
}
