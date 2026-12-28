// EyeDrop app icon: an eye that is a dropper bulb. A glossy black tip, a smooth neck, a large eye-shaped
// bulb with a bulging colored iris, red fluid pooled below it, and a red drop falling from the tip.
// Usage: swift scripts/make-icon.swift <out.png> [size]
import AppKit

let args = CommandLine.arguments
let out = args.count > 1 ? args[1] : "icon.png"
let px = args.count > 2 ? Int(args[2])! : 1024

let cs = CGColorSpace(name: CGColorSpace.displayP3)!
let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let k = CGFloat(px) / 1024
ctx.scaleBy(x: k, y: k)
ctx.translateBy(x: 0, y: 1024); ctx.scaleBy(x: 1, y: -1)   // top-left coordinates, y down

func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: cs, components: [r / 255, g / 255, b / 255, a])!
}
func grad(_ colors: [CGColor], _ locs: [CGFloat]? = nil) -> CGGradient {
    CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locs)!
}

// --- Background: almost black, with a faint red glow ---
let squircle = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 28, color: c(0, 0, 0, 0.45))
ctx.addPath(squircle); ctx.setFillColor(c(10, 10, 12)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(squircle); ctx.clip()
ctx.drawLinearGradient(grad([c(24, 23, 27), c(8, 8, 10)]), start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
ctx.drawRadialGradient(grad([c(150, 10, 20, 0.30), c(150, 10, 20, 0)]), startCenter: CGPoint(x: 600, y: 420), startRadius: 0,
                       endCenter: CGPoint(x: 600, y: 420), endRadius: 460, options: [])
ctx.restoreGState()
ctx.addPath(squircle); ctx.setStrokeColor(c(255, 255, 255, 0.08)); ctx.setLineWidth(3); ctx.strokePath()

// --- Geometry in local, upright coordinates (tip pointing down) ---
let angle: CGFloat = 0.6
let center = CGPoint(x: 540, y: 462)
let irisC = CGPoint(x: 0, y: -122), irisR: CGFloat = 104
let L = CGPoint(x: -262, y: -118), R = CGPoint(x: 262, y: -118)
let neckY: CGFloat = 96, neckHalf: CGFloat = 30
let collarTop: CGFloat = 122, collarHalf: CGFloat = 48, tubeHalf: CGFloat = 34, tipY: CGFloat = 330, tipHalf: CGFloat = 9

// Bulb: an eye, domed upper lid, lower lid sweeping deep down into the neck.
let bulb = CGMutablePath()
bulb.move(to: L)
bulb.addCurve(to: CGPoint(x: 0, y: -340), control1: CGPoint(x: -210, y: -250), control2: CGPoint(x: -120, y: -340))
bulb.addCurve(to: R, control1: CGPoint(x: 120, y: -340), control2: CGPoint(x: 210, y: -250))
// round belly hanging down, then narrowing smoothly into the neck
bulb.addCurve(to: CGPoint(x: 118, y: 58), control1: CGPoint(x: 268, y: -20), control2: CGPoint(x: 214, y: 50))
bulb.addCurve(to: CGPoint(x: neckHalf, y: neckY), control1: CGPoint(x: 62, y: 64), control2: CGPoint(x: neckHalf + 6, y: 72))
// neck tucks in, then flows smoothly into the collar of the tip
bulb.addCurve(to: CGPoint(x: collarHalf, y: collarTop + 6), control1: CGPoint(x: neckHalf - 4, y: neckY + 16), control2: CGPoint(x: collarHalf, y: collarTop - 8))
bulb.addLine(to: CGPoint(x: -collarHalf, y: collarTop + 6))
bulb.addCurve(to: CGPoint(x: -neckHalf, y: neckY), control1: CGPoint(x: -collarHalf, y: collarTop - 8), control2: CGPoint(x: -neckHalf + 4, y: neckY + 16))
bulb.addCurve(to: CGPoint(x: -118, y: 58), control1: CGPoint(x: -neckHalf - 6, y: 72), control2: CGPoint(x: -62, y: 64))
bulb.addCurve(to: L, control1: CGPoint(x: -214, y: 50), control2: CGPoint(x: -268, y: -20))
bulb.closeSubpath()

// Tip: glossy black, big rounded collar where it starts, tapering to a fine point.
let tip = CGMutablePath()
tip.move(to: CGPoint(x: -collarHalf, y: collarTop + 14))
tip.addQuadCurve(to: CGPoint(x: -collarHalf + 10, y: collarTop), control: CGPoint(x: -collarHalf, y: collarTop))
tip.addLine(to: CGPoint(x: collarHalf - 10, y: collarTop))
tip.addQuadCurve(to: CGPoint(x: collarHalf, y: collarTop + 14), control: CGPoint(x: collarHalf, y: collarTop))
tip.addCurve(to: CGPoint(x: tubeHalf, y: 190), control1: CGPoint(x: collarHalf, y: 160), control2: CGPoint(x: tubeHalf, y: 168))
tip.addCurve(to: CGPoint(x: tipHalf, y: tipY), control1: CGPoint(x: tubeHalf - 2, y: 260), control2: CGPoint(x: tipHalf + 6, y: tipY - 30))
tip.addQuadCurve(to: CGPoint(x: -tipHalf, y: tipY), control: CGPoint(x: 0, y: tipY + 6))
tip.addCurve(to: CGPoint(x: -tubeHalf, y: 190), control1: CGPoint(x: -tipHalf - 6, y: tipY - 30), control2: CGPoint(x: -tubeHalf + 2, y: 260))
tip.addCurve(to: CGPoint(x: -collarHalf, y: collarTop + 14), control1: CGPoint(x: -tubeHalf, y: 168), control2: CGPoint(x: -collarHalf, y: 160))
tip.closeSubpath()

ctx.saveGState()
ctx.translateBy(x: center.x, y: center.y)
ctx.rotate(by: angle)

// Shadows
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: -8, height: 26), blur: 46, color: c(0, 0, 0, 0.8))
ctx.addPath(bulb); ctx.addPath(tip); ctx.setFillColor(c(40, 40, 44)); ctx.fillPath()
ctx.restoreGState()

