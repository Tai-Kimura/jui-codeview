import AppKit

// The verification model (docs/verify/02-viewer-model.md): one screen's parts, rows and lines from the spec, the
// test files and the records, with the four checks and the state of every row. No drawing here; the board, the part
// detail (chapter 03) and the change review (chapter 04) read a VScreen.

let vPlatforms = ["ios", "android", "web"]
func vPlatformName(_ p: String) -> String {
    switch p { case "ios": return "iOS"; case "android": return "Android"; case "web": return "Web"; default: return p }
}

/// The generator's PascalCase: split on "_" only, first letter upper, the rest lower (not `pascal()`).
func vPascal(_ s: String) -> String {
    s.split(separator: "_", omittingEmptySubsequences: false)
     .map { $0.isEmpty ? "" : $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }.joined()
}

nonisolated(unsafe) var vDateFormatters: [String: DateFormatter] = [:]
/// Local time for the verification pages. Main thread only (the formatter cache has no lock).
func vDateText(_ d: Date, _ format: String) -> String {
    if let f = vDateFormatters[format] { return f.string(from: d) }
    let f = DateFormatter(); f.timeZone = TimeZone.current; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = format
    vDateFormatters[format] = f
    return f.string(from: d)
}

/// Strings the model hands to the pages (02 §6.12 and the problem lines).
enum VModelText {
    static let allOK = "4 項目すべて OK"
    static let noFile = "生成済みテストのファイルがない"
    static let noTest = "テストのファイルにこの行のテストがない"
    static let ambiguous = "生成済みテストのファイルを決められない"
    static let unreadable = "テストのファイルを読めない"
    static let noUnitFile = "単体テストのファイルが見つからない"
    static let failed = "最新の実行で失敗"
    static let noResult = "最新の実行にこのテストの結果がない"
    static let runFailed = "最新の実行でテストが 1 件も実行されていない"
    static let skipped = "最新の実行でスキップされた"
    static let notInRecord = "記録にこの行がない"
    static let noRecord = "記録がない"
    static let badRecord = "記録を読めない"
    static let stale = "入力ファイルのハッシュが記録と違う"
    static let noMutation = "ミューテーションテストの記録がない"
    static let mutationStale = "ミューテーションテストの記録のハッシュが違う"
    static let notDetected = "バグを入れてもテストが失敗しない"
    static let incomplete = "未実行（ミューテーションテストが途中で打ち切られた）"
    static let undecided = "未実行"
    static let notApplicable = "適用できるミューテーションがない"
    static let noteOnly = "note だけの行"
    static let excludedOutcomes = "spec で除外（excludedOutcomes）"
    static let byUnit = "別のテストで検証（by: unit）"
    static let unreachedOps = "spec で除外（unreachedOps）"
    static let notABranch = "分岐として読めない行"
    static let notInApp = "このアプリにないプラットフォーム向け"
    static let notForScreen = "この画面の対象外のプラットフォーム向け"
    static let uiPassed = "成功"
    static let uiFailed = "失敗"
    static let uiNone = "結果がない"
    static let openapiStale = "OpenAPI の文書が記録と違う"
    static let responsesNotMeasured = "レスポンスのカバレッジが計測されていない"
    static let noStatusInRecord = "記録にこのステータスがない"
    static let covered = "対応する分岐あり"
    static let uncovered = "対応する分岐がない"
    static func uncovered(_ r: String) -> String { "対応する分岐がない（\(r)）" }
    static let noScenario = "モックにこのステータスのシナリオがない"
    static let noMock = "モックがない"
    static func notEvaluated(_ r: String) -> String { "評価できなかった（\(r)）" }
    static let noteUnreadable = "（分岐として読めない行）"
    static let noLayout = "（レイアウトなし）"
    static let fileMissing = "（ファイルがない）"
    static let outsideProject = "（プロジェクトの外）"
    static func parentMissing(_ r: String) -> String { "親の spec が見つかりません（\(r)）" }
    static func subMissing(_ f: String) -> String { "sub spec が見つかりません（\(f)）" }
    static func subUnreadable(_ r: String) -> String { "sub spec を読めません（\(r)）" }
    static func sameName(_ rels: [String]) -> String { "同じ名前の spec が \(rels.count) 個あります（\(rels.joined(separator: "、"))）" }
    static func tooManyParts(_ col: String, _ n: Int) -> String { "部品が多すぎます（\(col) を \(vThousands(n)) 個で切りました）" }
    static func tooManyRows(_ m: String) -> String { "行が多すぎます（\(m) を 2,000 行で切りました）" }
    static func unitUnreadable(_ r: String) -> String { "unitContracts を読めません（\(r): target か cases がありません）" }
    static func genAmbiguous(_ p: String, _ rels: [String]) -> String { "生成済みテストのファイルを決められません（\(vPlatformName(p)): \(rels.joined(separator: "、"))）" }
    static func extraTests(_ p: String, _ list: String) -> String { "生成済みテストに spec にない行のテストがあります（\(vPlatformName(p)): \(list)）" }
    static func recordUnreadable(_ name: String, _ msg: String) -> String { "記録を読めません（\(name): \(msg)）。この記録は無いものとして扱います。" }
    static func iosResultsAmbiguous(_ n: Int) -> String { "画面テストの結果を決められません（iOS: 同じテストの結果を持つアプリが \(n) 個あります）" }
    static func more(_ n: Int) -> String { "ほか \(n) 件" }
    static func textsMissing(_ path: String, _ key: String) -> String { "（\(path) に \(key) がありません）" }
    static let columnNames = ["画面", "ViewModel", "UseCase・ヘルパークラス", "Repository", "API", "アプリ全体"]
    static let verifyLabels: [String: String] = [
        "tests.branch": "分岐テスト", "tests.unit": "単体テスト", "tests.screen": "画面テスト", "tests.response": "レスポンスのカバレッジ",
        "tests.appUnit": "共通処理テスト", "byCallers": "呼び出し元のテストで検証", "none": "検証なし", "noBranch": "分岐なし", "unmeasured": "未計測",
    ]
}

func vThousands(_ n: Int) -> String {
    let s = String(n)
    var out = ""
    for (i, c) in s.enumerated() { if i > 0 && (s.count - i) % 3 == 0 { out.append(",") }; out.append(c) }
    return out
}

// MARK: - the tree a model is built from (02 §1.5)

protocol VFiles {
    var top: String { get }                              // Project.top
    var key: String { get }                              // differs per tree (part of the cache key)
    var listSig: String { get }                          // changes when the file list changes
    func read(_ rel: String, limit: Int) -> Data?        // absent / refused / over limit -> nil
    func exists(_ rel: String) -> Bool
    func stamp(_ rel: String) -> String?                 // changes when the content changes; nil when absent
    func sha256(_ rels: [String]) -> [String: String]    // lower-case hex; absent or unreadable files are left out
    func list(under prefix: String) -> [String]          // rels under prefix ("" or ending in "/")
    /// stamp, and the absolute path of the file it is the stat of (nil when it came from a commit, or there is no answer)
    func stampAt(_ rel: String) -> (stamp: String?, path: String?)
}

func vStampText(_ st: FileStamp?) -> String? { st.map { "\($0.sec).\($0.nsec).\($0.size)" } }
/// the list's signature of a tree whose list has a part read from the open checkout's disk (02 1.5)
func vListSig(_ key: String, _ disk: VDiskFiles?) -> String { key + "|" + (disk?.listSig ?? "-") }

/// The checkout on disk that the viewer shows.
final class VDiskFiles: VFiles {
    let top: String, topReal: String
    let table: PathTable
    let untracked: [String]
    let indexMTime: Int
    private var listCache: [String: [String]] = [:]
    private var untrackedFiles: [String]?
    /// the untracked folders walked, each with its stamp taken before its contents were listed (02 5.6)
    private(set) var untrackedDirs: [(rel: String, stamp: String?)] = []

    /// Main thread: copies what it needs from the project.
    init?(_ p: Project) {
        guard let t = p.table else { return nil }
        top = p.top; topReal = realpathStr(p.top) ?? p.top
        table = t; untracked = p.untracked; indexMTime = p.indexMTime
        listSig = "\(p.indexMTime).\(t.count).\(p.untracked.hashValue)"
    }

    var key: String { "disk:" + top }
    /// worked out once (hashing the untracked list on every call was a large part of a build; 11 3)
    let listSig: String
    /// the untracked files as walked, as a mark for the name index; once per VDiskFiles (on VStore.queue)
    private(set) lazy var untrackedSig: String = { let u = vUntracked(); return "disk|\(u.count)|\(u.hashValue)" }()

    func read(_ rel: String, limit: Int) -> Data? {
        if case .text(let d, truncated: false) = safeRead(root: top, rel: rel, limit: limit) { return d }
        return nil
    }
    func exists(_ rel: String) -> Bool { fileStamp(top + "/" + rel) != nil }
    func stamp(_ rel: String) -> String? { vStampText(fileStamp(top + "/" + rel)) }
    func stampAt(_ rel: String) -> (stamp: String?, path: String?) { (stamp(rel), top + "/" + rel) }

    /// Never refuses by name (only hashes; 02 §2.4). On VStore.queue.
    func sha256(_ rels: [String]) -> [String: String] {
        var out: [String: String] = [:]
        let tb = Array((topReal + "/").utf8)
        for rel in rels {
            guard let real = realpathStr(top + "/" + rel) else { continue }
            let rb = Array(real.utf8)
            guard rb.count > tb.count, rb.starts(with: tb) else { continue }
            var st = stat()
            guard stat(real, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { continue }
            let fs = FileStamp(sec: Int(st.st_mtimespec.tv_sec), nsec: Int(st.st_mtimespec.tv_nsec), size: Int64(st.st_size))
            if let s = VStore.cachedSha(real, fs) { out[rel] = s }
        }
        return out
    }

    func list(under prefix: String) -> [String] {
        if let hit = listCache[prefix] { return hit }
        var out: [String] = []
        table.forEach(in: table.prefixRange(prefix)) { _, ptr, n in
            out.append(String(decoding: UnsafeBufferPointer(start: ptr, count: n), as: UTF8.self)); return true
        }
        for u in vUntracked() where prefix.isEmpty || u.hasPrefix(prefix) { out.append(u) }
        listCache[prefix] = out
        return out
    }

    /// Untracked files; folders reported by `git status` are walked (5,000 entries, depth 10).
    func vUntracked() -> [String] {
        if let u = untrackedFiles { return u }
        var out: [String] = [], dirs: [(rel: String, stamp: String?)] = []
        var budget = 5000
        let skip: Set<String> = ["node_modules", "build", "DerivedData", "Pods"]
        func walk(_ rel: String, depth: Int) {
            guard depth <= 10, budget > 0 else { return }
            dirs.append((rel, stamp(rel)))                // before the listing: a file added later changes the stamp
            let names = ((try? FileManager.default.contentsOfDirectory(atPath: top + "/" + rel)) ?? []).sorted()
            for n in names {
                guard budget > 0 else { return }
                budget -= 1
                let r = rel + "/" + n
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: top + "/" + r, isDirectory: &isDir) else { continue }
                if isDir.boolValue {
                    if n.hasPrefix(".") || skip.contains(n) { continue }
                    walk(r, depth: depth + 1)
                } else { out.append(r) }
            }
        }
        for u in untracked {
            if u.hasSuffix("/") { walk(String(u.dropLast()), depth: 1) } else { out.append(u) }
        }
        untrackedFiles = out
        untrackedDirs = dirs
        return out
    }
}

// MARK: - model types (02 §3)

enum VState: UInt8 { case verified, ineffective, excluded, unspecified, unmeasured, broken }
enum VCheck: UInt8 { case ok, ng, na, unknown }
struct VChecks { var spec = VCheck.ok, test = VCheck.unknown, detect = VCheck.unknown, fresh = VCheck.unknown }
enum VTag { case changed, new }
struct VLoc { let rel: String; let line: Int; var platform: String? = nil; var text = "" }
struct VImpl { let rel: String; let startLine, endLine: Int; let armsTotal, armsUnexecuted: Int? }
struct VMutantInfo { let id, rel: String; let line: Int; let op, before, after, status, platform: String }
struct VUnspec { let id, rel: String; let line, column: Int; let kind, excerpt, platform, precision: String
                 let suppressed: String?; let tags: [String] }
struct VMock { let op, method, path: String; let apiPart: String?; let scenarios: [String] }
struct VScope { let measured: Bool; let real: [String]; let mocked: [VMock]; let appStatuses: [String] }
struct VEdge { let from, to: String; let inferred: Bool; let label: String? }

struct VRecState {
    enum Kind { case missing, unreadable, stale, fresh }
    let run: Kind, runAt: Date?, hash7: String?
    let changed: [String]
    let mutation: Kind, mutationAt: Date?, mutationComplete: Bool
    let mutationChanged: [String]
    let api: Kind
    let apiChanged: [String]
    let testFile: String
    let passed, failed, total: Int
    let scopeMeasured, unexecutedMeasured: Bool
    let responsesMeasured: Bool
    let unexecutedReason: String?
}

struct VRowResult {
    let test: String?
    let failure: String?, runAt: Date?, hash7: String?
    let fresh: Bool
    let detected: String?
    let killer: VMutantInfo?, mutantsTried: Int, mutationAt: Date?
    let testLoc: VLoc?
    let state: VState
    let why: String
}

final class VRow {
    enum Kind { case branch, note, excluded, unitCase, uiCase, response }
    let key: String
    let kind: Kind
    let title: String
    let method: String
    let branch: Int
    let also: String?
    let caseName: String?
    let when: [(String, JNode)], then: [(String, JNode)]
    let notes: String?
    let condMeaning: [String: String]
    let specRel: String, specLine: Int
    let specText: String
    let platforms: [String]
    let state: VState
    let checks: [String: VChecks]
    let results: [String: VRowResult]
    let alsos: [VRow]
    let excluded: (by: String, reason: String)?
    let ops: [(op: String, called: Bool)]
    let responseOf: (method: String, branch: Int?)?
    var tag: VTag?
    let items: VChecks
    let why: String
    let at: Date?
    /// uiCase: descriptionFile is written but its summary cannot be used and there is no description (02 5.5);
    /// path is its value, noSummary is true when the file was read but its summary is missing or blank
    let descFile: (path: String, noSummary: Bool)?
    init(key: String, kind: Kind, title: String, method: String, branch: Int, also: String?, caseName: String?,
         when: [(String, JNode)], then: [(String, JNode)], notes: String?, condMeaning: [String: String],
         specRel: String, specLine: Int, specText: String, platforms: [String], state: VState,
         checks: [String: VChecks], results: [String: VRowResult], alsos: [VRow], excluded: (by: String, reason: String)?,
         ops: [(op: String, called: Bool)], responseOf: (method: String, branch: Int?)?, items: VChecks, why: String, at: Date?,
         descFile: (path: String, noSummary: Bool)? = nil) {
        self.key = key; self.kind = kind; self.title = title; self.method = method; self.branch = branch; self.also = also
        self.caseName = caseName; self.when = when; self.then = then; self.notes = notes; self.condMeaning = condMeaning
        self.specRel = specRel; self.specLine = specLine; self.specText = specText; self.platforms = platforms; self.state = state
        self.checks = checks; self.results = results; self.alsos = alsos; self.excluded = excluded; self.ops = ops
        self.responseOf = responseOf; self.items = items; self.why = why; self.at = at; self.descFile = descFile
    }
}

final class VPart {
    enum Kind { case screen, method, useCase, helper, repository, api, appWide }
    enum TestKind { case branch, unit, screen, response, appUnit }
    enum Verify { case tests(TestKind), byCallers([String]), none, noBranch, unmeasured }
    let id: String
    let kind: Kind
    let column: Int
    let name: String
    let owner: String?
    let label: String?
    let specRel: String, specLine: Int
    let contractLine: Int?
    var places: [VLoc] {
        guard declared else { return [] }
        var out: [VLoc] = []
        if let c = contractLine { out.append(VLoc(rel: specRel, line: c)) }
        if specLine > 0, specLine != contractLine { out.append(VLoc(rel: specRel, line: specLine)) }
        return out
    }
    let verify: Verify
    let rows: [VRow]
    let elsewhere: [VRow]
    let unspecified: [VUnspec]
    let suppressed: [VUnspec]
    let mutants: [VMutantInfo]
    let impl: [String: VImpl]
    let scope: VScope
    let tests: [String: VLoc]
    var tag: VTag?
    let fallback: SpecTarget?
    let missing: Bool
    let declared: Bool
    let calls: [String]
    var unspecifiedCounts: [(platform: String, count: Int)] {
        vPlatforms.compactMap { p in
            let n = unspecified.filter { $0.platform == p }.count
            return n > 0 ? (p, n) : nil
        }
    }
    var col: Int { column }
    var title: String { label.map { oneLine($0, max: 60) } ?? "" }
    var verifyLabel: String { VModelText.verifyLabels[vVerifyKey(verify)] ?? "" }
    init(id: String, kind: Kind, column: Int, name: String, owner: String?, label: String?, specRel: String, specLine: Int,
         contractLine: Int?, verify: Verify, rows: [VRow], elsewhere: [VRow], unspecified: [VUnspec], suppressed: [VUnspec],
         mutants: [VMutantInfo], impl: [String: VImpl], scope: VScope, tests: [String: VLoc], fallback: SpecTarget?,
         missing: Bool, declared: Bool, calls: [String]) {
        self.id = id; self.kind = kind; self.column = column; self.name = name; self.owner = owner; self.label = label
        self.specRel = specRel; self.specLine = specLine; self.contractLine = contractLine; self.verify = verify
        self.rows = rows; self.elsewhere = elsewhere; self.unspecified = unspecified; self.suppressed = suppressed
        self.mutants = mutants; self.impl = impl; self.scope = scope; self.tests = tests; self.fallback = fallback
        self.missing = missing; self.declared = declared; self.calls = calls
    }
}

func vVerifyKey(_ v: VPart.Verify) -> String {
    switch v {
    case .tests(let k):
        switch k { case .branch: return "tests.branch"; case .unit: return "tests.unit"; case .screen: return "tests.screen"
                   case .response: return "tests.response"; case .appUnit: return "tests.appUnit" }
    case .byCallers: return "byCallers"
    case .none: return "none"
    case .noBranch: return "noBranch"
    case .unmeasured: return "unmeasured"
    }
}

