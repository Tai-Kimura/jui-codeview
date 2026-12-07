import AppKit

// The change review (docs/verify/04-viewer-review.md). This first part holds the change types that the action
// rules (VerifyActions.swift) read; the listing, the review items and the page come with the rest of V3.

/// One unit of review. Cheap facts for the list only (files and items live in VReview).
struct VChange {
    enum Kind { case branch, uncommitted, unpushed }
    let id: String            // "b|<repo>|<branch>", "w|<repo>|<checkout.key>", "u|<repo>|<T>"
    let kind: Kind
    let repo: String          // "" = the project's top repository; a submodule: its path
    let dir: String           // where git runs: branch / unpushed: R, the open checkout O (1.3); uncommitted: that checkout
    let branch: String?       // branch: it; unpushed: T; uncommitted: the checkout's branch (nil when detached)
    let target: String        // T when listed ("" when the main checkout is detached)
    let checkout: VCheckout?
    let base: VBase?
    let before: String        // 40 hex
    let tip: String           // 40 hex
    let ahead: Int
    let subject: String
    let tipTime: Date
    let fileCount: Int
    let untracked: Int
    let plus: Int, minus: Int
    let old: Bool
    var mainDir: String? = nil   // the repository's main checkout M's path (1.3); nil without M (bare). V4 merges there
}

struct VCheckout {
    let path: String          // realpath
    let head: String          // 40 hex
    let branch: String?       // nil when detached
    let isMain: Bool
    let key: String           // "." for the main checkout, else its path relative to the main checkout
    var shownKey: String
}

struct VBase {
    enum Kind: Int { case mainBranch = 0, upstream = 1, originHead = 2 }
    let kind: Kind
    let name: String          // "main", "origin/main"
    let sha: String
    let tried: [(name: String, ahead: Int?)]
}

// MARK: - the tree a change is judged on (04 3.3)

final class VTreeCache {
    var failureCount: Int { lock.lock(); defer { lock.unlock() }; return failures }
    /// 02 8.4.1: the failed git calls of this tree and of its submodules' trees (subTrees, followed down)
    var totalFailures: Int {
        lock.lock(); let own = failures, subs = Array(subTrees.values); lock.unlock()
        return subs.reduce(own) { $0 + $1.totalFailures }
    }
    /// the first failed git call of this tree, else of its submodules' trees (by their keys, the first that has one),
    /// as gitFailWhat (03 8.3)
    var anyFailure: String? {
        lock.lock(); let own = firstWhat, subs = subTrees.sorted { $0.key < $1.key }.map(\.value); lock.unlock()
        return own ?? subs.lazy.compactMap { $0.anyFailure }.first
    }
    /// the same, as gitFailText's long form (the review page's failure line, 04 10.1)
    var anyFailureLong: String? {
        lock.lock(); let own = firstFailure, subs = subTrees.sorted { $0.key < $1.key }.map(\.value); lock.unlock()
        return own ?? subs.lazy.compactMap { $0.anyFailureLong }.first
    }
    let lock = NSLock()
    var oids: [String: (mode: String, oid: String)?] = [:]   // .commit: rel -> G14's answer (nil = absent, remembered)
    var hashes: [String: (FileStamp, String)] = [:]          // .workdir (a linked worktree): real path -> (stamp, sha256); 2,048 at most
    var firstFailure: String?                                 // the first failed git call (gitFailText, long)
    var firstWhat: String?                                    // the same, as gitFailWhat (03 8.3)
    var failures = 0                                          // every failed git call, counted (a list read whole or not)
    var subTrees: [String: VTreeCache] = [:]                  // "<submodule>|<oid>" -> the cache of that submodule tree
    var gitlinks: [String: String] = [:]                      // "<sha>|<submodule>" -> the gitlink's oid ("" = none); G14 once
    var heads: [String: String] = [:]                         // .workdir: the checkout's HEAD (for gitlinks)
    var blobData: [String: Data] = [:]                        // .commit: oid -> content, read in batches while a review is built
    var blobBytes = 0                                         // 64 MB at most; emptied when the build ends
    func fail(_ g: GitOut, _ args: [String]) {
        lock.lock(); failures += 1
        if firstFailure == nil { firstFailure = gitFailText(g, args, long: true); firstWhat = gitFailWhat(g, args) }
        lock.unlock()
    }
}

/// oid -> sha256 of the blob, for the whole process (8,192 entries, then emptied).
private let vBlobShaLock = NSLock()
nonisolated(unsafe) private var vBlobSha: [String: String] = [:]

struct VTree: Hashable, VFiles {
    enum Source: Hashable {
        case workdir(String)                    // a checkout's folder: files on disk
        case commit(dir: String, sha: String)   // git objects (dir = where git runs)
    }
    let top: String
    let repo: String
    let source: Source
    let disk: VDiskFiles?
    let submodules: [String]
    let cache: VTreeCache
    static func == (a: VTree, b: VTree) -> Bool { a.top == b.top && a.repo == b.repo && a.source == b.source }
    func hash(into h: inout Hasher) { h.combine(top); h.combine(repo); h.combine(source) }

    var key: String {
        switch source {
        case .commit(_, let sha): return "commit:" + repo + ":" + sha
        case .workdir(let d): return "work:" + d
        }
    }
    var listSig: String { listsFromDisk ? vListSig(key, disk) : key }

    // where one rel is read from (the numbered rules of 3.3)
    private enum Where { case disk, none, sub(VTree, String), work(String, String), commit(String, String, String) }
    private var repoRoot: String { repo.isEmpty ? top : top + "/" + repo }
    /// the working tree is the open checkout's own folder (3.3 2): the strings are compared, in this one place
    var isOpen: Bool { if case .workdir(let d) = source { return d == repoRoot }; return false }
    /// a part of list(under:) comes from the open checkout's disk (3.3 1 and 2)
    var listsFromDisk: Bool { !repo.isEmpty || isOpen }
    /// 02 9: a checkout's folder that holds no .git (a removed worktree's leftover): git run there would read the repository
    /// above it. One stat, no git; a link is followed (a broken one counts as no .git)
    var lostCheckout: String? { if case .workdir(let d) = source, !FileManager.default.fileExists(atPath: d + "/.git") { return d }; return nil }

    private func locate(_ rel: String) -> Where {
        // 1: outside the changed repository
        if !repo.isEmpty && !rel.hasPrefix(repo + "/") { return disk == nil ? .none : .disk }
        let p = repo.isEmpty ? rel : String(rel.dropFirst(repo.count + 1))
        switch source {
        case .workdir(let d):
            // 2: the repository's main checkout
            if isOpen { return disk == nil ? .none : .disk }
            // 3: a submodule's file seen from the top repository's linked worktree
            if repo.isEmpty, let s = submodules.first(where: { rel.hasPrefix($0 + "/") }) {
                // decided by the submodule being checked out there (it has .git), not by the file: a file deleted in
                // that checkout stays missing (3.3 3)
                if FileManager.default.fileExists(atPath: d + "/" + s + "/.git") { return .work(d, rel) }
                guard let head = workHead(d), let t = subTree(s, dir: d, sha: head) else { return .none }
                return .sub(t, rel)
            }
            return .work(d, p)
        case .commit(let dir, let sha):
            // 3: a submodule's file seen from the top repository's commit
            if repo.isEmpty, let s = submodules.first(where: { rel.hasPrefix($0 + "/") }) {
                guard let t = subTree(s, dir: dir, sha: sha) else { return .none }
                return .sub(t, rel)
            }
            return .commit(dir, sha, p)
        }
    }

    private func workHead(_ d: String) -> String? {
        cache.lock.lock(); let hit = cache.heads[d]; cache.lock.unlock()
        if let hit { return hit.count == 40 ? hit : nil }
        let args = ["rev-parse", "--verify", "-q", "HEAD^{commit}"]
        let g = gitRead(args, in: d)
        // no commit yet (exit 1, or 0 with nothing) and a head that is not 40 hex (a SHA-256 repository) are answers:
        // no head, not a failure (8.4.1)
        guard g.ok || g.status == 1 else { cache.fail(g, args); return nil }
        let h = g.ok ? g.text.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        cache.lock.lock(); cache.heads[d] = h; cache.lock.unlock()
        return h.count == 40 ? h : nil
    }

    /// The submodule `s` at the gitlink the top tree `sha` (in `dir`) records, as its own commit tree.
    private func subTree(_ s: String, dir: String, sha: String) -> VTree? {
        // 3.3 3: the gitlink through G14 (the table's form), remembered per (tree, submodule): one call, not one per file
        let gk = sha + "|" + s
        cache.lock.lock(); let known = cache.gitlinks[gk]; cache.lock.unlock()
        var oid = known ?? ""
        if known == nil {
            let args = ["ls-tree", "-r", "-z", sha, "--", s]
            let g = gitRead(args, in: dir, maxBytes: 4 << 20, timeout: 10)
            guard g.ok else { cache.fail(g, args); return nil }
            for rec in g.text.split(separator: "\0") where rec.hasPrefix("160000 commit ") && rec.hasSuffix("\t" + s) {
                oid = String(rec.dropFirst("160000 commit ".count).prefix(40))
            }
            cache.lock.lock(); cache.gitlinks[gk] = oid; cache.lock.unlock()
        }
        guard oid.count == 40 else { return nil }
        let k = s + "|" + oid
        cache.lock.lock()
        let c = cache.subTrees[k] ?? VTreeCache()
        cache.subTrees[k] = c
        cache.lock.unlock()
        return VTree(top: top, repo: s, source: .commit(dir: top + "/" + s, sha: oid), disk: disk, submodules: submodules, cache: c)
    }

    // MARK: G14, 200 paths a call

    /// Asks G14 for the rels not yet known (paths relative to the repository) and remembers the answers.
    func prefetch(_ rels: [String]) {
        guard case .commit(let dir, let sha) = source else { return }
        cache.lock.lock(); let want = Array(Set(rels.filter { cache.oids[$0] == nil })); cache.lock.unlock()
        var i = 0
        while i < want.count {
            let chunk = Array(want[i..<min(i + 200, want.count)]); i += 200
            let args = ["ls-tree", "-r", "-z", sha, "--"] + chunk
            let g = gitRead(args, in: dir, maxBytes: 4 << 20, timeout: 10)
            guard g.ok else { cache.fail(g, args); continue }
            var found: [String: (String, String)] = [:]
            for rec in g.out.split(separator: 0) {
                guard let tab = rec.firstIndex(of: 9) else { continue }
                let head = String(decoding: rec[rec.startIndex..<tab], as: UTF8.self).split(separator: " ")
                let path = String(decoding: rec[(tab + 1)...], as: UTF8.self)
                guard head.count == 3, head[1] == "blob" || head[1] == "commit" else { continue }
                found[path] = (String(head[0]), String(head[2]))
            }
            cache.lock.lock()
            for p in chunk { cache.oids[p] = .some(found[p].map { (mode: $0.0, oid: $0.1) }) }
            cache.lock.unlock()
        }
    }
    /// G15 in batches: the contents of many files at once, kept until dropBlobs (one cat-file per 199 files, not per file).
    func prefetchBlobs(_ rels: [String]) {
        for (t, rs) in subGroups(rels) { t.prefetchBlobs(rs) }          // a submodule's files: that tree, in one batch
        guard case .commit(let dir, _) = source else { return }
        let ps = rels.compactMap { rel -> String? in
            if case .commit(_, _, let p) = locate(rel), !isSecretPath(rel), !isSecretPath(p) { return p }
            return nil
        }
        prefetch(ps)
        var want: [String] = []
        cache.lock.lock()
        for p in ps { if let o = cache.oids[p] ?? nil, o.mode != "160000", cache.blobData[o.oid] == nil { want.append(o.oid) } }
        cache.lock.unlock()
        guard !want.isEmpty else { return }
        for (o, d) in blobs(Array(Set(want)), dir: dir, limit: 8 << 20) {
            cache.lock.lock()
            if cache.blobBytes + d.count <= 64 << 20 { cache.blobData[o] = d; cache.blobBytes += d.count }
            cache.lock.unlock()
        }
    }
    /// G14 for many files at once (rels from Project.top): their stamps (oids) are then answered from the cache.
    func prefetchStamps(_ rels: [String]) {
        for (t, rs) in subGroups(rels) { t.prefetchStamps(rs) }
        let ps = rels.compactMap { rel -> String? in if case .commit(_, _, let p) = locate(rel) { return p }; return nil }
        if !ps.isEmpty { prefetch(ps) }
    }
    /// The rels that resolve into a submodule's tree, grouped per tree (its cache is shared, so one batch per tree).
    func subGroups(_ rels: [String]) -> [(VTree, [String])] {
        var out: [ObjectIdentifier: (VTree, [String])] = [:]
        for rel in rels { if case .sub(let t, let r) = locate(rel) { out[ObjectIdentifier(t.cache), default: (t, [])].1.append(r) } }
        return Array(out.values)
    }

    func dropBlobs() { cache.lock.lock(); cache.blobData = [:]; cache.blobBytes = 0; cache.lock.unlock() }

    private func oid(_ p: String) -> (mode: String, oid: String)? {
        cache.lock.lock(); var hit = cache.oids[p]; cache.lock.unlock()
        if hit == nil { prefetch([p]); cache.lock.lock(); hit = cache.oids[p]; cache.lock.unlock() }
        return hit ?? nil
    }

    // MARK: G15

    /// The blobs for oids (199 a call); a missing object is left out.
    private func blobs(_ oids: [String], dir: String, limit: Int) -> [String: Data] {
        var out: [String: Data] = [:]
        var i = 0
        while i < oids.count {
            let chunk = Array(oids[i..<min(i + 199, oids.count)]); i += 199
            let input = Data(chunk.map { $0 + "\n" }.joined().utf8)
            let args = ["cat-file", "--batch"]
            let g = gitRead(args, in: dir, stdin: input, maxBytes: 64 << 20, timeout: 10)
            guard g.ok else { cache.fail(g, args); continue }
            let b = g.out
            var at = b.startIndex
            while at < b.endIndex {
                guard let nl = b[at...].firstIndex(of: 10) else { break }
                let head = String(decoding: b[at..<nl], as: UTF8.self).split(separator: " ")
                at = nl + 1
                if head.count == 2, head[1] == "missing" { continue }
                guard head.count == 3, let size = Int(head[2]), at + size <= b.endIndex else { break }
                if head[1] == "blob", size <= limit { out[String(head[0])] = Data(b[at..<(at + size)]) }
                at += size + 1      // the content, then a newline
            }
        }
        return out
    }

    // MARK: VFiles

    func read(_ rel: String, limit: Int = 8 << 20) -> Data? {
        switch locate(rel) {
        case .none: return nil
        case .disk: return disk?.read(rel, limit: limit)
        case .sub(let t, let r): return t.read(r, limit: limit)
        case .work(let d, let p):
            if case .text(let data, truncated: false) = safeRead(root: d, rel: p, limit: limit) { return data }
            return nil
        case .commit(let dir, _, let p):
            if isSecretPath(rel) || isSecretPath(p) { return nil }
            guard let o = oid(p), o.mode != "160000" else { return nil }
            cache.lock.lock(); let kept = cache.blobData[o.oid]; cache.lock.unlock()
            guard let data = kept.flatMap({ $0.count <= limit ? $0 : nil }) ?? blobs([o.oid], dir: dir, limit: limit)[o.oid] else { return nil }
            if data.prefix(8192).contains(0) { return nil }      // binary
            return data
        }
    }

    func exists(_ rel: String) -> Bool {
        switch locate(rel) {
        case .none: return false
        case .disk: return disk?.exists(rel) ?? false
        case .sub(let t, let r): return t.exists(r)
        case .work(let d, let p): return fileStamp(d + "/" + p) != nil
        case .commit(_, _, let p): return oid(p) != nil
        }
    }

    func stampAt(_ rel: String) -> (stamp: String?, path: String?) {
        switch locate(rel) {
        case .none: return (nil, nil)
        case .disk: return (disk?.stamp(rel), top + "/" + rel)
        case .sub(let t, let r): return (t.stampAt(r).stamp, nil)            // a commit's tree: no file to stat
        case .work(let d, let p): return (vStampText(fileStamp(d + "/" + p)), d + "/" + p)
        case .commit(_, _, let p): return (oid(p)?.oid, nil)
        }
    }

    /// What a model built from this tree watches besides its deps (02 8.4). Reads the file system only: no git.
    func watched(board: Bool) -> (subGits: [(path: String, exists: Bool)], gitFiles: [(path: String, stamp: String?)]) {
        guard case .workdir(let d) = source else { return ([], []) }
        var subs: [(path: String, exists: Bool)] = []
        if repo.isEmpty && !isOpen {
            for s in submodules { let g = d + "/" + s + "/.git"; subs.append((g, FileManager.default.fileExists(atPath: g))) }
        }
        var files: [(path: String, stamp: String?)] = []
        if board {
            let dot = d + "/.git"
            var gitDir: String?
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: dot, isDirectory: &isDir), isDir.boolValue {
                gitDir = dot                              // the folder itself is not watched: lock files move its time
            } else {
                files.append((dot, vStampText(fileStamp(dot))))
                // ".git" as a file: "gitdir: <path>" (absolute in a linked worktree, relative in a submodule)
                if let data = readHead(dot, 4096), data.starts(with: Array("gitdir: ".utf8)) {
                    let rest = Array(data.dropFirst(8))
                    let end = rest.firstIndex { $0 == 0x0A || $0 == 0x0D }
                    if end != nil || data.count < 4096 {      // 4096 bytes and no line end: cut short, not used
                        let bytes = Array(rest[..<(end ?? rest.count)])
                        if !bytes.isEmpty, let g = String(bytes: bytes, encoding: .utf8) { gitDir = g.hasPrefix("/") ? g : d + "/" + g }
                    }
                }
            }
            if let g = gitDir {
                files.append((g + "/index", vStampText(fileStamp(g + "/index"))))
                files.append((g + "/logs/HEAD", vStampText(fileStamp(g + "/logs/HEAD"))))
            }
        }
        return (subs, files)
    }

    func stamp(_ rel: String) -> String? {
        switch locate(rel) {
        case .none: return nil
        case .disk: return disk?.stamp(rel)
        case .sub(let t, let r): return t.stamp(r)
        case .work(let d, let p): return vStampText(fileStamp(d + "/" + p))
        case .commit(_, _, let p): return oid(p)?.oid
        }
    }

    /// Never refuses by name (hashes only; 01 8.3, 02 2.4).
    func sha256(_ rels: [String]) -> [String: String] {
        var out: [String: String] = [:]
        var commitWant: [(rel: String, p: String, dir: String)] = []
        var diskWant: [String] = []
        var subWant: [ObjectIdentifier: (VTree, [(rel: String, r: String)])] = [:]
        for rel in rels {
            switch locate(rel) {
            case .none: continue
            case .disk: diskWant.append(rel)
            case .sub(let t, let r): subWant[ObjectIdentifier(t.cache), default: (t, [])].1.append((rel, r))     // batched per tree
            case .work(let d, let p): if let h = workSha(d, p) { out[rel] = h }
            case .commit(let dir, _, let p): commitWant.append((rel, p, dir))
            }
        }
        if !diskWant.isEmpty, let disk { for (k, v) in disk.sha256(diskWant) { out[k] = v } }
        for (_, (t, items)) in subWant {
            let got = t.sha256(items.map { $0.r })
            for it in items { if let h = got[it.r] { out[it.rel] = h } }
        }
        if !commitWant.isEmpty {
            prefetch(commitWant.map { $0.p })
            var need: [String] = []
            var oidOf: [String: String] = [:]
            var mine: [String: String] = [:]          // this call's answers, taken with their values (the shared table
                                                      // may be emptied meanwhile, by this call or another)
            for w in commitWant {
                guard let o = oid(w.p), o.mode != "160000" else { continue }
                oidOf[w.rel] = o.oid
                vBlobShaLock.lock(); let known = vBlobSha[o.oid]; vBlobShaLock.unlock()
                if let known { mine[o.oid] = known } else { need.append(o.oid) }
            }
            if !need.isEmpty, let dir = commitWant.first?.dir {
                for (o, data) in blobs(Array(Set(need)), dir: dir, limit: Int.max) {
                    let h = VStore.sha256Hex([UInt8](data))
                    mine[o] = h
                    vBlobShaLock.lock()
                    if vBlobSha.count >= 8192 { vBlobSha.removeAll() }
                    vBlobSha[o] = h
                    vBlobShaLock.unlock()
                }
            }
            for (rel, o) in oidOf { if let h = mine[o] { out[rel] = h } }
        }
        return out
    }

    /// 02 2.4 steps 1-4 with the root read as the worktree `d`.
    private func workSha(_ d: String, _ p: String) -> String? {
        guard let dReal = realpathStr(d), let real = realpathStr(d + "/" + p), real.hasPrefix(dReal + "/") else { return nil }
        var st = stat()
        guard stat(real, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { return nil }
        let before = FileStamp(sec: Int(st.st_mtimespec.tv_sec), nsec: Int(st.st_mtimespec.tv_nsec), size: Int64(st.st_size))
        cache.lock.lock(); let hit = cache.hashes[real]; cache.lock.unlock()
        if let hit, hit.0 == before { return hit.1 }
        guard let h = VStore.sha256Hex(file: real) else { return nil }
        if fileStamp(real) == before {
            cache.lock.lock()
            if cache.hashes.count >= 2048 { cache.hashes.removeAll() }
            cache.hashes[real] = (before, h)
            cache.lock.unlock()
        }
        return h
    }

    func list(under prefix: String) -> [String] {
        // the parts of the list outside the changed repository come from the main checkout's disk
        if !repo.isEmpty && !prefix.hasPrefix(repo + "/") && !(repo + "/").hasPrefix(prefix) { return disk?.list(under: prefix) ?? [] }
        let lead = repo.isEmpty ? "" : repo + "/"
        let inner = prefix.hasPrefix(lead) ? String(prefix.dropFirst(lead.count)) : ""
        var out: [String] = []
        if !repo.isEmpty, let disk, !prefix.hasPrefix(lead) {
            out = disk.list(under: prefix).filter { !$0.hasPrefix(lead) }      // around the submodule
        }
        switch source {
        case .workdir(let d):
            if isOpen, let disk { return disk.list(under: prefix) }
            let args = ["ls-files", "-z", "--", inner.isEmpty ? "." : inner]
            let g = gitRead(args, in: d, maxBytes: 4 << 20, timeout: 10)
            guard g.ok else { cache.fail(g, args); return out }
            out += g.out.split(separator: 0).map { lead + String(decoding: $0, as: UTF8.self) }
        case .commit(let dir, let sha):
            var args = ["ls-tree", "-r", "-z", "--name-only", sha]
            if !inner.isEmpty { args += ["--", inner] }
            let g = gitRead(args, in: dir, maxBytes: 4 << 20, timeout: 10)
            guard g.ok else { cache.fail(g, args); return out }
            out += g.out.split(separator: 0).map { lead + String(decoding: $0, as: UTF8.self) }
        }
        return out.filter { prefix.isEmpty || $0.hasPrefix(prefix) }
    }
}