// --- Bulb interior ---
ctx.saveGState()
ctx.addPath(bulb); ctx.clip()
// sclera: pale, slightly sickly
ctx.drawLinearGradient(grad([c(250, 246, 242), c(226, 214, 210)]), start: CGPoint(x: -200, y: -320), end: CGPoint(x: 200, y: 80), options: [])
// irritated pink flush at the eye corners and along the lids
for corner in [L, R] {
    ctx.drawRadialGradient(grad([c(215, 60, 75, 0.55), c(225, 110, 120, 0.22), c(225, 110, 120, 0)], [0, 0.45, 1]),
                           startCenter: corner, startRadius: 0, endCenter: corner, endRadius: 150, options: [])
}
ctx.addPath(bulb); ctx.setStrokeColor(c(210, 80, 95, 0.10)); ctx.setLineWidth(70); ctx.strokePath()
ctx.addPath(bulb); ctx.setStrokeColor(c(200, 50, 70, 0.14)); ctx.setLineWidth(28); ctx.strokePath()
// bloodshot veins: branching, thick at the corners and lids, thinning and fading toward the iris
ctx.setLineCap(.round)
var seed: UInt64 = 0x5EED
func rnd() -> CGFloat {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    return CGFloat((seed >> 33) % 10000) / 10000
}
func vein(_ start: CGPoint, _ dir: CGFloat, _ len: CGFloat, _ width: CGFloat, _ depth: Int) {
    var p = start, a = dir, w = width
    let n = max(3, Int(len / 17)), step = len / CGFloat(n)
    for _ in 0..<n {
        a += (rnd() - 0.5) * 0.34
        let q = CGPoint(x: p.x + cos(a) * step, y: p.y + sin(a) * step)
        let d = hypot(q.x - irisC.x, q.y - irisC.y)
        let fade = min(1, max(0, (d - irisR - 4) / 80))
        ctx.move(to: p); ctx.addLine(to: q)
        ctx.setStrokeColor(c(220, 60, 75, 0.16 * fade)); ctx.setLineWidth(w * 2.8); ctx.strokePath()
        ctx.move(to: p); ctx.addLine(to: q)
        ctx.setStrokeColor(c(172, 12, 28, 0.8 * fade)); ctx.setLineWidth(w); ctx.strokePath()
        if depth > 0 && rnd() < 0.26 {
            vein(q, a + (rnd() < 0.5 ? -1 : 1) * (0.35 + rnd() * 0.35), len * 0.45, w * 0.7, depth - 1)
        }
        p = q; w = max(1.1, w * 0.86)
    }
}
let roots: [(CGPoint, CGFloat, CGFloat, CGFloat)] = [   // start, direction, length, width
    (CGPoint(x: -268, y: -122), -0.18, 150, 7), (CGPoint(x: -262, y: -108), 0.22, 140, 6),
    (CGPoint(x: -240, y: -170), -0.55, 110, 4.5),
    (CGPoint(x: 268, y: -122), .pi + 0.2, 150, 7), (CGPoint(x: 262, y: -108), .pi - 0.25, 140, 6),
    (CGPoint(x: 238, y: -175), .pi + 0.6, 110, 4.5),
    (CGPoint(x: -70, y: -334), 1.25, 95, 4), (CGPoint(x: 90, y: -330), 1.9, 90, 3.6),
    (CGPoint(x: -200, y: 10), -0.7, 110, 4.5), (CGPoint(x: 210, y: 0), .pi + 0.8, 100, 4),
]
for r in roots { vein(r.0, r.1, r.2, r.3, 2) }
// red fluid: level with gravity (world-upright), pooled in the lower bulb
ctx.saveGState()
ctx.rotate(by: -angle)
let levelY: CGFloat = 20
let level = CGMutablePath()
level.move(to: CGPoint(x: -500, y: levelY))
level.addQuadCurve(to: CGPoint(x: 500, y: levelY), control: CGPoint(x: 0, y: levelY - 16))
level.addLine(to: CGPoint(x: 500, y: 700)); level.addLine(to: CGPoint(x: -500, y: 700)); level.closeSubpath()
ctx.saveGState()
ctx.addPath(level); ctx.clip()
ctx.drawLinearGradient(grad([c(225, 30, 45), c(150, 6, 18), c(70, 0, 8)], [0, 0.45, 1]), start: CGPoint(x: 0, y: levelY - 10), end: CGPoint(x: 0, y: 330), options: [])
ctx.drawLinearGradient(grad([c(255, 160, 160, 0.45), c(255, 160, 160, 0)]), start: CGPoint(x: 0, y: levelY - 10), end: CGPoint(x: 0, y: levelY + 30), options: [])
ctx.restoreGState()
let surface = CGMutablePath()
surface.move(to: CGPoint(x: -500, y: levelY)); surface.addQuadCurve(to: CGPoint(x: 500, y: levelY), control: CGPoint(x: 0, y: levelY - 16))
ctx.addPath(surface); ctx.setStrokeColor(c(255, 190, 190, 0.6)); ctx.setLineWidth(2.5); ctx.strokePath()
ctx.restoreGState()

