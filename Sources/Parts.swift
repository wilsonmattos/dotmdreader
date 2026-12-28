import AppKit
import UniformTypeIdentifiers

/// A toolbar button. Lit, it is filled with the accent color, in active and inactive windows alike.
@MainActor final class ToolButton: NSButton {
    var lit = false { didSet { style() } }
    override var title: String { didSet { if title != oldValue { style() } } }
    override var wantsUpdateLayer: Bool { lit }
    override func updateLayer() { if lit { effectiveAppearance.performAsCurrentDrawingAppearance { layer?.backgroundColor = Memory.accent.cgColor } } else { super.updateLayer() } }
    private static var tall: CGFloat = 36 // as high as the unlit buttons beside it
    override var intrinsicContentSize: NSSize { let s = super.intrinsicContentSize; if !lit { Self.tall = max(28, s.height) }; return lit ? NSSize(width: s.width + 26, height: Self.tall) : s }
    override func layout() { super.layout(); if lit { layer?.cornerRadius = bounds.height / 2 } }
    private func style() {
        wantsLayer = true; imageHugsTitle = true; isBordered = !lit; layer?.cornerRadius = lit ? 14 : 0; layer?.backgroundColor = nil; contentTintColor = lit ? Memory.paper : nil
        attributedTitle = NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: lit ? .medium : .regular), .foregroundColor: lit ? Memory.paper : NSColor.controlTextColor])
        invalidateIntrinsicContentSize(); needsDisplay = true
    }
}

/// One line across the top of the window: what happened, and the buttons that help.
@MainActor final class Bar: NSView {
    let words: String
    private(set) var buttons: [NSButton] = []
    private var stack: NSStackView?
    /// In a narrow window the choices stand below the words, one under the other.
    override func layout() {
        if let s = stack, let w = superview?.bounds.width, w > 0 { let need = buttons.reduce(CGFloat(200)) { $0 + $1.intrinsicContentSize.width + 10 }, tall = need > w; if tall != (s.orientation == .vertical) { s.orientation = tall ? .vertical : .horizontal; s.alignment = tall ? .leading : .centerY } }
        super.layout()
    }
    init(_ words: String, _ choices: [(String, AnyObject, Selector)]) {
        self.words = words; super.init(frame: .zero); wantsLayer = true
        let l = NSTextField(wrappingLabelWithString: words); l.font = .systemFont(ofSize: 14); l.textColor = Memory.ink; l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal); l.setContentHuggingPriority(.init(1), for: .horizontal)
        buttons = choices.map { let b = NSButton(title: $0.0, target: $0.1, action: $0.2); b.controlSize = .large; b.bezelStyle = .push; b.setContentCompressionResistancePriority(.init(400), for: .horizontal); return b } // below what holds a window at its width, so the bar gives way and not the window
        let s = NSStackView(views: [l] + buttons); s.orientation = .horizontal; s.alignment = .centerY; s.spacing = 10; stack = s; s.edgeInsets = NSEdgeInsets(top: 9, left: 20, bottom: 9, right: 20); s.translatesAutoresizingMaskIntoConstraints = false; addSubview(s)
        NSLayoutConstraint.activate([s.topAnchor.constraint(equalTo: topAnchor), s.bottomAnchor.constraint(equalTo: bottomAnchor), s.leadingAnchor.constraint(equalTo: leadingAnchor), s.trailingAnchor.constraint(equalTo: trailingAnchor)])
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel(words)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { effectiveAppearance.performAsCurrentDrawingAppearance { layer?.backgroundColor = Memory.wash.cgColor } }
}