// MARK: - who made a change, what was asked (04 2, 5.3, 5.4)

struct VAuthor {
    enum Via: String { case trailer, agent, worktree, files, none }
    var sessionId: String? = nil; var via = Via.none; var isAI = false
    var title: String? = nil; var transcript: String? = nil; var candidates: [String] = []
}
struct VRequest {
    enum Kind: String { case human, vizPage, agent }
    var kind: Kind? = nil
    var text = ""
    var chars = 0
    var truncated = false
    var at: Date? = nil
    var missing = ""
    var from: String? = nil          // 5.4: a peer's from-name
    /// 5.4: the kind's name on the page (a peer's from-name after it)
    var kindName: String? {
        guard let k = kind else { return nil }
        let n = VReviewText.requestKinds[k.rawValue] ?? ""
        return from.map { n + "（\($0)）" } ?? n
    }
}

// MARK: - listing changes (04 4)

struct VChangesInfo: Equatable {
    var landed = 0
    var unrelated = 0
    var skipped = 0
    var branchesTruncated = false
    var noBase: [String] = []
    var failed: [String] = []
}
struct VChangeCached {
    enum Result { case change(base: VBase, before: String, ahead: Int), merged, unrelated, landed }
    let sig: String
    let result: Result
}
struct VChangesInput {
    let top: String; let id: String; let submodules: [String]
    let mainStatus: [String: Character]; let mainUntracked: [String]; let mainNumstat: [String: (Int, Int)]
    let ai: AIChanges?
    let sessions: [VizSession]
    let cache: [String: VChangeCached]; let authors: [String: (tip: String, author: VAuthor)]
    let now: Date
    var sigSlowOld = ""          // the slow signature of the last listing (kept when not taken again)
    var sigOld = ""              // the fast signature of the last listing ("" on the first: always lists)
    var prevCheckouts: [String: [VCheckout]] = [:]      // 4.2 1: used as they are when G1 fails
    var takeSlow = true
}
struct VChangesResult {
    var checkouts: [String: [VCheckout]]; var changes: [VChange]; var info: VChangesInfo
    var sig: String; var sigSlow: String; var cache: [String: VChangeCached]
    var authors: [String: (tip: String, author: VAuthor)]
    var unchanged = false        // 4.9 4: both signatures equal the last ones; only changesAt moves
}

/// One G4 row.
struct VBranchRow { let name, sha, upstream: String; let time: Date; let subject, worktree: String }

/// 04 2: a linked worktree's key relative to the main checkout, and the form shown.
func vCheckoutKey(main: String, path: String) -> (key: String, shown: String) {
    let a = main.split(separator: "/").map(String.init), b = path.split(separator: "/").map(String.init)
    var i = 0
    while i < a.count && i < b.count && a[i] == b[i] { i += 1 }
    let ups = a.count - i
    let key = (Array(repeating: "..", count: ups) + b[i...]).joined(separator: "/")
    let shown = ups <= 2 ? key : "…/" + b.suffix(2).joined(separator: "/")
    return (key.isEmpty ? "." : key, shown.isEmpty ? "." : shown)
}

/// 1.3: is `c` the open checkout O of repository `repo` in the project at `top` (real paths compared)?
func vIsOpenCheckout(_ c: VCheckout?, top: String, repo: String) -> Bool {
    guard let c else { return false }
    let here = repo.isEmpty ? top : top + "/" + repo
    return c.path == (realpathStr(here) ?? here)
}

/// 8.5.3 `e`: the checkout whose files are the change's after tree, or nil (then `e` beeps). An uncommitted change:
/// its checkout. A commit: only when the branch is checked out in O and O's HEAD is the tip (O's file at the same
/// path is otherwise another content).
func vEditDir(_ ch: VChange, top: String) -> String? {
    if ch.kind == .uncommitted { return ch.dir }
    guard let co = ch.checkout, vIsOpenCheckout(co, top: top, repo: ch.repo), co.branch == ch.branch, co.head == ch.tip else { return nil }
    return co.path
}

/// 8.3 L2: the code total (implementation, unit tests, harnesses) and the spec total (spec, app spec, texts, baseline).
func vL2Totals(_ r: VReview) -> (code: (Int, Int), spec: (Int, Int)) {
    let c = r.files.filter { [.implementation, .unitTest, .harness].contains($0.role) }
    let s = r.files.filter { [.spec, .appSpec, .texts, .baseline].contains($0.role) }
    return ((c.reduce(0) { $0 + $1.added }, c.reduce(0) { $0 + $1.deleted }), (s.reduce(0) { $0 + $1.added }, s.reduce(0) { $0 + $1.deleted }))
}

/// 04 4.2: the checkouts of the repository, listed from `r` (the open checkout O; any checkout gives the same list).
/// M (the first record, isMain) comes first when the repository has one; 24 linked worktrees at most.
func vListCheckouts(_ r: String) -> [VCheckout] { vListCheckoutsEx(r, previous: nil).list }

/// The local date (yyyy-MM-dd) of `d`.
func vLocalDay(_ d: Date) -> String {
    let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
    return f.string(from: d)
}

/// Tests only (V_GITFAIL): the message of the last review page that could not be built.
nonisolated(unsafe) var vLastReviewFailure: String?

extension Scenario {
    /// 02 8.4.1 8 by hand: one reviewTick with the clock 1 s before (past: false) or 1 s after (past: true) the end of
    /// the wait of change `id`'s tab (as it is when the tab has no wait), put back in the same turn (whether a build
    /// starts is decided in it). Returns the builds that tick started for the tab (0 or 1).
    @discardableResult
    func reviewTickPast(_ id: String, past: Bool) -> Int {
        let rk = c.rkey(p.id, id)
        let d = VStore.retries[c.reviewWaitKey(p.id, id)].map { $0.at - VStore.now() + (past ? 1 : -1) } ?? 0
        let g0 = c.reviewGen[rk] ?? 0
        VStore.clockSkew += d
        c.reviewTick(force: true)
        VStore.clockSkew -= d
        return (c.reviewGen[rk] ?? 0) - g0
    }

    /// 02 8.4.1 8 by hand (V_GITFAIL): the branch change's page while the rules hold: it fails, and says what git failed
    /// on; then, the rules gone, one reviewTick builds the failed tab again and the record store's place is asked once more
    func reviewGitFail(_ done: @escaping () -> Void) {
        vGitFailFromEnv()
        let id = cfg.str("REVIEW.change")
        func counts() -> String {
            vGitFailLock.lock(); let by = vGitCallsBy; vGitCounting = false; vGitFailLock.unlock()
            return by.keys.sorted().map { "\($0)=\(by[$0]!)" }.joined(separator: " ")
        }
        func retry() {
            vGitFailLock.lock(); vGitFailRules = []; vGitCounting = true; vGitCallsBy = [:]; vGitFailLock.unlock()
            vLastReviewFailure = nil
            reviewTickPast(id, past: true)
            let t2 = Date()
            func place() -> Int {
                vGitFailLock.lock(); let n = vGitCallsBy["rev-parse --git-common-dir"] ?? 0; vGitCounting = false; vGitFailLock.unlock()
                return n
            }
            func poll() {
                if let r = c.reviews[c.rkey(p.id, id)] {
                    let n = place()
                    let ss = r.screens.filter { $0.screen != "_app" }
                    let u = ss.filter { $0.unreadable != nil }.count, m = ss.filter { $0.model != nil }.count
                    say("REVIEW gitfail retry page=ready screens=\(ss.count) unreadable=\(u) models=\(m) place=\(n)")
                    done(); return
                }
                if let m = vLastReviewFailure { _ = place(); say("REVIEW gitfail retry page=failed text=\(m)"); done(); return }
                if Date().timeIntervalSince(t2) > 30 { _ = place(); say("REVIEW timeout retry \(id)"); done(); return }
                after(0.1, poll)
            }
            poll()
        }
        let t0 = Date()
        func waitList() {
            guard p.changesAt != .distantPast else {
                if Date().timeIntervalSince(t0) > 20 { say("REVIEW timeout list"); done() } else { after(0.1, waitList) }
                return
            }
            guard p.changes.contains(where: { $0.id == id }) else { say("REVIEW missing \(id)"); done(); return }
            vGitFailLock.lock(); vGitCounting = true; vGitCallsBy = [:]; vGitFailLock.unlock()
            c.openReview(id)
            let t1 = Date()
            func poll() {
                if let m = vLastReviewFailure {
                    say("REVIEW gitfail page=failed text=\(m)"); say("REVIEW gitfail calls \(counts())"); retry(); return
                }
                if c.reviews[c.rkey(p.id, id)] != nil { say("REVIEW gitfail page=ready"); done(); return }
                if Date().timeIntervalSince(t1) > 30 { say("REVIEW timeout page \(id)"); done(); return }
                after(0.1, poll)
            }
            poll()
        }
        waitList()
    }

    /// 04 10.1 by hand (REVIEW_FAILED_GONE): a failed tab is built again from the change the tab holds when the list
    /// has lost that change; a re-check that fails is a failure, not "gone"; a tab that is not shown closes without a
    /// message. The failures are rules set here, step by step; nothing is written to the repository.
    func reviewFailedGone(_ done: @escaping () -> Void) {
        let B = cfg.str("REVIEW.change"), W = cfg.str("REVIEW.uncommitted")
        enum Outcome { case closed, failed(String), ready }
        func rules(_ r: [VGitFailRule]) { vGitFailLock.lock(); vGitFailRules = r; vGitFailLock.unlock() }
        func end() { rules([]); done() }
        func listed(_ id: String) -> Int { p.changes.contains(where: { $0.id == id }) ? 1 : 0 }
        func shownLine() -> String { c.code.current?.text.split(separator: "\n").first.map(String.init) ?? "-" }
        // no reload of the list is running when `then` runs (the same main-thread turn)
        func idle(_ step: String, _ then: @escaping () -> Void) {
            let t = Date()
            func go() {
                if p.changesBusy {
                    if Date().timeIntervalSince(t) > 30 { say("REVIEW failedgone timeout list \(step)"); end(); return }
                    after(0.1, go); return
                }
                then()
            }
            go()
        }
        // one whole reload of the list, started here and landed
        func listOnce(_ step: String, _ then: @escaping () -> Void) {
            let t = Date()
            var at0: Date?
            func go() {
                if Date().timeIntervalSince(t) > 30 { say("REVIEW failedgone timeout \(step)"); end(); return }
                if p.changesBusy { after(0.1, go); return }
                if let a = at0 {
                    if p.changesAt > a { then() } else { after(0.1, go) }
                } else {
                    at0 = p.changesAt; c.refreshChangesAsync(p); after(0.1, go)
                }
            }
            go()
        }
        // what became of the build of change `id` that this turn started
        func settle(_ step: String, _ id: String, _ then: @escaping (Outcome) -> Void) {
            let rk = c.rkey(p.id, id)
            let old = c.reviews[rk]
            let t = Date()
            func poll() {
                if c.reviewDoc(id, project: p.id) == nil { then(.closed); return }
                if let m = vLastReviewFailure { then(.failed(m)); return }
                if let r = c.reviews[rk], r !== old { then(.ready); return }
                if Date().timeIntervalSince(t) > 30 { say("REVIEW failedgone timeout \(step)"); end(); return }
                after(0.1, poll)
            }
            poll()
        }
        func words(_ o: Outcome, text: Bool) -> String {
            switch o {
            case .closed: return "tab=closed notfound=\(shownLine() == VReviewText.notFound ? 1 : 0)"
            case .failed(let m): return text ? "page=failed text=\(m)" : "page=failed"
            case .ready: return "page=ready"
            }
        }
        func tabWords(_ o: Outcome) -> String {
            if case .closed = o { return words(o, text: true) }
            return "tab=open " + words(o, text: true)
        }
        // 10.1: whether change `id`'s failed page says that it is read again by itself (VReviewText.failedLater)
        func later(_ id: String) -> Int {
            c.reviewDoc(id, project: p.id)?.visual?.items.contains { $0.kind == "vtext" && $0.title == VReviewText.failedLater } == true ? 1 : 0
        }
        func run(_ chB: VChange) {
            let r1 = VGitFailRule(verb: "diff", has: "--name-status", status: -2)
            let r2 = VGitFailRule(verb: "for-each-ref", has: "refs/heads", status: -2)
            let r3 = VGitFailRule(verb: "rev-parse", has: "refs/heads/" + (chB.branch ?? ""), status: 1)
            let r4 = VGitFailRule(verb: "rev-parse", has: "refs/heads/" + chB.target, status: -2)
            let r5 = VGitFailRule(verb: "diff", has: "--name-status", status: 0)
            let r6 = VGitFailRule(verb: "diff", has: "--numstat", status: 0)
            let r7 = VGitFailRule(verb: "status", has: "--porcelain", status: -2)
            let r8 = VGitFailRule(verb: "status", has: "--porcelain", status: 0)
            // the steps, the last one first (each calls the next)
            func stepE() {
                rules([r5, r6, r8])
                idle("e") {
                    vLastReviewFailure = nil
                    self.reviewTickPast(W, past: true)
                    if let d = self.c.reviewDoc(B, project: self.p.id) { self.c.code.show(d) }
                    settle("e", W) { o in
                        var cur = "-"
                        if let d = self.c.code.current, case .review(let id) = d.view { cur = id }
                        say("REVIEW failedgone e " + tabWords(o) + " current=\(cur)"); end()
                    }
                }
            }
            func stepD() {
                rules([r5, r6, r7]); vLastReviewFailure = nil
                c.openReview(W)
                settle("d", W) { o in say("REVIEW failedgone d " + tabWords(o)); stepE() }
            }
            func stepC() {
                rules([])
                listOnce("c") {
                    rules([r4]); vLastReviewFailure = nil
                    // 02 8.4.1 8: B's wait before it is opened again (b2's .gone cleared it: "-")
                    let wait = VStore.retries[self.c.reviewWaitKey(self.p.id, B)].map { "\($0.n)" } ?? "-"
                    // 04 4.8: after the failed T tip no more git is started (G23, G3); every gitRead counted from the open
                    // to the result (listOnce saw changesBusy false in this turn: no reload of the list runs)
                    vGitFailLock.lock(); vGitCounting = true; vGitCallsBy = [:]; vGitFailLock.unlock()
                    self.c.openReview(B)
                    settle("c", B) { o in
                        vGitFailLock.lock(); let by = vGitCallsBy; vGitCounting = false; vGitFailLock.unlock()
                        say("REVIEW failedgone c " + tabWords(o) + " calls rev-parse --abbrev-ref=\(by["rev-parse --abbrev-ref"] ?? 0) symbolic-ref -q=\(by["symbolic-ref -q"] ?? 0) wait=\(wait)")
                        stepD()
                    }
                }
            }
            func stepB2() {
                rules([r3])
                idle("b2") {
                    vLastReviewFailure = nil
                    self.reviewTickPast(B, past: true)
                    settle("b2", B) { o in say("REVIEW failedgone b2 " + tabWords(o)); stepC() }
                }
            }
            func stepB1() {
                rules([r1, r2])
                idle("b1") {
                    vLastReviewFailure = nil
                    self.c.markReviewStale(self.c.rkey(self.p.id, B))
                    self.c.reviewTick(force: true)
                    settle("b1", B) { o in
                        listOnce("b1") {
                            say("REVIEW failedgone b1 " + words(o, text: false) + " listed=\(listed(B))")
                            say("REVIEW failedgone b1w n=\(VStore.retries[self.c.reviewWaitKey(self.p.id, B)]?.n ?? 0)")
                            stepB2()
                        }
                    }
                }
            }
            func stepA3() {
                rules([])
                idle("a3") {
                    vLastReviewFailure = nil
                    self.reviewTickPast(B, past: true)
                    let l = listed(B)
                    settle("a3", B) { o in say("REVIEW failedgone a3 " + words(o, text: false) + " listed=\(l)"); stepB1() }
                }
            }
            func stepA2O() {
                // 04 10.1: opening the change again (as from the list) builds at once, before the tab's wait has passed
                let rk = self.c.rkey(self.p.id, B), g0 = self.c.reviewGen[rk] ?? 0
                vLastReviewFailure = nil
                self.c.openReview(B)
                let built = (self.c.reviewGen[rk] ?? 0) - g0
                settle("a2o", B) { o in
                    say("REVIEW failedgone a2o built=\(built) " + words(o, text: false) + " n=\(VStore.retries[self.c.reviewWaitKey(self.p.id, B)]?.n ?? 0)")
                    stepA3()
                }
            }
            func stepA2W() {
                // the rules of a2 still hold (B's build fails at G11); the clock is moved, never waited for
                idle("a2w") {
                    let wk = self.c.reviewWaitKey(self.p.id, B)
                    let before = self.reviewTickPast(B, past: false)
                    say("REVIEW failedgone a2w before built=\(before) n=\(VStore.retries[wk]?.n ?? 0)")
                    vLastReviewFailure = nil
                    let built = self.reviewTickPast(B, past: true)
                    settle("a2w", B) { o in
                        say("REVIEW failedgone a2w after built=\(built) " + words(o, text: false) + " later=\(later(B)) n=\(VStore.retries[wk]?.n ?? 0)")
                        stepA2O()
                    }
                }
            }
            func stepA2() {
                rules([r1, r2])
                listOnce("a2") { say("REVIEW failedgone a2 listed=\(listed(B))"); stepA2W() }
            }
            rules([r1]); vLastReviewFailure = nil
            c.openReview(B)
            settle("a1", B) { o in say("REVIEW failedgone a1 " + words(o, text: true)); stepA2() }
        }
        let t0 = Date()
        func waitList() {
            guard p.changesAt != .distantPast else {
                if Date().timeIntervalSince(t0) > 20 { say("REVIEW timeout list"); done() } else { after(0.1, waitList) }
                return
            }
            guard let chB = p.changes.first(where: { $0.id == B }) else { say("REVIEW missing \(B)"); done(); return }
            guard p.changes.contains(where: { $0.id == W }) else { say("REVIEW missing \(W)"); done(); return }
            run(chB)
        }
        waitList()
    }

