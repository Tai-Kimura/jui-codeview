import AppKit

// The change review's data (docs/verify/04-viewer-review.md 2, 7.2-7.5): changed files and their roles, the spec read
// before and after, the canonical forms, and the structural diff. Words live in VReviewText.

// MARK: - types (04 2)

struct VChangeFile {
    enum Role { case spec, texts, appSpec, layout, screenTest, generatedTest, harness, unitTest, mock, openapi, baseline, implementation, other }
    let rel: String
    let status: Character
    let added: Int, deleted: Int
    let role: Role
    let platform: String?
}

enum VCategory: Int, CaseIterable {
    case broken = 0, excluded, unverified, expected, ineffective, added
    var id: String { ["broken", "excluded", "unverified", "expected", "ineffective", "added"][rawValue] }
    var label: String { VReviewText.categoryLabels[rawValue] }
}

enum VDecision: String {
    case approve, fix, hold
    /// the action of its key (03 3.5.2) and the key's label (nil when it has none)
    var keyAction: KeyAction { switch self { case .approve: .reviewApprove; case .fix: .reviewSendBack; case .hold: .reviewHold } }
    var keyLabel: String? { KeyText.k(keyAction) }
}
struct VDecisionEntry { let d: VDecision; let at: Date }

struct VReviewItem {
    let key: String
    let category: VCategory
    let rule: String
    let screenKey: String
    let anchor: String
    let whereText: String
    let idText: String
    let before: String?
    let after: String
    let note: String
    let checks: [String]
    var evidence: String
    let content: String
    let related: [String]
    let specLoc: VLoc?
    let code: [VLoc]
    let state: VState?
    let platforms: [String]
    let screenOrder: Int, partOrder: Int, partName: String, pos: Int, alsoStatus: String
}

struct VDiffSize { var code: [String: (Int, Int)] = [:]; var codeOther: (Int, Int) = (0, 0); var spec: (Int, Int) = (0, 0) }
struct VTouch { var spec = false; var code: Set<String> = []; var isNew = false }

final class VReviewScreen {
    let app: JApp; let screen: String
    let appSpecRel: String?
    let screenKey: String
    var title: String
    var model: VScreen?
    var diff: VSpecDiff?
    var touch: [String: VTouch] = [:]
    var outside: [String: Int] = [:]
    var orphanHelpers: [String: VTouch] = [:]
    var unreadable: String?
    /// 7.2: an `_app` screen borrows another screen's model and uses only its appWide parts (and the _app records)
    var parts: [VPart] { screen == "_app" ? (model?.parts.filter { $0.kind == .appWide } ?? []) : (model?.parts ?? []) }
    var unreadableBefore = false           // 11: the before spec is the one that cannot be read (K5's rel gets 「（変更前）」)
    var before = VSpecSnap(), after = VSpecSnap()
    init(app: JApp, screen: String, appSpecRel: String?, screenKey: String, title: String) {
        self.app = app; self.screen = screen; self.appSpecRel = appSpecRel; self.screenKey = screenKey; self.title = title
    }
}

struct VNotice {
    enum Kind: String { case gone, unreadableSpec, records, uncommittedLayer, untracked, truncated, otherCode, stateFile }
    let kind: Kind; let text: String; let openChange: String?
}
struct VRestScreen { let screenKey: String; let title: String; let parts: Int; let rows: Int
                     let counts: [VState: Int]; let mark: VState?; let lines: [String]
                     var summary = "" }          // 8.3 L7's summary as buildRest computed it (with no row: verifyLabel counts)
struct VCodeGroup { enum Kind: String { case unspecified, excludedHandler, ineffective }
                    let kind: Kind; let name: String; let status: String?; let label: String
                    let lines: Int; let linesBy: [String: Int]; let locs: [VLoc]
                    var screen = ""                       // the touched screen's key (8.5.1 6: part of the group's identity)
                    var ident: String { [kind.rawValue, screen, name, status ?? ""].joined(separator: "\u{1F}") } }
struct VCodeToCheck { var groups: [VCodeGroup] = []; var total = 0; var existing = 0
                      var platforms: [String] = []; var unmeasured: [String] = [] }

final class VReview {
    var projectId = ""                   // 8.1: the project it was built for; decisions and checks use it, not `current`
    var unsavedSet = Set<String>()        // 9.3: keys whose decision could not be saved (kept from memory on a reload)
    var unsavedUndo = Set<String>()
    var firstChanged: [String: Int] = [:]  // rel -> the first changed line of the after tree (8.7: Enter on a file row)       // 9.3: keys whose removal could not be saved (the file's decision is not brought back)
    let change: VChange
    let builtAt: Date
    let before: VTree, after: VTree
    var files: [VChangeFile] = []; var filesTruncated = false
    var size = VDiffSize()
    var screens: [VReviewScreen] = []
    var unmapped: [VChangeFile] = []
    var skipped: [String: Int] = [:]
    var otherCode: [String] = []
    var items: [VReviewItem] = []
    var overflow = 0
    var blockers: [String] = []
    var notices: [VNotice] = []
    var rest: [VRestScreen] = []
    var code = VCodeToCheck()
    var author = VAuthor()
    var request = VRequest()
    var scanIncomplete = false
    var workSig = ""
    var decisions: [String: VDecisionEntry] = [:]
    var focus = 0
    var rebuilt: (at: Date, before: Int, after: Int, lost: Int)?
    var untrackedNames: [String] = []
    var otherScreensCut = 0
    /// 12 2.1 (6j): the author's session's last edit in the review's project, taken when the page is built (reviewReady):
    /// the header of an uncommitted change shows it, whichever project is current when it is laid out again
    var authorLast: Date?
    init(change: VChange, builtAt: Date, before: VTree, after: VTree) {
        self.change = change; self.builtAt = builtAt; self.before = before; self.after = after
    }
}

/// 9.3 / 10.1: what a page holds that review.json does not: the decisions whose save was refused or failed (their
/// keys in unsavedSet, their entries in decisions), the removals whose save failed (unsavedUndo), the K7 notices.
/// A tab whose rebuild failed keeps it (CodeDoc.reviewUnsaved) until a page is built again.
struct VUnsaved {
    let decisions: [String: VDecisionEntry], unsavedSet: Set<String>, unsavedUndo: Set<String>, notices: [VNotice]
    init(_ r: VReview) {
        decisions = r.decisions.filter { r.unsavedSet.contains($0.key) }
        unsavedSet = r.unsavedSet; unsavedUndo = r.unsavedUndo
        notices = r.notices.filter { $0.kind == .stateFile }
    }
}

enum VReviewResult { case ready(VReview), gone, failed(String), noCommit }

// MARK: - 7.4 canonical and shown forms

func vCanonString(_ s: String) -> String {
    var e = "\""
    for u in s.unicodeScalars {
        switch u {
        case "\"": e += "\\\""
        case "\\": e += "\\\\"
        case "\n": e += "\\n"
        case "\r": e += "\\r"
        case "\t": e += "\\t"
        default:
            if u.value < 0x20 { e += String(format: "\\u%04x", u.value) } else { e.unicodeScalars.append(u) }
        }
    }
    return e + "\""
}

/// 7.4.1: the form compared (object keys by code point; arrays in order; no spaces).
func canon(_ n: JNode?) -> String {
    guard let n else { return "null" }
    switch n.k {
    case .null: return "null"
    case .str: return vCanonString(n.s)
    case .num, .bool: return n.s
    case .arr: return "[" + n.vals.map { canon($0) }.joined(separator: ",") + "]"
    case .obj:
        let pairs = n.members.sorted { Array($0.0.unicodeScalars.map { $0.value }).lexicographicallyPrecedes($1.0.unicodeScalars.map { $0.value }) }
        return "{" + pairs.map { vCanonString($0.0) + ":" + canon($0.1) }.joined(separator: ",") + "}"
    }
}

/// 7.4.2: an object's members in the spec's order through vKVLine; "—" when empty; other values canon.
func vPairsOf(_ n: JNode?) -> String {
    guard let n, n.k != .null else { return VText.dash }
    if n.k == .obj { return n.members.isEmpty ? VText.dash : vKVLine(n.members) }
    return canon(n)
}

// MARK: - 7.3 the spec before and after

struct VSpecRow {
    let method: String; let n: Int
    let isNote: Bool; let noteText: String
    let when: JNode?, then: JNode?, baseline: JNode?
    let notes: String?
    let platforms: [String]?
    let also: [(op: String, statuses: [String])]
    let rel: String; let line: Int
}
struct VSpecExcl { let method: String; let op: String; let status: String; let by: String; let reason: String
                   let platforms: [String]?; let rel: String; let line: Int }
struct VSpecMethod { let name: String; let index: Int; let baseline: JNode?; let rows: [VSpecRow]
                     let excluded: [VSpecExcl]; let rel: String; let line: Int }
struct VSpecUnreached { let op: String; let reason: String; let platforms: [String]?; let rel: String; let line: Int }
struct VSpecUnit { let target: String; let name: String; let intent: String; let platforms: [String]?; let rel: String; let line: Int }
struct VSpecSnap {
    var exists = false; var unreadable: String?
    var type = ""; var platforms: [String]?
    var methods: [VSpecMethod] = []; var unreached: [VSpecUnreached] = []
    var conditions: [(name: String, witness: String)] = []
    var units: [VSpecUnit] = []
    var endpoints: [String: (verb: String, path: String)] = [:]
    var vmMethods: [String] = []; var classes: [String] = []
    var rules: [(id: String, canon: String, statuses: [String], verifiedBy: [String], reason: String, line: Int)] = []
}

private func vStrings(_ n: JNode?) -> [String]? {
    guard let n, n.k == .arr else { return nil }
    return n.vals.compactMap { $0.k == .str ? $0.s : nil }
}

/// 7.3: one tree's spec of a screen (or an app contracts spec).
func loadSpecSnap(_ tree: VTree, _ p: Project, app: JApp, rel: String) -> VSpecSnap {
    var s = VSpecSnap()
    guard let data = tree.read(rel, limit: 8 << 20) else {
        if tree.exists(rel) { s.exists = true; s.unreadable = VReviewText.unreadableBig }
        return s
    }
    s.exists = true
    guard (try? JSONSerialization.jsonObject(with: data)) != nil else { s.unreadable = VReviewText.unreadableJSON; return s }
    let b = VBuild(p: p, app: app, files: tree, change: nil)
    guard let top = b.readSpec(rel) else { s.unreadable = VReviewText.unreadableObject; return s }
    s.type = top.root["type"]?.s ?? ""
    s.platforms = vStrings(top.root["metadata"]?["platforms"])
    var sources = [top]
    if s.type == "screen_parent_spec" {
        sources = []
        let dir = (rel as NSString).deletingLastPathComponent
        for sub in top.root["subSpecs"]?.arr ?? [] {
            guard let f = sub["file"]?.s, !f.isEmpty else { continue }
            let cands = [normalizedRel(dir + "/" + f), normalizedRel(app.specDir + "/" + f)]
            guard let r = cands.first(where: { tree.exists($0) }) else { s.unreadable = VReviewText.subUnreadable(f, VReviewText.missingFile); return s }
            guard tree.read(r, limit: 8 << 20).flatMap({ try? JSONSerialization.jsonObject(with: $0) }) != nil, let sf = b.readSpec(r) else {
                s.unreadable = VReviewText.subUnreadable(r, VReviewText.unreadableJSON); return s
            }
            sources.append(sf)
        }
    }
    var seenMethods = Set<String>(), seenCond = Set<String>(), seenUnit = Set<String>()
    for f in sources {
        let bc = f.root["branchContracts"]
        for (name, m) in bc?["methods"]?.members ?? [] where seenMethods.insert(name).inserted {
            var rows: [VSpecRow] = []
            for (i, r) in (m["branches"]?.arr ?? []).enumerated() {
                let isNote = r["note"] != nil
                var also: [(op: String, statuses: [String])] = []
                for (k, v) in r["alsoStatuses"]?.members ?? [] {
                    let op = k.hasPrefix("api.") ? String(k.dropFirst(4)) : k
                    also.append((op, (vStrings(v) ?? []).sorted()))
                }
                rows.append(VSpecRow(method: name, n: i + 1, isNote: isNote, noteText: isNote ? (r["note"]?.s ?? "") : "",
                                     when: r["when"], then: r["then"], baseline: r["baseline"], notes: b.vText(f, r["notes"]),
                                     platforms: vStrings(r["platforms"]), also: also, rel: f.rel, line: r.line))
            }
            var excl: [VSpecExcl] = []
            for (opKey, statuses) in m["excludedOutcomes"]?.members ?? [] {
                let op = opKey.hasPrefix("api.") ? String(opKey.dropFirst(4)) : opKey
                for (st, d) in statuses.members {
                    excl.append(VSpecExcl(method: name, op: op, status: st, by: d["by"]?.s ?? "", reason: d["reason"]?.s ?? "",
                                          platforms: vStrings(d["platforms"]), rel: f.rel, line: d.line))
                }
            }
            s.methods.append(VSpecMethod(name: name, index: s.methods.count, baseline: m["baseline"], rows: rows, excluded: excl, rel: f.rel, line: m.line))
        }
        for (opKey, d) in bc?["unreachedOps"]?.members ?? [] {
            let op = opKey.hasPrefix("api.") ? String(opKey.dropFirst(4)) : opKey
            s.unreached.append(VSpecUnreached(op: op, reason: d["reason"]?.s ?? "", platforms: vStrings(d["platforms"]), rel: f.rel, line: d.line))
        }
        for (name, c) in bc?["conditions"]?.members ?? [] where seenCond.insert(name).inserted {
            s.conditions.append((name, canon(c["witness_true"]) + "\u{1f}" + canon(c["witness_false"])))
        }
        // 9: unitContracts, an object or an array
        let uc = f.root["unitContracts"]
        let blocks: [JNode] = uc.map { $0.k == .obj ? [$0] : $0.arr } ?? []
        for blk in blocks {
            let target = blk["target"]?.s ?? ""
            for cs in blk["cases"]?.arr ?? [] {
                let name = cs["name"]?.s ?? ""
                guard seenUnit.insert(target + "\u{1f}" + name).inserted else { continue }
                s.units.append(VSpecUnit(target: target, name: name, intent: b.vText(f, cs["intent"]) ?? "",
                                         platforms: vStrings(cs["platforms"]) ?? vStrings(blk["platforms"]), rel: f.rel, line: cs.line))
            }
            if !target.isEmpty && !s.classes.contains(target) { s.classes.append(target) }
        }
        // 10, 11: endpoints and names
        let df = f.root["dataFlow"]
        var owners: [String: [String]] = [:]
        var eps: [(owner: String, method: String, verb: String, path: String)] = []
        for sect in ["repositories", "useCases"] {
            for c in df?[sect]?.arr ?? [] {
                let owner = c["name"]?.s ?? ""
                if !owner.isEmpty && !s.classes.contains(owner) { s.classes.append(owner) }
                for m in c["methods"]?.arr ?? [] {
                    let mn = m["name"]?.s ?? ""
                    owners[mn, default: []].append(owner)
                    guard let ep = m["endpoint"]?.s else { continue }
                    let parts = ep.split(separator: " ", omittingEmptySubsequences: true)
                    guard parts.count == 2, parts[0].allSatisfy({ $0.isUppercase && $0.isASCII }) else { continue }
                    eps.append((owner, mn, String(parts[0]), String(parts[1])))
                }
            }
        }
        for e in eps {
            let op = Set(owners[e.method] ?? []).count > 1 ? e.owner + "." + e.method : e.method
            s.endpoints[op] = (e.verb, e.path)
        }
        for m in df?["viewModel"]?["methods"]?.arr ?? [] {
            let n = m.k == .str ? m.s : (m["name"]?.s ?? "")
            if !n.isEmpty && !s.vmMethods.contains(n) { s.vmMethods.append(n) }
        }
        for (name, _) in bc?["methods"]?.members ?? [] where !s.vmMethods.contains(name) { s.vmMethods.append(name) }
        // apiOutcomeRules (app contracts specs)
        for r in f.root["apiOutcomeRules"]?.arr ?? [] {
            s.rules.append((r["id"]?.s ?? "", canon(r), (vStrings(r["statuses"]) ?? []).sorted(), vStrings(r["verifiedBy"]) ?? [],
                            r["reason"]?.s ?? "", r.line))
        }
    }
    return s
}

// MARK: - 7.5 the structural diff

struct VRowChange {
    enum Kind { case added, removed, changed, platformsNarrowed, platformsWidened }
    let kind: Kind
    let method: String
    let before: VSpecRow?, after: VSpecRow?
    let platforms: [String]
    let thenChanged: Bool, baselineChanged: Bool
    let alsoAdded: [(op: String, statuses: [String])], alsoRemoved: [(op: String, statuses: [String])]
    let occurrence: Int
    var pairedExcl: [VSpecExcl] = []
    var pairedNote: VSpecRow?
}
struct VNoPlatformRow {
    let row: VSpecRow
    let occurrence: Int
    var formerly: VSpecRow?
}
struct VSpecDiff {
    var rows: [VRowChange] = []
    var moved = 0
    var methodsRemoved: [VSpecMethod] = []
    var methodBaseline: [(method: String, before: String, after: String, rows: Int)] = []
    var exclAdded: [VSpecExcl] = [], exclRemoved: [VSpecExcl] = []
    var exclChanged: [(before: VSpecExcl, after: VSpecExcl)] = []
    var unreachedAdded: [VSpecUnreached] = [], unreachedRemoved: [VSpecUnreached] = []
    var notesAdded: [VSpecRow] = []
    var noPlatform: [VNoPlatformRow] = []
    var conditions: [(name: String, before: String, after: String)] = []
    var unitAdded: [(VSpecUnit, [String])] = [], unitRemoved: [(VSpecUnit, [String])] = []
    var unitIntent: [(before: VSpecUnit, after: VSpecUnit)] = []
    var screenPlatformsDropped: [String] = [], screenPlatformsAdded: [String] = []
    var pc: [String] = []                  // 7.5.1 Pc = P(before) ∩ P(after): rows are matched and E(r) is taken on it
    var rulesAdded: [Int] = [], rulesWidened: [(Int, [String])] = []
    var specAdded = false, specRemoved = false
    var newMethods: Set<String> = [], newClasses: Set<String> = []
}

func vPlatOrder(_ xs: [String]) -> [String] { vPlatforms.filter { xs.contains($0) } }

/// The method's baseline overwritten by the row's (7.5.2 2.1).
func vEffBaseline(_ m: VSpecMethod?, _ r: VSpecRow) -> String {
    var d: [(String, JNode)] = []
    for (k, v) in m?.baseline?.members ?? [] { d.append((k, v)) }
    for (k, v) in r.baseline?.members ?? [] {
        if let i = d.firstIndex(where: { $0.0 == k }) { d[i] = (k, v) } else { d.append((k, v)) }
    }
    if d.isEmpty && r.baseline == nil && m?.baseline == nil { return "null" }
    let o = JNode(.obj, 0); o.keys = d.map { $0.0 }; o.vals = d.map { $0.1 }
    return canon(o)
}
func vCanonAlso(_ r: VSpecRow) -> String {
    r.also.sorted { $0.op < $1.op }.map { vCanonString($0.op) + ":" + "[" + $0.statuses.sorted().map { vCanonString($0) }.joined(separator: ",") + "]" }.joined(separator: ",")
}

