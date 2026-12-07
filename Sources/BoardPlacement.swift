import Foundation

// The placement of the 構成図 (docs/verify/11-board-wide-view.md, 5g). It places rectangles and measures no text:
// every size comes in with the input. The rule is tools/board-layout/layout_ref.py (its --help, THE RULE); every
// function below is a copy of the function of the same name there, in the order of --help, and gives the same
// boxes, line points and checkpoints. Foundation only: no AppKit, no VerifyPage, no VSpec.
// Orders never come from a Dictionary or a Set (they are used to look things up only); every order is the model
// order (the index of a part in the input) or a list kept in the order the reference fills it.

// MARK: - Rounding (5g.7)

/// Python の round(x, n)。n は 0・1・2。|x| が 2^52 / 10^n 以上なら x をそのまま返す（n が 1・2 では Python と違うが、置き方にその大きさの値は出ない）。
func pyRound(_ x: Double, _ n: Int) -> Double {
    precondition(n >= 0 && n <= 2)
    if !x.isFinite { return x }
    let p: Double = n == 0 ? 1 : (n == 1 ? 10 : 100)
    let a = abs(x)
    if a >= 4503599627370496.0 / p { return x }
    let y = a * p
    let err = (-y).addingProduct(a, p)      // fma(a, p, -y): 掛け算で落ちた分
    let f = y.rounded(.down)
    let d = y - f
    var m = f
    if d > 0.5 { m = f + 1 }
    else if d == 0.5 {
        if err > 0 { m = f + 1 }
        else if err == 0 && f.truncatingRemainder(dividingBy: 2) != 0 { m = f + 1 }
    }
    let r = x.sign == .minus ? -(m / p) : m / p
    return n == 0 ? r + 0.0 : r
}

// MARK: - Geometry (5g.5, rule G)

struct BoardGeometry: Hashable {
    let page: Int       // W
    let width: Int      // We = max(W, the minimum width)
    let colW: Int
    let gap: Int
    let rail: Int       // R
    var X: [Int] { (0..<5).map { 16 + $0 * (colW + gap) } }
    var boardW: Int { 32 + 5 * colW + 4 * gap + rail }
}

private func floorDiv(_ a: Int, _ b: Int) -> Int {
    let q = a / b
    return (a % b != 0 && (a < 0) != (b < 0)) ? q - 1 : q
}

/// G: the column width and the gutter for page width `page`; `rail` is R (2 when a part of column 4 calls a part of
/// column 5, else 0).
func boardGeometry(page W: Int, rail R: Int) -> BoardGeometry {
    let G = min(44, max(24, floorDiv(W - 32 - 5 * 104 - R, 4)))
    let wmin = 32 + 5 * 104 + 4 * G + R
    let we = max(W, wmin)
    let colW = max(104, min(220, floorDiv(we - 32 - 4 * G - R, 5)))
    let gap = min(52, max(G, floorDiv(we - 32 - 5 * colW - R, 4)))
    return BoardGeometry(page: W, width: we, colW: colW, gap: gap, rail: R)
}

// MARK: - Text compared by code points (as Python's str), never by canonical equivalence

/// a string as a key compared and hashed by its code points (UTF-8 bytes): Swift's String == would take "が" and
/// "か" + U+3099 as equal, the reference (Python str) does not. The text itself is never changed.
struct CP: Hashable {
    let s: String
    init(_ s: String) { self.s = s }
    static func == (a: CP, b: CP) -> Bool { a.s.utf8.elementsEqual(b.s.utf8) }
    func hash(into h: inout Hasher) { for b in s.utf8 { h.combine(b) }; h.combine(0xff as UInt8) }
}
@inline(__always) func cpEq(_ a: String, _ b: String) -> Bool { a.utf8.elementsEqual(b.utf8) }
@inline(__always) private func cpEq(_ a: String?, _ b: String?) -> Bool {
    switch (a, b) { case (nil, nil): return true; case let (x?, y?): return cpEq(x, y); default: return false }
}

// MARK: - Input and output

/// `s` on one line (11 5g.12): `\` as `\\`, U+000A as `\n`, U+000D as `\r`, and the other line ends of Python's
/// str.splitlines (U+000B, U+000C, U+001C, U+001D, U+001E, U+0085, U+2028, U+2029) as `\u` and four lower-case hex
/// digits (`\u2028`); every other character unchanged. With `\` written too, the text gives back one id only.
private func escapedLineEnds(_ s: String) -> String {
    var out = ""
    for u in s.unicodeScalars {
        switch u.value {
        case 0x5C: out += "\\\\"
        case 0x0A: out += "\\n"
        case 0x0D: out += "\\r"
        case 0x0B, 0x0C, 0x1C, 0x1D, 0x1E, 0x85, 0x2028, 0x2029: out += String(format: "\\u%04x", u.value)
        default: out.unicodeScalars.append(u)
        }
    }
    return out
}

enum BoardPlacementError: Error {
    case precondition(String)     // the input is outside the preconditions (input_problems)
    var reason: String {
        // one line always (5g.12): an id may hold a line end; see escapedLineEnds
        switch self { case .precondition(let s): return "precondition: " + escapedLineEnds(s) }
    }
}

/// The placement input (5g.6, PLACEMENT INPUT). Sizes are pt; heights are multiples of 0.5.
struct BoardInput: Hashable {
    struct Part: Hashable {
        var id: String
        var col: Int
        var rest: Bool = false
        var h: [Double] = []          // [normal, dense]; empty on a rest part
        static func == (a: Part, b: Part) -> Bool { cpEq(a.id, b.id) && a.col == b.col && a.rest == b.rest && a.h == b.h }
        func hash(into hs: inout Hasher) { hs.combine(CP(id)); hs.combine(col); hs.combine(rest); hs.combine(h) }
    }
    struct Edge: Hashable {
        var from: String
        var to: String
        var label: String? = nil      // only on a line into the band; "" is no label
        var labelW: Double? = nil
        static func == (a: Edge, b: Edge) -> Bool {
            cpEq(a.from, b.from) && cpEq(a.to, b.to) && cpEq(a.label, b.label) && a.labelW == b.labelW
        }
        func hash(into hs: inout Hasher) { hs.combine(CP(from)); hs.combine(CP(to)); hs.combine(label.map(CP.init)); hs.combine(labelW) }
    }
    struct GroupSizes: Hashable {
        var box: [Double] = [34, 26]
        var rowH: Double = 26
        var rowGap: Double = 6
        var rowTop: Double = 6
    }
    var v: Int = 1
    var name: String? = nil
    var page: Int
    var open: Bool
    var group = GroupSizes()
    var titleW: Double
    var parts: [Part]
    var edges: [Edge]

    static func == (a: BoardInput, b: BoardInput) -> Bool {
        a.v == b.v && cpEq(a.name, b.name) && a.page == b.page && a.open == b.open && a.group == b.group
            && a.titleW == b.titleW && a.parts == b.parts && a.edges == b.edges
    }
    func hash(into hs: inout Hasher) {
        hs.combine(v); hs.combine(name.map(CP.init)); hs.combine(page); hs.combine(open); hs.combine(group)
        hs.combine(titleW); hs.combine(parts); hs.combine(edges)
    }

    /// R of rule G: 2 when a part of column 4 calls a part of column 5
    var rail: Int {
        var col: [CP: Int] = [:]
        for p in parts { col[CP(p.id)] = p.col }
        return edges.contains { col[CP($0.from)] == 4 && col[CP($0.to)] == 5 } ? 2 : 0
    }
}

struct BoardLayout {
    struct Box { var id: String; var col: Int; var x: Double; var y: Double; var w: Double; var h: Double }
    struct Line { var from: String; var to: String; var points: [(Double, Double)] }
    struct Band { var y: Double; var h: Double }
    struct Label { var target: String; var text: String; var x: Double; var y: Double; var w: Double; var h: Double }
    struct Check {
        var cost: Double? = nil
        var corridorGap: [Int?]? = nil
        var corridorLines: [Int]? = nil
        var freeLines: [Int]? = nil
        var hlim: Double? = nil
        var layout: Int? = nil
        var secondPass: Int? = nil
        var denseByHeight: Int = 0
        var tracks: [Int]? = nil
    }
    var name: String
    var page: Int
    var width: Int
    var dense: Bool
    var geom: BoardGeometry
    var boxes: [Box]
    var edges: [Line]
    var band: Band?
    var labels: [Label]
    var bottom: Double
    var check: Check
}

// MARK: - Constants of the rule (layout_ref.py; none of them changes)

private let GAP = 14.0, PASS_TOP = 12.5, PASS_BOT = 12.5, PASS_STEP = 8.0, COR_TOP0 = 16.0, COR_FREE0 = 6.0
private let CAP_ALLOW = 40.0, COST_DETOUR = 4.0, COST_DETOUR_LINE = 100.0, DETOUR_TOL = 0.5, ENTER_OPEN = 12.0
private let FREE_CLEAR = 30.0, OPEN_MAX = 72.0, COST_DIP = 60.0, COST_EMPTY = 1.0, COST_BEND = 6.0, FREE_NEAR = 0.0
private let COST_MASS = 1.0, COST_TOP = 1.0, COST_BAR = 40.0, BAR_D = 13.0, COST_CROSS = 12.0, SLIDE_GAIN = 0.05
private let OVP = 20, SCREEN_H = 900.0
private let BAND_CLEAR = 24.0, BAND_HEAD = 36.0, BAND_ROWGAP = 14.0, BAND_FOOT = 18.0, CARD_INNER = 16.0
private let TRK_L = 6.0, TRK_PITCH = 6.0, TRK_SEP = 24.0, TRK_EXTRA = 2, TRK_D0 = 14.0, TRK_ROUNDS = 6
private let TRK_SWAP_MAX = 12, RAIL_MIN = 40.0, RAIL_PT = 50.0, HUG_D = 10.0, HUG_PT = 150.0, AIM_D = 14.0
private let AIM_PEN = 4.0, TITLE_X0 = 20.0, LANE_TOP = 12.0, LANE_UNDER = 31.0, LANE_STEP = 3.0, LBL_H = 18.0
private let LBL_GAP = 4.0, TAG_CLEAR = 10.0, ENTRY_IN = 24.0, BR_IN0 = 20.0, BR_IN1 = 34.0, FRAME_D = 12.0
private let FRAME_WIDE = 16.0, RADIUS = 5.0, FRAME_ROUNDS = 4, TRK_XTOL = 100000.0
private let NUM_MAX = 100000.0, H_MIN = 4.0

// MARK: - The graph of an input (graph_of_input), by model index

private final class BGraph {
    let n: Int
    let ids: [String]
    let col: [Int]
    let rest: [Bool]
    let hN: [Double], hD: [Double]
    let edges: [(a: Int, b: Int, label: String, labelW: Double?)]
    let gh: (Double, Double)
    let rowH: Double, rowGap: Double, rowTop: Double, titleW: Double
    let name: String

    init(_ inp: BoardInput) {
        n = inp.parts.count
        ids = inp.parts.map { $0.id }
        col = inp.parts.map { $0.col }
        rest = inp.parts.map { $0.rest }
        hN = inp.parts.map { $0.rest ? 0 : $0.h[0] }
        hD = inp.parts.map { $0.rest ? 0 : $0.h[1] }
        var index: [CP: Int] = [:]
        for (i, p) in inp.parts.enumerated() { index[CP(p.id)] = i }
        edges = inp.edges.map { e in (index[CP(e.from)]!, index[CP(e.to)]!, e.label ?? "", e.labelW) }
        gh = (inp.group.box[0], inp.group.box[1])
        rowH = inp.group.rowH
        rowGap = inp.group.rowGap
        rowTop = inp.group.rowTop
        titleW = inp.titleW
        name = inp.name ?? ""
    }
}

// MARK: - Keys of corridor lines and trunks (5g.7: an enum, never joined strings)

/// a corridor line: the callee b (code b) or the bus of caller a (code n + a)
private typealias CorCode = Int

/// the key of a trunk or of one end of a gutter item (layout_ref.py's tuples): a kind and two numbers (a model index,
/// a corridor code, a column); `g` is the gutter for the cost's items (0 elsewhere). Two keys are equal exactly when
/// the reference's tuples are, for any number of parts. The order (<) only groups equal keys; net_rank orders.
private struct NK: Hashable, Comparable {
    var g: Int = 0
    var kind: Int
    var x: Int = 0
    var y: Int = 0
    static func < (a: NK, b: NK) -> Bool {
        if a.g != b.g { return a.g < b.g }
        if a.kind != b.kind { return a.kind < b.kind }
        if a.x != b.x { return a.x < b.x }
        return a.y < b.y
    }
}
private let NK_S = 1, NK_Q = 2, NK_C = 3, NK_B = 4, NK_BR = 5, NK_GRP = 6, NK_ST = 7, NK_TC = 8, NK_TQ = 9, NK_TB = 10
@inline(__always) private func nk(_ kind: Int, _ x: Int = 0, _ y: Int = 0) -> NK { NK(kind: kind, x: x, y: y) }
@inline(__always) private func nkg(_ g: Int, _ k: NK) -> NK { var c = k; c.g = g; return c }
@inline(__always) private func nkKind(_ k: NK) -> Int { k.kind }
@inline(__always) private func nkX(_ k: NK) -> Int { k.x }
@inline(__always) private func nkY(_ k: NK) -> Int { k.y }
/// ("t",) + dst for the dst kinds that may name a trunk ("c", "q", "b")
@inline(__always) private func nkCanTarget(_ k: NK) -> Bool { let t = nkKind(k); return t == NK_Q || t == NK_C || t == NK_B }
private func nkTarget(_ k: NK) -> NK {
    let t = nkKind(k)
    var c = k
    c.kind = t == NK_C ? NK_TC : (t == NK_Q ? NK_TQ : NK_TB)
    return c
}

/// net_rank: (kind word rank, model index) pairs compared item by item; a shorter list that is a prefix first
private func netRank(_ k: NK, n: Int) -> [Int] {
    func cor(_ c: CorCode) -> [Int] { c >= n ? [2, c - n] : [1, c] }
    let x = nkX(k), y = nkY(k)
    switch nkKind(k) {
    case NK_S: return [0, 1, 1, x]
    case NK_Q: return [0, 2] + cor(x) + [3, y]
    case NK_C: return [0, 0, 1, x]
    case NK_B: return [0, 2, 1, x]
    case NK_BR: return [0, 4, 1, x, 1, y]
    case NK_GRP: return [0, 3]
    case NK_ST: return [0, 6, 1, x, 1, y]
    case NK_TC: return [0, 0, 0, 0, 1, x]
    case NK_TQ: return [0, 0, 0, 2] + cor(x) + [3, y]
    default: return [0, 0, 0, 2, 1, x]          // NK_TB
    }
}

private func lexLess(_ a: [Int], _ b: [Int]) -> Bool {
    for i in 0..<min(a.count, b.count) where a[i] != b[i] { return a[i] < b[i] }
    return a.count < b.count
}

private func lexLessD(_ a: [Double], _ b: [Double]) -> Bool {
    for i in 0..<min(a.count, b.count) where a[i] != b[i] { return a[i] < b[i] }
    return a.count < b.count
}

