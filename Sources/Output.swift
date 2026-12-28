import AppKit
import WebKit

/// Paper, PDF, HTML and the clipboard. All come from a second page, always light, so the window never flickers.
@MainActor enum Output {
    private static var busy: [ObjectIdentifier: Page] = [:]

    /// The finished page, or an error. A page that did not get ready would leave the app empty and look like a success.
    static func sheet(_ d: MarkdownDocument, width: CGFloat) async throws -> Page {
        let p = Page(width: width); p.view.appearance = NSAppearance(named: .aqua); p.shelf.remote = true
        guard await p.call("page.show({text, folder, face})", ["text": shown(d), "folder": folder(d), "face": Memory.face]) as? Bool == true, await p.call("page.settled()") as? Bool == true else { throw CocoaError(.fileWriteUnknown) }
        return p
    }
    /// What the window shows: while the person looks at the version on disk, that one.
    private static func shown(_ d: MarkdownDocument) -> String { d.reader?.looking == true ? d.rival?.text ?? d.text : d.text }
    static func folder(_ d: MarkdownDocument) -> String { d.fileURL?.resolvingSymlinksInPath().deletingLastPathComponent().path ?? "/" }

    static func html(_ d: MarkdownDocument, to url: URL, far: (Int) -> Void = { _ in }) async throws -> [String] {
        let p = try await sheet(d, width: 1280)
        guard let r = await p.call("page.html(title)", ["title": d.title]) as? [String: Any], let s = r["html"] as? String else { throw CocoaError(.fileWriteUnknown) }
        try Data(s.utf8).write(to: url, options: .atomic); far(r["far"] as? Int ?? 0); return r["missing"] as? [String] ?? []
    }
    @discardableResult static func copy(_ d: MarkdownDocument, to board: NSPasteboard = .general) async -> Bool {
        guard let p = try? await sheet(d, width: 1160), let r = await p.call("page.rich()") as? [String: Any], let h = r["html"] as? String else { return false }
        board.clearContents(); let a = board.setString(h, forType: .html), b = board.setString(r["text"] as? String ?? d.text, forType: .string); return a && b
    }

    static func info() -> NSPrintInfo {
        let i = NSPrintInfo.shared.copy() as! NSPrintInfo
        i.topMargin = 54; i.bottomMargin = 54; i.leftMargin = 60; i.rightMargin = 60
        i.horizontalPagination = .automatic; i.verticalPagination = .automatic; i.isHorizontallyCentered = false; i.isVerticallyCentered = false
        return i
    }
    private static func operation(_ d: MarkdownDocument, _ i: NSPrintInfo) async throws -> (NSPrintOperation, Page) {
        let p = try await sheet(d, width: i.paperSize.width - i.leftMargin - i.rightMargin); guard await p.call("page.paper()") as? Bool == true else { throw CocoaError(.fileWriteUnknown) }
        _ = try? await p.view.takeSnapshot(configuration: nil) // waits until the page is drawn. Printed before that, some pages came out blank
        let o = p.view.printOperation(with: i)
        o.view?.frame = NSRect(x: 0, y: 0, width: i.paperSize.width, height: i.paperSize.height); o.jobTitle = d.title; return (o, p)
    }
    static func print(_ d: MarkdownDocument) async {
        guard let w = d.reader?.window else { return }
        guard let (o, p) = try? await operation(d, info()) else { d.reader?.say("The page could not be made ready for printing. Try again."); return }
        o.showsPrintPanel = true; o.showsProgressPanel = true
        o.printPanel.options.formUnion([.showsPaperSize, .showsOrientation, .showsScaling, .showsPreview])
        run(o, p, w) { _ in }
    }
    static func pdf(_ d: MarkdownDocument, to url: URL) async -> Bool {
        let i = info(); i.jobDisposition = .save; i.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
        guard let (o, p) = try? await operation(d, i) else { return false }; o.showsPrintPanel = false; o.showsProgressPanel = false
        guard let w = d.reader?.window else { return false }
        return await withCheckedContinuation { c in run(o, p, w) { c.resume(returning: $0) } }
    }
    private final class Ending: NSObject {
        let then: (Bool) -> Void; init(_ t: @escaping (Bool) -> Void) { then = t }
        @objc func done(_ o: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) { then(success) }
    }
    private static var endings: [ObjectIdentifier: Ending] = [:]
    private static func run(_ o: NSPrintOperation, _ p: Page, _ w: NSWindow, _ then: @escaping (Bool) -> Void) {
        let id = ObjectIdentifier(p); busy[id] = p
        let e = Ending { ok in busy[id] = nil; endings[id] = nil; then(ok) }; endings[id] = e
        o.runModal(for: w, delegate: e, didRun: #selector(Ending.done(_:success:contextInfo:)), contextInfo: nil)
    }
}
