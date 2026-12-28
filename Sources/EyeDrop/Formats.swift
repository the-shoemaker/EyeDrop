import AppKit

// MARK: - Format identifiers (built-in or user template)

/// A copy format: one of the built-ins, or a user template ("custom:<uuid>").
struct FormatID: Hashable, Codable, RawRepresentable {
    var rawValue: String
    init(rawValue: String) { self.rawValue = rawValue }
    init(_ f: ColorFormat) { rawValue = f.rawValue }
    init(custom id: UUID) { rawValue = "custom:" + id.uuidString }

    var builtin: ColorFormat? { ColorFormat(rawValue: rawValue) }
    var customID: UUID? { rawValue.hasPrefix("custom:") ? UUID(uuidString: String(rawValue.dropFirst(7))) : nil }

    static let hex = FormatID(.hex)

    var custom: CustomFormat? {
        guard let id = customID else { return nil }
        return Settings.shared.customFormats.first { $0.id == id }
    }

    /// Falls back to HEX when a custom format was deleted.
    var resolved: FormatID { builtin != nil || custom != nil ? self : .hex }

    var title: String {
        if let b = builtin { return b.title }
        if let c = custom { return c.name.isEmpty ? String(localized: "Untitled format") : c.name }
        return ColorFormat.hex.title
    }

    var isCompact: Bool {
        if let b = builtin { return b.isCompact }
        if let c = custom { return c.template.count <= 40 }
        return true
    }

    func string(_ color: PickedColor) -> String {
        if let b = builtin { return b.string(color) }
        if let c = custom { return CustomFormat.render(c.template, color) }
        return ColorFormat.hex.string(color)
    }

    /// Every format the user can choose from, built-ins first.
    static var all: [FormatID] {
        ColorFormat.allCases.map(FormatID.init) + Settings.shared.customFormats.map { FormatID(custom: $0.id) }
    }
}

/// A user-defined output template, e.g. `Color(0xFF{HEX})` or `bg-[#{hex}]`.
struct CustomFormat: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var template: String

    static let tokens: [(String, String)] = [
        ("{hex}", "3b82f6"), ("{HEX}", "3B82F6"),
        ("{r} {g} {b}", String(localized: "0 to 255")), ("{rf} {gf} {bf}", String(localized: "0 to 1")),
        ("{h} {s} {l}", "HSL"), ("{name}", String(localized: "nearest color name")),
    ]

    static let examples: [CustomFormat] = [
        CustomFormat(name: "Flutter", template: "Color(0xFF{HEX})"),
        CustomFormat(name: String(localized: "Tailwind arbitrary"), template: "bg-[#{hex}]"),
        CustomFormat(name: "Android XML", template: "<color name=\"color\">#{HEX}</color>"),
        CustomFormat(name: String(localized: "CSS variable"), template: "--color: #{hex};"),
    ]

    static func render(_ template: String, _ c: PickedColor) -> String {
        let hexU = String(format: "%02X%02X%02X", c.r8, c.g8, c.b8)
        let (h, s, l) = ColorMath.hsl(c.r, c.g, c.b)
        func f(_ v: Double) -> String { String(format: "%.3f", v) }
        let map: [String: String] = [
            "{hex}": hexU.lowercased(), "{HEX}": hexU,
            "{r}": "\(c.r8)", "{g}": "\(c.g8)", "{b}": "\(c.b8)",
            "{rf}": f(c.r), "{gf}": f(c.g), "{bf}": f(c.b),
            "{h}": "\(Int(h.rounded()) % 360)", "{s}": "\(Int((s * 100).rounded()))", "{l}": "\(Int((l * 100).rounded()))",
            "{name}": ColorNames.name(for: c),
        ]
        var out = template
        for (k, v) in map { out = out.replacingOccurrences(of: k, with: v) }
        return out
    }
}

extension PickedColor {
    /// Unclipped sRGB components (extended range): lossless for storing any on-screen color.
    var extendedSRGB: (Double, Double, Double) {
        let cs = CGColorSpace(name: CGColorSpace.extendedSRGB)!
        guard let c = displayColor.converted(to: cs, intent: .relativeColorimetric, options: nil)?.components, c.count >= 3 else { return (r, g, b) }
        return (Double(c[0]), Double(c[1]), Double(c[2]))
    }

    /// Clipped sRGB 0…1, for contrast math and naming.
    var srgb: (Double, Double, Double) {
        let e = extendedSRGB
        return (min(max(e.0, 0), 1), min(max(e.1, 0), 1), min(max(e.2, 0), 1))
    }

    static func fromSRGB(_ c: (Double, Double, Double), space: OutputColorSpace = Settings.shared.colorSpace) -> PickedColor {
        PickedColor(components: c, source: CGColorSpace(name: CGColorSpace.extendedSRGB)!, space: space)
    }