func diffSpec(before b: VSpecSnap, after a: VSpecSnap, config: [String]?) -> VSpecDiff {
    var d = VSpecDiff()
    if !b.exists && a.exists { d.specAdded = true }
    if b.exists && !a.exists { d.specRemoved = true; return d }
    // 7.5.1
    let pb = vEffective(config: config, metadata: b.platforms), pa = vEffective(config: config, metadata: a.platforms)
    // only when both specs exist: a new spec that narrows its platforms drops nothing (7.5.1)
    if !d.specAdded {
        d.screenPlatformsDropped = pb.filter { !pa.contains($0) }
        d.screenPlatformsAdded = pa.filter { !pb.contains($0) }
    }
    let pc = pb.filter { pa.contains($0) }
    d.pc = pc
    func E(_ r: VSpecRow) -> [String] { guard let ps = r.platforms, !ps.isEmpty else { return pc }; return pc.filter { ps.contains($0) } }
    func noPlat(_ r: VSpecRow, _ px: [String]) -> Bool { guard let ps = r.platforms, !ps.isEmpty else { return false }; return !ps.contains { px.contains($0) } }
    let bm = Dictionary(b.methods.map { ($0.name, $0) }, uniquingKeysWith: { x, _ in x })
    let am = Dictionary(a.methods.map { ($0.name, $0) }, uniquingKeysWith: { x, _ in x })
    d.newMethods = Set(a.vmMethods.filter { !b.vmMethods.contains($0) })
    d.newClasses = Set(a.classes.filter { !b.classes.contains($0) })
    for m in b.methods where am[m.name] == nil { d.methodsRemoved.append(m) }
    // occurrence of (method, canon(when)) inside one tree
    func occ(_ rows: [VSpecRow], _ r: VSpecRow) -> Int {
        let w = canon(r.when)
        return rows.filter { !$0.isNote && canon($0.when) == w && $0.n < r.n }.count
    }
    let names = a.methods.map { $0.name } + b.methods.map { $0.name }.filter { am[$0] == nil }
    for name in names where !d.methodsRemoved.contains(where: { $0.name == name }) {
        let mb = bm[name], ma = am[name]
        let rb = mb?.rows ?? [], ra = ma?.rows ?? []
        // 7.5.1 1-2: rows for platforms the app does not have
        var used = Set<Int>()
        for r in ra where !r.isNote && noPlat(r, pa) {
            func pk(_ x: VSpecRow) -> String { canon(x.when) + "\u{1f}" + (x.platforms ?? []).map { vCanonString($0) }.joined(separator: ",") }
            let key = pk(r)
            if let j = rb.indices.first(where: { !used.contains($0) && !rb[$0].isNote && noPlat(rb[$0], pb) && pk(rb[$0]) == key }) {
                used.insert(j); continue
            }
            d.noPlatform.append(VNoPlatformRow(row: r, occurrence: occ(ra, r), formerly: nil))
        }
        // 7.5.2 1: the per-platform lists
        var LB: [String: [VSpecRow]] = [:], LA: [String: [VSpecRow]] = [:]
        var keySet = Set<String>()
        for r in rb where !r.isNote { for p in E(r) { let k = canon(r.when) + "\u{1}" + p; keySet.insert(k); LB[k, default: []].append(r) } }
        for r in ra where !r.isNote { for p in E(r) { let k = canon(r.when) + "\u{1}" + p; keySet.insert(k); LA[k, default: []].append(r) } }
        let keys = Array(keySet)
        func full(_ m: VSpecMethod?, _ r: VSpecRow) -> String { canon(r.then) + "\u{1f}" + vEffBaseline(m, r) + "\u{1f}" + vCanonAlso(r) }
        // 7.5.2 2: pair per key (when sorted, then platform order)
        var pairs: [String: (b: VSpecRow, a: VSpecRow, plats: [String])] = [:], pairOrder: [String] = []
        var onlyB: [String: (r: VSpecRow, plats: [String])] = [:], onlyBOrder: [String] = []
        var onlyA: [String: (r: VSpecRow, plats: [String])] = [:], onlyAOrder: [String] = []
        let sortedKeys = keys.sorted { x, y in
            let xs = x.split(separator: "\u{1}", omittingEmptySubsequences: false), ys = y.split(separator: "\u{1}", omittingEmptySubsequences: false)
            if xs[0] != ys[0] { return xs[0] < ys[0] }
            return (vPlatforms.firstIndex(of: String(xs[1])) ?? 9) < (vPlatforms.firstIndex(of: String(ys[1])) ?? 9)
        }
        for k in sortedKeys {
            let p = String(k.split(separator: "\u{1}", omittingEmptySubsequences: false)[1])
            let B = LB[k] ?? [], A = LA[k] ?? []
            var aUsed = Array(repeating: false, count: A.count), bUsed = Array(repeating: false, count: B.count)
            var matched: [(Int, Int)] = []
            for (i, br) in B.enumerated() {
                if let j = A.indices.first(where: { !aUsed[$0] && full(ma, A[$0]) == full(mb, br) }) { aUsed[j] = true; bUsed[i] = true; matched.append((i, j)) }
            }
            let bRest = B.indices.filter { !bUsed[$0] }, aRest = A.indices.filter { !aUsed[$0] }
            for (i, j) in zip(bRest, aRest) { matched.append((i, j)); bUsed[i] = true; aUsed[j] = true }
            for (i, j) in matched {
                let pk = "\(B[i].n)|\(A[j].n)"
                if pairs[pk] == nil { pairs[pk] = (B[i], A[j], []); pairOrder.append(pk) }
                pairs[pk]!.plats.append(p)
            }
            for i in B.indices where !bUsed[i] { let ok = "\(B[i].n)"; if onlyB[ok] == nil { onlyB[ok] = (B[i], []); onlyBOrder.append(ok) }; onlyB[ok]!.plats.append(p) }
            for j in A.indices where !aUsed[j] { let ok = "\(A[j].n)"; if onlyA[ok] == nil { onlyA[ok] = (A[j], []); onlyAOrder.append(ok) }; onlyA[ok]!.plats.append(p) }
        }
        // 7.5.3: the method baseline
        let methodBaseChanged = mb != nil && ma != nil && canon(mb!.baseline) != canon(ma!.baseline)
        if methodBaseChanged && !pairs.isEmpty {
            d.methodBaseline.append((name, vPairsOf(mb!.baseline), vPairsOf(ma!.baseline), ra.filter { !$0.isNote }.count))
        }
        for pk in pairOrder {
            let (br, ar, plats) = pairs[pk]!
            let thenCh = canon(br.then) != canon(ar.then)
            let baseCh = methodBaseChanged ? canon(br.baseline) != canon(ar.baseline) : vEffBaseline(mb, br) != vEffBaseline(ma, ar)
            func diffAlso(_ x: VSpecRow, _ y: VSpecRow) -> [(op: String, statuses: [String])] {
                var out: [(op: String, statuses: [String])] = []
                for e in y.also {
                    let old = Set(x.also.first { $0.op == e.op }?.statuses ?? [])
                    let add = e.statuses.filter { !old.contains($0) }.sorted()
                    if !add.isEmpty { out.append((e.op, add)) }
                }
                return out.sorted { $0.op < $1.op }
            }
            let added = diffAlso(br, ar), removed = diffAlso(ar, br)
            if !thenCh && !baseCh && added.isEmpty && removed.isEmpty { if br.n != ar.n { d.moved += 1 }; continue }
            d.rows.append(VRowChange(kind: .changed, method: name, before: br, after: ar, platforms: vPlatOrder(plats), thenChanged: thenCh,
                                     baselineChanged: baseCh, alsoAdded: added, alsoRemoved: removed, occurrence: occ(rb, br)))
        }
        for ok in onlyBOrder {
            let (r, plats) = onlyB[ok]!
            let full = E(r)
            d.rows.append(VRowChange(kind: Set(plats) == Set(full) ? .removed : .platformsNarrowed, method: name, before: r, after: nil,
                                     platforms: vPlatOrder(plats), thenChanged: false, baselineChanged: false, alsoAdded: [], alsoRemoved: [], occurrence: occ(rb, r)))
        }
        for ok in onlyAOrder {
            let (r, plats) = onlyA[ok]!
            let full = E(r)
            d.rows.append(VRowChange(kind: Set(plats) == Set(full) ? .added : .platformsWidened, method: name, before: nil, after: r,
                                     platforms: vPlatOrder(plats), thenChanged: false, baselineChanged: false, alsoAdded: [], alsoRemoved: [], occurrence: occ(ra, r)))
        }
        // 7.5.3: excludedOutcomes per platform over Pc
        func exclKey(_ e: VSpecExcl) -> String { e.method + "\u{1}" + e.op + "\u{1}" + e.status }
        func exclPlats(_ e: VSpecExcl) -> [String] { pc.filter { p in (e.platforms?.isEmpty ?? true) || e.platforms!.contains(p) } }
        let eb = mb?.excluded ?? [], ea = ma?.excluded ?? []
        for e in ea {
            if let o = eb.first(where: { exclKey($0) == exclKey(e) }) {
                if o.by != e.by || o.reason != e.reason || exclPlats(o) != exclPlats(e) { d.exclChanged.append((o, e)) }
            } else { d.exclAdded.append(e) }
        }
        for e in eb where !ea.contains(where: { exclKey($0) == exclKey(e) }) { d.exclRemoved.append(e) }
        // note rows: (method, noteText), matched in order
        var notesB = rb.filter { $0.isNote }
        for t in ra where t.isNote {
            if let i = notesB.firstIndex(where: { $0.noteText == t.noteText }) { notesB.remove(at: i) } else { d.notesAdded.append(t) }
        }
    }
    // 7.5.1 3: a removed or narrowed row that became a no-platform row
    for i in d.noPlatform.indices {
        let r = d.noPlatform[i].row
        if let j = d.rows.firstIndex(where: { ($0.kind == .removed || $0.kind == .platformsNarrowed) && $0.method == r.method && canon($0.before?.when) == canon(r.when) }) {
            d.noPlatform[i].formerly = d.rows[j].before
            d.rows.remove(at: j)
        }
    }
    // unreachedOps
    for u in a.unreached where !b.unreached.contains(where: { $0.op == u.op }) { d.unreachedAdded.append(u) }
    for u in b.unreached where !a.unreached.contains(where: { $0.op == u.op }) { d.unreachedRemoved.append(u) }
    // conditions
    for c in a.conditions { if let o = b.conditions.first(where: { $0.name == c.name }), o.witness != c.witness { d.conditions.append((c.name, o.witness, c.witness)) } }
    // unitContracts per platform
    func unitPlats(_ u: VSpecUnit) -> [String] { pc.filter { p in (u.platforms?.isEmpty ?? true) || u.platforms!.contains(p) } }
    for u in a.units {
        if let o = b.units.first(where: { $0.target == u.target && $0.name == u.name }) {
            let gone = unitPlats(o).filter { !unitPlats(u).contains($0) }, new = unitPlats(u).filter { !unitPlats(o).contains($0) }
            if !new.isEmpty { d.unitAdded.append((u, new)) }
            if !gone.isEmpty { d.unitRemoved.append((o, gone)) }
            if o.intent != u.intent { d.unitIntent.append((o, u)) }
        } else { d.unitAdded.append((u, unitPlats(u))) }
    }
    for o in b.units where !a.units.contains(where: { $0.target == o.target && $0.name == o.name }) { d.unitRemoved.append((o, unitPlats(o))) }
    // apiOutcomeRules
    for (i, r) in a.rules.enumerated() {
        if let o = b.rules.first(where: { $0.id == r.id }) {
            let wider = r.statuses.filter { !o.statuses.contains($0) }
            if !wider.isEmpty { d.rulesWidened.append((i, wider)) }
        } else { d.rulesAdded.append(i) }
    }
    // 7.5.4: removed rows paired with exclusions and notes
    for name in Set(d.rows.filter { $0.kind == .removed }.map { $0.method }) {
        let R = d.rows.indices.filter { d.rows[$0].kind == .removed && d.rows[$0].method == name }
        func opOf(_ r: VSpecRow?) -> (op: String, value: String)? {
            guard let w = r?.when, w.k == .obj else { return nil }
            for (k, v) in w.members where k.hasPrefix("api.") { return (String(k.dropFirst(4)), v.k == .str ? v.s : canon(v)) }
            return nil
        }
        func opMatch(_ x: String, _ y: String) -> Bool { x == y || x.split(separator: ".").last == y.split(separator: ".").last }
        for ri in R {
            guard let (op, value) = opOf(d.rows[ri].before) else { continue }
            let C = d.exclAdded.indices.filter { d.exclAdded[$0].method == name && opMatch(d.exclAdded[$0].op, op) }
            var got: [Int] = []
            let named = value.range(of: "(?:^|_)([1-5][0-9]{2})$", options: .regularExpression)
            if let m = named {
                let s = String(value[m].suffix(3))
                got = C.filter { d.exclAdded[$0].status == s || d.exclAdded[$0].status == String(s.prefix(1)) + "XX" }
            }
            // 4: only when the scenario name names no status (a named status with no exclusion is not paired)
            if named == nil && got.isEmpty && C.count == 1 && R.filter({ opOf(d.rows[$0].before).map { opMatch($0.op, op) } ?? false }).count == 1 { got = C }
            guard !got.isEmpty else { continue }
            d.rows[ri].pairedExcl = got.map { d.exclAdded[$0] }
            for i in got.sorted(by: >) { d.exclAdded.remove(at: i) }
        }
        for ri in R where d.rows[ri].pairedExcl.isEmpty {
            guard let rn = d.rows[ri].before?.n, let ti = d.notesAdded.firstIndex(where: { $0.method == name && $0.n == rn }) else { continue }
            d.rows[ri].pairedNote = d.notesAdded[ti]
            d.notesAdded.remove(at: ti)
        }
    }
    return d
}

// MARK: - 7.1 building a review (steps 1-7)

struct VReviewInput {
    let change: VChange
    let disk: VDiskFiles?
    let ai: AIChanges?
    let sessions: [VizSession]
    let author: (tip: String, author: VAuthor)?
    let now: Date
}

/// 7.2: the platform of a changed file.
func vFilePlatform(_ rel: String, _ app: JApp?) -> String? {
    if let app {
        if let r = app.ios, rel.hasPrefix(r + "/") { return "ios" }
        if let r = app.android, rel.hasPrefix(r + "/") { return "android" }
        if let r = app.web, rel.hasPrefix(r + "/") { return "web" }
    }
    let ext = (rel as NSString).pathExtension.lowercased()
    if ext == "swift" { return "ios" }
    if ext == "kt" { return "android" }
    if webScriptExts.contains(ext) { return "web" }
    return nil
}

func vIsTestPath(_ rel: String) -> Bool {
    let name = (rel as NSString).lastPathComponent
    return rel.contains("/tests/") || rel.contains("/test/") || rel.contains("Tests/") || rel.contains("/androidTest/")
        || rel.hasPrefix("tests/") || rel.hasPrefix("test/") || name.contains("Test") || name.contains(".test.")
}

/// 7.2: the role of one changed file. `head` reads the first bytes from the tree the file is in.
/// `head` returns the file's contents (the whole file; the @generated check looks at its first 1,024 bytes only).
func vFileRole(_ rel: String, _ p: Project, head: (String) -> Data?) -> VChangeFile.Role {
    let app = p.app(for: rel)
    let name = (rel as NSString).lastPathComponent
    let ext = (rel as NSString).pathExtension.lowercased()
    func generated() -> Bool {
        guard let d = head(rel) else { return false }
        let lines = String(decoding: d.prefix(1024), as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false).prefix(8)
        return lines.contains { $0.contains("@generated") }
    }
    if let app {
        if name == "contracts_coverage_baseline.json" && (rel as NSString).deletingLastPathComponent == app.specDir { return .baseline }
        if rel.hasSuffix(".spec.json") && rel.hasPrefix(app.specDir + "/") {
            if let d = head(rel), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], j["type"] as? String == "app_contracts_spec" { return .appSpec }
            return .spec
        }
        if rel.hasSuffix(".texts.yaml") && rel.hasPrefix(app.specDir + "/") { return .texts }
        if rel.hasPrefix(app.layoutsDir + "/") || rel.hasPrefix(app.stylesDir + "/") { return .layout }
    }
    if rel.hasSuffix(".test.json") { return .screenTest }
    if rel.hasSuffix(".mock.json") { return .mock }
    if isOpenAPICandidate(rel) { return .openapi }
    if let app, rel.hasPrefix(app.apiDir + "/"), ["json", "yaml", "yml"].contains(ext) { return .openapi }
    let genNames = name.hasSuffix(".branches.test.ts") || name.hasSuffix("BranchesTest.kt") || name.hasSuffix("BranchesTest.swift")
        || ["jsonui-branch-runtime.ts", "JsonuiBranchRuntime.kt", "JsonuiBranchRuntime.swift"].contains(name)
    if genNames && generated() { return .generatedTest }
    if name.hasSuffix("BranchHarness.kt") || name.hasSuffix("BranchHarness.swift") || ["branch-conditions.ts", "BranchConditions.kt", "BranchConditions.swift"].contains(name)
        || (rel.contains("/branch-harness/") && ext == "ts") { return .harness }
    if [".contract.test.ts", "ContractTest.kt", "ContractTests.swift", "ContractTests.kt", "ContractTest.swift"].contains(where: { name.hasSuffix($0) }) { return .unitTest }
    if let app, codeExts.contains(ext), !vIsTestPath(rel) {
        let roots: [String?] = (app.ios == nil && app.android == nil && app.web == nil) ? [app.dir, app.dir, app.dir] : [app.ios, app.android, app.web]
        let underIOS = ext == "swift" && roots[0].map { $0.isEmpty || rel.hasPrefix($0 + "/") } == true
        let underAndroid = ext == "kt" && rel.contains("/src/main/") && roots[1].map { $0.isEmpty || rel.hasPrefix($0 + "/") } == true
        let underWeb = webScriptExts.contains(ext) && rel.contains("/src/") && roots[2].map { $0.isEmpty || rel.hasPrefix($0 + "/") } == true
        if (underIOS || underAndroid || underWeb) && !generated() { return .implementation }
    }
    return .other
}

/// G13 / G20 output: path -> the after side's changed line ranges.
func vHunkRanges(_ out: String) -> [String: [ClosedRange<Int>]] {
    var res: [String: [ClosedRange<Int>]] = [:]
    var cur: String?
    for line in out.split(separator: "\n", omittingEmptySubsequences: false) {
        if line.hasPrefix("+++ ") {
            var s = String(line.dropFirst(4))
            if s.hasSuffix("\t") { s.removeLast() }          // git ends a name that holds a space with a TAB
            if s.hasPrefix("\"") && s.hasSuffix("\"") { s = vUnquoteC(String(s.dropFirst().dropLast())) }
            cur = s.hasPrefix("b/") ? String(s.dropFirst(2)) : (s == "/dev/null" ? nil : s)
            continue
        }
        guard line.hasPrefix("@@ "), let f = cur else { continue }
        // @@ -a,b +c,d @@
        guard let plus = line.split(separator: " ").first(where: { $0.hasPrefix("+") }) else { continue }
        let nums = plus.dropFirst().split(separator: ",").compactMap { Int($0) }
        guard let c = nums.first else { continue }
        let d = nums.count > 1 ? nums[1] : 1
        res[f, default: []].append(d > 0 ? c...(c + d - 1) : c...c)
    }
    return res
}

func vUnquoteC(_ s: String) -> String {
    var bytes: [UInt8] = []
    var it = Array(s.utf8)[...]
    while let c = it.popFirst() {
        guard c == UInt8(ascii: "\\"), let n = it.popFirst() else { bytes.append(c); continue }
        switch n {
        case UInt8(ascii: "n"): bytes.append(10)
        case UInt8(ascii: "t"): bytes.append(9)
        case UInt8(ascii: "\""), UInt8(ascii: "\\"): bytes.append(n)
        case UInt8(ascii: "0")...UInt8(ascii: "7"):
            var v = Int(n - 48)
            for _ in 0..<2 { if let m = it.first, m >= 48 && m <= 55 { v = v * 8 + Int(m - 48); it = it.dropFirst() } }
            bytes.append(UInt8(v & 0xff))
        default: bytes.append(n)
        }
    }
    return String(decoding: bytes, as: UTF8.self)
}

/// 7.6.1: a record's path as a project-relative path (nil when it leaves the project).
func vRecordRel(_ path: String, app: JApp, submodules: [String]) -> String? {
    let pre = submodules.filter { app.dir.hasPrefix($0 + "/") || app.dir == $0 }.max { $0.count < $1.count }.map { $0 + "/" } ?? ""
    let r = normalizedRel(pre + path)
    if r.hasPrefix("../") || r == ".." { return nil }
    return r
}

