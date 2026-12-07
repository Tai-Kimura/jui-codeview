import AppKit
import Darwin

// MARK: - tracked file list: one byte buffer + sorted offsets (no disk walk)

final class PathTable {
    private(set) var buf: [UInt8]
    private(set) var offs: [Int32]
    var count: Int { offs.count }

    init(_ data: Data) {
        var b = [UInt8](data)
        if b.last != 0 { b.append(0) }
        var o: [Int32] = []
        o.reserveCapacity(b.count / 60)
        var start = 0
        for i in 0..<b.count where b[i] == 0 {
            if i > start { o.append(Int32(start)) }
            start = i + 1
        }
        b.withUnsafeBufferPointer { bp in
            let base = UnsafeRawPointer(bp.baseAddress!).assumingMemoryBound(to: CChar.self)
            o.sort { strcmp(base + Int($0), base + Int($1)) < 0 }
        }
        buf = b
        offs = o
    }

    func path(_ i: Int) -> String {
        buf.withUnsafeBufferPointer { bp in
            String(cString: UnsafeRawPointer(bp.baseAddress! + Int(offs[i])).assumingMemoryBound(to: CChar.self))
        }
    }

    /// calls body with (pointer to the path bytes, length)
    @inline(__always) func withBytes<T>(_ i: Int, _ body: (UnsafePointer<UInt8>, Int) -> T) -> T {
        buf.withUnsafeBufferPointer { bp in
            let p = bp.baseAddress! + Int(offs[i])
            return body(p, strlen(UnsafeRawPointer(p).assumingMemoryBound(to: CChar.self)))
        }
    }

    func lowerBound(_ key: [UInt8]) -> Int {
        var lo = 0, hi = offs.count
        buf.withUnsafeBufferPointer { bp in
            key.withUnsafeBufferPointer { kp in
                while lo < hi {
                    let mid = (lo + hi) / 2
                    let p = bp.baseAddress! + Int(offs[mid])
                    let n = strlen(UnsafeRawPointer(p).assumingMemoryBound(to: CChar.self))
                    var c = memcmp(p, kp.baseAddress!, min(n, kp.count))
                    if c == 0 { c = n < kp.count ? -1 : (n > kp.count ? 1 : 0) }
                    if c < 0 { lo = mid + 1 } else { hi = mid }
                }
            }
        }
        return lo
    }

    func contains(_ p: String) -> Bool {
        let k = Array(p.utf8)
        let i = lowerBound(k)
        return i < count && withBytes(i) { ptr, n in n == k.count && memcmp(ptr, k, n) == 0 }
    }

    /// Range of paths that start with `prefix` ("" = all; otherwise must end with "/").
    func prefixRange(_ prefix: String) -> Range<Int> {
        if prefix.isEmpty { return 0..<count }
        let k = Array(prefix.utf8)
        return lowerBound(k)..<lowerBound(k + [0xFF])
    }

    func forEach(in r: Range<Int>, _ body: (Int, UnsafePointer<UInt8>, Int) -> Bool) {
        buf.withUnsafeBufferPointer { bp in
            for i in r {
                let p = bp.baseAddress! + Int(offs[i])
                if !body(i, p, strlen(UnsafeRawPointer(p).assumingMemoryBound(to: CChar.self))) { return }
            }
        }
    }

    /// Longest tracked path that is a suffix of `abs` (at least `minComps` components).
    func longestSuffixMatch(_ abs: String, minComps: Int = 2) -> String? {
        let comps = abs.split(separator: "/")
        guard comps.count >= minComps else { return nil }
        for k in stride(from: comps.count - 1, through: minComps, by: -1) {
            let cand = comps.suffix(k).joined(separator: "/")
            if contains(cand) { return cand }
        }
        return nil
    }
}

// MARK: - viz (read-only GET, no Origin header)

struct VizProject { let id, name, displayRoot, root: String; let jsonui: Bool; let order: Int; var factory = false }   // factory: 12 3.1 (not a target)
struct VizSession { let id, projectId, status, title, label: String; var waitingFor = ""; var cwd = ""
    var cli = "", launch = ""; var relay = false, prompt = false   // whether a review instruction can reach it (05 section 6.1)
}
/// `waitingOn` = "question" while the agent waits on a question to the person (viz: 質問に回答待ち); a permission
/// prompt leaves it empty (viz: 許可待ち)
struct VizAgent { let id, sessionId, state, act, kind: String; let target: String?; var waitingOn = "" }

func httpGet(port: Int, path: String, headers: [String: String]) -> [UInt8]? {
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    guard fd >= 0 else { return nil }
    defer { close(fd) }
    var tv = timeval(tv_sec: 3, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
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
    guard ok == 0 else { return nil }
    var req = "GET \(path) HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\nAccept: application/json\r\nConnection: close\r\n"
    for (k, v) in headers { req += "\(k): \(v)\r\n" }
    req += "\r\n"
    let rb = Array(req.utf8)
    var sent = 0
    while sent < rb.count {
        let n = rb.withUnsafeBufferPointer { write(fd, $0.baseAddress! + sent, rb.count - sent) }
        if n <= 0 { return nil }
        sent += n
    }
    var out: [UInt8] = []
    out.reserveCapacity(1 << 20)
    var chunk = [UInt8](repeating: 0, count: 65536)
    while true {
        let n = chunk.withUnsafeMutableBufferPointer { read(fd, $0.baseAddress!, 65536) }
        if n <= 0 { break }
        out.append(contentsOf: chunk[0..<n])
    }
    // split head/body
    guard let sep = findBytes(out, Array("\r\n\r\n".utf8)) else { return nil }
    let head = String(decoding: out[0..<sep], as: UTF8.self).lowercased()
    guard head.hasPrefix("http/1.1 200") || head.hasPrefix("http/1.0 200") else { return nil }
    var body = Array(out[(sep + 4)...])
    if head.contains("transfer-encoding: chunked") {
        var dec: [UInt8] = []; var i = 0
        while i < body.count {
            guard let le = findBytes(body, [13, 10], from: i) else { break }
            let sz = Int(String(decoding: body[i..<le], as: UTF8.self).split(separator: ";")[0].trimmingCharacters(in: .whitespaces), radix: 16) ?? 0
            if sz == 0 { break }
            dec.append(contentsOf: body[(le + 2)..<min(body.count, le + 2 + sz)])
            i = le + 2 + sz + 2
        }
        body = dec
    }
    return body
}

func findBytes(_ hay: [UInt8], _ needle: [UInt8], from: Int = 0) -> Int? {
    guard needle.count > 0, hay.count >= needle.count else { return nil }
    return hay.withUnsafeBufferPointer { hp -> Int? in
        needle.withUnsafeBufferPointer { np -> Int? in
            guard from < hp.count else { return nil }
            guard let r = memmem(hp.baseAddress! + from, hp.count - from, np.baseAddress!, np.count) else { return nil }
            return UnsafeRawPointer(r) - UnsafeRawPointer(hp.baseAddress!)
        }
    }
}

// MARK: - byte-level JSON scanning (parse only the spans we need; big values are skipped, never allocated)

enum JS {
    @inline(__always) static func ws(_ d: UnsafePointer<UInt8>, _ n: Int, _ i: inout Int) {
        while i < n, d[i] == 32 || d[i] == 10 || d[i] == 13 || d[i] == 9 { i += 1 }
    }
    static func skipString(_ d: UnsafePointer<UInt8>, _ n: Int, _ i: inout Int) {
        i += 1
        while i < n { if d[i] == 92 { i += 2; continue }; if d[i] == 34 { i += 1; return }; i += 1 }
    }
    static func skipValue(_ d: UnsafePointer<UInt8>, _ n: Int, _ i: inout Int) {
        ws(d, n, &i); guard i < n else { return }
        switch d[i] {
        case 34: skipString(d, n, &i)
        case 123, 91:
            var depth = 0
            repeat {
                let c = d[i]
                if c == 34 { skipString(d, n, &i); continue }
                if c == 123 || c == 91 { depth += 1 } else if c == 125 || c == 93 { depth -= 1 }
                i += 1
            } while depth > 0 && i < n
        default:
            while i < n, !(d[i] == 44 || d[i] == 125 || d[i] == 93) { i += 1 }
        }
    }
    /// members of the object starting at `from`: key -> value byte range
    static func members(_ d: UnsafePointer<UInt8>, _ n: Int, from: Int, want: Set<String>? = nil) -> [String: Range<Int>] {
        var i = from
        var out: [String: Range<Int>] = [:]
        ws(d, n, &i); guard i < n, d[i] == 123 else { return out }
        i += 1
        while i < n {
            ws(d, n, &i); if i >= n || d[i] == 125 { break }
            guard d[i] == 34 else { break }
            let ks = i + 1; skipString(d, n, &i); let k = String(decoding: UnsafeBufferPointer(start: d + ks, count: max(0, i - 1 - ks)), as: UTF8.self)
            ws(d, n, &i); i += 1; ws(d, n, &i)
            let vs = i; skipValue(d, n, &i)
            if want == nil || want!.contains(k) { out[k] = vs..<i }
            ws(d, n, &i); if i < n, d[i] == 44 { i += 1 }
        }
        return out
    }
    static func string(_ d: UnsafePointer<UInt8>, _ r: Range<Int>) -> String? {
        guard r.count >= 2, d[r.lowerBound] == 34 else { return nil }
        let body = UnsafeBufferPointer(start: d + r.lowerBound + 1, count: r.count - 2)
        if !body.contains(92) { return String(decoding: body, as: UTF8.self) }
        return (try? JSONSerialization.jsonObject(with: Data(bytes: d + r.lowerBound, count: r.count), options: .fragmentsAllowed)) as? String
    }
    static func object(_ d: UnsafePointer<UInt8>, _ r: Range<Int>) -> Any? {
        try? JSONSerialization.jsonObject(with: Data(bytes: d + r.lowerBound, count: r.count))
    }
}

/// Parses only the wanted keys of `slices` in the snapshot (the rest is skipped byte-wise).
func extractSlices(_ d: [UInt8], keys: Set<String>) -> [String: Any] {
    d.withUnsafeBufferPointer { bp -> [String: Any] in
        guard let base = bp.baseAddress else { return [:] }
        let top = JS.members(base, bp.count, from: 0, want: ["slices"])
        guard let sr = top["slices"] else { return [:] }
        var res: [String: Any] = [:]
        for (k, r) in JS.members(base, sr.upperBound, from: sr.lowerBound, want: keys) { res[k] = JS.object(base, r) }
        return res
    }
}

final class Viz {
    var ok = false
    var projects: [VizProject] = []
    var sessions: [VizSession] = []
    var agents: [VizAgent] = []
    var fetchedAt: Date?
    var fetchMs = 0
    var bytes = 0

    static func expand(_ p: String) -> String { (p as NSString).expandingTildeInPath }

    /// viz's runtime folder, read from the environment on every call (jsonui-cli viz/paths.py: JUI_VIZ_HOME, then
    /// XDG_STATE_HOME/jui-viz, then ~/.local/state/jui-viz; only absolute values count)
    static func home(env: [String: String] = ProcessInfo.processInfo.environment) -> String {
        func trimmed(_ s: String) -> String { var x = s; while x.count > 1 && x.hasSuffix("/") { x.removeLast() }; return x }
        if let h = env["JUI_VIZ_HOME"], h.hasPrefix("/") { return trimmed(h) }
        if let s = env["XDG_STATE_HOME"], s.hasPrefix("/") { return trimmed(s) + "/jui-viz" }
        return expand("~/.local/state/jui-viz")
    }
    struct Server { let port: Int; let token: String; let version: String }
    enum ServerRead { case ok(Server), missing, malformed }
    /// server.json, read anew each time (the token changes with every start of viz)
    static func readServer() -> ServerRead {
        guard let d = FileManager.default.contents(atPath: home() + "/server.json") else { return .missing }
        guard d.count <= 65_536, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return .malformed }
        guard let port = j["port"] as? Int, (1...65535).contains(port), let token = j["token"] as? String,
              token.range(of: "^[A-Za-z0-9_-]{8,256}$", options: .regularExpression) == token.startIndex..<token.endIndex,
              !token.contains(where: \.isNewline) else { return .malformed }
        return .ok(Server(port: port, token: token, version: j["version"] as? String ?? ""))
    }

    func fetch() {
        let t0 = Date()
        defer { fetchMs = Int(Date().timeIntervalSince(t0) * 1000) }
        guard case .ok(let sv) = Viz.readServer() else { ok = false; return }
        guard let body = httpGet(port: sv.port, path: "/api/snapshot", headers: ["X-Jui-Viz-Token": sv.token]) else { ok = false; return }
        bytes = body.count
        let s = extractSlices(body, keys: ["projects", "sessions", "agents"])
        guard let ps = s["projects"] as? [[String: Any]] else { ok = false; return }
        projects = ps.compactMap { p in
            guard let id = p["id"] as? String, let name = p["name"] as? String else { return nil }
            let dr = p["displayRoot"] as? String ?? ""
            return VizProject(id: id, name: name, displayRoot: dr, root: Viz.expand(dr), jsonui: p["jsonui"] as? Bool ?? false, order: p["order"] as? Int ?? 0,
                              factory: p["factory"] as? Bool ?? false)
        }.sorted { $0.order < $1.order }
        sessions = (s["sessions"] as? [[String: Any]] ?? []).compactMap { x in
            guard let id = x["id"] as? String else { return nil }
            var v = VizSession(id: id, projectId: x["projectId"] as? String ?? "", status: x["status"] as? String ?? "", title: x["title"] as? String ?? "", label: x["label"] as? String ?? "", waitingFor: x["waitingFor"] as? String ?? "", cwd: x["cwd"] as? String ?? "")
            v.cli = x["cli"] as? String ?? ""; v.launch = x["launch"] as? String ?? ""
            v.relay = x["relay"] as? Bool ?? false; v.prompt = x["prompt"] as? Bool ?? false
            return v
        }
        agents = (s["agents"] as? [[String: Any]] ?? []).compactMap { a in
            guard let id = a["id"] as? String else { return nil }
            let tgt = (a["target"] as? [String: Any])?["file"] as? String
            return VizAgent(id: id, sessionId: a["sessionId"] as? String ?? "", state: a["state"] as? String ?? "", act: a["act"] as? String ?? "", kind: a["kind"] as? String ?? "", target: tgt, waitingOn: a["waitingOn"] as? String ?? "")
        }
        ok = true
        fetchedAt = Date()
    }

    /// Another fetch's values, on the main thread (12 3.2: the poll fetches into a Viz of its own). A failed fetch
    /// leaves the lists as they were, as fetch() does.
    func take(_ o: Viz) {
        ok = o.ok; fetchMs = o.fetchMs
        if o.bytes > 0 { bytes = o.bytes }
        guard o.ok else { return }
        projects = o.projects; sessions = o.sessions; agents = o.agents; fetchedAt = o.fetchedAt
    }
    /// a copy that nothing writes again (the chat's snapshot)
    func copied() -> Viz {
        let n = Viz()
        n.ok = ok; n.projects = projects; n.sessions = sessions; n.agents = agents; n.fetchedAt = fetchedAt; n.fetchMs = fetchMs; n.bytes = bytes
        return n
    }

    /// working = agent state not idle (and not "done" or "waiting"), in a session of the project that has not ended
    func working(_ projectId: String) -> [VizAgent] {
        let sids = Set(sessions.filter { $0.projectId == projectId && $0.status != "ended" }.map { $0.id })
        return agents.filter { sids.contains($0.sessionId) && $0.state != "idle" && $0.state != "done" && $0.state != "waiting" }
    }
    /// agents waiting for the person, as viz decides it: the agent's state is "waiting" (set by the question tool's
    /// PreToolUse hook with waitingOn "question", or by a permission prompt), in a session of the project that has not
    /// ended. A session whose own status is "waiting" (viz also takes that from the session list) with no waiting agent
    /// counts once, through its main agent (whose id is the session id).
    func waiting(_ projectId: String) -> [VizAgent] {
        let live = sessions.filter { $0.projectId == projectId && $0.status != "ended" }
        let sids = Set(live.map { $0.id })
        var out = agents.filter { sids.contains($0.sessionId) && $0.state == "waiting" }
        for s in live where s.status == "waiting" && !out.contains(where: { $0.sessionId == s.id }) {
            let q = s.waitingFor == "question"
            out.append(VizAgent(id: s.id, sessionId: s.id, state: "waiting", act: q ? "質問に回答待ち" : "許可待ち", kind: "main", target: nil, waitingOn: q ? "question" : ""))
        }
        return out
    }
    func idleSessions(_ projectId: String) -> Int {
        sessions.filter { $0.projectId == projectId && $0.status == "idle" }.count
    }
    func session(_ id: String) -> VizSession? { sessions.first { $0.id == id } }
}

