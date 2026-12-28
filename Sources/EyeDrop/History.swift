import AppKit
import Combine

/// One picked color. Stored as unclipped sRGB so the exact on-screen color survives any later color-space choice.
struct HistoryEntry: Codable, Identifiable, Hashable {
    var id = UUID()
    var date = Date()
    var r: Double, g: Double, b: Double
    /// What was copied at the time.
    var copied: String
    var pinned = false

    var color: PickedColor { HistoryEntry.colorCache.color(for: self) }
    var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
}

/// Converting an entry to a PickedColor goes through ColorSync; remember the result per entry and color space.
final class PickedColorCache: @unchecked Sendable {
    private var cache: [String: PickedColor] = [:]
    private let lock = NSLock()
    func color(for e: HistoryEntry) -> PickedColor {
        let space = Settings.shared.colorSpace
        let key = "\(e.id)|\(space.rawValue)|\(e.r),\(e.g),\(e.b)"
        lock.lock(); defer { lock.unlock() }
        if let c = cache[key] { return c }
        let c = PickedColor.fromSRGB((e.r, e.g, e.b), space: space)
        if cache.count > 2000 { cache.removeAll() }
        cache[key] = c
        return c
    }
}

extension HistoryEntry {
    static let colorCache = PickedColorCache()
}

/// Recent picks, newest first. Saved as JSON in Application Support.
@MainActor
final class HistoryStore: ObservableObject {
    /// EYEDROP_HISTORY_FILE points tests and screenshots at a scratch file instead of the real history.
    static let shared = HistoryStore(url: ProcessInfo.processInfo.environment["EYEDROP_HISTORY_FILE"].map { URL(fileURLWithPath: $0) })

    @Published private(set) var entries: [HistoryEntry] = []
    @Published var selection: HistoryEntry.ID?

    private let url: URL

    init(url: URL? = nil) {
        if let url {
            self.url = url
        } else {
            let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("EyeDrop", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.url = dir.appendingPathComponent("history.json")
        }
        if let data = try? Data(contentsOf: self.url), let decoded = try? JSONDecoder().decode([HistoryEntry].self, from: data) {
            entries = decoded
        }
    }

    var selected: HistoryEntry? { entries.first { $0.id == selection } ?? entries.first }

    func add(_ color: PickedColor, copied: String) {
        guard Settings.shared.saveHistory else { return }
        let s = color.extendedSRGB
        // Picking the same color again just moves it to the top.
        if let i = entries.firstIndex(where: { abs($0.r - s.0) < 0.0005 && abs($0.g - s.1) < 0.0005 && abs($0.b - s.2) < 0.0005 }) {
            var e = entries.remove(at: i)
            e.date = Date(); e.copied = copied
            entries.insert(e, at: 0)
        } else {
            entries.insert(HistoryEntry(r: s.0, g: s.1, b: s.2, copied: copied), at: 0)
        }
        trim()
        selection = entries.first?.id
        save()
    }

    func togglePin(_ id: HistoryEntry.ID) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[i].pinned.toggle()
        save()
    }

    func remove(_ id: HistoryEntry.ID) {
        entries.removeAll { $0.id == id }
        if selection == id { selection = entries.first?.id }
        save()
    }

    /// Clears everything except pinned colors.
    func clearUnpinned() {
        entries.removeAll { !$0.pinned }
        selection = entries.first?.id
        save()
    }

    func trim(limit: Int = Settings.shared.historyLimit) {
        let limit = max(limit, 1)
        var unpinned = 0
        entries = entries.filter { e in
            if e.pinned { return true }
            unpinned += 1
            return unpinned <= limit
        }
    }

    func save() {
        let data = try? JSONEncoder().encode(entries)
        try? data?.write(to: url, options: .atomic)
    }
}

/// The colors being compared in the contrast checker.
@MainActor
final class ContrastModel: ObservableObject {
    static let shared = ContrastModel()

    @Published var text: (Double, Double, Double) = (0.1, 0.1, 0.12) { didSet { persist() } }
    @Published var background: (Double, Double, Double) = (0.96, 0.96, 0.97) { didSet { persist() } }

    enum Slot { case text, background }

    init() {
        let d = UserDefaults.app
        if let t = d.array(forKey: "contrast.text") as? [Double], t.count == 3 { text = (t[0], t[1], t[2]) }
        if let b = d.array(forKey: "contrast.background") as? [Double], b.count == 3 { background = (b[0], b[1], b[2]) }
    }

    func set(_ slot: Slot, _ c: PickedColor) {
        let s = c.srgb
        if slot == .text { text = s } else { background = s }
    }

    func swap() { let t = text; text = background; background = t }

    var textColor: PickedColor { .fromSRGB(text) }
    var backgroundColor: PickedColor { .fromSRGB(background) }
    var ratio: Double { Contrast.wcag(text, background) }
    var apca: Double { Contrast.apca(text: text, background: background) }

    private func persist() {
        UserDefaults.app.set([text.0, text.1, text.2], forKey: "contrast.text")
        UserDefaults.app.set([background.0, background.1, background.2], forKey: "contrast.background")
    }
}