    /// 04 7.1 1 by hand (REVIEW_NOCOMMIT): the uncommitted change of a checkout with no commit yet: no page is built, the
    /// tab closes and a message is shown; git is asked once (G5) from the open to the close
    func reviewNoCommit(_ done: @escaping () -> Void) {
        let id = cfg.str("REVIEW.uncommitted")
        let t0 = Date()
        func waitList() {
            guard p.changesAt != .distantPast else {
                if Date().timeIntervalSince(t0) > 20 { say("REVIEW timeout list"); done() } else { after(0.1, waitList) }
                return
            }
            guard p.changes.contains(where: { $0.id == id }) else { say("REVIEW missing \(id)"); done(); return }
            let t1 = Date()
            func idle() {
                if p.changesBusy {
                    if Date().timeIntervalSince(t1) > 30 { say("REVIEW nocommit timeout list"); done(); return }
                    after(0.1, idle); return
                }
                // no reload of the list is running: the count starts here, in the same turn as the open
                vGitFailLock.lock(); vGitCounting = true; vGitCallsBy = [:]; vGitFailLock.unlock()
                c.openReview(id)
                let t2 = Date()
                func poll() {
                    if c.reviewDoc(id, project: p.id) == nil {
                        vGitFailLock.lock(); let by = vGitCallsBy; vGitCounting = false; vGitFailLock.unlock()
                        let text = c.code.current?.text.split(separator: "\n").first.map(String.init) ?? "-"
                        let asked = by["rev-parse --verify"] ?? 0
                        let diffs = by.filter { $0.key == "diff" || $0.key.hasPrefix("diff ") }.values.reduce(0, +)
                        say("REVIEW nocommit tab=closed text=\(text) calls rev-parse --verify=\(asked) diff=\(diffs)")
                        done(); return
                    }
                    if Date().timeIntervalSince(t2) > 30 {
                        vGitFailLock.lock(); vGitCounting = false; vGitFailLock.unlock()
                        say("REVIEW nocommit timeout"); done(); return
                    }
                    after(0.1, poll)
                }
                poll()
            }
            idle()
        }
        waitList()
    }

    /// 04 9.3 / 10.1 by hand (REVIEW_FAILED_KEEP): what review.json does not hold (a decision whose save was refused, a
    /// removal whose save was refused, the K7 notice) stays with the tab when a rebuild fails, also through a second
    /// failure, and is on the page built next and on the one after it. Saves are refused by holding review.lock here
    /// (a second open of the file: its lock meets the viewer's); rebuilds fail by the rules set here.
    func reviewFailedKeep(_ done: @escaping () -> Void) {
        let B = cfg.str("REVIEW.change")
        var lockFd: Int32 = -1
        func rules(_ r: [VGitFailRule]) { vGitFailLock.lock(); vGitFailRules = r; vGitFailLock.unlock() }
        func end() { rules([]); if lockFd >= 0 { Darwin.close(lockFd); lockFd = -1 }; done() }
        func state(_ r: VReview) -> String {
            let k0 = r.decisions[r.items[0].key]?.d.rawValue ?? "-", k1 = r.decisions[r.items[1].key]?.d.rawValue ?? "-"
            let k7 = r.notices.contains { $0.kind == .stateFile && $0.text == VReviewText.k7Busy } ? 1 : 0
            return "k0=\(k0) k1=\(k1) k7=\(k7) stored=\(c.reviewStore.count(project: p.id, change: B))"
        }
        // 10.1: whether B's failed page shows the K7 notice the tab holds
        func k7Shown() -> Int {
            c.reviewDoc(B, project: p.id)?.visual?.items.contains { $0.kind == "vtext" && $0.title == VReviewText.k7Busy } == true ? 1 : 0
        }
        func idle(_ step: String, _ then: @escaping () -> Void) {
            let t = Date()
            func go() {
                if p.changesBusy {
                    if Date().timeIntervalSince(t) > 30 { say("REVIEW failedkeep timeout list \(step)"); end(); return }
                    after(0.1, go); return
                }
                then()
            }
            go()
        }
        // nil: the build failed; else the new page
        func settle(_ step: String, _ then: @escaping (VReview?) -> Void) {
            let rk = c.rkey(p.id, B)
            let old = c.reviews[rk]
            let t = Date()
            func poll() {
                if c.reviewDoc(B, project: p.id) == nil { say("REVIEW failedkeep \(step) tab=closed"); end(); return }
                if vLastReviewFailure != nil { then(nil); return }
                if let r = c.reviews[rk], r !== old { then(r); return }
                if Date().timeIntervalSince(t) > 30 { say("REVIEW failedkeep timeout \(step)"); end(); return }
                after(0.1, poll)
            }
            poll()
        }
        func tick(_ step: String, stale: Bool, _ then: @escaping (VReview?) -> Void) {
            idle(step) {
                vLastReviewFailure = nil
                if stale { self.c.markReviewStale(self.c.rkey(self.p.id, B)) }
                self.reviewTickPast(B, past: true)               // 02 8.4.1 8: past the failed tab's wait (no wait: the clock stays)
                settle(step, then)
            }
        }
        let r1 = VGitFailRule(verb: "diff", has: "--name-status", status: -2)
        func report(_ step: String, _ r: VReview?, _ next: @escaping () -> Void) {
            guard let r else { say("REVIEW failedkeep \(step) page=failed"); end(); return }
            guard r.items.count >= 2 else { say("REVIEW failedkeep \(step) items=\(r.items.count)"); end(); return }
            say("REVIEW failedkeep \(step) page=ready " + state(r)); next()
        }
        func stepF() { rules([]); tick("f", stale: false) { r in report("f", r) { end() } } }
        func stepE() {
            // 04 8.1: B's tab closed as the last tab takes what it held with it; opened again from the list, the failed build finds nothing kept
            rules([r1])
            idle("e") {
                guard let d = self.c.reviewDoc(B, project: self.p.id) else { say("REVIEW failedkeep e tab=closed"); end(); return }
                self.c.code.close(d)
                guard self.c.code.docs.isEmpty else { say("REVIEW failedkeep e tabs=\(self.c.code.docs.count)"); end(); return }
                vLastReviewFailure = nil
                self.c.openReview(B)
                settle("e") { r in say("REVIEW failedkeep e page=" + (r == nil ? "failed k7=\(k7Shown())" : "ready")); stepF() }
            }
        }
        func stepD() { rules([]); tick("d", stale: true) { r in report("d", r) { stepE() } } }
        func stepC() { rules([]); tick("c", stale: false) { r in report("c", r) { stepD() } } }
        func stepB2() { tick("b2", stale: false) { r in say("REVIEW failedkeep b2 page=" + (r == nil ? "failed k7=\(k7Shown())" : "ready")); stepC() } }
        func stepB1() { rules([r1]); tick("b1", stale: true) { r in say("REVIEW failedkeep b1 page=" + (r == nil ? "failed k7=\(k7Shown())" : "ready")); stepB2() } }
        func stepA() {
            rules([]); vLastReviewFailure = nil
            c.openReview(B)
            settle("a") { r in
                guard let r else { say("REVIEW failedkeep a page=failed"); end(); return }
                guard r.items.count >= 2 else { say("REVIEW failedkeep a items=\(r.items.count)"); end(); return }
                self.c.reviewDecideAt(1, .approve)                 // saved: the file holds it
                let fd = Darwin.open(self.c.reviewStore.dir + "/review.lock", O_RDWR)
                guard fd >= 0, flock(fd, LOCK_EX | LOCK_NB) == 0 else {
                    if fd >= 0 { Darwin.close(fd) }; say("REVIEW failedkeep a lock=unavailable"); end(); return
                }
                lockFd = fd
                self.c.reviewDecideAt(0, .approve)                 // refused: K7, in memory only (unsavedSet)
                self.c.reviewDecideAt(1, .approve)                 // its removal refused: the file still holds it (unsavedUndo)
                say("REVIEW failedkeep a " + state(r)); stepB1()
            }
        }
        let t0 = Date()
        func waitList() {
            guard p.changesAt != .distantPast else {
                if Date().timeIntervalSince(t0) > 20 { say("REVIEW timeout list"); done() } else { after(0.1, waitList) }
                return
            }
            guard p.changes.contains(where: { $0.id == B }) else { say("REVIEW missing \(B)"); done(); return }
            stepA()
        }
        waitList()
    }
}

/// Tests only (REVIEW_G1_FAIL): G1 behaves as timed out.
nonisolated(unsafe) var vForceG1Failure = false

/// The work tree of a git dir that G1 lists as a checkout (a submodule's main checkout: its git dir is
/// <top>/.git/modules/<s> and core.worktree names the folder). nil when `dir` is a work tree already, or git gives none.
func vWorkTreeOfGitDir(_ dir: String) -> String? {
    let fm = FileManager.default
    guard !fm.fileExists(atPath: dir + "/.git"), fm.fileExists(atPath: dir + "/HEAD"), fm.fileExists(atPath: dir + "/objects") else { return nil }
    let g = gitRead(["rev-parse", "--show-toplevel"], in: dir)
    let t = g.text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard g.ok, !t.isEmpty, let real = realpathStr(t), real != dir else { return nil }
    return real
}

/// 4.2 1: when G1 fails, the round is a failure: the previous round's list is used as it is; with none (the first
/// listing), O alone, which is M only when G27 and G28 resolve to the same real path (else there is no M).
func vListCheckoutsEx(_ r: String, previous: [VCheckout]?) -> (list: [VCheckout], failure: String?, failureLong: String?) {
    let main = realpathStr(r) ?? r
    var args = ["worktree", "list", "--porcelain", "-z"]
    var g = gitRead(args, in: r, maxBytes: 1 << 20)
    var sep: UInt8 = 0
    if !g.ok && g.out.isEmpty {                       // a git that does not know -z
        args = ["worktree", "list", "--porcelain"]; g = gitRead(args, in: r, maxBytes: 1 << 20); sep = 10
    }
    if vForceG1Failure { g = GitOut(status: -2, out: Data()) }        // a test's stand-in for a G1 that timed out
    guard g.ok else {
        let failure = gitFailText(g, args)
        let failureLong = gitFailText(g, args, long: true)
        if let previous { return (previous, failure, failureLong) }
        let head = gitRead(["rev-parse", "--verify", "-q", "HEAD^{commit}"], in: r).text.trimmingCharacters(in: .whitespacesAndNewlines)
        let br = gitRead(["symbolic-ref", "--short", "-q", "HEAD"], in: r).text.trimmingCharacters(in: .whitespacesAndNewlines)
        // G27 / G28: the git dir and the common dir; the same real path means this checkout is the main one
        let g27 = gitRead(["rev-parse", "--absolute-git-dir"], in: r), g28 = gitRead(["rev-parse", "--git-common-dir"], in: r)
        var isMain = false
        if g27.ok, g28.ok {
            let a = g27.text.trimmingCharacters(in: .whitespacesAndNewlines)
            var c = g28.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !c.hasPrefix("/") { c = r + "/" + c }
            if let ra = realpathStr(a), let rc = realpathStr(c), ra == rc { isMain = true }
        }
        return ([VCheckout(path: main, head: head, branch: br.isEmpty ? nil : br, isMain: isMain, key: ".", shownKey: ".")], failure, failureLong)
    }
    var recs: [[String]] = [], cur: [String] = []
    for el in g.out.split(separator: sep, omittingEmptySubsequences: false).map({ String(decoding: $0, as: UTF8.self) }) {
        if el.isEmpty { if !cur.isEmpty { recs.append(cur); cur = [] } } else { cur.append(el) }
    }
    if !cur.isEmpty { recs.append(cur) }
    // 3: the first record is M unless it is bare; a bare first record means there is no M, and the keys are
    // relative to the bare repository's path. No main checkout is made up; a path is listed once.
    var out: [VCheckout] = []
    var keyRoot = main
    var linked = 0
    for (i, rec) in recs.enumerated() {
        guard let wl = rec.first(where: { $0.hasPrefix("worktree ") }) else { continue }
        let raw = String(wl.dropFirst(9))
        if i == 0, rec.contains("bare") { keyRoot = realpathStr(raw) ?? raw; continue }
        if rec.contains("bare") || rec.contains(where: { $0.hasPrefix("prunable") }) { continue }
        guard let listed = realpathStr(raw) else { continue }
        // a submodule's main checkout is listed by its git dir (<top>/.git/modules/<s>), not the folder it is checked
        // out in: that folder is the git dir's work tree (core.worktree), read from git itself
        let path = i == 0 ? (vWorkTreeOfGitDir(listed) ?? listed) : listed
        guard i == 0 || FileManager.default.fileExists(atPath: path + "/.git") else { continue }   // 4.2 2: a folder with no .git is not a checkout (a locked worktree's leftover too)
        guard !out.contains(where: { $0.path == path }) else { continue }
        let head = rec.first { $0.hasPrefix("HEAD ") }.map { String($0.dropFirst(5)) } ?? ""
        let branch = rec.first { $0.hasPrefix("branch refs/heads/") }.map { String($0.dropFirst(18)) }
        if i == 0 { keyRoot = path; out.append(VCheckout(path: path, head: head, branch: branch, isMain: true, key: ".", shownKey: ".")); continue }
        // 4.2 4: 24 linked worktrees at most, O never counted nor dropped
        let isO = path == main
        if !isO { if linked >= 24 { continue }; linked += 1 }
        let k = vCheckoutKey(main: keyRoot, path: path)
        out.append(VCheckout(path: path, head: head, branch: branch, isMain: false, key: k.key, shownKey: k.shown))
    }
    return (out, nil, nil)
}

private func gLine(_ args: [String], _ dir: String, timeout: Double = 5) -> (ok: Bool, s: String) {
    let g = gitRead(args, in: dir, timeout: timeout)
    return (g.ok, g.text.trimmingCharacters(in: .whitespacesAndNewlines))
}

