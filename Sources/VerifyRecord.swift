import Foundation
import CommonCrypto

// Verification records (docs/verify/01-record-format.md): where they live, the strict JSON reader,
// the reader's checks (01 §8.1), freshness against the tree (01 §8.3), and the self tests (01 §14.2, §14.3).
// The viewer never writes a record.

enum VStore {}     // namespace only; members are static and come from extensions (this file and chapter 02)

// MARK: - types (01 §13.2)

struct VStoreLocation { let key: String; let dir: String; let repoRoot: String; let commonDir: String; let appRel: String }

struct VRowKey: Hashable { let method: String; let branch: Int; let also: String? }
struct VUnitKey: Hashable { let target: String; let name: String }                 // JSON "case" is name
struct VOwner: Hashable { let isMethod: Bool; let name: String }
struct VInputFile { let path: String; let role: String; let sha256: String }
struct VRunMeta { let at: Date; let durationMs: Int; let command: [String]; let exit: Int }
enum VTestStatus: String { case passed, failed, skipped, missing }
struct VTest { let key: VRowKey; let name: String; let status: VTestStatus; let durationMs: Int?; let failure: String? }
struct VUnitResult { let key: VUnitKey; let name: String?; let status: VTestStatus; let durationMs: Int?; let failure: String? }
struct VScopeReal { let path: String; let executedLines: Int? }
struct VScopeMocked { let op: String; let method: String; let path: String; let scenarios: [String] }
struct VExtent { let path: String; let owner: VOwner; let startLine: Int; let endLine: Int; let contracted: Bool; let armsTotal: Int?; let armsUnexecuted: Int? }
struct VPos { let line: Int; let column: Int? }
struct VUnexecuted { let id: String; let path: String; let start: VPos; let end: VPos; let kind: String; let lineOnly: Bool
                     let excerpt: String; let owner: VOwner; let tags: [String]; let suppressedRule: String?; let suppressedReason: String? }
enum VResponseState: String { case covered, excluded, uncovered, unmeasured, notEvaluated = "not-evaluated" }
struct VResponseStatus { let status: String; let state: VResponseState; let by: String?; let reason: String?; let branch: Int? }
struct VResponseOp { let op: String; let method: String; let path: String; let viewModelMethod: String?; let statuses: [VResponseStatus] }

struct VRunRecord {
    let screen: String, platform: String, toolVersion: String
    let run: VRunMeta
    let inputsHash: String; let files: [VInputFile]
    let tests: [VRowKey: VTest]; let expected: [VRowKey]            // expected in record order
    let unit: [VUnitResult]
    let scopeMeasured: Bool; let real: [VScopeReal]; let mocked: [VScopeMocked]
    let extents: [VExtent]
    let unexecutedMeasured: Bool; let unexecutedReason: String?; let unexecuted: [VUnexecuted]
    let responsesMeasured: Bool; let openapi: [VInputFile]; let ops: [VResponseOp]   // openapi role is "openapi" (set on read)
}

enum VDetected: String { case yes, no, unknown, notApplicable = "not_applicable" }
enum VMutantStatus: String { case killed, survived, noCoverage = "no_coverage", buildError = "build_error", timeout, skippedEquivalent = "skipped_equivalent" }
enum VKilledBy { case row(VRowKey), unit(VUnitKey) }
struct VMutant { let id: String; let path: String; let line: Int; let column: Int; let endLine: Int; let endColumn: Int
                 let owner: VOwner; let op: String; let before: String; let after: String; let status: VMutantStatus; let killedBy: [VKilledBy] }
struct VMutationRow { let detected: VDetected; let killer: String?; let mutantsTried: Int }

struct VMutationRecord {
    let screen: String, platform: String, toolVersion: String
    let run: VRunMeta
    let inputsHash: String; let files: [VInputFile]
    let complete: Bool
    let mutants: [String: VMutant]; let mutantOrder: [String]       // id -> mutant, ids in record order
    let rows: [VRowKey: VMutationRow]
    let unit: [VUnitKey: VMutationRow]
}

enum VRecord { case run(VRunRecord), mutation(VMutationRecord) }

struct VRecordError: Error, Equatable {
    let code: String        // 01 §8.2
    let place: String       // empty when the code has none; for "version", the value as JSON (empty when the key is absent)
    var message: String {
        switch code {
        case "too-large": return VRecordText.tooLarge
        case "unreadable": return VRecordText.unreadable
        case "not-json": return VRecordText.notJSON
        case "format": return VRecordText.format
        case "version": return place.isEmpty ? VRecordText.versionMissing : VRecordText.version(place)
        case "name": return VRecordText.name
        case "shape": return VRecordText.shape(place)
        case "inputs": return VRecordText.inputs(place)
        case "inputs-hash": return VRecordText.inputsHash
        case "keys": return VRecordText.keys(place)
        case "refs": return VRecordText.refs(place)
        default: return code
        }
    }
}

/// The viewer's wording for an unusable record (01 §8.2).
enum VRecordText {
    static let tooLarge = "記録が大きすぎます（8 MB まで）"
    static let unreadable = "記録を開けません"
    static let notJSON = "記録が JSON として読めません"
    static let format = "検証の記録ではありません"
    static func version(_ n: String) -> String { "この記録は version \(n) です。このビューアが読めるのは version 1 だけです" }
    static let versionMissing = "この記録には version がありません。このビューアが読めるのは version 1 だけです"
    static let name = "記録の中身（画面・プラットフォーム・種類）がファイル名と合いません"
    static func shape(_ p: String) -> String { "記録の形が正しくありません（\(p)）" }
    static func inputs(_ p: String) -> String { "入力ファイルの一覧が正しくありません（\(p)）" }
    static let inputsHash = "記録のハッシュが入力ファイルの一覧と合いません"
    static func keys(_ p: String) -> String { "記録の中で同じテスト・ミュータント・ファイルが 2 回出てきます（\(p)）" }
    static func refs(_ p: String) -> String { "ミュータントへの参照が切れています（\(p)）" }
}

enum VInputDiffKind { case changed, missing, outside }
struct VInputDiff { let path: String; let role: String; let kind: VInputDiffKind }
enum VFreshness { case fresh, stale([VInputDiff]) }     // stale: in files order, one or more

// MARK: - strict JSON (01 §8.1 step 3, §13.2)

indirect enum VJ { case obj([(String, VJ)]), arr([VJ]), str(String), num(String), bool(Bool), null }   // obj keeps written order and duplicates

struct VJSON {
    static let maxDepth = 64

    /// Reads the whole byte string as one value; nil for anything 01 §8.1 step 3 calls not-json.
    static func parse(_ data: [UInt8]) -> VJ? {
        if data.count >= 3, data[0] == 0xEF, data[1] == 0xBB, data[2] == 0xBF { return nil }
        guard String(bytes: data, encoding: .utf8) != nil else { return nil }
        var p = VJSON(b: data)
        p.ws()
        guard let v = p.value(depth: 0) else { return nil }
        p.ws()
        return p.i == data.count ? v : nil
    }

    private let b: [UInt8]
    private var i = 0
    private init(b: [UInt8]) { self.b = b }

    private mutating func ws() {
        while i < b.count, b[i] == 0x20 || b[i] == 0x09 || b[i] == 0x0A || b[i] == 0x0D { i += 1 }
    }

    private mutating func word(_ w: String) -> Bool {
        let u = Array(w.utf8)
        guard i + u.count <= b.count, Array(b[i..<(i + u.count)]) == u else { return false }
        i += u.count
        return true
    }

    private mutating func value(depth: Int) -> VJ? {
        guard i < b.count else { return nil }
        switch b[i] {
        case 0x7B:  // {
            guard depth + 1 <= VJSON.maxDepth else { return nil }
            i += 1; ws()
            var pairs: [(String, VJ)] = []
            if i < b.count, b[i] == 0x7D { i += 1; return .obj(pairs) }
            while true {
                ws()
                guard i < b.count, b[i] == 0x22, let k = string() else { return nil }
                ws()
                guard i < b.count, b[i] == 0x3A else { return nil }
                i += 1; ws()
                guard let v = value(depth: depth + 1) else { return nil }
                pairs.append((k, v))
                ws()
                guard i < b.count else { return nil }
                if b[i] == 0x2C { i += 1; continue }
                if b[i] == 0x7D { i += 1; return .obj(pairs) }
                return nil
            }
        case 0x5B:  // [
            guard depth + 1 <= VJSON.maxDepth else { return nil }
            i += 1; ws()
            var items: [VJ] = []
            if i < b.count, b[i] == 0x5D { i += 1; return .arr(items) }
            while true {
                ws()
                guard let v = value(depth: depth + 1) else { return nil }
                items.append(v)
                ws()
                guard i < b.count else { return nil }
                if b[i] == 0x2C { i += 1; continue }
                if b[i] == 0x5D { i += 1; return .arr(items) }
                return nil
            }
        case 0x22:
            guard let s = string() else { return nil }
            return .str(s)
        case 0x74: return word("true") ? .bool(true) : nil
        case 0x66: return word("false") ? .bool(false) : nil
        case 0x6E: return word("null") ? .null : nil
        default: return number()
        }
    }

