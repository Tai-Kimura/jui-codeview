import AppKit

// The board, its panel and the verification page plumbing (docs/verify/03-viewer-ui.md). Words live in VText;
// comments here stay in English.

// MARK: - drawing vocabulary (03 4.4, 4.5)

enum VMark: UInt8 { case solid, half, hatch, ring, hollow, alert, gap }

func vStateMark(_ s: VState) -> VMark {
    switch s {
    case .verified: return .solid
    case .ineffective: return .half
    case .excluded: return .hatch
    case .unspecified: return .ring
    case .unmeasured: return .hollow
    case .broken: return .alert
    }
}

func vCheckMark(_ c: VCheck, rowExcluded: Bool) -> VMark {
    switch c {
    case .ok: return .solid
    case .ng: return .gap
    case .unknown: return .hollow
    case .na: return rowExcluded ? .hatch : .hollow
    }
}

/// One state mark. SpecCanvas, VerifyPanel and LegendView all draw through this.
func drawVMark(_ m: VMark, in r: NSRect, radius: CGFloat) {
    let path = NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)
    switch m {
    case .solid:
        Pal.vBlue.setFill(); path.fill()
    case .alert:
        Pal.vActNow.setFill(); path.fill()
    case .half:
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        Pal.bg.setFill(); r.fill()
        let tri = NSBezierPath()
        tri.move(to: NSPoint(x: r.minX, y: r.minY)); tri.line(to: NSPoint(x: r.maxX, y: r.minY)); tri.line(to: NSPoint(x: r.minX, y: r.maxY)); tri.close()
        Pal.vActNow.setFill(); tri.fill()
        NSGraphicsContext.restoreGraphicsState()
        let inner = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: max(0, radius - 0.5), yRadius: max(0, radius - 0.5))
        inner.lineWidth = 1; Pal.vActNow.setStroke(); inner.stroke()
    case .hatch:
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        Pal.vHatch.setFill(); r.fill()
        Pal.vGrey.setStroke()
        let step: CGFloat = 5.657
        var k = -r.height
        while k < r.width {
            let l = NSBezierPath()
            l.move(to: NSPoint(x: r.minX + k, y: r.minY)); l.line(to: NSPoint(x: r.minX + k + r.height, y: r.maxY))
            l.lineWidth = 2; l.stroke()
            k += step
        }
        NSGraphicsContext.restoreGraphicsState()
    case .ring:
        let o = NSBezierPath(ovalIn: r.insetBy(dx: 1, dy: 1))
        Pal.vActCheck.setFill(); o.fill()
        o.lineWidth = 2; Pal.vActCheck.setStroke(); o.stroke()
    case .hollow:
        let inner = NSBezierPath(roundedRect: r.insetBy(dx: 0.75, dy: 0.75), xRadius: max(0, radius - 0.75), yRadius: max(0, radius - 0.75))
        inner.lineWidth = 1.5; Pal.vGrey.setStroke(); inner.stroke()
    case .gap:
        Pal.bg.setFill(); path.fill()
        let inner = NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1), xRadius: max(0, radius - 1), yRadius: max(0, radius - 1))
        inner.lineWidth = 2; Pal.vActNow.setStroke(); inner.stroke()
    }
}

/// 11 5e: the four tiers of how much a state needs doing (excluded is in none of them).
enum VTier: Int, CaseIterable {
    case now = 0, check, unmeasured, verified
    init?(_ s: VState) {
        switch s {
        case .broken, .ineffective: self = .now
        case .unspecified: self = .check
        case .unmeasured: self = .unmeasured
        case .verified: self = .verified
        case .excluded: return nil
        }
    }
    var color: NSColor { switch self { case .now: return Pal.vActNow; case .check: return Pal.vActCheck; case .unmeasured: return Pal.vGrey; case .verified: return Pal.vBlue } }
    var name: String { VText.tierNames[rawValue] }
    /// the states in it, in the order the totals row names them
    var states: [VState] { switch self { case .now: return [.broken, .ineffective]; case .check: return [.unspecified]; case .unmeasured: return [.unmeasured]; case .verified: return [.verified] } }
}

/// The part's (now, check) counts for its badge: rows by state, unspecified branches as check.
func vTierCounts(_ p: VPart) -> (now: Int, check: Int) {
    var now = 0, check = p.unspecified.count
    for r in p.rows { switch VTier(r.state) { case .now?: now += 1; case .check?: check += 1; default: break } }
    return (now, check)
}

/// The heaviest tier in a part (nil: nothing but excluded rows, or no rows). A part with no tests at all is "now".
func vPartTier(_ p: VPart) -> VTier? {
    let (now, check) = vTierCounts(p)
    if now > 0 { return .now }
    if check > 0 { return .check }
    if case .none = p.verify, p.rows.isEmpty { return .now }      // no tests and nothing else to say: "テストなし"
    if p.rows.contains(where: { $0.state == .unmeasured }) { return .unmeasured }
    if p.rows.contains(where: { $0.state == .verified }) { return .verified }
    return nil
}

/// The screen's stale records (run and mutation, each counted), "check" in 5e.
func vStaleCount(_ vs: VScreen) -> Int {
    vs.records.values.reduce(0) { $0 + ($1.run == .stale ? 1 : 0) + ($1.mutation == .stale ? 1 : 0) }
}

/// 11 5e 5: each state word in a line gets its tier's colour and a dot before it; the rest stays as given.
func vTierWords(_ s: String, _ font: NSFont, _ base: NSColor, para: NSParagraphStyle? = nil) -> NSAttributedString {
    let out = NSMutableAttributedString()
    let words: [(String, NSColor)] = VState.allCasesForWords.compactMap { st in VTier(st).map { (VText.stateNames[Int(st.rawValue)], $0.color) } }
        + [(VText.staleWord, Pal.vActCheck)]
    var rest = Substring(s)
    while !rest.isEmpty {
        var hit: (Range<Substring.Index>, NSColor)?
        for (w, c) in words { if let r = rest.range(of: w), hit == nil || r.lowerBound < hit!.0.lowerBound { hit = (r, c) } }
        guard let (r, c) = hit else { out.append(attr(String(rest), base, font)); break }
        out.append(attr(String(rest[rest.startIndex..<r.lowerBound]), base, font))
        out.append(attr("● " + String(rest[r]), c, font))
        rest = rest[r.upperBound...]
    }
    if let para { out.addAttribute(.paragraphStyle, value: para, range: NSRange(location: 0, length: out.length)) }
    return out
}
extension VState { static let allCasesForWords: [VState] = [.ineffective, .broken, .unspecified, .unmeasured, .verified] }

enum VBoxStyle: UInt8 { case tests, soft, none, plain }

/// The two-tier part box (03 4.5). SpecCanvas (.pbox) and the legend call this.
/// tint: the kind (11 4); low: the colour of a "none" box's lower half, the part's heaviest tier (11 5e; red when not given)
/// Faint is not drawn here: the caller lays the whole box in one layer (11 5h.3).
func drawVBox(_ r: NSRect, top s0: CGFloat, style: VBoxStyle, dashed: Bool, mocked: Bool, tint: VTint? = nil, low: NSColor? = nil) {
    let lowC = low ?? Pal.vActNow
    if style == .plain {
        let p = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10)
        Pal.bg.setFill(); p.fill()
        p.lineWidth = 1
        if dashed { p.setLineDash([4, 3], count: 2, phase: 0) }
        Pal.vFadeLine.setStroke(); p.stroke()
        return
    }
    let s = min(s0, r.height)
    // 11 5f: on the board, radius 12, the edge in the kind's colour at 45 % and a soft shadow
    let gl = vBoxRounded && tint != nil
    let rad: CGFloat = gl ? 12 : 10
    let line = gl ? tint!.band.withAlphaComponent(0.45) : Pal.fg
    let top = tint?.fill ?? Pal.bg
    let bottom: NSColor = style == .tests ? Pal.vTier : Pal.vTierSoft
    let outline = NSBezierPath(roundedRect: r.insetBy(dx: 0.75, dy: 0.75), xRadius: rad, yRadius: rad)
    let lower = NSRect(x: r.minX, y: r.minY + s, width: r.width, height: r.height - s)
    if gl {
        NSGraphicsContext.saveGraphicsState()
        let out = NSBezierPath(rect: r.insetBy(dx: -24, dy: -24)); out.append(outline); out.windingRule = .evenOdd; out.addClip()
        let sh = NSShadow(); sh.shadowOffset = NSSize(width: 0, height: -1); sh.shadowBlurRadius = 8
        sh.shadowColor = NSColor.black.withAlphaComponent(vIsDark() ? 0.22 : 0.12); sh.set()
        Pal.bg.setFill(); outline.fill()
        NSGraphicsContext.restoreGraphicsState()
    }
    NSGraphicsContext.saveGraphicsState()
    outline.addClip()
    top.setFill(); NSRect(x: r.minX, y: r.minY, width: r.width, height: s).fill()
    // 11 5f.1: no band on the left; the kind shows in the upper half's ground and the column's heading
    if style == .none {
        Pal.bg.setFill(); lower.fill()
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: lower).addClip()
        lowC.withAlphaComponent(0.22).setStroke()
        let step: CGFloat = 12 * 1.41421356        // 12 pt apart measured at right angles, 45 degrees
        var k = -lower.height
        while k < lower.width + lower.height {
            let l = NSBezierPath()
            l.move(to: NSPoint(x: lower.minX + k, y: lower.minY)); l.line(to: NSPoint(x: lower.minX + k - lower.height, y: lower.maxY))
            l.lineWidth = 6; l.stroke()
            k += step
        }
        NSGraphicsContext.restoreGraphicsState()
    } else {
        bottom.setFill(); lower.fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    // the line between the tiers
    let mid = NSBezierPath()
    mid.move(to: NSPoint(x: r.minX + 0.75, y: r.minY + s)); mid.line(to: NSPoint(x: r.maxX - 0.75, y: r.minY + s))
    mid.lineWidth = 1
    if style == .none { mid.setLineDash([4, 3], count: 2, phase: 0); lowC.setStroke() } else { line.setStroke() }
    mid.stroke()
    // the outline
    if style == .none {
        let i = r.insetBy(dx: 0.75, dy: 0.75), y = r.minY + s
        let up = NSBezierPath()
        up.move(to: NSPoint(x: i.minX, y: y))
        up.line(to: NSPoint(x: i.minX, y: i.minY + rad))
        up.appendArc(withCenter: NSPoint(x: i.minX + rad, y: i.minY + rad), radius: rad, startAngle: 180, endAngle: 270)
        up.line(to: NSPoint(x: i.maxX - rad, y: i.minY))
        up.appendArc(withCenter: NSPoint(x: i.maxX - rad, y: i.minY + rad), radius: rad, startAngle: 270, endAngle: 360)
        up.line(to: NSPoint(x: i.maxX, y: y))
        up.lineWidth = 1.5; line.setStroke(); up.stroke()
        let down = NSBezierPath()
        down.move(to: NSPoint(x: i.maxX, y: y))
        down.line(to: NSPoint(x: i.maxX, y: i.maxY - rad))
        down.appendArc(withCenter: NSPoint(x: i.maxX - rad, y: i.maxY - rad), radius: rad, startAngle: 0, endAngle: 90)
        down.line(to: NSPoint(x: i.minX + rad, y: i.maxY))
        down.appendArc(withCenter: NSPoint(x: i.minX + rad, y: i.maxY - rad), radius: rad, startAngle: 90, endAngle: 180)
        down.line(to: NSPoint(x: i.minX, y: y))
        down.lineWidth = 1.5; down.setLineDash([4, 3], count: 2, phase: 0); lowC.setStroke(); down.stroke()
    } else {
        outline.lineWidth = 1.5
        if mocked { outline.setLineDash([4, 3], count: 2, phase: 0) }
        line.setStroke(); outline.stroke()
    }
}

// MARK: - the page object (03 2.2)

final class VerifyPage {
    enum Kind { case loading, failed(String), board, part(String) }
    var kind: Kind
    var retryKey: String?            // a page that failed because git did: the key whose wait it keeps (02 8.4.1)
    var goneFrom: VScreen?           // a "part is missing" page made from a model with no git failure: that model (03 2.6)
    var screen: VScreen?
    var changedOnly = false
    /// 11 5i: the related-only filter: the part it was turned on from (nil: off) and the parts shown (fixed while on)
    var relatedOf: String?
    var shownIds: Set<String> = []
    var restGroup = -1
    var partItem: [String: Int] = [:], itemPart: [Int: String] = [:]
    var rowItem: [String: Int] = [:], itemRow: [Int: String] = [:]
    var itemUnspec: [Int: VUnspec] = [:], itemMutant: [Int: VMutantInfo] = [:]   // the part detail's other items, by index
    var markRows: [(part: String, row: String)] = []
    /// 11 5e: the totals by tier (now, check, unmeasured, verified, then excluded) and the parts' badges (name, now, check)
    var tierTotals: [Int] = []
    var badges: [(name: String, now: Int, check: Int)] = []
    var pickRow: [String: String] = [:]
    // set by layoutBoard
    var dense = false, colX: [CGFloat] = [], colW: CGFloat = 0, gap: CGFloat = 0, boardW: CGFloat = 0
    var colHeadY: CGFloat = 0, colHeadH: CGFloat = 0, colHead: [NSAttributedString] = []
    /// 11 5a: the figure (below the column names) is drawn at `zoom` around (0, figY); items' rects are kept scaled,
    /// the prims stay at 100 % and are drawn through the scale
    var figY: CGFloat = 0, zoom: CGFloat = 1, figH: CGFloat = 0, zoomMs = 0.0
    var toggleRect = NSRect.zero, relatedRect = NSRect.zero, truncated = 0
    /// 11 5i (E12): the heading's two buttons as last drawn, for VDUMP buttons, read from the colours used: the
    /// changed-only one "faded" (its border Pal.vFadeLine), "on" (its fill Pal.fg) or "off"; the related-only one
    /// "on" or "off" (its fill)
    var buttonsLook = ""
    /// 6.2: the part head's more line (the drawn text's rect, page coordinates) and the head's dump values (set by layoutPartHead)
    var moreRect = NSRect.zero, headDump: VHeadDump?
    // for the scenario dumps (03 10.3): the boxes' top, the lines as laid out (vs.edges' indices, before top is
    // added; nil = not given to the placement, or folded away), the band
    var top: CGFloat = 0, laidEdges: [[CGPoint]?] = [], bandRect = NSRect.zero, bandParts = 0
    /// 11 5g.10: the sizes measured per colW (thrown away with the page), the last placement's input and output,
    /// whether that layout placed (false: remembered) and how long it took
    var measured: [CGFloat: VBoardMeasure] = [:]
    var placeInput: BoardInput?, placeLayout: BoardLayout?, placedNow = false, placeMs = 0.0
    // set by computeScope
    var mocked: Set<Int> = [], tagged: Set<Int> = []
    var scopeOn = false, scopeOrange = false, caption: NSAttributedString?
    /// 11 5h.1: the items of the parts related to the selection (relatedIds); the heading row's item
    var near: Set<Int> = [], restItem = -1
    /// 11 5h.4-5h.6: the selection cleared (a click on nothing; Esc after request F), the part to take again
    /// (lastPick: the cleared one; firstPick: the one the page opened with)
    var cleared = false, lastPick: String?, firstPick: String?
    /// 11 5k: the part the right pane shows instead of the selection (a right click); nil: the selection's. Every action
    /// on a part follows it (verifySelection). Ends on a selection, another page or tab, Esc, a right click on the
    /// selection or on nothing, and when the part is hidden
    var panelPart: String?
    /// 11 5n (I11): board.freeLook held on this page (from its HOLD down to its end: the release, a cancel, a selection,
    /// another page or tab), and the part under the pointer it shows instead of panelPart and the selection, the last
    /// one passed over (nil: none yet). panelPart is not touched, so the end only takes these away. peekedOnce: a part
    /// was shown in this press (also when it was hidden or gone before the release; I11b): the pane's scroll goes back
    var freeLook = false, peekPart: String?, peekedOnce = false
    /// the item the right pane shows instead of the selection, while it is in the model: the part under the pointer
    /// (board.freeLook held), else the right click's (else the pane shows the selection)
    func panelShown() -> Int? { peekPart.flatMap { partItem[$0] } ?? panelPart.flatMap { partItem[$0] } }
    /// 11 5n: the pane shows the part under the pointer
    var peekShown: Bool { peekPart.flatMap { partItem[$0] } != nil }
    /// the item the right pane shows and the actions on a part act on
    func panelItem(_ v: SpecVisual) -> Int? { panelShown() ?? v.sel }
    /// what the pane wrote last (scenarios only: VERIFY panel)
    var panelNote: VPanelNote?
    /// 11 5h.6: a board opened anew starts with its first part selected (false: with none)
    static let opensSelected = true
    /// lastPick when the heading row was selected (an id the placement keeps for itself, never a part's)
    static let headingPick = "c1_rest"
    /// 11 5h.3: what the last drawing drew (scenarios only: set to VDrawn() before drawing, read, then nil)
    var drawn: VDrawn?
    // the part detail's folds, carried over by section title
    var foldedTitles: Set<String> = [], openMore: Set<String> = []
    var selectMaxMs = 0.0
    var laidSel: Int?                       // the part detail: the selection when it was last laid out (03 6.8)
    var under: (item: Int, rowH: CGFloat, blockH: CGFloat, x: CGFloat, w: CGFloat, ops: [VOp])?   // the part detail: the selected row's result under the row (03 6.8)
    var selectMs: [Double] = []             // the part detail: the time of each select that changed the selection (03 10.2 VKEYS 4)
    var isBoard: Bool { if case .board = kind { return true }; return false }
    init(_ k: Kind) { kind = k }
}

/// 11 5h.2: a board line's tier
enum VLineTier { case strong, weak, faint }

/// 11 5h.3: what was drawn faint and clear, the layers' alphas and each line's tier (keyed by the prim's index)
struct VDrawn {
    var faint = Set<Int>(), clear = Set<Int>()
    var partAlpha: CGFloat?, lineAlpha: CGFloat?
    var lines: [Int: VLineTier] = [:]
    var panelRing: Int?                     // 11 5k: the right pane's part, outlined
}

/// 11 5k: the right pane's first lines and its button, as built (scenarios only)
struct VPanelNote { var part = "-", head = "-", sub = "-", footer = "-" }

/// 11 5k: the outline of the part the right pane shows. Two forms are drawn for the stills (8); the designer picks one
enum VPanelRing {
    static let outset: CGFloat = 4, width: CGFloat = 2.5
    static func colour(_ p: VPart?) -> NSColor { Pal.mMod }
}

// MARK: - SpecVisual helpers (03 4.3, 4.6)

extension SpecVisual {
    func addMark(_ m: VMark, _ r: NSRect, radius: CGFloat = 2, item: Int = -1, row: Int32 = -1) {
        var p = SPrim(k: .mark, r: r, radius: radius, item: item); p.sub = m.rawValue; p.tag = row
        prims.append(p)
    }
    func addPBox(_ r: NSRect, top: CGFloat, style: VBoxStyle, dashed: Bool = false, item: Int, tint: VTint? = nil, tier: VTier? = nil) {
        var p = SPrim(k: .pbox, r: r, dashed: dashed, item: item); p.sub = style.rawValue; p.v = top; p.tint = tint?.rawValue ?? -1
        p.tier = Int8(tier?.rawValue ?? -1)
        prims.append(p)
    }
    /// A filled tag (changed / new); returns its width.
    @discardableResult func addTag(_ s: String, x: CGFloat, y: CGFloat, item: Int = -1) -> CGFloat {
        let w = ceil((s as NSString).size(withAttributes: [.font: SF.chip]).width) + 10
        var p = SPrim(k: .chip, r: NSRect(x: x, y: y, width: w, height: chipH), a: attr(s, Pal.bg, SF.chip), c: Pal.fg, radius: 4, item: item)
        p.sub = 1
        prims.append(p)
        return w
    }
}

/// Verification scenarios set this to print their measuring lines (03 10.3).
nonisolated(unsafe) var vTrace = false

extension VerifyPage {
    var isPart: Bool { if case .part = kind { return true }; return false }
}

// MARK: - test scope and fading (03 5.6)

extension VerifyPage {
    func part(_ id: String) -> VPart? { screen?.parts.first { $0.id == id } }

    /// The ids in P's test scope (5.6 step 2).
    func scopeIds(_ p: VPart) -> [String] {
        guard let vs = screen else { return [p.id] }
        if case .byCallers(let c) = p.verify {
            if let first = c.first, let q = part(first) { return scopeIds(q) }
            return [p.id]
        }
        if p.kind == .screen, case .tests(.screen) = p.verify { return vs.parts.filter { $0.column <= 3 }.map { $0.id } }
        if p.scope.measured { return p.scope.real }
        if p.kind == .method, case .tests = p.verify {
            var reach: Set<String> = [p.id], todo = [p.id]
            while let a = todo.popLast() { for e in vs.edges where e.from == a && reach.insert(e.to).inserted { todo.append(e.to) } }
            return [p.id] + vs.parts.filter { ($0.column == 2 || $0.column == 3) && reach.contains($0.id) }.map { $0.id }
        }
        return [p.id]
    }

    /// 11 5h.1: the parts related to P: its test scope, P itself and the APIs its tests mock.
    /// The one definition of "related": the dimming (5h) and the related-only filter (request E) both use it.
    func relatedIds(_ p: VPart) -> Set<String> {
        if case .byCallers(let c) = p.verify {
            guard let f = c.first, let fp = part(f) else { return [p.id] }
            var s = relatedIds(fp); s.insert(p.id); return s
        }
        var ids = Set(scopeIds(p)); ids.insert(p.id)
        if case .tests = p.verify { ids.formUnion(p.scope.mocked.compactMap { $0.apiPart }) }
        return ids
    }

    /// 11 5i: an item the related-only filter leaves out: a part outside shownIds, or the heading row of the methods
    /// without a contract when none of them is shown
    func hides(_ i: Int) -> Bool {
        guard relatedOf != nil else { return false }
        if let id = itemPart[i] { return !shownIds.contains(id) }
        if i == restItem { return !shownIds.contains { part($0)?.isRest == true } }
        return false
    }

    func computeScope(_ v: SpecVisual) {
        tagged = Set(partItem.compactMap { id, i in part(id)?.tag != nil ? i : nil })
        guard isBoard else { v.lit = []; mocked = []; near = []; scopeOn = false; scopeOrange = false; caption = nil; return }
        guard let s = v.sel, let pid = itemPart[s], let p = part(pid) else {
            v.lit = Set(partItem.values); mocked = []; near = []; scopeOn = false; scopeOrange = false; caption = nil; return
        }
        let ids = scopeIds(p)
        v.lit = Set(ids.compactMap { partItem[$0] })
        let rel = relatedIds(p)
        near = Set(rel.compactMap { partItem[$0] })
        // 11 5h.1: when a related part is a method without a contract, its heading row is related too
        if restItem >= 0, rel.contains(where: { part($0)?.isRest == true }) { near.insert(restItem) }
        var mockSource = p
        if case .byCallers(let c) = p.verify { mockSource = c.first.flatMap { part($0) } ?? p }
        if case .byCallers(let c) = p.verify, c.isEmpty { mocked = [] }
        else { mocked = Set(mockSource.scope.mocked.compactMap { $0.apiPart }.compactMap { partItem[$0] }) }
        // 5.6 4: no frame (11 5g); the scope shows as the parts unrelated to the selection (outside near) drawn faint
        // (11 5h) and the lines inside it strong
        scopeOn = true
        if case .none = p.verify { scopeOrange = true } else { scopeOrange = false }
        caption = attr(captionText(p), scopeOrange ? Pal.vOrangeText : Pal.vBlue, SF.smallBold)
    }

    /// 4.6: a line of the board is strong when a part is selected and both its ends are in the scope
    func strongEdge(_ v: SpecVisual, _ a: Int, _ b: Int) -> Bool { scopeOn && v.lit.contains(a) && v.lit.contains(b) }

    /// 11 5h.3: drawn faint. Never the selection. Drawing only: nothing is placed again.
    func faint(_ v: SpecVisual, _ i: Int) -> Bool {
        guard isBoard, i >= 0, i != v.sel else { return false }
        return (scopeOn && !near.contains(i)) || (changedOnly && !tagged.contains(i))
    }

    /// 11 5h.2: a line touching the selection is never faint
    func lineTier(_ v: SpecVisual, _ a: Int, _ b: Int) -> VLineTier {
        if strongEdge(v, a, b) { return .strong }
        if !scopeOn || (near.contains(a) && near.contains(b)) || a == v.sel || b == v.sel { return .weak }
        return .faint
    }

    /// 5.6 step 5's caption.
    func captionText(_ p: VPart) -> String {
        if p.kind == .method, case .tests(.branch) = p.verify {
            if p.scope.measured {
                let ops = p.scope.mocked.map { $0.method + " " + $0.path }
                if ops.isEmpty { return VText.scopeReal(p.name) }
                return VText.scopeRealMock(p.name, VText.listMore(ops, max: 2))
            }
            return VText.scopeNoRecord(p.name)
        }
        switch p.verify {
        case .byCallers(let c):
            if c.isEmpty { return VText.callersUnknown }
            let first = part(c[0])?.name ?? c[0]
            return c.count == 1 ? VText.callersOne(first) : VText.callersMany(first, c.count - 1)
        case .tests(.unit): return VText.unitScope(p.name)
        case .none:
            let counts = vUnspecCounts(p)
            return counts.isEmpty ? VText.noneNoTests : VText.noneUnspec(counts)
        case .tests(.response):
            let n = p.rows.filter { $0.kind == .response }.count
            let methods = Set(p.rows.compactMap { $0.responseOf?.method }.filter { !$0.isEmpty })
            return methods.count == 1 ? VText.responseScope(n, methods.first!) : VText.responseScopeAny(n)
        case .tests(.appUnit): return VText.appScope(p.name)
        case .tests(.screen): return VText.screenScope
        case .noBranch: return VText.noBranchScope
        case .unmeasured: return VText.unmeasuredScope
        default: return VText.unmeasuredScope
        }
    }
}

/// "iOS 2", "Android 2", "Web 2" joined with VText.dot (platforms with 0 left out).
func vUnspecCounts(_ p: VPart) -> String {
    p.unspecifiedCounts.map { vPlatformName($0.platform) + " \($0.count)" }.joined(separator: VText.dot)
}


// MARK: - history (03 2.5)

struct PagePos {
    let rel: String; let view: DocView; let line: Int; let anchor: String?; var change: VChangeRef? = nil
    var projectId: String? = nil       // the project the page was in (12 2.1: back and forward open nothing of another)
}


/// Set by a scenario whose config has VERIFY.tags (03 10.1); nil otherwise.
nonisolated(unsafe) var vScenarioChange: VChangeRef?
/// how many pages loadVerify has built (VSTALE waits for the next one)
nonisolated(unsafe) var vBuiltCount = 0
/// how many opens of another project's page were refused (12 2.1; the scenario's CHAT foreign line)
nonisolated(unsafe) var vForeignRefused = 0
/// a refusal of another project's tab told in the status bar until the page next moves (12 2.1, 6i)
nonisolated(unsafe) var vForeignNote = false
/// what openPage did with a page of back or forward (03 2.5)
enum PageOpen { case opened, gone, refused }

extension MainController {
    /// The verification page on screen (board or part detail); nil for files, spec pages and the change review.
    var vPage: (CodeDoc, SpecVisual, VerifyPage)? {
        guard let d = code.current, let v = d.visual, let vp = v.verify else { return nil }
        return (d, v, vp)
    }

    func selectedPartId(_ d: CodeDoc) -> String? {
        guard let v = d.visual, let vp = v.verify, let s = v.sel else { return nil }
        return vp.itemPart[s]
    }
    func selectedRowKey(_ d: CodeDoc) -> String? {
        guard let v = d.visual, let vp = v.verify, let s = v.sel else { return nil }
        return vp.itemRow[s]
    }

    func currentPos() -> PagePos? {
        guard let d = code.current, !d.noPath else { return nil }      // a heading or a folder's tab is no page to go to
        guard !untrackedTab(d) else { return nil }                    // an untracked file's message: no page (03 15.3)
        let pid = d.projectId ?? current?.id          // the page's project (12 2.1)
        switch d.view {
        case .file, .diff: return d.rel.isEmpty ? nil : PagePos(rel: d.rel, view: .file, line: caretFileLine(), anchor: nil, projectId: pid)
        case .board: return PagePos(rel: d.rel, view: .board, line: 0, anchor: selectedPartId(d), change: d.vChange, projectId: pid)
        case .part(let id): return PagePos(rel: d.rel, view: .part(id), line: 0, anchor: selectedRowKey(d), change: d.vChange, projectId: pid)
        case .review(let id): return PagePos(rel: "", view: .review(id), line: 0, anchor: reviewAnchor(d), projectId: pid)
        }
    }

    /// I4c (03 2.5): a page of back or forward that is the page on screen as it is: the same project, page and place
    /// (the line, the part or the row chosen, the change). Opening it would change nothing. A diff on screen is not the
    /// same as its file's page (back opens the file)
    func shownAlready(_ pos: PagePos) -> Bool {
        guard let d = code.current, !d.isDiff, let c = currentPos() else { return false }
        return pos.projectId == c.projectId && pos.view == c.view && pos.rel == c.rel && pos.line == c.line
            && pos.anchor == c.anchor && pos.change?.id == c.change?.id
    }

    /// back and forward (03 2.5): opened; gone (a beep: its screen is not in the project now; the caller takes it off);
    /// refused (a guard, as each project has its own history: the page is another project's (12 2.1); the caller keeps it)
    func openPage(_ pos: PagePos) -> PageOpen {
        if pos.projectId != current?.id { refuseForeign(); return .refused }
        switch pos.view {
        // I4h (03 15.4): the file's page as it was recorded, a spec's too (not the board g remembered as the screens' view)
        case .file: openFile(pos.rel, fileLine: pos.line, record: false)
        case .diff: openFile(pos.rel, fileLine: pos.line, record: false)
        case .board:
            guard let p = current, let (app, s) = p.screen(for: pos.rel) else { appBeep(); return .gone }
            openBoard(app: app, screen: s, selectPart: pos.anchor, change: pos.change, record: false)
        case .part(let id):
            guard let p = current, let (app, s) = p.screen(for: pos.rel) else { appBeep(); return .gone }
            openPart(app: app, screen: s, part: id, row: pos.anchor, change: pos.change, record: false)
        case .review(let id): openReview(id, item: pos.anchor, record: false)
        }
        return .opened
    }

    /// 03 2.5: a page opens: the page on screen goes on its own project's back (a tab of another project shown: that
    /// project's), and the current project's forward is cleared
    func recordPage(_ given: PagePos? = nil) {
        guard let pos = given ?? currentPos() else { return }
        pushBack(pos, pos.projectId ?? current?.id ?? "")
        fwdBy[current?.id ?? ""] = nil
    }

    /// 12 2.1: a verification tab of another project (its app is not one of the current project's): nothing opens
    /// from it (a part, a board, a file, a test)
    func foreignTab(_ d: CodeDoc) -> Bool {
        guard let p = current, let app = d.vApp else { return false }
        return !p.apps.contains(where: { $0 === app })
    }
    /// 12 2.1: a tab made for another project: a verification tab of its apps, or a page whose document is its
    func otherProjectTab(_ d: CodeDoc) -> Bool { foreignTab(d) || (d.projectId != nil && d.projectId != current?.id) }
    /// the beep of a refused open of another project's (counted for the scenario's foreign line), and its notice in
    /// the status bar (12 2.1, 6i): the one place both are given; the notice goes when the page next moves
    /// (docChanged, a caret move, selectProject)
    func refuseForeign() {
        vForeignRefused += 1
        appBeep()
        vForeignNote = true
        updateStatus()
    }
}

// MARK: - opening and closing (03 2.4)

extension MainController {
    func boardDoc(_ app: JApp, _ screen: String) -> CodeDoc? {
        code.docs.first { $0.view == .board && $0.vApp === app && ($0.vScreen == screen || $0.vAliases.contains(screen)) }
    }
    func partDoc(_ app: JApp, _ screen: String, _ part: String) -> CodeDoc? {
        code.docs.first { $0.view == .part(part) && $0.vApp === app && ($0.vScreen == screen || $0.vAliases.contains(screen)) }
    }

    private func verifyDoc(_ app: JApp, _ screen: String, view: DocView, title: String, change: VChangeRef?) -> CodeDoc {
        let doc = CodeDoc(rel: app.specPath(screen))
        doc.projectId = current?.id        // its owner: openBoard and openPart open only the current project's apps (12 2.1, 1)
        doc.view = view; doc.vApp = app; doc.vScreen = screen; doc.vAliases = [screen]; doc.vChange = change
        doc.title = title; doc.tag = ""
        let b = DocBuilder(); b.add("", file: 0, kind: LK.msg); b.finish(into: doc)
        doc.special = [false]
        return doc
    }

    func openBoard(app: JApp, screen: String, selectPart: String? = nil, row: String? = nil,
                   change: VChangeRef? = nil, changedOnly: Bool? = nil, record: Bool = true, near: (rel: String, line: Int)? = nil) {
        guard code.current != nil || current != nil else { appBeep(); return }
        if let p = current, !p.apps.contains(where: { $0 === app }) { refuseForeign(); return }     // another project's tab (as g does)
        let t0 = Date()
        if record { recordPage() }
        func apply(_ d: CodeDoc) {
            if let id = selectPart { self.selectPart(id, in: d) }
            else if let n = near, let id = vPartNear(d, n.rel, n.line) { self.selectPart(id, in: d) }   // g on a spec: once the model is there
            if let id = selectPart, let r = row { d.visual?.verify?.pickRow[id] = r }
            if let c = changedOnly, let v = d.visual, let vp = v.verify, vp.changedOnly != c {
                vp.changedOnly = c; v.layout(width: v.laidWidth)
                if d === code.current { code.spec.canvas.needsDisplay = true }
            }
            updateStatus()
        }
        if let d = boardDoc(app, screen) {
            let swapped = change?.id != d.vChange?.id
            if swapped { d.vChange = change }
            code.show(d)
            if swapped { loadVerify(d) { apply($0) } }
            else if d.visual?.verify?.screen == nil { d.vThen.append { apply($0) } }   // still loading or failed: once the next load lands (2.4 2)
            else { apply(d) }
            return
        }
        let doc = verifyDoc(app, screen, view: .board, title: VText.tabBoard((screen as NSString).lastPathComponent), change: change)
        doc.visual = loadingVisual(title: app.displayNames[screen] ?? screen, lead: VText.boardName)
        chain = chainFor(app, screen)
        code.show(doc)
        if vTrace { say("VERIFY open \(doc.pageKey) shown in \(Int(Date().timeIntervalSince(t0) * 1000)) ms") }
        loadVerify(doc) { apply($0) }
    }

    func openPart(app: JApp, screen: String, part: String, name: String? = nil, row: String? = nil,
                  change: VChangeRef? = nil, record: Bool = true) {
        guard code.current != nil || current != nil else { appBeep(); return }
        if let p = current, !p.apps.contains(where: { $0 === app }) { refuseForeign(); return }     // another project's tab (as g does)
        let t0 = Date()
        if record { recordPage() }
        func apply(_ d: CodeDoc) {
            if let r = row { selectRow(r, in: d) }
            updateStatus()
        }
        if let d = partDoc(app, screen, part) {
            let swapped = change?.id != d.vChange?.id
            if swapped { d.vChange = change }
            code.show(d)
            if swapped { loadVerify(d) { apply($0) } }
            else if d.visual?.verify?.screen == nil { d.vThen.append { apply($0) } }   // still loading or failed: once the next load lands (2.4 2)
            else { apply(d) }
            return
        }
        let fromBoard = boardDoc(app, screen)?.visual?.verify?.screen?.parts.first { $0.id == part }?.name
        let shown = name ?? fromBoard
        let doc = verifyDoc(app, screen, view: .part(part), title: VText.tabPart((screen as NSString).lastPathComponent, shown ?? VText.ellipsis), change: change)
        doc.vName = shown
        doc.visual = loadingVisual(title: shown ?? (app.displayNames[screen] ?? screen), lead: shown ?? VText.ellipsis, section: app.displayNames[screen] ?? screen)
        chain = chainFor(app, screen)
        code.show(doc)
        if vTrace { say("VERIFY open \(doc.pageKey) shown in \(Int(Date().timeIntervalSince(t0) * 1000)) ms") }
        loadVerify(doc) { apply($0) }
    }

    /// Select a part of a board tab (opens the fold it is in). A tab not on screen only gets its sel.
    func selectPart(_ id: String, in doc: CodeDoc) {
        guard let v = doc.visual, let vp = v.verify, let i = vp.partItem[id] else { return }
        var opened = false
        // 11 5i: a part the related-only filter leaves out: the filter goes off first
        if vp.hides(i) { vp.relatedOf = nil; vp.shownIds = []; v.layout(width: v.laidWidth); opened = true }
        if v.items[i].rect == .zero, vp.restGroup >= 0 { v.folded.remove(vp.restGroup); v.layout(width: v.laidWidth); opened = true }
        if doc === code.current {
            if opened { code.spec.canvas.needsDisplay = true }
            code.spec.select(i)
        } else { v.sel = i; vp.cleared = false }
        if opened, doc === code.current { updateStatus() }
    }