// MARK: - JsonUI apps / screens / chain

/// an API path for matching: no query, every parameter ("{id}", ":id") the same, no trailing slash
func normApiPath(_ p: String) -> String {
    let s = String(p.split(separator: "?", maxSplits: 1).first ?? "").trimmingCharacters(in: .whitespaces)
    var out = "", depth = 0
    for ch in s {
        if ch == "{" { if depth == 0 { out.append("{") }; depth += 1; continue }
        if ch == "}" { depth = max(0, depth - 1); if depth == 0 { out.append("}") }; continue }
        if depth == 0 { out.append(ch) }
    }
    out = out.split(separator: "/", omittingEmptySubsequences: false).map { $0.hasPrefix(":") ? "{}" : String($0) }.joined(separator: "/")
    while out.count > 1 && out.hasSuffix("/") { out.removeLast() }
    return out
}
let httpMethods: Set<String> = ["get", "put", "post", "delete", "patch", "head", "options", "trace"]

/// an OpenAPI JSON's "paths": each path and its operations, at their lines (the key's line: the value starts there)
func apiIndexJSON(_ d: Data) -> [Project.ApiEntry] {
    d.withUnsafeBytes { rb -> [Project.ApiEntry] in
        guard let base = rb.bindMemory(to: UInt8.self).baseAddress else { return [] }
        let n = rb.count
        guard let pr = JS.members(base, n, from: 0, want: ["paths"])["paths"] else { return [] }
        var raw: [(String, Int, [String: Int])] = []
        for (k, r) in JS.members(base, pr.upperBound, from: pr.lowerBound) where k.hasPrefix("/") {
            var ms: [String: Int] = [:]
            for (mk, mr) in JS.members(base, r.upperBound, from: r.lowerBound) where httpMethods.contains(mk.lowercased()) { ms[mk.uppercased()] = mr.lowerBound }
            raw.append((k, r.lowerBound, ms))
        }
        // byte offsets to lines in one walk
        let offs = Array(Set(raw.flatMap { [$0.1] + Array($0.2.values) })).sorted()
        var lineAt: [Int: Int] = [:]
        var line = 1, i = 0
        for o in offs {
            while i < o { if base[i] == 10 { line += 1 }; i += 1 }
            lineAt[o] = line
        }
        return raw.map { Project.ApiEntry(path: $0.0, norm: normApiPath($0.0), line: lineAt[$0.1] ?? 1, methods: $0.2.mapValues { lineAt[$0] ?? 1 }) }
            .sorted { $0.line < $1.line }
    }
}

/// an OpenAPI YAML's "paths:" block: its keys one level in, and their operations one level further
func apiIndexYAML(_ d: Data) -> [Project.ApiEntry] {
    var out: [Project.ApiEntry] = []
    var inPaths = false, pathInd = -1, opInd = -1
    var cur: (String, Int, [String: Int])?
    func flush() { if let c = cur { out.append(Project.ApiEntry(path: c.0, norm: normApiPath(c.0), line: c.1, methods: c.2)) }; cur = nil }
    func key(_ t: Substring) -> String? {
        var x = String(t)
        if let h = x.range(of: " #") { x = String(x[..<h.lowerBound]) }
        x = x.trimmingCharacters(in: .whitespaces)
        guard x.hasSuffix(":") else { return nil }
        x.removeLast()
        x = x.trimmingCharacters(in: .whitespaces)
        if x.count >= 2, let f = x.first, f == "\"" || f == "'", x.last == f { x = String(x.dropFirst().dropLast()) }
        return x
    }
    var ln = 0
    for raw in String(decoding: d, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false) {
        ln += 1
        let l = raw.hasSuffix("\r") ? raw.dropLast() : raw
        let t = l.drop { $0 == " " }
        if t.isEmpty || t.hasPrefix("#") { continue }
        let ind = l.count - t.count
        if ind == 0 { flush(); inPaths = t.hasPrefix("paths:"); pathInd = -1; continue }
        guard inPaths else { continue }
        if pathInd < 0 { pathInd = ind }
        if ind == pathInd {
            flush(); opInd = -1
            if let k = key(t), k.hasPrefix("/") { cur = (k, ln, [:]) }
        } else if ind > pathInd, cur != nil {
            if opInd < 0 { opInd = ind }
            if ind == opInd, let k = key(t), httpMethods.contains(k.lowercased()) { cur?.2[k.uppercased()] = ln }
        }
    }
    flush()
    return out
}

/// a web VM's file kinds, and the hand-written code the binding and declaration jumps search
let webScriptExts = ["ts", "tsx", "js", "jsx"]
let codeExts = ["swift", "kt"] + webScriptExts

/// a repo-relative path with "." and ".." folded away ("user/../docs/x" -> "docs/x"); a path that climbs out of the
/// repo keeps its leading ".." and so matches no tracked file
func normalizedRel(_ p: String) -> String {
    var out: [Substring] = []
    for c in p.split(separator: "/", omittingEmptySubsequences: true) {
        if c == "." { continue }
        if c == "..", let l = out.last, l != ".." { out.removeLast(); continue }
        out.append(c)
    }
    return out.joined(separator: "/")
}

