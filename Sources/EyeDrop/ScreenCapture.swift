import AppKit
import ScreenCaptureKit
import CoreMedia

/// The most recent frame of one display. Pixel values are exactly what the window server
/// composited, in the display's own color space (we never ask ScreenCaptureKit to convert).
struct CapturedFrame {
    let buffer: CVPixelBuffer
    let colorSpace: CGColorSpace?
    let generation: Int
}

final class DisplayCapture: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let displayID: CGDirectDisplayID
    let queue = DispatchQueue(label: "eyedrop.capture", qos: .userInteractive)
    var stream: SCStream?
    var onFrame: (() -> Void)?

    private let lock = NSLock()
    private var latest: CapturedFrame?
    private var generation = 0

    init(displayID: CGDirectDisplayID) { self.displayID = displayID }

    func frame() -> CapturedFrame? {
        lock.lock(); defer { lock.unlock() }
        return latest
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sb.isValid, let pb = sb.imageBuffer else { return }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
           let raw = attachments.first?[.status] as? Int,
           let status = SCFrameStatus(rawValue: raw), status != .complete {
            return
        }
        let cs = CVImageBufferGetColorSpace(pb)?.takeUnretainedValue()
        lock.lock()
        generation += 1
        let first = latest == nil
        latest = CapturedFrame(buffer: pb, colorSpace: cs, generation: generation)
        lock.unlock()
        if first, let onFrame { DispatchQueue.main.async(execute: onFrame) }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        NSLog("EyeDrop: capture stopped: \(error.localizedDescription)")
    }
}

@MainActor
final class ScreenCaptureManager {
    private var captures: [CGDirectDisplayID: DisplayCapture] = [:]
    private var session = 0

    func frame(for displayID: CGDirectDisplayID) -> CapturedFrame? {
        captures[displayID]?.frame()
    }

    /// Starts one stream per display (the display under the cursor first).
    func start(excludingWindowNumbers excluded: Set<Int>, firstDisplay: CGDirectDisplayID, onFrame: @escaping () -> Void) async throws {
        stop()
        session += 1
        let mySession = session
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard mySession == session else { return }
        // Exclude all of EyeDrop's windows (loupe, overlays, pill), including ones that appear later.
        let me = content.applications.first { $0.processID == getpid() }
        let excludedWindows = content.windows.filter { excluded.contains(Int($0.windowID)) || $0.owningApplication?.processID == getpid() }
        let displays = content.displays.filter { $0.displayID == firstDisplay } + content.displays.filter { $0.displayID != firstDisplay }

        for display in displays {
            let filter = me.map { SCContentFilter(display: display, excludingApplications: [$0], exceptingWindows: []) }
                ?? SCContentFilter(display: display, excludingWindows: excludedWindows)
            let cap = DisplayCapture(displayID: display.displayID)
            cap.onFrame = onFrame
            var stream: SCStream?
            // 10-bit first: measurably more accurate than 8-bit after profile conversion.
            for format in [kCVPixelFormatType_ARGB2101010LEPacked, kCVPixelFormatType_32BGRA] {
                let cfg = SCStreamConfiguration()
                let scale = CGFloat(filter.pointPixelScale)
                cfg.width = Int((filter.contentRect.width * scale).rounded())
                cfg.height = Int((filter.contentRect.height * scale).rounded())
                cfg.pixelFormat = format
                cfg.showsCursor = false
                cfg.scalesToFit = false
                cfg.minimumFrameInterval = CMTime(value: 1, timescale: 60)
                cfg.queueDepth = 4
                let s = SCStream(filter: filter, configuration: cfg, delegate: cap)
                do {
                    try s.addStreamOutput(cap, type: .screen, sampleHandlerQueue: cap.queue)
                    try await s.startCapture()
                    stream = s
                    break
                } catch {
                    NSLog("EyeDrop: stream start failed (format \(format)): \(error.localizedDescription)")
                    if format == kCVPixelFormatType_32BGRA { throw error }
                }
            }
            guard mySession == session else {
                try? await stream?.stopCapture()
                return
            }
            cap.stream = stream
            captures[display.displayID] = cap
        }
    }

    func stop() {
        session += 1
        for cap in captures.values {
            let s = cap.stream
            cap.onFrame = nil
            Task { try? await s?.stopCapture() }
        }
        captures.removeAll()
    }
}

/// Reads pixels out of a captured frame.
enum FrameReader {
    /// 10-bit full scale (verified against known on-screen colors with `--selftest`).
    static let fullScale10: Double = 1023
    struct Result {
        let image: CGImage?
        /// Averaged sample components (0…1) in the frame's color space.
        let rgb: (Double, Double, Double)
    }

    /// Crops an `n × n` patch centered on pixel (cx, cy) into a 16-bit image (no precision lost
    /// from 10-bit captures) and averages a `sample × sample` block at the center.
    static func read(_ pb: CVPixelBuffer, cx: Int, cy: Int, n: Int, sample: Int, colorSpace: CGColorSpace) -> Result {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return Result(image: nil, rgb: (0, 0, 0)) }
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        let bpr = CVPixelBufferGetBytesPerRow(pb)
        let is10 = CVPixelBufferGetPixelFormatType(pb) == kCVPixelFormatType_ARGB2101010LEPacked
        let full10 = FrameReader.fullScale10