// iris socket: a soft dark ring so the iris reads as bulging out
ctx.drawRadialGradient(grad([c(60, 10, 20, 0), c(60, 10, 20, 0), c(60, 10, 20, 0.35), c(60, 10, 20, 0)], [0, 0.78, 0.9, 1]),
                       startCenter: irisC, startRadius: 0, endCenter: irisC, endRadius: irisR + 34, options: [])
ctx.restoreGState()

// iris: rainbow dome with a strong specular highlight
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 18, color: c(40, 0, 10, 0.55))
ctx.addEllipse(in: CGRect(x: irisC.x - irisR, y: irisC.y - irisR, width: irisR * 2, height: irisR * 2))
ctx.setFillColor(c(30, 10, 20)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addEllipse(in: CGRect(x: irisC.x - irisR, y: irisC.y - irisR, width: irisR * 2, height: irisR * 2)); ctx.clip()
let hues: [(CGFloat, CGFloat, CGFloat)] = [(255, 45, 70), (255, 140, 0), (255, 214, 10), (52, 199, 89), (0, 190, 200), (40, 110, 255), (150, 80, 245), (230, 60, 200), (255, 45, 70)]
let steps = 720
for i in 0..<steps {
    let t = CGFloat(i) / CGFloat(steps) * CGFloat(hues.count - 1)
    let a = hues[Int(t)], b = hues[min(Int(t) + 1, hues.count - 1)], f = t - floor(t)
    ctx.setFillColor(c(a.0 + (b.0 - a.0) * f, a.1 + (b.1 - a.1) * f, a.2 + (b.2 - a.2) * f))
    let s0 = CGFloat(i) / CGFloat(steps) * 2 * .pi
    ctx.move(to: irisC)
    ctx.addArc(center: irisC, radius: irisR + 2, startAngle: s0, endAngle: s0 + 2 * .pi / CGFloat(steps) * 1.6, clockwise: false)
    ctx.closePath(); ctx.fillPath()
}
// fibers
for i in 0..<90 {
    let a = CGFloat(i) / 90 * 2 * .pi
    ctx.move(to: CGPoint(x: irisC.x + cos(a) * 48, y: irisC.y + sin(a) * 48))
    ctx.addLine(to: CGPoint(x: irisC.x + cos(a + 0.05) * (irisR - 4), y: irisC.y + sin(a + 0.05) * (irisR - 4)))
}
ctx.setStrokeColor(c(0, 0, 0, 0.14)); ctx.setLineWidth(1.5); ctx.strokePath()
// dome shading: dark limbal rim, lit center (in world light direction)
ctx.drawRadialGradient(grad([c(255, 255, 255, 0.22), c(255, 255, 255, 0), c(0, 0, 0, 0.6)], [0, 0.55, 1]),
                       startCenter: irisC, startRadius: 0, endCenter: irisC, endRadius: irisR, options: [])
ctx.restoreGState()
// pupil
let pr: CGFloat = 44
ctx.addEllipse(in: CGRect(x: irisC.x - pr, y: irisC.y - pr, width: pr * 2, height: pr * 2))
ctx.setFillColor(c(6, 4, 8)); ctx.fillPath()
// picker reticle reflected in the pupil (counter-rotated to sit upright)
ctx.saveGState()
ctx.translateBy(x: irisC.x, y: irisC.y); ctx.rotate(by: -angle)
let rr: CGFloat = 25
ctx.addEllipse(in: CGRect(x: -rr, y: -rr, width: rr * 2, height: rr * 2))
for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] as [(CGFloat, CGFloat)] {
    ctx.move(to: CGPoint(x: dx * (rr - 9), y: dy * (rr - 9))); ctx.addLine(to: CGPoint(x: dx * (rr + 11), y: dy * (rr + 11)))
}
ctx.setStrokeColor(c(255, 255, 255, 0.5)); ctx.setLineWidth(3); ctx.setLineCap(.round); ctx.strokePath()
ctx.setFillColor(c(255, 255, 255, 0.6)); ctx.fillEllipse(in: CGRect(x: -3.5, y: -3.5, width: 7, height: 7))
ctx.restoreGState()
// cornea gloss: large soft highlight + sharp catchlight (counter-rotated so light comes from the top left)
ctx.saveGState()
ctx.translateBy(x: irisC.x, y: irisC.y); ctx.rotate(by: -angle)
ctx.addEllipse(in: CGRect(x: -irisR, y: -irisR, width: irisR * 2, height: irisR * 2)); ctx.clip()
ctx.drawRadialGradient(grad([c(255, 255, 255, 0.55), c(255, 255, 255, 0)]), startCenter: CGPoint(x: -38, y: -48), startRadius: 0,
                       endCenter: CGPoint(x: -38, y: -48), endRadius: 70, options: [])