    private static func isDigit(_ c: UInt8) -> Bool { c >= 0x30 && c <= 0x39 }

    /// -?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?, kept as written.
    private mutating func number() -> VJ? {
        let start = i
        if i < b.count, b[i] == 0x2D { i += 1 }
        guard i < b.count, VJSON.isDigit(b[i]) else { return nil }
        if b[i] == 0x30 { i += 1 } else { while i < b.count, VJSON.isDigit(b[i]) { i += 1 } }
        if i < b.count, b[i] == 0x2E {
            i += 1
            guard i < b.count, VJSON.isDigit(b[i]) else { return nil }
            while i < b.count, VJSON.isDigit(b[i]) { i += 1 }
        }
        if i < b.count, b[i] == 0x65 || b[i] == 0x45 {
            i += 1
            if i < b.count, b[i] == 0x2B || b[i] == 0x2D { i += 1 }
            guard i < b.count, VJSON.isDigit(b[i]) else { return nil }
            while i < b.count, VJSON.isDigit(b[i]) { i += 1 }
        }
        if i - start > 64 { return nil }        // 01 8.1 step 3: number words longer than 64 characters
        return .num(String(decoding: b[start..<i], as: UTF8.self))
    }

    private mutating func hex4() -> UInt32? {
        guard i + 4 <= b.count else { return nil }
        var v: UInt32 = 0
        for k in 0..<4 {
            let c = b[i + k]
            let d: UInt32
            switch c {
            case 0x30...0x39: d = UInt32(c - 0x30)
            case 0x41...0x46: d = UInt32(c - 0x41 + 10)
            case 0x61...0x66: d = UInt32(c - 0x61 + 10)
            default: return nil
            }
            v = v * 16 + d
        }
        i += 4
        return v
    }

    /// At a quote; reads to the closing quote. The input is already known to be valid UTF-8.
    private mutating func string() -> String? {
        i += 1
        var out = [UInt8]()
        while true {
            guard i < b.count else { return nil }
            let c = b[i]
            if c == 0x22 { i += 1; return String(decoding: out, as: UTF8.self) }
            if c < 0x20 { return nil }
            if c != 0x5C { out.append(c); i += 1; continue }
            i += 1
            guard i < b.count else { return nil }
            let e = b[i]
            i += 1
            switch e {
            case 0x22: out.append(0x22)
            case 0x5C: out.append(0x5C)
            case 0x2F: out.append(0x2F)
            case 0x62: out.append(0x08)
            case 0x66: out.append(0x0C)
            case 0x6E: out.append(0x0A)
            case 0x72: out.append(0x0D)
            case 0x74: out.append(0x09)
            case 0x75:
                guard let u = hex4() else { return nil }
                var scalar = u
                if u >= 0xD800 && u <= 0xDBFF {
                    guard i + 2 <= b.count, b[i] == 0x5C, b[i + 1] == 0x75 else { return nil }
                    i += 2
                    guard let lo = hex4(), lo >= 0xDC00 && lo <= 0xDFFF else { return nil }
                    scalar = 0x10000 + ((u - 0xD800) << 10) + (lo - 0xDC00)
                } else if u >= 0xDC00 && u <= 0xDFFF {
                    return nil
                }
                guard let us = Unicode.Scalar(scalar) else { return nil }
                out += Array(String(Character(us)).utf8)
            default: return nil
            }
        }
    }
}

// MARK: - place, base, key, locate (01 §1)

extension VStore {
    static func base(_ o: Options) -> String {
        if let d = o.verifyDir, d.hasPrefix("/") { return d }
        if let e = ProcessInfo.processInfo.environment["JSONUI_TEST_VERIFY_DIR"], e.hasPrefix("/") { return e }
        return Viz.expand("~/.local/state/jsonui-test/verify")
    }

    static func key(commonDir: String, appRel: String) -> String {
        String(sha256Hex(Array(commonDir.utf8) + [0x0A] + Array(appRel.utf8)).prefix(16))
    }

    /// Runs git once; call off the main thread.
    static func locate(appDir: String, base: String) -> VStoreLocation? { locateEx(appDir: appDir, base: base).loc }

    /// locate, and the git call's failure when git did not answer (a time-out, a failed start, too much output; 02
    /// 8.4.1). An exit code is an answer (outside a repository, rev-parse exits 128).
    static func locateEx(appDir: String, base: String) -> (loc: VStoreLocation?, failure: String?) {
        guard let a = realpathStr(appDir) else { return (nil, nil) }
        let args = ["rev-parse", "--path-format=absolute", "--git-common-dir", "--show-toplevel"]
        let g = gitRead(args, in: a)                   // gitRead's environment drops the inherited GIT_ variables
        if g.status < 0 { return (nil, gitFailWhat(g, args)) }
        return (locateFrom(g.ok ? g.text : "", a: a, base: base), nil)
    }

    private static func locateFrom(_ out: String, a: String, base: String) -> VStoreLocation? {
        let lines = out.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard lines.count == 3, lines[2].isEmpty, let c = realpathStr(lines[0]), let r = realpathStr(lines[1]) else { return nil }
        let ab = Array(a.utf8), rb = Array(r.utf8)
        let rel: String
        if ab == rb { rel = "." }
        else if ab.count > rb.count + 1, ab.starts(with: rb), ab[rb.count] == 0x2F { rel = String(decoding: ab[(rb.count + 1)...], as: UTF8.self) }
        else { return nil }
        let k = key(commonDir: c, appRel: rel)
        return VStoreLocation(key: k, dir: base + "/" + k, repoRoot: r, commonDir: c, appRel: rel)
    }
}

// MARK: - names (01 §2.1, §3.3)

extension VStore {
    static let platforms: Set<String> = ["ios", "android", "web"]
    static let kinds: Set<String> = ["run", "mutation"]

    /// Whole-string match: \A and \z, never `$` (which also matches before a final newline).
    static func fullMatch(_ re: NSRegularExpression, _ s: String) -> [String?]? {
        let ns = s as NSString
        guard let m = re.firstMatch(in: s, options: [], range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { k in
            let r = m.range(at: k)
            return r.location == NSNotFound ? nil : ns.substring(with: r)
        }
    }
    private static func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: "\\A(?:" + p + ")\\z") }

    static let recordNameRE = re("([^./\\u0000\\n][^/\\u0000\\n]*)\\.(ios|android|web)\\.(run|mutation)\\.json")
    static let screenRE = re("[^./\\u0000\\n][^/\\u0000\\n]*")
    static let webTitleRE = re("branch ([1-9][0-9]*): .*?(?: \\[\\+([1-5][0-9]{2}) via ([^\\]]+)\\])?( \\[control: .*\\])?")
    static let androidNameRE = re("([A-Za-z_][A-Za-z0-9_]*) branch ([1-9][0-9]*)(?: also ([1-5][0-9]{2}))?( control)?")
    static let iosNameRE = re("test_([A-Za-z_][A-Za-z0-9_]*?)_branch_([1-9][0-9]*)(?:_also_([1-5][0-9]{2}))?(_control)?(?:\\(\\))?")

    static func recordName(screen: String, platform: String, kind: String) -> String? {
        guard fullMatch(screenRE, screen) != nil, platforms.contains(platform), kinds.contains(kind) else { return nil }
        return "\(screen).\(platform).\(kind).json"
    }

    static func parseRecordName(_ name: String) -> (screen: String, platform: String, kind: String)? {
        guard let g = fullMatch(recordNameRE, name), let s = g[1], let p = g[2], let k = g[3] else { return nil }
        return (s, p, k)
    }

    /// A web `it` title (the describe gives the method). Any line break makes it not a branch test.
    static let maxNameLength = 4096
    static func branchNumber(_ n: String) -> Int? { n.utf8.count <= 16 ? Int(n).flatMap { $0 <= 9007199254740991 ? $0 : nil } : nil }

    static func parseWebTitle(_ title: String) -> (branch: Int, also: String?, control: Bool)? {
        if title.unicodeScalars.count > maxNameLength { return nil }
        if title.unicodeScalars.contains(where: { [0x0A, 0x0D, 0x85, 0x2028, 0x2029].contains($0.value) }) { return nil }
        guard let g = fullMatch(webTitleRE, title), let n = g[1], let branch = branchNumber(n) else { return nil }
        return (branch, g[2], g[4] != nil)
    }

    /// Android `<testcase name>` and iOS Test Case names. Web names need the describe, so web gives nil
    /// (use parseWebTitle).
    static func parseTestName(platform: String, name: String) -> (key: VRowKey, control: Bool)? {
        let re: NSRegularExpression
        switch platform {
        case "android": re = androidNameRE
        case "ios": re = iosNameRE
        default: return nil
        }
        if name.unicodeScalars.count > maxNameLength { return nil }
        guard let g = fullMatch(re, name), let m = g[1], let n = g[2], let branch = branchNumber(n) else { return nil }
        return (VRowKey(method: m, branch: branch, also: g[3]), g[4] != nil)
    }
}

