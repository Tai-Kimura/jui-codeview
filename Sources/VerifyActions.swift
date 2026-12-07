import AppKit
import Darwin
import os

// The verify views' actions (design 05): a review's fix instructions sent through viz, and the merge.
// This file is put together from the sections below in the order of 05 section 2.1. V3 placed the types
// (VVerb … vPrimary) and the merge-flow detection; V4 adds the rest and replaces the two stand-ins in facade.

// MARK: - http

struct HTTPReply {
    enum Fail: String { case none, connect, timeout, closed, malformed, path, gate }   // path, gate: vizPost did not send
    var fail = Fail.none
    var status = 0                 // the HTTP status (valid when fail == .none)
    var body: [UInt8] = []
    var wrote = false              // the request was written in full (the server may have acted on it)
    var ms = 0
    /// The body's first line (the one-line error; at most 200 characters)
    var line: String {
        let s = String(decoding: body.prefix(2048), as: UTF8.self)
        return String((s.split(whereSeparator: \.isNewline).first ?? "").prefix(200))
    }
}

/// One request to 127.0.0.1:<port> (no name lookup, no proxy, no redirect). Not on the main thread.
/// wrote == false: nothing was sent. wrote == true with timeout / closed / malformed: whether it arrived is unknown.
/// Private: every request goes through vizPost, so its gate and its paths are always checked.
private func httpSend(port: Int, method: String, path: String, headers: [(String, String)], body: [UInt8] = [],
              replyTimeout: Double = 40, maxReply: Int = 1 << 20) -> HTTPReply {
    var r = HTTPReply()
    let t0 = Date()
    func done(_ f: HTTPReply.Fail) -> HTTPReply { r.fail = f; r.ms = Int(Date().timeIntervalSince(t0) * 1000); return r }
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    guard fd >= 0 else { return done(.connect) }
    defer { close(fd) }
    var sv = timeval(tv_sec: 3, tv_usec: 0)                       // one write's wait
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &sv, socklen_t(MemoryLayout<timeval>.size))
    var rv = timeval(tv_sec: 1, tv_usec: 0)                       // one read's wait; the loop below keeps the whole deadline
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &rv, socklen_t(MemoryLayout<timeval>.size))
    var one: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, 4)
    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = in_port_t(UInt16(port).bigEndian)
    addr.sin_addr.s_addr = inet_addr("127.0.0.1")
    let ok = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
    }
    guard ok == 0 else { return done(.connect) }
    var req = "\(method) \(path) HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\nAccept: application/json\r\nConnection: close\r\n"
    for (k, v) in headers { req += "\(k): \(v)\r\n" }
    if method != "GET" { req += "Content-Length: \(body.count)\r\n" }
    req += "\r\n"
    let rb = Array(req.utf8) + body
    var sent = 0
    while sent < rb.count {
        let n = rb.withUnsafeBufferPointer { write(fd, $0.baseAddress! + sent, rb.count - sent) }
        if n < 0 && errno == EINTR { continue }
        if n <= 0 { return done(sent == 0 ? .connect : .closed) }  // written only in part: the server cannot act on it
        sent += n
    }
    r.wrote = true
    let sepBytes = Array("\r\n\r\n".utf8)
    var out: [UInt8] = []
    var chunk = [UInt8](repeating: 0, count: 65536)
    let deadline = t0.addingTimeInterval(replyTimeout)
    while true {
        let n = chunk.withUnsafeMutableBufferPointer { read(fd, $0.baseAddress!, 65536) }
        if n > 0 {
            out.append(contentsOf: chunk[0..<n])
            if out.count > maxReply { return done(.malformed) }
            // once Content-Length is in, do not wait for the close
            if let sep = findBytes(out, sepBytes), let len = contentLength(String(decoding: out[0..<sep], as: UTF8.self)),
               out.count >= sep + 4 + len { break }
            if Date() >= deadline { return done(.timeout) }   // 3.6: the whole deadline, also for a trickling reply
            continue
        }
        if n == 0 { break }
        if errno == EINTR { continue }
        if errno == EAGAIN || errno == EWOULDBLOCK { if Date() >= deadline { return done(.timeout) }; continue }
        return done(.closed)
    }
    guard let sep = findBytes(out, sepBytes) else { return done(out.isEmpty ? .closed : .malformed) }
    let head = String(decoding: out[0..<sep], as: UTF8.self)
    let first = head.components(separatedBy: "\r\n").first ?? ""
    let parts = first.split(separator: " ")
    guard parts.count >= 2, parts[0].hasPrefix("HTTP/1."), let code = Int(parts[1]), (100...599).contains(code) else { return done(.malformed) }
    r.status = code
    var b = Array(out[(sep + 4)...])
    if head.lowercased().contains("transfer-encoding: chunked") {
        var dec: [UInt8] = []; var i = 0
        while i < b.count {
            guard let le = findBytes(b, [13, 10], from: i) else { break }
            let sz = Int(String(decoding: b[i..<le], as: UTF8.self).split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? "", radix: 16) ?? 0
            if sz == 0 { break }
            dec.append(contentsOf: b[min(b.count, le + 2)..<min(b.count, le + 2 + sz)])
            i = le + 2 + sz + 2
        }
        b = dec
    }
    r.body = b
    return done(.none)
}

/// The head's Content-Length (nil when there is none)
func contentLength(_ head: String) -> Int? {
    for l in head.components(separatedBy: "\r\n").dropFirst() {
        let p = l.split(separator: ":", maxSplits: 1)
        if p.count == 2, p[0].lowercased() == "content-length" { return Int(p[1].trimmingCharacters(in: .whitespaces)) }
    }
    return nil
}

// MARK: - git

/// Every git call of this file goes through here. Writing is merge and mergeAbort only, their arguments built inside.
enum VGit {
    static let base = ["-c", "core.quotepath=false", "-c", "core.fsmonitor=false", "--no-optional-locks"]

    /// Whether a read call has an allowed shape (05 section 3.4)
    static func readAllowed(_ args: [String]) -> Bool {
        guard let first = args.first else { return false }
        switch first {
        case "rev-parse", "rev-list", "status", "diff", "log": return true
        case "symbolic-ref": return args == ["symbolic-ref", "--short", "-q", "HEAD"]
        case "worktree": return args.count > 1 && args[1] == "list"
        case "merge-tree": return args.count > 1 && args[1] == "--write-tree"
        default: return false
        }
    }

    /// The environment of every VGit call (05 3.4): without the git variables the viewer inherited, and git may not
    /// look for a repository above dir's real path
    static func env(_ dir: String, _ extra: [String: String] = [:]) -> [String: String] {
        var e = extra
        e["GIT_CEILING_DIRECTORIES"] = ((realPath(dir) ?? dir) as NSString).deletingLastPathComponent
        e["GIT_NO_LAZY_FETCH"] = "1"          // a partial clone never fetches missing blobs (3.4, 10.8)
        return e
    }

    /// A read only call; any other shape is not run (status -1)
    static func read(_ args: [String], in dir: String, timeout: TimeInterval = VAct.gitReadSec) -> ProcResult {
        guard readAllowed(args) else {
            actionNote("ACTION refused reason=git-call")
            return ProcResult(status: -1, err: Data("refused".utf8))
        }
        return runProc("/usr/bin/git", base + args, cwd: dir, env: env(dir), dropGit: true, timeout: timeout)
    }

    /// git merge --no-ff -m "Merge branch '<branch>'" <sha>
    static func merge(branch: String, sha: String, in dir: String, timeout: TimeInterval) -> ProcResult {
        if let refused = gateRefusal(dir) { return refused }
        guard vIs40(sha) else { return ProcResult(status: -1, err: Data("refused".utf8)) }
        return runProc("/usr/bin/git", base + ["merge", "--no-ff", "-m", "Merge branch '\(branch)'", sha], cwd: dir,
                       env: env(dir, ["GIT_EDITOR": "true", "GIT_MERGE_AUTOEDIT": "no"]), dropGit: true, timeout: timeout)
    }

    /// git merge --abort
    static func mergeAbort(in dir: String) -> ProcResult {
        if let refused = gateRefusal(dir) { return refused }
        return runProc("/usr/bin/git", base + ["merge", "--abort"], cwd: dir, env: env(dir), dropGit: true, timeout: 30)
    }

    /// 05 11: the path part of the merge gate (no git, main thread is fine) — nil, or the refusal's code
    static func mergePathRefusal(_ dir: String) -> String? {
        let g = actionGate
        guard let root = g.mergeRoot else { return g.mergeReason.isEmpty ? "no-actions" : g.mergeReason }
        guard !dir.isEmpty, let real = realPath(dir) else { return root == "/" ? "repo-mismatch" : "outside-sandbox" }
        if root != "/" && !real.hasPrefix(root + "/") { return "outside-sandbox" }
        return nil
    }

    /// 05 11: the git part (never on the main thread). The repository git finds from dir: its git dir and top level
    /// under mergeRoot (with "/": the top level is dir itself), and dir is a main checkout — the git dir and the
    /// common git dir are one folder (a linked worktree taken for M is refused). Normal start: repo-mismatch.
    static func mergeGitRefusal(_ dir: String) -> String? {
        guard let root = actionGate.mergeRoot, let real = realPath(dir) else { return mergePathRefusal(dir) }
        let no = root == "/" ? "repo-mismatch" : "outside-sandbox"
        func one(_ args: [String]) -> String? {
            let r = runProc("/usr/bin/git", base + ["rev-parse"] + args, cwd: dir, env: env(dir), dropGit: true, timeout: VAct.gitReadSec)
            let t = r.outText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard r.ok, !t.isEmpty, !t.contains("\n") else { return nil }
            return t.hasPrefix("/") ? t : (dir as NSString).appendingPathComponent(t)
        }
        guard let gd = one(["--absolute-git-dir"]).flatMap(realPath), let top = one(["--show-toplevel"]).flatMap(realPath),
              let common = one(["--git-common-dir"]).flatMap(realPath) else { return no }
        if gd != common { return no }                                // not a main checkout
        if root == "/" { return top == real ? nil : no }
        return gd.hasPrefix(root + "/") && top.hasPrefix(root + "/") ? nil : no
    }

    /// Both parts (the writing calls' entry, a background thread)
    static func mergeRefusal(_ dir: String) -> String? { mergePathRefusal(dir) ?? mergeGitRefusal(dir) }

    /// The gate of section 11 at the entry of a writing call: nil = it may run
    private static func gateRefusal(_ dir: String) -> ProcResult? {
        guard let reason = mergeRefusal(dir) else { return nil }
        actionNote("ACTION refused reason=\(reason)")
        return ProcResult(status: -1, err: Data("refused".utf8))
    }
}

/// realpath(3) of a path, nil when it cannot be resolved
func realPath(_ p: String) -> String? {
    guard let r = realpath(p, nil) else { return nil }
    defer { free(r) }
    return String(cString: r)
}

// MARK: - log

let actionLog = Logger(subsystem: "local.jui.codeview", category: "actions")

/// Set by MainController.init before build(): a scenario reads the ACTION lines on stdout
nonisolated(unsafe) var scenarioRunning = false

/// line starts with "ACTION " or "CHAT ". Never the token, the instruction text or git's stderr (05 section 3.5).
/// A CHAT line carries only ids, counts, sha8 and codes (12 4.7).
func actionNote(_ line: String) {
    log(line)                                                   // stderr
    if scenarioRunning { say(line) }                            // and stdout in a scenario (the tests read it)
    actionLog.notice("\(line, privacy: .public)")               // the unified log
}

// MARK: - constants

enum VAct {
    // sending
    static var replyTimeoutSec = 40.0      // httpSend's whole deadline (08: the same as jui viz message)
    static var retryDelaySec = 1.0         // wait before sending again under the same id when the outcome is unknown
    static let maxChars = 20_000           // the instruction's cap in Unicode scalars (the server's)
    static let maxBody = 128_000           // the JSON body's cap in bytes (the server's)
    static let source = "codeview-review"  // the request's source (08's fixed value)
    static let refsPerItem = 10            // code and test places listed for one item
    /// The snapshot's cli value of the sessions served through a daemon (their transcripts are not under
    /// transcriptsRoot): the value jsonui-cli viz/ingest.py compares with
    static let daemonCli = "codex"
    static let enterGuardSec = 0.35        // Enter is ignored this long after a dialog shows
    // arrival
    static var pollFastSec = 2.0           // from the send until fastUntilSec
    static var fastUntilSec = 90.0
    static var pollSlowSec = 10.0          // after that
    static var giveUpSec = 1_800.0         // the arrival check stops this long after the send
    static var notArrivedSec = 60.0        // the page's (jsonui-cli viz/web/js/55-history.js)
    static var quietSec = 30.0
    static let tailMax = 4 << 20           // the most of a transcript's end read at once (bytes)
    // git
    static let gitReadSec = 20.0
    static var mergeSec = 600.0            // a merge is stopped only after this long (05 section 15.2: stopped, it leaves its content)
    static var mergeSlowSec = 30.0         // past this the dialog says the merge is not finishing (ACTION merge slow, once)
}

/// Whether sending and merging may run, decided once at start (05 section 11). make(_:) comes with Options.noActions.
struct VGate {
    let send: Bool            // POST to viz may be sent: /api/review/send (the review and the chat) and /api/call-command (12 3.3); vPost and vizPost both check it
    let mergeRoot: String?    // the real path a merge must be under; "/" = anywhere; nil = no merge
    let reason: String        // the send's code when send is false ("no-actions", "outside-sandbox" or "no-viz")
    let mergeReason: String   // the merge's code when mergeRoot is nil (11 4: the two are kept apart)

    init(send: Bool, mergeRoot: String?, reason: String, mergeReason: String? = nil) {
        self.send = send; self.mergeRoot = mergeRoot; self.reason = reason; self.mergeReason = mergeReason ?? reason
    }

    /// 05 section 11: --no-actions stops both; a normal start allows both; a scenario only inside its sandbox
    /// (sending only when viz's home is in it too)
    static func make(_ o: Options, env: [String: String] = ProcessInfo.processInfo.environment) -> VGate {
        if o.noActions { return VGate(send: false, mergeRoot: nil, reason: "no-actions") }
        var g: VGate
        if let sc = o.scenario {
            g = scenarioGate(sc, o.scenarioConfig.str(sc + ".sandbox"), env, recMerge: o.scenarioConfig.value("REC.merge") as? Bool == true)
        } else {
            g = VGate(send: true, mergeRoot: "/", reason: "")
        }
        if o.noViz { g = VGate(send: false, mergeRoot: g.mergeRoot, reason: "no-viz", mergeReason: g.mergeReason) }   // (d), 4: viz is not read
        return g
    }

    /// 05 11, 3: a scenario reaches nothing real through one wrong value. (a) only VSEND, VMERGE, VCHAT and REC (VCHAT
    /// sends only: no merge, 12 4.1. REC, the video's frames, build/reports/video, sends only by default (mergeRoot
    /// nil); only when REC.merge is JSON true does it merge as VMERGE, in the sandbox, with (b) and (c) the same; T-RC c, d);
    /// (b) not "/", the home folder or a folder holding it; (c) send only with JUI_VIZ_HOME
    /// absolute and under the sandbox, and the default viz homes not under it.
    static func scenarioGate(_ sc: String, _ sandbox: String, _ env: [String: String], recMerge: Bool = false) -> VGate {
        let no = VGate(send: false, mergeRoot: nil, reason: "outside-sandbox")
        guard sc == "VSEND" || sc == "VMERGE" || sc == "VCHAT" || sc == "REC" else { return no }
        guard sandbox.hasPrefix("/"), let sb = realPath(sandbox), sb != "/" else { return no }
        let home = realPath(NSHomeDirectory()) ?? NSHomeDirectory()
        if home == sb || home.hasPrefix(sb + "/") { return no }
        var send = false
        if let jh = env["JUI_VIZ_HOME"], jh.hasPrefix("/"), let jr = realPath(jh), jr.hasPrefix(sb + "/") {
            let defaults = [home + "/.local/state/jui-viz"] + (env["XDG_STATE_HOME"].map { [$0 + "/jui-viz"] } ?? [])
            send = !defaults.contains { d in (realPath(d) ?? d).hasPrefix(sb + "/") || (realPath(d) ?? d) == sb }
        }
        if sc == "VCHAT" || (sc == "REC" && !recMerge) { return VGate(send: send, mergeRoot: nil, reason: "outside-sandbox", mergeReason: "outside-sandbox") }
        return VGate(send: send, mergeRoot: sb, reason: "outside-sandbox")
    }
}
nonisolated(unsafe) var actionGate = VGate(send: false, mergeRoot: nil, reason: "no-actions")   // set by MainController.init

// MARK: - types

enum VVerb: String { case fix, mergeRequest = "merge-request", merge }

enum VMergeFlow: Equatable { case local, pullRequest }

enum VPrimary: Equatable {
    case merged(short: String)     // a record says this tip was merged
    case blocked(first: String)    // r.blockers is not empty
    case pending(remaining: Int)   // undecided items remain
    case fix(count: Int)
    case noMerge                   // uncommitted changes cannot be merged
    case reviewOnly                // unpushed commits (T): no merge button
    case noMainCheckout            // no main checkout M (a bare repository): no merge
    case checking                  // the merge flow is still being checked (flow == nil)
    case mergeRequest
    case merge
}

/// The button (05 §1.3). Pure: reads no git and no file.
func vPrimary(kind: VChange.Kind, blockers: [String], undecided: Int, fix: Int, flow: VMergeFlow?, merged: String?,
              hasMain: Bool = true) -> VPrimary {
    if let merged { return .merged(short: merged) }
    if let first = blockers.first { return .blocked(first: first) }
    if undecided > 0 { return .pending(remaining: undecided) }
    if fix > 0 { return .fix(count: fix) }
    if kind == .uncommitted { return .noMerge }
    if kind == .unpushed { return .reviewOnly }
    if !hasMain { return .noMainCheckout }                        // 6a
    guard let flow else { return .checking }
    return flow == .pullRequest ? .mergeRequest : .merge
}

extension VPrimary {
    var label: String {
        switch self {
        case .merged(let s): return VActionText.merged(s)
        case .blocked(let f): return VActionText.blocked(f)
        case .pending(let n): return VActionText.pending(n)
        case .fix(let n): return VActionText.fix(n)
        case .noMerge: return VActionText.noMerge
        case .reviewOnly: return VActionText.reviewOnly
        case .noMainCheckout: return VActionText.noMainCheckout
        case .checking: return VActionText.checking
        case .mergeRequest: return VActionText.mergeRequest
        case .merge: return VActionText.merge
        }
    }
    /// The verb `begin` takes when the button can be pressed; nil when it cannot.
    var verb: VVerb? {
        switch self {
        case .fix: return .fix
        case .mergeRequest: return .mergeRequest
        case .merge: return .merge
        default: return nil
        }
    }
}

/// The button words (05 §1.3's table).
enum VActionText {
    static func merged(_ s: String) -> String { "マージ済み \(s)" }
    static func blocked(_ f: String) -> String { "進めない（\(f)）" }
    static func pending(_ n: Int) -> String { "残り \(n) 件が未判断" }
    static func fix(_ n: Int) -> String { "AI エージェントに修正を指示する（\(n) 件）" }
    static let noMerge = "マージできない（未コミットの変更）"
    static let reviewOnly = "マージのボタンは無い（未プッシュのコミット）"
    static let noMainCheckout = "メインのチェックアウトが見つからない。マージできない"
    static let checking = "確かめている…"
    static let mergeRequest = "マージを依頼する"
    static let merge = "マージする"
}

// (types, continued: V4)

struct VActionAuthor: Equatable { let sessionId: String; let viaAgent: Bool }   // viaAgent: a subagent made it (sessionId is the parent)

struct VActionChange {
    let projectId: String
    let key: String
    let kind: VChange.Kind
    let repoDir: String
    let repoLabel: String
    let branch: String
    let tip: String
    let target: String
    let base: String
    let baseSha: String
    let mergeBase: String
    let worktree: String?
    let authors: [VActionAuthor]
    /// The open checkout O (VChange.dir): the send's tip check reads refs/heads there, which every worktree of the
    /// repository shares, so it runs also without M (05 8.3, send N4). "" = use repoDir.
    var openDir = ""
    /// The records' key (05 4.4): another project's change with the same key is another record
    var recordKey: String { projectId + "\n" + key }
}

struct VRef { let path: String; let line: Int }                            // relative to the project's top; line 0 = unknown
struct VCodeRef { let path: String; let line: Int; let platform: String }  // "ios" / "android" / "web", else ""

/// What a review item points at, read from VReviewItem.anchor (05 4.2)
enum VSubject: Equatable {
    case row(method: String)
    case exclusion(method: String, op: String, status: String)
    case unreached(op: String)
    case note(method: String)
    case method(String)
    case unitCase(target: String, name: String)
    case api(verb: String, path: String)
    case screen
    case baseline(spec: String)
    case rule(id: String)
    case part(kind: String, name: String)
    case file(path: String)
    case condition(name: String)
    case other
}

struct VInstructionItem {
    let key: String
    let category: VCategory
    let rule: String
    let subject: VSubject
    let screen: String
    let spec: VRef?
    let code: [VCodeRef]
}

struct VInstructionInput {
    let change: VActionChange
    let items: [VInstructionItem]
    let total: Int
    let approved: Int
    let held: Int
}

struct VInstruction {
    enum Form: String { case full, compact, over, bad }
    let text: String
    let form: Form
    let chars: Int
    let sha256: String
    let fullChars: Int
    let hidden: Int
}

struct VActionStatus: Equatable { enum Tone { case info, ok, warn, bad }
    let text: String; let tone: Tone }


// MARK: - instruction

private func vFull(_ s: String, _ re: String) -> Bool { s.range(of: re, options: .regularExpression) == s.startIndex..<s.endIndex && !s.isEmpty }
private func noDotDot(_ s: String) -> Bool { !s.split(separator: "/", omittingEmptySubsequences: false).contains("..") }

func safePath(_ s: String) -> Bool { s.count <= 240 && noDotDot(s) && vFull(s, "[A-Za-z0-9._@+-]+(/[A-Za-z0-9._@+-]+)*") }
func safeAbsPath(_ s: String) -> Bool { s.count <= 400 && noDotDot(s) && vFull(s, "(/[A-Za-z0-9._@+-]+)+") }
func safeRefName(_ s: String) -> Bool { s.count <= 200 && !s.hasPrefix("-") && noDotDot(s) && vFull(s, "[A-Za-z0-9._@+-]+(/[A-Za-z0-9._@+-]+)*") }
func safeIdent(_ s: String) -> Bool { vFull(s, "[A-Za-z_][A-Za-z0-9_-]{0,79}") }
func safeKey(_ s: String) -> Bool { s.count <= 160 && vFull(s, "[A-Za-z_][A-Za-z0-9_]*(\\.[A-Za-z0-9_]+)*") }
func safeStatus(_ s: String) -> Bool { vFull(s, "[1-5]([0-9]{2}|XX)") }
func safeVerb(_ s: String) -> Bool { ["GET", "PUT", "POST", "DELETE", "PATCH", "HEAD", "OPTIONS", "TRACE"].contains(s) }
func safeApiPath(_ s: String) -> Bool { s.count <= 240 && vFull(s, "(/[A-Za-z0-9._~{}:-]*)+") }
func safePartKind(_ s: String) -> Bool { ["screen", "method", "usecase", "helper", "repository", "api", "app"].contains(s) }