/// 7.6.2: a declaration's line range found by name (no parsing; comments and strings skipped as crumbCode does).
func vDeclExtent(_ bytes: [UInt8], lang: String, name: String, isClass: Bool) -> (start: Int, end: Int)? {
    let text = String(decoding: bytes, as: UTF8.self)
    let lines = text.components(separatedBy: "\n")
    let n = NSRegularExpression.escapedPattern(for: name)
    var pats: [String]
    if isClass { pats = ["\\b(?:class|struct|enum|object|actor|interface)\\s+\(n)\\b"] }
    else {
        switch lang {
        case "swift": pats = ["\\bfunc\\s+\(n)\\s*[(<]"]
        case "kt": pats = ["\\bfun\\s+(?:<[^>]*>\\s*)?\(n)\\s*[(<]"]
        default: pats = ["^\\s*(?:(?:public|private|protected|static|async|override)\\s+)*\(n)\\s*[(<]",
                         "^\\s*(?:(?:public|private|protected|static|readonly|override)\\s+)*\(n)\\s*=\\s*(?:async\\s*)?(?:\\([^)]*\\)|[A-Za-z_$][\\w$]*)\\s*=>",
                         "\\bfunction\\s+\(n)\\s*[(<]"]
        }
    }
    var declLine: Int?
    for pat in pats {
        guard let re = try? NSRegularExpression(pattern: pat, options: [.anchorsMatchLines]) else { continue }
        for (i, l) in lines.enumerated() where re.firstMatch(in: l, range: NSRange(l.startIndex..., in: l)) != nil { declLine = i; break }
        if declLine != nil { break }
    }
    guard let d = declLine else { return nil }
    // scan from the declaration: paren depth 0, the first "{" within 40 lines; comments and strings skipped
    var paren = 0, brace = 0, opened = false
    var inBlock = false
    for i in d..<lines.count {
        if !opened && i - d > 40 { return nil }
        let l = Array(lines[i].unicodeScalars)
        var j = 0
        var inStr: Unicode.Scalar? = nil
        while j < l.count {
            let c = l[j]
            if inBlock { if c == "*" && j + 1 < l.count && l[j + 1] == "/" { inBlock = false; j += 2; continue }; j += 1; continue }
            if let q = inStr { if c == "\\" { j += 2; continue }; if c == q { inStr = nil }; j += 1; continue }
            if c == "/" && j + 1 < l.count && l[j + 1] == "/" { break }
            if c == "/" && j + 1 < l.count && l[j + 1] == "*" { inBlock = true; j += 2; continue }
            if c == "\"" || (c == "'" && lang != "swift") || (c == "`" && lang == "ts") { inStr = c; j += 1; continue }
            if !opened {
                if c == "(" { paren += 1 } else if c == ")" { paren -= 1 }
                else if c == "=" && paren == 0 && lang == "kt" && !isClass && !(j + 1 < l.count && l[j + 1] == ">") {
                    // an expression body: the lines indented deeper than the declaration
                    let ind = lines[d].prefix { $0 == " " || $0 == "\t" }.count
                    var end = i
                    for k in (i + 1)..<lines.count {
                        let s = lines[k]
                        if s.trimmingCharacters(in: .whitespaces).isEmpty { continue }
                        if s.prefix(while: { $0 == " " || $0 == "\t" }).count > ind { end = k } else { break }
                    }
                    return (d + 1, end + 1)
                } else if c == "{" && paren == 0 { opened = true; brace = 1 }
            } else {
                if c == "{" { brace += 1 } else if c == "}" { brace -= 1; if brace == 0 { return (d + 1, i + 1) } }
            }
            j += 1
        }
    }
    return nil
}

/// 4.3 for one branch tip: the base, its merge-base and the number of commits (nil = not a change / unrelated).
/// A rebuilt change keeps the main checkout's path of the listed one.
func vKeepMain(_ old: VChange, _ new: VChange) -> VChange { var n = new; n.mainDir = old.mainDir; return n }