// MARK: - paths and hashes (01 §4)

extension VStore {
    /// 01 §4.2 step 3.
    /// A path's "/" segments as bytes (never by grapheme: a combining mark after "/" must not join it; 01 8.1).
    static func segments(_ p: String, keepEmpty: Bool = true) -> [[UInt8]] {
        Array(p.utf8).split(separator: 0x2F, omittingEmptySubsequences: !keepEmpty).map(Array.init)
    }
    static let dotSeg: [UInt8] = [0x2E], dotdotSeg: [UInt8] = [0x2E, 0x2E]

    static func isValidRecordPath(_ p: String) -> Bool {
        if p.isEmpty || p.utf8.contains(0) || p.utf8.contains(0x0A) { return false }
        var leading = true, plain = 0
        for seg in segments(p) {
            if seg.isEmpty || seg == dotSeg { return false }
            if seg == dotdotSeg { if !leading { return false } }
            else { leading = false; plain += 1 }
        }
        return plain > 0
    }

    static func sha256Hex(_ bytes: [UInt8]) -> String {
        var d = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        bytes.withUnsafeBufferPointer { _ = CC_SHA256($0.baseAddress, CC_LONG($0.count), &d) }
        return hex(d)
    }

    /// Reads 64 KiB at a time; nil when the file cannot be opened or read. No size limit.
    static func sha256Hex(file: String) -> String? {
        let fd = open(file, O_RDONLY)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var ctx = CC_SHA256_CTX()
        CC_SHA256_Init(&ctx)
        var buf = [UInt8](repeating: 0, count: 64 << 10)
        while true {
            let n = buf.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
            if n < 0 { if errno == EINTR { continue }; return nil }
            if n == 0 { break }
            buf.withUnsafeBytes { _ = CC_SHA256_Update(&ctx, $0.baseAddress, CC_LONG(n)) }
        }
        var d = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        CC_SHA256_Final(&d, &ctx)
        return hex(d)
    }

    private static func hex(_ d: [UInt8]) -> String {
        let digits = Array("0123456789abcdef".utf8)
        var out = [UInt8]()
        out.reserveCapacity(d.count * 2)
        for x in d { out.append(digits[Int(x >> 4)]); out.append(digits[Int(x & 15)]) }
        return String(decoding: out, as: UTF8.self)
    }

    /// 01 §4.4: sorted by the UTF-8 bytes of path (not String's <).
    static func combinedHash(_ files: [(path: String, sha256: String)]) -> String {
        let sorted = files.sorted { $0.path.utf8.lexicographicallyPrecedes($1.path.utf8) }
        var bytes = [UInt8]()
        for f in sorted { bytes += Array(f.path.utf8); bytes.append(0); bytes += Array(f.sha256.utf8); bytes.append(0x0A) }
        return sha256Hex(bytes)
    }
}

// MARK: - freshness (01 §8.3)

extension VStore {
    /// Compares each file with the tree on disk. Reads every file each call (no cache); call off the main thread.
    static func freshness(files: [VInputFile], repoRoot: String, top: String) -> VFreshness {
        let tp = realpathStr(top).map { Array($0.utf8) }
        var diffs: [VInputDiff] = []
        for f in files {
            if let k = diffKind(f, repoRoot: repoRoot, tp: tp) { diffs.append(VInputDiff(path: f.path, role: f.role, kind: k)) }
        }
        return diffs.isEmpty ? .fresh : .stale(diffs)
    }

    private static func diffKind(_ f: VInputFile, repoRoot: String, tp: [UInt8]?) -> VInputDiffKind? {
        guard let tp else { return .outside }
        var root = segments(repoRoot, keepEmpty: false)
        var rest = segments(f.path)
        while let first = rest.first, first == dotdotSeg {
            if root.isEmpty { return .outside }
            root.removeLast(); rest.removeFirst()
        }
        let abs = String(decoding: [0x2F] + Array((root + rest).joined(separator: [0x2F])), as: UTF8.self)
        guard let real = realpathStr(abs) else { return .missing }
        let rb = Array(real.utf8)
        guard rb == tp || (rb.count > tp.count && rb.starts(with: tp) && rb[tp.count] == 0x2F) else { return .outside }
        var st = stat()
        guard stat(real, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { return .missing }
        guard let sha = sha256Hex(file: real) else { return .missing }
        return sha == f.sha256 ? nil : .changed
    }
}

// MARK: - reading one record (01 §8.1)

private struct VBad: Error { let code: String; let place: String }

private extension VJ {
    var object: [(String, VJ)]? { if case .obj(let p) = self { return p }; return nil }
    var array: [VJ]? { if case .arr(let a) = self { return a }; return nil }
    var string: String? { if case .str(let s) = self { return s }; return nil }
    var isNull: Bool { if case .null = self { return true }; return false }
    var bool: Bool? { if case .bool(let b) = self { return b }; return nil }
    /// X7: plain decimal, |n| <= 2^53 - 1. Booleans are not integers.
    var int: Int? {
        guard case .num(let s) = self else { return nil }
        let u = Array(s.utf8)
        var k = 0
        if k < u.count, u[k] == 0x2D { k += 1 }
        guard k < u.count else { return nil }
        let digits = u[k...]
        guard digits.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }), digits.count <= 16 else { return nil }
        if digits.count > 1, digits.first == 0x30 { return nil }
        guard let v = Int(s), abs(v) <= 9007199254740991 else { return nil }
        return v
    }
    func get(_ k: String) -> VJ? { object?.first(where: { $0.0 == k })?.1 }
    /// The value as written in JSON, for the "version" place.
    var jsonText: String {
        switch self {
        case .num(let s): return s
        case .str(let s):
            var o = "\""
            for u in s.unicodeScalars {
                switch u {
                case "\"": o += "\\\""
                case "\\": o += "\\\\"
                case "\n": o += "\\n"
                case "\r": o += "\\r"
                case "\t": o += "\\t"
                case "\u{08}": o += "\\b"
                case "\u{0C}": o += "\\f"
                default:
                    if u.value < 0x20 { o += String(format: "\\u%04x", u.value) } else { o.unicodeScalars.append(u) }
                }
            }
            return o + "\""
        case .bool(let b): return b ? "true" : "false"
        case .null: return "null"
        case .obj: return "{…}"
        case .arr: return "[…]"
        }
    }
}

private func join(_ base: String, _ k: String) -> String { base.isEmpty ? k : base + "." + k }