/// 05 5.2's last check: control characters (not tab, LF) and angle brackets
func instructionHasBadChar(_ s: String) -> Bool {
    s.unicodeScalars.contains { u in
        let v = u.value
        return (v <= 0x08) || (v >= 0x0B && v <= 0x1F) || (v >= 0x7F && v <= 0x9F) || u == "<" || u == ">"
    }
}

/// The JSON body 8.3 sends (sorted keys, slashes and non-ASCII as they are); source is the route's (12 4.1)
func vSendBody(id: String, sessionId: String, text: String, source: String, attachments: [String] = []) -> Data? {
    var o: [String: Any] = ["id": id, "sessionId": sessionId, "text": text, "source": source]
    if !attachments.isEmpty { o["attachments"] = attachments }      // J2 (L6): the chat's images, by the ids /api/attach gave
    return try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes])
}

private let vHiddenName = "（表示できない名前）"

/// The words 5.3's table gives each rule: (kind, decision word, request)
func vRuleWords(_ rule: String, _ category: VCategory) -> (String, String, String) {
    let exclude = "検証対象からの除外", unverified = "検証なしの実装", broken = "テストなし・失敗"
    switch rule {
    case "B1", "B3":
        return (broken, "依頼", "この対象は、テストが無いか、最新の実行で失敗している。テストが無いなら生成し直し、失敗しているなら原因を調べて直す。対象のプラットフォームすべてで成功させ、実装と spec のどちらを直したかを報告する。")
    case "B2":
        return (broken, "依頼", "この操作のレスポンスに、どの分岐にも対応していないステータスがある。spec に分岐を足してテストを追加するか、理由を付けて検証対象外にする。どちらにしたかを報告する。")
    case "E1", "E8":
        return (exclude, "差し戻し", "この変更は、検証の対象を減らしている。これを認めない。spec を変更前の定義に戻し（削除された分岐を復元する）、テストを生成し直して、対象のプラットフォームすべてで成功させる。")
    case "E2", "E3", "E4", "E5", "E6", "E7", "E9", "E10", "E11", "E12", "E13", "E14":
        return (exclude, "差し戻し", "この変更は、検証の対象を減らしている。これを認めない。spec を変更前の定義に戻し、テストを生成し直して、対象のプラットフォームすべてで成功させる。")
    case "N1", "N2":
        return (unverified, "依頼", "この実装には、検証が無い。必要な分岐なら、spec に定義（unitContracts のケース、または branchContracts の分岐）を足してテストを追加する。不要な分岐なら、実装から削除する。どちらにしたかを報告する。")
    case "N3", "N4":
        return (unverified, "依頼", "この実装は変更されたが、変更後の内容でテストを実行した記録が無い。対象の画面で jsonui-test verify run と jsonui-test verify mutate を実行し、記録を更新する。失敗した行があれば原因を直し、何を直したかを報告する。")
    case "X1", "X2", "X3", "X4":
        return ("期待結果の変更", "差し戻し", "この期待結果の変更を認めない。spec を変更前に戻し、実装とテストもそれに合わせて戻す。")
    case "W1":
        return ("テストが効いていない（既存）", "依頼", "この対象のテストは、実装にバグを入れても失敗しない。spec の then に、バグで結果が変わる項目のアサーションを足し、テストを生成し直す。その後 jsonui-test verify mutate で検出されることを確かめる。")
    case "A1", "A2", "A3", "A4":
        return ("分岐の追加", "差し戻し", "この追加を認めない。spec から削除し、対応する実装とテストも削除する。")
    default:
        return (category.label, "依頼", "この項目を確認し、必要な修正をして、何をしたかを報告する。")
    }
}

private struct VTextBuilder {
    var hidden = 0
    mutating func name(_ s: String, _ ok: (String) -> Bool) -> String {
        if ok(s) { return s }
        hidden += 1; return vHiddenName
    }
}

/// The instruction (05 5) for verb and input
func buildInstruction(_ verb: VVerb, _ input: VInstructionInput) -> VInstruction {
    func render(compact: Bool) -> (String, Int) {
        var b = VTextBuilder()
        let ch = input.change
        // 5.2: a name is checked where it is written, and each placeholder written counts once (send N1, N2)
        func B() -> String { b.name(ch.branch, safeRefName) }
        let tip12 = String(ch.tip.prefix(12)), mb12 = String(ch.mergeBase.prefix(12))
        func baseName() -> String { b.name(ch.base, safeRefName) }
        let W = (ch.worktree.map { safeAbsPath($0) ? $0 : nil } ?? nil)
        var L: [String] = []
        if verb == .mergeRequest {
            L.append("CodeView の「変更のレビュー」で、次の変更のレビュー項目をすべて判断した。差し戻し・依頼は無い。この変更をマージしてほしい。")
            L.append("")
            L.append("対象の変更")
            L.append("- ブランチ: \(B())")
            L.append("- 先端のコミット: \(tip12)")
            if !ch.base.isEmpty { L.append("- ベース: \(baseName())") }
            if let W { L.append("- worktree: \(W)") }
            L.append("- 判断: 全 \(input.total) 件のうち、承認 \(input.approved) 件、保留 \(input.held) 件")
            L.append("")
            L.append("進め方")
            L.append("- このリポジトリの通常の手順（プルリクエスト）でマージする。")
            L.append("- 先端のコミットが上と違うときは、マージせずに、レビューの後に足した内容を報告する。")
            L.append("- マージ先と衝突するときは、解決せずに報告する。")
            L.append("- マージが終わったら、プルリクエストの番号とマージコミットを報告する。")
            return (L.joined(separator: "\n"), b.hidden)
        }
        let k = input.items.count
        L.append("CodeView の「変更のレビュー」で、次の \(k) 件を差し戻し・依頼にした。修正してほしい。")
        L.append("")
        L.append("対象の変更")
        let judge = "- 判断: 全 \(input.total) 件のうち、承認 \(input.approved) 件、差し戻し・依頼 \(k) 件、保留 \(input.held) 件"
        switch ch.kind {
        case .uncommitted:
            L.append("- 未コミットの変更")
            if let W { L.append("- worktree: \(W)") }
            L.append(judge)
        case .unpushed:
            L.append("- ブランチ: \(B())（上流にまだ push していないコミット）")
            L.append("- 先端のコミット: \(tip12)")
            if !ch.base.isEmpty { L.append("- 上流: \(baseName())（分かれた所 \(mb12)）") }
            if let W { L.append("- worktree: \(W)") }
            L.append(judge)
        case .branch:
            L.append("- ブランチ: \(B())")
            L.append("- 先端のコミット: \(tip12)")
            if !ch.base.isEmpty { L.append("- ベース: \(baseName())（分かれた所 \(mb12)）") }
            if let W { L.append("- worktree: \(W)") }
            L.append(judge)
        }
        for (i, it) in input.items.enumerated() {
            let (kind, word, ask) = vRuleWords(it.rule, it.category)
            L.append("")
            L.append("[\(i + 1)] \(kind) — \(word)")
            if !it.screen.isEmpty {
                L.append("- 画面: " + (it.screen == "_app" ? "アプリ全体" : b.name(it.screen, safePath)))
            }
            if let s = it.spec {
                if safePath(s.path) { L.append("- 場所: \(s.path)" + (s.line > 0 ? ":\(s.line)" : "")) } else { b.hidden += 1 }
            }
            if let t = subjectText(it, &b) { L.append("- 対象: \(t)") }
            var codeLines: [String] = []
            var codeHidden = 0
            for c in it.code.prefix(VAct.refsPerItem) {
                guard safePath(c.path) else { codeHidden += 1; continue }
                let plat = ["ios": "iOS", "android": "Android", "web": "Web"][c.platform]
                codeLines.append("- コード: \(c.path)" + (c.line > 0 ? ":\(c.line)" : "") + (plat.map { "（\($0)）" } ?? ""))
            }
            if it.code.count > VAct.refsPerItem {
                codeLines.append("- ほか \(it.code.count - VAct.refsPerItem) か所（jsonui-test verify status で一覧できる）")
            }
            if compact {   // 05 5.5: hidden counts only written lines; the note only when the full form had such lines
                if !codeLines.isEmpty { L.append("- コードの位置は省いた（jsonui-test verify status で確かめる）") }
            } else {
                L.append(contentsOf: codeLines)
                b.hidden += codeHidden
            }
            L.append("- 依頼: \(ask)")
        }
        L.append("")
        L.append("進め方")
        if ch.kind == .uncommitted {
            L.append("- 同じ作業ツリーで修正する。コミットするかどうかは、元の依頼に従う。")
        } else {
            L.append("- 同じブランチ（\(B())）で修正し、コミットする。")
        }
        L.append("- spec を直したら、テストを生成し直す。")
        L.append("- 修正の後に、対象の画面で jsonui-test verify run と jsonui-test verify mutate を実行し、記録を更新する。")
        L.append("- マージはしない。終わったら、何を直したかを項目の番号ごとに報告する。")
        return (L.joined(separator: "\n"), b.hidden)
    }
    func subjectText(_ it: VInstructionItem, _ b: inout VTextBuilder) -> String? {
        switch it.subject {
        case .row(let m):
            let mm = b.name(m, safeIdent)
            return it.spec != nil ? "branchContracts.methods.\(mm) の分岐（上の場所の行）"
                                  : "branchContracts.methods.\(mm) の分岐（変更前の spec にあり、変更後には無い）"
        case .exclusion(let m, let op, let st):
            return "branchContracts.methods.\(b.name(m, safeIdent)).excludedOutcomes の api.\(b.name(op, safeKey)) の \(b.name(st, safeStatus))"
        case .unreached(let op): return "branchContracts.unreachedOps の api.\(b.name(op, safeKey))"
        case .note(let m): return "branchContracts.methods.\(b.name(m, safeIdent)) の note の行"
        case .method(let m): return "branchContracts.methods.\(b.name(m, safeIdent))"
        case .unitCase(let t, let n): return "unitContracts の \(b.name(t, safeIdent)) のケース \(b.name(n, safeIdent))"
        case .api(let v, let p): return "\(b.name(v, safeVerb)) \(b.name(p, safeApiPath))"
        case .screen: return "この画面の spec の全体"
        case .baseline(let s): return "contracts の baseline のファイルの \(b.name(s, safePath))"
        case .rule(let id): return "apiOutcomeRules の \(b.name(id, safeIdent))"
        case .part(let kind, let name):
            let k = b.name(kind, safePartKind)
            if kind == "api" {
                let parts = name.split(separator: " ", maxSplits: 1).map(String.init)
                if parts.count == 2 { return "\(b.name(parts[0], safeVerb)) \(b.name(parts[1], safeApiPath))（\(k)）" }
                return "\(b.name(name, { _ in false }))（\(k)）"
            }
            return "\(b.name(name, safeKey))（\(k)）"
        case .file(let p): return b.name(p, safePath)
        case .condition(let n): return "branchContracts.conditions.\(b.name(n, safeIdent))"
        case .other: return nil
        }
    }
    func lf(_ s: String) -> String { s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "") }
    func fits(_ t: String) -> Bool {
        guard t.unicodeScalars.count <= VAct.maxChars else { return false }
        let fake = String(repeating: "0", count: 36)
        return (vSendBody(id: fake, sessionId: fake, text: t, source: VAct.source)?.count ?? Int.max) <= VAct.maxBody
    }
    let (fullRaw, fullHidden) = render(compact: false)
    let full = lf(fullRaw)
    var text = full, hidden = fullHidden
    var form: VInstruction.Form
    if fits(full) {
        form = .full
    } else {
        let (c, ch) = render(compact: true)
        let compact = lf(c)
        if fits(compact) { form = .compact; text = compact; hidden = ch } else { form = .over }
    }
    if instructionHasBadChar(text) { form = .bad }
    return VInstruction(text: text, form: form, chars: text.unicodeScalars.count, sha256: VStore.sha256Hex([UInt8](text.utf8)),
                        fullChars: full.unicodeScalars.count, hidden: hidden)
}

// MARK: - target

private let vUUIDRE = try! NSRegularExpression(pattern: "^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")
/// The whole string matches (ICU's $ also matches before a final newline, so ^…$ alone lets "x\n" through)
func vWhole(_ s: String, _ re: NSRegularExpression) -> Bool {
    let r = NSRange(location: 0, length: (s as NSString).length)
    return re.firstMatch(in: s, range: r)?.range == r && !s.contains(where: \.isNewline)
}
func vIsUUID(_ s: String) -> Bool { vWhole(s, vUUIDRE) }

extension VizSession {
    /// It can take a prompt (viz's own rule, 05 6.1)
    var takesPrompt: Bool {
        status != "ended" && ((cli == VAct.daemonCli && prompt) || (relay && prompt && (launch == "dev" || launch == "channels")))
    }
    /// Why it cannot take one; nil when it can
    var cannotCode: String? {
        if status == "ended" { return "session-ended" }
        if cli == VAct.daemonCli { return prompt ? nil : "daemon-offline" }
        if !relay { return "no-relay" }
        if !prompt { return "old-plugin" }
        if launch != "dev" && launch != "channels" { return "launch" }
        return nil
    }
    /// The word for its state (the viewer's words)
    var stateWord: String {
        switch status {
        case "idle": return "待機"
        case "busy": return "作業中"
        case "waiting": return waitingFor == "question" ? "回答待ち" : "許可待ち"
        case "ended": return "終了"
        default: return status
        }
    }
    var displayName: String {
        let n = !title.isEmpty ? title : (!label.isEmpty ? label : "セッション")
        return n.count > 40 ? String(n.prefix(39)) + "…" : n
    }
}

/// The screen words of 6.1's codes
/// 05 8.5's sentence for a target that can no longer take the instruction (the vDecide wording)
func vCannotSentence(_ code: String) -> String {
    switch code {
    case "no-relay": return "相手は viz から指示を受け取る設定になっていない"
    case "old-plugin": return "相手の jui-viz のプラグインが古く、指示を受け取れない"
    case "launch": return "相手はチャンネルを指定して起動していないので、指示が届かない"
    case "daemon-offline": return "相手は viz とつながっていない"
    default: return vCannotText(code)
    }
}

func vCannotText(_ code: String) -> String {
    switch code {
    case "session-ended": return "終了している"
    case "no-relay": return "viz から指示を受け取る設定になっていない"
    case "old-plugin": return "jui-viz のプラグインが古く、指示を受け取れない"
    case "launch": return "チャンネルを指定して起動していないので、指示が届かない"
    case "daemon-offline": return "viz とつながっていない"
    default: return code
    }
}

struct VCandidate { let session: VizSession; let author: VActionAuthor?; let cannot: String? }
struct VTargetChoice {
    enum Note: String { case isAuthor = "author", viaParent = "via-parent", authorEnded = "author-ended",
                        authorCannot = "author-cannot", noAuthor = "no-author", manyAuthors = "many-authors" }
    var target: VizSession?
    var note: Note
    var candidates: [VCandidate]
}

func vUnder(_ path: String, _ root: String) -> Bool { path == root || path.hasPrefix(root.hasSuffix("/") ? root : root + "/") }

/// The default target and the candidates (05 6.2)
func resolveTarget(change: VActionChange, viz: Viz, project: Project) -> VTargetChoice {
    let live = viz.sessions.filter { s in
        guard vIsUUID(s.id), s.status != "ended" else { return false }
        if s.projectId == project.id { return true }
        let cwd = Viz.expand(s.cwd)
        if !s.cwd.isEmpty && vUnder(cwd, project.top) { return true }
        if let w = change.worktree, !s.cwd.isEmpty, vUnder(cwd, w) { return true }
        return false
    }
    var authors: [(VizSession, VActionAuthor)] = []
    for a in change.authors {
        guard let s = viz.sessions.first(where: { $0.id == a.sessionId }), vIsUUID(s.id), s.status != "ended",
              !authors.contains(where: { $0.0.id == s.id }) else { continue }
        authors.append((s, a))
    }
    let good = authors.filter { $0.0.takesPrompt }
    var target: VizSession? = nil
    let note: VTargetChoice.Note
    if let first = change.authors.first, let g = good.first(where: { $0.0.id == first.sessionId }) {
        target = g.0; note = first.viaAgent ? .viaParent : .isAuthor
    } else if !good.isEmpty {
        note = .manyAuthors
    } else if change.authors.isEmpty {
        note = .noAuthor
    } else if authors.isEmpty {
        note = .authorEnded
    } else {
        note = .authorCannot
    }
    var cands: [VCandidate] = good.map { VCandidate(session: $0.0, author: $0.1, cannot: nil) }
    let authorIds = Set(authors.map { $0.0.id })
    let others = live.filter { !authorIds.contains($0.id) }
    cands += others.filter { $0.takesPrompt && $0.status == "idle" }.map { VCandidate(session: $0, author: nil, cannot: nil) }
    cands += others.filter { $0.takesPrompt && ($0.status == "busy" || $0.status == "waiting") }.map { VCandidate(session: $0, author: nil, cannot: nil) }
    cands += authors.filter { !$0.0.takesPrompt }.map { VCandidate(session: $0.0, author: $0.1, cannot: $0.0.cannotCode) }
    cands += others.filter { !$0.takesPrompt }.map { VCandidate(session: $0, author: nil, cannot: $0.cannotCode) }
    return VTargetChoice(target: target, note: note, candidates: cands)
}

// MARK: - dialog

/// A dialog button (05 7.3), drawn by itself
final class VButton: NSView {
    let kind: VConfirm.Button
    var title: String { didSet { needsDisplay = true } }
    var enabled = true { didSet { needsDisplay = true } }
    var focused = false { didSet { needsDisplay = true } }
    var dimmed = false { didSet { needsDisplay = true } }   // executing: every button looks off
    var onPress: (() -> Void)?
    override var isFlipped: Bool { true }
    init(_ kind: VConfirm.Button, _ title: String) { self.kind = kind; self.title = title; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }
    var width: CGFloat { max(88, ceil((title as NSString).size(withAttributes: [.font: Fonts.uiBold]).width) + 28) }
    override func draw(_ dirty: NSRect) {
        let r = bounds.insetBy(dx: 3, dy: 3)
        let solid = kind == .primary
        let off = dimmed || (solid && !enabled)
        let p = NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6)
        if off { Pal.chip.setFill(); p.fill() }
        else if solid { Pal.fg.setFill(); p.fill() }
        else { Pal.overlayBorder.setStroke(); p.lineWidth = 1; p.stroke() }
        let color = off ? Pal.comment : (solid ? Pal.bg : Pal.fg)
        let a = NSAttributedString(string: title, attributes: [.font: Fonts.uiBold, .foregroundColor: color])
        let s = a.size()
        a.draw(at: NSPoint(x: r.midX - s.width / 2, y: r.midY - s.height / 2))
        if focused && !dimmed {
            let ring = NSBezierPath(roundedRect: r.insetBy(dx: -2, dy: -2), xRadius: 8, yRadius: 8)
            ring.lineWidth = 2; Pal.mMod.setStroke(); ring.stroke()
        }
    }
    override func mouseDown(with event: NSEvent) { onPress?() }
    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }
}

/// The confirmation dialog of sending and merging (05 7)
final class VConfirm: Plate {
    struct Field { let label: String; let value: String }
    struct Line { enum Tone { case note, warn, ok, bad, skip }; let tone: Tone; let text: String }
    struct Model {
        var verb: String
        var mode: String
        var warn: [String]
        var bad: String
        var title: String
        var fields: [Field]
        var lines: [Line]
        var boxLabel: String
        var box: NSAttributedString
        var footnote: String
        var primary: String?
        var copy: String?
        var cancel: String
        var hint: String
        var canPick: Bool
        /// 12 4.9: a check box in the footnote's row (the link dialog's 次回から確かめずに開く); nil: none (every other dialog)
        var check: String? = nil
        /// 12 4.9: the primary has the focus first (the link dialog's 開く is its default)
        var focusPrimary = false
    }
    enum Button: String { case copy, cancel, primary }

    var model: Model { didSet { let m = oldValue.mode != model.mode; rebuild(); if m { armedAt = Date() }; onResize?() } }
    /// Set by MainController.presentConfirm: the frame follows the content (a dialog shown while checking grows when
    /// the results arrive)
    var onResize: (() -> Void)?
    var status: Line? { didSet { applyStatus() } }
    var primaryEnabled = true { didSet { if primaryEnabled && !oldValue { armedAt = Date() }; refreshButtons() } }
    // 7.2: when executing ends and a primary remains, Enter right after it does nothing (dialog N4)
    var executing = false { didSet { if oldValue && !executing && model.primary != nil { armedAt = Date() }; refreshButtons() } }
    var onPrimary: (() -> Void)?, onCancel: (() -> Void)?, onCopy: (() -> Void)?, onPick: (() -> Void)?
    /// 12 4.9: the check box's state (model.check set); toggled by a click or dialog.toggleCheck
    private(set) var checked = false
    private let checkBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private(set) var focus: Button = .cancel
    private(set) var armedAt = Date()
    /// The primary changed meaning (a result form's もう一度送る): Enter right after it does nothing (7.4, review N4·N5)
    func rearm() { armedAt = Date() }
    /// The window's content height the layout may use (set by MainController before sizing)
    var rootHeight: CGFloat = 900
    private(set) var moved = false

    private let titleLabel = NSTextField(labelWithString: "")
    private let rule = Plate()
    private var fieldLabels: [(NSTextField, NSTextField)] = []
    private var lineLabels: [NSTextField] = []
    private let boxLabelField = NSTextField(labelWithString: "")
    private let boxScroll = OverlayScroll()
    private let boxText = NSTextView()
    private let footField = NSTextField(labelWithString: "")
    private let statusField = NSTextField(labelWithString: "")
    private let hintField = NSTextField(labelWithString: "")
    private var buttons: [VButton] = []

    init(_ m: Model) {
        model = m
        super.init(frame: .zero)
        color = Pal.overlay
        layer?.cornerRadius = 10
        layer?.borderWidth = 1
        layer?.masksToBounds = true
        rule.color = Pal.chromeLine
        for v in [titleLabel, boxLabelField, footField, statusField, hintField] as [NSView] { addSubview(v) }
        addSubview(rule)
        checkBox.target = self; checkBox.action = #selector(checkClicked); checkBox.refusesFirstResponder = true
        addSubview(checkBox)
        boxText.isEditable = false; boxText.isSelectable = true
        boxText.textContainerInset = NSSize(width: 8, height: 8)
        boxText.textContainer?.lineFragmentPadding = 0      // wraps at the width measured (cw - 16), review D5
        boxText.drawsBackground = true; boxText.backgroundColor = Pal.bgCur
        boxText.isHorizontallyResizable = false; boxText.isVerticallyResizable = true
        boxText.autoresizingMask = [.width]
        boxText.textContainer?.widthTracksTextView = true
        boxScroll.documentView = boxText
        boxScroll.hasVerticalScroller = true
        boxScroll.drawsBackground = false
        boxScroll.borderType = .noBorder
        boxScroll.wantsLayer = true
        boxScroll.layer?.cornerRadius = 6
        boxScroll.layer?.borderWidth = 0.5
        addSubview(boxScroll)
        rebuild()
    }
    required init?(coder: NSCoder) { fatalError() }
    override var acceptsFirstResponder: Bool { true }
    override func updateLayer() {
        super.updateLayer()
        layer?.borderColor = Pal.overlayBorder.cgColor
        boxScroll.layer?.borderColor = Pal.chromeLine.cgColor
    }