final class JApp {
    let dir: String            // repo-relative app dir, e.g. "mobile"
    let folder: String         // the name of the app at the repository's top (Project.topName)
    var shownAs: String?       // its name when its dir is that same name (loadApps)
    let specDir, layoutsDir, stylesDir: String
    let stringsFile, imagesDir: String
    let iosAssets: String?     // the iOS asset catalog (images a layout names that are not in the images folder)
    let ios, android, web: String?
    let componentSpecDir: String?
    let apiDir: String         // the OpenAPI (swagger) files the API boxes jump into
    let platformNames: [String]?          // the config's platforms (dictionary keys or array strings); nil when absent or empty
    let unitTestDirs: [String: [String]]  // platform -> unit test folders (project-relative)
    let testDir: String                   // screen test folder: test.testDir, else "tests"
    let androidAppId: String?             // test.artifacts.android.appId
    /// the folders the app's files live in: its own folder, and each spec / layout / style / image folder outside it
    /// (a config in "user/" may keep its specs in "../docs/user/screens/json")
    let roots: [String]
    var specs: [String] = []   // screen ids ("login", "settings/profile-edit")
    var withRelated: Int?
    var displayNames: [String: String] = [:]   // screen id -> metadata.displayName
    var parents: Set<String> = []               // screen ids whose spec is a screen_parent_spec (04 12)
    init(dir: String, cfg: [String: Any], folder: String) {
        self.dir = dir; self.folder = folder
        func j(_ s: String) -> String { normalizedRel(dir.isEmpty ? s : dir + "/" + s) }
        specDir = j(cfg["spec_directory"] as? String ?? "docs/screens/json")
        layoutsDir = j(cfg["layouts_directory"] as? String ?? "docs/screens/layouts")
        stylesDir = j(cfg["styles_directory"] as? String ?? "docs/screens/styles")
        stringsFile = j(cfg["strings_file"] as? String ?? ((cfg["layouts_directory"] as? String ?? "docs/screens/layouts") + "/Resources/strings.json"))
        imagesDir = j(cfg["images_directory"] as? String ?? "docs/screens/images")
        let pl = cfg["platforms"] as? [String: Any] ?? [:]
        ios = ((pl["ios"] as? [String: Any])?["root"] as? String).map(j)
        android = ((pl["android"] as? [String: Any])?["root"] as? String).map(j)
        web = ((pl["web"] as? [String: Any])?["root"] as? String).map(j)
        if let r = (pl["ios"] as? [String: Any])?["root"] as? String, let x = (pl["ios"] as? [String: Any])?["xcassetsDir"] as? String { iosAssets = j(r + "/" + x) } else { iosAssets = nil }
        componentSpecDir = (cfg["component_spec_directory"] as? String).map(j)
        apiDir = j(cfg["api_directory"] as? String ?? "docs/api")
        let pn = (cfg["platforms"] as? [String: Any]).map { Array($0.keys) } ?? (cfg["platforms"] as? [Any])?.compactMap { $0 as? String }
        platformNames = (pn?.isEmpty ?? true) ? nil : pn
        var utd: [String: [String]] = [:]
        for q in ["ios", "android", "web"] {
            guard let d = pl[q] as? [String: Any] else { continue }
            let root = d["root"] as? String ?? ""
            let list: [String] = (d["unitTestsDir"] as? String).map { [$0] } ?? (d["unitTestsDir"] as? [Any])?.compactMap { $0 as? String } ?? []
            let dirs = list.filter { !$0.isEmpty }.map { j(root.isEmpty ? $0 : root + "/" + $0) }
            if !dirs.isEmpty { utd[q] = dirs }
        }
        unitTestDirs = utd
        let test = cfg["test"] as? [String: Any]
        testDir = j(test?["testDir"] as? String ?? "tests")
        androidAppId = ((test?["artifacts"] as? [String: Any])?["android"] as? [String: Any])?["appId"] as? String
        var rs = [dir]
        for f in [specDir, layoutsDir, stylesDir, imagesDir, componentSpecDir].compactMap({ $0 })
            where !f.hasPrefix("../") && f != ".." && !(dir.isEmpty || f.hasPrefix(dir + "/")) && !rs.contains(f) { rs.append(f) }
        roots = rs
    }
    /// how closely the app owns a file: the length of the longest of its folders the file is in (nil: not its file)
    func owns(_ rel: String) -> Int? {
        roots.filter { $0.isEmpty || rel.hasPrefix($0 + "/") }.map(\.count).max()
    }
    /// shown only (places.json, prefs, the tabs and the AI edits' groups keep dir): the app at the repository's top is
    /// named by the top folder; another whose dir is that same name, "<top name>/<dir>"
    var name: String { shownAs ?? (dir.isEmpty ? folder : dir) }
    var colorsFile: String { layoutsDir + "/Resources/colors.json" }
    func specPath(_ s: String) -> String { specDir + "/" + s + ".spec.json" }
    func textsPath(_ s: String) -> String { specDir + "/" + s + ".texts.yaml" }
}

struct ChainFile { let path: String; let exists: Bool; let note: String; let generated: Bool }

final class Chain {
    let app: JApp
    let screen: String
    var slots: [[ChainFile]] = Array(repeating: [], count: 9)
    var relatedCount = 0
    var mdRefs = 0
    init(app: JApp, screen: String) { self.app = app; self.screen = screen }
    static let slotNames = ["仕様", "文章", "レイアウト", "iOS 生成", "Android 生成", "iOS VM", "Android VM", "テスト", "その他"]
    /// the tests slot in words: UI test files of the screen, branch tests, VM contract tests
    var testSummary: String {
        let t = slots[7]
        let ui = t.filter { $0.path.hasSuffix(".test.json") }.count
        let br = t.filter { ($0.path as NSString).lastPathComponent.contains("BranchesTest") }.count
        let ct = t.filter { ($0.path as NSString).lastPathComponent.contains("ContractTest") }.count
        return "画面 \(ui) · 分岐 \(br) · 契約 \(ct)"
    }
    func slot(of path: String) -> Int? {
        for (i, s) in slots.enumerated() where s.contains(where: { $0.path == path }) { return i }
        return nil
    }
}

// MARK: - texts.yaml (minimal: nested maps + block scalars)

func parseTextsYAML(_ s: String) -> [String: String] {
    var out: [String: String] = [:]
    var stack: [(Int, String)] = []
    var block: (key: String, parentIndent: Int, indent: Int?, lines: [String])?
    func flush() {
        guard let b = block else { return }
        var ls = b.lines
        while let l = ls.last, l.trimmingCharacters(in: .whitespaces).isEmpty { ls.removeLast() }
        out[b.key] = ls.joined(separator: "\n")
        block = nil
    }
    for raw in s.split(separator: "\n", omittingEmptySubsequences: false) {
        let line = String(raw)
        let ind = line.prefix(while: { $0 == " " }).count
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if var b = block {
            if trimmed.isEmpty { b.lines.append(""); block = b; continue }
            if ind > b.parentIndent {
                let bi = b.indent ?? ind
                b.indent = bi
                b.lines.append(String(line.dropFirst(min(bi, ind))))
                block = b
                continue
            }
            flush()
        }
        if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
        guard let colon = trimmed.firstIndex(of: ":") else { continue }
        var key = String(trimmed[..<colon]).trimmingCharacters(in: .whitespaces)
        if key.hasPrefix("- ") { continue }
        if (key.hasPrefix("\"") && key.hasSuffix("\"")) || (key.hasPrefix("'") && key.hasSuffix("'")) { key = String(key.dropFirst().dropLast()) }
        let val = String(trimmed[trimmed.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        while let last = stack.last, last.0 >= ind { stack.removeLast() }
        let full = (stack.map { $0.1 } + [key]).joined(separator: ".")
        if val.isEmpty {
            stack.append((ind, key))
        } else if val.hasPrefix("|") || val.hasPrefix(">") {
            block = (full, ind, nil, [])
        } else {
            var v = val
            if (v.hasPrefix("\"") && v.hasSuffix("\"") && v.count >= 2) || (v.hasPrefix("'") && v.hasSuffix("'") && v.count >= 2) { v = String(v.dropFirst().dropLast()) }
            out[full] = v
        }
    }
    flush()
    return out
}

// MARK: - AI changes from transcripts

enum Place: Equatable { case project, worktree(String), copy, outside }

struct AIHunk { let oldStart, oldLines, newStart, newLines: Int; let lines: [String] }

struct AIEdit {
    let time: Date
    let session: String
    let agent: String
    let rawPath: String
    let rel: String?
    let place: Place
    let hunks: [AIHunk]
    let created: Bool
    let createdLines: Int
    var plus: Int { created ? createdLines : hunks.reduce(0) { $0 + $1.lines.filter { $0.hasPrefix("+") }.count } }
    var minus: Int { hunks.reduce(0) { $0 + $1.lines.filter { $0.hasPrefix("-") }.count } }
}

struct AIChanges {
    var day: Date
    var edits: [AIEdit]
    var fellBack: Bool
    var filesScanned: Int
    var transcriptDir: String
    var sessionTitles: [String: String] = [:]   // session id -> the name the user gave it (custom-title) or its first prompt
    var agentTitles: [String: String] = [:]     // agent id -> the task description it was started with (meta.json)
    // the change review (04 5.2 h)
    var bridgeSessions: [String: String] = [:]    // "cse_..." -> the session's UUID
    var sessionPaths: [String: String] = [:]      // session UUID -> its transcript
    var authorTitles: [String: String] = [:]      // 04 5.2 (g): titles of sessions in the touch summary, whatever the day
    var touch: [String: VSessionTouch] = [:]      // session UUID -> the whole window's summary
    var agentWorktrees: [(agent: String, session: String, path: String, branch: String)] = []
    var transcriptDirs: [String] = []             // the folders scanned (transcriptDir stays the first)
}

/// One session's edits over the whole window (04 5.2 f).
struct VSessionTouch {
    var places: [String: Int] = [:]      // worktree absolute path ("" = the project) -> edits
    var rels: [String: Int] = [:]        // project-relative path -> edits (2,000 a session at most)
    var relFirst: [String: Date] = [:]
    var placeFirst: [String: Date] = [:]
    var first = Date.distantFuture, last = Date.distantPast
}

/// Where transcripts live; --transcripts-dir replaces it (tests). The default is the standard place (00 7.2).
nonisolated(unsafe) var transcriptsRoot = Viz.expand("~/.claude/projects")

/// 04 5.2 (a): the project's folder, each linked worktree's, each viz session's cwd of this project; existing, 16 at most.
func transcriptFolders(top: String, checkouts: [VCheckout], sessions: [VizSession], projectId: String) -> [String] {
    var out: [String] = []
    func add(_ p: String) {
        let d = transcriptsRoot + "/" + transcriptDirName(p)
        guard !out.contains(d) else { return }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: d, isDirectory: &isDir), isDir.boolValue { out.append(d) }
    }
    add(top)
    for c in checkouts { add(c.path) }          // O's folder is top's (added once); M and the linked worktrees too
    for v in sessions where v.projectId == projectId && !v.cwd.isEmpty { add(Viz.expand(v.cwd)) }
    return Array(out.prefix(16))
}

/// the heads of a user line that is not a request (VerifyReviewDiff's review table leaves them out, 5.4)
let transcriptSkippedHeads = ["<command-name>", "<command-message>", "<local-command-stdout>", "<system-reminder>", "<task-notification>", "Caveat:"]

/// first user prompt not from the relay (or custom title) from the first 16 KB of a transcript; only when its tail had no
/// title
func transcriptHeadTitle(_ path: String) -> String? {
    guard let fh = FileHandle(forReadingAtPath: path) else { return nil }
    defer { try? fh.close() }
    guard let d = try? fh.read(upToCount: 16384) else { return nil }
    var prompt: String?
    var afterRelay = false
    for l in d.split(separator: 10) {
        guard let j = try? JSONSerialization.jsonObject(with: Data(l)) as? [String: Any] else { continue }
        if j["type"] as? String == "custom-title", let t = j["customTitle"] as? String { return t }
        if prompt == nil, j["type"] as? String == "user", let m = j["message"] as? [String: Any] {
            var c: String?
            if let s = m["content"] as? String { c = s }
            else if let cs = m["content"] as? [[String: Any]] { c = cs.first { $0["type"] as? String == "text" }?["text"] as? String }
            // later-c C1: a prompt that came through the relay (its origin, or its <channel …> wrap) does not name the
            // session; the next one the user typed does, else the relay's name (nil here)
            let origin = (j["origin"] as? [String: Any])?["kind"] as? String
            let trimmed = c?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if origin == "channel" || trimmed.hasPrefix("<channel") { afterRelay = true; continue }
            if afterRelay {
                // after a relayed one, only a line the user typed: not a tool result alone, not isMeta, not another
                // origin's (a peer's), not the heads the change list leaves out (VerifyReviewDiff's 5.4)
                if trimmed.isEmpty || j["isMeta"] as? Bool == true || (origin != nil && origin != "human") { continue }
                if transcriptSkippedHeads.contains(where: { trimmed.hasPrefix($0) }) { continue }
            }
            prompt = c
        }
    }
    return prompt.map { $0.replacingOccurrences(of: "\n", with: " ") }
}

/// later-c C1 (09 V1-87): HEADTITLETEST=<dir>: each .jsonl in it, by name, and the name transcriptHeadTitle gives it
/// ("-" for none), then READY; no window
func headTitleSelfTest(dir: String) -> Int32 {
    let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".jsonl") }.sorted()
    for n in names { print("HEADTITLE \(n) \(transcriptHeadTitle(dir + "/" + n).map { "'\($0)'" } ?? "-")") }
    print("READY")
    fflush(stdout)
    return 0
}