/// Shape checks (01 §8.1 step 9): required keys in the schema's order, arrays by index. Unknown keys are ignored.
private struct VShape {
    let o: [(String, VJ)]
    let at: String
    init(_ v: VJ, _ at: String) throws {
        guard let o = v.object else { throw VBad(code: "shape", place: at) }
        self.o = o; self.at = at
    }
    func place(_ k: String) -> String { join(at, k) }
    func need(_ k: String) throws -> VJ {
        guard let v = o.first(where: { $0.0 == k })?.1 else { throw VBad(code: "shape", place: place(k)) }
        return v
    }
    func str(_ k: String, minLen: Int = 0, re: NSRegularExpression? = nil) throws -> String {
        guard let s = try need(k).string, s.count >= minLen else { throw VBad(code: "shape", place: place(k)) }
        if let re, VStore.fullMatch(re, s) == nil { throw VBad(code: "shape", place: place(k)) }
        return s
    }
    func strOrNull(_ k: String, re: NSRegularExpression? = nil) throws -> String? {
        let v = try need(k)
        if v.isNull { return nil }
        guard let s = v.string else { throw VBad(code: "shape", place: place(k)) }
        if let re, VStore.fullMatch(re, s) == nil { throw VBad(code: "shape", place: place(k)) }
        return s
    }
    func enumStr(_ k: String, _ allowed: Set<String>) throws -> String {
        let s = try str(k)
        guard allowed.contains(s) else { throw VBad(code: "shape", place: place(k)) }
        return s
    }
    func int(_ k: String, min: Int? = nil) throws -> Int {
        guard let n = try need(k).int else { throw VBad(code: "shape", place: place(k)) }
        if let min, n < min { throw VBad(code: "shape", place: place(k)) }
        return n
    }
    func intOrNull(_ k: String, min: Int? = nil) throws -> Int? {
        let v = try need(k)
        if v.isNull { return nil }
        guard let n = v.int else { throw VBad(code: "shape", place: place(k)) }
        if let min, n < min { throw VBad(code: "shape", place: place(k)) }
        return n
    }
    func bool(_ k: String) throws -> Bool {
        guard let b = try need(k).bool else { throw VBad(code: "shape", place: place(k)) }
        return b
    }
    func arr(_ k: String) throws -> [VJ] {
        guard let a = try need(k).array else { throw VBad(code: "shape", place: place(k)) }
        return a
    }
    func obj(_ k: String) throws -> VShape { try VShape(try need(k), place(k)) }
    func each<T>(_ k: String, _ f: (VShape) throws -> T) throws -> [T] {
        try arr(k).enumerated().map { (n, v) in try f(try VShape(v, "\(place(k))[\(n)]")) }
    }
}

extension VStore {
    static let sha256RE = re("[0-9a-f]{64}")
    static let sha1RE = re("[0-9a-f]{40}")
    static let alsoRE = re("[1-5][0-9]{2}")
    static let atRE = re("([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2}):([0-9]{2})Z")
    static let statusRE = re("[1-5]([0-9]{2}|XX)")
    /// the schema's pattern string as it is ("/" first, no LF), matched over the whole string
    static let slashRE = re("^/[^\\n]*$")
    static let utc: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()

