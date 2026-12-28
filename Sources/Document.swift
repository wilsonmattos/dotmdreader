import AppKit
import UniformTypeIdentifiers

/// One markdown file. It holds the text, follows the file on disk, and asks when there are two versions of it.
@objc(MarkdownDocument) final class MarkdownDocument: NSDocument {
    static let extensions = ["md", "markdown", "mdown", "mkd", "mkdn", "mdwn", "mdtext", "mdtxt"]
    static func isMarkdown(_ u: URL) -> Bool { extensions.contains(u.pathExtension.lowercased()) }

    var file = TextFile.empty { didSet { base = file.text } }
    private(set) var base: String?      // the words of the version on disk that these edits belong to, nil when none is known
    var text = ""                       // what the window shows: the file, or the file with unsaved edits
    private(set) var rival: TextFile?   // the version on disk, when it changed under unsaved edits
    private var disk: Data?             // the bytes of the file, nil when there is none, which is not the same as an empty one
    var missing: Bool { disk == nil }
    private var watcher: Watcher?, watched: URL?
    var reader: ReaderWindow? { windowControllers.first as? ReaderWindow }

    override class var autosavesInPlace: Bool { false }
    override class var preservesVersions: Bool { false }
    override class func canConcurrentlyReadDocuments(ofType: String) -> Bool { false }

    override func read(from data: Data, ofType typeName: String) throws { disk = data; file = TextFile(data); text = file.text; MainActor.assumeIsolated { reader?.reload(marked: false) } }
    /// A symbolic link opens the file it points to.
    override func read(from url: URL, ofType typeName: String) throws { try read(from: Data(contentsOf: url.resolvingSymlinksInPath()), ofType: typeName) }
    override func data(ofType typeName: String) throws -> Data {
        file.holding(text).data
    }
    override func writeSafely(to url: URL, ofType typeName: String, for operation: NSDocument.SaveOperationType) throws {
        // Save As with the name of the file that is open is a save, and what is said below holds for it too.
        guard operation == .saveOperation || (operation == .saveAsOperation && isMine(url)) else { return try super.writeSafely(to: url, ofType: typeName, for: operation) }
        // Somebody else wrote the file a moment ago, and the window has not heard of it yet: the person chooses first.
        if let now = try? Data(contentsOf: url.resolvingSymlinksInPath()), now != disk { meet(now); throw CocoaError(.userCancelled) }
        if rival != nil { DispatchQueue.main.async { self.reader?.say("Nothing is saved yet. Choose first: Keep Mine, Use the New Version or Keep Both.") }; throw CocoaError(.userCancelled) }
        let d = try data(ofType: typeName)
        do { guard let disk else { try TextFile.create(d, at: url.resolvingSymlinksInPath()); self.disk = d; return }; try TextFile.put(d, at: url, over: disk) { u in DispatchQueue.main.async { self.reader?.say("Another program saved this file at the same moment. Its version is in “\(u.lastPathComponent)”, next to this file.") } } } catch CocoaError.userCancelled, CocoaError.fileWriteFileExists {
            if let now = try? Data(contentsOf: url.resolvingSymlinksInPath()), now != disk { meet(now) } else { DispatchQueue.main.async { self.reader?.say("Nothing is saved yet, because another program is still writing this file. Try again in a moment.") } }
            throw CocoaError(.userCancelled)
        }
        disk = d
    }
    private func isMine(_ url: URL) -> Bool {
        guard let mine = fileURL?.resolvingSymlinksInPath() else { return false }; let other = url.resolvingSymlinksInPath(); var a = stat(), b = stat()
        return mine.path == other.path || (stat(mine.path, &a) == 0 && stat(other.path, &b) == 0 && a.st_ino == b.st_ino && a.st_dev == b.st_dev)
    }
    /// A version on disk that nobody has seen. The person is asked before it is written over or taken.
    func meet(_ data: Data) {
        disk = data; let now = TextFile(data)
        if now.text.isExactly(text) { file = now; rival = nil; stamp() } else { rival = now }
        checkEdited()
        reader?.refreshBars(); reader?.rivalChanged()
    }
    func wrote(_ data: Data) { disk = data; file = file.holding(text).file; rival = nil; stamp(); checkEdited(); reader?.refreshBars() }
    /// macOS would ask with a window of its own when the date of the file is a newer one. Here the bytes are compared in writeSafely, and the bar in the window asks.
    override func save(withDelegate delegate: Any?, didSave: Selector?, contextInfo: UnsafeMutableRawPointer?) { stamp(); super.save(withDelegate: delegate, didSave: didSave, contextInfo: contextInfo) }
    override func save(to url: URL, ofType typeName: String, for operation: NSDocument.SaveOperationType, completionHandler: @escaping (Error?) -> Void) {
        // Which version of the file these edits belong to, and in which safety copy they are. A note without its copy fits no other copy.
        if operation == .autosaveElsewhereOperation, let u = fileURL { Memory.setBase(u, rival == nil ? disk.map { Self.note($0, file.holding(text).data) } ?? "" : "") }
        // What the watcher reads in the middle of a save may be gone a moment later. It starts afresh afterwards.
        let mine = operation == .saveOperation || operation == .saveAsOperation; if mine { watcher?.stop(); watcher = nil }
        super.save(to: url, ofType: typeName, for: operation) { error in
            if error == nil, operation != .autosaveElsewhereOperation, operation != .saveToOperation { self.file = self.file.holding(self.text).file; self.rival = nil; if operation == .saveAsOperation { self.disk = try? self.data(ofType: typeName) }; self.checkEdited(); self.reader?.refreshBars(); self.reader?.refreshButtons() }
            if mine { self.watch() }
            completionHandler(error)
        }
    }