// MARK: - R6: where lines enter (shared_entry, callee_entries, entry_lines)

private func innerSpan(_ top: Double, _ h: Double) -> (Double, Double) {
    if h < 2 * CARD_INNER + 1 { let c = top + h / 2; return (c, c) }
    return (top + CARD_INNER, top + h - CARD_INNER)
}

private func sharedEntry(_ top: Double, _ h: Double, _ atts: [Double], _ skips: [(Double, Double)]) -> Double {
    let cen = top + h / 2
    let (lb, hb) = innerSpan(top, h)
    let amin = atts[0], amax = atts[atts.count - 1]
    let lo = max(amin, lb), hi = min(amax, hb)
    var e0: Double
    if lo <= hi {
        e0 = min(max(cen, lo), hi)
    } else {
        let near = amin > hb ? amin : amax
        e0 = min(max(near, lb), hb)
    }
    if !skips.isEmpty {
        func exc(_ e: Double) -> Double {
            var s = 0.0
            for (p, t) in skips { s += abs(p - t) + abs(t - e) - abs(p - e) }
            return s
        }
        let start = e0
        var best = e0
        var bk = (pyRound(exc(e0), 1), abs(e0 - start))
        for c in [lb, hb] {
            let k = (pyRound(exc(c), 1), abs(c - start))
            if k < bk { bk = k; best = c }
        }
        e0 = best
    }
    func tiny(_ c: Double) -> Int {
        var k = 0
        for v in atts where 0.01 < abs(v - c) && abs(v - c) < 2 * RADIUS { k += 1 }
        return k
    }
    if tiny(e0) > 0 {
        var cands = [e0]
        for v in atts {
            for c in [v - 2 * RADIUS, v + 2 * RADIUS] where lb - 0.01 <= c && c <= hb + 0.01 { cands.append(c) }
        }
        let start = e0
        var best = cands[0]
        var bk = (tiny(cands[0]), abs(cands[0] - start))
        for c in cands.dropFirst() {
            let k = (tiny(c), abs(c - start))
            if k < bk { bk = k; best = c }
        }
        e0 = best
    }
    return e0
}

/// one line into a callee (entry_lines): from a caller in the column before (adj) or from further left (far)
private struct EntryLine {
    var adj: Bool
    var caller: Int = -1            // adj: the caller
    var arr: Double
    var span: (Double, Double)? = nil
    var prevs: [Double] = []
    var row: Bool
    var cs: [Int] = []              // far: the callers
    var rprevs: [Double] = []
}

/// callee_entries: (leaves at, enters at, straight) for every line, in the order of `lines`
private func calleeEntries(_ top: Double, _ h: Double, _ lines: [EntryLine]) -> [(Double, Double, Bool)] {
    let (lb, hb) = innerSpan(top, h)
    var out = [(Double, Double, Bool)](repeating: (0, 0, false), count: lines.count)
    var levels: [Double] = []
    for grp in [false, true] {
        let ls = lines.indices.filter { lines[$0].row == grp }
        if ls.isEmpty { continue }
        var rest: [Int] = []
        for i in ls {
            let ln = lines[i]
            let a = ln.arr
            var v: Double? = nil
            if let sp = ln.span {
                let lo = max(sp.0, lb), hi = min(sp.1, hb)
                if lo <= hi + 1e-9 { v = min(max(a, lo), hi) }
            } else if lb - 0.01 <= a && a <= hb + 0.01 {
                v = min(max(a, lb), hb)
            }
            if let v = v {
                out[i] = (ln.span != nil ? v : a, v, true)
                levels.append(v)
            } else {
                rest.append(i)
            }
        }
        if rest.isEmpty { continue }
        if !levels.isEmpty {
            let topL = levels.min()!, botL = levels.max()!
            for i in rest {
                let e = lines[i].arr < topL ? topL : botL
                out[i] = (lines[i].arr, e, false)
            }
        } else {
            var set: [Double] = []
            for i in rest {
                let r = pyRound(lines[i].arr, 2)
                if !set.contains(r) { set.append(r) }
            }
            let atts = set.sorted()
            var skips: [(Double, Double)] = []
            for i in rest { for p in lines[i].prevs { skips.append((p, lines[i].arr)) } }
            let e = sharedEntry(top, h, atts, skips)
            for i in rest { out[i] = (lines[i].arr, e, abs(lines[i].arr - e) < 0.01) }
            levels.append(e)
        }
    }
    return out
}

private func entryLines(cs: [Int], cb: Int, col: (Int) -> Int, centre: (Int) -> Double,
                        inner: (Int) -> (Double, Double), plev: (Int, Int) -> Double, nout: (Int) -> Int,
                        rows: (Int) -> Bool) -> [EntryLine] {
    var lines: [EntryLine] = []
    var farKeys: [Double] = []
    var far: [Double: EntryLine] = [:]
    for c in cs {
        if col(c) == cb - 1 {
            lines.append(EntryLine(adj: true, caller: c, arr: centre(c), span: nout(c) == 1 ? inner(c) : nil,
                                   row: rows(c)))
        } else {
            let arr = pyRound(plev(c, cb - 1), 2)
            let prev = col(c) == cb - 2 ? centre(c) : plev(c, cb - 2)
            var f = far[arr] ?? EntryLine(adj: false, arr: arr, row: true)
            if far[arr] == nil { farKeys.append(arr) }
            f.cs.append(c)
            if rows(c) { f.rprevs.append(prev) } else { f.row = false; f.prevs.append(prev) }
            far[arr] = f
        }
    }
    for arr in farKeys.sorted() {
        var f = far[arr]!
        if f.row { f.prevs = f.rprevs }
        f.rprevs = []
        lines.append(f)
    }
    return lines
}

// MARK: - Placement (plan_board, place)

private struct CKey {               // one corridor line of one column (corridor_keys)
    var code: CorCode
    var members: [Int] = []
    var phase = 2
    var ideal1: Double? = nil, ideal2: Double? = nil, low1: Double? = nil, low2: Double? = nil
    var mk = Int.max
    var ideal: Double = 0, low: Double = 0
}

private struct ColPlan {            // column_plan, and after apply_col its result
    var seq: [Int] = []
    var fill: [Int] = []
    var seq2: [Int] = []
    var arrive: [Int: Double] = [:]
    var akindCor: [Int: Bool] = [:]       // true: the highest arrival comes through the corridor (COR), else ADJ
    var keys: [CKey] = []
    var F: [Int] = []
    var g = 0
    var nfree = 0
    var ncor = 0
}

private struct RunResult {
    var tops: [Double]
    var lv: [Double?]               // per index of ColPlan.keys
    var PH: Double
    var F: [Int]
    var g: Int
    var below: [Bool?]              // per index of ColPlan.keys: nil = not below; true = straight from its caller
    var nbelow: Int
}

/// the positions of one evaluation: y, the corridor levels (pass_level), their keys and the free flags
private struct BState {
    var y: [Double?]
    var PL: [Double?]               // (b, j) -> level, at b * 5 + j
    var PK: [CorCode?]              // (b, j) -> corridor key
    var free: [Bool]                // ("free", b, j)
}

private struct Stats {
    var cost: Double? = nil
    var corridorGap: [Int?]? = nil
    var corridorLines: [Int]? = nil
    var freeLines: [Int]? = nil
    var hlim0: Double? = nil
    var layout: Int? = nil
    var secondPass: Int? = nil
    var denseByHeight = 0
    var tracks: [Int]? = nil
}

private final class Plan {
    var dense = false
    var geo: BoardGeometry
    var y: [Double?] = []
    var H: [Double] = []
    var PL: [Double?] = []
    var PK: [CorCode?] = []
    var restIds: [Bool] = []
    var groupY: Double? = nil
    var GH = 0.0
    var hcClosed = 0.0
    var S = Stats()
    init(geo: BoardGeometry) { self.geo = geo }
}

private final class Placer {
    let g: BGraph
    let n: Int
    let dense: Bool
    let geo: BoardGeometry
    let colW: Double
    let col: [Int]
    var H: [Double]
    let GH: Double
    var fwd: [(Int, Int)] = []
    var callers: [[Int]]
    var outs: [[Int]]
    var sameCallers: [[Int]]
    var restIds: [Bool]
    var restOnly: [Bool]
    var ph1: [Bool]
    var lineless: [Bool]
    var y0: [Double?]
    var order0: [Int] = []
    var order1: [Int] = []
    var colids: [[Int]] = [[], [], [], [], [], []]
    var Hlim = 0.0
    var col1Closed = 0.0
    var groupY: Double? = nil
    var through: [[(Int, Int, Int)]] = [[], [], [], []]
    var slOn = false, slNear = false
    let slOpen = OPEN_MAX
    var S = Stats()

    init(_ g: BGraph, dense: Bool, geo: BoardGeometry) {
        self.g = g
        n = g.n
        self.dense = dense
        self.geo = geo
        colW = Double(geo.colW)
        col = g.col
        restIds = g.rest
        H = (0..<g.n).map { g.rest[$0] ? g.rowH : (dense ? g.hD[$0] : g.hN[$0]) }
        GH = dense ? g.gh.1 : g.gh.0
        callers = Array(repeating: [], count: g.n)
        outs = Array(repeating: [], count: g.n)
        sameCallers = Array(repeating: [], count: g.n)
        restOnly = Array(repeating: false, count: g.n)
        ph1 = Array(repeating: true, count: g.n)
        lineless = Array(repeating: false, count: g.n)
        y0 = Array(repeating: nil, count: g.n)
        var seen = Set<Int>()
        for e in g.edges {
            let a = e.a, b = e.b
            if col[a] < col[b] && col[b] <= 4 && !seen.contains(a * n + b) {
                seen.insert(a * n + b)
                fwd.append((a, b))
            }
        }
        for (a, b) in fwd {
            callers[b].append(a)
            outs[a].append(b)
        }
        var isSameCaller = Array(repeating: false, count: n)
        for e in g.edges where col[e.a] == col[e.b] && e.a != e.b && col[e.a] <= 4 {
            sameCallers[e.b].append(e.a)
            isSameCaller[e.a] = true
        }
        func reach(_ start: [Int]) -> [Bool] {
            var seen = Array(repeating: false, count: n)
            var st = start
            for s in start { seen[s] = true }
            while let a = st.popLast() {
                for b in outs[a] where !seen[b] { seen[b] = true; st.append(b) }
            }
            return seen
        }
        let contract = reach((0..<n).filter { col[$0] == 1 && !restIds[$0] })
        let rests = (0..<n).filter { restIds[$0] }
        if !rests.isEmpty {
            let grp = reach(rests)
            for p in 0..<n where grp[p] && 2 <= col[p] && col[p] <= 4 && !contract[p] { restOnly[p] = true }
        }
        for p in 0..<n { ph1[p] = !restIds[p] && !restOnly[p] }
        for p in 0..<n where 2 <= col[p] && col[p] <= 4 {
            lineless[p] = callers[p].isEmpty && outs[p].isEmpty && sameCallers[p].isEmpty && !isSameCaller[p]
        }
        for p in 0..<n { colids[col[p]].append(p) }
        // P1: columns 0 and 1
        var cur = 0.0
        order0 = colids[0]
        for p in order0 { y0[p] = cur; cur += H[p] + GAP }
        let c1c = colids[1].filter { !restIds[$0] }
        let c1r = colids[1].filter { restIds[$0] }
        cur = 0.0
        for p in c1c { y0[p] = cur; cur += H[p] + GAP }
        let cbot = c1c.isEmpty ? 0.0 : c1c.map { y0[$0]! + H[$0] }.max()!
        if !c1r.isEmpty {
            let gy = c1c.isEmpty ? 0.0 : cbot + GAP
            groupY = gy
            cur = gy + GH + g.rowTop
            for p in c1r { y0[p] = cur; cur += g.rowH + g.rowGap }
            col1Closed = gy + GH
        } else {
            col1Closed = cbot
        }
        order1 = c1c + c1r
        // P2: the cap
        var hl = [packed(colids[2]), packed(colids[3]), packed(colids[4]), packed(order0), col1Closed]
        Hlim = hl.removeFirst()
        for v in hl where v > Hlim { Hlim = v }
        S.hlim0 = Hlim
        for j in 1...3 {
            for (a, b) in fwd where col[a] < j && j < col[b] {
                through[j].append((a, b, (ph1[a] && ph1[b]) ? 1 : 2))
            }
        }
    }

    func packed(_ ids: [Int]) -> Double {
        if ids.isEmpty { return 0.0 }
        var s = 0.0
        for i in ids { s += H[i] }
        return s + GAP * Double(max(0, ids.count - 1))
    }

    @inline(__always) func cen(_ st: BState, _ c: Int) -> Double { st.y[c]! + H[c] / 2 }

    func lvl(_ st: BState, _ c: Int, _ b: Int, _ j: Int) -> Double {
        if col[c] >= j - 1 { return st.y[c]! + H[c] / 2 }
        return st.PL[b * 5 + j - 1] ?? (st.y[c]! + H[c] / 2)
    }

    func inner(_ st: BState, _ p: Int) -> (Double, Double) { innerSpan(st.y[p]!, H[p]) }

    func corridorKeys(_ j: Int, _ st: BState) -> [CKey] {
        var nAll = [Int: Int]()
        for (_, b, _) in through[j] { nAll[b, default: 0] += 1 }
        var keys: [CKey] = []
        var at: [CorCode: Int] = [:]
        for (a, b, ph) in through[j] {
            if st.y[a] == nil { continue }
            let code = nAll[b] == 1 ? n + a : b
            var i = at[code] ?? -1
            if i < 0 { i = keys.count; at[code] = i; keys.append(CKey(code: code)) }
            if !keys[i].members.contains(b) { keys[i].members.append(b) }
            keys[i].mk = min(keys[i].mk, b)
            let v = lvl(st, a, b, j)
            if ph == 1 {
                keys[i].phase = 1
                keys[i].ideal1 = keys[i].ideal1.map { min($0, v) } ?? v
                keys[i].low1 = keys[i].low1.map { max($0, v) } ?? v
            }
            keys[i].ideal2 = keys[i].ideal2.map { min($0, v) } ?? v
            keys[i].low2 = keys[i].low2.map { max($0, v) } ?? v
        }
        for i in keys.indices {
            keys[i].ideal = keys[i].ideal1 ?? keys[i].ideal2!
            keys[i].low = keys[i].low1 ?? keys[i].low2!
        }
        return keys
    }

    func rootEst(_ r: Int, _ j: Int, _ st: BState) -> Double? {
        var best: Double? = nil
        for b in outs[r] where ph1[b] {
            for c in callers[b] {
                if c == r || !ph1[c] || st.y[c] == nil { continue }
                if col[c] < j {
                    let v = lvl(st, c, b, j)
                    if best == nil || v < best! { best = v }
                }
            }
        }
        return best
    }

