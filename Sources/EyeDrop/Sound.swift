import AppKit

enum CopySound: String, CaseIterable, Identifiable {
    case drop, pop, tink, bottle
    var id: String { rawValue }
    var title: String {
        switch self {
        case .drop: String(localized: "Drop")
        case .pop: String(localized: "Pop")
        case .tink: String(localized: "Tink")
        case .bottle: String(localized: "Bottle")
        }
    }
}

/// Plays the confirmation sound after copying.
@MainActor
enum SoundPlayer {
    private static var cache: [CopySound: NSSound] = [:]

    static func play(_ sound: CopySound, volume: Float = 0.6) {
        let s: NSSound?
        if let cached = cache[sound] {
            s = cached
        } else {
            switch sound {
            case .drop: s = NSSound(data: synthesizeDrop())
            case .pop: s = NSSound(named: "Pop")
            case .tink: s = NSSound(named: "Tink")
            case .bottle: s = NSSound(named: "Bottle")
            }
            cache[sound] = s
        }
        guard let s else { return }
        s.stop()
        s.volume = volume
        s.play()
    }

    /// A short, soft water-drop "blip": a rising sine with a fast decay.
    private static func synthesizeDrop() -> Data {
        let rate = 44_100.0, duration = 0.16
        let n = Int(rate * duration)
        var samples = [Int16](repeating: 0, count: n)
        var phase = 0.0
        for i in 0..<n {
            let t = Double(i) / rate
            let sweep = min(t / 0.045, 1)
            let freq = 520 + 1250 * pow(sweep, 1.6)
            phase += 2 * .pi * freq / rate
            let attack = min(t / 0.003, 1)
            let env = attack * exp(-t / 0.032)
            let v = sin(phase) * env * 0.55 + sin(phase * 2) * env * 0.06
            samples[i] = Int16(max(-1, min(1, v)) * 32_000)
        }
        var data = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; data.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: UInt16) { var x = v.littleEndian; data.append(Data(bytes: &x, count: 2)) }
        data.append("RIFF".data(using: .ascii)!); u32(UInt32(36 + n * 2))
        data.append("WAVEfmt ".data(using: .ascii)!); u32(16); u16(1); u16(1)
        u32(UInt32(rate)); u32(UInt32(rate) * 2); u16(2); u16(16)
        data.append("data".data(using: .ascii)!); u32(UInt32(n * 2))
        samples.withUnsafeBufferPointer { data.append(Data(buffer: $0)) }
        return data
    }
}