final class VScreen {
    let project: Project
    let app: JApp, screen: String
    let recordScreen: String
    let specRel: String
    let subRels: [String]
    let title: String
    let platforms: [String]
    let parts: [VPart]
    let edges: [VEdge]
    let hasDataFlow: Bool, hasBranchContracts: Bool
    let storeFound: Bool
    let storeDir: String
    let storeKey: String
    let records: [String: VRecState]
    let appRecords: [String: VRecState]
    let problems: [String]
    let changeLabel: String?
    let cacheKey: String
    let filesKey: String, listSig: String
    let change: VChangeRef?
    let files: VFiles?
    let deps: [(path: String, stamp: String?)]
    let work: (specs: Int, hashed: Int, scanned: Int, decoded: Int, ms: Int)
    var steps = ""                                         // the time of each step of the build, for the trace
    /// 02 8.4: a working tree's model. Whether each submodule is checked out there (its .git), and the stamps of the
    /// checkout's .git file, index and HEAD log (only a kept model has these)
    var subGits: [(path: String, exists: Bool)] = []
    var gitFiles: [(path: String, stamp: String?)] = []
    /// 02 8.4.1: a git call failed while the model was built (the first failure's text): parts of it may be missing
    var gitFailure: String?
    var gitFailureLong: String?                           // the same, as a sentence (the review's failed page)
    init(project: Project, app: JApp, screen: String, recordScreen: String, specRel: String, subRels: [String], title: String,
         platforms: [String], parts: [VPart], edges: [VEdge], hasDataFlow: Bool, hasBranchContracts: Bool, storeFound: Bool,
         storeDir: String, storeKey: String, records: [String: VRecState], appRecords: [String: VRecState], problems: [String],
         changeLabel: String?, cacheKey: String, filesKey: String, listSig: String, change: VChangeRef?, files: VFiles?,
         deps: [(path: String, stamp: String?)], work: (specs: Int, hashed: Int, scanned: Int, decoded: Int, ms: Int)) {
        self.project = project; self.app = app; self.screen = screen; self.recordScreen = recordScreen; self.specRel = specRel
        self.subRels = subRels; self.title = title; self.platforms = platforms; self.parts = parts; self.edges = edges
        self.hasDataFlow = hasDataFlow; self.hasBranchContracts = hasBranchContracts; self.storeFound = storeFound
        self.storeDir = storeDir; self.storeKey = storeKey; self.records = records; self.appRecords = appRecords
        self.problems = problems; self.changeLabel = changeLabel; self.cacheKey = cacheKey; self.filesKey = filesKey
        self.listSig = listSig; self.change = change; self.files = files; self.deps = deps; self.work = work
    }
}

/// A change the model is built "after" (02 §7). Chapter 04's VChange conforms; until then only VScenarioChange.
protocol VChangeRef {
    var id: String { get }
    var label: String { get }
    func files(_ p: Project) -> VFiles                  // main thread
    /// part: VPart.id; row: VPart.id + "\u{1F}" + VRow.key. failure: a git call that failed while they were read
    func tags(_ s: VScreen) -> (tags: [String: VTag], failure: String?)
}

// MARK: - counting (02 §6.11)

struct VCounts {
    var byState = [Int](repeating: 0, count: 6)
    var total: Int { byState.reduce(0, +) }
}
extension VPart {
    func counts() -> VCounts {
        var c = VCounts()
        for r in rows { c.byState[Int(r.state.rawValue)] += 1 }
        c.byState[Int(VState.unspecified.rawValue)] += unspecified.count
        return c
    }
}
extension VScreen {
    func counts() -> VCounts {
        var c = VCounts()
        for p in parts { let x = p.counts(); for i in 0..<6 { c.byState[i] += x.byState[i] } }
        return c
    }
    var noneCount: Int { parts.filter { if case .none = $0.verify { return true }; return false }.count }
}

// MARK: - reading specs (02 §4.1-4.3)

final class VSpecFile {
    let rel: String; let root: JNode; let src: SpecSource
    init(rel: String, root: JNode, src: SpecSource) { self.rel = rel; self.root = root; self.src = src }
}

/// files.read -> JSONSerialization check (original bytes) -> pretty when shown pretty -> JReader. nil unless an object.
func vReadJSON(_ files: VFiles, rel: String) -> JNode? {
    guard var d = files.read(rel, limit: 8 << 20) else { return nil }
    guard (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] != nil else { return nil }
    if showsPretty(d) { d = Data(prettyJSON(d).utf8) }
    guard let n = JReader.parse(d), n.k == .obj else { return nil }
    return n
}

/// One element of a merged section and the spec it came from.
struct VEl { let name: String; let n: JNode; let f: VSpecFile }
struct VRepoEl { let name: String; let n: JNode; let f: VSpecFile; var methods: [(n: JNode, f: VSpecFile)] }
struct VUnitBlock { let target: String; let n: JNode; let f: VSpecFile; var cases: [(name: String, n: JNode, f: VSpecFile)] }

/// The merged sections the model uses (02 §4.3).
struct VMerged {
    var vmMethods: [VEl] = []
    var handlers: [VEl] = []
    var useCases: [VEl] = []
    var repositories: [VRepoEl] = []
    var endpoints: [VEl] = []          // name = "VERB path"
    var bcMethods: [VEl] = []
    var conditions: [VEl] = []
    var unreached: [VEl] = []
    var units: [VUnitBlock] = []

    mutating func add(_ f: VSpecFile, problems: inout [String]) {
        let df = f.root["dataFlow"]
        func push(_ list: inout [VEl], _ e: VEl) { if !list.contains(where: { $0.name == e.name }) { list.append(e) } }
        for m in df?["viewModel"]?["methods"]?.arr ?? [] {
            let name = m.k == .str ? m.s : (m["name"]?.k == .str ? m["name"]!.s : "")
            if !name.isEmpty { push(&vmMethods, VEl(name: name, n: m, f: f)) }
        }
        for h in f.root["stateManagement"]?["eventHandlers"]?.arr ?? [] {
            if let name = h["name"]?.str, h["name"]?.k == .str, !name.isEmpty { push(&handlers, VEl(name: name, n: h, f: f)) }
        }
        for u in df?["useCases"]?.arr ?? [] {
            if let name = u["name"]?.str, u["name"]?.k == .str, !name.isEmpty { push(&useCases, VEl(name: name, n: u, f: f)) }
        }
        for r in df?["repositories"]?.arr ?? [] {
            guard let name = r["name"]?.str, r["name"]?.k == .str, !name.isEmpty else { continue }
            let ms = (r["methods"]?.arr ?? []).map { (n: $0, f: f) }
            if let i = repositories.firstIndex(where: { $0.name == name }) {
                for m in ms {
                    let mn = m.n["name"]?.str ?? ""
                    if !mn.isEmpty, !repositories[i].methods.contains(where: { $0.n["name"]?.str == mn }) { repositories[i].methods.append(m) }
                }
            } else { repositories.append(VRepoEl(name: name, n: r, f: f, methods: ms)) }
        }
        for e in df?["apiEndpoints"]?.arr ?? [] {
            guard let m = e["method"]?.str, let p = e["path"]?.str else { continue }
            push(&endpoints, VEl(name: m.uppercased() + " " + p, n: e, f: f))
        }
        let bc = f.root["branchContracts"]
        if bc?.k == .obj {
            if let ms = bc?["methods"], ms.k == .obj { for (k, v) in ms.members where !k.isEmpty { push(&bcMethods, VEl(name: k, n: v, f: f)) } }
            if let cs = bc?["conditions"], cs.k == .obj { for (k, v) in cs.members where !k.isEmpty { push(&conditions, VEl(name: k, n: v, f: f)) } }
            if let us = bc?["unreachedOps"], us.k == .obj { for (k, v) in us.members where !k.isEmpty { push(&unreached, VEl(name: k, n: v, f: f)) } }
        }
        addUnits(f, problems: &problems)
    }

    mutating func addUnits(_ f: VSpecFile, problems: inout [String]) {
        guard let uc = f.root["unitContracts"] else { return }
        let blocks: [JNode] = uc.k == .obj ? [uc] : (uc.k == .arr ? uc.vals.filter { $0.k == .obj } : [])
        for b in blocks {
            let target = (b["target"]?.k == .str ? b["target"]!.s : "").trimmingCharacters(in: .whitespaces)
            guard !target.isEmpty, let cases = b["cases"], cases.k == .arr else {
                let t = VModelText.unitUnreadable(f.rel)
                if !problems.contains(t) { problems.append(t) }
                continue
            }
            let i: Int
            if let at = units.firstIndex(where: { $0.target == target }) { i = at }
            else { units.append(VUnitBlock(target: target, n: b, f: f, cases: [])); i = units.count - 1 }
            for c in cases.vals where c.k == .obj {
                let name = (c["name"]?.k == .str ? c["name"]!.s : "").trimmingCharacters(in: .whitespaces)
                if !name.isEmpty, !units[i].cases.contains(where: { $0.name == name }) { units[i].cases.append((name, c, f)) }
            }
        }
    }
}

/// Effective platforms (02 §4.4), in vPlatforms order.
func vEffective(config: [String]?, metadata: [String]?) -> [String] {
    vPlatforms.filter { q in (config == nil || config!.contains(q)) && (metadata == nil || metadata!.contains(q)) }
}

/// The current raw JSON look (prettyJSON): two spaces, `"key": value`, empty containers on one line; 40 lines at most.
func vPretty(_ n: JNode) -> String {
    var lines: [String] = []
    func esc(_ s: String) -> String {
        var o = ""
        for u in s.unicodeScalars {
            switch u {
            case "\"": o += "\\\""
            case "\\": o += "\\\\"
            case "\n": o += "\\n"
            case "\t": o += "\\t"
            default: if u.value < 0x20 { o += String(format: "\\u%04x", u.value) } else { o.unicodeScalars.append(u) }
            }
        }
        return o
    }
    func scalar(_ n: JNode) -> String { n.k == .str ? "\"" + esc(n.s) + "\"" : n.s }
    func emit(_ n: JNode, _ indent: Int, _ prefix: String, _ comma: Bool) {
        let pad = String(repeating: " ", count: indent * 2), c = comma ? "," : ""
        switch n.k {
        case .obj:
            if n.vals.isEmpty { lines.append(pad + prefix + "{}" + c); return }
            lines.append(pad + prefix + "{")
            for (i, (k, v)) in n.members.enumerated() { emit(v, indent + 1, "\"" + esc(k) + "\": ", i < n.vals.count - 1) }
            lines.append(pad + "}" + c)
        case .arr:
            if n.vals.isEmpty { lines.append(pad + prefix + "[]" + c); return }
            lines.append(pad + prefix + "[")
            for (i, v) in n.vals.enumerated() { emit(v, indent + 1, "", i < n.vals.count - 1) }
            lines.append(pad + "]" + c)
        default: lines.append(pad + prefix + scalar(n) + c)
        }
    }
    emit(n, 0, "", false)
    if lines.count > 40 { lines = Array(lines.prefix(39)) + ["…"] }
    return lines.joined(separator: "\n")
}

// MARK: - building one screen (02 §4-§6, §8.3). Runs on VStore.queue.

/// A row while it is being built.
final class VRB {
    var key: String, kind: VRow.Kind, title: String
    var method = "", branch = 0, also: String?, caseName: String?
    var when: [(String, JNode)] = [], then: [(String, JNode)] = []
    var notes: String?
    var condMeaning: [String: String] = [:]
    var specRel = "", specLine = 0, specText = ""
    var platforms: [String] = []
    var noApp = false                       // platforms empty because none of its names is in the app (reason (a))
    var unreadable = false                  // built from an element that is not a dictionary
    var alsos: [VRB] = []
    var excluded: (by: String, reason: String)?
    var ops: [(op: String, called: Bool)] = []
    var responseOf: (method: String, branch: Int?)?
    var unitKey: VUnitKey?                  // unitCase
    var appUnit = false                     // unitCase of the app contracts spec
    var uiFile = ""                         // uiCase: the test file
    var descFile: (path: String, noSummary: Bool)?   // uiCase: the descriptionFile that could not be used (02 5.5)
    // results
    var state = VState.unmeasured
    var checks: [String: VChecks] = [:]
    var results: [String: VRowResult] = [:]
    var items = VChecks(spec: .na, test: .na, detect: .na, fresh: .na)
    var why = ""
    var at: Date?
    init(key: String, kind: VRow.Kind, title: String) { self.key = key; self.kind = kind; self.title = title }

    func finish() -> VRow {
        VRow(key: key, kind: kind, title: title, method: method, branch: branch, also: also, caseName: caseName, when: when, then: then,
             notes: notes, condMeaning: condMeaning, specRel: specRel, specLine: specLine, specText: specText, platforms: platforms,
             state: state, checks: checks, results: results, alsos: alsos.map { $0.finish() }, excluded: excluded, ops: ops,
             responseOf: responseOf, items: items, why: why, at: at, descFile: descFile)
    }
}

/// A part while it is being built.
final class VPB {
    let id: String, kind: VPart.Kind, column: Int, name: String
    var owner: String?, label: String?
    var specRel = "", specLine = 0, contractLine: Int?
    var fallback: SpecTarget?
    var missing = false, declared = true
    var rows: [VRB] = [], elsewhere: [VRB] = []
    var calls: [String] = []
    var contracted = false                  // method with branchContracts
    var cases: VUnitBlock?                  // unit cases it carries
    var apiVerb = "", apiPath = ""          // api parts: kept apart from the shown name (never split the name again)
    var text = ""                           // its prose, for the inferred lines
    var verify = VPart.Verify.unmeasured
    var unspecified: [VUnspec] = [], suppressed: [VUnspec] = [], mutants: [VMutantInfo] = []
    var impl: [String: VImpl] = [:]
    var scope = VScope(measured: false, real: [], mocked: [], appStatuses: [])
    var tests: [String: VLoc] = [:]
    init(id: String, kind: VPart.Kind, column: Int, name: String) { self.id = id; self.kind = kind; self.column = column; self.name = name }
}

/// What one platform's records and test files gave.
final class VPlat {
    var run: VRunRecord?, runKind = VRecState.Kind.missing, runPath: String?
    var mut: VMutationRecord?, mutKind = VRecState.Kind.missing
    var api = VRecState.Kind.missing
    var changed: [String] = [], mutChanged: [String] = [], apiChanged: [String] = []
    /// the run record's files, and those of them changed since (stale: the diff's paths, as the record writes them); a
    /// stale run's extent is still used when its file is one of the record's and not changed (02 6.9 step 2)
    var runFiles: Set<String> = [], runChangedFiles: Set<String> = []
    var gen = VGenFile(state: "missing", rel: nil, candidates: [], data: nil)
    var scan = VGenScan(keys: [:], starts: [:], controls: 0)
}

/// Last path component -> the files with it, in the list's order, outside the skipped folders (VBuild.skipped). The
/// lower-cased table is made when first asked for (only the generated test's second look uses it). On VStore.queue.
final class VNameIndex {
    let exact: [String: [String]]
    weak var table: PathTable?     // the disk's tracked table it was made from (compared by identity; not kept alive)
    let hadTable: Bool             // made from a table (when it is gone, the index is of no use)
    let sig: String                // the disk's untracked files, or "commit"; "" for an index kept only in its build
    let count: Int                 // the files in it
    private var lowered: [String: [String]]?
    init(_ list: [String], table: PathTable? = nil, sig: String = "") {
        self.table = table; self.hadTable = table != nil; self.sig = sig
        var m: [String: [String]] = [:]
        for rel in list {
            let u = rel.utf8
            if u.allSatisfy({ $0 < 0x80 }) {
                let cut = u.lastIndex(of: UInt8(ascii: "/"))
                if let cut, VNameIndex.inSkipped(u[u.startIndex..<cut]) { continue }
                let start = cut.map { u.index(after: $0) } ?? u.startIndex
                m[String(rel[start...]), default: []].append(rel)
            } else {
                if VBuild.skipped(rel) { continue }                 // as before, for paths outside ASCII
                m[(rel as NSString).lastPathComponent, default: []].append(rel)
            }
        }
        exact = m
        count = m.values.reduce(0) { $0 + $1.count }
    }
    var lower: [String: [String]] {
        if let l = lowered { return l }
        var m: [String: [String]] = [:]
        for (n, rels) in exact { m[n.lowercased(), default: []] += rels }
        lowered = m
        return m
    }
    /// VBuild.skipped for an ASCII path, given its folders: one of them is a skipped folder's name
    static let skipNames: [[UInt8]] = VBuild.skipDirs.map { Array($0.utf8.dropFirst().dropLast()) }
    static func inSkipped(_ dirs: Substring.UTF8View) -> Bool {
        var i = dirs.startIndex
        while i <= dirs.endIndex {
            let j = dirs[i...].firstIndex(of: UInt8(ascii: "/")) ?? dirs.endIndex
            let seg = dirs[i..<j]
            for n in skipNames where seg.count == n.count && seg.elementsEqual(n) { return true }
            if j == dirs.endIndex { break }
            i = dirs.index(after: j)
        }
        return false
    }
}

struct VGenFile { let state: String; let rel: String?; let candidates: [String]; let data: Data? }
struct VGenScan { var keys: [VRowKey: Int]; var starts: [String: Int]; var controls: Int }

extension VStore {
    /// app spec rel -> (stamp, is app contracts, is parent); per app. On `queue`.
    nonisolated(unsafe) static var specKinds: [String: [String: (FileStamp?, Bool, Bool)]] = [:]
    /// scan results: key -> (stamp, result). On `queue`.
    nonisolated(unsafe) static var genScans: [String: (String?, VGenScan, String)] = [:]   // stamp, scan, banner screen|platform
    nonisolated(unsafe) static var genOrder: [String] = []
    nonisolated(unsafe) static var unitScans: [String: (String?, [String: Int])] = [:]
    nonisolated(unsafe) static var unitOrder: [String] = []
    nonisolated(unsafe) static var uiScans: [String: (String?, [String: Any]?)] = [:]
    nonisolated(unsafe) static var uiOrder: [String] = []
    /// 11 3: one name index per tree and prefix (files.key|prefix), the last used kept; 6 at most and 300,000 files in all
    nonisolated(unsafe) static var nameIndexes: [String: VNameIndex] = [:]
    nonisolated(unsafe) static var nameOrder: [String] = []
    static func keepIndex(_ key: String, _ idx: VNameIndex) {
        nameIndexes[key] = idx                                   // a newer index of the same tree and prefix replaces the old
        nameOrder.removeAll { $0 == key }; nameOrder.append(key)
        for k in nameOrder where nameIndexes[k].map({ $0.hadTable && $0.table == nil }) ?? true { nameIndexes.removeValue(forKey: k) }
        nameOrder.removeAll { nameIndexes[$0] == nil }           // the indexes of a table no longer used
        func total() -> Int { nameOrder.reduce(0) { $0 + (nameIndexes[$1]?.count ?? 0) } }
        while nameOrder.count > 1 && (nameOrder.count > 6 || total() > 300_000) {
            nameIndexes.removeValue(forKey: nameOrder.removeFirst())
        }
    }
    nonisolated(unsafe) static var openapiTables: [String: (String?, [String: [String]])] = [:]
    nonisolated(unsafe) static var openapiOrder: [String] = []

    static func remember<T>(_ dict: inout [String: T], _ order: inout [String], _ k: String, _ v: T, max: Int) {
        dict[k] = v
        order.removeAll { $0 == k }; order.append(k)
        while order.count > max { dict.removeValue(forKey: order.removeFirst()) }
    }
}

final class VBuild {
    let p: Project, app: JApp, files: VFiles, change: VChangeRef?
    let isDisk: Bool
    var localIndexes: [String: VNameIndex] = [:]          // 11 3: this build's name indexes, by prefix
    var failNotes: [String] = []                          // 02 8.4.1: git calls outside the tree that failed
    var gitFailure: String?                               // 02 8.4.1: set by make when a git call failed (with or without a model)
    var problems: [String] = []
    var deps: [(path: String, stamp: String?)] = []
    private var depSeen = Set<String>()
    var specsRead = 0, scanned = 0
    private var mdTexts: [String: [String: String]] = [:]
    let started = Date()

