// README banner and GitHub social preview, from the app's icon and real captures of the app.
// Usage: swift design/make-banner.swift <icon-1024.png> <out.png>   (2560 x 1280)
import AppKit

let icon = NSImage(contentsOfFile: CommandLine.arguments[1])!, out = CommandLine.arguments[2]
let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let loupe = NSImage(contentsOf: here.appendingPathComponent("loupe.png"))!, recent = NSImage(contentsOf: here.appendingPathComponent("recent.png"))!
let W: CGFloat = 2560, H: CGFloat = 1280
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W), pixelsHigh: Int(H), bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
ctx.interpolationQuality = .high
NSColor(srgbRed: 0.040, green: 0.038, blue: 0.048, alpha: 1).setFill()
NSRect(x: 0, y: 0, width: W, height: H).fill()

func glow(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ c: NSColor) {
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: (0...12).map { i -> CGColor in
        let t = CGFloat(i) / 12; return c.withAlphaComponent(c.alphaComponent * pow(1 - t, 2)).cgColor } as CFArray, locations: nil)!
    ctx.drawRadialGradient(g, startCenter: CGPoint(x: x, y: y), startRadius: 0, endCenter: CGPoint(x: x, y: y), endRadius: r, options: [])
}
glow(1500, 520, 1100, NSColor(srgbRed: 0.80, green: 0.10, blue: 0.16, alpha: 0.42))
glow(2150, 980, 1000, NSColor(srgbRed: 0.40, green: 0.34, blue: 0.86, alpha: 0.38))

func text(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight, _ alpha: CGFloat, x: CGFloat, y: CGFloat) {
    NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: NSColor.white.withAlphaComponent(alpha), .kern: size > 100 ? -4 : -0.5]).draw(at: NSPoint(x: x, y: y))
}
icon.draw(in: NSRect(x: 118, y: 770, width: 380, height: 380))
text("EyeDrop", 190, .bold, 1, x: 150, y: 530)
text("Pick the color", 74, .medium, 0.78, x: 158, y: 415)
text("of any pixel on your Mac.", 74, .medium, 0.78, x: 158, y: 322)

func shadowed(_ blur: CGFloat, _ draw: () -> Void) {
    ctx.saveGState(); ctx.setShadow(offset: CGSize(width: 0, height: -24), blur: blur, color: NSColor.black.withAlphaComponent(0.6).cgColor); draw(); ctx.restoreGState()
}
let panelWidth: CGFloat = 720, panelHeight = panelWidth * recent.size.height / recent.size.width
shadowed(80) { recent.draw(in: NSRect(x: 1720, y: (H - panelHeight) / 2, width: panelWidth, height: panelHeight)) }
// Loupe: 1080 x 632 capture with the loupe in the middle
let k: CGFloat = 1.55
loupe.draw(in: NSRect(x: 1325 - 540 * k, y: 560 - 316 * k, width: 1080 * k, height: 632 * k))
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