/// found nil: no base. failure: git failed (7.1 step 1 reports it as a failure, not as "gone").
func vBaseFor(_ r: String, tip: String) -> (found: (base: VBase, before: String, ahead: Int)?, failure: String?) {
    // 4.8: a read that fails is a failure of the re-check, not "no candidate"; after the first failure no more git is
    // started. G23 ends 128 when T has no upstream: an answer, only a negative status fails it (the listing's gTry)
    var failure: String?
    func line(_ a: [String], in dir: String) -> String {
        guard failure == nil else { return "" }
        let g = gitRead(a, in: dir)
        let isG23 = a.first == "rev-parse" && a.contains("--symbolic-full-name")
        if isG23 ? g.status < 0 : (!g.ok && g.status != 1) { failure = gitFailText(g, a, long: true); return "" }
        return g.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    // 1.3: T is M's branch (G2 in M's path); no M (a bare first record) means no T
    let lc = vListCheckoutsEx(r, previous: nil)
    if let f = lc.failureLong { return (nil, f) }
    let M = lc.list.first { $0.isMain }
    let T = M.map { line(["symbolic-ref", "--short", "-q", "HEAD"], in: $0.path) } ?? ""
    var cands: [(kind: VBase.Kind, name: String, sha: String)] = []
    if !T.isEmpty {
        let ts = line(["rev-parse", "--verify", "-q", "refs/heads/\(T)^{commit}"], in: r)
        if !ts.isEmpty { cands.append((.mainBranch, T, ts)) }
        let U = line(["rev-parse", "--abbrev-ref", "--symbolic-full-name", "\(T)@{upstream}"], in: r)
        if !U.isEmpty { let us = line(["rev-parse", "--verify", "-q", "\(U)^{commit}"], in: r); if !us.isEmpty { cands.append((.upstream, U, us)) } }
    }
    let oh = line(["symbolic-ref", "-q", "refs/remotes/origin/HEAD"], in: r)
    if oh.hasPrefix("refs/remotes/origin/") {
        let name = "origin/" + oh.dropFirst("refs/remotes/origin/".count)
        let sha = line(["rev-parse", "--verify", "-q", "\(name)^{commit}"], in: r)
        if !sha.isEmpty { cands.append((.originHead, name, sha)) }
    }
    if let f = failure { return (nil, f) }
    var seen = Set<String>(); cands = cands.filter { seen.insert($0.sha).inserted }
    guard !cands.isEmpty else { return (nil, nil) }
    var tried: [(name: String, ahead: Int?)] = []
    var best: (c: (kind: VBase.Kind, name: String, sha: String), mb: String, n: Int)?
    for c in cands {
        let g7 = gitRead(["merge-base", c.sha, tip], in: r)
        if !g7.ok && g7.status != 1 { return (nil, gitFailText(g7, ["merge-base", c.sha, tip], long: true)) }
        let mb = g7.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard mb.count == 40 else { tried.append((c.name, nil)); continue }
        let g8 = gitRead(["rev-list", "--count", "\(mb)..\(tip)"], in: r)
        guard g8.ok, let n = Int(g8.text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return (nil, gitFailText(g8, ["rev-list", "--count", "\(mb)..\(tip)"], long: true)) }
        tried.append((c.name, n))
        if best == nil || n < best!.n { best = (c, mb, n) }
    }
    guard let b = best, b.n > 0 else { return (nil, nil) }
    return ((VBase(kind: b.c.kind, name: b.c.name, sha: b.c.sha, tried: tried), b.mb, b.n), nil)
}

final class VReviewBuilder {
    let p: Project
    let input: VReviewInput
    let t0 = Date()
    var ch: VChange
    var r: VReview!
    var hunks: [String: [ClosedRange<Int>]] = [:]
    var hunkFailed = Set<String>()
    var hunkWhat: String?                   // the first diff -U0 that failed (gitFailWhat; 02 8.4.1)
    var runs: [String: VRunRecord] = [:]            // "<screenKey>|<platform>"
    var muts: [String: VMutationRecord] = [:]
    var logCommits: [VLogCommit]?
    var recordIndex: [String: [(screen: String, platform: String, sha256: String)]] = [:]
    var stoppedAt: String?
    /// 7.5.3 / E12: contracts baselines whose after file could not be read (shown like K5, no item)
    var baselineUnreadable: [(rel: String, why: String)] = []
    /// 7.14: building tags for one screen on VStore.queue: no records are read and no model is built.
    var tagMode = false

    init(_ p: Project, _ input: VReviewInput) { self.p = p; self.input = input; ch = input.change }

    /// a git call that failed in either tree or in a submodule's tree under them (02 8.4.1)
    func failure() -> String? {
        r.before.cache.anyFailureLong ?? r.after.cache.anyFailureLong ?? r.screens.lazy.compactMap { $0.model?.gitFailureLong }.first
            ?? recordFailure
    }
    /// the record store's place could not be had while the records were read (a change with no screen's model too)
    func noteRecordFailure(_ what: String) { recordFailure = recordFailure ?? "git からの読み取りに失敗しました（\(what)）" }
    func overTime(_ step: String) -> Bool {
        if stoppedAt != nil { return true }
        if Date().timeIntervalSince(t0) > 30 { stoppedAt = step; return true }
        return false
    }

    // step 1
    func recheck() -> VReviewResult? {
        func g5(_ ref: String) -> (ok: Bool, sha: String) {
            let a = ["rev-parse", "--verify", "-q", "\(ref)^{commit}"]
            let g = gitRead(a, in: ch.dir)
            if g.status == 1 || (g.ok && g.out.isEmpty) { return (true, "") }
            guard g.ok else { return (false, gitFailText(g, a, long: true)) }
            return (true, g.text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        // 7.1 1: every kind: the folder git runs in must still be a directory, and hold .git (without it git reads the
        // repository above: a removed worktree's leftover folder)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: ch.dir, isDirectory: &isDir), isDir.boolValue else { return .gone }
        guard FileManager.default.fileExists(atPath: ch.dir + "/.git") else { return .gone }
        switch ch.kind {
        case .branch:
            let t = g5("refs/heads/\(ch.branch ?? "")")
            guard t.ok else { return .failed(t.sha) }
            if t.sha.isEmpty { return .gone }
            // 7.1 1: the base is chosen again even when the tip did not move (merged or landed elsewhere → gone)
            let vb = vBaseFor(ch.dir, tip: t.sha)
            if let f = vb.failure { return .failed(f) }
            guard let b = vb.found else { return .gone }
            let g9 = gitRead(["cherry", b.base.sha, t.sha], in: ch.dir, maxBytes: 256 << 10, timeout: 2)
            let cl = g9.text.split(separator: "\n")
            if g9.ok && !cl.isEmpty && !cl.contains(where: { $0.hasPrefix("+ ") }) { return .gone }       // 4.5: landed
            let moved = t.sha != ch.tip
            ch = vKeepMain(ch, VChange(id: ch.id, kind: ch.kind, repo: ch.repo, dir: ch.dir, branch: ch.branch, target: ch.target, checkout: ch.checkout,
                         base: b.base, before: b.before, tip: t.sha, ahead: b.ahead, subject: ch.subject, tipTime: ch.tipTime,
                         fileCount: moved ? -1 : ch.fileCount, untracked: 0, plus: moved ? 0 : ch.plus, minus: moved ? 0 : ch.minus, old: ch.old))
        case .unpushed:
            let t = g5("refs/heads/\(ch.branch ?? "")"), u = g5(ch.base?.name ?? "")
            guard t.ok else { return .failed(t.sha) }
            guard u.ok else { return .failed(u.sha) }
            if t.sha.isEmpty || u.sha.isEmpty { return .gone }
            // a git failure is a failure, not "gone" (4.3, the last paragraph)
            let mbArgs = ["merge-base", u.sha, t.sha]
            let g7 = gitRead(mbArgs, in: ch.dir)
            if !g7.ok && g7.status != 1 { return .failed(gitFailText(g7, mbArgs, long: true)) }
            let mb = g7.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard mb.count == 40 else { return .gone }
            let rlArgs = ["rev-list", "--count", "\(mb)..\(t.sha)"]
            let g8 = gitRead(rlArgs, in: ch.dir)
            guard g8.ok else { return .failed(gitFailText(g8, rlArgs, long: true)) }
            guard let n = Int(g8.text.trimmingCharacters(in: .whitespacesAndNewlines)), n > 0 else { return .gone }
            ch = vKeepMain(ch, VChange(id: ch.id, kind: ch.kind, repo: ch.repo, dir: ch.dir, branch: ch.branch, target: ch.target, checkout: ch.checkout,
                         base: VBase(kind: .upstream, name: ch.base?.name ?? "", sha: u.sha, tried: []), before: mb, tip: t.sha, ahead: n,
                         subject: ch.subject, tipTime: ch.tipTime, fileCount: -1, untracked: 0, plus: 0, minus: 0, old: false))
        case .uncommitted:
            let h = g5("HEAD")
            guard h.ok else { return .failed(h.sha) }
            if h.sha.isEmpty { return .noCommit }          // no commit yet (or a HEAD that cannot be resolved): no page (7.1 1)
            ch = vKeepMain(ch, VChange(id: ch.id, kind: ch.kind, repo: ch.repo, dir: ch.dir, branch: ch.branch, target: ch.target, checkout: ch.checkout,
                         base: nil, before: h.sha, tip: h.sha, ahead: 0, subject: "", tipTime: .distantPast,
                         fileCount: ch.fileCount, untracked: ch.untracked, plus: ch.plus, minus: ch.minus, old: false))
        }
        return nil
    }

    // step 3
    var readFilesWhat: String?          // readFiles' failure as gitFailWhat (02 8.4.1)
    var recordFailure: String?          // the record store's place could not be had (02 8.4.1)
    var untrackedFailure: String?       // G18 failed in readFiles: the untracked names are unknown, not "none" (7.1 1)
    func readFiles() -> String? {
        let committed = ch.kind != .uncommitted
        let nsArgs = committed ? ["diff", "--no-renames", "--name-status", "-z", ch.before, ch.tip] : ["diff", "--no-renames", "--name-status", "-z", "HEAD"]
        let numArgs = committed ? ["diff", "--no-renames", "--numstat", "-z", ch.before, ch.tip] : ["diff", "--no-renames", "--numstat", "-z", "HEAD"]
        let ns = gitRead(nsArgs, in: ch.dir, maxBytes: 4 << 20, timeout: 10)
        guard ns.ok else { readFilesWhat = gitFailWhat(ns, nsArgs); return gitFailText(ns, nsArgs, long: true) }
        let num = gitRead(numArgs, in: ch.dir, maxBytes: 4 << 20, timeout: 10)
        guard num.ok else { readFilesWhat = gitFailWhat(num, numArgs); return gitFailText(num, numArgs, long: true) }
        let counts = vNumstat(num.out)
        let lead = ch.repo.isEmpty ? "" : ch.repo + "/"
        var list: [(Character, String)] = []
        var it = ns.out.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }[...]
        while let st = it.popFirst(), let path = it.popFirst() {
            var s = st.first ?? "M"
            if s == "T" { s = "M" }
            list.append((s, path))
        }
        if list.count > 20_000 { list = Array(list.prefix(20_000)); r.filesTruncated = true }
        // the heads for the role (spec type, @generated) from the tree the file is in
        let wantHead = list.filter { f in
            let n = (f.1 as NSString).lastPathComponent
            return f.1.hasSuffix(".spec.json") || n.hasSuffix(".branches.test.ts") || n.hasSuffix("BranchesTest.kt") || n.hasSuffix("BranchesTest.swift")
                || n.hasPrefix("jsonui-branch-runtime") || n.hasPrefix("JsonuiBranchRuntime") || codeExts.contains((f.1 as NSString).pathExtension.lowercased())
        }
        r.after.prefetchBlobs(wantHead.filter { $0.0 != "D" }.map { lead + $0.1 })
        r.before.prefetchBlobs(wantHead.filter { $0.0 == "D" }.map { lead + $0.1 })
        var codeHeads = 0
        for (st, path) in list {
            let rel = lead + path
            let ext = (rel as NSString).pathExtension.lowercased()
            let tree = st == "D" ? r.before : r.after
            let head: (String) -> Data? = { x in
                if codeExts.contains(ext) {
                    codeHeads += 1
                    if codeHeads > 2000 { return self.p.isGenerated(x, checkBanner: false) ? Data("@generated".utf8) : Data() }
                }
                return tree.read(x, limit: 8 << 20)        // the whole file: a spec's type is read from all of it (7.2 2)
            }
            let role = vFileRole(rel, p, head: head)
            let c = counts[path] ?? (0, 0)
            let plat = vFilePlatform(rel, p.app(for: rel))
            r.files.append(VChangeFile(rel: rel, status: st, added: c.0, deleted: c.1, role: role, platform: plat))
            if role == .spec || role == .appSpec || role == .texts { r.size.spec.0 += c.0; r.size.spec.1 += c.1 }
            else if role == .implementation, let q = plat { var x = r.size.code[q] ?? (0, 0); x.0 += c.0; x.1 += c.1; r.size.code[q] = x }
            else if codeExts.contains(ext) { r.size.codeOther.0 += c.0; r.size.codeOther.1 += c.1 }
            if role == .other, codeExts.contains(ext), !vIsTestPath(rel), !p.isGenerated(rel, checkBanner: false) { r.otherCode.append(rel) }
        }
        if !committed {
            let stArgs = ["status", "--porcelain", "-z", "--ignore-submodules=dirty"]
            let st = gitRead(stArgs, in: ch.dir, maxBytes: 4 << 20, timeout: 10)
            if st.ok {
                r.untrackedNames = st.out.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }.filter { $0.hasPrefix("?? ") }.map { lead + String($0.dropFirst(3)) }
            } else { untrackedFailure = gitFailText(st, stArgs, long: true) }
            // 12: the working tree's signature
            var sig = ns.out + num.out
            for f in r.files { sig.append(Data((r.after.stamp(f.rel) ?? "-").utf8)) }
            r.workSig = String(VStore.sha256Hex([UInt8](sig)).prefix(16))
        }
        return nil
    }

    /// G13 / G20 for the implementation files (200 a call).
    func readHunks() {
        let impl = r.files.filter { $0.role == .implementation && $0.status == "M" }
        let lead = ch.repo.isEmpty ? "" : ch.repo + "/"
        var i = 0
        while i < impl.count {
            let chunk = impl[i..<min(i + 200, impl.count)].map { String($0.rel.dropFirst(lead.count)) }; i += 200
            // G13 / G20: the output's form is fixed by the arguments (a user's diff settings cannot change it)
            let fixed = ["--no-ext-diff", "--no-textconv", "--no-color", "--src-prefix=a/", "--dst-prefix=b/"]
            let args = (ch.kind == .uncommitted ? ["diff", "--no-renames"] + fixed + ["-U0", "HEAD", "--"] : ["diff", "--no-renames"] + fixed + ["-U0", ch.before, ch.tip, "--"]) + chunk
            let g = gitRead(args, in: ch.dir, maxBytes: 4 << 20, timeout: 10)
            guard g.ok else {
                // too much output is an answer (such a diff stays too large when read again): those files are tagged
                // whole, not a failure; a timeout, a git that cannot start and an exit code are failures (02 8.4.1)
                if g.status != -3 { hunkWhat = hunkWhat ?? gitFailWhat(g, args) }
                for c in chunk { hunkFailed.insert(lead + c) }; continue
            }
            let got = vHunkRanges(g.text)
            for (k, v) in got { hunks[lead + k] = v }
            // a changed file whose "+++" header could not be read is taken as changed throughout, not as unchanged
            // only a file with changed lines (numstat) and no readable "+++" is whole; a mode-only change has none
            for c in chunk where got[c] == nil {
                if let f = impl.first(where: { $0.rel == lead + c }), f.added + f.deleted > 0 { hunkFailed.insert(lead + c) }
            }
        }
    }

    /// The file's number of lines in the after tree (a final newline does not start another line).
    func lineCount(_ rel: String) -> Int {
        guard let d = r.after.read(rel, limit: 8 << 20) else { return 1 }
        let n = d.reduce(0) { $0 + ($1 == 10 ? 1 : 0) }
        return d.last == 10 ? n : n + 1
    }

    /// 7.6 step 1.
    func ranges(_ f: VChangeFile) -> [ClosedRange<Int>] {
        switch f.status {
        case "A":
            return [1...max(1, lineCount(f.rel))]
        case "D": return []
        default:
            if hunkFailed.contains(f.rel) { return [1...max(1, lineCount(f.rel))] }
            return hunks[f.rel] ?? []
        }
    }

    func runRecord(_ s: VReviewScreen, _ q: String) -> VRunRecord? {
        if tagMode { return nil }
        let k = s.screenKey + "|" + q
        if let hit = runs[k] { return hit }
        if recordFailure != nil { return nil }
        let rec = VStore.run(p, app: s.app, screen: s.screen == "_app" ? "_app" : (s.model?.recordScreen ?? s.screen), platform: q, failed: noteRecordFailure)
        if let rec { runs[k] = rec }
        return rec
    }
    func mutationRecord(_ s: VReviewScreen, _ q: String) -> VMutationRecord? {
        let k = s.screenKey + "|" + q
        if let hit = muts[k] { return hit }
        let rec = VStore.mutation(p, app: s.app, screen: s.screen == "_app" ? "_app" : (s.model?.recordScreen ?? s.screen), platform: q, failed: noteRecordFailure)
        if let rec { muts[k] = rec }
        return rec
    }
}

extension VReviewBuilder {
    func pascal(_ s: String) -> String {
        s.split(whereSeparator: { $0 == "_" || $0 == "-" || $0 == "/" }).map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
    }

    /// 7.2: the touched screens (1-3; 4 is added by the code mapping).
    func touchedScreens() {
        var keys: [String: VReviewScreen] = [:]
        var order: [String] = []
        func add(_ app: JApp, _ screen: String, appSpecRel: String? = nil) -> VReviewScreen {
            let key = appSpecRel.map { app.dir + "|_app|" + $0 } ?? app.dir + "|" + screen
            if let s = keys[key] { return s }
            let title = appSpecRel.map { VReviewText.appWideScreen(($0 as NSString).lastPathComponent) } ?? (app.displayNames[screen] ?? screen)
            let s = VReviewScreen(app: app, screen: screen, appSpecRel: appSpecRel, screenKey: key, title: title)
            keys[key] = s; order.append(key)
            return s
        }
        for f in r.files {
            guard let app = p.app(for: f.rel) else { continue }
            switch f.role {
            case .spec, .texts:
                var id = String(f.rel.dropFirst(app.specDir.count + 1))
                for suf in [".spec.json", ".texts.yaml"] where id.hasSuffix(suf) { id = String(id.dropLast(suf.count)) }
                // a sub spec belongs to its parent
                let tree = f.status == "D" ? r.before : r.after
                if let d = tree.read(app.specPath(id), limit: 8 << 20), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                   j["type"] as? String == "screen_sub_spec" {
                    if let parent = vParentOf(app.specPath(id), app: app, tree: tree) { _ = add(app, parent); continue }
                }
                _ = add(app, id)
            case .appSpec: _ = add(app, "_app", appSpecRel: f.rel)
            default: if let (a, sc) = p.screen(for: f.rel) { _ = add(a, sc) }
            }
        }
        r.screens = order.map { keys[$0]! }
    }

    /// 02 4.1 3: the parent spec of a sub spec, resolved as 02 does: metadata.parentSpec tried in the sub's folder,
    /// its parent folder and specDir (with and without .spec.json), and only a screen_parent_spec whose subSpecs name
    /// the sub counts; else a parent among the candidates that names it.
    func vParentOf(_ subRel: String, app: JApp, tree: VTree) -> String? {
        func isParent(_ rel: String) -> Bool {
            guard let d = tree.read(rel, limit: 8 << 20), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  j["type"] as? String == "screen_parent_spec" else { return false }
            let dir = (rel as NSString).deletingLastPathComponent
            for sub in (j["subSpecs"] as? [[String: Any]]) ?? [] {
                guard let f = sub["file"] as? String else { continue }
                if normalizedRel(dir + "/" + f) == subRel || normalizedRel(app.specDir + "/" + f) == subRel { return true }
            }
            return false
        }
        func screenId(_ rel: String) -> String? {
            guard rel.hasPrefix(app.specDir + "/"), rel.hasSuffix(".spec.json") else { return nil }
            return String(rel.dropFirst(app.specDir.count + 1).dropLast(10))
        }
        if let d = tree.read(subRel, limit: 8 << 20), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
           let ps = (j["metadata"] as? [String: Any])?["parentSpec"] as? String, !ps.isEmpty {
            let dir = (subRel as NSString).deletingLastPathComponent
            let up = (dir as NSString).deletingLastPathComponent
            let names = ps.hasSuffix(".spec.json") ? [ps] : [ps, ps + ".spec.json"]
            for base in [dir, up, app.specDir] {
                for nm in names {
                    let rel = normalizedRel(base.isEmpty ? nm : base + "/" + nm)
                    if isParent(rel), let id = screenId(rel) { return id }
                }
            }
        }
        var cands = app.specs.map { app.specPath($0) }
        cands += r.files.filter { $0.rel.hasSuffix(".spec.json") && $0.rel.hasPrefix(app.specDir + "/") }.map { $0.rel }
        for c in Set(cands).sorted() where isParent(c) { if let id = screenId(c) { return id } }
        return nil
    }

    /// Steps 5-6: the spec before and after, the diff, the model.
    func readSpecs() {
        // 40 at most: screens with a spec change first, then app.dir and screen id
        let specKeys = Set(r.files.filter { $0.role == .spec || $0.role == .appSpec || $0.role == .texts }.compactMap { f in r.screens.first { s in f.rel.hasPrefix(s.app.specDir + "/") && (f.rel == s.app.specPath(s.screen) || f.rel == s.appSpecRel || f.rel == s.app.textsPath(s.screen)) }?.screenKey })
        r.screens.sort { a, b in
            let sa = specKeys.contains(a.screenKey), sb = specKeys.contains(b.screenKey)
            if sa != sb { return sa }
            return a.app.dir != b.app.dir ? a.app.dir < b.app.dir : a.screen < b.screen
        }
        if r.screens.count > 40 { r.otherScreensCut = r.screens.count - 40; r.screens = Array(r.screens.prefix(40)); r.blockers.append(VReviewText.blockScreens) }
        for s in r.screens {
            if overTime(VReviewText.stepSpecs) || failure() != nil { return }
            let rel = s.appSpecRel ?? s.app.specPath(s.screen)
            s.before = loadSpecSnap(r.before, p, app: s.app, rel: rel)
            s.after = loadSpecSnap(r.after, p, app: s.app, rel: rel)
            if let u = s.after.unreadable { s.unreadable = u; continue }
            // 11: a before spec that cannot be read (broken on the base) makes no diff: K5 and a blocker
            if let u = s.before.unreadable { s.unreadable = u; s.unreadableBefore = true; continue }
            if !s.before.exists && !s.after.exists { continue }
            let d = diffSpec(before: s.before, after: s.after, config: s.app.platformNames)
            s.diff = d
        }
        // models: the screens' own, then _app borrows one of the same app
        for s in r.screens where s.screen != "_app" && s.unreadable == nil {
            if overTime(VReviewText.stepModels) || failure() != nil { return }
            s.model = VStore.build(p, app: s.app, screen: s.screen, files: r.after, change: nil)
            if let m = s.model { s.title = m.title }
        }
        for s in r.screens where s.screen == "_app" && s.unreadable == nil {
            if let m = r.screens.first(where: { $0.app === s.app && $0.screen != "_app" && $0.model != nil })?.model { s.model = m; continue }
            for id in s.app.specs.sorted() {
                let rel = s.app.specPath(id)
                guard let d = r.after.read(rel, limit: 8 << 20), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
                let t = j["type"] as? String ?? ""
                if ["app_contracts_spec", "screen_parent_spec", "component_spec"].contains(t) { continue }
                if let m = VStore.build(p, app: s.app, screen: id, files: r.after, change: nil) { s.model = m; break }
            }
        }
    }
}

extension VReviewBuilder {
    func lang(_ rel: String) -> String {
        switch (rel as NSString).pathExtension.lowercased() { case "swift": return "swift"; case "kt": return "kt"; default: return "ts" }
    }
    func fresh(_ s: VReviewScreen, _ q: String) -> Bool {
        let recs = s.screen == "_app" ? s.model?.appRecords : s.model?.records
        return recs?[q]?.run == .fresh
    }

    /// 7.6.1: record files of the apps of `want` -> index[rel] += (screen, platform, sha256). 300 ms in all.
    func indexRecords(_ want: Set<String>, budget: inout Double) {
        guard !want.isEmpty, !tagMode, recordFailure == nil else { return }
        var byApp: [ObjectIdentifier: (JApp, [String])] = [:]
        for f in want { if let a = p.app(for: f) { byApp[ObjectIdentifier(a), default: (a, [])].1.append(f) } }
        for (_, (app, files)) in byApp {
            if recordFailure != nil { return }
            let pre = p.submodules.filter { app.dir.hasPrefix($0 + "/") || app.dir == $0 }.max { $0.count < $1.count }.map { $0 + "/" } ?? ""
            let needles = files.map { f in (f, Array(("\"" + (f.hasPrefix(pre) ? String(f.dropFirst(pre.count)) : f) + "\"").utf8), f.unicodeScalars.allSatisfy { $0.isASCII }) }
            for path in VStore.recordFiles(p, app: app, failed: noteRecordFailure).filter({ $0.hasSuffix(".run.json") }).prefix(600) {
                let t = Date()
                defer { budget += Date().timeIntervalSince(t) }
                if budget > 0.3 { r.scanIncomplete = true; return }
                guard let d = FileManager.default.contents(atPath: path) else { continue }
                let hit = needles.contains { n in !n.2 || d.withUnsafeBytes { b in memmem(b.baseAddress, b.count, n.1, n.1.count) != nil } }
                guard hit, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
                let scr = j["screen"] as? String ?? "", plat = j["platform"] as? String ?? ""
                for e in ((j["inputs"] as? [String: Any])?["files"] as? [[String: Any]]) ?? [] {
                    guard let ep = e["path"] as? String, let rel = vRecordRel(ep, app: app, submodules: p.submodules), want.contains(rel) else { continue }
                    recordIndex[rel, default: []].append((scr, plat, e["sha256"] as? String ?? ""))
                }
            }
        }
    }

    /// 7.6: implementation files -> parts.
    func mapCode() {
        var budget = 0.0
        let impl = r.files.filter { $0.role == .implementation }
        var noCand = Set<String>()
        var cands: [String: [VReviewScreen]] = [:]
        for f in impl {
            var c: [VReviewScreen] = []
            if let (a, sc) = p.screen(for: f.rel), let s = r.screens.first(where: { $0.app === a && $0.screen == sc }) { c.append(s) }
            let base = ((f.rel as NSString).lastPathComponent as NSString).deletingPathExtension
            for s in r.screens where !c.contains(where: { $0 === s }) && s.after.classes.contains(base) { c.append(s) }
            if let q = f.platform {
                for s in r.screens where !c.contains(where: { $0 === s }) {
                    if tagMode { if s.model?.parts.contains(where: { $0.impl[q]?.rel == f.rel }) == true { c.append(s) }; continue }
                    guard let rec = runRecord(s, q) else { continue }
                    if rec.files.contains(where: { $0.role == "implementation" && vRecordRel($0.path, app: s.app, submodules: p.submodules) == f.rel }) { c.append(s) }
                }
            }
            if c.isEmpty { noCand.insert(f.rel) }
            cands[f.rel] = c
        }
        indexRecords(noCand, budget: &budget)
        // 2.4: the screens that use a file per the index (8 at most) are added
        for f in impl where cands[f.rel]?.isEmpty == true {
            let users = Set((recordIndex[f.rel] ?? []).map { $0.screen })
            guard !users.isEmpty, users.count <= 8, let app = p.app(for: f.rel) else { continue }
            for sc in users.sorted() {
                var s = r.screens.first { $0.app === app && $0.screen == sc }
                if s == nil {
                    let ns = VReviewScreen(app: app, screen: sc, appSpecRel: nil, screenKey: app.dir + "|" + sc, title: app.displayNames[sc] ?? sc)
                    let rel = app.specPath(sc)
                    ns.before = loadSpecSnap(r.before, p, app: app, rel: rel); ns.after = loadSpecSnap(r.after, p, app: app, rel: rel)
                    ns.unreadable = ns.after.unreadable
                    if ns.unreadable == nil, let u = ns.before.unreadable { ns.unreadable = u; ns.unreadableBefore = true }
                    if ns.unreadable == nil { ns.diff = diffSpec(before: ns.before, after: ns.after, config: app.platformNames)
                        ns.model = VStore.build(p, app: app, screen: sc, files: r.after, change: nil); if let m = ns.model { ns.title = m.title } }
                    r.screens.append(ns); s = ns
                }
                cands[f.rel, default: []].append(s!)
            }
        }
        var unmappedExtra = Set<String>()
        for f in impl {
            if overTime(VReviewText.stepCode) || failure() != nil { return }
            let all = cands[f.rel] ?? []
            if all.isEmpty { r.unmapped.append(f); continue }
            let usable = all.filter { $0.unreadable == nil && $0.model != nil }
            if usable.isEmpty { for s in all { r.skipped[s.screenKey, default: 0] += 1 }; continue }
            let rs = ranges(f)
            let base = ((f.rel as NSString).lastPathComponent as NSString).deletingPathExtension
            var hitAny = false
            for s in usable {
                guard let m = s.model, let q = f.platform else { continue }
                // 4: the owners' ranges
                var owners: [(kind: String, name: String, start: Int, end: Int)] = []
                if fresh(s, q), let rec = runRecord(s, q) {
                    for e in rec.extents where vRecordRel(e.path, app: s.app, submodules: p.submodules) == f.rel {
                        owners.append((e.owner.isMethod ? "method" : "helper", e.owner.name, e.startLine, e.endLine))
                    }
                } else if tagMode, m.parts.contains(where: { $0.impl[q]?.rel == f.rel }) {
                    // 7.14 3: the ranges of the record s was built with
                    for part in s.parts { if let x = part.impl[q], x.rel == f.rel { owners.append((part.kind == .method ? "method" : "helper", part.name, x.startLine, x.endLine)) } }
                } else if let bytes = r.after.read(f.rel, limit: 8 << 20).map({ [UInt8]($0) }) {
                    let lg = lang(f.rel)
                    if base.hasPrefix(pascal(s.screen) + "ViewModel") {
                        for n in s.after.vmMethods { if let x = vDeclExtent(bytes, lang: lg, name: n, isClass: false) { owners.append(("method", n, x.start, x.end)) } }
                    }
                    var classNames = s.after.classes
                    if let rec = runRecord(s, q) { for e in rec.extents where !e.owner.isMethod && !classNames.contains(e.owner.name) { classNames.append(e.owner.name) } }
                    for n in classNames {
                        if let x = vDeclExtent(bytes, lang: lg, name: n, isClass: true) { owners.append(("helper", n, x.start, x.end)) }
                        else if base == n { owners.append(("helper", n, 1, Int.max)) }
                    }
                }
                // 5: owners whose range meets a changed range
                var inside = Set<Int>()
                for o in owners {
                    let hit = rs.contains { $0.overlaps(o.start...max(o.start, o.end)) }
                    for rr in rs { for l in rr where l >= o.start && l <= o.end { inside.insert(l) } }
                    guard hit || f.status == "D" else { continue }
                    let part = o.kind == "method" ? s.parts.first { $0.kind == .method && $0.name == o.name } : s.parts.first { $0.kind != .method && $0.name == o.name }
                    let whole = f.status == "A" && (o.start <= 1 && (o.end == Int.max || o.end >= (rs.first?.upperBound ?? 0)))
                    if let part {
                        var t = s.touch[part.id] ?? VTouch(); t.code.insert(q)
                        if whole && part.kind != .method { t.isNew = true }
                        s.touch[part.id] = t; hitAny = true
                    } else if o.kind != "method", runRecord(s, q)?.extents.contains(where: { !$0.owner.isMethod && $0.owner.name == o.name }) == true {
                        var t = s.orphanHelpers[o.name] ?? VTouch(); t.code.insert(q)
                        if whole { t.isNew = true }
                        s.orphanHelpers[o.name] = t; hitAny = true
                    }
                }
                if f.status == "D", let part = s.parts.first(where: { $0.name == base }) {
                    var t = s.touch[part.id] ?? VTouch(); t.code.insert(q); s.touch[part.id] = t; hitAny = true
                }
                // 6: ViewModel lines outside every owner
                if base.hasPrefix(pascal(s.screen) + "ViewModel") {
                    let n = rs.reduce(0) { $0 + $1.filter { !inside.contains($0) }.count }
                    if n > 0 { s.outside[q, default: 0] += n; hitAny = true }
                }
            }
            if !hitAny { r.unmapped.append(f); if !noCand.contains(f.rel) { unmappedExtra.insert(f.rel) } }
        }
        indexRecords(unmappedExtra, budget: &budget)
    }

    /// 7.7: the affected parts.
    func affected() {
        for s in r.screens {
            guard let m = s.model, let d = s.diff else {
                if let m = s.model { layoutTouch(s, m) }
                continue
            }
            func mark(_ part: VPart, spec: Bool = true) { var t = s.touch[part.id] ?? VTouch(); if spec { t.spec = true }; s.touch[part.id] = t }
            var methods = Set(d.rows.map { $0.method })
            methods.formUnion(d.exclAdded.map { $0.method }); methods.formUnion(d.exclRemoved.map { $0.method })
            methods.formUnion(d.exclChanged.map { $0.after.method }); methods.formUnion(d.methodBaseline.map { $0.method })
            methods.formUnion(d.methodsRemoved.map { $0.name }); methods.formUnion(d.noPlatform.map { $0.row.method })
            methods.formUnion(d.notesAdded.map { $0.method })
            let targets = Set(d.unitAdded.map { $0.0.target } + d.unitRemoved.map { $0.0.target } + d.unitIntent.map { $0.after.target })
            var ops = Set<String>()
            for rc in d.rows { for row in [rc.before, rc.after].compactMap({ $0 }) { for n in [row.when, row.then].compactMap({ $0 }) { for (k, _) in n.members where k.hasPrefix("api.") { ops.insert(String(k.dropFirst(4))) } } } }
            ops.formUnion(d.exclAdded.map { $0.op }); ops.formUnion(d.exclChanged.map { $0.after.op }); ops.formUnion(d.unreachedAdded.map { $0.op })
            let eps = Set(ops.compactMap { s.after.endpoints[$0] ?? s.before.endpoints[$0] }.map { "\($0.verb) \($0.path)" })
            for part in s.parts {
                switch part.kind {
                case .method: if methods.contains(part.name) { mark(part) }
                case .helper, .useCase, .repository, .appWide: if targets.contains(part.name) { mark(part) }
                case .api: if eps.contains(part.name) { mark(part) }
                default: break
                }
                if d.newMethods.contains(part.name) || d.newClasses.contains(part.name) || d.specAdded {
                    var t = s.touch[part.id] ?? VTouch(); t.isNew = true; s.touch[part.id] = t
                }
            }
            layoutTouch(s, m)
        }
    }

    func layoutTouch(_ s: VReviewScreen, _ m: VScreen) {
        let mine = r.files.filter { (($0.role == .layout || $0.role == .screenTest) && p.screen(for: $0.rel).map { $0.0 === s.app && $0.1 == s.screen } == true) }
        if !mine.isEmpty, let sp = s.parts.first(where: { $0.kind == .screen }) { var t = s.touch[sp.id] ?? VTouch(); t.spec = true; s.touch[sp.id] = t }
        for f in r.files where f.role == .unitTest {
            let n = (f.rel as NSString).lastPathComponent
            for part in s.parts where [.helper, .useCase, .repository, .appWide].contains(part.kind) && n.hasPrefix(part.name) {
                var t = s.touch[part.id] ?? VTouch(); if let q = f.platform { t.code.insert(q) }; s.touch[part.id] = t
            }
        }
    }
}

// MARK: - 8.5.1 code to check, 8.3 L7 unaffected parts, L3 notices

extension VReviewBuilder {
    func recs(_ s: VReviewScreen) -> [String: VRecState] { (s.screen == "_app" ? s.model?.appRecords : s.model?.records) ?? [:] }
    func affectedNames(_ s: VReviewScreen) -> Set<String> {
        var n = Set(s.touch.keys.compactMap { id in s.parts.first { $0.id == id }?.name })
        n.formUnion(s.orphanHelpers.keys)
        return n
    }
    func plat(_ q: String) -> String { vPlatformName(q) }
    func plats(_ qs: [String]) -> String { vPlatOrder(qs).map { vPlatformName($0) }.joined(separator: VText.dot) }

    /// 8.5.1. Also returns the excluded handlers per (method, status) for G1 and the ids N2 must not count.
    func buildCodeToCheck() -> (handled: [String: [String: Int]], handledIds: Set<String>) {
        var groups: [String: (kind: VCodeGroup.Kind, screen: String, name: String, status: String?, spans: [String: [ClosedRange<Int>]], first: [String: String])] = [:]
        var order: [String] = []
        var handledIds = Set<String>()
        var plats: [String] = [], unmeasured: [String] = []
        for s in r.screens {
            guard let m = s.model else { continue }
            let names = affectedNames(s)
            for q in m.platforms {
                let st = recs(s)[q]
                guard st?.run == .fresh, st?.unexecutedMeasured == true, let rec = runRecord(s, q) else { if !unmeasured.contains(q) { unmeasured.append(q) }; continue }
                if !plats.contains(q) { plats.append(q) }
                func addSpan(_ key: String, _ kind: VCodeGroup.Kind, _ name: String, _ status: String?, _ rel: String, _ lo: Int, _ hi: Int, _ text: String) {
                    if groups[key] == nil { groups[key] = (kind, s.screenKey, name, status, [:], [:]); order.append(key) }
                    let k = q + "\u{1}" + rel
                    groups[key]!.spans[k, default: []].append(lo...max(lo, hi))
                    if groups[key]!.first[k + "\u{1}\(lo)"] == nil { groups[key]!.first[k + "\u{1}\(lo)"] = text }
                }
                for b in rec.unexecuted where b.suppressedRule == nil && names.contains(b.owner.name) {
                    guard let rel = vRecordRel(b.path, app: s.app, submodules: p.submodules) else { continue }
                    let lo = b.start.line
                    let hi = b.lineOnly ? lo : ((b.end.column ?? 2) <= 1 && b.end.line > lo ? b.end.line - 1 : b.end.line)
                    let text = String(b.excerpt.split(separator: "\n").first ?? "").prefix(80)
                    var handler: String?
                    if b.owner.isMethod, let mth = s.after.methods.first(where: { $0.name == b.owner.name }) {
                        for e in mth.excluded where (e.by == "unreachable" || e.by == "unexpressible") && e.status.count == 3 && e.status.allSatisfy(\.isNumber)
                            && ((e.platforms?.isEmpty ?? true) || e.platforms!.contains(q)) {
                            if b.excerpt.range(of: "(?<![0-9A-Za-z_])\(e.status)(?![0-9A-Za-z_])", options: .regularExpression) != nil { handler = e.status; break }
                        }
                    }
                    if let st = handler {
                        handledIds.insert(q + "|" + b.id)
                        addSpan("h|\(s.screenKey)|\(b.owner.name)|\(st)", .excludedHandler, b.owner.name, st, rel, lo, hi, String(text))
                    } else {
                        addSpan("u|\(s.screenKey)|\(b.owner.name)", .unspecified, b.owner.name, nil, rel, lo, hi, String(text))
                    }
                }
                if st?.mutation == .fresh, let mut = mutationRecord(s, q) {
                    let weak = Set(s.parts.filter { p in s.touch[p.id] != nil && p.rows.contains { $0.state == .ineffective } }.map { $0.name })
                    for id in mut.mutantOrder {
                        guard let mu = mut.mutants[id], mu.status == .survived, weak.contains(mu.owner.name),
                              let rel = vRecordRel(mu.path, app: s.app, submodules: p.submodules) else { continue }
                        addSpan("w|\(s.screenKey)|\(mu.owner.name)", .ineffective, mu.owner.name, nil, rel, mu.line, mu.endLine, String(mu.before.split(separator: "\n").first ?? "").prefix(80).description)
                    }
                }
            }
        }
        var out: [VCodeGroup] = []
        var existing = 0
        var handled: [String: [String: Int]] = [:]
        for key in order {
            let g = groups[key]!
            var linesBy: [String: Int] = [:]
            var locs: [VLoc] = []
            for (k, spans) in g.spans {
                let parts = k.split(separator: "\u{1}").map(String.init)
                let q = parts[0], rel = parts[1]
                // the union of the spans
                var merged: [ClosedRange<Int>] = []
                for sp in spans.sorted(by: { $0.lowerBound < $1.lowerBound }) {
                    if let last = merged.last, sp.lowerBound <= last.upperBound + 1 { merged[merged.count - 1] = last.lowerBound...max(last.upperBound, sp.upperBound) }
                    else { merged.append(sp) }
                }
                let changed = r.files.first { $0.rel == rel }.map { ranges($0) } ?? []
                for sp in merged {
                    linesBy[q, default: 0] += sp.count
                    existing += sp.filter { l in !changed.contains { $0.contains(l) } }.count
                    let first = spans.filter { $0.lowerBound >= sp.lowerBound && $0.lowerBound <= sp.upperBound }.min { $0.lowerBound < $1.lowerBound }?.lowerBound ?? sp.lowerBound
                    locs.append(VLoc(rel: rel, line: sp.lowerBound, platform: q, text: g.first[k + "\u{1}\(first)"] ?? ""))
                }
            }
            let label: String
            switch g.kind { case .unspecified: label = VReviewText.codeUnspec(g.name); case .excludedHandler: label = VReviewText.codeExcl(g.name, g.status ?? ""); case .ineffective: label = VReviewText.codeIneffective(g.name) }
            let total = linesBy.values.reduce(0, +)
            var cg = VCodeGroup(kind: g.kind, name: g.name, status: g.status, label: label, lines: total, linesBy: linesBy, locs: locs)
            cg.screen = g.screen
            out.append(cg)
            if g.kind == .excludedHandler { for (q, n) in linesBy { handled[g.screen + "|" + g.name + "|" + (g.status ?? ""), default: [:]][q, default: 0] += n } }
        }
        let kindOrder: [VCodeGroup.Kind] = [.unspecified, .excludedHandler, .ineffective]
        out.sort { a, b in
            let ka = kindOrder.firstIndex(of: a.kind)!, kb = kindOrder.firstIndex(of: b.kind)!
            if ka != kb { return ka < kb }
            return a.lines != b.lines ? a.lines > b.lines : a.name < b.name
        }
        r.code = VCodeToCheck(groups: out, total: out.reduce(0) { $0 + $1.lines }, existing: existing, platforms: vPlatOrder(plats), unmeasured: vPlatOrder(unmeasured.filter { !plats.contains($0) }))
        return (handled, handledIds)
    }

    /// 8.3 L7.
    func buildRest() {
        let multi = r.screens.filter { $0.model != nil }.count > 1
        for s in r.screens {
            guard s.model != nil else { continue }
            let rest = s.parts.filter { s.touch[$0.id] == nil && (s.screen != "_app" || $0.kind == .appWide) }
            guard !rest.isEmpty else { continue }
            var counts: [VState: Int] = [:]
            var rows = 0
            for part in rest { let c = part.counts(); for (i, n) in c.byState.enumerated() where n > 0 { counts[VState(rawValue: UInt8(i))!, default: 0] += n }; rows += c.total }
            let hasNone = rest.contains { if case .none = $0.verify { return true }; return false }
            let hasUnm = rest.contains { if case .unmeasured = $0.verify { return true }; return false }
            var mark: VState?
            if (counts[.broken] ?? 0) + (counts[.ineffective] ?? 0) + (counts[.unspecified] ?? 0) > 0 || hasNone { mark = .ineffective }
            else if (counts[.unmeasured] ?? 0) > 0 || hasUnm { mark = .unmeasured }
            var summary: String
            let order: [VState] = [.verified, .ineffective, .excluded, .unspecified, .unmeasured, .broken]
            let idx: [VState: Int] = [.verified: 0, .ineffective: 1, .excluded: 2, .unspecified: 3, .unmeasured: 4, .broken: 5]
            if rows > 0 && counts.keys.allSatisfy({ $0 == .verified }) && mark == nil { summary = VReviewText.restAllVerified }
            else if rows > 0 { summary = order.compactMap { st in counts[st].map { VReviewText.restCount(VReviewText.restWords[idx[st]!], $0) } }.joined(separator: "、") }
            else {
                var byLabel: [(String, Int)] = []
                for part in rest { if let i = byLabel.firstIndex(where: { $0.0 == part.verifyLabel }) { byLabel[i].1 += 1 } else { byLabel.append((part.verifyLabel, 1)) } }
                summary = byLabel.map { VReviewText.restCount($0.0, $0.1) }.joined(separator: "、")
            }
            var text = VReviewText.restLine(rest.count, rows) + ": " + summary
            if multi { text = s.title + ": " + text }
            let lines = rest.map { part -> String in
                let name = part.label.flatMap { $0.isEmpty ? nil : $0 } ?? part.name
                guard !part.rows.isEmpty else { return name + ": " + part.verifyLabel }
                let unit = part.kind == .method ? VReviewText.unitBranch : (part.kind == .api ? VReviewText.unitResponse : VReviewText.unitCase)
                return name + ": " + part.verifyLabel + " \(part.rows.count) " + unit
            }
            r.rest.append(VRestScreen(screenKey: s.screenKey, title: s.title, parts: rest.count, rows: rows, counts: counts, mark: mark, lines: lines, summary: summary))
        }
    }

    /// 8.3 L3 (K6 and K7 come from the page).
    func buildNotices() {
        for b in baselineUnreadable { r.notices.append(VNotice(kind: .unreadableSpec, text: VReviewText.kSpec(b.rel, b.why), openChange: nil)) }
        for s in r.screens {
            if let u = s.unreadable {
                let rel = (s.appSpecRel ?? s.app.specPath(s.screen)) + (s.unreadableBefore ? VReviewText.beforeMark : "")
                var t = VReviewText.kSpec(rel, u)
                if let n = r.skipped[s.screenKey], n > 0 { t += VReviewText.kSkipped(n) }
                r.notices.append(VNotice(kind: .unreadableSpec, text: t, openChange: nil))
                if !r.blockers.contains(VReviewText.blockSpec(rel)) { r.blockers.insert(VReviewText.blockSpec(rel), at: 0) }
            }
        }
        for s in r.screens where s.unreadable == nil {
            guard let m = s.model else {
                if s.after.exists {
                    var t = VReviewText.k2NoModel(s.title)
                    if let n = r.skipped[s.screenKey], n > 0 { t += VReviewText.kSkipped(n) }
                    r.notices.append(VNotice(kind: .records, text: t, openChange: nil))
                }
                continue
            }
            var parts: [String] = []
            for q in m.platforms {
                guard let st = recs(s)[q] else { parts.append(VReviewText.recMissing(plat(q))); continue }
                switch st.run {
                case .missing: parts.append(VReviewText.recMissing(plat(q))); continue
                case .unreadable: parts.append(VReviewText.recUnreadable(plat(q))); continue
                case .stale:
                    let names = st.changed.prefix(2).map { ($0 as NSString).lastPathComponent }.joined(separator: VText.dot)
                    parts.append(VReviewText.recStale(plat(q), names + (st.changed.count > 2 ? VReviewText.recFilesMore(st.changed.count - 2) : ""))); continue
                case .fresh: break
                }
                switch st.mutation {
                case .missing: parts.append(VReviewText.mutMissing(plat(q)))
                case .unreadable: parts.append(VReviewText.mutUnreadable(plat(q)))
                case .stale: parts.append(VReviewText.mutStale(plat(q)))
                case .fresh: if !st.mutationComplete { parts.append(VReviewText.mutCut(plat(q))) }
                }
            }
            if !parts.isEmpty { r.notices.append(VNotice(kind: .records, text: VReviewText.k2(s.title, parts.joined(separator: "、")), openChange: nil)) }
        }
        // K1: the branch's worktree has uncommitted edits
        if ch.kind == .branch, let co = ch.checkout, !co.isMain {
            let g = gitRead(["status", "--porcelain", "-z", "--ignore-submodules=dirty"], in: co.path, maxBytes: 4 << 20, timeout: 10)
            if g.ok {
                var n = 0, skip = false
                for el in g.out.split(separator: 0) {
                    if skip { skip = false; continue }
                    let e = String(decoding: el, as: UTF8.self)
                    if !e.hasPrefix("??") { n += 1 }
                    if e.first == "R" || e.first == "C" { skip = true }
                }
                if n > 0 { r.notices.append(VNotice(kind: .uncommittedLayer, text: VReviewText.kLayer(co.shownKey, n), openChange: "w|\(ch.repo)|\(co.key)")) }
            }
        }
        if ch.kind == .uncommitted && !r.untrackedNames.isEmpty {
            let names = r.untrackedNames.prefix(3).joined(separator: "、") + (r.untrackedNames.count > 3 ? VReviewText.andMore(r.untrackedNames.count - 3) : "")
            r.notices.append(VNotice(kind: .untracked, text: VReviewText.kUntracked(r.untrackedNames.count, names), openChange: nil))
        }
        var trunc: [String] = []
        if r.filesTruncated { trunc.append(VReviewText.kTruncFiles) }
        if r.otherScreensCut > 0 { trunc.append(VReviewText.kTruncScreens(r.otherScreensCut)) }
        if r.scanIncomplete { trunc.append(VReviewText.kTruncScan) }
        if !trunc.isEmpty { r.notices.append(VNotice(kind: .truncated, text: trunc.joined(separator: "\n"), openChange: nil)) }
        if !r.otherCode.isEmpty {
            let names = r.otherCode.prefix(3).joined(separator: "、") + (r.otherCode.count > 3 ? VReviewText.andMore(r.otherCode.count - 3) : "")
            r.notices.append(VNotice(kind: .otherCode, text: VReviewText.kOther(r.otherCode.count, names), openChange: nil))
        }
    }
}

// MARK: - 5.4 the request

/// 5.4: the body of a peer's message: what lies between the first <cross-session-message …> line and
/// </cross-session-message>, cut before a line that is only <artifact-content-authored-by-others/>, trimmed. With no
/// such tag, the whole text. The second value is the opening tag's from-name, when it has one.
func vPeerBody(_ s: String) -> (String, String?) {
    var ls = s.components(separatedBy: "\n")
    guard let open = ls.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("<cross-session-message") }) else {
        return (s.trimmingCharacters(in: .whitespacesAndNewlines), nil)
    }
    var from: String?
    let tag = ls[open]
    if let r = tag.range(of: "from-name=\""), let e = tag[r.upperBound...].firstIndex(of: "\"") {
        let v = String(tag[r.upperBound..<e])
        if !v.isEmpty { from = v }
    }
    ls = Array(ls[(open + 1)...])
    if let close = ls.firstIndex(where: { $0.contains("</cross-session-message>") }) {
        let before = ls[close].components(separatedBy: "</cross-session-message>")[0]
        ls = Array(ls[..<close]) + (before.trimmingCharacters(in: .whitespaces).isEmpty ? [] : [before])
    }
    if let cut = ls.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "<artifact-content-authored-by-others/>" }) {
        ls = Array(ls[..<cut])
    }
    return (ls.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines), from)
}