func transcriptDirName(_ root: String) -> String {
    String(root.map { ($0.isASCII && ($0.isLetter || $0.isNumber)) ? $0 : "-" })
}

private let aiEditNeedle = Array("\"structuredPatch\"".utf8)

/// 04 5.2: one transcript line (buf[start..<end]) as a rewrite the AI changes count: a structuredPatch in it, its
/// timestamp (since: not before it) and its toolUseResult's filePath. The time, the file as the transcript names it and
/// toolUseResult's members (the kind, the patch, a created file's content); nil when it is not one. scanTranscripts
/// reads with it, and so does I13's follow (one rule for both)
func aiEditRecord(_ buf: UnsafePointer<UInt8>, _ start: Int, _ end: Int, since: Date? = nil)
    -> (time: Date, path: String, members: [String: Range<Int>])? {
    guard memmem(buf + start, end - start, aiEditNeedle, aiEditNeedle.count) != nil else { return nil }
    let top = JS.members(buf, end, from: start, want: ["timestamp", "toolUseResult"])
    guard let tr = top["timestamp"], let ts = JS.string(buf, tr), let t = parseISO(ts), since.map({ t >= $0 }) ?? true,
          let ur = top["toolUseResult"] else { return nil }
    let m = JS.members(buf, ur.upperBound, from: ur.lowerBound, want: ["filePath", "type", "structuredPatch", "content"])
    guard let fr = m["filePath"], let fp = JS.string(buf, fr) else { return nil }
    return (t, fp, m)
}

/// 04 5.2 (d): where a rewritten file is, and its path there. 1: the listed checkouts and O (root) are the candidates;
/// the longest path that holds fp wins (O can sit inside M: <M>/.claude/worktrees/<name> opened as the project). 2: an
/// old .claude/worktrees place git no longer lists. 3: the project. A copy by the tracked paths' longest suffix; else
/// outside. scanTranscripts compares the paths as written; I13's follow gives them made real
func aiEditPlace(_ fp: String, root: String, worktrees: [(path: String, prefix: String)], table: PathTable?) -> (rel: String?, place: Place) {
    let rootSlash = root + "/"
    let wtPrefix = root + "/.claude/worktrees/"
    let w = worktrees.filter { fp.hasPrefix($0.path + "/") }.max { $0.path.count < $1.path.count }
    let inO = fp.hasPrefix(rootSlash)
    if let w, !inO || w.path.count > root.count {
        return (w.prefix + String(fp.dropFirst(w.path.count + 1)), .worktree(w.path))
    } else if inO && fp.hasPrefix(wtPrefix) {
        let rest = fp.dropFirst(wtPrefix.count)
        if let sl = rest.firstIndex(of: "/") { return (String(rest[rest.index(after: sl)...]), .worktree(wtPrefix + String(rest[..<sl]))) }
        return (nil, .outside)
    } else if inO {
        return (String(fp.dropFirst(rootSlash.count)), .project)
    } else if let mm = table?.longestSuffixMatch(fp) {
        return (mm, .copy)
    }
    return (nil, .outside)
}

func scanTranscripts(root: String, table: PathTable?, forcedDay: Date?, now: Date = Date(),
                     dirs: [String]? = nil, worktrees: [(path: String, prefix: String)] = []) -> AIChanges {
    let folders = dirs ?? [transcriptsRoot + "/" + transcriptDirName(root)]
    let base = folders.first ?? (transcriptsRoot + "/" + transcriptDirName(root))
    let today = jstDayStart(now)
    let windowStart = forcedDay ?? today.addingTimeInterval(-7 * 86400)
    var cands: [(String, Date, String, String)] = []
    var wfCands: [(String, Date, String, String)] = []
    var otherCands: [(String, Date, String, String)] = []   // path, mtime, session, agent
    let fm = FileManager.default
    func mtime(_ p: String) -> Date? {
        var st = stat(); guard stat(p, &st) == 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec))
    }
    // 5.2 (c): the project's own folder (a) 1 keeps its 128; the other folders (2, 3) have another 128
    let ownFolder = transcriptsRoot + "/" + transcriptDirName(root)
    for dir in folders {
        let own = dir == ownFolder || dirs == nil
        func put(_ c: (String, Date, String, String)) { if own { cands.append(c) } else { otherCands.append(c) } }
        for e in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] {
            let p = dir + "/" + e
            if e.hasSuffix(".jsonl") {
                if let m = mtime(p), m >= windowStart { put((p, m, String(e.dropLast(6)), "main")) }
            } else {
                let sub = p + "/subagents"
                if let m0 = mtime(sub), m0 >= windowStart {
                    for a in (try? fm.contentsOfDirectory(atPath: sub)) ?? [] where a.hasPrefix("agent-") && a.hasSuffix(".jsonl") {
                        let ap = sub + "/" + a
                        if let m = mtime(ap), m >= windowStart { put((ap, m, e, String(a.dropFirst(6).dropLast(6)))) }
                    }
                }
                // workflow children: each run folder by its own mtime (writing deep files does not touch the parents);
                // they have a budget of their own (04 5.2 (c)), so the sessions and plain agents keep their 128
                let wf = sub + "/workflows"
                for w in (try? fm.contentsOfDirectory(atPath: wf)) ?? [] {
                    let wd = wf + "/" + w
                    guard let mw = mtime(wd), mw >= windowStart else { continue }
                    for a in (try? fm.contentsOfDirectory(atPath: wd)) ?? [] where a.hasPrefix("agent-") && a.hasSuffix(".jsonl") {
                        let ap = wd + "/" + a
                        if let m = mtime(ap), m >= windowStart { wfCands.append((ap, m, e, String(a.dropFirst(6).dropLast(6)))) }
                    }
                }
            }
        }
    }
    cands.sort { $0.1 > $1.1 }
    if cands.count > 128 { cands = Array(cands.prefix(128)) }
    let scannedBefore = cands.count               // the existing count (PROJECT scanned=): folder 1, workflow children apart
    otherCands.sort { $0.1 > $1.1 }
    cands += otherCands.prefix(128)
    wfCands.sort { $0.1 > $1.1 }
    cands += wfCands.prefix(128)
    var sessionPath: [String: String] = [:]
    for (p, _, sess, agent) in cands where agent == "main" && sessionPath[sess] == nil { sessionPath[sess] = p }
    let LIM = 512 * 1024
    var edits: [AIEdit] = []
    let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: LIM)
    defer { buf.deallocate() }
    let titleNeedle = Array("\"custom-title\"".utf8)
    let bridgeNeedle = Array("\"bridge-session\"".utf8)
    let nlEsc = Array("\\n".utf8)
    var titles: [String: String] = [:]
    var bridge: [String: String] = [:]
    func bridgeLine(_ start: Int, _ end: Int, _ sess: String) -> Bool {
        guard end - start < 2048, memmem(buf + start, end - start, bridgeNeedle, bridgeNeedle.count) != nil,
              let br = JS.members(buf, end, from: start, want: ["bridgeSessionId"])["bridgeSessionId"], let id = JS.string(buf, br) else { return false }
        bridge[id] = sess
        return true
    }
    for (p, _, sess, agent) in cands {
        let fd = open(p, O_RDONLY)
        guard fd >= 0 else { continue }
        let size = Int(lseek(fd, 0, SEEK_END))
        let off = max(0, size - LIM)
        let n = pread(fd, buf, min(LIM, size), off_t(off))
        guard n > 0 else { close(fd); continue }
        var start = 0
        var sawBridge = false
        if off > 0, let nl = memchr(buf, 10, n) { start = UnsafeRawPointer(nl) - UnsafeRawPointer(buf) + 1 }
        while start < n {
            let end = memchr(buf + start, 10, n - start).map { UnsafeRawPointer($0) - UnsafeRawPointer(buf) } ?? n
            defer { start = end + 1 }
            guard end > start else { continue }
            if agent == "main", end - start < 4096, memmem(buf + start, end - start, titleNeedle, titleNeedle.count) != nil,
               let tr = JS.members(buf, end, from: start, want: ["customTitle"])["customTitle"], let t = JS.string(buf, tr) {
                titles[sess] = t     // the session's name as the user set it (the last one in the tail wins)
                continue
            }
            if agent == "main", bridgeLine(start, end, sess) { sawBridge = true; continue }
            guard let (t, fp, m) = aiEditRecord(buf, start, end, since: windowStart) else { continue }
            let created = m["type"].flatMap { JS.string(buf, $0) } == "create"
            var cl = 0
            if created, let cr = m["content"] {
                var k = cr.lowerBound; cl = 1
                while let hit = memmem(buf + k, cr.upperBound - k, nlEsc, 2) { cl += 1; k = UnsafeRawPointer(hit) - UnsafeRawPointer(buf) + 2 }
            }
            let sp = m["structuredPatch"].flatMap { JS.object(buf, $0) } as? [[String: Any]] ?? []
            let hunks = sp.map { h in
                AIHunk(oldStart: h["oldStart"] as? Int ?? 0, oldLines: h["oldLines"] as? Int ?? 0,
                       newStart: h["newStart"] as? Int ?? 0, newLines: h["newLines"] as? Int ?? 0,
                       lines: h["lines"] as? [String] ?? [])
            }
            let (rel, place) = aiEditPlace(fp, root: root, worktrees: worktrees, table: table)
            edits.append(AIEdit(time: t, session: sess, agent: agent, rawPath: fp, rel: rel, place: place, hunks: hunks, created: created, createdLines: cl))
        }
        // a main transcript read from the middle without a bridge line: look at its first 64 KB for one
        if agent == "main", off > 0, !sawBridge {
            let n2 = pread(fd, buf, min(64 * 1024, size), 0)
            var s2 = 0
            while n2 > 0 && s2 < n2 {
                let e2 = memchr(buf + s2, 10, n2 - s2).map { UnsafeRawPointer($0) - UnsafeRawPointer(buf) } ?? n2
                if e2 > s2 { _ = bridgeLine(s2, e2, sess) }
                s2 = e2 + 1
            }
        }
        close(fd)
    }
    edits.sort { $0.time < $1.time }
    // 04 5.2 (f): the whole window's summary per session, before the day filter
    var touch: [String: VSessionTouch] = [:]
    for e in edits where e.place != .outside {
        var t = touch[e.session] ?? VSessionTouch()
        if let r = e.rel, t.rels.count < 2000 || t.rels[r] != nil {
            t.rels[r, default: 0] += 1
            if t.relFirst[r].map({ e.time < $0 }) ?? true { t.relFirst[r] = e.time }
        }
        let pk: String?
        switch e.place { case .project: pk = ""; case .worktree(let w): pk = w; default: pk = nil }   // a copy counts in rels only
        if let pk {
            t.places[pk, default: 0] += 1
            if t.placeFirst[pk].map({ e.time < $0 }) ?? true { t.placeFirst[pk] = e.time }
            t.first = min(t.first, e.time); t.last = max(t.last, e.time)        // a copy's edit is not a time of this project
        }
        touch[e.session] = t
    }
    var day = forcedDay ?? today
    var fellBack = false
    if forcedDay == nil {
        let inDay = edits.contains { $0.place != .outside && $0.time >= today }
        if !inDay, let last = edits.last(where: { $0.place != .outside }) {
            day = jstDayStart(last.time); fellBack = true
        }
    }
    let dayEnd = day.addingTimeInterval(86400)
    edits = edits.filter { $0.time >= day && $0.time < dayEnd }
    // names: sessions from a custom title in the tail (else the first 16 KB), agents from their meta.json (a few hundred bytes)
    var agentTitles: [String: String] = [:]
    var agentWorktrees: [(agent: String, session: String, path: String, branch: String)] = []
    let named = Set(edits.map { $0.session }).union(touch.keys)
    for sid in named where titles[sid] == nil {
        // 5.2 (g): a session not among the candidates reads its title from <folder>/<sid>.jsonl, as before
        if let t = transcriptHeadTitle(sessionPath[sid] ?? (base + "/" + sid + ".jsonl")) { titles[sid] = t }
    }
    for (p, _, sid, ag) in cands where ag != "main" {
        // the meta file sits beside the agent's transcript; every sub-agent scanned, not only those with edits
        let mp = (p as NSString).deletingLastPathComponent + "/agent-" + ag + ".meta.json"
        guard let d = FileManager.default.contents(atPath: mp), d.count < 65536,
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
        if let desc = j["description"] as? String { agentTitles[ag] = desc }
        if let wp = j["worktreePath"] as? String, !wp.isEmpty {
            agentWorktrees.append((agent: ag, session: sid, path: wp, branch: j["worktreeBranch"] as? String ?? ""))
        }
    }
    var ch = AIChanges(day: day, edits: edits, fellBack: fellBack, filesScanned: scannedBefore, transcriptDir: base)
    let editSessions = Set(edits.map { $0.session })
    ch.sessionTitles = titles.filter { k, _ in editSessions.contains(k) }          // unchanged: the day's sessions (00 7.2)
    ch.authorTitles = titles.filter { k, _ in touch[k] != nil }                     // 5.1 / 5.3 read these
    ch.agentTitles = agentTitles.filter { k, _ in edits.contains { $0.agent == k } }
    ch.bridgeSessions = bridge
    ch.sessionPaths = sessionPath
    ch.touch = touch
    ch.agentWorktrees = agentWorktrees
    ch.transcriptDirs = folders
    return ch
}

