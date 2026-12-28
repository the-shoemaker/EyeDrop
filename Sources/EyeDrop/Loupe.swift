import AppKit
import QuartzCore

/// Borderless, click-through window that hosts the loupe and follows the cursor.
final class LoupeWindow: NSWindow {
    let loupe = LoupeView()

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        sharingType = .none
        isReleasedWhenClosed = false
        animationBehavior = .none
        contentView = loupe
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    func configure(diameter d: CGFloat, shape: LoupeShape) {
        let size = LoupeView.size(for: d)
        loupe.configure(diameter: d, shape: shape)
        setFrame(NSRect(origin: frame.origin, size: size), display: false)
        loupe.frame = NSRect(origin: .zero, size: size)
    }

    /// Place the window so the loupe's center sits exactly on `point` (global, points).
    func center(on point: NSPoint) {
        let c = loupe.loupeCenter
        setFrameOrigin(NSPoint(x: (point.x - c.x).rounded(), y: (point.y - c.y).rounded()))
    }
}

/// Full-screen invisible window that swallows input while picking.
final class CatcherWindow: NSWindow {
    private let selectionDark = CAShapeLayer()
    private let selectionLight = CAShapeLayer()
    private let chip = CALayer()
    private let chipSwatch = CALayer()
    private let chipText = CATextLayer()
    private let chipFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold)

    /// Small label next to the cursor while dragging: average color swatch + value (global coordinates).
    func setAreaChip(color: CGColor?, text: String?, near point: NSPoint) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let color, let text, let layer = contentView?.layer else { chip.isHidden = true; return }
        if chip.superlayer == nil {
            chip.backgroundColor = NSColor(white: 0.07, alpha: 0.86).cgColor
            chip.cornerRadius = 13
            chip.cornerCurve = .continuous
            chip.borderColor = NSColor(white: 1, alpha: 0.16).cgColor
            chip.borderWidth = 0.5
            chip.shadowColor = NSColor.black.cgColor
            chip.shadowOpacity = 0.3; chip.shadowRadius = 6; chip.shadowOffset = CGSize(width: 0, height: -2)
            chipSwatch.cornerRadius = 7
            chipSwatch.borderColor = NSColor(white: 1, alpha: 0.5).cgColor
            chipSwatch.borderWidth = 1
            chipText.font = chipFont
            chipText.fontSize = chipFont.pointSize
            chipText.foregroundColor = NSColor.white.cgColor
            chipText.contentsScale = backingScaleFactor
            chip.addSublayer(chipSwatch)
            chip.addSublayer(chipText)
            layer.addSublayer(chip)
        }
        let textW = ceil((text as NSString).size(withAttributes: [.font: chipFont]).width)
        let w = 8 + 14 + 8 + textW + 12, h: CGFloat = 26
        // Below-right of the cursor; flip inward near the screen edges.
        var x = point.x - frame.minX + 16, y = point.y - frame.minY - 16 - h
        if x + w > frame.width - 4 { x = point.x - frame.minX - 16 - w }
        if y < 4 { y = point.y - frame.minY + 16 }
        chip.frame = CGRect(x: x.rounded(), y: y.rounded(), width: w, height: h)
        chipSwatch.frame = CGRect(x: 8, y: (h - 14) / 2, width: 14, height: 14)
        chipSwatch.backgroundColor = color
        let th = ceil(chipFont.ascender - chipFont.descender)
        chipText.frame = CGRect(x: 30, y: ((h - th) / 2).rounded(), width: textW + 2, height: th)
        chipText.string = text
        chip.isHidden = false
    }

    /// Shows the drag-to-average rectangle (global coordinates), or hides it with nil.
    func setSelection(_ rect: NSRect?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let rect, let layer = contentView?.layer else {
            selectionDark.isHidden = true; selectionLight.isHidden = true
            return
        }
        if selectionDark.superlayer == nil {
            selectionDark.fillColor = NSColor(white: 1, alpha: 0.08).cgColor
            selectionDark.strokeColor = NSColor(white: 0, alpha: 0.7).cgColor
            selectionDark.lineWidth = 1
            selectionLight.fillColor = nil
            selectionLight.strokeColor = NSColor.white.cgColor
            selectionLight.lineWidth = 1
            selectionLight.lineDashPattern = [5, 4]
            let ants = CABasicAnimation(keyPath: "lineDashPhase")
            ants.fromValue = 0; ants.toValue = 9; ants.duration = 0.45; ants.repeatCount = .infinity
            selectionLight.add(ants, forKey: "ants")
            layer.addSublayer(selectionDark)
            layer.addSublayer(selectionLight)
        }
        let local = NSRect(x: rect.minX - frame.minX, y: rect.minY - frame.minY, width: rect.width, height: rect.height).integral.insetBy(dx: 0.5, dy: 0.5)
        let path = CGPath(rect: local, transform: nil)
        selectionDark.frame = layer.bounds; selectionLight.frame = layer.bounds
        selectionDark.path = path; selectionLight.path = path
        selectionDark.isHidden = false; selectionLight.isHidden = false
        if selectionLight.animation(forKey: "ants") == nil {
            let ants = CABasicAnimation(keyPath: "lineDashPhase")
            ants.fromValue = 0; ants.toValue = 9; ants.duration = 0.45; ants.repeatCount = .infinity
            selectionLight.add(ants, forKey: "ants")
        }
    }

    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        setFrame(screen.frame, display: false)
        isOpaque = false
        backgroundColor = NSColor(white: 0, alpha: 0.001)
        hasShadow = false
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        sharingType = .none
        isReleasedWhenClosed = false
        animationBehavior = .none
        contentView?.wantsLayer = true
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Layer-based magnifier (circle or squircle). Everything is CALayers, so updates are cheap.
final class LoupeView: NSView {
    static let margin: CGFloat = 28
    static let gap: CGFloat = 12
    static let labelHeight: CGFloat = 28
    static let minWidth: CGFloat = 540
    static let ringWidth: CGFloat = 5