ctx.setFillColor(c(255, 255, 255, 0.95)); ctx.fillEllipse(in: CGRect(x: -48, y: -52, width: 30, height: 26))
ctx.setFillColor(c(255, 255, 255, 0.55)); ctx.fillEllipse(in: CGRect(x: 30, y: 34, width: 12, height: 12))
ctx.restoreGState()

// bulb edge: lit rim
ctx.saveGState()
ctx.addPath(bulb); ctx.clip()
ctx.addPath(bulb); ctx.setLineWidth(12); ctx.replacePathWithStrokedPath(); ctx.clip()
ctx.drawLinearGradient(grad([c(255, 255, 255, 0.95), c(255, 255, 255, 0.15), c(60, 20, 30, 0.6)], [0, 0.5, 1]),
                       start: CGPoint(x: -260, y: -340), end: CGPoint(x: 200, y: 120), options: [])
ctx.restoreGState()
ctx.addPath(bulb); ctx.setStrokeColor(c(0, 0, 0, 0.55)); ctx.setLineWidth(2); ctx.strokePath()

// --- Black glossy tip ---
ctx.saveGState()
ctx.addPath(tip); ctx.clip()
ctx.drawLinearGradient(grad([c(10, 10, 12), c(52, 52, 58), c(16, 16, 18), c(4, 4, 6)], [0, 0.32, 0.6, 1]),
                       start: CGPoint(x: -collarHalf, y: 0), end: CGPoint(x: collarHalf, y: 0), options: [])