        // Returns 16-bit components.
        @inline(__always) func px(_ x: Int, _ y: Int) -> (UInt16, UInt16, UInt16) {
            let p = base.advanced(by: y * bpr + x * 4)
            if is10 {
                let v = p.loadUnaligned(as: UInt32.self).littleEndian
                let r = UInt16((v >> 20) & 0x3FF), g = UInt16((v >> 10) & 0x3FF), b = UInt16(v & 0x3FF)
                return (r << 6 | r >> 4, g << 6 | g >> 4, b << 6 | b >> 4)
            } else {
                let q = p.assumingMemoryBound(to: UInt8.self)
                return (UInt16(q[2]) * 257, UInt16(q[1]) * 257, UInt16(q[0]) * 257)
            }
        }
        @inline(__always) func exact(_ x: Int, _ y: Int) -> (Double, Double, Double) {
            let p = base.advanced(by: y * bpr + x * 4)
            if is10 {
                let v = p.loadUnaligned(as: UInt32.self).littleEndian
                return (min(Double((v >> 20) & 0x3FF) / full10, 1), min(Double((v >> 10) & 0x3FF) / full10, 1), min(Double(v & 0x3FF) / full10, 1))
            } else {
                let q = p.assumingMemoryBound(to: UInt8.self)
                return (Double(q[2]) / 255, Double(q[1]) / 255, Double(q[0]) / 255)
            }
        }

        // Center sample (average)
        var sr = 0.0, sg = 0.0, sb = 0.0, count = 0.0
        let hs = sample / 2
        for y in (cy - hs)...(cy + hs) where y >= 0 && y < h {
            for x in (cx - hs)...(cx + hs) where x >= 0 && x < w {
                let c = exact(x, y)
                sr += c.0; sg += c.1; sb += c.2; count += 1
            }
        }
        let rgb = count > 0 ? (sr / count, sg / count, sb / count) : (0, 0, 0)

        guard n > 0 else { return Result(image: nil, rgb: rgb) }
        let half = n / 2
        var data = Data(count: n * n * 8)
        data.withUnsafeMutableBytes { raw in
            let out = raw.bindMemory(to: UInt16.self)
            for j in 0..<n {
                let y = cy - half + j
                guard y >= 0 && y < h else { continue }
                for i in 0..<n {
                    let x = cx - half + i
                    guard x >= 0 && x < w else { continue }
                    let c = px(x, y)
                    let o = (j * n + i) * 4
                    out[o] = c.0; out[o + 1] = c.1; out[o + 2] = c.2; out[o + 3] = 0xFFFF
                }
            }
        }
        let image = CGDataProvider(data: data as CFData).flatMap {
            CGImage(width: n, height: n, bitsPerComponent: 16, bitsPerPixel: 64, bytesPerRow: n * 8,
                    space: colorSpace,
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue),
                    provider: $0, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        }
        return Result(image: image, rgb: rgb)
    }
}

extension FrameReader {
    /// Average color of a pixel rectangle (inclusive), averaged in linear light so it matches what you see.
    /// Large areas are sampled on an even grid of at most `maxSamples` pixels.
    static func average(_ pb: CVPixelBuffer, x0: Int, y0: Int, x1: Int, y1: Int, maxSamples: Int) -> (Double, Double, Double) {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return (0, 0, 0) }
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        let bpr = CVPixelBufferGetBytesPerRow(pb)
        let is10 = CVPixelBufferGetPixelFormatType(pb) == kCVPixelFormatType_ARGB2101010LEPacked
        let ax = max(0, min(x0, x1)), bx = min(w - 1, max(x0, x1))
        let ay = max(0, min(y0, y1)), by = min(h - 1, max(y0, y1))
        guard ax <= bx, ay <= by else { return (0, 0, 0) }
        let count = (bx - ax + 1) * (by - ay + 1)
        let stride = max(1, Int(ceil(sqrt(Double(count) / Double(maxSamples)))))

        // Lookup tables: encoded value -> linear (sRGB-shaped transfer, which display profiles follow closely).
        func toLinear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        func toEncoded(_ v: Double) -> Double { v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055 }
        let lut: [Double] = is10 ? (0...1023).map { toLinear(Double($0) / 1023) } : (0...255).map { toLinear(Double($0) / 255) }

        var sr = 0.0, sg = 0.0, sb = 0.0, n = 0.0
        // Sample the center of each grid cell (not its corner) so edges aren't biased.
        var y = ay + (stride - 1) / 2
        while y <= by {
            let row = base.advanced(by: y * bpr)
            var x = ax + (stride - 1) / 2
            while x <= bx {
                let p = row.advanced(by: x * 4)
                if is10 {
                    let v = p.loadUnaligned(as: UInt32.self).littleEndian
                    sr += lut[Int((v >> 20) & 0x3FF)]; sg += lut[Int((v >> 10) & 0x3FF)]; sb += lut[Int(v & 0x3FF)]
                } else {
                    let q = p.assumingMemoryBound(to: UInt8.self)
                    sr += lut[Int(q[2])]; sg += lut[Int(q[1])]; sb += lut[Int(q[0])]
                }
                n += 1
                x += stride
            }
            y += stride
        }
        guard n > 0 else { return (0, 0, 0) }
        return (toEncoded(sr / n), toEncoded(sg / n), toEncoded(sb / n))
    }
}

enum Permissions {
    static var screenRecording: Bool { CGPreflightScreenCaptureAccess() }
    static func requestScreenRecording() { CGRequestScreenCaptureAccess() }
    static func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}
