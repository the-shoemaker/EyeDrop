import AppKit

/// The color space picked values are expressed in.
enum OutputColorSpace: String, CaseIterable, Identifiable {
    case sRGB, displayP3, adobeRGB, rec2020, displayNative
    var id: String { rawValue }

    var title: String {
        switch self {
        case .sRGB: return "sRGB"
        case .displayP3: return "Display P3"
        case .adobeRGB: return "Adobe RGB (1998)"
        case .rec2020: return "Rec. 2020"
        case .displayNative: return String(localized: "Display native (no conversion)")
        }
    }

    var detail: String {
        switch self {
        case .sRGB:
            return String(localized: "The standard for the web, CSS hex colors, and most design tools. Pixels are converted from your display's color profile, so the hex you copy is exactly the color that renders on screen.")
        case .displayP3:
            return String(localized: "Wide gamut used by Apple devices. Use it when your design file or code is set up for P3 (e.g. Figma P3 documents, iOS asset catalogs).")
        case .adobeRGB:
            return String(localized: "Wide gamut common in photography and print workflows.")
        case .rec2020:
            return String(localized: "Very wide gamut used for HDR video.")
        case .displayNative:
            return String(localized: "The raw values in the display framebuffer, tagged with your display's profile. They only mean the same color on this exact display; use for debugging.")
        }
    }

    var cssName: String {
        switch self {
        case .sRGB, .displayNative: return "srgb"
        case .displayP3: return "display-p3"
        case .adobeRGB: return "a98-rgb"
        case .rec2020: return "rec2020"
        }
    }

    /// Extended-range variant (when available) so we can detect out-of-gamut colors before clipping.
    var conversionSpace: CGColorSpace? {
        switch self {
        case .sRGB: return CGColorSpace(name: CGColorSpace.extendedSRGB)
        case .displayP3: return CGColorSpace(name: CGColorSpace.extendedDisplayP3)
        case .adobeRGB: return CGColorSpace(name: CGColorSpace.adobeRGB1998)
        case .rec2020: return CGColorSpace(name: CGColorSpace.extendedITUR_2020)
        case .displayNative: return nil
        }
    }
}

/// A sampled screen color, plus its representation in the chosen output space.
struct PickedColor {
    /// The exact on-screen color, in the display's own color space.
    let displayColor: CGColor
    let space: OutputColorSpace
    /// Components in `space`, clipped to 0…1.
    let r: Double, g: Double, b: Double
    let outOfGamut: Bool
    /// OKLab (absolute; independent of `space`).
    let okL: Double, okA: Double, okB: Double

    var r8: Int { Int((r * 255).rounded()) }
    var g8: Int { Int((g * 255).rounded()) }
    var b8: Int { Int((b * 255).rounded()) }

    var nsColor: NSColor { NSColor(cgColor: displayColor) ?? .gray }
    /// Perceptual lightness, used to pick readable text colors.
    var isLight: Bool { okL > 0.68 }

    private static let linearSRGB = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!

    /// Convert a color expressed in `source` (the display's profile) into `space`.
    /// Uses ColorSync with relative colorimetric intent: what macOS uses to render content on screen.
    init(components c: (Double, Double, Double), source: CGColorSpace, space: OutputColorSpace) {
        let src = CGColor(colorSpace: source, components: [CGFloat(c.0), CGFloat(c.1), CGFloat(c.2), 1])
            ?? CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
        displayColor = src
        self.space = space

        var out = [c.0, c.1, c.2]
        var oog = false
        if let target = space.conversionSpace,
           let conv = src.converted(to: target, intent: .relativeColorimetric, options: nil),
           let comps = conv.components, comps.count >= 3 {
            out = comps.prefix(3).map(Double.init)
            let tolerance = 0.5 / 255
            oog = out.contains { $0 < -tolerance || $0 > 1 + tolerance }
        }
        out = out.map { min(max($0, 0), 1) }
        r = out[0]; g = out[1]; b = out[2]
        outOfGamut = oog

        var lin = [c.0, c.1, c.2]
        if let l = src.converted(to: PickedColor.linearSRGB, intent: .relativeColorimetric, options: nil)?.components, l.count >= 3 {
            lin = l.prefix(3).map(Double.init)
        }
        let lms = (
            0.4122214708 * lin[0] + 0.5363325363 * lin[1] + 0.0514459929 * lin[2],
            0.2119034982 * lin[0] + 0.6806995451 * lin[1] + 0.1073969566 * lin[2],
            0.0883024619 * lin[0] + 0.2817188376 * lin[1] + 0.6299787005 * lin[2]
        )
        let l_ = cbrt(lms.0), m_ = cbrt(lms.1), s_ = cbrt(lms.2)
        okL = 0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_
        okA = 1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_
        okB = 0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_
    }

    /// The same on-screen color expressed in another output space (exact, via ColorSync).
    func inSpace(_ target: OutputColorSpace) -> PickedColor {
        guard target != space, let cs = displayColor.colorSpace, let comps = displayColor.components, comps.count >= 3 else { return self }
        return PickedColor(components: (Double(comps[0]), Double(comps[1]), Double(comps[2])), source: cs, space: target)
    }

    /// An sRGB sample color used for previews in Settings.
    static func sample(space: OutputColorSpace) -> PickedColor {
        PickedColor(components: (0.231, 0.510, 0.965), source: CGColorSpace(name: CGColorSpace.sRGB)!, space: space)
    }
}

enum ColorFormat: String, CaseIterable, Identifiable {
    case hex, hexPlain, rgb, hsl, hsb, cssColor, displayP3, oklch, lab, cmyk, swiftUI, nsColor, uiColor, floats, rgbValues
    var id: String { rawValue }