// specular stripe
let stripe = CGMutablePath()
stripe.move(to: CGPoint(x: -26, y: collarTop + 18))
stripe.addCurve(to: CGPoint(x: -6, y: tipY - 26), control1: CGPoint(x: -30, y: 200), control2: CGPoint(x: -14, y: 280))
ctx.addPath(stripe); ctx.setStrokeColor(c(255, 255, 255, 0.55)); ctx.setLineWidth(7); ctx.setLineCap(.round); ctx.strokePath()
// collar lip highlight
ctx.move(to: CGPoint(x: -collarHalf + 8, y: collarTop + 5)); ctx.addLine(to: CGPoint(x: collarHalf - 8, y: collarTop + 5))
ctx.setStrokeColor(c(255, 255, 255, 0.35)); ctx.setLineWidth(3); ctx.strokePath()
ctx.restoreGState()
ctx.addPath(tip); ctx.setStrokeColor(c(0, 0, 0, 0.8)); ctx.setLineWidth(2); ctx.strokePath()
// a trail of red leaking from the collar seam and running down the tip, swelling into beads
let trail: [(CGFloat, CGFloat, CGFloat)] = [   // x, y, half-width
    (20, collarTop - 4, 13), (22, 140, 8), (21, 168, 5), (18, 198, 4.5), (15, 222, 8), (13, 240, 10),
    (11, 256, 5), (8, 280, 3.5), (5, 304, 4), (2, tipY - 6, 7), (0, tipY + 6, 9),
]
func trailEdge(_ side: CGFloat) -> [CGPoint] {
    trail.indices.map { i in
        let a = trail[max(0, i - 1)], b = trail[min(trail.count - 1, i + 1)]
        let dx = b.0 - a.0, dy = b.1 - a.1, l = hypot(dx, dy)
        return CGPoint(x: trail[i].0 + side * dy / l * trail[i].2, y: trail[i].1 - side * dx / l * trail[i].2)
    }
}
let rightEdge = trailEdge(1), leftEdge = Array(trailEdge(-1).reversed())
let trailPath = CGMutablePath()
func smooth(_ pts: [CGPoint], into path: CGMutablePath) {
    for i in 1..<pts.count {
        let mid = CGPoint(x: (pts[i - 1].x + pts[i].x) / 2, y: (pts[i - 1].y + pts[i].y) / 2)
        path.addQuadCurve(to: mid, control: pts[i - 1])
    }
    path.addLine(to: pts[pts.count - 1])
}
trailPath.move(to: rightEdge[0]); smooth(rightEdge, into: trailPath)
let end = trail[trail.count - 1]
trailPath.addArc(center: CGPoint(x: end.0, y: end.1), radius: end.2, startAngle: 0, endAngle: .pi, clockwise: false)
smooth(leftEdge, into: trailPath)
trailPath.closeSubpath()
ctx.saveGState()
ctx.addPath(trailPath); ctx.clip()
ctx.drawLinearGradient(grad([c(230, 40, 55), c(160, 6, 22), c(95, 0, 10)], [0, 0.45, 1]),
                       start: CGPoint(x: -6, y: 0), end: CGPoint(x: 34, y: 0), options: [])
