import Foundation

/// A text file as it is on disk: its words, and everything needed to write it back byte for byte.
struct TextFile: Equatable {
    enum Ending { case lf, crlf, cr, mixed }
    var text: String
    var encoding: String.Encoding
    var mark: Data
    var ending: Ending

    static let empty = TextFile(text: "", encoding: .utf8, mark: Data(), ending: .lf)

    init(text: String, encoding: String.Encoding, mark: Data, ending: Ending) {
        self.text = text; self.encoding = encoding; self.mark = mark; self.ending = ending
    }

    init(_ data: Data) {
        let marks: [([UInt8], String.Encoding)] = [([0xEF, 0xBB, 0xBF], .utf8), ([0xFF, 0xFE, 0, 0], .utf32LittleEndian), ([0, 0, 0xFE, 0xFF], .utf32BigEndian), ([0xFF, 0xFE], .utf16LittleEndian), ([0xFE, 0xFF], .utf16BigEndian)]
        var raw: String?, used = String.Encoding.utf8, mark = Data()
        for (bytes, encoding) in marks where data.starts(with: bytes) {
            if let s = String(data: data.dropFirst(bytes.count), encoding: encoding) { raw = s; used = encoding; mark = Data(bytes) }
            break
        }
        if raw == nil {
            let zeros = data.prefix(4000).enumerated().filter { $0.element == 0 }
            if !zeros.isEmpty, data.count % 2 == 0 {
                let odd = zeros.filter { $0.offset % 2 == 1 }.count
                used = odd * 2 >= zeros.count ? .utf16LittleEndian : .utf16BigEndian
                raw = String(data: data, encoding: used)
            }
            if raw == nil { used = .utf8; raw = String(data: data, encoding: .utf8) }
            if raw == nil { used = .windowsCP1252; raw = String(data: data, encoding: .windowsCP1252) }
            if raw == nil { used = .isoLatin1; raw = String(data: data, encoding: .isoLatin1) }
        }
        let s = raw ?? ""
        // Line ends become \n inside the app and go back as they were. A file that mixes them is left exactly as it is.
        var crlf = 0, lf = 0, cr = 0, last: UInt8 = 0
        for b in s.utf8 {
            if b == 10 { if last == 13 { crlf += 1; cr -= 1 } else { lf += 1 } } else if b == 13 { cr += 1 }
            last = b
        }
        let kinds = [crlf, lf, cr].filter { $0 > 0 }.count
        encoding = used; self.mark = mark
        if kinds > 1 { ending = .mixed; text = s }
        else if crlf > 0 { ending = .crlf; text = s.replacingOccurrences(of: "\r\n", with: "\n") }
        else if cr > 0 { ending = .cr; text = s.replacingOccurrences(of: "\r", with: "\n") }
        else { ending = .lf; text = s }
    }

    /// The bytes for a changed text, in the file's own encoding and line ends. nil when the encoding lacks a character.
    func data(for text: String) -> Data? {
        var s = text
        switch ending {
        case .crlf: s = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\r\n")
        case .cr: s = s.replacingOccurrences(of: "\n", with: "\r")
        case .lf, .mixed: break
        }
        return s.data(using: encoding).map { mark + $0 }
    }

    /// The file as it is with this text in it, and its bytes. An old encoding without room for a character gives way to UTF-8.
    func holding(_ text: String) -> (file: TextFile, data: Data) {
        var f = self; f.text = text; if let d = f.data(for: text) { return (f, d) }
        f.encoding = .utf8; f.mark = Data(); return (f, f.data(for: text) ?? Data(text.utf8))
    }