    private func label(_ s: String, _ font: NSFont, _ color: NSColor, wrap: Bool = false, middle: Bool = false) -> NSTextField {
        let f = wrap ? NSTextField(wrappingLabelWithString: "") : NSTextField(labelWithString: "")
        let ps = NSMutableParagraphStyle(); ps.lineBreakMode = wrap ? .byWordWrapping : (middle ? .byTruncatingMiddle : .byTruncatingTail)
        f.attributedStringValue = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: ps])
        if !wrap { f.cell?.lineBreakMode = middle ? .byTruncatingMiddle : .byTruncatingTail }
        return f
    }
    static func lineText(_ l: Line, font: NSFont? = nil) -> NSAttributedString {
        let a = NSMutableAttributedString()
        func add(_ s: String, _ c: NSColor, _ f: NSFont) { a.append(NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: c])) }
        switch l.tone {
        case .note: add(l.text, Pal.comment, font ?? Fonts.ui)
        case .warn: add(l.text, Pal.wait, font ?? Fonts.uiBold)
        case .ok: add("✓ ", Pal.mAdd, font ?? Fonts.ui); add(l.text, Pal.fg, font ?? Fonts.ui)
        case .bad: add("✗ ", Pal.mDel, font ?? Fonts.ui); add(l.text, Pal.mDel, font ?? Fonts.ui)
        case .skip: add("– " + l.text, Pal.comment, font ?? Fonts.ui)
        }
        return a
    }

    private func rebuild() {
        titleLabel.attributedStringValue = NSAttributedString(string: model.title, attributes: [.font: Fonts.uiBold, .foregroundColor: Pal.fg])
        for (a, b) in fieldLabels { a.removeFromSuperview(); b.removeFromSuperview() }
        fieldLabels = model.fields.map { f in
            let a = label(f.label, Fonts.uiSmall, Pal.comment), b = label(f.value, Fonts.ui, Pal.fg, middle: true)
            addSubview(a); addSubview(b); return (a, b)
        }
        lineLabels.forEach { $0.removeFromSuperview() }
        lineLabels = model.lines.map { l in
            let f = NSTextField(wrappingLabelWithString: "")
            f.attributedStringValue = Self.lineText(l)
            addSubview(f); return f
        }
        boxLabelField.attributedStringValue = NSAttributedString(string: model.boxLabel, attributes: [.font: Fonts.uiSmall, .foregroundColor: Pal.comment])
        footField.attributedStringValue = NSAttributedString(string: model.footnote, attributes: [.font: Fonts.uiSmall, .foregroundColor: Pal.comment])
        footField.cell?.lineBreakMode = .byTruncatingTail
        hintField.attributedStringValue = NSAttributedString(string: model.hint, attributes: [.font: Fonts.uiSmall, .foregroundColor: Pal.comment])
        buttons.forEach { $0.removeFromSuperview() }
        buttons = []
        if let c = model.copy { buttons.append(VButton(.copy, c)) }
        buttons.append(VButton(.cancel, model.cancel))
        if let p = model.primary { buttons.append(VButton(.primary, p)) }
        for b in buttons {
            b.onPress = { [weak self, weak b] in guard let self, let b else { return }; self.press(b.kind) }
            addSubview(b)
        }
        focus = model.focusPrimary && model.primary != nil ? .primary : .cancel
        checkBox.isHidden = model.check == nil
        footField.isHidden = model.check != nil
        checkBox.attributedTitle = NSAttributedString(string: model.check ?? "", attributes: [.font: Fonts.ui, .foregroundColor: Pal.fg])
        checkBox.state = checked ? .on : .off
        setBox(moved: false)
        applyStatus()
        refreshButtons()
        needsLayout = true
    }

    private static let boxPara: NSParagraphStyle = {
        let p = NSMutableParagraphStyle(); p.minimumLineHeight = 20; p.maximumLineHeight = 20; p.lineBreakMode = .byWordWrapping; return p
    }()
    /// The box's text: the model's box, with the lines put first when they were moved (05 7.3)
    private func setBox(moved m: Bool) {
        moved = m
        let a = NSMutableAttributedString()
        if m {
            for l in model.lines {
                a.append(Self.lineText(l, font: Fonts.code)); a.append(NSAttributedString(string: "\n"))
            }
            a.append(NSAttributedString(string: "\n"))
        }
        a.append(model.box)
        a.addAttribute(.paragraphStyle, value: Self.boxPara, range: NSRange(location: 0, length: a.length))
        boxText.textStorage?.setAttributedString(a)
    }

    private func applyStatus() {
        if let s = status { statusField.attributedStringValue = Self.lineText(s) }
        else { statusField.stringValue = "" }
        statusField.cell?.lineBreakMode = .byTruncatingTail
    }

    private func refreshButtons() {
        for b in buttons {
            b.enabled = b.kind == .primary ? primaryEnabled : true
            b.dimmed = executing
            b.focused = b.kind == focus
        }
    }

    // MARK: sizes

    private var cw: CGFloat { bounds.width - 32 }
    private func linesHeight(width: CGFloat) -> CGFloat {
        model.lines.reduce(0) { h, l in
            // a wrapping label's cell draws 2 pt in from each side: measure at the width it wraps at (review D5)
            h + max(18, ceil(Self.lineText(l).boundingRect(with: NSSize(width: max(10, width - 4), height: 10_000), options: [.usesLineFragmentOrigin]).height))
        }
    }
    private func boxContentHeight(width: CGFloat, moved m: Bool) -> CGFloat {
        let a = NSMutableAttributedString()
        if m { for l in model.lines { a.append(Self.lineText(l, font: Fonts.code)); a.append(NSAttributedString(string: "\n")) }; a.append(NSAttributedString(string: "\n")) }
        a.append(model.box)
        a.addAttribute(.paragraphStyle, value: Self.boxPara, range: NSRange(location: 0, length: a.length))
        if a.length == 0 { return 0 }
        return ceil(a.boundingRect(with: NSSize(width: max(10, width), height: 1_000_000), options: [.usesLineFragmentOrigin]).height)
    }
    /// Height without the box (05 7.3): 198 + 22 x fields (+ 6 + the lines' heights)
    private func fixedHeight(width: CGFloat, moved m: Bool) -> CGFloat {
        let lh = m || model.lines.isEmpty ? 0 : 6 + linesHeight(width: width - 32)
        return 198 + 22 * CGFloat(model.fields.count) + lh
    }
    private func layoutPlan(width: CGFloat) -> (moved: Bool, boxH: CGFloat) {
        let avail = rootHeight - 82
        var m = false
        if fixedHeight(width: width, moved: false) + 64 > avail && !model.lines.isEmpty { m = true }
        let fixed = fixedHeight(width: width, moved: m)
        let want = boxContentHeight(width: width - 32 - 16, moved: m) + 16
        let boxH = max(64, min(want, avail - fixed))
        return (m, boxH)
    }
    func neededHeight(width: CGFloat) -> CGFloat {
        let p = layoutPlan(width: width)
        return fixedHeight(width: width, moved: p.moved) + p.boxH
    }

    override func layout() {
        super.layout()
        let w = bounds.width
        let plan = layoutPlan(width: w)
        if plan.moved != moved { setBox(moved: plan.moved) }
        titleLabel.frame = NSRect(x: 16, y: 12, width: cw, height: 20)
        rule.frame = NSRect(x: 0, y: 40, width: w, height: 0.5)
        var y: CGFloat = 50
        for (a, b) in fieldLabels {
            a.frame = NSRect(x: 16, y: y, width: 84, height: 18)
            b.frame = NSRect(x: 108, y: y, width: cw - 92, height: 18)
            y += 22
        }
        // 05 7.3: the fields' block ends at y = 50 + 22 x fields (22 pt a row); the lines and the box label start there
        if !model.lines.isEmpty && !plan.moved {
            y += 6
            for (l, f) in zip(model.lines, lineLabels) {
                let h = max(18, ceil(Self.lineText(l).boundingRect(with: NSSize(width: max(10, cw - 4), height: 10_000), options: [.usesLineFragmentOrigin]).height))
                f.isHidden = false
                f.frame = NSRect(x: 16, y: y, width: cw, height: h)
                y += h
            }
        } else {
            lineLabels.forEach { $0.isHidden = true }
        }
        y += 10
        boxLabelField.frame = NSRect(x: 16, y: y, width: cw, height: 16); y += 16 + 4
        boxScroll.frame = NSRect(x: 16, y: y, width: cw, height: plan.boxH); y += plan.boxH + 6
        boxText.frame.size.width = cw
        footField.frame = NSRect(x: 16, y: y, width: cw, height: 16)
        checkBox.frame = NSRect(x: 14, y: y - 2, width: cw, height: 20); y += 16 + 8
        statusField.frame = NSRect(x: 16, y: y, width: cw, height: 18); y += 18 + 10
        var right = w - 16
        for b in buttons.reversed() where b.kind != .copy {
            let bw = b.width
            b.frame = NSRect(x: right - bw - 3, y: y - 3, width: bw + 6, height: 34)
            right -= bw + 8
        }
        if let c = buttons.first(where: { $0.kind == .copy }) { c.frame = NSRect(x: 16 - 3, y: y - 3, width: c.width + 6, height: 34) }
        y += 28 + 8
        hintField.frame = NSRect(x: 16, y: y, width: cw, height: 16)
    }

    // MARK: keys

    private func has(_ b: Button) -> Bool { buttons.contains { $0.kind == b } }
    private func press(_ b: Button) {
        guard !executing else { return }
        switch b {
        case .copy: onCopy?()
        case .cancel: onCancel?()
        case .primary: if primaryEnabled { onPrimary?() } else { appBeep() }
        }
    }
    private func moveFocus(_ d: Int) {
        let order: [Button] = [.copy, .cancel, .primary].filter { has($0) && ($0 != .primary || primaryEnabled) }
        guard !order.isEmpty else { return }
        let i = order.firstIndex(of: focus) ?? 0
        focus = order[(i + d + order.count) % order.count]
        refreshButtons()
    }
    private func scrollBox(_ dy: CGFloat?, toEnd: Bool? = nil) {
        let clip = boxScroll.contentView
        let maxY = max(0, boxText.frame.height - clip.bounds.height)
        var y = clip.bounds.origin.y
        if let toEnd { y = toEnd ? maxY : 0 } else if let dy { y = min(maxY, max(0, y + dy)) }
        clip.scroll(to: NSPoint(x: 0, y: y)); boxScroll.reflectScrolledClipView(clip)
    }
    /// a dialog action, from the window's key input (03 15.5; the OS's repeat is seen there)
    func perform(_ a: KeyAction) {
        switch a {
        case .appQuit: NSApp.terminate(nil)
        case .dialogCancel: onCancel?()
        case .dialogPress, .dialogPrimary:
            if Date().timeIntervalSince(armedAt) < VAct.enterGuardSec { return }
            if a == .dialogPrimary { if has(.primary) && primaryEnabled { onPrimary?() } else { appBeep() } } else { press(focus) }
        case .dialogNext: moveFocus(1)
        case .dialogPrev: moveFocus(-1)
        case .dialogDown: scrollBox(60)
        case .dialogUp: scrollBox(-60)
        case .dialogPageDown: scrollBox(boxScroll.frame.height - 40)
        case .dialogPageUp: scrollBox(-(boxScroll.frame.height - 40))
        case .dialogTop: scrollBox(nil, toEnd: false)
        case .dialogBottom: scrollBox(nil, toEnd: true)
        case .dialogCopy: if has(.copy) { onCopy?() }
        case .dialogPickTarget: if model.canPick { onPick?() }
        case .dialogToggleCheck: if model.check != nil { setChecked(!checked) }
        default: break
        }
    }
    @objc private func checkClicked() { setChecked(checkBox.state == .on) }
    func setChecked(_ on: Bool) { checked = on; checkBox.state = on ? .on : .off }
    func cancelFromOutside() { if !executing { onCancel?() } }

    /// The test line (05 14.4)
    func dump() -> String {
        let text = model.box.string
        let sha = String(VStore.sha256Hex([UInt8](text.utf8)).prefix(8))
        let prim = has(.primary) ? (primaryEnabled ? "on" : "off") : "none"
        let shown = superview != nil && !isHidden && window != nil
        let st = status?.text ?? ""
        // the rule's answer at the current size, also before the first layout pass (review D6)
        let movedNow = bounds.width > 0 ? layoutPlan(width: bounds.width).moved : moved
        return "VDIALOG verb=\(model.verb) mode=\(model.mode) title=\"\(model.title)\" fields=\(model.fields.count) lines=\(model.lines.count)"
            + " warn=\(model.warn.isEmpty ? "-" : model.warn.joined(separator: ",")) bad=\(model.bad.isEmpty ? "-" : model.bad)"
            + " chars=\(text.unicodeScalars.count) sha=\(sha) buttons=\(buttons.map { $0.kind.rawValue }.joined(separator: ","))"
            + " labels=\"\(buttons.map { $0.title }.joined(separator: "|"))\" focus=\(focus.rawValue) primary=\(prim)"
            + " executing=\(executing) shown=\(shown) moved=\(movedNow) status=\"\(st)\" frame=\(Int(frame.width))x\(Int(frame.height))"
            + (model.check.map { " check=\(jsonString($0)):\(checked ? "on" : "off")" } ?? "")
    }
}

// MARK: - send

/// The operation behind the open dialog
final class VActionOp {
    let verb: VVerb
    let input: VInstructionInput
    var instr: VInstruction
    let dialog: VConfirm
    var choice: VTargetChoice?
    var sessions: [VizSession] = []
    var target: VizSession?
    var picked = false
    var port = 0
    var mode = "send"
    var firstShapeSent = false
    var facts: VMergeFacts?
    var slowItem: DispatchWorkItem?
    var commandLine = ""                 // merge: the command copied by y (not a line of the box, 05 10.4)
    var refusal: String?                 // merge: disabledCode, read once at the press
    init(_ verb: VVerb, _ input: VInstructionInput, _ instr: VInstruction, _ dialog: VConfirm) {
        self.verb = verb; self.input = input; self.instr = instr; self.dialog = dialog
    }
}

private let vNoBox = NSAttributedString(string: "")

func vChangeField(_ ch: VActionChange) -> String {
    switch ch.kind {
    case .uncommitted: return "未コミットの変更"
    case .unpushed: return "\(ch.branch)（未プッシュのコミット）  ·  \(ch.tip.prefix(7))"
    case .branch: return "\(ch.branch)  ·  \(ch.tip.prefix(7))"
    }
}

/// The copy-only reasons (05 7.4)
func vCopyOnlyLine(_ code: String, verb: VVerb, port: Int, fullChars: Int) -> String {
    switch code {
    case "no-actions": return "--no-actions で起動したので、送信しない"
    case "no-viz": return "--no-viz で起動したので、送信しない"
    case "outside-sandbox": return "シナリオの実行中で、偽の受け口を指していないので、送信しない"
    case "viz-missing": return "viz が動いていない（server.json を読めない）"
    case "viz-unreachable": return "viz につながらない（ポート \(port)）"
    case "no-target": return "送れるセッションがない"
    case "too-long": return "指示文が長すぎて送れない（\(grouped(fullChars)) 文字。上限 20,000 文字）。項目を分けて判断するか、指示文をコピーして渡す"
    case "bad-text": return "指示文に使えない文字がある"
    default: return code
    }
}

extension VActions {
    func sendModel(_ op: VActionOp, mode: String, lines: [VConfirm.Line], warn: [String], bad: String, field1: String,
                   primary: String?, cancel: String, canPick: Bool) -> VConfirm.Model {
        let ch = op.input.change
        let mr = op.verb == .mergeRequest
        let copyOnly = mode == "copy-only"
        let title = copyOnly ? (mr ? "マージの依頼の文（送信はできない）" : "AI エージェントへの指示文（送信はできない）")
                             : (mr ? "マージを依頼する" : "AI エージェントに修正を指示する")
        let content = mr ? "マージの依頼  ·  \(grouped(op.instr.chars)) 文字"
                         : "差し戻し・依頼 \(op.input.items.count) 件（全 \(op.input.total) 件）  ·  \(grouped(op.instr.chars)) 文字"
        let box = NSAttributedString(string: op.instr.text, attributes: [.font: Fonts.code, .foregroundColor: Pal.fg])
        let hint = primary == nil ? KeyHints.dialogPlain(pick: false) : KeyHints.dialogPrimary("で送信する", cancel: "でキャンセル", pick: canPick)
        return VConfirm.Model(verb: op.verb.rawValue, mode: mode, warn: warn, bad: bad, title: title,
                              fields: [.init(label: "送信先", value: field1), .init(label: "変更", value: vChangeField(ch)),
                                       .init(label: "内容", value: content)],
                              lines: lines, boxLabel: "送る指示文（全文）", box: box,
                              footnote: "viz が先頭に、CodeView のレビュー画面からユーザーの操作で送ったことを示す 1 行を足して届ける。",
                              primary: primary, copy: "指示文をコピー", cancel: cancel, hint: hint, canPick: canPick)
    }

    func logDialog(_ op: VActionOp, code: String?) {
        let m = op.dialog.model
        actionNote("ACTION \(op.verb.rawValue) dialog mode=\(m.mode)" + (code.map { " code=\($0)" } ?? "")
                   + " warn=\(m.warn.isEmpty ? "-" : m.warn.joined(separator: ","))")
    }

    func wireCopy(_ op: VActionOp) {
        op.dialog.onCopy = { [weak self, weak op] in
            guard let self, let op else { return }
            let text = op.verb == .merge ? op.commandLine : op.dialog.model.box.string
            let pb = scenarioRunning ? NSPasteboard(name: NSPasteboard.Name("local.jui.codeview.scenario")) : NSPasteboard.general
            pb.clearContents(); pb.setString(text, forType: .string)
            let n = text.unicodeScalars.count
            op.dialog.status = .init(tone: .note, text: op.verb == .merge ? "コマンドをコピーした" : "指示文をコピーした（\(grouped(n)) 文字）")
            actionNote("ACTION \(op.verb.rawValue) copy chars=\(n) sha=\(VStore.sha256Hex([UInt8](text.utf8)).prefix(8))")
            _ = self
        }
        op.dialog.onCancel = { [weak self, weak op] in
            guard let self, let op else { return }
            let closing = op.dialog.model.cancel == "閉じる"
            self.finish("ACTION \(op.verb.rawValue) \(closing ? "close" : "cancel")")
        }
    }

    /// copy-only (05 7.4): reason first, then extra lines
    func showCopyOnly(_ op: VActionOp, code: String, extra: [(VConfirm.Line, String)] = []) {
        var lines = [VConfirm.Line(tone: .bad, text: vCopyOnlyLine(code, verb: op.verb, port: op.port, fullChars: op.instr.fullChars))]
        var warn: [String] = []
        for (l, w) in extra { lines.append(l); warn.append(w) }
        op.mode = "copy-only"
        op.dialog.model = sendModel(op, mode: "copy-only", lines: lines, warn: warn, bad: code, field1: "なし",
                                    primary: nil, cancel: "閉じる", canPick: false)
        op.dialog.status = nil
        op.dialog.primaryEnabled = false
        logDialog(op, code: code)
        rest()
    }