    func selectRow(_ key: String, in doc: CodeDoc) {
        guard let v = doc.visual, let vp = v.verify, let i = vp.rowItem[key] else { return }
        var opened = false
        if v.items[i].rect == .zero {
            // open only the folds the row is in: its section and its table's "more" fold
            for (b, g) in v.blocks {
                guard case .table(let t) = b, t.rows.contains(where: { $0.item == i }) else { continue }
                if g >= 0 { v.folded.remove(g) }
                if t.group >= 0 { v.folded.remove(t.group) }
            }
            v.layout(width: v.laidWidth); opened = true
        }
        if doc === code.current {
            if opened { code.spec.canvas.needsDisplay = true }
            code.spec.select(i)
        } else { v.sel = i }
    }

    /// The change a board opened from a spec or the screen list gets its tags from (03 2.4).
    func changeForSpec(_ rel: String) -> VChangeRef? {
        if let c = vScenarioChange { return c }
        guard let p = current else { return nil }
        return uncommittedChange(p, rel: rel)
    }

    /// g
    func toggleBoard() {
        let inCode = window.firstResponder === code.text || window.firstResponder === code.spec.canvas
        if !inCode, mode == .screens, let it = nav.selected, it.k == .screen, let app = it.app, let s = it.screen {
            setScreenView("board")
            openBoard(app: app, screen: s, change: changeForSpec(app.specPath(s)))
            setFocus(.code)
            return
        }
        guard let d = code.current, let p = current else { appBeep(); return }
        if let a = d.vApp, !p.apps.contains(where: { $0 === a }) { appBeep(); return }
        switch d.view {
        case .board: setScreenView("spec"); closeBoard(d)
        case .part(let id): openBoard(app: d.vApp!, screen: d.vScreen!, selectPart: id, change: d.vChange)
        case .file:
            if otherProjectTab(d) { refuseForeign(); return }          // 12 2.1: another project's tab opens nothing
            guard d.rel.hasSuffix(".spec.json"), let (app, s) = p.screen(for: d.rel) else { appBeep(); return }
            setScreenView("board")
            openBoard(app: app, screen: s, change: changeForSpec(d.rel), near: (d.rel, caretFileLine()))
        case .review: reviewToggleBoard(d)
        default: appBeep()
        }
    }

    /// The part whose place in `rel` is the last one at or above `line` (g on a spec selects the part at the caret).
    func vPartNear(_ d: CodeDoc, _ rel: String, _ line: Int) -> String? {
        guard let vs = d.visual?.verify?.screen else { return nil }
        return vs.parts.compactMap { part -> (String, Int)? in
            let ls = part.places.filter { $0.rel == rel && $0.line <= line }.map { $0.line }
            return ls.max().map { (part.id, $0) }
        }.max { $0.1 < $1.1 }?.0
    }

    func closeBoard(_ d: CodeDoc) {
        let loc = verifyLocation() ?? (d.rel, 1)
        recordPage()
        openFile(loc.rel, fileLine: loc.line, record: false)
        code.drop(d)
    }
}

// MARK: - loading and rebuilding (03 2.6)

extension MainController {
    /// `then` gets the tab that stays (a page opened by a sub spec's id can move to another tab). Follow-ups wait on
    /// the tab, so a newer load (verifyTick) that drops this one still runs them (2.6).
    func loadVerify(_ doc: CodeDoc, then: ((CodeDoc) -> Void)? = nil) {
        guard let p = current, let app = doc.vApp, let screen = doc.vScreen, p.apps.contains(where: { $0 === app }) else { return }
        if let t = then { doc.vThen.append(t) }
        doc.loadGen += 1
        let gen = doc.loadGen
        let t0 = Date()
        let key = VStore.cacheKey(p, app: app, screen: screen, change: doc.vChange)
        VStore.load(p, app: app, screen: screen, change: doc.vChange) { [weak self] vs in
            guard let self else { return }
            self.navQuiet += 1; defer { self.navQuiet -= 1 }   // I5c (5): a load landing shows a page; not the user's move
            guard self.code.docs.contains(where: { $0 === doc }), doc.loadGen == gen else {
                if vTrace { say("VERIFY dropped \(doc.pageKey)") }
                return
            }
            let modelMs = Int(Date().timeIntervalSince(t0) * 1000)
            let t1 = Date()
            // what carries over from the page on screen
            let old = doc.visual, oldVp = old?.verify
            let selPart = old.flatMap { o in o.sel.flatMap { oldVp?.itemPart[$0] } }
            let selRow = old.flatMap { o in o.sel.flatMap { oldVp?.itemRow[$0] } }
            let offY = old?.offsetY ?? 0, offX = old?.offsetX ?? 0
            let changedOnly = oldVp?.changedOnly ?? false
            let relatedOf = oldVp?.isBoard == true ? oldVp?.relatedOf : nil
            let restOpen = oldVp.map { $0.restGroup >= 0 && !(old!.folded.contains($0.restGroup)) } ?? false
            let pickRow = oldVp?.pickRow ?? [:]
            let panelWas = oldVp?.isBoard == true ? oldVp?.panelPart : nil
            // 11 5n: board.freeLook held on the page built again, and its last part
            let freeLookWas = oldVp?.isBoard == true && oldVp?.freeLook == true && self.freeLookPage === oldVp
            let peekWas = freeLookWas ? oldVp?.peekPart : nil, peekedWas = freeLookWas && oldVp?.peekedOnce == true
            let foldedTitles = old.map { o in Set(o.items.enumerated().filter { $0.element.kind == "section" && $0.element.toggles >= 0 && o.folded.contains($0.element.toggles) }.map { $0.element.title }) } ?? []
            let openMore = old.map { o in Set(o.items.filter { $0.kind == "fold" && $0.toggles >= 0 && !o.folded.contains($0.toggles) }.map { $0.section }) } ?? []
            var target = doc
            let v: SpecVisual
            var partName: String?
            // 02 8.4.1: git failed while the model was made (or instead of it): the page says so and waits to read again
            let gitFailed = vs?.gitFailure ?? key.flatMap { k in vs == nil ? VStore.retries[k]?.text : nil }
            if let vs {
                switch doc.view {
                case .part(let id):
                    if let part = vs.parts.first(where: { $0.id == id }) { v = self.buildPartVisual(vs, id); partName = part.name }
                    else {
                        v = self.failedVisual(title: doc.vName ?? (app.displayNames[screen] ?? screen), text: gitFailed.map { VText.partGoneGit($0) } ?? VText.partGone(doc.vName ?? id), lead: doc.vName ?? id, section: app.displayNames[screen] ?? screen)
                        if gitFailed != nil { v.verify?.retryKey = key } else { v.verify?.goneFrom = vs }
                    }
                default: v = self.buildBoardVisual(vs)
                }
                // opened with a sub spec's id: the model moved to the parent
                if vs.specRel != doc.rel {
                    let other = doc.view == .board ? self.boardDoc(app, vs.screen) : (self.partIdOf(doc).flatMap { self.partDoc(app, vs.screen, $0) })
                    if let o = other, o !== doc {
                        // switch only when this tab is on screen; the selection goes to the tab that stays (2.6 6)
                        if self.code.current === doc { self.code.show(o) }
                        let pending = doc.vThen; doc.vThen = []
                        self.code.drop(doc)
                        for f in pending { f(o) }
                        return
                    }
                    let n = CodeDoc(rel: vs.specRel)
                    n.view = doc.view; n.vApp = doc.vApp; n.vChange = doc.vChange; n.vName = doc.vName; n.loadGen = doc.loadGen
                    n.projectId = doc.projectId
                    // later-d D3: the tab names the screen it shows (the parent), not the sub spec it was opened by
                    n.title = doc.view == .board ? VText.tabBoard((vs.screen as NSString).lastPathComponent) : doc.title; n.tag = doc.tag
                    let b = DocBuilder(); b.add("", file: 0, kind: LK.msg); b.finish(into: n); n.special = [false]
                    n.vScreen = vs.screen; n.vAliases = doc.vAliases.union([vs.screen])
                    n.visual = doc.visual
                    n.vThen = doc.vThen; doc.vThen = []
                    self.code.replace(doc, with: n)
                    target = n
                } else {
                    doc.vScreen = vs.screen; doc.vAliases.insert(vs.screen)
                }
            } else {
                let lost = VStore.lostCheckout(doc.vChange)          // 02 9: a checkout folder with no .git (one stat)
                v = doc.view == .board
                    ? self.failedVisual(title: app.displayNames[screen] ?? screen, text: VText.failedText(board: true, lost: lost, gitFailed: gitFailed, rel: doc.rel), lead: VText.boardName)
                    : self.failedVisual(title: doc.vName ?? (app.displayNames[screen] ?? screen), text: VText.failedText(board: false, lost: lost, gitFailed: gitFailed, rel: doc.rel), lead: doc.vName ?? VText.ellipsis, section: app.displayNames[screen] ?? screen)
                if gitFailed != nil && lost == nil { v.verify?.retryKey = key }
            }
            if let name = partName, target.vName != name {
                target.vName = name
                target.title = VText.tabPart(((target.vScreen ?? screen) as NSString).lastPathComponent, name)
                self.code.refreshTabs()
            }
            // carry over
            var revealSel = false                 // 11 5i: a selection moved to the related-only filter's part is shown
            if let vp = v.verify {
                vp.changedOnly = changedOnly
                vp.pickRow = pickRow
                if restOpen, vp.restGroup >= 0 { v.folded.remove(vp.restGroup); v.layoutStale = true }
                if changedOnly { v.layoutStale = true }      // laid out at 1100 without these: lay out again (5g.10)
                for (i, it) in v.items.enumerated() where it.kind == "section" && it.toggles >= 0 {
                    if foldedTitles.contains(it.title) { v.folded.insert(it.toggles) } else if old?.verify != nil && oldVp?.isPart == true { v.folded.remove(it.toggles) }
                    _ = i
                }
                for it in v.items where it.kind == "fold" && it.toggles >= 0 && openMore.contains(it.section) { v.folded.remove(it.toggles) }
                if let id = selPart, let i = vp.partItem[id] { v.sel = i }
                if let k = selRow, let i = vp.rowItem[k] { v.sel = i }
                // 11 5h.5: a board built again keeps its selection cleared, and what to take back
                // (the cleared state is not carried to a failed page nor from one; lastPick is carried over as before)
                if let o = oldVp, o.isBoard, vp.isBoard { vp.cleared = o.cleared && old?.sel == nil; if vp.cleared { v.sel = nil } }
                vp.lastPick = oldVp?.lastPick
                // 11 5i: the related-only filter, while its part is still in the model; the parts shown are found again
                // in the new model, and a selection they leave out goes to that part (none stays none): a carried one,
                // or, with nothing carried, the first part the board opens with
                if let r = relatedOf, vp.isBoard, let p = vp.part(r) {
                    vp.relatedOf = r
                    vp.shownIds = vp.relatedIds(p).union([r])
                    v.layoutStale = true                  // laid out at 1100 without it: lay out again (5g.10)
                    if let s = v.sel, vp.hides(s) {
                        v.sel = vp.partItem[r]; revealSel = true
                        // a method without a contract: its group opens, as selectPart opens it (no rect when closed)
                        if p.isRest, vp.restGroup >= 0 { v.folded.remove(vp.restGroup) }
                    }
                }
            }
            v.offsetY = offY; v.offsetX = offX
            target.visual = v
            if self.code.current === target {
                self.code.spec.show(v)
                self.code.spec.canvas.setOffset(min(self.code.spec.canvas.maxOffset, offY))
                if let s = v.sel { self.code.spec.select(s, reveal: revealSel) }
            }
            // 11 5k: built again, the right pane keeps its part when it is still there and shown (and is not the selection).
            // A part of the group of methods without a contract is shown when the group is open while the layout waits
            // (the divider is dragged: its rect stays .zero); a part the layout or the related-only filter left out is not
            if self.code.current === target, let vp = v.verify, vp.isBoard, let id = panelWas, let i = vp.partItem[id], i != v.sel,
               (v.items[i].rect != .zero || (vp.part(id)?.isRest == true && v.layoutStale && vp.restGroup >= 0 && !v.folded.contains(vp.restGroup)))
               && !vp.hides(i) {
                vp.panelPart = id
                self.code.spec.partSide.invalidate(); self.code.spec.canvas.needsDisplay = true
                self.caretChanged()
            }
            // 11 5n: built again while board.freeLook is held: it goes on, with its last part while that is still shown,
            // then the part under the pointer. Not on the page any more (another tab): it ended there
            if freeLookWas {
                if self.code.current === target, let vp = v.verify, vp.isBoard {
                    vp.freeLook = true; vp.peekedOnce = peekedWas; self.freeLookPage = vp
                    if let id = peekWas, let i = vp.partItem[id], v.items[i].rect != .zero, !vp.hides(i) { vp.peekPart = id }
                    self.code.spec.partSide.invalidate(); self.code.spec.canvas.needsDisplay = true
                    self.verifyFreeLookPointer()
                    if vp.peekPart != nil { self.caretChanged() }
                } else { self.verifyFreeLookStop(back: false) }
            }
            self.updateStatus()
            self.code.updateCrumb()
            if vTrace, let vs {
                let kindName = target.view == .board ? "board" : "part"
                let rows = vs.parts.reduce(0) { $0 + $1.rows.count }, uns = vs.parts.reduce(0) { $0 + $1.unspecified.count }
                vBuiltCount += 1
                say("VERIFY built \(kindName) \(vs.screen) parts=\(vs.parts.count) rows=\(rows) unspecified=\(uns) items=\(v.items.count) in \(Int(Date().timeIntervalSince(t1) * 1000)) ms (model \(modelMs) ms)")
                say("VERIFY model \(vs.screen) build=\(vs.work.ms) ms specs=\(vs.work.specs) hashed=\(vs.work.hashed) scanned=\(vs.work.scanned) decoded=\(vs.work.decoded) \(vs.steps)")
            }
            let pending = target.vThen; target.vThen = []
            for f in pending { f(target) }
        }
    }

    func partIdOf(_ d: CodeDoc) -> String? { if case .part(let id) = d.view { return id }; return nil }

    /// Re-read the page on screen when its inputs changed (frontmost only; 03 2.6).
    func verifyTick() {
        guard frontmost, let d = code.current, d.view == .board || partIdOf(d) != nil,
              let app = d.vApp, current?.apps.contains(where: { $0 === app }) == true, let vp = d.visual?.verify else { return }
        // a failed page (2.6), the first of these that applies:
        // (a) it failed because git did: it waits for its key's wait (02 8.4.1)
        // (b) its part is missing from a model made with no git failure: isStale is asked of the model the store keeps
        //     for that key (the page's own when none is kept); the page is read again when that model is stale or is
        //     another instance than the page's, and only while the tab still shows the page made from it
        // (c) no model could be made: read again every time (there is no model to ask about)
        if case .failed = vp.kind {
            if let k = vp.retryKey {                                   // (a)
                if VStore.retryDue(k) { loadVerify(d) }
                return
            }
            if let m = vp.goneFrom {                                   // (b)
                let ask = VStore.models[m.cacheKey] ?? m
                VStore.isStale(ask) { [weak self] stale in
                    if (stale || ask !== m), d.visual?.verify?.goneFrom === m { self?.loadVerify(d) }
                }
                return
            }
            loadVerify(d); return                                      // (c)
        }
        guard let vs = vp.screen else { return }
        // read again only while the tab still shows this model (an answer that comes after a newer build is dropped)
        VStore.isStale(vs) { [weak self] stale in if stale, d.visual?.verify?.screen === vs { self?.loadVerify(d) } }
    }
}

// MARK: - status, rail, location, copy (03 2.7-2.9)

extension MainController {
    func verifyStatus(_ d: CodeDoc) -> NSAttributedString {
        let s = NSMutableAttributedString()
        if case .review = d.view {
            if let r = reviewStatus(d) { s.append(r) }
            // 11 5m: attention.next's line, when it opened this change from the left list
            if let h = hoverHint ?? attnText, !h.isEmpty { s.add("  ·  ", Pal.comment, Fonts.ui); s.add(h, Pal.binding, Fonts.uiMono) }
            return s
        }
        s.add(d.rel, Pal.fg, Fonts.uiMono)
        s.add("  ·  ", Pal.comment, Fonts.ui)
        if d.view == .board {
            s.add(VText.boardName, Pal.mMod, Fonts.uiBold); s.add(VText.boardKeys, Pal.comment, Fonts.ui)
        } else {
            s.add(VText.partName, Pal.mMod, Fonts.uiBold); s.add(VText.partKeys, Pal.comment, Fonts.ui)
        }
        if let vp = d.visual?.verify {
            if case .loading = vp.kind { s.add("  ·  " + VText.loading, Pal.comment, Fonts.ui) }
            if vp.isBoard && vp.changedOnly { s.add("  ·  " + VText.changedOnlyOn, Pal.comment, Fonts.ui) }
            if vp.isBoard, vp.relatedOf != nil, let vs = vp.screen {
                s.add("  ·  " + VText.relatedOnlyOn(vs.parts.count, vs.parts.filter { vp.shownIds.contains($0.id) }.count), Pal.comment, Fonts.ui)
            }
            if vp.isBoard && boardMap != nil { s.add("  ·  " + VText.boardMapOn, Pal.comment, Fonts.ui) }
            if vp.isBoard && vp.freeLook, let t = VText.freeLookOn { s.add("  ·  " + t, Pal.comment, Fonts.ui) }   // 11 5n
        }
        if let h = hoverHint ?? attnText ?? bindingHint, !h.isEmpty { s.add("  ·  ", Pal.comment, Fonts.ui); s.add(h, Pal.binding, Fonts.uiMono) }
        return s
    }

    func verifyRail(_ d: CodeDoc) {
        if case .review = d.view { reviewRail(d); return }
        guard let app = d.vApp, let screen = d.vScreen, current?.apps.contains(where: { $0 === app }) == true else {
            rail.show(title: "—", items: []); return
        }
        let c = chainFor(app, screen)
        rail.show(title: chainTitle(c), items: [chainHead(c)] + chainItems(c, current: d.rel, rows: rail.fileRows(reserved: 9 * 20 + 74)), select: d.rel)
    }

    /// Where e, y and closing the board go (03 2.9).
    func verifyLocation() -> (rel: String, line: Int)? {
        guard let (d, v, vp) = vPage else { return nil }
        guard let s = vp.panelItem(v) else { return (d.rel, 1) }            // 11 5k: the right pane's part first
        let it = v.items[s]
        if case .file(let rel, let line)? = it.target, ["vunspec", "vmutant", "vnoise"].contains(it.kind) { return (rel, line) }
        if let key = vp.itemRow[s], let part = vp.partOf(d), let r = part.rows.first(where: { $0.key == key }) ?? part.elsewhere.first(where: { $0.key == key }) {
            return (r.specRel, max(1, r.specLine))
        }
        if it.kind == "part", let id = vp.itemPart[s], let part = vp.part(id) {
            if let l = part.places.first { return (l.rel, l.line) }
            return (d.rel, 1)
        }
        return (d.rel, max(1, it.line))
    }

    /// The pasteboard; scenarios never write to the person's pasteboard.
    func vCopy(_ s: String) {
        if opts.scenario != nil { say("VERIFY pasteboard '\(s)'"); return }
        let pb = NSPasteboard.general; pb.clearContents(); pb.setString(s, forType: .string)
    }
}

extension VerifyPage {
    /// The part a part-detail page shows.
    func partOf(_ d: CodeDoc) -> VPart? {
        if case .part(let id) = kind { return part(id) }
        if case .part(let id) = d.view { return part(id) }
        return nil
    }
}

// MARK: - pages that replace the whole page (03 8.1)

extension MainController {
    /// `section`: the crumb's first part, the screen's name (2.7); the page's heading is `title`.
    func plainVisual(_ kind: VerifyPage.Kind, title: String, text: String, lead: String, rel: String, section: String? = nil) -> SpecVisual {
        let v = SpecVisual(rel: rel, isComponent: false)
        let vp = VerifyPage(kind)
        v.verify = vp
        let t = v.add(1, "vtitle", title, title)
        let x = v.add(1, "vtext", lead, section ?? title, detail: sa(text, SF.body, Pal.fg))
        v.blocks = [(.title(t, sa(title, SF.title, Pal.fg), [], nil), -1), (.prose(x, sa(text, SF.body, Pal.vInk2), false, 0), -1)]
        // the crumb comes from the text item alone (2.7): with the title item it would read "<title> › <title>"
        v.crumbLead = []
        v.sel = x
        return v
    }
    func loadingVisual(title: String, lead: String, section: String? = nil) -> SpecVisual {
        let v = plainVisual(.loading, title: title, text: VText.loading, lead: VText.loading, rel: code.current?.rel ?? "", section: section)
        v.items[1].title = VText.loading
        return v
    }
    func failedVisual(title: String, text: String, lead: String, section: String? = nil) -> SpecVisual {
        plainVisual(.failed(text), title: title, text: text, lead: lead, rel: code.current?.rel ?? "", section: section)
    }
}

// MARK: - the board (03 5.1-5.5)

/// The first sentence of a person's text, one line (no new words are made).
func vHeadline(_ label: String) -> String {
    let one = oneLine(label, max: 60)
    if let r = one.range(of: "\u{3002}"), r.lowerBound > one.startIndex { return String(one[..<r.lowerBound]) }
    return one
}

extension VPart {
    var isRest: Bool {
        guard kind == .method else { return false }
        switch verify { case .noBranch, .unmeasured: return true; default: return false }
    }
    var hasMarks: Bool { if case .tests = verify { return true }; return false }
}

extension MainController {
    func buildBoardVisual(_ vs: VScreen) -> SpecVisual {
        let v = SpecVisual(rel: vs.specRel, isComponent: false)
        let vp = VerifyPage(.board)
        vp.screen = vs
        v.verify = vp
        v.blocks = [(.board, -1)]
        v.crumbLead = [vs.title, VText.boardName]
        for part in vs.parts {
            let section = part.column == 5 ? VText.appWide : VText.colTitles[min(part.column, 4)]
            let i = v.add(part.places.first?.line ?? 1, "part", part.name, section, detail: partDetailText(vs, part), target: part.fallback)
            v.items[i].boxed = true
            v.items[i].col = part.column
            vp.partItem[part.id] = i; vp.itemPart[i] = part.id
        }
        let rest = vs.parts.filter { $0.isRest }
        if !rest.isEmpty {
            let g = v.group(folded: true)
            vp.restGroup = g
            let d = NSMutableAttributedString(attributedString: sa(restSummary(rest, open: false), SF.body, Pal.fg))
            for r in rest { d.append(sa("\n" + r.name + "  " + (r.verify.isNoBranch ? VText.noBranch : VText.unmeasured), SF.monoSmall, Pal.vInk2)) }
            let i = v.add(rest[0].places.first?.line ?? 1, "vgroup", VText.restGroup, VText.colTitles[1], detail: d)
            v.items[i].boxed = true; v.items[i].col = 1; v.items[i].toggles = g
            vp.restItem = i
        }
        for e in vs.edges {
            guard let a = vp.partItem[e.from], let b = vp.partItem[e.to] else { continue }
            v.items[a].next.append(b); v.items[b].prev.append(a)
        }
        // the first selection (5.7): a part that needs a look, else the first ViewModel part, else the first part
        // the order is the laid-out one (per column, top to bottom), so lay the page out once first
        v.layout(width: 1100)
        func top(_ p: VPart) -> CGFloat { vp.partItem[p.id].map { v.items[$0].rect }.flatMap { $0 == .zero ? nil : $0.minY } ?? .infinity }
        let ordered = vs.parts.enumerated().sorted { a, b in
            if a.element.column != b.element.column { return a.element.column < b.element.column }
            let ta = top(a.element), tb = top(b.element)
            return ta != tb ? ta < tb : a.offset < b.offset
        }.map { $0.element }
        let need = ordered.first { p in
            if case .none = p.verify { return true }
            if !p.unspecified.isEmpty { return true }
            return p.rows.contains { $0.state == .broken || $0.state == .ineffective || $0.state == .unmeasured }
        }
        let pick = need ?? ordered.first { $0.column == 1 && !$0.isRest } ?? ordered.first
        // 11 5h.6: one switch: a board opened anew starts with its first part (opensSelected) or with none
        if let pick, !pick.isRest { vp.firstPick = pick.id }
        if !VerifyPage.opensSelected { vp.cleared = true } else if let id = vp.firstPick, let i = vp.partItem[id] { v.sel = i }
        return v
    }

    func restSummary(_ rest: [VPart], open: Bool) -> String {
        VText.restLine(open: open, rest.count, noBranch: rest.filter { $0.verify.isNoBranch }.count, unmeasured: rest.filter { !$0.verify.isNoBranch }.count)
    }
}

extension VPart.Verify {
    var isNoBranch: Bool { if case .noBranch = self { return true }; return false }
}

/// A box's size and how its text is cut (5.4).
struct VBoxPlan { var upper: CGFloat; var lower: CGFloat; var height: CGFloat { upper + lower } }

/// 11 5g.10: what layoutBoard measures for one colW (kept by the page)
struct VBoardMeasure {
    var normal: [String: VBoxPlan] = [:], dense: [String: VBoxPlan] = [:]
    var labelW: [Int: CGFloat] = [:]      // by the index in vs.edges
    var titleW: CGFloat = 0
}

extension SpecVisual {
    func layoutBoard(width: CGFloat, y y0: CGFloat) -> CGFloat {
        guard let vp = verify, let vs = vp.screen else { return y0 }
        vp.truncated = 0
        vp.markRows = []; vp.badges = []
        let x: CGFloat = 16, hw = max(360, width - 32)
        var y: CGFloat = 20
        // 1-2: the title, the count and the button
        let title = sa(vs.title, SF.title, Pal.fg, sTightPara)
        let count = sa(VText.partCount(vs.parts.count, none: vs.noneCount), SF.body, Pal.vInk2, sTightPara)
        let btnLabel = attr(VText.changedOnlyButton, Pal.fg, SF.body)
        let keyLabel = VText.changedOnlyKey.map { attr($0, Pal.lineNo, Fonts.uiMono) }
        let btnW = 12 + ceil(btnLabel.size().width) + (keyLabel.map { 6 + ceil($0.size().width) } ?? 0) + 12
        // 11 5i: the related-only button, 8 pt left of the changed-only one
        let relLabel = attr(VText.relatedOnlyButton, Pal.fg, SF.body)
        let relKey = VText.relatedOnlyKey.map { attr($0, Pal.lineNo, Fonts.uiMono) }
        let relW = 12 + ceil(relLabel.size().width) + (relKey.map { 6 + ceil($0.size().width) } ?? 0) + 12
        // the title's width: what the buttons leave, 40 pt at least; below that, one line cut at its end with "…"
        let titleRoom = hw - btnW - 8 - relW - 12, tw = max(40, titleRoom)
        let cut = titleRoom < 40
        let shownTitle = cut ? sa(vs.title, SF.title, Pal.fg, sPara(1.5, mode: .byTruncatingTail)) : title
        let ts = cut ? NSSize(width: min(tw, textSize(title, 1e6).width), height: textSize(sa("M", SF.title, Pal.fg, sTightPara), 1e6).height)
                     : textSize(title, tw)
        let cs = textSize(count, hw)
        let countOnNext = ts.width + 12 + cs.width + 12 + relW + 8 + btnW > hw
        addText(shownTitle, NSRect(x: x, y: y, width: tw, height: ts.height))
        if countOnNext { addText(count, NSRect(x: x, y: y + ts.height + 2, width: hw, height: cs.height)) }
        else { addText(count, NSRect(x: x + ts.width + 12, y: y + ts.height - cs.height - 4 + 4, width: cs.width + 2, height: cs.height)) }
        let anyTag = vs.parts.contains { $0.tag != nil && (vp.relatedOf == nil || vp.shownIds.contains($0.id)) }   // 11 5i (E12)
        let br = NSRect(x: x + hw - btnW, y: y, width: btnW, height: 26)
        vp.toggleRect = br
        let on = vp.changedOnly
        // faded only while off: on, it keeps the on colours (it is on, and a press turns it off; 11 5i E12)
        let faded = !anyTag && !on
        let fillC: NSColor = on ? Pal.fg : Pal.bg
        let lineC: NSColor = faded ? Pal.vFadeLine : Pal.fg
        let textC: NSColor = faded ? Pal.vInk3 : (on ? Pal.bg : Pal.fg)
        let keyC: NSColor = faded ? Pal.vFadeLine : (on ? Pal.bg.withAlphaComponent(0.7) : Pal.lineNo)
        addFill(br, fillC, radius: 6)
        addStroke(br.insetBy(dx: 0.75, dy: 0.75), lineC, radius: 6, width: 1.5)
        let bl = attr(VText.changedOnlyButton, textC, SF.body), kl = VText.changedOnlyKey.map { attr($0, keyC, Fonts.uiMono) }
        let bls = bl.size()
        addText(bl, NSRect(x: br.minX + 12, y: br.minY + (26 - bls.height) / 2, width: ceil(bls.width) + 2, height: bls.height))
        if let kl { addText(kl, NSRect(x: br.minX + 12 + ceil(bls.width) + 6, y: br.minY + (26 - kl.size().height) / 2, width: ceil(kl.size().width) + 2, height: kl.size().height)) }
        // the changed-only button's colours when it has tags; never greyed (whether it can be pressed depends on the
        // selection, which never lays the page out again)
        let rr = NSRect(x: br.minX - 8 - relW, y: y, width: relW, height: 26)
        vp.relatedRect = rr
        let rOn = vp.relatedOf != nil
        let rFill: NSColor = rOn ? Pal.fg : Pal.bg
        addFill(rr, rFill, radius: 6)
        // VDUMP buttons: what the colours drawn say (not the flags), so a colour put back wrong shows in the dump
        vp.buttonsLook = "changed=\(lineC === Pal.vFadeLine ? "faded" : fillC === Pal.fg ? "on" : "off") related=\(rFill === Pal.fg ? "on" : "off")"
        addStroke(rr.insetBy(dx: 0.75, dy: 0.75), Pal.fg, radius: 6, width: 1.5)
        let rl = attr(VText.relatedOnlyButton, rOn ? Pal.bg : Pal.fg, SF.body)
        let rk = VText.relatedOnlyKey.map { attr($0, rOn ? Pal.bg.withAlphaComponent(0.7) : Pal.lineNo, Fonts.uiMono) }
        let rls = rl.size()
        addText(rl, NSRect(x: rr.minX + 12, y: rr.minY + (26 - rls.height) / 2, width: ceil(rls.width) + 2, height: rls.height))
        if let rk { addText(rk, NSRect(x: rr.minX + 12 + ceil(rls.width) + 6, y: rr.minY + (26 - rk.size().height) / 2, width: ceil(rk.size().width) + 2, height: rk.size().height)) }
        y += max(ts.height, 26) + 8
        if countOnNext { y += cs.height + 2 }
        // 4: the totals
        let c = vs.counts()
        let lead = sa(VText.totalsLead(c.total), SF.body, Pal.vInk2, sTightPara)
        let ls = textSize(lead, hw)
        addText(lead, NSRect(x: x, y: y, width: ls.width + 2, height: ls.height))
        var cx = x + ls.width + 10, cy = y
        // 11 5e 4: by tier, the heaviest first; a tier at 0 is pale
        let stale = vStaleCount(vs)
        vp.tierTotals = VTier.allCases.map { t in t.states.reduce(0) { $0 + c.byState[Int($1.rawValue)] } + (t == .check ? stale : 0) }
        vp.tierTotals.append(c.byState[Int(VState.excluded.rawValue)])
        for k in 0..<5 {
            let n = vp.tierTotals[k]
            let tier = k < 4 ? VTier(rawValue: k) : nil
            var s = (tier?.name ?? VText.excludedName) + " \(n)"
            if n > 0, let tier, tier == .now || tier == .check {
                var inner = tier.states.compactMap { st -> String? in let m = c.byState[Int(st.rawValue)]; return m > 0 ? "\(VText.stateNames[Int(st.rawValue)]) \(m)" : nil }
                if tier == .check && stale > 0 { inner.append("\(VText.staleWord) \(stale)") }
                s += "（" + inner.joined(separator: "、") + "）"
            }
            let t = attr(s, n == 0 ? Pal.comment : Pal.fg, SF.body)
            let w = 10 + 6 + ceil(t.size().width)
            if cx + w > x + hw { cx = x; cy += 20 }
            let mr = NSRect(x: cx, y: cy + 4, width: 10, height: 10)
            switch tier {
            case .now?: addMark(.alert, mr)
            case .check?: addFill(mr, Pal.vActCheck, radius: 2)
            case .unmeasured?: addMark(.hollow, mr)
            case .verified?: addMark(.solid, mr)
            case nil: addMark(.hatch, mr)
            }
            addText(t, NSRect(x: cx + 16, y: cy, width: ceil(t.size().width) + 2, height: 18))
            cx += w + 18
        }
        y = cy + 20 + 4
        // 5: the description
        let pnames = vs.platforms.map { vPlatformName($0) }
        let intro = sa(VText.boardIntro + VText.platformSentence(pnames), SF.body, Pal.vInk2)
        let isz = textSize(intro, hw)
        addText(intro, NSRect(x: x, y: y, width: hw, height: isz.height))
        y += isz.height + 4
        // 6: the change, the records, the notices
        if let cl = vs.changeLabel {
            let a = sa(VText.changeLine(cl), SF.small, Pal.vInk2)
            let h = textSize(a, hw).height
            addText(a, NSRect(x: x, y: y, width: hw, height: h)); y += h + 4
        }
        y = layoutRecordRow(vs, x: x, hw: hw, y: y) + 4
        for (warn, text) in vNotices(vs) {
            let a = sa(text, SF.small, Pal.fg)
            let h = textSize(a, hw - 16).height
            addFill(NSRect(x: x, y: y, width: hw, height: h + 8), Pal.bgGen, radius: 3)
            addFill(NSRect(x: x, y: y, width: 2.5, height: h + 8), warn ? Pal.vOrange : Pal.vGrey)
            addText(a, NSRect(x: x + 12, y: y + 4, width: hw - 16, height: h))
            y += h + 8 + 4
        }
        // partItem, measured and the dump's byId stay keyed by String: addPart never takes an id twice, so no two
        // parts' ids are canonically equal there. Only what goes to or comes from the placement is compared as CP.
        // 7 and 5.3: the columns (11 5g.5; R = 2 when an API part calls an app-wide part)
        let colOfCP = Dictionary(vs.parts.map { (CP($0.id), $0.column) }, uniquingKeysWith: { a, _ in a })
        func colOf(_ id: String) -> Int? { colOfCP[CP(id)] }        // ids by code points, as the placement compares them
        // 11 5i: the related-only filter: the parts of shownIds and the lines with both ends among them
        let only = vp.relatedOf != nil
        func shown(_ id: String) -> Bool { !only || vp.shownIds.contains(id) }
        let parts = vs.parts.filter { shown($0.id) }
        let rail = vs.edges.contains { shown($0.from) && shown($0.to) && colOf($0.from) == 4 && colOf($0.to) == 5 } ? 2 : 0
        let geo = boardGeometry(page: Int(floor(width)), rail: rail)
        y += 16
        vp.colHeadY = y
        let colW = CGFloat(geo.colW)
        vp.colW = colW; vp.gap = CGFloat(geo.gap)
        vp.boardW = CGFloat(geo.boardW)
        vp.colX = geo.X.map { CGFloat($0) }
        vp.colHead = []
        var headH: CGFloat = 0
        for (i, t) in VText.colTitles.enumerated() {
            let a = sa(t, SF.smallBold, VTint(column: i).band, sTightPara)      // wraps; the draw cuts the last line (4.8); 11 4 (c)
            let h = min(textSize(a, colW).height, linesH(a, 2))
            headH = max(headH, h)
            vp.colHead.append(a)
            addText(a, NSRect(x: vp.colX[i], y: y, width: colW, height: h))
        }
        vp.colHeadH = headH
        // 11 5a: a 26 pt strip between the column names and the figure for the zoom buttons (right-aligned)
        vp.figY = y + headH + 8 + VZoom.strip
        let top = y + headH + 20 + VZoom.strip
        vp.top = top; vp.bandRect = .zero; vp.bandParts = 0
        vp.laidEdges = [[CGPoint]?](repeating: nil, count: vs.edges.count)
        vp.placedNow = false; vp.placeMs = 0
        let rest = parts.filter { $0.isRest }
        let restOpen = vp.restGroup >= 0 && !folded.contains(vp.restGroup)
        // 5.5 2: the sizes, normal and dense, measured once per colW (11 5g.10)
        let m = vp.measured[colW] ?? measureBoard(vs, colW: colW)
        vp.measured[colW] = m
        // 5.5 3: the input; lines outside the preconditions are not given (and not drawn)
        var given: [Int] = []
        var seen = Set<[CP]>()
        for (k, e) in vs.edges.enumerated() {
            guard shown(e.from), shown(e.to), let cf = colOf(e.from), let ct = colOf(e.to), !cpEq(e.from, e.to) else { continue }
            let ok = (cf == 0 && ct == 1) || ((1...3).contains(cf) && ct >= cf && ct <= 4) || (cf == 4 && ct == 5)
            let labelOk = ct == 5 || (e.label ?? "").isEmpty        // a label stands only on a line into the band
            guard ok, labelOk, seen.insert([CP(e.from), CP(e.to)]).inserted else { continue }
            given.append(k)
        }
        let input = BoardInput(name: only ? vs.screen + "#related:" + vp.relatedOf! : vs.screen, page: Int(floor(width)),
            open: restOpen && !rest.isEmpty, titleW: Double(m.titleW),
            parts: parts.map { p in
                p.isRest ? BoardInput.Part(id: p.id, col: p.column, rest: true)
                         : BoardInput.Part(id: p.id, col: p.column, h: [Double(m.normal[p.id]!.height), Double(m.dense[p.id]!.height)])
            },
            edges: given.map { k in
                let e = vs.edges[k]
                guard colOf(e.to) == 5, let l = e.label, !l.isEmpty else { return BoardInput.Edge(from: e.from, to: e.to) }
                return BoardInput.Edge(from: e.from, to: e.to, label: l, labelW: Double(m.labelW[k] ?? 0))
            })
        // 5.5 4: the placement: the page's own last one when the input is the same (zoom, selection, the changed-only
        // filter never place again), else the app's remembered ones, else placed now
        let mine = vp.placeInput.flatMap { pi in vp.placeLayout.flatMap { pl in BoardPlacementCache.sameInput(pi, input) ? pl : nil } }
        vp.placeInput = input; vp.placeLayout = nil
        let L: BoardLayout
        let t0 = DispatchTime.now().uptimeNanoseconds
        do {
            if let mine {
                L = BoardPlacementCache.rebase(mine, to: input)
                BoardPlacementCache.shared.touch(input)
            } else {
                let (got, now) = try BoardPlacementCache.shared.layout(for: input)
                L = got
                vp.placedNow = now
                if now { vp.placeMs = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6 }
            }
        } catch {
            // a refused input is never remembered: placeBoard ran (10.3 placed=1)
            vp.placedNow = true; vp.placeMs = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6
            vp.dense = false
            let why = (error as? BoardPlacementError)?.reason ?? "placement"
            if vTrace { say("VERIFY board placement failed: \(why)") }
            for p in vs.parts { if let i = vp.partItem[p.id] { items[i].rect = .zero } }
            if let gi = items.indices.first(where: { items[$0].kind == "vgroup" }) { items[gi].rect = .zero }
            let a = sa(VText.boardNotPlaced, SF.body, Pal.vInk3)
            let h = textSize(a, hw).height
            addText(a, NSRect(x: 16, y: top, width: hw, height: h))
            return top + h + 28
        }
        vp.placeLayout = L
        vp.dense = L.dense
        let dense = L.dense
        let iw = colW - 20
        var boxOf: [CP: NSRect] = [:]
        for b in L.boxes { boxOf[CP(b.id)] = NSRect(x: b.x, y: Double(top) + b.y, width: b.w, height: b.h) }
        // 5.5 6 and 7 (a): the app-wide band first (its fill would hide the lines sunk under the boxes)
        let band = parts.filter { $0.column == 5 }
        if let bd = L.band {
            let bandRect = NSRect(x: 8, y: Double(top) + bd.y, width: Double(vp.boardW) - 16, height: bd.h)
            vp.bandRect = bandRect; vp.bandParts = band.count
            addFill(bandRect, Pal.bgGen, radius: 14)
            addStroke(bandRect, Pal.vFadeLine, radius: 14, width: 1, dashed: true)
            let bt = sa(VText.bandTitle, SF.smallBold, Pal.vInk3)
            addText(bt, NSRect(x: 20, y: bandRect.minY + 12, width: vp.boardW - 40, height: textSize(bt, vp.boardW - 40).height))
        }
        let mark = prims.count
        // (c) the boxes, the group and its rows, the band's labels (the parts the filter leaves out keep rect .zero)
        for p in parts {
            guard let i = vp.partItem[p.id] else { continue }
            if p.isRest && !restOpen { items[i].rect = .zero; continue }
            guard let r = boxOf[CP(p.id)] else { items[i].rect = .zero; continue }
            items[i].rect = r
            if p.isRest { drawRestRow(p, r, item: i); continue }
            let pl = dense ? m.dense[p.id]! : m.normal[p.id]!
            drawPartBox(p, vs, r, plan: pl, item: i, iw: iw, dense: dense)
        }
        if !rest.isEmpty, let groupRect = boxOf[CP("c1_rest")], let gi = items.indices.first(where: { items[$0].kind == "vgroup" }) {
            items[gi].rect = groupRect
            addPBox(groupRect, top: groupRect.height, style: .plain, dashed: true, item: gi)
            let a = sa(restSummaryText(rest, open: restOpen), SF.small, Pal.vInk2, sPara(1.5, mode: .byTruncatingTail))
            addText(a, NSRect(x: groupRect.minX + 10, y: groupRect.minY + (groupRect.height - 15) / 2, width: groupRect.width - 20, height: 16), item: gi)
        }
        for l in L.labels where !l.text.isEmpty {
            // 11 5h.3: a label is drawn with the part it leads to (its item is not hit: hit reads the items' rects)
            addText(sa(l.text, SF.body, Pal.vInk3, sPara(1.5, mode: .byTruncatingTail)), NSRect(x: l.x, y: Double(top) + l.y, width: l.w, height: l.h),
                    item: vp.partItem[l.target] ?? -1)
        }
        // (d) the lines, in the order of vs.edges: one polyline each (.edge sub 2), the points the placement gave
        var lineOf: [[CP]: [(Double, Double)]] = [:]
        for ln in L.edges { lineOf[[CP(ln.from), CP(ln.to)]] = ln.points }
        for k in given {
            let e = vs.edges[k]
            guard let pts = lineOf[[CP(e.from), CP(e.to)]], pts.count >= 2,
                  let a = vp.partItem[e.from], let b = vp.partItem[e.to] else { continue }
            vp.laidEdges[k] = pts.map { CGPoint(x: $0.0, y: $0.1) }
            let ps = pts.map { NSPoint(x: $0.0, y: Double(top) + $0.1) }
            let x0 = ps.map(\.x).min()!, x1 = ps.map(\.x).max()!, y0 = ps.map(\.y).min()!, y1 = ps.map(\.y).max()!
            var p = SPrim(k: .edge, r: NSRect(x: x0 - 6, y: y0 - 6, width: x1 - x0 + 12, height: y1 - y0 + 12), dashed: e.inferred, item: -1, pts: ps, ea: a, eb: b)
            p.sub = 2
            prims.append(p)
        }
        sinkEdges(from: mark)
        return top + CGFloat(L.bottom) + 28
    }