    // the screen
    var screen = "", recordScreen = "", specRel = ""
    var subRels: [String] = []
    var specFiles: [VSpecFile] = []          // the specs merged (subs, or the one spec)
    var top: VSpecFile!                      // parent or the one spec (metadata)
    var appSpecs: [VSpecFile] = []
    var merged = VMerged(), appMerged = VMerged()
    var E: [String] = [], A: [String] = []
    var sameName = false
    var parts: [VPB] = []
    var byId: [String: VPB] = [:]
    var located: VLocated?
    var plats: [String: VPlat] = [:]
    var appPlats: [String: VPlat] = [:]
    var edges: [VEdge] = []
    var unitCache: [String: ([String], [(String, [String: Int])])] = [:]
    var shelvesRead: [String: VResultShelf] = [:]      // result folders read by this build (each once; 02 2.5)

    init(p: Project, app: JApp, files: VFiles, change: VChangeRef?) {
        self.p = p; self.app = app; self.files = files; self.change = change
        isDisk = files is VDiskFiles
    }

    func problem(_ s: String) { if !problems.contains(s) { problems.append(s) } }
    func dep(_ rel: String) {
        guard deps.count < 6000, depSeen.insert("t" + rel).inserted else { return }
        let st = files.stampAt(rel)                       // a path only when the stamp is a file's stat (8.4)
        if let path = st.path { deps.append((path, st.stamp)) }
    }
    func depAbs(_ path: String) {
        guard deps.count < 6000, depSeen.insert("a" + path).inserted else { return }
        deps.append((path, vStampText(fileStamp(path))))
    }
    /// an untracked folder with the stamp taken before its contents were listed (02 5.6): not stat'ed again here
    func depTaken(_ rel: String, path: String, stamp: String?) {
        guard deps.count < 6000, depSeen.insert("t" + rel).inserted else { return }
        deps.append((path, stamp))
    }

    func readSpec(_ rel: String) -> VSpecFile? {
        dep(rel)
        guard let root = vReadJSON(files, rel: rel) else { return nil }
        specsRead += 1
        let tr = rel.hasSuffix(".spec.json") ? String(rel.dropLast(".spec.json".count)) + ".texts.yaml" : rel + ".texts.yaml"
        dep(tr)
        let texts = files.read(tr, limit: 8 << 20).map { parseTextsYAML(String(decoding: $0, as: UTF8.self)) } ?? [:]
        return VSpecFile(rel: rel, root: root, src: SpecSource(p: p, rel: rel, root: root, texts: texts))
    }

    /// 02 §4.2 vText.
    func vText(_ f: VSpecFile, _ n: JNode?) -> String? {
        guard let n, n.present else { return nil }
        if n.k == .obj, let md = n["md"], md.k == .str, let hash = md.s.firstIndex(of: "#") {
            let path = String(md.s[..<hash]), key = String(md.s[md.s.index(after: hash)...])
            let dir = (f.rel as NSString).deletingLastPathComponent
            let rel = normalizedRel(dir.isEmpty ? path : dir + "/" + path)
            if mdTexts[rel] == nil {
                dep(rel)
                mdTexts[rel] = files.read(rel, limit: 8 << 20).map { parseTextsYAML(String(decoding: $0, as: UTF8.self)) } ?? [:]
            }
            return mdTexts[rel]?[key] ?? VModelText.textsMissing(path, key)
        }
        return f.src.prose(n)?.0
    }

    // MARK: candidates (4.1 step 6): which of the app's specs are app contracts / parent specs (from disk)
    func candidates() -> (app: [String], parent: [String]) {
        let k = p.id + "|" + app.dir
        var table = VStore.specKinds[k] ?? [:]
        var a: [String] = [], par: [String] = []
        var next: [String: (FileStamp?, Bool, Bool)] = [:]
        for s in app.specs {
            let rel = app.specPath(s), abs = p.top + "/" + rel
            let st = fileStamp(abs)
            var e = table[rel]
            if e == nil || e!.0 != st {
                let head = readHead(abs, 4096).map { String(decoding: $0, as: UTF8.self) } ?? ""
                e = (st, head.contains("\"app_contracts_spec\""), head.contains("\"screen_parent_spec\""))
            }
            next[rel] = e
            if e!.1 { a.append(rel) }
            if e!.2 { par.append(rel) }
        }
        table = next
        VStore.specKinds[k] = table
        return (a.sorted(), par.sorted())
    }

    /// 4.1 step 4.
    func resolveSubs(_ parent: VSpecFile, report: Bool) -> [String] {
        let pdir = (parent.rel as NSString).deletingLastPathComponent
        var out: [String] = []
        for s in parent.root["subSpecs"]?.arr ?? [] {
            guard let file = s["file"], file.k == .str else { continue }
            let c1 = normalizedRel(pdir.isEmpty ? file.s : pdir + "/" + file.s), c2 = normalizedRel(app.specDir + "/" + file.s)
            if report { dep(c1) }
            if files.exists(c1) { out.append(c1) }
            else if files.exists(c2) { out.append(c2) }
            else if report { problem(VModelText.subMissing(file.s)) }
            if out.count >= 64 { break }
        }
        return out
    }

    /// 4.1: decide the screen and read its specs. false: not a screen.
    func decideScreen(_ given: String) -> Bool {
        let rel0 = app.specPath(given)
        guard let f0 = readSpec(rel0) else { return false }
        let type = f0.root["type"]?.str ?? ""
        if type == "app_contracts_spec" || type == "component_spec" || rel0.hasSuffix(".component.json") { return false }
        let cand = candidates()
        var parent: VSpecFile?
        if type == "screen_parent_spec" { parent = f0 }
        else if type == "screen_sub_spec" {
            func isParent(_ rel: String) -> VSpecFile? {
                guard files.exists(rel), let f = readSpec(rel), f.root["type"]?.str == "screen_parent_spec",
                      resolveSubs(f, report: false).contains(rel0) else { return nil }
                return f
            }
            if let v = f0.root["metadata"]?["parentSpec"], v.k == .str {
                let dir = (rel0 as NSString).deletingLastPathComponent
                let up = (dir as NSString).deletingLastPathComponent
                let names = v.s.hasSuffix(".spec.json") ? [v.s] : [v.s, v.s + ".spec.json"]
                outer: for base in [dir, up, app.specDir] {
                    for nm in names {
                        let rel = normalizedRel(base.isEmpty ? nm : base + "/" + nm)
                        if let f = isParent(rel) { parent = f; break outer }
                    }
                }
            }
            if parent == nil { for rel in cand.parent { if let f = isParent(rel) { parent = f; break } } }
            if parent == nil { problem(VModelText.parentMissing(rel0)) }
        }
        if let parent {
            top = parent
            specRel = parent.rel
            subRels = resolveSubs(parent, report: true)
            for r in subRels {
                if let f = readSpec(r) { specFiles.append(f) } else { problem(VModelText.subUnreadable(r)) }
            }
        } else {
            top = f0; specRel = rel0; specFiles = [f0]
        }
        let base = (specRel as NSString).lastPathComponent
        recordScreen = base.hasSuffix(".spec.json") ? String(base.dropLast(".spec.json".count)) : base
        let specsDir = app.specDir + "/"
        screen = specRel.hasPrefix(specsDir) && specRel.hasSuffix(".spec.json") ? String(specRel.dropFirst(specsDir.count).dropLast(".spec.json".count)) : given
        let same = app.specs.filter { ($0 as NSString).lastPathComponent == recordScreen }.map { app.specPath($0) }.sorted()
        if same.count > 1 { sameName = true; problem(VModelText.sameName(same)) }
        for f in specFiles { merged.add(f, problems: &problems) }
        for rel in cand.app {
            if let f = readSpec(rel), f.root["type"]?.str == "app_contracts_spec" { appSpecs.append(f); appMerged.addUnits(f, problems: &problems) }
        }
        dep("jui.config.json")
        if !app.dir.isEmpty { dep(app.dir + "/jui.config.json") }
        let meta = top.root["metadata"]?["platforms"]
        let metaList: [String]? = (meta?.k == .arr && !(meta!.vals.isEmpty)) ? meta!.vals.compactMap { $0.k == .str ? $0.s : nil } : nil
        E = vEffective(config: app.platformNames, metadata: metaList)
        A = vPlatforms.filter { app.platformNames == nil || app.platformNames!.contains($0) }
        return true
    }
}

extension VBuild {
    static let alsoRE = try! NSRegularExpression(pattern: "\\A[1-5][0-9]{2}\\z")
    static func isStatus3(_ s: String) -> Bool { alsoRE.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil }
    static func isRange(_ s: String) -> Bool {
        let u = Array(s.utf8)
        return u.count == 3 && u[0] >= 0x31 && u[0] <= 0x35 && (u[1] == 0x58 || u[1] == 0x78) && (u[2] == 0x58 || u[2] == 0x78)
    }

    func addPart(_ x: VPB) -> Bool {
        let id = x.id
        if byId[id] != nil { return false }
        let limit = x.column == 1 ? 1000 : 400
        if parts.filter({ $0.column == x.column }).count >= limit {
            problem(VModelText.tooManyParts(VModelText.columnNames[x.column], limit)); return false
        }
        parts.append(x); byId[id] = x
        return true
    }
    static func pid(_ s: String) -> String { s.replacingOccurrences(of: " ", with: "_") }

    /// The row's platforms (4.4) and reason (a) when empty.
    func rowPlatforms(_ n: JNode?, within base: [String]) -> ([String], Bool) {
        guard let pl = n?["platforms"], pl.k == .arr, !pl.vals.isEmpty else { return (base, false) }
        let names = pl.vals.compactMap { $0.k == .str ? $0.s : nil }
        let out = base.filter { names.contains($0) }
        return (out, out.isEmpty && !names.contains(where: { A.contains($0) }))
    }

    /// 4.5-4.7 and 5.5's rows (the UI test cases are added by the test step).
    func buildParts() {
        let meta = top.root["metadata"]
        // column 0: the screen
        let lfNode = meta?["layoutFile"]
        let lf = lfNode?.k == .str ? lfNode!.s : nil
        let sc = VPB(id: "screen", kind: .screen, column: 0, name: lf.map { $0.hasSuffix(".json") ? $0 : $0 + ".json" } ?? VModelText.noLayout)
        sc.specRel = specRel
        sc.specLine = lfNode?.line ?? meta?.line ?? 1
        if let dn = meta?["displayName"], dn.k == .str, !dn.s.isEmpty { sc.label = dn.s }
        if lf != nil {
            let lrel = app.layoutsDir + "/" + sc.name
            dep(lrel)
            sc.missing = !files.exists(lrel)
            sc.fallback = sc.missing ? nil : .file(lrel, 0)
        }
        _ = addPart(sc)
        // column 1: methods
        let metaName = meta?["name"]?.k == .str ? meta!["name"]!.s : ""
        let owner = (metaName.isEmpty ? vPascal(recordScreen) : metaName) + "ViewModel"
        var methodNames = merged.vmMethods.map { $0.name }
        for m in merged.bcMethods where !methodNames.contains(m.name) { methodNames.append(m.name) }
        for name in methodNames {
            let x = VPB(id: VBuild.pid("vm:" + name), kind: .method, column: 1, name: name)
            x.owner = owner
            x.fallback = .binding(name)
            let decl = merged.vmMethods.first { $0.name == name }
            let handler = merged.handlers.first { $0.name == name }
            let contract = merged.bcMethods.first { $0.name == name }
            let declEl = decl ?? handler
            if let c = contract {
                x.contracted = true
                x.specRel = c.f.rel; x.contractLine = c.n.line
                x.specLine = (declEl != nil && declEl!.f.rel == c.f.rel) ? declEl!.n.line : 0
            } else if let d = declEl { x.specRel = d.f.rel; x.specLine = d.n.line }
            if let d = decl { x.label = d.n.k == .obj ? vText(d.f, d.n["description"]) : nil }
            else if let h = handler { x.label = vText(h.f, h.n["description"]) }
            var text = x.label ?? ""
            if decl == nil, let h = handler, let nt = vText(h.f, h.n["notes"]) { text += " " + nt }
            x.text = text
            _ = addPart(x)
        }
        // column 2: use cases, helper classes; column 3: repositories
        let ucNames = Set(merged.useCases.map { $0.name }), repoNames = Set(merged.repositories.map { $0.name })
        func carry(_ x: VPB, _ declRel: String, _ declLine: Int) {
            if let b = merged.units.first(where: { $0.target == x.name }) {
                x.cases = b; x.specRel = b.f.rel; x.contractLine = b.n.line
                x.specLine = declRel == b.f.rel ? declLine : 0
            } else { x.specRel = declRel; x.specLine = declLine }
        }
        for u in merged.useCases {
            let x = VPB(id: VBuild.pid("uc:" + u.name), kind: .useCase, column: 2, name: u.name)
            x.label = vText(u.f, u.n["description"]); x.fallback = .symbol(u.name)
            carry(x, u.f.rel, u.n.line)
            _ = addPart(x)
        }
        for b in merged.units where !ucNames.contains(b.target) && !repoNames.contains(b.target) {
            let x = VPB(id: VBuild.pid("helper:" + b.target), kind: .helper, column: 2, name: b.target)
            x.fallback = .symbol(b.target); x.cases = b; x.specRel = b.f.rel; x.specLine = 0; x.contractLine = b.n.line
            _ = addPart(x)
        }
        for r in merged.repositories {
            let x = VPB(id: VBuild.pid("repo:" + r.name), kind: .repository, column: 3, name: r.name)
            x.label = vText(r.f, r.n["description"]); x.fallback = .symbol(r.name)
            carry(x, r.f.rel, r.n.line)
            _ = addPart(x)
        }
        // column 4: endpoints of repository, then use case, methods
        for (verb, path, n, f) in endpointsInOrder() {
            let id = VBuild.pid("api:" + verb + ":" + path)
            if byId[id] != nil { continue }
            let x = VPB(id: id, kind: .api, column: 4, name: verb + " " + path)
            x.apiVerb = verb; x.apiPath = path
            x.specRel = f.rel; x.specLine = n.line; x.fallback = .api(verb, path)
            if let e = merged.endpoints.first(where: { el in
                (el.n["method"]?.str ?? "").uppercased() == verb && normApiPath(el.n["path"]?.str ?? "") == normApiPath(path) }) {
                x.label = vText(e.f, e.n["notes"]) ?? vText(e.f, e.n["description"])
            }
            _ = addPart(x)
        }
        // column 5: app-wide classes
        for b in appMerged.units {
            let x = VPB(id: VBuild.pid("app:" + b.target), kind: .appWide, column: 5, name: b.target)
            x.fallback = .symbol(b.target); x.cases = b; x.specRel = b.f.rel; x.specLine = 0; x.contractLine = b.n.line
            _ = addPart(x)
        }
        buildBranchRows()
        buildUnitRows()
    }

    /// (VERB, path, method node, spec) of every endpoint a repository, then a use case, method names.
    func endpointsInOrder() -> [(String, String, JNode, VSpecFile)] {
        var out: [(String, String, JNode, VSpecFile)] = []
        func take(_ m: JNode, _ f: VSpecFile) {
            var list: [String] = []
            if let e = m["endpoint"], e.k == .str { list.append(e.s) }
            for e in m["endpoints"]?.arr ?? [] where e.k == .str { list.append(e.s) }
            for e in list {
                let t = e.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let sp = t.firstIndex(where: { $0.isWhitespace }) else { continue }
                let verb = String(t[..<sp]).uppercased(), path = t[sp...].trimmingCharacters(in: .whitespaces)
                if verb.isEmpty || path.isEmpty { continue }
                out.append((verb, path, m, f))
            }
        }
        for r in merged.repositories { for m in r.methods { take(m.n, m.f) } }
        for u in merged.useCases { for m in u.n["methods"]?.arr ?? [] { take(m, u.f) } }
        return out
    }

    /// 4.7 parts 1 and 2.
    func buildBranchRows() {
        for c in merged.bcMethods {
            guard let x = byId[VBuild.pid("vm:" + c.name)] else { continue }
            var branches = c.n["branches"]?.arr ?? []
            if branches.count > 2000 { branches = Array(branches.prefix(2000)); problem(VModelText.tooManyRows(c.name)) }
            var rows: [VRB] = []
            for (i, e) in branches.enumerated() {
                let n = i + 1
                let r: VRB
                if e.k != .obj {
                    r = VRB(key: "n\(n)", kind: .note, title: "\(n)"); r.notes = VModelText.noteUnreadable; r.unreadable = true
                } else if e["note"] != nil {
                    r = VRB(key: "n\(n)", kind: .note, title: "\(n)"); r.notes = vText(c.f, e["note"])
                } else {
                    r = VRB(key: "b\(n)", kind: .branch, title: "\(n)")
                    if let w = e["when"], w.k == .obj { r.when = w.members }
                    if let t = e["then"], t.k == .obj { r.then = t.members }
                    r.notes = vText(c.f, e["notes"])
                    (r.platforms, r.noApp) = rowPlatforms(e, within: E)
                    var seen = Set<String>()
                    if let al = e["alsoStatuses"], al.k == .obj {
                        for (k, v) in al.members where k.hasPrefix("api.") {
                            for s in v.arr where s.k == .str && VBuild.isStatus3(s.s) && seen.insert(s.s).inserted {
                                let a = VRB(key: "b\(n)+\(s.s)", kind: .branch, title: s.s)
                                a.also = s.s; a.method = c.name; a.branch = n
                                a.platforms = r.platforms; a.noApp = r.noApp
                                a.specRel = c.f.rel; a.specLine = e.line
                                r.alsos.append(a)
                            }
                        }
                    }
                    r.ops = rowOps(r.when, r.then)
                    if let cond = r.when.first(where: { $0.0 == "cond" })?.1, cond.k == .str {
                        let name = cond.s.hasPrefix("!") ? String(cond.s.dropFirst()) : cond.s
                        if let cd = merged.conditions.first(where: { $0.name == name }), let m = vText(cd.f, cd.n["meaning"]) { r.condMeaning[name] = m }
                    }
                    r.specText = vPretty(e)
                }
                r.method = c.name; r.branch = n
                r.specRel = c.f.rel; r.specLine = e.line
                if r.specText.isEmpty, e.k == .obj { r.specText = vPretty(e) }
                rows.append(r)
            }
            // excludedOutcomes
            if let ex = c.n["excludedOutcomes"], ex.k == .obj {
                for (opKey, sts) in ex.members where sts.k == .obj {
                    let op = opKey.hasPrefix("api.") ? String(opKey.dropFirst(4)) : opKey
                    for (status, item) in sts.members {
                        let r = VRB(key: "x:\(op):\(status)", kind: .excluded, title: status)
                        let by = item["by"]?.k == .str ? item["by"]!.s : ""
                        r.excluded = (by, vText(c.f, item["reason"]) ?? "")
                        r.method = c.name
                        (r.platforms, r.noApp) = rowPlatforms(item, within: E)
                        r.specRel = c.f.rel; r.specLine = item.line; r.specText = vPretty(item)
                        r.state = .excluded
                        r.why = by == "unit" ? VModelText.byUnit : VModelText.excludedOutcomes
                        if by == "unit" { x.elsewhere.append(r) } else { rows.append(r) }
                    }
                }
            }
            x.rows = rows
        }
    }