    /// P3 a-c: the order of column j and its corridor lines
    func columnPlan(_ j: Int, _ st: BState, usePK: Bool) -> ColPlan {
        let ids1 = colids[j].filter { ph1[$0] }
        let ids2 = colids[j].filter { !ph1[$0] }
        struct Conn { var lv0: Double; var tie: [Double]; var tie2: [Double]; var m: Int }
        var conn: [Conn] = []
        var lateRoots: [Int] = [], free: [Int] = []
        var cp = ColPlan()
        var akindCor: [Int: Bool] = [:]
        for pid in ids1 {
            let cs = callers[pid].filter { ph1[$0] && st.y[$0] != nil }
            if !cs.isEmpty {
                let arr = cs.map { (lvl(st, $0, pid, j), $0) }.sorted { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 < $1.1 }
                let lv = arr.map { $0.0 }
                cp.arrive[pid] = lv[0]
                let adj = col[arr[0].1] == j - 1 || (usePK && st.free[pid * 5 + j - 1])
                akindCor[pid] = !adj
                let tie2 = callers[pid].filter { !ph1[$0] && st.y[$0] != nil }.map { lvl(st, $0, pid, j) }.sorted()
                conn.append(Conn(lv0: lv[0], tie: lv, tie2: tie2, m: pid))
            } else if outs[pid].contains(where: { ph1[$0] }) {
                if let est = rootEst(pid, j, st) {
                    cp.arrive[pid] = est
                    akindCor[pid] = false
                    conn.append(Conn(lv0: est, tie: [est], tie2: [], m: pid))
                } else {
                    lateRoots.append(pid)
                }
            } else {
                free.append(pid)
            }
        }
        conn.sort { a, b in
            if a.lv0 != b.lv0 { return a.lv0 < b.lv0 }
            if a.tie != b.tie { return lexLessD(a.tie, b.tie) }
            if a.tie2 != b.tie2 { return lexLessD(a.tie2, b.tie2) }
            return a.m < b.m
        }
        var seq = conn.map { $0.m }
        var fillers: [Int] = []
        for pid in lateRoots + free {
            let sc = sameCallers[pid].filter { seq.contains($0) }
            let late = lateRoots.contains(pid)
            if sc.isEmpty && late {
                var sc2: [Int] = []
                for b in outs[pid] where ph1[b] {
                    for c in callers[b] where c != pid && seq.contains(c) { sc2.append(c) }
                }
                if !sc2.isEmpty {
                    let k = sc2.map { seq.firstIndex(of: $0)! }.min()!
                    seq.insert(pid, at: k + 1)
                    continue
                }
            }
            if !sc.isEmpty {
                let k = sc.map { seq.firstIndex(of: $0)! }.max()!
                seq.insert(pid, at: k + 1)
            } else {
                fillers.append(pid)
            }
        }
        fillers.sort()
        var keyed: [(Double, Int)] = []
        for pid in ids2 {
            let lv = callers[pid].filter { st.y[$0] != nil }.map { lvl(st, $0, pid, j) }.sorted()
            keyed.append((lv.first ?? 0.0, pid))
        }
        keyed.sort { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 < $1.1 }
        cp.seq = seq
        cp.fill = fillers
        cp.seq2 = keyed.map { $0.1 }
        cp.keys = j <= 3 ? corridorKeys(j, st) : []
        cp.akindCor = akindCor
        return cp
    }

    func want(_ cp: ColPlan, _ pid: Int, _ t0: Double) -> Double {
        guard let ar = cp.arrive[pid] else { return t0 }
        let h = H[pid]
        let anc = cp.akindCor[pid] == true ? ar - (h - CARD_INNER) : ar - h / 2
        return max(t0, anc)
    }

    /// corridor_levels over the keys `idx` (indices of `keys`): the order and the level of each
    func corridorLevels(_ keys: [CKey], _ idx: [Int], _ hint: [CorCode: (Double, Double)]?, _ lo: Double,
                        _ hi: Double) -> ([Int], [Double]) {
        let K = idx.count
        let ks: [Int]
        if let hint = hint, !hint.isEmpty {
            ks = idx.sorted { a, b in
                let ka = hint[keys[a].code]?.0 ?? keys[a].ideal, kb = hint[keys[b].code]?.0 ?? keys[b].ideal
                return ka != kb ? ka < kb : keys[a].mk < keys[b].mk
            }
        } else {
            ks = idx.sorted { a, b in
                let ra = keys[a].low > lo + 0.01 ? 0 : 1, rb = keys[b].low > lo + 0.01 ? 0 : 1
                if ra != rb { return ra < rb }
                if keys[a].ideal != keys[b].ideal { return keys[a].ideal < keys[b].ideal }
                return keys[a].mk < keys[b].mk
            }
        }
        var out: [Double] = []
        var prev: Double? = nil
        for (q, kk) in ks.enumerated() {
            let loQ = prev == nil ? lo + PASS_STEP * Double(q) : max(lo + PASS_STEP * Double(q), prev! + PASS_STEP)
            let hiQ = hi - PASS_STEP * Double(K - 1 - q)
            let t: Double
            if let hint = hint, !hint.isEmpty, let h = hint[keys[kk].code] { t = h.1 } else { t = keys[kk].ideal }
            var v = t <= hiQ + 0.01 ? max(loQ, t) : loQ
            v = min(v, max(hiQ, loQ))
            out.append(v)
            prev = v
        }
        return (ks, out)
    }

    /// column_run: the column with its corridor in slot gi (P3 e, g)
    func columnRun(_ cp: ColPlan, _ gi: Int, _ hint: [CorCode: (Double, Double)]?, _ free: Set<Int>?,
                   _ nocap: Bool, _ hiCap: Double?) -> RunResult? {
        let seq = cp.seq
        let freeSet = free ?? []
        let idx = cp.keys.indices.filter { !freeSet.contains($0) }
        let K = idx.count
        let hintOn = hint != nil && !hint!.isEmpty
        var fl = cp.fill[...]
        var F: [Int] = [], tops: [Double] = [], needs: [Double] = []
        var pb: Double? = nil
        var soft = 0.0
        var gSet: Int? = nil

        func put(_ pid: Int, _ t: Double, _ need: Double) {
            F.append(pid)
            tops.append(t)
            needs.append(need)
            pb = t + H[pid]
        }
        func gapAbove(_ cor: Bool) -> (Double, Double) {
            var need: Double, t0: Double
            if let p = pb {
                need = cor ? max(GAP, PASS_TOP + PASS_STEP * Double(K - 1) + PASS_BOT) : GAP
                t0 = p + need
            } else {
                need = cor ? (COR_TOP0 + PASS_STEP * Double(K - 1) + PASS_BOT) : 0.0
                t0 = need
            }
            if cor {
                gSet = F.count
                let base = pb ?? 0.0
                let lo = pb == nil ? COR_TOP0 : pb! + PASS_TOP
                var hi = base + slOpen - PASS_BOT
                if let hc = hiCap { hi = min(hi, hc) }
                hi = max(lo + PASS_STEP * Double(K - 1), hi)
                let (_, wl) = corridorLevels(cp.keys, idx, hint, lo, hi)
                let last = wl[wl.count - 1]
                if hintOn && last + PASS_BOT > t0 { soft = last + PASS_BOT - t0 }
                t0 = max(t0, last + PASS_BOT)
            }
            return (need, t0)
        }

        for (i, pid) in seq.enumerated() {
            var (need, t0) = gapAbove(K > 0 && i == gi)
            let t = want(cp, pid, t0)
            var room = t
            if slOn && t > t0 + 0.01, let ar = cp.arrive[pid], H[pid] >= 2 * CARD_INNER + 1 {
                room = max(t, ar - CARD_INNER)
            }
            while let f0 = fl.first, t0 + H[f0] + GAP <= room + 0.01 {
                fl.removeFirst()
                put(f0, t0, need)
                need = GAP
                t0 = pb! + GAP
            }
            put(pid, max(t, t0), need)
        }
        let tail = Array(fl) + cp.seq2
        if K > 0 && gi > seq.count + tail.count { return nil }
        for (k, pid) in tail.enumerated() {
            let (need, t0) = gapAbove(K > 0 && gi == seq.count + k)
            put(pid, t0, need)
        }
        let nF = F.count
        let g = gSet ?? nF
        var sNeeds = 0.0
        for v in needs { sNeeds += v }
        var sH = 0.0
        for q in F { sH += H[q] }
        var PH = sNeeds + sH
        if nF > 0 {
            if PH > Hlim + CAP_ALLOW + 0.01 && K > 0 && g < nF && !nocap { return nil }
            var limit = max(Hlim, PH)
            if 0 < soft && soft <= ENTER_OPEN && PH + soft <= Hlim + CAP_ALLOW + 0.01 && g < nF {
                needs[g] += soft
                PH += soft
                limit = max(Hlim, PH)
            }
            var up = limit - H[F[nF - 1]]
            var i = nF - 1
            while i >= 0 {
                tops[i] = min(tops[i], up)
                if i > 0 { up = tops[i] - needs[i] - H[F[i - 1]] }
                i -= 1
            }
        }
        var lv = [Double?](repeating: nil, count: cp.keys.count)
        if K > 0 {
            let lo: Double, hi: Double
            if nF == 0 { lo = COR_FREE0; hi = 1e9 }
            else if g == 0 { lo = COR_TOP0; hi = tops[0] - PASS_BOT }
            else if g >= nF { lo = tops[nF - 1] + H[F[nF - 1]] + PASS_TOP; hi = 1e9 }
            else { lo = tops[g - 1] + H[F[g - 1]] + PASS_TOP; hi = tops[g] - PASS_BOT }
            let (ks, wl) = corridorLevels(cp.keys, idx, hint, lo, hi)
            let last = wl[wl.count - 1]
            if 0 <= g && g < nF && tops[g] - PASS_BOT > last + 0.01 && (hiCap == nil || last < hiCap! - 0.01) {
                return columnRun(cp, gi, hint, free, nocap, last)
            }
            for (kk, v) in zip(ks, wl) { lv[kk] = v }
        }
        for kk in freeSet { lv[kk] = 0.0 }
        return RunResult(tops: tops, lv: lv, PH: PH, F: F, g: g,
                         below: [Bool?](repeating: nil, count: cp.keys.count), nbelow: freeSet.count)
    }

    /// column_fit: the lines that do not go through the corridor (P3 f)
    func columnFit(_ cp: ColPlan, _ gi: Int, _ hint: [CorCode: (Double, Double)]?) -> RunResult? {
        let keys = cp.keys
        if keys.isEmpty { return columnRun(cp, gi, hint, nil, false, nil) }
        guard let res = columnRun(cp, gi, hint, nil, true, nil) else { return nil }
        let n = res.F.count
        if n == 0 || res.g >= n { return res }
        let order = keys.indices.sorted { keys[$0].ideal != keys[$1].ideal ? keys[$0].ideal < keys[$1].ideal
                                                                           : keys[$0].mk < keys[$1].mk }
        var bottom = -Double.infinity
        for (t, q) in zip(res.tops, res.F) { bottom = max(bottom, t + H[q]) }
        var cor0 = Double.infinity
        for v in res.lv { if let v = v { cor0 = min(cor0, v) } }
        if cor0 == .infinity { cor0 = 0.0 }
        let below0 = bottom + FREE_CLEAR
        func goesBelow(_ kk: Int) -> Bool {
            let hiK = keys[kk].ideal, lowK = max(keys[kk].ideal, keys[kk].low)
            if hiK >= below0 - 0.01 { return true }
            if !slNear { return false }
            let dBelow = max(0.0, below0 - lowK)
            let dCor = hiK > cor0 + slOpen ? hiK - (cor0 + slOpen) : (lowK < cor0 ? cor0 - lowK : 0.0)
            return dBelow + FREE_NEAR < dCor
        }
        let out = order.filter { goesBelow($0) }
        let rest = order.filter { !out.contains($0) }
        var m = rest.count
        if out.isEmpty && res.PH <= Hlim + CAP_ALLOW + 0.01 { return res }
        let over = res.PH - PASS_STEP * Double(out.count) - (Hlim + CAP_ALLOW)
        if over > 0.01 {
            m = max(0, min(m, m - Int((over / PASS_STEP - 1e-6).rounded(.up)) + 1))
        }
        var res2: RunResult? = nil
        var drop: [Int] = []
        while true {
            drop = out + Array(rest[m...])
            res2 = columnRun(cp, gi, hint, Set(drop), false, nil)
            if res2 != nil || m == 0 { break }
            m -= 1
        }
        guard var r2 = res2 else { return nil }
        var b2 = -Double.infinity
        for (t, q) in zip(r2.tops, r2.F) { b2 = max(b2, t + H[q]) }
        var prev: Double? = nil
        let sortedDrop = drop.sorted { keys[$0].ideal != keys[$1].ideal ? keys[$0].ideal < keys[$1].ideal
                                                                         : keys[$0].mk < keys[$1].mk }
        for kk in sortedDrop {
            var v = max(keys[kk].ideal, b2 + FREE_CLEAR)
            if let p = prev { v = max(v, p + PASS_STEP) }
            r2.below[kk] = abs(v - keys[kk].ideal) < 0.01
            r2.lv[kk] = v
            prev = v
        }
        r2.nbelow = drop.count
        return r2
    }

    func applyCol(_ j: Int, _ cp: ColPlan, _ res: RunResult, _ st: inout BState) -> ColPlan {
        for (pid, t) in zip(res.F, res.tops) { st.y[pid] = t }
        for (kk, v) in res.lv.enumerated() {
            guard let v = v else { continue }
            for b in cp.keys[kk].members {
                st.PL[b * 5 + j] = v
                st.PK[b * 5 + j] = cp.keys[kk].code
                if res.below[kk] == true { st.free[b * 5 + j] = true }
            }
        }
        var out = cp
        out.F = res.F
        out.g = res.g
        out.nfree = res.nbelow
        out.ncor = cp.keys.count - res.nbelow
        return out
    }

    // ---------------------------------------------------------------- the cost (P5)

    struct BLine { var a: Int; var b: Int; var Ls: [Double]; var st: Bool }

    func boardLines(_ st: BState) -> [BLine] {
        var insOrder: [Int] = []
        var ins = [[Int]](repeating: [], count: n)
        var nout = [Int](repeating: 0, count: n)
        for (a, b) in fwd {
            if st.y[a] == nil || st.y[b] == nil || col[a] < 1 { continue }
            if ins[b].isEmpty { insOrder.append(b) }
            ins[b].append(a)
            nout[a] += 1
        }
        var out: [BLine] = []
        for b in insOrder {
            let cb = col[b]
            let lines = entryLines(cs: ins[b], cb: cb, col: { self.col[$0] }, centre: { self.cen(st, $0) },
                                   inner: { self.inner(st, $0) },
                                   plev: { c, j in st.PL[b * 5 + j] ?? self.cen(st, c) }, nout: { nout[$0] },
                                   rows: { self.restIds[$0] })
            let res = calleeEntries(st.y[b]!, H[b], lines)
            for (li, ln) in lines.enumerated() {
                let (ex, en, s) = res[li]
                for a in (ln.adj ? [ln.caller] : ln.cs) {
                    var Ls = [ln.adj ? ex : cen(st, a)]
                    if col[a] + 1 < cb {
                        for j in (col[a] + 1)..<cb { Ls.append(st.PL[b * 5 + j] ?? cen(st, a)) }
                    }
                    Ls.append(en)
                    out.append(BLine(a: a, b: b, Ls: Ls, st: s))
                }
            }
        }
        return out
    }