@MainActor final class FindBar: NSView, NSSearchFieldDelegate {
    var search: (String) -> Void = { _ in }, step: (Int) -> Void = { _ in }, close: () -> Void = {}
    let field = NSSearchField(), count = NSTextField(labelWithString: "")
    init() {
        super.init(frame: .zero); wantsLayer = true
        field.placeholderString = "Find on this page"; field.delegate = self; field.controlSize = .large; field.font = .systemFont(ofSize: 14); field.widthAnchor.constraint(greaterThanOrEqualToConstant: 160).isActive = true
        let wide = field.widthAnchor.constraint(equalToConstant: 320); wide.priority = .defaultHigh; wide.isActive = true
        count.font = .monospacedDigitSystemFont(ofSize: 14, weight: .regular); count.textColor = Memory.soft
        let b = { (s: String, t: String, a: Selector) -> NSButton in let b = NSButton(image: NSImage(systemSymbolName: s, accessibilityDescription: t)!, target: self, action: a); b.controlSize = .large; b.bezelStyle = .push; b.toolTip = t; return b }
        let done = NSButton(title: "Done", target: self, action: #selector(shut)); done.controlSize = .large; done.bezelStyle = .push
        let space = NSView(); space.setContentHuggingPriority(.init(1), for: .horizontal)
        let s = NSStackView(views: [field, b("chevron.up", "Previous match (Shift-Command-G)", #selector(up)), b("chevron.down", "Next match (Command-G)", #selector(down)), count, space, done]); s.spacing = 8; s.edgeInsets = NSEdgeInsets(top: 8, left: 20, bottom: 8, right: 20); s.translatesAutoresizingMaskIntoConstraints = false; addSubview(s)
        NSLayoutConstraint.activate([s.topAnchor.constraint(equalTo: topAnchor), s.bottomAnchor.constraint(equalTo: bottomAnchor), s.leadingAnchor.constraint(equalTo: leadingAnchor), s.trailingAnchor.constraint(equalTo: trailingAnchor)])
    }
    required init?(coder: NSCoder) { fatalError() }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { effectiveAppearance.performAsCurrentDrawingAppearance { layer?.backgroundColor = Memory.wash.cgColor } }
    func focus() { window?.makeFirstResponder(field); field.selectText(nil); if !field.stringValue.isEmpty { search(field.stringValue) } }
    func show(at: Int, of n: Int) { count.stringValue = field.stringValue.isEmpty ? "" : n == 0 ? "Not found" : "\(at) of \(n)" }
    func controlTextDidChange(_ n: Notification) { search(field.stringValue) }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        if s == #selector(NSResponder.insertNewline(_:)) { step(NSApp.currentEvent?.modifierFlags.contains(.shift) == true ? -1 : 1); return true }
        if s == #selector(NSResponder.cancelOperation(_:)) { close(); return true }
        return false
    }
    @objc private func up() { step(-1) }
    @objc private func down() { step(1) }
    @objc private func shut() { close() }
}

/// Every heading of the file. Type a few letters, or walk with the arrow keys, then press Return.
@MainActor final class OutlineList: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private let all: [[String: Any]], go: (Int) -> Void, table = NSTableView(), field = NSSearchField()
    private(set) var rows: [Int]
    init(_ list: [[String: Any]], go: @escaping (Int) -> Void) { all = list; rows = Array(list.indices); self.go = go; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError() }
    override func loadView() {
        let v = NSView(frame: NSRect(x: 0, y: 0, width: 380, height: min(620, CGFloat(all.count) * 36 + 72)))
        field.placeholderString = "Type a heading"; field.delegate = self; field.controlSize = .large; field.font = .systemFont(ofSize: 15); field.frame = NSRect(x: 14, y: v.bounds.height - 46, width: 352, height: 32); field.autoresizingMask = [.width, .minYMargin]
        let column = NSTableColumn(identifier: .init("h")); column.width = 378; column.resizingMask = .autoresizingMask; table.addTableColumn(column); table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle; table.headerView = nil; table.rowHeight = 34; table.dataSource = self; table.delegate = self; table.target = self; table.action = #selector(chosen); table.style = .plain; table.intercellSpacing = NSSize(width: 0, height: 2); table.backgroundColor = .clear; table.setAccessibilityLabel("Headings")
        let s = NSScrollView(frame: NSRect(x: 0, y: 6, width: 380, height: v.bounds.height - 60)); s.documentView = table; s.hasVerticalScroller = true; s.drawsBackground = false; s.autoresizingMask = [.width, .height]
        v.addSubview(field); v.addSubview(s); view = v
    }
    override func viewDidAppear() { super.viewDidAppear(); view.window?.makeFirstResponder(field); if let i = all.firstIndex(where: { $0["here"] as? Bool == true }) { pick(i) } }
    private func pick(_ r: Int) { guard rows.indices.contains(r) else { return }; table.selectRowIndexes([r], byExtendingSelection: false); table.scrollRowToVisible(r) }
    private final class Row: NSTableRowView {
        override var isEmphasized: Bool { get { false } set {} }
        override func drawSelection(in dirty: NSRect) { let r = bounds.insetBy(dx: 10, dy: 0); Memory.wash.setFill(); NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).fill(); Memory.accent.setFill(); NSBezierPath(roundedRect: NSRect(x: r.minX, y: r.minY + 6, width: 3, height: r.height - 12), xRadius: 1.5, yRadius: 1.5).fill() }
    }
    func tableView(_ t: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { Row() }
    func numberOfRows(in t: NSTableView) -> Int { rows.count }
    func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row: Int) -> NSView? {
        let h = all[rows[row]], cell = NSTableCellView(), level = h["level"] as? Int ?? 1, l = NSTextField(labelWithString: (h["text"] as? String ?? "") + (h["fresh"] as? Bool == true ? "  ●" : ""))
        l.font = .systemFont(ofSize: 15, weight: level == 1 ? .medium : .regular); l.textColor = level > 2 ? Memory.soft : Memory.ink; l.lineBreakMode = .byTruncatingTail; l.translatesAutoresizingMaskIntoConstraints = false; cell.addSubview(l); cell.textField = l; cell.toolTip = l.stringValue
        NSLayoutConstraint.activate([l.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 24 + CGFloat(level - 1) * 16), l.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -20), l.centerYAnchor.constraint(equalTo: cell.centerYAnchor)])
        return cell
    }
    func controlTextDidChange(_ n: Notification) { let q = field.stringValue; rows = all.indices.filter { q.isEmpty || (all[$0]["text"] as? String ?? "").localizedCaseInsensitiveContains(q) }; table.reloadData(); pick(0) }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        switch s {
        case #selector(NSResponder.moveDown(_:)): pick(min(rows.count - 1, table.selectedRow + 1))
        case #selector(NSResponder.moveUp(_:)): pick(max(0, table.selectedRow - 1))
        case #selector(NSResponder.insertNewline(_:)): use(table.selectedRow)
        case #selector(NSResponder.cancelOperation(_:)): view.window?.performClose(nil); dismiss(nil)
        default: return false
        }
        return true
    }
    @objc private func chosen() { use(table.clickedRow) }
    private func use(_ r: Int) { guard rows.indices.contains(r) else { return }; let i = rows[r]; view.window?.close(); go(i) }
}