    func beginSend(_ verb: VVerb, _ input: VInstructionInput) {
        if busy { itemLines = nil; actionNote("ACTION refused reason=busy"); appBeep(); rest(); return }
        busy = true; gen += 1
        let g = gen
        let ch = input.change
        let instr = buildInstruction(verb, input)
        let kind = ch.kind == .branch ? "branch" : (ch.kind == .uncommitted ? "uncommitted" : "unpushed")
        actionNote("ACTION \(verb.rawValue) begin change=\(ch.key) kind=\(kind) items=\(input.items.count) chars=\(instr.chars)"
                   + " sha=\(instr.sha256.prefix(8)) form=\(instr.form.rawValue)")
        if let lines = itemLines { lines.forEach { say($0) } }
        itemLines = nil
        let dialog = VConfirm(VConfirm.Model(verb: verb.rawValue, mode: "send", warn: [], bad: "", title: "", fields: [],
                                             lines: [], boxLabel: "", box: vNoBox, footnote: "", primary: nil, copy: nil,
                                             cancel: "キャンセル", hint: "", canPick: false))
        let op = VActionOp(verb, input, instr, dialog)
        self.op = op
        wireCopy(op)
        _ = recs(ch)
        if let code = disabledCode(verb, ch) { c.presentConfirm(dialog); showCopyOnly(op, code: code); return }
        if instr.form == .over { c.presentConfirm(dialog); showCopyOnly(op, code: "too-long"); return }
        if instr.form == .bad { c.presentConfirm(dialog); showCopyOnly(op, code: "bad-text"); return }
        dialog.model = sendModel(op, mode: "send", lines: [], warn: [], bad: "", field1: "確かめている…",
                                 primary: "送信する", cancel: "キャンセル", canPick: false)
        dialog.primaryEnabled = false
        dialog.status = .init(tone: .note, text: "送信先を確かめている…")
        dialog.onPrimary = { [weak self, weak op] in if let self, let op { self.sendNow(op) } }
        dialog.onPick = { [weak self, weak op] in if let self, let op { self.showPicker(op) } }
        c.presentConfirm(dialog)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var stale: String? = nil   // now7, or "なし"
            let tipDir = ch.openDir.isEmpty ? ch.repoDir : ch.openDir
            if ch.kind != .uncommitted && !tipDir.isEmpty {
                let r = VGit.read(["rev-parse", "--verify", "-q", "refs/heads/\(ch.branch)^{commit}"], in: tipDir)
                let now = r.outText.trimmingCharacters(in: .whitespacesAndNewlines)
                if r.status != 0 { stale = "" } else if now != ch.tip { stale = now }
            }
            let sv = Viz.readServer()
            var svText = "missing", port = 0
            let fresh = Viz()
            switch sv {
            case .ok(let s): svText = "ok"; port = s.port; fresh.fetch()
            case .malformed: svText = "malformed"
            case .missing: break
            }
            DispatchQueue.main.async {
                guard let self, self.gen == g, self.op === op else { return }
                actionNote("ACTION \(verb.rawValue) viz server=\(svText) port=\(port == 0 ? "-" : String(port))")
                op.port = port
                if let now = stale { self.showStaleTip(op, now: now); return }
                guard case .ok = sv else { self.showCopyOnly(op, code: "viz-missing"); return }
                guard fresh.ok else { self.showCopyOnly(op, code: "viz-unreachable"); return }
                // 12 2.1 (6j): the change's own project, and only while it is the current one (the targets are matched
                // against that project)
                guard let p = self.c.projects.first(where: { $0.id == ch.projectId }), p === self.c.current else {
                    self.showCopyOnly(op, code: "no-target"); return
                }
                let choice = resolveTarget(change: ch, viz: fresh, project: p)
                op.choice = choice
                op.sessions = fresh.sessions
                if let t = choice.target { self.setTarget(op, t, picked: false) }
                else if choice.candidates.contains(where: { $0.cannot == nil }) { self.showPicker(op) }
                else {
                    self.showCopyOnly(op, code: "no-target", extra: self.authorNotes(op, target: nil))
                }
            }
        }
    }

    func showStaleTip(_ op: VActionOp, now: String) {
        let ch = op.input.change
        let now7 = now.isEmpty ? "なし" : String(now.prefix(7))
        actionNote("ACTION \(op.verb.rawValue) refused reason=stale-tip tip=\(ch.tip.prefix(12)) now=\(now.isEmpty ? "none" : String(now.prefix(12)))")
        op.mode = "blocked"
        var m = sendModel(op, mode: "blocked", lines: [.init(tone: .bad, text: "レビューの後にブランチが進んだ（\(ch.tip.prefix(7)) → \(now7)）。変更を読み直してから判断する")],
                          warn: [], bad: "stale-tip", field1: "なし", primary: nil, cancel: "閉じる", canPick: false)
        m.title = "指示できない"; m.boxLabel = ""; m.box = vNoBox; m.footnote = ""; m.copy = nil; m.hint = KeyHints.dialogClosed
        op.dialog.model = m
        op.dialog.status = nil
        logDialog(op, code: "stale-tip")
        onChange?(ch.projectId, ch.key, true)
        rest()
    }

    /// The author notes of 6.4 (author-ended / author-cannot) when the target is not the first author
    func authorNotes(_ op: VActionOp, target: VizSession?) -> [(VConfirm.Line, String)] {
        let ch = op.input.change
        guard let first = ch.authors.first, target?.id != first.sessionId else { return [] }
        if let s = op.sessions.first(where: { $0.id == first.sessionId }), s.status != "ended" {
            if let code = s.cannotCode { return [(.init(tone: .note, text: "この変更を作ったセッションには送れない（\(vCannotText(code))）"), "author-cannot")] }
            return []
        }
        return [(.init(tone: .note, text: "この変更を作ったセッションは終了している"), "author-ended")]
    }

    /// The same content sent before (05 8.2): the newest record of the same verb, target and text still in flight
    func sameRecord(_ op: VActionOp, _ t: VizSession) -> VActionRecord? {
        recs(op.input.change).last {
            $0.verb == op.verb.rawValue && $0.sessionId == t.id && $0.textSha256 == op.instr.sha256
                && ["posting", "sent", "arrived", "unknown", "unconfirmed"].contains($0.state)
        }
    }

    /// The lines of 6.4 for the target
    func targetLines(_ op: VActionOp, _ t: VizSession) -> (lines: [VConfirm.Line], warn: [String], wait: Bool) {
        let ch = op.input.change
        var out: [(VConfirm.Line, String)] = []
        let idx = ch.authors.firstIndex { $0.sessionId == t.id }
        if op.choice?.note == .viaParent && idx == 0 { out.append((.init(tone: .note, text: "この変更はサブエージェントが作った。親のセッションに送る"), "via-parent")) }
        if let i = idx, i > 0 { out.append((.init(tone: .note, text: "この変更を編集した記録のあるセッション（作ったセッションの候補）に送る"), "candidate")) }
        if idx == nil {
            if op.choice?.note == .noAuthor { out.append((.init(tone: .warn, text: "⚠ この変更を作ったセッションが分からない。選んだセッションに送る"), "no-author")) }
            else { out.append((.init(tone: .warn, text: "⚠ この変更を作ったセッションではない。変更の経緯を知らないセッションに送る"), "not-author")) }
        }
        out += authorNotes(op, target: t)
        if t.status == "busy" { out.append((.init(tone: .warn, text: "⚠ 相手は作業中。指示は、いまの作業の途中で読まれる"), "busy")) }
        else if t.status == "waiting" {
            if t.waitingFor == "question" { out.append((.init(tone: .warn, text: "⚠ 相手は回答待ち。質問に答えるまで読まれないことがある"), "waiting-question")) }
            else { out.append((.init(tone: .warn, text: "⚠ 相手は許可待ち。許可を出すまで読まれないことがある"), "waiting-permission")) }
        }
        var wait = false
        if let same = sameRecord(op, t) {
            let hm = vISO.date(from: same.at).map { vDateText($0, "HH:mm") } ?? "--:--"
            if same.state == "posting" || same.state == "unknown" {
                wait = true
                out.append((.init(tone: .warn, text: "⚠ 同じ指示を \(hm) に送った結果がまだ分からない。届いたかを確かめている。結果が出てから送り直す"), "resend-wait"))
            } else {
                let st = same.state == "arrived" ? "届いた" : "到着は未確認"
                out.append((.init(tone: .warn, text: "⚠ 同じ指示を \(hm) に送っている（\(st)）。もう一度送ると、相手に 2 回届くことがある"), "resend"))
            }
        }
        if op.instr.form == .compact {
            out.append((.init(tone: .note, text: "指示文が長いので、位置の一覧を省いた形で送る（\(grouped(op.instr.fullChars)) 文字 → \(grouped(op.instr.chars)) 文字）"), "compact"))
        }
        if op.instr.hidden > 0 { out.append((.init(tone: .note, text: "表示できない名前が \(op.instr.hidden) か所ある（行番号で指している）"), "hidden")) }
        return (out.map { $0.0 }, out.map { $0.1 }, wait)
    }

    func setTarget(_ op: VActionOp, _ t: VizSession, picked: Bool) {
        op.target = t; op.picked = picked
        let (lines, warn, wait) = targetLines(op, t)
        let resend = warn.contains("resend") || warn.contains("resend-wait")
        op.mode = resend ? "resend" : "send"
        let eligible = op.choice?.candidates.filter { $0.cannot == nil }.count ?? 0
        op.dialog.model = sendModel(op, mode: op.mode, lines: lines, warn: warn, bad: "",
                                    field1: "\(t.displayName)  ·  \(t.stateWord)  ·  \(t.id.prefix(8))",
                                    primary: "送信する", cancel: "キャンセル", canPick: eligible >= 2)
        op.dialog.primaryEnabled = !wait
        op.dialog.status = nil
        actionNote("ACTION \(op.verb.rawValue) target session=\(t.id) by=\(picked ? "picked" : "author") status=\(["idle", "busy", "waiting"].contains(t.status) ? t.status : "other") take=yes")   // 3.5: one token
        logDialog(op, code: nil)
        rest()
    }

    /// The session list (05 6.3)
    func showPicker(_ op: VActionOp) {
        guard let choice = op.choice else { appBeep(); return }
        let hadTarget = op.target != nil
        parked = op.dialog
        op.dialog.removeFromSuperview()
        c.confirm = nil
        let o = Overlay(kind: "vsession", title: "送信先のセッションを選ぶ", withInput: false,
                        hintText: KeyHints.vsession)
        var items: [OverlayItem] = []
        for cand in choice.candidates {
            let s = cand.session
            let t = NSMutableAttributedString()
            let fg = cand.cannot == nil ? Pal.fg : Pal.comment
            t.add(s.displayName, fg, cand.author != nil ? Fonts.uiBold : Fonts.ui)
            t.add("  " + String(s.id.prefix(8)), Pal.comment, Fonts.uiMono)
            var second = "\n    " + s.stateWord
            if cand.author != nil { second += " · この変更を作ったセッション" }
            if let code = cand.cannot { second += " · 送れない: " + vCannotText(code) }
            t.add(second, Pal.comment, Fonts.uiSmall)
            items.append(OverlayItem(title: t, height: 38) { [weak self, weak o, weak op] in
                guard let self, let op else { return }
                guard cand.cannot == nil else { appBeep(); return }
                o?.onDismiss = nil
                self.c.closeOverlay()
                if let d = self.parked { self.parked = nil; self.c.presentConfirm(d) }
                self.setTarget(op, s, picked: true)
            })
        }
        o.onDismiss = { [weak self, weak op] in
            guard let self, let op, let d = self.parked else { return }
            self.parked = nil
            self.c.presentConfirm(d)
            if hadTarget { self.logDialog(op, code: nil); self.rest() }
            else { self.showCopyOnly(op, code: "no-target", extra: self.authorNotes(op, target: nil)) }
        }
        o.setItems(items)
        o.select(0)
        c.present(o)
        rest()
    }

    // MARK: 8.3 sending

    func sendNow(_ op: VActionOp) {
        guard let t = op.target else { appBeep(); return }
        let ch = op.input.change
        // 12 2.1 (6j): sent for the change's own project only while it is the current one; otherwise nothing is sent
        guard let project = c.projects.first(where: { $0.id == ch.projectId }), project === c.current else {
            showCopyOnly(op, code: "no-target"); return
        }
        let verb = op.verb.rawValue
        op.dialog.executing = true
        op.dialog.status = .init(tone: .note, text: "送信中…")
        let attempt = 1 + recs(ch).filter { $0.verb == verb && $0.sessionId == t.id && $0.textSha256 == op.instr.sha256 }.count
        let id = UUID().uuidString.lowercased()
        var rec = VActionRecord(verb: verb, id: id, attempt: attempt, at: vNowISO(), sessionId: t.id, textSha256: op.instr.sha256,
                                chars: op.instr.chars, items: op.input.items.map { $0.key }, state: "posting", code: "", detail: "",
                                httpStatus: 0, tip: ch.tip, target: "", commit: "", arrivedAt: "")
        put(ch.projectId, ch.key, title: ch.branch, rec)
        actionNote("ACTION \(verb) confirm id=\(id) attempt=\(attempt)")
        let g = gen
        let text = op.instr.text
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let out = vPost(route: .review, verb: verb, id: id, sessionId: t.id, text: text, chars: op.instr.chars, project: project)
            DispatchQueue.main.async {
                guard let self else { return }
                self.resultCount += 1
                rec.state = out.state; rec.code = out.code; rec.detail = out.detail; rec.httpStatus = out.httpStatus
                self.put(ch.projectId, ch.key, title: ch.branch, rec)
                actionNote("ACTION \(verb) result state=\(out.state) code=\(out.code)")
                if out.state == "sent" || out.state == "unknown" {
                    self.startArrival(rec, change: ch, cli: out.cli, path: out.path, offset: out.offset, sentAt: out.sentAt,
                                      status: out.status.isEmpty ? t.status : out.status)
                }
                guard self.gen == g, self.op === op else { return }
                op.dialog.executing = false
                self.showResult(op, out)
            }
        }
    }

    func showResult(_ op: VActionOp, _ out: VPostOutcome) {
        if out.state == "sent" { finish(nil); return }
        var m = op.dialog.model
        m.cancel = "閉じる"
        let tone: VConfirm.Line.Tone = out.state == "unknown" ? .warn : .bad
        if out.state == "unknown" { m.primary = nil }
        else if ["queue-full", "not-ready", "token", "viz-missing", "viz-unreachable"].contains(out.code) { m.primary = "もう一度送る" }
        else if out.code == "session-ended" {
            // 05 8.5 / 6.3: the session viz called ended can no longer be chosen; the list keeps the others
            if var ch = op.choice, let id = op.target?.id {
                ch.candidates = ch.candidates.map { $0.session.id == id ? VCandidate(session: $0.session, author: $0.author, cannot: "session-ended") : $0 }
                op.choice = ch
            }
            m.canPick = (op.choice?.candidates.contains { $0.cannot == nil } ?? false)
            m.primary = nil
        }
        else { m.primary = nil }
        if m.primary == "もう一度送る" { m.hint = KeyHints.dialogPrimary("でもう一度送る", cancel: "で閉じる", pick: false) }
        if m.primary == nil { m.hint = KeyHints.dialogPlain(pick: m.canPick) }
        op.dialog.model = m
        if out.code == "session-ended" { op.dialog.primaryEnabled = false }
        if m.primary != nil { op.dialog.rearm() }
        op.dialog.status = .init(tone: tone, text: out.detail)
        rest()
    }
}

struct VPostOutcome {
    var state = "failed", code = "", detail = "", httpStatus = 0
    var path: String? = nil, offset: UInt64 = 0, sentAt = Date(), cli = ""
    var status = ""                      // the target's status in the snapshot read right before the POST (9.3)
}

/// The screen words and codes of one route's answers (05 8.5 for .review, 12 4.3 for .chat)
struct VPostWords {
    let endpoint: (String) -> String          // no route for this source; the argument is server.json's version
    let endpointCode: String
    let ended: () -> String                   // read when used: the review's names the key of the key table (keys.json)
    let queue: String
    let unknown: String
    let undeliveredKnown: (String) -> String  // no-relay, old-plugin, launch, daemon-offline
    let undeliveredOther: (String) -> String  // the error's first 120 characters
    let rejected: (Int, String) -> String     // status, the body's first line
    let tooLarge: (Int) -> String             // the text's characters
    let tooLargeCode: String
    let serverError: (Int, String) -> String
    let gate: (String, Int) -> String         // actionGate.reason, the text's characters
    let cannot: (String) -> String            // the target's cannotCode
    let badText: String
    let noAnswer: String                      // written in full, no answer

    static let review = VPostWords(
        endpoint: { "この viz には CodeView から送信するためのエンドポイントがない（viz \($0)）。jsonui-cli を更新する" },
        endpointCode: "no-endpoint",
        ended: { KeyHints.sessionEnded },
        queue: "相手が、前に送られた指示をまだ受け取っていない。少し待ってからもう一度送る",
        unknown: "届いたかどうか分からない。相手のトランスクリプトで確かめている…",
        undeliveredKnown: { vCannotSentence($0) },
        undeliveredOther: { "viz が届けられないと答えた（\($0)）" },
        rejected: { "viz が指示を受け付けなかった（\($0): \($1)）" },
        tooLarge: { "指示文が長すぎる（\(grouped($0)) 文字）。指示文をコピーして渡す" },
        tooLargeCode: "too-long",
        serverError: { "viz がエラーを返した（\($0): \($1)）。届いたかどうか分からない。相手のトランスクリプトで確かめている…" },
        gate: { vCopyOnlyLine($0, verb: .fix, port: 0, fullChars: $1) },
        cannot: { vCannotSentence($0) },
        badText: "指示文に使えない文字がある",
        noAnswer: "viz から返事がない。届いたかどうか分からない。相手のトランスクリプトで確かめている…")
}

/// One way of sending through POST /api/review/send (12 4.1): its source, its words and codes, and its log form
struct VRoute {
    let path: String
    let source: String
    let words: VPostWords
    let chat: Bool            // the CHAT log lines (12 4.7) and 400 "unknown source" read as an old viz (12 4.3)

    static let review = VRoute(path: "/api/review/send", source: VAct.source, words: .review, chat: false)
    static let chat = VRoute(path: "/api/review/send", source: "codeview-chat", words: .chat, chat: true)
}

/// The paths vizPost may send to; any other path is not sent (J2: the chat's images, one by one, and their removal)
let vizPostPaths: Set<String> = ["/api/review/send", "/api/call-command", "/api/attach", "/api/attach-remove"]

/// The text when vizPost refused the path (not sent)
func vBadPath(_ path: String) -> String { "この送り先には送らない（\(path)）" }

/// The one POST to viz (12 4.1). Not on the main thread. J2: an image goes as octet-stream with its own headers
func vizPost(_ sv: Viz.Server, path: String, body: Data, contentType: String = "application/json", headers: [(String, String)] = []) -> HTTPReply {
    guard actionGate.send else { var r = HTTPReply(); r.fail = .gate; return r }                 // the second key (vPost checks it first)
    guard vizPostPaths.contains(path) else { var r = HTTPReply(); r.fail = .path; return r }     // not sent (wrote == false)
    return httpSend(port: sv.port, method: "POST", path: path, headers: [("Origin", "http://127.0.0.1:\(sv.port)"), ("X-Jui-Viz-Token", sv.token), ("Content-Type", contentType)] + headers, body: [UInt8](body), replyTimeout: VAct.replyTimeoutSec)
}

/// J2 2.3: the shown name in X-Jui-Viz-Name, percent-encoded (viz unquotes it); only ASCII letters, digits and -._~ stay
func vHeaderName(_ s: String) -> String {
    s.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")) ?? ""
}

/// J2 2.3, 4: what a viz before L6 (2.6.5) answers a body with "attachments" (its four keys exactly)
let vOldVizAttachLine = "id, sessionId, text and source are required"
/// J2c: L6's 404 for an id it does not keep (gone between the attach and the send: removed, or viz started again)
let vAttachMissingLine = "no such attachment"

/// J2 2.3, 3: the images sent for a send that did not go, taken off again (the answers are logged only)
func vAttachRemove(_ sv: Viz.Server, id: String, sessionId: String, ids: [String]) {
    for (i, a) in ids.enumerated() {
        guard let b = try? JSONSerialization.data(withJSONObject: ["sessionId": sessionId, "id": a], options: [.sortedKeys]) else { continue }
        let r = vizPost(sv, path: "/api/attach-remove", body: b)
        actionNote("CHAT attach-remove id=\(id) n=\(i + 1) status=\(r.fail == .none ? r.status : 0) fail=\(r.fail.rawValue)")
    }
}

/// 05 8.5 (12 4.3 for .chat): the answer's state, code and screen text
func vDecide(_ r: HTTPReply, id: String, chars: Int, version: String, route: VRoute) -> (String, String, String) {
    let line = r.line
    let w = route.words
    let ep = w.endpoint(version)
    switch r.status {
    case 200:
        guard let j = try? JSONSerialization.jsonObject(with: Data(r.body)) as? [String: Any],
              (j["id"] as? String) == id, let st = j["state"] as? String else { return ("unknown", "unknown-outcome", w.unknown) }
        if st == "sent" && (j["ok"] as? Bool) == true { return ("sent", "ok", "") }
        if st == "unknown" { return ("unknown", "unknown-outcome", w.unknown) }
        if st == "undelivered" {
            let e = j["error"] as? String ?? ""
            if e.contains("no such session") { return ("undelivered", "session-ended", w.ended()) }
            if e.contains("no relay") { return ("undelivered", "no-relay", w.undeliveredKnown("no-relay")) }
            if e.contains("older than") { return ("undelivered", "old-plugin", w.undeliveredKnown("old-plugin")) }
            if e.contains("not started with the channel") { return ("undelivered", "launch", w.undeliveredKnown("launch")) }
            if e.contains("not connected") { return ("undelivered", "daemon-offline", w.undeliveredKnown("daemon-offline")) }
            if e.contains("have not been taken") { return ("undelivered", "queue-full", w.queue) }
            return ("undelivered", "undelivered", w.undeliveredOther(String(e.prefix(120))))
        }
        return ("unknown", "unknown-outcome", w.unknown)
    case 405 where line != "POST only": return ("failed", w.endpointCode, ep)
    case 400 where route.chat && line == "unknown source": return ("failed", w.endpointCode, ep)   // a viz before L5 (12 4.3)
    case 400, 403, 405, 415, 421, 409: return ("failed", "rejected-\(r.status)", w.rejected(r.status, line))
    case 401: return ("failed", "token", "viz のトークンが合わない。viz を起動し直した直後なら、少し待ってからもう一度送る")
    case 404: return line.contains("session") ? ("failed", "session-ended", w.ended()) : ("failed", w.endpointCode, ep)
    case 413: return ("failed", w.tooLargeCode, w.tooLarge(chars))
    case 429: return ("failed", "queue-full", w.queue)
    case 503: return ("failed", "not-ready", "viz の準備ができていない（503）。少し待ってからもう一度送る")
    case 500...599: return ("unknown", "unknown-outcome", w.serverError(r.status, line))
    default: return ("failed", "rejected-\(r.status)", w.rejected(r.status, line))
    }
}

/// 05 8.3 step 5 and 8.4, off the main thread. The route gives the source, the words and the log form (12 4.1).
/// J2: the chat's images go first, one /api/attach each, and the send names their ids; a send that failed takes them
/// off again (a failed attach: the ones before it; a failed send, 4xx or an old viz: all), one undelivered or unknown
/// does not (viz may have taken them)
func vPost(route: VRoute, verb: String, id: String, sessionId: String, text: String, chars: Int, project: Project?,
           images: [ChatImage] = []) -> VPostOutcome {
    var out = VPostOutcome()
    let w = route.words
    func unreachable(_ port: Int) -> VPostOutcome {
        var o = out; o.state = "failed"; o.code = "viz-unreachable"; o.detail = "viz につながらない（ポート \(port)）。viz を起動してから、もう一度送る"; return o
    }
    guard actionGate.send else {                         // 05 11: checked before anything of viz is read
        actionNote(route.chat ? "CHAT refused id=\(id) reason=\(actionGate.reason)" : "ACTION refused reason=\(actionGate.reason)")
        out.code = actionGate.reason; out.detail = w.gate(actionGate.reason, chars); return out
    }
    guard case .ok(var sv) = Viz.readServer() else {
        out.code = "viz-missing"; out.detail = "viz が動いていない（server.json を読めない）。viz を起動してから、もう一度送る"; return out
    }
    let fresh = Viz(); fresh.fetch()
    guard fresh.ok else { return unreachable(sv.port) }
    guard let s = fresh.sessions.first(where: { $0.id == sessionId }), s.takesPrompt else {
        let code = fresh.sessions.first(where: { $0.id == sessionId })?.cannotCode ?? "session-ended"
        out.code = code
        out.detail = code == "session-ended" ? w.ended() : w.cannot(code)
        return out
    }
    out.cli = s.cli
    out.status = s.status
    if s.cli != VAct.daemonCli, let p = project {
        out.path = transcriptPath(sessionId: sessionId, cwd: s.cwd, project: p)
        if let path = out.path, let a = try? FileManager.default.attributesOfItem(atPath: path) { out.offset = (a[.size] as? NSNumber)?.uint64Value ?? 0 }
    }
    var ids: [String] = []
    for (i, im) in images.enumerated() {               // J2 2.3, 1
        let r = vizPost(sv, path: "/api/attach", body: im.data, contentType: "application/octet-stream",
                        headers: [("X-Jui-Viz-Session", sessionId), ("X-Jui-Viz-Name", vHeaderName(im.sendName)), ("X-Jui-Viz-Media", im.media)])
        actionNote("CHAT attach id=\(id) n=\(i + 1) status=\(r.fail == .none ? r.status : 0) fail=\(r.fail.rawValue) ms=\(r.ms)")
        if r.fail == .none && r.status == 200, let j = try? JSONSerialization.jsonObject(with: Data(r.body)) as? [String: Any],
           let a = j["id"] as? String, a.count == 16, a.allSatisfy({ $0.isHexDigit && !$0.isUppercase }) {
            ids.append(a); continue
        }
        vAttachRemove(sv, id: id, sessionId: sessionId, ids: ids)      // 2.3, 3: the whole send fails; nothing was sent
        var o = out; o.state = "failed"; o.httpStatus = r.fail == .none ? r.status : 0
        if r.fail != .none { o = unreachable(sv.port); o.httpStatus = 0 }
        else if r.status == 401 { (_, o.code, o.detail) = vDecide(r, id: id, chars: chars, version: sv.version, route: route) }   // the token's words
        else { o.code = "attach-\(r.status)"; o.detail = w.rejected(r.status, r.line) }
        return o
    }
    out.sentAt = Date()
    guard let body = vSendBody(id: id, sessionId: sessionId, text: text, source: route.source, attachments: ids) else {
        vAttachRemove(sv, id: id, sessionId: sessionId, ids: ids)
        out.code = "bad-text"; out.detail = w.badText; return out
    }
    func post(_ sv: Viz.Server, _ n: Int) -> HTTPReply {
        let r = vizPost(sv, path: route.path, body: body)
        var st = "-"
        if r.fail == .none && r.status == 200, let j = try? JSONSerialization.jsonObject(with: Data(r.body)) as? [String: Any],
           let s = j["state"] as? String, ["sent", "undelivered", "unknown"].contains(s) { st = s }
        let tail = "try=\(n) status=\(r.fail == .none ? r.status : 0) fail=\(r.fail.rawValue) state=\(st) ms=\(r.ms)"
        actionNote(route.chat ? "CHAT post id=\(id) \(tail)" : "ACTION \(verb) post \(tail)")
        return r
    }
    func finalOf(_ r: HTTPReply, _ sv: Viz.Server) -> VPostOutcome {
        var o = out
        o.httpStatus = r.fail == .none ? r.status : 0
        if r.fail == .gate { o.state = "failed"; o.code = actionGate.reason; o.detail = w.gate(actionGate.reason, chars); return o }
        if r.fail == .path { o.state = "failed"; o.code = "bad-path"; o.detail = vBadPath(route.path); return o }
        if r.fail != .none {
            if r.wrote { o.state = "unknown"; o.code = "unknown-outcome"; o.detail = w.noAnswer }
            else { o = unreachable(sv.port); o.httpStatus = 0 }
            return o
        }
        (o.state, o.code, o.detail) = vDecide(r, id: id, chars: chars, version: sv.version, route: route)
        if !ids.isEmpty && r.status == 400 && r.line == vOldVizAttachLine { o.code = "old-viz-attach" }     // J2 2.3, 4
        // J2c: not an old viz (as 404s without the route are): failed with its words; the text and the images go back
        if !ids.isEmpty && r.status == 404 && r.line == vAttachMissingLine { o.code = "attach-missing"; o.detail = ChatText.imagesMissing }
        return o
    }
    /// 05 8.4's tries (the 401's second read, the moved port, the question again after a write with no answer)
    func tries() -> VPostOutcome {
        let r1 = post(sv, 1)
        // Not sent: no second try, server.json not read again. A guard only: with today's callers it does not happen (vPost
        // checks the gate first and route.path is always allowed), so no test passes here; PG-1 and PG-2 call vizPost itself.
        if r1.fail == .gate || r1.fail == .path { return finalOf(r1, sv) }
        if r1.fail == .none && r1.status == 401 {
            let again = Viz.readServer()
            var changed = false
            if case .ok(let n) = again, n.port != sv.port || n.token != sv.token { changed = true; sv = n }
            actionNote(route.chat ? "CHAT token reread id=\(id) changed=\(changed)" : "ACTION \(verb) token reread changed=\(changed)")
            if !changed { return finalOf(r1, sv) }
            return finalOf(post(sv, 2), sv)
        }
        if r1.fail != .none && !r1.wrote {
            if case .ok(let n) = Viz.readServer(), n.port != sv.port { sv = n; return finalOf(post(sv, 2), sv) }
            return unreachable(sv.port)
        }
        if r1.fail != .none && r1.wrote {
            // 05 8.4: the first POST was written in full, so viz may be delivering it. Only a definite answer about this id
            // (a 200 result, or 404 "no such session") replaces "unknown"; a later failure never lowers it to failed.
            Thread.sleep(forTimeInterval: VAct.retryDelaySec)
            let r2 = post(sv, 2)
            let o2 = finalOf(r2, sv)
            if r2.fail == .none && (r2.status == 200 || o2.code == "session-ended") { return o2 }
            return finalOf(r1, sv)                         // unknown / unknown-outcome, sentAt = the first POST's
        }
        return finalOf(r1, sv)
    }
    let o = tries()
    if !ids.isEmpty && o.state == "failed" { vAttachRemove(sv, id: id, sessionId: sessionId, ids: ids) }   // J2 2.3, 3-4
    return o
}

