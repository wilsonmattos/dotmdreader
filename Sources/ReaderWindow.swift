import AppKit
import os

/// The window: the page, the editor in its place, and a quiet toolbar.
@MainActor final class ReaderWindow: NSWindowController, NSWindowDelegate, NSToolbarDelegate, NSMenuItemValidation {
    let doc: MarkdownDocument, page = Page.take(), editor = Editor()
    private let bars = NSStackView(), body = NSView(), findBar = FindBar()
    private(set) var editing = false
    private(set) var state: [String: Any] = [:]
    private(set) var shown = false
    private var entry: (line: Double, y: Double, text: String, top: CGFloat)?, busy = false, waiting: Bool?, notice: Bar?, offer = false
    private var button: [String: ToolButton] = [:]
    static let width: CGFloat = 1200, log = Logger(subsystem: Bundle.main.bundleIdentifier ?? Memory.name, category: "open")

    init(_ d: MarkdownDocument) {
        doc = d
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1400, height: 900)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: min(Self.width, screen.width - 60), height: min(920, screen.height - 60)), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        super.init(window: w)
        w.minSize = NSSize(width: 420, height: 320); w.titlebarAppearsTransparent = true; w.titlebarSeparatorStyle = .none; w.toolbarStyle = .unified; w.backgroundColor = Memory.paper; w.tabbingIdentifier = "reader"; w.delegate = self
        w.contentView = NSView(); shouldCascadeWindows = true
        if !w.setFrameUsingName("Reader") { w.center() }
        windowFrameAutosaveName = "Reader"
        let root = w.contentView!
        bars.orientation = .vertical; bars.spacing = 0; bars.alignment = .leading; bars.distribution = .fill
        for v in [bars, body] { v.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(v) }
        NSLayoutConstraint.activate([bars.topAnchor.constraint(equalTo: root.topAnchor), bars.leadingAnchor.constraint(equalTo: root.leadingAnchor), bars.trailingAnchor.constraint(equalTo: root.trailingAnchor), body.topAnchor.constraint(equalTo: bars.bottomAnchor), body.leadingAnchor.constraint(equalTo: root.leadingAnchor), body.trailingAnchor.constraint(equalTo: root.trailingAnchor), body.bottomAnchor.constraint(equalTo: root.bottomAnchor)])
        root.layoutSubtreeIfNeeded(); page.view.frame = body.bounds; page.view.autoresizingMask = [.width, .height]; page.view.alphaValue = 0; page.view.pageZoom = CGFloat(Memory.size); body.addSubview(page.view)
        page.heard = { [weak self] in self?.heard($0) }
        page.dropped = { if MarkdownDocument.isMarkdown($0) { Links.document($0, nil) } }
        page.restarted = { [weak self] in Task { @MainActor in await self?.first() } }
        editor.typed = { [weak self] in guard let self else { return }; self.doc.text = self.editor.view.string; self.doc.checkEdited(); if !self.editing { self.reload(marked: false) } }
        editor.undo = { [weak self] in self?.doc.undoManager }
        findBar.search = { [weak self] q in Task { @MainActor in self?.found(await self?.page.call("page.find(q)", ["q": q])) } }
        findBar.step = { [weak self] d in Task { @MainActor in self?.found(await self?.page.call("page.step(d)", ["d": d])) } }
        findBar.close = { [weak self] in self?.closeFind() }
        let t = NSToolbar(identifier: "reader"); t.delegate = self; t.displayMode = .iconOnly; t.allowsUserCustomization = false; w.toolbar = t
        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged), name: Memory.changed, object: nil)
        Task { @MainActor in await self.first() }
    }
    required init?(coder: NSCoder) { fatalError() }

    // ---------- the page ----------
    private func first() async {
        var a: [String: Any] = ["text": doc.text, "folder": Output.folder(doc), "face": Memory.face, "line": 0.0]
        var since = ""
        if let u = doc.fileURL { a["line"] = Memory.place(u); if let s = Memory.lastRead(u), !s.isExactly(doc.text) { a["since"] = s; since = ", since" } }
        // The page is told its width a moment after the window has it. Shown before that, tables and the place would be made for another width.
        window?.contentView?.layoutSubtreeIfNeeded(); await page.call("page.wide(w)", ["w": page.view.bounds.width / page.view.pageZoom])
        await page.call("page.show({text, folder, face, line\(since)})", a)
        page.view.alphaValue = 1; shown = true; Self.log.notice("page shown")
        if !editing { window?.makeFirstResponder(page.view) }
        offerDefault(); offerUpdate()
    }
    /// The text changed outside this window. One update runs at a time, and the newest text always wins.
    func reload(marked: Bool) {
        editor.set(doc.text); refreshBars()
        if busy { waiting = (waiting ?? false) || marked; return }
        busy = true
        Task { @MainActor in
            await page.call("page.update(text, marked)", ["text": doc.text, "marked": marked]); busy = false
            if let again = waiting { waiting = nil; reload(marked: again) }
        }
    }
    func replaceText(_ s: String) { editor.set(doc.text); editor.set(s, undoable: true); doc.text = s; if !editing { reload(marked: false) } }
    func folderChanged() { synchronizeWindowTitleWithDocumentName(); Task { @MainActor in await page.call("page.folder(f)", ["f": Output.folder(doc)]) } }
    func go(to anchor: String) { Task { @MainActor in if editing { await done() }; await page.call("page.anchor(a)", ["a": anchor]) } }

    private func heard(_ m: [String: Any]) {
        switch m["type"] as? String {
        case "state":
            state = m
            let section = m["section"] as? String ?? "", part = m["part"] as? String ?? ""
            if !editing { window?.subtitle = part.isEmpty ? section : section.isEmpty ? part : "\(section) › \(part)" }
            refreshButtons()
        case "link": if let h = m["href"] as? String { doc.open(link: h) }
        case "copy": if let t = m["text"] as? String { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(t, forType: .string) }
        default: break
        }
    }
    func remember() { if let u = doc.fileURL, let t = doc.base, shown { Memory.remember(u, place: editing ? editor.line : state["line"] as? Double ?? 0, text: t) } }

    // ---------- edit ----------
    @objc func toggleEditing(_ sender: Any?) { Task { @MainActor in editing ? await done() : await edit() } }
    func edit() async {
        guard !editing, shown else { return }
        if looking { looking = false; refreshBars() }
        let line = await page.call("page.line()") as? Double ?? 0, y = await page.call("page.y()") as? Double ?? 0
        closeFind(); editing = true
        editor.set(doc.text); editor.scroll.frame = body.bounds; editor.scroll.autoresizingMask = [.width, .height]; body.addSubview(editor.scroll); page.view.isHidden = true
        editor.scroll.layoutSubtreeIfNeeded(); editor.go(to: line); entry = (line, y, doc.text, editor.scroll.contentView.bounds.minY)
        window?.makeFirstResponder(editor.view); window?.subtitle = "Markdown"; refreshButtons()
    }
    func done() async {
        guard editing else { return }
        let line = editor.line, same = entry.map { $0.text.isExactly(doc.text) && abs($0.top - editor.scroll.contentView.bounds.minY) < 1 } ?? false, y = entry?.y ?? 0
        editing = false; page.view.isHidden = false
        await page.call("page.update(text, false)", ["text": doc.text])
        await page.call(same ? "page.toY(y)" : "page.to(line)", ["y": y, "line": line])
        editor.scroll.removeFromSuperview(); window?.makeFirstResponder(page.view)
        state["shown"] = nil; heard(state); refreshButtons()
    }
    func windowDidResize(_ n: Notification) { if editing { editor.layout() } }

    // ---------- settings ----------
    @objc private func settingsChanged() {
        page.view.pageZoom = CGFloat(Memory.size); editor.style()
        Task { @MainActor in await page.call("page.face(f)", ["f": Memory.face]) }
    }

    // ---------- toolbar ----------
    private static let tools: [(String, String, String, Selector)] = [
        ("changes", "", "arrow.down", #selector(nextChange(_:))), ("contents", "Contents", "list.bullet.indent", #selector(showContents(_:))), ("text", "Text", "textformat.size", #selector(showText(_:))),
        ("export", "Export", "square.and.arrow.up", #selector(showExport(_:))), ("print", "Print", "printer", #selector(MarkdownDocument.printDocument(_:))), ("save", "Save", "tray.and.arrow.down", #selector(NSDocument.save(_:))), ("edit", "Edit", "pencil", #selector(toggleEditing(_:)))]
    private static let hints = ["changes": "Go to the next change (Option-Command-Down)", "contents": "Contents (Command-J)", "text": "Text size, typeface and appearance (Shift-Command-T)", "export": "Export as HTML or PDF (Shift-Command-E)", "print": "Print (Command-P)", "save": "Save your edits (Command-S)", "edit": "Edit the markdown (Command-E)"]
    private func id(_ s: String) -> NSToolbarItem.Identifier { .init(s) }
    func toolbarAllowedItemIdentifiers(_ t: NSToolbar) -> [NSToolbarItem.Identifier] { Self.tools.map { id($0.0) } + [.flexibleSpace] }
    func toolbarDefaultItemIdentifiers(_ t: NSToolbar) -> [NSToolbarItem.Identifier] { [.flexibleSpace] + ["contents", "text", "export", "print", "edit"].map(id) }
    func toolbar(_ t: NSToolbar, itemForItemIdentifier i: NSToolbarItem.Identifier, willBeInsertedIntoToolbar: Bool) -> NSToolbarItem? {
        guard let (name, title, symbol, action) = Self.tools.first(where: { $0.0 == i.rawValue }) else { return nil }
        let item = NSToolbarItem(itemIdentifier: i), target: AnyObject? = name == "print" || name == "save" ? doc : self
        let b = ToolButton(title: title, image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil)!, target: target, action: action)
        b.bezelStyle = .toolbar; b.imagePosition = .imageLeading; b.toolTip = Self.hints[name]; b.setAccessibilityLabel(title); button[name] = b
        item.view = b; item.label = title; item.toolTip = Self.hints[name]; item.visibilityPriority = name == "edit" || name == "changes" ? .high : name == "contents" ? .init(500) : .standard
        let m = NSMenuItem(title: title, action: action, keyEquivalent: ""); m.target = target; item.menuFormRepresentation = m
        return item
    }
    private func place(_ name: String, _ on: Bool, at index: (NSToolbar) -> Int) {
        guard let t = window?.toolbar else { return }
        let here = t.items.firstIndex { $0.itemIdentifier.rawValue == name }
        if on, here == nil { t.insertItem(withItemIdentifier: id(name), at: index(t)) } else if !on, let here { t.removeItem(at: here); button[name] = nil }
    }
    func refreshButtons() {
        let n = state["changes"] as? Int ?? 0
        place("changes", n > 0 && !editing) { _ in 0 }
        if n > 0, let b = button["changes"] {
            var place = state["where"] as? String ?? ""; if place.count > 30 { place = place.prefix(28) + "…" }
            let below = state["below"] as? Bool ?? true
            b.title = "\(n) \(n == 1 ? "change" : "changes") \(below ? "below" : "above")" + (place.isEmpty ? "" : n == 1 ? " in \(place)" : ", next in \(place)")
            b.image = NSImage(systemSymbolName: below ? "arrow.down" : "arrow.up", accessibilityDescription: nil); b.setAccessibilityLabel(b.title); b.lit = true
            window?.toolbar?.items.first { $0.itemIdentifier.rawValue == "changes" }?.menuFormRepresentation?.title = b.title
        }
        place("save", doc.isDocumentEdited) { max(0, $0.items.count - 1) }
        if let b = button["edit"] { b.title = editing ? "Done" : "Edit"; b.image = NSImage(systemSymbolName: editing ? "checkmark" : "pencil", accessibilityDescription: nil); b.setAccessibilityLabel(b.title); b.toolTip = editing ? "Back to the page (Command-E)" : Self.hints["edit"]; b.lit = editing }
        window?.toolbar?.items.first { $0.itemIdentifier.rawValue == "edit" }?.menuFormRepresentation?.title = editing ? "Done" : "Edit"
        for x in ["contents"] { button[x]?.isEnabled = !editing }
    }

    @objc func nextChange(_ sender: Any?) { Task { @MainActor in if editing { await done() }; await page.call("page.next()") } }
    @objc func clearChanges(_ sender: Any?) { Task { @MainActor in await page.call("page.clear()") } }
    private func pop(_ c: NSViewController, from name: String) {
        let p = NSPopover(); p.behavior = .transient; p.contentViewController = c
        if let b = button[name], b.window != nil, !b.isHiddenOrHasHiddenAncestor { p.show(relativeTo: b.bounds, of: b, preferredEdge: .maxY) }
        else if let v = window?.contentView { p.show(relativeTo: NSRect(x: v.bounds.maxX - 60, y: v.bounds.maxY - 2, width: 2, height: 2), of: v, preferredEdge: .minY) }
    }
    @objc func showContents(_ sender: Any?) { Task { @MainActor in
        guard !editing, let list = await page.call("page.outline()") as? [[String: Any]] else { return }
        let page = self.page
        pop(OutlineList(list) { i in Task { @MainActor in await page.call("page.jump(i)", ["i": i]) } }, from: "contents")
    } }
    @objc func showText(_ sender: Any?) { pop(TextOptions(), from: "text") }
    @objc func showExport(_ sender: Any?) {
        let m = NSMenu()
        for (t, a) in [("Export as HTML…", #selector(MarkdownDocument.exportHTML(_:))), ("Export as PDF…", #selector(MarkdownDocument.exportPDF(_:))), ("Copy Whole Page", #selector(MarkdownDocument.copyPage(_:)))] { let i = m.addItem(withTitle: t, action: a, keyEquivalent: ""); i.target = doc }
        if let b = button["export"], b.window != nil { m.popUp(positioning: nil, at: NSPoint(x: 0, y: b.bounds.maxY + 6), in: b) } else if let v = window?.contentView { m.popUp(positioning: nil, at: NSPoint(x: v.bounds.maxX - 220, y: v.bounds.maxY), in: v) }
    }

    // ---------- find ----------
    @objc func find(_ sender: Any?) {
        let tag = (sender as? NSMenuItem)?.tag ?? 1
        if editing { let i = NSMenuItem(); i.tag = tag; editor.view.performTextFinderAction(i); return }
        if tag == 1 { if findBar.superview == nil { add(findBar, at: bars.arrangedSubviews.count) }; findBar.focus() } else { findBar.step(tag == 2 ? 1 : -1) }
    }
    private func found(_ r: Any?) { let d = r as? [String: Any]; findBar.show(at: d?["at"] as? Int ?? 0, of: d?["count"] as? Int ?? 0) }
    func closeFind() { guard findBar.superview != nil else { return }; bars.removeArrangedSubview(findBar); findBar.removeFromSuperview(); Task { @MainActor in await page.call("page.find('')") }; window?.makeFirstResponder(editing ? editor.view : page.view) }

    // ---------- plain words, with the step that helps ----------
    private var fixed: [Bar] = []
    private func add(_ v: NSView, at i: Int) { bars.insertArrangedSubview(v, at: i); v.widthAnchor.constraint(equalTo: bars.widthAnchor).isActive = true }
    var words: [String] { bars.arrangedSubviews.compactMap { ($0 as? Bar)?.words } }
    func refreshBars() {
        if let r = doc.rival { seen = seen ?? r.text } else { seen = nil; if looking { looking = false; reload(marked: false) } }
        for b in fixed { bars.removeArrangedSubview(b); b.removeFromSuperview() }; fixed = []
        if doc.missing { fixed.append(Bar("This file was deleted or moved out of reach. The page stays open, and Save writes it again.", [("Save Again", doc, #selector(MarkdownDocument.saveAgain(_:)))])) }
        if doc.rival != nil { fixed.append(Bar(doc.typed ? "This file changed on disk while you were editing." : "This file was deleted, and now there is another one with its name.", [(looking ? "Back to My Edits" : "Show What Changed", self, #selector(lookAtRival)), ("Keep Mine", doc, #selector(MarkdownDocument.keepMine(_:))), ("Use the New Version", doc, #selector(MarkdownDocument.useDisk(_:))), ("Keep Both", doc, #selector(MarkdownDocument.keepBoth(_:)))])) }
        for b in fixed.reversed() { add(b, at: 0) }
    }
    /// Shows the version on disk as a page, with its differences marked, before the person chooses.
    private(set) var looking = false
    private var seen: String? // the version that the person was asked about, or looked at last
    /// Whether a choice is about this version. If not, the next one is, unless another one is on the screen.
    func shows(_ f: TextFile) -> Bool { let ok = seen.map(f.text.isExactly) ?? true; if !looking { seen = f.text }; return ok }
    @objc func lookAtRival() { Task { @MainActor in
        guard let rival = doc.rival else { return }
        if looking { looking = false; refreshBars(); await page.call("page.clear()"); await page.call("page.update(text, false)", ["text": doc.text]); await edit(); return }
        if editing { await done() } else { await page.call("page.update(text, false)", ["text": doc.text]) }
        var seen = rival.text; await page.call("page.clear()"); await page.call("page.update(text, true)", ["text": seen])
        while let now = doc.rival?.text, !now.isExactly(seen) { seen = now; await page.call("page.update(text, true)", ["text": seen]) }
        self.seen = seen; looking = true; refreshBars()
    } }
    /// The version on disk changed again while it is shown here: what the person decides about is what they see.
    func rivalChanged() { guard looking, let now = doc.rival?.text else { return }; Task { @MainActor in await page.call("page.update(text, true)", ["text": now]); if looking { seen = now } } }
    func say(_ words: String) {
        if let n = notice { bars.removeArrangedSubview(n); n.removeFromSuperview() }
        let b = Bar(words, [("OK", self, #selector(hush))]); notice = b; add(b, at: 0); NSAccessibility.post(element: b, notification: .announcementRequested, userInfo: [.announcement: words])
        DispatchQueue.main.asyncAfter(deadline: .now() + 9) { [weak self, weak b] in if let b, self?.notice === b { self?.hush() } }
    }
    @objc private func hush() { if let n = notice { bars.removeArrangedSubview(n); n.removeFromSuperview(); notice = nil } }
    private var update: Bar?
    /// One window says that a new version is there: the one in front.
    func offerUpdate() {
        if let u = update { bars.removeArrangedSubview(u); u.removeFromSuperview(); update = nil }
        guard let v = Updates.found, v != Updates.later, !NSDocumentController.shared.documents.contains(where: { ($0 as? MarkdownDocument)?.reader?.update != nil }), window == NSApp.mainWindow || NSApp.mainWindow == nil else { return }
        let b = Bar("\(Memory.name) \(v) is here.", [("Update…", self, #selector(yesUpdate)), ("Later", self, #selector(laterUpdate))]); update = b; add(b, at: 0)
    }
    @objc private func yesUpdate() { Updates.updater?.check() }
    @objc private func laterUpdate() { Updates.later = Updates.found; offerUpdate() }
    func windowDidBecomeMain(_ n: Notification) { if shown, Updates.found != nil { offerUpdate() } }
    private var ask: Bar?
    private func offerDefault() {
        guard Bundle.main.bundlePath.contains("/Applications/"), !Memory.store.bool(forKey: "asked"), !Default.isMe, ask == nil else { return }
        let b = Bar("Open every markdown file with \(Memory.name)?", [("Make It the Default", self, #selector(yesDefault)), ("Not Now", self, #selector(noDefault))]); ask = b; add(b, at: 0)
    }
    @objc private func yesDefault() { noDefault(); Default.set { [weak self] in self?.say($0) } }
    @objc private func noDefault() { Memory.store.set(true, forKey: "asked"); if let a = ask { bars.removeArrangedSubview(a); a.removeFromSuperview(); ask = nil } }

    func validateMenuItem(_ i: NSMenuItem) -> Bool {
        switch i.action {
        case #selector(toggleEditing(_:)): i.title = editing ? "Done Editing" : "Edit Markdown"; return shown
        case #selector(nextChange(_:)): return (state["changes"] as? Int ?? 0) > 0
        case #selector(showContents(_:)): return !editing
        default: return true
        }
    }
}

extension MarkdownDocument {
    @objc func saveAgain(_ sender: Any?) { guard let u = fileURL else { return }; 
        if rival != nil { reader?.say("Choose first: Keep Mine, Use the New Version or Keep Both."); return }
        let d = file.holding(text).data
        do { try TextFile.create(d, at: u.resolvingSymlinksInPath()); wrote(d) } catch { if let now = try? Data(contentsOf: u.resolvingSymlinksInPath()) { meet(now) } else { presentError(error) } }
    }
}