    static func note(_ version: Data, _ copy: Data) -> String { Memory.mark(version) + " " + Memory.mark(copy) }
    override func makeWindowControllers() { addWindowController(ReaderWindow(self)); follow() }
    override var fileURL: URL? { didSet { if fileURL != oldValue { DispatchQueue.main.async { self.follow(); self.reader?.folderChanged() } } } }
    override func close() { reader?.remember(); watcher?.stop(); watcher = nil; super.close() }
    /// Edited means one thing: the text differs from the file, or there is no file. Counting changes would call a text edited after it was typed back.
    override func updateChangeCount(_ change: NSDocument.ChangeType) {
        switch change { case .changeDone, .changeUndone, .changeRedone: checkEdited(); default: super.updateChangeCount(change) }
        DispatchQueue.main.async { self.reader?.refreshButtons() }
    }
    var typed: Bool { base.map(text.isExactly) != true }
    func checkEdited() {
        if rival != nil || missing || typed { super.updateChangeCount(.changeDone) } else if isDocumentEdited { super.updateChangeCount(.changeCleared) } // counted every time, because each count asks for a new safety copy
        DispatchQueue.main.async { self.reader?.refreshButtons() }
    }

    // The Finder tells a document about moves too. The watcher does that here, and a file in the Trash keeps its window.
    override func presentedItemDidMove(to newURL: URL) { if !newURL.inTrash { super.presentedItemDidMove(to: newURL) } }
    override func accommodatePresentedItemDeletion(completionHandler: @escaping (Error?) -> Void) { completionHandler(nil) }

    // ---------- the file on disk ----------
    private func follow() {
        guard let url = fileURL, !windowControllers.isEmpty, url != watched else { return }
        // After a crash the text comes from a safety copy. What it is compared with is still the file itself.
        if autosavedContentsFileURL != nil, autosavedContentsFileURL != url {
            let copy = disk ?? Data(); disk = try? Data(contentsOf: url.resolvingSymlinksInPath()); if let disk { file = TextFile(disk) } else { base = nil }
            // The edits were made to another version, or nobody knows to which: the person chooses.
            if let disk, Memory.base(url) != Self.note(disk, copy), typed { rival = file; DispatchQueue.main.async { self.reader?.refreshBars() } }
            checkEdited()
        }
        watch()
    }
    private func watch() {
        guard let url = fileURL, !windowControllers.isEmpty else { return }
        watcher?.stop(); watched = url
        watcher = Watcher(url, changed: { [weak self] in self?.diskChanged($0) }, moved: { [weak self] in self?.watched = $0; self?.fileURL = $0 }, lost: { [weak self] in self?.disk = nil; self?.checkEdited(); self?.reader?.refreshBars() })
    }
    private func diskChanged(_ data: Data) {
        guard data != disk else { return }
        let last = missing; disk = data // the file was gone, so the window has the last copy of its words
        let now = TextFile(data)
        if now.text.isExactly(text) { file = now; rival = nil; stamp(); checkEdited(); reader?.refreshBars(); return }
        if last || rival != nil || typed { rival = now; checkEdited(); reader?.refreshBars(); reader?.rivalChanged(); return }
        take(now); reader?.refreshBars(); reader?.reload(marked: true)
    }
    private func take(_ now: TextFile) { file = now; text = now.text; rival = nil; undoManager?.removeAllActions(); checkEdited(); stamp() }
    /// The date of a link itself, not of its target, because macOS compares that one.
    private func stamp() { if let u = fileURL, let d = try? FileManager.default.attributesOfItem(atPath: u.path)[.modificationDate] as? Date { fileModificationDate = d } }