    /// 5.4 and 5.5 2: every part's box, normal and dense, at colW (heights rounded up to 0.5, the rest added to the
    /// lower tier); the labels of the lines into the band; the band's title
    func measureBoard(_ vs: VScreen, colW: CGFloat) -> VBoardMeasure {
        let iw = colW - 20
        func up(_ q: VBoxPlan) -> VBoxPlan {
            let h = ceil(q.height * 2) / 2
            return VBoxPlan(upper: q.upper, lower: q.lower + (h - q.height))
        }
        var m = VBoardMeasure()
        for p in vs.parts where !p.isRest {
            m.normal[p.id] = up(plan(p, vs, iw: iw, dense: false))
            m.dense[p.id] = up(plan(p, vs, iw: iw, dense: true))
        }
        for (k, e) in vs.edges.enumerated() {
            if let l = e.label, !l.isEmpty { m.labelW[k] = ceil(attr(l, Pal.vInk3, SF.body).size().width) + 2 }
        }
        m.titleW = ceil(attr(VText.bandTitle, Pal.vInk3, SF.smallBold).size().width)
        return m
    }

    /// A box's size (5.4); `dense` is given, never read from the page (11 5g.10).
    func plan(_ p: VPart, _ vs: VScreen, iw: CGFloat, dense: Bool) -> VBoxPlan {
        var upper: CGFloat = 44          // dense: two lines (P2's fallback; 03 12)
        if !dense {
            let t = boxTitle(p, iw: iw, dense: false).0
            let th = p.label != nil ? linesH(t, 1) : min(textSize(t, iw).height, linesH(t, 2))
            let second = p.label != nil || (p.kind == .screen && p.missing)
            upper = max(56, 7 + th + (second ? 2 + 14 : 0) + 7)
        }
        var lower: CGFloat
        let n = min(p.rows.count + p.unspecified.count, 400)
        let nameH = vNameLineH(p, iw)
        if p.hasMarks && n > 0 {
            let per = max(1, Int(floor((iw + 3) / 13)))
            let rowsN = CGFloat((n + per - 1) / per)
            lower = dense ? max(26, 8 + rowsN * 13 - 3 + 8) : max(50, 6 + nameH + 5 + rowsN * 13 - 3 + 8)
        } else if dense { lower = 26 }
        else {
            let a = lowerContAttr(p, vs)          // the same attributes the box draws with
            lower = max(50, 6 + nameH + 2 + min(textSize(a, iw).height, linesH(a, 2)) + 8)
        }
        return VBoxPlan(upper: upper, lower: lower)
    }

    func restSummaryText(_ rest: [VPart], open: Bool) -> String {
        VText.restLine(open: open, rest.count, noBranch: rest.filter { $0.verify.isNoBranch }.count, unmeasured: rest.filter { !$0.verify.isNoBranch }.count)
    }

    /// The box title (5.4) and whether it came from the person's text.
    func boxTitle(_ p: VPart, iw: CGFloat, dense: Bool) -> (NSMutableAttributedString, Bool) {
        if let l = p.label, !dense {
            return (sa(vHeadline(l), SF.bodyBold, Pal.fg, sPara(1.5, mode: .byTruncatingTail)), true)
        }
        let t = sa(breakable(p.name), SF.monoBoldS, Pal.fg, sTightPara)
        if p.kind == .api, let sp = p.name.firstIndex(of: " ") {
            let verb = String(p.name[..<sp])
            t.addAttribute(.foregroundColor, value: chipColor(verb), range: NSRange(location: 0, length: (verb as NSString).length))
        }
        return (t, false)
    }

    /// The lower tier's second line as drawn; plan() measures this same string.
    func lowerContAttr(_ p: VPart, _ vs: VScreen) -> NSAttributedString {
        let isNone: Bool = { if case .none = p.verify { return true }; return false }()
        return sa(lowerContinuation(p, vs), isNone ? SF.smallBold : SF.small, isNone ? (vPartTier(p)?.color ?? Pal.vInk2) : Pal.vInk2, sTightPara)
    }

    func lowerContinuation(_ p: VPart, _ vs: VScreen) -> String {
        switch p.verify {
        case .tests: return VText.noCases
        case .byCallers(let c):
            if c.isEmpty { return VText.callerUnknown }
            let first = vs.parts.first { $0.id == c[0] }?.name ?? c[0]
            return VText.callerScope(first, more: c.count - 1)
        case .none:
            let counts = vUnspecCounts(p)
            return counts.isEmpty ? VText.noneNoTestsNote : VText.noneUnspecLine(counts)
        case .noBranch: return VText.noBranchNote
        case .unmeasured: return VText.noRecord
        }
    }

    func drawRestRow(_ p: VPart, _ r: NSRect, item: Int) {
        addPBox(r, top: r.height, style: .plain, item: item)
        let right = attr(p.verify.isNoBranch ? VText.noBranch : VText.unmeasured, Pal.vInk3, SF.small)
        let rw = ceil(right.size().width) + 2
        addText(sa(p.name, SF.monoSmall, Pal.fg, sPara(1.5, mode: .byTruncatingTail)), NSRect(x: r.minX + 10, y: r.minY + 6, width: r.width - 26 - rw, height: 15), item: item)
        addText(right, NSRect(x: r.maxX - 10 - rw, y: r.minY + 6, width: rw, height: 15), item: item)
    }

    func drawPartBox(_ p: VPart, _ vs: VScreen, _ r: NSRect, plan: VBoxPlan, item: Int, iw: CGFloat, dense: Bool) {
        guard let vp = verify else { return }
        let style: VBoxStyle
        switch p.verify { case .tests: style = .tests; case .none: style = .none; default: style = .soft }
        addPBox(r, top: plan.upper, style: style, item: item, tint: VTint(p.kind), tier: vPartTier(p))
        // the upper tier
        var tagLeft = r.maxX - 8
        if let t = p.tag {
            // across the box's top edge: right end r.maxX - 8, vertical centre on r.minY (5.4)
            let w = addTag(t == .changed ? VText.tagChanged : VText.tagNew, x: r.maxX - 8, y: r.minY - chipH / 2, item: item)
            if let last = prims.indices.last { prims[last].r.origin.x = r.maxX - 8 - w }
            tagLeft = r.maxX - 8 - w - 4
        }
        // 11 5e 3: the badge (red "!n" when something needs doing, else yellow "?n" when something needs a look)
        let (nNow, nCheck) = vTierCounts(p)
        if nNow > 0 || nCheck > 0 {
            vp.badges.append((p.name, nNow, nCheck))
            let s = nNow > 0 ? "!\(nNow)" : "?\(nCheck)"
            let w = ceil((s as NSString).size(withAttributes: [.font: SF.chip]).width) + 10
            var b = SPrim(k: .chip, r: NSRect(x: tagLeft - w, y: r.minY - chipH / 2, width: w, height: chipH), a: attr(s, Pal.bg, SF.chip),
                          c: nNow > 0 ? Pal.vActNow : Pal.vActCheck, radius: chipH / 2, item: item)
            b.sub = 1
            prims.append(b)
        }
        let tw = iw
        let (title, fromLabel) = boxTitle(p, iw: tw, dense: dense)
        if dense {
            let full = textSize(title, tw).height, cap = linesH(title, 2)
            if full > cap + 0.5 { vp.truncated += 1 }
            addText(title, NSRect(x: r.minX + 10, y: r.minY + 7, width: tw, height: min(full, cap)), item: item)
        } else if fromLabel {
            if textSize(title, 10_000).width > tw { vp.truncated += 1 }
            addText(title, NSRect(x: r.minX + 10, y: r.minY + 7, width: tw, height: linesH(title, 1)), item: item)
            var second = p.name
            if p.kind == .screen && p.missing { second += VText.fileMissing }
            let s2 = sa(breakable(second), SF.monoSmall, Pal.vInk2, sPara(1.5, mode: .byTruncatingTail))
            addText(s2, NSRect(x: r.minX + 10, y: r.minY + 7 + linesH(title, 1) + 2, width: iw, height: 14), item: item)
        } else {
            let full = textSize(title, tw).height, cap = linesH(title, 2)
            if full > cap + 0.5 { vp.truncated += 1 }
            addText(title, NSRect(x: r.minX + 10, y: r.minY + 7, width: tw, height: min(full, cap)), item: item)
            if p.kind == .screen && p.missing {
                // no label: the second line is the missing-file note alone (5.4)
                let s2 = sa(VText.fileMissing, SF.monoSmall, Pal.vInk2, sPara(1.5, mode: .byTruncatingTail))
                addText(s2, NSRect(x: r.minX + 10, y: r.minY + 7 + min(full, cap) + 2, width: iw, height: 14), item: item)
            }
        }
        // the lower tier
        let y0 = r.minY + plan.upper
        let nameC: NSColor = vPartTier(p)?.color ?? Pal.vGrey      // 11 5e 2: the heaviest tier in the part
        let n = p.rows.count + p.unspecified.count
        if p.hasMarks && n > 0 {
            let per = max(1, Int(floor((iw + 3) / 13)))
            var my = y0 + 8
            if !dense {
                let nameH = vNameLineH(p, iw)
                addText(sa(p.verifyLabel, SF.smallBold, nameC, sTightPara), NSRect(x: r.minX + 10, y: y0 + 6, width: iw, height: nameH), item: item)
                my = y0 + 6 + nameH + 5
            }
            let shown = n > 400 ? 399 : n
            var k = 0
            for row in p.rows where k < shown {
                vp.markRows.append((p.id, row.key))
                addMark(vStateMark(row.state), NSRect(x: r.minX + 10 + CGFloat(k % per) * 13, y: my + CGFloat(k / per) * 13, width: 10, height: 10), item: item, row: Int32(vp.markRows.count - 1))
                k += 1
            }
            for u in p.unspecified where k < shown {
                vp.markRows.append((p.id, "unspec:" + u.id))
                addMark(.ring, NSRect(x: r.minX + 10 + CGFloat(k % per) * 13, y: my + CGFloat(k / per) * 13, width: 10, height: 10), item: item, row: Int32(vp.markRows.count - 1))
                k += 1
            }
            if n > 400 {
                let t = attr(VText.moreMarks(n - 399), Pal.vInk2, SF.small)
                addText(t, NSRect(x: r.minX + 10 + CGFloat(k % per) * 13, y: my + CGFloat(k / per) * 13 - 3, width: ceil(t.size().width) + 4, height: 15), item: item)
            }
            return
        }
        if dense {
            let line: String
            switch p.verify {
            case .tests: line = VText.noCasesDense(p.verifyLabel)
            case .none: line = VText.noneDense(vUnspecCounts(p))
            case .byCallers: line = VText.byCallers
            default: line = p.verifyLabel
            }
            addText(sa(line, SF.smallBold, nameC, sPara(1.5, mode: .byTruncatingTail)), NSRect(x: r.minX + 10, y: y0 + 5, width: iw, height: 16), item: item)
            return
        }
        let nameH = vNameLineH(p, iw)
        addText(sa(p.verifyLabel, SF.smallBold, nameC, sTightPara), NSRect(x: r.minX + 10, y: y0 + 6, width: iw, height: nameH), item: item)
        // wraps to two lines and cuts only the last (a truncating paragraph would lay out one line; 5.4)
        let a = lowerContAttr(p, vs)
        addText(a, NSRect(x: r.minX + 10, y: y0 + 6 + nameH + 2, width: iw, height: min(textSize(a, iw).height, linesH(a, 2))), item: item)
    }

    /// 8.2: the record row.
    func layoutRecordRow(_ vs: VScreen, x: CGFloat, hw: CGFloat, y: CGFloat) -> CGFloat {
        let lead = attr(VText.records, Pal.vInk3, SF.smallBold)
        let lw = ceil(lead.size().width) + 8
        addText(lead, NSRect(x: x, y: y, width: lw, height: 16))
        var cx = x + lw, cy = y
        for q in vs.platforms {
            guard let r = vs.records[q] else { continue }
            let t = attr(vRecordWords(q, r), vRecordColor(r), SF.small)
            let w = ceil(t.size().width) + 2
            if cx > x + lw && cx + w > x + hw { cx = x + lw; cy += 17 }
            addText(t, NSRect(x: cx, y: cy, width: w, height: 16))
            cx += w + ceil(attr("   ", Pal.fg, SF.small).size().width)
        }
        return cy + 17
    }
}

func vRecordWords(_ q: String, _ r: VRecState) -> String {
    let name = vPlatformName(q)
    switch r.run {
    case .fresh:
        var s = VText.recFresh(name, r.hash7 ?? "", r.runAt.map { vDateText($0, "MM/dd HH:mm") } ?? "")
        switch r.mutation {
        case .fresh: s += VText.mutFresh(r.mutationAt.map { vDateText($0, "MM/dd HH:mm") } ?? "", cut: !r.mutationComplete)
        case .stale: s += VText.mutStale
        case .missing: s += VText.mutMissing
        case .unreadable: s += VText.mutUnreadable
        }
        return s
    case .stale: return VText.recStale(name, r.runAt.map { vDateText($0, "MM/dd HH:mm") } ?? "")
    case .missing: return VText.recMissing(name)
    case .unreadable: return VText.recUnreadable(name)
    }
}
func vRecordColor(_ r: VRecState) -> NSColor {
    switch r.run { case .fresh: return Pal.vInk2; case .stale, .unreadable: return Pal.vOrangeText; case .missing: return Pal.vInk3 }
}

/// 8.3: the notices, in order. true = a warning (orange bar), false = information (grey bar).
func vNotices(_ vs: VScreen) -> [(Bool, String)] {
    var out: [(Bool, String)] = []
    if let f = vs.gitFailure { out.append((true, VText.noticeGitFailed(f))) }      // 02 8.4.1, first
    let recs = vs.platforms.compactMap { q in vs.records[q].map { (q, $0) } }
    func fileList(_ xs: [String]) -> String { VText.moreFiles(xs.first.map { ($0 as NSString).lastPathComponent } ?? "", max(0, xs.count - 1)) }
    let allMissing = !recs.isEmpty && recs.allSatisfy { $0.1.run == .missing }
    if !vs.storeFound || allMissing { out.append((false, VText.noticeNoStore)) }
    else {
        let miss = recs.filter { $0.1.run == .missing }.map { vPlatformName($0.0) }
        if !miss.isEmpty { out.append((false, VText.noticeSomeMissing(miss.joined(separator: VText.dot)))) }
    }
    for (q, r) in recs where r.run == .stale { out.append((true, VText.noticeStale(vPlatformName(q), r.changed.count, fileList(r.changed)))) }
    for (q, r) in recs where r.run == .fresh && r.mutation == .missing { out.append((false, VText.noticeMutMissing(vPlatformName(q)))) }
    for (q, r) in recs where r.run == .fresh && r.mutation == .stale { out.append((true, VText.noticeMutStale(vPlatformName(q)))) }
    for (q, r) in recs where r.mutation == .fresh && !r.mutationComplete { out.append((false, VText.noticeCut(vPlatformName(q)))) }
    for (q, r) in recs where r.api == .stale { out.append((true, VText.noticeApi(vPlatformName(q), fileList(r.apiChanged)))) }
    let hasApp = vs.parts.contains { $0.column == 5 }
    if hasApp, vs.storeFound, recs.contains(where: { $0.1.run != .missing }), !vs.appRecords.isEmpty, vs.appRecords.values.allSatisfy({ $0.run == .missing }) {
        out.append((false, VText.noticeAppMissing))
    }
    if hasApp {
        for q in vPlatforms { if let r = vs.appRecords[q], r.run == .stale { out.append((true, VText.noticeAppStale(vPlatformName(q), r.changed.count, fileList(r.changed)))) } }
    }
    for pr in vs.problems { out.append((true, pr)) }
    if vs.hasDataFlow && !vs.hasBranchContracts { out.append((false, VText.noticeNoContracts)) }
    if !vs.hasDataFlow { out.append((false, VText.noticeNoDataFlow)) }
    return out
}

// MARK: - texts shared by the board item, the panel and the part detail (03 5.9)

func vUnitWord(_ p: VPart) -> String {
    switch p.verify {
    case .tests(.unit), .tests(.screen), .tests(.appUnit): return VText.unitCase
    case .tests(.response): return VText.unitResponse
    default: return VText.unitBranch
    }
}

/// 5.9 step 3's note under the verification name.
func vVerifyNote(_ p: VPart, _ vs: VScreen) -> String {
    switch p.verify {
    case .tests(.response): return VText.responseNote
    case .tests:
        let unit = vUnitWord(p)
        let live = p.rows.filter { $0.state != .excluded }
        let r = live.count, t = live.reduce(0) { $0 + $1.platforms.count }, n = vs.platforms.count
        let x = p.rows.count - r
        var s = t == r * n ? VText.countsEven(r, unit, n, t) : VText.countsUneven(r, unit, t)
        if x > 0 { s += VText.countsExcluded(x, unit) }
        return s
    case .byCallers(let c):
        if c.isEmpty { return VText.callersUnknownNote }
        let names = c.compactMap { id in vs.parts.first { $0.id == id }?.name }
        return VText.callersNote(VText.listMore(names, max: 3))
    case .none: return p.kind == .method ? VText.noneMethodNote : VText.noneOtherNote
    case .noBranch: return VText.noBranchNote
    case .unmeasured: return VText.unmeasuredNote
    }
}

/// 5.9 step 5's sentence.
func vVerdict(_ p: VPart, _ vs: VScreen) -> String {
    if p.rows.isEmpty && p.unspecified.isEmpty { return vVerifyNote(p, vs) }
    // no rows, only unspecified branches: the note, then the unspecified phrase (5.9 3)
    if p.rows.isEmpty { return vVerifyNote(p, vs) + "\u{3000}" + VText.verdictUnspec(vUnspecCounts(p)) }
    let c = p.counts(), unit = vUnitWord(p)
    var s: String
    if !p.rows.isEmpty && p.rows.allSatisfy({ $0.state == .verified }) { s = VText.verdictAll(p.rows.count, unit) }
    else {
        let order: [VState] = [.verified, .ineffective, .broken, .unmeasured, .excluded]
        let parts = order.compactMap { st -> String? in
            let n = p.rows.filter { $0.state == st }.count
            return n > 0 ? "\(VText.stateNames[Int(st.rawValue)]) \(n)" : nil
        }
        s = VText.verdictMixed(p.rows.count, unit, parts.joined(separator: VText.dot))
    }
    _ = c
    if !p.unspecified.isEmpty { s += (s.isEmpty ? "" : "\u{3000}") + VText.verdictUnspec(vUnspecCounts(p)) }
    return s
}

/// 5.9 step 6's three lines (name, value).
func vScopeLines(_ p: VPart, _ vs: VScreen) -> [(String, String)] {
    let real: String
    if case .tests(.response) = p.verify { real = VText.realNone }
    else if p.scope.measured {
        let names = vs.parts.filter { p.scope.real.contains($0.id) }.sorted { $0.column < $1.column }.map { $0.name }
        real = names.joined(separator: " → ")
    } else { real = VText.realUnmeasured }
    let mock: String
    if !p.scope.mocked.isEmpty { mock = p.scope.mocked.map { VText.mockLine($0.method + " " + $0.path, $0.scenarios.joined(separator: VText.dot)) }.joined(separator: "\n") }
    else if p.scope.measured { mock = VText.mockNone }
    else { mock = VText.unmeasured }
    var out: [String] = []
    if p.kind == .method, vs.parts.contains(where: { $0.kind == .screen && !$0.rows.isEmpty }) { out.append(VText.outScreen) }
    if !p.scope.appStatuses.isEmpty { out.append(VText.outApp(p.scope.appStatuses.joined(separator: VText.dot))) }
    return [(VText.scopeReal, real), (VText.scopeMock, mock), (VText.scopeOut, out.isEmpty ? VText.outNone : out.joined(separator: "\u{3001}"))]
}

extension MainController {
    /// A board item's text for w and / (5.1): the label, the verdict and the scope lines.
    func partDetailText(_ vs: VScreen, _ p: VPart) -> NSAttributedString {
        let a = NSMutableAttributedString()
        if let l = p.label { a.append(sa(l + "\n", SF.body, Pal.fg)) }
        a.append(sa(vVerdict(p, vs) + "\n", SF.body, Pal.vInk2))
        for (k, v) in vScopeLines(p, vs) { a.append(sa(k + "  " + v + "\n", SF.small, Pal.vInk2)) }
        return a
    }
}

// MARK: - actions on the verification pages (03 5.3, 5.7, 5.8, 6.7)

extension MainController {
    var vScreenOnPage: VScreen? { vPage?.2.screen }

    func verifyScrollX(toEnd: Bool) -> Bool {
        guard let (_, _, vp) = vPage, vp.isBoard else { return false }
        code.spec.canvas.setOffsetX(toEnd ? code.spec.canvas.maxOffsetX : 0)
        return true
    }

    /// 6.2: the part head's more line opens the head's whole text, as w does; the selection stays
    func verifyShowMore() {
        guard let (_, v, vp) = vPage, case .part = vp.kind, vp.moreRect != .zero,
              let i = v.items.firstIndex(where: { $0.kind == "parthead" }) else { appBeep(); return }
        peekSpecItem(i)
    }

    func verifyToggleChangedOnly() -> Bool {
        guard let (_, v, vp) = vPage, vp.isBoard else { return false }
        // 11 5i (E12): with the related-only filter on, only the tags of the parts shown count
        if !vp.changedOnly, !vp.tagged.contains(where: { !vp.hides($0) }) {
            appBeep(); hoverHint = VText.noChangedParts; updateStatus(); return true
        }
        vp.changedOnly.toggle()
        v.layout(width: v.laidWidth)
        code.spec.canvas.needsDisplay = true
        updateStatus()
        return true
    }

    /// 11 5k: the right pane shows `pid`, the selection stays; the selected part itself ends it
    func verifyShowInPanel(_ pid: String) {
        guard let (_, v, vp) = vPage, vp.isBoard, vp.partItem[pid] != nil else { return }
        let next: String? = v.sel.flatMap { vp.itemPart[$0] } == pid ? nil : pid
        guard next != vp.panelPart else { return }
        vp.panelPart = next
        code.spec.canvas.needsDisplay = true
        code.spec.partSide.invalidate()
        caretChanged()                 // the hint (and the chat's context, request G) follow
    }

    /// 11 5k: the right pane back to the selection. false: not a board, or it showed the selection already
    @discardableResult func verifyEndPanel() -> Bool {
        guard let (_, _, vp) = vPage, vp.isBoard, vp.panelPart != nil else { return false }
        vp.panelPart = nil
        code.spec.canvas.needsDisplay = true
        code.spec.partSide.invalidate()
        caretChanged()
        return true
    }

    // MARK: 11 5n (I11, P6): board.freeLook: while it is held, the right pane shows the part under the pointer

    /// HOLD down board.freeLook (⌥ held 0.2 s, or the pointer moved with ⌥ held; LONG on a pair's key): on a board
    /// (not one loading or failed) with the figure the first responder (the key input's context page.code: it may
    /// have moved while ⌥ waited; I11b, I11c), the right pane shows the part under the pointer from now on, the band
    /// says how to go back. Elsewhere nothing (no beep: ⌥ is held for other keys too). The selection, panelPart and
    /// the scroll stay. Begun already on this page (a second key or button of it): nothing, what was remembered stays
    /// (I11c); the first release ends it
    func verifyFreeLookBegin() {
        guard case .page(.code, _) = pageContext(), let (_, _, vp) = vPage, vp.isBoard else { return }
        if vp.freeLook && freeLookPage === vp { return }
        vp.freeLook = true; vp.peekPart = nil; vp.peekedOnce = false
        freeLookPage = vp
        code.spec.partSide.freeLookBegan()             // the pane's scroll, given back at the end
        verifyFreeLookPointer()
        updateStatus()
    }

    /// the pointer moved over the board (or board.freeLook began): the part under it goes to the right pane when it is
    /// another; over no part (nothing, a heading, a part hidden, off the figure) the last one stays (none yet: the pane
    /// shows what it showed before). Not while a list or the dialog is up (the moves over it leave the pane; I11b)
    func verifyFreeLookPointer() {
        guard overlay == nil, confirm == nil, let (_, _, vp) = vPage, vp.isBoard, vp.freeLook, freeLookPage === vp else { return }
        let cv = code.spec.canvas
        guard let q = cv.pointer, let pid = cv.partUnder(q), pid != vp.peekPart else { return }
        vp.peekPart = pid; vp.peekedOnce = true
        cv.needsDisplay = true
        code.spec.partSide.invalidate()
        caretChanged()                 // the hint and the actions on a part follow the pane (as H's)
    }

    /// the canvas's mouseMoved on the board: the key input first (board.freeLook's ⌥ waiting begins now, once the
    /// pointer is freeLookSlop from where it was at the press; I11b. Not known then: the wait's first move is where
    /// it is measured from, it does not begin; I11c), then the part under the pointer
    func freeLookPointerMoved() {
        if let h = input.held.last(where: { !$0.started && $0.tap == nil && $0.action == .boardFreeLook }),
           let q = code.spec.canvas.pointer {
            if freeLookFrom?.since != h.since { freeLookFrom = (h.since, nil) }
            if let p = freeLookFrom?.at {
                if hypot(q.x - p.x, q.y - p.y) >= MainController.freeLookSlop { inputPointerMoved() }
            } else {
                freeLookFrom?.at = q
            }
        }
        verifyFreeLookPointer()
    }

    /// board.freeLook ends. back (let go, or cancelled: resign, deactivate, sleep, menu, otherKey): the pane goes back
    /// to what it showed before (H's part or the selection), and to its scroll when a part was shown in this press
    /// (also one hidden or gone before the release; I11b. Nothing shown: the scroll the pane was given meanwhile stays).
    /// Not back: another page or tab came (the pane shows what comes). false: it was not held
    @discardableResult func verifyFreeLookStop(back: Bool) -> Bool {
        guard let vp = freeLookPage, vp.freeLook else { freeLookPage = nil; return false }
        let shown = vp.peekShown, peeked = vp.peekedOnce
        vp.freeLook = false; vp.peekPart = nil; vp.peekedOnce = false
        freeLookPage = nil
        guard vPage?.2 === vp else { code.spec.partSide.freeLookEnded(back: false); return true }
        code.spec.canvas.needsDisplay = true
        code.spec.partSide.freeLookEnded(back: back && (shown || peeked))
        if shown { caretChanged() } else { updateStatus() }
        return true
    }

    /// 11 5i: i and the button. On: needs a selected part (the heading row and nothing selected only beep); the shown
    /// parts are fixed now. Off: always. Placed again; the selected box keeps its height on the screen.
    func verifyToggleRelatedOnly() -> Bool {
        guard let (_, v, vp) = vPage, vp.isBoard else { return false }
        let h = code.spec
        if vp.relatedOf == nil {
            guard let s = v.sel, let pid = vp.itemPart[s], let p = vp.part(pid) else { appBeep(); return true }
            vp.relatedOf = pid
            vp.shownIds = vp.relatedIds(p).union([pid])
        } else {
            vp.relatedOf = nil; vp.shownIds = []
        }
        let anchor = v.sel.map { v.items[$0].rect.minY - v.offsetY }
        let panelWas = vp.panelPart                                     // 11 5k: layout ends it when its part is hidden
        v.layout(width: v.laidWidth)
        if let s = v.sel, let a = anchor, v.items[s].rect != .zero { h.canvas.setOffset(v.items[s].rect.minY - a) }
        h.canvas.v?.offsetY = min(h.canvas.maxOffset, v.offsetY)        // always, as toggleFold: the page may be shorter
        // shows the box when the height could not be kept (sideways too); the right pane's part stays (11 5k)
        if let s = v.sel, v.items[s].rect != .zero { h.select(s, keepPanel: true) }
        if vp.panelPart != panelWas { h.partSide.invalidate(); caretChanged() }
        h.canvas.needsDisplay = true
        updateStatus()
        return true
    }

    /// 11 5i, Esc's third layer (E18): with nothing selected, the related-only filter goes off. false: not a board,
    /// a part is selected, or the filter is off
    func verifyRelatedOff() -> Bool {
        guard let (_, v, vp) = vPage, vp.isBoard, v.sel == nil, vp.relatedOf != nil else { return false }
        return verifyToggleRelatedOnly()
    }

    /// 11 5h.4: clear the board's selection. Drawing only: no layout, no scroll; the caption row stays reserved.
    @discardableResult func verifyDeselect() -> Bool {
        guard let (_, v, vp) = vPage, vp.isBoard, let s = v.sel else { return false }
        let h = code.spec
        vp.lastPick = vp.itemPart[s] ?? (s == vp.restItem ? VerifyPage.headingPick : nil)
        vp.cleared = true
        vp.panelPart = nil
        if vp.freeLook { vp.freeLook = false; vp.peekPart = nil; h.partSide.freeLookEnded(back: false) }   // 11 5n: a selection change
        v.sel = nil
        v.computeLit()                 // computeScope's first branch: lit = all, no scope, no caption, near = []
        h.canvas.needsDisplay = true
        h.partSide.invalidate()
        code.updateCrumb()
        caretChanged()                 // the hint and the crumb follow
        return true
    }

    /// 11 5h.5: with nothing selected, the first arrow or j/k takes back the part cleared, else the one the page
    /// opened with, else the first in the order (a folded one is skipped)
    func verifyReselect() {
        guard let (_, v, vp) = vPage, vp.isBoard else { return }
        let h = code.spec
        func shown(_ i: Int?) -> Int? { i.flatMap { v.items[$0].rect != .zero ? $0 : nil } }
        let last = vp.lastPick.flatMap { $0 == VerifyPage.headingPick ? (vp.restItem >= 0 ? vp.restItem : nil) : vp.partItem[$0] }
        if let i = shown(last) ?? shown(vp.firstPick.flatMap { vp.partItem[$0] }) ?? h.order.first(where: { v.items[$0].rect != .zero }) {
            h.select(i)
        } else { appBeep() }
    }

    func verifyNextChange(_ dir: Int) -> Bool {
        guard let (d, v, vp) = vPage else { return false }
        let order = code.spec.order
        let tagged: [Int]
        if vp.isBoard { tagged = order.filter { i in vp.itemPart[i].flatMap { vp.part($0)?.tag } != nil } }
        else {
            let part = vp.partOf(d)
            tagged = order.filter { i in
                guard let key = vp.itemRow[i], let r = part?.rows.first(where: { $0.key == key }) else { return false }
                return r.tag != nil
            }
        }
        let cur = v.sel.flatMap { order.firstIndex(of: $0) } ?? (dir > 0 ? -1 : order.count)   // none selected: from an end
        let next = dir > 0 ? tagged.first { (order.firstIndex(of: $0) ?? 0) > cur } : tagged.last { (order.firstIndex(of: $0) ?? 0) < cur }
        if let n = next { code.spec.select(n) } else { appBeep() }
        return true
    }

    /// 11 5m: item i is a part in the row of methods without a contract and that row is folded
    func vRestFolded(_ v: SpecVisual, _ vp: VerifyPage, _ i: Int) -> Bool {
        vp.restGroup >= 0 && v.folded.contains(vp.restGroup) && vp.itemPart[i].flatMap { vp.part($0) }?.isRest == true
    }