// MARK: - project (git + JsonUI data, all read-only)

struct Hit { let rel: String; let line: Int; let text: String }

final class Project {
    var aiScannedAt = Date.distantPast       // 04 5.2: the last transcript scan (the rescan of U2 / U5 compares with it)
    var aiRescanBusy = false
    let id, name, displayRoot, root: String
    let jsonui: Bool
    var top: String
    /// the name of the app at the repository's top (its dir is empty): the top folder's name; the project's own folder's
    /// name when it is the top itself (realpath, as appFolder compares; a symbolic link keeps its own name), when there
    /// is no repository above it, or when the repository tracks nothing in it (untrackedRoot). Set once in load()
    var topName: String
    var table: PathTable?
    var submodules: [String] = []
    var status: [String: Character] = [:]
    var untracked: [String] = []
    var numstat: [String: (Int, Int)] = [:]
    var manifestGenerated: Set<String> = []
    var bannerCache: [String: Bool] = [:]
    var apps: [JApp] = []
    var indexMTime: Int = 0
    var ai: AIChanges?
    var aiFiles: Set<String> = []
    // the change review (04 4.1); main thread only
    var checkouts: [String: [VCheckout]] = [:] { didSet { dispatchPrecondition(condition: .onQueue(.main)) } }
    var changes: [VChange] = []
    var changesInfo = VChangesInfo()
    var changesAt = Date.distantPast
    var changesSig = ""
    var changesSigSlow = ""
    var changesSlowAt = Date.distantPast
    var changesBusy = false
    var changeCache: [String: VChangeCached] = [:]
    var changeAuthors: [String: (tip: String, author: VAuthor)] = [:]
    /// "appDir|screen" of every screen one of whose files an AI edited that day (in the project, a worktree or a copy)
    var aiScreens: Set<String> = []
    var commits: (count: Int, files: [String], sub: [(name: String, n: Int, files: Int, hand: Int)])?
    /// the shown day's commits (superproject and submodules, no merges), newest first; file paths carry the submodule prefix
    var dayCommits: [DayCommit] = []
    /// files changed by the day's AI commits (a Co-Authored-By trailer naming Claude, or a Claude-Session trailer).
    /// A commit without such a trailer is "unknown", never "by a person": some repos keep these words out on purpose.
    var aiCommitFiles: Set<String> = []
    /// every folder above a file of aiCommitFiles ("a", "a/b"), so the tree can say a folder holds one
    var aiCommitDirs: Set<String> = []
    /// "appDir|screen" of screens one of whose files an AI commit changed that day
    var aiCommitScreens: Set<String> = []
    var loadMs = 0
    /// 03 2.8: moved by applyTable when the tracked list changes (binding hints read before it are not kept)
    var tableGen = 0

    init(id: String, name: String, displayRoot: String, root: String, jsonui: Bool) {
        self.id = id; self.name = name; self.displayRoot = displayRoot; self.root = root; self.jsonui = jsonui; self.top = root
        self.topName = (root as NSString).lastPathComponent
    }

    func load() {
        let t0 = Date()
        let t = gitString(["rev-parse", "--show-toplevel"], in: root).trimmingCharacters(in: .whitespacesAndNewlines)
        top = t.isEmpty ? root : t
        memlog("load.start")
        table = readTable()
        memlog("load.lsfiles")
        indexMTime = Project.mtime(top + "/.git/index")
        // initialized submodules from .gitmodules (a tracked regular file)
        if case .text(let d, _) = safeRead(root: top, rel: ".gitmodules") {
            let s = String(decoding: d, as: UTF8.self)
            for l in s.split(separator: "\n") {
                let t = l.trimmingCharacters(in: .whitespaces)
                if t.hasPrefix("path") , let eq = t.firstIndex(of: "=") {
                    let p = t[t.index(after: eq)...].trimmingCharacters(in: .whitespaces)
                    if FileManager.default.fileExists(atPath: top + "/" + p + "/.git") { submodules.append(p) }
                }
            }
        }
        refreshStatus(); memlog("load.status")
        loadManifests(); memlog("load.manifests")
        let real = realpathStr(root) ?? root
        let own = t.isEmpty || real == top || Project.untrackedRoot(root, top: top, table: table)
        topName = ((own ? root : top) as NSString).lastPathComponent
        loadApps(); memlog("load.apps")
        loadMs = Int(Date().timeIntervalSince(t0) * 1000)
    }

    /// 02 9: root is a folder with no .git, and the repository above (top) tracks nothing in it: the project shows that
    /// repository's files under root's name (a removed worktree's leftover, or a folder not added yet). One stat, a
    /// realpath and the table, no git; main thread
    static func untrackedRoot(_ root: String, top: String, table: PathTable?) -> Bool {
        guard let table, !FileManager.default.fileExists(atPath: root + "/.git"), let r = realpathStr(root), r.hasPrefix(top + "/") else { return false }
        return table.prefixRange(String(r.dropFirst(top.count + 1)) + "/").isEmpty
    }

    /// the tracked file list as git has it now (ls-files; load, the 5-second timer and scenarios read it the same way)
    func readTable() -> PathTable { PathTable(git(["ls-files", "-z", "--recurse-submodules"], in: top)) }

    static func mtime(_ p: String) -> Int {
        var st = stat(); guard stat(p, &st) == 0 else { return 0 }
        return Int(st.st_mtimespec.tv_sec) * 1000 + Int(st.st_mtimespec.tv_nsec / 1_000_000)
    }

    func refreshStatus() {
        var st: [String: Character] = [:]
        var un: [String] = []
        var ns: [String: (Int, Int)] = [:]
        for (dir, prefix) in [(top, "")] + submodules.map({ (top + "/" + $0, $0 + "/") }) {
            let d = git(["status", "--porcelain", "-z", "--ignore-submodules=dirty"], in: dir)
            let parts = d.split(separator: 0, omittingEmptySubsequences: true)
            var i = 0
            while i < parts.count {
                let e = String(decoding: parts[i], as: UTF8.self)
                i += 1
                guard e.count > 3 else { continue }
                let xy = Array(e.prefix(2))
                let path = prefix + String(e.dropFirst(3))
                if xy[0] == "R" || xy[0] == "C" { i += 1 }
                if xy == ["?", "?"] { un.append(path); continue }
                if submodules.contains(path) { continue }
                let code: Character = (xy[0] == "A" || xy[1] == "A") ? "A" : ((xy[0] == "D" || xy[1] == "D") ? "D" : "M")
                st[path] = code
            }
            let n = git(["diff", "--numstat", "-z", "HEAD"], in: dir)
            for rec in n.split(separator: 0) {
                let f = String(decoding: rec, as: UTF8.self).split(separator: "\t", maxSplits: 2)
                if f.count == 3 { ns[prefix + String(f[2])] = (Int(f[0]) ?? 0, Int(f[1]) ?? 0) }
            }
        }
        status = st; untracked = un; numstat = ns
    }