// MARK: - arrival

/// The target's transcript (05 9.1); a path whose file does not exist yet can be returned for candidate 2
func transcriptPath(sessionId: String, cwd: String, project p: Project) -> String? {
    guard let root = realPath(transcriptsRoot), vIsUUID(sessionId) else { return nil }
    let fm = FileManager.default
    func regularInside(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue, let real = realPath(path) else { return false }
        return real.hasPrefix(root + "/")
    }
    if let s = p.ai?.sessionPaths[sessionId], regularInside(s) { return s }
    if !cwd.isEmpty && cwd != "?" {
        let path = root + "/" + transcriptDirName(Viz.expand(cwd)) + "/" + sessionId + ".jsonl"
        if !fm.fileExists(atPath: path) { return path }
        if regularInside(path) { return path }
    }
    for top in [p.top] + (p.root != p.top ? [p.root] : []) {
        let path = root + "/" + transcriptDirName(top) + "/" + sessionId + ".jsonl"
        if regularInside(path) { return path }
    }
    let dirs = ((try? fm.contentsOfDirectory(atPath: root)) ?? []).sorted().prefix(2000)
    for d in dirs {
        let path = root + "/" + d + "/" + sessionId + ".jsonl"
        if regularInside(path) { return path }
    }
    return nil
}

private let vChannelWrapRE = try! NSRegularExpression(pattern: "^\\s*<channel\\b[^>]*>\\n?(.*?)\\n?</channel>\\s*$", options: [.dotMatchesLineSeparators])

/// 05 9.2: a transcript line that is the arrival of the send with this id
func vArrived(_ line: String, id: String) -> Bool {
    guard let d = line.data(using: .utf8), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return false }
    func text(_ v: Any?) -> String? {
        if let s = v as? String { return s }
        if let a = v as? [[String: Any]] { return a.filter { ($0["type"] as? String) == "text" }.compactMap { $0["text"] as? String }.joined(separator: "\n") }
        return nil
    }
    var t: String? = nil
    if (j["type"] as? String) == "user", let o = j["origin"] as? [String: Any], (o["kind"] as? String) == "channel" {
        t = text((j["message"] as? [String: Any])?["content"])
    } else if (j["type"] as? String) == "attachment", let a = j["attachment"] as? [String: Any],
              (a["type"] as? String) == "queued_command", ((a["origin"] as? [String: Any])?["kind"] as? String) == "channel" {
        t = text(a["prompt"])
    }
    guard var s = t else { return false }
    let ns = s as NSString
    if let m = vChannelWrapRE.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) { s = ns.substring(with: m.range(at: 1)) }
    let first = s.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
    return first.contains("(id: \(id))")
}

/// Reads path from offset to its end (the last tailMax bytes at most, from a line start): (lines, next offset)
func vReadNew(_ path: String, from offset: UInt64) -> (lines: [String], next: UInt64)? {
    guard let a = try? FileManager.default.attributesOfItem(atPath: path), let size = (a[.size] as? NSNumber)?.uint64Value else { return nil }
    var from = offset
    if size < from { from = 0 }
    if size == from { return ([], from) }
    guard let h = FileHandle(forReadingAtPath: path) else { return nil }
    defer { try? h.close() }
    var start = from, trimFirst = false
    if size - from > UInt64(VAct.tailMax) { start = size - UInt64(VAct.tailMax); trimFirst = true }
    try? h.seek(toOffset: start)
    var data = (try? h.read(upToCount: Int(size - start))) ?? Data()
    if trimFirst, let nl = data.firstIndex(of: 0x0A) { data = data.subdata(in: (nl + 1)..<data.endIndex) ; start += 0 }
    guard let lastNL = data.lastIndex(of: 0x0A) else { return ([], from) }
    let used = data.prefix(through: lastNL)
    let next = size - UInt64(data.count - used.count)
    let lines = used.split(separator: 0x0A).map { String(decoding: $0, as: UTF8.self) }
    return (lines, next)
}

/// One send's arrival watch (05 9.3)
final class VArrival {
    let id: String, verb: String, project: String, changeKey: String, title: String, sessionId: String
    let sentAt: Date
    let path: String?
    var offset: UInt64
    var round = 1
    var quietSince: Date?
    var lastStatus: String
    var stopped = false
    weak var owner: VActions?
    init(id: String, verb: String, project: String, changeKey: String, title: String, sessionId: String, sentAt: Date,
         path: String?, offset: UInt64, status: String, owner: VActions) {
        self.id = id; self.verb = verb; self.project = project; self.changeKey = changeKey; self.title = title
        self.sessionId = sessionId; self.sentAt = sentAt; self.path = path; self.offset = offset; self.lastStatus = status
        self.owner = owner
    }
    var after: String { "\(Int(Date().timeIntervalSince(sentAt)))s" }
    func schedule() {
        let el = Date().timeIntervalSince(sentAt)
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + (el < VAct.fastUntilSec ? VAct.pollFastSec : VAct.pollSlowSec)) { [weak self] in self?.check() }
    }
    /// One round, off the main thread
    func check() {
        guard !stopped else { return }
        if Date().timeIntervalSince(sentAt) >= VAct.giveUpSec { end(state: nil, giveUp: true); return }
        if let p = path, FileManager.default.fileExists(atPath: p), let got = vReadNew(p, from: offset) {
            offset = got.next
            for line in got.lines where line.contains(id) && vArrived(line, id: id) {
                end(state: "arrived", giveUp: false); return
            }
        }
        var ended = false
        if (round - 1) % 3 == 0 {
            let v = Viz(); v.fetch()
            if v.ok {
                if let s = v.sessions.first(where: { $0.id == sessionId }), s.status != "ended" {
                    if s.status == "busy" { quietSince = nil; update(status: "busy") }
                    else { update(status: s.status); if quietSince == nil { quietSince = Date() } }
                } else { ended = true }
            }
        }
        round += 1
        if ended { end(state: "ended", giveUp: false); return }
        if let q = quietSince, Date().timeIntervalSince(sentAt) > VAct.notArrivedSec, Date().timeIntervalSince(q) > VAct.quietSec {
            markMissing()
        }
        schedule()
    }
    private var missingSent = false
    private func markMissing() {
        guard !missingSent else { return }
        missingSent = true
        let after = self.after
        DispatchQueue.main.async { [weak self] in
            guard let self, let o = self.owner else { return }
            actionNote("ACTION \(self.verb) arrival state=missing after=\(after)")
            o.updateRecord(self) { r in r.state = "missing"; r.code = "missing" }
            o.rest()
        }
    }
    private func update(status: String) {
        guard status != lastStatus else { return }
        lastStatus = status
        DispatchQueue.main.async { [weak self] in
            guard let self, let o = self.owner else { return }
            o.lastStatus[self.id] = status
            o.onChange?(self.project, self.changeKey, false)
        }
    }
    /// state: "arrived" / "ended" / nil with giveUp
    func end(state: String?, giveUp: Bool) {
        stopped = true
        let after = self.after
        DispatchQueue.main.async { [weak self] in
            guard let self, let o = self.owner else { return }
            o.arrivals.removeAll { $0 === self }
            switch state {
            case "arrived":
                actionNote("ACTION \(self.verb) arrival state=arrived after=\(after)")
                o.updateRecord(self) { r in r.state = "arrived"; r.code = "ok"; r.arrivedAt = vNowISO() }
            case "ended":
                actionNote("ACTION \(self.verb) arrival state=ended after=\(after)")
                o.updateRecord(self) { r in r.state = "missing"; r.code = "session-ended" }
            default:
                actionNote("ACTION \(self.verb) arrival state=unconfirmed after=\(after)")
                o.updateRecord(self) { r in if r.state == "sent" || r.state == "unknown" { r.state = "unconfirmed" } }
            }
            o.rest()
        }
    }
}

extension VActions {
    func startArrival(_ rec: VActionRecord, change ch: VActionChange, cli: String, path: String?, offset: UInt64, sentAt: Date, status: String) {
        lastStatus[rec.id] = status
        guard cli != VAct.daemonCli, let path else {
            actionNote("ACTION \(rec.verb) arrival state=unconfirmed after=0s")
            var r = rec; r.state = "unconfirmed"
            put(ch.projectId, ch.key, title: ch.branch, r)
            rest()
            return
        }
        if arrivals.count >= 4, let oldest = arrivals.first { oldest.end(state: nil, giveUp: true) }
        let a = VArrival(id: rec.id, verb: rec.verb, project: ch.projectId, changeKey: ch.key, title: ch.branch,
                         sessionId: rec.sessionId, sentAt: sentAt, path: path, offset: offset, status: status, owner: self)
        arrivals.append(a)
        a.schedule()
    }

    func updateRecord(_ a: VArrival, _ f: (inout VActionRecord) -> Void) {
        guard var r = recs(project: a.project, changeKey: a.changeKey).first(where: { $0.id == a.id }) else { return }
        f(&r)
        put(a.project, a.changeKey, title: a.title, r)
    }

    /// 05 9.3's last paragraph: records left posting / sent / unknown by an earlier start are checked once
    func recheckAfterRestart(project: String, changeKey: String) {
        let k = project + "\n" + changeKey
        let open = (records[k] ?? []).filter { r in ["posting", "sent", "unknown"].contains(r.state) && !arrivals.contains(where: { $0.id == r.id }) }
        guard !open.isEmpty,                                                // reads transcripts only, also under --no-viz (9.3)
              let p = c.projects.first(where: { $0.id == project }) ?? c.current else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var results: [(String, Bool)] = []
            for r in open {
                var hit = false
                if let path = transcriptPath(sessionId: r.sessionId, cwd: "", project: p),
                   let a = try? FileManager.default.attributesOfItem(atPath: path), let size = (a[.size] as? NSNumber)?.uint64Value {
                    let from = size > UInt64(VAct.tailMax) ? size - UInt64(VAct.tailMax) : 0
                    if let got = vReadNew(path, from: from) { hit = got.lines.contains { $0.contains(r.id) && vArrived($0, id: r.id) } }
                }
                results.append((r.id, hit))
            }
            DispatchQueue.main.async {
                guard let self else { return }
                var later = false
                for (id, hit) in results {
                    guard var r = self.records[k]?.first(where: { $0.id == id }) else { continue }
                    if hit { r.state = "arrived"; r.arrivedAt = vNowISO() }
                    else if Date().timeIntervalSince(vISO.date(from: r.at) ?? .distantPast) >= VAct.giveUpSec { r.state = "unconfirmed" }
                    else { later = true; continue }      // 9.3: not yet given up — left as it is, looked at again later
                    self.put(project, changeKey, title: "", r)
                }
                if later { self.loadedKeys.remove(k) }   // the next build of the page reads and checks it again
                self.rest()
            }
        }
    }
}

// MARK: - merge

/// Set by MainController.init in V4 (actions.flowStored); nil in a V3-only build.
nonisolated(unsafe) var vFlowStored: ((String) -> Void)?
/// Set by MainController.init in V4 (actionNote); nil in a V3-only build: nothing is logged.
nonisolated(unsafe) var vFlowNote: ((String) -> Void)?
/// Set only by the VMERGE scenario with pause "exec" (14.7): called on the merge's thread after the last check of
/// 10.5 2 and before tExec, it waits until the driver lets it go. nil in every other run.
nonisolated(unsafe) var vExecPause: (() -> Void)?

nonisolated(unsafe) var flowCache: [String: (shaT: String, flow: VMergeFlow)] = [:]
let flowCacheLock = NSLock()

/// V3's entry (05 §1.2). Off the main thread.
func vMergeFlow(_ ch: VChange) -> VMergeFlow {
    // 05 10.1: judged and cached under M, the repository's main checkout (not the open checkout O); no M: not judged
    guard ch.kind == .branch, let m = ch.mainDir, !m.isEmpty else { return .local }
    let d = detectFlow(repoDir: m)
    let value = (shaT: d?.targetSha ?? "", flow: d?.flow ?? VMergeFlow.local)   // undecidable: .local, so the button
    flowCacheLock.lock()                                                         // leaves "checking" and 10.3 says why
    let prev = flowCache[m]
    flowCache[m] = value
    flowCacheLock.unlock()
    if prev == nil || prev!.shaT != value.shaT || prev!.flow != value.flow {
        let dir = ch.dir
        DispatchQueue.main.async { vFlowStored?(dir) }
    }
    return value.flow
}

func vCachedFlow(repoDir: String) -> VMergeFlow? {
    flowCacheLock.lock(); defer { flowCacheLock.unlock() }
    return flowCache[repoDir]?.flow
}

private let prMergeRE = try! NSRegularExpression(pattern: "^Merge pull request #[0-9]+")
private let prSquashRE = try! NSRegularExpression(pattern: "\\(#[0-9]+\\)$")

/// The first-parent subjects of M's branch (last 50) decide the flow. Subjects are never shown or logged.
func detectFlow(repoDir: String) -> (flow: VMergeFlow, target: String, targetSha: String, matches: Int)? {
    func note(_ kind: String, _ n: Int) { vFlowNote?("ACTION merge flow kind=\(kind) matches=\(n)") }
    let t = gitRead(["symbolic-ref", "--short", "-q", "HEAD"], in: repoDir)
    let target = t.text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard t.ok, !target.isEmpty else { note("unreadable", 0); return nil }
    let s = gitRead(["rev-parse", "--verify", "-q", "refs/heads/\(target)^{commit}"], in: repoDir)
    let sha = s.text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard s.ok, !sha.isEmpty else { note("unreadable", 0); return nil }
    let l = gitRead(["log", "--first-parent", "-n", "50", "--format=%s", sha], in: repoDir)
    guard l.ok else { note("unreadable", 0); return nil }
    var n = 0
    for raw in l.text.split(separator: "\n", omittingEmptySubsequences: false) {
        var line = String(raw)
        while let c = line.last, c == " " || c == "\t" || c == "\r" { line.removeLast() }
        let r = NSRange(location: 0, length: (line as NSString).length)
        if prMergeRE.firstMatch(in: line, range: r) != nil || prSquashRE.firstMatch(in: line, range: r) != nil { n += 1 }
    }
    let flow: VMergeFlow = n >= 1 ? .pullRequest : .local
    note(flow == .pullRequest ? "pull-request" : "local", n)
    return (flow, target, sha, n)
}


// MARK: - 05 4.4: an action's record (review.json keeps them per change; 00 I19 puts the store's two functions in V3)

struct VActionRecord: Codable, Equatable {
    var verb: String            // "fix" | "merge-request" | "merge"
    var id: String              // a send: the send's id (UUID). a merge: "merge-" + the tip's first 12
    var attempt: Int            // times the same text went to the same session (from 1). a merge: 1
    var at: String              // when the dialog's run was pressed. UTC ISO 8601 to the second
    var sessionId: String       // the receiver. a merge: ""
    var textSha256: String      // the text's sha256. a merge: ""
    var chars: Int
    var items: [String]         // the item keys in the text
    var state: String
    var code: String            // the reason's code. "ok" on success, "" while posting
    var detail: String          // the filled-in reason. "" when none. never git's stderr or the text
    var httpStatus: Int         // the last HTTP status. 0 when none
    var tip: String             // the tip then (a send: change.tip, a merge: shaB). "" for .uncommitted
    var target: String          // a merge: T's tip then. a send: ""
    var commit: String          // a merge: the merge commit made. else ""
    var arrivedAt: String       // when it was seen to arrive (as at). "" when not
}

// (merge, continued: V4)

struct VMergeCheck { enum Result: String { case ok, fail, skip }
    let name: String; let result: Result; let text: String; let detail: String }
struct VMergeFacts {
    var checks: [VMergeCheck] = []
    var target = ""
    var shaT = "", shaB = "", ahead = -1, behind = 0   // ahead -1: not read (10.4 leaves it out)
    var fetchAt: Date?
    var mergedTree = "", treeSame = true, gitlink = false
    var statusBefore = Data()
    var upstreamBehind = 0
    var passed: Bool { checks.allSatisfy { $0.result != .fail } }
}

private let vHex40 = try! NSRegularExpression(pattern: "^[0-9a-f]{40}$")
func vIs40(_ s: String) -> Bool { vWhole(s, vHex40) }

/// porcelain=v1 -z entries: (two status letters, paths) — a rename gives two paths
func vStatusEntries(_ d: Data) -> [(String, [String])] {
    let parts = d.split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
    var out: [(String, [String])] = []
    var i = 0
    while i < parts.count {
        let e = parts[i]
        guard e.count >= 3 else { i += 1; continue }
        let xy = String(e.prefix(2)), path = String(e.dropFirst(3))
        if xy.first == "R" || xy.first == "C" { out.append((xy, [path, i + 1 < parts.count ? parts[i + 1] : ""])); i += 2 }
        else { out.append((xy, [path])); i += 1 }
    }
    return out
}