    /// The operations a row says it calls or does not call (02 §4.7.1 ops).
    func rowOps(_ when: [(String, JNode)], _ then: [(String, JNode)]) -> [(op: String, called: Bool)] {
        var out: [(op: String, called: Bool)] = []
        func add(_ op: String, _ called: Bool) { if !out.contains(where: { $0.op == op }) { out.append((op, called)) } }
        func opOf(_ k: String) -> String? {
            guard k.hasPrefix("api.") else { return nil }
            var s = String(k.dropFirst(4))
            if s.hasSuffix(".request") { s = String(s.dropLast(".request".count)) }
            return s.isEmpty ? nil : s
        }
        let thenKeys = Set(then.map { $0.0 })
        if thenKeys.contains("api") {
            for (k, _) in when { if let op = opOf(k) { add(op, false) } }
            return out
        }
        for (k, _) in when {
            guard let op = opOf(k), !k.hasSuffix(".request") else { continue }
            if !thenKeys.contains("api." + op) && !thenKeys.contains("api." + op + ".request") { add(op, true) }
        }
        for (k, v) in then {
            guard let op = opOf(k) else { continue }
            if k.hasSuffix(".request") { add(op, true) }
            else if v.k == .str && v.s == "called" { add(op, true) }
            else { add(op, false) }
        }
        return out
    }

    /// 4.7 part 5: unit test cases.
    func buildUnitRows() {
        for x in parts {
            guard let b = x.cases else { continue }
            let isApp = x.kind == .appWide
            x.rows = b.cases.map { c in
                let r = VRB(key: "c:" + c.name, kind: .unitCase, title: c.name)
                r.method = b.target; r.caseName = c.name
                r.notes = vText(c.f, c.n["intent"])
                (r.platforms, r.noApp) = rowPlatforms(c.n, within: isApp ? A : E)
                r.specRel = c.f.rel; r.specLine = c.n.line; r.specText = vPretty(c.n)
                r.unitKey = VUnitKey(target: b.target, name: c.name); r.appUnit = isApp
                return r
            }
        }
    }
}

// MARK: - test files (02 §5)

enum VScanRE {
    static func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: "\\A(?:" + p + ")\\z") }
    static let webDescribe = re("describe\\((\".*\"), \\(\\) => \\{")
    static let webIt = re("[ ]{2}it\\((\".*\"), async \\(\\) => \\{")
    static let android = re("[ ]{2}@Test fun `(([A-Za-z_][A-Za-z0-9_]*) branch ([1-9][0-9]*)(?: also ([1-5][0-9]{2}))?( control)?)`\\(\\) \\{")
    static let ios = re("[ ]{2}@MainActor func (test_([A-Za-z_][A-Za-z0-9_]*?)_branch_([1-9][0-9]*)(?:_also_([1-5][0-9]{2}))?(_control)?)\\(\\) \\{")
    static let section = re("[ ]{2}// ===== (.+) =====")
    static let unitIOS = try! NSRegularExpression(pattern: "^\\s*(?:@[A-Za-z]+(?:\\([^)]*\\))?\\s+)*((?:(?:public|internal|open|final|override|nonisolated|private|fileprivate|static|class)\\s+)*)func\\s+(test[A-Za-z0-9_]*)\\s*\\(\\s*\\)")
    static let unitAndroidTest = try! NSRegularExpression(pattern: "(^|\\s)@Test\\b")
    static let unitAndroidFun = try! NSRegularExpression(pattern: "\\bfun\\s+(?:<[^>{}()]*>\\s*)?(?:`([^`]+)`|([A-Za-z_][A-Za-z0-9_]*))\\s*\\(")
    static let unitWeb = try! NSRegularExpression(pattern: "(?<![.\\w$])(?:it|test)(?:\\s*\\.\\s*[A-Za-z_$][\\w$]*)*\\s*\\(\\s*([\"'\\x60])")
}

/// Lines of a file split on "\n" with a trailing "\r" dropped; only lines starting with one of the prefixes become strings.
func vLines(_ data: Data, prefixes: [[UInt8]], _ body: (Int, String) -> Void) {
    data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
        let b = raw.bindMemory(to: UInt8.self)
        var start = 0, lineNo = 1
        func line(_ end: Int) {
            var e = end
            if e > start, b[e - 1] == 0x0D { e -= 1 }
            let len = e - start
            for pf in prefixes where len >= pf.count {
                var ok = true
                for k in 0..<pf.count where b[start + k] != pf[k] { ok = false; break }
                if ok {
                    let text = String(decoding: UnsafeBufferPointer(rebasing: b[start..<e]), as: UTF8.self)
                    // 01 3.3: a line over 4,096 characters is no test line (the title pattern is quadratic on it)
                    if len > VStore.maxNameLength, text.unicodeScalars.count > VStore.maxNameLength { break }
                    body(lineNo, text); break
                }
            }
        }
        for i in 0..<b.count where b[i] == 0x0A { line(i); start = i + 1; lineNo += 1 }
        if start < b.count { line(b.count) }
    }
}

func vScanGenerated(_ data: Data, platform: String, recordScreen: String) -> VGenScan {
    var out = VGenScan(keys: [:], starts: [:], controls: 0)
    func put(_ k: VRowKey, _ l: Int) { if out.keys[k] == nil { out.keys[k] = l } }
    switch platform {
    case "web":
        var current: String?
        vLines(data, prefixes: [Array("describe(\"".utf8), Array("  it(\"".utf8)]) { l, s in
            if s.hasPrefix("describe(") {
                guard let g = VStore.fullMatch(VScanRE.webDescribe, s), let lit = g[1],
                      let n = JReader.parse(Data(lit.utf8)), n.k == .str else { current = nil; return }
                let pre = recordScreen + "."
                if n.s.hasPrefix(pre) { let m = String(n.s.dropFirst(pre.count)); current = m; if out.starts[m] == nil { out.starts[m] = l } }
                else { current = nil }
            } else {
                guard let g = VStore.fullMatch(VScanRE.webIt, s), let lit = g[1], let n = JReader.parse(Data(lit.utf8)), n.k == .str,
                      let t = VStore.parseWebTitle(n.s) else { return }
                if t.control { out.controls += 1; return }
                if let m = current { put(VRowKey(method: m, branch: t.branch, also: t.also), l) }
            }
        }
    default:
        let re = platform == "android" ? VScanRE.android : VScanRE.ios
        let test = platform == "android" ? Array("  @Test fun `".utf8) : Array("  @".utf8)
        vLines(data, prefixes: [Array("  // ===== ".utf8), test]) { l, s in
            if s.hasPrefix("  // ===== ") {
                if let g = VStore.fullMatch(VScanRE.section, s), let m = g[1], out.starts[m] == nil { out.starts[m] = l }
                return
            }
            guard let g = VStore.fullMatch(re, s), let name = g[1], let r = VStore.parseTestName(platform: platform, name: name) else { return }
            if r.control { out.controls += 1; return }
            put(r.key, l)
        }
    }
    return out
}

func vScanUnit(_ data: Data, platform: String) -> [String: Int] {
    var out: [String: Int] = [:]
    func put(_ n: String, _ l: Int) { let t = n.trimmingCharacters(in: .whitespaces); if !t.isEmpty, out[t] == nil { out[t] = l } }
    let lines = String(decoding: data, as: UTF8.self).components(separatedBy: "\n").map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
    func isComment(_ s: String) -> Bool { s.drop(while: { $0 == " " || $0 == "\t" }).hasPrefix("//") }
    for (i, s) in lines.enumerated() where !isComment(s) {
        let ns = s as NSString, all = NSRange(location: 0, length: ns.length)
        switch platform {
        case "ios":
            guard let m = VScanRE.unitIOS.firstMatch(in: s, range: all) else { continue }
            let mods = ns.substring(with: m.range(at: 1))
            if mods.split(whereSeparator: { $0.isWhitespace }).contains(where: { ["private", "fileprivate", "static", "class"].contains(String($0)) }) { continue }
            let name = ns.substring(with: m.range(at: 2))
            put(name.hasPrefix("test_") ? String(name.dropFirst(5)) : name, i + 1)
        case "android":
            guard VScanRE.unitAndroidTest.firstMatch(in: s, range: all) != nil else { continue }
            var seen = 0
            for j in i..<lines.count {
                if seen >= 4 { break }
                if j > i && isComment(lines[j]) { continue }
                seen += 1
                let t = lines[j], tn = t as NSString
                guard let m = VScanRE.unitAndroidFun.firstMatch(in: t, range: NSRange(location: 0, length: tn.length)) else { continue }
                let r1 = m.range(at: 1), r2 = m.range(at: 2)
                let name = r1.location != NSNotFound ? tn.substring(with: r1) : tn.substring(with: r2)
                if !name.contains(where: { $0.isWhitespace }) { put(name, j + 1) }
                break
            }
        default:
            for m in VScanRE.unitWeb.matches(in: s, range: all) {
                let q = ns.substring(with: m.range(at: 1))
                let u = Array(s.utf16)
                var k = m.range.location + m.range.length
                var buf: [UInt16] = []
                var closed = false
                while k < u.count {
                    let c = u[k]
                    if c == 0x5C, k + 1 < u.count { buf.append(c); buf.append(u[k + 1]); k += 2; continue }
                    if String(utf16CodeUnits: [c], count: 1) == q { closed = true; break }
                    buf.append(c); k += 1
                }
                guard closed else { continue }
                var body = String(utf16CodeUnits: buf, count: buf.count)
                if q == "`" && body.contains("${") { continue }
                body = body.replacingOccurrences(of: "\\'", with: "'").replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\")
                put(body, i + 1)
            }
        }
    }
    return out
}

extension VBuild {
    static let skipDirs = ["/node_modules/", "/build/", "/.build/", "/DerivedData/", "/Pods/"]
    static func skipped(_ rel: String) -> Bool { let s = "/" + rel; return skipDirs.contains { s.contains($0) } }
    func scopeList(_ root: String?) -> [String] {
        let r = root ?? app.dir
        return files.list(under: r.isEmpty ? "" : r + "/")
    }
    /// The names of the files under a root, outside the skipped folders (11 3): made once per build and root. Kept in
    /// the store across builds only where the list can be told apart: the disk (its tracked table, by identity, and
    /// its untracked files) and a commit of the top repository. Other trees (a working tree, a submodule's commit with
    /// the disk around it) list live files under a key that does not change, so they are made again in every build.
    func nameIndex(_ root: String?) -> VNameIndex {
        let r = root ?? app.dir
        let prefix = r.isEmpty ? "" : r + "/"
        if let hit = localIndexes[prefix] { return hit }
        var mark: (table: PathTable?, sig: String)?
        if let d = files as? VDiskFiles {
            mark = (d.table, d.untrackedSig)
        } else if let t = files as? VTree, case .commit = t.source, t.repo.isEmpty {
            mark = (nil, "commit")
        }
        let key = files.key + "|" + prefix
        if let mark, let hit = VStore.nameIndexes[key], hit.table === mark.table, hit.sig == mark.sig {
            VStore.keepIndex(key, hit)
            localIndexes[prefix] = hit
            return hit
        }
        let tree = files as? VTree
        let failed = tree?.cache.failureCount ?? 0
        let idx = VNameIndex(files.list(under: prefix), table: mark?.table, sig: mark?.sig ?? "")
        // a list git failed to give (a time-out, a failed start) is used in this build only, and read again in the next
        if mark != nil && (tree?.cache.failureCount ?? 0) == failed { VStore.keepIndex(key, idx) }
        localIndexes[prefix] = idx
        return idx
    }
    func recordedRels(_ run: VRunRecord?, role: String) -> [String] {
        guard let run, let located else { return [] }
        return run.files.filter { $0.role == role }.compactMap { VStore.rel(of: $0.path, located: located) }
    }

    /// 5.2 and 5.3 for one platform.
    func findGenerated(_ q: String, recorded: [String]) -> (VGenFile, VGenScan) {
        let name = q == "web" ? recordScreen + ".branches.test.ts" : vPascal(recordScreen) + "BranchesTest" + (q == "android" ? ".kt" : ".swift")
        let root: String? = q == "web" ? app.web : (q == "android" ? app.android : app.ios)
        let idx = nameIndex(root)
        var cands = idx.exact[name] ?? []
        if cands.isEmpty { cands = idx.lower[name.lowercased()] ?? [] }
        for r in recorded where !cands.contains(r) && files.exists(r) { cands.append(r) }
        cands = Array(cands.sorted().prefix(8))
        var good: [(String, VGenScan)] = [], unreadable = false
        for rel in cands {
            dep(rel)
            guard files.exists(rel) else { continue }
            let key = files.key + "|" + rel + "|" + q + "|" + recordScreen
            let st = files.stamp(rel)
            if let hit = VStore.genScans[key], hit.0 == st {
                VStore.remember(&VStore.genScans, &VStore.genOrder, key, hit, max: 240)
                if hit.2 == "ok" { good.append((rel, hit.1)) } else if hit.2 == "unreadable" { unreadable = true }
                continue
            }
            let failed = failureCount
            guard let d = files.read(rel, limit: 8 << 20) else {
                unreadable = true
                // a read git failed in is not kept (02 8.4.1): the next build asks again
                if failureCount == failed {
                    VStore.remember(&VStore.genScans, &VStore.genOrder, key, (st, VGenScan(keys: [:], starts: [:], controls: 0), "unreadable"), max: 240)
                }
                continue
            }
            scanned += 1
            let ok = bannerMatches(d, platform: q)
            let scan = ok ? vScanGenerated(d, platform: q, recordScreen: recordScreen) : VGenScan(keys: [:], starts: [:], controls: 0)
            VStore.remember(&VStore.genScans, &VStore.genOrder, key, (st, scan, ok ? "ok" : "other"), max: 240)
            if ok { good.append((rel, scan)) }
        }
        let empty = VGenScan(keys: [:], starts: [:], controls: 0)
        if good.count == 1 { return (VGenFile(state: "found", rel: good[0].0, candidates: cands, data: nil), good[0].1) }
        if good.isEmpty { return (VGenFile(state: unreadable ? "unreadable" : "missing", rel: nil, candidates: cands, data: nil), empty) }
        let inRec = good.filter { recorded.contains($0.0) }
        if inRec.count == 1 { return (VGenFile(state: "found", rel: inRec[0].0, candidates: cands, data: nil), inRec[0].1) }
        problem(VModelText.genAmbiguous(q, good.map { $0.0 }))
        return (VGenFile(state: "ambiguous", rel: nil, candidates: good.map { $0.0 }, data: nil), empty)
    }

    func bannerMatches(_ d: Data, platform: String) -> Bool {
        let head = String(String(decoding: d.prefix(2048), as: UTF8.self).prefix(400))
        let mark = "@generated by `jsonui-test generate branch-tests"
        guard let r = head.range(of: mark) else { return false }
        let rest = head[r.upperBound...]
        guard let first = rest.first, first.isWhitespace else { return false }
        let upto = rest.prefix(while: { $0 != "`" })
        let words = upto.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard words.first == recordScreen else { return false }
        var pl = "web"
        if let i = words.firstIndex(of: "--platform"), i + 1 < words.count { pl = words[i + 1] }
        return pl == platform
    }

    /// 5.4 for one target and platform: (result, file of the case, its line, first name-rule file).
    func unitFiles(target: String, platform q: String, recorded: [String]) -> [String] {
        let names: [String]
        switch q {
        case "ios": names = ["\(target)ContractTests.swift", "\(target)ContractTest.swift", "\(target)Tests.swift", "\(target)Test.swift"]
        case "android": names = ["\(target)ContractTest.kt", "\(target)ContractTests.kt", "\(target)Test.kt", "\(target)Tests.kt"]
        default: names = ["\(target).contract.test.ts", "\(target).test.ts", "\(target).contract.test.tsx", "\(target).test.tsx"]
        }
        var dirs: [String?] = app.unitTestDirs[q] ?? []
        if dirs.isEmpty { dirs = [q == "web" ? app.web : (q == "android" ? app.android : app.ios)] }
        var a: [String] = []
        for d in dirs {
            let idx = nameIndex(d)
            var m: [String] = []
            for n in names { m += idx.exact[n] ?? [] }
            for rel in m.sorted() where !a.contains(rel) { a.append(rel) }   // as before: each folder's files in order, once
        }
        let exts = q == "ios" ? [".swift"] : (q == "android" ? [".kt"] : [".ts", ".tsx"])
        var out = a
        for r in recorded where exts.contains(where: { r.hasSuffix($0) }) && !out.contains(r) && files.exists(r) { out.append(r) }
        return Array(out.prefix(16))
    }

    func scanUnitFile(_ rel: String, platform: String) -> [String: Int]? {
        dep(rel)
        let key = files.key + "|" + rel + "|" + platform
        let st = files.stamp(rel)
        if let hit = VStore.unitScans[key], hit.0 == st { VStore.remember(&VStore.unitScans, &VStore.unitOrder, key, hit, max: 512); return hit.1 }
        guard let d = files.read(rel, limit: 2 << 20) else { return nil }
        scanned += 1
        let r = vScanUnit(d, platform: platform)
        VStore.remember(&VStore.unitScans, &VStore.unitOrder, key, (st, r), max: 512)
        return r
    }
}

// MARK: - records and the checks (02 §6.1-6.6)

extension VBuild {
    func diffText(_ d: [VInputDiff]) -> [String] {
        Array(d.prefix(50).map { x in
            let r = located.flatMap { VStore.rel(of: x.path, located: $0) } ?? x.path
            switch x.kind { case .missing: return r + VModelText.fileMissing; case .outside: return r + VModelText.outsideProject; case .changed: return r }
        })
    }

    func readPlat(_ screen: String, _ q: String, skip: Bool) -> VPlat {
        let x = VPlat()
        if let located {
            for k in ["run", "mutation"] { if let n = VStore.recordName(screen: screen, platform: q, kind: k) { depAbs(located.loc.dir + "/" + n) } }
        }
        if skip { return x }
        let rr = VStore.record(located, screen: screen, platform: q, kind: "run")
        x.runPath = rr.path
        switch rr.read {
        case .run(let r):
            x.run = r
            // a commit's tree answers each stamp with G14; ask for all of them in one go first (04 3.3)
            (files as? VTree)?.prefetchStamps((r.files + r.openapi).compactMap { VStore.rel(of: $0.path, located: located!) })
            for f in r.files + r.openapi { if let rel = VStore.rel(of: f.path, located: located!) { dep(rel) } }   // stamps before sha256
            x.runFiles = Set(r.files.map(\.path))
            if case .stale(let d) = VStore.freshness(files: r.files, located: located!, tree: files) {
                x.runKind = .stale; x.changed = diffText(d); x.runChangedFiles = Set(d.map(\.path))
            } else { x.runKind = .fresh }
            if r.openapi.isEmpty { x.api = .fresh }
            else if case .stale(let d) = VStore.freshness(files: r.openapi, located: located!, tree: files) { x.api = .stale; x.apiChanged = diffText(d) }
            else { x.api = .fresh }
        case .invalid(let e):
            x.runKind = .unreadable; x.api = .unreadable
            problem(VModelText.recordUnreadable(((rr.path ?? "") as NSString).lastPathComponent, e.message))
        default: break
        }
        let mr = VStore.record(located, screen: screen, platform: q, kind: "mutation")
        switch mr.read {
        case .mutation(let m):
            x.mut = m
            (files as? VTree)?.prefetchStamps(m.files.compactMap { VStore.rel(of: $0.path, located: located!) })
            for f in m.files { if let rel = VStore.rel(of: f.path, located: located!) { dep(rel) } }   // stamps before sha256
            if case .stale(let d) = VStore.freshness(files: m.files, located: located!, tree: files) { x.mutKind = .stale; x.mutChanged = diffText(d) } else { x.mutKind = .fresh }
        case .invalid(let e):
            x.mutKind = .unreadable
            problem(VModelText.recordUnreadable(((mr.path ?? "") as NSString).lastPathComponent, e.message))
        default: break
        }
        return x
    }