func readRequest(_ transcript: String?, before t0: Date?, uncommitted: Bool) -> VRequest {
    var q = VRequest()
    guard let transcript else { q.missing = VReviewText.reqNoSession; return q }
    guard let t0 else { q.missing = VReviewText.reqNoTime; return q }
    guard let fh = FileHandle(forReadingAtPath: transcript) else { q.missing = VReviewText.reqNoTranscript; return q }
    defer { try? fh.close() }
    let size = (try? fh.seekToEnd()) ?? 0
    var pos = size
    var carry = Data()
    var read: UInt64 = 0
    let userNeedle = Data("\"type\":\"user\"".utf8), queued = Data("\"queued_command\"".utf8)
    func take(_ line: Data) -> Bool {
        guard line.count < 8 << 20, line.range(of: userNeedle) != nil || line.range(of: queued) != nil,
              let j = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let ts = j["timestamp"] as? String, let at = parseISO(ts), at < t0 else { return false }
        if j["isSidechain"] as? Bool == true || j["isCompactSummary"] as? Bool == true { return false }
        func textOf(_ c: Any?) -> String? {
            if let s = c as? String { return s }
            if let a = c as? [[String: Any]] {
                let texts = a.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }
                return texts.isEmpty ? nil : texts.joined(separator: "\n")
            }
            return nil
        }
        func unchannel(_ s: String) -> String {
            var ls = s.components(separatedBy: "\n")
            if ls.first?.hasPrefix("<channel ") == true { ls.removeFirst() }
            if ls.last?.trimmingCharacters(in: .whitespaces) == "</channel>" { ls.removeLast() }
            return ls.joined(separator: "\n")
        }
        var kind: VRequest.Kind?
        var body: String?
        var from: String?
        // 5.4: a peer's message is wrapped by the CLI; the request is what the other session wrote
        func unpeer(_ s: String) -> String {
            let (b, f) = vPeerBody(s)
            from = f
            return b
        }
        let type = j["type"] as? String
        if type == "user" {
            let origin = (j["origin"] as? [String: Any])?["kind"] as? String
            let content = textOf((j["message"] as? [String: Any])?["content"])
            switch origin {
            case "human"?: kind = .human; body = content
            case nil: if j["isMeta"] as? Bool != true { kind = .human; body = content }
            case "channel"?:
                if let c = content { body = unchannel(c); kind = body!.components(separatedBy: "\n").first == VReviewText.agentMark ? .agent : .vizPage }
            case "peer"?: kind = .agent; body = content.map(unpeer)
            default: return false
            }
        } else if type == "attachment", let a = j["attachment"] as? [String: Any], a["type"] as? String == "queued_command", a["commandMode"] as? String == "prompt" {
            let origin = (a["origin"] as? [String: Any])?["kind"] as? String
            let prompt = textOf(a["prompt"])
            switch origin {
            case "channel"?: if let c = prompt { body = unchannel(c); kind = body!.components(separatedBy: "\n").first == VReviewText.agentMark ? .agent : .vizPage }
            case "peer"?: kind = .agent; body = prompt.map(unpeer)
            case "human"?: kind = .human; body = prompt
            case nil: if j["isMeta"] as? Bool == true { return false }; kind = .human; body = prompt     // as the user rows (5.4)
            default: return false                                                                         // a kind the table does not take
            }
        } else { return false }
        guard let k = kind, let b = body else { return false }
        let trimmed = b.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return false }
        for pre in transcriptSkippedHeads where trimmed.hasPrefix(pre) { return false }
        q.kind = k
        q.from = from
        q.chars = b.count
        q.truncated = b.count > 20_000
        q.text = q.truncated ? String(b.prefix(20_000)) : b
        q.at = at
        return true
    }
    while pos > 0 {
        if read > 32 << 20 { q.missing = VReviewText.reqTooFar; return q }
        let n = min(UInt64(256 << 10), pos)
        pos -= n
        try? fh.seek(toOffset: pos)
        let chunk = fh.readData(ofLength: Int(n))
        read += n
        var buf = chunk + carry
        var lines = buf.split(separator: 10, omittingEmptySubsequences: false).map { Data($0) }
        if pos > 0 { carry = lines.first ?? Data(); lines.removeFirst() } else { carry = Data() }
        buf = Data()
        for l in lines.reversed() where !l.isEmpty { if take(l) { return q } }
    }
    q.missing = uncommitted ? VReviewText.reqNoneBeforeEdit : VReviewText.reqNoneBeforeCommit
    return q
}

// MARK: - 7.8-7.13 the items

private let vStateRank: [VState: Int] = [.broken: 0, .ineffective: 1, .unmeasured: 2, .unspecified: 3, .excluded: 4, .verified: 5]

extension VReviewBuilder {
    struct Ctx { let s: VReviewScreen; let order: Int }