    /// The CSS name, for code and templates.
    var name: String { ColorNames.name(for: self) }
    /// The name people read.
    var displayName: String { Bundle.main.localizedString(forKey: name, value: name, table: "ColorNames") }
}

// MARK: - Color names (CSS named colors, nearest in OKLab)

enum ColorNames {
    private static let table: [(String, UInt32)] = [
        ("Alice Blue", 0xF0F8FF), ("Antique White", 0xFAEBD7), ("Aqua", 0x00FFFF), ("Aquamarine", 0x7FFFD4), ("Azure", 0xF0FFFF),
        ("Beige", 0xF5F5DC), ("Bisque", 0xFFE4C4), ("Black", 0x000000), ("Blanched Almond", 0xFFEBCD), ("Blue", 0x0000FF),
        ("Blue Violet", 0x8A2BE2), ("Brown", 0xA52A2A), ("Burlywood", 0xDEB887), ("Cadet Blue", 0x5F9EA0), ("Chartreuse", 0x7FFF00),
        ("Chocolate", 0xD2691E), ("Coral", 0xFF7F50), ("Cornflower Blue", 0x6495ED), ("Cornsilk", 0xFFF8DC), ("Crimson", 0xDC143C),
        ("Dark Blue", 0x00008B), ("Dark Cyan", 0x008B8B), ("Dark Goldenrod", 0xB8860B), ("Dark Gray", 0xA9A9A9),
        ("Dark Green", 0x006400), ("Dark Khaki", 0xBDB76B), ("Dark Magenta", 0x8B008B), ("Dark Olive Green", 0x556B2F),
        ("Dark Orange", 0xFF8C00), ("Dark Orchid", 0x9932CC), ("Dark Red", 0x8B0000), ("Dark Salmon", 0xE9967A),
        ("Dark Sea Green", 0x8FBC8F), ("Dark Slate Blue", 0x483D8B), ("Dark Slate Gray", 0x2F4F4F), ("Dark Turquoise", 0x00CED1),
        ("Dark Violet", 0x9400D3), ("Deep Pink", 0xFF1493), ("Deep Sky Blue", 0x00BFFF), ("Dim Gray", 0x696969),
        ("Dodger Blue", 0x1E90FF), ("Firebrick", 0xB22222), ("Floral White", 0xFFFAF0), ("Forest Green", 0x228B22),
        ("Fuchsia", 0xFF00FF), ("Gainsboro", 0xDCDCDC), ("Ghost White", 0xF8F8FF), ("Gold", 0xFFD700), ("Goldenrod", 0xDAA520),
        ("Gray", 0x808080), ("Green", 0x008000), ("Green Yellow", 0xADFF2F), ("Honeydew", 0xF0FFF0), ("Hot Pink", 0xFF69B4),
        ("Indian Red", 0xCD5C5C), ("Indigo", 0x4B0082), ("Ivory", 0xFFFFF0), ("Khaki", 0xF0E68C), ("Lavender", 0xE6E6FA),
        ("Lavender Blush", 0xFFF0F5), ("Lawn Green", 0x7CFC00), ("Lemon Chiffon", 0xFFFACD), ("Light Blue", 0xADD8E6),
        ("Light Coral", 0xF08080), ("Light Cyan", 0xE0FFFF), ("Light Goldenrod Yellow", 0xFAFAD2), ("Light Gray", 0xD3D3D3),
        ("Light Green", 0x90EE90), ("Light Pink", 0xFFB6C1), ("Light Salmon", 0xFFA07A), ("Light Sea Green", 0x20B2AA),
        ("Light Sky Blue", 0x87CEFA), ("Light Slate Gray", 0x778899), ("Light Steel Blue", 0xB0C4DE), ("Light Yellow", 0xFFFFE0),
        ("Lime", 0x00FF00), ("Lime Green", 0x32CD32), ("Linen", 0xFAF0E6), ("Maroon", 0x800000), ("Medium Aquamarine", 0x66CDAA),
        ("Medium Blue", 0x0000CD), ("Medium Orchid", 0xBA55D3), ("Medium Purple", 0x9370DB), ("Medium Sea Green", 0x3CB371),
        ("Medium Slate Blue", 0x7B68EE), ("Medium Spring Green", 0x00FA9A), ("Medium Turquoise", 0x48D1CC),
        ("Medium Violet Red", 0xC71585), ("Midnight Blue", 0x191970), ("Mint Cream", 0xF5FFFA), ("Misty Rose", 0xFFE4E1),
        ("Moccasin", 0xFFE4B5), ("Navajo White", 0xFFDEAD), ("Navy", 0x000080), ("Old Lace", 0xFDF5E6), ("Olive", 0x808000),
        ("Olive Drab", 0x6B8E23), ("Orange", 0xFFA500), ("Orange Red", 0xFF4500), ("Orchid", 0xDA70D6),
        ("Pale Goldenrod", 0xEEE8AA), ("Pale Green", 0x98FB98), ("Pale Turquoise", 0xAFEEEE), ("Pale Violet Red", 0xDB7093),
        ("Papaya Whip", 0xFFEFD5), ("Peach Puff", 0xFFDAB9), ("Peru", 0xCD853F), ("Pink", 0xFFC0CB), ("Plum", 0xDDA0DD),
        ("Powder Blue", 0xB0E0E6), ("Purple", 0x800080), ("Rebecca Purple", 0x663399), ("Red", 0xFF0000), ("Rosy Brown", 0xBC8F8F),
        ("Royal Blue", 0x4169E1), ("Saddle Brown", 0x8B4513), ("Salmon", 0xFA8072), ("Sandy Brown", 0xF4A460),
        ("Sea Green", 0x2E8B57), ("Seashell", 0xFFF5EE), ("Sienna", 0xA0522D), ("Silver", 0xC0C0C0), ("Sky Blue", 0x87CEEB),
        ("Slate Blue", 0x6A5ACD), ("Slate Gray", 0x708090), ("Snow", 0xFFFAFA), ("Spring Green", 0x00FF7F),
        ("Steel Blue", 0x4682B4), ("Tan", 0xD2B48C), ("Teal", 0x008080), ("Thistle", 0xD8BFD8), ("Tomato", 0xFF6347),
        ("Turquoise", 0x40E0D0), ("Violet", 0xEE82EE), ("Wheat", 0xF5DEB3), ("White", 0xFFFFFF), ("White Smoke", 0xF5F5F5),
        ("Yellow", 0xFFFF00), ("Yellow Green", 0x9ACD32),
    ]

