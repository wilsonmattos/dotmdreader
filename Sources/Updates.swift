import AppKit

/// New versions. Only released copies look for them: an update is signed for the released app, so a copy
/// that somebody builds has no updater, no address to ask and no menu items for it.
@MainActor protocol Updater: AnyObject {
    var checks: Bool { get set }
    var installs: Bool { get set }
    func check()
}

@MainActor enum Updates {
    static var updater: Updater?
    /// A version that waits for the person. It shows as a bar in the window in front, never as a window of its own.
    static var found: String? { didSet { if found != oldValue { if let found { ReaderWindow.log.notice("update found: \(found, privacy: .public)") }; for d in NSDocumentController.shared.documents { (d as? MarkdownDocument)?.reader?.offerUpdate() } } } }
    static var later: String?

    /// Before the menu is made, which has lines for it.
    static func make() {
        #if UPDATER
        updater = SparkleUpdater()
        #endif
    }
    static func start() {
        #if UPDATER
        (updater as? SparkleUpdater)?.start()
        #endif
    }
    /// The files that were open when an update closed the app.
    static func keepOpen() { Memory.store.set(NSDocumentController.shared.documents.compactMap { $0.fileURL?.path }, forKey: "reopen") }
    static func reopen() {
        let paths = Memory.store.stringArray(forKey: "reopen") ?? []; Memory.store.removeObject(forKey: "reopen")
        for p in paths where FileManager.default.fileExists(atPath: p) { Links.document(URL(fileURLWithPath: p), nil) }
    }
}

#if UPDATER
import Sparkle

/// Asks GitHub once a day. Sparkle's own windows open only after the person chose to look or to install.
@MainActor final class SparkleUpdater: NSObject, Updater, SPUUpdaterDelegate, @preconcurrency SPUStandardUserDriverDelegate {
    private var sparkle: SPUStandardUpdaterController!
    private var problem: Error?

    override init() { super.init(); sparkle = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: self) }
    func start() {
        // GitHub sees that somebody asked, and from which internet address. No version, no language, no cookie.
        HTTPCookieStorage.shared.cookieAcceptPolicy = .never
        sparkle.updater.userAgentString = "dotMD Reader"; sparkle.updater.httpHeaders = ["Accept-Language": "en"]
        do { try sparkle.updater.start() } catch { problem = error }
    }
    /// Off means that the app asks for nothing by itself, so it installs nothing by itself either.
    var checks: Bool { get { sparkle.updater.automaticallyChecksForUpdates } set { if !newValue { installs = false }; sparkle.updater.automaticallyChecksForUpdates = newValue } }
    var installs: Bool { get { checks && sparkle.updater.automaticallyDownloadsUpdates } set { sparkle.updater.automaticallyDownloadsUpdates = newValue } }
    func check() {
        if let problem { let a = NSAlert(); a.messageText = "\(Memory.name) cannot look for updates"; a.informativeText = problem.localizedDescription; a.runModal(); return }
        sparkle.checkForUpdates(nil)
    }

    var supportsGentleScheduledUpdateReminders: Bool { true }
    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool { false }
    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) { if !handleShowingUpdate { Updates.found = update.displayVersionString } }
    func standardUserDriverWillFinishUpdateSession() { Updates.found = nil }
    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) { Updates.found = nil }
    func updaterWillRelaunchApplication(_ updater: SPUUpdater) { Updates.keepOpen() }
}
#endif