    func partTitle(_ part: VPart?) -> String? { part.map { ($0.label?.isEmpty == false ? $0.label! : $0.name) } }
    /// 7.5.1: Pc = P(before) ∩ P(after) (the diff's); without a diff, P(after). E(r) = Pc ∩ r.platforms.
    func pcOf(_ s: VReviewScreen, _ d: VSpecDiff) -> [String] {
        s.diff != nil ? d.pc : vEffective(config: s.app.platformNames, metadata: s.after.platforms)
    }
    func methodPart(_ s: VReviewScreen, _ name: String) -> VPart? { s.parts.first { $0.kind == .method && $0.name == name } }
    func partNamed(_ s: VReviewScreen, _ name: String) -> VPart? { s.parts.first { $0.name == name } }
    func apiPart(_ s: VReviewScreen, op: String) -> VPart? {
        guard let ep = s.after.endpoints[op] ?? s.before.endpoints[op] else { return nil }
        return s.parts.first { $0.kind == .api && $0.name == "\(ep.verb) \(ep.path)" }
    }
    /// The model row of (method, n) in the after tree, with the worst state of it and its alsos.
    func modelRow(_ s: VReviewScreen, _ method: String, _ n: Int) -> (row: VRow, state: VState)? {
        guard let part = methodPart(s, method), let row = part.rows.first(where: { $0.method == method && $0.branch == n && $0.also == nil }) else { return nil }
        var st = row.state
        for a in row.alsos where (vStateRank[a.state] ?? 9) < (vStateRank[st] ?? 9) { st = a.state }
        return (row, st)
    }
    func opsOf(_ rows: [VSpecRow?]) -> [String] {
        var out: [String] = []
        for r in rows.compactMap({ $0 }) { for n in [r.when, r.then].compactMap({ $0 }) { for (k, _) in n.members where k.hasPrefix("api.") { let o = String(k.dropFirst(4)); if !out.contains(o) { out.append(o) } } } }
        return out
    }
    func related(_ s: VReviewScreen, method: String, rows: [VSpecRow?], extraOps: [String] = []) -> [String] {
        var out: [String] = []
        if let p = methodPart(s, method) { out.append(p.id) }
        for o in opsOf(rows) + extraOps { if let a = apiPart(s, op: o), !out.contains(a.id) { out.append(a.id) } }
        return out
    }
    func codeLocs(_ s: VReviewScreen, _ part: VPart?) -> [VLoc] {
        guard let part else { return [] }
        return vPlatforms.compactMap { q in part.impl[q].map { VLoc(rel: $0.rel, line: $0.startLine, platform: q) } }
    }

    // common sentences
    func h0(_ notes: String?) -> String {
        guard let n = notes, !n.isEmpty else { return "" }
        var t = n.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").replacingOccurrences(of: "\n", with: " ")
        if t.count > 200 { t = String(t.prefix(199)) + "…" }
        return VReviewText.quote(t)
    }
    func f1(_ row: VRow) -> String {
        var byWhy: [(String, [String], String?)] = []
        for q in row.platforms where row.results[q]?.state == .broken {
            let why = row.results[q]?.why ?? ""
            if let i = byWhy.firstIndex(where: { $0.0 == why }) { byWhy[i].1.append(q) }
            else { byWhy.append((why, [q], why == VReviewText.failedNow ? row.results[q]?.failure : nil)) }
        }
        return byWhy.map { why, qs, fail in
            // F1: the failure goes after the sentence, before its period: 「{why}: {plats}（…）。」
            var t = VReviewText.f1(why, plats(qs))
            if let f = fail, let first = f.split(whereSeparator: { $0.isNewline }).first, t.hasSuffix("。") { t = String(t.dropLast()) + "（" + String(first.prefix(200)) + "）。" }
            return t
        }.joined()
    }
    func sText(_ row: VRow?, _ st: VState?) -> String {
        guard let row, let st else { return "" }
        switch st {
        case .verified: return VReviewText.sVerified(plats(row.platforms))
        case .ineffective: return VReviewText.sIneffective(plats(row.platforms.filter { row.results[$0]?.state == .ineffective }))
        case .unmeasured:
            let why = row.platforms.filter { row.results[$0]?.state == .unmeasured }.map { plat($0) + " " + (row.results[$0]?.why ?? "") }.joined(separator: "、")
            return VReviewText.sUnmeasured(why)
        default: return ""
        }
    }
    func k1(_ s: VReviewScreen, _ part: VPart?) -> String {
        let impl = part.flatMap { s.touch[$0.id]?.code } ?? []
        let gens = Set(r.files.filter { f in f.role == .generatedTest && vIsScreenGen(f.rel, s.screen) }.compactMap { $0.platform })
        if !impl.isEmpty && !gens.isEmpty { return VReviewText.k1Both(plats(Array(impl)), plats(Array(gens))) }
        if !impl.isEmpty { return VReviewText.k1Impl(plats(Array(impl))) }
        // only the generated test changed: K1 has no sentence for it (04 13.5 broken)
        return gens.isEmpty ? VReviewText.k1None : ""
    }
    func vIsScreenGen(_ rel: String, _ screen: String) -> Bool {
        let n = (rel as NSString).lastPathComponent, ps = pascal(screen)
        return n == (screen as NSString).lastPathComponent + ".branches.test.ts" || n == ps + "BranchesTest.kt" || n == ps + "BranchesTest.swift"
    }
    func c1(_ s: VReviewScreen, op: String, status: String, by: String) -> String? {
        guard by == "unreachable", let ep = s.after.endpoints[op] else { return nil }
        var defined: Bool?
        if let sts = VStore.queue.sync(execute: { vOpenAPIStatuses(r.after, p, s.app, ep.verb, ep.path) }) {
            defined = sts.contains(status) || sts.contains(String(status.prefix(1)) + "XX")
        } else if let a = apiPart(s, op: op) {
            defined = a.rows.contains { $0.kind == .response && $0.title == status }
        }
        return defined == true ? VReviewText.c1(ep.verb, ep.path, status) : nil
    }

    func key(_ cat: VCategory, _ anchor: String, _ wh: String, _ id: String, _ before: String?, _ after: String, _ note: String, _ checks: [String], _ content: String) -> String {
        let parts = ["1", cat.id, anchor, wh, id, before ?? "", after, note, checks.joined(separator: "\u{1e}"), content]
        return String(VStore.sha256Hex([UInt8](parts.joined(separator: "\u{1f}").utf8)).prefix(20))
    }

    func item(_ rule: String, _ cat: VCategory, _ c: Ctx, anchor: String, wh: String, id: String, before: String?, after: String, note: String,
              checks: [String] = [], content: [String], related: [String], specLoc: VLoc?, code: [VLoc], state: VState?, platforms: [String],
              partOrder: Int, partName: String, pos: Int, also: String = "") -> VReviewItem {
        let ct = content.joined(separator: "\u{1e}")
        return VReviewItem(key: key(cat, anchor, wh, id, before, after, note, checks, ct), category: cat, rule: rule, screenKey: c.s.screenKey, anchor: anchor,
                           whereText: wh, idText: id, before: before, after: after, note: note, checks: checks, evidence: "", content: ct,
                           related: related, specLoc: specLoc, code: code, state: state, platforms: vPlatOrder(platforms), screenOrder: c.order,
                           partOrder: partOrder, partName: partName, pos: pos, alsoStatus: also)
    }

    func methodOrder(_ s: VReviewScreen, _ m: String) -> Int { s.after.methods.first { $0.name == m }?.index ?? s.before.methods.first { $0.name == m }?.index ?? 1_000_000 }
    func classOrder(_ part: VPart?) -> Int {
        switch part?.kind { case .helper?: return 2_000_000; case .useCase?: return 3_000_000; case .repository?: return 4_000_000; case .api?: return 5_000_000; case .appWide?: return 6_000_000; default: return 1_000_000 }
    }
    func rowContent(_ s: VReviewScreen, _ b: VSpecRow?, _ a: VSpecRow?, excl: [VSpecExcl] = [], note: VSpecRow? = nil, model: VRow? = nil) -> [String] {
        let mb = b.flatMap { x in s.before.methods.first { $0.name == x.method } }, ma = a.flatMap { x in s.after.methods.first { $0.name == x.method } }
        var c: [String] = []
        for (m, r) in [(mb, b), (ma, a)] { c += [r.map { canon($0.then) } ?? "", r.map { vEffBaseline(m, $0) } ?? "", r.map { vCanonAlso($0) } ?? "", r?.notes ?? ""] }
        for e in excl { c += [e.by, e.reason, (e.platforms ?? []).joined(separator: ",")] }
        if let n = note { c.append(n.noteText) }
        if let row = model { for q in row.platforms { c += [row.results[q]?.why ?? "", row.results[q]?.failure ?? ""] } }
        return c
    }
    func rowAnchor(_ s: VReviewScreen, _ m: String, _ w: JNode?, _ occ: Int, _ ps: [String]) -> String {
        "row:\(s.screenKey):\(m):\(canon(w)):\(occ):\(vPlatOrder(ps).joined(separator: ","))"
    }

    /// 7.8: every item of every touched screen.
    func buildItems(handled: [String: [String: Int]], handledIds: Set<String>) -> [VReviewItem] {
        var out: [VReviewItem] = []
        let sorted = r.screens.sorted { a, b in a.app.dir != b.app.dir ? a.app.dir < b.app.dir : ((a.screen == "_app") != (b.screen == "_app") ? b.screen == "_app" : a.screen < b.screen) }
        for (order, s) in sorted.enumerated() {
            if overTime(VReviewText.stepItems) { break }
            let c = Ctx(s: s, order: order)
            let d = s.diff ?? VSpecDiff()
            let model = s.model
            var rowDone = Set<String>()       // "method|n" of after rows that made an item
            // rows of the diff
            for rc in d.rows {
                let m = rc.method
                let part = methodPart(s, m)
                let pt = partTitle(part) ?? m
                let mr = rc.after.flatMap { modelRow(s, m, $0.n) }
                let st = mr?.state
                let anchor = rowAnchor(s, m, (rc.after ?? rc.before)?.when, rc.occurrence, rc.platforms)
                let when = vPairsOf((rc.after ?? rc.before)?.when)
                let wh = VReviewText.whereRow(pt, when)
                let rel = related(s, method: m, rows: [rc.before, rc.after])
                let code = codeLocs(s, part)
                let pos = rc.after?.n ?? rc.before?.n ?? 0
                let spec = rc.after.map { VLoc(rel: $0.rel, line: $0.line) } ?? rc.before.map { VLoc(rel: $0.rel, line: $0.line) }
                let mo = methodOrder(s, m)
                func add(_ rule: String, _ cat: VCategory, before: String?, after: String, note: String, checks: [String] = [], excl: [VSpecExcl] = [], noteRow: VSpecRow? = nil, state: VState? = nil) {
                    out.append(item(rule, cat, c, anchor: anchor, wh: wh, id: m, before: before, after: after, note: note, checks: checks,
                                    content: rowContent(s, rc.before, rc.after, excl: excl, note: noteRow, model: mr?.row), related: rel, specLoc: spec, code: code,
                                    state: state, platforms: rc.platforms, partOrder: mo, partName: m, pos: pos))
                    if let a = rc.after { rowDone.insert("\(m)|\(a.n)") }
                }
                // B1 wins for rows that exist after and are broken
                if rc.after != nil, rc.kind != .removed, rc.kind != .platformsNarrowed, st == .broken, let row = mr?.row {
                    var note = f1(row)
                    if rc.kind == .added { note += VReviewText.addedRow }
                    if rc.thenChanged { note += VReviewText.thenChangedRow }
                    add("B1", .broken, before: rc.thenChanged ? vPairsOf(rc.before?.then) : nil, after: vPairsOf(rc.after?.then), note: h0(rc.after?.notes) + note, state: st)
                    continue
                }
                switch rc.kind {
                case .removed:
                    let b = rc.before!
                    if let e = rc.pairedExcl.first {
                        var after = e.by == "unit" ? VReviewText.afterUnitTest : VReviewText.afterExcluded(e.by)
                        if rc.pairedExcl.count > 1 { after += VReviewText.moreExcl(rc.pairedExcl.count - 1) }
                        var note = VReviewText.reason(e.reason)
                        if e.by != "unit", let lines = handled[s.screenKey + "|" + m + "|" + e.status], !lines.isEmpty {
                            note += VReviewText.g1(e.status, vPlatOrder(Array(lines.keys)).map { VReviewText.lines(plat($0), lines[$0]!) }.joined(separator: VText.dot))
                        }
                        let checks = [c1(s, op: e.op, status: e.status, by: e.by)].compactMap { $0 }
                        add("E1", .excluded, before: vPairsOf(b.then), after: after, note: h0(b.notes) + note, checks: checks, excl: rc.pairedExcl)
                    } else if let n = rc.pairedNote {
                        add("E1", .excluded, before: vPairsOf(b.then), after: VReviewText.afterNote, note: h0(b.notes) + VReviewText.quote(n.noteText), noteRow: n)
                    } else {
                        var note = VReviewText.goneRow
                        if let other = d.rows.first(where: { $0.kind == .added && $0.method == m && canon($0.after?.then) == canon(b.then) }) { note += VReviewText.h1Removed(vPairsOf(other.after?.when)) }
                        var checks: [String] = []
                        for o in opsOf([b]) {
                            if let a = apiPart(s, op: o), let ep = s.after.endpoints[o] ?? s.before.endpoints[o] {
                                let br = a.rows.filter { $0.kind == .response && $0.state == .broken }.map { $0.title }
                                if !br.isEmpty { checks.append(VReviewText.c2(br.joined(separator: VText.dot), ep.verb, ep.path)) }
                            }
                        }
                        add("E1", .excluded, before: vPairsOf(b.then), after: VReviewText.afterRemoved, note: h0(b.notes) + note, checks: checks)
                    }
                case .platformsNarrowed:
                    let b = rc.before!
                    let all = pcOf(s, d).filter { p in (b.platforms?.isEmpty ?? true) || b.platforms!.contains(p) }
                    let left = all.filter { !rc.platforms.contains($0) }
                    add("E2", .excluded, before: VReviewText.platsLine(plats(all)), after: VReviewText.platsDropped(plats(left), plats(rc.platforms)), note: h0(b.notes) + VReviewText.expected(vPairsOf(b.then)))
                case .changed:
                    let a = rc.after!, b = rc.before!
                    if rc.thenChanged || rc.baselineChanged {
                        var bt = "", at = ""
                        if rc.thenChanged {
                            let bm = b.then?.members ?? [], am = a.then?.members ?? []
                            let keys = Set(bm.map { $0.0 } + am.map { $0.0 })
                            let differ = keys.filter { k in canon(bm.first { $0.0 == k }?.1) != canon(am.first { $0.0 == k }?.1) }
                            if am.count >= 5 && differ.count < keys.count {
                                bt = vKVLine(bm.filter { differ.contains($0.0) }) + VReviewText.otherSame(keys.count - differ.count)
                                at = vKVLine(am.filter { differ.contains($0.0) }) + VReviewText.otherSame(keys.count - differ.count)
                            } else { bt = vPairsOf(b.then); at = vPairsOf(a.then) }
                        }
                        let mb = s.before.methods.first { $0.name == m }, ma = s.after.methods.first { $0.name == m }
                        if rc.baselineChanged {
                            let bb = VReviewText.baselineLine(vPairsOf(vMergedBaseline(mb, b))), ab = VReviewText.baselineLine(vPairsOf(vMergedBaseline(ma, a)))
                            bt = bt.isEmpty ? bb : bt + "\n" + bb; at = at.isEmpty ? ab : at + "\n" + ab
                        }
                        for x in rc.alsoAdded { at += "\n" + VReviewText.alsoLine(x.op, x.statuses.joined(separator: VText.dot)) }
                        for x in rc.alsoRemoved { bt += "\n" + VReviewText.alsoLine(x.op, x.statuses.joined(separator: VText.dot)) }
                        var note = ""
                        let full = pcOf(s, d).filter { p in (a.platforms?.isEmpty ?? true) || a.platforms!.contains(p) }
                        if Set(rc.platforms) != Set(full) { note += VReviewText.onlyPlats(plats(rc.platforms)) }
                        note += k1(s, part) + sText(mr?.row, st)
                        let checks = c3(s, rc.platforms)
                        add("X1", .expected, before: bt, after: at, note: h0(a.notes) + note, checks: checks, state: st)
                    } else if !rc.alsoRemoved.isEmpty {
                        // 7.10 E3: one line per op that changed, before and after (an op left with nothing reads 「なし」)
                        func sts(_ r: VSpecRow, _ op: String) -> String { let x = (r.also.first { $0.op == op }?.statuses ?? []).joined(separator: VText.dot); return x.isEmpty ? VReviewText.alsoNone : x }      // no status: 「なし」 (7.10)
                        let bt = rc.alsoRemoved.map { x in VReviewText.alsoLine(x.op, sts(b, x.op)) }.joined(separator: "\n")
                        let at = rc.alsoRemoved.map { x in
                            VReviewText.alsoDropped(x.op, sts(a, x.op), x.statuses.joined(separator: VText.dot))
                        }.joined(separator: "\n")
                        var note = VReviewText.expected(vPairsOf(a.then))
                        for y in rc.alsoAdded { note += VReviewText.alsoAddedNote(y.op, y.statuses.joined(separator: VText.dot)) }
                        add("E3", .excluded, before: bt, after: at, note: note)
                    } else if !rc.alsoAdded.isEmpty {
                        // 7.10 A1: one line per op, as E3
                        func sts(_ r: VSpecRow, _ op: String) -> String { let x = (r.also.first { $0.op == op }?.statuses ?? []).joined(separator: VText.dot); return x.isEmpty ? VReviewText.alsoNone : x }      // no status: 「なし」 (7.10)
                        let bt = rc.alsoAdded.map { x in VReviewText.alsoLine(x.op, sts(b, x.op)) }.joined(separator: "\n")
                        let at = rc.alsoAdded.map { x in VReviewText.alsoAdded(x.op, sts(a, x.op), x.statuses.joined(separator: VText.dot)) }.joined(separator: "\n")
                        add("A1", .added, before: bt, after: at,
                            note: VReviewText.expected(vPairsOf(a.then)) + sText(mr?.row, st), checks: c3(s, rc.platforms), state: st)
                    }
                case .added:
                    let a = rc.after!
                    var note = sText(mr?.row, st)
                    if let other = d.rows.first(where: { $0.kind == .removed && $0.method == m && canon($0.before?.then) == canon(a.then) }) {     // 7.10 H1, as the E1 side
                        note += VReviewText.h1Added(vPairsOf(other.before?.when))
                    }
                    add("A2", .added, before: nil, after: vPairsOf(a.then), note: h0(a.notes) + note, checks: c3(s, rc.platforms), state: st)
                case .platformsWidened:
                    let a = rc.after!
                    let all = pcOf(s, d).filter { p in (a.platforms?.isEmpty ?? true) || a.platforms!.contains(p) }
                    let before = all.filter { !rc.platforms.contains($0) }
                    add("A2", .added, before: VReviewText.platsLine(plats(before)), after: VReviewText.platsAdded(plats(all), plats(rc.platforms)),
                        note: VReviewText.expected(vPairsOf(a.then)) + sText(mr?.row, st), checks: c3(s, rc.platforms), state: st)
                }
            }
            // E14
            for np in d.noPlatform {
                let r0 = np.row, part = methodPart(s, r0.method)
                let before = np.formerly.map { f in VReviewText.platsLine(plats(vEffective(config: s.app.platformNames, metadata: s.before.platforms).filter { p in (f.platforms?.isEmpty ?? true) || f.platforms!.contains(p) })) }
                out.append(item("E14", .excluded, c, anchor: "noplat:\(s.screenKey):\(r0.method):\(canon(r0.when)):\(np.occurrence)", wh: VReviewText.whereRow(partTitle(part) ?? r0.method, vPairsOf(r0.when)),
                                id: r0.method, before: before, after: VReviewText.noPlatformAfter((r0.platforms ?? []).joined(separator: VText.dot)),
                                note: h0(r0.notes) + VReviewText.expected(vPairsOf(r0.then)), content: rowContent(s, np.formerly, r0),
                                related: related(s, method: r0.method, rows: [r0]), specLoc: VLoc(rel: r0.rel, line: r0.line), code: codeLocs(s, part),
                                state: nil, platforms: r0.platforms ?? [], partOrder: methodOrder(s, r0.method), partName: r0.method, pos: r0.n))
            }
            guard let model else { out += otherItems(c, d, nil, handled: handled, handledIds: handledIds); continue }
            // unchanged rows of affected parts: B1 and W1
            for part in s.parts where part.kind == .method && s.touch[part.id] != nil {
                for row in part.rows where row.kind == .branch && row.also == nil && !rowDone.contains("\(row.method)|\(row.branch)") {
                    var st = row.state
                    for a in row.alsos where (vStateRank[a.state] ?? 9) < (vStateRank[st] ?? 9) { st = a.state }
                    guard st == .broken || st == .ineffective else { continue }
                    guard let sr = s.after.methods.first(where: { $0.name == row.method })?.rows.first(where: { $0.n == row.branch }) else { continue }
                    let allRows = s.after.methods.first { $0.name == row.method }?.rows ?? []
                    let occ = allRows.filter { !$0.isNote && canon($0.when) == canon(sr.when) && $0.n < sr.n }.count
                    let ps = pcOf(s, d).filter { p in (sr.platforms?.isEmpty ?? true) || sr.platforms!.contains(p) }
                    let anchor = rowAnchor(s, row.method, sr.when, occ, ps)
                    let wh = VReviewText.whereRow(partTitle(part) ?? row.method, vPairsOf(sr.when))
                    if st == .broken {
                        out.append(item("B1", .broken, c, anchor: anchor, wh: wh, id: row.method, before: nil, after: vPairsOf(sr.then), note: h0(sr.notes) + f1(row),
                                        content: rowContent(s, nil, sr, model: row), related: related(s, method: row.method, rows: [sr]), specLoc: VLoc(rel: sr.rel, line: sr.line),
                                        code: codeLocs(s, part), state: st, platforms: ps, partOrder: methodOrder(s, row.method), partName: row.method, pos: sr.n))
                    } else {
                        let weak = row.platforms.filter { row.results[$0]?.state == .ineffective }
                        let tried = weak.compactMap { row.results[$0]?.mutantsTried }.max() ?? 0
                        let changed = !(s.touch[part.id]?.code.isEmpty ?? true)
                        out.append(item("W1", .ineffective, c, anchor: anchor, wh: wh, id: row.method, before: nil, after: VReviewText.w1After(vPairsOf(sr.then), plats(weak)),
                                        note: h0(sr.notes) + VReviewText.w1Tried(tried) + (changed ? VReviewText.w1Changed : VReviewText.w1Same),
                                        content: rowContent(s, nil, sr, model: row), related: related(s, method: row.method, rows: [sr]), specLoc: VLoc(rel: sr.rel, line: sr.line),
                                        code: codeLocs(s, part), state: st, platforms: ps, partOrder: methodOrder(s, row.method), partName: row.method, pos: sr.n))
                    }
                }
            }
            out += otherItems(c, d, model, handled: handled, handledIds: handledIds)
        }
        return out
    }

