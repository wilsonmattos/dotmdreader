import Foundation

/// Follows one file: writes, replacements, renames, deletion. The system's events make it quick;
/// a look at the file every second makes it certain, also on network drives and after sleep.
final class Watcher {
    private let queue = DispatchQueue(label: "watcher", qos: .userInitiated)
    private var path: String, handle: Int32 = -1, source: DispatchSourceFileSystemObject?, timer: DispatchSourceTimer?
    private var last = "", home = "", waiting = false, gone = false, stopped = false, hadText = true, first: Date?
    private let changed: (Data) -> Void, moved: (URL) -> Void, lost: () -> Void

    init(_ url: URL, changed: @escaping (Data) -> Void, moved: @escaping (URL) -> Void, lost: @escaping () -> Void) {
        path = url.path; self.changed = changed; self.moved = moved; self.lost = lost
        queue.async { [weak self] in
            guard let self else { return }
            self.read()
            let t = DispatchSource.makeTimerSource(queue: self.queue)
            t.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(200)); t.setEventHandler { [weak self] in self?.look() }; t.resume(); self.timer = t
        }
    }
    private var over = false // on the main thread, so a message already on its way is not delivered either
    func stop() { over = true; queue.async { self.stopped = true; self.timer?.cancel(); self.timer = nil; self.source?.cancel(); self.source = nil } }

    private func open() {
        source?.cancel(); source = nil
        handle = Darwin.open(path, O_EVTONLY); guard handle >= 0 else { return }
        var f = stat(); inode = fstat(handle, &f) == 0 ? UInt64(f.st_ino) : 0; home = place(handle) ?? path
        let h = handle, s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: h, eventMask: [.write, .extend, .delete, .rename, .attrib], queue: queue)
        s.setEventHandler { [weak self] in self?.look() }; s.setCancelHandler { close(h) }; s.resume(); source = s
    }
    private func place(_ h: Int32) -> String? { var b = [CChar](repeating: 0, count: Int(MAXPATHLEN)); return fcntl(h, F_GETPATH, &b) == 0 ? String(cString: b) : nil }
    private func signature() -> (String, UInt64)? { var s = stat(); return stat(path, &s) == 0 ? ("\(s.st_dev) \(s.st_ino) \(s.st_size) \(s.st_mtimespec.tv_sec) \(s.st_mtimespec.tv_nsec) \(s.st_ctimespec.tv_sec) \(s.st_ctimespec.tv_nsec)", UInt64(s.st_ino)) : nil }

    private var inode: UInt64 = 0 // of the file that is open here, which is not always the one at the path
    private func look() {
        guard !stopped, !waiting else { return }
        guard let (now, _) = signature() else { return missing() }
        gone = false
        if now == last { return }
        waiting = true; let start = first ?? Date(); first = start
        queue.asyncAfter(deadline: .now() + 0.04) { [weak self] in
            guard let self, !self.stopped else { return }
            self.waiting = false
            // Still being written: wait for a quiet moment, but never longer than a fifth of a second.
            if let (again, _) = self.signature(), again != now, Date().timeIntervalSince(start) < 0.2 { return self.look() }
            self.first = nil
            self.read()
        }
    }
    private func read() {
        guard let there = signature()?.1 else { return } // moved or gone: the open file still knows where to
        if source == nil || there != inode { open() }
        guard let (now, node) = signature(), let data = FileManager.default.contents(atPath: path) else { return }
        if data.isEmpty, hadText { // Many programs empty a file just before they fill it.
            hadText = false
            queue.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.last = ""; self?.look() }
            return
        }
        hadText = !data.isEmpty; last = now
        if node != inode { last = ""; queue.async { [weak self] in self?.look() } } // replaced once more in between
        DispatchQueue.main.async { if !self.over { self.changed(data) } }
    }
    private func missing() {
        guard !gone else { return }
        waiting = true
        queue.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, !self.stopped else { return }
            self.waiting = false
            if self.signature() != nil { return self.look() }
            if self.source != nil, let p = self.place(self.handle), p != self.home, FileManager.default.fileExists(atPath: p), !URL(fileURLWithPath: p).inTrash {
                self.path = p; self.home = p; self.last = ""; let u = URL(fileURLWithPath: p)
                DispatchQueue.main.async { if !self.over { self.moved(u) } }
                return self.look()
            }
            self.gone = true; self.last = ""
            DispatchQueue.main.async { if !self.over { self.lost() } }
        }
    }
}

extension URL { var inTrash: Bool { path.contains("/.Trash/") || path.contains("/.Trashes/") } } // the second on other drives