    func loadManifests() {
        guard let t = table else { return }
        var set = Set<String>()
        for i in 0..<t.count {
            let p = t.path(i)
            guard p.hasSuffix(".jsonui-cli/generation-manifest.json") else { continue }
            let appDir = String(p.dropLast(".jsonui-cli/generation-manifest.json".count))
            guard case .text(let d, _) = safeRead(root: top, rel: p) else { continue }
            d.withUnsafeBytes { rb in
                let base = rb.bindMemory(to: UInt8.self).baseAddress!
                guard let fr = JS.members(base, rb.count, from: 0, want: ["files"])["files"] else { return }
                for k in JS.members(base, fr.upperBound, from: fr.lowerBound).keys { set.insert(appDir + k) }
            }
        }
        manifestGenerated = set
    }

    func loadApps() {
        guard let t = table else { return }
        var out: [JApp] = []
        for i in 0..<t.count {
            let p = t.path(i)
            guard p == "jui.config.json" || p.hasSuffix("/jui.config.json") else { continue }
            let dir = p == "jui.config.json" ? "" : String(p.dropLast("/jui.config.json".count))
            if dir.split(separator: "/").count > 2 { continue }
            guard case .text(let d, _) = safeRead(root: top, rel: p), let cfg = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  cfg["spec_directory"] != nil || cfg["platforms"] != nil else { continue }
            let app = JApp(dir: dir, cfg: cfg, folder: topName)
            if out.contains(where: { $0.specDir == app.specDir }) { continue }   // two configs naming the same specs
            let pre = app.specDir + "/"
            var specs: [String] = []
            t.forEach(in: t.prefixRange(pre)) { _, ptr, n in
                let s = String(decoding: UnsafeBufferPointer(start: ptr, count: n), as: UTF8.self)
                if s.hasSuffix(".spec.json") { specs.append(String(s.dropFirst(pre.count).dropLast(".spec.json".count))) }
                return true
            }
            app.specs = specs
            if !specs.isEmpty { out.append(app) }
        }
        // an app whose dir is the top app's name: shown as "<top name>/<dir>" (the top one keeps its name; keys keep dir)
        if out.contains(where: { $0.dir.isEmpty }) {
            for a in out where !a.dir.isEmpty && a.dir == topName { a.shownAs = topName + "/" + a.dir }
        }
        apps = out
    }

    /// byte search only (spec files are parsed when opened); also picks metadata.displayName from the first 4 KB
    func countRelated() {
        for app in apps where app.withRelated == nil {
            var n = 0
            let needle = Array("\"relatedFiles\"".utf8)
            let dn = Array("\"displayName\"".utf8)
            let parentNeedle = Array("\"screen_parent_spec\"".utf8)
            var names: [String: String] = [:]
            var parents = Set<String>()
            for s in app.specs {
                if case .text(let d, _) = safeRead(root: top, rel: app.specPath(s)) {
                    let has = d.withUnsafeBytes { memmem($0.baseAddress!, $0.count, needle, needle.count) != nil }
                    if has { n += 1 }
                    if d.withUnsafeBytes({ memmem($0.baseAddress!, $0.count, parentNeedle, parentNeedle.count) != nil }) { parents.insert(s) }
                    d.withUnsafeBytes { rb in
                        let base = rb.bindMemory(to: UInt8.self).baseAddress!
                        let lim = min(rb.count, 4096)
                        guard let hit = memmem(base, lim, dn, dn.count) else { return }
                        var i = UnsafeRawPointer(hit) - UnsafeRawPointer(base) + dn.count
                        JS.ws(base, lim, &i); guard i < lim, base[i] == 58 else { return }
                        i += 1; JS.ws(base, lim, &i); let vs = i
                        guard i < lim, base[i] == 34 else { return }
                        JS.skipString(base, lim, &i)
                        if let v = JS.string(base, vs..<i) { names[s] = v }
                    }
                }
            }
            app.displayNames = names
            app.parents = parents
            app.withRelated = n
        }
    }

    // generated: manifest, name, or "@generated" in the first 8 lines
    func isGenerated(_ rel: String, checkBanner: Bool = true) -> Bool {
        if manifestGenerated.contains(rel) { return true }
        if rel.hasSuffix("GeneratedView.kt") || rel.hasSuffix("GeneratedView.swift") { return true }
        if rel.contains("/generated/") || rel.contains("/Generated/") || rel.contains("/GeneratedTests/") || rel.contains("androidTest/assets/tests/") { return true }
        if rel.hasSuffix("generation-manifest.json") { return true }
        guard checkBanner else { return false }
        if let c = bannerCache[rel] { return c }
        var g = false
        if !isSecretPath(rel), let h = readHead(top + "/" + rel, 1024) {
            let s = String(decoding: h, as: UTF8.self)
            g = s.split(separator: "\n", maxSplits: 8).prefix(8).contains { $0.contains("@generated") }
        }
        bannerCache[rel] = g
        return g
    }

    func mechanicalKind(_ rel: String) -> String? {
        let name = (rel as NSString).lastPathComponent
        if name.hasSuffix(".strings") || name.hasSuffix(".xcstrings") || name == "strings.xml" || rel.hasSuffix("Resources/strings.json") { return "i18n" }
        if rel.contains("/docs/html/") || rel.hasPrefix("docs/html/") || (rel.hasSuffix(".html") && rel.contains("docs/")) { return "html" }
        if isGenerated(rel) { return "生成" }
        return nil
    }

    /// what a changed file is to its screen: 仕様 / 文章 / レイアウト / テスト / VM / 生成, else its name
    func kindLabel(_ rel: String) -> String {
        let n = (rel as NSString).lastPathComponent
        if n.hasSuffix(".spec.json") { return "仕様" }
        if n.hasSuffix(".texts.yaml") { return "文章" }
        if apps.contains(where: { rel.hasPrefix($0.layoutsDir + "/") }) { return "レイアウト" }
        if rel.contains("/tests/") || n.contains("Test") { return "テスト" }
        if n.contains("ViewModel") { return "VM" }
        if isGenerated(rel, checkBanner: false) { return "生成" }
        return n
    }

    /// only files the viewer can place (code, specs, texts, layouts, screen tests) are called 手書き;
    /// third-party dumps and config files get no tag
    func handKnown(_ rel: String) -> Bool {
        switch Lang.of(rel) { case .swift, .kotlin, .ts, .python: return true; default: break }
        if rel.hasSuffix(".spec.json") || rel.hasSuffix(".texts.yaml") || rel.hasSuffix(".test.json") || rel.hasSuffix(".md") { return true }
        return apps.contains { rel.hasPrefix($0.layoutsDir + "/") || rel.hasPrefix($0.specDir + "/") || rel.hasPrefix($0.stylesDir + "/") }
    }

    func repoFor(_ rel: String) -> (String, String) {
        for s in submodules where rel.hasPrefix(s + "/") { return (top + "/" + s, String(rel.dropFirst(s.count + 1))) }
        return (top, rel)
    }

    // MARK: JsonUI lookups

    func app(for rel: String) -> JApp? {
        var best: (JApp, Int)?
        for a in apps { if let n = a.owns(rel), n > (best?.1 ?? -1) { best = (a, n) } }
        return best?.0
    }

    /// Which screen a file belongs to (spec, texts, layout, cell, generated view, VM, tests).
    func screen(for rel: String) -> (JApp, String)? {
        guard let app = app(for: rel) else { return nil }
        let specSet = Set(app.specs)
        if rel.hasPrefix(app.specDir + "/") {
            var s = String(rel.dropFirst(app.specDir.count + 1))
            for suf in [".spec.json", ".texts.yaml"] where s.hasSuffix(suf) { s = String(s.dropLast(suf.count)) }
            if specSet.contains(s) { return (app, s) }
        }
        if rel.hasPrefix(app.layoutsDir + "/") {
            let s = String(rel.dropFirst(app.layoutsDir.count + 1))
            let first = s.split(separator: "/").first.map(String.init) ?? s
            let cand = first.hasSuffix(".json") ? String(first.dropLast(5)) : first
            if specSet.contains(cand) { return (app, cand) }
        }
        let comps = rel.split(separator: "/")
        if comps.count >= 3, comps[comps.count - 3] == "screens", app.dir.isEmpty || rel.hasPrefix(app.dir + "/tests/") {
            let s = String(comps[comps.count - 2]); if specSet.contains(s) { return (app, s) }
        }
        // by PascalCase name prefix (LoginGeneratedView, LoginViewModel, LoginBranchesTest, LoginData)
        let base = (rel as NSString).lastPathComponent
        var best: String?
        for s in app.specs where !s.contains("/") {
            let pc = pascal(s)
            for suf in ["GeneratedView.", "ViewModel.", "ViewModelProtocol.", "ViewModelContractTest", "BranchesTest", "BranchHarness", "Data.", "View."] where base.hasPrefix(pc + suf) {
                if best == nil || pc.count > pascal(best!).count { best = s }
            }
        }
        if let b = best { return (app, b) }
        return nil
    }