    func vMergedBaseline(_ m: VSpecMethod?, _ r: VSpecRow) -> JNode? {
        var d: [(String, JNode)] = m?.baseline?.members ?? []
        for (k, v) in r.baseline?.members ?? [] { if let i = d.firstIndex(where: { $0.0 == k }) { d[i] = (k, v) } else { d.append((k, v)) } }
        if d.isEmpty { return nil }
        let o = JNode(.obj, 0); o.keys = d.map { $0.0 }; o.vals = d.map { $0.1 }
        return o
    }
    func c3(_ s: VReviewScreen, _ ps: [String]) -> [String] {
        let gens = Set(r.files.filter { $0.role == .generatedTest && vIsScreenGen($0.rel, s.screen) }.compactMap { $0.platform })
        let miss = ps.filter { !gens.contains($0) }
        return miss.isEmpty ? [] : [VReviewText.c3(plats(miss))]
    }
}

extension VReviewBuilder {
    /// The items not tied to a diff row. Without a model (a removed spec, an app contracts spec with no screen to
    /// borrow from) the spec-diff items (E4-E13, X2-X4, A3, A4) still come, in the no-record form; the record-based
    /// ones (B2, B3, N1-N3) need parts and so make none (7.8, 11).
    func otherItems(_ c: Ctx, _ d: VSpecDiff, _ m: VScreen?, handled: [String: [String: Int]], handledIds: Set<String>) -> [VReviewItem] {
        let s = c.s
        let parts = s.parts
        let mplats = m?.platforms ?? vEffective(config: s.app.platformNames, metadata: (s.after.exists ? s.after : s.before).platforms)
        var out: [VReviewItem] = []
        let affected = parts.filter { s.touch[$0.id] != nil }
        let recs = self.recs(s)
        // B2: uncovered responses of an affected api part
        for part in affected where part.kind == .api {
            let br = part.rows.filter { $0.kind == .response && $0.state == .broken }
            guard !br.isEmpty else { continue }
            let sts = br.map { $0.title }.joined(separator: VText.dot)
            out.append(item("B2", .broken, c, anchor: "api:\(s.screenKey):\(part.name)", wh: VReviewText.b2Where(partTitle(part)!, sts), id: part.name, before: nil,
                            after: VReviewText.b2After(sts), note: VReviewText.b2Note(plats(br.flatMap { row in row.platforms.filter { q in row.results[q]?.state == .broken } })),
                            content: br.map { $0.title }, related: [part.id], specLoc: nil, code: [], state: .broken, platforms: mplats,
                            partOrder: classOrder(part), partName: part.name, pos: 0))
        }
        // B3 / A3 / E10 / X4: unit cases
        var unitDone = Set<String>()
        for part in affected where [.helper, .useCase, .repository, .appWide].contains(part.kind) {
            for row in part.rows where (row.kind == .unitCase) && row.state == .broken {
                let u = s.after.units.first { $0.target == part.name && $0.name == row.caseName }
                unitDone.insert(part.name + "|" + (row.caseName ?? ""))
                out.append(item("B3", .broken, c, anchor: "unit:\(s.screenKey):\(part.name):\(row.caseName ?? "")", wh: VReviewText.whereRow(partTitle(part)!, row.caseName ?? row.title),
                                id: part.name, before: nil, after: (u?.intent.isEmpty ?? true) ? VReviewText.noIntent : u!.intent, note: f1(row),
                                content: ["", u?.intent ?? ""] + row.platforms.flatMap { [row.results[$0]?.why ?? "", row.results[$0]?.failure ?? ""] },
                                related: [part.id], specLoc: u.map { VLoc(rel: $0.rel, line: $0.line) }, code: codeLocs(s, part), state: .broken, platforms: row.platforms,
                                partOrder: classOrder(part), partName: part.name, pos: 0))
            }
        }
        func unitRow(_ t: String, _ n: String) -> VRow? { parts.first { $0.name == t }?.rows.first { $0.kind == .unitCase && $0.caseName == n } }
        for (u, ps) in d.unitAdded where !unitDone.contains(u.target + "|" + u.name) {
            let part = partNamed(s, u.target), row = unitRow(u.target, u.name)
            out.append(item("A3", .added, c, anchor: "unit:\(s.screenKey):\(u.target):\(u.name)", wh: VReviewText.whereRow(partTitle(part) ?? u.target, u.name), id: u.target,
                            before: nil, after: u.intent.isEmpty ? VReviewText.noIntent : u.intent, note: sText(row, row?.state),
                            content: ["", u.intent] + (row?.platforms ?? []).flatMap { [row?.results[$0]?.why ?? "", row?.results[$0]?.failure ?? ""] },
                            related: part.map { [$0.id] } ?? [], specLoc: VLoc(rel: u.rel, line: u.line), code: codeLocs(s, part), state: row?.state, platforms: ps,
                            partOrder: classOrder(part), partName: u.target, pos: 0))
        }
        for (u, ps) in d.unitRemoved {
            let part = partNamed(s, u.target)
            out.append(item("E10", .excluded, c, anchor: "unit:\(s.screenKey):\(u.target):\(u.name)", wh: VReviewText.whereRow(partTitle(part) ?? u.target, u.name), id: u.target,
                            before: u.intent, after: VReviewText.removedCase, note: "", content: [u.intent, ""], related: part.map { [$0.id] } ?? [],
                            specLoc: VLoc(rel: u.rel, line: u.line), code: [], state: nil, platforms: ps, partOrder: classOrder(part), partName: u.target, pos: 0))
        }
        for (b, a) in d.unitIntent {
            let part = partNamed(s, a.target), row = unitRow(a.target, a.name)
            out.append(item("X4", .expected, c, anchor: "unit:\(s.screenKey):\(a.target):\(a.name)", wh: VReviewText.whereRow(partTitle(part) ?? a.target, a.name), id: a.target,
                            before: b.intent, after: a.intent, note: sText(row, row?.state), content: [b.intent, a.intent], related: part.map { [$0.id] } ?? [],
                            specLoc: VLoc(rel: a.rel, line: a.line), code: codeLocs(s, part), state: row?.state, platforms: row?.platforms ?? [],
                            partOrder: classOrder(part), partName: a.target, pos: 0))
        }
        // E4 / E5: exclusions
        func exclPs(_ e: VSpecExcl) -> [String] { vEffective(config: s.app.platformNames, metadata: s.after.platforms).filter { p in (e.platforms?.isEmpty ?? true) || e.platforms!.contains(p) } }
        for e in d.exclAdded {
            let part = methodPart(s, e.method)
            var note = VReviewText.reason(e.reason)
            if e.by != "unit", let lines = handled[s.screenKey + "|" + e.method + "|" + e.status], !lines.isEmpty {
                note += VReviewText.g1(e.status, vPlatOrder(Array(lines.keys)).map { VReviewText.lines(plat($0), lines[$0]!) }.joined(separator: VText.dot))
            }
            out.append(item("E4", .excluded, c, anchor: "excl:\(s.screenKey):\(e.method):\(e.op):\(e.status)", wh: VReviewText.whereExcl(partTitle(part) ?? e.method, "api." + e.op, e.status),
                            id: e.method, before: nil, after: e.by == "unit" ? VReviewText.afterUnitTest : VReviewText.afterExcluded(e.by), note: note,
                            checks: [c1(s, op: e.op, status: e.status, by: e.by)].compactMap { $0 }, content: ["", "", "", e.by, e.reason, (e.platforms ?? []).joined(separator: ",")],
                            related: related(s, method: e.method, rows: [], extraOps: [e.op]), specLoc: VLoc(rel: e.rel, line: e.line), code: codeLocs(s, part),
                            state: nil, platforms: exclPs(e), partOrder: methodOrder(s, e.method), partName: e.method, pos: 0))
        }
        for (b, a) in d.exclChanged where b.by != a.by || !Set(exclPs(a)).subtracting(exclPs(b)).isEmpty {
            let part = methodPart(s, a.method)
            out.append(item("E5", .excluded, c, anchor: "excl:\(s.screenKey):\(a.method):\(a.op):\(a.status)", wh: VReviewText.whereExcl(partTitle(part) ?? a.method, "api." + a.op, a.status),
                            id: a.method, before: VReviewText.exclFrom(b.by, plats(exclPs(b))), after: VReviewText.exclFrom(a.by, plats(exclPs(a))), note: VReviewText.reason(a.reason),
                            checks: [c1(s, op: a.op, status: a.status, by: a.by)].compactMap { $0 },
                            content: [b.by, b.reason, (b.platforms ?? []).joined(separator: ","), a.by, a.reason, (a.platforms ?? []).joined(separator: ",")],
                            related: related(s, method: a.method, rows: [], extraOps: [a.op]), specLoc: VLoc(rel: a.rel, line: a.line), code: codeLocs(s, part),
                            state: nil, platforms: exclPs(a), partOrder: methodOrder(s, a.method), partName: a.method, pos: 0))
        }
        for u in d.unreachedAdded {
            let api = apiPart(s, op: u.op)
            out.append(item("E6", .excluded, c, anchor: "unreached:\(s.screenKey):\(u.op)", wh: VReviewText.whereUnreached("api." + u.op), id: api?.name ?? u.op, before: nil,
                            after: VReviewText.afterUnreached, note: VReviewText.reasonIs(u.reason), content: [u.reason, (u.platforms ?? []).joined(separator: ",")],
                            related: api.map { [$0.id] } ?? [], specLoc: VLoc(rel: u.rel, line: u.line), code: [], state: nil, platforms: mplats,
                            partOrder: 5_000_000, partName: u.op, pos: 0))
        }
        for t in d.notesAdded {
            let part = methodPart(s, t.method)
            let h = String(VStore.sha256Hex([UInt8](t.noteText.utf8)).prefix(12))
            out.append(item("E7", .excluded, c, anchor: "note:\(s.screenKey):\(t.method):\(h)", wh: VReviewText.whereBranch(partTitle(part) ?? t.method, t.n), id: t.method,
                            before: nil, after: VReviewText.afterNote, note: VReviewText.quote(t.noteText), content: [t.noteText], related: part.map { [$0.id] } ?? [],
                            specLoc: VLoc(rel: t.rel, line: t.line), code: [], state: nil, platforms: mplats, partOrder: methodOrder(s, t.method), partName: t.method, pos: t.n))
        }
        for mm in d.methodsRemoved {
            let rows = mm.rows.filter { !$0.isNote }
            let first = rows.prefix(5).map { vPairsOf($0.when) }.joined(separator: "／") + (rows.count > 5 ? VReviewText.moreK(rows.count - 5) : "")
            var checks: [String] = []
            for o in opsOf(rows) {
                if let a = apiPart(s, op: o), let ep = s.before.endpoints[o] ?? s.after.endpoints[o] {
                    let br = a.rows.filter { $0.kind == .response && $0.state == .broken }.map { $0.title }
                    if !br.isEmpty { checks.append(VReviewText.c2(br.joined(separator: VText.dot), ep.verb, ep.path)) }
                }
            }
            out.append(item("E8", .excluded, c, anchor: "method:\(s.screenKey):\(mm.name)", wh: partTitle(methodPart(s, mm.name)) ?? mm.name, id: mm.name, before: VReviewText.branchesN(rows.count),
                            after: VReviewText.removedContracts, note: first, checks: checks, content: rows.flatMap { [canon($0.when), canon($0.then)] },
                            related: methodPart(s, mm.name).map { [$0.id] } ?? [], specLoc: VLoc(rel: mm.rel, line: mm.line), code: [], state: nil, platforms: mplats,
                            partOrder: mm.index, partName: mm.name, pos: 0))
        }
        let screenPart = parts.first { $0.kind == .screen }.map { [$0.id] } ?? []
        let nRows = s.before.methods.reduce(0) { $0 + $1.rows.filter { !$0.isNote }.count }
        if d.specRemoved {
            out.append(item("E9", .excluded, c, anchor: "screen:\(s.screenKey)", wh: s.title, id: s.screen, before: VReviewText.specCounts(s.before.methods.count, nRows, s.before.units.count),
                            after: VReviewText.removedSpec, note: "", content: [vEffective(config: s.app.platformNames, metadata: s.before.platforms).joined(separator: ","), "\(s.before.methods.count),\(nRows),\(s.before.units.count)"],
                            related: screenPart, specLoc: nil, code: [], state: nil, platforms: [], partOrder: 0, partName: "", pos: 0))
        }
        let pb = vEffective(config: s.app.platformNames, metadata: s.before.platforms), pa = vEffective(config: s.app.platformNames, metadata: s.after.platforms)
        let aRows = s.after.methods.reduce(0) { $0 + $1.rows.filter { !$0.isNote }.count }
        if !d.screenPlatformsDropped.isEmpty {
            out.append(item("E11", .excluded, c, anchor: "screen:\(s.screenKey)", wh: VReviewText.whereWhole(s.title), id: s.screen, before: VReviewText.platsLine(plats(pb)),
                            after: VReviewText.platsDropped(plats(pa), plats(d.screenPlatformsDropped)), note: VReviewText.e11Note(aRows, s.after.units.count, plats(d.screenPlatformsDropped)),
                            content: [pb.joined(separator: ","), pa.joined(separator: ",")], related: screenPart, specLoc: nil, code: [], state: nil, platforms: d.screenPlatformsDropped,
                            partOrder: 0, partName: "", pos: 0))
        }
        if !d.screenPlatformsAdded.isEmpty {
            out.append(item("A4", .added, c, anchor: "screen:\(s.screenKey)", wh: VReviewText.whereWhole(s.title), id: s.screen, before: VReviewText.platsLine(plats(pb)),
                            after: VReviewText.platsAdded(plats(pa), plats(d.screenPlatformsAdded)), note: VReviewText.a4Note(aRows, s.after.units.count, plats(d.screenPlatformsAdded)),
                            content: [pb.joined(separator: ","), pa.joined(separator: ",")], related: screenPart, specLoc: nil, code: [], state: nil, platforms: d.screenPlatformsAdded,
                            partOrder: 0, partName: "", pos: 0))
        }
        for i in d.rulesAdded + d.rulesWidened.map({ $0.0 }) {
            let rule = s.after.rules[i]
            let wider = d.rulesWidened.first { $0.0 == i }
            let before = wider.map { _ in VReviewText.statuses((s.before.rules.first { $0.id == rule.id }?.statuses ?? []).joined(separator: VText.dot)) }
            out.append(item("E13", .excluded, c, anchor: "rule:\(s.app.dir):\(rule.id)", wh: VReviewText.whereRule(rule.id), id: rule.id, before: before,
                            after: VReviewText.ruleAfter(rule.statuses.joined(separator: VText.dot), rule.verifiedBy.joined(separator: VText.dot)), note: VReviewText.reasonIs(rule.reason),
                            content: [s.before.rules.first { $0.id == rule.id }?.canon ?? "", rule.canon], related: parts.filter { $0.kind == .appWide }.map { $0.id },
                            specLoc: VLoc(rel: s.appSpecRel ?? s.app.specPath(s.screen), line: rule.line), code: [], state: nil, platforms: mplats, partOrder: 6_000_000, partName: rule.id, pos: 0))
        }
        for mb in d.methodBaseline {
            let part = methodPart(s, mb.method)
            out.append(item("X2", .expected, c, anchor: "method:\(s.screenKey):\(mb.method)", wh: VReviewText.whereBaselineAll(partTitle(part) ?? mb.method, mb.rows), id: mb.method,
                            before: mb.before, after: mb.after, note: k1(s, part), checks: c3(s, mplats),
                            content: [canon(s.before.methods.first { $0.name == mb.method }?.baseline), canon(s.after.methods.first { $0.name == mb.method }?.baseline)],
                            related: part.map { [$0.id] } ?? [], specLoc: s.after.methods.first { $0.name == mb.method }.map { VLoc(rel: $0.rel, line: $0.line) }, code: codeLocs(s, part),
                            state: nil, platforms: mplats, partOrder: methodOrder(s, mb.method), partName: mb.method, pos: 0))
        }
        for cd in d.conditions {
            let users = s.after.methods.reduce(0) { acc, mm in acc + mm.rows.filter { r in (r.when?.members ?? []).contains { k, v in k == "cond" && v.k == .str && (v.s == cd.name || v.s == "!" + cd.name) } }.count }
            out.append(item("X3", .expected, c, anchor: "cond:\(s.screenKey):\(cd.name)", wh: VReviewText.whereCond(cd.name), id: cd.name,
                            before: VReviewText.witness(cd.before.replacingOccurrences(of: "\u{1f}", with: " / ")), after: VReviewText.witness(cd.after.replacingOccurrences(of: "\u{1f}", with: " / ")),
                            note: VReviewText.condUsers(users), content: [cd.before, cd.after], related: [], specLoc: nil, code: [], state: nil, platforms: mplats,
                            partOrder: 0, partName: cd.name, pos: 0))
        }
        // N1 / N2 / N3
        var n1Names = Set<String>()
        let unitTargets = Set(s.after.units.map { $0.target })
        var helpers: [(name: String, part: VPart?, touch: VTouch)] = affected.filter { $0.kind == .helper && !unitTargets.contains($0.name) }.map { ($0.name, $0, s.touch[$0.id]!) }
        for (n, t) in s.orphanHelpers where !helpers.contains(where: { $0.name == n }) && !unitTargets.contains(n) { helpers.append((n, nil, t)) }
        for h in helpers {
            n1Names.insert(h.name)
            var arms: [(String, Int, Int)] = []
            var anyFresh = false
            for q in mplats where recs[q]?.run == .fresh {
                anyFresh = true
                if let rec = runRecord(s, q), let e = rec.extents.first(where: { !$0.owner.isMethod && $0.owner.name == h.name }), let t = e.armsTotal, let u = e.armsUnexecuted { arms.append((q, t, u)) }
            }
            let after: String
            if let best = arms.max(by: { $0.2 < $1.2 }) { after = VReviewText.n1Arms(best.1, best.2) }
            else if anyFresh { after = VReviewText.n1NoArms } else { after = VReviewText.n1NoRecord }
            let note = arms.count >= 2 ? VReviewText.n1Per(arms.map { "\(plat($0.0)) \($0.2)/\($0.1)" }.joined(separator: VText.dot)) : ""
            out.append(item("N1", .unverified, c, anchor: "part:\(s.screenKey):helper:\(h.name)", wh: VReviewText.whereHelper(partTitle(h.part) ?? h.name, isNew: h.touch.isNew),
                            id: h.name, before: nil, after: after, note: note, content: arms.map { "\($0.0):\($0.1):\($0.2)" }, related: h.part.map { [$0.id] } ?? [],
                            specLoc: nil, code: codeLocs(s, h.part), state: nil, platforms: Array(h.touch.code), partOrder: 2_000_000, partName: h.name, pos: 0))
        }
        for part in parts where s.touch[part.id] != nil && !n1Names.contains(part.name) {
            let t = s.touch[part.id]!
            let canN2 = part.kind == .method || ([.helper, .useCase, .repository, .appWide].contains(part.kind) && unitTargets.contains(part.name))
            var un: [(q: String, b: VUnexecuted, rel: String)] = []
            if canN2 {
                for q in mplats where recs[q]?.run == .fresh {
                    guard let rec = runRecord(s, q) else { continue }
                    for b in rec.unexecuted where b.suppressedRule == nil && b.owner.name == part.name && !handledIds.contains(q + "|" + b.id) {
                        if let rel = vRecordRel(b.path, app: s.app, submodules: p.submodules) { un.append((q, b, rel)) }
                    }
                }
            }
            let staleQs = vPlatOrder(Array(t.code)).filter { recs[$0]?.run != .fresh }
            guard !un.isEmpty || !staleQs.isEmpty else { continue }
            var n3Note = ""
            for q in staleQs {
                switch recs[q]?.run {
                case .unreadable?: n3Note += VReviewText.n3Unreadable(plat(q))
                case .stale?: n3Note += VReviewText.n3Stale(plat(q), recs[q]?.changed.count ?? 0)
                default: n3Note += VReviewText.n3Missing(plat(q))
                }
            }
            n3Note += staleQs.isEmpty ? "" : VReviewText.n3Run
            let kind = part.kind == .method ? "method" : "helper"
            if !un.isEmpty {
                var byQ: [String: Int] = [:]
                for x in un { byQ[x.q, default: 0] += 1 }
                let counts = vPlatOrder(Array(byQ.keys)).map { "\(plat($0)) \(byQ[$0]!)" }.joined(separator: VText.dot)
                var note = un.prefix(3).map { "\(plat($0.q)) \(($0.rel as NSString).lastPathComponent):\($0.b.start.line)（\($0.b.kind)）" }.joined(separator: "、")
                if un.count > 3 { note += VReviewText.moreK(un.count - 3) }
                note += "。"
                let old = un.filter { x in let ch = r.files.first { $0.rel == x.rel }.map { ranges($0) } ?? []; return !ch.contains { $0.contains(x.b.start.line) } }.count
                if old > 0 { note += VReviewText.n2Old(old) }
                let after = VReviewText.n2After(counts)
                // 7.10 N2: when N3 also holds, its after and its note follow in the note as sentences
                if !staleQs.isEmpty { note += VReviewText.n3After(plats(staleQs)) + "。" + n3Note }
                out.append(item("N2", .unverified, c, anchor: "part:\(s.screenKey):\(kind):\(part.name)", wh: VReviewText.whereUnspec(partTitle(part)!, counts), id: part.name,
                                before: nil, after: after, note: note, content: un.map { $0.q + ":" + $0.b.id }.sorted(), related: [part.id], specLoc: nil,
                                code: un.map { VLoc(rel: $0.rel, line: $0.b.start.line, platform: $0.q) }, state: .unspecified, platforms: Array(byQ.keys),
                                partOrder: part.kind == .method ? methodOrder(s, part.name) : classOrder(part), partName: part.name, pos: 0))
            } else {
                out.append(item("N3", .unverified, c, anchor: "part:\(s.screenKey):\(kind):\(part.name)", wh: partTitle(part)!, id: part.name, before: nil,
                                after: VReviewText.n3After(plats(staleQs)), note: n3Note, content: staleQs.map { "\($0):\(vRecKindName(recs[$0]?.run ?? .missing)):\((recs[$0]?.changed ?? []).joined(separator: ","))" },
                                related: [part.id], specLoc: nil, code: codeLocs(s, part), state: nil, platforms: staleQs,
                                partOrder: part.kind == .method ? methodOrder(s, part.name) : classOrder(part), partName: part.name, pos: 0))
            }
        }
        // N3 for the ViewModel lines outside every method
        let outQs = vPlatOrder(Array(s.outside.keys)).filter { recs[$0]?.run != .fresh }
        if !outQs.isEmpty {
            var note = ""
            for q in outQs {
                switch recs[q]?.run { case .unreadable?: note += VReviewText.n3Unreadable(plat(q)); case .stale?: note += VReviewText.n3Stale(plat(q), recs[q]?.changed.count ?? 0); default: note += VReviewText.n3Missing(plat(q)) }
            }
            note += VReviewText.n3Run
            let vm = pascal(s.screen)
            out.append(item("N3", .unverified, c, anchor: "part:\(s.screenKey):method:\(vm)ViewModel", wh: VReviewText.whereOutside(vm), id: vm + "ViewModel", before: nil,
                            after: VReviewText.n3After(plats(outQs)), note: note, content: outQs.map { "\($0):\(vRecKindName(recs[$0]?.run ?? .missing))" }, related: [],
                            specLoc: nil, code: [], state: nil, platforms: outQs, partOrder: 1_000_000, partName: vm + "ViewModel", pos: 0))
        }
        return out
    }