    var title: String {
        switch self {
        case .hex: return "HEX"
        case .hexPlain: return String(localized: "HEX without #")
        case .rgb: return "CSS rgb()"
        case .hsl: return "CSS hsl()"
        case .hsb: return "HSB"
        case .cssColor: return "CSS color()"
        case .displayP3: return "CSS color(display-p3)"
        case .oklch: return "CSS oklch()"
        case .lab: return "CSS lab()"
        case .cmyk: return "CMYK"
        case .swiftUI: return "SwiftUI Color"
        case .nsColor: return "NSColor"
        case .uiColor: return "UIColor"
        case .floats: return String(localized: "Float components")
        case .rgbValues: return String(localized: "RGB values")
        }
    }

    /// Short enough to show under the loupe.
    var isCompact: Bool {
        switch self {
        case .swiftUI, .nsColor, .uiColor: return false
        default: return true
        }
    }

    func string(_ c: PickedColor, lowercaseHex: Bool = Settings.shared.lowercaseHex) -> String {
        func f(_ v: Double) -> String { String(format: "%.3f", v) }
        switch self {
        case .hex, .hexPlain:
            let s = String(format: lowercaseHex ? "%02x%02x%02x" : "%02X%02X%02X", c.r8, c.g8, c.b8)
            return self == .hex ? "#" + s : s
        case .rgb:
            return "rgb(\(c.r8), \(c.g8), \(c.b8))"
        case .rgbValues:
            return "\(c.r8), \(c.g8), \(c.b8)"
        case .floats:
            return "\(f(c.r)), \(f(c.g)), \(f(c.b))"
        case .hsl:
            let (h, s, l) = ColorMath.hsl(c.r, c.g, c.b)
            return "hsl(\(Int(h.rounded()) % 360), \(Int((s * 100).rounded()))%, \(Int((l * 100).rounded()))%)"
        case .hsb:
            let (h, s, v) = ColorMath.hsb(c.r, c.g, c.b)
            return "hsb(\(Int(h.rounded()) % 360), \(Int((s * 100).rounded()))%, \(Int((v * 100).rounded()))%)"
        case .cssColor:
            return "color(\(c.space.cssName) \(f(c.r)) \(f(c.g)) \(f(c.b)))"
        case .oklch:
            let C = (c.okA * c.okA + c.okB * c.okB).squareRoot()
            var h = atan2(c.okB, c.okA) * 180 / .pi
            if h < 0 { h += 360 }
            if C < 0.0005 { h = 0 }
            return String(format: "oklch(%.1f%% %.3f %.1f)", c.okL * 100, C, h)
        case .displayP3:
            let p = c.inSpace(.displayP3)
            return "color(display-p3 \(f(p.r)) \(f(p.g)) \(f(p.b)))"
        case .lab:
            let (L, a, b) = ColorMath.cieLab(c)
            return String(format: "lab(%.1f%% %.1f %.1f)", L, a, b)
        case .cmyk:
            let k = 1 - max(c.r, c.g, c.b)
            guard k < 1 else { return "cmyk(0%, 0%, 0%, 100%)" }
            let cy = (1 - c.r - k) / (1 - k), m = (1 - c.g - k) / (1 - k), y = (1 - c.b - k) / (1 - k)
            return "cmyk(\(Int((cy * 100).rounded()))%, \(Int((m * 100).rounded()))%, \(Int((y * 100).rounded()))%, \(Int((k * 100).rounded()))%)"
        case .swiftUI:
            let p3 = c.space == .displayP3 ? ".displayP3, " : ""
            return "Color(\(p3)red: \(f(c.r)), green: \(f(c.g)), blue: \(f(c.b)))"
        case .nsColor:
            switch c.space {
            case .displayP3: return "NSColor(displayP3Red: \(f(c.r)), green: \(f(c.g)), blue: \(f(c.b)), alpha: 1)"
            default: return "NSColor(srgbRed: \(f(c.r)), green: \(f(c.g)), blue: \(f(c.b)), alpha: 1)"
            }
        case .uiColor:
            switch c.space {
            case .displayP3: return "UIColor(displayP3Red: \(f(c.r)), green: \(f(c.g)), blue: \(f(c.b)), alpha: 1)"
            default: return "UIColor(red: \(f(c.r)), green: \(f(c.g)), blue: \(f(c.b)), alpha: 1)"
            }
        }
    }
}

enum ColorMath {
    /// CIE L*a*b* (D50, as CSS lab()) via ColorSync.
    static func cieLab(_ c: PickedColor) -> (Double, Double, Double) {
        guard let lab = CGColorSpace(name: CGColorSpace.genericLab),
              let conv = c.displayColor.converted(to: lab, intent: .relativeColorimetric, options: nil)?.components,
              conv.count >= 3 else { return (0, 0, 0) }
        return (Double(conv[0]), Double(conv[1]), Double(conv[2]))
    }

    static func hsb(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        return (hue(r, g, b, mx, d), mx == 0 ? 0 : d / mx, mx)
    }

    static func hsl(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        let l = (mx + mn) / 2
        let s = d == 0 ? 0 : d / (1 - abs(2 * l - 1))
        return (hue(r, g, b, mx, d), s, l)
    }

    private static func hue(_ r: Double, _ g: Double, _ b: Double, _ mx: Double, _ d: Double) -> Double {
        guard d > 0 else { return 0 }
        var h: Double
        if mx == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) }
        else if mx == g { h = (b - r) / d + 2 }
        else { h = (r - g) / d + 4 }
        h *= 60
        return h < 0 ? h + 360 : h
    }
}