    /// 11 5m 2: attention.next on a board: the next red part (vPartTier .now, a part with no tests too) after the selection in the
    /// board's order, from the first when nothing is selected, round to the first after the last. A part the
    /// related-only filter leaves out is skipped (as find skips it); one in the folded row of methods without a
    /// contract (isRest, vp.restGroup folded) comes after the shown ones and has that fold opened as selectPart opens
    /// it. The faint parts of changed-only are not skipped. false: not a board
    func verifyNextRed() -> Bool {
        guard let (_, v, vp) = vPage, vp.isBoard else { return false }
        let h = code.spec
        func red(_ i: Int) -> Bool { vp.itemPart[i].flatMap { vp.part($0) }.map { vPartTier($0) == .now } ?? false }
        let order = h.order
        let folded = v.items.indices.filter { vRestFolded(v, vp, $0) && !vp.hides($0) && red($0) }
        let reds = order.filter(red) + folded
        guard !reds.isEmpty else { attentionDone(nil); return true }
        let cur = v.sel.flatMap { order.firstIndex(of: $0) } ?? -1
        // a folded one has no place in the order: it comes after every shown one
        let after = reds.firstIndex { i in order.firstIndex(of: i).map { $0 > cur } ?? true }
        let k = after ?? 0
        let i = reds[k]
        if vRestFolded(v, vp, i) {
            v.folded.remove(vp.restGroup)
            v.layout(width: v.laidWidth)
            h.canvas.needsDisplay = true
            // still not placed (the layout failed): no invisible part is selected
            if v.items[i].rect == .zero { attentionDone(nil); return true }
        }
        h.select(i)
        attentionDone(VText.attnParts, n: k + 1, total: reds.count, wrap: after == nil)
        return true
    }

    /// What the selection is on a verification page.
    enum VSelKind { case part(VPart), group, row(VPart, VRow), code(String, Int), caller(VPart), head(VPart), fold, none }
    func verifySelection() -> VSelKind {
        // 11 5k (plan 2): on the board the part the right pane shows (a right click) comes before the selection, so every
        // action on a part follows it
        guard let (d, v, vp) = vPage, let s = vp.panelItem(v) else { return .none }
        return vSelKind(s, d, v, vp)
    }
    /// what item s of a board or a part's page is, as verifySelection reads the item selected (I9b: also the item a
    /// mouse's button points at, nothing selected)
    func vSelKind(_ s: Int, _ d: CodeDoc, _ v: SpecVisual, _ vp: VerifyPage) -> VSelKind {
        let it = v.items[s]
        switch it.kind {
        case "part": if let id = vp.itemPart[s], let p = vp.part(id) { return .part(p) }
        case "vgroup": return .group
        case "fold": return .fold
        case "vunspec", "vmutant", "vnoise": if case .file(let rel, let line)? = it.target { return .code(rel, line) }
        case "vcaller": if let id = vp.itemPart[s], let p = vp.part(id) { return .caller(p) }
        case "vrow":
            if let key = vp.itemRow[s], let p = vp.partOf(d), let r = p.rows.first(where: { $0.key == key }) ?? p.elsewhere.first(where: { $0.key == key }) { return .row(p, r) }
        case "parthead", "section", "text": if let p = vp.partOf(d) { return .head(p) }
        default: break
        }
        return .none
    }

    func implHits(_ p: VPart) -> [Hit] { vPlatforms.compactMap { q in p.impl[q].map { Hit(rel: $0.rel, line: $0.startLine, text: vPlatformName(q)) } } }
    func testHits(_ p: VPart) -> [Hit] { vPlatforms.compactMap { q in p.tests[q].map { Hit(rel: $0.rel, line: $0.line, text: vPlatformName(q)) } } }
    func rowCall(_ r: VRow) -> String {
        switch r.kind {
        case .branch, .note: return VText.rowBranch(r.title)
        case .unitCase, .uiCase: return VText.rowCase(r.title)
        case .response: return VText.rowResponse(r.title)
        case .excluded:
            if r.excluded?.by == "unit", r.key.hasPrefix("x:") {
                let op = r.key.split(separator: ":").dropFirst().first.map(String.init) ?? ""
                return VText.rowElsewhere("api." + op, r.title)
            }
            return VText.rowExcluded(r.title)
        }
    }
    func rowB(_ p: VPart, _ r: VRow) -> [Hit] {
        if r.kind == .branch || r.kind == .unitCase {
            return vPlatforms.compactMap { q -> Hit? in
                if let k = r.results[q]?.killer { return Hit(rel: k.rel, line: k.line, text: vPlatformName(q)) }
                return p.impl[q].map { Hit(rel: $0.rel, line: $0.startLine, text: vPlatformName(q)) }
            }
        }
        return implHits(p)
    }
    func rowT(_ p: VPart, _ r: VRow) -> [Hit] {
        switch r.kind {
        case .branch, .unitCase: return vPlatforms.compactMap { q in r.results[q]?.testLoc.map { Hit(rel: $0.rel, line: $0.line, text: vPlatformName(q)) } }
        case .uiCase: return [Hit(rel: r.specRel, line: max(1, r.specLine), text: "")]
        default: return []
        }
    }

    /// Enter on a verification page (6.7).
    func verifyActivate() {
        guard let (d, _, _) = vPage, let app = d.vApp, let screen = d.vScreen else { appBeep(); return }
        let sel = verifySelection()
        if case .group = sel { code.spec.toggleFold(); return }    // folding opens nothing: also on another project's tab
        if case .fold = sel { code.spec.toggleFold(); return }
        if foreignTab(d) { refuseForeign(); return }               // 12 2.1: another project's tab opens nothing
        switch sel {
        case .part(let p): openPart(app: app, screen: screen, part: p.id, name: p.name, change: d.vChange)
        case .group, .fold: break                                  // folded above, before the gate
        case .caller(let p): openPart(app: app, screen: screen, part: p.id, name: p.name, change: d.vChange)
        case .code(let rel, let line): openFile(rel, fileLine: line)
        case .row(_, let r):
            if r.kind == .response, let (m, b) = r.responseOf, let b, let vs = vScreenOnPage {
                guard let mp = vs.parts.first(where: { $0.kind == .method && $0.name == m }) else { appBeep(); return }
                let row = mp.rows.first { $0.kind == .branch && $0.branch == b }
                openPart(app: app, screen: screen, part: mp.id, name: mp.name, row: row?.key, change: d.vChange)
                return
            }
            if r.kind == .uiCase { openFile(r.specRel, fileLine: max(1, r.specLine)); return }
            verifySpecLine(d, r.specRel, max(1, r.specLine))
        case .head(let p):
            let l = p.places.first
            verifySpecLine(d, l?.rel ?? d.rel, l?.line ?? 1)
        case .none: appBeep()
        }
    }

    func verifySpecLine(_ d: CodeDoc, _ rel: String, _ line: Int) {
        recordPage()
        specPreferRaw.insert(specRawKey(current?.id, rel))
        openRawSpec(rel, line: line, frac: 0.3)
    }

    /// b: false hands over to specJump (the item's target).
    func verifyJump() -> Bool {
        if let (d, _, _) = vPage, foreignTab(d) { refuseForeign(); return true }     // 12 2.1: another project's tab opens nothing
        guard let (_, v, vp) = vPage, let s = vp.panelItem(v) else { return vPage != nil ? { appBeep(); return true }() : false }
        var hits: [Hit] = [], title = ""
        switch verifySelection() {
        case .part(let p): hits = implHits(p); title = VText.implTitle(p.name)
        case .head(let p): hits = implHits(p); title = VText.implTitle(p.name)
        case .caller(let p): hits = implHits(p); title = VText.implTitle(p.name)
        case .row(let p, let r):
            if r.kind == .response || r.kind == .uiCase { return v.items[s].target == nil ? { appBeep(); return true }() : false }
            hits = rowB(p, r); title = VText.rowImplTitle(p.name, rowCall(r))
        case .code(let rel, let line): openFile(rel, fileLine: line); return true
        case .group, .fold, .none: appBeep(); return true
        }
        if hits.isEmpty {
            if v.items[s].target != nil { specJump(s); return true }     // 11 5k: this item's own place (the right pane's part too)
            appBeep(); return true
        }
        openHits(hits, title: title)
        return true
    }

    func verifyTestJump() {
        guard let (d, v, vp) = vPage else { appBeep(); return }
        if foreignTab(d) { refuseForeign(); return }               // 12 2.1: another project's tab opens nothing
        if vp.isBoard, vp.panelItem(v) == nil { appBeep(); return }     // 11 5h.5, 5k: nothing selected nor in the right pane
        var hits: [Hit] = [], title = ""
        switch verifySelection() {
        case .part(let p), .head(let p), .caller(let p): hits = testHits(p); title = VText.testTitle(p.name)
        case .row(let p, let r): hits = rowT(p, r); title = VText.rowTestTitle(p.name, rowCall(r))
        default: break
        }
        guard !hits.isEmpty else { appBeep(); hoverHint = VText.noTests; updateStatus(); return }
        openHits(hits, title: title)
    }

    /// The status bar hint (6.7); nil when not on a verification page.
    func verifyHint() -> String? {
        guard let (_, v, vp) = vPage else { return nil }
        if case .loading = vp.kind { return "" }
        if case .failed = vp.kind { return "" }
        func bPart(_ hits: [Hit]) -> String? {
            if let f = hits.first { return VText.hintB("\((f.rel as NSString).lastPathComponent):\(f.line)", more: hits.count - 1) }
            if let s = vp.panelItem(v), v.items[s].target != nil { return VText.hintBFind }
            return nil
        }
        func tPart(_ hits: [Hit]) -> String? { hits.isEmpty ? nil : VText.hintT }
        // 11 5k (plan 2): with a part in the right pane, the whole hint is that part's: Enter names it, b and T are its own
        if vp.isBoard, vp.panelShown() != nil, case .part(let p) = verifySelection() {
            return VText.hintJoin(VText.hintDetail(p.name), bPart(implHits(p)), tPart(testHits(p)))
        }
        switch verifySelection() {
        case .part(let p): return VText.hintJoin(VText.hintPart, bPart(implHits(p)), tPart(testHits(p)))
        case .group, .fold: return VText.hintToggle ?? ""      // nil would mean "not a verification page" (App.swift's hint)
        case .caller(let p): return VText.hintJoin(VText.hintDetail(p.name), bPart(implHits(p)), tPart(testHits(p)))
        case .code(let rel, let line): return VText.hintJoin(VText.hintTo("\((rel as NSString).lastPathComponent):\(line)"), bPart([Hit(rel: rel, line: line, text: "")]))
        case .head(let p): return VText.hintJoin(VText.hintSpec, bPart(implHits(p)), tPart(testHits(p)))
        case .row(let p, let r):
            if r.kind == .response, let (m, b) = r.responseOf, let b { return VText.hintJoin(VText.hintTo("\(m) " + VText.rowBranch(String(b))), bPart([])) }
            if r.kind == .uiCase { return VText.hintJoin(VText.hintTo("\((r.specRel as NSString).lastPathComponent):\(max(1, r.specLine))"), bPart([]), tPart(rowT(p, r))) }
            return VText.hintJoin(VText.hintSpec, bPart(rowB(p, r)), tPart(rowT(p, r)))
        case .none: return vp.isBoard && v.sel == nil ? VText.hintPick ?? "" : ""     // 11 5h.5
        }
    }

    func verifyPeekTitle(_ it: SItem) -> String {
        let kind: String
        if it.kind == "vrow", let (d, v, vp) = vPage, let s = v.sel, let key = vp.itemRow[s], let p = vp.partOf(d),
           let r = p.rows.first(where: { $0.key == key }) ?? p.elsewhere.first(where: { $0.key == key }) {
            let k: String
            switch r.kind { case .branch, .note: k = "branch"; case .unitCase: k = "unitCase"; case .uiCase: k = "uiCase"; case .response: k = "response"; case .excluded: k = "excluded" }
            kind = VText.peekRow[k] ?? it.kind
        } else { kind = VText.peekKinds[it.kind] ?? it.kind }
        var t = "\(kind) · \(oneLine(it.title, max: 60))"
        if ["vunspec", "vmutant", "vnoise"].contains(it.kind), case .file(let rel, let line)? = it.target { t += VText.codeAt((rel as NSString).lastPathComponent, line) }
        else { t += VText.jsonLine(it.line) }
        return t
    }

    func verifyHover(_ s: String?) {
        if s != hoverHint { hoverHint = s; updateStatus() }
    }
}

// MARK: - the mouse on a verification page (03 5.7)

extension SpecCanvas {
    func markAt(_ q: NSPoint) -> Int32? {
        guard let v else { return nil }
        let pq = NSPoint(x: q.x + v.offsetX, y: q.y + v.offsetY)
        let mq = v.verify?.zb(pq) ?? pq
        return v.prims.last { $0.k == .mark && $0.tag >= 0 && $0.r.insetBy(dx: -1.5, dy: -1.5).contains(mq) }?.tag
    }

    func hoverInfo(at q: NSPoint) -> String? {
        guard let v, let vp = v.verify, let vs = vp.screen else { return nil }
        let pq = NSPoint(x: q.x + v.offsetX, y: q.y + v.offsetY)
        if vp.isBoard, vp.relatedRect.contains(pq) { return VText.hoverRelated }
        if vp.isBoard, vp.toggleRect.contains(pq) { return VText.hoverButton }
        guard let t = markAt(q), Int(t) < vp.markRows.count else { return nil }
        let (pid, key) = vp.markRows[Int(t)]
        guard let part = vs.parts.first(where: { $0.id == pid }) else { return nil }
        if key.hasPrefix("unspec:") {
            let uid = String(key.dropFirst(7))
            guard let u = part.unspecified.first(where: { $0.id == uid }) else { return nil }
            return VText.hoverUnspec(part.name, "\((u.rel as NSString).lastPathComponent):\(u.line)", vPlatformName(u.platform))
        }
        guard let r = part.rows.first(where: { $0.key == key }) else { return nil }
        return VText.hoverMark(part.name, host?.pane?.controller?.rowCall(r) ?? r.title, VText.stateNames[Int(r.state.rawValue)])
    }

    /// 5.7: whether a point (canvas coordinates) is over something pressed by a click: the board's buttons, the part head's more line
    func verifyPressable(at q: NSPoint) -> Bool {
        guard let v, let vp = v.verify, host?.pane?.controller?.overlay == nil else { return false }   // nothing under an overlay
        let pq = NSPoint(x: q.x + v.offsetX, y: q.y + v.offsetY)
        return vp.isBoard ? vp.toggleRect.contains(pq) || vp.relatedRect.contains(pq) : vp.moreRect.contains(pq)
    }

    func verifyMouseMoved(_ q: NSPoint) {
        guard let v, v.verify != nil else { return }
        let onButton = verifyPressable(at: q)
        if onButton { NSCursor.pointingHand.set(); handShown = true } else if handShown { NSCursor.arrow.set(); handShown = false }
        host?.pane?.controller?.attnPointerMoved()                    // 11 5m: the mouse on the page ends attention.next's line
        host?.pane?.controller?.verifyHover(hoverInfo(at: q))
    }

    /// 11 5h.4: the places where a click on no part keeps the selection: a box's 4 pt margin (page), a tag or a
    /// badge (figure), the zoom buttons' plate and the caption's plate (view), the column names kept on top, and the
    /// heading above the caption's row
    func keepsSelection(_ q: NSPoint, _ pq: NSPoint, _ v: SpecVisual, _ vp: VerifyPage) -> Bool {
        if v.items.contains(where: { $0.boxed && $0.rect != .zero && $0.rect.insetBy(dx: -4, dy: -4).contains(pq) }) { return true }
        let fq = vp.zb(pq)
        if v.prims.contains(where: { $0.k == .chip && $0.sub == 1 && $0.r.contains(fq) }) { return true }
        let bs = zoomButtons()
        if var u = bs.first?.0 {
            for b in bs.dropFirst() { u = u.union(b.0) }
            if u.insetBy(dx: -5, dy: -4).contains(q) { return true }
        }
        if captionPlate.contains(q) { return true }
        if v.offsetY > vp.colHeadY, q.y < vp.colHeadH + 8 { return true }
        return pq.y < vp.figY - VZoom.strip
    }

    func verifyMouseDown(_ e: NSEvent) {
        guard let v, let vp = v.verify, let c = host?.pane?.controller else { return }
        let q = convert(e.locationInWindow, from: nil)
        let pq = NSPoint(x: q.x + v.offsetX, y: q.y + v.offsetY)
        if !vp.isBoard, vp.moreRect.contains(pq) { clickItem = nil; if e.clickCount == 1 { c.verifyShowMore() }; return }   // a double click does not open and close it
        if vp.isBoard {
            // 11 5i: the related-only button. The second click of a double click presses it again and is not
            // hit-tested (the first press may have scrolled the page, E17), as the part detail's (03 6.8 5); after a
            // press, the hover and the cursor follow what is under the pointer now
            func pressRelated() {
                if !c.verifyToggleRelatedOnly() { appBeep() }
                relatedPress = (e.timestamp, ObjectIdentifier(v)); clickPress = true
                verifyMouseMoved(q)
            }
            let f = relatedPress; relatedPress = nil
            if e.clickCount >= 2, let f, e.timestamp - f.at <= NSEvent.doubleClickInterval, f.page == ObjectIdentifier(v) { pressRelated(); return }
            if vp.relatedRect.contains(pq) { pressRelated(); return }
            if vp.toggleRect.contains(pq) { if !c.verifyToggleChangedOnly() { appBeep() }; return }
            if let t = markAt(q), Int(t) < vp.markRows.count {
                let (pid, key) = vp.markRows[Int(t)]
                if let i = vp.partItem[pid] { host?.select(i, reveal: false) }
                vp.pickRow[pid] = key
                host?.partSide.invalidate()
                if e.clickCount == 2, let d = c.code.current, let app = d.vApp, let screen = d.vScreen, !key.hasPrefix("unspec:") {
                    c.openPart(app: app, screen: screen, part: pid, name: vp.part(pid)?.name, row: key, change: d.vChange)
                }
                return
            }
        }
        if vp.isPart {
            // 03 6.8 5: the second click of a double click is not hit-tested again (the first may have moved the rows)
            if e.clickCount >= 2, !keymap.pointer(.pointerJump, e) {
                let f = clickItem; clickItem = nil
                if let f, e.timestamp - f.at <= NSEvent.doubleClickInterval, f.page == ObjectIdentifier(v) {
                    if let k = f.item, k == v.sel, !opensOnClick(k, vp) { host?.activate() }   // a fold line or a heading: the first click opened or closed it
                    return
                }
                // no first click here (the window was behind, another page) or long before: hit-tested as before
            } else { clickItem = (hit(q), e.timestamp, ObjectIdentifier(v)); clickPress = true }
        }
        // 11 5h.4: a click on nothing in the figure clears the selection (a double or ⌘ click alike)
        // 11 5h.4, 5k: a click on nothing clears the selection, else (nothing selected) ends the right pane's part
        guard let i = hit(q) else { if vp.isBoard, !keepsSelection(q, pq, v, vp), !c.verifyDeselect() { c.verifyEndPanel() }; return }
        host?.select(i, reveal: false)
        if keymap.pointer(.pointerJump, e) { c.bindingJump(); return }
        // 03 6.8 5: what a click opens or closes is not opened by a double click (with no first click, it is only selected)
        if e.clickCount == 2 { if !opensOnClick(i, vp) { host?.activate() }; return }
        if e.clickCount == 1, opensOnClick(i, vp) { host?.toggleFold() }
    }

    /// 11 5k: a right click (or a ⌃-click) on the board. A part (or its mark) goes to the right pane, the selected one
    /// ends it; the buttons and the keep-areas do nothing; nothing under it ends it. The selection never changes.
    func verifyPanelClick(_ e: NSEvent) {
        guard let v, let vp = v.verify, vp.isBoard, let c = host?.pane?.controller else { return }
        let q = convert(e.locationInWindow, from: nil)
        let pq = NSPoint(x: q.x + v.offsetX, y: q.y + v.offsetY)
        if zoomRects.contains(where: { $0.0.contains(q) }) || vp.toggleRect.contains(pq) || vp.relatedRect.contains(pq) { return }
        if let t = markAt(q), Int(t) < vp.markRows.count {
            let (pid, key) = vp.markRows[Int(t)]
            vp.pickRow[pid] = key
            c.verifyShowInPanel(pid)
            host?.partSide.invalidate()            // the picked row shows even when the part was there already
            return
        }
        guard let i = hit(q) else { if !keepsSelection(q, pq, v, vp) { _ = c.verifyEndPanel() }; return }
        guard let pid = vp.itemPart[i] else { return }        // the heading row of the methods without a contract
        c.verifyShowInPanel(pid)
    }

    /// 12 12 (I9b): what a mouse's button over the canvas at pw (the window's points) points at, nothing selected: on the
    /// board the part the right click takes (verifyPanelClick's rule: a test mark's row is its part; the zoom, changed
    /// only and related only buttons and the space between are nothing), on a part's page the item a click selects as
    /// the selection reads it (vSelKind), on a spec or an OpenAPI page the item a click selects (a card's button: its card)
    func pointed(_ pw: NSPoint) -> ChatPoint? {
        guard let v, let c = host?.pane?.controller else { return nil }
        let q = convert(pw, from: nil)
        if isBoardPage, zoomRects.contains(where: { $0.0.contains(q) }) { return nil }
        guard let vp = v.verify else {
            guard let i = hit(q) else { return nil }
            return .item(v.items[i].press != nil && v.items[i].parent >= 0 ? v.items[i].parent : i)
        }
        let pq = NSPoint(x: q.x + v.offsetX, y: q.y + v.offsetY)
        if vp.isBoard {
            if vp.toggleRect.contains(pq) || vp.relatedRect.contains(pq) { return nil }
            if let t = markAt(q), Int(t) < vp.markRows.count, let p = vp.part(vp.markRows[Int(t)].0) { return .sel(.part(p)) }
            guard let i = hit(q), let pid = vp.itemPart[i], let p = vp.part(pid) else { return nil }
            return .sel(.part(p))
        }
        if vp.moreRect.contains(pq) { return nil }
        guard let i = hit(q), let d = c.code.current, d.visual === v else { return nil }
        return .sel(c.vSelKind(i, d, v, vp))
    }

    /// 11 5n (I11): the part under a point of the view on the board, as a right click finds it (its box or one of its
    /// marks); nil over nothing, a button, the heading row of the methods without a contract, a part hidden, or off the
    /// view. Nothing changes (no row is picked)
    func partUnder(_ q: NSPoint) -> String? {
        guard let v, let vp = v.verify, vp.isBoard, bounds.contains(q) else { return nil }
        let pq = NSPoint(x: q.x + v.offsetX, y: q.y + v.offsetY)
        if zoomRects.contains(where: { $0.0.contains(q) }) || vp.toggleRect.contains(pq) || vp.relatedRect.contains(pq) { return nil }
        if let t = markAt(q), Int(t) < vp.markRows.count { return vp.markRows[Int(t)].0 }
        guard let i = hit(q), !vp.hides(i) else { return nil }
        return vp.itemPart[i]
    }

    /// 03 6.8 5: an item a single click opens or closes: a fold line, or a heading with a fold (on the board, not a heading)
    func opensOnClick(_ i: Int, _ vp: VerifyPage) -> Bool {
        guard let v else { return false }
        return v.items[i].toggles >= 0 && (v.items[i].kind != "section" || !vp.isBoard)
    }
}

// MARK: - the panel beside a verification page (03 5.9, 6.5, 6.6)

/// Drawing commands of the panel (and the legend), built once per selection and width.
enum VOp {
    case text(NSAttributedString, NSRect)
    case fill(NSRect, NSColor, CGFloat)
    case stroke(NSRect, NSColor, CGFloat, CGFloat, [CGFloat])     // rect, colour, radius, width, dash
    case mark(VMark, NSRect, CGFloat)
    case box(NSRect, CGFloat, VBoxStyle, NSColor?)                // the legend's sample boxes (the none box's tier colour)
    case rule(NSRect, NSColor)
}

/// Collects ops top to bottom inside a width.
final class VOpWriter {
    var ops: [VOp] = []
    var clicks: [(NSRect, () -> Void)] = []
    var y: CGFloat
    let x: CGFloat, w: CGFloat
    init(x: CGFloat, y: CGFloat, w: CGFloat) { self.x = x; self.y = y; self.w = w }
    @discardableResult func text(_ a: NSAttributedString, x dx: CGFloat = 0, w ww: CGFloat? = nil, maxLines: Int? = nil, gap: CGFloat = 0) -> NSRect {
        let width = ww ?? (w - dx)
        var h = textSize(a, width).height
        if let m = maxLines { h = min(h, linesH(a, m)) }
        let r = NSRect(x: x + dx, y: y, width: width, height: h)
        ops.append(.text(a, r))
        y += h + gap
        return r
    }
    func space(_ h: CGFloat) { y += h }
    /// 11 5b: a band fixed to the bottom of the panel (ops in the band's own coordinates, y 0 at its top edge)
    var footerH: CGFloat = 0
    var footerOps: [VOp] = []
    var footerClicks: [(NSRect, () -> Void)] = []
    /// 11 5d: a heading (small bold, darker than the body); a hairline above it unless it is the panel's first line
    func head(_ s: String, first: Bool = false, color: NSColor = Pal.vInk3) {
        if !first {
            ops.append(.rule(NSRect(x: x, y: y, width: w, height: 0.5), Pal.chromeLine))
            y += 14
        }
        text(sa(s, Fonts.uiSmallBold, color), gap: 4)
    }
}

final class VerifyPanel: NSView {
    weak var host: SpecHost?
    private var ops: [VOp] = []
    private var clicks: [(NSRect, () -> Void)] = []
    private var builtFor: (Int?, Int?, CGFloat, ObjectIdentifier)?     // the part shown, the selection, the width, the page
    /// 11 5k: what was shown last (its part, else its row's key, else the item) and its page (the tab and its pageKey),
    /// kept through invalidate(): the scroll goes back to the top only when one of them changes (not on a fold or a
    /// rebuild of the same part, nor when rows come or go before it). The tab is held weakly and compared by identity
    /// (the page itself when no tab holds it), so a tab taken away by any way (close, drop, replace, the limit of 8)
    /// never hands its scroll to a new one made at the same address
    private var shownFor: (String, String)?
    private weak var shownDoc: CodeDoc?
    private weak var shownV: SpecVisual?
    private var contentH: CGFloat = 0
    private var footerH: CGFloat = 0
    private var footerOps: [VOp] = []
    private var footerClicks: [(NSRect, () -> Void)] = []
    /// the height the content scrolls in (above the band; the band wins when the panel is low, 11 5b)
    private var scrollH: CGFloat { max(0, bounds.height - footerH) }
    /// the band's frame in the panel (nil: no band)
    var footerFrame: NSRect? { rebuildIfNeeded(); return footerH > 0 ? NSRect(x: 0, y: bounds.height - footerH, width: bounds.width, height: footerH) : nil }
    /// the frames of what a click presses above the band, in the order laid out (the title's more line, then the rows),
    /// in the panel, scrolled (12 C25, 6l)
    var clickFrames: [NSRect] { rebuildIfNeeded(); return clicks.map { $0.0.offsetBy(dx: 0, dy: -offset) } }
    var maxOffset: CGFloat { rebuildIfNeeded(); return max(0, contentH - scrollH) }
    var offset: CGFloat = 0
    override var isFlipped: Bool { true }
    override init(frame: NSRect) { super.init(frame: frame); clipsToBounds = true }
    required init?(coder: NSCoder) { fatalError() }

    func invalidate() { builtFor = nil; needsDisplay = true }

    /// 11 5n (I11): what the pane showed when board.freeLook began, its page and its scroll
    private var peekFrom: (String, String, CGFloat)?
    /// board.freeLook began: what is shown now and its scroll are remembered
    func freeLookBegan() {
        rebuildIfNeeded()
        peekFrom = shownFor.map { ($0.0, $0.1, offset) }
    }
    /// board.freeLook ended: built again; back, and the pane shows the same thing on the same page as when it began:
    /// its scroll is given back (else it starts at the top, as for anything newly shown)
    func freeLookEnded(back: Bool) {
        let f = peekFrom
        peekFrom = nil
        invalidate()
        guard back, let f else { return }
        rebuildIfNeeded()
        if let s = shownFor, s.0 == f.0, s.1 == f.1 { offset = min(f.2, max(0, contentH - scrollH)) }
    }

    override func scrollWheel(with e: NSEvent) {
        let dy = e.hasPreciseScrollingDeltas ? e.scrollingDeltaY : e.scrollingDeltaY * 16
        scroll(to: offset - dy)
    }
    func scroll(to o: CGFloat) {
        let n = min(max(0, contentH - scrollH), max(0, o))
        if abs(n - offset) > 0.25 { offset = n; needsDisplay = true }
    }

    override func mouseDown(with e: NSEvent) {
        rebuildIfNeeded()          // 11 5k: the places of what the pane shows now (a right click or Esc since the last draw)
        window?.makeFirstResponder(host?.canvas)
        host?.pane?.controller?.focus = .code
        let q = convert(e.locationInWindow, from: nil)
        if footerH > 0, q.y >= bounds.height - footerH {
            let fq = NSPoint(x: q.x, y: q.y - (bounds.height - footerH))
            if let c = footerClicks.first(where: { $0.0.contains(fq) }) { c.1() }
            return
        }
        let pq = NSPoint(x: q.x, y: q.y + offset)
        if let c = clicks.first(where: { $0.0.contains(pq) }) { c.1() }
    }

    private func rebuildIfNeeded() {
        guard let host, let v = host.v, let vp = v.verify else { ops = []; clicks = []; return }
        // 11 5k: the part shown (the right pane's or the selection's) and the selection (the second line)
        let key = (vp.panelItem(v), v.sel, bounds.width, ObjectIdentifier(v))
        if let b = builtFor, b.0 == key.0, b.1 == key.1, abs(b.2 - key.2) < 0.5, b.3 == key.3 { return }
        let shown = key.0.map { vp.itemPart[$0] ?? vp.itemRow[$0] ?? "#\($0)" } ?? "-"
        let doc = host.pane?.controller?.code.current.flatMap { $0.visual === v ? $0 : nil }
        let page = doc?.pageKey ?? "", sameTab = doc.map { $0 === shownDoc } ?? (shownDoc == nil && shownV === v)
        if shownFor?.0 != shown || shownFor?.1 != page || !sameTab { offset = 0 }
        shownFor = (shown, page); shownDoc = doc; shownV = v
        let wr = VOpWriter(x: 16, y: 16, w: max(80, bounds.width - 32))
        if let c = host.pane?.controller {
            if vp.isBoard { c.buildBoardPanel(v, vp, wr) } else if vp.isPart { c.buildPartPanel(v, vp, wr) }
        }
        ops = wr.ops; clicks = wr.clicks
        footerH = wr.footerH; footerOps = wr.footerOps; footerClicks = wr.footerClicks
        contentH = wr.y + 16
        builtFor = key
    }

    override func draw(_ dirty0: NSRect) {
        let dirty = dirty0.intersection(bounds)
        Pal.chrome.setFill(); dirty.fill()
        // the hairline on the left: on a part's page (on the board the plate floats, rounded)
        if host?.v?.verify?.isBoard != true { Pal.chromeLine.setFill(); NSRect(x: 0, y: 0, width: 0.5, height: bounds.height).fill() }
        rebuildIfNeeded()
        offset = min(offset, max(0, contentH - scrollH))
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.saveGState()
        ctx.clip(to: NSRect(x: 0, y: 0, width: bounds.width, height: scrollH))
        ctx.translateBy(x: 0, y: -offset)
        vDraw(ops, in: dirty.intersection(NSRect(x: 0, y: 0, width: bounds.width, height: scrollH)).offsetBy(dx: 0, dy: offset))
        ctx.restoreGState()
        // 11 5b: the band with the button, on the panel's own ground, a hairline on top
        if footerH > 0 {
            let band = NSRect(x: 0.5, y: bounds.height - footerH, width: bounds.width - 0.5, height: footerH)
            Pal.chrome.setFill(); band.fill()
            Pal.chromeLine.setFill(); NSRect(x: 0.5, y: band.minY, width: band.width, height: 0.5).fill()
            ctx.saveGState()
            ctx.translateBy(x: 0, y: band.minY)
            vDraw(footerOps, in: NSRect(x: 0, y: 0, width: bounds.width, height: footerH))
            ctx.restoreGState()
        }
    }
}

func vDraw(_ ops: [VOp], in vis: NSRect) {
    for op in ops {
        switch op {
        case .text(let a, let r): if r.intersects(vis) { a.draw(with: r, options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine]) }
        case .fill(let r, let c, let rad): if r.intersects(vis) { c.setFill(); NSBezierPath(roundedRect: r, xRadius: rad, yRadius: rad).fill() }
        case .stroke(let r, let c, let rad, let lw, let dash):
            if r.insetBy(dx: -2, dy: -2).intersects(vis) {
                let b = NSBezierPath(roundedRect: r.insetBy(dx: lw / 2, dy: lw / 2), xRadius: rad, yRadius: rad); b.lineWidth = lw
                if !dash.isEmpty { b.setLineDash(dash, count: dash.count, phase: 0) }
                c.setStroke(); b.stroke()
            }
        case .mark(let m, let r, let rad): if r.intersects(vis) { drawVMark(m, in: r, radius: rad) }
        case .box(let r, let top, let style, let low): if r.intersects(vis) { drawVBox(r, top: top, style: style, dashed: false, mocked: false, low: low) }
        case .rule(let r, let c): if r.intersects(vis) { c.setFill(); r.fill() }
        }
    }
}

extension MainController {
    /// 5.9: the panel on the board.
    func buildBoardPanel(_ v: SpecVisual, _ vp: VerifyPage, _ wr: VOpWriter) {
        guard let vs = vp.screen, let s = vp.panelItem(v), let pid = vp.itemPart[s], let p = vp.part(pid) else {
            wr.text(sa(VText.panelNone, SF.small, Pal.vInk3))
            if vTrace { vp.panelNote = VPanelNote() }
            return
        }
        let selName = v.sel.map { i in vp.itemPart[i].flatMap { vp.part($0)?.name } ?? v.items[i].title } ?? VText.panelSelNone
        let right = vp.panelShown() != nil
        // 11 5n: the part under the pointer (board.freeLook held): its own heading, the selection without the way back
        let head = vp.peekShown ? VText.panelPeekHead : VText.panelRightHead
        let sub = vp.peekShown ? VText.panelSelOnly(selName) : VText.panelSelOf(selName)
        if right {
            // 11 5k: what the pane shows, then what stays selected and how to go back
            wr.head(head, first: true, color: Pal.mMod)
            wr.text(sa(sub, Fonts.uiSmall, Pal.vInk3), gap: 8)
        } else {
            wr.head(VText.panelHead, first: true)
        }
        layoutPanelTitle(p, wr)
        // 3: the two-tier box
        let x0 = wr.x, w = wr.w
        let upTop = wr.y
        let inner = VOpWriter(x: x0 + 12, y: upTop + 10, w: w - 24)
        inner.text(sa(VText.implHead, Fonts.uiSmallBold, Pal.vInk3), gap: 4)
        inner.text(sa(vImplLine(p), SF.body, Pal.fg))
        let upH = inner.y + 10 - upTop
        let lowTop = upTop + upH
        let low = VOpWriter(x: x0 + 12, y: lowTop + 10, w: w - 24)
        low.text(sa(VText.verifyHead, Fonts.uiSmallBold, Pal.vInk3), gap: 4)
        let tierC = vPartTier(p)?.color ?? Pal.vGrey     // 11 5e 5
        low.text(sa("● " + (VText.verifyNames[vVerifyKey(p.verify)] ?? ""), SF.bodyBold, tierC), gap: 2)
        low.text(vTierWords(vVerifyNote(p, vs), SF.small, Pal.vInk2))
        let lowH = low.y + 10 - lowTop
        let lowFill: NSColor = { switch p.verify { case .tests: return Pal.vTier; case .none: return (vPartTier(p)?.color ?? Pal.vActNow).withAlphaComponent(0.14); default: return Pal.vTierSoft } }()
        let box = NSRect(x: x0, y: upTop, width: w, height: upH + lowH)
        wr.ops.append(.fill(box, Pal.bg, 10))
        wr.ops.append(.fill(NSRect(x: x0 + 1, y: lowTop, width: w - 2, height: lowH - 1), lowFill, 0))
        wr.ops.append(.rule(NSRect(x: x0, y: lowTop, width: w, height: 1), Pal.fg))
        wr.ops.append(.stroke(box, Pal.fg, 10, 1.5, []))
        wr.ops += inner.ops + low.ops
        wr.y = box.maxY + 16
        // 4: the rows
        let rows = p.rows
        if rows.isEmpty && p.unspecified.isEmpty {
            var only = VText.onlyNoSpec
            if case .byCallers(let c) = p.verify, !c.isEmpty, p.scope.measured {
                only = VText.onlyCallers(c.compactMap { id in vs.parts.first { $0.id == id }?.name }.joined(separator: VText.dot))
            }
            wr.text(sa(only, SF.body, Pal.vInk2), gap: 16)
        } else {
            let head: String = {
                if p.rows.isEmpty { return VText.listUnspec }      // only unspecified branches (5.9 4)
                switch p.verify { case .tests(.branch): return VText.listBranch; case .tests(.response): return VText.listResponse; default: return VText.listCase }
            }()
            wr.head(head)
            var n = 0
            let total = rows.count + p.unspecified.count
            for r in rows where n < 12 {
                n += 1
                let line = vRowLine(p, r, vs)
                rowLine(wr, vStateMark(r.state), line, picked: vp.pickRow[p.id] == r.key, tag: r.tag) { [weak self] in
                    guard let self, let d = self.code.current, let app = d.vApp, let screen = d.vScreen else { return }
                    self.openPart(app: app, screen: screen, part: p.id, name: p.name, row: r.key, change: d.vChange)
                }
            }
            for u in p.unspecified where n < 12 {
                n += 1
                let line = NSMutableAttributedString(attributedString: sa(vPlatformName(u.platform) + " " + (u.rel as NSString).lastPathComponent + ":\(u.line) ", SF.body, Pal.fg))
                line.append(sa(oneLine(u.excerpt, max: 80), SF.monoSmall, Pal.vInk2))
                rowLine(wr, .ring, line, picked: vp.pickRow[p.id] == "unspec:" + u.id, tag: nil) { [weak self] in
                    guard let self, let d = self.code.current, let app = d.vApp, let screen = d.vScreen else { return }
                    self.openPart(app: app, screen: screen, part: p.id, name: p.name, change: d.vChange)
                }
            }
            if total > 12 { wr.text(sa(VText.more(total - 12), SF.small, Pal.vInk3), gap: 0) }
            wr.space(16)
        }
        // 5: the verdict
        wr.head(VText.verdictHead)
        wr.text(vTierWords(vVerdict(p, vs), Fonts.ui, Pal.fg, para: sPara(1.5)), gap: 16)
        // 6: the scope
        wr.head(VText.scopeHead)
        let nameW: CGFloat = 96
        for (k, val) in vScopeLines(p, vs) {
            let y0 = wr.y
            let a = sa(k, Fonts.ui, Pal.vInk3)
            let b = sa(val, Fonts.ui, Pal.fg)
            let hb = textSize(b, wr.w - nameW).height
            wr.ops.append(.text(a, NSRect(x: wr.x, y: y0, width: nameW - 6, height: textSize(a, nameW - 6).height)))
            wr.ops.append(.text(b, NSRect(x: wr.x + nameW, y: y0, width: wr.w - nameW, height: hb)))
            wr.y = y0 + max(hb, 18) + 4
        }
        wr.space(12)
        // 7: the button
        let label: String = {
            switch p.verify {
            case .tests(.branch): return VText.btnBranches
            case .tests(.response): return VText.btnResponses
            case .tests: return VText.btnCases
            default: return VText.btnPart
            }
        }()
        // 7: the button, in the band fixed to the panel's bottom (11 5b)
        let bh: CGFloat = 28
        let br = NSRect(x: wr.x, y: 8, width: wr.w, height: bh)
        wr.footerH = bh + 16
        wr.footerOps.append(.fill(br, Pal.fg, 8))
        let la = attr(label, Pal.bg, SF.bodyBold), ka = VText.partOpenKey.map { attr($0, Pal.bg.withAlphaComponent(0.7), Fonts.uiMono) }
        let ks = ka?.size() ?? .zero
        wr.footerOps.append(.text(la, NSRect(x: br.minX + 12, y: br.minY + (bh - la.size().height) / 2, width: ka == nil ? br.width - 24 : br.width - 24 - ks.width - 8, height: la.size().height)))
        if let ka { wr.footerOps.append(.text(ka, NSRect(x: br.maxX - 12 - ks.width, y: br.minY + (bh - ks.height) / 2, width: ks.width + 2, height: ks.height))) }
        wr.footerClicks.append((br, { [weak self] in
            guard let self, let d = self.code.current, let app = d.vApp, let screen = d.vScreen else { return }
            self.openPart(app: app, screen: screen, part: p.id, name: p.name, change: d.vChange)
        }))
        if vTrace {
            vp.panelNote = VPanelNote(part: p.name, head: right ? head : VText.panelHead, sub: right ? sub : "-", footer: label)
        }
    }