    func cost(_ st: BState) -> Double {
        let BL = boardLines(st)
        var items: [[CItem]] = [[], [], []]
        var ex = [0.0, 0.0, 0.0]
        var bends = [0, 0, 0]
        for ln in BL {
            let Ls = ln.Ls
            var s = 0.0
            var nb = 0
            for i in 1..<Ls.count {
                s += abs(Ls[i] - Ls[i - 1])
                if abs(Ls[i] - Ls[i - 1]) > 0.01 { nb += 1 }
            }
            let e = s - abs(Ls[Ls.count - 1] - Ls[0])
            let views = restIds[ln.a] ? [2] : [1, 2]
            let cb = col[ln.b]
            for view in views {
                ex[view] += COST_DETOUR * e + (e > DETOUR_TOL ? COST_DETOUR_LINE : 0.0)
                bends[view] += nb
                for (q, k) in (col[ln.a]..<cb).enumerated() {
                    let src: NK = k == col[ln.a] ? nk(NK_S, ln.a) : nk(NK_Q, st.PK[ln.b * 5 + k] ?? ln.b, k)
                    let dst: NK = k == cb - 1 ? nk(NK_C, ln.b) : nk(NK_Q, st.PK[ln.b * 5 + k + 1] ?? ln.b, k + 1)
                    let s2 = ln.st && k == cb - 1 && k == col[ln.a]
                    items[view].append(CItem(k: k, src: nkg(k, src), dst: nkg(k, dst), yin: Ls[q], yout: Ls[q + 1],
                                             st: s2, stKey: nkg(k, nk(NK_ST, ln.a, ln.b))))
                }
            }
        }
        var ink = 0.0
        var xs = 0
        for view in 1...2 {
            let (s, x) = trunkTerms(items[view])
            ink += s
            xs += x
        }
        var empty = 0.0
        for c in 2...4 where !colids[c].isEmpty {
            var bot = -Double.infinity
            var t0 = Double.infinity
            for q in colids[c] { bot = max(bot, st.y[q]! + H[q]); t0 = min(t0, st.y[q]!) }
            empty += bot - packed(colids[c])
            var crosses = false
            for b in 0..<n where st.y[b] != nil {
                if let v = st.PL[b * 5 + c], v < t0 { crosses = true; break }
            }
            if !crosses { empty += COST_TOP * t0 }
            if COST_MASS > 0 && c >= 3 {
                let ids = colids[c].enumerated().sorted { a, b in
                    st.y[a.element]! != st.y[b.element]! ? st.y[a.element]! < st.y[b.element]! : a.offset < b.offset
                }.map { $0.element }
                var acc = 0.0, p = 0.0
                for q in ids { acc += st.y[q]! - p; p += H[q] + GAP }
                empty += COST_MASS * acc / Double(ids.count)
            }
        }
        var bar = 0
        for view in 1...2 {
            for j in 2...3 {
                var lv: [Double] = []
                for ln in BL where col[ln.a] < j && j < col[ln.b] && (view == 2 || !restIds[ln.a]) {
                    let v = pyRound(ln.Ls[j - col[ln.a]], 1)
                    if !lv.contains(v) { lv.append(v) }
                }
                lv.sort()
                if lv.count > 1 { for i in 1..<lv.count where lv[i] - lv[i - 1] < BAR_D - 0.01 { bar += 1 } }
            }
        }
        var dip = 0
        for view in 1...2 {
            for j in 2...3 {
                let flBot = colids[j].filter { lineless[$0] }.map { st.y[$0]! + H[$0] }
                if flBot.isEmpty { continue }
                let topF = flBot.min()!
                var seenK: [Double] = []
                var seen: [Double: Double] = [:]
                for ln in BL where col[ln.a] < j && j < col[ln.b] && (view == 2 || !restIds[ln.a]) {
                    let k = pyRound(ln.Ls[j - col[ln.a]], 1)
                    if seen[k] == nil { seenK.append(k) }
                    seen[k] = min(seen[k] ?? 1e9, ln.Ls[0])
                }
                for v in seenK where v > topF - 0.01 && v > seen[v]! + 0.01 { dip += 1 }
            }
        }
        var total = ink + ex[1]
        total = total + ex[2]
        total = total + COST_EMPTY * empty
        total = total + COST_CROSS * Double(xs)
        total = total + COST_BEND * Double(bends[1] + bends[2])
        total = total + COST_BAR * Double(bar)
        return total + COST_DIP * Double(dip)
    }

    // ---------------------------------------------------------------- P5: the search

    func candidates(_ cp: ColPlan) -> [Int] {
        let n = cp.seq.count + cp.fill.count + cp.seq2.count
        return cp.keys.isEmpty ? [n] : Array(0...n)
    }

    struct Eval {
        var cost: Double
        var g2: Int
        var g3: Int
        var st: BState
        var plans: [ColPlan?]
        func less(_ o: Eval) -> Bool {
            if cost != o.cost { return cost < o.cost }
            if g2 != o.g2 { return g2 < o.g2 }
            return g3 < o.g3
        }
    }

    func initialState() -> BState {
        BState(y: y0, PL: Array(repeating: nil, count: n * 5), PK: Array(repeating: nil, count: n * 5),
               free: Array(repeating: false, count: n * 5))
    }

    func evaluate(_ g2: Int, _ g3: Int?, _ hints: [Int: [CorCode: (Double, Double)]]?) -> Eval? {
        var st = initialState()
        var plans = [ColPlan?](repeating: nil, count: 5)
        let cp2 = columnPlan(2, st, usePK: true)
        guard let r2 = columnFit(cp2, g2, hints?[2]) else { return nil }
        plans[2] = applyCol(2, cp2, r2, &st)
        let cp3 = columnPlan(3, st, usePK: true)
        var best: Eval? = nil
        for g3_ in (g3 == nil ? candidates(cp3) : [g3!]) {
            guard let r3 = columnFit(cp3, g3_, hints?[3]) else { continue }
            var st3 = st
            var pl3 = plans
            pl3[3] = applyCol(3, cp3, r3, &st3)
            let cp4 = columnPlan(4, st3, usePK: true)
            let r4 = columnRun(cp4, cp4.seq.count, nil, nil, false, nil)!
            pl3[4] = applyCol(4, cp4, r4, &st3)
            let c = cost(st3)
            let e = Eval(cost: pyRound(c, 1), g2: g2, g3: g3_, st: st3, plans: pl3)
            if best == nil || e.less(best!) { best = e }
        }
        return best
    }

    func targets(_ e: Eval) -> [Int: [CorCode: (Double, Double)]] {
        var out: [Int: [CorCode: (Double, Double)]] = [:]
        let st = e.st
        for j in 2...3 {
            guard let cp = e.plans[j], !cp.keys.isEmpty else { continue }
            var t: [CorCode: (Double, Double)] = [:]
            for k in cp.keys {
                var best: (Double, Double)? = nil
                for b in k.members {
                    if st.y[b] == nil || st.PL[b * 5 + j] == nil { continue }
                    let v: (Double, Double)
                    if col[b] > j + 1, let nx = st.PL[b * 5 + j + 1] {
                        v = (nx, nx)
                    } else {
                        let (lb, hb) = inner(st, b)
                        v = (st.y[b]! + H[b] / 2, min(max(st.PL[b * 5 + j]!, lb), hb))
                    }
                    if best == nil || v < best! { best = v }
                }
                if let b = best { t[k.code] = b }
            }
            out[j] = t
        }
        return out
    }

    func place() -> Plan {
        var best: Eval? = nil
        var bestTag = 0
        var bestSlid = false
        var bestLayout = 0
        let cpa = columnPlan(2, initialState(), usePK: false)
        for (sl, near) in [(false, false), (true, false), (false, true)] {
            slOn = sl
            slNear = near
            for g2 in candidates(cpa) {
                guard var r = evaluate(g2, nil, nil) else { continue }
                var tag = 0
                if !(r.plans[2]!.keys.isEmpty) || !(r.plans[3]!.keys.isEmpty) {
                    let hints = targets(r)
                    if let r2 = evaluate(g2, r.g3, hints), r2.cost <= r.cost + 0.05 {
                        r = r2
                        tag = 1
                    }
                }
                let take: Bool
                if let b = best {
                    take = ((sl || near) && !bestSlid) ? r.cost < b.cost - SLIDE_GAIN : r.less(b)
                } else {
                    take = true
                }
                if take {
                    best = r
                    bestTag = tag
                    bestSlid = sl || near
                    bestLayout = near ? 2 : (sl ? 1 : 0)
                }
            }
        }
        let b = best!
        S.layout = bestLayout
        S.secondPass = bestTag == 1 ? 1 : 0
        S.cost = b.cost
        let p2 = b.plans[2]!, p3 = b.plans[3]!
        S.corridorGap = [p2.keys.isEmpty ? nil : p2.g, p3.keys.isEmpty ? nil : p3.g]
        S.corridorLines = [p2.ncor, p3.ncor]
        S.freeLines = [p2.nfree, p3.nfree]
        var hc = col1Closed
        for q in 0..<n where b.st.y[q] != nil && ph1[q] { hc = max(hc, b.st.y[q]! + H[q]) }
        let P = Plan(geo: geo)
        P.dense = dense
        P.y = b.st.y
        P.H = H
        P.PL = b.st.PL
        P.PK = b.st.PK
        P.restIds = restIds
        P.groupY = groupY
        P.GH = GH
        P.hcClosed = hc
        P.S = S
        return P
    }
}

/// one piece of a line in one gutter, for the cost (src, dst and stKey carry the gutter in their g)
private struct CItem {
    var k: Int
    var src: NK
    var dst: NK
    var yin: Double
    var yout: Double
    var st: Bool
    var stKey: NK
}

/// the ink of the trunks (their vertical extents, in the order the reference meets them) and the crossing pairs no
/// track order can avoid (per gutter and pair of overlapping trunks, the lower count of the two orders), of one view
private func trunkTerms(_ items: [CItem]) -> (Double, Int) {
    let m = items.count
    // distinct (src, dst) of the pieces that are not straight; the number of distinct dsts per src and srcs per dst
    var pairs: [(NK, NK)] = []
    pairs.reserveCapacity(m)
    for it in items where !it.st { pairs.append((it.src, it.dst)) }
    pairs.sort { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 < $1.1 }
    var uniq: [(NK, NK)] = []
    for p in pairs where uniq.last == nil || uniq.last!.0 != p.0 || uniq.last!.1 != p.1 { uniq.append(p) }
    var srcU: [(NK, Int)] = []                 // (src, distinct dsts)
    for p in uniq {
        if let l = srcU.last, l.0 == p.0 { srcU[srcU.count - 1].1 += 1 } else { srcU.append((p.0, 1)) }
    }
    let byDst = uniq.sorted { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0 < $1.0 }
    var dstU: [(NK, Int)] = []                 // (dst, distinct srcs)
    for p in byDst {
        if let l = dstU.last, l.0 == p.1 { dstU[dstU.count - 1].1 += 1 } else { dstU.append((p.1, 1)) }
    }
    func count(_ a: [(NK, Int)], _ key: NK) -> Int {
        var lo = 0, hi = a.count
        while lo < hi { let mid = (lo + hi) / 2; if a[mid].0 < key { lo = mid + 1 } else { hi = mid } }
        return a[lo].1
    }
    // the trunk of every piece: the callee side when it receives >= 2 sources and at least as many as the source
    // sends, else the source side; a straight piece is a trunk of its own
    var key = [NK](repeating: NK(kind: 0), count: m)
    var spKey: [NK] = [], spLo: [Double] = [], spHi: [Double] = []
    for (i, it) in items.enumerated() {
        if it.st { key[i] = it.stKey; continue }
        let nIn = count(dstU, it.dst)
        let k = (nIn >= 2 && nIn >= count(srcU, it.src)) ? it.dst : it.src
        key[i] = k
        let lo = min(it.yin, it.yout), hi = max(it.yin, it.yout)
        if let j = spKey.lastIndex(of: k) {
            spLo[j] = min(spLo[j], lo)
            spHi[j] = max(spHi[j], hi)
        } else {
            spKey.append(k)
            spLo.append(lo)
            spHi.append(hi)
        }
    }
    var ink = 0.0
    for j in 0..<spKey.count { ink += spHi[j] - spLo[j] }
    // crossings, gutter by gutter (integers: the order does not matter)
    var yiR = [Double](repeating: 0, count: m), yoR = [Double](repeating: 0, count: m)
    var sLo = [Double](repeating: 0, count: m), sHi = [Double](repeating: 0, count: m)
    for (i, it) in items.enumerated() {
        yiR[i] = pyRound(it.yin, 1)
        yoR[i] = pyRound(it.yout, 1)
        sLo[i] = min(it.yin, it.yout)
        sHi[i] = max(it.yin, it.yout)
    }
    var xs = 0
    for k in 0..<5 {
        var netKeys: [NK] = [], members: [[Int]] = [], nLo: [Double] = [], nHi: [Double] = []
        for i in 0..<m where items[i].k == k {
            if let j = netKeys.lastIndex(of: key[i]) {
                members[j].append(i)
                nLo[j] = min(nLo[j], sLo[i])
                nHi[j] = max(nHi[j], sHi[i])
            } else {
                netKeys.append(key[i])
                members.append([i])
                nLo.append(sLo[i])
                nHi.append(sHi[i])
            }
        }
        let nn = netKeys.count
        if nn < 2 { continue }
        func load(_ N: Int, _ yv: Double) -> Int {
            var c = 0
            for j in members[N] where sLo[j] + 0.5 < yv && yv < sHi[j] - 0.5 { c += 1 }
            return c
        }
        func cross(_ A: Int, _ B: Int) -> Int {     // A left of B (net_cross)
            var c = 0
            for i in members[A] {
                let yv = yoR[i]
                if nLo[B] + 0.5 < yv && yv < nHi[B] - 0.5 { c += max(1, load(B, yv)) }
            }
            for i in members[B] {
                let yv = yiR[i]
                if nLo[A] + 0.5 < yv && yv < nHi[A] - 0.5 { c += max(1, load(A, yv)) }
            }
            let mb = members[B]
            for (q, i) in mb.enumerated() {
                let yv = yiR[i]
                var dup = false
                for p in 0..<q where yiR[mb[p]] == yv { dup = true; break }
                if dup { continue }
                if members[A].contains(where: { abs(yv - yoR[$0]) < 0.6 }) { c += OVP }
            }
            return c
        }
        for a in 0..<nn {
            for b in (a + 1)..<nn where nLo[a] < nHi[b] && nLo[b] < nHi[a] { xs += min(cross(a, b), cross(b, a)) }
        }
    }
    return (ink, xs)
}

/// the items of one gutter (gut, and the items of the cost)
private enum ItemEnd { case fwd, back, backL, left, band }