    func chain(app: JApp, screen: String) -> Chain {
        let c = Chain(app: app, screen: screen)
        guard let t = table else { return c }
        func resolve(_ p: String) -> String? {
            if t.contains(p) { return p }
            if !app.dir.isEmpty, t.contains(app.dir + "/" + p) { return app.dir + "/" + p }
            // the disk is case-insensitive, git is not: show the tracked spelling
            let low = p.lowercased()
            var hit: String?
            t.forEach(in: t.prefixRange(app.dir.isEmpty ? "" : app.dir + "/")) { _, ptr, n in
                guard n == p.utf8.count else { return true }
                let s = String(decoding: UnsafeBufferPointer(start: ptr, count: n), as: UTF8.self)
                if s.lowercased() == low { hit = s; return false }
                return true
            }
            return hit
        }
        func add(_ slot: Int, _ p: String, _ note: String = "") {
            if c.slots[slot].contains(where: { $0.path == p }) { return }
            let ex = t.contains(p)
            c.slots[slot].append(ChainFile(path: p, exists: ex, note: note, generated: ex && isGenerated(p, checkBanner: false)))
        }
        let spec = app.specPath(screen)
        add(0, spec)
        let texts = app.textsPath(screen)
        if t.contains(texts) { add(1, texts) }
        var related: [[String: Any]] = []
        if case .text(let d, _) = safeRead(root: top, rel: spec), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            related = j["relatedFiles"] as? [[String: Any]] ?? []
            let s = String(decoding: d, as: UTF8.self)
            c.mdRefs = s.components(separatedBy: "{\"md\"").count - 1
        }
        c.relatedCount = related.count
        let pc = pascal(screen)
        var caseNotes: [String: String] = [:]
        var rest: [(Int, String, String)] = []
        let order = ["View": 0, "UseCase": 1, "Repository": 2, "Service": 3, "Model": 4]
        for r in related {
            guard let raw = r["path"] as? String else { continue }
            let p = resolve(raw) ?? raw
            if p != raw && p.lowercased() == raw.lowercased() { caseNotes[p] = "大小文字違い" }
            let type = r["type"] as? String ?? ""
            var plat = r["platform"] as? String ?? ""
            if plat.isEmpty { plat = p.hasSuffix(".swift") ? "ios" : (p.hasSuffix(".kt") ? "android" : ((p.hasSuffix(".ts") || p.hasSuffix(".tsx")) ? "web" : "")) }
            let base = (p as NSString).lastPathComponent
            if type == "Layout" || type == "Style" || p.hasPrefix(app.layoutsDir + "/") || p.hasPrefix(app.stylesDir + "/") { add(2, p, type); continue }
            if type.lowercased().contains("test") || p.contains("/tests/") || base.contains("Test") { add(7, p, type); continue }
            let gen = base.hasPrefix(pc + "GeneratedView") || (type == "Model" && base == pc + "Data" + (plat == "ios" ? ".swift" : ".kt"))
            if plat == "ios" && gen { add(3, p, type); continue }
            if plat == "android" && gen { add(4, p, type); continue }
            if type == "ViewModel" && plat == "ios" { add(5, p, type); continue }
            if type == "ViewModel" && plat == "android" { add(6, p, type); continue }
            rest.append((plat == "web" ? 9 : (order[type] ?? 5), p, (plat.isEmpty ? "" : plat + " ") + type))
        }
        // naming fallbacks (specs without relatedFiles) + cells + tests
        t.forEach(in: t.prefixRange(app.layoutsDir + "/" + screen + "/")) { _, ptr, n in
            add(2, String(decoding: UnsafeBufferPointer(start: ptr, count: n), as: UTF8.self), "cell"); return true
        }
        if c.slots[2].isEmpty, t.contains(app.layoutsDir + "/" + screen + ".json") { add(2, app.layoutsDir + "/" + screen + ".json", "Layout") }
        let testsPre = (app.dir.isEmpty ? "" : app.dir + "/") + "tests/screens/" + screen + "/"
        var tests: [String] = []
        t.forEach(in: t.prefixRange(testsPre)) { _, ptr, n in
            let s = String(decoding: UnsafeBufferPointer(start: ptr, count: n), as: UTF8.self)
            if s.hasSuffix(".test.json") && s.dropFirst(testsPre.count).split(separator: "/").count == 1 { tests.append(s) }
            return true
        }
        var gens: [(Int, String)] = [], vms: [(Int, String)] = [], codeTests: [String] = [], webVMs: [String] = []
        t.forEach(in: t.prefixRange(app.dir.isEmpty ? "" : app.dir + "/")) { _, ptr, n in
            // basename check without building every string
            var k = n; while k > 0 && ptr[k - 1] != 47 { k -= 1 }
            let base = String(decoding: UnsafeBufferPointer(start: ptr + k, count: n - k), as: UTF8.self)
            guard base.hasPrefix(pc) else { return true }
            let s = String(decoding: UnsafeBufferPointer(start: ptr, count: n), as: UTF8.self)
            if s.contains("/GeneratedTests/") || s.contains("/androidTest/assets/") { return true }
            if base == pc + "BranchesTest.swift" || base == pc + "BranchesTest.kt" || base == pc + "ViewModelContractTests.swift" ||
                base == pc + "ViewModelContractTest.kt" || base == pc + "ViewModelContractTests.kt" || base == pc + "ViewModelContractTest.swift" {
                codeTests.append(s)
            } else if base == pc + "GeneratedView.swift" { gens.append((3, s)) }
            else if base == pc + "GeneratedView.kt" { gens.append((4, s)) }
            else if base == pc + "ViewModel.swift" { vms.append((5, s)) }
            else if base == pc + "ViewModel.kt" { vms.append((6, s)) }
            else if webScriptExts.contains(where: { base == pc + "ViewModel." + $0 }), !isGenerated(s, checkBanner: false) { webVMs.append(s) }
            return true
        }
        for (sl, p) in gens where c.slots[sl].isEmpty { add(sl, p, "生成") }
        for (sl, p) in vms where c.slots[sl].isEmpty { add(sl, p, "ViewModel") }
        for p in tests { add(7, p, "UI") }
        for p in codeTests.sorted(by: { ($0.hasSuffix(".swift") ? 0 : 1, $0) < ($1.hasSuffix(".swift") ? 0 : 1, $1) }) { add(7, p, p.contains("Branch") ? "branch" : "unit") }
        for p in webVMs.sorted() { add(8, p, "web ViewModel") }
        for (_, p, note) in rest.sorted(by: { $0.0 < $1.0 }) { add(8, p, caseNotes[p] ?? note) }
        return c
    }

    // MARK: binding jump (on demand, no index)

    func bindingHits(_ name: String, chain: Chain?) -> [Hit] {
        var hits: [Hit] = []
        let esc = NSRegularExpression.escapedPattern(for: name)
        // the VMs: iOS, Android, and a web VM (TypeScript / JavaScript) the chain keeps under その他
        let webVMs = (chain?.slots[8] ?? []).filter { $0.note.hasSuffix("ViewModel") && webScriptExts.contains(($0.path as NSString).pathExtension) && !isGenerated($0.path, checkBanner: false) }
        let vmFiles = ((chain.map { $0.slots[5] + $0.slots[6] } ?? []) + webVMs).filter { $0.exists && !$0.path.contains("Protocol") }.map { $0.path }
        for f in vmFiles {
            guard case .text(let d, _) = safeRead(root: top, rel: f) else { continue }
            let s = String(decoding: d, as: UTF8.self)
            let ext = (f as NSString).pathExtension
            let pats: [String]
            switch ext {
            case "swift": pats = ["\\bfunc\\s+\(esc)\\s*[(<]", "\\bdata\\.\(esc)\\s*=[^=]", "\"\(esc)\""]
            case "kt": pats = ["\\bfun\\s+\(esc)\\s*[(<]", "\\b\(esc)\\s*=[^=]", "\"\(esc)\""]
            default:
                // a method, an arrow property, a function; then the data set by updateData({ name: … }) or a key of a
                // multi-line object; then the name in quotes
                pats = ["^\\s*(?:(?:public|private|protected|static|async|override)\\s+)*\(esc)\\s*[(<]",
                        "^\\s*(?:(?:public|private|protected|static|readonly|override)\\s+)*\(esc)\\s*=\\s*(?:async\\s*)?(?:\\([^)]*\\)|[A-Za-z_$][\\w$]*)\\s*=>",
                        "\\bfunction\\s+\(esc)\\s*[(<]",
                        "updateData\\(\\s*\\{[^}]*\\b\(esc)\\s*:",
                        "^\\s*\(esc)\\s*:",
                        "\"\(esc)\""]
            }
            let lines = s.components(separatedBy: "\n")
            outer: for p in pats {
                guard let re = try? NSRegularExpression(pattern: p) else { continue }
                for (i, l) in lines.enumerated() where re.firstMatch(in: l, range: NSRange(location: 0, length: (l as NSString).length)) != nil {
                    hits.append(Hit(rel: f, line: i + 1, text: l.trimmingCharacters(in: .whitespaces))); break outer
                }
            }
        }
        if !hits.isEmpty { return hits }
        // fallback: git grep over hand-written Swift / Kotlin / TypeScript / JavaScript of the app
        let app = chain?.app
        let pathspec = app.map { $0.dir.isEmpty ? [] : [$0.dir + "/"] } ?? []
        let globs = codeExts.map { "*." + $0 }
        let out = git(["grep", "-n", "-I", "-w", "--recurse-submodules", "-e", name, "--"] + (pathspec.isEmpty ? globs : pathspec.flatMap { pre in globs.map { pre + $0 } }), in: top, maxLines: 400)
        for l in String(decoding: out, as: UTF8.self).split(separator: "\n") {
            let parts = l.split(separator: ":", maxSplits: 2)
            guard parts.count == 3, let n = Int(parts[1]) else { continue }
            let rel = String(parts[0])
            if isGenerated(rel) { continue }
            hits.append(Hit(rel: rel, line: n, text: parts[2].trimmingCharacters(in: .whitespaces)))
            if hits.count >= 50 { break }
        }
        return hits
    }

    // MARK: API jump (an endpoint to its operation in the project's OpenAPI file; an index per file, by its stamp)

    struct ApiEntry { let path: String; let norm: String; let line: Int; let methods: [String: Int] }
    private static let apiLock = NSLock()
    private var apiIndexCache: [String: (FileStamp, [ApiEntry])] = [:]

    /// an endpoint's operation: the method's line under the path ("GET /items/{id}" finds "/items/{item_id}" too),
    /// in the app's api folder first, then in any tracked *swagger* / *openapi* file outside tests and mocks.
    /// No exact path: one the spec's path ends with ("/api/items" -> "/items" when the server adds "/api").
    func apiHits(_ method: String, _ path: String, app: JApp?) -> [Hit] {
        guard let t = table else { return [] }
        let want = normApiPath(path), m = method.uppercased()
        let exts: Set<String> = ["json", "yaml", "yml"]
        func search(_ files: [String]) -> [Hit] {
            var exact: [Hit] = [], tail: [Hit] = []
            for f in files {
                for e in apiIndex(f) {
                    let isExact = e.norm == want
                    guard isExact || (e.norm.count > 1 && want.count > e.norm.count && want.hasSuffix(e.norm)) else { continue }
                    let h = Hit(rel: f, line: e.methods[m] ?? e.line, text: (e.methods[m] != nil ? m + " " : "") + e.path)
                    if isExact { exact.append(h) } else { tail.append(h) }
                }
            }
            return exact.isEmpty ? tail : exact
        }
        var inDir: [String] = []
        if let d = app?.apiDir {
            t.forEach(in: t.prefixRange(d + "/")) { _, ptr, n in
                let s = String(decoding: UnsafeBufferPointer(start: ptr, count: n), as: UTF8.self)
                if exts.contains((s as NSString).pathExtension.lowercased()) { inDir.append(s) }
                return true
            }
        }
        let hits = search(inDir)
        if !hits.isEmpty { return hits }
        var named: [String] = []
        for i in 0..<t.count {
            let p = t.path(i), low = p.lowercased(), base = (low as NSString).lastPathComponent
            guard base.contains("swagger") || base.contains("openapi"), exts.contains((base as NSString).pathExtension), !inDir.contains(p) else { continue }
            if low.hasPrefix("tests/") || low.contains("/tests/") || low.contains("mock") || low.hasPrefix(".") || low.contains("/.") || low.contains("node_modules/") { continue }
            named.append(p)
        }
        return search(named)
    }

    /// the paths of one OpenAPI file with their lines and their operations' lines (empty: not an OpenAPI file)
    func apiIndex(_ rel: String) -> [ApiEntry] {
        guard let st = fileStamp(top + "/" + rel) else { return [] }
        Project.apiLock.lock()
        let hit = apiIndexCache[rel].flatMap { $0.0 == st ? $0.1 : nil }
        Project.apiLock.unlock()
        if let h = hit { return h }
        guard case .text(var d, _) = safeRead(root: top, rel: rel, limit: 32 << 20) else { return [] }
        let idx: [ApiEntry]
        if rel.lowercased().hasSuffix(".json") {
            if showsPretty(d) { d = Data(prettyJSON(d).utf8) }   // the lines the viewer shows
            idx = apiIndexJSON(d)
        } else { idx = apiIndexYAML(d) }
        Project.apiLock.lock(); apiIndexCache[rel] = (st, idx); Project.apiLock.unlock()
        return idx
    }

    func grepProject(_ q: String) -> [Hit] {
        let out = git(["grep", "-n", "-I", "-F", "--recurse-submodules", "-e", q], in: top, maxLines: 200)
        var hits: [Hit] = []
        for l in String(decoding: out, as: UTF8.self).split(separator: "\n") {
            let parts = l.split(separator: ":", maxSplits: 2)
            guard parts.count == 3, let n = Int(parts[1]) else { continue }
            if isSecretPath(String(parts[0])) { continue }
            hits.append(Hit(rel: String(parts[0]), line: n, text: parts[2].trimmingCharacters(in: .whitespaces)))
            if hits.count >= 200 { break }
        }
        // hand-written first, then generated / html / i18n (stable)
        let hand = hits.filter { mechanicalKind($0.rel) == nil }
        return hand + hits.filter { mechanicalKind($0.rel) != nil }
    }

    /// 04 5.2 (a)(b): the folders of the project, its checkouts and the viz sessions' cwds; the worktree prefixes
    func aiScanInputs(sessions: [VizSession], checkouts given: [String: [VCheckout]]? = nil) -> (dirs: [String], worktrees: [(path: String, prefix: String)]) {
        var all: [VCheckout] = []
        var wts: [(path: String, prefix: String)] = []
        for (repo, cos) in given ?? checkouts {
            all += cos
            // 5.2 (b): every checkout but O (the open checkout's edits stay .project)
            for c in cos where !vIsOpenCheckout(c, top: top, repo: repo) { wts.append((c.path, repo.isEmpty ? "" : repo + "/")) }
        }
        wts.sort { $0.path.count > $1.path.count }
        return (transcriptFolders(top: top, checkouts: all, sessions: sessions, projectId: id), wts)
    }

    /// checkouts: the ones just listed on the same thread (not yet set in p.checkouts, which the main thread sets)
    func loadAI(forcedDay: Date?, sessions: [VizSession] = [], checkouts: [String: [VCheckout]]) {
        assignAI(computeAI(forcedDay: forcedDay, sessions: sessions, inputs: aiScanInputs(sessions: sessions, checkouts: checkouts)))
    }

    /// What loadAI makes, as values (04 4.9: the rescan makes them off the main thread and sets them in one go).
    struct AILoad {
        var ai: AIChanges; var scannedAt: Date
        var aiFiles = Set<String>(), aiScreens = Set<String>()
        var commits: (count: Int, files: [String], sub: [(name: String, n: Int, files: Int, hand: Int)])? = nil
        var dayCommits: [DayCommit] = [], aiCommitFiles = Set<String>(), aiCommitDirs = Set<String>(), aiCommitScreens = Set<String>()
    }
    func assignAI(_ l: AILoad) {
        ai = l.ai; aiScannedAt = l.scannedAt; aiFiles = l.aiFiles; aiScreens = l.aiScreens
        commits = l.commits; dayCommits = l.dayCommits; aiCommitFiles = l.aiCommitFiles; aiCommitDirs = l.aiCommitDirs
        aiCommitScreens = l.aiCommitScreens
    }

    /// `inputs`: the scan's folders and worktrees, made by the caller: U1 (loadAI) from the checkouts it has just listed
    /// on its own thread (p.checkouts is set later, on the main thread); the rescan (04 4.9) on the main thread, where the
    /// listing's apply replaces p.checkouts. nil: read p.checkouts here (on the main thread only).
    func computeAI(forcedDay: Date?, sessions: [VizSession] = [], inputs: (dirs: [String], worktrees: [(path: String, prefix: String)])? = nil) -> AILoad {
        memlog("ai.start")
        let (tdirs, wts) = inputs ?? aiScanInputs(sessions: sessions)
        let scannedAt = Date()
        let a = ProcessInfo.processInfo.environment["SKIP_AI"] != nil ? AIChanges(day: Date(), edits: [], fellBack: false, filesScanned: 0, transcriptDir: "") : scanTranscripts(root: top, table: table, forcedDay: forcedDay, dirs: tdirs, worktrees: wts)
        memlog("ai.scanned")
        var L = AILoad(ai: a, scannedAt: scannedAt)
        var s = Set<String>()
        for e in a.edits where e.place == .project { if let r = e.rel { s.insert(r) } }
        L.aiFiles = s
        var scr = Set<String>()
        for e in a.edits { if let r = e.rel, let (app, sc) = screen(for: r) { scr.insert(app.dir + "|" + sc) } }
        L.aiScreens = scr
        // the day's commits (superproject, no merges) + submodules as extra lines
        let since = ISO8601DateFormatter().string(from: a.day), until = ISO8601DateFormatter().string(from: a.day.addingTimeInterval(86400))
        // one git call per repository: hash, time, subject and the two trailers, then the files
        var dc: [DayCommit] = []
        func commitsIn(_ dir: String, prefix: String) -> (Int, [String]) {
            let fmtArg = "--format=%x01%h%x02%ct%x02%s%x02%(trailers:key=Co-Authored-By,valueonly,separator=%x1f)%x02%(trailers:key=Claude-Session,valueonly,separator=%x1f)"
            let out = String(decoding: git(["log", "--no-merges", "--since=" + since, "--until=" + until, fmtArg, "--name-only"], in: dir), as: UTF8.self)
            var files = Set<String>()
            var cur: DayCommit?
            for l in out.split(separator: "\n") {
                if l.hasPrefix("\u{1}") {
                    if let c = cur { dc.append(c) }
                    let f = l.dropFirst().split(separator: "\u{2}", omittingEmptySubsequences: false).map(String.init)
                    guard f.count >= 5 else { cur = nil; continue }
                    let coAuthors = f[3].lowercased(), session = f[4].trimmingCharacters(in: .whitespaces)
                    let ai = coAuthors.contains("claude") || coAuthors.contains("noreply@anthropic.com") || !session.isEmpty
                    cur = DayCommit(hash: f[0], time: Date(timeIntervalSince1970: Double(f[1]) ?? 0), subject: f[2], ai: ai, repo: prefix, files: [])
                } else if !l.isEmpty {
                    files.insert(String(l))
                    cur?.files.append(prefix.isEmpty ? String(l) : prefix + "/" + l)
                }
            }
            if let c = cur { dc.append(c) }
            return (dc.filter { $0.repo == prefix }.count, files.sorted())
        }
        let (n, files) = commitsIn(top, prefix: "")
        var sub: [(name: String, n: Int, files: Int, hand: Int)] = []
        for s in submodules {
            let (sn, sf) = commitsIn(top + "/" + s, prefix: s)
            if sn > 0 { sub.append((s, sn, sf.count, sf.filter { mechanicalKind(s + "/" + $0) == nil }.count)) }
        }
        L.commits = (n, files.filter { !submodules.contains($0) }, sub)
        dc.sort { $0.time > $1.time }
        L.dayCommits = dc
        var acf = Set<String>()
        for c in dc where c.ai { for f in c.files where !submodules.contains(f) { acf.insert(f) } }
        L.aiCommitFiles = acf
        var dirs = Set<String>()
        for f in acf {
            var d = (f as NSString).deletingLastPathComponent
            while !d.isEmpty, dirs.insert(d).inserted { d = (d as NSString).deletingLastPathComponent }
        }
        L.aiCommitDirs = dirs
        var cs = Set<String>()
        for f in acf { if let (app, sc) = screen(for: f) { cs.insert(app.dir + "|" + sc) } }
        L.aiCommitScreens = cs.subtracting(L.aiScreens)
        memlog("ai.commits")
        return L
    }

    /// `git diff -U0 HEAD -- <file>` for the open file only: hunks with their old lines (shown inline on Enter in the rail)
    func gitHunks(_ rel: String) -> [GitHunk] {
        guard status[rel] != nil else { return [] }
        let (dir, r) = repoFor(rel)
        let out = String(decoding: git(["diff", "-U0", "HEAD", "--", r], in: dir), as: UTF8.self)
        var hs: [GitHunk] = []
        let re = try! NSRegularExpression(pattern: "^@@ -(\\d+)(?:,(\\d+))? \\+(\\d+)(?:,(\\d+))? @@")
        for l in out.split(separator: "\n", omittingEmptySubsequences: false) {
            if l.hasPrefix("@@") {
                let s = String(l)
                guard let mt = re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) else { continue }
                func g(_ i: Int, _ d: Int) -> Int { let r = mt.range(at: i); return r.location == NSNotFound ? d : Int((s as NSString).substring(with: r)) ?? d }
                hs.append(GitHunk(oldStart: g(1, 0), oldCount: g(2, 1), newStart: g(3, 0), newCount: g(4, 1)))
            } else if !hs.isEmpty, l.hasPrefix("-"), !l.hasPrefix("---") { hs[hs.count - 1].old.append(String(l.dropFirst())) }
            else if !hs.isEmpty, l.hasPrefix("+"), !l.hasPrefix("+++") { hs[hs.count - 1].new.append(String(l.dropFirst())) }
        }
        return hs
    }
}