@MainActor final class TextOptions: NSViewController {
    private let size = NSTextField(labelWithString: "")
    override func loadView() {
        let b = { (t: String, a: Selector) -> NSButton in let b = NSButton(title: t, target: self, action: a); b.controlSize = .large; b.bezelStyle = .push; b.widthAnchor.constraint(equalToConstant: 96).isActive = true; return b }
        size.alignment = .center; size.font = .monospacedDigitSystemFont(ofSize: 14, weight: .regular); size.widthAnchor.constraint(equalToConstant: 56).isActive = true
        let sizes = NSStackView(views: [b("Smaller", #selector(smaller)), size, b("Larger", #selector(larger))]); sizes.spacing = 8
        let pick = { (l: [String], on: Int, a: Selector) -> NSSegmentedControl in let s = NSSegmentedControl(labels: l, trackingMode: .selectOne, target: self, action: a); s.selectedSegment = on; s.controlSize = .large; s.segmentDistribution = .fillEqually; s.widthAnchor.constraint(equalToConstant: 264).isActive = true; return s }
        let s = NSStackView(views: [sizes, pick(["Serif", "Sans"], Memory.sans ? 1 : 0, #selector(face(_:))), pick(["Match Mac", "Light", "Dark"], Memory.look == "light" ? 1 : Memory.look == "dark" ? 2 : 0, #selector(look(_:)))])
        s.orientation = .vertical; s.spacing = 14; s.translatesAutoresizingMaskIntoConstraints = false
        let v = NSView(); v.addSubview(s); view = v; show()
        NSLayoutConstraint.activate([s.topAnchor.constraint(equalTo: v.topAnchor, constant: 20), s.bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -20), s.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 20), s.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -20)])
    }
    private func show() { size.stringValue = "\(Int((Memory.size * 100).rounded()))%" }
    @objc private func smaller() { Memory.size -= 0.1; show() }
    @objc private func larger() { Memory.size += 0.1; show() }
    @objc private func face(_ s: NSSegmentedControl) { Memory.sans = s.selectedSegment == 1 }
    @objc private func look(_ s: NSSegmentedControl) { Memory.look = ["", "light", "dark"][s.selectedSegment] }
}

/// The default app for markdown files. macOS asks the person once more before it changes anything.
enum Default {
    static let type = UTType("net.daringfireball.markdown") ?? UTType(filenameExtension: "md")!
    static var isMe: Bool { NSWorkspace.shared.urlForApplication(toOpen: type).flatMap { Bundle(url: $0)?.bundleIdentifier } == Bundle.main.bundleIdentifier }
    static func set(_ say: @escaping (String) -> Void) {
        NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: type) { e in DispatchQueue.main.async { say(e == nil && isMe ? "Markdown files now open in \(Memory.name)." : "Nothing was changed. You can do this later in the \(Memory.name) menu.") } }
    }
}