private struct NItem {
    var k: Int = 0
    var src: NK
    var dst: NK
    var yin: Double
    var yout: Double
    var st: Bool
    var stA: Int                    // the ends that name a straight line's key
    var stB: Int
    var end: ItemEnd
    var a: Int? = nil               // the ends of the line (own, aims); none on the items of the cost
    var b: Int? = nil
    var e: Int = -1                 // the line (index in E)
    var net: Int = -1               // index of its trunk
}

private struct Net {
    var key: NK
    var lo: Double
    var hi: Double
    var L: [(Double, Int)] = []     // the heights of the horizontals to the left edge, with their counts (l = keys)
    var R: [(Double, Int)] = []
    var segs: [(Double, Double)] = []
    var own: [Int] = []
    var aims: [(Double, Int?)] = []
}

/// build_nets: the trunks of one gutter, in the order they are first met, and the trunk of every item
private func buildNets(_ items: [NItem]) -> (nets: [Net], keys: [Int]) {
    var oc: [NK: Set<NK>] = [:], ic: [NK: Set<NK>] = [:]
    for it in items where !it.st {
        oc[it.src, default: []].insert(it.dst)
        ic[it.dst, default: []].insert(it.src)
    }
    var nets: [Net] = []
    var at: [NK: Int] = [:]
    var keys: [Int] = []
    for it in items {
        let d = it.dst
        var key: NK
        if it.st {
            key = nk(NK_ST, it.stA, it.stB)
        } else {
            let nIn = ic[d]!.count
            let tgt = nkCanTarget(d) && nIn >= 2 && nIn >= oc[it.src]!.count
            key = tgt ? nkTarget(d) : it.src
            if it.src == nk(NK_GRP) { key = nk(NK_GRP) }
        }
        let lo = min(it.yin, it.yout), hi = max(it.yin, it.yout)
        var ni = at[key] ?? -1
        if ni < 0 { ni = nets.count; at[key] = ni; nets.append(Net(key: key, lo: lo, hi: hi)) }
        keys.append(ni)
        nets[ni].lo = min(nets[ni].lo, lo)
        nets[ni].hi = max(nets[ni].hi, hi)
        nets[ni].segs.append((lo, hi))
        for q in [it.a, it.b] { if let q = q, !nets[ni].own.contains(q) { nets[ni].own.append(q) } }
        if it.end == .fwd && nkKind(it.src) == NK_Q && hi - lo > 0.5 {
            nets[ni].aims.append((it.yin, nkKind(d) == NK_C ? it.b : nil))
        }
        let yi = pyRound(it.yin, 1), yo = pyRound(it.yout, 1)
        let pins: [(Bool, Double)]          // (right side, level)
        switch it.end {
        case .backL: pins = [(true, yi), (true, yo)]
        case .left: pins = [(true, yi), (false, yo)]
        case .back: pins = [(false, yi), (false, yo)]
        case .fwd: pins = [(false, yi), (true, yo)]
        case .band: pins = [(false, yi)]
        }
        for (right, yv) in pins {
            if right {
                if let i = nets[ni].R.firstIndex(where: { $0.0 == yv }) { nets[ni].R[i].1 += 1 } else { nets[ni].R.append((yv, 1)) }
            } else {
                if let i = nets[ni].L.firstIndex(where: { $0.0 == yv }) { nets[ni].L[i].1 += 1 } else { nets[ni].L.append((yv, 1)) }
            }
        }
    }
    return (nets, keys)
}

private func trunkLoad(_ N: Net, _ yv: Double) -> Int {
    var k = 0
    for (lo, hi) in N.segs where lo + 0.5 < yv && yv < hi - 0.5 { k += 1 }
    return k
}

private func netCross(_ A0: Net, _ xa: Double, _ B0: Net, _ xb: Double) -> Int {
    var A = A0, B = B0
    if xa > xb { swap(&A, &B) }
    var c = 0
    for (yv, w) in A.R where B.lo + 0.5 < yv && yv < B.hi - 0.5 { c += w * max(1, trunkLoad(B, yv)) }
    for (yv, w) in B.L where A.lo + 0.5 < yv && yv < A.hi - 0.5 { c += w * max(1, trunkLoad(A, yv)) }
    for (yv, _) in B.L where A.R.contains(where: { abs(yv - $0.0) < 0.6 }) { c += OVP }
    return c
}

private func simplify(_ pts: [(Double, Double)]) -> [(Double, Double)] {
    var out: [(Double, Double)] = []
    for p0 in pts {
        let p = (pyRound(p0.0, 2), pyRound(p0.1, 2))
        if let l = out.last, abs(l.0 - p.0) < 1e-6 && abs(l.1 - p.1) < 1e-6 { continue }
        out.append(p)
    }
    var k = 1
    while k < out.count - 1 {
        let a = out[k - 1], b = out[k], c = out[k + 1]
        if (abs(a.0 - b.0) < 1e-6 && abs(b.0 - c.0) < 1e-6) || (abs(a.1 - b.1) < 1e-6 && abs(b.1 - c.1) < 1e-6) {
            if (b.0 - a.0) * (c.0 - b.0) >= 0 && (b.1 - a.1) * (c.1 - b.1) >= 0 {
                out.remove(at: k)
                continue
            }
        }
        k += 1
    }
    if out.count == 1 { out.append((out[0].0 + 0.01, out[0].1)) }
    return out
}

// MARK: - Tracks (R2-R4)

private func trackXs(_ gl: Double, _ gr: Double, _ n: Int) -> [Double] {
    let w = gr - gl
    if n <= 0 { return [] }
    let p = w / (Double(n) + 1.0)
    if n == 1 || p >= TRK_L - 1e-9 || w <= 2 * TRK_L + 0.5 {
        return (0..<n).map { gl + Double($0 + 1) * p }
    }
    let x0 = gl + TRK_L, x1 = gr - TRK_L
    return (0..<n).map { x0 + Double($0) * (x1 - x0) / Double(n - 1) }
}

private func tracksNeeded(_ nets: [Net], _ ks: [Int]) -> Int {
    var ev: [(Double, Int)] = []
    for kk in ks {
        ev.append((nets[kk].lo, 1))
        ev.append((nets[kk].hi + TRK_SEP, -1))
    }
    ev.sort { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 < $1.1 }
    var cur = 0, best = 0
    for (_, d) in ev { cur += d; best = max(best, cur) }
    return best
}

private struct Card { var y0: Double; var y1: Double; var id: Int }

/// the trunks of one gutter, by position in ks
private final class TrackGutter {
    let nets: [Net]
    let ks: [Int]                   // net index of each trunk, in rank order
    let over: [[Int]]               // positions in ks
    let tab: [[Int]]                // tab[a][b] for b in over[a] (a left of b), by position, as a full matrix
    var alone: [[(Int, Double)]] = []
    var xs: [Double] = []
    init(nets: [Net], ks: [Int]) {
        self.nets = nets
        self.ks = ks
        let m = ks.count
        var over = [[Int]](repeating: [], count: m)
        var tab = [[Int]](repeating: [Int](repeating: 0, count: m), count: m)
        for a in 0..<m {
            let A = nets[ks[a]]
            for b in 0..<m where b != a {
                let B = nets[ks[b]]
                if A.lo < B.hi && B.lo < A.hi { over[a].append(b) }
            }
        }
        for a in 0..<m { for b in over[a] { tab[a][b] = netCross(nets[ks[a]], 0.0, nets[ks[b]], 1.0) } }
        self.over = over
        self.tab = tab
    }

    @inline(__always) func N(_ a: Int) -> Net { nets[ks[a]] }

    func closeRun(_ a: Int, _ b: Int) -> Double {
        let A = N(a), B = N(b)
        let v = min(A.hi, B.hi) - max(A.lo, B.lo)
        return v > RAIL_MIN ? v : 0.0
    }

    func pairCost(_ a: Int, _ ta: Int, _ b: Int, _ tb: Int, _ near: Bool) -> Double {
        var c = Double(ta < tb ? tab[a][b] : tab[b][a])
        let d = abs(xs[ta] - xs[tb])
        if near && d < TRK_D0 { c += closeRun(a, b) * (1.0 - d / TRK_D0) / RAIL_PT }
        return c
    }

    func tracksCost(_ res: [Int], _ near: Bool = true) -> (Int, Double) {
        var zl = 0, c = 0.0
        for a in 0..<ks.count {
            let (z, c1) = alone[a][res[a]]
            zl += z
            c += c1
            for b in over[a] where b > a { c += pairCost(a, res[a], b, res[b], near) }
        }
        return (zl, c)
    }

    func trackFree(_ res: [Int], _ a: Int, _ t: Int, _ skip: Int = -1) -> Bool {
        let A = N(a)
        for b in 0..<res.count {
            let tb = res[b]
            if tb < 0 || b == a || b == skip || tb != t { continue }
            let B = N(b)
            if min(A.hi, B.hi) - max(A.lo, B.lo) + TRK_SEP > 1e-9 { return false }
        }
        return true
    }

    func assign(_ seqN: [Int], _ pmode: Int, _ near: Bool) -> [Int]? {
        var res = [Int](repeating: -1, count: ks.count)
        let nt = xs.count
        for key in seqN {
            let k = N(key).key
            let rev = nkKind(k) >= NK_TC && !(pmode == 1 && nkKind(k) == NK_TQ)
            var bestc: (Int, Double, Int, Int)? = nil
            for rank in 0..<nt {
                let t = rev ? nt - 1 - rank : rank
                if !trackFree(res, key, t) { continue }
                var (z, c) = alone[key][t]
                for b in over[key] where res[b] >= 0 { c += pairCost(key, t, b, res[b], near) }
                let cand = (z, pyRound(c, 2), rank, t)
                if bestc == nil || cand < bestc! { bestc = cand }
            }
            guard let bc = bestc else { return nil }
            res[key] = bc.3
        }
        return res
    }

    func improve(_ res0: [Int]) -> [Int] {
        var res = res0
        let nt = xs.count
        func local(_ a: Int, _ t: Int, _ skip: Int = -1, _ tskip: Int = -1) -> (Int, Double) {
            var (z, c) = alone[a][t]
            for b in over[a] {
                let tb = b == skip ? tskip : res[b]
                if tb == t { c += 1e6 } else { c += pairCost(a, t, b, tb, true) }
            }
            return (z, pyRound(c, 2))
        }
        for _ in 0..<TRK_ROUNDS {
            var changed = false
            for a in 0..<ks.count {
                var bt = -1
                var bc = local(a, res[a])
                for t in 0..<nt {
                    if t == res[a] || !trackFree(res, a, t) { continue }
                    let c = local(a, t)
                    if c < bc { bt = t; bc = c }
                }
                if bt >= 0 { res[a] = bt; changed = true }
            }
            for a in 0..<ks.count {
                for b in over[a] {
                    if b <= a || res[a] == res[b] { continue }
                    let ta = res[a], tb = res[b]
                    if !trackFree(res, a, tb, b) || !trackFree(res, b, ta, a) { continue }
                    let c0a = local(a, ta), c0b = local(b, tb)
                    let c1a = local(a, tb, b, ta), c1b = local(b, ta, a, tb)
                    if (c1a.0 + c1b.0, pyRound(c1a.1 + c1b.1, 2)) < (c0a.0 + c0b.0, pyRound(c0a.1 + c0b.1, 2)) {
                        res[a] = tb
                        res[b] = ta
                        changed = true
                    }
                }
            }
            if nt <= TRK_SWAP_MAX {
                let c0 = tracksCost(res)
                var cur = (c0.0, pyRound(c0.1, 2))
                for i in 0..<nt {
                    for j in (i + 1)..<max(i + 1, nt) {
                        if !res.contains(where: { $0 == i || $0 == j }) { continue }
                        let trial = res.map { $0 == i ? j : ($0 == j ? i : $0) }
                        let c1 = tracksCost(trial)
                        let c = (c1.0, pyRound(c1.1, 2))
                        if c < cur { res = trial; cur = c; changed = true }
                    }
                }
            }
            if !changed { break }
        }
        return res
    }
}

private func trunkAlone(_ A: Net, _ x: Double, _ gl: Double, _ gr: Double, _ lcards: [Card], _ rcards: [Card],
                        _ zones: [(Double, Double, Double, Double)]) -> (Int, Double) {
    var av = 0.0
    for (zx0, zx1, zy0, zy1) in zones where zx0 <= x && x <= zx1 {
        av += max(0.0, min(A.hi, zy1) - max(A.lo, zy0))
    }
    var c = 0.0
    for (near, cards) in [(x - gl < HUG_D, lcards), (gr - x < HUG_D, rcards)] where near {
        var hg = 0.0
        for cd in cards where !A.own.contains(cd.id) { hg += max(0.0, min(A.hi, cd.y1) - max(A.lo, cd.y0)) }
        c += hg / HUG_PT
    }
    if gr - x < AIM_D {
        for (yv, callee) in A.aims {
            for cd in rcards where cd.id != callee && cd.y0 + 2 < yv && yv < cd.y1 - 2 { c += AIM_PEN }
        }
    }
    return (Int(pyRound(av / 10.0, 0)), c)
}

// MARK: - Rendering (render, per state)

private struct RBox { var id: Int; var col: Int; var x: Double; var y: Double; var w: Double; var h: Double }

private enum Route {
    case api(Int)
    case same(Int, Double, Double)
    case fwd(Int, Int, [Double])
}