ctx.restoreGState()
// wet highlights along the trail and on the beads
ctx.move(to: CGPoint(x: 15, y: collarTop + 2)); ctx.addLine(to: CGPoint(x: 17, y: 150))
ctx.move(to: CGPoint(x: 8, y: 232)); ctx.addLine(to: CGPoint(x: 7, y: 246))
ctx.move(to: CGPoint(x: -4, y: tipY - 2)); ctx.addLine(to: CGPoint(x: -5, y: tipY + 6))
ctx.setStrokeColor(c(255, 200, 200, 0.8)); ctx.setLineWidth(3); ctx.setLineCap(.round); ctx.strokePath()
ctx.restoreGState()

// --- Red drop falling straight down from the tip ---
let tipWorld = CGPoint(x: center.x - sin(angle) * tipY, y: center.y + cos(angle) * tipY)
func drop(at p: CGPoint, r: CGFloat) -> CGPath {
    let d = CGMutablePath()
    d.move(to: CGPoint(x: p.x, y: p.y - r * 1.9))
    d.addCurve(to: CGPoint(x: p.x + r, y: p.y), control1: CGPoint(x: p.x + r * 0.35, y: p.y - r * 1.2), control2: CGPoint(x: p.x + r, y: p.y - r * 0.7))
    d.addArc(center: p, radius: r, startAngle: 0, endAngle: .pi, clockwise: false)
    d.addCurve(to: CGPoint(x: p.x, y: p.y - r * 1.9), control1: CGPoint(x: p.x - r, y: p.y - r * 0.7), control2: CGPoint(x: p.x - r * 0.35, y: p.y - r * 1.2))
    d.closeSubpath()
    return d
}
let dropC = CGPoint(x: tipWorld.x, y: tipWorld.y + 66)
let dp = drop(at: dropC, r: 24)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 6), blur: 14, color: c(200, 0, 20, 0.45))
ctx.addPath(dp); ctx.setFillColor(c(180, 10, 25)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState(); ctx.addPath(dp); ctx.clip()
ctx.drawLinearGradient(grad([c(255, 80, 90), c(200, 15, 30), c(110, 0, 12)], [0, 0.5, 1]),
                       start: CGPoint(x: dropC.x - 22, y: dropC.y - 44), end: CGPoint(x: dropC.x + 22, y: dropC.y + 24), options: [])
ctx.restoreGState()
ctx.setFillColor(c(255, 230, 230, 0.9)); ctx.fillEllipse(in: CGRect(x: dropC.x - 13, y: dropC.y - 10, width: 8, height: 13))

let img = ctx.makeImage()!
try! NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
