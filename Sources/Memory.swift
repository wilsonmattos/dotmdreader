import AppKit
import CryptoKit

/// What the app remembers between launches: text size, typeface, appearance, and per file where you stopped and what it said.
enum Memory {
    static var store = UserDefaults.standard
    static let name = "dotMD Reader"
    static let accent = NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(srgbRed: 0.949, green: 0.745, blue: 0.408, alpha: 1) : NSColor(srgbRed: 0.557, green: 0.329, blue: 0, alpha: 1) }
    static let paper = NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(srgbRed: 0.106, green: 0.122, blue: 0.220, alpha: 1) : NSColor(srgbRed: 0.961, green: 0.965, blue: 0.984, alpha: 1) }
    static let ink = NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(srgbRed: 0.890, green: 0.902, blue: 0.953, alpha: 1) : NSColor(srgbRed: 0.114, green: 0.133, blue: 0.259, alpha: 1) }
    static let soft = NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(srgbRed: 0.706, green: 0.729, blue: 0.839, alpha: 1) : NSColor(srgbRed: 0.290, green: 0.314, blue: 0.447, alpha: 1) }
    static let wash = NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(srgbRed: 0.145, green: 0.165, blue: 0.286, alpha: 1) : NSColor(srgbRed: 0.914, green: 0.925, blue: 0.965, alpha: 1) }

    static let changed = Notification.Name("settings changed")
    static var size: Double { get { let s = store.double(forKey: "size"); return s == 0 ? 1 : s } set { store.set(min(2.4, max(0.7, (newValue * 10).rounded() / 10)), forKey: "size"); tell() } }
    static var sans: Bool { get { store.bool(forKey: "sans") } set { store.set(newValue, forKey: "sans"); tell() } }
    static var face: String { sans ? "sans" : "serif" }
    /// "" follows the Mac, otherwise "light" or "dark".
    static var look: String { get { store.string(forKey: "look") ?? "" } set { store.set(newValue, forKey: "look"); apply(); tell() } }
    static func apply() { NSApp.appearance = look == "light" ? NSAppearance(named: .aqua) : look == "dark" ? NSAppearance(named: .darkAqua) : nil }
    private static func tell() { NotificationCenter.default.post(name: changed, object: nil) }

    static func key(_ url: URL) -> String { SHA256.hash(data: Data(url.resolvingSymlinksInPath().path.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined() }
    static var folder: URL = {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(Bundle.main.bundleIdentifier ?? name).appendingPathComponent("Read")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); return u
    }()
    static func place(_ url: URL) -> Double { (store.dictionary(forKey: "places")?[key(url)] as? Double) ?? 0 }
    static func lastRead(_ url: URL) -> String? { try? String(contentsOf: folder.appendingPathComponent(key(url)), encoding: .utf8) }
    static func remember(_ url: URL, place: Double, text: String) {
        keep(place, for: url, in: "places", atMost: 800)
        let f = folder.appendingPathComponent(key(url)), fm = FileManager.default
        guard text.utf8.count < 2_000_000 else { try? fm.removeItem(at: f); return } // an older, shorter copy would mark everything as new
        fm.createFile(atPath: f.path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o600])
        if let old = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey]), old.count > 300 {
            let when = { (u: URL) in (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
            for u in old.sorted(by: { when($0) < when($1) }).prefix(old.count - 300) { try? fm.removeItem(at: u) }
        }
    }
    static func mark(_ d: Data) -> String { SHA256.hash(data: d).prefix(16).map { String(format: "%02x", $0) }.joined() }
    static func base(_ url: URL) -> String? { store.dictionary(forKey: "bases")?[key(url)] as? String }
    static func setBase(_ url: URL, _ mark: String) { keep(mark, for: url, in: "bases", atMost: 200) }
    /// When there is no more room, the one that was not used for the longest time goes.
    private static func keep(_ value: Any, for url: URL, in name: String, atMost n: Int) {
        let k = key(url); var all = store.dictionary(forKey: name) ?? [:], order = (store.stringArray(forKey: name + " order") ?? []).filter { $0 != k && all[$0] != nil }
        all[k] = value; order.append(k)
        while all.count > n { all[all.keys.first { !order.contains($0) } ?? order.removeFirst()] = nil }
        store.set(all, forKey: name); store.set(order, forKey: name + " order")
    }
    static func forget() {
        for n in ["places", "bases"] { store.removeObject(forKey: n); store.removeObject(forKey: n + " order") }
        for u in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.removeItem(at: u) }
    }
}