private func renderBoard(_ P: Plan, _ g: BGraph, open: Bool) -> BoardLayout {
    let geo = P.geo
    let colW = Double(geo.colW), gapD = Double(geo.gap)
    let X = geo.X.map { Double($0) }
    let n = g.n
    let GRP = n                                   // the id c1_rest
    let anyRest = P.restIds.contains(true)
    let closed = !open && anyRest
    var S = P.S
    // the view's parts (closed_of)
    var parts: [Int]
    if closed {
        parts = (0..<n).filter { !P.restIds[$0] }
        var k = 0
        for (i, p) in parts.enumerated() where g.col[p] <= 1 { k = i + 1 }
        parts.insert(GRP, at: k)
    } else {
        parts = Array(0..<n)
    }
    var inView = [Bool](repeating: false, count: n + 1)
    for p in parts { inView[p] = true }
    func vcol(_ p: Int) -> Int { p == GRP ? 1 : g.col[p] }
    var vH = [Double](repeating: 0, count: n + 1), vy = [Double](repeating: 0, count: n + 1)
    for p in parts {
        if p == GRP { vH[p] = P.GH; vy[p] = P.groupY! }
        else { vH[p] = P.H[p]; vy[p] = P.y[p] ?? 0.0 }
    }
    var boxes: [RBox] = []
    for p in parts where vcol(p) <= 4 {
        boxes.append(RBox(id: p, col: vcol(p), x: X[vcol(p)], y: pyRound(vy[p], 2), w: colW, h: vH[p]))
    }
    var Rb = [Int](repeating: -1, count: n + 1)          // part -> index in boxes
    for (i, b) in boxes.enumerated() { Rb[b.id] = i }
    func centre(_ p: Int) -> Double { vy[p] + vH[p] / 2 }
    func inner(_ p: Int) -> (Double, Double) { innerSpan(vy[p], vH[p]) }
    let E = g.edges.indices.filter { inView[g.edges[$0].a] && inView[g.edges[$0].b] }
    var fwd: [(Int, Int)] = []
    var seenF = Set<Int>()
    for ei in E {
        let a = g.edges[ei].a, b = g.edges[ei].b
        if vcol(a) < vcol(b) && vcol(b) <= 4 && !seenF.contains(a * (n + 1) + b) {
            seenF.insert(a * (n + 1) + b)
            fwd.append((a, b))
        }
    }
    func plev(_ a: Int, _ b: Int, _ j: Int) -> Double { P.PL[b * 5 + j] ?? centre(a) }
    // entry heights and straight lines
    var insV = [[Int]](repeating: [], count: n + 1)
    var noutV = [Int](repeating: 0, count: n + 1)
    for (a, b) in fwd { insV[b].append(a); noutV[a] += 1 }
    var exitY: [Int: Double] = [:], entryY: [Int: Double] = [:]
    var straight = Set<Int>()
    func pk(_ a: Int, _ b: Int) -> Int { a * (n + 1) + b }
    for b in 0...n where !insV[b].isEmpty {           // model order (c1_rest has no line in)
        let cb = vcol(b)
        let lines = entryLines(cs: insV[b], cb: cb, col: vcol, centre: centre, inner: inner,
                               plev: { c, j in plev(c, b, j) }, nout: { noutV[$0] },
                               rows: { $0 < n && P.restIds[$0] })
        let res = calleeEntries(vy[b], vH[b], lines)
        for (li, ln) in lines.enumerated() {
            let (ex, en, s) = res[li]
            for a in (ln.adj ? [ln.caller] : ln.cs) {
                if ln.adj {
                    exitY[pk(a, b)] = ex
                    if s { straight.insert(pk(a, b)) }
                }
                entryY[pk(a, b)] = en
            }
        }
    }
    // band
    let bparts = parts.filter { vcol($0) == 5 }
    var floorY = 0.0
    if !boxes.isEmpty {
        var lowest = -Double.infinity
        for bx in boxes { lowest = max(lowest, bx.y + bx.h) }
        floorY = lowest + BAND_CLEAR
    }
    for (a, b) in fwd {
        if vcol(a) + 1 < vcol(b) {
            for j in (vcol(a) + 1)..<vcol(b) { if let v = P.PL[b * 5 + j] { floorY = max(floorY, v + 14) } }
        }
    }
    var band: BoardLayout.Band? = nil
    var targets: [Int] = []
    var slot: [Int: (Int, Int)] = [:]
    var laneY: [Int: Double] = [:], rowlaneY: [Int: Double] = [:]
    var lblRects: [BoardLayout.Label] = []
    var gxOf: [Int: Double] = [:]
    var xc: [Int: Double] = [:]
    let bandIn = E.filter { vcol(g.edges[$0].b) == 5 && vcol(g.edges[$0].a) <= 4 }
    if !bparts.isEmpty {
        let bandY = floorY
        var firstCall: [Int: (Double, Int)] = [:]          // -vcol(a) is always -4: (centre, model)
        var fcOrder: [Int] = []
        for ei in bandIn {
            let a = g.edges[ei].a, b = g.edges[ei].b
            let k = (centre(a), a)
            if let f = firstCall[b] { if k < f { firstCall[b] = k } } else { firstCall[b] = k; fcOrder.append(b) }
        }
        targets = fcOrder.sorted { firstCall[$0]! != firstCall[$1]! ? firstCall[$0]! < firstCall[$1]! : $0 < $1 }
        var tindex: [Int: Int] = [:]
        for (i, b) in targets.enumerated() { tindex[b] = i }
        let border = targets + bparts.filter { firstCall[$0] == nil }
        for (k, pid) in border.enumerated() { slot[pid] = (k / 5, 4 - k % 5) }
        var textsOrder: [Int] = []
        var texts: [Int: [String]] = [:]
        var textW: [Int: [CP: Double]] = [:]
        for ei in bandIn {
            let e = g.edges[ei]
            if !e.label.isEmpty {
                if texts[e.b] == nil { texts[e.b] = []; textsOrder.append(e.b) }
                if !texts[e.b]!.contains(where: { cpEq($0, e.label) }) {
                    texts[e.b]!.append(e.label)
                    textW[e.b, default: [:]][CP(e.label)] = e.labelW ?? 0
                }
            }
        }
        let lwMax = max(40.0, colW - ENTRY_IN - 12)
        var lblLines: [Int: [(String, Int, Double)]] = [:]
        for b in textsOrder { lblLines[b] = texts[b]!.map { ($0, 1, min(textW[b]![CP($0)]!, lwMax)) } }
        let nrows = (border.count + 4) / 5
        var rowH = [Double](repeating: 0, count: nrows)
        for pid in border { let r = slot[pid]!.0; rowH[r] = max(rowH[r], vH[pid]) }
        let NL = targets.count
        for b in targets where bandIn.contains(where: { vcol(g.edges[$0].a) == 4 && g.edges[$0].b == b }) {
            xc[b] = X[4] + colW + TRK_L
        }
        var under = false
        for b in targets {
            let (r, s) = slot[b]!
            let ex = X[s] + ENTRY_IN
            var xs = [ex]
            if r > 0 {
                let gx = X[s] - (s > 0 ? gapD / 2 : 6) + Double(2 * min(tindex[b]! % 5, 3)) - 3
                gxOf[b] = gx
                xs.append(gx)
            }
            for ei in bandIn where g.edges[ei].b == b {
                let ca = vcol(g.edges[ei].a)
                xs.append(ca == 4 ? xc[b]! : X[ca] + colW + TRK_L)
            }
            let lx0 = xs.min()!, lx1 = xs.max()!
            if lx0 < TITLE_X0 + g.titleW + 4 && lx1 > TITLE_X0 - 4 { under = true }
        }
        let L0 = under ? LANE_UNDER : LANE_TOP
        for b in targets { laneY[b] = L0 }
        let lastLane = L0
        func lblSum(_ b: Int) -> Double {
            var s = 0.0
            for (_, k, _) in lblLines[b] ?? [] { s += 18.0 * Double(k) }
            return s
        }
        var r0 = 0.0
        var r0Any = false
        for b in textsOrder where slot[b]!.0 == 0 {
            let v = lblSum(b)
            if !r0Any || v > r0 { r0 = v; r0Any = true }
        }
        var head = BAND_HEAD
        if NL > 0 { head = max(head, lastLane + 10.0) }
        if r0 != 0 { head = max(head, lastLane + LBL_GAP + r0 + TAG_CLEAR) }
        var rowT = [head]
        var gapA = [head]
        if nrows > 1 {
            for r in 1..<nrows {
                let tr = targets.filter { slot[$0]!.0 == r }
                var ga = BAND_ROWGAP
                if !tr.isEmpty {
                    var ll = 0.0
                    var first = true
                    for b in tr { let v = lblSum(b); if first || v > ll { ll = v; first = false } }
                    ll = max(ll, 0.0)
                    ga = max(ga, 6 + LANE_STEP * Double(tr.count - 1) + (ll != 0 ? LBL_GAP + ll + TAG_CLEAR : 10.0))
                    for (q, b) in tr.enumerated() {
                        rowlaneY[b] = rowT[rowT.count - 1] + rowH[r - 1] + 6 + LANE_STEP * Double(q)
                    }
                }
                gapA.append(ga)
                rowT.append(rowT[rowT.count - 1] + rowH[r - 1] + ga)
            }
        }
        for pid in border {
            let (r, s) = slot[pid]!
            Rb[pid] = boxes.count
            boxes.append(RBox(id: pid, col: 5, x: X[s], y: bandY + rowT[r], w: colW, h: vH[pid]))
        }
        band = BoardLayout.Band(y: bandY, h: rowT[rowT.count - 1] + rowH[rowH.count - 1] + BAND_FOOT)
        for b in laneY.keys { laneY[b]! += bandY }
        for b in rowlaneY.keys { rowlaneY[b]! += bandY }
        let lblTop0 = bandY + lastLane + LBL_GAP
        for b in textsOrder {
            let (r, s) = slot[b]!
            let ex = X[s] + ENTRY_IN
            var yy = r == 0 ? lblTop0 : rowlaneY[b]! - LANE_STEP * 0 + 0.0
            if r > 0 {
                let cnt = targets.filter { slot[$0]!.0 == r }.count
                yy = bandY + rowT[r] - gapA[r] + 6 + LANE_STEP * Double(cnt - 1) + LBL_GAP
            }
            for (t, k, w) in lblLines[b]! {
                lblRects.append(BoardLayout.Label(target: g.ids[b], text: t, x: pyRound(ex + 6, 1), y: pyRound(yy, 2),
                                                  w: w, h: LBL_H * Double(k)))
                yy += LBL_H * Double(k)
            }
        }
    }
    func entryPath(_ b: Int, _ hy: Double) -> [(Double, Double)] {
        let bx = boxes[Rb[b]]
        let r = slot[b]!.0
        let ex = bx.x + ENTRY_IN
        if r == 0 { return [(ex, hy), (ex, bx.y)] }
        let gx = gxOf[b]!, ry = rowlaneY[b]!
        return [(gx, hy), (gx, ry), (ex, ry), (ex, bx.y)]
    }
    // gutter items
    var gut = [[NItem]](repeating: [], count: 5)
    var routes: [Route] = []
    var pairs = Set<Int>()
    for ei in E { pairs.insert(pk(g.edges[ei].a, g.edges[ei].b)) }
    for (eix, ei) in E.enumerated() {
        let a = g.edges[ei].a, b = g.edges[ei].b
        let ca = vcol(a), cb = vcol(b)
        if cb == 5 {                                     // from column 4 (the preconditions)
            routes.append(.api(b))
            continue
        }
        if ca == cb {                                    // columns 1-3 (the preconditions)
            let ra = boxes[Rb[a]], rb = boxes[Rb[b]]
            let down = rb.y > ra.y
            let mutual = pairs.contains(pk(b, a))
            var off = (!mutual || down) ? BR_IN0 : BR_IN1
            off = min(off, ra.h / 2 - 2, rb.h / 2 - 2)
            let ya = down ? ra.y + ra.h - off : ra.y + off
            let yb = down ? rb.y + off : rb.y + rb.h - off
            gut[ca].append(NItem(k: ca, src: nk(NK_BR, a, b), dst: nk(NK_BR, a, b), yin: ya, yout: yb, st: false, stA: a, stB: b,
                                 end: .back, a: a, b: b, e: eix))
            routes.append(.same(ca, ya, yb))
            continue
        }
        var ys = [exitY[pk(a, b)] ?? centre(a)]
        if ca + 1 < cb { for j in (ca + 1)..<cb { ys.append(plev(a, b, j)) } }
        ys.append(entryY[pk(a, b)] ?? centre(b))
        let isSt = straight.contains(pk(a, b))
        for (q, k) in (ca..<cb).enumerated() {
            var src: NK = k == ca ? nk(NK_S, a) : nk(NK_Q, P.PK[b * 5 + k] ?? b, k)
            if k == ca && !closed && a < n && P.restIds[a] { src = nk(NK_GRP) }
            let dst: NK = k == cb - 1 ? nk(NK_C, b) : nk(NK_Q, P.PK[b * 5 + k + 1] ?? b, k + 1)
            gut[k].append(NItem(k: k, src: src, dst: dst, yin: ys[q], yout: ys[q + 1], st: isSt, stA: a, stB: b,
                                end: .fwd, a: a, b: b, e: eix))
        }
        routes.append(.fwd(ca, cb, ys))
    }
    var avoid = [[(Double, Double, Double, Double)]](repeating: [], count: 5)
    let we = Double(geo.width)
    var lastTracks = [0, 0, 0, 0, 0]

    func routeTracks() -> [[Double]] {          // gutter -> x of each trunk (by net index)
        var trackX = [[Double]](repeating: [], count: 5)
        var tracks = [0, 0, 0, 0, 0]
        for k in 0..<5 {
            let items = gut[k]
            if items.isEmpty { continue }
            let gl = X[k] + colW
            let gr = k < 4 ? X[k + 1] : we - 8
            let (nets, keys) = buildNets(items)
            for (i, key) in keys.enumerated() { gut[k][i].net = key }
            let ranks = nets.map { netRank($0.key, n: n) }
            let ks = nets.indices.filter { nets[$0].hi - nets[$0].lo >= 0.5 }.sorted { lexLess(ranks[$0], ranks[$1]) }
            let mid = (gl + gr) / 2
            trackX[k] = [Double](repeating: mid, count: nets.count)
            if ks.isEmpty { continue }
            var lcards: [Card] = [], rcards: [Card] = []
            for bx in boxes {
                if bx.col == k { lcards.append(Card(y0: bx.y, y1: bx.y + bx.h, id: bx.id)) }
                if k < 4 && bx.col == k + 1 { rcards.append(Card(y0: bx.y, y1: bx.y + bx.h, id: bx.id)) }
            }
            let zones = avoid[k]
            let G = TrackGutter(nets: nets, ks: ks)
            let m = ks.count
            let n0 = tracksNeeded(nets, ks)
            let nmax = max(n0, Int((gr - gl) / TRK_PITCH + 1e-6) - 1)
            var best: ((Int, Double, Int, Int, Int), [Int], [Double])? = nil
            var cands: [(Int, (Int, Double, Int, Int, Int), [Int], [Double])] = []
            for nt in n0...min(n0 + TRK_EXTRA, nmax) {
                G.xs = trackXs(gl, gr, nt)
                G.alone = (0..<m).map { a in G.xs.map { trunkAlone(nets[ks[a]], $0, gl, gr, lcards, rcards, zones) } }
                // the four orders of the greedy pass
                var orders: [[Int]] = []
                let idx = Array(0..<m)
                orders.append(idx.sorted { a, b in
                    let A = G.N(a), B = G.N(b)
                    if A.lo != B.lo { return A.lo < B.lo }
                    if A.hi != B.hi { return A.hi < B.hi }
                    return a < b
                })
                orders.append(idx.sorted { a, b in
                    let A = G.N(a), B = G.N(b)
                    let la = -(A.hi - A.lo), lb = -(B.hi - B.lo)
                    if la != lb { return la < lb }
                    if A.lo != B.lo { return A.lo < B.lo }
                    return a < b
                })
                orders.append(idx.sorted { a, b in
                    let A = G.N(a), B = G.N(b)
                    let la = A.hi - A.lo, lb = B.hi - B.lo
                    if la != lb { return la < lb }
                    if A.lo != B.lo { return A.lo < B.lo }
                    return a < b
                })
                orders.append(idx.sorted { a, b in
                    let A = G.N(a), B = G.N(b)
                    let pa = -A.L.count - A.R.count, pb = -B.L.count - B.R.count
                    if pa != pb { return pa < pb }
                    if A.lo != B.lo { return A.lo < B.lo }
                    return a < b
                })
                for variant in 0..<8 {
                    let pmode = 1 - variant / 4
                    let seqN = orders[variant % 4]
                    for near in [true, false] {
                        guard let r0 = G.assign(seqN, pmode, near) else { continue }
                        let res = G.improve(r0)
                        let (zl, c) = G.tracksCost(res)
                        let score = (zl, pyRound(c, 2), nt, variant, near ? 0 : 1)
                        // nx: the crossing pairs of this arrangement (tab, pairs a < b in rank order)
                        var nx = 0
                        for a in 0..<m { for b in G.over[a] where a < b { nx += res[a] < res[b] ? G.tab[a][b] : G.tab[b][a] } }
                        cands.append((nx, score, res, G.xs))
                    }
                }
            }
            // of the arrangements within TRK_XTOL crossing pairs of the fewest found, the least badness (the first of
            // equals, in the order they were made)
            if let xmin = cands.map({ $0.0 }).min() {
                for c in cands where Double(c.0) <= Double(xmin) + TRK_XTOL {
                    if best == nil || c.1 < best!.0 { best = (c.1, c.2, c.3) }
                }
            }
            // nil cannot happen (the order by top end always finds a free track); the trunks kept apart anyway,
            // as the reference does
            let b = best ?? ((0, 0.0, m, 0, 0), Array(0..<m), trackXs(gl, gr, m))
            tracks[k] = b.0.2
            for (a, t) in b.1.enumerated() { trackX[k][ks[a]] = b.2[t] }
        }
        lastTracks = tracks
        return trackX
    }

    func buildPaths(_ trackX: [[Double]]) -> [[(Double, Double)]] {
        var netOf = [[Int]](repeating: [Int](repeating: -1, count: 5), count: E.count)
        for k in 0..<5 { for it in gut[k] { netOf[it.e][k] = it.net } }
        var out: [[(Double, Double)]] = []
        for (eix, ei) in E.enumerated() {
            let a = g.edges[ei].a
            var pts: [(Double, Double)]
            switch routes[eix] {
            case .api(let b):
                let pa = boxes[Rb[a]]
                let yy = pa.y + pa.h - 12
                let hy = laneY[b]!
                pts = [(pa.x + pa.w, yy), (xc[b]!, yy), (xc[b]!, hy)] + entryPath(b, hy)
            case .same(let c, let ya, let yb):
                let tx = trackX[c][netOf[eix][c]]
                let xr = X[c] + colW
                pts = [(xr, ya), (tx, ya), (tx, yb), (xr, yb)]
            case .fwd(let ca, let cb, let ys):
                pts = [(X[ca] + colW, ys[0])]
                for (q, k) in (ca..<cb).enumerated() {
                    let tx = trackX[k][netOf[eix][k]]
                    pts.append((tx, ys[q]))
                    pts.append((tx, ys[q + 1]))
                }
                pts.append((X[cb], ys[ys.count - 1]))
            }
            out.append(simplify(pts))
        }
        return out
    }

    func endsOf(_ eix: Int) -> (Int, Int) { (g.edges[E[eix]].a, g.edges[E[eix]].b) }

    func crossPairs(_ outE: [[(Double, Double)]]) -> Int {
        var Hs: [(Double, Double, Double, Int)] = [], Vs: [(Double, Double, Double, Int)] = []
        for (i, pts) in outE.enumerated() {
            for s in 1..<pts.count {
                let p = pts[s - 1], q = pts[s]
                if abs(p.1 - q.1) < 0.01 && abs(p.0 - q.0) > 0.01 { Hs.append((p.1, min(p.0, q.0), max(p.0, q.0), i)) }
                else if abs(p.0 - q.0) < 0.01 && abs(p.1 - q.1) > 0.01 { Vs.append((p.0, min(p.1, q.1), max(p.1, q.1), i)) }
            }
        }
        var c = 0
        for (yh, xa, xb, i) in Hs {
            for (xv, ya, yb, j) in Vs where i != j && xa + 0.01 < xv && xv < xb - 0.01 && ya + 0.01 < yh && yh < yb - 0.01 {
                c += 1
            }
        }
        return c
    }

    func ulen(_ iv0: [(Double, Double)]) -> Double {
        let iv = iv0.sorted { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 < $1.1 }
        var t = 0.0
        var cur: (Double, Double)? = nil
        for (a, b) in iv {
            if cur == nil || a > cur!.1 {
                if let c = cur { t += c.1 - c.0 }
                cur = (a, b)
            } else {
                cur!.1 = max(cur!.1, b)
            }
        }
        if let c = cur { t += c.1 - c.0 }
        return t
    }

    func frames(_ outE: [[(Double, Double)]], _ D: Double) -> [(Int, [Character])] {
        var segs: [(Int, Int, Bool, (Double, Double), (Double, Double))] = []     // ends, horizontal, p, q
        for (eix, pts) in outE.enumerated() {
            let (a, b) = endsOf(eix)
            for s in 1..<pts.count {
                let p = pts[s - 1], q = pts[s]
                if abs(p.1 - q.1) < 0.01 && abs(p.0 - q.0) > 0.01 { segs.append((a, b, true, p, q)) }
                else if abs(p.0 - q.0) < 0.01 && abs(p.1 - q.1) > 0.01 { segs.append((a, b, false, p, q)) }
            }
        }
        var out: [(Int, [Character])] = []
        for bx in boxes {
            let x0 = bx.x, y0 = bx.y, x1 = bx.x + bx.w, y1 = bx.y + bx.h
            var sides: [[(Double, Double)]] = [[], [], [], []]     // t, b, l, r
            for (ea, eb, hz, p, q) in segs {
                if bx.id == ea || bx.id == eb { continue }
                if hz {
                    let yv = p.1
                    let lo = max(min(p.0, q.0), x0), hi = min(max(p.0, q.0), x1)
                    if hi <= lo { continue }
                    if -0.01 <= y0 - yv && y0 - yv <= D { sides[0].append((lo, hi)) }
                    if -0.01 <= yv - y1 && yv - y1 <= D { sides[1].append((lo, hi)) }
                } else {
                    let xv = p.0
                    let lo = max(min(p.1, q.1), y0), hi = min(max(p.1, q.1), y1)
                    if hi <= lo { continue }
                    if -0.01 <= x0 - xv && x0 - xv <= D { sides[2].append((lo, hi)) }
                    if -0.01 <= xv - x1 && xv - x1 <= D { sides[3].append((lo, hi)) }
                }
            }
            var cov: [Character] = []
            for (si, name) in ["t", "b", "l", "r"].enumerated() {
                let full = si < 2 ? (x1 - x0) : (y1 - y0)
                if full > 0 && ulen(sides[si]) > 0.5 * full { cov.append(Character(name)) }
            }
            if cov.count >= 3 { out.append((bx.id, cov)) }
        }
        return out
    }

    func frameLoop(_ D: Double) -> ([[(Double, Double)]], [(Int, [Character])], Int) {
        var outE: [[(Double, Double)]] = []
        var enc: [(Int, [Character])] = []
        var round = 0
        while round <= FRAME_ROUNDS {
            let trackX = routeTracks()
            outE = buildPaths(trackX)
            enc = frames(outE, D)
            if enc.isEmpty || round == FRAME_ROUNDS { break }
            var grew = false
            for (bid, sides) in enc {
                let bx = boxes[Rb[bid]]
                let c = bx.col
                for side in sides {
                    var k: Int? = nil
                    var z: (Double, Double, Double, Double)
                    if side == "l" && 1 <= c && c <= 5 {
                        k = c <= 4 ? c - 1 : nil
                        z = (bx.x - D - 0.5, bx.x, bx.y, bx.y + bx.h)
                    } else if side == "r" && c <= 4 {
                        k = c
                        z = (bx.x + bx.w, bx.x + bx.w + D + 0.5, bx.y, bx.y + bx.h)
                    } else {
                        continue
                    }
                    if let k = k, !avoid[k].contains(where: { $0 == z }) {
                        avoid[k].append(z)
                        grew = true
                    }
                }
            }
            if !grew { break }
            round += 1
        }
        return (outE, enc, round)
    }

    var (outEdges, enc, _) = frameLoop(FRAME_D)
    if FRAME_WIDE > FRAME_D + 0.01 && enc.isEmpty {
        let wide = frames(outEdges, FRAME_WIDE)
        if !wide.isEmpty {
            let keep = avoid
            let x0 = crossPairs(outEdges)
            let (out2, enc2, _) = frameLoop(FRAME_WIDE)
            if enc2.count < wide.count && frames(out2, FRAME_D).isEmpty && crossPairs(out2) <= x0 {
                outEdges = out2
            } else {
                avoid = keep
                let trackX = routeTracks()
                outEdges = buildPaths(trackX)
            }
        }
        enc = []
    }
    S.tracks = lastTracks
    // finish
    var outBoxes = boxes.map { BoardLayout.Box(id: $0.id == GRP ? "c1_rest" : g.ids[$0.id], col: $0.col, x: $0.x,
                                               y: $0.y, w: $0.w, h: $0.h) }
    if !closed, let gy = P.groupY {
        var k = 0
        for (i, b) in boxes.enumerated() where b.col <= 1 && !(b.id < n && P.restIds[b.id]) { k = i + 1 }
        outBoxes.insert(BoardLayout.Box(id: "c1_rest", col: 1, x: X[1], y: pyRound(gy, 2), w: colW, h: P.GH), at: k)
    }
    var lines: [BoardLayout.Line] = []
    for (eix, pts) in outEdges.enumerated() {
        let (a, b) = endsOf(eix)
        lines.append(BoardLayout.Line(from: g.ids[a], to: g.ids[b], points: pts))
    }
    var bottom = 0.0
    var any = false
    func see(_ v: Double) { if !any || v > bottom { bottom = v; any = true } }
    for b in outBoxes { see(b.y + b.h) }
    for l in lines { for p in l.points { see(p.1) } }
    if let bd = band { see(bd.y + bd.h) }
    see(0.0)
    let ck = BoardLayout.Check(cost: S.cost, corridorGap: S.corridorGap, corridorLines: S.corridorLines,
                               freeLines: S.freeLines, hlim: S.hlim0, layout: S.layout, secondPass: S.secondPass,
                               denseByHeight: S.denseByHeight, tracks: S.tracks)
    return BoardLayout(name: g.name, page: geo.page, width: geo.width, dense: P.dense, geom: geo, boxes: outBoxes,
                       edges: lines, band: band, labels: lblRects, bottom: bottom, check: ck)
}