    /// N4 (not tied to a screen) and the contracts baseline (E12) come after every screen.
    func fileItems() -> [VReviewItem] {
        var out: [VReviewItem] = []
        // a repository without a JsonUI app has no item at all (11): every role is other, nothing is unmapped
        guard let anyApp = p.apps.first else { return [] }
        let dummy = Ctx(s: VReviewScreen(app: anyApp, screen: "", appSpecRel: nil, screenKey: "", title: ""), order: Int.max)
        out += baselineItems(dummy)
        for f in r.unmapped where f.status == "A" || f.status == "M" {
            let users = recordIndex[f.rel] ?? []
            var after: String, note = ""
            if users.isEmpty {
                after = f.status == "A" ? VReviewText.n4Added : VReviewText.n4Changed
                if r.scanIncomplete { note = VReviewText.kTruncScan }
            } else {
                let mine = VStore.queue.sync { r.after.sha256([f.rel])[f.rel] }
                let screens = Set(users.map { $0.screen })
                let staleScreens = Set(users.filter { $0.sha256 != mine }.map { $0.screen })
                guard !staleScreens.isEmpty else { continue }
                after = VReviewText.n4Stale(screens.count, staleScreens.count)
                let ss = staleScreens.sorted()
                note = ss.prefix(5).joined(separator: "、") + (ss.count > 5 ? VReviewText.moreScreens(ss.count - 5) : "")
            }
            let line = f.status == "M" ? (ranges(f).first?.lowerBound ?? 1) : 1
            out.append(item("N4", .unverified, dummy, anchor: "file:\(f.rel)", wh: (f.rel as NSString).lastPathComponent, id: f.rel, before: nil, after: after, note: note,
                            content: users.map { "\($0.screen):\($0.platform):\($0.sha256)" }.sorted() + [r.scanIncomplete ? "1" : "0"], related: [], specLoc: nil,
                            code: [VLoc(rel: f.rel, line: line, platform: f.platform ?? "")], state: nil, platforms: f.platform.map { [$0] } ?? [],
                            partOrder: 9_000_000, partName: f.rel, pos: 0))
        }
        return out
    }
}

extension VReviewBuilder {
    /// 7.5.3 (the last bullet) and 7.8 E12: entries the after tree's contracts baseline has and the before tree's does
    /// not, one item per `spec` value. An unreadable after file is reported like K5 and makes no item.
    func baselineItems(_ dummy: Ctx) -> [VReviewItem] {
        var out: [VReviewItem] = []
        for f in r.files where f.role == .baseline {
            guard let app = p.app(for: f.rel) else { continue }
            func entries(_ tree: VTree) -> (set: [String: JNode]?, why: String?) {
                guard let d = tree.read(f.rel, limit: 8 << 20) else { return tree.exists(f.rel) ? (nil, VReviewText.unreadableBig) : ([:], nil) }
                guard (try? JSONSerialization.jsonObject(with: d)) != nil, let root = JReader.parse(d) else { return (nil, VReviewText.unreadableJSON) }
                var m: [String: JNode] = [:]
                for e in root["entries"]?.arr ?? [] { m[canon(e)] = e }
                return (m, nil)
            }
            let after = entries(r.after)
            if let why = after.why { baselineUnreadable.append((f.rel, why)); continue }
            let before = entries(r.before).set ?? [:]          // a before file that cannot be read counts as empty
            let added = (after.set ?? [:]).filter { before[$0.key] == nil }
            var bySpec: [String: [(String, JNode)]] = [:]
            for (k, e) in added { bySpec[e["spec"]?.s ?? "", default: []].append((k, e)) }
            for spec in bySpec.keys.sorted() {
                let es = bySpec[spec]!.sorted { $0.0 < $1.0 }
                func show(_ e: JNode) -> String {
                    let v = { (k: String) in e[k]?.s ?? "" }
                    let tail = v("status").isEmpty ? v("cause") : v("status")
                    return [v("kind"), v("platform"), v("method"), v("op"), tail].filter { !$0.isEmpty }.joined(separator: " ")
                }
                var note = es.prefix(8).map { show($0.1) }.joined(separator: "／")
                if es.count > 8 { note += "／" + VReviewText.more(es.count - 8) }
                out.append(item("E12", .excluded, dummy, anchor: "baseline:\(app.dir):\(spec)", wh: VReviewText.whereBaseline(spec), id: f.rel, before: nil,
                                after: VReviewText.baselineAfter(es.count), note: note, content: es.map { $0.0 }, related: [], specLoc: nil, code: [],
                                state: nil, platforms: [], partOrder: 9_000_000, partName: spec, pos: 0))
            }
        }
        return out
    }
}

/// 7.9.
func vItemLess(_ a: VReviewItem, _ b: VReviewItem) -> Bool {
    if a.category.rawValue != b.category.rawValue { return a.category.rawValue < b.category.rawValue }
    let sa = a.state.flatMap { [VState.broken: 0, .ineffective: 1, .unmeasured: 2, .unspecified: 3, .excluded: 4, .verified: 5][$0] } ?? 6
    let sb = b.state.flatMap { [VState.broken: 0, .ineffective: 1, .unmeasured: 2, .unspecified: 3, .excluded: 4, .verified: 5][$0] } ?? 6
    if sa != sb { return sa < sb }
    if a.screenOrder != b.screenOrder { return a.screenOrder < b.screenOrder }
    if a.partOrder != b.partOrder { return a.partOrder < b.partOrder }
    if a.partName != b.partName { return a.partName < b.partName }
    if a.pos != b.pos { return a.pos < b.pos }
    if a.alsoStatus != b.alsoStatus { return a.alsoStatus < b.alsoStatus }
    return a.anchor < b.anchor
}

// MARK: - 7.1 the whole build

func buildReview(_ p: Project, _ input: VReviewInput) -> VReviewResult {
    let b = VReviewBuilder(p, input)
    if let res = b.recheck() { return res }
    let ch = b.ch
    let subs = p.submodules
    let disk = input.disk
    let before = VTree(top: p.top, repo: ch.repo, source: .commit(dir: ch.dir, sha: ch.before), disk: disk, submodules: subs, cache: VTreeCache())
    let after = VTree(top: p.top, repo: ch.repo, source: ch.kind == .uncommitted ? .workdir(ch.dir) : .commit(dir: ch.dir, sha: ch.tip), disk: disk, submodules: subs, cache: VTreeCache())
    let r = VReview(change: ch, builtAt: Date(), before: before, after: after)
    b.r = r
    defer { before.dropBlobs(); after.dropBlobs() }      // the batch of contents lives only while the page is built
    if let f = b.readFiles() { return .failed(f) }
    // 7.1 1: an uncommitted change whose edits were all committed has no file left: it is gone
    if ch.kind == .uncommitted && r.files.isEmpty && r.untrackedNames.isEmpty {
        if let f = b.untrackedFailure { return .failed(f) }      // G18 failed: "no untracked file" is not known
        return .gone
    }
    if let f = b.failure() { return .failed(f) }
    if r.filesTruncated { r.blockers.append(VReviewText.blockFiles) }
    b.readHunks()
    for (rel, rs) in b.hunks { if let f = rs.map({ $0.lowerBound }).min() { r.firstChanged[rel] = f } }
    b.touchedScreens()
    b.readSpecs()
    if let f = b.failure() { return .failed(f) }
    b.mapCode()
    if let f = b.failure() { return .failed(f) }
    b.affected()
    let (handled, ids) = b.buildCodeToCheck()
    var items = b.buildItems(handled: handled, handledIds: ids) + b.fileItems()
    if let f = b.failure() { return .failed(f) }
    items.sort(by: vItemLess)
    if items.count > 300 { r.overflow = items.count - 300; items = Array(items.prefix(300)); r.blockers.append(VReviewText.blockItems) }
    r.items = items
    b.buildRest()
    b.buildNotices()
    if let f = b.failure() { return .failed(f) }          // records read for the rest (02 8.4.1)
    if let s = b.stoppedAt { r.blockers.append(VReviewText.blockTime(s)) }
    // 10: who made it and what was asked
    let log = vChangeLog(ch)
    let files = Set(r.files.map { $0.rel })
    // the first commit's author time (5.4): G10's last line, or G22's first when the branch is past 200 commits
    var firstAuthored: Date?
    if ch.kind != .uncommitted, log.ok {
        if ch.ahead <= 200 { firstAuthored = log.commits.last?.authored }
        else {
            let g = gitRead(["log", "--no-merges", "--reverse", "--format=%at", "\(ch.before)..\(ch.tip)"], in: ch.dir, maxBytes: 1 << 20)
            if g.ok, let first = g.text.split(separator: "\n").first, let n = Double(first) { firstAuthored = Date(timeIntervalSince1970: n) }
        }
    }
    if let a = input.author, a.tip == ch.tip, a.author.via != .none { r.author = a.author }
    else { r.author = resolveAuthor(ch, top: p.top, files: files, ai: input.ai, sessions: input.sessions, upTo: 5, log: log.ok ? log.commits : [], firstAuthored: firstAuthored) }
    var t0: Date?
    if ch.kind == .uncommitted {
        if let sid = r.author.sessionId, let t = input.ai?.touch[sid] {
            t0 = files.compactMap { t.relFirst[$0] }.min() ?? t.placeFirst[vIsOpenCheckout(ch.checkout, top: p.top, repo: ch.repo) ? "" : (ch.checkout?.path ?? "")] ?? (t.first == .distantFuture ? nil : t.first)
        }
    } else { t0 = firstAuthored }
    var transcript = r.author.transcript
    if transcript == nil, let sid = r.author.sessionId { transcript = input.ai?.sessionPaths[sid] }
    r.request = readRequest(r.author.sessionId == nil ? nil : transcript, before: t0, uncommitted: ch.kind == .uncommitted)
    if r.author.sessionId != nil && transcript == nil { r.request.missing = VReviewText.reqNoTranscript }
    // 11: the merge flow (branch changes only)
    if ch.kind == .branch { _ = vMergeFlow(ch) }
    // the blockers' fixed order
    let orderKeys: [(String) -> Bool] = [{ $0 == VReviewText.blockNoChange }, { $0.hasPrefix(VReviewText.blockSpec("")) }, { $0 == VReviewText.blockFiles },
                                         { $0 == VReviewText.blockScreens }, { $0 == VReviewText.blockItems }, { $0.hasPrefix(VReviewText.blockTime("").dropLast()) }]
    r.blockers.sort { a, b in (orderKeys.firstIndex { $0(a) } ?? 9) < (orderKeys.firstIndex { $0(b) } ?? 9) }
    relieve()
    return .ready(r)
}


/// 7.14: the change's tags on one screen (VStore.queue; no records, no VStore.build), and the first git call that
/// failed while they were read (02 8.4.1: the model is then incomplete)
func vChangeTags(_ ch: VChange, _ m: VScreen) -> (tags: [String: VTag], failure: String?) {
    var failed: String?
    let tags = vChangeTagsReading(ch, m) { failed = failed ?? $0 }
    return (tags, failed)
}

private func vChangeTagsReading(_ ch: VChange, _ m: VScreen, failed: (String) -> Void) -> [String: VTag] {
    let p = m.project
    // the disk view of the open checkout comes from the tree the screen was built with (files(p), made on the main
    // thread): VDiskFiles cannot be made here. Without it, a file of the open checkout reads as absent (VTree.locate 2).
    let disk = (m.files as? VTree)?.disk ?? (m.files as? VDiskFiles)
    let b = VReviewBuilder(p, VReviewInput(change: ch, disk: disk, ai: nil, sessions: [], author: nil, now: Date()))
    b.tagMode = true
    // an uncommitted change is compared with the checkout's HEAD now (G5), as 7.1 step 1 does: a commit made since
    // the listing must not leave tags on rows that are already committed
    var beforeSha = ch.before
    if ch.kind == .uncommitted {
        let args = ["rev-parse", "--verify", "-q", "HEAD^{commit}"]
        let g = gitRead(args, in: ch.dir)
        let h = g.text.trimmingCharacters(in: .whitespacesAndNewlines)
        // no commit yet (exit 1, or 0 with nothing) and a head that is not 40 hex (a SHA-256 repository) are answers:
        // no tags, not a failure (02 8.4.1)
        guard g.ok || g.status == 1 else { failed(gitFailWhat(g, args)); return [:] }
        guard h.count == 40 else { return [:] }
        beforeSha = h
    }
    let before = VTree(top: p.top, repo: ch.repo, source: .commit(dir: ch.dir, sha: beforeSha), disk: disk, submodules: p.submodules, cache: VTreeCache())
    let after = VTree(top: p.top, repo: ch.repo, source: ch.kind == .uncommitted ? .workdir(ch.dir) : .commit(dir: ch.dir, sha: ch.tip), disk: disk, submodules: p.submodules, cache: VTreeCache())
    let r = VReview(change: ch, builtAt: Date(), before: before, after: after)
    b.r = r
    func check() { if let f = before.cache.anyFailure ?? after.cache.anyFailure { failed(f) } }
    defer { check() }
    if let f = b.readFiles() { failed(b.readFilesWhat ?? f); return [:] }
    guard b.failure() == nil else { return [:] }
    b.readHunks()
    if let w = b.hunkWhat { failed(w) }              // a file whose lines could not be read is tagged whole: incomplete
    let s = VReviewScreen(app: m.app, screen: m.screen, appSpecRel: nil, screenKey: m.app.dir + "|" + m.screen, title: m.title)
    let specRel = m.app.specPath(m.screen)          // from Project.top, as buildReview reads it
    s.before = loadSpecSnap(before, p, app: m.app, rel: specRel)
    s.after = loadSpecSnap(after, p, app: m.app, rel: specRel)
    s.unreadable = s.after.unreadable ?? s.before.unreadable       // 11: no diff, so no row tags, when either side cannot be read
    if s.unreadable == nil, s.before.exists || s.after.exists {
        s.diff = diffSpec(before: s.before, after: s.after, config: m.app.platformNames)
    }
    s.model = m
    r.screens = [s]
    b.mapCode()
    b.affected()
    var out: [String: VTag] = [:]
    for (id, t) in s.touch { out[id] = t.isNew ? .new : .changed }
    guard let d = s.diff else { return out }
    func put(_ method: String, _ n: Int, _ tag: VTag, also: [String] = []) {
        for part in m.parts where part.kind == .method && part.name == method {
            for row in part.rows where row.method == method && row.branch == n {
                if also.isEmpty { out[part.id + "\u{1F}" + row.key] = out[part.id + "\u{1F}" + row.key] == .new ? .new : tag }
                for a in row.alsos where also.contains(where: { a.also?.hasPrefix($0) == true }) { out[part.id + "\u{1F}" + a.key] = tag }
            }
        }
    }
    for rc in d.rows {
        guard let row = rc.after else { continue }
        switch rc.kind {
        case .added, .platformsWidened: put(rc.method, row.n, .new)
        case .changed: put(rc.method, row.n, .changed); if !rc.alsoAdded.isEmpty { put(rc.method, row.n, .new, also: rc.alsoAdded.map { $0.op }) }
        default: break
        }
    }
    for np in d.noPlatform { put(np.row.method, np.row.n, .changed) }
    return out
}