    func loadRecords() {
        located = VStore.located(p, app: app) { self.failNotes.append($0) }
        for q in vPlatforms {
            let x = readPlat(recordScreen, q, skip: sameName || !E.contains(q))
            if E.contains(q) {
                let (g, s) = findGenerated(q, recorded: recordedRels(x.run, role: "generated-test"))
                x.gen = g; x.scan = s
                plats[q] = x
            }
            let a = readPlat("_app", q, skip: !A.contains(q))
            if A.contains(q) { appPlats[q] = a }
        }
        // spec keys the generated tests have and the spec does not
        for q in E {
            guard let x = plats[q], x.gen.state == "found" else { continue }
            var extra: [VRowKey] = []
            for (k, line) in x.scan.keys.sorted(by: { $0.value < $1.value }) {
                _ = line
                let part = byId[VBuild.pid("vm:" + k.method)]
                let row = part?.rows.first { $0.kind == .branch && $0.branch == k.branch }
                let inSpec = row != nil && (k.also == nil || row!.alsos.contains { $0.also == k.also })
                if !inSpec { extra.append(k) }
            }
            if !extra.isEmpty {
                let names = extra.map { "\($0.method) branch \($0.branch)" + ($0.also.map { " also \($0)" } ?? "") }
                var text = names.prefix(5).joined(separator: "、")
                if names.count > 5 { text += "、ほか \(names.count - 5) 件" }
                problem(VModelText.extraTests(q, text))
            }
        }
    }

    func recState(_ x: VPlat, app isApp: Bool) -> VRecState {
        let fresh = x.runKind == .fresh
        let tests = fresh ? Array(x.run!.tests.values) : []
        return VRecState(run: x.runKind, runAt: x.run?.run.at, hash7: x.run.map { String($0.inputsHash.prefix(7)) }, changed: x.changed,
                         mutation: x.mutKind, mutationAt: x.mut?.run.at, mutationComplete: x.mut?.complete ?? false,
                         mutationChanged: x.mutChanged, api: x.api, apiChanged: x.apiChanged,
                         testFile: isApp ? "missing" : x.gen.state,
                         passed: tests.filter { $0.status == .passed }.count, failed: tests.filter { $0.status == .failed }.count, total: tests.count,
                         scopeMeasured: fresh && x.run!.scopeMeasured, unexecutedMeasured: fresh && x.run!.unexecutedMeasured,
                         responsesMeasured: x.api == .fresh && (x.run?.responsesMeasured ?? false), unexecutedReason: fresh ? x.run!.unexecutedReason : nil)
    }

    func mutantInfo(_ m: VMutant, _ q: String) -> VMutantInfo? {
        guard let located, let rel = VStore.rel(of: m.path, located: located) else { return nil }
        return VMutantInfo(id: m.id, rel: rel, line: m.line, op: m.op, before: m.before, after: m.after, status: m.status.rawValue, platform: q)
    }

    /// 6.2 + 6.3 for one test on one platform. `testCheck` is the test item with its reason.
    func judge(_ q: String, test: (VCheck, String), runOf x: VPlat?, result: (status: VTestStatus, failure: String?)?,
               inExpected: Bool, isBranch: Bool, mrow: VMutationRow?, loc: VLoc?) -> (VChecks, VRowResult) {
        var c = VChecks()
        c.test = test.0
        var freshWhy = ""
        let runKind = x?.runKind ?? .missing
        switch runKind {
        case .missing: c.fresh = .unknown; freshWhy = VModelText.noRecord
        case .unreadable: c.fresh = .unknown; freshWhy = VModelText.badRecord
        case .stale: c.fresh = .unknown; freshWhy = VModelText.stale
        case .fresh:
            if let r = result {
                switch r.status {
                case .passed: c.fresh = .ok
                case .failed: c.fresh = .ng; freshWhy = VModelText.failed
                case .skipped: c.fresh = .unknown; freshWhy = VModelText.skipped
                case .missing: c.fresh = .ng; freshWhy = VModelText.noResult
                }
            } else if isBranch && x!.run!.tests.isEmpty && !x!.run!.expected.isEmpty { c.fresh = .ng; freshWhy = VModelText.runFailed }
            else if isBranch && inExpected { c.fresh = .ng; freshWhy = VModelText.noResult }
            else { c.fresh = .unknown; freshWhy = VModelText.notInRecord }
        }
        var detWhy = ""
        let mutKind = x?.mutKind ?? .missing
        switch mutKind {
        case .missing: c.detect = .unknown; detWhy = VModelText.noMutation
        case .unreadable: c.detect = .unknown; detWhy = VModelText.badRecord
        case .stale: c.detect = .unknown; detWhy = VModelText.mutationStale
        case .fresh:
            switch mrow?.detected {
            case .yes?: c.detect = .ok
            case .no?: c.detect = .ng; detWhy = VModelText.notDetected
            case .notApplicable?: c.detect = .unknown; detWhy = VModelText.notApplicable
            default: c.detect = .unknown; detWhy = x!.mut!.complete ? VModelText.undecided : VModelText.incomplete
            }
        }
        let state: VState, why: String
        if c.test == .ng || c.fresh == .ng { state = .broken; why = c.test == .ng ? test.1 : freshWhy }
        else if c.test == .ok && c.fresh == .ok && c.detect == .ng { state = .ineffective; why = VModelText.notDetected }
        else if c.test == .ok && c.fresh == .ok && c.detect == .ok { state = .verified; why = VModelText.allOK }
        else {
            state = .unmeasured
            why = c.test != .ok ? test.1 : (c.fresh != .ok ? freshWhy : detWhy)
        }
        let mutFresh = mutKind == .fresh
        let killer = mutFresh ? mrow?.killer.flatMap { x!.mut!.mutants[$0] }.flatMap { mutantInfo($0, q) } : nil
        let res = VRowResult(test: result.map { $0.status.rawValue }, failure: result?.failure, runAt: x?.run?.run.at,
                             hash7: x?.run.map { String($0.inputsHash.prefix(7)) }, fresh: runKind == .fresh,
                             detected: mutFresh ? mrow?.detected.rawValue : nil, killer: killer,
                             mutantsTried: mutFresh ? (mrow?.mutantsTried ?? 0) : 0, mutationAt: mutFresh ? x?.mut?.run.at : nil,
                             testLoc: loc, state: state, why: why)
        return (c, res)
    }

    static func strength(_ s: VState) -> Int {
        switch s { case .broken: return 4; case .ineffective: return 3; case .unmeasured: return 2; case .verified: return 1; default: return 0 }
    }
    static func mergeItems(_ all: [VChecks]) -> VChecks {
        func m(_ xs: [VCheck]) -> VCheck {
            if xs.contains(.ng) { return .ng }
            if xs.contains(.unknown) { return .unknown }
            if xs.contains(.ok) { return .ok }
            return .na
        }
        return VChecks(spec: m(all.map { $0.spec }), test: m(all.map { $0.test }), detect: m(all.map { $0.detect }), fresh: m(all.map { $0.fresh }))
    }

    /// The row's why (6.12): the (platform, test) whys that have the row's state.
    static func rowWhy(_ r: VRB, platforms: [String]) -> String {
        var pairs: [(String, String)] = []
        var allSame = true
        for q in platforms {
            if let x = r.results[q], x.state == r.state { pairs.append((vPlatformName(q), x.why)) } else { allSame = false }
            for a in r.alsos { if let x = a.results[q], x.state == r.state { pairs.append((vPlatformName(q) + "（\(a.also ?? "")）", x.why)) } }
        }
        guard let first = pairs.first else { return "" }
        if allSame && pairs.allSatisfy({ $0.1 == first.1 }) { return first.1 }
        var out: [String] = []
        for (n, w) in pairs { let s = n + ": " + w; if !out.contains(s) { out.append(s) } }
        return out.joined(separator: " / ")
    }

    func judgeRows() {
        for x in parts {
            for r in x.rows where r.kind == .branch || r.kind == .unitCase { judgeTestRow(r, part: x) }
            for r in x.rows where r.kind == .note || r.kind == .excluded {
                r.items = VChecks(spec: .na, test: .na, detect: .na, fresh: .na)
                if r.unreadable {
                    r.state = .unmeasured; r.why = VModelText.notABranch
                    r.items = VChecks(spec: .unknown, test: .unknown, detect: .unknown, fresh: .unknown)
                } else if r.kind == .note { r.state = .excluded; r.why = VModelText.noteOnly }
                else { r.state = .excluded }
            }
            for r in x.elsewhere { r.state = .excluded; r.items = VChecks(spec: .na, test: .na, detect: .na, fresh: .na) }
        }
    }

    func judgeTestRow(_ r: VRB, part: VPB) {
        if r.platforms.isEmpty {
            r.state = .excluded; r.why = r.noApp ? VModelText.notInApp : VModelText.notForScreen
            r.items = VChecks(spec: .na, test: .na, detect: .na, fresh: .na)
            for a in r.alsos { a.state = .excluded; a.why = r.why; a.items = r.items }
            return
        }
        var all: [VChecks] = [], states: [VState] = []
        for q in r.platforms {
            if r.kind == .branch {
                let x = plats[q]
                func one(_ t: VRB) -> (VChecks, VRowResult) {
                    let k = VRowKey(method: t.method, branch: t.branch, also: t.also)
                    var test: (VCheck, String)
                    var loc: VLoc?
                    switch x?.gen.state ?? "missing" {
                    case "missing": test = (.ng, VModelText.noFile)
                    case "ambiguous": test = (.unknown, VModelText.ambiguous)
                    case "unreadable": test = (.unknown, VModelText.unreadable)
                    default:
                        if let l = x!.scan.keys[k] { test = (.ok, ""); loc = VLoc(rel: x!.gen.rel!, line: l) } else { test = (.ng, VModelText.noTest) }
                    }
                    let rec = x?.run?.tests[k]
                    return judge(q, test: test, runOf: x, result: rec.map { ($0.status, $0.failure) },
                                 inExpected: x?.run?.expected.contains(k) ?? false, isBranch: true, mrow: x?.mut?.rows[k], loc: loc)
                }
                let (c, res) = one(r)
                r.checks[q] = c; r.results[q] = res; all.append(c); states.append(res.state)
                for a in r.alsos {
                    let (ac, ares) = one(a)
                    a.checks[q] = ac; a.results[q] = ares; all.append(ac); states.append(ares.state)
                }
            } else {
                let x = r.appUnit ? appPlats[q] : plats[q]
                let k = r.unitKey!
                let u = unitResult(part: part, target: k.target, caseName: k.name, platform: q, run: x?.run, app: r.appUnit)
                let rec = x?.run?.unit.first { $0.key == k }
                let (c, res) = judge(q, test: u.0, runOf: x, result: rec.map { ($0.status, $0.failure) }, inExpected: false,
                                     isBranch: false, mrow: x?.mut?.unit[k], loc: u.1)
                r.checks[q] = c; r.results[q] = res; all.append(c); states.append(res.state)
            }
        }
        r.state = states.max(by: { VBuild.strength($0) < VBuild.strength($1) }) ?? .unmeasured
        r.items = VBuild.mergeItems(all)
        for a in r.alsos {
            let st = r.platforms.compactMap { a.results[$0]?.state }
            a.state = st.max(by: { VBuild.strength($0) < VBuild.strength($1) }) ?? .unmeasured
            a.items = VBuild.mergeItems(r.platforms.compactMap { a.checks[$0] })
            a.why = VBuild.rowWhy(a, platforms: r.platforms)
        }
        r.why = VBuild.rowWhy(r, platforms: r.platforms)
    }

    /// The unit scan's key: which record's inputs the candidates come from (the screen's or _app's), target, platform.
    static func unitKey(app: Bool, _ target: String, _ q: String) -> String { (app ? "_app" : "screen") + "|" + target + "|" + q }

    /// 5.4's answer for one case on one platform (kept per record, target and platform for the build).
    func unitResult(part: VPB, target: String, caseName: String, platform q: String, run: VRunRecord?, app: Bool) -> ((VCheck, String), VLoc?) {
        let key = VBuild.unitKey(app: app, target, q)
        if unitCache[key] == nil {
            let rels = unitFiles(target: target, platform: q, recorded: recordedRels(run, role: "unit-test"))
            var scans: [(String, [String: Int])] = []
            for rel in rels { if let s = scanUnitFile(rel, platform: q) { scans.append((rel, s)) } }
            unitCache[key] = (rels, scans)
        }
        let (_, scans) = unitCache[key]!
        if scans.isEmpty { return ((.unknown, VModelText.noUnitFile), nil) }
        for (rel, s) in scans { if let l = s[caseName] { return ((.ok, ""), VLoc(rel: rel, line: l)) } }
        return ((.ng, VModelText.noTest), nil)
    }
}

// MARK: - UI test cases (02 §5.5, §6.6) and API responses (§6.7)

/// a screen case's descriptionFile, as read (02 5.5)
enum VDescRead { case summary(String), noSummary, unreadable }