    static func size(for d: CGFloat) -> CGSize {
        CGSize(width: max(d + 2 * margin, minWidth), height: margin + d + gap + labelHeight + margin)
    }

    private(set) var diameter: CGFloat = 220
    private(set) var shape: LoupeShape = .circle

    /// Derived from the diameter only, so window placement never depends on layout timing.
    var loupeCenter: CGPoint {
        let size = Self.size(for: diameter)
        return CGPoint(x: size.width / 2, y: size.height - Self.margin - diameter / 2)
    }

    private let root = CALayer()
    private let ambientShadow = CAShapeLayer()
    private let contactShadow = CAShapeLayer()
    private let clipLayer = CALayer()
    private let clipMask = CAShapeLayer()
    private let imageLayer = CALayer()
    private let gridLayer = CAShapeLayer()
    private let centerOuter = CAShapeLayer()
    private let centerInner = CAShapeLayer()
    private let ringLayer = CAShapeLayer()
    /// Left half of the ring in compare mode: the previous color.
    private let compareRing = CAShapeLayer()
    private let compareMask = CALayer()
    private let compareDivider = CAShapeLayer()
    private let rimGloss = CAGradientLayer()
    private let rimGlossMask = CAShapeLayer()
    private let innerLight = CAShapeLayer()
    private let innerDark = CAShapeLayer()
    private let outerBorder = CAShapeLayer()
    private let labelBg = CALayer()
    private let labelDot = CALayer()
    private let labelText = CATextLayer()
    /// SF Symbols before the text: frozen screen, color out of gamut.
    private let labelIcons = [CALayer(), CALayer()]
    private static var icons: [String: NSImage] = [:]
    private static func icon(_ name: String) -> NSImage? {
        if let known = icons[name] { return known }
        let look = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold).applying(.init(paletteColors: [.white]))
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(look)
        icons[name] = image
        return image
    }

    private var needsLayoutLayers = true
    private var lastGeometry: (n: Int, ppp: CGFloat, sample: Int, grid: Bool)?
    private let labelFont = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .semibold)

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        root.anchorPoint = .zero
        layer!.addSublayer(root)

        ambientShadow.fillColor = NSColor.black.cgColor
        ambientShadow.shadowColor = NSColor.black.cgColor
        ambientShadow.shadowOpacity = 0.22
        ambientShadow.shadowRadius = 18
        ambientShadow.shadowOffset = CGSize(width: 0, height: -8)
        contactShadow.fillColor = NSColor.black.cgColor
        contactShadow.shadowColor = NSColor.black.cgColor
        contactShadow.shadowOpacity = 0.35
        contactShadow.shadowRadius = 2.5
        contactShadow.shadowOffset = CGSize(width: 0, height: -1)

        clipLayer.mask = clipMask
        clipLayer.backgroundColor = NSColor(white: 0.12, alpha: 1).cgColor
        imageLayer.magnificationFilter = .nearest
        imageLayer.minificationFilter = .nearest
        imageLayer.contentsGravity = .resize

        gridLayer.fillColor = nil
        gridLayer.strokeColor = NSColor(white: 0, alpha: 0.14).cgColor
        gridLayer.lineWidth = 0.5

        centerOuter.fillColor = nil
        centerOuter.strokeColor = NSColor.white.cgColor
        centerOuter.lineWidth = 3
        centerOuter.shadowColor = NSColor.black.cgColor
        centerOuter.shadowOpacity = 0.35
        centerOuter.shadowRadius = 1.5
        centerOuter.shadowOffset = .zero
        centerInner.fillColor = nil
        centerInner.strokeColor = NSColor(white: 0.05, alpha: 1).cgColor
        centerInner.lineWidth = 1

        ringLayer.fillColor = nil
        ringLayer.lineWidth = Self.ringWidth
        rimGloss.colors = [NSColor(white: 1, alpha: 0.55).cgColor, NSColor(white: 1, alpha: 0.0).cgColor, NSColor(white: 0, alpha: 0.18).cgColor]
        rimGloss.locations = [0, 0.5, 1]
        rimGloss.startPoint = CGPoint(x: 0.5, y: 1)
        rimGloss.endPoint = CGPoint(x: 0.5, y: 0)
        rimGlossMask.fillColor = nil
        rimGlossMask.strokeColor = NSColor.black.cgColor
        rimGlossMask.lineWidth = Self.ringWidth
        rimGloss.mask = rimGlossMask
        innerLight.fillColor = nil
        innerLight.strokeColor = NSColor(white: 1, alpha: 0.6).cgColor
        innerLight.lineWidth = 1
        innerDark.fillColor = nil
        innerDark.strokeColor = NSColor(white: 0, alpha: 0.28).cgColor
        innerDark.lineWidth = 0.5
        outerBorder.fillColor = nil
        outerBorder.strokeColor = NSColor(white: 0, alpha: 0.4).cgColor
        outerBorder.lineWidth = 0.5

        labelBg.backgroundColor = NSColor(white: 0.07, alpha: 0.84).cgColor
        labelBg.cornerRadius = Self.labelHeight / 2
        labelBg.cornerCurve = .continuous
        labelBg.borderColor = NSColor(white: 1, alpha: 0.16).cgColor
        labelBg.borderWidth = 0.5
        labelBg.shadowColor = NSColor.black.cgColor
        labelBg.shadowOpacity = 0.3
        labelBg.shadowRadius = 6
        labelBg.shadowOffset = CGSize(width: 0, height: -2)
        labelDot.cornerRadius = 6
        labelDot.borderColor = NSColor(white: 1, alpha: 0.5).cgColor
        labelDot.borderWidth = 1
        labelText.font = labelFont
        labelText.fontSize = labelFont.pointSize
        labelText.foregroundColor = NSColor.white.cgColor
        labelText.alignmentMode = .center
        labelText.truncationMode = .end

        compareRing.fillColor = nil
        compareRing.lineWidth = Self.ringWidth
        compareMask.backgroundColor = NSColor.black.cgColor
        compareRing.mask = compareMask
        compareRing.isHidden = true
        compareDivider.strokeColor = NSColor(white: 1, alpha: 0.85).cgColor
        compareDivider.lineWidth = 1.5
        compareDivider.isHidden = true
        for l in [ambientShadow, contactShadow, clipLayer, ringLayer, compareRing, compareDivider, innerLight, outerBorder, labelBg] as [CALayer] { root.addSublayer(l) }
        for l in [imageLayer, gridLayer, centerOuter, centerInner] as [CALayer] { clipLayer.addSublayer(l) }
        labelBg.addSublayer(labelText)
        for l in labelIcons { labelBg.addSublayer(l) }
        for l in [root, ambientShadow, contactShadow, clipLayer, clipMask, imageLayer, gridLayer, centerOuter, centerInner, ringLayer, compareRing, compareMask, compareDivider,
                  rimGloss, rimGlossMask, innerLight, innerDark, outerBorder, labelBg, labelDot, labelText] + labelIcons as [CALayer] {
            l.actions = ["contents": NSNull(), "position": NSNull(), "bounds": NSNull(), "path": NSNull(), "backgroundColor": NSNull(),
                         "strokeColor": NSNull(), "hidden": NSNull(), "string": NSNull(), "frame": NSNull(), "shadowPath": NSNull()]
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(diameter d: CGFloat, shape s: LoupeShape) {
        if d != diameter || s != shape { needsLayoutLayers = true }
        diameter = d
        shape = s
    }

    override func setFrameSize(_ newSize: NSSize) { super.setFrameSize(newSize); needsLayoutLayers = true }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let s = window?.backingScaleFactor ?? 2
        for l in [labelText, gridLayer, centerOuter, centerInner, ringLayer, innerLight, innerDark, outerBorder, rimGlossMask, clipMask] as [CALayer] {
            l.contentsScale = s
        }
    }

    private func layoutStatic() {
        guard needsLayoutLayers else { return }
        needsLayoutLayers = false
        let full = Self.size(for: diameter)
        root.frame = CGRect(origin: .zero, size: full)
        let bounds = root.bounds
        let c = loupeCenter
        let rect = CGRect(x: c.x - diameter / 2, y: c.y - diameter / 2, width: diameter, height: diameter)
        let outline = LoupeGeometry.path(in: rect, shape: shape)
        let rw = Self.ringWidth

        for l in [ambientShadow, contactShadow] {
            l.frame = bounds
            l.path = outline
            l.shadowPath = outline
        }
        clipLayer.frame = rect
        clipMask.frame = clipLayer.bounds
        clipMask.path = LoupeGeometry.path(in: clipLayer.bounds, shape: shape)

        let ringPath = LoupeGeometry.path(in: rect.insetBy(dx: rw / 2, dy: rw / 2), shape: shape)
        ringLayer.frame = bounds
        ringLayer.path = ringPath
        compareRing.frame = bounds
        compareRing.path = ringPath
        compareMask.frame = CGRect(x: 0, y: 0, width: c.x, height: bounds.height)
        compareDivider.frame = bounds
        let dividerPath = CGMutablePath()
        dividerPath.move(to: CGPoint(x: c.x, y: rect.maxY - rw - 1)); dividerPath.addLine(to: CGPoint(x: c.x, y: rect.maxY + 1))
        dividerPath.move(to: CGPoint(x: c.x, y: rect.minY - 1)); dividerPath.addLine(to: CGPoint(x: c.x, y: rect.minY + rw + 1))
        compareDivider.path = dividerPath
        rimGloss.frame = rect
        rimGlossMask.frame = rimGloss.bounds
        rimGlossMask.path = LoupeGeometry.path(in: rimGloss.bounds.insetBy(dx: rw / 2, dy: rw / 2), shape: shape)
        innerLight.frame = bounds
        innerLight.path = LoupeGeometry.path(in: rect.insetBy(dx: rw + 0.5, dy: rw + 0.5), shape: shape)
        innerDark.frame = bounds
        innerDark.path = LoupeGeometry.path(in: rect.insetBy(dx: rw + 1.25, dy: rw + 1.25), shape: shape)
        outerBorder.frame = bounds
        outerBorder.path = LoupeGeometry.path(in: rect.insetBy(dx: 0.25, dy: 0.25), shape: shape)
        lastGeometry = nil
    }

    /// - Parameters:
    ///   - n: patch size in captured pixels (odd)
    ///   - ppp: points per captured pixel
    func update(image: CGImage?, n: Int, ppp: CGFloat, sample: Int, showGrid: Bool, ringColor: CGColor?, compareColor: CGColor? = nil, symbols: [String] = [], label: String?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layoutStatic()

        let grid = showGrid && ppp >= 6
        if lastGeometry == nil || lastGeometry! != (n, ppp, sample, grid) {
            lastGeometry = (n, ppp, sample, grid)
            let half = CGFloat(n / 2)
            let side = CGFloat(n) * ppp
            let origin = diameter / 2 - (half + 0.5) * ppp
            imageLayer.frame = CGRect(x: origin, y: origin, width: side, height: side)
            gridLayer.frame = imageLayer.frame
            gridLayer.isHidden = !grid
            if grid {
                let path = CGMutablePath()
                for i in 0...n {
                    let v = CGFloat(i) * ppp
                    path.move(to: CGPoint(x: v, y: 0)); path.addLine(to: CGPoint(x: v, y: side))
                    path.move(to: CGPoint(x: 0, y: v)); path.addLine(to: CGPoint(x: side, y: v))
                }
                gridLayer.path = path
            }
            let box = CGFloat(sample) * ppp
            let boxRect = CGRect(x: diameter / 2 - box / 2, y: diameter / 2 - box / 2, width: box, height: box).insetBy(dx: -1.5, dy: -1.5)
            let r = min(2.5, boxRect.width / 4)
            centerOuter.frame = clipLayer.bounds
            centerInner.frame = clipLayer.bounds
            centerOuter.path = CGPath(roundedRect: boxRect, cornerWidth: r, cornerHeight: r, transform: nil)
            centerInner.path = CGPath(roundedRect: boxRect, cornerWidth: r, cornerHeight: r, transform: nil)
        }
        imageLayer.contents = image
        let ring = ringColor ?? NSColor(white: 0.3, alpha: 1).cgColor
        ringLayer.strokeColor = ring
        compareRing.isHidden = compareColor == nil
        compareDivider.isHidden = compareColor == nil
        if let compareColor { compareRing.strokeColor = compareColor }

        if let label, !label.isEmpty {
            labelBg.isHidden = false
            labelText.string = label
            let textWidth = ceil((label as NSString).size(withAttributes: [.font: labelFont]).width)
            let shown = symbols.prefix(labelIcons.count).compactMap(Self.icon)
            let dotSize: CGFloat = 0, padL: CGFloat = 12 + shown.reduce(0) { $0 + $1.size.width + 5 }, padR: CGFloat = 12, spacing: CGFloat = 0
            let w = min(padL + dotSize + spacing + textWidth + padR, bounds.width - 8)
            labelBg.frame = CGRect(x: (loupeCenter.x - w / 2).rounded(), y: Self.margin, width: w, height: Self.labelHeight)
            labelDot.frame = CGRect(x: padL, y: (Self.labelHeight - dotSize) / 2, width: dotSize, height: dotSize)
            labelDot.backgroundColor = ring
            let th = ceil(labelFont.ascender - labelFont.descender)
            labelText.frame = CGRect(x: padL + dotSize + spacing, y: ((Self.labelHeight - th) / 2).rounded(), width: w - padL - dotSize - spacing - padR + 2, height: th)
            var x: CGFloat = 12
            for (i, layer) in labelIcons.enumerated() {
                layer.isHidden = i >= shown.count
                guard i < shown.count else { continue }
                let size = shown[i].size
                layer.contents = shown[i].layerContents(forContentsScale: labelText.contentsScale)
                layer.contentsScale = labelText.contentsScale
                layer.frame = CGRect(x: x, y: ((Self.labelHeight - size.height) / 2).rounded(), width: size.width, height: size.height)
                x += size.width + 5
            }
        } else {
            labelBg.isHidden = true
        }
        CATransaction.commit()
    }
}