    /// 11 5d: the part's name as the title, its kind under it in the kind's colour, then the description at body size
    /// (six lines at most; "… 続きを表示" opens the whole text, as w does)
    func layoutPanelTitle(_ p: VPart, _ wr: VOpWriter) {
        let nameFont = NSFont(descriptor: Fonts.codeBold.fontDescriptor, size: 15) ?? Fonts.codeBold
        wr.text(sa(breakable(p.name), nameFont, Pal.fg, sTightPara), gap: 2)
        var kind = VText.kindWords[vKindKey(p.kind)] ?? ""
        if let o = p.owner { kind += VText.dot + o }
        if p.tag == .new { kind += VText.addedNow }
        if p.verify.isNoBranch { kind += VText.noBranchMark }
        wr.text(sa(kind, Fonts.uiSmall, VTint(p.kind).band), gap: 8)
        if let l = p.label, !l.isEmpty {
            let ps = NSMutableParagraphStyle(); ps.lineHeightMultiple = 1.4; ps.lineBreakMode = .byWordWrapping
            // 11 5: **…** in bold, the marks dropped (the spec view's own inline rendering); "- " lines stay one per line
            let a = NSMutableAttributedString()
            mdInline(l, a, font: Fonts.ui, color: Pal.vInk2, para: ps)
            let full = textSize(a, wr.w).height, cap = linesH(a, 6)
            wr.text(a, maxLines: 6, gap: 4)
            if full > cap + 0.5 {
                let m = wr.text(sa(VText.showMore, Fonts.uiSmall, Pal.mMod), gap: 4)
                wr.clicks.append((m, { [weak self] in self?.peekSpecItem() }))
            }
        }
        wr.space(10)
    }

    /// One row of the panel's list: a mark, 8 pt, the text (two lines at most); click opens it.
    func rowLine(_ wr: VOpWriter, _ m: VMark, _ text: NSAttributedString, picked: Bool, tag: VTag?, _ act: @escaping () -> Void) {
        let a = NSMutableAttributedString(attributedString: text)
        if let t = tag { a.append(NSAttributedString(string: " ")); a.append(attr("\u{2009}" + (t == .changed ? VText.tagChanged : VText.tagNew) + "\u{2009}", Pal.bg, SF.chip)); a.addAttribute(.backgroundColor, value: Pal.fg, range: NSRange(location: a.length - (t == .changed ? VText.tagChanged : VText.tagNew).count - 2, length: (t == .changed ? VText.tagChanged : VText.tagNew).count + 2)) }
        let w = wr.w - 18
        let h = min(textSize(a, w).height, linesH(a, 2))
        let r = NSRect(x: wr.x - 4, y: wr.y - 3, width: wr.w + 8, height: h + 6)
        if picked { wr.ops.append(.fill(r, Pal.vTierSoft, 4)) }
        wr.ops.append(.mark(m, NSRect(x: wr.x, y: wr.y + 4, width: 10, height: 10), m == .ring ? 5 : 2))
        wr.ops.append(.text(a, NSRect(x: wr.x + 18, y: wr.y, width: w, height: h)))
        wr.clicks.append((r, act))
        wr.y += h + 7
    }
}

/// 11 5a: the board's scale, one for the whole viewer (prefs.json boardZoom)
enum VZoom {
    static let strip: CGFloat = 26
    static var pct = 100
    static let minPct = 40, maxPct = 200
    static var z: CGFloat { CGFloat(pct) / 100 }
}

extension VerifyPage {
    /// figure (100 %) → page
    func zf(_ r: NSRect) -> NSRect {
        guard zoom != 1, r.minY >= figY - 0.5 else { return r }
        return NSRect(x: r.minX * zoom, y: figY + (r.minY - figY) * zoom, width: r.width * zoom, height: r.height * zoom)
    }
    /// page → figure (100 %)
    func zb(_ q: NSPoint) -> NSPoint {
        guard zoom != 1, q.y >= figY else { return q }
        return NSPoint(x: q.x / zoom, y: figY + (q.y - figY) / zoom)
    }
    func zfp(_ q: NSPoint) -> NSPoint {
        guard zoom != 1, q.y >= figY else { return q }
        return NSPoint(x: q.x * zoom, y: figY + (q.y - figY) * zoom)
    }
}

/// 11 4: the six kinds' tints, in the legend's order (useCase and helper share one).
enum VTint: Int8, CaseIterable {
    case screen = 0, method, useCase, repository, api, appWide
    init(_ k: VPart.Kind) {
        switch k { case .screen: self = .screen; case .method: self = .method; case .useCase, .helper: self = .useCase
        case .repository: self = .repository; case .api: self = .api; case .appWide: self = .appWide }
    }
    /// the board's column (0-4) or the app-wide box
    init(column: Int) { self = column >= 5 ? .appWide : (VTint(rawValue: Int8(max(0, column))) ?? .screen) }
    var band: NSColor {
        switch self { case .screen: return Pal.vKindScreenBand; case .method: return Pal.vKindVMBand; case .useCase: return Pal.vKindUseCaseBand
        case .repository: return Pal.vKindRepoBand; case .api: return Pal.vKindAPIBand; case .appWide: return Pal.vKindAppBand }
    }
    var fill: NSColor {
        switch self { case .screen: return Pal.vKindScreenFill; case .method: return Pal.vKindVMFill; case .useCase: return Pal.vKindUseCaseFill
        case .repository: return Pal.vKindRepoFill; case .api: return Pal.vKindAPIFill; case .appWide: return Pal.vKindAppFill }
    }
    var name: String { VText.tintNames[Int(rawValue)] }
}

func vKindKey(_ k: VPart.Kind) -> String {
    switch k { case .screen: return "screen"; case .method: return "method"; case .useCase: return "useCase"; case .helper: return "helper"; case .repository: return "repository"; case .api: return "api"; case .appWide: return "appWide" }
}

/// 5.9 step 3's implementation line.
func vImplLine(_ p: VPart) -> String {
    if p.kind == .api {
        let titles = p.rows.filter { $0.kind == .response }.map { $0.title }
        let shown = titles.count > 8 ? titles.prefix(8).joined(separator: VText.dot) + VText.dot + VText.moreKinds(titles.count - 8) : titles.joined(separator: VText.dot)
        return VText.responsesDefined(titles.count, shown)
    }
    if p.kind == .screen { return VText.layoutFile(p.name) }
    let parts = vPlatforms.compactMap { q in p.impl[q].map { VText.implLinesOne(vPlatformName(q), $0.endLine - $0.startLine + 1) } }
    return parts.isEmpty ? VText.implUnmeasured : VText.implLines(parts)
}

/// 5.9 step 4: one row in the panel's list.
func vRowLine(_ p: VPart, _ r: VRow, _ vs: VScreen) -> NSAttributedString {
    let a = NSMutableAttributedString()
    switch r.kind {
    case .branch:
        if r.platforms.isEmpty {
            a.append(sa(vKVLine(r.when) + " → ", SF.body, Pal.fg)); a.append(sa(VText.excludedWhy(r.why), SF.bodyBold, Pal.fg))
        } else {
            a.append(sa(vKVLine(r.when) + " → ", SF.body, Pal.fg)); a.append(sa(vKVLine(r.then), SF.bodyBold, Pal.fg))
        }
    case .note:
        a.append(sa((r.notes ?? "") + " → ", SF.body, Pal.fg)); a.append(sa(VText.excludedPlain, SF.bodyBold, Pal.fg))
    case .excluded:
        a.append(sa(r.title + " → ", SF.body, Pal.fg)); a.append(sa(VText.excludedSpec, SF.bodyBold, Pal.fg))
    case .unitCase, .uiCase:
        a.append(sa(r.title, SF.body, Pal.fg))
        if let n = r.notes { a.append(sa(" — " + oneLine(n, max: 80), SF.body, Pal.vInk2)) }
    case .response:
        let st: String
        switch r.state {
        case .verified: st = r.responseOf.map { VText.respCoveredBy($0.method) } ?? VText.respCovered
        case .excluded: st = VText.excludedPlain
        case .broken: st = VText.respUncovered
        default: st = VText.unmeasured
        }
        a.append(sa(r.title + " → ", SF.body, Pal.fg)); a.append(sa(st, SF.bodyBold, Pal.fg))
    }
    return a
}

// MARK: - words (every Japanese string of VerifyBoard / VerifyPart / VerifyLegend lives here)

enum VText {
    static let dot = "・"
    /// 03 15.5: the help's last line, under its rows: the last key or button pressed and the action it is on the page
    /// (its id, the name keys.json writes; なし when none), before any press まだありません
    static let lastInputHead = "最後に受けた入力: "
    static func lastInput(_ label: String?, _ id: String?) -> String {
        guard let label else { return lastInputHead + "まだありません" }
        if id == nil, label.hasSuffix(" …") { return lastInputHead + label + " → 続くキーを待つ" }       // 15.11
        return lastInputHead + label + " → " + (id ?? "なし")
    }
    /// 12 2.1 (6i): the status bar's notice of a refusal on another project's tab
    static let foreignRefused = "別のプロジェクトのタブでは使えません"
    static let chatPlaceHidden = "チャットの欄が低く、入力欄が隠れているので足せません"     // 12 12.3 (I9): the band alone
    static let chatPlaceNoPointer = "ポインタの下に足せる場所がありません"     // 12 12 (I9b): a button over nothing to add
    static func listMore(_ xs: [String], max n: Int) -> String {
        xs.count <= n ? xs.joined(separator: dot) : xs.prefix(n).joined(separator: dot) + " ほか \(xs.count - n) 件"
    }
    // 5.6 captions
    static func scopeRealMock(_ m: String, _ ops: String) -> String { "\(m) のテスト範囲: 範囲内は実コードで動き、\(ops) はモック" }
    static func scopeReal(_ m: String) -> String { "\(m) のテスト範囲: 範囲内は実コードで動く" }
    static func scopeNoRecord(_ m: String) -> String { "\(m) のテスト範囲（記録なし）: 生成の仕様では HTTP だけがモック" }
    static func callersOne(_ m: String) -> String { "\(m) のテスト範囲内で、実コードのまま実行される" }
    static func callersMany(_ m: String, _ n: Int) -> String { "\(m) ほか \(n) 件のテスト範囲内で、実コードのまま実行される" }
    static let callersUnknown = "記録のテスト範囲内で、実コードのまま実行される（呼び出し元は不明）"
    static func unitScope(_ n: String) -> String { "単体テストの範囲: \(n) のみ" }
    static func noneUnspec(_ c: String) -> String { "検証なし: どのテストでも実行されない分岐がある（\(c)）" }
    static let noneNoTests = "検証なし: 専用のテストがない"
    static func responseScope(_ n: Int, _ m: String) -> String { "レスポンスのカバレッジ: 定義された \(n) 種を \(m) の分岐と照合する" }
    static func responseScopeAny(_ n: Int) -> String { "レスポンスのカバレッジ: 定義された \(n) 種を分岐と照合する" }
    static func appScope(_ n: String) -> String { "共通処理テストの範囲: \(n) のみ" }
    static let screenScope = "画面テストの範囲: 画面から Repository まで実コード"
    static let noBranchScope = "分岐なし: 専用のテストはない"
    static let unmeasuredScope = "未計測: 記録がない"
    // pages, tabs, status (2.4, 2.7, 8.1)
    static let ellipsis = "…"
    static let boardName = "構成図"
    static let partName = "部品の詳細"
    static func tabBoard(_ s: String) -> String { "\(s) 構成図" }
    static func tabPart(_ s: String, _ n: String) -> String { "\(s) › \(n)" }
    static var boardKeys: String { KeyText.list([(KeyText.k(.boardToggle), "で閉じる"), (KeyText.k(.legendOpen), "で凡例")], open: "（", close: "）") }
    static var partKeys: String { KeyText.list([(KeyText.k(.boardToggle), "で構成図"), (KeyText.k(.legendOpen), "で凡例")], open: "（", close: "）") }
    static let loading = "読み込み中…"
    static let changedOnlyOn = "変更箇所のみ"
    static func relatedOnlyOn(_ total: Int, _ shown: Int) -> String { "関連する部品のみ（\(total) 件中 \(shown) 件）" }   // 11 5i
    static var boardMapOn: String { KeyText.fill("全体図 · «board.map» で戻る") ?? "全体図" }     // 11 5l
    static var freeLookOn: String? { KeyText.fill("«board.freeLook» を離すと戻る") }               // 11 5n
    static func boardFailed(_ rel: String) -> String { "構成図を作れません: 画面の spec として読めません（\(rel)）。ファイルが無い、JSON が壊れている、または画面の spec ではありません。" + (KeyText.fill("«board.toggle» で閉じます。") ?? "") }
    static func partFailed(_ rel: String) -> String { "部品の詳細を作れません: 画面の spec として読めません（\(rel)）。ファイルが無い、JSON が壊れている、または画面の spec ではありません。" }
    static func partGone(_ n: String) -> String { "この部品は spec にありません（\(n)）。spec が変わった可能性があります。" + (KeyText.fill("«board.toggle» で構成図へ。") ?? "") }
    // the board (4.8, 5.2, 5.4, 5.5)
    static let showMore = "… 続きを表示"
    static let zoomFit = "全体"
    static var sideNavHide: String { "左の一覧を隠す" + KeyText.paren(KeyText.k(.columnNav)) }      // 11 1.1
    static var sideNavShow: String { "左の一覧を出す" + KeyText.paren(KeyText.k(.columnNav)) }
    static var sideRailHide: String { "右の列を隠す" + KeyText.paren(KeyText.k(.columnRail)) }
    static var sideRailShow: String { "右の列を出す" + KeyText.paren(KeyText.k(.columnRail)) }
    static var colsNav: String { KeyText.lead(KeyText.k(.columnNav), "一覧") }
    static var colsRail: String { KeyText.lead(KeyText.k(.columnRail), "チェーン") }
    static let colTitles = ["画面", "ViewModel", "UseCase・ヘルパークラス", "Repository", "API（OpenAPI）"]
    static let tierNames = ["対処が必要", "確認が必要", "未計測", "検証済み"]
    static let staleWord = "古い"
    static let excludedName = "検証対象外"
    static let tintNames = ["画面", "ViewModel", "UseCase・ヘルパークラス", "Repository", "API", "アプリ全体"]
    static let appWide = "アプリ全体"
    static let bandTitle = "アプリ全体: 画面のテスト範囲に含まれない部品"
    static let boardNotPlaced = "構成図を配置できませんでした。"
    static let restGroup = "契約のないメソッド"
    static func restLine(open: Bool, _ n: Int, noBranch a: Int, unmeasured b: Int) -> String {
        var parts: [String] = []
        if a > 0 { parts.append("分岐なし \(a)") }
        if b > 0 { parts.append("未計測 \(b)") }
        return (open ? "▾ " : "▸ ") + "契約のないメソッド \(n) 件（\(parts.joined(separator: dot))）"
    }
    static let noBranch = "分岐なし"
    static let unmeasured = "未計測"
    static func partCount(_ n: Int, none: Int) -> String { none > 0 ? "部品 \(n)（うち検証なし \(none)）" : "部品 \(n)" }
    static let changedOnlyButton = "変更箇所のみ表示"
    static let relatedOnlyButton = "関連する部品のみ表示"
    static let noChangedParts = "この画面に変更箇所はありません"
    /// 11 5m: where attention.next went, in the band (the board's red parts, the left list's new changes)
    static func attnParts(_ n: Int, _ total: Int) -> String { "赤の部品 \(n) / \(total)" }
    static func attnChanges(_ n: Int, _ total: Int) -> String { "新しい変更 \(n) / \(total)" }
    static let attnWrapped = "最初に戻りました"
    static func totalsLead(_ n: Int) -> String { "分岐・ケース・レスポンス \(n) 件:" }
    static let stateNames = ["検証済み", "テストが効いていない", "検証対象外", "仕様にない分岐", "未計測", "テストなし・失敗"]
    static let boardIntro = "各部品は、上段が実装、下段がその実装の検証（テスト）。下段の小さな四角は、分岐 1 件ごとの検証状態を表す（青は、仕様・テスト・検出・最新の 4 項目が揃った「検証済み」）。"
    static func platformSentence(_ names: [String]) -> String {
        switch names.count {
        case 0: return ""
        case 1: return "テストは \(names[0]) で実行する。"
        default: return "テストは \(names.joined(separator: dot)) の \(names.count) プラットフォームで実行する。"
        }
    }
    static func changeLine(_ l: String) -> String { "変更: \(l)" }
    static let fileMissing = "（ファイルがありません）"
    static let tagChanged = "変更"
    static let tagNew = "新規"
    static let noCases = "ケースなし"
    static func noCasesDense(_ name: String) -> String { "\(name): ケースなし" }
    static let byCallers = "呼び出し元のテストで検証"
    static func callerScope(_ first: String, more: Int) -> String { more > 0 ? "\(first) ほか \(more) 件のテスト範囲内" : "\(first) のテスト範囲内" }
    static let callerUnknown = "記録のテスト範囲内（呼び出し元は不明）"
    static let noneName = "検証なし"
    static func noneUnspecLine(_ c: String) -> String { "仕様にない分岐: \(c)" }
    static let noneNoTestsNote = "専用のテストがない"
    static func noneDense(_ c: String) -> String { c.isEmpty ? "検証なし" : "検証なし（仕様にない分岐: \(c)）" }
    static let noBranchNote = "専用のテストはない"
    static let noRecord = "記録がない"
    static func moreMarks(_ n: Int) -> String { "+\(n)" }
    // the record row (8.2)
    static let records = "記録"
    static func recFresh(_ p: String, _ h: String, _ at: String) -> String { "\(p) ハッシュ \(h) · \(at)" }
    static func recStale(_ p: String, _ at: String) -> String { "\(p) 古い（\(at)）" }
    static func recMissing(_ p: String) -> String { "\(p) なし" }
    static func recUnreadable(_ p: String) -> String { "\(p) 読めない" }
    static func mutFresh(_ at: String, cut: Bool) -> String { " · 検出 \(at)" + (cut ? "（打ち切り）" : "") }
    static let mutStale = " · 検出 古い"
    static let mutMissing = " · 検出 なし"
    static let mutUnreadable = " · 検出 読めない"
    // notices (8.3)
    static func noticeGitFailed(_ f: String) -> String { "git からの読み取りに失敗しました（\(f)）。図の一部が欠けている可能性があります。自動で読み直します。" }
    static func boardGitFailed(_ f: String) -> String { "構成図を作れません: git からの読み取りに失敗しました（\(f)）。自動で読み直します。" + (KeyText.fill("«board.toggle» で閉じます。") ?? "") }
    static func partGitFailed(_ f: String) -> String { "部品の詳細を作れません: git からの読み取りに失敗しました（\(f)）。自動で読み直します。" }
    static func partGoneGit(_ f: String) -> String { "この部品を表示できません: git からの読み取りに失敗しました（\(f)）。自動で読み直します。" + (KeyText.fill("«board.toggle» で構成図へ。") ?? "") }
    static let noticeNoStore = "検証の記録がありません。「検出」と「最新」は未計測です。記録は jsonui-test verify run で作成します（検出は jsonui-test verify mutate）。"
    static func noticeSomeMissing(_ ps: String) -> String { "記録がありません（\(ps)）。jsonui-test verify run で作成します。" }
    static func noticeStale(_ p: String, _ n: Int, _ files: String) -> String { "記録が古い（\(p)）: 入力ファイル \(n) 件が変わっています（\(files)）。jsonui-test verify run で更新します。" }
    static func noticeMutMissing(_ p: String) -> String { "検出の記録がありません（\(p)）。jsonui-test verify mutate で作成します。" }
    static func noticeMutStale(_ p: String) -> String { "検出の記録が古い（\(p)）: 入力ファイルが変わっています。jsonui-test verify mutate で更新します。" }
    static func noticeCut(_ p: String) -> String { "ミューテーションテストは時間の上限で打ち切られています（\(p)）。残りの分岐の「検出」は未計測です。" }
    static func noticeApi(_ p: String, _ f: String) -> String { "OpenAPI の文書が記録と違います（\(p): \(f)）。API のレスポンスは未計測です。jsonui-test verify run で更新します。" }
    static let noticeAppMissing = "アプリ全体の部品（app contracts spec）の記録がありません。jsonui-test verify run で作成します。"
    static func noticeAppStale(_ p: String, _ n: Int, _ files: String) -> String { "アプリ全体の部品の記録が古い（\(p)）: 入力ファイル \(n) 件が変わっています（\(files)）。jsonui-test verify run で更新します。" }
    static let noticeNoContracts = "この spec には branchContracts がありません。ViewModel のメソッドは「契約のないメソッド」にまとめています。"
    static let noticeNoDataFlow = "この spec には dataFlow がありません。構成図に出せる部品は画面とヘルパークラスだけです。"
    static func moreFiles(_ first: String, _ n: Int) -> String { n > 0 ? "\(first) ほか \(n) 件" : first }
    // 5.7 hover, 6.1 row names, 6.7 hints, peek titles
    static var hoverButton: String { "変更箇所のみ表示" + KeyText.paren(KeyText.k(.boardChangedOnly)) }
    static var hoverRelated: String { "関連する部品のみ表示" + KeyText.paren(KeyText.k(.boardRelatedOnly)) }   // 11 5i
    static var changedOnlyKey: String? { KeyText.k(.boardChangedOnly) }   // drawn on the button (5.2)
    static var relatedOnlyKey: String? { KeyText.k(.boardRelatedOnly) }   // drawn on the related-only button (11 5i)
    static var partOpenKey: String? { KeyText.k(.itemOpen) }               // drawn on the part button (11 5b)
    static func hoverMark(_ part: String, _ row: String, _ state: String) -> String { "\(part) \(row): \(state)" }
    static func hoverUnspec(_ part: String, _ at: String, _ p: String) -> String { "\(part) \(at): 仕様にない分岐（\(p)）" }
    static func rowBranch(_ n: String) -> String { "分岐 \(n)" }
    static func rowCase(_ n: String) -> String { "ケース \(n)" }
    static func rowResponse(_ n: String) -> String { "レスポンス \(n)" }
    static func rowExcluded(_ n: String) -> String { "\(n)（検証対象外）" }
    static func rowElsewhere(_ op: String, _ st: String) -> String { "\(op) · \(st)（別のテストで検証）" }
    static let noTests = "テストがありません"
    static var hintPick: String? { KeyHints.boardPick }
    static var hintPart: String? { KeyText.fill("«item.open» → 部品の詳細") }
    static var hintToggle: String? { KeyText.fill("«item.open» → 開閉") }
    static var hintSpec: String? { KeyText.fill("«item.open» → spec の行") }
    static func hintTo(_ s: String) -> String? { KeyText.k(.itemOpen).map { "\($0) → \(s)" } }
    static func hintDetail(_ n: String) -> String? { KeyText.k(.itemOpen).map { "\($0) → \(n) の詳細" } }
    static func hintB(_ at: String, more: Int) -> String? { KeyText.k(.jumpBinding).map { "\($0) → \(at)" + (more > 0 ? " ほか \(more)" : "") } }
    static var hintBFind: String? { KeyText.fill("«jump.binding» → 実装を探す") }
    static var hintT: String? { KeyText.fill("«jump.test» → テスト") }
    /// the parts there are, by "  ·  "; "" when none
    static func hintJoin(_ p: String?...) -> String { p.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "  ·  ") }
    static func implTitle(_ n: String) -> String { "\(n) の実装" }
    static func rowImplTitle(_ n: String, _ r: String) -> String { "\(n) \(r) の実装" }
    static func rowTestTitle(_ n: String, _ r: String) -> String { "\(n) \(r) のテスト" }
    static func testTitle(_ n: String) -> String { "\(n) のテスト" }
    static func jsonLine(_ n: Int) -> String { "（JSON 行 \(n)）" }
    static func codeAt(_ f: String, _ n: Int) -> String { "（\(f):\(n)）" }
    static let peekKinds: [String: String] = ["part": "部品", "vgroup": "契約のないメソッド", "parthead": "部品", "section": "節", "text": "説明",
        "vunspec": "仕様にない分岐", "vmutant": "ミュータント", "vnoise": "数えていない分岐", "vcaller": "呼び出し元", "fold": "ほか", "vtitle": "部品", "vtext": "説明"]
    static let peekRow = ["branch": "分岐", "unitCase": "ケース", "uiCase": "ケース", "response": "レスポンス", "excluded": "検証対象外の行"]
    // 5.9 the panel on the board
    static let panelHead = "選択中の部品"
    static let panelNone = "部品を選ぶと、ここに実装と検証が出ます"
    // 11 5k: the pane's second line with a right-clicked part, board.deselect's key to go back (nil: no key)
    static var panelBack: String? { KeyText.fill("«board.deselect» で戻る") }
    static let panelRightHead = "右クリックした部品"
    static let panelSelNone = "なし"
    static func panelSelOf(_ n: String) -> String { "選択中: " + n + KeyText.paren(panelBack) }
    // 11 5n: the pane while board.freeLook is held: its heading, and the second line without the way back (Esc does
    // not take it back; the band says how)
    static let panelPeekHead = "ポインタの下の部品"
    static func panelSelOnly(_ n: String) -> String { "選択中: " + n }
    static let kindWords: [String: String] = ["screen": "画面（レイアウト）", "method": "ViewModel のメソッド", "useCase": "UseCase", "helper": "ヘルパークラス",
        "repository": "Repository", "api": "API（OpenAPI の定義）", "appWide": "アプリ全体"]
    static let kindShort: [String: String] = ["screen": "画面", "method": "ViewModel", "useCase": "UseCase", "helper": "ヘルパークラス", "repository": "Repository", "api": "API", "appWide": "アプリ全体"]
    static let addedNow = "（今回の変更で追加）"
    static let noBranchMark = "（分岐なし）"
    static let implHead = "実装"
    static let verifyHead = "検証"
    static func implLines(_ parts: [String]) -> String { parts.joined(separator: dot) }
    static func implLinesOne(_ p: String, _ n: Int) -> String { "\(p) \(n) 行" }
    static func responsesDefined(_ n: Int, _ list: String) -> String { "定義されたレスポンス \(n) 種（\(list)）" }
    static func moreKinds(_ n: Int) -> String { "ほか \(n) 種" }
    static func layoutFile(_ n: String) -> String { "レイアウト \(n)" }
    static let implUnmeasured = "実装の範囲は未計測"
    static let verifyNames: [String: String] = ["tests.branch": "分岐テスト（branchContracts）", "tests.unit": "単体テスト（unitContracts）", "tests.screen": "画面テスト",
        "tests.response": "レスポンスのカバレッジ（contracts coverage）", "tests.appUnit": "共通処理テスト（app contracts spec の unitContracts）",
        "byCallers": "呼び出し元のテストで検証", "none": "検証なし", "noBranch": "分岐なし", "unmeasured": "未計測"]
    static let responseNote = "定義されたレスポンスごとに、対応する分岐があるかを確認する"
    static func callersNote(_ names: String) -> String { "専用のテストはない。\(names) のテスト範囲内で実行される" }
    static let callersUnknownNote = "専用のテストはない。記録の上では、どれかのテストの範囲内で実行される（呼び出し元は spec の線から決まらない）"
    static let noneMethodNote = "分岐の仕様（branchContracts）がない"
    static let noneOtherNote = "専用の単体テスト（unitContracts）がない"
    static let unmeasuredNote = "記録がないので、分岐の有無とテスト範囲は分からない"
    static func countsEven(_ r: Int, _ unit: String, _ p: Int, _ t: Int) -> String { "\(r) \(unit) × \(p) プラットフォーム ＝ \(t) テスト" }
    static func countsUneven(_ r: Int, _ unit: String, _ t: Int) -> String { "\(r) \(unit)・\(t) テスト（プラットフォームを限定した\(unit)がある）" }
    static func countsExcluded(_ x: Int, _ unit: String) -> String { "（検証対象外の \(x) \(unit)はテストなし）" }
    static let unitBranch = "分岐", unitCase = "ケース", unitResponse = "レスポンス"
    static let listBranch = "分岐の仕様（レビュー対象）"
    static let listCase = "ケースの仕様（レビュー対象）"
    static let listResponse = "レスポンスの定義（レビュー対象）"
    static let listUnspec = "仕様にない分岐（レビュー対象）"
    static let excludedSpec = "検証対象外（spec で除外）"
    static let excludedPlain = "検証対象外"
    static func excludedWhy(_ w: String) -> String { "検証対象外（\(w)）" }
    static let respCovered = "対応する分岐あり"
    static func respCoveredBy(_ m: String) -> String { "対応する分岐あり（\(m)）" }
    static let respUncovered = "対応する分岐がない"
    static func more(_ n: Int) -> String { "ほか \(n) 件" }
    static func onlyCallers(_ c: String) -> String { "専用の仕様はない。\(c) のテストが、この部品をモックにせず実コードのまま実行する。" }
    static let onlyNoSpec = "専用の仕様はない。"
    static let verdictHead = "検証結果"
    static func verdictAll(_ n: Int, _ unit: String) -> String { "\(n) \(unit)すべて検証済み" }
    static func verdictMixed(_ n: Int, _ unit: String, _ parts: String) -> String { "\(n) \(unit): \(parts)" }
    static func verdictUnspec(_ c: String) -> String { "仕様にない分岐 \(c)" }
    static let scopeHead = "テスト範囲"
    static let scopeReal = "実コードで動く", scopeMock = "モック", scopeOut = "範囲外"
    static let realUnmeasured = "未計測（生成の仕様では HTTP だけがモック）"
    static let realNone = "なし（定義と分岐の照合のみ）"
    static func mockLine(_ op: String, _ sc: String) -> String { sc.isEmpty ? "\(op) のレスポンス" : "\(op) のレスポンス（\(sc)）" }
    static let mockNone = "なし（通信しない）"
    static let outScreen = "画面の描画は画面テスト"
    static func outApp(_ s: String) -> String { "\(s) は共通処理テストで検証" }
    static let outNone = "なし"
    static let btnBranches = "分岐の一覧と検証結果を開く"
    static let btnCases = "ケースの一覧と検証結果を開く"
    static let btnResponses = "レスポンスの一覧と検証結果を開く"
    static let btnPart = "部品の詳細を開く"
    // 6 the part detail
    static func tagChangedLong() -> String { "今回の変更あり" }
    static func tagNewLong() -> String { "今回の変更で追加" }
    static let codeHint = "コードを読むのは、検証が不十分な分岐の該当箇所だけでよい"
    static let fromSpec = "テストは spec から生成"
    static let fromSpecInline = "テストは spec から生成（branchContracts）"
    static func recLine(_ p: String, _ h: String, _ at: String, _ counts: String) -> String { "\(p): ハッシュ \(h) · \(at) · \(counts)" }
    static func recLineNoHash(_ p: String, _ at: String, _ counts: String) -> String { "\(p): \(at) · \(counts)" }
    static func recLineStale(_ p: String, _ n: Int, _ at: String) -> String { "\(p): 記録が古い（入力ファイル \(n) 件が変更）· \(at)" }
    static func recLineMissing(_ p: String) -> String { "\(p): 記録なし" }
    static func recLineUnreadable(_ p: String) -> String { "\(p): 記録を読めない" }
    static func recLineNoResult(_ p: String) -> String { "\(p): 結果なし" }
    static func recLineApi(_ p: String, _ h: String, _ at: String) -> String { "\(p): ハッシュ \(h) · \(at)" }
    static func recLineApiStale(_ p: String, _ f: String) -> String { "\(p): OpenAPI の文書が記録と違う（\(f)）。レスポンスは未計測" }
    static func passedAll(_ n: Int) -> String { "\(n) テスト成功" }
    static func passedSome(_ ok: Int, _ ng: Int) -> String { "\(ok) 成功・\(ng) 失敗" }
    static func uiPassedAll(_ n: Int) -> String { "\(n) 成功" }
    static func skippedN(_ n: Int) -> String { "・\(n) スキップ" }
    static func noTestN(_ n: Int) -> String { "・\(n) テストなし" }
    static func breakdown(_ n: Int, _ unit: String) -> String { "\(n) \(unit)の内訳" }
    static func byUnitCount(_ n: Int) -> String { "別のテストで検証（by: unit）\(n) 件" }
    static let secBranches = "分岐の一覧"
    static let secByUnit = "別のテストで検証（by: unit）"
    static let secUnspec = "仕様にない分岐"
    static let secMutants = "検出されなかったミュータント"
    static let secNoise = "雑音として数えていない分岐"
    static let secCases = "ケースの一覧"
    static let secUICases = "ケースの一覧（画面テスト）"
    static let secResponses = "レスポンスの一覧"
    static let secCallers = "呼び出し元のテスト"
    static let nothingListed = "この部品には、一覧に出す分岐もケースもない。"
    static let branchesIntro = "レビューで読むのは「条件」と「期待結果」だけ。右の 4 項目がすべて揃っていれば、その分岐は検証済み。"
    static func fourItems(_ test: String) -> String { "4 項目: 仕様（spec に定義がある）／テスト（\(test)）／検出（ミューテーションテスト: わざとバグを入れるとテストが失敗する）／最新（最新の実装と同じハッシュでテストが成功している）" }
    static func testGenerated(_ ps: String) -> String { "\(ps) 用を生成済み" }
    static func testExists(_ ps: String) -> String { "\(ps) 用のテストがある" }
    static let casesIntro = "レビューで読むのは「ケース」と「意図」だけ。右の 4 項目がすべて揃っていれば、そのケースは検証済み。"
    static let uiIntro = "画面テストはミューテーションテストの対象外。四角は最新の結果だけを表す（青: 成功、赤: 失敗、グレーの枠: 未実行）。"
    static let respIntro = "定義されたレスポンスごとに、対応する分岐があるかを確認する。青い四角は、対応する分岐があるレスポンスを表す。"
    static let byUnitIntro = "別のテスト（単体テスト）で検証されているため、分岐テストを作らない結果。四角にも数にも入れない。"
    static let callersIntro = "専用のテストはない。次のメソッドのテストが、この部品をモックにせず実コードのまま実行する。"
    static let unspecIntro = "コードに分岐があるのに spec に定義がなく、どのテストでも実行されない。テストの追加か、分岐の削除を依頼する。"
    static let mutantsIntro = "この部品の範囲に入れたバグのうち、どのテストも失敗しなかったもの。"
    static let headBranch = ["", "条件", "期待結果", "仕様\tテスト\t検出\t最新"]
    static let headCase = ["", "ケース", "意図", "仕様\tテスト\t検出\t最新"]
    static let headUI = ["", "ケース", "最新の結果"]
    static let headResp = ["", "ステータス", "状態", "対応する分岐"]
    static let headByUnit = ["操作", "ステータス", "理由"]
    static let headCallers = ["呼び出し元", "分岐テスト"]
    static let headUnspec = ["", "場所", "種類", "コード", ""]
    static let headMutants = ["演算子", "場所", "変更", "結果", ""]
    static let headNoise = ["場所", "種類", "コード", "理由"]
    static func alsoLine(_ s: String) -> String { "alsoStatuses: \(s)" }
    static func exclCond(_ op: String, _ st: String) -> String { "excludedOutcomes = \(op) · \(st)" }
    static func unreachedCond(_ op: String) -> String { "unreachedOps = \(op)" }
    static let exclNote = "検証対象外（note だけの行）"
    static func byLine(_ b: String) -> String { "by = \"\(b)\"" }
    static let capAll = "4 項目すべて OK"
    static let capDetect = "「検出」が欠けている"
    static let capExcludedNoTest = "検証対象外（テストなし）"
    static func capNoTest(_ ps: String) -> String { ps.isEmpty ? "テストがない" : "テストがない: \(ps)" }
    static func capFailed(_ ps: String) -> String { "最新の実行で失敗: \(ps)" }
    static func capUnmeasured(_ items: String) -> String { "未計測: \(items)" }
    static let itemNames = ["仕様", "テスト", "検出", "最新"]
    static let naSuffix = "（適用できるミューテーションがない）"
    static let dash = "—"
    static func uiChip(_ p: String, _ st: String) -> String { "\(p) \(st)" }
    static let uiOK = "成功", uiNG = "失敗", uiNone = "未実行"
    static func branchOf(_ m: String, _ n: Int) -> String { "\(m) 分岐 \(n)" }
    static let unspecKinds: [String: String] = ["if-then": "if の中", "if-else": "else の中", "if-implicit-else": "if が成り立たないとき（else なし）",
        "switch-case": "switch の case", "switch-default": "switch の default", "guard-else": "guard の else", "catch": "catch",
        "ternary-then": "三項演算子の真の側", "ternary-else": "三項演算子の偽の側", "logical-rhs": "&& ・ || の右辺", "closure": "クロージャ",
        "line-partial": "行の一部（どの側かは分からない）"]
    static let unreachable = "（到達しない前提）"
    static func unspecCount(_ n: Int, _ c: String) -> String { c.isEmpty ? "\(n)" : "\(n)（\(c)）" }
    static let operators: [String: String] = ["guard_off": "guard_off（早期 return を無効にする）", "cond_negate": "cond_negate（条件を反転する）",
        "rel_swap": "rel_swap（比較演算子を入れ替える）", "logic_swap": "logic_swap（&& と || を入れ替える）", "literal": "literal（定数を入れ替える）",
        "field_drop": "field_drop（状態の書き込みを 1 つ落とす）", "call_drop": "call_drop（呼び出しを 1 つ落とす）"]
    static let mutSurvived = "テストで実行されたが、どのテストも失敗しない"
    static let mutNoCoverage = "どのテストも実行しない"
    static func moreItems(_ n: Int) -> String { "… ほか \(n) 件" }
    // 6.5, 6.6 the part detail's panel
    static let scopeIntro = "このテストが実コードで動かす部品と、モックに置き換える部分。"
    static func scopeEmph(_ row: String) -> String { "\(row) のテストで実行される部品を強調している（spec の操作と構成図の線から推定）。" }
    static let inScope = "範囲内: 実コードで動く"
    static func runBy(_ row: String) -> String { "\(row) で実行" }
    static let mockFrom = "↓ ここから先はモック"
    static let mockWord = "モック"
    static let notCalled = "呼ばれない"
    static let outOfScope = "範囲外: 別のテストで検証"
    static let outScreenL = "画面の描画", outScreenR = "画面テスト"
    static func outAppL(_ s: String) -> String { "\(s) の共通処理" }
    static let outAppR = "共通処理テスト"
    static let selBranch = "選択中の分岐の検証結果", selCase = "選択中のケースの検証結果", selResponse = "選択中のレスポンスの検証結果"
    static let pickRowHint = "行を選ぶと、ここに検証結果が出ます"
    static let mutationHead = "ミューテーション"
    static func mutYes(_ p: String, _ op: String, _ at: String) -> String { "\(p): \(op) \(at)" }
    static func mutBeforeAfter(_ b: String, _ a: String) -> String { "「\(b)」→「\(a)」" }
    static func mutNo(_ p: String, _ n: Int) -> String { "\(p): 試したミュータント \(n) 件のどれでも、この行のテストは失敗しなかった" }
    static func mutNA(_ p: String) -> String { "\(p): 未計測（適用できるミューテーションがない）" }
    static func mutUnknown(_ p: String) -> String { "\(p): 未計測（未実行）" }
    static func mutNoRecord(_ p: String) -> String { "\(p): 未計測（記録がない）" }
    static func mutOld(_ p: String) -> String { "\(p): 未計測（記録が古い）" }
    static func mutBad(_ p: String) -> String { "\(p): 未計測（記録を読めない）" }
    static let bugHead = "バグを入れた結果"
    static func chipFailed(_ p: String) -> String { "\(p) 失敗" }
    static func chipPassed(_ p: String) -> String { "\(p) 成功のまま" }
    static func chipNoTest(_ p: String) -> String { "\(p) テストなし" }
    static func chipUnmeasured(_ p: String) -> String { "\(p) 未計測" }
    static func allFailed(_ n: Int, _ one: String) -> String { n == 1 ? "\(one) で失敗（バグを検出できている）" : "\(n) プラットフォームとも失敗（バグを検出できている）" }
    static func allPassed(_ n: Int, _ one: String) -> String { n == 1 ? "\(one) で成功のまま（バグを検出できていない）" : "\(n) プラットフォームとも成功のまま（バグを検出できていない）" }
    static let allNoTest = "検証していない"
    static let allUnmeasured = "未計測"
    static func mixed(_ parts: [String]) -> String { parts.joined(separator: " ／ ") }
    static func mixedPart(_ label: String, _ ps: String) -> String { "\(label): \(ps)" }
    static let wFailed = "失敗", wPassed = "成功のまま", wNoTest = "テストなし", wUnmeasured = "未計測"
    static let mutRunHead = "ミューテーションの実行"
    static func mutRunAt(_ p: String, _ at: String, cut: Bool) -> String { "\(p) \(at)" + (cut ? "（時間の上限で打ち切り。残りは未計測）" : "") }
    static func mutRunMissing(_ p: String) -> String { "\(p) 記録なし" }
    static func mutRunOld(_ p: String) -> String { "\(p) 記録が古い" }
    static func mutRunBad(_ p: String) -> String { "\(p) 記録を読めない" }
    static let lastRunHead = "最新の実行"
    static func runOK(_ p: String, _ h: String, _ at: String) -> String { "\(p): 成功（ハッシュ \(h)、\(at)）" }
    static func runNG(_ p: String, _ h: String, _ at: String) -> String { "\(p): 失敗（ハッシュ \(h)、\(at)）" }
    static func runNoTest(_ p: String) -> String { "\(p): テストがない" }
    static func runSkipped(_ p: String) -> String { "\(p): スキップ" }
    static func runOld(_ p: String, _ at: String) -> String { "\(p): 記録が古い（\(at) の結果。入力ファイルが変わっている）" }
    static func runMissing(_ p: String) -> String { "\(p): 記録なし" }
    static func runBad(_ p: String) -> String { "\(p): 記録を読めない" }
    static func runNotInRecord(_ p: String) -> String { "\(p): 記録にこの行がない" }
    static let runNoBranchTest = "この分岐のテストはない"
    static func uiRun(_ p: String, _ st: String, _ at: String) -> String { at.isEmpty ? "\(p): \(st)" : "\(p): \(st)（\(at)）" }
    static let fourHead = "4 項目"
    static let exclHead = "除外理由"
    static func byColon(_ b: String) -> String { "by: \(b)" }
    static let noteOnly = "note だけの行"
    static let alsoHead = "alsoStatuses"
    static let specHead = "spec の該当箇所"
    static func moreLines(_ n: Int) -> String { "… ほか \(n) 行" + (KeyText.fill("（«item.open» で spec へ）") ?? "") }
    static let stateHead = "状態"
    static func respState(_ p: String, _ s: String) -> String { "\(p): \(s)" }
    static func respCoveredRow(_ m: String, _ n: Int) -> String { "対応する分岐あり（\(m) 分岐 \(n)）" }
    static func respUnmeasuredWhy(_ w: String) -> String { "未計測（\(w)）" }
    static let uiNoMutation = "画面テストはミューテーションテストの対象外"
    static let uiNoDesc = "テストのファイルに書かれていない"
    static func uiDescFileBad(_ p: String) -> String { "説明のファイル（\(p)）を読めない" }
    static func uiDescNoSummary(_ p: String) -> String { "説明のファイル（\(p)）に summary が書かれていない" }
    static let chipUnspec = "仕様にない分岐", chipNoise = "数えていない分岐"
    static let lPlace = "場所", lKind = "種類", lExcerpt = "抜粋", lPlatform = "プラットフォーム", lReason = "理由", lDesc = "説明"
    static let lOp = "演算子", lBefore = "変更前", lAfter = "変更後", lResult = "結果"
    // 7 the legend
    static let legendTitle = "凡例 — どのページでも、同じ形は同じ意味を表す。"
    static var legendHint: String {
        KeyText.list([(KeyHints.updown, "で送る"), (KeyText.any(["«overlay.closeLegend»", "«overlay.close»"], sep: " か "), "で閉じる")])
    }
    static let lg1 = "部品: 実装と検証のセット"
    static let lg1Samples: [(top: String, ident: String, low: String, sub: String, style: UInt8, bold: String, text: String)] = [
        ("メール入力", "onEmailChanged", "分岐テスト", "", 0, "通常の部品", ": 上段が実装、下段がその検証（テスト）。2 段で 1 つの部品。"),
        ("全角→半角変換", "EmailNormalizer", "検証なし", "仕様にない分岐: Web 2", 2, "検証なし", ": 分岐があるのに、専用のテストがない実装。構成図では常に強調表示する。"),
        ("登録処理", "RegisterUseCase", "呼び出し元のテストで検証", "onSubmit のテスト範囲内", 1, "呼び出し元のテストで検証", ": 専用のテストはない部品。呼び出し元のテストが、モックにせず実コードのまま実行する（記録の範囲で確かめる）。")]
    static let lg2 = "分岐の検証状態: 四角 1 つが分岐 1 件"
    static let lg2Head = ["マーク", "状態", "意味", "レビューでの対応"]
    static let lg2Rows: [(String, String, String)] = [
        ("検証済み", "検証の 4 項目（仕様・テスト・検出・最新）がすべて揃っている", "仕様を読むだけ"),
        ("テストが効いていない", "テストはあるが、バグを入れても失敗しない（「検出」が欠けている）", "テストの修正を依頼"),
        ("テストなし・失敗", "テストが欠けている、または最新の実行で失敗している", "テストの追加か、実装の修正を依頼"),
        ("未計測", "記録がない、入力ファイルのハッシュが変わっていて検出か最新を判定できない、または適用できるミューテーションがない", "jsonui-test verify run と jsonui-test verify mutate を実行"),
        ("検証対象外", "spec で理由を付けて除外した（excludedOutcomes・unreachedOps）、note だけの行、またはこのアプリにないプラットフォーム向けの行", "除外理由を確認"),
        ("仕様にない分岐", "コードに分岐があるのに spec に定義がなく、どのテストでも実行されない", "テストの追加か、分岐の削除を依頼")]
    static let lg2Notes = ["四角の数は分岐の数（画面テスト・単体テストではケースの数、API ではレスポンスの数）。API の青い四角は、対応する分岐があるレスポンスを表す。部品の規模は、コードの行数ではなく分岐の数で見る。",
        "excludedOutcomes のうち by: unit（別のテストで検証）は四角にしない。部品の詳細の畳んだ一覧に出す。",
        "画面テストはミューテーションテストの対象外。画面テストの四角は、最新の結果だけを表す（青: 成功、赤: 失敗、グレーの枠: 未実行）。"]
    static let lg3 = "検証の 4 項目: すべて揃うと検証済み"
    static func lg3Test(_ ps: String) -> String { "対象のプラットフォームすべて（\(ps)）にテストがある" }
    static let lg3Items: [(String, String)] = [("仕様", "spec に分岐が定義されている"), ("テスト", ""),
        ("検出", "ミューテーションテスト（わざとバグを入れる）で、テストが失敗する"), ("最新", "最新の実装と同じハッシュでテストが成功している。入力ファイルのハッシュが変わると無効になる")]
    static let lg3Bars = ["「検出」が欠けている: バグを入れても検出できないテスト", "「テスト」が欠けている: そのプラットフォームのテストがない",
        "「最新」が未計測: 入力ファイルのハッシュが変わったあと、テストが再実行されていない"]
    static let lg4 = "テスト範囲: どこまでを実コードで動かすか"
    static let lg4Chips = ["onSubmit", "RegisterUseCase", "UserRepository"]
    static let lg4Mock = "モック（範囲の外側）: API のレスポンスを、モックのシナリオで返す"
    static let lg4Out = ["範囲外: 別のテストで検証", "画面の描画 → 画面テスト", "401・426 → 共通処理テスト"]
    static let lg4Note = "範囲内で動くことと、検証されていることは別。検証されているのは、分岐の仕様に書いた期待結果だけ。"
    static let lg5 = "表示の粒度: コードは最後に見る"
    static let lg5Items: [(String, String)] = [("アプリ", "左の一覧「画面」（アプリごとの画面の一覧）"), ("画面", "構成図（部品とその呼び出し関係）"),
        ("部品", "部品の詳細（分岐の一覧とテスト範囲）"), ("分岐", "選んだ分岐の検証結果（4 項目とミューテーションテストの結果）"), ("コード", "検証が不十分な分岐の該当箇所だけ")]
    static let lg5Note = "構成図の列は、常に左から順に、画面 → ViewModel → UseCase・ヘルパークラス → Repository → API。層の位置が固定なので、どこを見ればよいか迷わない。"
    static let lg6 = "色と形"
    static let lg7 = "部品の種類"
    static let lgTiers = "対処の要る度合い"
    static let lgTierStates = ["テストなし・失敗、テストが効いていない。今のコードかテストに、直す所がある",
                               "仕様にない分岐、記録が古い。人が見て、宣言を足すか、流し直すかを決める",
                               "まだ測っていない。verify run・verify mutate を流せば分かる",
                               "何もしなくてよい"]
    static let lgTiersNote = "検証対象外は、宣言で外したものなので、どの段にも入れません。部品の右上の「!数」は対処が必要な件数、「?数」は確認が必要な件数です。"
    static let lg7Note = "入れ物の上半分の地の色です。構成図の列の見出しも同じ色で出します。"
    static let lg6Items: [(String, String)] = [("青", ": 検証済み"), ("赤・黄", ": 対処が必要（テストなし・失敗、テストが効いていない）・確認が必要（仕様にない分岐、記録が古い）。「対処の要る度合い」の段を参照"),
        ("オレンジ", ": 検証なしの部品の下段（斜線）と、注意の知らせ"),
        ("グレーの斜線", ": 検証対象外"), ("グレーの枠", ": 未計測"), ("黒", "（暗い見た目では白）: 今回の変更箇所（「変更」「新規」のタグ）")]
    static let lg6Note = "色だけに頼らず、塗りつぶし・半分の塗りつぶし・斜線・丸・枠だけの形でも区別する。"
    static func mutIncomplete(_ p: String) -> String { "\(p): 未計測（未実行。ミューテーションテストが途中で打ち切られた）" }
    static func boardNoGit(_ d: String) -> String { "構成図を作れません: \(d) に .git がありません。worktree を削除した後に残ったフォルダかもしれません。" + (KeyText.fill("«board.toggle» で閉じます。") ?? "") }
    static func partNoGit(_ d: String) -> String { "部品の詳細を作れません: \(d) に .git がありません。worktree を削除した後に残ったフォルダかもしれません。" }
    /// 2.6 / 8.3: the text of a page with no model: a checkout folder with no .git first (02 9), then git's failure, then the spec
    static func failedText(board: Bool, lost: String?, gitFailed: String?, rel: String) -> String {
        if let d = lost { return board ? boardNoGit(d) : partNoGit(d) }
        if let f = gitFailed { return board ? boardGitFailed(f) : partGitFailed(f) }
        return board ? boardFailed(rel) : partFailed(rel)
    }
    // MARK: (more words are added above this line)
}