/// 05 10.2 (off the main thread)
func runMergeChecks(_ ch: VActionChange, skipConflict: String? = nil) -> VMergeFacts {
    var f = VMergeFacts()
    let M = ch.repoDir, B = ch.branch
    func read(_ a: [String], in d: String = M) -> ProcResult { VGit.read(a, in: d) }
    func trim(_ r: ProcResult) -> String { r.outText.trimmingCharacters(in: .whitespacesAndNewlines) }
    func cant(_ name: String, _ detail: String) -> VMergeCheck { VMergeCheck(name: name, result: .fail, text: "確かめられない（\(name)）", detail: detail) }
    let skipText = "先の項目が通ってから確かめる"
    var noTarget = false
    // 1 on-target
    let r1 = read(["symbolic-ref", "--short", "-q", "HEAD"])
    var T = ""
    if r1.timedOut || r1.truncated || (r1.status != 0 && r1.status != 1) {
        f.checks.append(VMergeCheck(name: "on-target", result: .fail, text: "メインのチェックアウトを読めない", detail: "branch=detached")); noTarget = true
    } else if r1.status == 1 {
        f.checks.append(VMergeCheck(name: "on-target", result: .fail, text: "メインのチェックアウトの HEAD がブランチを指していない", detail: "branch=detached")); noTarget = true
    } else {
        let X = trim(r1)
        T = X
        if !ch.target.isEmpty && X != ch.target {
            f.checks.append(VMergeCheck(name: "on-target", result: .fail, text: "メインのチェックアウトが \(X) にいる（レビューした時のマージ先は \(ch.target)）。ビューアは checkout をしない", detail: "branch=\(X)"))
        } else {
            f.checks.append(VMergeCheck(name: "on-target", result: .ok, text: "メインのチェックアウトは \(X) にいる", detail: "branch=\(X)"))
        }
    }
    f.target = noTarget ? "" : T
    // 2 no-operation
    let gr = read(["rev-parse", "--absolute-git-dir"])
    let G = trim(gr)
    if !gr.ok || G.isEmpty { f.checks.append(cant("no-operation", "found=-")) }
    else {
        let names: [(String, String)] = [("MERGE_HEAD", "マージの途中"), ("CHERRY_PICK_HEAD", "cherry-pick の途中"), ("REVERT_HEAD", "revert の途中"),
                                         ("rebase-merge", "rebase の途中"), ("rebase-apply", "rebase の途中"), ("BISECT_LOG", "bisect の途中"),
                                         ("index.lock", "ほかの git が動いている（index.lock がある）")]
        if let hit = names.first(where: { FileManager.default.fileExists(atPath: G + "/" + $0.0) }) {
            f.checks.append(VMergeCheck(name: "no-operation", result: .fail, text: hit.1, detail: "found=\(hit.0)"))
        } else {
            f.checks.append(VMergeCheck(name: "no-operation", result: .ok, text: "進行中の git の操作はない", detail: "found=-"))
        }
        if let a = try? FileManager.default.attributesOfItem(atPath: G + "/FETCH_HEAD") { f.fetchAt = a[.modificationDate] as? Date }
    }
    // 3 pinned
    var pinnedFailed = false
    if noTarget {
        f.checks.append(VMergeCheck(name: "pinned", result: .skip, text: skipText, detail: "reason=on-target"))
    } else {
        let rt = read(["rev-parse", "--verify", "-q", "refs/heads/\(T)^{commit}"])
        let rb = read(["rev-parse", "--verify", "-q", "refs/heads/\(B)^{commit}"])
        f.shaT = trim(rt); f.shaB = trim(rb)
        let d = "target=\(f.shaT.isEmpty ? "-" : f.shaT) tip=\(f.shaB.isEmpty ? "-" : f.shaB)"
        func unclear(_ r: ProcResult) -> Bool { r.timedOut || r.truncated || !(r.status == 0 || r.status == 1) }   // -q: 1 = missing
        if unclear(rt) || unclear(rb) { f.checks.append(cant("pinned", d)); pinnedFailed = true }
        else if rt.status != 0 || !vIs40(f.shaT) { f.checks.append(VMergeCheck(name: "pinned", result: .fail, text: "マージ先のブランチ \(T) がない", detail: d)); pinnedFailed = true }
        else if rb.status != 0 || !vIs40(f.shaB) { f.checks.append(VMergeCheck(name: "pinned", result: .fail, text: "ブランチ \(B) がない", detail: d)); pinnedFailed = true }
        else if f.shaB != ch.tip {
            f.checks.append(VMergeCheck(name: "pinned", result: .fail, text: "レビューの後にブランチが進んだ（\(ch.tip.prefix(7)) → \(f.shaB.prefix(7))）。変更を読み直してレビューする", detail: d)); pinnedFailed = true
        } else { f.checks.append(VMergeCheck(name: "pinned", result: .ok, text: "ブランチの先端は、レビューしたコミットのまま（\(ch.tip.prefix(7))）", detail: d)) }
    }
    let skip346 = noTarget ? "on-target" : (pinnedFailed ? "pinned" : nil)
    // 4 ahead
    if let why = skip346 { f.checks.append(VMergeCheck(name: "ahead", result: .skip, text: skipText, detail: "reason=\(why)")) }
    else {
        let r = read(["rev-list", "--left-right", "--count", "\(f.shaT)...\(f.shaB)"])
        let n = trim(r).split(whereSeparator: { $0 == "\t" || $0 == " " }).compactMap { Int($0) }
        if !r.ok || n.count != 2 { f.checks.append(cant("ahead", "ahead=0 behind=0")) }
        else {
            f.behind = n[0]; f.ahead = n[1]
            let d = "ahead=\(f.ahead) behind=\(f.behind)"
            f.checks.append(f.ahead >= 1 ? VMergeCheck(name: "ahead", result: .ok, text: "マージするコミットは \(f.ahead) 件", detail: d)
                                         : VMergeCheck(name: "ahead", result: .fail, text: "マージするコミットがない（すでにマージ先に入っている）", detail: d))
        }
    }
    // 5 worktree-clean
    let wl = read(["worktree", "list", "--porcelain", "-z"])
    if !wl.ok { f.checks.append(cant("worktree-clean", "worktree=no entries=0")) }
    else {
        var W: String? = nil, cur: String? = nil, curBranch: String? = nil, prunable = false
        func flush() { if let c = cur, curBranch == "refs/heads/\(B)", !prunable, W == nil { W = c } }
        for item in wl.out.split(separator: 0, omittingEmptySubsequences: false).map({ String(decoding: $0, as: UTF8.self) }) {
            if item.isEmpty { flush(); cur = nil; curBranch = nil; prunable = false; continue }
            if item.hasPrefix("worktree ") { cur = String(item.dropFirst(9)) }
            else if item.hasPrefix("branch ") { curBranch = String(item.dropFirst(7)) }
            else if item.hasPrefix("prunable") { prunable = true }
        }
        flush()
        if let W {
            let s = read(["status", "--porcelain=v1", "-z"], in: W)
            if !s.ok { f.checks.append(cant("worktree-clean", "worktree=yes entries=0")) }
            else {
                let n = vStatusEntries(s.out).count
                f.checks.append(n == 0 ? VMergeCheck(name: "worktree-clean", result: .ok, text: "ブランチの worktree に未コミットの変更はない", detail: "worktree=yes entries=0")
                                       : VMergeCheck(name: "worktree-clean", result: .fail, text: "ブランチの worktree に未コミットの変更が \(n) 件ある。マージに入らないので、先にコミットを依頼する", detail: "worktree=yes entries=\(n)"))
            }
        } else { f.checks.append(VMergeCheck(name: "worktree-clean", result: .ok, text: "ブランチの worktree はない", detail: "worktree=no entries=0")) }
    }
    // 6 main-checkout
    let st = read(["status", "--porcelain=v1", "-z", "--untracked-files=all", "--ignore-submodules=dirty"])
    if let why = skip346 {
        if st.ok { f.statusBefore = st.out }
        f.checks.append(VMergeCheck(name: "main-checkout", result: .skip, text: skipText, detail: "reason=\(why)"))
    } else {
        let df = read(["diff", "--raw", "-z", "--no-renames", "--no-abbrev", "\(f.shaT)...\(f.shaB)"])
        if !st.ok || !df.ok { f.checks.append(cant("main-checkout", "staged=0 dirty=0 overlap=0")) }
        else {
            f.statusBefore = st.out
            let entries = vStatusEntries(st.out)
            let staged = entries.filter { e in let x = e.0.first ?? " "; return x != " " && x != "?" && x != "!" }.count
            let dirty = entries.flatMap { $0.1 }
            var changed: [String] = []
            let parts = df.out.split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
            var i = 0
            while i < parts.count {
                if parts[i].hasPrefix(":") {
                    if parts[i].contains("160000") { f.gitlink = true }
                    if i + 1 < parts.count { changed.append(parts[i + 1]) }
                    i += 2
                } else { i += 1 }
            }
            let overlap = dirty.filter { d in changed.contains { c in d == c || (d.hasSuffix("/") && c.hasPrefix(d)) } }
            let det = "staged=\(staged) dirty=\(entries.count) overlap=\(overlap.count)"
            if staged > 0 {
                f.checks.append(VMergeCheck(name: "main-checkout", result: .fail, text: "メインのチェックアウトにステージ済みの変更が \(staged) 件ある（git はこの状態でマージしない）", detail: det))
            } else if !overlap.isEmpty {
                f.checks.append(VMergeCheck(name: "main-checkout", result: .fail, text: "メインのチェックアウトの未コミットのファイルと重なる（\(overlap.count) 件: \(overlap.prefix(3).joined(separator: "、"))）", detail: det))
            } else if entries.isEmpty {
                f.checks.append(VMergeCheck(name: "main-checkout", result: .ok, text: "メインのチェックアウトに未コミットの変更はない", detail: det))
            } else {
                f.checks.append(VMergeCheck(name: "main-checkout", result: .ok, text: "メインのチェックアウトの未コミットの変更（\(entries.count) 件）は、マージするファイルと重ならない", detail: det))
            }
        }
    }
    // 7 upstream
    if let why = skip346 { f.checks.append(VMergeCheck(name: "upstream", result: .skip, text: skipText, detail: "reason=\(why)")) }
    else {
        let ur = read(["rev-parse", "--symbolic-full-name", "\(T)@{upstream}"])
        let U = ur.status == 0 ? trim(ur) : ""
        // only a clean "no upstream" (128 with no output) skips the check; a time-out or another failure cannot (M5)
        let urBroken = ur.timedOut || ur.truncated || !(ur.status == 0 || (ur.status == 128 && trim(ur).isEmpty))
        let Ushow = U.hasPrefix("refs/remotes/") ? String(U.dropFirst(13)) : (U.hasPrefix("refs/heads/") ? String(U.dropFirst(11)) : U)
        func right(_ other: String) -> Int? {
            let r = read(["rev-list", "--left-right", "--count", "\(f.shaT)...\(other)"])
            let n = trim(r).split(whereSeparator: { $0 == "\t" || $0 == " " }).compactMap { Int($0) }
            return r.ok && n.count == 2 ? n[1] : nil
        }
        let checkBase = !ch.baseSha.isEmpty && ch.baseSha != f.shaT
        var uBehind = 0, bBehind = 0, broken = urBroken
        if !U.isEmpty { if let n = right(U) { uBehind = n } else { broken = true } }
        if checkBase { if let n = right(ch.baseSha) { bBehind = n } else { broken = true } }
        if broken { f.checks.append(cant("upstream", "upstream=\(U.isEmpty ? "no" : "yes") behind=0")) }
        else if U.isEmpty && !checkBase {
            f.checks.append(VMergeCheck(name: "upstream", result: .skip, text: "上流の設定がない", detail: "reason=no-upstream"))
        } else if uBehind > 0 {
            f.upstreamBehind = uBehind
            f.checks.append(VMergeCheck(name: "upstream", result: .fail, text: "マージ先が上流（\(Ushow)）より \(uBehind) コミット遅れている。最後の fetch は {FETCH}。ビューアは fetch・pull をしない", detail: "upstream=yes behind=\(uBehind)"))
        } else if bBehind > 0 {
            f.checks.append(VMergeCheck(name: "upstream", result: .fail, text: "マージ先（\(T)）が、この変更のベース（\(ch.base)）より \(bBehind) コミット遅れている。ビューアは fetch・pull をしない", detail: "upstream=\(U.isEmpty ? "no" : "yes") behind=\(bBehind)"))
        } else {
            let text: String
            if !U.isEmpty && checkBase { text = "マージ先は上流（\(Ushow)）より遅れていない。ベース（\(ch.base)）より遅れていない" }
            else if !U.isEmpty { text = "マージ先は上流（\(Ushow)）より遅れていない" }
            else { text = "マージ先は、この変更のベース（\(ch.base)）より遅れていない" }
            f.checks.append(VMergeCheck(name: "upstream", result: .ok, text: text, detail: "upstream=\(U.isEmpty ? "no" : "yes") behind=0"))
        }
    }
    // 8 no-conflict
    if let why = skipConflict ?? skip346 ?? f.checks.first(where: { $0.result == .fail })?.name {
        f.checks.append(VMergeCheck(name: "no-conflict", result: .skip, text: skipText, detail: "reason=\(why)"))
    } else {
        let r = read(["merge-tree", "--write-tree", "--name-only", "-z", "--no-messages", f.shaT, f.shaB])
        let parts = r.out.split(separator: 0, omittingEmptySubsequences: true).map { String(decoding: $0, as: UTF8.self) }
        if r.timedOut || r.truncated { f.checks.append(cant("no-conflict", "tree=- conflicts=0")) }
        else if r.status == 0, let tree = parts.first, !vIs40(tree) || !{ let t = read(["rev-parse", "\(f.shaB)^{tree}"]); return t.ok && vIs40(trim(t)) }() {
            f.checks.append(cant("no-conflict", "tree=- conflicts=0"))   // a tree not read: cannot check (05 10.5 A)
        } else if r.status == 0, let tree = parts.first {
            f.mergedTree = tree
            let tb = trim(read(["rev-parse", "\(f.shaB)^{tree}"]))
            f.treeSame = tb == tree
            f.checks.append(VMergeCheck(name: "no-conflict", result: .ok, text: "衝突しない", detail: "tree=\(tree) conflicts=0"))
        } else if r.status == 1 {
            let files = Array(parts.dropFirst())
            f.checks.append(VMergeCheck(name: "no-conflict", result: .fail, text: "衝突する（\(files.count) ファイル: \(files.prefix(3).joined(separator: "、"))）", detail: "tree=- conflicts=\(files.count)"))
        } else {
            f.checks.append(VMergeCheck(name: "no-conflict", result: .fail, text: "衝突を確かめられない（git merge-tree の終了コード \(r.status)）", detail: "tree=- conflicts=0"))
        }
    }
    return f
}

/// The command line shown (05 10.4): the argv, quoted for reading only
/// A path with the home folder written as ~ (05 10.4's 場所 line)
func vTilde(_ p: String) -> String {
    let home = NSHomeDirectory()
    if p == home { return "~" }
    return p.hasPrefix(home + "/") ? "~" + p.dropFirst(home.count) : p
}

func vMergeCommandLine(branch: String, sha: String) -> String {
    ["git", "merge", "--no-ff", "-m", "Merge branch '\(branch)'", sha].map { a -> String in
        if a.range(of: "^[A-Za-z0-9._/@+=:-]+$", options: .regularExpression) != nil { return a }
        var q = ""
        for ch in a { if "\"\\$`".contains(ch) { q.append("\\") }; q.append(ch) }
        return "\"" + q + "\""
    }.joined(separator: " ")
}

extension VActions {
    func mergeModel(_ op: VActionOp, form: String, facts: VMergeFacts?, extraLines: [VConfirm.Line] = [], warn: [String] = []) -> VConfirm.Model {
        let ch = op.input.change
        let T = facts?.target.isEmpty == false ? facts!.target : (form == "disabled" || facts == nil ? ch.target : "")
        var targetField = T.isEmpty ? "（ブランチなし）" : T
        if let f = facts, !f.shaT.isEmpty { targetField += "（\(f.shaT.prefix(7))）" }
        var branchField = ch.branch
        if form == "disabled" || facts == nil { branchField += "（\(ch.tip.prefix(7))）" }
        else if let f = facts, !f.shaB.isEmpty {
            branchField += f.ahead >= 0 ? "（\(f.shaB.prefix(7))、コミット \(f.ahead) 件）" : "（\(f.shaB.prefix(7))）"
        }
        let sha = facts.map { $0.shaB.isEmpty ? ch.branch : $0.shaB } ?? ch.tip
        let cmd = vMergeCommandLine(branch: ch.branch, sha: (form == "disabled" || facts == nil) ? ch.tip : sha)
        op.commandLine = cmd
        // 05 10.4: the first line names where it runs (M), which need not be the open folder
        let place = ch.repoDir.isEmpty ? "なし（メインのチェックアウトが見つからない）" : vTilde(ch.repoDir)
        let box = NSMutableAttributedString(string: "場所: \(place)\n", attributes: [.font: Fonts.code, .foregroundColor: Pal.comment])
        box.append(NSAttributedString(string: cmd, attributes: [.font: Fonts.code, .foregroundColor: Pal.fg]))
        if let f = facts {
            box.append(NSAttributedString(string: "\n\n確かめたこと", attributes: [.font: Fonts.code, .foregroundColor: Pal.comment]))
            for c in f.checks {
                var text = c.text
                if text.contains("{FETCH}") {
                    text = text.replacingOccurrences(of: "最後の fetch は {FETCH}",
                                                     with: f.fetchAt.map { "最後の fetch は " + vDateText($0, "MM/dd HH:mm") } ?? "fetch の記録がない")
                }
                box.append(NSAttributedString(string: "\n"))
                switch c.result {
                case .ok: box.append(VConfirm.lineText(.init(tone: .ok, text: text), font: Fonts.code))
                case .fail: box.append(VConfirm.lineText(.init(tone: .bad, text: text), font: Fonts.code))
                case .skip: box.append(VConfirm.lineText(.init(tone: .skip, text: text), font: Fonts.code))
                }
            }
        }
        let fields: [VConfirm.Field] = [.init(label: "リポジトリ", value: ch.repoLabel), .init(label: "マージ先", value: targetField),
                                        .init(label: "ブランチ", value: branchField),
                                        .init(label: "判断", value: "全 \(op.input.total) 件: 承認 \(op.input.approved) 件、保留 \(op.input.held) 件")]
        switch form {
        case "run":
            return VConfirm.Model(verb: "merge", mode: "run", warn: warn, bad: "", title: "マージする", fields: fields, lines: extraLines,
                                  boxLabel: "実行するコマンド（メインのチェックアウトで）と、確かめたこと", box: box,
                                  footnote: "マージコミットを 1 つ作る。プッシュ・fetch・ブランチや worktree の削除はしない。失敗したら git merge --abort で元に戻す。",
                                  primary: "マージする", copy: "コマンドをコピー", cancel: "キャンセル",
                                  hint: KeyHints.dialogPrimary("でマージする", cancel: "でキャンセル", pick: false), canPick: false)
        case "disabled":
            let code = op.refusal ?? "no-actions"
            let line = code == "outside-sandbox" ? "シナリオの実行中で、使い捨てのリポジトリではないので、マージしない"
                : code == "repo-mismatch" ? "git が見つけたリポジトリが、メインのチェックアウトと違うか、読めない。マージしない"
                : "--no-actions で起動したので、マージしない"
            return VConfirm.Model(verb: "merge", mode: "disabled", warn: [], bad: code,
                                  title: "マージする（実行しない）", fields: fields, lines: [.init(tone: .bad, text: line)],
                                  boxLabel: "実行するはずだったコマンド", box: box, footnote: "", primary: nil, copy: "コマンドをコピー",
                                  cancel: "閉じる", hint: KeyHints.dialogPlain(pick: false), canPick: false)
        default:   // blocked
            return VConfirm.Model(verb: "merge", mode: "blocked", warn: warn, bad: facts?.checks.first { $0.result == .fail }?.name ?? "",
                                  title: "マージできない", fields: fields, lines: extraLines,
                                  boxLabel: "実行するはずだったコマンドと、確かめたこと", box: box,
                                  footnote: "✗ の項目が解消してから、もう一度ボタンを押す。", primary: nil, copy: "コマンドをコピー",
                                  cancel: "閉じる", hint: KeyHints.dialogPlain(pick: false), canPick: false)
        }
    }

    func mergeWarnings(_ op: VActionOp, _ f: VMergeFacts) -> ([VConfirm.Line], [String]) {
        var l: [VConfirm.Line] = [], w: [String] = []
        if !f.treeSame { l.append(.init(tone: .warn, text: "⚠ マージ後の内容は、検証した内容（ブランチの先端）と同じではない。マージ先に、ブランチに無いコミットが \(f.behind) 件ある")); w.append("tree-differs") }
        if f.gitlink { l.append(.init(tone: .warn, text: "⚠ サブモジュールの参照が変わる。サブモジュールの作業ツリーは、このマージでは更新されない")); w.append("gitlink") }
        if op.input.held > 0 { l.append(.init(tone: .note, text: "保留の項目が \(op.input.held) 件ある")); w.append("held") }
        return (l, w)
    }

    func beginMerge(_ input: VInstructionInput) {
        if busy { actionNote("ACTION refused reason=busy"); appBeep(); rest(); return }
        let ch = input.change
        let kind = ch.kind == .branch ? "branch" : (ch.kind == .uncommitted ? "uncommitted" : "unpushed")
        actionNote("ACTION merge begin change=\(ch.key) kind=\(kind)")
        actionNote("ACTION merge where dir=\(ch.repoDir.isEmpty ? "-" : vTilde(ch.repoDir))")   // the box's 場所 line (10.4)
        busy = true; gen += 1
        c.holdForAction()
        let g = gen
        let dialog = VConfirm(VConfirm.Model(verb: "merge", mode: "run", warn: [], bad: "", title: "", fields: [], lines: [],
                                             boxLabel: "", box: vNoBoxMerge, footnote: "", primary: nil, copy: nil,
                                             cancel: "キャンセル", hint: "", canPick: false))
        let op = VActionOp(.merge, input, buildInstruction(.mergeRequest, input), dialog)
        self.op = op
        wireCopy(op)
        _ = recs(ch)
        op.refusal = disabledCode(.merge, ch)
        if op.refusal != nil {
            dialog.model = mergeModel(op, form: "disabled", facts: nil)
            dialog.primaryEnabled = false
            c.presentConfirm(dialog)
            actionNote("ACTION merge dialog mode=disabled code=\(op.refusal ?? "no-actions")")
            rest(); return
        }
        if ch.repoDir.isEmpty {                                  // no main checkout M (bare): no git call (05 1.1)
            actionNote("ACTION merge refused reason=no-main-checkout"); appBeep(); busy = false; op.dialog.onCancel = nil; self.op = nil; c.releaseHold(); rest(); return
        }
        if ch.kind != .branch || ch.branch.isEmpty || !vIs40(ch.tip) || ch.branch == ch.target {
            actionNote("ACTION merge refused reason=not-mergeable"); appBeep(); busy = false; op.dialog.onCancel = nil; self.op = nil; c.releaseHold(); rest(); return
        }
        // The flow is read before the dialog (a pull-request flow shows none, 10.3 4); meanwhile busy makes the window
        // swallow keys (App.handleInput), so the page and its decisions cannot change under the press (review D2)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let refusal = VGit.mergeGitRefusal(ch.repoDir)      // 05 11: the git part of the gate, off the main thread
            let d = refusal == nil ? detectFlow(repoDir: ch.repoDir) : nil
            // 10.3 4: nil because HEAD is detached goes on (check 1 stops it); any other nil stops the merge
            var flowUnread = false
            if refusal == nil && d == nil {
                let sr = VGit.read(["symbolic-ref", "--short", "-q", "HEAD"], in: ch.repoDir)
                flowUnread = !(sr.status == 1 && !sr.timedOut && sr.out.isEmpty)
            }
            DispatchQueue.main.async {
                guard let self, self.gen == g, self.op === op else { return }
                if let refusal {
                    op.refusal = refusal
                    dialog.model = self.mergeModel(op, form: "disabled", facts: nil)
                    dialog.primaryEnabled = false
                    self.c.presentConfirm(dialog)
                    actionNote("ACTION merge dialog mode=disabled code=\(refusal)")
                    self.rest(); return
                }
                if flowUnread {
                    actionNote("ACTION merge check flow fail reason=unreadable")
                    var f = VMergeFacts()
                    f.checks = [VMergeCheck(name: "flow", result: .fail, text: "マージの方式を確かめられない（git log を読めない）", detail: "reason=unreadable")]
                    op.facts = f
                    dialog.model = self.mergeModel(op, form: "blocked", facts: f)
                    dialog.primaryEnabled = false
                    self.c.presentConfirm(dialog)
                    actionNote("ACTION merge dialog mode=blocked warn=-")
                    self.rest(); return
                }
                if let d, d.flow == .pullRequest {
                    flowCacheLock.lock(); flowCache[ch.repoDir] = (d.targetSha, d.flow); flowCacheLock.unlock()
                    actionNote("ACTION merge refused reason=pull-request-flow"); appBeep()
                    self.busy = false; self.op = nil; self.c.releaseHold()
                    self.onChange?(ch.projectId, ch.key, true)
                    self.rest(); return
                }
                var m = self.mergeModel(op, form: "run", facts: nil)
                m.title = "マージする"
                dialog.model = m
                dialog.primaryEnabled = false
                dialog.status = .init(tone: .note, text: "確かめている…")
                dialog.onPrimary = { [weak self] in if let self, let op = self.op { self.mergeNow(op) } }
                self.c.presentConfirm(dialog)
                DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                    let facts = runMergeChecks(ch)
                    DispatchQueue.main.async {
                        guard let self, self.gen == g, self.op === op else { return }
                        for c in facts.checks { actionNote("ACTION merge check \(c.name) \(c.result.rawValue) \(c.detail)") }
                        op.facts = facts
                        let (lines, warn) = self.mergeWarnings(op, facts)
                        if facts.passed {
                            dialog.model = self.mergeModel(op, form: "run", facts: facts, extraLines: lines, warn: warn)
                            dialog.primaryEnabled = true
                        } else {
                            dialog.model = self.mergeModel(op, form: "blocked", facts: facts, extraLines: lines, warn: warn)
                            dialog.primaryEnabled = false
                            if facts.checks.contains(where: { $0.name == "pinned" && $0.result == .fail && $0.text.hasPrefix("レビューの後に") }) {
                                self.onChange?(ch.projectId, ch.key, true)
                            }
                        }
                        dialog.status = nil
                        actionNote("ACTION merge dialog mode=\(facts.passed ? "run" : "blocked") warn=\(warn.isEmpty ? "-" : warn.joined(separator: ","))")
                        self.rest()
                    }
                }
            }
        }
    }

    func mergeNow(_ op: VActionOp) {
        guard let facts = op.facts else { appBeep(); return }
        let ch = op.input.change
        let dialog = op.dialog
        dialog.executing = true
        dialog.status = .init(tone: .note, text: "マージしている…")
        let pressedAt = vNowISO()
        actionNote("ACTION merge confirm target=\(facts.shaT) tip=\(facts.shaB)")
        merging = true
        var slowFired = false
        let slow = DispatchWorkItem { [weak self] in
            guard let self, self.merging, !slowFired else { return }
            slowFired = true
            dialog.status = .init(tone: .warn, text: "マージが終わらない。フックか署名が止まっている可能性がある（待っている）")
            actionNote("ACTION merge slow")
        }
        op.slowItem = slow
        DispatchQueue.main.asyncAfter(deadline: .now() + VAct.mergeSlowSec, execute: slow)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let out = vRunMerge(ch, facts)
            DispatchQueue.main.async {
                guard let self else { return }
                op.slowItem?.cancel(); op.slowItem = nil
                self.merging = false
                self.resultCount += 1
                dialog.executing = false
                if let changed = out.recheck {
                    op.facts = changed
                    let (lines, warn) = self.mergeWarnings(op, changed)
                    dialog.model = self.mergeModel(op, form: "blocked", facts: changed, extraLines: lines, warn: warn)
                    dialog.primaryEnabled = false
                    dialog.status = .init(tone: .bad, text: "確認の後に状態が変わった。もう一度ボタンを押す")
                    self.rest(); return
                }
                let rec = VActionRecord(verb: "merge", id: "merge-" + facts.shaB.prefix(12), attempt: 1, at: pressedAt, sessionId: "",
                                        textSha256: "", chars: 0, items: [], state: out.state, code: out.code, detail: out.detail,
                                        httpStatus: 0, tip: facts.shaB, target: facts.shaT, commit: out.commit, arrivedAt: "")
                self.put(ch.projectId, ch.key, title: ch.branch, rec)
                if out.state == "merged" {
                    self.finish(nil)
                    self.afterMerge(ch)
                } else {
                    actionNote("ACTION merge failed code=\(out.code)")
                    var m = dialog.model
                    m.title = "マージできなかった"; m.footnote = ""; m.primary = nil; m.cancel = "閉じる"; m.mode = "blocked"
                    m.hint = KeyHints.dialogPlain(pick: false)
                    if !out.stderr.isEmpty {
                        let b = NSMutableAttributedString(attributedString: m.box)
                        b.append(NSAttributedString(string: "\n\ngit の出力", attributes: [.font: Fonts.code, .foregroundColor: Pal.comment]))
                        let lines = out.stderr.split(separator: "\n", omittingEmptySubsequences: false).prefix(20).map { String($0.prefix(300)) }
                        b.append(NSAttributedString(string: "\n" + lines.joined(separator: "\n"), attributes: [.font: Fonts.code, .foregroundColor: Pal.fg]))
                        m.box = b
                    }
                    dialog.model = m
                    dialog.status = .init(tone: .bad, text: out.detail)
                    dialog.onCancel = { [weak self] in
                        guard let self else { return }
                        self.finish("ACTION merge close")
                        // 7.1: the change's own project, which need not be the one shown now
                        if let p = self.c.projects.first(where: { $0.id == ch.projectId }) { p.indexMTime = 0; self.c.refreshStatusAsync(p) }
                    }
                    self.rest()
                }
            }
        }
    }

    /// 05 10.7
    func afterMerge(_ ch: VActionChange) {
        if let p = c.projects.first(where: { $0.id == ch.projectId }) { p.indexMTime = 0; c.refreshStatusAsync(p) }
        flowCacheLock.lock(); flowCache[ch.repoDir] = nil; flowCacheLock.unlock()
        onChange?(ch.projectId, ch.key, true)
    }
}

