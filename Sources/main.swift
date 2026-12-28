import AppKit

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    func applicationWillFinishLaunching(_ n: Notification) { Updates.make(); NSApp.mainMenu = menu(); Memory.apply(); NSDocumentController.shared.autosavingDelay = 10 }
    func applicationDidFinishLaunching(_ n: Notification) {
        Page.warm(); Updates.start(); Updates.reopen()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { if NSDocumentController.shared.documents.isEmpty, NSApp.windows.allSatisfy({ !$0.isVisible }) { NSDocumentController.shared.openDocument(nil) } }
    }
    func applicationShouldOpenUntitledFile(_ a: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool { if !hasVisibleWindows { NSDocumentController.shared.openDocument(nil) }; return !hasVisibleWindows ? false : true }
    func applicationSupportsSecureRestorableState(_ a: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ n: Notification) { MainActor.assumeIsolated { for d in NSDocumentController.shared.documents { (d as? MarkdownDocument)?.reader?.remember() } } }

    @objc func larger(_ s: Any?) { Memory.size += 0.1 }
    @objc func smaller(_ s: Any?) { Memory.size -= 0.1 }
    @objc func actual(_ s: Any?) { Memory.size = 1 }
    @objc func serif(_ s: Any?) { Memory.sans = false }
    @objc func sans(_ s: Any?) { Memory.sans = true }
    @objc func look(_ s: NSMenuItem) { Memory.look = s.representedObject as? String ?? "" }
    @objc func makeDefault(_ s: Any?) { Default.set { m in let a = NSAlert(); a.messageText = m; a.runModal() } }
    @objc func checkForUpdates(_ s: Any?) { Updates.updater?.check() }
    @objc func updatesDaily(_ s: Any?) { Updates.updater?.checks.toggle() }
    @objc func updatesInstall(_ s: Any?) { Updates.updater?.installs.toggle() }
    @objc func forget(_ s: Any?) { Memory.forget() }
    @objc func recent(_ s: NSMenuItem) { if let u = s.representedObject as? URL { Links.document(u, nil) } }
    @objc func clearRecent(_ s: Any?) { NSDocumentController.shared.clearRecentDocuments(s) }
    @objc func about(_ s: Any?) {
        NSApp.orderFrontStandardAboutPanel(options: [.credits: NSAttributedString(string: "Made with markdown-it, highlight.js, KaTeX, Mermaid and DOMPurify.\nTheir licenses are inside the app, in Resources/Web/vendor/licenses.", attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor])])
    }
    @objc func validateMenuItem(_ i: NSMenuItem) -> Bool {
        switch i.action {
        case #selector(serif(_:)): i.state = Memory.sans ? .off : .on
        case #selector(sans(_:)): i.state = Memory.sans ? .on : .off
        case #selector(look(_:)): i.state = Memory.look == i.representedObject as? String ? .on : .off
        case #selector(checkForUpdates(_:)): i.title = Updates.found.map { "Update to \($0)…" } ?? "Check for Updates…"
        case #selector(updatesDaily(_:)): i.state = Updates.updater?.checks == true ? .on : .off
        case #selector(updatesInstall(_:)): i.state = Updates.updater?.installs == true ? .on : .off; return Updates.updater?.checks == true
        case #selector(makeDefault(_:)): i.title = Default.isMe ? "\(Memory.name) Opens All Markdown Files" : "Open All Markdown Files with \(Memory.name)…"; return !Default.isMe
        default: break
        }
        return true
    }
    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        for u in NSDocumentController.shared.recentDocumentURLs { let i = m.addItem(withTitle: u.lastPathComponent, action: #selector(recent(_:)), keyEquivalent: ""); i.representedObject = u; i.target = self; i.toolTip = u.path; i.image = NSWorkspace.shared.icon(forFile: u.path); i.image?.size = NSSize(width: 16, height: 16) }
        if !m.items.isEmpty { m.addItem(.separator()) }
        m.addItem(withTitle: "Clear Menu", action: #selector(clearRecent(_:)), keyEquivalent: "").target = self
    }

    @MainActor func menu() -> NSMenu {
        typealias K = NSEvent.ModifierFlags
        let bar = NSMenu()
        func sub(_ title: String, _ build: (NSMenu) -> Void) -> NSMenu { let i = NSMenuItem(title: title, action: nil, keyEquivalent: ""), m = NSMenu(title: title); build(m); i.submenu = m; bar.addItem(i); return m }
        func add(_ m: NSMenu, _ t: String, _ a: Selector?, _ k: String = "", _ f: K = .command, tag: Int = 0, to: AnyObject? = nil, _ o: Any? = nil) { let i = m.addItem(withTitle: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = f; i.tag = tag; i.target = to; i.representedObject = o }
        let down = String(UnicodeScalar(NSDownArrowFunctionKey)!), n = Memory.name
        _ = sub(n) { m in
            add(m, "About \(n)", #selector(about(_:)), to: self)
            if Updates.updater != nil { add(m, "Check for Updates…", #selector(checkForUpdates(_:)), to: self); add(m, "Look for Updates Once a Day", #selector(updatesDaily(_:)), to: self); add(m, "Install Updates When Quitting", #selector(updatesInstall(_:)), to: self) }
            m.addItem(.separator())
            add(m, "Open All Markdown Files with \(n)…", #selector(makeDefault(_:)), to: self); add(m, "Forget What I Read", #selector(forget(_:)), to: self); m.addItem(.separator())
            let s = NSMenuItem(title: "Services", action: nil, keyEquivalent: ""); s.submenu = NSMenu(title: "Services"); m.addItem(s); NSApp.servicesMenu = s.submenu; m.addItem(.separator())
            add(m, "Hide \(n)", #selector(NSApplication.hide(_:)), "h"); add(m, "Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]); add(m, "Show All", #selector(NSApplication.unhideAllApplications(_:))); m.addItem(.separator())
            add(m, "Quit \(n)", #selector(NSApplication.terminate(_:)), "q")
        }
        _ = sub("File") { m in
            add(m, "Open…", #selector(NSDocumentController.openDocument(_:)), "o")
            let r = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: ""); r.submenu = NSMenu(title: "Open Recent"); r.submenu!.delegate = self; m.addItem(r); m.addItem(.separator())
            add(m, "Close", #selector(NSWindow.performClose(_:)), "w"); add(m, "Save", #selector(NSDocument.save(_:)), "s"); add(m, "Save As…", #selector(NSDocument.saveAs(_:)), "S"); add(m, "Show in Finder", #selector(MarkdownDocument.showInFinder(_:)), "r", [.command, .option]); m.addItem(.separator())
            add(m, "Export as HTML…", #selector(MarkdownDocument.exportHTML(_:)), "E"); add(m, "Export as PDF…", #selector(MarkdownDocument.exportPDF(_:)), "P"); m.addItem(.separator())
            add(m, "Print…", #selector(MarkdownDocument.printDocument(_:)), "p")
        }
        _ = sub("Edit") { m in
            add(m, "Undo", Selector(("undo:")), "z"); add(m, "Redo", Selector(("redo:")), "Z"); m.addItem(.separator())
            add(m, "Cut", #selector(NSText.cut(_:)), "x"); add(m, "Copy", #selector(NSText.copy(_:)), "c"); add(m, "Copy Whole Page", #selector(MarkdownDocument.copyPage(_:)), "C"); add(m, "Paste", #selector(NSText.paste(_:)), "v"); add(m, "Select All", #selector(NSText.selectAll(_:)), "a"); m.addItem(.separator())
            add(m, "Find…", #selector(ReaderWindow.find(_:)), "f", tag: 1); add(m, "Find Next", #selector(ReaderWindow.find(_:)), "g", tag: 2); add(m, "Find Previous", #selector(ReaderWindow.find(_:)), "G", tag: 3)
        }
        _ = sub("View") { m in
            add(m, "Edit Markdown", #selector(ReaderWindow.toggleEditing(_:)), "e"); m.addItem(.separator())
            add(m, "Contents…", #selector(ReaderWindow.showContents(_:)), "j"); add(m, "Next Change", #selector(ReaderWindow.nextChange(_:)), down, [.command, .option]); add(m, "Clear Change Marks", #selector(ReaderWindow.clearChanges(_:)), "k", [.command, .option]); m.addItem(.separator())
            add(m, "Text Options…", #selector(ReaderWindow.showText(_:)), "T"); add(m, "Larger Text", #selector(larger(_:)), "+", to: self); add(m, "Smaller Text", #selector(smaller(_:)), "-", to: self); add(m, "Normal Text", #selector(actual(_:)), "0", to: self)
            let plus = m.addItem(withTitle: "Larger Text", action: #selector(larger(_:)), keyEquivalent: "="); plus.target = self; plus.isHidden = true; plus.allowsKeyEquivalentWhenHidden = true; m.addItem(.separator())
            add(m, "Serif", #selector(serif(_:)), to: self); add(m, "Sans", #selector(sans(_:)), to: self); m.addItem(.separator())
            add(m, "Match the Mac", #selector(look(_:)), to: self, ""); add(m, "Light", #selector(look(_:)), to: self, "light"); add(m, "Dark", #selector(look(_:)), to: self, "dark"); m.addItem(.separator())
        }
        NSApp.windowsMenu = sub("Window") { m in add(m, "Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"); add(m, "Zoom", #selector(NSWindow.performZoom(_:))); m.addItem(.separator()); add(m, "Bring All to Front", #selector(NSApplication.arrangeInFront(_:))) }
        return bar
    }
}

/// Opens links to files, and any text file a person chooses, as markdown.
final class Desk: NSDocumentController {
    #if CHECKS
    override var maximumRecentDocumentCount: Int { 10 } // this Mac may be set to keep none, and the app respects that
    #endif
    override func typeForContents(of url: URL) throws -> String { let real = url.resolvingSymlinksInPath(); return MarkdownDocument.isMarkdown(real) || MarkdownDocument.isMarkdown(url) ? "net.daringfireball.markdown" : try super.typeForContents(of: real) }
}

_ = Desk()
let app = NSApplication.shared, delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
#if CHECKS
MainActor.assumeIsolated { Checks.start() }
#endif
app.run()