// MARK: - the scenario change (03 10.1)

struct VScenarioChange: VChangeRef {
    let id = "scenario"
    let label: String
    let changed: [String], new: [String]
    let rows: [String: [String]]
    func files(_ p: Project) -> VFiles { VDiskFiles(p)! }
    func tags(_ s: VScreen) -> (tags: [String: VTag], failure: String?) {
        var out: [String: VTag] = [:]
        for p in s.parts {
            if new.contains(p.name) { out[p.id] = .new } else if changed.contains(p.name) { out[p.id] = .changed }
            for t in rows[p.name] ?? [] {
                for r in p.rows + p.elsewhere where r.title == t { out[p.id + "\u{1F}" + r.key] = .changed }
            }
        }
        return (out, nil)
    }
    init?(_ cfg: ScenarioConfig) {
        guard cfg.value("VERIFY.tags") != nil else { return nil }
        label = cfg.str("VERIFY.tags.label")
        changed = cfg.list("VERIFY.tags.changed"); new = cfg.list("VERIFY.tags.new")
        rows = (cfg.value("VERIFY.tags.rows") as? [String: [String]]) ?? [:]
    }
}

// MARK: - the scenario state lines and dumps (03 10.3)

private func vI(_ x: CGFloat) -> Int { Int(x.rounded()) }

func vMarkLetter(_ s: VState) -> String {
    switch s { case .verified: return "V"; case .ineffective: return "I"; case .broken: return "B"; case .unmeasured: return "U"; case .excluded: return "X"; case .unspecified: return "O" }
}
func vBarLetter(_ c: VCheck) -> String { switch c { case .ok: return "O"; case .ng: return "G"; case .na: return "N"; case .unknown: return "U" } }
func vRecKindName(_ k: VRecState.Kind) -> String { switch k { case .missing: return "missing"; case .unreadable: return "unreadable"; case .stale: return "stale"; case .fresh: return "fresh" } }

extension Scenario {
    var vNow: (CodeDoc, SpecVisual, VerifyPage)? { c.vPage }

    func vSelName(_ d: CodeDoc, _ v: SpecVisual, _ vp: VerifyPage) -> String {
        guard let s = v.sel else { return "-" }
        if vp.isBoard { return vp.itemPart[s].flatMap { vp.part($0)?.name } ?? v.items[s].title }
        guard case .part(let id) = vp.kind, let p = vp.part(id) else { return "-" }
        if let k = vp.itemRow[s], let r = (p.rows + p.elsewhere).first(where: { $0.key == k }) { return p.name + "/" + r.title }
        if let cid = vp.itemPart[s] { return p.name + "/" + (vp.part(cid)?.name ?? cid) }
        return p.name + "/" + v.items[s].title
    }

    func vState(_ tag: String) {
        c.code.updateCrumb()
        let h = c.code.spec
        let d = c.code.current
        var page = "file", screen = "-", sel = "-", lit = 0, scope = 0, strong = 0, tone = "-", caption = "", changedOnly = 0, relatedOnly = 0, dense = 0
        var board = "-", offset = "0,0", side = 0, truncated = 0, selVisible = 0, totals = "-", record = "-", panel = "-"
        if let (_, v, vp) = vNow, let d {
            switch vp.kind { case .loading: page = "loading"; case .failed: page = "failed"; case .board: page = "board"; case .part: page = "part" }
            if let vs = vp.screen {
                screen = vs.screen
                let t = vs.counts()
                totals = [VState.verified, .ineffective, .broken, .unmeasured, .excluded, .unspecified].map { String(t.byState[Int($0.rawValue)]) }.joined(separator: "/")
                record = vs.platforms.map { q in "\(q):" + (vs.records[q].map { vRecKindName($0.run) } ?? "missing") }.joined(separator: ",")
            }
            sel = vSelName(d, v, vp)
            if vp.isBoard {
                lit = v.lit.count
                if vp.scopeOn {
                    scope = 1; tone = vp.scopeOrange ? "orange" : "blue"
                    // 4.6: the lines the placement gave points for whose both ends are in the scope
                    for (k, e) in (vp.screen?.edges ?? []).enumerated() where k < vp.laidEdges.count && vp.laidEdges[k] != nil {
                        if let a = vp.partItem[e.from], let b = vp.partItem[e.to], vp.strongEdge(v, a, b) { strong += 1 }
                    }
                }
                caption = vp.caption?.string ?? ""
                dense = vp.dense ? 1 : 0
                if let i = vp.panelShown() { panel = vp.itemPart[i].flatMap { vp.part($0)?.name } ?? "-" }   // 11 5k
            }
            changedOnly = vp.changedOnly ? 1 : 0
            relatedOnly = vp.relatedOf != nil ? 1 : 0
            board = "\(vI(v.width))x\(vI(v.height))"
            offset = "\(vI(v.offsetX)),\(vI(v.offsetY))"
            side = h.partSide.isHidden ? 0 : vI(h.sideW)          // the right column (the panel floats 8 pt inside it, 11 5f)
            truncated = vp.truncated
            if let s = v.sel {
                var r = v.items[s].rect
                if vp.isPart, let u = vp.under, u.item == s { r.size.height = u.rowH }   // the row without its result under it (03 6.8)
                let view = NSRect(x: v.offsetX, y: v.offsetY, width: h.canvas.bounds.width, height: h.canvas.bounds.height)
                selVisible = r != .zero && view.contains(r) ? 1 : 0
            }
        }
        let canvas = "\(vI(h.canvas.bounds.width))x\(vI(h.canvas.bounds.height))"
        var docS = "-", viewS = "-"
        if let d {
            let name = (d.rel as NSString).lastPathComponent
            if let v = d.visual {
                let line = v.sel.map { v.items[$0].line } ?? 0
                docS = "\(name):\(line)"
                if v.verify == nil { viewS = "view" }
            } else {
                docS = "\(name):\(c.caretFileLine())"
                if d.rel.hasSuffix(".spec.json") { viewS = "raw" }
            }
        }
        let crumb = (c.code.crumb.lead + c.code.crumb.segs).joined(separator: " › ")
        let focus = c.window.firstResponder === h.canvas || c.window.firstResponder === c.code.text ? "page" : "other"
        say("VERIFY \(tag): page=\(page) screen=\(screen) sel=\(sel) lit=\(lit) scope=\(scope) strong=\(strong) tone=\(tone) caption='\(caption)' changedOnly=\(changedOnly) relatedOnly=\(relatedOnly) dense=\(dense) board=\(board) canvas=\(canvas) offset=\(offset) side=\(side) truncated=\(truncated) selVisible=\(selVisible) panel='\(panel)' totals=\(totals) record=\(record) tabs=\(c.code.docs.count) overlay=\(c.overlay?.kind ?? "-") focus=\(focus) doc=\(docS) view=\(viewS) tab='\(d?.title ?? "")' crumb='\(crumb)' status='\(c.status.label.stringValue)'")
    }

    /// lays the page out at `width`, runs f, lays it out again at the width it had
    func vAtWidth(_ width: CGFloat, _ f: () -> Void) {
        guard let (_, v, vp) = vNow else { f(); return }
        let was = v.laidWidth
        v.layout(width: width); vp.computeScope(v)
        f()
        v.layout(width: was); vp.computeScope(v)
        c.code.spec.canvas.needsDisplay = true
    }
    func vStateAt(_ tag: String, width: CGFloat) { vAtWidth(width) { vState(tag) } }
    func vDumpAt(_ tag: String, width: CGFloat) { vAtWidth(width) { vDump(tag) } }

    /// 11 5i (E12): the board's buttons alone, in a VDUMP block of their own (a whole dump would add its layout to V2-26's list)
    func vButtons(_ tag: String) {
        say("VDUMP begin \(tag)")
        if let (_, _, vp) = vNow, vp.isBoard { say("VDUMP buttons \(vp.buttonsLook)") }
    }

    func vDump(_ tag: String) {
        say("VDUMP begin \(tag)")
        guard let (_, v, vp) = vNow, let vs = vp.screen else { return }
        if vp.isBoard { vDumpBoard(v, vp, vs) }
        else if case .part(let id) = vp.kind, let p = vp.part(id) { vDumpPart(v, vp, vs, p) }
    }

    /// 11 5h.9: the whole page drawn once at the canvas's width (in pieces of the canvas's size, as vFrame draws),
    /// into vp.drawn; the offsets go back. No process, no wait. Not inside vAtWidth (draw lays out at its own width).
    func vDrawAll() {
        guard let (_, v, vp) = vNow else { return }
        let cv = c.code.spec.canvas
        let ox = v.offsetX, oy = v.offsetY
        vp.drawn = VDrawn()
        guard let rep = cv.bitmapImageRepForCachingDisplay(in: cv.bounds), cv.bounds.width > 0, cv.bounds.height > 0 else { return }
        var y: CGFloat = 0
        repeat {
            var x: CGFloat = 0
            repeat {
                cv.setOffsetX(x); cv.setOffset(y)
                cv.cacheDisplay(in: cv.bounds, to: rep)
                x += cv.bounds.width
            } while x < cv.maxOffsetX + cv.bounds.width && cv.maxOffsetX > 0
            y += cv.bounds.height
        } while y < cv.maxOffset + cv.bounds.height && cv.maxOffset > 0
        cv.setOffsetX(ox); cv.setOffset(oy); cv.needsDisplay = true
    }

    /// 11 5h.9: what the model says is faint and the lines' tiers, then what was drawn (both independent of the width)
    func vLook(_ tag: String) {
        guard let (d, v, vp) = vNow, vp.isBoard, let vs = vp.screen else { say("VLOOK \(tag): no board"); vMisses += 1; return }
        // the shown items in an order the width does not change: by column, then vs.parts; the heading row last
        var order: [(Int, String)] = []
        for p in vs.parts.enumerated().sorted(by: { ($0.element.column, $0.offset) < ($1.element.column, $1.offset) }).map({ $0.element }) {
            if let i = vp.partItem[p.id], v.items[i].rect != .zero { order.append((i, p.name)) }
        }
        if vp.restItem >= 0, v.items[vp.restItem].rect != .zero { order.append((vp.restItem, VText.restGroup)) }
        func names(_ s: (Int) -> Bool) -> String { let n = order.filter { s($0.0) }.map { $0.1 }; return n.isEmpty ? "-" : n.joined(separator: ",") }
        func tiers(_ ts: [VLineTier]) -> String { "\(ts.filter { $0 == .strong }.count)/\(ts.filter { $0 == .weak }.count)/\(ts.filter { $0 == .faint }.count)" }
        var model: [VLineTier] = []
        for (k, e) in vs.edges.enumerated() where k < vp.laidEdges.count && vp.laidEdges[k] != nil {
            guard let a = vp.partItem[e.from], let b = vp.partItem[e.to] else { continue }
            model.append(vp.lineTier(v, a, b))
        }
        say("VLOOK \(tag): sel=\(vSelName(d, v, vp)) faint=\(names { vp.faint(v, $0) }) lines=\(tiers(model))")
        vDrawAll()
        let dr = vp.drawn ?? VDrawn()
        vp.drawn = nil
        let alpha = dr.partAlpha.map { String(format: "%.2f", $0) } ?? "-"
        say("VLOOK \(tag) drawn: faint=\(names { dr.faint.contains($0) }) boxes=\(dr.faint.union(dr.clear).count) alpha=\(alpha) lines=\(tiers(Array(dr.lines.values)))")
        // 11 5k: the part the right pane shows: outlined, and faint as the model says
        if let i = vp.panelShown() {
            let name = vp.itemPart[i].flatMap { vp.part($0)?.name } ?? "-"
            say("VLOOK \(tag) panel: part=\(name) ring=\(dr.panelRing == i ? 1 : 0) faint=\(vp.faint(v, i) ? 1 : 0)")
        }
    }

    /// 11 5k: what the right pane drew last: drawn now only when it was marked to be drawn (a pane left stale shows)
    func vPanel(_ tag: String) {
        let ps = c.code.spec.partSide
        guard !ps.isHidden, ps.window != nil else { say("VERIFY V2-34 no pane"); vMisses += 1; return }
        ps.displayIfNeeded()
        let n = vNow?.2.panelNote ?? VPanelNote()
        say("VERIFY panel \(tag): part=\(n.part) head='\(n.head)' sub='\(n.sub)' footer='\(n.footer)'")
    }