private let vNoBoxMerge = NSAttributedString(string: "")

struct VMergeOutcome { var state = "", code = "", detail = "", commit = "", stderr = ""; var recheck: VMergeFacts? = nil }

/// 05 10.5 steps 1-4, off the main thread
func vRunMerge(_ ch: VActionChange, _ facts: VMergeFacts) -> VMergeOutcome {
    var out = VMergeOutcome()
    let M = ch.repoDir
    func trim(_ r: ProcResult) -> String { r.outText.trimmingCharacters(in: .whitespacesAndNewlines) }
    // 1 recheck: 1, 2, 3, 6
    let again = runMergeChecks(ch, skipConflict: "recheck")
    let names = ["on-target", "no-operation", "pinned", "main-checkout"]
    var changed: String? = nil
    for n in names {
        guard let c = again.checks.first(where: { $0.name == n }) else { continue }
        if c.result != .ok { changed = n; break }
    }
    if changed == nil && (again.shaT != facts.shaT || again.shaB != facts.shaB) { changed = "pinned" }
    if let n = changed {
        actionNote("ACTION merge recheck changed:\(n)")
        for c in again.checks { actionNote("ACTION merge check \(c.name) \(c.result.rawValue) \(c.detail)") }
        out.recheck = again
        return out
    }
    actionNote("ACTION merge recheck ok")
    let statusBefore = again.statusBefore
    // 2: 10.2's 2 once more right before git merge (files only): an operation started meanwhile stops it as in 1
    let gDir = trim(VGit.read(["rev-parse", "--absolute-git-dir"], in: M))
    let opFiles = ["MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD", "rebase-merge", "rebase-apply", "BISECT_LOG", "index.lock"]
    if gDir.isEmpty || opFiles.contains(where: { FileManager.default.fileExists(atPath: gDir + "/" + $0) }) {
        let full = runMergeChecks(ch, skipConflict: "recheck")
        actionNote("ACTION merge recheck changed:no-operation")
        for c in full.checks { actionNote("ACTION merge check \(c.name) \(c.result.rawValue) \(c.detail)") }
        out.recheck = full
        return out
    }
    // 2 run
    vExecPause?()                               // scenario only: another merge may be started here (merge-foreign-*)
    let argv = ["merge", "--no-ff", "-m", "Merge branch '\(ch.branch)'", facts.shaB]
    if let j = try? JSONSerialization.data(withJSONObject: argv, options: [.withoutEscapingSlashes]) {
        actionNote("ACTION merge exec argv=\(String(decoding: j, as: UTF8.self))")
    }
    let tExec = Date()
    let res = VGit.merge(branch: ch.branch, sha: facts.shaB, in: M, timeout: VAct.mergeSec)
    actionNote("ACTION merge exit status=\(res.status) timedOut=\(res.timedOut) ms=\(res.ms)")
    out.stderr = res.errText
    // 3 state
    func readState() -> (head: [String], mergeHead: Bool, lock: Bool, ok: Bool) {
        let hr = VGit.read(["rev-list", "--parents", "-n", "1", "HEAD"], in: M)
        let gr = VGit.read(["rev-parse", "--absolute-git-dir"], in: M)
        let h = trim(hr).split(separator: " ").map(String.init)
        let G = trim(gr)
        let fm = FileManager.default
        return (h, fm.fileExists(atPath: G + "/MERGE_HEAD"), fm.fileExists(atPath: G + "/index.lock"),
                hr.ok && gr.ok && !G.isEmpty && !h.isEmpty)
    }
    // A read that failed is not a change (review M6): the person is told to look, instead of a false "left partial"
    // 05 10.5 3 / 4.4: nothing further is judged or undone (no new merge --abort)
    func unreadable(_ what: String) -> VMergeOutcome {
        actionNote("ACTION merge state unreadable what=\(what == "HEAD" ? "head" : "status")")
        var o = out
        o.state = "merge-broken"; o.code = "state-unreadable"
        let first = res.timedOut ? "git merge は \(Int(VAct.mergeSec)) 秒で止めた" : "git merge の終了コードは \(res.status)"
        o.detail = "\(first)。その後の状態（\(what)）を読めなかった"
        return o
    }
    var s = readState()
    actionNote("ACTION merge state head=\(s.head.first ?? "-") mergeHead=\(s.mergeHead ? "yes" : "no") lock=\(s.lock ? "yes" : "no")")
    let secs = Int(VAct.mergeSec)
    func statusNow() -> Data? {
        let r = VGit.read(["status", "--porcelain=v1", "-z", "--untracked-files=all", "--ignore-submodules=dirty"], in: M)
        return r.ok && !r.truncated ? r.out : nil
    }
    func verify(_ h: [String]) -> Bool { h.count == 3 && h[1] == facts.shaT && h[2] == facts.shaB }
    func verifyLog(_ h: [String], ok: Bool, tree: String? = nil) {
        let p = h.dropFirst().map { $0 }
        actionNote("ACTION merge verify head=\(h.first ?? "-") p1=\(p.first ?? "-") p2=\(p.count > 1 ? p[1] : "-")"
                   + (tree.map { " tree=\($0)" } ?? "") + (ok ? " ok" : " mismatch"))
    }
    func parentsText(_ h: [String]) -> String {
        "マージは終わったが、親が期待と違う（HEAD \((h.first ?? "").prefix(7))、親 \(h.dropFirst().map { String($0.prefix(7)) }.joined(separator: "・"))）。期待は \(facts.shaT.prefix(7)) と \(facts.shaB.prefix(7))"
    }
    // 4 decide
    if !s.ok { return unreadable("HEAD") }      // 3 before 4: a state not read stops the judgement first
    if res.status != 0 && s.lock {
        out.state = "merge-broken"; out.code = "index-lock"
        out.detail = "index.lock が残っている。ほかの git が動いていないことを確かめてから、手で対処する"
        return out
    }
    if res.status == 0 {
        if verify(s.head) {
            let tr = VGit.read(["rev-parse", "HEAD^{tree}"], in: M)
            let tree = trim(tr)
            let readable = tr.ok && vIs40(tree)                 // a failed read is never "differs" (05 10.5 A)
            let same = tree == facts.mergedTree
            verifyLog(s.head, ok: true, tree: !readable ? "unreadable" : (same ? "same" : "differs"))
            actionNote("ACTION merge done commit=\(s.head[0])")
            out.state = "merged"; out.commit = s.head[0]
            if !readable { out.code = "ok"; out.detail = " マージコミットの内容を、事前に確かめた内容と比べられなかった" }
            else if same { out.code = "ok" }
            else { out.code = "tree-differs"; out.detail = " マージコミットの内容が、事前に確かめた内容と違う（フックやフィルターが変えた可能性がある）" }
        } else {
            verifyLog(s.head, ok: false)
            out.state = "merge-broken"; out.code = "parents"; out.detail = parentsText(s.head)
        }
        return out
    }
    if s.mergeHead {   // C
        // 05 10.5 C: undo only a MERGE_HEAD this merge wrote (its first line is shaB, written at or after tExec);
        // another person's merge in M is left as it is, with its half-resolved contents
        let mhPath = (gDir.isEmpty ? trim(VGit.read(["rev-parse", "--absolute-git-dir"], in: M)) : gDir) + "/MERGE_HEAD"
        let mhFirst = ((try? String(contentsOfFile: mhPath, encoding: .utf8)) ?? "").split(separator: "\n").first.map(String.init) ?? ""
        let mhTime = (try? FileManager.default.attributesOfItem(atPath: mhPath))?[.modificationDate] as? Date
        if mhFirst.trimmingCharacters(in: .whitespaces) != facts.shaB || mhTime == nil || mhTime! < tExec {
            let short = String(mhFirst.prefix(7))
            actionNote("ACTION merge foreign mergeHead=\(short.isEmpty ? "-" : short)")
            out.state = "merge-failed"; out.code = "foreign-merge"
            out.detail = "メインのチェックアウトで別のマージが進んでいる（MERGE_HEAD \(short.isEmpty ? "を読めない" : short)）。何も取り消していない"
            return out
        }
        let a = VGit.mergeAbort(in: M)
        actionNote("ACTION merge abort status=\(a.status)")
        s = readState()
        guard s.ok else { return unreadable("HEAD") }
        guard let st = statusNow() else { return unreadable("status") }
        let clean = st == statusBefore
        actionNote("ACTION merge state head=\(s.head.first ?? "-") mergeHead=\(s.mergeHead ? "yes" : "no") lock=\(s.lock ? "yes" : "no") clean=\(clean ? "same" : "differs")")
        if s.head.first == facts.shaT && !s.mergeHead && clean {
            out.state = "merge-failed"; out.code = res.timedOut ? "timeout" : "git-failed"
            out.detail = res.timedOut ? "git merge が \(secs) 秒で終わらなかったので止めて取り消した" : "git merge が失敗したので取り消した（終了コード \(res.status)）"
        } else {
            out.state = "merge-broken"; out.code = "abort-failed"
            out.detail = "git merge が失敗し、取り消しも失敗した（git merge --abort の終了コード \(a.status)）"
        }
        return out
    }
    if s.head.first == facts.shaT {   // D
        guard let now = statusNow() else { return unreadable("status") }
        if now == statusBefore {
            actionNote("ACTION merge unchanged")
            out.state = "merge-failed"; out.code = res.timedOut ? "timeout" : "git-failed"
            out.detail = res.timedOut ? "git merge が \(secs) 秒で終わらなかったので止めた。何も変わっていない"
                                      : "git merge が始まる前に失敗した（終了コード \(res.status)）。何も変わっていない"
        } else {
            actionNote("ACTION merge state head=\(s.head.first ?? "-") mergeHead=no lock=no clean=differs")
            let before = Set(vStatusEntries(statusBefore).map { $0.1.joined(separator: "\u{0}") })
            let n = vStatusEntries(now).filter { !before.contains($0.1.joined(separator: "\u{0}")) }.count
            out.state = "merge-broken"; out.code = "left-partial"
            out.detail = res.timedOut ? "git merge が \(secs) 秒で終わらなかったので止めた。マージの途中の内容がメインのチェックアウトに残っている（\(n) 件）。手で確かめる"
                                      : "git merge が途中で止まり、マージの途中の内容がメインのチェックアウトに残っている（\(n) 件）。手で確かめる"
        }
        return out
    }
    // E
    let ok = verify(s.head)
    verifyLog(s.head, ok: ok)
    if ok { out.state = "merged"; out.code = "git-warning"; out.commit = s.head[0]; out.detail = "マージコミットはできたが、git が失敗を返した（終了コード \(res.status)）" }
    else { out.state = "merge-broken"; out.code = "parents"; out.detail = parentsText(s.head) }
    return out
}


// MARK: - facade

/// What an item points at, from VReviewItem.anchor (05 4.2)
func vSubject(_ anchor: String) -> VSubject {
    guard let c = anchor.firstIndex(of: ":") else { return .other }
    let kind = String(anchor[..<c]), rest = String(anchor[anchor.index(after: c)...])
    if kind == "file" { return rest.isEmpty ? .other : .file(path: rest) }
    let body: String
    if let c2 = rest.firstIndex(of: ":") { body = String(rest[rest.index(after: c2)...]) }
    else if kind == "screen" { body = "" }
    else { return .other }                                    // 05 4.2: not split into screen and body
    func split1(_ s: String, _ sep: Character) -> (String, String)? {
        guard let i = s.firstIndex(of: sep) else { return nil }
        return (String(s[..<i]), String(s[s.index(after: i)...]))
    }
    switch kind {
    case "row", "noplat", "note":
        let m = body.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        if m.isEmpty { return .other }
        return kind == "note" ? .note(method: m) : .row(method: m)
    case "excl":
        let p = body.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        return p.count == 3 ? .exclusion(method: p[0], op: p[1], status: p[2]) : .other
    case "unreached": return body.isEmpty ? .other : .unreached(op: body)
    case "method": return body.isEmpty ? .other : .method(body)
    case "baseline": return body.isEmpty ? .other : .baseline(spec: body)
    case "rule": return body.isEmpty ? .other : .rule(id: body)
    case "cond": return body.isEmpty ? .other : .condition(name: body)
    case "unit": return split1(body, ":").map { .unitCase(target: $0.0, name: $0.1) } ?? .other
    case "api": return split1(body, " ").map { .api(verb: $0.0, path: $0.1) } ?? .other
    case "screen": return .screen
    case "part": return split1(body, ":").map { .part(kind: $0.0, name: $0.1) } ?? .other
    default: return .other
    }
}

/// The review's change as the actions read it (05 1.1)
func vActionChange(_ r: VReview, project p: Project) -> VActionChange {
    let ch = r.change
    var label = p.name; while label.hasSuffix("/") { label.removeLast() }
    if !ch.repo.isEmpty { label += "/" + ch.repo }
    var authors: [VActionAuthor] = []
    if let s = r.author.sessionId { authors.append(VActionAuthor(sessionId: s, viaAgent: r.author.via == .agent)) }
    for s in r.author.candidates where !authors.contains(where: { $0.sessionId == s }) {
        authors.append(VActionAuthor(sessionId: s, viaAgent: false))
    }
    // 05 1.1: a branch / unpushed change runs in M (the repository's main checkout); "" without M (bare)
    return VActionChange(projectId: p.id, key: ch.id, kind: ch.kind, repoDir: ch.kind == .uncommitted ? ch.dir : (ch.mainDir ?? ""), repoLabel: label,
                         branch: ch.branch ?? "", tip: ch.kind == .uncommitted ? "" : ch.tip, target: ch.target,
                         base: ch.base?.name ?? "", baseSha: ch.base?.sha ?? "", mergeBase: ch.before,
                         worktree: ch.checkout?.path, authors: authors, openDir: ch.dir)
}

/// The items judged fix, in the review's order (05 1.1). Only names and places are read, never the items' texts
func vInstructionItems(_ r: VReview) -> [VInstructionItem] {
    r.items.compactMap { it in
        guard r.decisions[it.key]?.d == .fix else { return nil }
        let parts = it.screenKey.split(separator: "|", omittingEmptySubsequences: false)
        return VInstructionItem(key: it.key, category: it.category, rule: it.rule, subject: vSubject(it.anchor),
                                screen: parts.count > 1 ? String(parts[1]) : "",
                                spec: it.specLoc.map { VRef(path: $0.rel, line: $0.line) },
                                code: it.code.map { VCodeRef(path: $0.rel, line: $0.line, platform: $0.platform ?? "") })
    }
}

/// UTC ISO 8601 to the second (05 4.4)
let vISO: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; f.timeZone = TimeZone(identifier: "UTC"); return f }()
func vNowISO() -> String { vISO.string(from: Date()) }

/// The actions of the review page: sending fix instructions and merge requests, merging (05)
final class VActions {
    unowned let c: MainController
    init(_ c: MainController) { self.c = c }

    var records: [String: [VActionRecord]] = [:]   // VActionChange.recordKey -> records, in the order added
    private var loadedKeys: Set<String> = []
    var busy = false
    var gen = 0
    var onChange: ((_ projectId: String, _ changeKey: String, _ reload: Bool) -> Void)?
    var parked: VConfirm?
    var onRest: (() -> Void)?
    private(set) var merging = false
    /// results shown (8.5 / 10.5): the scenario driver waits on it
    var resultCount = 0
    /// 05 14.6: the VINSTR item lines of a press on the page, printed right after the begin line (scenarios only)
    var itemLines: [String]?
    /// the arrival watchers' last seen status of the target (05 4.4: "the other is working")
    var lastStatus: [String: String] = [:]          // record id -> status
    var arrivals: [VArrival] = []
    /// the operation in progress (the open dialog's)
    var op: VActionOp?

    // MARK: gate

    func disabledCode(_ verb: VVerb, _ change: VActionChange) -> String? {
        switch verb {
        case .fix, .mergeRequest:
            return actionGate.send ? nil : actionGate.reason
        case .merge:
            if change.repoDir.isEmpty { return actionGate.mergeRoot == nil ? actionGate.mergeReason : nil }   // no M: 10.3 says why
            return VGit.mergePathRefusal(change.repoDir)   // the path part; the git part runs behind the dialog (05 11)
        }
    }

    // MARK: records

    /// The change's records, read from review.json the first time (05 4.4)
    func recs(_ ch: VActionChange) -> [VActionRecord] { recs(project: ch.projectId, changeKey: ch.key) }
    func recs(project: String, changeKey: String) -> [VActionRecord] {
        let k = project + "\n" + changeKey
        if !loadedKeys.contains(k) {
            loadedKeys.insert(k)
            if c.reviewStore.stamp == nil { c.reviewStore.load() }   // review.json is read lazily (04 9.3)
            let stored = c.reviewStore.actions(project: project, changeKey: changeKey)
            var mine = records[k] ?? []
            for r in stored where !mine.contains(where: { $0.id == r.id }) { mine.append(r) }
            records[k] = mine
            recheckAfterRestart(project: project, changeKey: changeKey)
        }
        return records[k] ?? []
    }

    /// review.json is written only by a normal start, or a scenario whose state dir is inside its sandbox (05 11.2)
    var persist: Bool {
        guard c.reviewStore.writable else { return false }
        guard let sc = c.opts.scenario else { return true }
        let sandbox = c.opts.scenarioConfig.str(sc + ".sandbox")
        guard sandbox.hasPrefix("/"), let sb = realPath(sandbox), let sd = realPath(c.opts.stateDir) else { return false }
        return sd == sb || sd.hasPrefix(sb + "/")
    }

    /// Adds or replaces (same id) a record, stores it when allowed, and tells the page
    func put(_ project: String, _ changeKey: String, title: String, _ r: VActionRecord) {
        let k = project + "\n" + changeKey
        _ = recs(project: project, changeKey: changeKey)
        var list = records[k] ?? []
        if let i = list.firstIndex(where: { $0.id == r.id }) { list[i] = r } else { list.append(r) }
        records[k] = list
        if persist { _ = c.reviewStore.setAction(project: project, changeKey: changeKey, r) }
        onChange?(project, changeKey, false)
    }

    // MARK: the page

    func primary(change: VActionChange, blockers: [String], undecided: Int, fix: Int, flow: VMergeFlow?) -> VPrimary {
        let merged = recs(change).last { $0.state == "merged" && !change.tip.isEmpty && $0.tip == change.tip }
        return vPrimary(kind: change.kind, blockers: blockers, undecided: undecided, fix: fix, flow: flow,
                        merged: merged.map { String($0.commit.prefix(7)) }, hasMain: !change.repoDir.isEmpty)
    }

    func status(project: String, changeKey: String) -> VActionStatus? {
        guard let r = recs(project: project, changeKey: changeKey).last else { return nil }
        return vStatusLine(r, busy: lastStatus[r.id] == "busy")
    }

    func flowStored(_ repoDir: String) {
        guard let p = c.current else { return }
        onChange?(p.id, "", false)
    }

    // MARK: start

    func begin(_ verb: VVerb, _ input: VInstructionInput) {
        if verb == .merge { beginMerge(input) } else { beginSend(verb, input) }
    }

    /// Ends the operation: the dialog closed (05 8.2 step 9)
    func finish(_ log: String?) {
        if let log { actionNote(log) }
        c.closeConfirm()
        parked = nil
        op = nil
        busy = false
        gen += 1
        rest()
    }

    func rest() { onRest?() }
}