/// The listing, off the main thread; reads and writes nothing of Project (04 4.1).
func computeChanges(_ input: VChangesInput) -> VChangesResult {
    let t0 = Date()
    var res = VChangesResult(checkouts: [:], changes: [], info: VChangesInfo(), sig: "", sigSlow: input.sigSlowOld,
                             cache: [:], authors: [:])
    let repos = [""] + input.submodules.prefix(5)
    // 4.9 2-4: the fast signature (G4 + G25 per repository, and the open project's status) every time; the slow one
    // (G1 + G18 of the linked worktrees) when asked. Both as before: nothing else is run.
    let g4args = ["for-each-ref", "--sort=-committerdate", "--count=200",
                  "--format=%(refname:short)%00%(objectname)%00%(upstream:short)%00%(committerdate:unix)%00%(contents:subject)%00%(worktreepath)", "refs/heads"]
    var fast = Data(), slow = Data()
    var g4Of: [String: GitOut] = [:], cosOf: [String: [VCheckout]] = [:], g1Failed: [String: String] = [:]
    for repo in repos {
        let r = repo.isEmpty ? input.top : input.top + "/" + repo
        let g4 = gitRead(g4args, in: r, maxBytes: 1 << 20)
        g4Of[repo] = g4
        fast.append(g4.out)
        fast.append(gitRead(["for-each-ref", "--format=%(objectname)%00%(refname)", "refs/remotes"], in: r, maxBytes: 1 << 20).out)
        if input.takeSlow {
            let lc = vListCheckoutsEx(r, previous: input.prevCheckouts[repo])
            let cos = lc.list
            if let f = lc.failure { g1Failed[repo] = f }
            cosOf[repo] = cos
            for c in cos { slow.append(Data("\(c.path)\u{0}\(c.head)\u{0}\(c.branch ?? "")\u{0}\(c.isMain)\n".utf8)) }
            for c in cos.filter({ $0.path != (realpathStr(r) ?? r) && !$0.isMain }).prefix(12) + cos.filter({ $0.isMain && $0.path != (realpathStr(r) ?? r) }) { slow.append(gitRead(["status", "--porcelain", "-z", "--ignore-submodules=dirty"], in: c.path, maxBytes: 4 << 20, timeout: 10).out) }
        }
    }
    for k in input.mainStatus.keys.sorted() { fast.append(Data((k + "\u{0}" + String(input.mainStatus[k]!) + "\n").utf8)) }
    // 4.9 2: the untracked names (a row of only new files), and the local date (old changes turn old at midnight)
    for k in input.mainUntracked.sorted() { fast.append(Data(("?\u{0}" + k + "\n").utf8)) }
    fast.append(Data(vLocalDay(input.now).utf8))
    for k in input.mainNumstat.keys.sorted() { let v = input.mainNumstat[k]!; fast.append(Data("\(v.0),\(v.1)\n".utf8)) }
    res.sig = String(VStore.sha256Hex([UInt8](fast)).prefix(16))
    if input.takeSlow { res.sigSlow = String(VStore.sha256Hex([UInt8](slow)).prefix(16)) }
    if !input.sigOld.isEmpty && res.sig == input.sigOld && res.sigSlow == input.sigSlowOld { res.unchanged = true; return res }
    // 4.8: 20 seconds for the whole listing, checked before each repository, branch and worktree; past it, one
    // failed line and nothing more is listed
    var timedOut = false
    func overTime(_ label: String) -> Bool {
        if timedOut { return true }
        if Date().timeIntervalSince(t0) > 20 { timedOut = true; res.info.failed.append(VReviewText.failedRepo(label, VReviewText.listTimeout)); return true }
        return false
    }
    for repo in repos {
        if overTime(repo.isEmpty ? VReviewText.thisRepo : repo) { break }
        let r = repo.isEmpty ? input.top : input.top + "/" + repo
        let label = repo.isEmpty ? VReviewText.thisRepo : repo
        var cos: [VCheckout]
        if let c = cosOf[repo] { cos = c } else {
            let lc = vListCheckoutsEx(r, previous: input.prevCheckouts[repo]); cos = lc.list
            if let f = lc.failure { g1Failed[repo] = f }
        }
        if let f = g1Failed[repo] { res.info.failed.append(VReviewText.failedRepo(label, f)) }
        res.checkouts[repo] = cos
        // 1.3: O is the checkout at r; M is the repository's main checkout (none when its first record is bare).
        let oReal = realpathStr(r) ?? r
        let M = cos.first { $0.isMain }
        // 4.3 1: T (M's branch, G2 in M's path), its sha and upstream. G2 / G3 / G5 / G23 ending neither 0 nor 1 is a
        // failure of this round (4.9 4): it is listed, and the round keeps no signature
        func gTry(_ args: [String], _ dir: String) -> (ok: Bool, s: String) {
            let g = gitRead(args, in: dir)
            // G23 (T@{upstream}) ends 128 when T has no upstream: an answer; only a time-out or a cut-off fails it
            let isG23 = args.first == "rev-parse" && args.contains("--symbolic-full-name")
            let failed = isG23 ? g.status < 0 : (!g.ok && g.status != 1)
            if failed { res.info.failed.append(VReviewText.failedRepo(label, gitFailText(g, args))) }
            return (g.ok, g.text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let tArgs = ["symbolic-ref", "--short", "-q", "HEAD"]
        let T = M.map { gTry(tArgs, $0.path).s } ?? ""
        let g4 = g4Of[repo]!
        guard g4.ok else { res.info.failed.append(VReviewText.failedRepo(label, gitFailText(g4, g4args))); continue }
        var rows: [VBranchRow] = []
        for line in g4.text.split(separator: "\n") {
            let f = line.split(separator: "\0", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 6 else { continue }
            rows.append(VBranchRow(name: f[0], sha: f[1], upstream: f[2], time: Date(timeIntervalSince1970: Double(f[3]) ?? 0), subject: f[4], worktree: f[5]))
        }
        if rows.count >= 200 { res.info.branchesTruncated = true }
        var tSha = "", U = ""
        if !T.isEmpty {
            if let row = rows.first(where: { $0.name == T }) { tSha = row.sha; U = row.upstream }
            else {
                tSha = gTry(["rev-parse", "--verify", "-q", "refs/heads/\(T)^{commit}"], r).s
                U = gTry(["rev-parse", "--abbrev-ref", "--symbolic-full-name", "\(T)@{upstream}"], r).s
            }
        }
        // 4.3 2-3: the candidates
        var cands: [(kind: VBase.Kind, name: String, sha: String)] = []
        if !T.isEmpty && !tSha.isEmpty { cands.append((.mainBranch, T, tSha)) }
        var uSha = ""
        if !U.isEmpty { uSha = gTry(["rev-parse", "--verify", "-q", "\(U)^{commit}"], r).s; if !uSha.isEmpty { cands.append((.upstream, U, uSha)) } }
        let oh = gTry(["symbolic-ref", "-q", "refs/remotes/origin/HEAD"], r).s
        if oh.hasPrefix("refs/remotes/origin/") {
            let name = "origin/" + oh.dropFirst("refs/remotes/origin/".count)
            let sha = gTry(["rev-parse", "--verify", "-q", "\(name)^{commit}"], r).s
            if !sha.isEmpty { cands.append((.originHead, name, sha)) }
        }
        var seen = Set<String>()
        cands = cands.filter { seen.insert($0.sha).inserted }
        let mainCo = M
        func checkoutFor(_ wt: String) -> VCheckout? {
            guard !wt.isEmpty, let real = realpathStr(wt) else { return nil }
            return cos.first { $0.path == real }
        }
        let now = input.now
        if cands.isEmpty { res.info.noBase.append(repo) }
        else {
            // 4.4 3: branches no candidate has merged
            var notMerged: Set<String>? = nil
            for c in cands {
                let g = gitRead(["for-each-ref", "--no-merged", c.sha, "--format=%(refname:short)", "refs/heads"], in: r, maxBytes: 1 << 20)
                guard g.ok else { continue }
                let s = Set(g.text.split(separator: "\n").map(String.init))
                notMerged = notMerged.map { $0.intersection(s) } ?? s
            }
            let todo = rows.filter { $0.name != T && (notMerged?.contains($0.name) ?? true) }
            res.info.skipped += max(0, todo.count - 40)
            for row in todo.prefix(40) {
                if overTime(label) { break }
                let ck = repo + "|" + row.name
                let sig = row.sha + "|" + cands.map { "\($0.name)=\($0.sha)" }.joined(separator: "|")
                var result: VChangeCached.Result
                if let hit = input.cache[ck], hit.sig == sig { result = hit.result }
                else {
                    // 4.3 5-9: the base. A git failure (G7 neither 0 nor 1, G8 failing) is not read as "no change":
                    // the branch goes to failed and nothing is cached for it (4.3, the last paragraph).
                    var tried: [(name: String, ahead: Int?)] = []
                    var best: (c: (kind: VBase.Kind, name: String, sha: String), mb: String, n: Int)?
                    var failure: String?
                    for c in cands {
                        let mbArgs = ["merge-base", c.sha, row.sha]
                        let g7 = gitRead(mbArgs, in: r)
                        if !g7.ok && g7.status != 1 { failure = gitFailText(g7, mbArgs); break }
                        let mb = g7.text.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard mb.count == 40 else { tried.append((c.name, nil)); continue }
                        let rlArgs = ["rev-list", "--count", "\(mb)..\(row.sha)"]
                        let g8 = gitRead(rlArgs, in: r)
                        guard g8.ok, let n = Int(g8.text.trimmingCharacters(in: .whitespacesAndNewlines)) else { failure = gitFailText(g8, rlArgs); break }
                        tried.append((c.name, n))
                        if best == nil || n < best!.n { best = (c, mb, n) }
                    }
                    if let failure { res.info.failed.append(VReviewText.failedRepo(label, row.name + ": " + failure)); continue }
                    if let b = best {
                        if b.n == 0 { result = .merged }
                        else {
                            // 4.5: landed when every commit has its patch on the base already
                            let g9 = gitRead(["cherry", b.c.sha, row.sha], in: r, maxBytes: 256 << 10, timeout: 2)
                            let lines = g9.text.split(separator: "\n")
                            if g9.ok && !lines.isEmpty && !lines.contains(where: { $0.hasPrefix("+ ") }) { result = .landed }
                            else { result = .change(base: VBase(kind: b.c.kind, name: b.c.name, sha: b.c.sha, tried: tried), before: b.mb, ahead: b.n) }
                        }
                    } else { result = .unrelated }
                }
                res.cache[ck] = VChangeCached(sig: sig, result: result)
                switch result {
                case .unrelated: res.info.unrelated += 1
                case .landed: res.info.landed += 1
                case .merged: break
                case .change(let base, let before, let ahead):
                    res.changes.append(VChange(id: "b|\(repo)|\(row.name)", kind: .branch, repo: repo, dir: r, branch: row.name, target: T,
                                               checkout: checkoutFor(row.worktree), base: base, before: before, tip: row.sha, ahead: ahead,
                                               subject: row.subject, tipTime: row.time, fileCount: -1, untracked: 0, plus: 0, minus: 0,
                                               old: row.time < now.addingTimeInterval(-14 * 86400)))
                }
            }
        }
        if overTime(label) { break }                    // git N8: the limit holds before the unpushed step too
        // 4.7: unpushed commits on T
        if !T.isEmpty, !tSha.isEmpty, !U.isEmpty, !uSha.isEmpty {
            let ck = repo + "|" + T, sig = tSha + "|U=" + uSha
            var made: (before: String, n: Int)?
            var landed = false
            var failedUnpushed = false
            if let hit = input.cache[ck], hit.sig == sig {
                if case .change(_, let b, let n) = hit.result { made = (b, n) } else if case .landed = hit.result { landed = true }
            } else {
                let mbArgs = ["merge-base", uSha, tSha]
                let g7 = gitRead(mbArgs, in: r)
                let mb = g7.text.trimmingCharacters(in: .whitespacesAndNewlines)
                let rlArgs = ["rev-list", "--count", "\(mb)..\(tSha)"]
                let g8 = mb.count == 40 ? gitRead(rlArgs, in: r) : nil
                if (!g7.ok && g7.status != 1) || (g8.map { !$0.ok } ?? false) {
                    res.info.failed.append(VReviewText.failedRepo(label, T + ": " + (g8.map { gitFailText($0, rlArgs) } ?? gitFailText(g7, mbArgs))))
                    failedUnpushed = true
                } else if mb.count == 40, let g8, let n = Int(g8.text.trimmingCharacters(in: .whitespacesAndNewlines)), n > 0 {
                    let g9 = gitRead(["cherry", uSha, tSha], in: r, maxBytes: 256 << 10, timeout: 2)
                    let lines = g9.text.split(separator: "\n")
                    if g9.ok && !lines.isEmpty && !lines.contains(where: { $0.hasPrefix("+ ") }) { landed = true }
                    else { made = (mb, n) }
                }
            }
            let ub = VBase(kind: .upstream, name: U, sha: uSha, tried: [])
            if landed { res.info.landed += 1; res.cache[ck] = VChangeCached(sig: sig, result: .landed) }
            else if let m = made {
                res.cache[ck] = VChangeCached(sig: sig, result: .change(base: ub, before: m.before, ahead: m.n))
                var subject = "", time = Date.distantPast
                if let row = rows.first(where: { $0.name == T }) { subject = row.subject; time = row.time }
                else {
                    // 4.7 4: G10's first record (the table's form)
                    if let c = vLogRange(r, m.before, tSha).commits.first { time = c.committed; subject = c.subject }
                }
                res.changes.append(VChange(id: "u|\(repo)|\(T)", kind: .unpushed, repo: repo, dir: r, branch: T, target: T, checkout: mainCo,
                                           base: ub, before: m.before, tip: tSha, ahead: m.n, subject: subject, tipTime: time,
                                           fileCount: -1, untracked: 0, plus: 0, minus: 0, old: false))
            } else if !failedUnpushed { res.cache[ck] = VChangeCached(sig: sig, result: .merged) }
        }
        // 4.6: uncommitted changes (the main checkout and 12 linked worktrees)
        // 4.6: O and M always; 12 other linked worktrees at most
        let oPath = realpathStr(r) ?? r
        let fixedCos = cos.filter { $0.isMain || $0.path == oPath }
        for c in fixedCos + cos.filter({ !$0.isMain && $0.path != oPath }).prefix(12) {
            if overTime(label) { break }
            var t = 0, u = 0, plus = 0, minus = 0
            if repo.isEmpty && c.path == oReal {     // 4.6 1: the top repository's O, from the open project's status
                let subs = input.submodules.map { $0 + "/" }
                func inSub(_ p: String) -> Bool { subs.contains { p.hasPrefix($0) } || input.submodules.contains(p) }
                t = input.mainStatus.keys.filter { !inSub($0) && input.mainStatus[$0] != "?" }.count
                u = input.mainUntracked.filter { !inSub($0) }.count
                for (k, v) in input.mainNumstat where !inSub(k) { plus += v.0; minus += v.1 }
            } else {
                let g = gitRead(["status", "--porcelain", "-z", "--ignore-submodules=dirty"], in: c.path, maxBytes: 4 << 20, timeout: 10)
                guard g.ok else { continue }
                var skipNext = false
                for el in g.out.split(separator: 0) {
                    if skipNext { skipNext = false; continue }
                    let e = String(decoding: el, as: UTF8.self)
                    guard e.count > 3 else { continue }
                    if e.hasPrefix("??") { u += 1 } else { t += 1 }
                    if e.first == "R" || e.first == "C" { skipNext = true }      // the source path follows
                }
                if t > 0 {
                    let n = gitRead(["diff", "--no-renames", "--numstat", "-z", "HEAD"], in: c.path, maxBytes: 4 << 20, timeout: 10)
                    if n.ok { for (a, d) in vNumstat(n.out).values { plus += a; minus += d } }
                }
            }
            guard t + u > 0 else { continue }
            res.changes.append(VChange(id: "w|\(repo)|\(c.key)", kind: .uncommitted, repo: repo, dir: c.path, branch: c.branch, target: T,
                                       checkout: c, base: nil, before: c.head, tip: c.head, ahead: 0, subject: "", tipTime: .distantPast,
                                       fileCount: t, untracked: u, plus: plus, minus: minus, old: false))
        }
    }
    // every change carries M's path (V4 merges there; 05 1.1)
    for i in res.changes.indices { res.changes[i].mainDir = res.checkouts[res.changes[i].repo]?.first { $0.isMain }?.path }
    // 5.3 1-3 for each change, within 3 seconds
    let ta = Date()
    for ch in res.changes {
        if let hit = input.authors[ch.id], hit.tip == ch.tip { res.authors[ch.id] = hit; continue }
        guard !timedOut, Date().timeIntervalSince(ta) < 3 else { break }
        // 5.3 4 in the listing too, for O's uncommitted change: its files are the open project's status (no git)
        // 5.3 4 for every repository's O: its files are the open project's status (a submodule's under "s/")
        if ch.kind == .uncommitted, vIsOpenCheckout(ch.checkout, top: input.top, repo: ch.repo) {
            let subs = input.submodules.map { $0 + "/" }
            let files = Set(input.mainStatus.filter { k, v in
                v != "?" && (ch.repo.isEmpty ? !subs.contains { k.hasPrefix($0) } : k.hasPrefix(ch.repo + "/"))
            }.keys)
            res.authors[ch.id] = (ch.tip, resolveAuthor(ch, top: input.top, files: files, ai: input.ai, sessions: input.sessions, upTo: 4))
            continue
        }
        res.authors[ch.id] = (ch.tip, resolveAuthor(ch, top: input.top, files: nil, ai: input.ai, sessions: input.sessions, upTo: 3))
    }
    res.changes = vSortChanges(res.changes)
    return res
}

/// G12 / G19 output: path -> (added, deleted); binaries count 0.
func vNumstat(_ d: Data) -> [String: (Int, Int)] {
    var out: [String: (Int, Int)] = [:]
    for rec in d.split(separator: 0) {
        let f = String(decoding: rec, as: UTF8.self).split(separator: "\t", maxSplits: 2).map(String.init)
        guard f.count == 3 else { continue }
        out[f[2]] = (Int(f[0]) ?? 0, Int(f[1]) ?? 0)
    }
    return out
}

/// 04 6.3 1-3 and 5: branches (new first), unpushed commits, uncommitted changes, then branches older than 14 days.
func vSortChanges(_ cs: [VChange]) -> [VChange] {
    let branches = cs.filter { $0.kind == .branch }
    func newer(_ a: VChange, _ b: VChange) -> Bool { a.tipTime != b.tipTime ? a.tipTime > b.tipTime : a.id < b.id }
    let fresh = branches.filter { !$0.old }.sorted(by: newer)
    let unpushed = cs.filter { $0.kind == .unpushed }.sorted { $0.repo < $1.repo }
    let uncommitted = cs.filter { $0.kind == .uncommitted }.sorted { a, b in
        let am = a.repo.isEmpty && a.checkout?.isMain == true, bm = b.repo.isEmpty && b.checkout?.isMain == true
        if am != bm { return am }
        return a.repo != b.repo ? a.repo < b.repo : (a.checkout?.key ?? "") < (b.checkout?.key ?? "")
    }
    return fresh + unpushed + uncommitted + branches.filter { $0.old }.sorted(by: newer)
}

/// One G10 commit.
struct VLogCommit { let sha: String; let committed: Date; let authored: Date; let subject: String; let coAuthors: [String]; let sessions: [String] }

/// G10 in the change's repository: the commits before..tip, newest first (200 at most).
func vChangeLog(_ ch: VChange) -> (ok: Bool, commits: [VLogCommit]) {
    guard ch.kind != .uncommitted else { return (true, []) }
    return vLogRange(ch.dir, ch.before, ch.tip)
}

/// G10 over before..tip (the newest first).
func vLogRange(_ dir: String, _ before: String, _ tip: String) -> (ok: Bool, commits: [VLogCommit]) {
    let args = ["log", "--no-merges", "-n", "200",
                "--format=%x01%H%x02%ct%x02%at%x02%s%x02%(trailers:key=Co-Authored-By,valueonly,separator=%x1f)%x02%(trailers:key=Claude-Session,valueonly,separator=%x1f)",
                "\(before)..\(tip)"]
    let g = gitRead(args, in: dir, maxBytes: 1 << 20)
    guard g.ok else { return (false, []) }
    var out: [VLogCommit] = []
    for rec in g.text.split(separator: "\u{1}") {
        let f = rec.split(separator: "\u{2}", omittingEmptySubsequences: false).map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
        guard f.count >= 6 else { continue }
        func list(_ s: String) -> [String] { s.split(separator: "\u{1f}").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }
        out.append(VLogCommit(sha: f[0], committed: Date(timeIntervalSince1970: Double(f[1]) ?? 0), authored: Date(timeIntervalSince1970: Double(f[2]) ?? 0),
                              subject: f[3], coAuthors: list(f[4]), sessions: list(f[5])))
    }
    return (true, out)
}

/// 04 5.3 1.2: the transcript (UUID) whose head or tail has "bridgeSessionId":"<id>"; 30 days, 400 files, 1.5 s.
func findBridgeSession(_ id: String, dirs: [String]) -> String? {
    let t0 = Date()
    let needle = Array("\"bridgeSessionId\":\"\(id)\"".utf8)
    let fm = FileManager.default
    var files: [(String, Date)] = []
    for d in dirs {
        for e in (try? fm.contentsOfDirectory(atPath: d)) ?? [] where e.hasSuffix(".jsonl") {
            let p = d + "/" + e
            var st = stat()
            guard stat(p, &st) == 0 else { continue }
            let m = Date(timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec))
            if m >= Date().addingTimeInterval(-30 * 86400) { files.append((p, m)) }
        }
    }
    files.sort { $0.1 > $1.1 }
    let LIM = 64 * 1024
    let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: LIM)
    defer { buf.deallocate() }
    for (p, _) in files.prefix(400) {
        if Date().timeIntervalSince(t0) > 1.5 { return nil }
        let fd = open(p, O_RDONLY)
        guard fd >= 0 else { continue }
        defer { close(fd) }
        let size = Int(lseek(fd, 0, SEEK_END))
        for off in Set([0, max(0, size - LIM)]) {
            let n = pread(fd, buf, min(LIM, size), off_t(off))
            if n > 0, memmem(buf, n, needle, needle.count) != nil {
                return ((p as NSString).lastPathComponent as NSString).deletingPathExtension
            }
        }
    }
    return nil
}

/// 04 5.3: who made the change. `upTo` 3 when listing (steps 1-3), 5 when building the page.
func resolveAuthor(_ ch: VChange, top: String, files: Set<String>?, ai: AIChanges?, sessions: [VizSession], upTo: Int = 5,
                   log: [VLogCommit]? = nil, firstAuthored: Date? = nil) -> VAuthor {
    var a = VAuthor()
    let commits = log ?? vChangeLog(ch).commits
    // the existing test of an AI commit (Project.loadAI): a co-author naming claude (any case) or a Claude-Session trailer
    a.isAI = commits.contains { c in !c.sessions.isEmpty || c.coAuthors.contains { $0.lowercased().contains("claude") || $0.lowercased().contains("noreply@anthropic.com") } }
    func finish(_ sid: String, _ via: VAuthor.Via) -> VAuthor {
        a.sessionId = sid; a.via = via
        a.title = ai?.authorTitles[sid] ?? ai?.sessionTitles[sid] ?? sessions.first { $0.id == sid }?.title
        a.transcript = ai?.sessionPaths[sid]
        return a
    }
    // 1: the Claude-Session trailer
    if ch.kind != .uncommitted {
        var count: [String: Int] = [:], order: [String] = []
        for c in commits {
            for v in c.sessions {
                guard let r = v.range(of: "session_", options: .backwards) else { continue }
                let id = "cse_" + v[r.upperBound...]
                if count[id] == nil { order.append(id) }
                count[id, default: 0] += 1
            }
        }
        if let best = order.max(by: { (count[$0] ?? 0) < (count[$1] ?? 0) || ((count[$0] ?? 0) == (count[$1] ?? 0) && order.firstIndex(of: $0)! > order.firstIndex(of: $1)!) }) {
            a.isAI = true
            if let u = ai?.bridgeSessions[best] { return finish(u, .trailer) }
            if let u = findBridgeSession(best, dirs: ai?.transcriptDirs ?? []) {
                let r = finish(u, .trailer)
                if r.transcript == nil, let d = ai?.transcriptDirs.first(where: { FileManager.default.fileExists(atPath: $0 + "/" + u + ".jsonl") }) {
                    var r2 = r; r2.transcript = d + "/" + u + ".jsonl"; return r2
                }
                return r
            }
        }
    }
    // 2: a sub-agent's worktree
    if let wts = ai?.agentWorktrees {
        let co = ch.checkout?.path
        if let w = wts.first(where: { (ch.branch != nil && $0.branch == ch.branch) || (co != nil && realpathStr($0.path) == co) }) {
            a.isAI = true
            return finish(w.session, .agent)
        }
    }
    var cands: [(String, Int, Date)] = []
    // 3: edits in the change's worktree
    if upTo >= 3, let co = ch.checkout, !vIsOpenCheckout(co, top: top, repo: ch.repo), let touch = ai?.touch {     // 3: a checkout other than O
        cands = touch.compactMap { s, t in (t.places[co.path] ?? 0) > 0 ? (s, t.places[co.path]!, t.last) : nil }
        if let best = cands.max(by: { $0.1 != $1.1 ? $0.1 < $1.1 : $0.2 < $1.2 }) {
            a.isAI = true
            a.candidates = cands.sorted { $0.1 > $1.1 }.prefix(5).map { $0.0 }
            return finish(best.0, .worktree)
        }
    }
    // 4: edits of the change's files
    if upTo >= 4, let files, let touch = ai?.touch {
        let firstAt = firstAuthored ?? commits.last?.authored     // 5.3 4: the FIRST commit (G22 past 200)
        cands = touch.compactMap { s, t in
            if let f = firstAt, t.last < f.addingTimeInterval(-86400) { return nil }
            let n = files.reduce(0) { $0 + (t.rels[$1] ?? 0) }
            return n > 0 ? (s, n, t.last) : nil
        }
        a.candidates = cands.sorted { $0.1 > $1.1 }.prefix(5).map { $0.0 }
        if let best = cands.max(by: { $0.1 != $1.1 ? $0.1 < $1.1 : $0.2 < $1.2 }) {
            a.isAI = true
            return finish(best.0, .files)
        }
    }
    return a
}

/// The words of the change review (Japanese lives here and in the other text tables).
enum VReviewText {
    static let thisRepo = "このリポジトリ"
    static func failedRepo(_ repo: String, _ text: String) -> String { "\(repo): \(text)" }
    static let listTimeout = "時間切れ（列挙）"
    // 5.1, 6.2
    static func unpushedTitle(_ t: String) -> String { "未プッシュのコミット（\(t)）" }
    static let uncommittedTitle = "未コミットの変更"
    static func branchLine(_ b: String, _ n: Int, _ base: String) -> String { "\(b) · \(n) コミット · ベース \(base)" }
    static func unpushedLine(_ t: String, _ n: Int, _ u: String) -> String { "\(t) · \(n) コミット · 上流 \(u)" }
    /// 6.2: t tracked files changed, u untracked; t = 0 never says "0 ファイル"
    static func uncommittedLine(_ lead: String, _ b: String, _ t: Int, _ u: Int) -> String {
        let n = t == 0 ? "未追跡 \(u) ファイル" : (u == 0 ? "\(t) ファイル" : "\(t) ファイル · 未追跡 \(u)")
        return "\(lead) · \(b) · \(n)"
    }
    static let mainCheckout = "メインのチェックアウト"
    static let detached = "HEAD（ブランチなし）"
    static let chipWorktree = "worktree", chipUnpushed = "未プッシュ", chipUncommitted = "未コミット"
    static let allDecided = "判断済み"
    static func storedDecisions(_ n: Int) -> String { "判断 \(n)" }
    static let newMark = "新"
    static let sectionTitle = "レビュー待ちの変更 "
    static let countSuffix = " 件"
    static func more(_ n: Int) -> String { "ほか \(n) 件" }
    static func oldGroup(_ n: Int) -> String { "14 日より前のブランチ \(n) 件" }
    static let loading = "読み込み中…"
    static let noChanges = "レビュー待ちの変更はありません"
    static func landed(_ n: Int) -> String { "取り込み済みとみられるブランチ \(n) 件は出していません" }
    static func skipped(_ n: Int) -> String { "ほか \(n) 本は調べていません（古い順に省略）" }
    static let truncated = "ブランチが 200 を超えるため、新しい 200 本だけを調べました"
    static func noBase(_ r: String) -> String { "ベースが決まりません（\(r): メインのチェックアウトがブランチ上になく、origin/HEAD も無い）" }
    static func gitFailed(_ f: String) -> String { "git が応答しません（\(f)）" }
    // 2, 7.3
    static let categoryLabels = ["テストなし・失敗", "検証対象からの除外", "検証なしの実装", "期待結果の変更", "テストが効いていない（既存）", "分岐の追加"]
    static let unreadableBig = "読めない（8 MB を超えるか、テキストでない）"
    static let unreadableJSON = "JSON として読めない"
    static let beforeMark = "（変更前）"
    static let alsoNone = "なし"
    static let unreadableObject = "オブジェクトではない"
    static let missingFile = "ファイルがない"
    static func subUnreadable(_ rel: String, _ why: String) -> String { "\(rel): \(why)" }
    static func appWideScreen(_ file: String) -> String { "アプリ全体（\(file)）" }
    static let blockNoChange = "変更が見つからない"
    static func blockSpec(_ rel: String) -> String { "spec を読めない: \(rel)" }
    static let blockFiles = "変更ファイルが 20,000 を超える"
    static let blockScreens = "触れた画面が 40 を超える"
    static let blockItems = "項目が 300 を超える"
    static func blockTime(_ step: String) -> String { "時間切れ（\(step)）" }
    static let stepSpecs = "spec の読み取り", stepModels = "モデルの組み立て", stepCode = "コードの対応", stepItems = "項目の組み立て", stepRest = "影響がない部品"
    // 8.3 L3 notices
    static func kGone(_ t: String) -> String { "この変更はもう一覧にない（ブランチが消えたか、取り込まれた）。表示は \(t) の時点のもの。" }
    static func kSpec(_ rel: String, _ why: String) -> String { "spec を読めない: \(rel)（\(why)）。この画面の差分は表示していない。" }
    static func kSkipped(_ n: Int) -> String { "この画面の実装ファイル \(n) 件は判定していない。" }
    static func kLayer(_ key: String, _ n: Int) -> String { "この worktree（\(key)）に未コミットの変更が \(n) ファイルある。このレビューには含まれない。" + (KeyText.fill("«item.open» で「未コミットの変更」を開く。") ?? "") }
    static func kUntracked(_ n: Int, _ names: String) -> String { "未追跡のファイル \(n) 件は読まない（git ls-files に無い）: \(names)" }
    static let kTruncFiles = "変更ファイルが多いため、先頭 20,000 件だけを読んだ。"
    static func kTruncScreens(_ n: Int) -> String { "触れた画面が 40 を超えるため、\(n) 画面は表示していない。" }
    static let kTruncScan = "記録の探索を途中で打ち切った。"
    static func kOther(_ n: Int, _ names: String) -> String { "レビュー項目にならないコードのファイル \(n) 件（どのアプリのソースにも当たらない）: \(names)。変更されたファイルの一覧で確かめる。" }
    static func andMore(_ k: Int) -> String { " ほか \(k) 件" }
    // 8.9 K2
    static func k2(_ title: String, _ parts: String) -> String { "\(title): 検証の記録が足りない — \(parts)。この部分は未計測として扱う。`jsonui-test verify run` と `jsonui-test verify mutate` を実行すると判定できる。" }
    static func k2NoModel(_ title: String) -> String { "\(title): 検証のモデルを組み立てられない。" }
    static func recMissing(_ p: String) -> String { "\(p) 記録がない" }
    static func recUnreadable(_ p: String) -> String { "\(p) 記録を読めない" }
    static func recStale(_ p: String, _ files: String) -> String { "\(p) 記録が古い（入力ファイルのハッシュが記録と違う: \(files)）" }
    static func recFilesMore(_ k: Int) -> String { " ほか \(k)" }
    static func mutMissing(_ p: String) -> String { "\(p) ミューテーションテストの記録がない" }
    static func mutUnreadable(_ p: String) -> String { "\(p) ミューテーションテストの記録を読めない" }
    static func mutStale(_ p: String) -> String { "\(p) ミューテーションテストの記録が古い" }
    static func mutCut(_ p: String) -> String { "\(p) ミューテーションテストが途中で打ち切られた" }
    // 8.3 L7
    static func restLine(_ parts: Int, _ rows: Int) -> String { "今回の変更の影響がない部品 \(parts) 件（分岐・ケース・レスポンス \(rows) 件）" }
    static let restAllVerified = "すべて検証済み"
    static let restWords = ["検証済み", "テストが効いていない", "検証対象外", "仕様にない分岐", "未計測", "テストなし・失敗"]
    static func restCount(_ w: String, _ n: Int) -> String { "\(w) \(n)" }
    static let unitBranch = "分岐", unitCase = "ケース", unitResponse = "レスポンス"
    // 8.5
    static func codeUnspec(_ n: String) -> String { "\(n)（仕様にない分岐）" }
    static func codeExcl(_ n: String, _ s: String) -> String { "\(n): \(s) の処理（検証対象外）" }
    static func codeIneffective(_ n: String) -> String { "\(n)（テストが効いていない）" }
    static func codeLines(_ p: String, _ n: Int) -> String { "\(p) \(n) 行" }
    static func codeTextTotal(_ a: Int, _ d: Int, _ total: Int, _ plats: String, existing: Int) -> String {
        existing == 0 ? "変更は +\(a) −\(d) 行。確認するのは、どのテストでも検証されていない \(total) 行だけ（\(plats) の合計）。"
                      : "変更は +\(a) −\(d) 行。確認するのは、どのテストでも検証されていない \(total) 行だけ（\(plats) の合計。変更していない既存のコード \(existing) 行を含む）。"
    }
    static func codeTextNone(_ a: Int, _ d: Int, _ plats: String) -> String { "変更は +\(a) −\(d) 行。記録の範囲では、どのテストでも検証されていない行は見つからない（\(plats)）。" }
    static func codeTextUnmeasured(_ a: Int, _ d: Int) -> String { "変更は +\(a) −\(d) 行。実行されなかった分岐とミューテーションテストの結果は未計測（最新の記録がない）。" }
    static func codeTextAlso(_ plats: String) -> String { "未計測: \(plats)。" }
    // 5.4
    static let reqNoSession = "作成したセッションが分からない"
    static let reqNoTime = "基準の時刻が分からない"
    static let reqNoTranscript = "トランスクリプトがない"
    static let reqTooFar = "トランスクリプトの末尾から 32 MB を読んだが、見つからない"
    static let reqNoneBeforeCommit = "最初のコミットより前の指示がない"
    static let reqNoneBeforeEdit = "最初の編集より前の指示がない"
    static let agentMark = "Message from another agent (not a user instruction)."
    // 8.3 the page
    static func tabTitle(_ t: String) -> String { "レビュー " + (t.count > 24 ? String(t.prefix(24)) + "…" : t) }
    static let pageSection = "変更のレビュー"
    static let notFound = "この変更は見つかりません（ブランチが消えたか、取り込まれました）。"
    static let noCommit = "このチェックアウトにはまだコミットがありません。最初のコミットの後に、変更のページを開けます。"
    /// 10.1: under a failed page's reason: the tab is read again by itself (the seconds left are not shown)
    static let failedLater = "しばらくしてから自動で読み直します。"
    static func madeBy(_ who: String, _ at: String?) -> String { at.map { "作成: \(who)（\($0)）" } ?? "作成: \(who)" }
    static func aiAgentNamed(_ t: String) -> String { "AI エージェント「\(t)」" }
    static let aiAgent = "AI エージェント", unknownAuthor = "不明"
    static func codeLinesMeta(_ a: Int, _ d: Int, _ by: String) -> String { "コード +\(a) −\(d) 行（\(by)）" }
    static func specLinesMeta(_ a: Int, _ d: Int) -> String { "spec +\(a) −\(d) 行" }
    static func itemsMeta(_ n: Int) -> String { "レビュー項目 \(n) 件" }
    static func itemsMetaOver(_ o: Int) -> String { "レビュー項目 300 件（ほか \(o) 件は表示していない）" }
    static func meta2Branch(_ b: String, _ n: Int, _ base: String, _ bf: String, _ tip: String) -> String { "ブランチ \(b) · \(n) コミット · ベース: \(base)（分かれた所 \(bf)）· 先端 \(tip)" }
    static func meta2Cands(_ s: String) -> String { " · 候補: \(s)" }
    static func meta2Unpushed(_ t: String, _ n: Int, _ u: String, _ bf: String, _ tip: String) -> String { "\(t) · \(n) コミット · 上流: \(u)（分かれた所 \(bf)）· 先端 \(tip)" }
    static func meta2Uncommitted(_ lead: String, _ b: String, _ head: String, _ n: Int) -> String { "\(lead) · \(b) · HEAD \(head) · \(n) ファイル" }
    static func meta2Rebuilt(_ t: String, _ a: Int, _ b: Int, _ lost: Int) -> String { " · 更新 \(t)（項目 \(a) → \(b)、無効になった判断 \(lost) 件）" }
    static let requestHead = "依頼内容"
    static let requestKinds: [String: String] = ["human": "人が打ったプロンプト", "vizPage": "viz のページからのプロンプト", "agent": "ほかのエージェントからのメッセージ"]
    static func requestMissing(_ m: String) -> String { "依頼内容は見つからない（\(m)）" }
    static func requestMore(_ n: Int) -> String { "ほか \(n) 文字" + (KeyText.fill("（«item.fold» で開く）") ?? "") }
    static var requestFold: String { "畳む" + KeyText.paren(KeyText.k(.itemFold)) }
    static func requestCut(_ n: Int) -> String { "… 以下 \(n) 文字を省略（全文はトランスクリプトにある）" }
    static let itemsTitle = "レビュー項目"
    static let itemsLead = "リスクの高い順に表示。レビューでは、変更後の仕様が正しいかどうかを判断する。"
    static let noItems = "レビュー項目はない。"
    static let noScreens = "この変更は、JsonUI の画面に関係するファイルを含まない。"
    static let beforeHead = "変更前", afterHead = "変更後", contentHead = "内容"
    static func decided(_ b: String) -> String { "判断: \(b)" }
    static let showOnBoard = "構成図での位置を表示"
    static let openList = "一覧を開く", closeList = "一覧を閉じる"
    static let codeTitle = "確認が必要なコード"
    static func filesTitle(_ n: Int, open: Bool) -> String { (open ? "▾ " : "▸ ") + "変更されたファイル \(n) 件" }
    static func filesMore(_ n: Int) -> String { "ほか \(n) 件" }
    static let statusTitle = "レビュー状況"
    static func doneOf(_ d: Int, _ n: Int) -> String { "判断済み \(d) / \(n) 件" }
    static func statusLead(_ n: Int) -> String { "\(n) 件すべて判断すると次へ進める。差し戻しや依頼が 1 件もなければマージ、1 件でもあれば AI エージェントに修正を指示する。「保留」は判断済みに数える。" }
    static func unmeasuredRows(_ k: Int) -> String { "未計測の分岐・ケース \(k) 件。" }
    static func blockedBy(_ s: String) -> String { "進めない理由: \(s)" }
    static let reviewOnly = "マージのボタンは無い（未プッシュのコミット）"
    static let roleNames = ["spec", "texts", "app contracts spec", "レイアウト", "画面テスト", "生成テスト", "ハーネス", "単体テスト", "モック", "OpenAPI", "contracts baseline", "実装", "その他"]
    // 8.3 button words by rule
    static func buttons(_ rule: String) -> (a: String, d: String, u: String) {
        switch rule {
        case "B1", "B2", "B3": return ("このまま承認", "テストの追加・修正を依頼", "保留")
        case "E1", "E8": return ("除外を承認", "差し戻し（分岐を復元）", "保留")
        case "N1", "N2": return ("このまま承認", "テストの追加を依頼", "保留")
        case "N3", "N4": return ("このまま承認", "テストの実行を依頼", "保留")
        case "W1": return ("このまま承認", "テストの修正を依頼", "保留")
        default: return rule.hasPrefix("E") ? ("除外を承認", "差し戻し", "保留") : ("承認", "差し戻し", "保留")
        }
    }
    static let wNotice = "知らせ"
    static func wRequest(_ k: String) -> String { "依頼内容 · \(k)" }
    static let wRest = "影響がない部品"
    // 8.8
    static let statusLead1 = "変更のレビュー"
    static func statusItems(_ n: Int, _ d: Int) -> String { "  ·  項目 \(n)（判断済み \(d)）" }
    static var statusKeys: String {
        let l = KeyText.list([(KeyText.k(.reviewApprove), "承認"), (KeyText.k(.reviewSendBack), "差し戻し・依頼"), (KeyText.k(.reviewHold), "保留")])
        return l.isEmpty ? "" : "  ·  " + l
    }
    static let railTitle = "レビュー項目"
    // 7.10 evidence
    static func evRun(_ p: String, _ at: String, _ h: String) -> String { "記録: \(p) \(at) ハッシュ \(h)" }
    static func evUnreadable(_ p: String) -> String { "記録: \(p) 読めない" }
    static func evNone(_ p: String) -> String { "記録: \(p) なし" }
    static func evMutation(_ at: String) -> String { "・ミューテーション \(at)" }
    static let evOld = "（古い）", evPartial = "（途中まで）"
    // 8.5.3
    static func hiddenName(_ n: String) -> String { "[隠し] \(n)" }
    static let hiddenWhy = "読みません（秘密らしい名前）"
    static func cfBranch(_ b: String, _ tip: String, _ base: String, _ bf: String) -> String { "\(b) の先端 \(tip) — ベース \(base)（\(bf)）との差分。変わっていない行も出します" }
    static func cfUnpushed(_ t: String, _ tip: String, _ u: String, _ bf: String) -> String { "\(t) の先端 \(tip) — 上流 \(u)（\(bf)）との差分。変わっていない行も出します" }
    static func cfUncommitted(_ k: String, _ h: String) -> String { "\(k) の作業ツリー — HEAD（\(h)）との差分。変わっていない行も出します" }
    static let cfPretty = "整形して表示しています（差分は出しません）"
    static let cfTooBig = "差分が 16 MB を超えるので表示しません"
    static let cfUnchanged = "このファイルは今回の変更で変わっていません"
    static func cfNoFile(_ rel: String) -> String { "\(rel) — このツリーにファイルがありません" }
    static func hitsTitle(_ t: String, _ k: Int) -> String { "\(t) — \(k) 箇所" }
    static var hitsHint: String { KeyHints.bindList }
    // 8.4
    static let paneTitle = "構成図での位置"
    static func paneNote(_ cat: String) -> String { "「\(cat)」に関係する部品を太枠で表示している。" }
    static let paneNoPart = "この項目に対応する部品は、構成図にない。"
    static let paneNoScreen = "この項目は、どの画面の部品にも対応しない。"
    static func paneMore(_ n: Int) -> String { "ほか \(n)" }
    static let paneAppWide = "アプリ全体"
    static let paneLegend = "左から順に、画面 → ViewModel → UseCase・ヘルパークラス → Repository → API。各部品の下の帯は検証状態（青: 検証済み、薄い青: 呼び出し元のテストで検証、オレンジ: 要確認、灰色: 検証対象外、淡い灰色: 未計測）。"
    static func k7Newer(_ v: Int) -> String { "review.json は新しい版の形式（version \(v)）。この版では判断を保存しない。" }
    static let k7Busy = "review.json を書けない（ほかの CodeView が書き込み中）。判断はこのウィンドウの中だけにある。"
    static func k7Errno(_ e: String) -> String { "review.json を書けない（\(e)）。判断はこのウィンドウの中だけにある。" }
    // 7.10 item texts
    static func whereRow(_ part: String, _ when: String) -> String { "\(part) › \(when)" }
    static let afterUnitTest = "別のテストで検証（excludedOutcomes、by: unit）"
    static func afterExcluded(_ by: String) -> String { "検証対象外（excludedOutcomes、by: \(by)）" }
    static let afterNote = "検証対象外（note だけの行）"
    static let afterRemoved = "分岐を削除（excludedOutcomes の宣言なし）"
    static func moreExcl(_ k: Int) -> String { "（ほか \(k) 件の除外）" }
    static func reason(_ r: String) -> String { "除外理由は「\(r)」。" }
    static func quote(_ s: String) -> String { "「\(s)」" }
    static let goneRow = "この条件を検証する分岐がなくなった。"
    static func platsLine(_ p: String) -> String { "プラットフォーム: \(p)" }
    static func platsDropped(_ after: String, _ gone: String) -> String { "プラットフォーム: \(after)（\(gone) は検証対象外）" }
    static func platsAdded(_ after: String, _ added: String) -> String { "プラットフォーム: \(after)（\(added) を追加）" }
    static func expected(_ then: String) -> String { "期待結果: \(then)。" }
    static func noPlatformAfter(_ ps: String) -> String { "検証対象外（このアプリにないプラットフォーム向け: \(ps)）" }
    static func alsoLine(_ op: String, _ st: String) -> String { "alsoStatuses: \(op) \(st)" }
    static func alsoDropped(_ op: String, _ st: String, _ gone: String) -> String { "alsoStatuses: \(op) \(st)（\(gone) は検証対象外）" }
    static func alsoAdded(_ op: String, _ st: String, _ add: String) -> String { "alsoStatuses: \(op) \(st)（\(add) を追加）" }
    static func alsoAddedNote(_ op: String, _ st: String) -> String { "追加: \(op) \(st)。" }
    static func whereExcl(_ part: String, _ op: String, _ st: String) -> String { "\(part) › \(op) \(st)" }
    static func exclFrom(_ by: String, _ ps: String) -> String { "excludedOutcomes、by: \(by)（\(ps)）" }
    static func whereUnreached(_ op: String) -> String { "\(op) › unreachedOps" }
    static let afterUnreached = "検証対象外（unreachedOps）"
    static func reasonIs(_ r: String) -> String { "理由は「\(r)」。" }
    static func whereBranch(_ part: String, _ n: Int) -> String { "\(part) › 分岐 \(n)" }
    static func branchesN(_ n: Int) -> String { "分岐 \(n) 件" }
    static let removedContracts = "分岐契約を削除"
    static func moreK(_ k: Int) -> String { "ほか \(k) 件" }
    static func specCounts(_ m: Int, _ n: Int, _ k: Int) -> String { "メソッド \(m) 件・分岐 \(n) 件・ケース \(k) 件" }
    static let removedSpec = "画面の spec を削除"
    static let removedCase = "ケースを削除"
    static func whereWhole(_ t: String) -> String { "\(t) › 画面全体" }
    static func e11Note(_ n: Int, _ k: Int, _ gone: String) -> String { "metadata.platforms の変更。分岐 \(n) 件・ケース \(k) 件が \(gone) で検証されなくなる。" }
    static func a4Note(_ n: Int, _ k: Int, _ add: String) -> String { "分岐 \(n) 件・ケース \(k) 件が \(add) でも検証の対象になる。" }
    static func whereBaseline(_ spec: String) -> String { "\(spec) › contracts baseline" }
    static func baselineAfter(_ n: Int) -> String { "既知の課題として記録（contracts baseline、\(n) 件）" }
    static func whereRule(_ id: String) -> String { "アプリ全体 › apiOutcomeRules \(id)" }
    static func statuses(_ s: String) -> String { "ステータス \(s)" }
    static func ruleAfter(_ s: String, _ cases: String) -> String { "ステータス \(s) を共通処理テストで検証（verifiedBy: \(cases)）" }
    static func whereHelper(_ n: String, isNew: Bool) -> String { isNew ? "\(n)（今回追加されたヘルパークラス）" : "\(n)（ヘルパークラス）" }
    static func n1Arms(_ total: Int, _ un: Int) -> String { un == 0 ? "専用のテストがない。分岐 \(total) 件は、ほかのテストの範囲内で実行されている" : "専用のテストがない。分岐 \(total) 件のうち \(un) 件は、どのテストでも実行されない" }
    static let n1NoArms = "専用のテストがない。分岐の数は未計測"
    static let n1NoRecord = "専用のテストがない（unitContracts に宣言がない）。分岐の数は未計測"
    static func n1Per(_ s: String) -> String { "プラットフォームごと: \(s)。" }
    static func whereUnspec(_ part: String, _ c: String) -> String { "\(part) › 仕様にない分岐 \(c)" }
    static func n2After(_ c: String) -> String { "どのテストでも実行されない分岐がある（\(c)）" }
    static func n2Old(_ m: Int) -> String { "うち \(m) 件は今回の変更より前からある。" }
    static func whereOutside(_ vm: String) -> String { "\(vm)ViewModel（メソッドの外）" }
    static func n3After(_ ps: String) -> String { "実装が変更されたが、変更後の実装で成功した記録がない（\(ps)）" }
    static func n3Missing(_ p: String) -> String { "\(p): 記録がない。" }
    static func n3Unreadable(_ p: String) -> String { "\(p): 記録を読めない。" }
    static func n3Stale(_ p: String, _ k: Int) -> String { "\(p): 入力ファイルのハッシュが記録と違う（\(k) ファイル）。" }
    static let n3Run = "`jsonui-test verify run` を実行すると判定できる。"
    static let n4Added = "今回追加された実装ファイル。どの画面の部品にも対応せず、どのテストの記録にも現れない"
    static let n4Changed = "変更された実装ファイル。どの画面の部品にも対応せず、どのテストの記録にも現れない"
    static func n4Stale(_ n: Int, _ k: Int) -> String { "実装が変更されたが、変更後の実装で成功した記録がない（この実装を実行する \(n) 画面のうち \(k) 画面）" }
    static func moreScreens(_ j: Int) -> String { "ほか \(j) 画面" }
    static func whereBaselineAll(_ part: String, _ n: Int) -> String { "\(part) › baseline（全 \(n) 分岐の前提）" }
    static func whereCond(_ n: String) -> String { "条件 \(n)" }
    static func witness(_ w: String) -> String { "witness: \(w)" }
    static func condUsers(_ n: Int) -> String { "この条件を使う分岐 \(n) 件。" }
    static func w1After(_ then: String, _ ps: String) -> String { "\(then)（バグを入れても、テストが \(ps) で成功のまま）" }
    static func w1Tried(_ n: Int) -> String { "ミューテーションテストで \(n) 件のバグを入れ、この分岐のテストはどれも失敗しなかった。" }
    static let w1Same = "この分岐の spec と実装は、今回変更されていない。"
    static let w1Changed = "実装は今回変更されている。変更前に検出できていたかは分からない（変更前の記録は持たない）。"
    static let addedRow = "今回追加された分岐。"
    static let thenChangedRow = "今回、期待結果が変更された。"
    static func b2Where(_ part: String, _ st: String) -> String { "\(part) › レスポンス \(st)" }
    static func b2After(_ st: String) -> String { "定義されたレスポンス \(st) に対応する分岐がない" }
    static func b2Note(_ ps: String) -> String { "contracts coverage の結果は uncovered（\(ps)）。" }
    static let noIntent = "（intent なし）"
    static func onlyPlats(_ ps: String) -> String { "\(ps) だけ。" }
    static func otherSame(_ k: Int) -> String { "（ほか \(k) 項目は同じ）" }
    static func baselineLine(_ s: String) -> String { "baseline: \(s)" }
    // common
    static func f1(_ why: String, _ ps: String) -> String { "\(why): \(ps)。" }
    static func g1(_ st: String, _ lines: String) -> String { "実装側の \(st) の処理は残っている（\(lines)、どのテストでも実行されない）。" }
    static func lines(_ p: String, _ n: Int) -> String { "\(p) \(n) 行" }
    static func h1Removed(_ w: String) -> String { "同じメソッドに、期待結果が同じ分岐の追加がある（\(w)）。" }
    static func h1Added(_ w: String) -> String { "同じメソッドに、期待結果が同じ分岐の削除がある（\(w)）。" }
    static func k1Both(_ impl: String, _ gen: String) -> String { "この変更は spec と同時に、実装（\(impl)）と生成テスト（\(gen)）も書き換えている。テストを実装に合わせただけの可能性があるため、上の依頼内容と照らす。" }
    static func k1Impl(_ impl: String) -> String { "この変更は spec と実装（\(impl)）を書き換えている。" }
    static let k1None = "この変更は実装を書き換えていない（spec だけの変更）。"
    static func sVerified(_ ps: String) -> String { "ミューテーションテストでバグを検出できることを確認済み（\(ps)）。内容が意図どおりなら承認する。" }
    static func sIneffective(_ ps: String) -> String { "テストはあるが、バグを検出できていない（\(ps)）。" }
    static func sUnmeasured(_ why: String) -> String { "未計測: \(why)。検出と最新を判定できない。" }
    static let failedNow = "最新の実行で失敗"
    // 7.11
    static func c1(_ verb: String, _ path: String, _ st: String) -> String { "矛盾: OpenAPI の \(verb) \(path) には \(st) が定義されたまま" }
    static func c2(_ st: String, _ verb: String, _ path: String) -> String { "定義されたレスポンス \(st) に対応する分岐がなくなった（\(verb) \(path)）" }
    static func c3(_ ps: String) -> String { "生成テストが更新されていない（\(ps)）" }
}

// MARK: - Project's listing (04 4.1, 4.2, 4.9)

extension Project {
    /// 04 4.2 for every repository (the top one and the first 5 submodules). Off the main thread, before the first listing.
    /// The checkouts of the top repository and its submodules, listed on a loading thread; the caller sets
    /// p.checkouts on the main thread (as the listing's apply), where the chat reads them.
    func loadCheckouts() -> [String: [VCheckout]] {
        var out: [String: [VCheckout]] = [:]
        for repo in [""] + submodules.prefix(5) { out[repo] = vListCheckouts(repo.isEmpty ? top : top + "/" + repo) }
        return out
    }

    /// "Now" for the listing: the end of --day (Japan time) or the clock.
    static func changesNow(_ day: Date?) -> Date { day.map { $0.addingTimeInterval(86400) } ?? Date() }

    /// Copies what computeChanges needs (main thread, or the loading thread before anything else reads these).
    func changesInput(sessions: [VizSession], now: Date, takeSlow: Bool = true) -> VChangesInput {
        var i = VChangesInput(top: top, id: id, submodules: submodules, mainStatus: status, mainUntracked: untracked, mainNumstat: numstat,
                              ai: ai, sessions: sessions, cache: changeCache, authors: changeAuthors, now: now)
        i.sigSlowOld = changesSigSlow
        i.sigOld = changesSig
        i.prevCheckouts = checkouts
        i.takeSlow = takeSlow
        return i
    }

    func apply(_ r: VChangesResult, slowTaken: Bool, at: Date) {
        if slowTaken { changesSlowAt = at }
        if r.unchanged { changesAt = at; return }             // 4.9 4: nothing moved
        checkouts = r.checkouts; changes = r.changes; changesInfo = r.info
        // 4.9 4: a round that failed somewhere (failed lines, the time limit) keeps no signature: the next lists again
        let clean = r.info.failed.isEmpty
        changesSig = clean ? r.sig : ""; changesSigSlow = clean ? r.sigSlow : ""; changeCache = r.cache; changeAuthors = r.authors
        changesAt = at
    }

    /// The first listing, inside the project's first load (the loading thread).
}

// MARK: - the list section 「レビュー待ちの変更」 (04 6)

/// What rebuildNav knows about each change's review (04 6.1).
struct VListInfo {
    var built: [String: (done: Int, total: Int, plus: Int, minus: Int)] = [:]
    var stored: [String: Int] = [:]
}

enum VDot: String { case working, idle, ended, none }

/// 5.1: the row's first line (the title).
func vChangeTitle(_ ch: VChange) -> String {
    switch ch.kind {
    case .branch: return ch.subject.isEmpty ? (ch.branch ?? "") : ch.subject
    case .unpushed: return VReviewText.unpushedTitle(ch.branch ?? "")
    case .uncommitted: return VReviewText.uncommittedTitle
    }
}

/// 5.1: the row's second line (without the chips).
func vChangeLine2(_ ch: VChange) -> String {
    // 6.2: a submodule's change starts with its repository (the top and a submodule can have the same line)
    let lead = ch.repo.isEmpty ? "" : ch.repo + " · "
    return lead + vChangeLine2Body(ch)
}

func vChangeLine2Body(_ ch: VChange) -> String {
    switch ch.kind {
    case .branch: return VReviewText.branchLine(ch.branch ?? "", ch.ahead, ch.base?.name ?? "")
    case .unpushed: return VReviewText.unpushedLine(ch.branch ?? "", ch.ahead, ch.base?.name ?? "")
    case .uncommitted:
        let lead = ch.checkout?.isMain == true ? VReviewText.mainCheckout : (ch.checkout?.shownKey ?? "")
        return VReviewText.uncommittedLine(lead, ch.branch ?? VReviewText.detached, ch.fileCount, ch.untracked)
    }
}

/// 6.2: the chips after the second line.
func vChangeChips(_ ch: VChange) -> [String] {
    var out: [String] = []
    if let c = ch.checkout, !c.isMain { out.append(VReviewText.chipWorktree) }
    if ch.kind == .unpushed { out.append(VReviewText.chipUnpushed) }
    if ch.kind == .uncommitted { out.append(VReviewText.chipUncommitted) }
    return out
}

func vChangeDot(_ p: Project, _ ch: VChange, viz: Viz) -> VDot {
    guard let sid = p.changeAuthors[ch.id]?.author.sessionId else { return .none }
    switch viz.session(sid)?.status ?? "ended" { case "ended": return .ended; case "idle": return .idle; default: return .working }
}

/// 6.2: the right side: progress and +/- (and 新).
/// 6.2: the badge, then the forms tried when the title gets too narrow (without the +/−, then without the progress).
func vChangeBadges(_ ch: VChange, seen: Date?, info: VListInfo) -> [NSAttributedString] {
    [vChangeBadge(ch, seen: seen, info: info), vChangeBadge(ch, seen: seen, info: info, plusMinus: false),
     vChangeBadge(ch, seen: seen, info: info, plusMinus: false, progress: false)]
}

func vChangeBadge(_ ch: VChange, seen: Date?, info: VListInfo, plusMinus withPM: Bool = true, progress: Bool = true) -> NSAttributedString {
    let b = NSMutableAttributedString()
    if !progress {
    } else if let x = info.built[ch.id] {
        if x.total > 0 && x.done == x.total { b.add(VReviewText.allDecided, Pal.vBlue, Fonts.uiBold) }
        else { b.add("\(x.done)/\(x.total)", Pal.comment, Fonts.uiSmall) }
    } else if let n = info.stored[ch.id], n > 0 { b.add(VReviewText.storedDecisions(n), Pal.comment, Fonts.uiSmall) }
    let isNew = ch.kind != .uncommitted && seen.map { ch.tipTime >= $0 } == true
    var pm: (Int, Int)?
    if ch.kind == .uncommitted { pm = ch.fileCount > 0 ? (ch.plus, ch.minus) : nil } else if let x = info.built[ch.id] { pm = (x.plus, x.minus) }
    if !withPM { pm = nil }
    if let pm {
        if b.length > 0 { b.add(" ", Pal.comment, Fonts.uiSmall) }
        b.append(plusMinus(pm.0, pm.1, isNew: isNew))
    } else if isNew {
        if b.length > 0 { b.add(" ", Pal.comment, Fonts.uiSmall) }
        b.add(VReviewText.newMark, Pal.mMod, Fonts.uiBold)
    }
    return b
}

func vChangeRow(_ p: Project, _ ch: VChange, viz: Viz, seen: Date?, info: VListInfo) -> NavItem {
    let t = NSMutableAttributedString()
    switch vChangeDot(p, ch, viz: viz) {
    case .working: t.add("● ", Pal.mAdd, Fonts.ui)
    case .idle: t.add("○ ", Pal.comment, Fonts.ui)
    case .ended: t.add("● ", Pal.comment, Fonts.ui)
    case .none: t.add("  ", Pal.comment, Fonts.ui)
    }
    // 6.2: the title is text, cut at its tail (not a file name cut in its middle)
    t.add(vChangeTitle(ch), Pal.fg, Fonts.uiBold)
    t.add("\n    " + vChangeLine2(ch), Pal.comment, Fonts.uiSmall)
    for c in vChangeChips(ch) { t.add("  ", Pal.comment, Fonts.uiSmall); t.append(chipRun(c)) }
    t.addAttribute(.paragraphStyle, value: truncPara, range: NSRange(location: 0, length: t.length))
    let r = NavItem(.review, t)
    r.height = 38
    r.rel = "review:" + ch.id
    r.changeId = ch.id
    r.faded = ch.old
    let bs = vChangeBadges(ch, seen: seen, info: info)
    r.badge = bs[0].length > 0 ? bs[0] : nil
    r.badgeFallbacks = Array(bs.dropFirst())
    return r
}

/// 6.2: the notices under the rows.
func vListNotes(_ p: Project) -> [(String, Bool)] {    // (text, git failure)
    var out: [(String, Bool)] = []
    let i = p.changesInfo
    if p.changesAt == .distantPast { out.append((VReviewText.loading, false)); return out }
    if p.changes.isEmpty { out.append((VReviewText.noChanges, false)) }
    if i.landed > 0 { out.append((VReviewText.landed(i.landed), false)) }
    if i.skipped > 0 { out.append((VReviewText.skipped(i.skipped), false)) }
    if i.branchesTruncated { out.append((VReviewText.truncated, false)) }
    for r in i.noBase { out.append((VReviewText.noBase(r.isEmpty ? VReviewText.thisRepo : r), false)) }
    for f in i.failed { out.append((VReviewText.gitFailed(f), true)) }
    return out
}

func reviewRoots(_ p: Project, viz: Viz, seen: Date?, info: VListInfo) -> [NavItem] {
    var out: [NavItem] = []
    let main = p.changes.filter { !($0.kind == .branch && $0.old) }
    let old = p.changes.filter { $0.kind == .branch && $0.old }
    let h = NSMutableAttributedString()
    h.add(VReviewText.sectionTitle, Pal.fg, Fonts.uiBold)
    h.add("\(main.count)", Pal.vBlue, Fonts.uiBold)
    h.add(VReviewText.countSuffix, Pal.comment, Fonts.ui)
    let head = NavItem(.header, h); head.height = 22; out.append(head)
    for ch in main.prefix(12) { out.append(vChangeRow(p, ch, viz: viz, seen: seen, info: info)) }
    if main.count > 12 {
        let g = NavItem(.group, line([(VReviewText.more(main.count - 12), Pal.comment, Fonts.ui)]))
        g.rel = "review:more"; g.height = 22
        g.children = main.dropFirst(12).map { vChangeRow(p, $0, viz: viz, seen: seen, info: info) }
        out.append(g)
    }
    if !old.isEmpty {
        let g = NavItem(.group, line([(VReviewText.oldGroup(old.count), Pal.comment, Fonts.ui)]))
        g.rel = "review:old"; g.height = 22
        g.children = old.map { vChangeRow(p, $0, viz: viz, seen: seen, info: info) }
        out.append(g)
    }
    for (text, failed) in vListNotes(p) {
        let m = NavItem(.message, line([(text, failed ? Pal.wait : Pal.comment, Fonts.uiSmall)]))
        m.height = 18
        out.append(m)
    }
    let rule = NavItem(.rule, NSAttributedString(string: "")); rule.height = 8
    out.append(rule)
    return out
}

// MARK: - the scenario REVIEW (04 13.3)

extension Scenario {
    func rq(_ s: String) -> String { "'" + s + "'" }

    func reviewListState(_ ms: Int) {
        let p = self.p
        let cs = p.changes, i = p.changesInfo
        let fresh = cs.filter { $0.kind == .branch && !$0.old }.count
        say("REVIEW list: changes=\(fresh) unpushed=\(cs.filter { $0.kind == .unpushed }.count) uncommitted=\(cs.filter { $0.kind == .uncommitted }.count) old=\(cs.filter { $0.kind == .branch && $0.old }.count) landed=\(i.landed) unrelated=\(i.unrelated) skipped=\(i.skipped) failed=\(i.failed.count) in \(ms) ms")
        let roots = reviewRoots(p, viz: c.viz, seen: c.seenDate(p), info: c.vListInfo())
        var n = 0
        for r in roots where r.k == .review {
            guard let id = r.changeId, let ch = cs.first(where: { $0.id == id }) else { continue }
            say("REVIEW row \(n): id=\(id) title=\(rq(vChangeTitle(ch))) line2=\(rq(vChangeLine2(ch))) chips=\(vChangeChips(ch).joined(separator: ",")) badge=\(rq(r.badge?.string ?? "")) new=\(ch.kind != .uncommitted && c.seenDate(p).map { ch.tipTime >= $0 } == true) faded=\(ch.old) dot=\(vChangeDot(p, ch, viz: c.viz).rawValue)")
            n += 1
        }
        for rel in ["review:more", "review:old"] {
            guard let g = roots.first(where: { $0.rel == rel }) else { continue }
            say("REVIEW group: rel=\(rel) title=\(rq(g.title.string)) rows=\(g.children?.count ?? 0)")
        }
        for (t, _) in vListNotes(p) { say("REVIEW note: \(rq(t))") }
    }

    func reviewStills(_ done: @escaping () -> Void) {
        if ProcessInfo.processInfo.environment["V_GITFAIL"] != nil { reviewGitFail(done); return }
        if ProcessInfo.processInfo.environment["REVIEW_FAILED_GONE"] != nil { reviewFailedGone(done); return }
        if ProcessInfo.processInfo.environment["REVIEW_NOCOMMIT"] != nil { reviewNoCommit(done); return }
        if ProcessInfo.processInfo.environment["REVIEW_FAILED_KEEP"] != nil { reviewFailedKeep(done); return }
        if ProcessInfo.processInfo.environment["REVIEW_MERGE"] != nil {
            // 9.3 by hand: k1 saved then removed by another viewer (the file lacks it), k2 refused (unsaved), k3 whose
            // removal could not be saved (the file still has it)
            let t = Date()
            let memory: [String: VDecisionEntry] = ["k1": VDecisionEntry(d: .approve, at: t), "k2": VDecisionEntry(d: .fix, at: t)]
            let file: [String: VDecisionEntry] = ["k3": VDecisionEntry(d: .hold, at: t)]
            let m = vMergeDecisions(file: file, memory: memory, unsavedSet: ["k2"], unsavedUndo: ["k3"], keys: ["k1", "k2", "k3"])
            for k in ["k1", "k2", "k3"] { say("REVIEW merge \(k) \(m[k]?.d.rawValue ?? "-")") }
            done(); return
        }
        if let src = cfg.value("REVIEW.late.src") as? String, let dst = cfg.value("REVIEW.late.dst") as? String {
            // 4.9 U2 / U5 by hand: a transcript appears after the first scan; the rescan decides the unknown author
            let id = cfg.str("REVIEW.uncommitted")
            func authorLine(_ tag: String) { let a = p.changeAuthors[id]?.author; say("REVIEW late \(tag) \(id) via=\(a?.via.rawValue ?? "-") session=\(a?.sessionId.map { String($0.prefix(8)) } ?? "-")") }
            let t0 = Date()
            func waitList() {
                guard p.changesAt != .distantPast else { if Date().timeIntervalSince(t0) > 20 { say("REVIEW timeout list"); done() } else { after(0.1, waitList) }; return }
                authorLine("before")
                try? FileManager.default.createDirectory(atPath: (dst as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
                try? FileManager.default.copyItem(atPath: src, toPath: dst)
                p.aiScannedAt = Date(timeIntervalSinceNow: -120)
                c.rescanTranscripts(p)
                let t1 = Date()
                func poll() {
                    if (p.changeAuthors[id]?.author.via ?? .none) != VAuthor.Via.none { authorLine("after"); done(); return }
                    if Date().timeIntervalSince(t1) > 30 { authorLine("after"); done(); return }
                    after(0.2, poll)
                }
                poll()
            }
            waitList(); return
        }
        if ProcessInfo.processInfo.environment["REVIEW_G1_FAIL"] != nil {
            // 4.2 1 by hand: G1 fails on the first listing; M is decided by G27 / G28 alone
            vForceG1Failure = true
            for d in cfg.list("REVIEW.g1dirs") {
                let r = vListCheckoutsEx(d, previous: nil)
                say("REVIEW g1fail \((d as NSString).lastPathComponent) isMain=\(r.list.first?.isMain ?? false) failed=\(r.failure != nil)")
            }
            vForceG1Failure = false
            done(); return
        }
        vTrace = true
        let t0 = Date()
        c.setMode(.changes)
        func openAndWait(_ id: String, _ tag: String, then: @escaping (VReview?) -> Void) {
            guard p.changes.contains(where: { $0.id == id }) else { say("REVIEW missing \(id)"); then(nil); return }
            c.openReview(id)
            let t1 = Date()
            func poll() {
                if let r = c.reviews[c.rkey(p.id, id)], c.reviewDoc(id)?.visual?.items.contains(where: { $0.kind == "card" || $0.kind == "action" }) == true || c.reviews[c.rkey(p.id, id)]?.items.isEmpty == true {
                    reviewPageState(tag, r); then(r); return
                }
                if Date().timeIntervalSince(t1) > 30 { say("REVIEW timeout page \(id)"); then(nil); return }
                after(0.1, poll)
            }
            poll()
        }
        func waitList() {
            if p.changesAt != .distantPast {
                reviewListState(Int(Date().timeIntervalSince(t0) * 1000))
                shot("REVIEW-1-list") { self.reviewPageSteps(openAndWait, done) }
                return
            }
            if Date().timeIntervalSince(t0) > 20 { say("REVIEW timeout list"); done(); return }
            after(0.1, waitList)
        }
        waitList()
    }

    /// 14.1 (V3-P1): REVIEW_REPEAT=<n> opens the branch change's page n times in this process, closing the tab
    /// in between (the first build fills the blob cache, the later ones use it); each prints its REVIEW built line.
    func reviewRepeat(_ n: Int, _ done: @escaping () -> Void) {
        let id = cfg.str("REVIEW.change")
        guard n > 0, p.changes.contains(where: { $0.id == id }) else { done(); return }
        c.openReview(id)
        let t1 = Date()
        func poll() {
            if c.reviews[c.rkey(p.id, id)] != nil, c.reviewDoc(id)?.visual?.items.contains(where: { $0.kind == "card" }) == true {
                if let d = c.reviewDoc(id) { c.code.close(d) }
                c.reviewForget()
                reviewRepeat(n - 1, done); return
            }
            if Date().timeIntervalSince(t1) > 60 { say("REVIEW timeout page \(id)"); done(); return }
            after(0.05, poll)
        }
        poll()
    }

    /// Steps 2-10 of 13.3.
    func reviewPageSteps(_ openAndWait: @escaping (String, String, @escaping (VReview?) -> Void) -> Void, _ done: @escaping () -> Void) {
        if let n = Int(ProcessInfo.processInfo.environment["REVIEW_REPEAT"] ?? "") { reviewRepeat(n, done); return }
        openAndWait(cfg.str("REVIEW.change"), "open") { r0 in
            func uncommitted() {
                openAndWait(self.cfg.str("REVIEW.uncommitted"), "uncommitted") { _ in
                    self.shot("REVIEW-4-uncommitted") {
                        if ProcessInfo.processInfo.environment["REVIEW_TABCLOSE"] != nil { self.reviewTabClose() }
                        let up = self.cfg.str("REVIEW.unpushed")
                        let next = { if up.isEmpty { done() } else { openAndWait(up, "unpushed") { _ in done() } } }
                        if ProcessInfo.processInfo.environment["REVIEW_REBUILD"] != nil { self.reviewRebuildShown(next) } else { next() }
                    }
                }
            }
            guard let r = r0 else { uncommitted(); return }
            if ProcessInfo.processInfo.environment["REVIEW_TAGS"] != nil {
                // 7.14 by hand: the change's tags on each screen's model, worked out on VStore.queue
                for sc in r.screens { if let m = sc.model {
                    let t = VStore.queue.sync { r.change.tags(m).tags }
                    say("REVIEW tags \(sc.screenKey): " + t.keys.sorted().map { k in (m.parts.first { $0.id == k }?.name ?? k.replacingOccurrences(of: "\u{1F}", with: "/")) + "=" + (t[k] == .new ? "new" : "changed") }.joined(separator: ", "))
                } }
            }
            self.c.setFocus(.code)
            self.shot("REVIEW-2-page") {
                let fresh = r.decisions.isEmpty && !r.items.isEmpty
                if fresh {
                    if let d = self.cfg.value("REVIEW.decide") as? [String: String] {
                        for (i, it) in r.items.enumerated() {
                            guard let v = d[it.category.id] ?? d["*"], let dec = VDecision(rawValue: v) else { continue }
                            self.c.reviewDecideAt(i, dec)
                        }
                        self.reviewPageState("all", r)
                    } else {
                        self.reviewSelectCard(0)
                        self.key("a"); self.reviewPageState("a", r)
                        for k in ["d", "a", "u", "a"] { self.key("j"); self.key(k) }
                        self.reviewPageState("all", r)
                    }
                }
                func afterDecide() {
                    self.shot("REVIEW-3-decided") {
                        if fresh && self.cfg.value("REVIEW.decide") == nil {
                            for _ in 0..<3 { self.key("k") }
                            self.key("d"); self.reviewPageState("undo", r)
                            self.key("a"); self.reviewPageState("merge", r)
                            if ProcessInfo.processInfo.environment["REVIEW_FOREIGN"] != nil { self.reviewForeign(r) }
                        }
                        self.reviewFileState()
                        // 7: a row of code to check, Enter, then back (13.3: steps 3-8 only on a page with no decision saved)
                        let row = self.cfg.int("REVIEW.codeRow", 0)
                        if fresh, let v = self.c.code.current?.visual {
                            let codes = v.items.indices.filter { v.items[$0].kind == "code" }
                            if row < codes.count {
                                self.c.code.spec.select(codes[row])
                                self.key("\r", code: 36); self.reviewOpened()
                                self.key("\u{1b}", code: 53); self.key("["); self.reviewBack()
                            }
                        }
                        // 8: the third card, Enter, back
                        if fresh {
                            // the third card; when it has no spec line (N, B2), the first card that has one (none: skipped)
                            let n = r.items.indices.contains(2) && r.items[2].specLoc != nil ? 2 : r.items.firstIndex { $0.specLoc != nil }
                            if let n { self.reviewSelectCard(n); self.key("\r", code: 36); self.reviewOpened(); self.key("["); self.reviewBack() }
                        }
                        uncommitted()
                    }
                }
                if fresh, self.cfg.value("REVIEW.decide") != nil, self.cfg.str("REVIEW.act") == "primary" {
                    self.reviewAct(r) { afterDecide() }   // 05 2.2 (4): the action runs to its end first
                } else { afterDecide() }
            }
        }
    }

    /// REVIEW_REBUILD: the shown (uncommitted) page's working tree is edited; the page must be built again by the
    /// timer (10.1) and the viewer must keep running. The edit is undone byte for byte afterwards.
    func reviewRebuildShown(_ done: @escaping () -> Void) {
        guard let r = c.reviewOn, r.change.kind == .uncommitted, let f = r.files.first else { say("REVIEW rebuild skipped"); done(); return }
        let lead = r.change.repo.isEmpty ? "" : r.change.repo + "/"
        let path = r.change.dir + "/" + String(f.rel.dropFirst(lead.count))
        guard let old = FileManager.default.contents(atPath: path) else { say("REVIEW rebuild skipped"); done(); return }
        let first = r.builtAt
        var edited = old; edited.append(contentsOf: Array("// rebuild\n".utf8))
        try? edited.write(to: URL(fileURLWithPath: path))
        let t0 = Date()
        // the timer's path without taking the focus: reviewTick → the working tree's signature → openReview → show
        for t in [1.0, 6.0, 11.0] { after(t) { self.c.reviewTick(force: true) } }
        func poll() {
            if let now = c.reviewOn, now !== r, now.builtAt > first {
                say("REVIEW rebuilt \(now.change.id) items=\(now.items.count) after \(Int(Date().timeIntervalSince(t0))) s")
                try? old.write(to: URL(fileURLWithPath: path)); done(); return
            }
            if Date().timeIntervalSince(t0) > 45 { say("REVIEW timeout rebuild"); try? old.write(to: URL(fileURLWithPath: path)); done(); return }
            after(0.5, poll)
        }
        poll()
    }

    /// REVIEW_TABCLOSE (11 5j, 04 13.3 step 9): the branch change's tab, in the background, closed through the entry
    /// the tab's × uses; its built review goes at once (04 8.1)
    func reviewTabClose() {
        let id = cfg.str("REVIEW.change")
        guard let d = c.reviewDoc(id) else { say("REVIEW tabclose no tab \(id)"); return }
        if c.code.current !== d { c.closeTab(d) }
        var cur = "-"
        if let d = c.code.current, case .review(let rid) = d.view { cur = rid }
        say("REVIEW tabclose \(id) was=1 open=\(c.reviewDoc(id) == nil ? 0 : 1) reviews=\(c.reviews.count) current=\(cur)")
    }

    func reviewSelectCard(_ n: Int) {
        guard let v = c.code.current?.visual else { return }
        let cards = v.items.indices.filter { v.items[$0].kind == "card" }
        if n < cards.count { c.code.spec.select(cards[n]) }
    }

    func reviewOpened() {
        let d = c.code.current
        say("REVIEW opened: rel=\(d?.rel ?? "-") kind=\(d?.diffKind ?? .none) line=\(c.caretFileLine()) overlay=\(c.overlay?.kind ?? "-")")
    }
    func reviewBack() {
        let d = c.code.current
        let view: String = { switch d?.view { case .review?: return "review"; case .board?: return "board"; case .part?: return "part"; case .diff?: return "diff"; default: return "file" } }()
        let it = d?.visual.flatMap { v in v.sel.map { v.items[$0] } }
        say("REVIEW back: view=\(view) sel=\(it?.kind ?? "-"):\(rq(it?.title ?? ""))")
    }
    func reviewFileState() {
        let st = c.reviewStore
        say("REVIEW file: writable=\(st.writable) json=\(st.oneLine() ?? "-")")
    }
    /// REVIEW_FOREIGN: another viewer's decision written straight into the file, then the third card set twice.
    func reviewForeign(_ r: VReview) {
        // another viewer: a second store on the same folder writes through the same lock and atomic rename; nothing is
        // written when this window may not write (a scenario without --state-dir: the default folder is never touched)
        guard c.reviewStore.writable else { say("REVIEW foreign skipped (not writable)"); return }
        let other = VReviewStore(dir: c.reviewStore.dir, writable: true)
        other.load()
        _ = other.set(project: p.id, change: "b||other", title: "other", key: "00000000000000000000",
                      entry: VDecisionEntry(d: .approve, at: Date()), cat: "added", whereText: "other", keep: ["00000000000000000000"])
        reviewSelectCard(2); key("a"); key("a")
    }
}

extension MainController {
    /// 04 6.1: what the list shows of each change's review.
    func vListInfo() -> VListInfo {
        var i = VListInfo()
        guard let p = current else { return i }
        // keyed by the change's id (reviews are kept per project and change): this project's reviews only
        for (_, r) in reviews where r.projectId == p.id {
            let code = r.size.code.values.reduce((0, 0)) { ($0.0 + $1.0, $0.1 + $1.1) }
            i.built[r.change.id] = (r.items.filter { r.decisions[$0.key] != nil }.count, r.items.count, code.0 + r.size.spec.0, code.1 + r.size.spec.1)
        }
        if reviewStore.stamp == nil { reviewStore.load() }
        for ch in p.changes where i.built[ch.id] == nil { let n = reviewStore.count(project: p.id, change: ch.id); if n > 0 { i.stored[ch.id] = n } }
        return i
    }

    /// 04 4.9 (U2, U5): read the transcripts again when one is newer than the last scan and the scan is at least
    /// 60 seconds old; p.ai is swapped on the main thread, then authors still unknown are decided again (5.3 1-3).
    func rescanTranscripts(_ p: Project) {
        guard !p.aiRescanBusy, p.ai != nil, Date().timeIntervalSince(p.aiScannedAt) >= 60 else { return }
        let day = opts.day                       // the same day as U1's scan
        p.aiRescanBusy = true
        let inputs = p.aiScanInputs(sessions: viz.sessions)        // on the main thread (4.9)
        let dirs = inputs.dirs
        let since = p.aiScannedAt, top = p.top
        let sessions = viz.sessions
        DispatchQueue.global(qos: .utility).async {
            func newest(_ d: String) -> Date {
                // the transcripts of the folder, each session's subagents and its workflow runs (5.2 (c))
                var best = Date.distantPast
                let fm = FileManager.default
                func look(_ dir: String) {
                    for n in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where n.hasSuffix(".jsonl") {
                        if let m = (try? fm.attributesOfItem(atPath: dir + "/" + n))?[.modificationDate] as? Date, m > best { best = m }
                    }
                }
                look(d)
                for e in (try? fm.contentsOfDirectory(atPath: d)) ?? [] where !e.hasSuffix(".jsonl") {
                    look(d + "/" + e + "/subagents")
                    for w in (try? fm.contentsOfDirectory(atPath: d + "/" + e + "/subagents/workflows")) ?? [] { look(d + "/" + e + "/subagents/workflows/" + w) }
                }
                return best
            }
            guard dirs.contains(where: { newest($0) > since }) else { DispatchQueue.main.async { p.aiRescanBusy = false }; return }
            // everything loadAI makes, as values; set on the main thread in one go
            let l = p.computeAI(forcedDay: day, sessions: sessions, inputs: inputs)
            DispatchQueue.main.async {
                p.assignAI(l); p.aiRescanBusy = false
                if self.current === p && self.mode == .changes { self.rebuildNav(keepExpansion: true) }
                // authors that were not found are decided again with the new scan
                let todo = p.changes.filter { p.changeAuthors[$0.id].map { $0.author.via == VAuthor.Via.none } ?? true }
                guard !todo.isEmpty else { return }
                let subs = p.submodules.map { $0 + "/" }
                let status = p.status
                func files(_ repo: String) -> Set<String> {
                    Set(status.filter { k, v in v != "?" && (repo.isEmpty ? !subs.contains { k.hasPrefix($0) } : k.hasPrefix(repo + "/")) }.keys)
                }
                let a = l.ai
                DispatchQueue.global(qos: .utility).async {
                    var got: [String: (tip: String, author: VAuthor)] = [:]
                    for ch in todo {
                        let isO = ch.kind == .uncommitted && vIsOpenCheckout(ch.checkout, top: top, repo: ch.repo)
                        got[ch.id] = (ch.tip, resolveAuthor(ch, top: top, files: isO ? files(ch.repo) : nil, ai: a, sessions: sessions, upTo: isO ? 4 : 3))
                    }
                    DispatchQueue.main.async {
                        for (k, v) in got where v.author.via != .none {
                            p.changeAuthors[k] = v
                            // author N6: a built page whose author was not found is built again with it
                            let rk = self.rkey(p.id, k)
                            if let rv = self.reviews[rk], rv.author.via == .none { self.markReviewStale(rk) }
                        }
                        if self.current === p && self.mode == .changes { self.rebuildNav(keepExpansion: true) }
                    }
                }
            }
        }
    }

    /// 04 4.9: list the changes again off the main thread; swap them in on the main thread.
    func refreshChangesAsync(_ p: Project) {
        guard !p.changesBusy else { return }
        p.changesBusy = true
        let takeSlow = Date().timeIntervalSince(p.changesSlowAt) >= 60
        let input = p.changesInput(sessions: viz.sessions, now: Project.changesNow(opts.day), takeSlow: takeSlow)
        DispatchQueue.global(qos: .utility).async {
            let r = computeChanges(input)
            DispatchQueue.main.async {
                p.changesBusy = false
                if r.unchanged { p.apply(r, slowTaken: takeSlow, at: Date()); return }
                var r = r
                // a found author (the rescan's) is not replaced by a not-found one for the same tip
                for (k, v) in r.authors where v.author.via == .none {
                    if let cur = p.changeAuthors[k], cur.tip == v.tip, cur.author.via != .none { r.authors[k] = cur }
                }
                let moved = p.changes.filter { old in r.changes.contains { $0.id == old.id && ($0.tip != old.tip || $0.before != old.before) } }.map { $0.id }
                // 4.9 6: the list is drawn again only when something a row draws changed (an idle window stays idle)
                func sig(_ cs: [VChange], _ au: [String: (tip: String, author: VAuthor)]) -> [String] {
                    cs.map { c in [c.id, c.tip, c.before, "\(c.fileCount)", "\(c.untracked)", "\(c.plus)", "\(c.minus)", "\(c.old)", c.subject,
                                   c.checkout?.path ?? "", c.checkout?.shownKey ?? "", c.branch ?? "", "\(c.ahead)", "\(c.tipTime.timeIntervalSince1970)",
                                   c.base?.name ?? "", au[c.id]?.author.sessionId ?? "", au[c.id]?.author.via.rawValue ?? ""].joined(separator: "\u{1F}") }
                }
                let same = sig(p.changes, p.changeAuthors) == sig(r.changes, r.authors) && p.changesInfo == r.info
                let gone = Set(p.changes.map { $0.id }).subtracting(r.changes.map { $0.id })
                p.apply(r, slowTaken: takeSlow, at: Date())
                self.placesChangesListed(p)                               // I4b: a remembered review, now listed
                // 10.1: a page whose change moved, left the list, or came back is built again
                for (k, rv) in self.reviews where rv.projectId == p.id {
                    let id = rv.change.id
                    let back = r.changes.contains { $0.id == id } && rv.notices.contains { $0.kind == .gone }
                    if moved.contains(id) || gone.contains(id) || back { self.markReviewStale(k) }
                }
                // 4.9 6: the shown page is rebuilt now, not at the next tick
                if let r = self.reviewOn, r.projectId == p.id, self.reviewStale.contains(self.rkey(p.id, r.change.id)), !self.reviewBusy.contains(self.rkey(p.id, r.change.id)) {
                    self.navQuietly { self.openReview(r.change.id, record: false) }       // I5c (5)
                }
                if !same, self.current === p && self.mode == .changes { self.rebuildNav(keepExpansion: true) }
            }
        }
    }
}

// MARK: - opening a review (04 8.1, first part)

extension VChange: VChangeRef {
    var label: String { vChangeTitle(self) }
    func files(_ p: Project) -> VFiles {
        VTree(top: p.top, repo: repo, source: kind == .uncommitted ? .workdir(dir) : .commit(dir: dir, sha: tip), disk: VDiskFiles(p), submodules: p.submodules, cache: VTreeCache())
    }
    func tags(_ s: VScreen) -> (tags: [String: VTag], failure: String?) { vChangeTags(self, s) }
}

extension Project {
    /// 7.14: the uncommitted change of the checkout this project shows, in the repository `rel` belongs to (its path's
    /// real path is the project's place for that repository: top, or top/<repo> for a submodule).
    func uncommittedChange(for rel: String) -> VChange? {
        let repo = submodules.filter { rel.hasPrefix($0 + "/") }.max { $0.count < $1.count } ?? ""
        guard let here = realpathStr(repo.isEmpty ? top : top + "/" + repo) else { return nil }
        return changes.first { $0.kind == .uncommitted && $0.repo == repo && $0.checkout.flatMap { realpathStr($0.path) } == here }
    }
}

extension MainController {
    var reviewOn: VReview? {
        guard let d = code.current, case .review(let id) = d.view else { return nil }
        return reviews[rkey(d.reviewProject ?? "", id)]
    }
    /// 8.1: reviews, their generations and staleness are kept per (project, change): a change id is unique only
    /// within its project ("w||." and "u||main" recur).
    func rkey(_ pid: String, _ id: String) -> String { pid + "\u{1F}" + id }
    /// 02 8.4.1 8: the key of a review tab's wait in VStore.retries ("review", U+001F, then rkey; a cacheKey holds no U+001F)
    func reviewWaitKey(_ pid: String, _ id: String) -> String { "review\u{1F}" + rkey(pid, id) }
    /// 8.1: a review tab of another project (left open after `p`) is inert: keys beep, timers skip it.
    func reviewForeign(_ r: VReview) -> Bool { r.projectId != (current?.id ?? "") }

    /// 8.5.3: open a file of the change as its after tree has it.
    func openChangeFile(_ r: VReview, _ rel: String, line: Int) {
        guard let p = current else { return }
        // 8.5.3 1: the open checkout's uncommitted change is the usual working tree (top repository or a submodule)
        if r.change.kind == .uncommitted, let p = current, vIsOpenCheckout(r.change.checkout, top: p.top, repo: r.change.repo) { openFile(rel, fileLine: line); return }
        recordPage()
        let d = buildChangeFileDoc(p, r, rel)
        code.show(d, displayLine: d.displayLine(forFileLine: line))
    }

    func openReviewHits(_ r: VReview, _ hits: [Hit], _ plats: [String], title: String) {
        let o = Overlay(kind: "bind", title: VReviewText.hitsTitle(title, hits.count), withInput: false, hintText: VReviewText.hitsHint)
        o.setItems(zip(hits, plats).map { h, q in
            OverlayItem(title: line([(vPlatformName(q).padding(toLength: 9, withPad: " ", startingAt: 0), Pal.comment, Fonts.uiMono), ("\((h.rel as NSString).lastPathComponent):\(h.line)", Pal.fg, Fonts.uiMono), ("   " + h.text, Pal.decl, Fonts.uiMono)], mid: 1)) { [weak self] in
                self?.closeOverlay(); self?.openChangeFile(r, h.rel, line: h.line)
            }
        })
        present(o)
        o.frame = bottomListFrame(o, rows: hits.count)
    }

    func vOpenReview(_ id: String, item: String?, record: Bool) { vOpenReviewPage(id, item: item, record: record) }

    func vReviewKey(_ d: VDecision) { vReviewKeyBody(d) }
    func vReviewRail(_ d: CodeDoc) { vReviewRailBody(d) }
    func vRevealReviewInNav(_ d: CodeDoc) { vRevealReviewInNavBody(d) }
    func vReviewAnchor(_ d: CodeDoc) -> String? { vReviewAnchorBody(d) }
    func vReviewToggleBoard(_ d: CodeDoc) { vReviewToggleBoardBody(d) }
    func vReviewStatus(_ d: CodeDoc) -> NSAttributedString? { vReviewStatusBody(d) }
    func vReviewLocation() -> (rel: String, line: Int)? { vReviewLocationBody() }
}

// MARK: - the scenario's page lines (04 13.3)

extension Scenario {
    func reviewPageState(_ tag: String, _ r: VReview) {
        let ch = r.change
        // 13.3: the L2 totals (code: implementation, unit tests, harnesses; spec: spec, app spec, texts, baseline)
        let l2 = vL2Totals(r)
        let code = l2.code
        // 10.1's state of the page: gone when K6 is shown; error and loading never reach this line (no VReview)
        let state = r.notices.contains { $0.kind == .gone } ? "gone" : "ready"
        let done = r.items.filter { r.decisions[$0.key] != nil }.count
        let fixes = r.items.filter { r.decisions[$0.key]?.d == .fix }.count
        let prim = c.reviewPrimary(r)
        let screens = r.screens.map { $0.screenKey }.joined(separator: ",")
        let notices = r.notices.map { $0.kind.rawValue }.joined(separator: ",")
        say("REVIEW page \(tag): change=\(ch.id) kind=\(ch.kind) state=\(state) title=\(rq(vChangeTitle(ch))) base=\(ch.base?.name ?? "-") before=\(ch.before.prefix(7)) tip=\(ch.tip.prefix(7)) ahead=\(ch.ahead) files=\(r.files.count) code=+\(code.0) −\(code.1) spec=+\(l2.spec.0) −\(l2.spec.1) screens=\(screens.isEmpty ? "-" : screens) items=\(r.items.count) overflow=\(r.overflow) blockers=\(r.blockers.count) notices=\(notices.isEmpty ? "-" : notices) decided=\(done) fixes=\(fixes) button=\(rq(prim == .reviewOnly ? "-" : prim.label)) enabled=\(prim.verb != nil) status=\(rq(reviewActionStatusText(r))) focus=\(r.focus)")
        guard ["open", "uncommitted", "unpushed"].contains(tag) else { return }
        for s in r.screens {
            guard let m = s.model else { continue }
            let recs = s.screen == "_app" ? m.appRecords : m.records
            for q in m.platforms {
                let st = recs[q]
                say("REVIEW records: \(s.screenKey) \(q) run=\(vRecKindName(st?.run ?? .missing)) mutation=\(vRecKindName(st?.mutation ?? .missing))")
            }
        }
        let a = r.author
        say("REVIEW author: session=\(a.sessionId.map { String($0.prefix(8)) } ?? "-") via=\(a.via.rawValue) ai=\(a.isAI) title=\(rq(a.title ?? "-"))")
        let q = r.request
        let head = q.kind == nil ? q.missing : String((q.text.split(separator: "\n", omittingEmptySubsequences: false).first ?? "").prefix(40))
        say("REVIEW request: kind=\(q.kind?.rawValue ?? "none") chars=\(q.chars) truncated=\(q.truncated) at=\(q.at.map { vDateText($0, "MM/dd HH:mm") } ?? "-") head=\(rq(head)) name=\(rq(q.kindName ?? "-"))")
        for (i, it) in r.items.enumerated() {
            let checks = "[" + it.checks.map { rq($0) }.joined(separator: ", ") + "]"
            let st: String = it.state.map { vStateName($0) } ?? "-"
            say("REVIEW item \(i): cat=\(it.category.id) rule=\(it.rule) state=\(st) key=\(it.key) where=\(rq(it.whereText)) id=\(rq(it.idText)) before=\(rq(it.before ?? "-")) after=\(rq(it.after)) note=\(rq(it.note)) checks=\(checks) decision=\(r.decisions[it.key]?.d.rawValue ?? "-")")
        }
        for x in r.rest {
            let mark = x.mark == nil ? "blue" : (x.mark == .unmeasured ? "grey" : "orange")
            let text = (r.screens.filter { $0.model != nil }.count > 1 ? "" : "") + VReviewText.restLine(x.parts, x.rows)
            _ = text
            let full = r.rest.count > 0 ? vRestText(r, x) : ""
            say("REVIEW rest: screen=\(x.screenKey) parts=\(x.parts) rows=\(x.rows) mark=\(mark) text=\(rq(full))")
        }
        if !r.screens.isEmpty {
            let cc = r.code
            let groups = cc.groups.map { g -> String in
                var s = "\(g.kind.rawValue):\(g.name)"
                if let st = g.status { s += ":\(st)" }
                s += ":" + vPlatOrder(Array(g.linesBy.keys)).map { "\($0)=\(g.linesBy[$0]!)" }.joined(separator: "+")
                return s
            }.joined(separator: ", ")
            say("REVIEW code: total=\(cc.total) existing=\(cc.existing) platforms=\(cc.platforms.isEmpty ? "-" : cc.platforms.joined(separator: ",")) unmeasured=\(cc.unmeasured.isEmpty ? "-" : cc.unmeasured.joined(separator: ",")) groups=[\(groups)] text=\(rq(vCodeText(r)))")
        }
    }
}

/// L7's text of one unaffected-parts box.
func vRestText(_ r: VReview, _ x: VRestScreen) -> String {
    let order: [VState] = [.verified, .ineffective, .excluded, .unspecified, .unmeasured, .broken]
    let idx: [VState: Int] = [.verified: 0, .ineffective: 1, .excluded: 2, .unspecified: 3, .unmeasured: 4, .broken: 5]
    let summary: String
    if x.rows > 0 && x.counts.keys.allSatisfy({ $0 == .verified }) && x.mark == nil { summary = VReviewText.restAllVerified }
    else if x.rows > 0 { summary = order.compactMap { st in x.counts[st].map { VReviewText.restCount(VReviewText.restWords[idx[st]!], $0) } }.joined(separator: "、") }
    else { summary = x.summary.isEmpty ? x.lines.joined(separator: "、") : x.summary }      // no row: 「{verifyLabel} {n}」
    let lead = r.screens.filter { $0.model != nil }.count > 1 ? x.title + ": " : ""
    return lead + VReviewText.restLine(x.parts, x.rows) + ": " + summary
}

/// 8.5.2's text.
func vCodeText(_ r: VReview) -> String {
    let impl = r.files.filter { [.implementation, .unitTest, .harness].contains($0.role) }
    let a = impl.reduce(0) { $0 + $1.added }, d = impl.reduce(0) { $0 + $1.deleted }
    let c = r.code
    let plats = c.platforms.map { vPlatformName($0) }.joined(separator: VText.dot)
    var t: String
    if c.platforms.isEmpty { t = VReviewText.codeTextUnmeasured(a, d) }
    else if c.total > 0 { t = VReviewText.codeTextTotal(a, d, c.total, plats, existing: c.existing) }
    else { t = VReviewText.codeTextNone(a, d, plats) }
    if !c.unmeasured.isEmpty && !c.platforms.isEmpty { t += VReviewText.codeTextAlso(c.unmeasured.map { vPlatformName($0) }.joined(separator: VText.dot)) }
    return t
}

// MARK: - 9 decisions and review.json

final class VReviewStore {
    /// 9.4 8: called after a write that found another viewer's changes in the file (main thread)
    var onForeignWrite: (() -> Void)?
    let dir: String
    var writable: Bool
    var stamp: FileStamp?
    var newerVersion: Int?                     // version > 1 found (K7)
    var lastError: String?                     // the K7 text of the last failed write
    private var projects: [String: Any] = [:]
    var path: String { dir + "/review.json" }

    init(dir: String, writable: Bool) { self.dir = dir; self.writable = writable }

    static func iso(_ d: Date) -> String {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f.string(from: d)
    }
    /// The whole file: nil when absent; .bad when unreadable or of another format; the version.
    private enum Read { case none, bad, unreadable(String), ok([String: Any], Int) }
    private func readDisk() -> Read {
        guard let d = FileManager.default.contents(atPath: path) else {
            var st = stat()
            return (stat(path, &st) != 0 && errno == ENOENT) ? .none : .unreadable(String(cString: strerror(errno == 0 ? EACCES : errno)))
        }
        guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], j["format"] as? String == "jui-codeview-review",
              j["projects"] is [String: Any] else { return .bad }
        return .ok(j, (j["version"] as? Int) ?? 1)
    }

    func load() {
        stamp = fileStamp(path)
        switch readDisk() {
        case .none, .bad, .unreadable: projects = [:]
        case .ok(let j, let v):
            if v > 1 { projects = [:]; writable = false; newerVersion = v; return }
            projects = j["projects"] as? [String: Any] ?? [:]
        }
    }

    private func changeDict(_ project: String, _ change: String) -> [String: Any]? {
        (projects[project] as? [String: Any])?[change] as? [String: Any]
    }
    func decisions(project: String, change: String, keys: Set<String>) -> [String: VDecisionEntry] {
        var out: [String: VDecisionEntry] = [:]
        for (k, v) in (changeDict(project, change)?["decisions"] as? [String: Any]) ?? [:] where keys.contains(k) {
            guard let e = v as? [String: Any], let d = (e["d"] as? String).flatMap(VDecision.init(rawValue:)) else { continue }
            out[k] = VDecisionEntry(d: d, at: (e["at"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) } ?? Date())
        }
        return out
    }
    func count(project: String, change: String) -> Int { (changeDict(project, change)?["decisions"] as? [String: Any])?.count ?? 0 }
    /// 05 1.1 reads and writes the actions; V3 keeps them as written (V4 adds the typed form over these).
    /// 05 1.1 / 00 I19: the change's action records (unreadable elements are skipped).
    func actions(project: String, changeKey: String) -> [VActionRecord] {
        let raw = changeDict(project, changeKey)?["actions"] as? [Any] ?? []
        return raw.compactMap { e in
            guard JSONSerialization.isValidJSONObject(e), let d = try? JSONSerialization.data(withJSONObject: e) else { return nil }
            return try? JSONDecoder().decode(VActionRecord.self, from: d)
        }
    }

    func set(project: String, change: String, title: String, key: String, entry: VDecisionEntry?, cat: String, whereText: String, keep: Set<String>) -> Bool {
        write(project: project, change: change, title: title) { c in
            var ds = c["decisions"] as? [String: Any] ?? [:]
            if let e = entry { ds[key] = ["at": Self.iso(e.at), "cat": cat, "d": e.d.rawValue, "where": whereText] } else { ds[key] = nil }
            // 6: decisions whose key left and are 30 days old go
            let cutoff = Date().addingTimeInterval(-30 * 86400)
            for (k, v) in ds where !keep.contains(k) {
                if let at = ((v as? [String: Any])?["at"] as? String).flatMap({ ISO8601DateFormatter().date(from: $0) }), at < cutoff { ds[k] = nil }
            }
            c["decisions"] = ds
        }
    }
    /// 9.4 with steps 5-6 for an action: the element with the same id is replaced, else appended; the newest 20 stay.
    @discardableResult func setAction(project: String, changeKey: String, _ r: VActionRecord) -> Bool {
        guard let d = try? JSONEncoder().encode(r), let rec = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return false }
        return write(project: project, change: changeKey, title: nil) { c in
            var acts = (c["actions"] as? [Any] ?? []).compactMap { $0 as? [String: Any] }      // one bad element loses nothing else
            if let i = acts.firstIndex(where: { ($0["id"] as? String) == (rec["id"] as? String) }) { acts[i] = rec } else { acts.append(rec) }
            acts.sort { ($0["at"] as? String ?? "") < ($1["at"] as? String ?? "") }
            if acts.count > 20 { acts = Array(acts.suffix(20)) }
            c["actions"] = acts
        }
    }

    /// 9.4.
    private func write(project: String, change: String, title: String?, _ edit: (inout [String: Any]) -> Void) -> Bool {
        guard writable else { return false }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let lfd = open(dir + "/review.lock", O_CREAT | O_RDWR, 0o600)
        guard lfd >= 0 else { lastError = VReviewText.k7Errno(String(cString: strerror(errno))); return false }
        defer { close(lfd) }
        var locked = false
        for _ in 0..<20 { if flock(lfd, LOCK_EX | LOCK_NB) == 0 { locked = true; break }; usleep(10_000) }
        guard locked else { lastError = VReviewText.k7Busy; return false }
        let foreign = fileStamp(path) != stamp          // 9.4 8: another viewer wrote since this window last read
        var all: [String: Any]
        switch readDisk() {
        case .none: all = [:]
        case .unreadable(let why):
            // a file that is there but cannot be read is never written over (9.5): K7, and the decision stays in memory
            lastError = VReviewText.k7Errno(why); return false
        case .bad:
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMdd-HHmmss"
            let name = "review.json.bad-" + f.string(from: Date())
            guard rename(path, dir + "/" + name) == 0 else { lastError = VReviewText.k7Errno(String(cString: strerror(errno))); return false }
            log("REVIEW state unreadable: moved to \(name)")
            let bads = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasPrefix("review.json.bad-") }.sorted()
            for old in bads.dropLast(3) { try? FileManager.default.removeItem(atPath: dir + "/" + old) }
            all = [:]
        case .ok(let j, let v):
            if v > 1 { writable = false; newerVersion = v; return false }
            all = j
        }
        var projs = all["projects"] as? [String: Any] ?? [:]
        var proj = projs[project] as? [String: Any] ?? [:]
        var c = proj[change] as? [String: Any] ?? [:]
        if let title { c["title"] = title } else if c["title"] == nil { c["title"] = "" }
        c["updatedAt"] = Self.iso(Date())
        edit(&c)
        if (c["decisions"] as? [String: Any])?.isEmpty == true { c["decisions"] = nil }
        if (c["actions"] as? [[String: Any]])?.isEmpty == true { c["actions"] = nil }
        proj[change] = (c["decisions"] == nil && c["actions"] == nil) ? nil : c
        // 6: changes not updated for 90 days go
        let old = Date().addingTimeInterval(-90 * 86400)
        for (k, v) in proj {
            if let at = ((v as? [String: Any])?["updatedAt"] as? String).flatMap({ ISO8601DateFormatter().date(from: $0) }), at < old { proj[k] = nil }
        }
        projs[project] = proj.isEmpty ? nil : proj
        all["format"] = "jui-codeview-review"; all["version"] = 1; all["projects"] = projs     // other top-level keys stay (9.4 5)
        guard var data = try? JSONSerialization.data(withJSONObject: all, options: [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]) else { return false }
        data.append(10)
        let tmp = dir + "/review.json.tmp.\(getpid())"
        let fd = open(tmp, O_CREAT | O_WRONLY | O_TRUNC, 0o600)
        guard fd >= 0 else { lastError = VReviewText.k7Errno(String(cString: strerror(errno))); return false }
        let ok = data.withUnsafeBytes { b -> Bool in
            var off = 0
            while off < b.count { let n = Darwin.write(fd, b.baseAddress! + off, b.count - off); if n <= 0 { return false }; off += n }
            return fsync(fd) == 0
        }
        close(fd)
        guard ok, rename(tmp, path) == 0 else { lastError = VReviewText.k7Errno(String(cString: strerror(errno))); unlink(tmp); return false }
        projects = projs
        stamp = fileStamp(path)
        lastError = nil
        if foreign { onForeignWrite?() }                  // the open reviews take the merged decisions (9.3's reload)
        return true
    }

    /// The file as one line (the scenario's REVIEW file line).
    func oneLine() -> String? {
        guard let d = FileManager.default.contents(atPath: path), let j = try? JSONSerialization.jsonObject(with: d),
              let o = try? JSONSerialization.data(withJSONObject: j, options: [.sortedKeys, .withoutEscapingSlashes]) else { return nil }
        return String(decoding: o, as: UTF8.self)
    }
}
