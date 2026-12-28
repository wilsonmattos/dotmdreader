import AppKit
import UniformTypeIdentifiers
import WebKit

/// Serves the app's own page, and pictures and films that lie beside a document. Nothing else.
final class Shelf: NSObject, WKURLSchemeHandler {
    private var live = Set<ObjectIdentifier>()
    static var web = { let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForResource = 60; return c }() // the checks put a website of their own here
    var remote = false // pictures from the web are fetched only while a page is being exported
    static let rules = "default-src 'none'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src dotmd: data: blob: https:; media-src dotmd:; font-src 'self' data:; connect-src dotmd:; base-uri 'none'; form-action 'none'; frame-src 'none'; object-src 'none'"

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        let id = ObjectIdentifier(task); live.insert(id)
        guard let url = task.request.url else { return }
        func done(_ data: Data?, _ type: String, _ place: String = "") { // where a picture really lies tells the page whether it comes from outside the file's folder
            DispatchQueue.main.async {
                guard self.live.remove(id) != nil else { return }
                let head = ["Content-Type": type, "Content-Length": "\(data?.count ?? 0)", "Access-Control-Allow-Origin": "*", "Access-Control-Expose-Headers": "X-Place", "X-Place": place, "X-Content-Type-Options": "nosniff", "Cache-Control": "no-store", "Content-Security-Policy": Self.rules]
                task.didReceive(HTTPURLResponse(url: url, statusCode: data == nil ? 404 : 200, httpVersion: "HTTP/1.1", headerFields: head)!)
                if let data { task.didReceive(data) }
                task.didFinish()
            }
        }
        if url.host == "remote" {
            guard remote, let to = url.query?.removingPercentEncoding.flatMap(URL.init(string:)), to.scheme == "https" else { return done(nil, "text/plain") }
            var r = URLRequest(url: to, timeoutInterval: 12); r.httpShouldHandleCookies = false
            let s = URLSession(configuration: Self.web, delegate: Picture { done($0, $1) }, delegateQueue: nil); s.dataTask(with: r).resume(); s.finishTasksAndInvalidate(); return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let path = url.path(percentEncoded: false)
            if url.host == "app", let web = Bundle.main.resourceURL?.appendingPathComponent("Web").standardizedFileURL { // both sides without /private, or an app that was not moved yet shows nothing
                let f = web.appendingPathComponent(path).standardizedFileURL
                return done(f.path.hasPrefix(web.path + "/") ? try? Data(contentsOf: f) : nil, UTType(filenameExtension: f.pathExtension)?.preferredMIMEType ?? "application/octet-stream")
            }
            // A link that is named like a picture counts as the file it points to.
            let f = URL(fileURLWithPath: path).resolvingSymlinksInPath(), type = UTType(filenameExtension: f.pathExtension)
            guard url.host == "file", let type, type.conforms(to: .image) || type.conforms(to: .audiovisualContent) else { return done(nil, "text/plain") }
            done(try? Data(contentsOf: f, options: .mappedIfSafe), type.preferredMIMEType ?? "image/png", f.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "")
        }
    }
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) { live.remove(ObjectIdentifier(task)) }
}

/// One picture from the web. It is given up when it is no picture, or as soon as it passes 30 MB.
private final class Picture: NSObject, URLSessionDataDelegate {
    private var data = Data(), type = "", done: ((Data?, String) -> Void)?
    init(_ d: @escaping (Data?, String) -> Void) { done = d }
    func urlSession(_ s: URLSession, dataTask t: URLSessionDataTask, didReceive a: URLResponse, completionHandler go: @escaping (URLSession.ResponseDisposition) -> Void) {
        type = a.mimeType ?? ""
        go((a as? HTTPURLResponse)?.statusCode == 200 && type.hasPrefix("image/") && a.expectedContentLength < 30_000_000 ? .allow : .cancel)
    }
    func urlSession(_ s: URLSession, dataTask t: URLSessionDataTask, didReceive d: Data) { data.append(d); if data.count >= 30_000_000 { data = Data(); t.cancel() } }
    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError e: Error?) { done?(e == nil ? data : nil, type); done = nil }
}

final class PageView: WKWebView {
    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        let no = ["Reload", "OpenLinkInNewWindow", "DownloadLinkedFile", "DownloadImage", "OpenImageInNewWindow", "OpenFrameInNewWindow", "GoBack", "GoForward", "DownloadMedia", "OpenMediaInNewWindow"]
        menu.items.removeAll { i in no.contains { i.identifier?.rawValue.hasSuffix($0) == true } }
        super.willOpenMenu(menu, with: event)
    }
}

/// The formatted page: a web view that shows only what the app gives it.
@MainActor final class Page: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    let view: PageView, shelf = Shelf()
    var heard: ([String: Any]) -> Void = { _ in }, dropped: (URL) -> Void = { _ in }, restarted: () -> Void = {}
    private var ready = false, waiters: [CheckedContinuation<Void, Never>] = []
    static let home = URL(string: "dotmd://app/index.html")!

    init(width: CGFloat = 1160) {
        let c = WKWebViewConfiguration()
        c.setURLSchemeHandler(shelf, forURLScheme: "dotmd")
        c.websiteDataStore = .nonPersistent(); c.suppressesIncrementalRendering = false
        c.preferences.javaScriptCanOpenWindowsAutomatically = false; c.preferences.shouldPrintBackgrounds = true
        view = PageView(frame: NSRect(x: 0, y: 0, width: width, height: 820), configuration: c)
        super.init()
        c.userContentController.add(Weak(self), name: "app")
        view.navigationDelegate = self; view.uiDelegate = self; view.underPageBackgroundColor = Memory.paper; view.allowsMagnification = false; view.allowsBackForwardNavigationGestures = false
        view.load(URLRequest(url: Self.home))
    }
    /// WKUserContentController holds its handlers strongly.
    private final class Weak: NSObject, WKScriptMessageHandler {
        weak var page: Page?; init(_ p: Page) { page = p }
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { page?.userContentController(c, didReceive: m) }
    }

    // A page that is already loaded waits for the next file, so that opening one takes no time.
    private static var spare: Page?
    static func take() -> Page { let p = spare ?? Page(); spare = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { warm() }; return p }
    static func warm() { if spare == nil { spare = Page() } }

    func loaded() async { if !ready { await withCheckedContinuation { waiters.append($0) } } }
    @discardableResult func call(_ js: String, _ arguments: [String: Any] = [:]) async -> Any? {
        await loaded()
        do { return try await view.callAsyncJavaScript("return " + js, arguments: arguments, in: nil, contentWorld: .page) }
        catch { NSLog("page: %@ in %@", "\((error as NSError).userInfo["WKJavaScriptExceptionMessage"] ?? error)", String(js.prefix(60))); return nil }
    }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let d = m.body as? [String: Any], let type = d["type"] as? String else { return }
        if type == "ready" { ready = true; waiters.forEach { $0.resume() }; waiters = [] } else { heard(d) }
    }
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if a.request.url == Self.home { return decisionHandler(.allow) }
        decisionHandler(.cancel)
        if let u = a.request.url, u.isFileURL { dropped(u) }
    }
    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { ready = false; w.load(URLRequest(url: Self.home)); restarted() }
}