    func vDumpBoard(_ v: SpecVisual, _ vp: VerifyPage, _ vs: VScreen) {
        say("VDUMP board width=\(vI(v.laidWidth)) colW=\(vI(vp.colW)) gap=\(vI(vp.gap)) boardW=\(vI(vp.boardW)) dense=\(vp.dense ? 1 : 0) truncated=\(vp.truncated)")
        let t = vs.counts()
        let totals = ([VText.totalsLead(t.total)] + [VState.verified, .ineffective, .broken, .unmeasured, .excluded, .unspecified].map { "\(VText.stateNames[Int($0.rawValue)]) \(t.byState[Int($0.rawValue)])" }).joined(separator: " ")
        let records = ([VText.records] + vs.platforms.compactMap { q in vs.records[q].map { vRecordWords(q, $0) } }).joined(separator: "   ")
        say("VDUMP boardhead title='\(vs.title)' count='\(VText.partCount(vs.parts.count, none: vs.noneCount))' totals='\(totals)' platforms='\(VText.platformSentence(vs.platforms.map { vPlatformName($0) }))' change='\(vs.changeLabel.map { VText.changeLine($0) } ?? "-")' records='\(records)'")
        for (warn, text) in vNotices(vs) { say("VDUMP notice \(warn ? "warn" : "info") '\(text)'") }
        say("VDUMP buttons \(vp.buttonsLook)")
        let placed = vs.parts.compactMap { p -> (VPart, Int)? in vp.partItem[p.id].flatMap { v.items[$0].rect != .zero ? (p, $0) : nil } }
        let ordered = placed.sorted { a, b in
            let ra = v.items[a.1].rect, rb = v.items[b.1].rect
            return ra.minX != rb.minX ? ra.minX < rb.minX : ra.minY < rb.minY
        }
        for (p, i) in ordered {
            let r = v.items[i].rect
            let style: String = { switch p.verify { case .tests: return "tests"; case .none: return "none"; default: return p.isRest ? "plain" : "soft" } }()
            let faded = vp.faint(v, i)
            let marks = p.hasMarks && !(p.rows.isEmpty && p.unspecified.isEmpty) ? p.rows.map { vMarkLetter($0.state) }.joined() + String(repeating: "O", count: p.unspecified.count) : "-"
            let tag = p.tag.map { $0 == .changed ? "changed" : "new" } ?? "-"
            say("VDUMP part \(p.name) col=\(p.column) rect=\(vI(r.minX)),\(vI(r.minY - vp.top)) \(vI(r.width))x\(vI(r.height)) style=\(style) faded=\(faded ? 1 : 0) mocked=\(vp.mocked.contains(i) ? 1 : 0) tag=\(tag) marks=\(marks)")
        }
        // 10.3: every line of vs.edges but those of the folded group's rows, in that order; pts before top is added
        let restOpen = vp.restGroup >= 0 && !v.folded.contains(vp.restGroup)
        let byId = Dictionary(vs.parts.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for (k, e) in vs.edges.enumerated() {
            if !restOpen && (byId[e.from]?.isRest == true || byId[e.to]?.isRest == true) { continue }
            // 11 5i: with the related-only filter on, only the lines with both ends shown
            if vp.relatedOf != nil && !(vp.shownIds.contains(e.from) && vp.shownIds.contains(e.to)) { continue }
            let pts = k < vp.laidEdges.count ? vp.laidEdges[k] : nil
            let ps = pts.map { $0.map { "\(vPt($0.x)),\(vPt($0.y))" }.joined(separator: " ") } ?? "-"
            say("VDUMP edge \(byId[e.from]?.name ?? e.from) -> \(byId[e.to]?.name ?? e.to) \(e.inferred ? "dashed" : "solid") pts=\(ps)")
        }
        let rest = vs.parts.filter { $0.isRest && (vp.relatedOf == nil || vp.shownIds.contains($0.id)) }
        if !rest.isEmpty {
            let members = rest.map { "\($0.name):\($0.verify.isNoBranch ? VText.noBranch : VText.unmeasured)" }.joined(separator: ",")
            say("VDUMP group count=\(rest.count) open=\(vp.restGroup >= 0 && !v.folded.contains(vp.restGroup) ? 1 : 0) members=\(members)")
        }
        if vp.bandRect != .zero { say("VDUMP band y=\(vI(vp.bandRect.minY - vp.top)) h=\(vI(vp.bandRect.height)) parts=\(vp.bandParts)") }
        // 11 5i: the related-only filter (before the VLAYOUT lines: no VDUMP line may follow them)
        if let r = vp.relatedOf {
            say("VDUMP related of='\(vp.part(r)?.name ?? r)' shown=\(vs.parts.filter { vp.shownIds.contains($0.id) }.count) total=\(vs.parts.count)")
        }
        // 11 5g.13: the scenario VBOARD follows each dump of a board with the placement's input, the names, the layout
        if c.opts.scenario == "VBOARD", let inp = vp.placeInput {
            say("VLAYOUT input " + inp.json())
            say("VLAYOUT names {" + inp.parts.map { jsonString($0.id) + ":" + jsonString(byId[$0.id]?.name ?? $0.id) }.joined(separator: ",") + "}")
            if let L = vp.placeLayout { say("VLAYOUT layout " + L.json()) }
        }
    }

    // MARK: helpers the scenarios use (03 10.1)

    func vWait(_ cond: @escaping () -> Bool, _ then: @escaping () -> Void, limit: Double = 10, step: Double = 0.05) {
        let t0 = Date()
        func poll() {
            if cond() { then(); return }
            if Date().timeIntervalSince(t0) > limit { say("VERIFY timeout"); vMisses += 1; then(); return }
            after(step, poll)
        }
        poll()
    }
    func vLoaded() -> Bool {
        guard let (_, _, vp) = vNow else { return false }
        if case .loading = vp.kind { return false }
        return true
    }
    func vOpenBoard(_ rel: String, then: @escaping () -> Void) {
        specOpen(rel, line: nil)
        key("g")
        vWait({ self.vLoaded() }, then)
    }
    func vSelect(_ name: String) {
        guard let (d, _, vp) = vNow, let p = vp.screen?.parts.first(where: { $0.name == name }) else { say("VERIFY no part \(name)"); vMisses += 1; return }
        c.selectPart(p.id, in: d)
    }
    func vSelectScreen() {
        guard let (d, _, vp) = vNow, let p = vp.screen?.parts.first(where: { $0.kind == .screen }) else { say("VERIFY no part screen"); return }
        c.selectPart(p.id, in: d)
    }
    func vSelectGroup() {
        guard let (_, v, _) = vNow, let i = v.items.indices.first(where: { v.items[$0].kind == "vgroup" }) else { say("VERIFY no group"); vMisses += 1; return }
        c.code.spec.select(i)
    }
    func vSelectRow(_ title: String) {
        guard let (d, _, vp) = vNow, case .part(let id) = vp.kind, let p = vp.part(id),
              let r = (p.rows + p.elsewhere).first(where: { $0.title == title }) else { say("VERIFY no row \(title)"); return }
        c.selectRow(r.key, in: d)
    }
    func vOpenPart(_ name: String, row: String? = nil, then: @escaping () -> Void) {
        guard let (d, _, vp) = vNow, let app = d.vApp, let s = d.vScreen, let p = vp.screen?.parts.first(where: { $0.name == name }) else {
            say("VERIFY no part \(name)"); then(); return
        }
        c.openPart(app: app, screen: s, part: p.id, name: name, change: vScenarioChange)
        vWait({ self.vLoaded() }) {
            if let row { self.vSelectRow(row) }
            then()
        }
    }
    /// a mouse down on the canvas at `q`, at the time `at` (the system's uptime, now when nil)
    func vClick(_ q: NSPoint, count: Int = 1, mods: NSEvent.ModifierFlags = [], at: TimeInterval? = nil) {
        let cv = c.code.spec.canvas
        let inWin = cv.convert(q, to: nil)
        guard let e = NSEvent.mouseEvent(with: .leftMouseDown, location: inWin, modifierFlags: mods, timestamp: at ?? ProcessInfo.processInfo.systemUptime,
                                         windowNumber: c.window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1) else { return }
        cv.mouseDown(with: e)
    }
    /// a right click on the canvas at `q` (the other button; 11 5k), handed to the view, not sent
    func vRightClick(_ q: NSPoint, mods: NSEvent.ModifierFlags = []) {
        let cv = c.code.spec.canvas
        guard let e = NSEvent.mouseEvent(with: .rightMouseDown, location: cv.convert(q, to: nil), modifierFlags: mods,
                                         timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: c.window.windowNumber,
                                         context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
        cv.rightMouseDown(with: e)
    }
    /// a click in the right pane at `q` (the pane's own coordinates; 11 5k), handed to the view, not sent
    func vPaneClick(_ q: NSPoint) {
        let ps = c.code.spec.partSide
        guard let e = NSEvent.mouseEvent(with: .leftMouseDown, location: ps.convert(q, to: nil), modifierFlags: [],
                                         timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: c.window.windowNumber,
                                         context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
        ps.mouseDown(with: e)
    }
    /// the middle of a part's box on the board, as a canvas point (nil: not there, folded away, or not on the board, so
    /// that a run that left the board sends no right click to another page; 11 5k.6)
    func vPartPoint(_ name: String) -> NSPoint? {
        guard let (_, v, vp) = vNow, vp.isBoard, let p = vp.screen?.parts.first(where: { $0.name == name }), let i = vp.partItem[p.id],
              v.items[i].rect != .zero else { return nil }
        let r = v.items[i].rect
        return vCanvasPoint(NSPoint(x: r.midX, y: r.midY))
    }
    /// a mouse up on the canvas at `q`, at the time `at`
    func vRelease(_ q: NSPoint, at: TimeInterval) {
        let cv = c.code.spec.canvas
        guard let e = NSEvent.mouseEvent(with: .leftMouseUp, location: cv.convert(q, to: nil), modifierFlags: [], timestamp: at,
                                         windowNumber: c.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0) else { return }
        cv.mouseUp(with: e)
    }
    func vHover(_ q: NSPoint) {
        let s = c.code.spec.canvas.hoverInfo(at: q)
        c.verifyHover(s)
        say("VERIFY hover \(vI(q.x)),\(vI(q.y)): \(s ?? "-")")
    }
    /// a page point → the canvas's point (the canvas draws the page shifted by its offsets)
    func vCanvasPoint(_ p: NSPoint) -> NSPoint {
        guard let (_, v, _) = vNow else { return p }
        return NSPoint(x: p.x - v.offsetX, y: p.y - v.offsetY)
    }
    /// y: in a scenario vCopy prints "VERIFY pasteboard '…'" and leaves the pasteboard alone (the tester's clipboard is never read)
    func vPasteboard(_ then: () -> Void) {
        key("y")
        then()
    }
    func vResize(_ w: CGFloat, _ h: CGFloat) {
        c.window.setContentSize(NSSize(width: w, height: h))
        c.layoutRoot()
        c.root.layoutSubtreeIfNeeded()
    }
    func vBegin() {
        vTrace = true
        vScenarioChange = VScenarioChange(cfg)
    }
    func vSteps(_ steps: [(String?, () -> Void)], _ done: @escaping () -> Void) {
        var k = 0
        func next() {
            guard k < steps.count else { done(); return }
            let (shotName, f) = steps[k]; k += 1
            f()
            if let n = shotName { vState(n); shot(n) { next() } } else { after(0.05, next) }
        }
        next()
    }
}

// MARK: - scenarios: VBOARD, VKEYS, VSTALE, VRACE, V1 (03 10.2)

extension Scenario {
    func vBoardStills(_ done: @escaping () -> Void) {
        vBegin()
        if cfg.str("VERIFY.restScreen") == "1" { vRestScreen(done); return }     // fixture case rest: that step only
        let short = ProcessInfo.processInfo.environment["V_SHORT"] != nil
        vOpenBoard(cfg.str("VERIFY.spec")) {
            self.vDump("VBOARD-1")
            self.vState("VBOARD-1-default")
            self.shot("VBOARD-1-default") {
                self.vDumpAt("T1", width: 1100)
                self.key("f"); self.vState("VBOARD-1-f")
                if self.vNow?.2.changedOnly == true { self.key("f") }
                if short { done(); return }
                for k in ["method", "passThrough", "noTests", "helper", "api", "appWide"] {
                    self.vSelect(self.cfg.str("VERIFY." + k)); self.vStateAt("T2-" + k, width: 1100); self.vLook("T2-" + k)
                }
                self.vSelectScreen(); self.vStateAt("T2-screen", width: 1100); self.vLook("T2-screen")
                // 11 5i, V2-31: the related parts only; the steps after it go on when it is done
                self.vRelatedSteps {
                    let picks: [(String, String)] = [("VBOARD-2-method", "method"), ("VBOARD-3-no-tests", "noTests"), ("VBOARD-4-pass-through", "passThrough"),
                                                     ("VBOARD-5-api", "api"), ("VBOARD-6-app-wide", "appWide")]
                    var steps: [(String?, () -> Void)] = picks.map { n, k in (n, { self.vSelect(self.cfg.str("VERIFY." + k)) }) }
                    steps.append(("VBOARD-7-screen", { self.vSelectScreen() }))
                    steps.append(("VBOARD-8-changed-only", { self.vSelect(self.cfg.str("VERIFY.method")); self.key("f") }))
                    steps.append(("VBOARD-9-narrow", {
                        // 11 5h.9: with the changed parts only (VBOARD-8), then a part its callers verify
                        self.vLook("VBOARD-8"); self.vSelect(self.cfg.str("VERIFY.passThrough")); self.vLook("VBOARD-8-pass")
                        self.vSelect(self.cfg.str("VERIFY.method"))
                        self.key("f"); self.vResize(940, 700)
                    }))
                    self.vSteps(steps) {
                        self.key("L"); self.vState("VBOARD-9-L")
                        self.key("H"); self.vState("VBOARD-9-H")
                        self.vResize(1440, 900)
                        self.vOpenBoard(self.cfg.str("VERIFY.large")) {
                            self.vDump("VBOARD-10"); self.vLook("VBOARD-10")
                            // 11 5h.1: the large sample's screen has no screen tests, so its scope is the screen only and the
                            // heading row stays faint (the related case is VBOARD-rest)
                            let was = self.vNow?.1.sel
                            self.vSelectScreen(); self.vLook("VBOARD-10-screen")
                            if let s = was { self.c.code.spec.select(s) }
                            self.vSteps([("VBOARD-10-large-top", {}),
                                         ("VBOARD-11-large-group", {
                                            self.vSelectGroup(); self.key(" ", code: 49); self.vDump("VBOARD-11"); self.vLook("VBOARD-11")
                                            // 11 5h.1: a method in the opened group: the heading row is on the related side
                                            if let (_, _, vp) = self.vNow, let inner = vp.screen?.parts.first(where: { $0.isRest }) {
                                                self.vSelect(inner.name); self.vLook("VBOARD-11-inner"); self.vSelectGroup()
                                            } else { say("VERIFY no inner method"); self.vMisses += 1 }
                                            // 03 5.7 4: a double click on the group's row opens or closes it once (its first click), with
                                            // no Enter after it; Space opens it again for the step's still
                                            if let (_, v, _) = self.vNow, let i = v.items.indices.first(where: { v.items[$0].kind == "vgroup" }) {
                                                let r = v.items[i].rect
                                                let q = self.vCanvasPoint(NSPoint(x: r.midX, y: r.minY + 6))
                                                self.vDump("VBOARD-11dbl0")
                                                let t = ProcessInfo.processInfo.systemUptime
                                                self.vClick(q, at: t); self.vClick(q, count: 2, at: t + 0.1)
                                                self.vDump("VBOARD-11dbl"); self.vState("VBOARD-11dbl")
                                                self.key(" ", code: 49)
                                            }
                                        })]) {
                                // 11 5i, V2-31: the large board, its group open (it waits for a rebuild, so it is not a step)
                                self.vRelatedHome {
                                    self.vSteps([("VBOARD-12-large-end", { self.key("", code: 119) })]) {
                                        self.vOpenBoard(self.cfg.str("VERIFY.noRecord")) {
                                            self.vSteps([("VBOARD-13-no-record", {})], done)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// V5G (11 5g.13, 6): the stills of the placement, shots only. Launch, once per appearance:
    ///   rm -f build/state-5g/prefs.json      (as check_vwide does: no columns, widths or zoom left from a run before)
    ///   CodeView <repo> --scenario V5G --scenario-config <config> --verify-dir <dir> --results-dir <dir>
    ///            --shots build/reports/5g --appearance dark|light --no-viz --no-actions --state-dir build/state-5g
    /// without SHOT_SUFFIX (the appearance word is part of the names) and without SHOT_PROTOCOL (it would wait for
    /// SIGUSR2 at every still with no time limit). Names: V5G-<screen>-<width|default>[-<state>]-<dark|light>.png.
    /// Not run by measure.py nor run-verify.py.
    /// The screen opened is VERIFY.spec and the names say its screen as the model has it (screen= of VERIFY lines).
    /// Which stills, by VERIFY.stills (09 3.3): "full" (and anything but "short") also takes the caption of
    /// VERIFY.method (selected always: a miss when it is not there), the selection of VERIFY.passThrough, 60 % and
    /// 150 %, and VERIFY.large with its group open; "short" (fanout, sparse) the default window, 1100 and 1400 only.
    /// "full" also takes the related parts only (11 5i): of VERIFY.method in the default window and at 1100 (when it
    /// is there), and of VERIFY.large's method without a contract at 1100 (when there is one).
    /// Without --appearance dark|light nothing is shot ("VERIFY V5G needs --appearance dark|light", misses 1).
    /// Misses (each with its line): a wait out of time, a page width not reached, an opened page that is not a board
    /// (no model, a failed page), a part or the group not there, a still not in --shots or older than this run,
    /// a --shots folder that cannot be made (V5G makes it with its parents), prefs not at their defaults at the start,
    /// a selection kept after Esc (board.deselect), a related-only still taken with the filter off
    /// ("VERIFY V5G related-only not on").
    /// One cause on one page is one miss: a page whose wait ran out, or that is no board, or has no model counts once,
    /// and a part or the group not found on such a page is said but not counted again.
    /// Ends with "V5G misses <n>"; done(false) when n > 0. What can be shot is shot either way.
    func v5gStills(_ done: @escaping (Bool) -> Void) {
        vBegin()
        vMisses = 0
        guard let look = c.opts.appearance, look == "dark" || look == "light" else {
            say("VERIFY V5G needs --appearance dark|light")
            say("V5G misses 1")
            done(false); return
        }
        let started = Date()
        let fm = FileManager.default
        let dir = c.opts.shotDir
        var isDir: ObjCBool = false
        if !dir.isEmpty && !fm.fileExists(atPath: dir, isDirectory: &isDir) {
            do { try fm.createDirectory(atPath: dir, withIntermediateDirectories: true) }
            catch { say("VERIFY V5G cannot make the shots folder"); vMisses += 1 }
        }
        if c.prefs.p != VPrefs() || !["missing", "off"].contains(c.prefs.readAs) {
            say("VERIFY V5G prefs not default"); vMisses += 1
        }
        var badPages = Set<String>()        // pages already counted (one cause on one page is one miss)
        var page = ""                       // the page V5G opened last (VERIFY.spec or VERIFY.large)
        /// a selection on the page: on a page already counted, its "no part" or "no group" line is said, not counted
        func pick(_ f: () -> Void) {
            let before = vMisses
            f()
            if badPages.contains(page) { vMisses = before }
        }
        /// the screen as the model names it; without a model, a miss (unless the page is counted already) and the
        /// config's path with "/" as "_"
        func screenName(_ rel: String) -> String {
            guard let s = vNow?.2.screen?.screen else {
                say("VERIFY V5G no model \(rel)")
                if badPages.insert(rel).inserted { vMisses += 1 }
                return rel.replacingOccurrences(of: "/", with: "_")
            }
            return s.replacingOccurrences(of: "/", with: "_")
        }
        var taken: [String] = []
        func name(_ screen: String, _ w: String, _ state: String?) -> String {
            let n = "V5G-\(screen)-\(w)" + (state.map { "-" + $0 } ?? "") + "-" + look
            taken.append(n)
            return n
        }
        /// open a board; the page must be a board with its model
        func open(_ rel: String, _ then: @escaping () -> Void) {
            let before = vMisses
            page = rel
            vOpenBoard(rel) {
                if self.vMisses > before { badPages.insert(rel) }           // its wait ran out: counted there
                if !(self.vNow?.2.isBoard == true && self.vNow?.2.screen != nil) {
                    say("VERIFY V5G not a board \(rel)")
                    if badPages.insert(rel).inserted { self.vMisses += 1 }
                }
                then()
            }
        }
        /// the page (canvas) to `w` wide, compared as layoutBoard reads it (floor): the window grows by the difference
        func pageWidth(_ w: CGFloat, _ then: @escaping () -> Void) {
            var k = 0
            func step() {
                c.root.layoutSubtreeIfNeeded()
                let cw = c.code.spec.canvas.bounds.width
                if floor(cw) == w { then(); return }
                guard k < 3 else { say("VERIFY timeout V5G page width \(vI(cw)) want \(vI(w))"); vMisses += 1; then(); return }
                k += 1
                vResize(c.window.contentLayoutRect.width + (w - cw), c.window.contentLayoutRect.height)
                after(0.2, step)
            }
            step()
        }
        /// the zoom to `pct`, then the view back to the top left (the zoom keeps a centre, the stills want the origin)
        func zoom(_ pct: Int, _ then: @escaping () -> Void) {
            let cv = c.code.spec.canvas
            cv.requestZoom(pct)
            vWait({ VZoom.pct == pct }, {
                cv.setOffsetX(0); cv.setOffset(0)
                self.after(0.05, then)
            }, limit: 5)
        }
        let startW = c.window.contentLayoutRect.width, startH = c.window.contentLayoutRect.height
        let method = cfg.str("VERIFY.method"), pass = cfg.str("VERIFY.passThrough")
        func finish() {
            key("Z")
            vResize(startW, startH)
            for n in taken {
                let path = dir + "/" + n + ".png"
                let t = (try? fm.attributesOfItem(atPath: path))?[.modificationDate] as? Date
                if t == nil || t! < started { say("VERIFY V5G no still \(n)"); vMisses += 1 }
            }
            say("V5G misses \(vMisses)")
            done(vMisses == 0)
        }
        let spec = cfg.str("VERIFY.spec"), large = cfg.str("VERIFY.large")
        open(spec) {
            zoom(100) {
            let scr = screenName(spec)
            let full = self.cfg.str("VERIFY.stills") != "short"
            let hasMethod = { self.vNow?.2.screen?.parts.contains(where: { $0.name == method }) == true }
            var first: [(String?, () -> Void)] = [(name(scr, "default", nil), {})]
            if full { first.append((name(scr, "default", "caption-" + method), { pick { self.vSelect(method) } })) }
            // 11 5i: the related parts of the method (only when it is there: a missing one is counted at the caption)
            let relatedFirst = full && hasMethod()
            if relatedFirst { first.append((name(scr, "default", "related"), { pick { self.vSelect(method); self.key("i") } })) }
            /// after a related-only still: it must have been on; off again
            func relatedOff() {
                if self.vNow?.2.relatedOf != nil { self.key("i") }
                else { say("VERIFY V5G related-only not on"); self.vMisses += 1 }
            }
            self.vSteps(first) {
                if relatedFirst { relatedOff() }
                self.key("Z")          // both columns hidden: room for the wide pages
                self.c.root.layoutSubtreeIfNeeded()
                pageWidth(1100) {
                    func wide() {
                        zoom(100) {
                            pageWidth(1400) { self.vSteps([(name(scr, "1400", nil), {})]) {
                                guard full else { finish(); return }
                                open(large) {
                                    let home = screenName(large)
                                    pageWidth(1100) {
                                        var steps: [(String?, () -> Void)] = [(name(home, "1100", nil), {}),
                                                     (name(home, "1100", "group-open"), { pick { self.vSelectGroup() }; self.key(" ", code: 49) })]
                                        // 11 5i: the method without a contract alone (not there: group-open counted it)
                                        let inner = self.vNow?.2.screen?.parts.first(where: { $0.isRest })
                                        if let inner { steps.append((name(home, "1100", "related-rest"), { pick { self.vSelect(inner.name); self.key("i") } })) }
                                        self.vSteps(steps) {
                                            if inner != nil { relatedOff() }
                                            finish()
                                        }
                                    }
                                }
                            } }
                        }
                    }
                    guard full else { self.vSteps([(name(scr, "1100", nil), {})], wide); return }
                    self.vSteps([(name(scr, "1100", nil), {}),
                                 (name(scr, "1100", "selected-" + pass), { pick { self.vSelect(pass) } }),
                                 // 11 5k: the right pane on a related part, then on the first faint one (the selection stays)
                                 (name(scr, "1100", "panel-" + pass), { pick { self.vSelect(method); self.vRightClickPart(pass) } }),
                                 (name(scr, "1100", "panel-faint"), { pick { self.vRightClickFirstFaint() } }),
                                 // 11 5h.4: cleared by Esc (board.deselect); after panel-faint the first Esc ends the right
                                 // pane's part (11 5k.2), the next clears the selection
                                 (name(scr, "1100", "none"), {
                                     if self.vNow?.2.panelPart != nil {
                                         self.key("\u{1b}", code: 53)
                                         if self.vNow?.2.panelPart != nil { say("VERIFY V5G panel kept after first Esc"); self.vMisses += 1 }
                                     }
                                     self.key("\u{1b}", code: 53)
                                 })]) {
                        if !badPages.contains(page), self.vNow?.1.sel != nil { say("VERIFY V5G selection kept after Esc"); self.vMisses += 1 }
                        func zooms() {
                            zoom(60) { self.vSteps([(name(scr, "1100", "zoom60"), {})]) {
                                zoom(150) { self.vSteps([(name(scr, "1100", "zoom150"), {})], wide) }
                            } }
                        }
                        guard hasMethod() else { zooms(); return }          // a missing one is counted once, at the caption
                        pick { self.vSelect(method) }
                        // 11 5i: the related parts of the method at 1100
                        self.vSteps([(name(scr, "1100", "related"), { pick { self.key("i") } })]) { relatedOff(); zooms() }
                    }
                }
            }
            }
        }
    }

    /// 11 5k (V5G): a right click in the middle of a part's box (a miss when it has none)
    func vRightClickPart(_ name: String) {
        if let q = vPartPoint(name) { vRightClick(q) } else { say("VERIFY V5G no box \(name)"); vMisses += 1 }
    }
    /// 11 5k (V5G): a right click on the first faint part, in vLook's order (by column, then vs.parts)
    func vRightClickFirstFaint() {
        guard let (_, v, vp) = vNow, let vs = vp.screen,
              let p = vs.parts.enumerated().sorted(by: { ($0.element.column, $0.offset) < ($1.element.column, $1.offset) }).map({ $0.element })
                .first(where: { p in vp.partItem[p.id].map { v.items[$0].rect != .zero && vp.faint(v, $0) } ?? false })
        else { say("VERIFY V5G no faint part"); vMisses += 1; return }
        vRightClickPart(p.name)
    }

    /// the line of `"<method>": {` inside branchContracts of a spec (read from the project's files)
    func vContractLine(_ rel: String, _ method: String) -> Int? {
        guard let text = try? String(contentsOfFile: (p.root as NSString).appendingPathComponent(rel), encoding: .utf8) else { return nil }
        var inBC = false
        for (i, l) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            if l.contains("\"branchContracts\"") { inBC = true }
            if inBC && l.trimmingCharacters(in: .whitespaces).hasPrefix("\"\(method)\": {") { return i + 1 }
        }
        return nil
    }
    func vKeys(_ done: @escaping () -> Void) {
        vBegin()
        if cfg.str("VERIFY.panelSteps") == "1" { vPanelSteps(done); return }      // 11 5k.6, V2-34
        let spec = cfg.str("VERIFY.spec")
        let esc = { self.key("\u{1b}", code: 53) }, enter = { self.key("\r", code: 36) }
        // A4: g on a spec whose model is not cached yet selects the part at the caret (here onEmailChanged's contract)
        specOpen(spec, line: nil)
        if let l = vContractLine(spec, "onEmailChanged") { c.code.spec.select(line: l) }
        key("g")
        vWait({ self.vLoaded() }) {
            self.vState("VKEYS-0")
            self.key("g")                       // back to the spec, then the caret to the top for step 1
            self.c.code.spec.select(line: 1)
            self.key("g")
            self.vWait({ self.vLoaded() }) {
            self.vState("VKEYS-1")
            self.key("j"); self.vState("VKEYS-2a"); self.key("k"); self.vState("VKEYS-2")
            self.key("m"); self.vState("VKEYS-3")
            enter()
            self.vWait({ self.vLoaded() }) {
                self.vState("VKEYS-4")
                self.key("j"); self.vState("VKEYS-5"); self.vDump("VKEYS-5")
                self.vKeysLow()
                enter(); self.vState("VKEYS-6")
                self.key("["); self.vWait({ self.vLoaded() }) {
                    self.vState("VKEYS-7")
                    self.key("b"); self.vState("VKEYS-8")
                    esc(); self.key("["); self.vWait({ self.vLoaded() }) {
                        self.vState("VKEYS-9")
                        self.key("T"); self.vState("VKEYS-10")
                        esc(); self.key("["); self.vWait({ self.vLoaded() }) {
                            self.key("g"); self.vWait({ self.vLoaded() }) {
                                self.vState("VKEYS-11")
                                self.key("f"); self.vState("VKEYS-12"); self.vDump("VKEYS-12")
                                self.key(">"); self.vState("VKEYS-13")
                                self.key("<"); self.key("f"); self.vState("VKEYS-14")
                                self.key("."); self.key("v"); self.vState("VKEYS-15")
                                self.key("l"); self.vState("VKEYS-16a"); self.key("j"); self.vState("VKEYS-16b"); self.key("l"); self.vState("VKEYS-16")
                                self.key(":"); self.vState("VKEYS-17")
                                self.vPasteboard {
                                    self.key("g"); self.vState("VKEYS-19")
                                    self.key("["); self.vWait({ self.vLoaded() }) {
                                        self.vState("VKEYS-20")
                                        self.key("x"); self.vState("VKEYS-21")
                                        self.vKeysAfter(done)
                                    }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// 11 5h.9, V2-30: the selection cleared and taken again, by Esc (board.deselect) and by a click on nothing in the
    /// figure; the lines are named for what each step does. The steps are called in order; the only wait is the
    /// rebuild's callback (7). No clipboard, no process.
    func vClearSteps(_ done: @escaping () -> Void) {
        guard let (_, _, vp0) = vNow, vp0.isBoard else { say("VERIFY V2-30 no board"); vMisses += 1; done(); return }
        let cv = c.code.spec.canvas
        func rectOf(_ name: String) -> NSRect? {
            guard let (_, v, vp) = vNow, let p = vp.screen?.parts.first(where: { $0.name == name }), let i = vp.partItem[p.id],
                  v.items[i].rect != .zero else { return nil }     // a folded part has no rect: said as "no box"
            return v.items[i].rect
        }
        func clickNothing() { vClickNothing() }
        func esc() { key("\u{1b}", code: 53) }
        // 0
        if vp0.changedOnly { key("f") }
        vSelect(cfg.str("VERIFY.passThrough"))
        cv.setOffsetX(0); cv.setOffset(0)
        vDump("V2-30-sel"); vState("V2-30-sel")
        // 11 5h.4, one layer a press: with the legend open, Esc closes it and the selection stays
        key("l")
        if c.overlay?.kind != "legend" { say("VERIFY V2-30 no legend"); vMisses += 1 }
        esc(); c.resolveHint()
        vState("V2-30-esc-overlay")
        // 1: Esc, then Esc again with nothing selected (nothing moves), then the same selection again and a click on nothing
        esc(); c.resolveHint()
        vState("V2-30-esc"); vDump("V2-30-esc"); vLook("V2-30-esc")
        esc(); c.resolveHint()
        vState("V2-30-esc-none"); vDump("V2-30-esc-none")
        vSelect(cfg.str("VERIFY.passThrough"))
        cv.setOffsetX(0); cv.setOffset(0)
        vState("V2-30-sel2")
        clickNothing(); c.resolveHint()
        vState("V2-30-clear-1"); vDump("V2-30-clear-1"); vLook("V2-30-clear-1")
        // 2
        key("k"); vState("V2-30-k")
        // 3: 2 pt left of the selected box: inside the 4 pt margin, the selection stays
        if let r = rectOf(cfg.str("VERIFY.passThrough")) { vClick(vCanvasPoint(NSPoint(x: r.minX - 2, y: r.midY))) }
        else { say("VERIFY V2-30 no box \(cfg.str("VERIFY.passThrough"))"); vMisses += 1 }
        vState("V2-30-near")
        // 4: at 150 %, the tag on onEmailChanged's top edge (away from the caption's plate and the box above)
        cv.requestZoom(150); cv.applyZoom()
        cv.setOffsetX(0); cv.setOffset(0)
        if let (_, v, vp) = vNow, let p = vp.screen?.parts.first(where: { $0.name == "onEmailChanged" }), let i = vp.partItem[p.id],
           let chip = v.prims.first(where: { $0.k == .chip && $0.sub == 1 && $0.item == i }) {
            vClick(vCanvasPoint(vp.zfp(NSPoint(x: chip.r.midX, y: chip.r.minY + 2))))
        } else { say("VERIFY V2-30 no tag onEmailChanged"); vMisses += 1 }
        cv.requestZoom(100); cv.applyZoom()
        cv.setOffsetX(0); cv.setOffset(0)
        vState("V2-30-tag")
        // 4b: the other keep-areas (11 5h.4), each with the selection there: the zoom plate outside its buttons
        let bs = cv.zoomButtons()
        if var u = bs.first?.0 {
            for b in bs.dropFirst() { u = u.union(b.0) }
            vClick(NSPoint(x: u.minX - 3, y: u.midY))
        } else { say("VERIFY V2-30 no zoom plate"); vMisses += 1 }
        vState("V2-30-plate")
        // the caption's plate (set when it is drawn)
        cv.display()
        if cv.captionPlate != .zero { vClick(NSPoint(x: cv.captionPlate.midX, y: cv.captionPlate.midY)) }
        else { say("VERIFY V2-30 no caption plate"); vMisses += 1 }
        vState("V2-30-caption")
        // the heading above the figure
        if let (_, _, vp) = vNow { vClick(vCanvasPoint(NSPoint(x: 16, y: vp.colHeadY - 4))) }
        vState("V2-30-head")
        // the column names kept on top when scrolled: at 150 % scrolled to the end, between the first two columns
        cv.requestZoom(150); cv.applyZoom()
        cv.setOffsetX(0); cv.setOffset(100_000)
        if let (_, v, vp) = vNow, v.offsetY > vp.colHeadY, let a = rectOf("register.json"), let b = rectOf("onSubmit") {
            vClick(NSPoint(x: (a.maxX + b.minX) / 2 - v.offsetX, y: vp.colHeadH / 2))
        } else { say("VERIFY V2-30 no column names on top"); vMisses += 1 }
        vState("V2-30-colhead")
        cv.requestZoom(100); cv.applyZoom()
        cv.setOffsetX(0); cv.setOffset(0)
        // 5
        clickNothing(); vState("V2-30-click")
        // 6: another tab and back
        guard let board = c.code.current, let other = c.code.docs.first(where: { $0 !== board }) else {
            say("VERIFY V2-30 no other tab"); vMisses += 1; done(); return
        }
        c.code.show(other); c.code.show(board)
        vState("V2-30-tab")
        // 7: built again; the rest goes on in its callback
        c.loadVerify(board) { _ in
            self.vState("V2-30-built")
            // 8
            self.key("\r", code: 36); self.vState("V2-30-enter")
            // 9
            self.key("j"); self.vState("V2-30-j")
            // 10: Esc, then a click on nothing
            esc(); self.key("<"); self.vState("V2-30-lt")
            clickNothing(); self.key("<"); self.vState("V2-30-clear-lt")
            // 11
            esc(); self.key("", code: 123); self.vState("V2-30-left")
            clickNothing(); self.key("", code: 123); self.vState("V2-30-clear-left")
            done()
        }
    }

    /// what a click at q (canvas coordinates) meets on the board, by verifyMouseDown's own tests in its order after the
    /// double-click guard: "button" (either button), "item" (a mark or an item), "keep" (nothing, where the selection
    /// is kept, 11 5h.4) or "none" (nothing: the selection would be cleared). A copy of verifyMouseDown's order: a
    /// change to that order changes this too
    func vHitKind(_ q: NSPoint) -> String {
        guard let (_, v, vp) = vNow, vp.isBoard else { return "none" }
        let cv = c.code.spec.canvas
        let pq = NSPoint(x: q.x + v.offsetX, y: q.y + v.offsetY)
        if vp.relatedRect.contains(pq) || vp.toggleRect.contains(pq) { return "button" }
        if let t = cv.markAt(q), Int(t) < vp.markRows.count { return "item" }
        if cv.hit(q) != nil { return "item" }
        return cv.keepsSelection(q, pq, v, vp) ? "keep" : "none"
    }

    /// 11 5k.6, V2-34: a right click shows its part in the right pane, the selection stays; what the keys on a part do
    /// with it, what ends it and what keeps it. Steps 0-21 (20 with request E's i and Esc). The only waits are the
    /// loads and step 1's status line; no process (e is not pressed), no clipboard (y prints only).
    func vPanelSteps(_ done: @escaping () -> Void) {
        let spec = cfg.str("VERIFY.spec"), method = cfg.str("VERIFY.method"), pass = cfg.str("VERIFY.passThrough"),
            helper = cfg.str("VERIFY.helper"), api = cfg.str("VERIFY.api")
        let cv = c.code.spec.canvas
        func esc() { key("\u{1b}", code: 53) }
        func enter() { key("\r", code: 36) }
        func space() { key(" ", code: 49) }
        func status() -> String { c.status.label.stringValue }
        func part(_ name: String) -> VPart? { vNow?.2.screen?.parts.first { $0.name == name } }
        // a right click in the middle of a part's box (a miss when it has none)
        func rc(_ name: String) {
            if let q = vPartPoint(name) { vRightClick(q) } else { say("VERIFY V2-34 no box \(name)"); vMisses += 1 }
        }
        func box(_ name: String) -> NSRect? {
            guard let (_, v, vp) = vNow, let p = part(name), let i = vp.partItem[p.id], v.items[i].rect != .zero else { return nil }
            return v.items[i].rect
        }
        func loaded(_ then: @escaping () -> Void) { vWait({ self.vLoaded() }, then) }
        func back(_ then: @escaping () -> Void) { key("["); loaded(then) }
        // where b, T and y go for a part (the want lines): its first implementation, its first test, its spec place
        func impl(_ name: String) -> String? {
            guard let p = part(name), let h = c.implHits(p).first else { say("VERIFY V2-34 no impl \(name)"); vMisses += 1; return nil }
            return "\((h.rel as NSString).lastPathComponent):\(h.line)"
        }
        func test(_ name: String) -> String? {
            guard let p = part(name), let h = c.testHits(p).first else { say("VERIFY V2-34 no tests \(name)"); vMisses += 1; return nil }
            return "\((h.rel as NSString).lastPathComponent):\(h.line)"
        }
        func place(_ name: String) -> (rel: String, line: Int)? {
            guard let (d, _, _) = vNow, let p = part(name) else { return nil }
            if let l = p.places.first { return (l.rel, l.line) }
            return (d.rel, 1)
        }
        func want(_ k: String, _ w: String?, _ sel: String?) { say("VERIFY V2-34 \(k) want=\(w ?? "-") sel=\(sel ?? "-")") }

        // 0
        func s0(_ k: @escaping () -> Void) {
            vOpenBoard(spec) {
                if self.vNow?.2.changedOnly == true { self.key("f") }
                self.vSelect(method)
                cv.setOffsetX(0); cv.setOffset(0)
                self.vState("V2-34-0"); self.vDump("V2-34-0"); self.vLook("V2-34-0"); self.vPanel("V2-34-0")
                k()
            }
        }
        // 1: step 0's hint first (its callback), then the right click and the hint it brings
        func s1(_ k: @escaping () -> Void) {
            vWait({ status().contains(VText.hintPart ?? "") }) {
                rc(pass)
                self.vWait({ status().contains(VText.hintDetail(pass) ?? "") }) {
                    self.vState("V2-34-1"); self.vDump("V2-34-1"); self.vLook("V2-34-1"); self.vPanel("V2-34-1")
                    k()
                }
            }
        }
        // 2: w peeks the pane's part; Esc closes the peek only
        func s2() {
            key("w")
            say("VERIFY V2-34 peek '\(c.overlay?.titleText ?? "-")'")
            vState("V2-34-2-w")
            esc(); vState("V2-34-2-closed")
        }
        // 3: a faint part
        func s3() { rc(helper); vState("V2-34-3"); vDump("V2-34-3"); vLook("V2-34-3"); vPanel("V2-34-3") }
        // 4: Enter opens the pane's part; back, it has ended
        func s4(_ k: @escaping () -> Void) {
            enter()
            loaded {
                self.vState("V2-34-4-enter")
                back { self.vState("V2-34-4-back"); k() }
            }
        }
        // 5-11 (no wait)
        func s5to11() {
            rc(pass); rc(method); vState("V2-34-5-self")
            // 6: the selected box's margin keeps it; the buttons do nothing; nothing ends it
            rc(pass)
            if let r = box(method) { vRightClick(vCanvasPoint(NSPoint(x: r.minX - 2, y: r.midY))) }
            else { say("VERIFY V2-34 no box \(method)"); vMisses += 1 }
            vState("V2-34-6-near")
            if let (_, _, vp) = vNow, vp.toggleRect != .zero { vRightClick(vCanvasPoint(NSPoint(x: vp.toggleRect.midX, y: vp.toggleRect.midY))) }
            else { say("VERIFY V2-34 no changed-only button"); vMisses += 1 }
            cv.display()
            if let z = cv.zoomRects.first?.0 { vRightClick(NSPoint(x: z.midX, y: z.midY)) }
            else { say("VERIFY V2-34 no zoom button"); vMisses += 1 }
            vState("V2-34-6-buttons")
            if let (_, _, vp) = vNow, vp.relatedRect != .zero { vRightClick(vCanvasPoint(NSPoint(x: vp.relatedRect.midX, y: vp.relatedRect.midY))) }
            else { say("VERIFY V2-34 no related button"); vMisses += 1 }
            vState("V2-34-6-related")
            if let q = vNothingPoint() { vRightClick(q) } else { say("VERIFY no screen box"); vMisses += 1 }
            vState("V2-34-6-nothing")
            // 7: ⌃-click on the board is the right click, ⌃⌘ too (not b)
            if let q = vPartPoint(helper) { vClick(q, mods: .control) } else { say("VERIFY V2-34 no box \(helper)"); vMisses += 1 }
            vState("V2-34-7-ctrl")
            if let q = vPartPoint(pass) { vClick(q, mods: [.control, .command]) } else { say("VERIFY V2-34 no box \(pass)"); vMisses += 1 }
            vState("V2-34-7-ctrlcmd")
            // 8: Esc, one layer a press
            esc(); vState("V2-34-8-esc1")
            esc(); vState("V2-34-8-esc2")
            // 9: a key that selects ends it
            key("j"); vState("V2-34-9-back")
            rc(pass); key("j"); vState("V2-34-9-j")
            vSelect(method)
            // 10: what only changes the view keeps it
            rc(pass); key("H"); _ = c.perform(.boardZoomIn)
            cv.display()
            if let z = cv.zoomRects.first?.0 { vClick(NSPoint(x: z.midX, y: z.midY)) } else { say("VERIFY V2-34 no zoom button"); vMisses += 1 }
            key("f"); key("f")
            vState("V2-34-10-view"); vLook("V2-34-10-view")
            cv.requestZoom(100); cv.applyZoom()
            cv.setOffsetX(0); cv.setOffset(0)
            // 11: a left click that selects or clears ends it
            if let q = vPartPoint(helper) { vClick(q) } else { say("VERIFY V2-34 no box \(helper)"); vMisses += 1 }
            vState("V2-34-11-left")
            vSelect(method); rc(pass); vClickNothing(); vState("V2-34-11-nothing")
            vSelect(method)
        }
        // 12: a click in the pane keeps it; the focus comes to the board; the pane's button opens its part
        func s12(_ k: @escaping () -> Void) {
            rc(pass); vPaneClick(NSPoint(x: 4, y: 4)); vState("V2-34-12-pane"); vPanel("V2-34-12-pane")
            c.setFocus(.nav); vState("V2-34-12-nav")
            rc(helper); vState("V2-34-12-focus")
            esc(); vState("V2-34-12-focus-esc")
            // (c) the button's point in the selection's pane (footerFrame builds it), then the right click and the click
            // with nothing drawn between: the pane builds itself again in mouseDown, or its old places open onSubmit
            guard let f = c.code.spec.partSide.footerFrame else { say("VERIFY V2-34 no pane button"); vMisses += 1; k(); return }
            rc(pass); vState("V2-34-12-pick")
            vPaneClick(NSPoint(x: f.midX, y: f.midY))
            loaded {
                self.vState("V2-34-12-button")
                back { self.vState("V2-34-12-button-back"); k() }
            }
        }
        // 13: with nothing selected
        func s13(_ k: @escaping () -> Void) {
            vSelect(method); esc()
            rc(helper); c.resolveHint(); vState("V2-34-13-none"); vPanel("V2-34-13-none")
            enter()
            loaded {
                self.vState("V2-34-13-enter")
                back {
                    self.vState("V2-34-13-back")
                    rc(helper)
                    say("VERIFY V2-34 T0 want=\(test(helper) ?? "-")")
                    self.key("T"); self.vState("V2-34-13-T")
                    esc()
                    back {
                        self.vState("V2-34-13-T-back")
                        rc(helper); self.vClickNothing(); self.vState("V2-34-13-nothing")
                        self.vSelect(method)
                        k()
                    }
                }
            }
        }
        // 14: b, T and y go to the pane's part (plan 2)
        func s14(_ k: @escaping () -> Void) {
            rc(pass)
            want("b", impl(pass), impl(method))
            c.resolveHint(); vState("V2-34-14-hint")
            key("b"); vState("V2-34-14-b")
            esc()
            back {
                self.vState("V2-34-14-b-back")
                rc(helper)
                want("T", test(helper), test(method))
                self.key("T"); self.vState("V2-34-14-T")
                esc()
                back {
                    self.vState("V2-34-14-T-back")
                    rc(pass)
                    want("loc", place(pass).map { "\($0.rel):\($0.line)" }, place(method).map { "\($0.rel):\($0.line)" })
                    self.vPasteboard { self.vState("V2-34-14-y") }
                    k()
                }
            }
        }
        // 15: the same tab again keeps it; another tab ends it. 16: built again
        func s15to16(_ k: @escaping () -> Void) {
            guard let board = c.code.current else { say("VERIFY V2-34 no board tab"); vMisses += 1; k(); return }
            rc(pass); c.code.show(board); vState("V2-34-15-same")
            if let other = c.code.docs.first(where: { $0 !== board }) { c.code.show(other); c.code.show(board) }
            else { say("VERIFY V2-34 no other tab"); vMisses += 1 }
            vState("V2-34-15-tab")
            // the pane's scroll stays through a rebuild of the same part on the same page (a new v): the selection's
            // pane (onSubmit's is the one long enough to scroll), set here, not scrolled by an event
            vSelect(method)
            let ps = c.code.spec.partSide
            if ps.maxOffset >= 40 { ps.offset = 40 } else { say("VERIFY V2-34 no pane scroll max=\(Int(ps.maxOffset))"); vMisses += 1 }
            say("VERIFY V2-34-16-set panelScroll=\(Int(ps.offset))")
            c.loadVerify(board) { _ in
                _ = ps.maxOffset                                // builds the pane again now, as its draw would
                say("VERIFY V2-34-16-scroll panelScroll=\(Int(ps.offset))")
                rc(pass)
                self.c.loadVerify(board) { _ in
                    self.vState("V2-34-16-built"); self.vLook("V2-34-16-built")
                    if let vp = self.vNow?.2 { vp.panelPart = "v2-34-gone" }
                    say("VERIFY V2-34 carried before=\(self.vNow?.2.panelPart ?? "-")")
                    self.c.loadVerify(board) { _ in
                        say("VERIFY V2-34 carried after=\(self.vNow?.2.panelPart ?? "-")")
                        self.vState("V2-34-16-gone")
                        k()
                    }
                }
            }
        }
        // 17: a method without a contract (its heading row selected), and folded away
        func s17(_ k: @escaping () -> Void) {
            guard let rest = vNow?.2.screen?.parts.first(where: { $0.isRest })?.name else { say("VERIFY V2-34 no rest part"); vMisses += 1; k(); return }
            vSelectGroup(); space()
            rc(rest); vState("V2-34-17-rest"); vPanel("V2-34-17-rest")
            enter()
            loaded {
                self.vState("V2-34-17-enter")
                back {
                    self.vState("V2-34-17-back")
                    rc(rest); self.vState("V2-34-17-peek"); self.vPanel("V2-34-17-peek")
                    space(); self.vState("V2-34-17-fold"); self.vPanel("V2-34-17-fold")
                    k()
                }
            }
        }
        // 18: a mark picks its row and shows its part
        func s18() {
            vSelect(method)
            guard let (_, v, vp) = vNow, let hp = part(helper),
                  let m = v.prims.last(where: { $0.k == .mark && $0.tag >= 0 && Int($0.tag) < vp.markRows.count && vp.markRows[Int($0.tag)].part == hp.id })
            else { say("VERIFY V2-34 no mark"); vMisses += 1; return }
            say("VERIFY V2-34 mark want=\(vp.markRows[Int(m.tag)].row) before=\(vp.pickRow[hp.id] ?? "-")")
            vRightClick(vCanvasPoint(vp.zfp(NSPoint(x: m.r.midX, y: m.r.midY))))
            say("VERIFY V2-34 mark pick=\(vNow?.2.pickRow[hp.id] ?? "-")")
            vState("V2-34-18-mark"); vPanel("V2-34-18-mark")
        }
        // 19: a ⌃-click on the part's page is a click (as before)
        func s19(_ k: @escaping () -> Void) {
            vSelect(method); enter()
            loaded {
                self.vState("V2-34-19-part")
                guard let (_, v, vp) = self.vNow, case .part(let id) = vp.kind, let p = vp.part(id),
                      let i = self.c.code.spec.order.first(where: { $0 != v.sel && vp.itemRow[$0] != nil && v.items[$0].rect != .zero })
                else { say("VERIFY V2-34 no row to click"); self.vMisses += 1; back { k() }; return }
                let r = v.items[i].rect, rk = vp.itemRow[i]
                let title = (p.rows + p.elsewhere).first(where: { $0.key == rk })?.title ?? v.items[i].title
                say("VERIFY V2-34 ctrl-part want=\(p.name)/\(title)")
                self.vClick(self.vCanvasPoint(NSPoint(x: r.midX, y: r.midY)), mods: .control)
                self.vState("V2-34-19-ctrl")
                back { self.vState("V2-34-19-back"); k() }
            }
        }
        // 20 (request E): i keeps the pane's part while it is shown, and a part hidden by i ends it; Esc goes back one
        // layer a press: the pane's part, the selection, then the related-only filter
        func s20(_ k: @escaping () -> Void) {
            vSelect(method)
            rc(pass); key("i"); vState("V2-34-20-i"); key("i")
            rc(helper); key("i"); vState("V2-34-20-hidden"); vPanel("V2-34-20-hidden"); key("i")
            key("i"); rc(pass)
            esc(); vState("V2-34-20-esc1")
            esc(); vState("V2-34-20-esc2")
            esc(); vState("V2-34-20-esc3")
            // a right click forgets the related-only button's press: a quick left click on another part (a second click:
            // with a first click the button's way is not taken) is hit-tested, selects that part and opens it as a
            // double click does; back on the board, the filter is as the press put it
            vSelect(method)
            if let (_, _, vp) = vNow, vp.relatedRect != .zero { vClick(vCanvasPoint(NSPoint(x: vp.relatedRect.midX, y: vp.relatedRect.midY))) }
            else { say("VERIFY V2-34 no related button"); vMisses += 1 }
            vState("V2-34-20-press")
            rc(pass)
            guard let q = vPartPoint(api) else { say("VERIFY V2-34 no box \(api)"); vMisses += 1; key("i"); vSelect(method); k(); return }
            vClick(q, count: 2)
            loaded {
                self.vState("V2-34-20-next")
                back {
                    self.vState("V2-34-20-back")
                    // the same with a ⌃-click (11 5k.5): the button pressed again (the filter off), a ⌃-click on a part, and
                    // a quick left click on another part (a second click, as above)
                    if let (_, _, vp) = self.vNow, vp.relatedRect != .zero {
                        self.vClick(self.vCanvasPoint(NSPoint(x: vp.relatedRect.midX, y: vp.relatedRect.midY)))
                    } else { say("VERIFY V2-34 no related button"); self.vMisses += 1 }
                    self.vState("V2-34-20-press2")
                    guard let pq = self.vPartPoint(pass) else { say("VERIFY V2-34 no box \(pass)"); self.vMisses += 1; self.vSelect(method); k(); return }
                    self.vClick(pq, mods: .control)
                    self.vState("V2-34-20-ctrl")
                    guard let q2 = self.vPartPoint(api) else { say("VERIFY V2-34 no box \(api)"); self.vMisses += 1; self.vSelect(method); k(); return }
                    self.vClick(q2, count: 2)
                    loaded {
                        self.vState("V2-34-20-next2")
                        back { self.vState("V2-34-20-back2"); self.vSelect(method); k() }
                    }
                }
            }
        }
        // 21: g opens the spec at the pane's part (as raw JSON, so the line is the place's own)
        func s21() {
            vSelect(method); rc(pass)
            let w = place(pass), sl = place(method)
            want("g", w.map { "\(($0.rel as NSString).lastPathComponent):\($0.line)" }, sl.map { "\(($0.rel as NSString).lastPathComponent):\($0.line)" })
            if let w { specPreferRaw.insert(specRawKey(c.current?.id, w.rel)) }
            key("g"); vState("V2-34-21-g")
            if let w { specPreferRaw.remove(specRawKey(c.current?.id, w.rel)) }
        }

        s0 { s1 { s2(); s3(); s4 { s5to11(); s12 { s13 { s14 { s15to16 { s17 { s18(); s19 { s20 { s21(); done() } } } } } } } } } }
    }

    /// nothing in the figure, as a canvas point: 40 pt below the screen's box (the same point every time)
    func vNothingPoint() -> NSPoint? {
        guard let (_, v, vp) = vNow, let p = vp.screen?.parts.first(where: { $0.kind == .screen }), let i = vp.partItem[p.id] else { return nil }
        let r = v.items[i].rect
        return vCanvasPoint(NSPoint(x: r.midX, y: r.maxY + 40))
    }

    /// a click on nothing in the figure (vNothingPoint)
    func vClickNothing() {
        guard let q = vNothingPoint() else { say("VERIFY no screen box"); vMisses += 1; return }
        vClick(q)
    }

    /// 11 5i, V2-31: the related parts only, on the register board (after T2-screen; not with V_SHORT). The steps are
    /// called in order; the only wait is the rebuild's (V2-31-reload). A part or a point not found: "VERIFY V2-31 no …",
    /// a miss, and only the steps that put things back. No clipboard, no process.
    func vRelatedSteps(_ done: @escaping () -> Void) {
        let cv = c.code.spec.canvas
        let ox = vNow?.1.offsetX ?? 0, oy = vNow?.1.offsetY ?? 0
        let m = cfg.str("VERIFY.method"), pass = cfg.str("VERIFY.passThrough"), api = cfg.str("VERIFY.api"), hid = cfg.str("VERIFY.noTests")
        // put back what the steps changed, so that the stills and the values after them stay as they were
        func back() {
            if let (_, _, vp) = vNow, vp.isBoard {
                if vp.relatedOf != nil { key("i") }
                if vp.changedOnly { key("f") }
            }
            vSelectScreen()
            c.verifyHover(nil)
            NSCursor.arrow.set(); cv.handShown = false      // a press on the button made the pointing hand
            cv.setOffsetX(ox); cv.setOffset(oy)
            done()
        }
        func miss(_ what: String) { say("VERIFY V2-31 no \(what)"); vMisses += 1; back() }
        func has(_ name: String) -> Bool { vNow?.2.screen?.parts.contains { $0.name == name } == true }
        guard let (d, _, vp0) = vNow, vp0.isBoard else { miss("board"); return }
        for n in [m, pass, api, hid] where !has(n) { miss("part \(n)"); return }
        // 0, 1, 2, 3
        vSelect(m); vDumpAt("V2-31-0", width: 1100); vStateAt("V2-31-0", width: 1100)
        key("i"); vDumpAt("V2-31-1", width: 1100); vStateAt("V2-31-1", width: 1100); vLook("V2-31-1")
        vSelect(pass); vDumpAt("V2-31-2", width: 1100); vStateAt("V2-31-2", width: 1100); vLook("V2-31-2")
        vSelect(api); vDumpAt("V2-31-3", width: 1100); vStateAt("V2-31-3", width: 1100); vLook("V2-31-3")
        // f with it
        vSelect(m); key("f")
        guard vNow?.2.changedOnly == true else { miss("tags"); return }
        vStateAt("V2-31-f", width: 1100); vLook("V2-31-f"); key("f")
        // the selection cleared by a click on nothing (column 0 is empty when onSubmit is the part), then j
        vState("V2-31-sel"); vDump("V2-31-sel")
        guard vClickColumnZero() else { miss("column"); return }
        vState("V2-31-clear"); vDump("V2-31-clear")
        key("j"); vState("V2-31-j")
        // built again
        vSelect(pass)
        let old = d.visual
        c.loadVerify(d)
        vWait({ d.visual !== old && self.vLoaded() }) {
            self.vDumpAt("V2-31-reload", width: 1100); self.vStateAt("V2-31-reload", width: 1100)
            // a part the filter leaves out: the filter goes off
            self.vSelectScreen(); self.vState("V2-31-hidden")
            self.vSelect(m); self.vDumpAt("V2-31-5", width: 1100); self.vStateAt("V2-31-5", width: 1100)
            // E12: with the filter on and no tag among the parts shown, f does not turn on (a beep and its hint)
            let untagged = self.vNow.flatMap { (_, _, vp) in
                vp.screen?.parts.first(where: { p in p.kind != .screen && !vp.relatedIds(p).union([p.id]).contains { vp.part($0)?.tag != nil } })?.name
            }
            if let u = untagged {
                self.vSelect(u); self.key("i"); self.vState("V2-31-ftag0")
                self.key("f"); self.vState("V2-31-ftag"); self.vButtons("V2-31-ftag")
                if self.vNow?.2.changedOnly == true { self.key("f") }
                if self.vNow?.2.relatedOf != nil { self.key("i") }
                // f on first, then that part and i: the button keeps the on colours, and f turns it off (then faded)
                self.vSelect(m); self.key("f"); self.vSelect(u); self.key("i"); self.vState("V2-31-fon"); self.vButtons("V2-31-fon")
                self.key("f"); self.vState("V2-31-foff"); self.vButtons("V2-31-foff")
                if self.vNow?.2.changedOnly == true { self.key("f") }
                if self.vNow?.2.relatedOf != nil { self.key("i") }
                self.vSelect(m)
            } else { say("VERIFY V2-31 no part without tags"); self.vMisses += 1 }
            // the button: hover, on, off
            guard let (_, _, vp) = self.vNow, vp.relatedRect != .zero else { miss("button"); return }
            let q = self.vCanvasPoint(NSPoint(x: vp.relatedRect.midX, y: vp.relatedRect.midY))
            self.vHover(q); self.vClick(q); self.vState("V2-31-btn-on")
            guard let (_, _, vp2) = self.vNow, vp2.relatedRect != .zero else { miss("button"); return }
            self.vClick(self.vCanvasPoint(NSPoint(x: vp2.relatedRect.midX, y: vp2.relatedRect.midY))); self.vState("V2-31-btn-off")
            // find: a part the filter leaves out is not found; a shown one is. The terms are the parts' items' texts,
            // each in that item only (a part's name can be in another part's detail)
            self.key("i")
            func term(_ name: String) -> String? {
                guard let (_, v, vp) = self.vNow, let p = vp.screen?.parts.first(where: { $0.name == name }), let i = vp.partItem[p.id] else { return nil }
                let t = v.items[i].searchText
                return !t.isEmpty && v.items.filter({ $0.searchText.range(of: t, options: .caseInsensitive) != nil }).count == 1 ? t : nil
            }
            if let tHid = term(hid), let tApi = term(api) {
                say("VERIFY V2-31-find hidden=\(self.c.code.spec.find(tHid, 1) ? 1 : 0)"); self.vState("V2-31-find-hidden")
                say("VERIFY V2-31-find shown=\(self.c.code.spec.find(tApi, 1) ? 1 : 0)"); self.vState("V2-31-find-shown")
            } else { say("VERIFY V2-31 no term"); self.vMisses += 1 }
            // off by Esc, one layer a press (11 5i.1 E18): the first clears the selection only, the second turns the
            // filter off. board.deselect is of the board's scope: the focus must be on the page, as vState's focus=page
            if self.c.window.firstResponder === self.c.code.spec.canvas || self.c.window.firstResponder === self.c.code.text {
                self.key("\u{1b}", code: 53); self.vState("V2-31-esc1")
                self.key("\u{1b}", code: 53); self.vState("V2-31-esc2")
            } else { say("VERIFY V2-31 no focus"); self.vMisses += 1 }
            if self.vNow?.2.relatedOf != nil { self.key("i") }
            // nothing selected: i only beeps
            self.vClickNothing(); self.vState("V2-31-none0")
            self.key("i"); self.vState("V2-31-none")
            back()
        }
    }

    /// a click on column 0's lane, 20 pt below the boxes' top (page coordinates at 100 %); false when there are no columns
    @discardableResult func vClickColumnZero() -> Bool {
        guard let (_, _, vp) = vNow, let x0 = vp.colX.first else { return false }
        vClick(vCanvasPoint(NSPoint(x: x0 + vp.colW / 2, y: vp.top + 20)))
        return true
    }

    /// 11 5i, V2-31: the large board, its group open and its heading row selected (VBOARD-11): i on the heading row
    /// beeps; the screen alone; the method in the group, open and closed; built again with the group closed. The only
    /// wait is the rebuild's. Everything goes back as it was, then done.
    func vRelatedHome(_ done: @escaping () -> Void) {
        let cv = c.code.spec.canvas
        let ox = vNow?.1.offsetX ?? 0, oy = vNow?.1.offsetY ?? 0
        func back() {
            if let (_, _, vp) = vNow, vp.isBoard, vp.relatedOf != nil { key("i") }
            vSelectGroup()
            if let (_, v, vp) = vNow, vp.restGroup >= 0, v.folded.contains(vp.restGroup) { key(" ", code: 49) }
            c.verifyHover(nil)
            NSCursor.arrow.set(); cv.handShown = false      // a press on the button made the pointing hand
            cv.setOffsetX(ox); cv.setOffset(oy)
            done()
        }
        guard let (d, _, vp) = vNow, vp.isBoard, let inner = vp.screen?.parts.first(where: { $0.isRest }) else {
            say("VERIFY V2-31 no inner method"); vMisses += 1; back(); return
        }
        vSelectGroup(); vState("V2-31-h0pre")
        key("i"); vState("V2-31-h0")
        vDumpAt("V2-31-hfull", width: 1100)
        vSelectScreen(); key("i"); vDumpAt("V2-31-h1", width: 1100); vStateAt("V2-31-h1", width: 1100); key("i")
        vSelect(inner.name); key("i"); vDumpAt("V2-31-h2", width: 1100); vStateAt("V2-31-h2", width: 1100)
        // the button's double click with the heading in view: the first press turns it off and scrolls the page (the
        // method is low on the whole board, E17); the second presses the button again, not what is under it now
        cv.setOffsetX(0); cv.setOffset(0)
        if let (_, v0, vp) = vNow, vp.relatedRect != .zero {
            let q = vCanvasPoint(NSPoint(x: vp.relatedRect.midX, y: vp.relatedRect.midY))
            vState("V2-31-dbl0")
            let t = ProcessInfo.processInfo.systemUptime
            vClick(q, at: t)
            let under = vp.relatedRect.contains(NSPoint(x: q.x + v0.offsetX, y: q.y + v0.offsetY))
            say("VERIFY V2-31-dbl first relatedOnly=\(vp.relatedOf != nil ? 1 : 0) under=\(under ? 1 : 0)")
            vClick(q, count: 2, at: t + 0.1)
            vState("V2-31-dbl")
            // a second click later than the double-click interval is hit-tested: the button is not under it, it stays off
            cv.setOffsetX(0); cv.setOffset(0)
            vState("V2-31-dbltime0")
            let t2 = ProcessInfo.processInfo.systemUptime
            vClick(q, at: t2)
            say("VERIFY V2-31-dbltime hit=\(vHitKind(q))")      // what the second click meets: hit-tested as a plain click
            vClick(q, count: 2, at: t2 + NSEvent.doubleClickInterval + 0.1)
            vState("V2-31-dbltime")
            vSelect(inner.name)
            if vNow?.2.relatedOf == nil { key("i") }
        } else { say("VERIFY V2-31 no button"); vMisses += 1 }
        vSelectGroup(); key(" ", code: 49); vDumpAt("V2-31-h3", width: 1100); vStateAt("V2-31-h3", width: 1100)
        // built again with the group closed: nothing is carried (the heading row is not a part), and the first part the
        // board opens with is left out, so the selection goes to the method (the way of a carried selection left out),
        // and its group opens
        let old = d.visual
        c.loadVerify(d)
        vWait({ d.visual !== old && self.vLoaded() }) {
            self.vState("V2-31-h4")
            back()
        }
    }

    /// 11 5h.1 (V2-30; the whole of VBOARD when VERIFY.restScreen is "1": fixture case rest): the screen with screen tests
    /// holds every part of its columns, so with onClear (a method without a contract) among them the heading row of
    /// those methods is related to the screen, not faint
    func vRestScreen(_ done: @escaping () -> Void) {
        vOpenBoard(cfg.str("VERIFY.spec")) {
            guard let (_, _, vp) = self.vNow, vp.restItem >= 0 else { say("VERIFY no heading row"); self.vMisses += 1; done(); return }
            self.vSelectScreen(); self.vLook("VBOARD-rest-screen"); done()
        }
    }

    // MARK: - the scenario VATTN (11 5m, 09 V2-37)

    /// attention.next pressed as a key (the fps layout's Space), then one VATTN line: the board's, the left list's (with
    /// how many places the press put on the back list), or another page's
    func vAttnPress(_ kind: String) {
        let pid = c.current?.id ?? ""                      // the back list is each project's (12 2.1, G 6d)
        let back = c.backBy[pid]?.count ?? 0
        key(" ", code: 49)
        let r = c.attnLast
        let tail = "n=\(r.n)/\(r.total) wrap=\(r.wrap ? 1 : 0) beep=\(r.beep ? 1 : 0)"
        switch kind {
        case "board":
            var sel = "-"
            if let (_, v, vp) = vNow, let s = v.sel { sel = vp.itemPart[s] ?? "-" }
            say("VATTN board sel=\(sel) \(tail)")
        case "list":
            let sel = c.nav.selected.map { $0.k == .review ? ($0.changeId ?? "-") : ($0.rel ?? "-") } ?? "-"
            var open = "-"
            if let d = c.code.current {
                if case .review(let id) = d.view { open = "review:" + id } else if !d.rel.isEmpty { open = d.rel }
            }
            say("VATTN list sel=\(sel) open=\(open) focus=\(vAttnFocus()) \(tail) back=+\((c.backBy[pid]?.count ?? 0) - back)")
        default:
            say("VATTN other page=\(KeyPage(c.code.current?.view).rawValue) focus=\(vAttnFocus()) \(tail)")
        }
    }
    func vAttnFocus() -> String {
        let r = c.window.firstResponder
        if r === c.code.text || r === c.code.spec.canvas { return "code" }
        if r === c.rail.nav.outline { return "rail" }
        return r === c.nav.outline ? "nav" : "other"
    }

    /// 11 5m (09 V2-37), launched with keys.json's fps layout: the board's red parts in order and round, with the
    /// related-only filter, none shown; the part detail; then the left list of changes with the last seen time between the AI edits,
    /// with none, and after all of them. The last seen time is set in memory as seen.json would give it (nothing is written)
    func vAttn(_ done: @escaping () -> Void) {
        vBegin()
        say("VATTN preset=\(keymap.preset.rawValue)")
        vOpenBoard(cfg.str("VERIFY.spec")) {
            guard let (_, v, vp) = self.vNow, vp.isBoard else { say("VATTN no board"); self.vMisses += 1; done(); return }
            func red(_ id: String) -> Bool { vp.part(id).map { vPartTier($0) == .now } ?? false }
            let reds = self.c.code.spec.order.compactMap { vp.itemPart[$0] }.filter(red)
            let folded = v.items.indices.filter { self.c.vRestFolded(v, vp, $0) }.compactMap { vp.itemPart[$0] }.filter(red)
            say("VATTN reds=\(reds.joined(separator: ",")) folded=\(folded.count)")
            self.c.setFocus(.code)
            self.c.verifyDeselect()
            var steps: [(String?, () -> Void)] = []
            for k in 0...reds.count {
                // the first and the round: stills of the band (dark and light come from the two runs)
                steps.append((k == 0 ? "VATTN-1-first" : (k == reds.count ? "VATTN-2-round" : nil), { self.vAttnPress("board") }))
            }
            // V_SHORT (a board with no red part): the presses only
            if ProcessInfo.processInfo.environment["V_SHORT"] != nil { self.vSteps(steps, done); return }
            // changed-only on: a faint red part is still a place to go
            steps.append((nil, {
                self.vSelect(self.cfg.str("VERIFY.method"))
                _ = self.c.verifyToggleChangedOnly()
                say("VATTN changedOnly=\(self.vNow?.2.changedOnly == true ? 1 : 0)")
                self.vAttnPress("board")
                if self.vNow?.2.changedOnly == true { _ = self.c.verifyToggleChangedOnly() }
            }))
            steps.append((nil, { self.vAttnRelated() }))
            self.vSteps(steps) {
                // the part detail: neither a board nor the list
                self.vOpenPart(self.cfg.str("VERIFY.method")) {
                    self.c.setFocus(.code)
                    self.vAttnPress("other")
                    self.vAttnList(done)
                }
            }
        }
    }

    /// 11 5m 2 with the related-only filter (11 5i): on from the method, the hidden red parts are skipped; on from a
    /// part with no red part among those it shows, a beep. Off again
    func vAttnRelated() {
        guard let (_, _, vp) = vNow, vp.isBoard, let parts = vp.screen?.parts else { say("VATTN no board"); vMisses += 1; return }
        func red(_ id: String) -> Bool { vp.part(id).map { vPartTier($0) == .now } ?? false }
        vSelect(cfg.str("VERIFY.method"))
        _ = c.verifyToggleRelatedOnly()
        let shown = c.code.spec.order.compactMap { vp.itemPart[$0] }.filter(red)
        say("VATTN related=\(cfg.str("VERIFY.method")) reds=\(shown.joined(separator: ","))")
        for _ in 0...shown.count { vAttnPress("board") }
        _ = c.verifyToggleRelatedOnly()
        // the first part (in the table's order) whose related parts hold no red one
        guard let calm = parts.first(where: { p in p.kind != .screen && !vp.relatedIds(p).union([p.id]).contains(where: red) }) else {
            say("VATTN related none without red"); vMisses += 1; return
        }
        c.selectPart(calm.id, in: c.code.current!)
        _ = c.verifyToggleRelatedOnly()
        say("VATTN related=\(calm.name) reds=")
        vAttnPress("board")
        _ = c.verifyToggleRelatedOnly()
    }

    /// 11 5m 1: the left list of changes with the focus in it
    func vAttnList(_ done: @escaping () -> Void) {
        let p = self.p
        func seen(_ iso: String?) {
            c.seenMap[p.id] = iso
            c.rebuildNav(keepExpansion: false)
            c.nav.outline.deselectAll(nil)
            c.setFocus(.nav)
        }
        key("c")
        seen("2026-12-02T03:00:00Z")
        // the file rows of the AI edits, in the list's order, and whether the list draws them faded
        func rows(_ items: [NavItem]) { for it in items { if it.k == .change { say("VATTN row \(it.rel ?? "-") faded=\(it.faded ? 1 : 0)") }; rows(it.children ?? []) } }
        rows(c.nav.roots)
        let mech = c.nav.roots.flatMap { $0.children ?? [] }.flatMap { $0.children ?? [] }.first { ($0.rel ?? "").hasSuffix(":mech") }
        func mechLine() { say("VATTN generated group open=\(mech.map { c.nav.outline.isItemExpanded($0) ? 1 : 0 } ?? -1)") }
        mechLine()
        let steps: [(String?, () -> Void)] = [
            ("VATTN-4-list", { self.vAttnPress("list") }),
            (nil, { self.vAttnPress("list"); mechLine() }),
            ("VATTN-5-list-round", { self.vAttnPress("list") }),
            // the focus in the code: not the list
            (nil, { self.c.setFocus(.code); self.vAttnPress("other") }),
        ]
        let last: [(String?, () -> Void)] = [
            // no last seen time: every row is new
            (nil, { seen(nil); self.vAttnPress("list") }),
            // the last seen time after the last edit: none is new
            (nil, { seen("2026-12-02T06:00:00Z"); self.vAttnPress("list") }),
        ]
        vSteps(steps) {
            self.vAttnReview(seen) {
                self.vSteps(last) {
                    self.c.seenMap[p.id] = nil
                    done()
                }
            }
        }
    }

    /// 11 5m 1 and 5m.2 with the change waiting for review that the run made (a branch, its tip at 00:00 UTC): new once
    /// the last seen time is before it. Its page is built after the jump, in a new tab, then again in its tab gone
    /// stale in the background; after each build the band still has the line, and a move of the selection ends it
    func vAttnReview(_ seen: @escaping (String?) -> Void, _ done: @escaping () -> Void) {
        let p = self.p
        guard let ch = p.changes.first(where: { $0.kind != .uncommitted }) else { say("VATTN no review row"); vMisses += 1; done(); return }
        let rk = c.rkey(p.id, ch.id)
        func built() -> Bool { c.reviews[rk] != nil && !c.reviewBusy.contains(rk) }
        func band(_ tab: String) { say("VATTN review \(tab) built=\(built() ? 1 : 0) band=\(c.attnText ?? "-")") }
        seen("2026-12-01T23:00:00Z")
        vAttnPress("list")
        vWait({ built() }) {
            band("new")
            self.vState("VATTN-6-review")
            self.shot("VATTN-6-review") {
                // the next row (a diff), then the review's tab, now in the background, goes stale, and the jump comes back
                self.vAttnPress("list")
                self.c.markReviewStale(rk)
                self.c.nav.outline.deselectAll(nil)
                self.c.setFocus(.nav)
                self.vAttnPress("list")
                self.vWait({ built() }) {
                    band("stale")
                    self.vState("VATTN-7-review-stale")
                    // the user moves the selection on the page: the line goes
                    self.c.setFocus(.code)
                    self.key("j")
                    say("VATTN review moved band=\(self.c.attnText ?? "-")")
                    done()
                }
            }
        }
    }

    /// the select time, T13, V2-30's steps, the part detail's select time, then the board shown again and the tabs
    /// closed (V2-32, 11 5j) (03 10.2 VKEYS 1-5)
    func vKeysAfter(_ done: @escaping () -> Void) {
        let method = cfg.str("VERIFY.method")
        vOpenBoard(cfg.str("VERIFY.spec")) {
            guard let (_, v, vp) = self.vNow else { done(); return }
            self.vSelect(method)
            vp.selectMaxMs = 0
            for _ in 0..<20 { self.key("j") }
            say("VERIFY select max=\(Int(vp.selectMaxMs.rounded())) ms")
            self.vSelect(method)
            // T13: the first mark of the method, then the button
            if let pid = vp.screen?.parts.first(where: { $0.name == method })?.id, let i = vp.partItem[pid],
               let m = v.prims.first(where: { $0.item == i && $0.k == .mark && $0.tag >= 0 }) {
                let q = self.vCanvasPoint(NSPoint(x: m.r.midX, y: m.r.midY))
                self.vHover(q)
                self.vClick(q, count: 2)
                self.vWait({ self.vLoaded() }) {
                    self.vState("T13-dbl")
                    self.key("[")
                    self.vWait({ self.vNow?.2.isBoard == true && self.vLoaded() }) {
                        guard let (_, _, vp2) = self.vNow else { done(); return }
                        let b = self.vCanvasPoint(NSPoint(x: vp2.toggleRect.midX, y: vp2.toggleRect.midY))
                        self.vHover(b)
                        self.vClick(b)
                        self.vState("T13-btn")
                        // 03 10.2's part select times on the part's tab, then 11 5j's closing tabs (09 V2-32) with the board
                        // shown again: the part is the tab visited last before it, so the board's close shows the part
                        self.vClearSteps {
                            let board = self.c.code.current
                            self.vPartSelectTime {
                                guard let b = board, b.view == .board, self.c.code.docs.contains(where: { $0 === b }) else {
                                    say("VERIFY no board"); self.vMisses += 1; done(); return
                                }
                                self.c.code.show(b)
                                self.vTabsClose(done)
                            }
                        }
                    }
                }
            } else { say("VERIFY no mark \(method)"); self.vPartSelectTime(done) }
        }
    }

    /// 03 11.2 T6 5: k onto a row whose result runs off the bottom (row 5 selected, row 4's top H - 80 below the canvas's
    /// top); the selection ends on row 4, where step 5 left it
    func vKeysLow() {
        guard let (_, v, _) = vNow, let i = vRowItem("4") else { say("VERIFY no row 4"); return }
        vSelectRow("5")
        c.code.spec.canvas.setOffset(v.items[i].rect.minY - (c.code.spec.canvas.bounds.height - 80))
        let before = v.items[i].rect.minY - v.offsetY
        key("k")
        say("VERIFY VKEYS-5kpos: before=\(Int(before.rounded())) after=\(Int((v.items[i].rect.minY - v.offsetY).rounded()))")
        vState("VKEYS-5k"); vDump("VKEYS-5k")
        // 6.8 4: a key that leaves the selection where it was: End onto the last item (a row with its result), its top
        // H - 120 below the top (the row on the screen, its result not), then j; back to row 4 for step 6
        key("", code: 119)
        vState("VKEYS-5end")
        if let s = v.sel {
            c.code.spec.canvas.setOffset(v.items[s].rect.minY - (c.code.spec.canvas.bounds.height - 120))
            let b = v.items[s].rect.minY - v.offsetY
            key("j")
            say("VERIFY VKEYS-5jpos: before=\(Int(b.rounded())) after=\(Int((v.items[s].rect.minY - v.offsetY).rounded()))")
            vState("VKEYS-5j"); vDump("VKEYS-5j")
        }
        // 6.8 4: n (find next) with a term only the selected row has leaves the selection where it is: row 4's row above
        // the screen and its result on it (5r); row 1's row and result both above it (5n, row 4's are too low on the page
        // to go above it); the term is the row's text, or its detail, when no other item has it. Back to row 4 for step 6
        for (tag, title, whole) in [("VKEYS-5r", "4", false), ("VKEYS-5n", "1", true)] {
            vSelectRow(title)
            guard let (_, v, vp) = vNow, let s = v.sel, let u = vp.under, u.item == s,
                  let term = [v.items[s].searchText, v.items[s].detail?.string ?? ""].first(where: { t in
                      !t.isEmpty && v.items.filter({ $0.searchText.range(of: t, options: .caseInsensitive) != nil }).count == 1 })
            else { say("VERIFY \(tag) no term"); continue }
            let was = c.findTerm
            c.findTerm = term
            c.code.spec.canvas.setOffset(v.items[s].rect.minY + u.rowH + (whole ? u.blockH : 0) + 40)
            let b = v.items[s].rect.minY - v.offsetY
            key("n")
            say("VERIFY \(tag)pos: before=\(Int(b.rounded())) after=\(Int((v.items[s].rect.minY - v.offsetY).rounded()))")
            vState(tag); vDump(tag)
            c.findTerm = was
        }
        vSelectRow("4")
    }

    /// 03 10.2 VKEYS 4: the time of each select on the part detail with the most rows in the fixture, j 20 times then k 20 times
    func vPartSelectTime(_ done: @escaping () -> Void) {
        vOpenPart(cfg.str("VERIFY.method")) {
            guard let (_, _, vp) = self.vNow, vp.isPart else { say("VERIFY select part -"); done(); return }
            self.c.window.makeFirstResponder(self.c.code.spec.canvas)
            self.key("", code: 115)                 // Home (key("Home") is not the Home key)
            vp.selectMs = []
            for _ in 0..<20 { self.key("j") }
            for _ in 0..<20 { self.key("k") }
            let s = vp.selectMs.sorted(), n = s.count
            let median = n == 0 ? 0 : (n % 2 == 1 ? s[n / 2] : (s[n / 2 - 1] + s[n / 2]) / 2)
            say("VERIFY select part median=\(String(format: "%.1f", median)) ms max=\(String(format: "%.1f", s.last ?? 0)) ms n=\(n)")
            done()
        }
    }

    func vStale(_ done: @escaping () -> Void) {
        vBegin()
        vOpenBoard(cfg.str("VERIFY.spec")) {
            self.vState("VSTALE-before")
            self.shot("VSTALE-wait") {
                let before = vBuiltCount
                self.c.verifyTick()
                self.vWait({ vBuiltCount > before }, {
                    self.vState("VSTALE-after"); self.vDump("VSTALE-after"); done()
                }, limit: 10, step: 0.1)
            }
        }
    }

    func vRace(_ done: @escaping () -> Void) {
        vBegin()
        specOpen(cfg.str("VERIFY.spec"), line: nil)
        c.toggleBoard()
        key("x")
        after(2) {
            self.vState("VRACE-1")
            self.key("g"); self.key("g")
            self.after(2) { self.vState("VRACE-2"); done() }
        }
    }

    func vOne(_ done: @escaping () -> Void) {
        vBegin()
        let which = ProcessInfo.processInfo.environment["V1_PAGE"] ?? "board"
        switch which {
        case "part":
            vOpenBoard(cfg.str("VERIFY.spec")) {
                self.vOpenPart(self.cfg.str("VERIFY.method"), row: self.cfg.str("VERIFY.row")) { self.vState("V1"); self.shot("V1", done) }
            }
        case "large":
            vOpenBoard(cfg.str("VERIFY.large")) { self.vState("V1"); self.shot("V1", done) }
        default:
            vOpenBoard(cfg.str("VERIFY.spec")) { self.vSelect(self.cfg.str("VERIFY.method")); self.vState("V1"); self.shot("V1", done) }
        }
    }
}

/// 5.4: the lower tier's name line takes one line (16) or, when it does not fit, two (30)
func vNameLineH(_ p: VPart, _ iw: CGFloat) -> CGFloat {
    let a = sa(p.verifyLabel, SF.smallBold, Pal.vBlue, sTightPara)
    return textSize(a, iw).height > linesH(a, 1) + 0.5 ? 30 : 16
}

/// a point of VDUMP edge: at most 2 decimals, no trailing zeros (10.3)
func vPt(_ x: CGFloat) -> String {
    var t = String(format: "%.2f", Double(x))
    while t.hasSuffix("0") { t.removeLast() }
    if t.hasSuffix(".") { t.removeLast() }
    return t == "-0" ? "0" : t
}