/// The page's 1 line for the change's last record (05 4.4)
func vStatusLine(_ r: VActionRecord, busy: Bool) -> VActionStatus {
    let mr = r.verb == "merge-request"
    let what = mr ? "マージの依頼" : "指示"
    func hm(_ s: String) -> String { vISO.date(from: s).map { vDateText($0, "HH:mm") } ?? "--:--" }
    let at = hm(r.at)
    switch r.state {
    case "posting": return VActionStatus(text: "送信中…", tone: .info)
    case "sent":
        let head = mr ? "マージの依頼を送った（\(at)）" : "指示を送った（\(at)）"
        return VActionStatus(text: head + (busy ? "。相手は作業中で、まだ受け取っていない" : "。届いたかを確かめている…"), tone: .info)
    case "arrived": return VActionStatus(text: "\(what)が届いた（\(hm(r.arrivedAt.isEmpty ? r.at : r.arrivedAt))）", tone: .ok)
    case "missing":
        if r.code == "session-ended" { return VActionStatus(text: "\(what)が届く前に、相手のセッションが終了した（\(at) に送信）", tone: .warn) }
        return VActionStatus(text: "\(what)が届いていない（\(at) に送信）。もう一度送るか、" + (mr ? "依頼の文" : "指示文") + "をコピーして渡す", tone: .warn)
    case "unconfirmed": return VActionStatus(text: (mr ? "マージの依頼を送った" : "指示を送った") + "（\(at)）。届いたかは確かめられない", tone: .warn)
    case "unknown": return VActionStatus(text: "\(what)が届いたか分からない（\(at) に送信）。確かめている…", tone: .warn)
    case "undelivered", "failed": return VActionStatus(text: (mr ? "マージの依頼を送れなかった: " : "指示を送れなかった: ") + r.detail, tone: .bad)
    case "merged":
        let base = "マージした（\(at)、\(r.commit.prefix(7))）。プッシュはしていない"
        if r.code == "tree-differs" || (r.code == "ok" && !r.detail.isEmpty) { return VActionStatus(text: base + r.detail, tone: .warn) }
        if r.code == "git-warning" { return VActionStatus(text: base + " " + r.detail, tone: .warn) }   // 05 4.4: E
        return VActionStatus(text: base, tone: .ok)
    case "merge-failed": return VActionStatus(text: "マージできなかった: " + r.detail, tone: .bad)
    case "merge-broken":
        if r.code == "state-unreadable" { return VActionStatus(text: "マージの結果を確かめられなかった。メインのチェックアウトを確かめる: " + r.detail, tone: .bad) }
        return VActionStatus(text: "マージが途中で止まっている。メインのチェックアウトを確かめる: " + r.detail, tone: .bad)
    default: return VActionStatus(text: r.state, tone: .info)
    }
}

extension MainController {
    /// The review page's button was pressed (05 1.2). Main thread.
    func reviewAction(_ r: VReview) {
        if reviewForeign(r) { refuseForeign(); return }       // 04 8.1, 12 2.1 (6h): another project's review tab
        guard let p = current else { appBeep(); return }
        let change = vActionChange(r, project: p)
        let items = vInstructionItems(r)
        let prim = reviewPrimary(r)
        guard let verb = prim.verb else { appBeep(); return }
        if scenarioRunning && verb == .fix {   // 05 14.6: what the instruction is built from, in its order
            actions.itemLines = r.items.filter { r.decisions[$0.key]?.d == .fix }.map { it in
                let spec = it.specLoc.map { "\($0.rel):\($0.line)" } ?? "-"
                let code = it.code.isEmpty ? "-" : it.code.map { "\($0.rel):\($0.line):\($0.platform ?? "")" }.joined(separator: ",")
                return "VINSTR item key=\(it.key) rule=\(it.rule) cat=\(it.category.id) anchor='\(it.anchor)' screen='\(it.screenKey)'"
                    + " spec=\(spec) code=\(code)"
            }
        }
        let approved = r.items.filter { r.decisions[$0.key]?.d == .approve }.count
        let held = r.items.filter { r.decisions[$0.key]?.d == .hold }.count
        actions.begin(verb, VInstructionInput(change: change, items: verb == .fix ? items : [], total: r.items.count,
                                              approved: approved, held: held))
    }

    /// whether the page's button is drawn as one that can be pressed: a verb, and the review's project is the current
    /// one (6h). Only the colour: a press is decided by reviewAction (6i)
    func reviewCanPress(_ r: VReview, _ prim: VPrimary) -> Bool { prim.verb != nil && !reviewForeign(r) }

    /// The 1 line under the page's button (05 2.2 (1)); nil when the change has no record
    func reviewActionStatus(_ r: VReview) -> VActionStatus? {
        actions.status(project: r.projectId, changeKey: r.change.id)      // the review's project (12 2.1, 6i)
    }

    /// VActions.onChange (05 2.2 (2)): reload lists the changes again and rebuilds the shown review; otherwise only
    /// the shown review is laid out again (its button and its 1 line), keeping the selection
    func reviewActionChanged(_ pid: String, _ key: String, _ reload: Bool) {
        guard let p = current, p.id == pid else { return }
        let shown = reviewOn
        let concerns = shown.map { (key.isEmpty || $0.change.id == key) && $0.projectId == pid } ?? false
        if reload {
            if key.isEmpty { for id in reviews.keys { reviewStale.insert(id) } } else { reviewStale.insert(key) }
            refreshChangesAsync(p)
            if concerns, let r = shown { navQuietly { openReview(r.change.id, record: false) } }     // I5c (5)
        } else if concerns, let r = shown {
            reviewRelayout(r)
        }
    }

    /// The kind of the page's button (05 1.2, 1.3). Main thread.
    func reviewPrimary(_ r: VReview) -> VPrimary {
        let undecided = r.items.filter { r.decisions[$0.key] == nil }.count
        let fix = r.items.filter { r.decisions[$0.key]?.d == .fix }.count
        // another project's review tab (04 8.1, 12 2.1 (6h)): from the review alone, not from the current project's
        // records and checkouts; its button is drawn as one that cannot be pressed (reviewCanPress)
        guard let p = current, !reviewForeign(r) else {
            return vPrimary(kind: r.change.kind, blockers: r.blockers, undecided: undecided, fix: fix, flow: nil, merged: nil,
                            hasMain: r.change.kind == .uncommitted || r.change.mainDir != nil)
        }
        return actions.primary(change: vActionChange(r, project: p), blockers: r.blockers, undecided: undecided, fix: fix,
                               flow: r.change.mainDir.map { vCachedFlow(repoDir: $0) } ?? nil)   // keyed by M (10.1)
    }
}

// MARK: - scenario

extension Scenario {
    /// The page's actions line (05 2.2 (1)) for the REVIEW page line's status= (04 13.3); "-" without a record
    func reviewActionStatusText(_ r: VReview) -> String { c.reviewActionStatus(r)?.text ?? "-" }

    private func actionInput(_ root: String) -> VInstructionInput? {
        guard let d = cfg.value(root + ".change") as? [String: Any] else { return nil }
        func s(_ k: String) -> String { d[k] as? String ?? "" }
        let kind: VChange.Kind = s("kind") == "uncommitted" ? .uncommitted : (s("kind") == "unpushed" ? .unpushed : .branch)
        let authors = (d["authors"] as? [[String: Any]] ?? []).compactMap { a -> VActionAuthor? in
            guard let id = a["sessionId"] as? String else { return nil }
            return VActionAuthor(sessionId: id, viaAgent: a["viaAgent"] as? Bool ?? false)
        }
        let change = VActionChange(projectId: c.current?.id ?? "", key: s("key"), kind: kind, repoDir: s("repoDir"),
                                   repoLabel: s("repoLabel"), branch: s("branch"), tip: s("tip"), target: s("target"),
                                   base: s("base"), baseSha: s("baseSha"), mergeBase: s("mergeBase"),
                                   worktree: d["worktree"] as? String, authors: authors)
        let items = (cfg.value(root + ".items") as? [[String: Any]] ?? []).map { it -> VInstructionItem in
            let cat = VCategory.allCases.first { $0.id == (it["category"] as? String ?? "") } ?? .broken
            let spec = (it["spec"] as? [String: Any]).map { VRef(path: $0["path"] as? String ?? "", line: $0["line"] as? Int ?? 0) }
            let code = (it["code"] as? [[String: Any]] ?? []).map {
                VCodeRef(path: $0["path"] as? String ?? "", line: $0["line"] as? Int ?? 0, platform: $0["platform"] as? String ?? "")
            }
            return VInstructionItem(key: it["key"] as? String ?? "", category: cat, rule: it["rule"] as? String ?? "",
                                    subject: vSubject(it["anchor"] as? String ?? ""), screen: it["screen"] as? String ?? "",
                                    spec: spec, code: code)
        }
        return VInstructionInput(change: change, items: items, total: cfg.int(root + ".counts.total", 0),
                                 approved: cfg.int(root + ".counts.approved", 0), held: cfg.int(root + ".counts.held", 0))
    }

    func applyTiming(_ root: String) {
        guard let t = cfg.value(root + ".timing") as? [String: Any] else { return }
        let known: Set<String> = ["replyTimeoutSec", "retryDelaySec", "pollFastSec", "fastUntilSec", "pollSlowSec", "giveUpSec",
                                  "notArrivedSec", "quietSec", "mergeSec", "mergeSlowSec"]
        for k in t.keys.sorted() where !known.contains(k) { say("\(root) bad-timing \(k)") }   // 05 3.6
        func v(_ k: String) -> Double? { (t[k] as? NSNumber)?.doubleValue }
        if let x = v("replyTimeoutSec") { VAct.replyTimeoutSec = x }
        if let x = v("retryDelaySec") { VAct.retryDelaySec = x }
        if let x = v("pollFastSec") { VAct.pollFastSec = x }
        if let x = v("fastUntilSec") { VAct.fastUntilSec = x }
        if let x = v("pollSlowSec") { VAct.pollSlowSec = x }
        if let x = v("giveUpSec") { VAct.giveUpSec = x }
        if let x = v("notArrivedSec") { VAct.notArrivedSec = x }
        if let x = v("quietSec") { VAct.quietSec = x }
        if let x = v("mergeSec") { VAct.mergeSec = x }
        if let x = v("mergeSlowSec") { VAct.mergeSlowSec = x }
    }

    private func sendKeys(_ keys: [String], _ then: @escaping () -> Void) {
        var rest = keys
        func next() {
            guard !rest.isEmpty else { then(); return }
            let k = rest.removeFirst()
            switch k {
            case "right": key("", code: 124)
            case "left": key("", code: 123)
            case "tab": key("\t", code: 48)
            case "enter": key("\r", code: 36)
            case "cmd-enter": key("\r", code: 36, mods: .command)
            case "esc": key("\u{1b}", code: 53)
            case "down": key("", code: 125)
            case "up": key("", code: 126)
            // held down (the OS's repeat, isARepeat; 03 15.1, send-held): only the moves repeat
            case "enter-held": key("\r", code: 36, repeated: true)
            case "tab-held": key("\t", code: 48, repeated: true)
            case "right-held": key("", code: 124, repeated: true)
            // the confirm window as it is now ("none" when it is closed)
            case "dump": say("VKEYS-DIALOG " + (c.confirm?.dump() ?? "none"))
            default: key(k)
            }
            after(0.15, next)
        }
        next()
    }

    private func statusLine(_ ch: VActionChange) {
        let st = c.actions.status(project: ch.projectId, changeKey: ch.key)
        say("VSTATUS \(st?.text ?? "-")")
    }

    /// One begin and its rests until the case's end (05 14.3 steps 3-5)
    private func actionCycle(_ verb: VVerb, _ input: VInstructionInput, keys: [String], stopEarly: Bool, pause: String,
                             still: String?, start: (() -> Void)? = nil, _ done: @escaping () -> Void) {
        let ch = input.change
        let a = c.actions
        var keysSent = false, finished = false
        let startResults = a.resultCount
        let guardWait = (cfg.value(name + ".noGuardWait") as? Bool) == true ? 0 : VAct.enterGuardSec + 0.05
        func end() {
            guard !finished else { return }
            finished = true
            a.onRest = nil
            if stopEarly, c.confirm != nil, c.confirm?.executing == false { key("\u{1b}", code: 53) }
            after(0.3) { self.statusLine(ch); done() }
        }
        func shapeReady(_ d: VConfirm) -> Bool {
            !d.model.title.isEmpty && d.status?.text != "送信先を確かめている…" && d.status?.text != "確かめている…"
        }
        func check() {
            guard !finished else { return }
            let last = a.recs(ch).last
            let closed = c.confirm == nil && c.overlay == nil && !a.busy
            let resulted = a.resultCount > startResults
            if stopEarly && resulted { end(); return }
            if closed && (last == nil || !["posting", "sent", "unknown"].contains(last!.state)) { end(); return }
            if !closed, resulted, let l = last, ["failed", "undelivered", "merge-failed", "merge-broken"].contains(l.state) { end(); return }
            if !closed, let l = last, verb != .merge, ["missing", "arrived", "unconfirmed"].contains(l.state), resulted { end(); return }
            if !closed, keysSent, let d = c.confirm, !d.executing, verb == .merge || ["copy-only", "blocked"].contains(d.model.mode),
               ["blocked", "disabled", "copy-only"].contains(d.model.mode) { end(); return }
        }
        a.onRest = { [weak self] in
            guard let self, !finished else { return }
            if let o = self.c.overlay, o.kind == "vsession", let choice = a.op?.choice {
                say("VPICK rows=\(choice.candidates.count) eligible=\(choice.candidates.filter { $0.cannot == nil }.count)")
                // with pickKeys, the list is driven by keys as a person does (review dialog N1: keys reach the list)
                let pickKeys = self.cfg.list(self.name + ".pickKeys")
                if !pickKeys.isEmpty { self.after(0.2) { self.sendKeys(pickKeys) {} }; return }
                let pick = self.cfg.int(self.name + ".pick", 0)
                self.after(0.2) { o.select(pick); o.pick() }
                return
            }
            if let d = self.c.confirm { say(d.dump()) }
            if let d = self.c.confirm, !keysSent, shapeReady(d) {
                keysSent = true
                if let still {
                    self.shot(still) { self.key("\u{1b}", code: 53); self.after(0.3) { finished = true; a.onRest = nil; done() } }
                    return
                }
                let go = { self.after(guardWait) { self.sendKeys(keys) { self.after(0.4) { check() } } } }
                if !pause.isEmpty && pause != "exec" && d.model.mode == "run" {
                    self.pendingShot = go
                    say("PAUSE \(pause)")
                } else { go() }
                return
            }
            check()
        }
        if let start { start() } else { a.begin(verb, input) }
        after(180) { if !finished { say("VSTATUS-TIMEOUT"); end() } }
    }

    /// The REVIEW scenario's act (05 2.2 (4)): the page's button, then the same rests as VSEND until the end
    func reviewAct(_ r: VReview, _ done: @escaping () -> Void) {
        guard let p = c.current, let verb = c.reviewPrimary(r).verb else { c.reviewAction(r); done(); return }
        let input = VInstructionInput(change: vActionChange(r, project: p), items: [], total: r.items.count, approved: 0, held: 0)
        actionCycle(verb, input, keys: cfg.list("REVIEW.keys"), stopEarly: false, pause: "", still: nil,
                    start: { self.c.reviewAction(r) }) {
            // the REVIEW steps that follow send keys to the page: a dialog still open is closed first
            if self.c.confirm != nil { self.key("\u{1b}", code: 53); self.after(0.3, done) } else { done() }
        }
    }

    func vSend(_ done: @escaping () -> Void) {
        guard cfg.value("VSEND") is [String: Any], let input = actionInput("VSEND") else { say("VSEND no-config"); done(); return }
        applyTiming("VSEND")
        if (cfg.value("VSEND.restartCheck") as? Bool) == true {
            let ch = input.change
            _ = c.actions.status(project: ch.projectId, changeKey: ch.key)
            var waited = 0.0
            func poll() {
                let st = c.actions.recs(ch).last?.state ?? ""
                if !["posting", "sent", "unknown"].contains(st) || waited > 20 { statusLine(ch); done(); return }
                waited += 0.2; after(0.2, poll)
            }
            after(0.2, poll)
            return
        }
        let verb: VVerb = cfg.str("VSEND.verb") == "merge-request" ? .mergeRequest : .fix
        let input2 = VInstructionInput(change: input.change, items: verb == .fix ? input.items : [], total: input.total,
                                       approved: input.approved, held: input.held)
        let repeatN = cfg.int("VSEND.repeat", 1)
        let stopAfter = (cfg.value("VSEND.stopAfterResult") as? Bool) == true
        let still = ProcessInfo.processInfo.environment["VSEND_STILL"] == "1" ? "VSEND-dialog" : nil
        actionCycle(verb, input2, keys: cfg.list("VSEND.keys"), stopEarly: stopAfter || repeatN == 2, pause: "", still: still) {
            guard repeatN == 2, still == nil else { done(); return }
            self.actionCycle(verb, input2, keys: self.cfg.list("VSEND.keys2"), stopEarly: stopAfter, pause: "", still: nil, done)
        }
    }

    /// VMERGE.fromPage = <branch>: the merge starts from the opened review page (V3's VReview -> vActionChange), as a
    /// person does, so where it runs (M) comes from the page and not from the config (05 14.7 merge-open-worktree,
    /// merge-bare). Prints the page's button; presses it only when it can be pressed.
    func vMergeFromPage(_ branch: String, _ done: @escaping () -> Void) {
        applyTiming("VMERGE")
        guard let p = c.current else { say("VMERGE no-project"); done(); return }
        var waited = 0.0
        func findChange() {
            if let ch = p.changes.first(where: { $0.branch == branch && $0.kind == .branch }) {
                c.openReview(ch.id, record: false)
                waitPage(ch.id)
                return
            }
            if waited >= 60 { say("VMERGE page no-change branch=\(branch)"); done(); return }
            if !p.changesBusy { c.refreshChangesAsync(p) }
            waited += 0.5; after(0.5, findChange)
        }
        func waitPage(_ id: String) {
            if let r = c.reviewOn, r.change.id == id, (cfg.value("VMERGE.approveAll") as? Bool) == true,
               let i = r.items.firstIndex(where: { r.decisions[$0.key]?.d != .approve }) {
                c.reviewDecideAt(i, .approve)          // the page's own decision path (04 8.7)
                after(0.2) { waitPage(id) }
                return
            }
            if let r = c.reviewOn, r.change.id == id, c.reviewPrimary(r) != .checking || waited >= 60 {
                let prim = c.reviewPrimary(r)
                say("VMERGE page change=\(id) main=\(r.change.mainDir.map { vTilde($0) } ?? "-") button=\"\(prim.label)\" enabled=\(prim.verb != nil)")
                guard prim.verb == .merge else { done(); return }
                let input = VInstructionInput(change: vActionChange(r, project: p), items: [], total: r.items.count,
                                              approved: r.items.filter { r.decisions[$0.key]?.d == .approve }.count,
                                              held: r.items.filter { r.decisions[$0.key]?.d == .hold }.count)
                actionCycle(.merge, input, keys: cfg.list("VMERGE.keys"), stopEarly: false, pause: "", still: nil,
                            start: { self.c.reviewAction(r) }, done)
                return
            }
            waited += 0.5; after(0.5) { waitPage(id) }
        }
        findChange()
    }

    func vMerge(_ done: @escaping () -> Void) {
        if cfg.str("VMERGE.pause") == "exec" {      // 14.7: PAUSE exec right before git merge, released by SIGUSR2
            vExecPause = { [weak self] in
                let sem = DispatchSemaphore(value: 0)
                DispatchQueue.main.async { self?.pendingShot = { sem.signal() }; say("PAUSE exec") }
                _ = sem.wait(timeout: .now() + 120)
            }
        }
        if let branch = cfg.value("VMERGE.fromPage") as? String { vMergeFromPage(branch, done); return }
        guard cfg.value("VMERGE") is [String: Any], let input = actionInput("VMERGE") else { say("VMERGE no-config"); done(); return }
        applyTiming("VMERGE")
        let still = ProcessInfo.processInfo.environment["VMERGE_STILL"] == "1" ? "VMERGE-dialog" : nil
        let dir = input.change.repoDir
        DispatchQueue.global(qos: .userInitiated).async {
            let d = detectFlow(repoDir: dir)
            DispatchQueue.main.async {
                say("VFLOW \(d == nil ? "unreadable" : (d!.flow == .pullRequest ? "pull-request" : "local"))")
                self.actionCycle(.merge, VInstructionInput(change: input.change, items: [], total: input.total,
                                                           approved: input.approved, held: input.held),
                                 keys: self.cfg.list("VMERGE.keys"), stopEarly: false, pause: self.cfg.str("VMERGE.pause"),
                                 still: still, done)
            }
        }
    }

    func vPrimaryCheck(_ done: @escaping () -> Void) {
        typealias Row = (VChange.Kind, [String], Int, Int, VMergeFlow?, String?, String, String)
        let rows: [Row] = [
            (.branch, [], 0, 0, .local, "abc1234", "merged", "マージ済み abc1234"),
            (.branch, ["変更が見つからない"], 0, 0, .local, nil, "blocked", "進めない（変更が見つからない）"),
            (.branch, [], 2, 1, .local, nil, "pending", "残り 2 件が未判断"),
            (.branch, [], 0, 3, nil, nil, "fix", "AI エージェントに修正を指示する（3 件）"),
            (.uncommitted, [], 0, 0, .local, nil, "noMerge", "マージできない（未コミットの変更）"),
            (.unpushed, [], 0, 0, .local, nil, "reviewOnly", "マージのボタンは無い（未プッシュのコミット）"),
            (.unpushed, [], 0, 1, .local, nil, "fix", "AI エージェントに修正を指示する（1 件）"),
            (.branch, [], 0, 0, nil, nil, "checking", "確かめている…"),
            (.branch, [], 0, 0, .pullRequest, nil, "mergeRequest", "マージを依頼する"),
            (.branch, [], 0, 0, .local, nil, "merge", "マージする"),
            (.branch, [], 0, 0, .local, nil, "noMainCheckout", "メインのチェックアウトが見つからない。マージできない"),
        ]
        func kindName(_ p: VPrimary) -> String {
            switch p {
            case .merged: return "merged"
            case .blocked: return "blocked"
            case .pending: return "pending"
            case .fix: return "fix"
            case .noMerge: return "noMerge"
            case .reviewOnly: return "reviewOnly"
            case .checking: return "checking"
            case .mergeRequest: return "mergeRequest"
            case .merge: return "merge"
            case .noMainCheckout: return "noMainCheckout"
            }
        }
        var all = true
        for (i, r) in rows.enumerated() {
            let p = vPrimary(kind: r.0, blockers: r.1, undecided: r.2, fix: r.3, flow: r.4, merged: r.5,
                             hasMain: r.6 != "noMainCheckout")       // row 11: no main checkout (05 1.3 6a)
            let ok = kindName(p) == r.6 && p.label == r.7 && (r.6 != "noMainCheckout" || p.verb == nil)
            all = all && ok
            say("VPRIMARY case=\(i + 1) got=\(kindName(p)) label=\"\(p.label)\" verb=\(p.verb?.rawValue ?? "-") ok=\(ok)")
        }
        let tip = String(repeating: "b", count: 40)
        let ch = VActionChange(projectId: "vprimary", key: "vprimary-change", kind: .branch, repoDir: "/", repoLabel: "x",
                               branch: "feat/x", tip: tip, target: "main", base: "main", baseSha: "", mergeBase: "",
                               worktree: nil, authors: [])
        let a = c.actions
        _ = a.recs(ch)
        a.records[ch.recordKey, default: []].append(VActionRecord(verb: "merge", id: "merge-" + tip.prefix(12), attempt: 1, at: vNowISO(),
            sessionId: "", textSha256: "", chars: 0, items: [], state: "merged", code: "ok", detail: "", httpStatus: 0, tip: tip,
            target: "", commit: String(repeating: "a", count: 40), arrivedAt: ""))
        let p = a.primary(change: ch, blockers: [], undecided: 0, fix: 0, flow: .local)
        let ok = kindName(p) == "merged" && p.label == "マージ済み aaaaaaa"
        all = all && ok
        say("VPRIMARY case=records got=\(kindName(p)) label=\"\(p.label)\" verb=\(p.verb?.rawValue ?? "-") ok=\(ok)")
        if all { say("VPRIMARY all ok") }
        done()
    }
}
