import AppKit
import ScreenCaptureKit

/// `EyeDrop --record-sidebar <dir>`: films the settings window while the sidebar closes and opens, at the smallest
/// and the usual size, and saves every frame. Also reports how small the window can get.
@MainActor
enum SidebarRecording {
    static func run(dir: String) {
        SettingsWindowController.shared.show("general")
        Task { @MainActor in
            guard let w = SettingsWindowController.shared.currentWindow else { exit(1) }
            var log = ""
            do {
                for (name, size) in [("smallest", w.contentMinSize), ("usual", NSSize(width: 820, height: 640))] {
                    w.setContentSize(size)
                    try await Task.sleep(nanoseconds: 900_000_000)
                    log += "\(name): window \(w.frame.size), limits \(w.contentMinSize) to \(w.contentMaxSize.width)\n"
                    for way in ["closes", "opens"] {
                        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                        guard let target = content.windows.first(where: { Int($0.windowID) == w.windowNumber }) else { throw CocoaError(.featureUnsupported) }
                        let film = Film()
                        try await film.start(target)
                        try await Task.sleep(nanoseconds: 300_000_000)
                        SettingsSnapshot.toggleSidebar()
                        try await Task.sleep(nanoseconds: 700_000_000)
                        let frames = try await film.stop()
                        for (i, frame) in frames.enumerated() {
                            let png = NSBitmapImageRep(cgImage: frame.image).representation(using: .png, properties: [:])
                            try png?.write(to: URL(fileURLWithPath: String(format: "%@/%@-%@-%02d.png", dir, name, way, i)))
                        }
                        let times = frames.map { String(format: "%.0f", ($0.time - frames[0].time) * 1000) }.joined(separator: " ")
                        log += "\(name) \(way): \(frames.count) frames at \(times) ms\n"
                    }
                }
                // As by hand: the limits only count for dragging, so ask the window what it would allow.
                w.setContentSize(NSSize(width: 300, height: 200))
                try await Task.sleep(nanoseconds: 500_000_000)
                let ok = w.contentMinSize.width == 660 && w.contentMinSize.height >= 440 && w.contentMaxSize.width == SettingsWindowController.maxWidth
                log += "asked for 300 x 200: \(w.frame.size), limits \(w.contentMinSize) to \(w.contentMaxSize.width), \(ok ? "right" : "WRONG")\n"
            } catch { log += "FAILED: \(error)\n" }
            try? log.write(toFile: dir + "/recording.txt", atomically: true, encoding: .utf8)
            exit(0)
        }
    }

    private final class Film: NSObject, SCStreamOutput, @unchecked Sendable {
        private let queue = DispatchQueue(label: "film")
        private let context = CIContext()
        private var stream: SCStream?
        private var frames: [(time: Double, image: CGImage)] = []

        func start(_ window: SCWindow) async throws {
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let config = SCStreamConfiguration()
            config.showsCursor = false
            config.width = Int(filter.contentRect.width); config.height = Int(filter.contentRect.height)
            config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
            config.queueDepth = 8
            let stream = SCStream(filter: filter, configuration: config, delegate: nil)
            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            try await stream.startCapture()
            self.stream = stream
        }
        func stop() async throws -> [(time: Double, image: CGImage)] {
            try await stream?.stopCapture()
            return queue.sync { frames }
        }
        // Only called when something in the window changed.
        func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
            guard let pixels = buffer.imageBuffer else { return }
            let image = CIImage(cvImageBuffer: pixels)
            if let copy = context.createCGImage(image, from: image.extent) { frames.append((buffer.presentationTimeStamp.seconds, copy)) }
        }
    }
}