    static var all: [String] { table.map(\.0) }
    private static let labs: [(String, (Double, Double, Double))] = table.map { name, hex in
        let r = Double((hex >> 16) & 0xFF) / 255, g = Double((hex >> 8) & 0xFF) / 255, b = Double(hex & 0xFF) / 255
        return (name, oklab(r, g, b))
    }

    static func name(for c: PickedColor) -> String {
        let s = c.srgb
        return name(r: s.0, g: s.1, b: s.2)
    }

    static func name(r: Double, g: Double, b: Double) -> String {
        let lab = oklab(r, g, b)
        var best = labs[0], bestD = Double.infinity
        for e in labs {
            let d = pow(e.1.0 - lab.0, 2) + pow(e.1.1 - lab.1, 2) + pow(e.1.2 - lab.2, 2)
            if d < bestD { bestD = d; best = e }
        }
        return best.0
    }

    static func oklab(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
        func lin(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let lr = lin(r), lg = lin(g), lb = lin(b)
        let l = cbrt(0.4122214708 * lr + 0.5363325363 * lg + 0.0514459929 * lb)
        let m = cbrt(0.2119034982 * lr + 0.6806995451 * lg + 0.1073969566 * lb)
        let s = cbrt(0.0883024619 * lr + 0.2817188376 * lg + 0.6299787005 * lb)
        return (0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    }
}

// MARK: - Contrast (WCAG 2.x and APCA)

enum Contrast {
    /// WCAG 2.x relative luminance of sRGB components.
    static func luminance(_ c: (Double, Double, Double)) -> Double {
        func lin(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(c.0) + 0.7152 * lin(c.1) + 0.0722 * lin(c.2)
    }

    /// WCAG 2.x contrast ratio (1…21).
    static func wcag(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) -> Double {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// APCA-W3 0.0.98G lightness contrast (Lc), text on background. Positive: dark text on light.
    static func apca(text: (Double, Double, Double), background: (Double, Double, Double)) -> Double {
        func y(_ c: (Double, Double, Double)) -> Double {
            var v = 0.2126729 * pow(c.0, 2.4) + 0.7151522 * pow(c.1, 2.4) + 0.0721750 * pow(c.2, 2.4)
            if v < 0.022 { v += pow(0.022 - v, 1.414) }
            return v
        }
        let yt = y(text), yb = y(background)
        guard abs(yb - yt) >= 0.0005 else { return 0 }
        let out: Double
        if yb > yt {
            let sapc = (pow(yb, 0.56) - pow(yt, 0.57)) * 1.14
            out = sapc < 0.1 ? 0 : sapc - 0.027
        } else {
            let sapc = (pow(yb, 0.65) - pow(yt, 0.62)) * 1.14
            out = sapc > -0.1 ? 0 : sapc + 0.027
        }
        return out * 100
    }

    struct Rating {
        let level: String, isLarge: Bool
        let threshold: Double
        let passes: Bool
        var label: String { isLarge ? String(localized: "\(level) Large") : level }
        /// For VoiceOver, which can't see the sign.
        var spoken: String { passes ? String(localized: "\(label) passes") : String(localized: "\(label) fails") }
    }

    static func wcagRatings(_ ratio: Double) -> [Rating] {
        [Rating(level: "AA", isLarge: false, threshold: 4.5, passes: ratio >= 4.5),
         Rating(level: "AA", isLarge: true, threshold: 3, passes: ratio >= 3),
         Rating(level: "AAA", isLarge: false, threshold: 7, passes: ratio >= 7),
         Rating(level: "AAA", isLarge: true, threshold: 4.5, passes: ratio >= 4.5)]
    }

    /// What an APCA Lc value is good for (from the APCA readability guidance).
    static func apcaUse(_ lc: Double) -> String {
        switch abs(lc) {
        case 90...: return String(localized: "Great for any text")
        case 75..<90: return String(localized: "Body text")
        case 60..<75: return String(localized: "Content text, 16 pt+")
        case 45..<60: return String(localized: "Large text and headlines")
        case 30..<45: return String(localized: "Large bold text, UI elements")
        case 15..<30: return String(localized: "Non-text only")
        default: return String(localized: "Not readable")
        }
    }
}

// MARK: - Color difference (CIEDE2000)

enum ColorDifference {
    static func deltaE2000(_ l1: (Double, Double, Double), _ l2: (Double, Double, Double)) -> Double {
        let (L1, a1, b1) = l1, (L2, a2, b2) = l2
        let C1 = hypot(a1, b1), C2 = hypot(a2, b2)
        let Cbar = (C1 + C2) / 2
        let G = 0.5 * (1 - sqrt(pow(Cbar, 7) / (pow(Cbar, 7) + pow(25, 7))))
        let a1p = (1 + G) * a1, a2p = (1 + G) * a2
        let C1p = hypot(a1p, b1), C2p = hypot(a2p, b2)
        func hue(_ b: Double, _ a: Double) -> Double {
            if a == 0 && b == 0 { return 0 }
            let h = atan2(b, a) * 180 / .pi
            return h < 0 ? h + 360 : h
        }
        let h1p = hue(b1, a1p), h2p = hue(b2, a2p)
        let dLp = L2 - L1, dCp = C2p - C1p
        var dhp = 0.0
        if C1p * C2p != 0 {
            dhp = h2p - h1p
            if dhp > 180 { dhp -= 360 } else if dhp < -180 { dhp += 360 }
        }
        let dHp = 2 * sqrt(C1p * C2p) * sin(dhp / 2 * .pi / 180)
        let Lbarp = (L1 + L2) / 2, Cbarp = (C1p + C2p) / 2
        var hbarp = h1p + h2p
        if C1p * C2p != 0 {
            if abs(h1p - h2p) <= 180 { hbarp /= 2 }
            else if h1p + h2p < 360 { hbarp = (h1p + h2p + 360) / 2 }
            else { hbarp = (h1p + h2p - 360) / 2 }
        }
        let rad = Double.pi / 180
        let T = 1 - 0.17 * cos((hbarp - 30) * rad) + 0.24 * cos(2 * hbarp * rad) + 0.32 * cos((3 * hbarp + 6) * rad) - 0.20 * cos((4 * hbarp - 63) * rad)
        let dTheta = 30 * exp(-pow((hbarp - 275) / 25, 2))
        let Rc = 2 * sqrt(pow(Cbarp, 7) / (pow(Cbarp, 7) + pow(25, 7)))
        let Sl = 1 + (0.015 * pow(Lbarp - 50, 2)) / sqrt(20 + pow(Lbarp - 50, 2))
        let Sc = 1 + 0.045 * Cbarp
        let Sh = 1 + 0.015 * Cbarp * T
        let Rt = -sin(2 * dTheta * rad) * Rc
        return sqrt(pow(dLp / Sl, 2) + pow(dCp / Sc, 2) + pow(dHp / Sh, 2) + Rt * (dCp / Sc) * (dHp / Sh))
    }

    static func deltaE(_ a: PickedColor, _ b: PickedColor) -> Double {
        deltaE2000(ColorMath.cieLab(a), ColorMath.cieLab(b))
    }

    static func verdict(_ dE: Double) -> String {
        switch dE {
        case ..<0.5: return String(localized: "Identical")
        case ..<1: return String(localized: "Practically identical")
        case ..<2.3: return String(localized: "Barely visible")
        case ..<5: return String(localized: "Noticeable side by side")
        case ..<10: return String(localized: "Clearly different")
        default: return String(localized: "Very different")
        }
    }
}