extension VBuild {
    /// 02 5.5: the summary of a screen case's descriptionFile, relative to the test file's folder; inside the root only
    func caseSummary(_ testRel: String, _ path: String) -> VDescRead {
        guard !path.hasPrefix("/") else { return .unreadable }        // the toolchain takes it; the viewer reads inside the root only
        var parts = testRel.split(separator: "/").dropLast().map(String.init)   // the test file's folder ("" when there is no "/")
        for s in path.split(separator: "/") where s != "." {          // empty segments are dropped by split
            if s == ".." { if parts.isEmpty { return .unreadable }; parts.removeLast() } else { parts.append(String(s)) }
        }
        let rel = parts.joined(separator: "/")
        dep(rel)
        guard let d = files.read(rel, limit: 256 << 10),
              let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return .unreadable }
        guard let s = j["summary"] as? String, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .noSummary }
        return .summary(s)
    }

    func readUITest(_ rel: String) -> [String: Any]? {
        dep(rel)
        let key = files.key + "|" + rel
        let st = files.stamp(rel)
        if let hit = VStore.uiScans[key], hit.0 == st { VStore.remember(&VStore.uiScans, &VStore.uiOrder, key, hit, max: 64); return hit.1 }
        let failed = failureCount
        let d = files.read(rel, limit: 2 << 20)
        if d != nil { scanned += 1 }
        let j = d.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        if failureCount == failed { VStore.remember(&VStore.uiScans, &VStore.uiOrder, key, (st, j), max: 64) }   // 02 8.4.1
        return j
    }

    func buildUIRows() {
        guard let sc = byId["screen"] else { return }
        let dirPrefix = app.testDir + "/"
        let all = files.list(under: dirPrefix).filter { $0.hasSuffix(".test.json") }
        let cands = all.filter { rel in
            let folder = ((rel as NSString).deletingLastPathComponent as NSString).lastPathComponent
            return folder == recordScreen || (rel as NSString).lastPathComponent.hasPrefix(recordScreen)
        }.sorted().prefix(32)
        let layoutBase: String? = { guard let lf = top.root["metadata"]?["layoutFile"]?.str else { return nil }
            var b = (lf as NSString).lastPathComponent; if b.hasSuffix(".json") { b = String(b.dropLast(5)) }; return b }()
        let folders = VStore.resultFolders(p, app: app)
        for q in vPlatforms { for f in folders[q] ?? [] { depAbs(f) } }
        depAbs(VStore.resultsBase + "/web"); depAbs(VStore.resultsBase + "/ios"); depAbs(VStore.resultsBase + "/android")
        for d in ((try? FileManager.default.contentsOfDirectory(atPath: VStore.resultsBase + "/android")) ?? []).sorted() { depAbs(VStore.resultsBase + "/android/" + d) }
        var firstFile: String?
        var usedKeys = Set<String>()
        for rel in cands {
            guard let j = readUITest(rel), j["type"] as? String == "screen", let cases = j["cases"] as? [Any] else { continue }
            var keys: [String] = []
            var srcs: [[String: Any]] = []
            if let s = j["source"] as? [String: Any] { srcs.append(s) }
            for case let s as [String: Any] in (j["sources"] as? [Any] ?? []) { srcs.append(s) }
            for s in srcs {
                for k in ["layout", "document"] {
                    guard let v = s[k] as? String else { continue }
                    var b = (v as NSString).lastPathComponent
                    if b.hasSuffix(".spec.json") { b = String(b.dropLast(".spec.json".count)) }
                    if b.hasSuffix(".json") { b = String(b.dropLast(5)) }
                    keys.append(b)
                }
            }
            let base = String((rel as NSString).lastPathComponent.dropLast(".test.json".count))
            let ok = keys.isEmpty ? base == recordScreen : keys.contains { $0 == recordScreen || $0 == layoutBase }
            guard ok else { continue }
            if firstFile == nil { firstFile = rel }
            let meta = j["metadata"] as? [String: Any]
            let testName = meta?["name"] as? String ?? ""
            let name = (rel as NSString).lastPathComponent
            let siblings = all.filter { ($0 as NSString).lastPathComponent == name && $0 != rel }
            let res = VStore.caseResults(p, app: app, testRel: rel, testName: testName, siblings: siblings, folders: folders, problems: &problems, read: &shelvesRead)
            func plats(_ v: Any?) -> [String]? {
                if let s = v as? String { return s == "all" ? vPlatforms : [s] }
                if let a = v as? [Any] { return a.compactMap { $0 as? String } }
                return nil
            }
            let filePlat = plats(j["platform"])
            for case let c as [String: Any] in cases {
                guard let cn = c["name"] as? String, !cn.isEmpty else { continue }
                var key = "s:" + base + "#" + cn
                if usedKeys.contains(key) {
                    var k = 2
                    while usedKeys.contains(key + "~\(k)") { k += 1 }
                    key += "~\(k)"
                }
                usedKeys.insert(key)
                let r = VRB(key: key, kind: .uiCase, title: cn)
                r.method = testName; r.caseName = cn
                let d = (c["description"] as? String).flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }   // a blank description is none
                r.notes = d
                if let df = c["descriptionFile"] as? String, !df.isEmpty {
                    switch caseSummary(rel, df) {
                    case .summary(let s): r.notes = d == nil || d == s ? s : s + "\n" + d!   // both: the summary first, then the description (the designer's choice)
                    case .noSummary: if d == nil { r.descFile = (df, true) }
                    case .unreadable: if d == nil { r.descFile = (df, false) }
                    }
                }
                let want = plats(c["platform"]) ?? filePlat ?? vPlatforms
                r.platforms = E.filter { want.contains($0) }
                r.specRel = rel; r.specLine = 1
                r.items = VChecks(spec: .na, test: .na, detect: .na, fresh: .na)
                if r.platforms.isEmpty { r.state = .excluded; r.why = VModelText.notForScreen; sc.rows.append(r); continue }
                var latest: Date?
                for q in r.platforms {
                    let cr = res[q]?[cn]
                    let st: VState = cr?.status == "passed" ? .verified : (cr?.status == "failed" ? .broken : .unmeasured)
                    let why = cr?.status == "passed" ? VModelText.uiPassed : (cr?.status == "failed" ? VModelText.uiFailed : VModelText.uiNone)
                    r.results[q] = VRowResult(test: cr?.status, failure: nil, runAt: cr?.at, hash7: nil, fresh: false, detected: nil, killer: nil,
                                              mutantsTried: 0, mutationAt: nil, testLoc: VLoc(rel: rel, line: 1), state: st, why: why)
                    if let a = cr?.at, latest == nil || a > latest! { latest = a }
                }
                let sts = r.platforms.map { r.results[$0]?.test }
                r.state = sts.contains("failed") ? .broken : (sts.allSatisfy { $0 == "passed" } ? .verified : .unmeasured)
                r.at = latest
                r.why = VBuild.rowWhy(r, platforms: r.platforms)
                sc.rows.append(r)
            }
        }
        if let f = firstFile { for q in E { sc.tests[q] = VLoc(rel: f, line: 1) } }
    }

    /// Operation names (4.8): canonical name -> (owner part id, VERB, path).
    func operations() -> (ops: [String: (owner: String, verb: String, path: String)], resolve: (String) -> String?) {
        var byName: [String: [(owner: String, ownerName: String, verb: String, path: String)]] = [:]
        var order: [String] = []
        func take(_ ownerId: String, _ ownerName: String, _ m: JNode) {
            guard let name = m["name"]?.str, let e = m["endpoint"], e.k == .str else { return }
            let ns = e.s as NSString
            guard let g = VBuild.endpointRE.firstMatch(in: e.s, range: NSRange(location: 0, length: ns.length)) else { return }
            if byName[name] == nil { order.append(name) }
            byName[name, default: []].append((ownerId, ownerName, ns.substring(with: g.range(at: 1)), ns.substring(with: g.range(at: 2))))
        }
        for r in merged.repositories { for m in r.methods { take(VBuild.pid("repo:" + r.name), r.name, m.n) } }
        for u in merged.useCases { for m in u.n["methods"]?.arr ?? [] { take(VBuild.pid("uc:" + u.name), u.name, m) } }
        var ops: [String: (owner: String, verb: String, path: String)] = [:]
        for name in order {
            let list = byName[name]!
            if list.count == 1 { ops[name] = (list[0].owner, list[0].verb, list[0].path) }
            else { for x in list { ops[x.ownerName + "." + name] = (x.owner, x.verb, x.path) } }
        }
        let resolve: (String) -> String? = { x in
            if ops[x] != nil { return x }
            if let dot = x.firstIndex(of: ".") {
                let n = String(x[x.index(after: dot)...])
                if ops[n] != nil, (byName[n]?.count ?? 0) == 1 { return n }
            }
            return nil
        }
        return (ops, resolve)
    }
    static let endpointRE = try! NSRegularExpression(pattern: "\\A([A-Z]+)\\s+(\\S+)\\z")

    /// 6.7: VBuild's use of vOpenAPIStatuses (the documents it reads go into deps).
    func openapiStatuses(_ verb: String, _ path: String) -> [String]? {
        vOpenAPIStatusesReading(files, p, app, verb, path) { [self] rel in dep(rel) }
    }

    static func statusOrder(_ a: String, _ b: String) -> Bool {
        let an = Int(a), bn = Int(b)
        switch (an, bn) {
        case let (x?, y?): return x < y
        case (_?, nil): return true
        case (nil, _?): return false
        default: return a < b
        }
    }

    func buildAPIRows() {
        let (ops, resolve) = operations()
        // spec exclusions and unreached ops per endpoint
        struct Excl { let status: String; let by: String; let reason: String; let platforms: [String]?; let f: VSpecFile }
        func plist(_ n: JNode) -> [String]? {
            guard let pl = n["platforms"], pl.k == .arr, !pl.vals.isEmpty else { return nil }
            return pl.vals.compactMap { $0.k == .str ? $0.s : nil }
        }
        for x in parts where x.kind == .api {
            let verb = x.apiVerb, path = x.apiPath
            let myOps = ops.filter { $0.value.verb == verb && ($0.value.path == path || normApiPath($0.value.path) == normApiPath(path)) }.map { $0.key }
            var excl: [Excl] = []
            for c in merged.bcMethods {
                guard let ex = c.n["excludedOutcomes"], ex.k == .obj else { continue }
                for (opKey, sts) in ex.members where sts.k == .obj {
                    let raw = opKey.hasPrefix("api.") ? String(opKey.dropFirst(4)) : opKey
                    guard let op = resolve(raw), myOps.contains(op) else { continue }
                    for (st, item) in sts.members {
                        excl.append(Excl(status: st, by: item["by"]?.k == .str ? item["by"]!.s : "", reason: vText(c.f, item["reason"]) ?? "", platforms: plist(item), f: c.f))
                    }
                }
            }
            var unreached: [(op: String, raw: String, reason: String, platforms: [String]?)] = []
            for u in merged.unreached {
                let raw = u.name.hasPrefix("api.") ? String(u.name.dropFirst(4)) : u.name
                if let op = resolve(raw), myOps.contains(op) { unreached.append((op, raw, vText(u.f, u.n["reason"]) ?? "", plist(u.n))) }
            }
            // 1. usable records
            var R: [String: [VResponseOp]] = [:]
            for q in E {
                guard let pl = plats[q], pl.api == .fresh, let run = pl.run, run.responsesMeasured else { continue }
                R[q] = run.ops.filter { $0.method.uppercased() == verb && ($0.path == path || normApiPath($0.path) == normApiPath(path)) }
            }
            // 2. statuses
            var S: [String] = []
            // the usable records' statuses; none (no operation, or statuses [] = not measured) goes on to the document
            for q in E { for o in R[q] ?? [] { for s in o.statuses where !S.contains(s.status) { S.append(s.status) } } }
            if !S.isEmpty {
            } else if let doc = openapiStatuses(verb, path) { S = doc }
            else {
                for e in excl where e.by != "unit" && (VBuild.isStatus3(e.status) || VBuild.isRange(e.status)) && !S.contains(e.status) { S.append(e.status) }
            }
            S.sort(by: VBuild.statusOrder)
            for status in S {
                let r = VRB(key: "r:" + status, kind: .response, title: status)
                r.platforms = E; r.specRel = x.specRel; r.specLine = x.specLine
                r.items = VChecks(spec: .na, test: .na, detect: .na, fresh: .na)
                if E.isEmpty { r.state = .excluded; r.why = VModelText.notForScreen; x.rows.append(r); continue }
                var firstExcl: (by: String, reason: String)?
                var states: [VState] = []
                for q in E {
                    let pl = plats[q]
                    var st = VState.unmeasured, why = ""
                    var src: (by: String, reason: String)?
                    let elems = (R[q] ?? []).flatMap { o in o.statuses.filter { $0.status == status } }
                    if pl == nil || pl!.runKind == .missing { why = VModelText.noRecord }
                    else if pl!.runKind == .unreadable { why = VModelText.badRecord }
                    else if pl!.api == .stale { why = VModelText.openapiStale }
                    else if !(pl!.run?.responsesMeasured ?? false) { why = VModelText.responsesNotMeasured }
                    else if elems.isEmpty { why = VModelText.noStatusInRecord }
                    else {
                        var best: (VState, String, (String, String)?)?
                        for e in elems {
                            let v = VBuild.responseValue(e)
                            if best == nil || VBuild.respStrength(v.0) > VBuild.respStrength(best!.0) { best = v }
                        }
                        (st, why, src) = (best!.0, best!.1, best!.2)
                    }
                    if st == .unmeasured {
                        if let e = excl.first(where: { $0.status == status && ($0.platforms == nil || $0.platforms!.contains(q)) }) {
                            st = .excluded; why = e.by == "unit" ? VModelText.byUnit : VModelText.excludedOutcomes; src = (e.by, e.reason)
                        } else if let u = unreached.first(where: { $0.platforms == nil || $0.platforms!.contains(q) }) {
                            st = .excluded; why = VModelText.unreachedOps; src = ("unreachedOps", u.reason)
                        }
                    }
                    if st == .excluded, firstExcl == nil { firstExcl = src }
                    states.append(st)
                    r.results[q] = VRowResult(test: nil, failure: nil, runAt: pl?.run?.run.at, hash7: pl?.run.map { String($0.inputsHash.prefix(7)) },
                                              fresh: pl?.api == .fresh, detected: nil, killer: nil, mutantsTried: 0, mutationAt: nil, testLoc: nil, state: st, why: why)
                }
                r.state = states.max(by: { VBuild.respStrength($0) < VBuild.respStrength($1) }) ?? .unmeasured
                outer: for q in E { for o in R[q] ?? [] { if let s = o.statuses.first(where: { $0.status == status && $0.state == .covered }) { r.responseOf = (o.viewModelMethod ?? "", s.branch); break outer } } }
                if r.state == .excluded, let e = firstExcl { r.excluded = e; r.notes = e.reason.isEmpty ? nil : e.reason }
                r.why = VBuild.rowWhy(r, platforms: r.platforms)
                x.rows.append(r)
            }
            if S.isEmpty {
                for u in unreached where u.platforms == nil || u.platforms!.contains(where: { E.contains($0) }) {
                    let r = VRB(key: "u:" + u.raw, kind: .excluded, title: "api." + u.raw)
                    r.excluded = ("unreachedOps", u.reason); r.state = .excluded; r.why = VModelText.unreachedOps
                    r.platforms = E; r.specRel = x.specRel; r.specLine = x.specLine
                    r.items = VChecks(spec: .na, test: .na, detect: .na, fresh: .na)
                    x.rows.append(r)
                }
            }
            x.verify = x.rows.isEmpty ? .unmeasured : .tests(.response)
        }
        // unreached ops naming no endpoint: a part of their own at the end of column 4
        for u in merged.unreached {
            let raw = u.name.hasPrefix("api.") ? String(u.name.dropFirst(4)) : u.name
            if resolve(raw) != nil { continue }
            let x = VPB(id: VBuild.pid("api:?" + raw), kind: .api, column: 4, name: "api." + raw)
            x.specRel = u.f.rel; x.specLine = u.n.line; x.verify = .tests(.response)
            let r = VRB(key: "u:" + raw, kind: .excluded, title: "api." + raw)
            r.excluded = ("unreachedOps", vText(u.f, u.n["reason"]) ?? ""); r.state = .excluded; r.why = VModelText.unreachedOps
            r.platforms = E; r.specRel = u.f.rel; r.specLine = u.n.line
            r.items = VChecks(spec: .na, test: .na, detect: .na, fresh: .na)
            x.rows.append(r)
            if addPart(x) { insertAtColumnEnd(x) }
        }
    }

    /// Keep `parts` in column order after appending.
    func insertAtColumnEnd(_ x: VPB) {
        parts.removeAll { $0 === x }
        let i = parts.lastIndex(where: { $0.column <= x.column }).map { $0 + 1 } ?? 0
        parts.insert(x, at: i)
    }

    static func respStrength(_ s: VState) -> Int {
        switch s { case .broken: return 4; case .unmeasured: return 3; case .excluded: return 2; case .verified: return 1; default: return 0 }
    }

    /// 6.7 step 3's table for one record element.
    static func responseValue(_ e: VResponseStatus) -> (VState, String, (String, String)?) {
        switch e.state {
        case .covered: return (.verified, VModelText.covered, nil)
        case .excluded:
            let src = (e.by ?? "unreachedOps", e.reason ?? "")
            if e.by == "unit" { return (.excluded, VModelText.byUnit, src) }
            if e.by == nil { return (.excluded, VModelText.unreachedOps, src) }
            return (.excluded, VModelText.excludedOutcomes, src)
        case .uncovered: return (.broken, e.reason.map { VModelText.uncovered($0) } ?? VModelText.uncovered, nil)
        case .unmeasured:
            if e.reason == "no scenario" { return (.unmeasured, VModelText.noScenario, nil) }
            if e.reason == "no mock" { return (.unmeasured, VModelText.noMock, nil) }
            return (.unmeasured, VModelText.responsesNotMeasured, nil)
        case .notEvaluated: return (.unmeasured, VModelText.notEvaluated(e.reason ?? ""), nil)
        }
    }
}

// MARK: - record-only parts, implementation ranges, lines, verify, scope (02 §6.8-6.10, §4.8)

extension VBuild {
    /// The part a record's owner belongs to (6.9's table).
    func partOf(_ o: VOwner, appRecord: Bool) -> VPB? {
        if appRecord { return o.isMethod ? nil : parts.first { $0.kind == .appWide && $0.name == o.name } }
        if o.isMethod { return byId[VBuild.pid("vm:" + o.name)] }
        return parts.first { ($0.kind == .useCase || $0.kind == .repository || $0.kind == .helper) && $0.name == o.name }
    }

    func addRecordOnlyParts() {
        let appNames = Set(parts.filter { $0.kind == .appWide }.map { $0.name })
        let owner = byId.values.first { $0.kind == .method }?.owner ?? ((top.root["metadata"]?["name"]?.str).map { $0 + "ViewModel" } ?? vPascal(recordScreen) + "ViewModel")
        func ensure(_ o: VOwner) {
            if partOf(o, appRecord: false) != nil { return }
            if !o.isMethod && appNames.contains(o.name) { return }
            let x = VPB(id: VBuild.pid((o.isMethod ? "vm:" : "helper:") + o.name), kind: o.isMethod ? .method : .helper,
                        column: o.isMethod ? 1 : 2, name: o.name)
            x.declared = false; x.specRel = specRel; x.specLine = 0
            x.fallback = o.isMethod ? .binding(o.name) : .symbol(o.name)
            if o.isMethod { x.owner = owner }
            if addPart(x) { insertAtColumnEnd(x) }
        }
        for q in vPlatforms {
            guard let pl = plats[q], pl.runKind == .fresh, let run = pl.run else { continue }
            for e in run.extents { ensure(e.owner) }
            for u in run.unexecuted { ensure(u.owner) }
            if pl.mutKind == .fresh, let m = pl.mut { for id in m.mutantOrder { if let mu = m.mutants[id] { ensure(mu.owner) } } }
        }
    }

    func fillFromRecords() {
        for (label, list, isApp) in [("screen", plats, false), ("app", appPlats, true)] {
            _ = label
            for q in vPlatforms {
                guard let pl = list[q], pl.runKind == .fresh || pl.runKind == .stale, let run = pl.run, let located else { continue }
                let fresh = pl.runKind == .fresh
                var ext: [String: [VExtent]] = [:]
                for e in run.extents {
                    // stale: only an extent whose own file the record has and is not changed (no file is read again)
                    if !fresh && (!pl.runFiles.contains(e.path) || pl.runChangedFiles.contains(e.path)) { continue }
                    if let x = partOf(e.owner, appRecord: isApp) { ext[x.id, default: []].append(e) }
                }
                for (id, es) in ext {
                    guard let x = byId[id], let rel = VStore.rel(of: es[0].path, located: located) else { continue }
                    let tot = vSum(es.map { $0.armsTotal }), un = vSum(es.map { $0.armsUnexecuted })
                    x.impl[q] = VImpl(rel: rel, startLine: es[0].startLine, endLine: es[0].endLine, armsTotal: tot, armsUnexecuted: un)
                }
                if !fresh { continue }      // what is not in the spec, the mutants: a fresh run only
                if run.unexecutedMeasured {
                    for u in run.unexecuted {
                        guard let x = partOf(u.owner, appRecord: isApp), let rel = VStore.rel(of: u.path, located: located) else { continue }
                        let sup = u.suppressedRule.map { $0 + ": " + (u.suppressedReason ?? "") }
                        let v = VUnspec(id: u.id, rel: rel, line: u.start.line, column: u.start.column ?? 0, kind: u.kind, excerpt: u.excerpt,
                                        platform: q, precision: u.lineOnly ? "line" : "arm", suppressed: sup, tags: u.tags)
                        if u.suppressedRule == nil { x.unspecified.append(v) } else { x.suppressed.append(v) }
                    }
                }
                if pl.mutKind == .fresh, let m = pl.mut {
                    var count: [String: Int] = [:]
                    for id in m.mutantOrder {
                        guard let mu = m.mutants[id], mu.status == .survived || mu.status == .noCoverage,
                              let x = partOf(mu.owner, appRecord: isApp), count[x.id, default: 0] < 50, let info = mutantInfo(mu, q) else { continue }
                        count[x.id, default: 0] += 1
                        x.mutants.append(info)
                    }
                }
            }
        }
        // tests[q] (6.9 step 5)
        for x in parts {
            if x.kind == .method {
                for q in E { if let pl = plats[q], pl.gen.state == "found", let rel = pl.gen.rel { x.tests[q] = VLoc(rel: rel, line: pl.scan.starts[x.name] ?? 1) } }
            } else if x.cases != nil {
                let qs = x.kind == .appWide ? A : E
                for q in qs {
                    let run = (x.kind == .appWide ? appPlats[q] : plats[q])?.run
                    let isApp = x.kind == .appWide
                    _ = unitResult(part: x, target: x.name, caseName: "", platform: q, run: run, app: isApp)
                    guard let (rels, scans) = unitCache[VBuild.unitKey(app: isApp, x.name, q)] else { continue }
                    if let (rel, s) = scans.first(where: { !$0.1.isEmpty }), let l = s.values.min() { x.tests[q] = VLoc(rel: rel, line: l) }
                    else if let first = rels.first { x.tests[q] = VLoc(rel: first, line: 1) }
                }
            }
        }
    }