// MARK: - The entry points

private func planBoard(_ g: BGraph, geo: BoardGeometry) -> Plan {
    var counts: [Int] = []
    for c in 0..<5 {
        let ps = (0..<g.n).filter { g.col[$0] == c }
        if c == 1 {
            counts.append(ps.filter { !g.rest[$0] }.count + (ps.contains { g.rest[$0] } ? 1 : 0))
        } else {
            counts.append(ps.count)
        }
    }
    let dense = (counts.max() ?? 0) > 8
    var P = Placer(g, dense: dense, geo: geo).place()
    if !dense && P.hcClosed > 2 * SCREEN_H {
        P = Placer(g, dense: true, geo: geo).place()
        P.S.denseByHeight = 1
    }
    return P
}

/// the placement of one input (layout_input). Throws when the input is outside the preconditions.
func placeBoard(_ input: BoardInput) throws -> BoardLayout {
    if let why = input.problems().first { throw BoardPlacementError.precondition(why) }
    let g = BGraph(input)
    let geo = boardGeometry(page: input.page, rail: input.rail)
    if g.n == 0 {
        let geo0 = boardGeometry(page: input.page, rail: 0)
        return BoardLayout(name: g.name, page: input.page, width: geo0.width, dense: false, geom: geo0, boxes: [],
                           edges: [], band: nil, labels: [], bottom: 0.0, check: BoardLayout.Check())
    }
    let P = planBoard(g, geo: geo)
    return renderBoard(P, g, open: input.open)
}

// MARK: - Preconditions (input_problems)

private func edgeAllowed(_ ca: Int, _ cb: Int) -> Bool {
    if ca == 0 { return cb == 1 }
    if 1 <= ca && ca <= 3 { return ca <= cb && cb <= 4 }
    if ca == 4 { return cb == 5 }
    return false
}

private func inRange(_ v: Double, _ lo: Double, _ hi: Double) -> Bool { v.isFinite && lo <= v && v <= hi }
private func isHalf(_ v: Double) -> Bool { v * 2 == (v * 2).rounded(.down) }

extension BoardInput {
    /// the preconditions the input breaks, one short sentence each (fixed words and part ids only); [] when none
    func problems() -> [String] {
        var out: [String] = []
        if v != 1 { out.append("v is not the integer 1") }
        if !(1 <= page && page <= 100000) { out.append("page is not an integer 1-100000") }
        if !(group.box.count == 2 && group.box.allSatisfy { inRange($0, H_MIN, NUM_MAX) }
             && inRange(group.rowH, H_MIN, NUM_MAX) && inRange(group.rowGap, 0, NUM_MAX)
             && inRange(group.rowTop, 0, NUM_MAX)) {
            out.append("group sizes missing or out of range")
        } else if !(group.box + [group.rowH, group.rowGap, group.rowTop]).allSatisfy(isHalf) {
            out.append("group sizes are not multiples of 0.5")
        }
        if !inRange(titleW, 0, NUM_MAX) { out.append("titleW missing or not a number 0-100000") }
        var col: [CP: Int] = [:]
        for p in parts {
            if p.id.isEmpty { out.append("a part without an id"); continue }
            if col[CP(p.id)] != nil { out.append("part id twice: \(p.id)"); continue }
            if cpEq(p.id, "c1_rest") { out.append("part id c1_rest is reserved") }
            if p.id.utf8.starts(with: "bus:".utf8) { out.append("part id \(p.id): the prefix bus: is reserved") }
            if !(0 <= p.col && p.col <= 5) { out.append("part \(p.id): col is not an integer 0-5"); continue }
            col[CP(p.id)] = p.col
            if p.rest {
                if p.col != 1 { out.append("part \(p.id): rest outside column 1") }
            } else if !(p.h.count == 2 && p.h.allSatisfy { inRange($0, H_MIN, NUM_MAX) }) {
                out.append("part \(p.id): h is not two numbers 4-100000")
            } else if !p.h.allSatisfy(isHalf) {
                out.append("part \(p.id): h is not a multiple of 0.5")
            }
        }
        if col.values.filter({ $0 == 0 }).count > 1 { out.append("more than one part in column 0") }
        var seen = Set<[CP]>()
        for e in edges {
            guard let ca = col[CP(e.from)], let cb = col[CP(e.to)] else {
                out.append("line with an end that is no part")
                continue
            }
            if cpEq(e.from, e.to) { out.append("line from a part to itself: \(e.from)"); continue }
            if seen.contains([CP(e.from), CP(e.to)]) { out.append("line twice: \(e.from) -> \(e.to)") }
            seen.insert([CP(e.from), CP(e.to)])
            if !edgeAllowed(ca, cb) { out.append("line from column \(ca) to column \(cb): \(e.from) -> \(e.to)") }
            if let lab = e.label, !lab.isEmpty {
                if cb != 5 { out.append("label on a line that does not go into the band: \(e.from) -> \(e.to)") }
                if !(e.labelW.map { inRange($0, 0, NUM_MAX) } ?? false) {
                    out.append("label without labelW 0-100000: \(e.from) -> \(e.to)")
                }
            }
        }
        return out
    }
}