/// one commit of the shown day; `ai` = a trailer names Claude (else unknown: the word may be kept out of messages on purpose)
struct DayCommit { let hash: String; let time: Date; let subject: String; let ai: Bool; let repo: String; var files: [String] }

/// the mark of a file: AI = an edit seen in a transcript (lines known), (AI) = changed by an AI commit (the commit's trailer)
enum AIMark { case edit, commit }

extension Project {
    func aiMark(_ rel: String) -> AIMark? { aiFiles.contains(rel) ? .edit : (aiCommitFiles.contains(rel) ? .commit : nil) }
    var aiCommitCount: Int { dayCommits.filter { $0.ai }.count }
    func commits(touching rel: String) -> [DayCommit] { dayCommits.filter { $0.files.contains(rel) } }
}

struct GitHunk {
    let oldStart, oldCount, newStart, newCount: Int
    var old: [String] = []
    var new: [String] = []
    init(oldStart: Int, oldCount: Int, newStart: Int, newCount: Int) { self.oldStart = oldStart; self.oldCount = oldCount; self.newStart = newStart; self.newCount = newCount }
    /// file line the hunk sits on (a pure deletion sits under line newStart)
    var line: Int { max(1, newCount == 0 ? newStart : newStart) }
    var kind: UInt8 { newCount == 0 ? 3 : (oldCount == 0 ? 1 : 2) }   // 1 add, 2 mod, 3 del-below
}