    // 4.8
    func buildEdges() {
        var out: [VEdge] = []
        var step3: Set<String> = []
        func add(_ a: String, _ b: String, inferred: Bool, label: String? = nil, s3: Bool = false) {
            guard byId[a] != nil, byId[b] != nil, a != b else { return }
            if let i = out.firstIndex(where: { $0.from == a && $0.to == b }) {
                if let l = label, out[i].inferred == inferred, let old = out[i].label { out[i] = VEdge(from: a, to: b, inferred: inferred, label: old + "・" + l) }
                return
            }
            out.append(VEdge(from: a, to: b, inferred: inferred, label: label))
            if s3 { step3.insert(a + "\u{1F}" + b) }
        }
        let (ops, resolve) = operations()
        // 1. use case -> repository / use case
        for u in merged.useCases {
            let from = VBuild.pid("uc:" + u.name)
            var names: [String] = (u.n["repositories"]?.arr ?? []).compactMap { $0.k == .str ? $0.s : nil }
            for m in u.n["methods"]?.arr ?? [] { for c in m["calls"]?.arr ?? [] where c.k == .str { names.append(String(c.s.split(separator: ".", maxSplits: 1).first ?? "")) } }
            for n in names where !n.isEmpty {
                if byId[VBuild.pid("repo:" + n)] != nil { add(from, VBuild.pid("repo:" + n), inferred: false) }
                else if n != u.name, byId[VBuild.pid("uc:" + n)] != nil { add(from, VBuild.pid("uc:" + n), inferred: false) }
            }
        }
        // 2. owner -> API
        for r in merged.repositories { for m in r.methods { for e in endpointsOf(m.n) { add(VBuild.pid("repo:" + r.name), VBuild.pid("api:" + e), inferred: false) } } }
        for u in merged.useCases { for m in u.n["methods"]?.arr ?? [] { for e in endpointsOf(m) { add(VBuild.pid("uc:" + u.name), VBuild.pid("api:" + e), inferred: false) } } }
        // 3. method -> owner of the operations its rows name
        for c in merged.bcMethods {
            guard let x = byId[VBuild.pid("vm:" + c.name)] else { continue }
            var keys: [String] = []
            for b in c.n["branches"]?.arr ?? [] where b.k == .obj {
                for (k, _) in b["when"]?.members ?? [] { keys.append(k) }
                for (k, _) in b["then"]?.members ?? [] { keys.append(k) }
                for (k, _) in b["alsoStatuses"]?.members ?? [] { keys.append(k) }
            }
            for (k, _) in c.n["excludedOutcomes"]?.members ?? [] { keys.append(k) }
            for k in keys where k.hasPrefix("api.") {
                var s = String(k.dropFirst(4))
                if s.hasSuffix(".request") { s = String(s.dropLast(".request".count)) }
                guard let op = resolve(s), let o = ops[op] else { continue }
                if !x.calls.contains(op) { x.calls.append(op) }
                add(x.id, o.owner, inferred: false, s3: true)
            }
        }
        // 4. screen -> methods its layout binds
        var bound = Set<String>()
        if let sc = byId["screen"], !sc.missing, sc.name != VModelText.noLayout, let lt = vReadJSON(files, rel: app.layoutsDir + "/" + sc.name).flatMap(layoutTree) {
            func walk(_ n: LNode) {
                for (_, v) in n.binds {
                    let ns = v as NSString
                    for m in Lexer.binding.matches(in: v, range: NSRange(location: 0, length: ns.length)) { bound.insert(ns.substring(with: m.range(at: 1))) }
                }
                for k in n.kids { walk(k) }
            }
            walk(lt)
        }
        let methods = parts.filter { $0.kind == .method }
        for m in methods where bound.contains(m.name) { add("screen", m.id, inferred: false) }
        // 5. screen -> the other methods
        for m in methods where !out.contains(where: { $0.from == "screen" && $0.to == m.id }) { add("screen", m.id, inferred: true) }
        // 6. method -> use case / repository / helper its text names
        let targets = parts.filter { $0.kind == .useCase || $0.kind == .repository || $0.kind == .helper }
        var ownerMethods: [(String, String)] = []
        for u in merged.useCases { for m in u.n["methods"]?.arr ?? [] { if let n = m["name"]?.str, n.count >= 6 { ownerMethods.append((n, VBuild.pid("uc:" + u.name))) } } }
        for r in merged.repositories { for m in r.methods { if let n = m.n["name"]?.str, n.count >= 6, !ownerMethods.contains(where: { $0.0 == n }) { ownerMethods.append((n, VBuild.pid("repo:" + r.name))) } } }
        for m in methods where !m.text.isEmpty {
            for t in targets where mentions(m.text, t.name) { add(m.id, t.id, inferred: true) }
            for (n, o) in ownerMethods where mentions(m.text, n) { add(m.id, o, inferred: true) }
        }
        // 7. method -> API (only methods with no line from 3 and 6)
        let apis = parts.filter { $0.kind == .api && !$0.apiVerb.isEmpty }
        for m in methods where !m.text.isEmpty && !out.contains(where: { $0.from == m.id && byId[$0.to]?.kind != .method }) {
            var hit = apis.filter { specHasPath(m.text, $0.name) }
            if hit.isEmpty { hit = apis.filter { $0.apiPath.count >= 6 && specHasPath(m.text, $0.apiPath) } }
            for a in hit { add(m.id, a.id, inferred: true) }
        }
        // 8. API -> app-wide parts (apiOutcomeRules)
        for f in appSpecs {
            for rule in f.root["apiOutcomeRules"]?.arr ?? [] {
                let by = (rule["verifiedBy"]?.arr ?? []).compactMap { $0.k == .str ? $0.s : nil }
                let label = (rule["statuses"]?.arr ?? []).compactMap { $0.str }.joined(separator: "・")
                for w in parts where w.kind == .appWide && (w.cases?.cases.contains { by.contains($0.name) } ?? false) {
                    for a in parts where a.kind == .api { add(a.id, w.id, inferred: true, label: label) }
                }
            }
        }
        // 9. drop method -> repository when a use case carries the way
        let snapshot = out
        out.removeAll { e in
            guard step3.contains(e.from + "\u{1F}" + e.to), byId[e.to]?.kind == .repository else { return false }
            return parts.contains { u in
                u.kind == .useCase && snapshot.contains { $0.from == e.from && $0.to == u.id } && snapshot.contains { $0.from == u.id && $0.to == e.to && !$0.inferred }
            }
        }
        edges = out
    }

    func endpointsOf(_ m: JNode) -> [String] {
        var list: [String] = []
        if let e = m["endpoint"], e.k == .str { list.append(e.s) }
        for e in m["endpoints"]?.arr ?? [] where e.k == .str { list.append(e.s) }
        return list.compactMap { e in
            let t = e.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let sp = t.firstIndex(where: { $0.isWhitespace }) else { return nil }
            let v = String(t[..<sp]).uppercased(), p = t[sp...].trimmingCharacters(in: .whitespaces)
            return v.isEmpty || p.isEmpty ? nil : v + ":" + p
        }
    }

    func extentsOf(_ x: VPB, _ q: String) -> [VExtent]? {
        guard let pl = plats[q], pl.runKind == .fresh, let run = pl.run else { return nil }
        return run.extents.filter { partOf($0.owner, appRecord: false) === x }
    }
    func arms(_ x: VPB, _ q: String) -> Int? {
        guard let es = extentsOf(x, q), !es.isEmpty, !es.contains(where: { $0.armsTotal == nil }) else { return nil }
        return vSum(es.map { $0.armsTotal })
    }
    func inScope(_ x: VPB, _ q: String) -> Bool {
        guard let pl = plats[q], pl.runKind == .fresh, let run = pl.run, run.scopeMeasured, let es = extentsOf(x, q) else { return false }
        let paths = Set(es.map { $0.path })
        return run.real.contains { r in
            if paths.contains(r.path) { return true }
            let base = ((r.path as NSString).lastPathComponent as NSString).deletingPathExtension.lowercased()
            return base == x.name.lowercased() || base == (x.name + "Impl").lowercased()
        }
    }
    func callers(_ x: VPB) -> [String] {
        parts.filter { $0.kind == .method && $0.contracted }.filter { m in
            var seen: Set<String> = [m.id], todo = [m.id]
            while let a = todo.popLast() {
                for e in edges where e.from == a && seen.insert(e.to).inserted { if e.to == x.id { return true }; todo.append(e.to) }
            }
            return false
        }.map { $0.id }
    }

    /// 6.8 (api parts were decided with their rows)
    func decideVerify() {
        for x in parts {
            switch x.kind {
            case .screen: x.verify = x.rows.isEmpty ? .noBranch : .tests(.screen)
            case .method:
                if x.contracted { x.verify = .tests(.branch); continue }
                if E.isEmpty { x.verify = .unmeasured; continue }
                let a = E.map { arms(x, $0) }
                x.verify = a.contains { ($0 ?? 0) > 0 } ? .none : (a.allSatisfy { $0 == 0 } ? .noBranch : .unmeasured)
            case .useCase, .repository, .helper:
                if x.cases != nil { x.verify = .tests(.unit); continue }
                if E.isEmpty { x.verify = .unmeasured; continue }
                if E.contains(where: { (arms(x, $0) ?? 0) > 0 }) { x.verify = .none }
                else if E.allSatisfy({ inScope(x, $0) }) { x.verify = .byCallers(callers(x)) }
                else { x.verify = .unmeasured }
            case .api: break
            case .appWide: x.verify = .tests(.appUnit)
            }
        }
    }

    /// 6.10
    func decideScope() {
        let appStatuses: [String] = {
            var s: [String] = []
            for f in appSpecs { for r in f.root["apiOutcomeRules"]?.arr ?? [] { for st in r["statuses"]?.arr ?? [] { if let v = st.str, !s.contains(v) { s.append(v) } } } }
            return s.sorted(by: VBuild.statusOrder)
        }()
        let (ops, _) = operations()
        func fromSpec(_ calls: [String]) -> [VMock] {
            calls.compactMap { op in
                guard let o = ops[op] else { return nil }
                return VMock(op: op, method: o.verb, path: o.path, apiPart: byId[VBuild.pid("api:" + o.verb + ":" + o.path)]?.id, scenarios: [])
            }
        }
        for x in parts {
            var measured = false, real = [x.id], mocked: [VMock] = []
            if x.kind == .method && x.contracted {
                let ok = !E.isEmpty && E.allSatisfy { q in plats[q]?.runKind == .fresh && plats[q]?.run?.scopeMeasured == true }
                if ok {
                    measured = true
                    var reach: Set<String> = [x.id], todo = [x.id]
                    while let a = todo.popLast() { for e in edges where e.from == a && reach.insert(e.to).inserted { todo.append(e.to) } }
                    real = [x.id] + parts.filter { y in (y.column == 2 || y.column == 3) && reach.contains(y.id) && E.allSatisfy { q in inScope(y, q) } }.map { $0.id }
                    var byOp: [String: VMock] = [:], order: [String] = []
                    for q in E {
                        for m in plats[q]!.run!.mocked where x.calls.contains(m.op) {
                            if let cur = byOp[m.op] {
                                var sc = cur.scenarios; for s in m.scenarios where !sc.contains(s) { sc.append(s) }
                                byOp[m.op] = VMock(op: cur.op, method: cur.method, path: cur.path, apiPart: cur.apiPart, scenarios: sc)
                            } else {
                                order.append(m.op)
                                byOp[m.op] = VMock(op: m.op, method: m.method, path: m.path,
                                                   apiPart: parts.first { $0.kind == .api && $0.name == m.method.uppercased() + " " + m.path }?.id, scenarios: m.scenarios)
                            }
                        }
                    }
                    mocked = order.map { byOp[$0]! }
                } else { mocked = fromSpec(x.calls) }
            } else if x.kind == .screen {
                var all: [String] = []
                for m in parts where m.kind == .method { for c in m.calls where !all.contains(c) { all.append(c) } }
                mocked = fromSpec(all)
            }
            x.scope = VScope(measured: measured, real: real, mocked: mocked, appStatuses: mocked.isEmpty ? [] : appStatuses)
        }
    }
}

// MARK: - the whole build (02 §8.3) and the entry points (§1.2, §8.2, §8.4)

extension VBuild {
    /// 02 8.4.1: the git calls that failed so far in this build (the tree's and its submodules', and the ones read
    /// outside the tree: the record store's place, the change's tags)
    var failureCount: Int { ((files as? VTree)?.cache.totalFailures ?? 0) + failNotes.count }

    func make(_ given: String, cacheKey: String) -> VScreen? {
        let failedBefore = failureCount
        let s = makeModel(given, cacheKey: cacheKey)
        if failureCount > failedBefore {
            gitFailure = (files as? VTree)?.cache.anyFailure ?? failNotes.first ?? "git"
            s?.gitFailure = gitFailure
            // the review's page says it whole (02 8.4.1 8)
            s?.gitFailureLong = (files as? VTree)?.cache.anyFailureLong ?? "git からの読み取りに失敗しました（\(gitFailure ?? "git")）"
        }
        return s
    }

    private func makeModel(_ given: String, cacheKey: String) -> VScreen? {
        VStore.workHashed = 0; VStore.workDecoded = 0
        var steps: [String] = [], t = Date()
        func lap(_ n: String) { steps.append("\(n)=\(Int(Date().timeIntervalSince(t) * 1000))"); t = Date() }
        lap("queue")                                       // from VBuild's creation to here
        let watch = (files as? VTree)?.watched(board: !cacheKey.isEmpty)     // before anything is read (8.4)
        if (files as? VTree)?.lostCheckout != nil { return nil }   // 02 9: no git in a checkout folder with no .git (stamps taken above)
        guard decideScreen(given) else { return nil }
        lap("screen")
        buildParts(); lap("parts")
        loadRecords(); lap("records")
        buildUIRows(); lap("ui")
        judgeRows(); lap("judge")
        buildAPIRows(); lap("api")
        addRecordOnlyParts(); lap("recordOnly")
        fillFromRecords(); lap("fill")
        buildEdges(); lap("edges")
        decideVerify(); lap("verify")
        decideScope(); lap("scope")
        if let d = files as? VDiskFiles { _ = d.vUntracked(); for u in d.untrackedDirs { depTaken(u.rel, path: d.top + "/" + u.rel, stamp: u.stamp) } }
        else if !cacheKey.isEmpty, let t = files as? VTree, t.listsFromDisk, let d = t.disk {
            _ = d.vUntracked()
            for u in d.untrackedDirs where t.isOpen || !u.rel.hasPrefix(t.repo + "/") {
                depTaken(u.rel, path: t.top + "/" + u.rel, stamp: u.stamp)
            }
        }
        lap("untracked")
        var recs: [String: VRecState] = [:], apps: [String: VRecState] = [:]
        for q in E { if let x = plats[q] { recs[q] = recState(x, app: false) } }
        for q in A { if let x = appPlats[q] { apps[q] = recState(x, app: true) } }
        var probs = problems
        if probs.count > 20 { let n = probs.count - 20; probs = Array(probs.prefix(20)) + [VModelText.more(n)] }
        let storeDir = located?.loc.dir ?? ""
        var isDir: ObjCBool = false
        let found = !storeDir.isEmpty && FileManager.default.fileExists(atPath: storeDir, isDirectory: &isDir) && isDir.boolValue
        let built = parts.map { x in
            VPart(id: x.id, kind: x.kind, column: x.column, name: x.name, owner: x.owner, label: x.label, specRel: x.specRel, specLine: x.specLine,
                  contractLine: x.contractLine, verify: x.verify, rows: x.rows.map { $0.finish() }, elsewhere: x.elsewhere.map { $0.finish() },
                  unspecified: x.unspecified, suppressed: x.suppressed, mutants: x.mutants, impl: x.impl, scope: x.scope, tests: x.tests,
                  fallback: x.fallback, missing: x.missing, declared: x.declared, calls: x.calls)
        }
        let meta = top.root["metadata"]
        let title = meta?["displayName"]?.str ?? meta?["name"]?.str ?? screen
        let s = VScreen(project: p, app: app, screen: screen, recordScreen: recordScreen, specRel: specRel, subRels: subRels, title: title,
                        platforms: E, parts: built, edges: edges, hasDataFlow: !merged.vmMethods.isEmpty || !merged.useCases.isEmpty || !merged.repositories.isEmpty,
                        hasBranchContracts: !merged.bcMethods.isEmpty, storeFound: found, storeDir: storeDir, storeKey: located?.loc.key ?? "",
                        records: recs, appRecords: apps, problems: probs, changeLabel: change?.label, cacheKey: cacheKey,
                        filesKey: files.key, listSig: files.listSig, change: change, files: isDisk ? nil : files, deps: deps,
                        work: (specsRead, VStore.workHashed, scanned, VStore.workDecoded, Int(Date().timeIntervalSince(started) * 1000)))
        s.steps = steps.joined(separator: " ")
        if let watch { s.subGits = watch.subGits; s.gitFiles = watch.gitFiles }
        if let change {
            let (tags, tagFailure) = change.tags(s)
            if let f = tagFailure { failNotes.append(f) }
            for x in s.parts {
                x.tag = tags[x.id]
                for r in x.rows { r.tag = tags[x.id + "\u{1F}" + r.key]; for a in r.alsos { a.tag = r.tag } }
            }
        }
        relieve()
        return s
    }
}

extension VStore {
    // main thread only
    nonisolated(unsafe) static var models: [String: VScreen] = [:]
    nonisolated(unsafe) static var modelOrder: [String] = []
    nonisolated(unsafe) static var gens: [String: Int] = [:]
    nonisolated(unsafe) static var waiting: [String: [(VScreen?) -> Void]] = [:]

    static func cacheKey(_ p: Project, app: JApp, screen: String, change: VChangeRef?, files: VFiles) -> String {
        p.id + "|" + app.dir + "|" + screen + "|" + (change?.id ?? "") + "|" + files.key
    }

    /// the cacheKey load uses (main thread; nil when there is no tree)
    static func cacheKey(_ p: Project, app: JApp, screen: String, change: VChangeRef?) -> String? {
        let files: VFiles
        if let change { files = change.files(p) } else if let d = VDiskFiles(p) { files = d } else { return nil }
        return cacheKey(p, app: app, screen: screen, change: change, files: files)
    }

    /// 02 9: the folder of an uncommitted change whose .git is gone (a removed worktree's leftover), else nil. One stat,
    /// no git, no tree built; main thread
    static func lostCheckout(_ change: VChangeRef?) -> String? {
        guard let c = change as? VChange, c.kind == .uncommitted, !FileManager.default.fileExists(atPath: c.dir + "/.git") else { return nil }
        return c.dir
    }

    static func load(_ p: Project, app: JApp, screen: String, change: VChangeRef?, done: @escaping (VScreen?) -> Void) {
        let files: VFiles
        if let change { files = change.files(p) } else if let d = VDiskFiles(p) { files = d } else { done(nil); return }
        let cacheKey = cacheKey(p, app: app, screen: screen, change: change, files: files)
        if let m = models[cacheKey] {
            modelOrder.removeAll { $0 == cacheKey }; modelOrder.append(cacheKey)
            done(m); return
        }
        if waiting[cacheKey] != nil { waiting[cacheKey]!.append(done); return }
        waiting[cacheKey] = [done]
        gens[cacheKey, default: 0] += 1
        let gen = gens[cacheKey]!
        let asked = now()                                   // 8.4.1 3: the count starts again from this time
        queue.async {
            let b = VBuild(p: p, app: app, files: files, change: change)
            let s = b.make(screen, cacheKey: cacheKey)
            let failure = b.gitFailure
            DispatchQueue.main.async {
                // 02 8.4.1: every build's outcome moves the key's wait, whether or not its generation is current
                if let failure { noteRetry(cacheKey, failure, asked: asked) } else { clearRetry(cacheKey) }
                if gens[cacheKey] == gen, let s, failure == nil {
                    models[cacheKey] = s
                    modelOrder.removeAll { $0 == cacheKey }; modelOrder.append(cacheKey)
                    while modelOrder.count > 4 { models.removeValue(forKey: modelOrder.removeFirst()) }
                }
                let ds = waiting.removeValue(forKey: cacheKey) ?? []
                for d in ds { d(s) }
            }
        }
    }