    /// Writes over a file and leaves everything else about it alone: links, permissions, extended attributes, creation date.
    /// The rule: a version that is not `known` is not deleted. It keeps its place, and the error is
    /// .userCancelled, or it stays beside the file under a name of its own, and `beside` hears of it. A file that another
    /// program has open for writing counts as unknown, because its next words would go into the version that is put away.
    /// This holds for the programs of this person on this Mac. See `isOpen` for the others.
    static func put(_ data: Data, at url: URL, over known: Data, beside: (URL) -> Void = { _ in }) throws {
        let real = url.resolvingSymlinksInPath(), fm = FileManager.default
        // Save on a file that was deleted writes it again, as the bar in the window says. No version is lost by that, and a new file that has the name by now is left alone.
        guard fm.fileExists(atPath: real.path) else { do { return try create(data, at: real) } catch CocoaError.fileWriteFileExists { throw CocoaError(.userCancelled) } }
        guard fm.isWritableFile(atPath: real.path) else { throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: real.path]) }
        let born = try? fm.attributesOfItem(atPath: real.path)[.creationDate] as? Date
        let temp = try fresh(data, beside: real) { new in
            var a = stat(), b = stat(); guard copyfile(real.path, new.path, nil, copyfile_flags_t(COPYFILE_METADATA)) == 0, stat(real.path, &a) == 0, stat(new.path, &b) == 0 else { throw failure(errno, real) }
            guard a.st_uid == b.st_uid else { throw refusal("it belongs to another user, and a save would make it yours", real) }
            if a.st_gid != b.st_gid, chmod(new.path, b.st_mode & 0o707) != 0 { throw failure(errno, real) } // the rights were for another group than the one that a new file gets here
        }
        if let born { try? fm.setAttributes([.creationDate: born], ofItemAtPath: temp.path) }
        func keep(_ u: URL) { var to = other(than: real), e = place(u, at: to); while e == EEXIST { to = other(than: real); e = place(u, at: to) }; beside(e == 0 ? to : u) }
        // The two files change places in one step. What comes out is looked at before it goes.
        if renamex_np(temp.path, real.path, UInt32(RENAME_SWAP)) == 0 {
            if drop(temp, if: known) { return }
            // Another program was faster, or is still at it. Its version goes back to its place, and the edits stay in the window.
            if renamex_np(temp.path, real.path, UInt32(RENAME_SWAP)) == 0 { if !drop(temp, if: data) { keep(temp) }; throw CocoaError(.userCancelled) }
            keep(temp); if (try? Data(contentsOf: real)) == data { return }; throw CocoaError(.userCancelled)
        }
        // A drive that cannot do that: the file steps aside, and the new one takes the place only if it is free. It steps into a
        // new folder, which a person can find, because no drive makes a folder where something is, and so it can replace nothing.
        if isOpen(real) { try? fm.removeItem(at: temp); throw CocoaError(.userCancelled) }
        var room = other(than: real); while mkdir(room.path, 0o700) != 0 { let e = errno; if e != EEXIST { try? fm.removeItem(at: temp); throw failure(e, real) }; room = other(than: real) }
        defer { rmdir(room.path) } // which only works when nothing is left in it
        let aside = room.appendingPathComponent(real.lastPathComponent)
        guard rename(real.path, aside.path) == 0 else { let e = errno; try? fm.removeItem(at: temp); throw failure(e, real) }
        let e = settled(aside, known) ? place(temp, at: real) : EEXIST; try? fm.removeItem(at: temp)
        if e == 0 { if (try? Data(contentsOf: real)) != data || !drop(aside, if: known) { keep(aside) }; return }
        var back = place(aside, at: real) // when a new file has the place already, the one that is known may go
        if back != 0, back != EEXIST { // no room for a copy: an empty file takes the name, if it is free, and gives way to the original
            let f = open(real.path, O_WRONLY | O_CREAT | O_EXCL, 0o600); if f >= 0 { close(f); back = rename(aside.path, real.path) == 0 ? 0 : errno } else { back = errno }
        }
        if fm.fileExists(atPath: aside.path), e != EEXIST || back != EEXIST || !drop(aside, if: known) { keep(aside) }
        throw e == EEXIST ? CocoaError(.userCancelled) : failure(e, real)
    }
    /// A new file, whole or not at all, only where none is. It is for its owner alone: who may read it besides is for the
    /// person to say, because the file it stands for may have been private in ways that a copy does not show.
    static func create(_ data: Data, at url: URL) throws {
        let temp = try fresh(data, beside: url) { _ in }, e = place(temp, at: url); try? FileManager.default.removeItem(at: temp)
        if e != 0 { throw e == EEXIST ? CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: url.path]) : failure(e, url) }
    }
    /// The words under a hidden name in the same folder. The file is empty until `rights` has said who may read it.
    private static func fresh(_ data: Data, beside u: URL, rights: (URL) throws -> Void) throws -> URL {
        let temp = u.deletingLastPathComponent().appendingPathComponent(".dotmd-\(UUID().uuidString)"), f = open(temp.path, O_WRONLY | O_CREAT | O_EXCL, 0o600); guard f >= 0 else { throw failure(errno, u) }
        let h = FileHandle(fileDescriptor: f, closeOnDealloc: true)
        if hasList(temp), let none = acl_init(0) { acl_set_fd(f, none); acl_free(UnsafeMutableRawPointer(none)) } // one that the folder gives to every new file
        if hasList(temp) { try? FileManager.default.removeItem(at: temp); throw refusal("its folder gives other people access to every new file", u) }
        do { try rights(temp); try h.write(contentsOf: data); try h.synchronize(); return temp } catch { try? FileManager.default.removeItem(at: temp); throw error }
    }
    /// Moves a file to a free name, and fails when the name is taken. Not every drive knows the first way, or the second. The third copies, leaves nothing half done, and lets go of the first file only when the copy has every word of it.
    private static func place(_ u: URL, at to: URL) -> Int32 {
        if renamex_np(u.path, to.path, UInt32(RENAME_EXCL)) == 0 { return 0 }; if errno == EEXIST { return EEXIST }
        if link(u.path, to.path) == 0 { unlink(u.path); return 0 }; if errno == EEXIST { return EEXIST }
        let from = open(u.path, O_RDONLY); guard from >= 0 else { return errno }; defer { close(from) }
        let f = open(to.path, O_WRONLY | O_CREAT | O_EXCL, 0o600); guard f >= 0 else { return errno }; defer { close(f) }
        guard fcopyfile(from, f, nil, copyfile_flags_t(COPYFILE_ALL)) == 0, fsync(f) == 0 else {
            let e = errno; var a = stat(), b = stat(); if fstat(f, &a) == 0, stat(to.path, &b) == 0, a.st_ino == b.st_ino, a.st_dev == b.st_dev { unlink(to.path) } // the half file, if it is still the one made here
            return e
        }
        if let copy = try? Data(contentsOf: to) { _ = drop(u, if: copy) }; return 0
    }
    /// Whether there is an access list, which lets others in whatever the permissions say.
    private static func hasList(_ u: URL) -> Bool { let l = acl_get_file(u.path, ACL_TYPE_EXTENDED); if let l { acl_free(UnsafeMutableRawPointer(l)) }; return l != nil }
    /// A name to try. Whoever uses it does so in a way that fails when it is taken.
    private static func other(than u: URL) -> URL {
        u.deletingLastPathComponent().appendingPathComponent("\(u.deletingPathExtension().lastPathComponent.prefix(40)) (other version \(UUID().uuidString.prefix(8)))").appendingPathExtension(u.pathExtension)
    }
    private static func drop(_ u: URL, if known: Data) -> Bool { guard settled(u, known) else { return false }; try? FileManager.default.removeItem(at: u); return true }
    /// Asked about a file that just got a name nobody else knows: what no program has open for writing now cannot change any more.
    private static func settled(_ u: URL, _ known: Data) -> Bool { !isOpen(u) && (try? Data(contentsOf: u)) == known }
    /// Whether a program of this person on this Mac has the file open for writing. macOS does not show an app what programs of
    /// another user have open, nor does a shared drive tell about another Mac. What such a program had written before the save is
    /// noticed all the same, because the bytes are compared, and so is a file that it opens again or replaces later. What it goes
    /// on writing into the version it opened before the save is lost with that version.
    static func isOpen(_ u: URL) -> Bool {
        var s = stat(), pids = [pid_t](repeating: 0, count: 4096); guard stat(u.path, &s) == 0 else { return false }
        let n = proc_listpidspath(UInt32(PROC_UID_ONLY), getuid(), u.path, UInt32(PROC_LISTPIDSPATH_EXCLUDE_EVTONLY), &pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        guard n >= 0 else { return true } // no answer counts as a yes
        return pids.prefix(Int(n) / MemoryLayout<pid_t>.stride).contains { pid in
            let alive = { kill(pid, 0) == 0 || errno == EPERM } // a program that runs and cannot be asked counts as a yes too
            let room = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0) + Int32(64 * MemoryLayout<proc_fdinfo>.stride)
            var all = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(room) / MemoryLayout<proc_fdinfo>.stride); let got = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &all, room); guard got > 0, got < room else { return alive() }
            let same = { (v: vinfo_stat) in v.vst_ino == s.st_ino && v.vst_dev == UInt32(bitPattern: s.st_dev) }
            // Written through memory: the file can be closed and still change.
            var at: UInt64 = 0, m = proc_regionwithpathinfo(); while proc_pidinfo(pid, PROC_PIDREGIONPATHINFO, at, &m, Int32(MemoryLayout<proc_regionwithpathinfo>.size)) > 0 {
                if m.prp_prinfo.pri_protection & UInt32(VM_PROT_WRITE) != 0, same(m.prp_vip.vip_vi.vi_stat) { return true }
                let next = m.prp_prinfo.pri_address + m.prp_prinfo.pri_size; guard next > at else { break }; at = next
            }
            return all.prefix(Int(got) / MemoryLayout<proc_fdinfo>.stride).contains { f in
                guard f.proc_fdtype == PROX_FDTYPE_VNODE else { return false }
                var v = vnode_fdinfo(); guard proc_pidfdinfo(pid, f.proc_fd, PROC_PIDFDVNODEINFO, &v, Int32(MemoryLayout<vnode_fdinfo>.stride)) > 0 else { return errno != EBADF && errno != ENOENT && alive() } // closed in the meantime
                return v.pfi.fi_openflags & UInt32(FWRITE) != 0 && same(v.pvi.vi_stat)
            }
        }
    }
    private static func failure(_ e: Int32, _ u: URL) -> NSError {
        guard [EACCES, EPERM, EROFS].contains(e) else { return NSError(domain: NSPOSIXErrorDomain, code: Int(e)) }
        return refusal("its folder takes no new files", u)
    }
    private static func refusal(_ why: String, _ u: URL) -> NSError {
        NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileWriteNoPermission.rawValue, userInfo: [NSLocalizedDescriptionKey: "“\(u.lastPathComponent)” cannot be saved safely, because \(why).", NSLocalizedRecoverySuggestionErrorKey: "Choose Save As from the File menu to keep your edits in another folder."])
    }
}

extension String {
    /// Letter for letter. Swift's own == calls é and e with an accent added the same text, but they are different files.
    func isExactly(_ other: String) -> Bool { (self as NSString).isEqual(to: other) }
}