// MARK: - JSON (the hook's input and output, and the dump of the scenario VBOARD)

private func jsonIsBool(_ v: Any?) -> Bool {
    guard let n = v as? NSNumber else { return false }
    return CFGetTypeID(n) == CFBooleanGetTypeID()
}

/// a JSON number that is not true / false
private func jsonNum(_ v: Any?) -> Double? {
    guard let n = v as? NSNumber, !jsonIsBool(n) else { return nil }
    return n.doubleValue
}

/// a JSON integer (written without a fraction or an exponent)
private func jsonInt(_ v: Any?) -> Int? {
    guard let n = v as? NSNumber, !jsonIsBool(n) else { return nil }
    let t = String(cString: n.objCType)
    guard ["c", "s", "i", "l", "q", "C", "S", "I", "L", "Q"].contains(t) else { return nil }
    if t == "Q" && n.uint64Value > UInt64(Int.max) { return nil }
    return n.intValue
}

private func jsonBool(_ v: Any?) -> Bool? {
    guard jsonIsBool(v), let n = v as? NSNumber else { return nil }
    return n.boolValue
}

extension BoardInput {
    /// reads a placement input; throws (precondition) for JSON that is not an input or breaks a precondition
    static func fromJSON(_ data: Data) throws -> BoardInput {
        // UTF-8 only, as the reference reads it: no byte order mark, no zero byte (UTF-16 and UTF-32 have them),
        // valid UTF-8; JSONSerialization would guess the other encodings
        let bom: [UInt8] = [0xEF, 0xBB, 0xBF]
        guard !data.starts(with: bom), !data.contains(0), String(data: data, encoding: .utf8) != nil,
              let any = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            throw BoardPlacementError.precondition("the input is not JSON")
        }
        guard let o = any as? [String: Any] else { throw BoardPlacementError.precondition("the input is not an object") }
        func bad(_ s: String) -> BoardPlacementError { .precondition(s) }
        guard let v = jsonInt(o["v"]), v == 1 else { throw bad("v is not the integer 1") }
        guard let page = jsonInt(o["page"]) else { throw bad("page is not an integer 1-100000") }
        guard let open = jsonBool(o["open"]) else { throw bad("open is not true or false") }
        var name: String? = nil
        if let nv = o["name"] {
            guard let s = nv as? String else { throw bad("name is not a string") }
            name = s
        }
        guard let gs = o["group"] as? [String: Any], let box = gs["box"] as? [Any], box.count == 2,
              let b0 = jsonNum(box[0]), let b1 = jsonNum(box[1]), let rowH = jsonNum(gs["rowH"]),
              let rowGap = jsonNum(gs["rowGap"]), let rowTop = jsonNum(gs["rowTop"]) else {
            throw bad("group sizes missing or out of range")
        }
        guard let titleW = jsonNum(o["titleW"]) else { throw bad("titleW missing or not a number 0-100000") }
        guard let partsA = o["parts"] as? [Any], partsA.allSatisfy({ $0 is [String: Any] }) else {
            throw bad("parts is not a list of objects")
        }
        guard let edgesA = o["edges"] as? [Any], edgesA.allSatisfy({ $0 is [String: Any] }) else {
            throw bad("edges is not a list of objects")
        }
        var parts: [Part] = []
        for pa in partsA {
            let p = pa as! [String: Any]
            guard let id = p["id"] as? String, !id.isEmpty else { throw bad("a part without an id") }
            guard let c = jsonInt(p["col"]) else { throw bad("part \(id): col is not an integer 0-5") }
            var rest = false
            if let r = p["rest"] {
                guard let rb = jsonBool(r) else { throw bad("part \(id): rest is not true or false") }
                rest = rb
            }
            var h: [Double] = []
            if !rest {
                guard let ha = p["h"] as? [Any], ha.count == 2, let h0 = jsonNum(ha[0]), let h1 = jsonNum(ha[1]) else {
                    throw bad("part \(id): h is not two numbers 4-100000")
                }
                h = [h0, h1]
            }
            parts.append(Part(id: id, col: c, rest: rest, h: h))
        }
        var edges: [Edge] = []
        for ea in edgesA {
            let e = ea as! [String: Any]
            guard let a = e["from"] as? String, let b = e["to"] as? String else {
                throw bad("line with an end that is no part")
            }
            var label: String? = nil
            if let l = e["label"], !(l is NSNull) {
                guard let s = l as? String else { throw bad("label is not a string") }
                label = s
            }
            var labelW: Double? = nil
            if let lw = e["labelW"], !(lw is NSNull) {
                labelW = jsonNum(lw)
                if labelW == nil && label?.isEmpty == false { throw bad("label without labelW 0-100000") }
            }
            edges.append(Edge(from: a, to: b, label: label, labelW: labelW))
        }
        let inp = BoardInput(v: v, name: name, page: page, open: open,
                             group: GroupSizes(box: [b0, b1], rowH: rowH, rowGap: rowGap, rowTop: rowTop),
                             titleW: titleW, parts: parts, edges: edges)
        if let why = inp.problems().first { throw bad(why) }
        return inp
    }

    /// the input as one line of JSON (VLAYOUT input)
    func json() -> String {
        var s = "{\"v\":\(v)"
        if let nm = name { s += ",\"name\":" + jsonString(nm) }
        s += ",\"page\":\(page),\"open\":\(open ? "true" : "false")"
        s += ",\"group\":{\"box\":[\(jnum(group.box[0])),\(jnum(group.box[1]))],\"rowH\":\(jnum(group.rowH))"
        s += ",\"rowGap\":\(jnum(group.rowGap)),\"rowTop\":\(jnum(group.rowTop))},\"titleW\":\(jnum(titleW))"
        s += ",\"parts\":[" + parts.map { p in
            var t = "{\"id\":" + jsonString(p.id) + ",\"col\":\(p.col),\"rest\":\(p.rest ? "true" : "false")"
            if !p.rest { t += ",\"h\":[\(jnum(p.h[0])),\(jnum(p.h[1]))]" }
            return t + "}"
        }.joined(separator: ",") + "]"
        s += ",\"edges\":[" + edges.map { e in
            var t = "{\"from\":" + jsonString(e.from) + ",\"to\":" + jsonString(e.to)
            if let l = e.label, !l.isEmpty {
                t += ",\"label\":" + jsonString(l) + ",\"labelW\":" + jnum(e.labelW ?? 0)
            }
            return t + "}"
        }.joined(separator: ",") + "]}"
        return s
    }
}

/// a number in JSON: an integral value without a fraction, else the shortest text that reads back the same
func jnum(_ d: Double) -> String {
    if d == d.rounded() && abs(d) < 1e15 { return String(Int64(d)) }
    return "\(d)"
}

func jsonString(_ s: String) -> String {
    var out = "\""
    for u in s.unicodeScalars {
        switch u {
        case "\"": out += "\\\""
        case "\\": out += "\\\\"
        case "\n": out += "\\n"
        case "\r": out += "\\r"
        case "\t": out += "\\t"
        case "\u{85}", "\u{2028}", "\u{2029}":       // line ends to Python's splitlines: escaped, the same JSON value
            out += String(format: "\\u%04x", u.value)
        default:
            if u.value < 0x20 { out += String(format: "\\u%04x", u.value) } else { out.unicodeScalars.append(u) }
        }
    }
    return out + "\""
}

extension BoardLayout {
    /// the layout as one line of JSON: the 11 keys in a fixed order (VLAYOUT layout)
    func json() -> String {
        func arr(_ xs: [String]) -> String { "[" + xs.joined(separator: ",") + "]" }
        func opt<T>(_ v: T?, _ f: (T) -> String) -> String { v.map(f) ?? "null" }
        var s = "{\"name\":" + jsonString(name)
        s += ",\"page\":\(page),\"width\":\(width),\"dense\":\(dense ? "true" : "false")"
        s += ",\"geom\":{\"colW\":\(geom.colW),\"gap\":\(geom.gap),\"X\":" + arr(geom.X.map { "\($0)" })
            + ",\"boardW\":\(geom.boardW)}"
        s += ",\"boxes\":" + arr(boxes.map { b in
            "{\"id\":" + jsonString(b.id) + ",\"col\":\(b.col),\"x\":\(jnum(b.x)),\"y\":\(jnum(b.y)),\"w\":\(jnum(b.w)),\"h\":\(jnum(b.h))}"
        })
        s += ",\"edges\":" + arr(edges.map { e in
            "{\"from\":" + jsonString(e.from) + ",\"to\":" + jsonString(e.to) + ",\"points\":"
                + arr(e.points.map { "[\(jnum($0.0)),\(jnum($0.1))]" }) + "}"
        })
        s += ",\"band\":" + opt(band) { "{\"y\":\(jnum($0.y)),\"h\":\(jnum($0.h))}" }
        s += ",\"labels\":" + arr(labels.map { l in
            "{\"target\":" + jsonString(l.target) + ",\"text\":" + jsonString(l.text)
                + ",\"x\":\(jnum(l.x)),\"y\":\(jnum(l.y)),\"w\":\(jnum(l.w)),\"h\":\(jnum(l.h))}"
        })
        s += ",\"bottom\":" + jnum(bottom)
        let c = check
        s += ",\"check\":{\"cost\":" + opt(c.cost, jnum)
        s += ",\"corridor_gap\":" + opt(c.corridorGap) { arr($0.map { $0.map { "\($0)" } ?? "null" }) }
        s += ",\"corridor_lines\":" + opt(c.corridorLines) { arr($0.map { "\($0)" }) }
        s += ",\"free_lines\":" + opt(c.freeLines) { arr($0.map { "\($0)" }) }
        s += ",\"Hlim\":" + opt(c.hlim, jnum)
        s += ",\"layout\":" + opt(c.layout) { "\($0)" }
        s += ",\"second_pass\":" + opt(c.secondPass) { "\($0)" }
        s += ",\"dense_by_height\":\(c.denseByHeight)"
        s += ",\"tracks\":" + opt(c.tracks) { arr($0.map { "\($0)" }) } + "}}"
        return s
    }
}

// MARK: - Remembering placements (5g.10)

/// the placements the app has made, 8 at most, the least recently used dropped first. The key is the input with
/// its page replaced by what the page decides (colW, gap, R); page and width of the answer are those of the input.
final class BoardPlacementCache {
    static let shared = BoardPlacementCache()
    private struct Key: Hashable {
        var input: BoardInput
        var colW: Int
        var gap: Int
        var rail: Int
    }
    private var items: [(key: Key, layout: BoardLayout)] = []     // the most recently used last
    let capacity = 8

    private static func key(_ input: BoardInput) -> Key {
        let geo = boardGeometry(page: input.page, rail: input.rail)
        var k = input
        k.page = 0
        return Key(input: k, colW: geo.colW, gap: geo.gap, rail: geo.rail)
    }
    /// two inputs that give the same layout but for its page and width (the page is compared as colW, gap and R)
    static func sameInput(_ a: BoardInput, _ b: BoardInput) -> Bool { key(a) == key(b) }
    /// a layout of an input sameInput takes as equal, with the page and width of `input`
    static func rebase(_ layout: BoardLayout, to input: BoardInput) -> BoardLayout {
        let geo = boardGeometry(page: input.page, rail: input.rail)
        var L = layout
        L.page = input.page
        L.width = input.parts.isEmpty ? boardGeometry(page: input.page, rail: 0).width : geo.width
        L.geom = input.parts.isEmpty ? boardGeometry(page: input.page, rail: 0) : geo
        return L
    }

    /// `input`'s remembered layout to the most recent end (the page used its own last one: nothing put in, nothing placed)
    func touch(_ input: BoardInput) {
        let key = Self.key(input)
        if let i = items.firstIndex(where: { $0.key == key }) { items.append(items.remove(at: i)) }
    }

    /// the layout of `input`, and whether it was placed now (false: remembered)
    func layout(for input: BoardInput) throws -> (BoardLayout, Bool) {
        let key = Self.key(input)
        if let i = items.firstIndex(where: { $0.key == key }) {
            let hit = items.remove(at: i)
            items.append(hit)
            return (Self.rebase(hit.layout, to: input), false)
        }
        let L = try placeBoard(input)
        items.append((key, L))
        if items.count > capacity { items.removeFirst(items.count - capacity) }
        return (L, true)
    }
}

// MARK: - The hook (5g.12): no window, no text measured, nothing read but the one file, nothing written

/// VERIFYLAYOUT=<input.json> [VERIFYLAYOUT_REPEAT=<n>] and VERIFYROUND=<round_table.txt>. Returns the exit code
/// when one of them is set, nil when none is (the app starts).
func boardLayoutHook(_ env: [String: String]) -> Int32? {
    if let path = env["VERIFYROUND"] {
        guard let data = FileManager.default.contents(atPath: path), let text = String(data: data, encoding: .utf8) else {
            print("VROUND FAILED cannot read the table")
            return 1
        }
        var count = 0, bad = 0
        for line in text.split(whereSeparator: { $0.isNewline }) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.isEmpty || t.hasPrefix("#") { continue }
            let f = t.split(separator: " ")
            count += 1
            guard f.count == 3, let xb = UInt64(f[0], radix: 16), let n = Int(f[1]), (0...2).contains(n),
                  let rb = UInt64(f[2], radix: 16) else { bad += 1; continue }
            if pyRound(Double(bitPattern: xb), n).bitPattern != rb { bad += 1 }
        }
        print(bad == 0 && count > 0 ? "VROUND ok \(count)" : "VROUND FAILED \(bad)/\(count)")
        return bad == 0 && count > 0 ? 0 : 1
    }
    let rep = env["VERIFYLAYOUT_REPEAT"]
    guard let path = env["VERIFYLAYOUT"] else {
        if rep != nil { print("VLAYOUT FAILED VERIFYLAYOUT_REPEAT without VERIFYLAYOUT"); return 1 }
        return nil
    }
    var times = 1
    if let r = rep {
        guard !r.isEmpty, r.allSatisfy({ $0.isASCII && $0.isNumber }), let k = Int(r), (1...100).contains(k) else {
            print("VLAYOUT FAILED repeat is not an integer 1-100")
            return 1
        }
        times = k
    }
    guard let data = FileManager.default.contents(atPath: path) else {
        print("VLAYOUT FAILED cannot read the input")
        return 1
    }
    let input: BoardInput
    do { input = try BoardInput.fromJSON(data) } catch let e as BoardPlacementError {
        print("VLAYOUT FAILED " + e.reason)
        return 1
    } catch {
        print("VLAYOUT FAILED cannot read the input")
        return 1
    }
    var ms: [Double] = []
    var layout: BoardLayout? = nil
    for _ in 0..<times {
        let t0 = DispatchTime.now().uptimeNanoseconds
        do { layout = try placeBoard(input) } catch let e as BoardPlacementError {
            print("VLAYOUT FAILED " + e.reason)
            return 1
        } catch {
            print("VLAYOUT FAILED placement")
            return 1
        }
        ms.append(Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6)
    }
    print("VLAYOUT layout " + layout!.json())
    print("VLAYOUT ms " + ms.map { String(format: "%.3f", $0) }.joined(separator: " "))
    print("VLAYOUT ok")
    return 0
}