    /// 01 §8.1 steps 1-13. The whole record is usable, or none of it.
    static func read(_ path: String, limit: Int = 8 << 20) -> Result<VRecord, VRecordError> {
        var st = stat()
        // only a regular file is read (a FIFO would block the open until a writer comes; 01 8.1 step 2)
        guard stat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { return .failure(VRecordError(code: "unreadable", place: "")) }
        if Int(st.st_size) > limit { return .failure(VRecordError(code: "too-large", place: "")) }
        let fd = open(path, O_RDONLY | O_NONBLOCK)
        guard fd >= 0 else { return .failure(VRecordError(code: "unreadable", place: "")) }
        defer { close(fd) }
        var fst = stat()
        guard fstat(fd, &fst) == 0, (fst.st_mode & S_IFMT) == S_IFREG else { return .failure(VRecordError(code: "unreadable", place: "")) }
        var data = [UInt8]()
        var buf = [UInt8](repeating: 0, count: 64 << 10)
        while data.count <= limit {
            let n = buf.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, min($0.count, limit + 1 - data.count)) }
            if n < 0 { if errno == EINTR { continue }; return .failure(VRecordError(code: "unreadable", place: "")) }
            if n == 0 { break }
            data += buf[0..<n]
        }
        if data.count > limit { return .failure(VRecordError(code: "too-large", place: "")) }
        guard let doc = VJSON.parse(data) else { return .failure(VRecordError(code: "not-json", place: "")) }
        do {
            return .success(try validate(doc, fileName: (path as NSString).lastPathComponent))
        } catch let e as VBad {
            return .failure(VRecordError(code: e.code, place: e.place))
        } catch {
            return .failure(VRecordError(code: "shape", place: "$"))
        }
    }

    /// Step 4: the first object (document order, not entering a repeated key's later value) with a key twice.
    private static func duplicatePlace(_ v: VJ, _ at: String) -> String? {
        switch v {
        case .obj(let pairs):
            var seen = Set<[UInt8]>()
            for (k, _) in pairs { if !seen.insert(Array(k.utf8)).inserted { return at.isEmpty ? "$" : at } }
            for (k, x) in pairs { if let p = duplicatePlace(x, join(at, k)) { return p } }
            return nil
        case .arr(let items):
            for (n, x) in items.enumerated() { if let p = duplicatePlace(x, "\(at)[\(n)]") { return p } }
            return nil
        default: return nil
        }
    }

    private static func validate(_ doc: VJ, fileName: String?) throws -> VRecord {
        if let p = duplicatePlace(doc, "") { throw VBad(code: "shape", place: p) }
        guard doc.object != nil else { throw VBad(code: "shape", place: "$") }
        guard doc.get("format")?.string == "jsonui-verify-record" else { throw VBad(code: "format", place: "") }
        let ver = doc.get("version")
        guard ver?.int == 1 else { throw VBad(code: "version", place: ver?.jsonText ?? "") }
        let kindV = doc.get("kind")?.string
        if let fileName {
            guard let parts = parseRecordName(fileName) else { throw VBad(code: "name", place: "") }
            func same(_ a: String?, _ b: String) -> Bool { a.map { Array($0.utf8) == Array(b.utf8) } ?? false }
            guard same(kindV, parts.kind), same(doc.get("screen")?.string, parts.screen), same(doc.get("platform")?.string, parts.platform)
            else { throw VBad(code: "name", place: "") }
        } else {
            guard let k = kindV, kinds.contains(k) else { throw VBad(code: "shape", place: "kind") }
        }
        let top = try VShape(doc, "")
        _ = try top.str("format"); _ = try top.int("version"); _ = try top.str("kind")
        let screen = try top.str("screen", minLen: 1, re: screenRE)
        let platform = try top.enumStr("platform", platforms)
        let tool = try top.obj("tool")
        guard try tool.str("name") == "jsonui-test" else { throw VBad(code: "shape", place: "tool.name") }
        let toolVersion = try tool.str("version", minLen: 1)
        let run = try runMeta(try top.obj("run"))
        let inputs = try top.obj("inputs")
        let hash = try inputs.str("hash", re: sha256RE)
        let filesRaw = try inputs.arr("files")
        if filesRaw.isEmpty { throw VBad(code: "shape", place: "inputs.files") }
        let files = try inputs.each("files") { f -> VInputFile in
            VInputFile(path: try f.str("path"), role: try f.str("role"), sha256: try f.str("sha256", re: sha256RE))
        }
        if kindV == "run" {
            return .run(try runRecord(top, screen: screen, platform: platform, toolVersion: toolVersion, run: run, hash: hash, files: files))
        }
        return .mutation(try mutationRecord(top, screen: screen, platform: platform, toolVersion: toolVersion, run: run, hash: hash, files: files))
    }

    private static func runMeta(_ r: VShape) throws -> VRunMeta {
        let atS = try r.str("at", re: atRE)
        guard let at = utcDate(atS) else { throw VBad(code: "shape", place: "run.at") }
        let dur = try r.int("durationMs", min: 0)
        let cmd = try r.arr("command").enumerated().map { (n, v) -> String in
            guard let s = v.string else { throw VBad(code: "shape", place: "run.command[\(n)]") }
            return s
        }
        let exit = try r.int("exit")
        return VRunMeta(at: at, durationMs: dur, command: cmd, exit: exit)
    }

    /// 01 13.2 step 4: checked by numbers with the Gregorian leap rule for every year (Calendar counts years before
    /// 1582 in the Julian calendar), then turned into seconds since 1970 by the same rule.
    static func utcDate(_ s: String) -> Date? {
        guard let g = fullMatch(atRE, s) else { return nil }
        let n = g[1...].map { Int($0 ?? "") ?? -1 }
        let (y, mo, d, h, mi, se) = (n[0], n[1], n[2], n[3], n[4], n[5])
        func leap(_ y: Int) -> Bool { (y % 4 == 0 && y % 100 != 0) || y % 400 == 0 }
        let dim = [31, leap(y) ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        guard (1...12).contains(mo), d >= 1, d <= dim[mo - 1], (0...23).contains(h), (0...59).contains(mi), (0...59).contains(se) else { return nil }
        // days from 0000-03-01 (civil-from-days in reverse), then from 1970-01-01
        let yy = mo <= 2 ? y - 1 : y
        let era = (yy >= 0 ? yy : yy - 399) / 400
        let yoe = yy - era * 400
        let mp = (mo + 9) % 12
        let doy = (153 * mp + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        let days = era * 146097 + doe - 719468
        return Date(timeIntervalSince1970: TimeInterval(days * 86400 + h * 3600 + mi * 60 + se))
    }

    private static func owner(_ s: VShape) throws -> VOwner {
        let k = try s.enumStr("kind", ["method", "helper"])
        return VOwner(isMethod: k == "method", name: try s.str("name", minLen: 1))
    }
    private static func repoPath(_ s: VShape, _ k: String) throws -> String {
        let p = try s.str(k)
        guard isValidRecordPath(p) else { throw VBad(code: "shape", place: s.place(k)) }
        return p
    }
    private static func rowKey(_ s: VShape) throws -> VRowKey {
        VRowKey(method: try s.str("method", minLen: 1), branch: try s.int("branch", min: 1), also: try s.strOrNull("also", re: alsoRE))
    }
    private static func failure(_ s: VShape) throws -> String? {
        let v = try s.need("failure")
        if v.isNull { return nil }
        return try VShape(v, s.place("failure")).str("message")
    }
    private static func pos(_ s: VShape) throws -> VPos {
        VPos(line: try s.int("line", min: 1), column: try s.intOrNull("column", min: 1))
    }

    private static func runRecord(_ top: VShape, screen: String, platform: String, toolVersion: String, run: VRunMeta,
                                  hash: String, files: [VInputFile]) throws -> VRunRecord {
        let testStatus: Set<String> = ["passed", "failed", "skipped"]
        let tests = try top.each("tests") { t -> VTest in
            let key = try rowKey(t)
            let name = try t.str("name", minLen: 1)
            let status = VTestStatus(rawValue: try t.enumStr("status", testStatus))!
            return VTest(key: key, name: name, status: status, durationMs: try t.intOrNull("durationMs", min: 0), failure: try failure(t))
        }
        let expected = try top.each("expected", rowKey)
        let unitStatus: Set<String> = ["passed", "failed", "skipped", "missing"]
        let unit = try top.each("unit") { u -> VUnitResult in
            let key = VUnitKey(target: try u.str("target", minLen: 1), name: try u.str("case", minLen: 1))
            let name = try u.strOrNull("name")
            let status = VTestStatus(rawValue: try u.enumStr("status", unitStatus))!
            return VUnitResult(key: key, name: name, status: status, durationMs: try u.intOrNull("durationMs", min: 0), failure: try failure(u))
        }
        let scope = try top.obj("scope")
        let scopeMeasured = try scope.bool("measured")
        let real = try scope.each("real") { r in VScopeReal(path: try repoPath(r, "path"), executedLines: try r.intOrNull("executedLines", min: 0)) }
        let mocked = try scope.each("mocked") { m -> VScopeMocked in
            let op = try m.str("op", minLen: 1), method = try m.str("method"), path = try m.str("path", re: slashRE)
            let sc = try m.arr("scenarios").enumerated().map { (n, v) -> String in
                guard let s = v.string else { throw VBad(code: "shape", place: m.place("scenarios") + "[\(n)]") }
                return s
            }
            return VScopeMocked(op: op, method: method, path: path, scenarios: sc)
        }
        let extents = try top.each("extents") { e -> VExtent in
            VExtent(path: try repoPath(e, "path"), owner: try owner(try e.obj("owner")), startLine: try e.int("startLine", min: 1),
                    endLine: try e.int("endLine", min: 1), contracted: try e.bool("contracted"),
                    armsTotal: try e.intOrNull("armsTotal", min: 0), armsUnexecuted: try e.intOrNull("armsUnexecuted", min: 0))
        }
        let un = try top.obj("unexecuted")
        let unMeasured = try un.bool("measured")
        let unReason = try un.strOrNull("reason")
        let branches = try un.each("branches") { b -> VUnexecuted in
            let id = try b.str("id", re: sha1RE), path = try repoPath(b, "path")
            let start = try pos(try b.obj("start")), end = try pos(try b.obj("end"))
            let kind = try b.str("kind")
            let precision = try b.enumStr("precision", ["arm", "line"])
            let excerpt = try b.str("excerpt")
            let own = try owner(try b.obj("owner"))
            let tagsV = try b.need("tags")      // only its presence is checked (X9)
            let tags = (tagsV.array ?? []).compactMap { $0.string }
            let supV = try b.need("suppressed")
            var rule: String?, reason: String?
            if !supV.isNull {
                let s = try VShape(supV, b.place("suppressed"))
                rule = try s.str("rule"); reason = try s.str("reason", minLen: 1)
            }
            return VUnexecuted(id: id, path: path, start: start, end: end, kind: kind, lineOnly: precision == "line",
                               excerpt: excerpt, owner: own, tags: tags, suppressedRule: rule, suppressedReason: reason)
        }
        let resp = try top.obj("responses")
        let respMeasured = try resp.bool("measured")
        let openapi = try resp.each("openapi") { f in VInputFile(path: try repoPath(f, "path"), role: "openapi", sha256: try f.str("sha256", re: sha256RE)) }
        let states: Set<String> = ["covered", "excluded", "uncovered", "unmeasured", "not-evaluated"]
        let ops = try resp.each("ops") { o -> VResponseOp in
            let op = try o.str("op", minLen: 1), method = try o.str("method"), path = try o.str("path", re: slashRE)
            let vm = try o.strOrNull("viewModelMethod")
            let statuses = try o.each("statuses") { s -> VResponseStatus in
                let status = try s.str("status", re: statusRE)
                let state = VResponseState(rawValue: try s.enumStr("state", states))!
                let byV = try s.need("by")
                var by: String?
                if !byV.isNull {
                    guard let b = byV.string, ["unit", "unreachable", "unexpressible"].contains(b) else { throw VBad(code: "shape", place: s.place("by")) }
                    by = b
                }
                return VResponseStatus(status: status, state: state, by: by, reason: try s.strOrNull("reason"), branch: try s.intOrNull("branch", min: 1))
            }
            return VResponseOp(op: op, method: method, path: path, viewModelMethod: vm, statuses: statuses)
        }
        try checkInputs(files, hash: hash)
        // step 12 (X4)
        try firstDuplicate(tests.map { rowBytes($0.key) }, "tests")
        try firstDuplicate(expected.map(rowBytes), "expected")
        try firstDuplicate(unit.map { unitBytes($0.key) }, "unit")
        try firstDuplicate(openapi.map { Array($0.path.utf8) }, "responses.openapi")
        var testMap: [VRowKey: VTest] = [:]
        for t in tests { testMap[t.key] = t }
        return VRunRecord(screen: screen, platform: platform, toolVersion: toolVersion, run: run, inputsHash: hash, files: files,
                          tests: testMap, expected: expected, unit: unit, scopeMeasured: scopeMeasured, real: real, mocked: mocked,
                          extents: extents, unexecutedMeasured: unMeasured, unexecutedReason: unReason, unexecuted: branches,
                          responsesMeasured: respMeasured, openapi: openapi, ops: ops)
    }

    private static func mutationRecord(_ top: VShape, screen: String, platform: String, toolVersion: String, run: VRunMeta,
                                       hash: String, files: [VInputFile]) throws -> VMutationRecord {
        let complete = try top.bool("complete")
        let mutantStatus: Set<String> = ["killed", "survived", "no_coverage", "build_error", "timeout", "skipped_equivalent"]
        let mutants = try top.each("mutants") { m -> VMutant in
            let id = try m.str("id", re: sha1RE), path = try repoPath(m, "path")
            let line = try m.int("line", min: 1), column = try m.int("column", min: 1)
            let endLine = try m.int("endLine", min: 1), endColumn = try m.int("endColumn", min: 1)
            let own = try owner(try m.obj("owner"))
            let op = try m.str("operator"), before = try m.str("before"), after = try m.str("after")
            let status = VMutantStatus(rawValue: try m.enumStr("status", mutantStatus))!
            let killedBy = try m.each("killedBy") { k -> VKilledBy in
                // oneOf rowKey | unitKey: a key of a row names its method; otherwise it is a unit key
                if k.o.contains(where: { $0.0 == "method" }) { return .row(try rowKey(k)) }
                return .unit(VUnitKey(target: try k.str("target", minLen: 1), name: try k.str("case", minLen: 1)))
            }
            return VMutant(id: id, path: path, line: line, column: column, endLine: endLine, endColumn: endColumn,
                           owner: own, op: op, before: before, after: after, status: status, killedBy: killedBy)
        }
        let detected: Set<String> = ["yes", "no", "unknown", "not_applicable"]
        func mrow(_ s: VShape) throws -> VMutationRow {
            let d = VDetected(rawValue: try s.enumStr("detected", detected))!
            return VMutationRow(detected: d, killer: try s.strOrNull("killer", re: sha1RE), mutantsTried: try s.int("mutantsTried", min: 0))
        }
        let rows = try top.each("rows") { r in (try rowKey(r), try mrow(r)) }
        let unit = try top.each("unit") { u in (VUnitKey(target: try u.str("target", minLen: 1), name: try u.str("case", minLen: 1)), try mrow(u)) }
        try checkInputs(files, hash: hash)
        try firstDuplicate(mutants.map { Array($0.id.utf8) }, "mutants")
        try firstDuplicate(rows.map { rowBytes($0.0) }, "rows")
        try firstDuplicate(unit.map { unitBytes($0.0) }, "unit")
        // step 13 (X5)
        let ids = Set(mutants.map { $0.id })
        for (label, list) in [("rows", rows.map { $0.1 }), ("unit", unit.map { $0.1 })] {
            for (n, r) in list.enumerated() {
                let ok = r.detected == .yes ? (r.killer.map { ids.contains($0) } ?? false) : r.killer == nil
                if !ok { throw VBad(code: "refs", place: "\(label)[\(n)]") }
            }
        }
        var mm: [String: VMutant] = [:]
        for m in mutants { mm[m.id] = m }
        var rm: [VRowKey: VMutationRow] = [:]
        for (k, r) in rows { rm[k] = r }
        var um: [VUnitKey: VMutationRow] = [:]
        for (k, r) in unit { um[k] = r }
        return VMutationRecord(screen: screen, platform: platform, toolVersion: toolVersion, run: run, inputsHash: hash, files: files,
                               complete: complete, mutants: mm, mutantOrder: mutants.map { $0.id }, rows: rm, unit: um)
    }

    /// Steps 10 and 11.
    private static func checkInputs(_ files: [VInputFile], hash: String) throws {
        var seen = Set<[UInt8]>()
        for (n, f) in files.enumerated() {
            guard isValidRecordPath(f.path), seen.insert(Array(f.path.utf8)).inserted else { throw VBad(code: "inputs", place: "files[\(n)]") }
        }
        guard combinedHash(files.map { ($0.path, $0.sha256) }) == hash else { throw VBad(code: "inputs-hash", place: "") }
    }

    /// Keys compared as bytes (01 8.1: NFC and NFD are different keys).
    private static func rowBytes(_ k: VRowKey) -> [UInt8] {
        Array(k.method.utf8) + [0] + Array(String(k.branch).utf8) + [0] + (k.also.map { [1] + Array($0.utf8) } ?? [2])
    }
    private static func unitBytes(_ k: VUnitKey) -> [UInt8] { Array(k.target.utf8) + [0] + Array(k.name.utf8) }

    private static func firstDuplicate<T: Hashable>(_ keys: [T], _ label: String) throws {
        var seen = Set<T>()
        for (n, k) in keys.enumerated() where !seen.insert(k).inserted { throw VBad(code: "keys", place: "\(label)[\(n)]") }
    }
}

// MARK: - self tests (01 §14.2, §14.3). No window, no app; stdout only.

extension VStore {
    static func summary(_ r: VRecord) -> String {
        switch r {
        case .run(let x):
            let t = Array(x.tests.values)
            let unsup = x.unexecuted.filter { $0.suppressedRule == nil && $0.suppressedReason == nil }.count
            return "kind=run screen=\(x.screen) platform=\(x.platform) hash=\(x.inputsHash.prefix(7)) files=\(x.files.count) tests=\(t.count)"
                + " passed=\(t.filter { $0.status == .passed }.count) failed=\(t.filter { $0.status == .failed }.count)"
                + " skipped=\(t.filter { $0.status == .skipped }.count) expected=\(x.expected.count) unit=\(x.unit.count)"
                + " real=\(x.real.count) mocked=\(x.mocked.count) extents=\(x.extents.count) unexecuted=\(unsup)"
                + " suppressed=\(x.unexecuted.count - unsup) openapi=\(x.openapi.count) ops=\(x.ops.count)"
        case .mutation(let x):
            let rows = Array(x.rows.values)
            func n(_ d: VDetected) -> Int { rows.filter { $0.detected == d }.count }
            return "kind=mutation screen=\(x.screen) platform=\(x.platform) hash=\(x.inputsHash.prefix(7)) files=\(x.files.count)"
                + " complete=\(x.complete) mutants=\(x.mutants.count) killed=\(x.mutants.values.filter { $0.status == .killed }.count)"
                + " rows=\(rows.count) yes=\(n(.yes)) no=\(n(.no)) unknown=\(n(.unknown)) na=\(n(.notApplicable)) unit=\(x.unit.count)"
        }
    }

    private static func readJSON(_ path: String) -> VJ? {
        guard let d = FileManager.default.contents(atPath: path) else { return nil }
        return VJSON.parse([UInt8](d))
    }

    private static func rowKeyOf(_ v: VJ?) -> VRowKey? {
        guard let v, let m = v.get("method")?.string, let b = v.get("branch")?.int else { return nil }
        let a = v.get("also")
        return VRowKey(method: m, branch: b, also: a?.string)
    }

    /// VERIFYTEST=<dir>: the shared samples. Returns the exit code.
    static func selfTest(dir: String) -> Int32 {
        var failed = 0
        func group(_ label: String, _ items: [VJ], _ check: (VJ) -> Bool) {
            var bad: [Int] = []
            for (n, it) in items.enumerated() where !check(it) { bad.append(n) }
            if bad.isEmpty { say("\(label) ok \(items.count)/\(items.count)") }
            else { for n in bad { say("\(label) FAIL \(n)") }; failed += bad.count }
        }
        guard let vec = readJSON(dir + "/vectors.json"), let expect = readJSON(dir + "/expect.json")?.object else {
            say("VERIFYTEST FAILED cannot read vectors.json or expect.json in \(dir)")
            return 1
        }
        // 1. vectors
        group("VKEY", vec.get("storeKey")?.array ?? []) { v in
            guard let c = v.get("commonDir")?.string, let r = v.get("appRel")?.string, let k = v.get("key")?.string else { return false }
            return key(commonDir: c, appRel: r) == k
        }
        group("VHASH", vec.get("combinedHash")?.array ?? []) { v in
            guard let fs = v.get("files")?.array, let h = v.get("hash")?.string else { return false }
            let files = fs.compactMap { f -> (path: String, sha256: String)? in
                guard let p = f.get("path")?.string, let s = f.get("sha256")?.string else { return nil }
                return (p, s)
            }
            return files.count == fs.count && combinedHash(files) == h
        }
        group("VNAME", vec.get("names")?.array ?? []) { v in
            guard let platform = v.get("platform")?.string, let control = v.get("control")?.bool else { return false }
            let want = rowKeyOf(v.get("key"))
            var got: (key: VRowKey, control: Bool)?
            if platform == "web" {
                guard let screen = v.get("screen")?.string, let d = v.get("describe")?.string, let t = v.get("title")?.string else { return false }
                let prefix = screen + "."
                if d.utf8.starts(with: prefix.utf8), d.utf8.count > prefix.utf8.count, let w = parseWebTitle(t) {
                    got = (VRowKey(method: String(decoding: Array(d.utf8)[prefix.utf8.count...], as: UTF8.self), branch: w.branch, also: w.also), w.control)
                }
            } else {
                guard let name = v.get("name")?.string else { return false }
                got = parseTestName(platform: platform, name: name)
            }
            if want == nil { return got == nil }
            return got?.key == want && got?.control == control
        }
        group("VPATH", vec.get("paths")?.array ?? []) { v in
            guard let p = v.get("path")?.string, let ok = v.get("valid")?.bool else { return false }
            return isValidRecordPath(p) == ok
        }
        group("VRNAME", vec.get("recordNames")?.array ?? []) { v in
            guard let name = v.get("name")?.string, let partsV = v.get("parts") else { return false }
            let got = parseRecordName(name)
            if partsV.isNull { return got == nil }
            let parts = (partsV.array ?? []).compactMap { $0.string }
            guard parts.count == 3, let g = got, [g.screen, g.platform, g.kind] == parts else { return false }
            return recordName(screen: parts[0], platform: parts[1], kind: parts[2]) == name
        }
        // 2. sha256 and freshness in a temporary directory
        failed += freshSelfTest()
        // 3. every listed record, in the UTF-8 byte order of the path
        let listed = expect.sorted { $0.0.utf8.lexicographicallyPrecedes($1.0.utf8) }
        for (rel, want) in listed {
            let line: String, gotCode: String
            switch read(dir + "/" + rel) {
            case .success(let r): line = "ok " + summary(r); gotCode = "ok"
            case .failure(let e): line = "invalid " + e.code; gotCode = e.code
            }
            let w = want.string ?? "?"
            if gotCode == w { say("VREC \(rel) \(line)") } else { say("VREC \(rel) \(line) MISMATCH expected=\(w)"); failed += 1 }
        }
        let names = Set(expect.map { $0.0 })
        let all = (FileManager.default.enumerator(atPath: dir)?.allObjects as? [String] ?? [])
            .filter { $0.hasSuffix(".json") && $0 != "vectors.json" && $0 != "expect.json" }
            .sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
        for rel in all where !names.contains(rel) { say("VREC \(rel) UNLISTED"); failed += 1 }
        // 4. the size limit
        switch read(dir + "/valid/min.web.run.json", limit: 64) {
        case .failure(let e) where e.code == "too-large": say("VREC valid/min.web.run.json limit=64 invalid too-large")
        case .failure(let e): say("VREC valid/min.web.run.json limit=64 invalid \(e.code) MISMATCH expected=too-large"); failed += 1
        case .success: say("VREC valid/min.web.run.json limit=64 ok MISMATCH expected=too-large"); failed += 1
        }
        // 5. what the tolerant reading keeps
        var tol = 0
        if case .success(.run(let r)) = read(dir + "/tolerated/future/min.web.run.json") {
            if r.files.count > 1, r.files[1].role == "config" { tol += 1 }
            if r.mocked.first?.method == "QUERY" { tol += 1 }
            if r.unexecuted.first?.kind == "loop-zero" { tol += 1 }
            if r.unexecuted.first?.suppressedRule == "policy" { tol += 1 }
        }
        if case .success(.mutation(let m)) = read(dir + "/tolerated/future/min.web.mutation.json"), m.mutants.count == 1,
           m.mutants.values.first?.op == "arith_swap" { tol += 1 }
        if case .success(.run(let r)) = read(dir + "/tolerated/null-arms/_app.web.run.json"), let e = r.extents.first,
           r.extents.count >= 1, e.armsTotal == nil { tol += 1 }
        say("VTOL ok \(tol)/6")
        failed += 6 - tol
        // 6.
        if failed == 0 { say("VERIFYTEST ok"); return 0 }
        say("VERIFYTEST FAILED \(failed)")
        return 1
    }

    private static func freshSelfTest() -> Int {
        let fm = FileManager.default
        let t = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        defer { try? fm.removeItem(atPath: t) }
        do {
            try fm.createDirectory(atPath: t + "/repo", withIntermediateDirectories: true)
            try Data("hello\n".utf8).write(to: URL(fileURLWithPath: t + "/repo/a.txt"))
            try Data("{}\n".utf8).write(to: URL(fileURLWithPath: t + "/repo/credentials.json"))
            try Data("x".utf8).write(to: URL(fileURLWithPath: t + "/x.txt"))
        } catch {
            say("VFRESH FAIL 0"); return 1
        }
        guard let r = realpathStr(t + "/repo"), let tr = realpathStr(t) else { say("VFRESH FAIL 0"); return 1 }
        let helloSha = "5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03"
        let xSha = "2d711642b726b04401627ca9fbac32f5c8530fb1903cc4db02258717921a4881"
        func one(_ f: VInputFile, top: String, _ want: VInputDiffKind?) -> Bool {
            switch freshness(files: [f], repoRoot: r, top: top) {
            case .fresh: return want == nil
            case .stale(let d): return want != nil && d.count == 1 && d[0].kind == want!
            }
        }
        let checks: [Bool] = [
            sha256Hex(file: r + "/a.txt") == helloSha,
            one(VInputFile(path: "a.txt", role: "spec", sha256: helloSha), top: r, nil),
            one(VInputFile(path: "a.txt", role: "spec", sha256: String(repeating: "0", count: 64)), top: r, .changed),
            one(VInputFile(path: "nope.txt", role: "spec", sha256: helloSha), top: r, .missing),
            one(VInputFile(path: "../x.txt", role: "spec", sha256: xSha), top: r, .outside),
            one(VInputFile(path: "../x.txt", role: "spec", sha256: xSha), top: tr, nil),
            one(VInputFile(path: "credentials.json", role: "implementation", sha256: sha256Hex(Array("{}\n".utf8))), top: r, nil),
        ]
        let bad = checks.enumerated().filter { !$0.element }.map { $0.offset + 1 }
        if bad.isEmpty { say("VFRESH ok 7/7") } else { for n in bad { say("VFRESH FAIL \(n)") } }
        return bad.count
    }

    /// VERIFYLOCATE=<dir>: one line, compared with the toolchain's locate_store by tools/check-verify-locate.py.
    static func locateCheck(dir: String) -> Int32 {
        guard let l = locate(appDir: dir, base: "/") else { say("VLOC none"); return 1 }
        say("VLOC key=\(l.key) root=\(l.repoRoot) common=\(l.commonDir) rel=\(l.appRel)")
        return 0
    }
}

// MARK: - per app: base folders, store location, record cache, freshness against a tree, UI test results (02 §2)

extension VStore {
    nonisolated(unsafe) static var verifyBase = ""    // verification records
    nonisolated(unsafe) static var resultsBase = ""   // UI test results (written by the drivers)
    static func configure(_ o: Options) {
        verifyBase = base(o)
        if let d = o.resultsDir, d.hasPrefix("/") { resultsBase = d }
        else if let e = ProcessInfo.processInfo.environment["JSONUI_TEST_RESULTS_DIR"], e.hasPrefix("/") { resultsBase = e }
        else { resultsBase = Viz.expand("~/.local/state/jsonui-test/results") }
    }
    static let queue = DispatchQueue(label: "verify.model", qos: .userInitiated)   // serial (02 §8.1)

    // everything below is touched on `queue` only
    nonisolated(unsafe) static var locatedCache: [String: VLocated?] = [:]
    nonisolated(unsafe) static var records: [String: (FileStamp, VRecordRead)] = [:]
    nonisolated(unsafe) static var recordOrder: [String] = []
    nonisolated(unsafe) static var hashes: [String: (FileStamp, String)] = [:]
    nonisolated(unsafe) static var shelves: [String: VResultShelf] = [:]
    nonisolated(unsafe) static var shelfOrder: [String] = []
    /// counters of the build in progress (VWORK); reset by the build
    nonisolated(unsafe) static var workHashed = 0
    nonisolated(unsafe) static var workDecoded = 0
}

struct VLocated { let loc: VStoreLocation; let topReal: String }
enum VRecordRead { case missing, invalid(VRecordError), run(VRunRecord), mutation(VMutationRecord) }

extension VStore {
    /// git once per app (a nil answer is kept too). On `queue`.
    /// `failed`: git did not answer; that answer is not kept (the next call asks again; 02 8.4.1)
    static func located(_ p: Project, app: JApp, failed: ((String) -> Void)? = nil) -> VLocated? {
        let k = p.id + "|" + app.dir
        if let hit = locatedCache[k] { return hit }
        var out: VLocated?
        let r = locateEx(appDir: app.dir.isEmpty ? p.top : p.top + "/" + app.dir, base: verifyBase)
        if let loc = r.loc { out = VLocated(loc: loc, topReal: realpathStr(p.top) ?? p.top) }
        if let f = r.failure { failed?(f); return nil }
        locatedCache[k] = out
        return out
    }

    /// A record's path as a project-relative path (01 §8.3 steps 1 and 3, on the text only); nil outside the project.
    static func rel(of path: String, located: VLocated) -> String? {
        var segs = segments(located.loc.repoRoot, keepEmpty: false)
        var rest = segments(path)
        while let f = rest.first, f == dotdotSeg {
            if segs.isEmpty { return nil }
            segs.removeLast(); rest.removeFirst()
        }
        let abs: [UInt8] = [0x2F] + Array((segs + rest).joined(separator: [0x2F]))
        let top = Array((located.topReal + "/").utf8)
        guard abs.count > top.count, abs.starts(with: top) else { return nil }
        return String(decoding: abs[top.count...], as: UTF8.self)
    }

    /// One record, read once per stamp (invalid answers are kept too). On `queue`.
    static func record(_ located: VLocated?, screen: String, platform: String, kind: String) -> (read: VRecordRead, path: String?, stamp: FileStamp?) {
        guard let located, let name = recordName(screen: screen, platform: platform, kind: kind) else { return (.missing, nil, nil) }
        let path = located.loc.dir + "/" + name
        guard let st = fileStamp(path) else { return (.missing, path, nil) }
        if let hit = records[path], hit.0 == st {
            recordOrder.removeAll { $0 == path }; recordOrder.append(path)
            return (hit.1, path, st)
        }
        workDecoded += 1
        let r: VRecordRead
        switch read(path) {
        case .failure(let e): r = .invalid(e)
        case .success(.run(let x)): r = .run(x)
        case .success(.mutation(let x)): r = .mutation(x)
        }
        records[path] = (st, r)
        recordOrder.removeAll { $0 == path }; recordOrder.append(path)
        while recordOrder.count > 24 { records.removeValue(forKey: recordOrder.removeFirst()) }
        return (r, path, st)
    }

    /// 01 §8.3 against a tree (02 §2.4). On `queue`.
    static func freshness(files: [VInputFile], located: VLocated, tree: VFiles) -> VFreshness {
        let rels = files.map { rel(of: $0.path, located: located) }
        let shas = tree.sha256(rels.compactMap { $0 })
        var diffs: [VInputDiff] = []
        for (f, r) in zip(files, rels) {
            guard let r else { diffs.append(VInputDiff(path: f.path, role: f.role, kind: .outside)); continue }
            guard let s = shas[r] else { diffs.append(VInputDiff(path: f.path, role: f.role, kind: .missing)); continue }
            if s != f.sha256 { diffs.append(VInputDiff(path: f.path, role: f.role, kind: .changed)) }
        }
        return diffs.isEmpty ? .fresh : .stale(diffs)
    }

    /// sha256 of one real path, kept per stamp; not kept when the file changed while it was hashed. On `queue`.
    static func cachedSha(_ real: String, _ st: FileStamp) -> String? {
        if let h = hashes[real], h.0 == st { return h.1 }
        workHashed += 1
        guard let s = sha256Hex(file: real) else { return nil }
        if fileStamp(real) == st {
            if hashes.count >= 4096 { hashes.removeAll() }
            hashes[real] = (st, s)
        }
        return s
    }
}

// MARK: UI test results (02 §2.5)

struct VCaseResult { let status: String; let at: Date }     // passed | failed | skipped

final class VResultShelf {                                   // one folder's results; used on VStore.queue only
    let stamp: FileStamp?
    let rows: [(file: String, test: String, name: String, status: String, at: Date)]
    init(stamp: FileStamp?, rows: [(file: String, test: String, name: String, status: String, at: Date)]) { self.stamp = stamp; self.rows = rows }
}

func vSanitize(_ s: String) -> String {
    let ok = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-".unicodeScalars)
    var out = String.UnicodeScalarView()
    for u in s.unicodeScalars { out.append(ok.contains(u) ? u : "_") }
    let r = String(out)
    return r.isEmpty || r.allSatisfy({ $0 == "." }) ? "unknown" : r
}

extension VStore {
    static let resultNameRE = try! NSRegularExpression(pattern: "\\A[0-9]{8}T[0-9]{6}\\.[0-9]{3}Z-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}(?:-([0-9a-f]{8}))?\\.json\\z")
    static let resultTime: DateFormatter = {      // used on `queue` only
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd'T'HHmmss.SSS"; return f
    }()

    private static func subdirs(_ d: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: d)) ?? []).sorted().filter { n in
            var isDir: ObjCBool = false
            return !n.hasPrefix(".") && FileManager.default.fileExists(atPath: d + "/" + n, isDirectory: &isDir) && isDir.boolValue
        }.map { d + "/" + $0 }
    }

    /// platform -> result folders (absolute). Only folders the app can be named by. On `queue`.
    static func resultFolders(_ p: Project, app: JApp) -> [String: [String]] {
        var out: [String: [String]] = [:]
        let root = app.web ?? app.dir
        var id = ""
        if case .text(let d, _) = safeRead(root: p.top, rel: root.isEmpty ? "package.json" : root + "/package.json"),
           let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let n = j["name"] as? String, !n.isEmpty { id = n }
        if id.isEmpty { id = ((realpathStr(root.isEmpty ? p.top : p.top + "/" + root) ?? "") as NSString).lastPathComponent }
        let web = resultsBase + "/web/" + vSanitize(id)
        var isDir: ObjCBool = false
        out["web"] = FileManager.default.fileExists(atPath: web, isDirectory: &isDir) && isDir.boolValue ? [web] : []
        if let appId = app.androidAppId {
            out["android"] = subdirs(resultsBase + "/android").map { $0 + "/" + vSanitize(appId) }.filter {
                var d: ObjCBool = false
                return FileManager.default.fileExists(atPath: $0, isDirectory: &d) && d.boolValue
            }
        } else { out["android"] = [] }
        out["ios"] = subdirs(resultsBase + "/ios")
        return out
    }

    /// One folder's rows, kept per folder stamp (12 folders). On `queue`.
    static func shelf(_ folder: String) -> VResultShelf {
        let st = fileStamp(folder)
        if let s = shelves[folder], s.stamp == st {
            shelfOrder.removeAll { $0 == folder }; shelfOrder.append(folder)
            return s
        }
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter {
            resultNameRE.firstMatch(in: $0, range: NSRange(location: 0, length: ($0 as NSString).length)) != nil
        }
        var byKey: [String: String] = [:], unkeyed: [String] = []
        for n in names {
            let ns = n as NSString
            let m = resultNameRE.firstMatch(in: n, range: NSRange(location: 0, length: ns.length))!
            let r = m.range(at: 1)
            if r.location != NSNotFound {
                let k = ns.substring(with: r)
                if let cur = byKey[k], cur > n { continue }
                byKey[k] = n
            } else { unkeyed.append(n) }
        }
        var keep = Array(byKey.values) + Array(unkeyed.sorted(by: >).prefix(50))
        keep.sort(by: >)
        if keep.count > 600 { keep = Array(keep.prefix(600)) }
        var rows: [(file: String, test: String, name: String, status: String, at: Date)] = []
        for n in keep {
            guard case .text(let d, _) = safeRead(root: folder, rel: n, limit: 4 << 20),
                  let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  j["format"] as? String == "jsonui-test-results", (j["version"] as? NSNumber)?.intValue == 1,
                  let suites = j["suites"] as? [Any], let at = resultTime.date(from: String(n.prefix(19))) else { continue }
            for case let s as [String: Any] in suites {
                guard let file = s["file"] as? String else { continue }
                for case let r as [String: Any] in (s["results"] as? [Any] ?? []) {
                    guard let t = r["testName"] as? String, let c = r["caseName"] as? String, let stt = r["status"] as? String,
                          ["passed", "failed", "skipped"].contains(stt) else { continue }
                    rows.append((file, t, c, stt, at))
                }
            }
        }
        let s = VResultShelf(stamp: st, rows: rows)
        shelves[folder] = s
        shelfOrder.removeAll { $0 == folder }; shelfOrder.append(folder)
        while shelfOrder.count > 12 { shelves.removeValue(forKey: shelfOrder.removeFirst()) }
        return s
    }

    private static func segs(_ x: String) -> [Substring] { x.split(separator: "/").filter { $0 != "." && $0 != ".." } }
    private static func agree(_ a: String, _ b: String) -> Int {
        let x = segs(a), y = segs(b)
        var n = 0
        while n < x.count, n < y.count, x[x.count - 1 - n] == y[y.count - 1 - n] { n += 1 }
        return n
    }

    /// platform -> case name -> newest result. On `queue`.
    static func caseResults(_ p: Project, app: JApp, testRel: String, testName: String, siblings: [String],
                            folders: [String: [String]], problems: inout [String], read: inout [String: VResultShelf]) -> [String: [String: VCaseResult]] {
        guard !testName.isEmpty else { return [:] }
        var cache = read
        defer { read = cache }
        func shelf(_ f: String) -> VResultShelf {
            if let s = cache[f] { return s }
            let s = VStore.shelf(f)
            cache[f] = s
            return s
        }
        func mine(_ r: (file: String, test: String, name: String, status: String, at: Date)) -> Bool {
            let a = agree(r.file, testRel)
            return a >= 1 && siblings.allSatisfy { agree(r.file, $0) < a } && r.test == testName
        }
        var out: [String: [String: VCaseResult]] = [:]
        for q in vPlatforms {
            var use = folders[q] ?? []
            if q == "ios" {
                let hits = use.filter { shelf($0).rows.contains(where: mine) }
                if hits.count >= 2 {
                    let t = VModelText.iosResultsAmbiguous(hits.count)
                    if !problems.contains(t) { problems.append(t) }
                }
                use = hits.count == 1 ? hits : []
            }
            var best: [String: VCaseResult] = [:]
            for f in use {
                for r in shelf(f).rows where mine(r) {
                    if let b = best[r.name], b.at >= r.at { continue }
                    best[r.name] = VCaseResult(status: r.status, at: r.at)
                }
            }
            if !best.isEmpty { out[q] = best }
        }
        return out
    }
}