    // ---------- when the file changed under unsaved edits ----------
    /// The version that the person decides about. When a later one has come since they were asked, they are asked again.
    private func chosen() -> TextFile? {
        guard let now = rival else { return nil }; if reader?.shows(now) != false { return now }
        reader?.say("The file changed once more. Look at the new version, or choose again."); return nil
    }
    @objc func keepMine(_ sender: Any?) { guard let now = chosen() else { return }; file = now; rival = nil; stamp(); checkEdited(); reader?.refreshBars() }
    @objc func useDisk(_ sender: Any?) {
        guard let now = chosen() else { return }
        rival = nil; file = now; stamp(); reader?.replaceText(now.text); checkEdited(); reader?.refreshBars() // Undo brings the edits back.
    }
    @objc func keepBoth(_ sender: Any?) {
        guard let url = fileURL, chosen() != nil else { return }
        let base = url.deletingPathExtension().lastPathComponent, end = url.pathExtension, folder = url.deletingLastPathComponent(); var n = 1, to: URL
        repeat { to = folder.appendingPathComponent(base + (n == 1 ? " (my edits)" : " (my edits \(n))")).appendingPathExtension(end); n += 1 } while FileManager.default.fileExists(atPath: to.path)
        do { try TextFile.create(file.holding(text).data, at: to) } catch { presentError(error); return }
        useDisk(sender); reader?.say("Your edits are in “\(to.lastPathComponent)”, next to this file.")
    }

    // ---------- leaving the app ----------
    var title: String { fileURL?.deletingPathExtension().lastPathComponent ?? displayName }
    @objc func exportHTML(_ sender: Any?) { ask(.html, "html") { url in Task { @MainActor in
        do { var far = 0; let missing = try await Output.html(self, to: url) { far = $0 }; let apart = far == 0 ? "" : " \(far == 1 ? "One picture in it comes" : "\(far) pictures in it come") from outside this file’s folder, so look at the page before you send it to somebody."; if missing.isEmpty, far > 0 { self.reader?.say("The page is saved.\(apart)") } else if !missing.isEmpty { self.reader?.say("The page is saved, but \(missing.count == 1 ? "one picture" : "\(missing.count) pictures") could not be found, so \(missing.count == 1 ? "its description takes its" : "their descriptions take their") place.\(apart)") } } catch { self.presentError(error) } } } }
    @objc func exportPDF(_ sender: Any?) { ask(.pdf, "pdf") { url in Task { @MainActor in if !(await Output.pdf(self, to: url)) { self.reader?.say("The PDF could not be written there.") } } } }
    private func ask(_ type: UTType, _ end: String, _ then: @escaping (URL) -> Void) {
        let p = NSSavePanel(); p.allowedContentTypes = [type]; p.nameFieldStringValue = title + "." + end; p.canCreateDirectories = true
        guard let w = reader?.window else { return }
        p.beginSheetModal(for: w) { if $0 == .OK, let u = p.url { then(u) } }
    }
    @objc override func printDocument(_ sender: Any?) { Task { @MainActor in await Output.print(self) } }
    @objc func copyPage(_ sender: Any?) { Task { @MainActor in let done = await Output.copy(self); self.reader?.say(done ? "The page is on the clipboard, with its formatting." : "The page could not be copied. Try again.") } }
    @objc func showInFinder(_ sender: Any?) { if let u = fileURL { NSWorkspace.shared.activateFileViewerSelecting([u]) } }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(showInFinder(_:)) { return fileURL != nil && !missing }
        return super.validateUserInterfaceItem(item)
    }

    /// A link in a page. Markdown opens here, the web in the browser, and anything else is only shown in the Finder, never started.
    func open(link: String) {
        if let u = URL(string: link), let s = u.scheme?.lowercased(), s != "file" {
            if ["http", "https"].contains(s) { Links.web(u) }
            else if s == "mailto", var c = URLComponents(string: link), !c.path.isEmpty { // opens a draft in the default mail app; a file may fill in the words, never attach anything
                c.queryItems = c.queryItems?.filter { ["subject", "body", "cc"].contains($0.name.lowercased()) }; if c.queryItems?.isEmpty == true { c.queryItems = nil }
                if let u = c.url { Links.mail(u) }
            }
            return
        }
        let parts = link.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).map(String.init), plain = parts[0].split(separator: "?").first.map(String.init) ?? ""
        guard let path = parts[0].hasPrefix("file:") ? URL(string: plain)?.path : plain.removingPercentEncoding ?? plain, let base = fileURL?.resolvingSymlinksInPath().deletingLastPathComponent() else { return }
        var to = URL(fileURLWithPath: path, relativeTo: base).standardizedFileURL, folder: ObjCBool = false
        if !FileManager.default.fileExists(atPath: to.path), to.pathExtension.isEmpty { to = to.appendingPathExtension("md") }
        guard FileManager.default.fileExists(atPath: to.path, isDirectory: &folder) else { reader?.say("“\(to.lastPathComponent)” is not there."); return }
        if !folder.boolValue, Self.isMarkdown(to) { Links.document(to, parts.count > 1 ? parts[1] : nil) } else { Links.finder(to) }
    }
}

/// Where links go. The checks replace these to see what would have happened.
enum Links {
    static var web: (URL) -> Void = { NSWorkspace.shared.open($0) }
    static var mail: (URL) -> Void = { NSWorkspace.shared.open($0) }
    static var finder: (URL) -> Void = { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
    static var document: (URL, String?) -> Void = { url, anchor in
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { d, _, e in
            if let e { NSApp.presentError(e) } else if let anchor, let d = d as? MarkdownDocument { MainActor.assumeIsolated { d.reader?.go(to: anchor) } }
        }
    }
}
