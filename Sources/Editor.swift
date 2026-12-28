import AppKit

/// Plain markdown in a calm editor: one column, light color, everything a Mac text view can do.
@MainActor final class Editor: NSObject, NSTextViewDelegate {
    let scroll = NSScrollView(), view: NSTextView
    var typed: () -> Void = {}, undo: () -> UndoManager? = { nil }
    private var fences: [Int] = [], quiet = false

    override init() {
        let storage = NSTextStorage(), layout = NSLayoutManager(), box = NSTextContainer(size: NSSize(width: 700, height: CGFloat.greatestFiniteMagnitude))
        storage.addLayoutManager(layout); layout.addTextContainer(box); layout.allowsNonContiguousLayout = true; box.widthTracksTextView = true; box.lineFragmentPadding = 0
        view = NSTextView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), textContainer: box)
        super.init()
        view.isVerticallyResizable = true; view.isHorizontallyResizable = false; view.autoresizingMask = [.width]; view.minSize = .zero; view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.isRichText = false; view.importsGraphics = false; view.allowsUndo = true; view.usesFindBar = true; view.isIncrementalSearchingEnabled = true
        view.isAutomaticQuoteSubstitutionEnabled = false; view.isAutomaticDashSubstitutionEnabled = false; view.isAutomaticTextReplacementEnabled = false; view.isAutomaticLinkDetectionEnabled = false; view.isAutomaticDataDetectionEnabled = false; view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false; view.smartInsertDeleteEnabled = false
        view.drawsBackground = true; view.backgroundColor = Memory.paper; view.insertionPointColor = Memory.accent; view.textColor = Memory.ink
        view.selectedTextAttributes = [.backgroundColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(srgbRed: 0.353, green: 0.290, blue: 0.173, alpha: 1) : NSColor(srgbRed: 0.984, green: 0.886, blue: 0.706, alpha: 1) }]
        view.setAccessibilityLabel("Markdown text"); view.delegate = self
        scroll.documentView = view; scroll.hasVerticalScroller = true; scroll.drawsBackground = true; scroll.backgroundColor = Memory.paper; scroll.findBarPosition = .aboveContent
        scroll.contentView.postsBoundsChangedNotifications = true
        style()
    }
    func undoManager(for view: NSTextView) -> UndoManager? { undo() }
    func layout() { let side = max(26, (scroll.contentSize.width - 760 * CGFloat(max(1, Memory.size))) / 2); if abs(view.textContainerInset.width - side) > 0.5 { view.textContainerInset = NSSize(width: side, height: 44) } }

    private var font: NSFont { .monospacedSystemFont(ofSize: 14.5 * CGFloat(Memory.size), weight: .regular) }
    private var bold: NSFont { .monospacedSystemFont(ofSize: 14.5 * CGFloat(Memory.size), weight: .semibold) }
    private var plain: [NSAttributedString.Key: Any] { let p = NSMutableParagraphStyle(); p.lineHeightMultiple = 1.42; return [.font: font, .foregroundColor: Memory.ink, .paragraphStyle: p, .baselineOffset: 2] }
    func style() { view.font = font; view.typingAttributes = plain; view.defaultParagraphStyle = plain[.paragraphStyle] as? NSParagraphStyle; color(all: true); layout() }

    /// A text from outside: from the file, or from the version the person chose. It is not an edit unless `undoable`.
    func set(_ s: String, undoable: Bool = false) {
        guard !s.isExactly(view.string) else { return }
        let sel = view.selectedRange(), top = scroll.contentView.bounds.origin
        let old = view.string as NSString, new = s as NSString
        // Only the part that differs is replaced, so the cursor stays with its words.
        var a = 0; let m = min(old.length, new.length); while a < m, old.character(at: a) == new.character(at: a) { a += 1 }
        var b = 0; while b < m - a, old.character(at: old.length - 1 - b) == new.character(at: new.length - 1 - b) { b += 1 }
        // Never between the two halves of an emoji.
        if a > 0, UTF16.isLeadSurrogate(old.character(at: a - 1)) { a -= 1 }
        if b > 0, UTF16.isTrailSurrogate(old.character(at: old.length - b)) { b -= 1 }
        let r = NSRange(location: a, length: old.length - a - b), with = new.substring(with: NSRange(location: a, length: new.length - a - b)), more = new.length - old.length // now, because `old` changes with the view
        quiet = !undoable
        if undoable { if view.shouldChangeText(in: r, replacementString: with) { view.textStorage?.replaceCharacters(in: r, with: with); view.didChangeText() } }
        else { view.textStorage?.replaceCharacters(in: r, with: with) }
        quiet = false
        color(all: true)
        // What is selected stays selected, unless the change touches it.
        let to = NSMaxRange(sel) <= a ? sel : sel.location >= NSMaxRange(r) ? NSRange(location: sel.location + more, length: sel.length) : NSRange(location: a, length: 0)
        view.setSelectedRange(to)
        scroll.contentView.scroll(to: top); scroll.reflectScrolledClipView(scroll.contentView)
    }
    private var edited = NSRange(location: 0, length: 0)
    func textView(_ v: NSTextView, shouldChangeTextIn r: NSRange, replacementString s: String?) -> Bool { edited = NSRange(location: r.location, length: (s as NSString?)?.length ?? r.length); return true }
    func textDidChange(_ n: Notification) { if !quiet { color(all: false); typed() } }

    // ---------- place ----------
    func start(ofLine n: Int) -> Int { let s = view.string as NSString; var i = 0, l = 0; while l < n, i < s.length { var e = 0; s.getLineStart(nil, end: &e, contentsEnd: nil, for: NSRange(location: i, length: 0)); if e == i { break }; i = e; l += 1 }; return i }
    func line(of at: Int) -> Int { let s = view.string as NSString; var i = 0, l = 0; while i < at { var e = 0; s.getLineStart(nil, end: &e, contentsEnd: nil, for: NSRange(location: i, length: 0)); if e > at || e == i { break }; i = e; l += 1 }; return l }
    private func y(of at: Int) -> CGFloat {
        guard let l = view.layoutManager, (view.string as NSString).length > 0 else { return 0 }
        l.ensureLayout(forCharacterRange: NSRange(location: 0, length: min(at + 1, (view.string as NSString).length)))
        let g = l.glyphIndexForCharacter(at: min(at, (view.string as NSString).length - 1))
        return l.lineFragmentRect(forGlyphAt: g, effectiveRange: nil).minY + view.textContainerInset.height
    }
    /// Shows a line near the top, with the cursor at its start.
    func go(to line: Double, cursor: Bool = true) {
        layout(); let n = Int(line), at = start(ofLine: n), next = start(ofLine: n + 1), a = y(of: at), b = next > at ? y(of: next) : a
        if cursor { view.setSelectedRange(NSRange(location: at, length: 0)) }
        let to = line < 1 ? 0 : max(0, a + (b - a) * CGFloat(line - Double(n)) - 40)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: to)); scroll.reflectScrolledClipView(scroll.contentView)
    }
    /// The line at the top of what is visible.
    var line: Double {
        guard let l = view.layoutManager, let c = view.textContainer, (view.string as NSString).length > 0 else { return 0 }
        let top = scroll.contentView.bounds.minY; if top < 2 { return 0 }
        let g = l.glyphIndex(for: NSPoint(x: 0, y: top + 40 - view.textContainerInset.height), in: c), at = l.characterIndexForGlyph(at: g), n = line(of: at), s = start(ofLine: n), e = start(ofLine: n + 1), a = y(of: s), b = e > s ? y(of: e) : a
        return Double(n) + (b > a ? Double(max(0, min(0.99, (top + 40 - a) / (b - a)))) : 0)
    }

    // ---------- color ----------
    // Links and bold words are looked for up to 1000 characters, or a line full of brackets would be read to its end from each of them.
    private static let rules: [(NSRegularExpression, Int, NSColor)] = {
        let c = { (l: (CGFloat, CGFloat, CGFloat), d: (CGFloat, CGFloat, CGFloat)) in NSColor(name: nil) { let v = $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? d : l; return NSColor(srgbRed: v.0 / 255, green: v.1 / 255, blue: v.2 / 255, alpha: 1) } }
        let green = c((63, 107, 46), (180, 215, 155)), plum = c((122, 47, 134), (226, 169, 236)), gray = c((95, 101, 132), (163, 169, 198)), r = { try! NSRegularExpression(pattern: $0, options: [.anchorsMatchLines]) }
        return [(r("^[ \\t]*>.*$"), 0, green), (r("^[ \\t]*(?:[-*+]|\\d+[.)])[ \\t](?:\\[[ xX]\\]\\s)?"), 0, gray), (r("\\|"), 0, gray), (r("!?\\[[^\\]\\n]{0,1000}\\](?=[(\\[])"), 0, plum), (r("(?<=\\])\\([^)\\n]{0,1000}\\)"), 0, gray), (r("`[^`\\n]+`"), 0, Memory.accent), (r("^#{1,6}\\s.*$"), 0, Memory.accent)]
    }()
    private static let strong = try! NSRegularExpression(pattern: "(\\*\\*|__)(?=\\S)[^\\n]{1,1000}?\\1"), fence = try! NSRegularExpression(pattern: "^\\s{0,3}(```|~~~).*$", options: [.anchorsMatchLines])
    private func color(all: Bool) {
        guard let t = view.textStorage else { return }
        let s = t.string as NSString, whole = NSRange(location: 0, length: s.length)
        guard s.length < 600_000 else { if all { t.setAttributes(plain, range: whole) }; return }
        let marks = Self.fence.matches(in: t.string, range: whole).map(\.range), starts = marks.map(\.location)
        var r = whole
        if !all, starts.count == fences.count { let e = NSIntersectionRange(edited, whole); r = s.paragraphRange(for: e.length > 0 ? e : NSRange(location: min(edited.location, s.length), length: 0)); if r.location > 0 { r = NSUnionRange(r, s.paragraphRange(for: NSRange(location: r.location - 1, length: 0))) } }
        fences = starts
        t.beginEditing(); t.setAttributes(plain, range: r)
        var inside: [NSRange] = [], i = 0
        while i < marks.count { let e = i + 1 < marks.count ? NSMaxRange(marks[i + 1]) : s.length; inside.append(NSRange(location: marks[i].location, length: e - marks[i].location)); i += 2 }
        let isCode = { (x: NSRange) in inside.contains { NSIntersectionRange($0, x).length > 0 } }
        for (rule, group, color) in Self.rules { rule.enumerateMatches(in: t.string, range: r) { m, _, _ in if let m, !isCode(m.range) { t.addAttribute(.foregroundColor, value: color, range: m.range(at: group)); if color == Memory.accent, s.character(at: m.range.location) == 35 { t.addAttribute(.font, value: self.bold, range: m.range) } } } }
        Self.strong.enumerateMatches(in: t.string, range: r) { m, _, _ in if let m, !isCode(m.range) { t.addAttribute(.font, value: self.bold, range: m.range) } }
        for c in inside { let x = NSIntersectionRange(c, r); if x.length > 0 { t.addAttribute(.foregroundColor, value: Memory.accent, range: x) } }
        t.endEditing()
    }
}