    // MARK: 02 8.4.1 a build git failed in

    /// per cacheKey, or a review tab's key (02 8.4.1 8): the builds in a row git failed in, when it may be read again, and the first failure's text;
    /// 16 keys at most (the oldest dropped). Main thread.
    nonisolated(unsafe) static var retries: [String: (n: Int, at: Double, text: String)] = [:]
    nonisolated(unsafe) static var retryOrder: [String] = []
    /// the first wait, in seconds (doubled for each failed build in a row, 600 at most); a scenario may shorten it
    nonisolated(unsafe) static var retryBase: Double = 30
    /// added to the clock when a wait is checked (scenarios only: a wait passes without waiting)
    nonisolated(unsafe) static var clockSkew: Double = 0
    /// the wait's clock, in seconds: CLOCK_MONOTONIC_RAW (it goes on while the machine sleeps and is not moved when the
    /// system's date and time are set) plus clockSkew. Not Date: a date set back would lengthen every wait by as much
    static func now() -> Double { Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1_000_000_000 + clockSkew }

    static func retryWait(_ n: Int) -> Double { min(retryBase * pow(2, Double(max(0, n - 1))), 600) }

    static func noteRetry(_ k: String, _ text: String, asked: Double) {
        // a build asked for 600 seconds or more after the last wait ended is counted from 1 again (measured from
        // when it was asked for, not when it ended: a build git keeps timing out in is long itself)
        let n = (retries[k].map { asked - $0.at >= 600 ? 0 : $0.n } ?? 0) + 1
        retries[k] = (n, now() + retryWait(n), text)
        retryOrder.removeAll { $0 == k }; retryOrder.append(k)
        while retryOrder.count > 16 { retries.removeValue(forKey: retryOrder.removeFirst()) }
    }

    static func clearRetry(_ k: String) {
        guard retries.removeValue(forKey: k) != nil else { return }
        retryOrder.removeAll { $0 == k }
    }

    /// whether a page of key `k` that git failed in may be read again now: its wait has passed (or the key was dropped),
    /// or a whole model of it is in the store
    static func retryDue(_ k: String) -> Bool {
        if models[k] != nil { return true }
        guard let e = retries[k] else { return true }
        return now() >= e.at
    }

    static func isStale(_ s: VScreen, done: @escaping (Bool) -> Void) {
        isStaleByInputs(s) { stale in
            // a model git failed in: read again once its key's wait has passed, or when a whole model of it is in the
            // store. It is not in models, so nothing is forgotten (moving gens would only drop a build under way)
            if !stale, s.gitFailure != nil, !s.cacheKey.isEmpty { done(retryDue(s.cacheKey)); return }
            // (a model with no key, the review's from VStore.build: the review fails on it instead, 8.4.1 8)
            done(stale)
        }
    }

    private static func isStaleByInputs(_ s: VScreen, done: @escaping (Bool) -> Void) {
        // the list's signature, on the main thread: the disk's for a model built from the disk; for a kept model of a
        // tree whose list has a part read from the disk, the same signature made again (no tree is rebuilt, no git)
        if s.files == nil {
            guard let d = VDiskFiles(s.project), d.listSig == s.listSig else { forget(s); done(true); return }
        } else if !s.cacheKey.isEmpty, s.listSig != s.filesKey {
            guard vListSig(s.filesKey, VDiskFiles(s.project)) == s.listSig else { forget(s); done(true); return }
        }
        queue.async(qos: .utility) {
            // stats only: the files the build read from a disk, whether each submodule is checked out, and the
            // checkout's index and HEAD log (not for a model git failed in: its key's wait reads it again, 8.4.1)
            var stale = s.deps.contains { vStampText(fileStamp($0.path)) != $0.stamp }
            if !stale { stale = s.subGits.contains { FileManager.default.fileExists(atPath: $0.path) != $0.exists } }
            if !stale, s.gitFailure == nil { stale = s.gitFiles.contains { vStampText(fileStamp($0.path)) != $0.stamp } }
            DispatchQueue.main.async {
                if stale { forget(s) }
                done(stale)
            }
        }
    }

    private static func forget(_ s: VScreen) {
        for (k, m) in models where m === s { models.removeValue(forKey: k); modelOrder.removeAll { $0 == k } }
        gens[s.cacheKey, default: 0] += 1
    }

    /// Synchronous, off the main thread (uses queue.sync; never call it on `queue`). Not cached.
    static func build(_ p: Project, app: JApp, screen: String, files: VFiles, change: VChangeRef? = nil) -> VScreen? {
        queue.sync { VBuild(p: p, app: app, files: files, change: change).make(screen, cacheKey: "") }
    }

    /// failed: the record store's place could not be had from git (02 8.4.1; the review's page fails on it)
    static func run(_ p: Project, app: JApp, screen: String, platform: String, failed: ((String) -> Void)? = nil) -> VRunRecord? {
        queue.sync { if case .run(let r) = record(located(p, app: app, failed: failed), screen: screen, platform: platform, kind: "run").read { return r }; return nil }
    }
    static func mutation(_ p: Project, app: JApp, screen: String, platform: String, failed: ((String) -> Void)? = nil) -> VMutationRecord? {
        queue.sync { if case .mutation(let r) = record(located(p, app: app, failed: failed), screen: screen, platform: platform, kind: "mutation").read { return r }; return nil }
    }
    static func recordFiles(_ p: Project, app: JApp, failed: ((String) -> Void)? = nil) -> [String] {
        queue.sync {
            guard let l = located(p, app: app, failed: failed) else { return [] }
            let names = ((try? FileManager.default.contentsOfDirectory(atPath: l.loc.dir)) ?? []).filter { parseRecordName($0) != nil }
            return names.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }.map { l.loc.dir + "/" + $0 }
        }
    }
}

// MARK: - debug output (02 §10.1)

func vModelDump(_ s: VScreen) -> [String] {
    func q(_ t: String) -> String { t.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: "\\n") }
    func st(_ x: VState) -> String { ["verified", "ineffective", "excluded", "unspecified", "unmeasured", "broken"][Int(x.rawValue)] }
    func ck(_ c: VCheck) -> String { ["o", "x", "-", "?"][Int(c.rawValue)] }
    func four(_ c: VChecks) -> String { ck(c.spec) + ck(c.test) + ck(c.detect) + ck(c.fresh) }
    func kind(_ k: VRecState.Kind) -> String { switch k { case .missing: return "missing"; case .unreadable: return "unreadable"; case .stale: return "stale"; case .fresh: return "fresh" } }
    func tag(_ t: VTag?) -> String { t == nil ? "-" : (t == .changed ? "changed" : "new") }
    func rk(_ k: VRow.Kind) -> String { switch k { case .branch: return "branch"; case .note: return "note"; case .excluded: return "excluded"; case .unitCase: return "unitCase"; case .uiCase: return "uiCase"; case .response: return "response" } }
    func pk(_ k: VPart.Kind) -> String { switch k { case .screen: return "screen"; case .method: return "method"; case .useCase: return "useCase"; case .helper: return "helper"; case .repository: return "repository"; case .api: return "api"; case .appWide: return "appWide" } }
    func vk(_ v: VPart.Verify) -> String { if case .byCallers(let ids) = v { return "byCallers(" + ids.joined(separator: ",") + ")" }; return vVerifyKey(v) }
    var out: [String] = []
    let c = s.counts()
    out.append("VSCREEN app=\(s.app.dir) screen=\(s.screen) record=\(s.recordScreen) spec=\(s.specRel) subs=\(s.subRels.count) platforms=\(s.platforms.isEmpty ? "-" : s.platforms.joined(separator: ",")) parts=\(s.parts.count) none=\(s.noneCount) total=\(c.total) verified=\(c.byState[0]) ineffective=\(c.byState[1]) excluded=\(c.byState[2]) unspecified=\(c.byState[3]) unmeasured=\(c.byState[4]) broken=\(c.byState[5])")
    out.append("VSTORE key=\(s.storeKey.isEmpty ? "-" : s.storeKey) found=\(s.storeFound ? 1 : 0)")
    for p in vPlatforms { if let r = s.records[p] {
        out.append("VPLAT \(p) run=\(kind(r.run)) hash=\(r.hash7 ?? "-") changed=\(r.changed.count) api=\(kind(r.api)) mutation=\(kind(r.mutation)) complete=\(r.mutationComplete ? 1 : 0) tests=\(r.testFile) passed=\(r.passed) failed=\(r.failed) total=\(r.total)")
    } }
    for p in vPlatforms { if let r = s.appRecords[p] { out.append("VAPP \(p) run=\(kind(r.run)) mutation=\(kind(r.mutation))") } }
    for x in s.parts {
        let n = x.counts().byState
        out.append("VPART \(x.id) col=\(x.column) kind=\(pk(x.kind)) verify=\(vk(x.verify)) rows=\(x.rows.count) v=\(n[0]) i=\(n[1]) x=\(n[2]) s=\(n[3]) u=\(n[4]) b=\(n[5]) declared=\(x.declared ? 1 : 0) tag=\(tag(x.tag)) name=\"\(q(x.name))\" label=\"\(q(x.label.map { oneLine($0, max: 48) } ?? ""))\"")
    }
    for x in s.parts {
        for r in x.rows {
            var line = "VROW \(x.id) \(r.key) kind=\(rk(r.kind)) state=\(st(r.state)) items=\(four(r.items))"
            if r.kind == .uiCase { for p in r.platforms { line += " \(p)=\(r.results[p]?.test ?? "none")" } }
            else if r.kind == .branch || r.kind == .unitCase { for p in r.platforms { if let c = r.checks[p], let res = r.results[p] { line += " \(p)=\(four(c)):\(st(res.state))" } } }
            out.append(line + " tag=\(tag(r.tag)) why=\"\(q(r.why))\"")
            for a in r.alsos {
                var l = "VALSO \(x.id) \(a.key) state=\(st(a.state))"
                for p in r.platforms { if let c = a.checks[p], let res = a.results[p] { l += " \(p)=\(four(c)):\(st(res.state))" } }
                out.append(l)
            }
        }
    }
    for x in s.parts { for r in x.elsewhere { out.append("VELSEWHERE \(x.id) \(r.key) by=\(r.excluded?.by ?? "") reason=\"\(q(r.excluded?.reason ?? ""))\"") } }
    for x in s.parts { for u in x.unspecified { out.append("VUNSPEC \(x.id) \(u.platform) \(u.rel):\(u.line) kind=\(u.kind)") } }
    for x in s.parts { for q in vPlatforms { if let i = x.impl[q] { out.append("VIMPL \(x.id) \(q) \(i.rel):\(i.startLine)-\(i.endLine)") } } }
    let pos = Dictionary(uniqueKeysWithValues: s.parts.enumerated().map { ($0.element.id, $0.offset) })
    for e in s.edges.sorted(by: { (pos[$0.from] ?? 0, pos[$0.to] ?? 0) < (pos[$1.from] ?? 0, pos[$1.to] ?? 0) }) {
        out.append("VEDGE \(e.from) \(e.to) \(e.inferred ? "dashed" : "solid") label=\"\(q(e.label ?? ""))\"")
    }
    for p in s.problems { out.append("VPROBLEM \(p)") }
    out.append("VWORK specs=\(s.work.specs) hashed=\(s.work.hashed) scanned=\(s.work.scanned) decoded=\(s.work.decoded)")
    out.append("VTIME ms=\(s.work.ms)")
    return out
}

// MARK: - scenario VMODEL (02 §10.2)

extension Scenario {
    func vmodel(_ done: @escaping () -> Void) {
        guard let app = p.apps.first(where: { $0.dir == cfg.str("VMODEL.app") }) else { say("VMODEL none app"); done(); return }
        // the apps' names as shown (03 15.4): dir (the top one ".") = name
        say("VAPPS " + p.apps.sorted { $0.dir < $1.dir }.map { "\($0.dir.isEmpty ? "." : $0.dir)=\($0.name)" }.joined(separator: " "))
        let screens = cfg.list("VMODEL.screens"), rounds = cfg.int("VMODEL.rounds", 1)
        let change = vModelChange()
        vWaitsLine()
        vSubFailLine()
        var prev: [String: VScreen] = [:]
        func check(_ s: VScreen, _ next: @escaping () -> Void) {
            let p = self.p
            DispatchQueue.global().async {
                var lines: [String] = []
                for q in vPlatforms where s.records[q] != nil {
                    let run = VStore.run(p, app: app, screen: s.recordScreen, platform: q)
                    let mut = VStore.mutation(p, app: app, screen: s.recordScreen, platform: q)
                    let loc = VStore.locate(appDir: app.dir.isEmpty ? p.top : p.top + "/" + app.dir, base: VStore.verifyBase)
                    func f(_ files: [VInputFile]?) -> String {
                        guard let files, let loc else { return "-" }
                        if case .fresh = VStore.freshness(files: files, repoRoot: loc.repoRoot, top: p.top) { return "fresh" }
                        return "stale"
                    }
                    lines.append("VFRESHCHECK \(q) run=\(f(run?.files)) api=\(f(run?.openapi)) mutation=\(f(mut?.files))")
                }
                DispatchQueue.main.async { for l in lines { say(l) }; next() }
            }
        }
        func round(_ n: Int) {
            self.vGitFailRound(n)
            var i = 0
            func step() {
                guard i < screens.count else {
                    if n < rounds {
                        say("STATE VMODEL-\(n)")
                        if handshake { pendingShot = { self.vRefreshList(n) { round(n + 1) } } } else { after(0.5) { self.vRefreshList(n) { round(n + 1) } } }
                    } else { self.vRecheckLine(app, change) { if let first = screens.first { self.vRecount(app, first, done) } else { done() } } }
                    return
                }
                let name = screens[i]; i += 1
                func load() {
                    self.vMem("\(name) start", kept: prev.count)
                    // VMODEL.recheck=1: the last round's build is counted too (02 9: no git for a checkout folder with no .git)
                    let counted = n == rounds && cfg.int("VMODEL.recheck", 0) == 1
                    func got(_ s: VScreen?) {
                        var calls = ""
                        if counted { vGitFailLock.lock(); calls = " calls=\(vGitCalls)"; vGitCounting = false; vGitFailLock.unlock() }
                        self.vIncompleteLine(s, name, app, change)
                        guard let s else {
                            if let d = VStore.lostCheckout(change) { say("VNOGIT screen=\(name) text='\(VText.failedText(board: true, lost: d, gitFailed: nil, rel: ""))'" + calls) }
                            say("VSCREEN app=\(app.dir) screen=\(name) none"); prev.removeValue(forKey: name); step(); return
                        }
                        self.vMem("\(name) built", kept: prev.count)
                        for l in vModelDump(s) { say(l) }
                        if rounds > 1 { prev[name] = s }
                        self.vMem("\(name) dumped", kept: prev.count)
                        self.vProbeFiles(app, name) {
                            self.vMem("\(name) probed", kept: prev.count)
                            check(s) { self.vMem("\(name) checked", kept: prev.count); step() }
                        }
                    }
                    if counted { vGitFailLock.lock(); vGitCounting = true; vGitCalls = 0; vGitCallsBy = [:]; vGitFailLock.unlock() }
                    if cfg.int("VMODEL.keyless", 0) == 1, let change {
                        // a model with no cache key, called as the review calls it (no tags are read)
                        let p = self.p
                        let files = change.files(p)                    // main thread
                        DispatchQueue.global().async {
                            let s = VStore.build(p, app: app, screen: name, files: files, change: nil)
                            DispatchQueue.main.async { got(s) }
                        }
                    } else {
                        VStore.load(p, app: app, screen: name, change: change, done: got)
                    }
                }
                if n > 1, let old = prev[name], cfg.int("VMODEL.race", 0) == n {
                    self.vRaceCheck(old, name, app, change) { _ in load() }
                } else if n > 1, cfg.int("VMODEL.retrycheck", 0) == 1 {
                    self.vRetryCheck(prev[name], name, app, change, load)
                } else if n > 1, let old = prev[name], cfg.int("VMODEL.gitcalls", 0) == 1 {
                    self.vStaleCounted(old, name, load)
                } else if n > 1, let old = prev[name] {
                    VStore.isStale(old) { stale in say("VSTALE screen=\(name) stale=\(stale ? 1 : 0)"); load() }
                } else { load() }
            }
            step()
        }
        round(1)
    }
}

/// 02 6.7: the response keys the OpenAPI document gives one operation (3-digit numbers, upper-case ranges; default
/// and others dropped). nil when no JSON document has it. On VStore.queue (V3 calls it inside VStore.queue.sync).
func vOpenAPIStatuses(_ files: VFiles, _ p: Project, _ app: JApp, _ verb: String, _ path: String) -> [String]? {
    vOpenAPIStatusesReading(files, p, app, verb, path) { _ in }
}

func vOpenAPIStatusesReading(_ files: VFiles, _ p: Project, _ app: JApp, _ verb: String, _ path: String, read: (String) -> Void) -> [String]? {
        var docs = files.list(under: app.apiDir + "/").filter { $0.lowercased().hasSuffix(".json") }.sorted()
        if docs.isEmpty, let h = p.apiHits(verb, path, app: app).first, h.rel.lowercased().hasSuffix(".json") { docs = [h.rel] }
        let want = normApiPath(path)
        for rel in docs {
            read(rel)
            let key = files.key + "|" + rel
            let st = files.stamp(rel)
            var table: [String: [String]]
            if let hit = VStore.openapiTables[key], hit.0 == st { table = hit.1 }
            else {
                table = [:]
                let failed = (files as? VTree)?.cache.totalFailures ?? 0
                if let d = files.read(rel, limit: 32 << 20), let root = JReader.parse(d), let paths = root["paths"], paths.k == .obj {
                    for (pk, pv) in paths.members where pv.k == .obj {
                        for (mk, mv) in pv.members {
                            guard let resp = mv["responses"], resp.k == .obj else { continue }
                            var sts: [String] = []
                            for k in resp.keys {
                                if VBuild.isStatus3(k) { sts.append(k) } else if VBuild.isRange(k) { sts.append(k.uppercased()) }
                            }
                            table[mk.uppercased() + " " + normApiPath(pk)] = sts
                        }
                    }
                }
                if ((files as? VTree)?.cache.totalFailures ?? 0) == failed {      // 02 8.4.1: not a read git failed in
                    VStore.remember(&VStore.openapiTables, &VStore.openapiOrder, key, (st, table), max: 4)
                }
            }
            if let hit = table[verb + " " + want] { return hit }
            let tail = table.keys.filter { k in
                let n = String(k.split(separator: " ", maxSplits: 1).last ?? "")
                return k.hasPrefix(verb + " ") && n.count > 1 && want.count > n.count && want.hasSuffix(n)
            }.sorted()
            if let k = tail.first { return table[k] }
        }
        return nil
}

/// A sum that is nil when an element is nil or the sum overflows (02 6.9: record integers go up to 2^53 - 1 each).
func vSum(_ xs: [Int?]) -> Int? {
    guard !xs.isEmpty else { return nil }
    var t = 0
    for x in xs {
        guard let x else { return nil }
        let (r, o) = t.addingReportingOverflow(x)
        if o { return nil }
        t = r
    }
    return t
}
