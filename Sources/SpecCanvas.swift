import AppKit

// The spec view's drawing: one viewport-sized view that scrolls by itself (no tall document view, so its backing
// store is the size of the pane), draws only the primitives that meet the dirty rect, and lays out again only when
// the width or a fold changes (and, on a part detail, when the selection changes: the selected row's result is laid
// out under the row, 03 6.8). No timers: nothing runs while the page sits still.

// MARK: - measuring

let measureOpts: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
func textSize(_ a: NSAttributedString, _ w: CGFloat) -> NSSize {
    let r = a.boundingRect(with: NSSize(width: max(8, w), height: 1e6), options: measureOpts)
    return NSSize(width: ceil(r.width), height: ceil(r.height))
}
/// a link of the page's text: the JSON line it leads to and, for a schema name, that schema's name
struct SpecLink { let line: Int; let schema: String? }
/// the link (specLinkKey: a JSON line of this page) under a point of a text drawn `width` wide from its origin
func linkLine(_ a: NSAttributedString, width: CGFloat, at p: NSPoint) -> SpecLink? {
    var any = false
    a.enumerateAttribute(specLinkKey, in: NSRange(location: 0, length: a.length)) { v, _, stop in if v != nil { any = true; stop.pointee = true } }
    guard any else { return nil }
    let ts = NSTextStorage(attributedString: a)
    let lm = NSLayoutManager()
    let tc = NSTextContainer(size: NSSize(width: max(8, width), height: 1e6))
    tc.lineFragmentPadding = 0
    lm.addTextContainer(tc); ts.addLayoutManager(lm)
    lm.ensureLayout(for: tc)
    var frac: CGFloat = 0
    let g = lm.glyphIndex(for: p, in: tc, fractionOfDistanceThroughGlyph: &frac)
    guard g < lm.numberOfGlyphs, lm.boundingRect(forGlyphRange: NSRange(location: g, length: 1), in: tc).insetBy(dx: -1, dy: -1).contains(p) else { return nil }
    let ci = lm.characterIndexForGlyph(at: g)
    guard let line = ts.attribute(specLinkKey, at: ci, effectiveRange: nil) as? Int else { return nil }
    return SpecLink(line: line, schema: ts.attribute(specLinkNameKey, at: ci, effectiveRange: nil) as? String)
}

/// height of `n` lines of the first font in `a`
func linesH(_ a: NSAttributedString, _ n: Int) -> CGFloat {
    guard a.length > 0, let f = a.attribute(.font, at: 0, effectiveRange: nil) as? NSFont else { return 16 * CGFloat(n) }
    let p = a.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
    let one = ceil(f.ascender - f.descender + f.leading) + (p?.lineSpacing ?? 0)
    return one * CGFloat(n)
}
func chipW(_ s: String) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: SF.chip]).width) + 10 }
let chipH: CGFloat = 16

extension SpecVisual {
    func addText(_ a: NSAttributedString, _ r: NSRect, item: Int = -1) { prims.append(SPrim(k: .text, r: r, a: a, item: item)) }
    func addFill(_ r: NSRect, _ c: NSColor, radius: CGFloat = 0, item: Int = -1) { prims.append(SPrim(k: .fill, r: r, c: c, radius: radius, item: item)) }
    func addStroke(_ r: NSRect, _ c: NSColor, radius: CGFloat = 4, width: CGFloat = 1, dashed: Bool = false, item: Int = -1) {
        prims.append(SPrim(k: .stroke, r: r, c: c, radius: radius, dashed: dashed, item: item, lw: width))
    }
    func addRule(_ r: NSRect, _ c: NSColor = Pal.chromeLine) { prims.append(SPrim(k: .rule, r: r, c: c)) }
    /// chips laid left to right from `x`, wrapping inside `maxW`; returns the height used
    @discardableResult func addChips(_ cs: [(String, NSColor)], x: CGFloat, y: CGFloat, maxW: CGFloat, item: Int = -1) -> CGFloat {
        var cx = x, cy = y
        for (s, c) in cs {
            let w = min(chipW(s), maxW)
            if cx + w > x + maxW && cx > x { cx = x; cy += chipH + 4 }
            prims.append(SPrim(k: .chip, r: NSRect(x: cx, y: cy, width: w, height: chipH), a: attr(s, c, SF.chip), c: c, radius: 3, item: item))
            cx += w + 5
        }
        return cs.isEmpty ? 0 : cy - y + chipH
    }
    func chipsWidth(_ cs: [(String, NSColor)]) -> CGFloat { cs.reduce(0) { $0 + chipW($1.0) + 5 } - (cs.isEmpty ? 0 : 5) }

    func layout(width: CGFloat) {
        prims = []
        for it in items { it.rect = .zero }
        laidWidth = width
        layoutStale = false
        verify?.laidSel = sel; verify?.under = nil       // 03 6.8: layoutTable puts the selected row's result back
        let t0 = Date()
        layoutDoc(width)
        self.width = verify?.isBoard == true ? verify!.boardW : width
        // 11 5a: the board's figure at its scale (the items' rects scaled; the prims are drawn through the scale)
        if let vp = verify, vp.isBoard {
            vp.zoom = VZoom.z
            vp.figH = height - vp.figY
            if vp.zoom != 1 {
                let z = vp.zoom
                for it in items where it.rect != .zero && it.rect.minY >= vp.figY - 0.5 { it.rect = vp.zf(it.rect) }
                if vp.toggleRect.minY >= vp.figY { vp.toggleRect = vp.zf(vp.toggleRect) }
                if vp.relatedRect.minY >= vp.figY { vp.relatedRect = vp.zf(vp.relatedRect) }
                height = vp.figY + (height - vp.figY) * z
                self.width = max(vp.boardW * z, 32 + 2 * 16)
                // the column names keep their size and move sideways with the columns
                for i in prims.indices where prims[i].k == .text && abs(prims[i].r.minY - vp.colHeadY) < 0.5 { prims[i].r.origin.x *= z; prims[i].r.size.width = vp.colW * z - 4 }
            }
        }
        offsetX = min(offsetX, max(0, self.width - width))
        if let vp = verify, vTrace, vp.isBoard || vp.isPart {
            let boxes = prims.filter { $0.k == .pbox }.count, edges = prims.filter { $0.k == .edge }.count, marks = prims.filter { $0.k == .mark }.count
            say("VERIFY laid out \(vp.isBoard ? "board" : "part") width=\(Int(width.rounded())) prims=\(prims.count) boxes=\(boxes) edges=\(edges) marks=\(marks) placed=\(vp.isBoard && vp.placedNow ? 1 : 0) place=\(vp.isBoard && vp.placedNow ? String(format: "%.1f", vp.placeMs) : "0") in \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
        }
        // the folds can hide the selection: fall back to its nearest visible neighbour above
        if let s = sel, items[s].rect == .zero { sel = item(forLine: items[s].line) }
        // 11 5k: a part folded away or left out (request E) is not shown in the right pane either
        if let vp = verify, let id = vp.panelPart, let i = vp.partItem[id], items[i].rect == .zero { vp.panelPart = nil }
        if let vp = verify, let id = vp.peekPart, let i = vp.partItem[id], items[i].rect == .zero { vp.peekPart = nil }   // 11 5n: as H's
        if let vp = verify, vp.isPart, vp.laidSel != sel { layout(width: width); return }   // the result goes with the new selection (03 6.8)
        computeLit()
    }
}

// MARK: - the document

extension SpecVisual {
    func hidden(_ g: Int) -> Bool { g >= 0 && folded.contains(g) }

    func layoutDoc(_ width: CGFloat) {
        let x0: CGFloat = 28
        let W = max(360, width - x0 - 24)
        var y: CGFloat = 20
        for (b, g) in blocks {
            if hidden(g) { continue }
            switch b {
            case .title(let it, let t, let chips, let meta):
                let ts = textSize(t, W)
                addText(t, NSRect(x: x0, y: y, width: W, height: ts.height))
                y += ts.height + 6
                y += addChips(chips, x: x0, y: y, maxW: W) + 6
                if let meta { let ms = textSize(meta, W); addText(meta, NSRect(x: x0, y: y, width: W, height: ms.height)); y += ms.height }
                items[it].rect = NSRect(x: x0 - 10, y: 12, width: W + 20, height: y - 8)
                y += 10
            case .heading(let it, let level, let text, let key):
                let item = items[it]
                switch level {
                case 2:
                    y += 22
                    let foldable = item.toggles >= 0
                    let open = !folded.contains(item.toggles)
                    let a = sa((foldable ? (open ? "▾ " : "▸ ") : "") + text, SF.h2, Pal.fg)
                    let ts = textSize(a, W - 200)
                    addText(a, NSRect(x: x0 - (foldable ? 14 : 0), y: y, width: W - 180, height: ts.height))
                    if !key.isEmpty {
                        let k = sa(key + "  ·  行 \(item.line)", SF.monoSmall, Pal.lineNo)
                        let ks = textSize(k, 220)
                        addText(k, NSRect(x: x0 + W - ks.width, y: y + 4, width: ks.width + 2, height: ks.height))
                    }
                    y += ts.height + 4
                    addRule(NSRect(x: x0, y: y, width: W, height: 1))
                    item.rect = NSRect(x: x0 - 18, y: y - ts.height - 8, width: W + 26, height: ts.height + 12)
                    y += 10
                case 3:
                    y += 12
                    let a = sa(text, SF.h3, Pal.fg)
                    let ts = textSize(a, W)
                    addText(a, NSRect(x: x0, y: y, width: W, height: ts.height))
                    item.rect = NSRect(x: x0 - 10, y: y - 3, width: W + 20, height: ts.height + 6)
                    y += ts.height + 6
                default:
                    y += 8
                    let a = sa(text, SF.monoBold, item.kind == "method" ? Pal.decl : Pal.fg)
                    let cw = chipW(item.kind)
                    let ts = textSize(a, W - cw - 8)
                    addChips([(item.kind, chipColor(item.kind))], x: x0, y: y + 1, maxW: cw)
                    addText(a, NSRect(x: x0 + cw + 8, y: y, width: W - cw - 8, height: ts.height))
                    item.rect = NSRect(x: x0 - 10, y: y - 3, width: W + 20, height: ts.height + 6)
                    y += ts.height + 6
                }
            case .prose(let it, let a, let fromTexts, let indent):
                let x = x0 + indent + (fromTexts ? 12 : 0)
                let w = W - indent - (fromTexts ? 16 : 0)
                let ts = textSize(a, w)
                let r = NSRect(x: x, y: y + 4, width: w, height: ts.height)
                if fromTexts {
                    addFill(NSRect(x: x0 + indent, y: y, width: W - indent, height: ts.height + 8), Pal.bgGen, radius: 3)
                    addFill(NSRect(x: x0 + indent, y: y, width: 2.5, height: ts.height + 8), Pal.binding)
                }
                addText(a, r, item: it)
                items[it].rect = NSRect(x: x0 - 10, y: y, width: W + 20, height: ts.height + 8)
                y += ts.height + 14
            case .table(let t):
                y = layoutTable(t, x0: x0, W: W, y: y)
            case .figure:
                y = layoutFigure(x0: x0, W: W, y: y + 18)
            case .gap(let h):
                y += h
            case .board:
                y = layoutBoard(width: width, y: y)
            case .partHead:
                y = layoutPartHead(x0: x0, W: W, y: y)
            case .custom(let f):
                y = f(self, x0, min(W, 980), y)          // 04 8.3: W = min(max(360, width − 52), 980)
            }
        }
        height = y
    }

    func cellNaturalW(_ c: DCell) -> CGFloat {
        switch c {
        case .text(let a): return min(a.size().width, 2000) + 2
        case .chips(let cs): return chipsWidth(cs)
        case .marks(let m): return m.bar ? 169 : CGFloat(min(m.marks.count, 11)) * 13 - 3 + (m.label.map { $0.size().width + 6 } ?? 0)
        }
    }

    func layoutTable(_ t: DTable, x0: CGFloat, W: CGFloat, y y0: CGFloat) -> CGFloat {
        let n = t.head.count
        guard n > 0 else { return y0 }
        let open = t.group < 0 || !folded.contains(t.group)
        let rows = open ? t.rows : Array(t.rows.prefix(t.shown))
        let gap: CGFloat = 16
        let indentW: CGFloat = 14
        // column widths as an HTML table lays them out: every column gets its minimum (a name stays whole up to
        // 28 % of the width), and the room left goes to the columns in proportion to how much more they would take
        var ws = [CGFloat](repeating: 0, count: n)
        var mins = [CGFloat](repeating: 0, count: n), maxs = [CGFloat](repeating: 0, count: n)
        let tree = rows.contains { $0.indent > 0 }       // an indented tree keeps its deep rows on one line
        for c in 0..<n {
            var nat: CGFloat = sa(t.head[c], SF.smallBold, Pal.comment).size().width + 4
            for r in rows where c < r.cells.count { nat = max(nat, cellNaturalW(r.cells[c]) + (c == 0 ? CGFloat(r.indent) * indentW : 0)) }
            maxs[c] = min(nat, 1600)
            mins[c] = min(maxs[c], c == 0 ? W * (tree ? 0.45 : 0.28) : 110)
            if case .chips? = rows.first.map({ c < $0.cells.count ? $0.cells[c] : .text(NSAttributedString()) }) { mins[c] = min(maxs[c], 160) }
        }
        let avail = W - gap * CGFloat(n - 1)
        let sumMax = maxs.reduce(0, +), sumMin = mins.reduce(0, +)
        if !t.fixed.isEmpty {
            // the verification tables: fixed columns keep their width, the rest share what is left by weight
            var fixedSum: CGFloat = 0
            for c in 0..<min(n, t.fixed.count) { fixedSum += t.fixed[c] ?? 0 }
            let free = (0..<n).filter { $0 >= t.fixed.count || t.fixed[$0] == nil }
            let wsum = free.reduce(CGFloat(0)) { $0 + ($1 < t.weights.count ? t.weights[$1] : 1) }
            let rest = max(0, avail - fixedSum)
            for c in 0..<n {
                if c < t.fixed.count, let f = t.fixed[c] { ws[c] = f }
                else { ws[c] = rest * (c < t.weights.count ? t.weights[c] : 1) / max(1, wsum) }
            }
        } else if n == 1 { ws[0] = W }
        else if sumMax <= avail {
            ws = maxs
            if let wide = maxs.indices.max(by: { maxs[$0] < maxs[$1] }) { ws[wide] += avail - sumMax }
        } else if sumMin >= avail {
            ws = mins.map { $0 * avail / max(1, sumMin) }
        } else {
            let extra = avail - sumMin, want = max(1, sumMax - sumMin)
            for c in 0..<n { ws[c] = mins[c] + (maxs[c] - mins[c]) * extra / want }
        }
        var xs = [CGFloat](repeating: x0, count: n)
        for c in 1..<max(1, n) { xs[c] = xs[c - 1] + ws[c - 1] + gap }
        var y = y0 + 2
        // header: small dim labels at the column starts
        if n > 1 {
            for c in 0..<n {
                let h = t.head[c].contains("\t") ? sa(t.head[c], SF.smallBold, Pal.comment, sPara(2.5, tabs: [43, 86, 129])) : sa(t.head[c], SF.smallBold, Pal.comment)
                addText(h, NSRect(x: xs[c], y: y, width: ws[c], height: 16))
            }
            y += 18
            addRule(NSRect(x: x0, y: y, width: W, height: 0.5))
            y += 1
        }
        for r in rows {
            let pad: CGFloat = 5
            var h: CGFloat = 0
            var cellPrims: [SPrim] = []
            for c in 0..<min(n, r.cells.count) {
                let ind = c == 0 ? CGFloat(r.indent) * indentW : 0
                let w = ws[c] - ind
                switch r.cells[c] {
                case .text(let a):
                    guard a.length > 0 else { continue }
                    let s = textSize(a, w)
                    cellPrims.append(SPrim(k: .text, r: NSRect(x: xs[c] + ind, y: y + pad, width: w, height: s.height), a: a, item: r.item))
                    h = max(h, s.height)
                case .chips(let cs):
                    let before = prims.count
                    let ch = addChips(cs, x: xs[c] + ind, y: y + pad + 1, maxW: w, item: r.item)
                    cellPrims += prims[before...]; prims.removeSubrange(before...)
                    h = max(h, ch + 2)
                case .marks(let m):
                    let before = prims.count
                    let ch = layoutMarksCell(m, x: xs[c] + ind, y: y, w: w, item: r.item)
                    cellPrims += prims[before...]; prims.removeSubrange(before...)
                    h = max(h, ch)
                }
                if c == 0 && r.indent > 0 {
                    // a tree row: a thin guide for each level above it
                    for d in 0..<r.indent { cellPrims.append(SPrim(k: .rule, r: NSRect(x: xs[0] + CGFloat(d) * indentW + 4, y: y, width: 0.5, height: 0), c: Pal.chromeLine)) }
                }
            }
            h = max(h, 16) + pad * 2
            for i in cellPrims.indices where cellPrims[i].k == .rule { cellPrims[i].r.size.height = h }
            prims += cellPrims
            // 03 6.8: on a part detail, the selected row's result under the row; the row's rect takes it in
            var bh: CGFloat = 0
            if verify?.isPart == true, sel == r.item {
                let bx = n > 1 && (t.fixed.first ?? nil) != nil ? xs[1] : x0 + 16
                bh = layoutUnder(r.item, x: bx, w: min(x0 + W - bx, 760), top: y + h, rowH: h)
            }
            addRule(NSRect(x: x0, y: y + h + bh, width: W, height: 0.5), Pal.chromeLine.withAlphaComponent(0.6))
            items[r.item].rect = NSRect(x: x0 - 10, y: y, width: W + 20, height: h + bh)
            y += h + bh + 0.5
        }
        if t.foldItem >= 0 {
            let fi = items[t.foldItem]
            let a = sa(KeyHints.specFold(open: open, more: t.rows.count - t.shown), SF.small, Pal.mMod)
            addText(a, NSRect(x: x0, y: y + 5, width: W, height: 16))
            fi.rect = NSRect(x: x0 - 10, y: y, width: W + 20, height: 26)
            y += 26
        }
        return y + 8
    }
}

// MARK: - the overview figure at the top: the flow and the transitions

extension SpecVisual {
    func boxSize(_ b: FBox, _ w: CGFloat) -> CGFloat {
        let inner = w - 16
        let chipsW = chipsWidth(b.chips)
        let tw = inner - (b.chips.isEmpty ? 0 : (chipsW + 6 > inner * 0.5 ? 0 : chipsW + 6))
        var h = min(textSize(b.title, tw).height, linesH(b.title, b.lines) + 1)
        if !b.chips.isEmpty && chipsW + 6 > inner * 0.5 { h += chipH + 4 }
        if let s = b.sub { h += min(textSize(s, inner).height, linesH(s, 2) + 1) + 2 }
        return h + 12
    }
    /// a box: rounded fill, chips at the top right (or under the title when wide), title, a dim second line
    func drawBox(_ b: FBox, _ r: NSRect, fill: NSColor = Pal.bgCur) {
        addFill(r, fill, radius: 6, item: b.item)
        addStroke(r.insetBy(dx: 0.5, dy: 0.5), Pal.chromeLine, radius: 6, item: b.item)
        let inner = r.width - 16
        let chipsW = chipsWidth(b.chips)
        let wide = chipsW + 6 > inner * 0.5
        var y = r.minY + 6
        if !b.chips.isEmpty && !wide { addChips(b.chips, x: r.maxX - 8 - chipsW, y: y + 1, maxW: chipsW, item: b.item) }
        let tw = inner - (b.chips.isEmpty || wide ? 0 : chipsW + 6)
        let th = min(textSize(b.title, tw).height, linesH(b.title, b.lines) + 1)
        addText(b.title, NSRect(x: r.minX + 8, y: y, width: tw, height: th), item: b.item)
        y += th
        if !b.chips.isEmpty && wide { y += 2; y += addChips(b.chips, x: r.minX + 8, y: y, maxW: inner, item: b.item) + 2 }
        if let s = b.sub {
            let sh = min(textSize(s, inner).height, linesH(s, 2) + 1)
            addText(s, NSRect(x: r.minX + 8, y: y + 2, width: inner, height: sh), item: b.item)
        }
        items[b.item].rect = r
    }
    func bandTitle(_ s: String, _ x: CGFloat, _ y: CGFloat, _ W: CGFloat, note: String = "") -> CGFloat {
        let a = sa(s, SF.h2, Pal.fg)
        let h = textSize(a, W).height
        addText(a, NSRect(x: x, y: y, width: W, height: h))
        var yy = y + h + 2
        if !note.isEmpty {
            let n = sa(note, SF.small, Pal.comment)
            let nh = textSize(n, W).height
            addText(n, NSRect(x: x, y: yy, width: W, height: nh)); yy += nh
        }
        addRule(NSRect(x: x, y: yy + 3, width: W, height: 1))
        return yy + 12
    }
    func addEdge(_ a: Int, _ b: Int, from p0: NSPoint, to p1: NSPoint, dashed: Bool) {
        let dx = max(24, (p1.x - p0.x) * 0.5)
        let c1 = NSPoint(x: p0.x + dx, y: p0.y), c2 = NSPoint(x: p1.x - dx, y: p1.y)
        let r = NSRect(x: min(p0.x, p1.x), y: min(p0.y, p1.y) - 2, width: abs(p1.x - p0.x) + 1, height: abs(p1.y - p0.y) + 4)
        prims.append(SPrim(k: .edge, r: r, dashed: dashed, item: -1, pts: [p0, c1, c2, p1], ea: a, eb: b))
    }

    /// the edges added since `from` go under the boxes (a line that crosses a column passes behind its boxes)
    func sinkEdges(from start: Int) {
        guard start < prims.count else { return }
        let edges = prims[start...].filter { $0.k == .edge }
        guard !edges.isEmpty else { return }
        let rest = prims[start...].filter { $0.k != .edge }
        prims.replaceSubrange(start..., with: edges + rest)
    }

    func layoutFigure(x0: CGFloat, W: CGFloat, y y0: CGFloat) -> CGFloat {
        let f = fig
        var y = y0
        // flow / interface: columns of boxes, edges between them
        if !f.cols.isEmpty {
            y = bandTitle(f.flowTitle, x0, y, W, note: f.flowNote)
            let n = CGFloat(f.cols.count)
            let gap: CGFloat = n >= 5 ? 30 : 48
            let weights: [String: CGFloat] = ["User Actions": 1.2, "ViewModel": 1.2, "UseCase": 0.95, "Repository": 1.0, "API": 1.1, "Props": 1, "Component": 1.1, "Exposed Events": 1]
            let tw = f.cols.reduce(0) { $0 + (weights[$1.title] ?? 1) }
            let unit = (W - gap * (n - 1)) / tw
            var x = x0
            var colX: [CGFloat] = [], colW: [CGFloat] = []
            for c in f.cols { colX.append(x); let w = unit * (weights[c.title] ?? 1); colW.append(w); x += w + gap }
            for (i, c) in f.cols.enumerated() {
                let a = sa(c.title.uppercased() + "  \(c.boxes.count)", SF.smallBold, Pal.comment)
                addText(a, NSRect(x: colX[i], y: y, width: colW[i], height: 16))
            }
            y += 22
            let top = y
            var bottom = y
            let underFrom = prims.count
            // place each column: in order, a box sits level with the middle of the boxes that lead into it
            var midY: [Int: CGFloat] = [:]
            for (ci, c) in f.cols.enumerated() {
                var order = c.boxes
                if ci > 0 {
                    let key: (FBox) -> CGFloat = { b in
                        let ps = self.items[b.item].prev.compactMap { midY[$0] }
                        return ps.isEmpty ? 1e9 : ps.reduce(0, +) / CGFloat(ps.count)
                    }
                    let keyed = order.enumerated().map { ($0.offset, key($0.element), $0.element) }
                    order = keyed.sorted { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0 < $1.0 }.map { $0.2 }
                }
                var cy = top
                for b in order {
                    let h = boxSize(b, colW[ci])
                    var want = cy
                    let ps = items[b.item].prev.compactMap { midY[$0] }
                    if ci > 0, !ps.isEmpty { want = max(cy, ps.reduce(0, +) / CGFloat(ps.count) - h / 2) }
                    let r = NSRect(x: colX[ci], y: want, width: colW[ci], height: h)
                    drawBox(b, r, fill: f.cols[ci].title == "Component" && b.item == f.cols[ci].boxes.first?.item ? Pal.band : Pal.bgCur)
                    midY[b.item] = r.midY
                    cy = r.maxY + 7
                }
                bottom = max(bottom, cy)
            }
            for (a, b, dashed) in f.edges {
                let ra = items[a].rect, rb = items[b].rect
                guard ra != .zero, rb != .zero else { continue }
                if abs(ra.minX - rb.minX) < 1 {
                    // inside one column (a component's slots and states): a short bracket on the left
                    addEdge(a, b, from: NSPoint(x: ra.minX + 10, y: ra.maxY), to: NSPoint(x: rb.minX, y: rb.midY), dashed: dashed)
                } else {
                    addEdge(a, b, from: NSPoint(x: ra.maxX, y: ra.midY), to: NSPoint(x: rb.minX, y: rb.midY), dashed: dashed)
                }
            }
            sinkEdges(from: underFrom)
            y = bottom + 20
        }

        // transitions (screens) / used in (components): this one → condition → destination
        if f.self_ >= 0 && (!f.conds.isEmpty || !f.usedIn.isEmpty) {
            let isUsed = !f.usedIn.isEmpty
            y = bandTitle(isUsed ? "Used In Screens" : "Transitions", x0, y, W, note: isUsed ? "" : KeyHints.specTransitionsNote)
            let sw: CGFloat = 150
            let transFrom = prims.count
            let selfBox = FBox(item: f.self_, title: sa(items[f.self_].title, SF.monoBold, Pal.fg, sTightPara), sub: sa("この画面", SF.small, Pal.comment, sTightPara), lines: 2)
            let top = y
            if isUsed {
                let dw = min(320, W - sw - 80)
                var cy = top
                for b in f.usedIn {
                    let h = boxSize(b, dw)
                    let r = NSRect(x: x0 + sw + 80, y: cy, width: dw, height: h)
                    drawBox(b, r)
                    cy = r.maxY + 8
                }
                let sh = boxSize(selfBox, sw)
                let sr = NSRect(x: x0, y: top + max(0, (cy - top - 8 - sh) / 2), width: sw, height: sh)
                drawBox(selfBox, sr, fill: Pal.band)
                items[f.self_].rect = sr
                for b in f.usedIn {
                    let rb = items[b.item].rect
                    addEdge(f.self_, b.item, from: NSPoint(x: sr.maxX, y: sr.midY), to: NSPoint(x: rb.minX, y: rb.midY), dashed: false)
                }
                y = cy + 14
            } else {
                let cw = (W - sw - 60 - 60) * 0.6, dw = (W - sw - 60 - 60) * 0.4
                let cx = x0 + sw + 60, dx = cx + cw + 60
                var cy = top
                for b in f.conds {
                    let h = boxSize(b, cw)
                    let r = NSRect(x: cx, y: cy, width: cw, height: h)
                    drawBox(b, r)
                    cy = r.maxY + 6
                }
                // destinations level with the conditions that lead to them
                var dy = top
                for b in f.dests {
                    let srcs = f.trans.filter { $0.1 == b.item }.map { items[$0.0].rect.midY }
                    let h = boxSize(b, dw)
                    let want = srcs.isEmpty ? dy : max(dy, srcs.reduce(0, +) / CGFloat(srcs.count) - h / 2)
                    let r = NSRect(x: dx, y: want, width: dw, height: h)
                    drawBox(b, r)
                    dy = r.maxY + 8
                }
                let bottom = max(cy, dy)
                let sh = boxSize(selfBox, sw)
                let sr = NSRect(x: x0, y: top + max(0, (bottom - top - sh) / 2 - 4), width: sw, height: sh)
                drawBox(selfBox, sr, fill: Pal.band)
                for (c, d) in f.trans {
                    let rc = items[c].rect, rd = items[d].rect
                    addEdge(f.self_, c, from: NSPoint(x: sr.maxX, y: sr.midY), to: NSPoint(x: rc.minX, y: rc.midY), dashed: false)
                    addEdge(c, d, from: NSPoint(x: rc.maxX, y: rc.midY), to: NSPoint(x: rd.minX, y: rd.midY), dashed: false)
                }
                sinkEdges(from: transFrom)
                y = bottom + 14
            }
        }

        return y
    }
}

// MARK: - the canvas

final class SpecCanvas: NSView {
    weak var host: SpecHost?
    var v: SpecVisual?
    /// 11 5a: the zoom buttons as last drawn (view coordinates; 0 −, 1 the %, 2 +, 3 全体), the wheel's remainder,
    /// the pinch's running value and the change waiting for the next frame
    var zoomRects: [(NSRect, Int)] = []
    /// 11 5h.4: the scope caption's plate as drawn (view coordinates; .zero when not drawn)
    var captionPlate = NSRect.zero
    var zoomAcc: CGFloat = 0
    var pinch: CGFloat?
    var zoomPending: (pct: Int, at: NSPoint?)?
    /// 03 6.8 5: the first click of a double click on the part detail: the item it hit (nil: nothing), its time (the
    /// press's, then its release's) and its page
    var clickItem: (item: Int?, at: TimeInterval, page: ObjectIdentifier)?
    /// 03 6.8 5: the press now down made clickItem, so its release moves clickItem's time to the release
    var clickPress = false
    /// 11 5i: the last press of the board's related-only button: its time (the press's, then its release's) and its
    /// page. The second click of a double click presses the button again without being hit-tested (the first press
    /// may have scrolled the page, E17)
    var relatedPress: (at: TimeInterval, page: ObjectIdentifier)?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }

    var maxOffset: CGFloat { max(0, (v?.height ?? 0) - bounds.height) }
    func setOffset(_ o: CGFloat) {
        guard let v else { return }
        let n = min(maxOffset, max(0, o))
        if abs(n - v.offsetY) < 0.25 { return }
        v.offsetY = n
        needsDisplay = true
    }

    /// horizontal scroll is the board's alone; other pages never scroll sideways (00 7.2: their behaviour is unchanged)
    var maxOffsetX: CGFloat { v?.verify?.isBoard == true ? max(0, (v?.width ?? 0) - bounds.width) : 0 }
    func setOffsetX(_ o: CGFloat) {
        guard let v else { return }
        let n = min(maxOffsetX, max(0, o))
        if abs(n - v.offsetX) < 0.25 { return }
        v.offsetX = n
        needsDisplay = true
    }

    override func scrollWheel(with e: NSEvent) {
        guard v != nil else { return }
        let board = v?.verify?.isBoard == true
        // a zoom gesture carried to a page that is not the board (the page changed in it, ⌘[) is read as up and down
        // there: the other pages scroll up and down, as before K6 (3.5.7)
        let w = SpecCanvas.wheelWay(phase: e.phase, momentum: e.momentumPhase, dx: e.scrollingDeltaX, dy: e.scrollingDeltaY,
                                    axis: scrollAxis == 2 && !board ? 0 : scrollAxis, zoom: keymap.pointer(.pointerZoom, e) && board,
                                    sideways: maxOffsetX > 0)
        scrollAxis = w.axis
        if w.begins { zoomAcc = 0 }
        let dy = e.hasPreciseScrollingDeltas ? e.scrollingDeltaY : e.scrollingDeltaY * 16
        let dx = e.hasPreciseScrollingDeltas ? e.scrollingDeltaX : e.scrollingDeltaX * 16
        switch w.route {
        case .zoom: zoomWheel(e)
        case .vertical: setOffset((v?.offsetY ?? 0) - dy)
        case .horizontal: setOffsetX((v?.offsetX ?? 0) - dx)
        case .none: break
        }
    }
    var scrollAxis: Int?                  // the trackpad gesture in progress: 0 up and down, 1 sideways, 2 zoom (T18 14 sets it)

    enum WheelRoute: String { case zoom, vertical, horizontal, none }
    /// one wheel event's way (03 5.3, 3.5.7; T18 16 prints its table). `zoom` is this event's state: pointer.zoom's
    /// modifiers held on the board. A trackpad gesture (a phase or a momentum phase) takes its way first, before zoom
    /// and scroll part: .began or .mayBegin forget the last one (and the zoom's part of a step, `begins`), whatever the
    /// amounts, on every page; the first event with an amount sets it with its direction: sideways when
    /// abs(dx) > abs(dy), else zoom when `zoom`, else up and down. `zoom` is read only then: pressing or letting go of ⌘
    /// later in the gesture or its momentum changes nothing. The momentum's .ended or .cancelled forget it after this
    /// event (its .began does not). A zoom gesture's momentum does nothing (the zoom would run past where the fingers
    /// stopped it); a scroll gesture's momentum scrolls its way, with ⌘ too. A mouse wheel (no phase) is taken event by
    /// event: it zooms on an up or down turn with `zoom`, and otherwise scrolls by the larger amount. With nothing to
    /// scroll sideways (`sideways` false) every scroll is up and down
    static func wheelWay(phase: NSEvent.Phase, momentum: NSEvent.Phase, dx: CGFloat, dy: CGFloat, axis: Int?, zoom: Bool,
                         sideways: Bool) -> (route: WheelRoute, axis: Int?, begins: Bool) {
        guard !phase.isEmpty || !momentum.isEmpty else {
            if zoom && dy != 0 { return (.zoom, axis, false) }
            return (sideways && abs(dx) > abs(dy) ? .horizontal : .vertical, axis, false)
        }
        let begins = phase.contains(.began) || phase.contains(.mayBegin)
        let ends = momentum.contains(.ended) || momentum.contains(.cancelled)
        var a = begins ? nil : axis
        if a == nil, dx != 0 || dy != 0 { a = abs(dx) > abs(dy) ? 1 : zoom ? 2 : 0 }
        let route: WheelRoute
        switch a {
        case 2: route = momentum.isEmpty ? .zoom : .none
        case 1: route = sideways ? .horizontal : .vertical
        case 0: route = .vertical
        default: route = sideways ? .none : .vertical
        }
        return (route, ends ? nil : a, begins)
    }

    func relayoutIfNeeded() {
        guard let v, bounds.width > 50, host?.dragging != true else { return }
        if abs(v.laidWidth - bounds.width) > 0.5 || v.layoutStale || (v.verify?.isBoard == true && v.verify!.zoom != VZoom.z && v.laidWidth > 0)
            || (v.verify?.isPart == true && v.verify!.laidSel != v.sel && v.sel.map { v.items[$0].rect != .zero } == true) {
            let anchor = v.sel.map { v.items[$0].rect.minY - v.offsetY }
            v.layout(width: bounds.width)
            if let s = v.sel, let a = anchor { v.offsetY = min(maxOffset, max(0, v.items[s].rect.minY - a)) }
            v.offsetY = min(maxOffset, v.offsetY)
        }
    }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); relayoutIfNeeded() }

    override func draw(_ dirty: NSRect) {
        Pal.bg.setFill(); dirty.fill()
        guard let v else { return }
        relayoutIfNeeded()
        let board = v.verify?.isBoard == true
        if board { vDrawLanes(self, dirty) }               // 11 5f: the lanes, under everything else
        vBoxRounded = board
        defer { vBoxRounded = false }
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.saveGState()
        ctx.translateBy(x: -v.offsetX, y: -v.offsetY)
        let vis = dirty.offsetBy(dx: v.offsetX, dy: v.offsetY)
        let focused = window?.firstResponder === self
        // the selected row of the document: a band with a bar on its left (dimmer when the pane is not focused)
        if let s = v.sel, !v.items[s].boxed, v.items[s].rect.intersects(vis) {
            let r = v.items[s].rect
            (focused ? Pal.sel : Pal.bgCur).setFill(); NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4).fill()
            Pal.mMod.withAlphaComponent(focused ? 1 : 0.5).setFill(); NSRect(x: r.minX, y: r.minY + 2, width: 3, height: r.height - 4).fill()
        }
        // 11 5a: the board's figure goes through its scale; the rest of the page is at 100 %
        let zvp = v.verify.flatMap { $0.isBoard && $0.zoom != 1 ? $0 : nil }
        let zvis: NSRect = {
            guard let vp = zvp else { return vis }
            let top = max(vis.minY, vp.figY)
            return NSRect(x: vis.minX / vp.zoom, y: vp.figY + (top - vp.figY) / vp.zoom, width: vis.width / vp.zoom, height: max(0, vis.maxY - top) / vp.zoom)
        }()
        func inFigure(_ body: () -> Void) {
            guard let vp = zvp else { body(); return }
            ctx.saveGState()
            ctx.translateBy(x: 0, y: vp.figY); ctx.scaleBy(x: vp.zoom, y: vp.zoom); ctx.translateBy(x: 0, y: -vp.figY)
            body()
            ctx.restoreGState()
        }
        let dimming = v.lit.count > 1 && v.verify == nil
        let vpb = v.verify.flatMap { $0.isBoard ? $0 : nil }
        func drawPrims(_ fig: Bool, _ vr: NSRect) {
            var linesDrawn = false
            // 11 5h.3: the prims of the parts unrelated to the selection, kept to be drawn at the end in one layer
            var kept: [Int] = [], keptRect = NSRect.null
            for (pi, p) in v.prims.enumerated() where (zvp == nil || (p.r.minY >= zvp!.figY - 0.5) == fig) {
                // 11 5g.8: the board's polylines are drawn all together, where the first of them stands in prims
                if p.k == .edge && p.sub == 2 {
                    if fig && !linesDrawn { linesDrawn = true; drawBoardLines(v, vr, ctx) }
                    continue
                }
                guard p.r.intersects(vr) || (p.k == .edge && p.r.insetBy(dx: -4, dy: -4).intersects(vr)) else { continue }
                if let vp = vpb, vp.faint(v, p.item) { kept.append(pi); keptRect = keptRect.union(p.r); continue }
                // off the path: the text fades, the box keeps an opaque fill so the edges behind it stay behind it
                let dim = dimming && p.k != .fill && p.item >= 0 && v.items[p.item].col >= 0 && !v.lit.contains(p.item)
                if dim { ctx.saveGState(); ctx.setAlpha(0.45) }
                if p.k == .pbox, let vp = vpb, vTrace, vp.drawn != nil { vp.drawn!.clear.insert(p.item) }
                draw(p, v)
                if dim { ctx.restoreGState() }
            }
            guard let vp = vpb, !kept.isEmpty else { return }
            // (a) an opaque ground under each faint box: the lines sunk under the boxes do not show through them
            Pal.bg.setFill()
            for pi in kept where v.prims[pi].k == .pbox {
                let p = v.prims[pi]
                let plain = VBoxStyle(rawValue: p.sub) == .plain
                let r = p.r.insetBy(dx: plain ? 0.5 : 0.75, dy: plain ? 0.5 : 0.75), rad: CGFloat = plain ? 10 : 12
                NSBezierPath(roundedRect: r, xRadius: rad, yRadius: rad).fill()
            }
            // (b) one layer for all of them (an alpha per prim would let the box's ground show under its text)
            vBeginFaintLayer(ctx, vFaintAlpha(), keptRect.insetBy(dx: -12, dy: -12).intersection(vr), vp, lines: false)
            for pi in kept {
                let p = v.prims[pi]
                if p.k == .pbox, vTrace, vp.drawn != nil { vp.drawn!.faint.insert(p.item) }
                draw(p, v)
            }
            ctx.endTransparencyLayer(); ctx.restoreGState()
        }
        if zvp != nil { drawPrims(false, vis); inFigure { drawPrims(true, zvis) } } else { drawPrims(true, vis) }
        if let vp = v.verify, vp.isPart, let u = vp.under, u.item == v.sel { vDraw(u.ops, in: vis) }   // 03 6.8
        // the selected box of the figure: an accent outline on top
        if let s = v.sel, v.items[s].boxed, v.items[s].rect.intersects(vis) {
            if v.verify?.isBoard == true {
                let r = v.items[s].rect.insetBy(dx: -4, dy: -4)
                Pal.fg.withAlphaComponent(focused ? 1 : 0.55).setStroke()
                let b = NSBezierPath(roundedRect: r, xRadius: 13, yRadius: 13); b.lineWidth = 2.5; b.stroke()
                // the box's tag (on its top edge) goes over the outline again (4.7 7)
                inFigure { for p in v.prims where p.k == .chip && p.sub == 1 && p.item == s { draw(p, v) } }
            } else {
                let r = v.items[s].rect.insetBy(dx: -1.5, dy: -1.5)
                Pal.mMod.withAlphaComponent(focused ? 1 : 0.55).setStroke()
                let b = NSBezierPath(roundedRect: r, xRadius: 7, yRadius: 7); b.lineWidth = 2; b.stroke()
            }
        }
        // 11 5k: the part the right pane shows (a right click): its own outline (VPanelRing), outside the faint layer, so it
        // is as strong on a faint part; its tag goes over the outline again (faint again on a faint part)
        // 11 5n: not on the selection (the part under the pointer can be the selected one; its own outline is there)
        if let vp = v.verify, vp.isBoard, let s = vp.panelShown(), s != v.sel, v.items[s].boxed, v.items[s].rect.intersects(vis) {
            let o = VPanelRing.outset, r = v.items[s].rect.insetBy(dx: -o, dy: -o)
            VPanelRing.colour(vp.itemPart[s].flatMap { vp.part($0) }).withAlphaComponent(focused ? 1 : 0.55).setStroke()
            let b = NSBezierPath(roundedRect: r, xRadius: o + 9, yRadius: o + 9); b.lineWidth = VPanelRing.width; b.stroke()
            let tags = v.prims.filter { $0.k == .chip && $0.sub == 1 && $0.item == s }
            inFigure {
                let faint = vp.faint(v, s)
                if faint, let u = tags.map(\.r).reduce(nil as NSRect?, { acc, r in acc.map { $0.union(r) } ?? r }) {
                    Pal.bg.setFill()
                    for p in tags { NSBezierPath(roundedRect: p.r, xRadius: p.radius, yRadius: p.radius).fill() }
                    vBeginFaintLayer(ctx, vFaintAlpha(), u.insetBy(dx: -2, dy: -2), vp, lines: false)
                }
                for p in tags { draw(p, v) }
                if faint && !tags.isEmpty { ctx.endTransparencyLayer(); ctx.restoreGState() }
            }
            if vTrace, vp.drawn != nil { vp.drawn!.panelRing = s }
        }
        ctx.restoreGState()
        // the board's column names stay on top once they scroll away
        if let vp = v.verify, vp.isBoard, v.offsetY > vp.colHeadY, !vp.colHead.isEmpty {
            Pal.bg.setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: vp.colHeadH + 8).fill()
            for (i, a) in vp.colHead.enumerated() where i < vp.colX.count {
                a.draw(with: NSRect(x: vp.colX[i] * vp.zoom - v.offsetX, y: 4, width: vp.zoom == 1 ? vp.colW : vp.colW * vp.zoom - 4, height: vp.colHeadH), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            }
            Pal.chromeLine.setFill(); NSRect(x: 0, y: vp.colHeadH + 8 - 0.5, width: bounds.width, height: 0.5).fill()
        }
        drawScopeCaption()
        drawZoomButtons()
        // where the page is: a thin bar on the right edge (no fade timer)
        if v.height > bounds.height + 1 {
            let frac = bounds.height / v.height
            let h = max(24, bounds.height * frac)
            let y = (bounds.height - h) * (v.offsetY / max(1, maxOffset))
            Pal.comment.withAlphaComponent(0.35).setFill()
            NSBezierPath(roundedRect: NSRect(x: bounds.width - 6, y: y + 2, width: 3.5, height: h - 4), xRadius: 1.75, yRadius: 1.75).fill()
        }
        if maxOffsetX > 0 {
            let len = max(24, bounds.width * bounds.width / max(1, v.width))
            let x = (bounds.width - len) * (v.offsetX / max(1, maxOffsetX))
            Pal.comment.withAlphaComponent(0.35).setFill()
            NSBezierPath(roundedRect: NSRect(x: x + 2, y: bounds.height - 6, width: len - 4, height: 3.5), xRadius: 1.75, yRadius: 1.75).fill()
        }
    }

    func draw(_ p: SPrim, _ v: SpecVisual) {
        switch p.k {
        case .text:
            p.a?.draw(with: p.r, options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine])
        case .fill:
            p.c.setFill()
            if p.radius > 0 { NSBezierPath(roundedRect: p.r, xRadius: p.radius, yRadius: p.radius).fill() } else { p.r.fill() }
        case .rule:
            p.c.setFill(); p.r.fill()
        case .stroke:
            p.c.setStroke()
            let b = NSBezierPath(roundedRect: p.r, xRadius: p.radius, yRadius: p.radius); b.lineWidth = p.lw
            if p.dashed { b.setLineDash([4, 3], count: 2, phase: 0) }
            b.stroke()
        case .chip:
            (p.sub == 1 ? p.c : p.c.withAlphaComponent(0.16)).setFill()
            NSBezierPath(roundedRect: p.r, xRadius: p.radius, yRadius: p.radius).fill()
            if let a = p.a {
                let s = a.size()
                a.draw(with: NSRect(x: p.r.minX + 5, y: p.r.minY + (p.r.height - s.height) / 2, width: p.r.width - 8, height: s.height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            }
        case .edge:
            // never reached: drawPrims takes every board polyline to drawBoardLines (all three rounds, in the figure) and
            // skips them here; drawing one alone would break 5g.8's order of the rounds
            if p.sub == 2 { return }
            let lit = v.lit.count > 1
            let strong: Bool
            let col: NSColor
            if let vp = v.verify {
                strong = vp.strongEdge(v, p.ea, p.eb)
                col = strong ? Pal.mMod : Pal.comment.withAlphaComponent(0.55)
            } else {
                let onPath = lit && v.lit.contains(p.ea) && v.lit.contains(p.eb)
                let selEdge = v.sel.map { $0 == p.ea || $0 == p.eb } ?? false
                strong = onPath || (!lit && selEdge)
                col = strong ? Pal.mMod : Pal.comment.withAlphaComponent(lit ? 0.18 : 0.55)
            }
            col.setStroke()
            let b = NSBezierPath()
            b.move(to: p.pts[0]); b.curve(to: p.pts[3], controlPoint1: p.pts[1], controlPoint2: p.pts[2])
            b.lineWidth = strong ? 1.8 : 1
            if p.dashed { b.setLineDash([4, 3], count: 2, phase: 0) }
            b.stroke()
            // arrow head at the end
            let e = p.pts[3]
            let a = NSBezierPath()
            a.move(to: e); a.line(to: NSPoint(x: e.x - 6, y: e.y - 3.5)); a.line(to: NSPoint(x: e.x - 6, y: e.y + 3.5)); a.close()
            col.setFill(); a.fill()
        case .mark:
            drawVMark(VMark(rawValue: p.sub) ?? .hollow, in: p.r, radius: p.radius)
        case .pbox:
            let vp = v.verify
            let mocked = p.item >= 0 && (vp?.mocked.contains(p.item) ?? false)
            drawVBox(p.r, top: p.v, style: VBoxStyle(rawValue: p.sub) ?? .tests, dashed: p.dashed, mocked: mocked, tint: VTint(rawValue: p.tint), low: VTier(rawValue: Int(p.tier))?.color)
        }
    }

    func hit(_ pt: NSPoint) -> Int? {
        guard let v else { return nil }
        let q = NSPoint(x: pt.x + v.offsetX, y: pt.y + v.offsetY)
        var best: Int?
        var area = CGFloat.greatestFiniteMagnitude
        for (i, it) in v.items.enumerated() where it.rect != .zero && it.rect.contains(q) {
            let a = it.rect.width * it.rect.height
            if a < area { area = a; best = i }
        }
        return best
    }

    /// 11 5k: a right click on the board shows the part under it in the right pane (pointer.panel), the selection stays;
    /// elsewhere AppKit's as before
    override func rightMouseDown(with e: NSEvent) {
        guard isBoardPage, keymap.pointer(.pointerPanel, e) else { super.rightMouseDown(with: e); return }
        clickItem = nil; relatedPress = nil             // no first click of a double click (as the zoom buttons' line)
        window?.makeFirstResponder(self)
        host?.pane?.controller?.focus = .code
        verifyPanelClick(e)
    }

    override func mouseDown(with e: NSEvent) {
        clickPress = false
        window?.makeFirstResponder(self)
        host?.pane?.controller?.focus = .code
        // 11 5k: on the board a ⌃-click is the right click (before the zoom buttons and ⌘-click)
        if isBoardPage, keymap.pointer(.pointerPanel, e) { clickItem = nil; relatedPress = nil; verifyPanelClick(e); return }
        if zoomClick(convert(e.locationInWindow, from: nil)) { clickItem = nil; relatedPress = nil; return }
        if v?.verify != nil { verifyMouseDown(e); return }
        guard let i = hit(convert(e.locationInWindow, from: nil)) else { return }
        // 04 12: a pressable part (a card's button): select its card, then press
        if let v, let press = v.items[i].press { host?.select(v.items[i].parent >= 0 ? v.items[i].parent : i, reveal: false); press(); return }
        host?.select(i, reveal: false)
        if keymap.pointer(.pointerJump, e) {
            // a schema name in a type: its definition; elsewhere the row's own b
            if let l = link(at: convert(e.locationInWindow, from: nil)) { host?.pane?.controller?.specGoLocal(l.line, schema: l.schema); return }
            host?.pane?.controller?.bindingJump(); return
        }
        if e.clickCount == 2 { host?.activate(); return }
        if let v, v.items[i].toggles >= 0, e.clickCount == 1 { host?.toggleFold() }
    }

    override func mouseUp(with e: NSEvent) {
        // 03 6.8 5: a double click's interval counts from the release of the press that made clickItem
        if clickPress, clickItem != nil { clickItem?.at = e.timestamp }
        if clickPress, relatedPress != nil { relatedPress?.at = e.timestamp }
        clickPress = false
        super.mouseUp(with: e)
    }

    /// the link (a schema name in a type) under a point of the view
    func link(at q: NSPoint) -> SpecLink? {
        guard let v else { return nil }
        let pq = NSPoint(x: q.x, y: q.y + v.offsetY)
        return v.prims.lazy.filter { $0.k == .text && $0.r.contains(pq) }
            .compactMap { p in p.a.flatMap { linkLine($0, width: p.r.width, at: NSPoint(x: pq.x - p.r.minX, y: pq.y - p.r.minY)) } }.first
    }
    /// 11 5n (I11): the pointer's last place over the canvas (view coordinates; mouseMoved, otherMouseDragged), nil once
    /// it left the view, the window stopped being key, another page or tab came or a menu opened (I11b)
    var pointer: NSPoint?
    // ⌘ over a link: the pointing hand (checked only while ⌘ is down)
    private var tracking: NSTrackingArea?
    var handShown = false
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(t); tracking = t
    }
    func linkCursor(_ held: Bool) {
        var on = false
        if held, let w = window {
            let q = convert(w.mouseLocationOutsideOfEventStream, from: nil)
            on = bounds.contains(q) && link(at: q) != nil
        }
        if on { NSCursor.pointingHand.set(); handShown = true } else if handShown { NSCursor.arrow.set(); handShown = false }
    }
    override func mouseMoved(with e: NSEvent) {
        // 11 5n (I11b): where the pointer is, on every page of the canvas (moved on a part's page and back on the board
        // by a key, the point is the pointer's, not an old one of the board)
        let q = convert(e.locationInWindow, from: nil)
        pointer = q
        if v?.verify != nil {
            // 11 5n (I11): on the board, ⌥ waiting begins now, board.freeLook follows the pointer
            if isBoardPage { host?.pane?.controller?.freeLookPointerMoved() }
            verifyMouseMoved(q)
            return
        }
        linkCursor(keymap.pointer(.pointerJump, e))
    }
    /// 11 5n (I11b): while a mouse's button is held (board.freeLook on a button) the moves come as otherMouseDragged:
    /// the same way as mouseMoved
    override func otherMouseDragged(with e: NSEvent) { mouseMoved(with: e) }
    override func mouseExited(with e: NSEvent) {
        pointer = nil                                   // 11 5n: off the figure (board.freeLook keeps its last part)
        if handShown { NSCursor.arrow.set(); handShown = false }
        if v?.verify != nil { host?.pane?.controller?.verifyHover(nil) }
    }
    override func flagsChanged(with e: NSEvent) { let h = keymap.pointer(.pointerJump, e); linkCursor(h); host?.inspector.linkCursor(h); super.flagsChanged(with: e) }

    /// the keys the window handed on: through the window's key input with the context canvas (03 15.5: fps repeats a
    /// page held down itself); without the window's controller, by the table alone
    override func keyDown(with e: NSEvent) {
        if let c = host?.pane?.controller {
            if !c.handleInput(e, canvas: true) { super.keyDown(with: e) }
            return
        }
        if let a = KeyResolve.resolve(e, .canvas), page(a) { return }
        super.keyDown(with: e)
    }
    /// canvas.pageUp / pageDown (03 3.5.2): the figure a page up or down; false for any other action
    @discardableResult func page(_ a: KeyAction) -> Bool {
        switch a {
        case .canvasPageUp: setOffset((v?.offsetY ?? 0) - bounds.height * 0.9)
        case .canvasPageDown: setOffset((v?.offsetY ?? 0) + bounds.height * 0.9)
        default: return false
        }
        return true
    }
    /// 03 15.11 (page.halfDown, page.halfUp): the figure half of what is shown down (1) or up (-1), 15.12 (page.down, page.up;
    /// whole): as the page keys; the selection stays, as with them
    func turnPage(_ d: Int, whole: Bool) { setOffset((v?.offsetY ?? 0) + CGFloat(d) * bounds.height * (whole ? 0.9 : 0.5)) }
}

// MARK: - the selected item's details, under the figure

final class SpecInspector: NSView {
    weak var host: SpecHost?
    var v: SpecVisual?
    var hint: String?
    var offset: CGFloat = 0
    private var textH: CGFloat = 0, viewH: CGFloat = 0
    private var shownSel: Int?
    override var isFlipped: Bool { true }
    override func scrollWheel(with e: NSEvent) {
        let dy = e.hasPreciseScrollingDeltas ? e.scrollingDeltaY : e.scrollingDeltaY * 16
        let n = min(max(0, textH - viewH), max(0, offset - dy))
        if abs(n - offset) > 0.25 { offset = n; needsDisplay = true }
    }
    static let textTop: CGFloat = 34
    /// the header's button: the pane's height follows its text (自動) or stays where it was dragged (固定)
    var autoButton: NSRect {
        let t = autoLabel
        let w = ceil(t.size().width) + 14
        return NSRect(x: bounds.width - 12 - w, y: 9, width: w, height: 18)
    }
    var autoLabel: NSAttributedString { sa((host?.inspAuto ?? true) ? "高さ 自動" : "高さ 固定", SF.small, (host?.inspAuto ?? true) ? Pal.mMod : Pal.comment) }
    override func resetCursorRects() { addCursorRect(autoButton, cursor: .pointingHand) }

    override func mouseDown(with e: NSEvent) {
        if v?.pane != nil { window?.makeFirstResponder(host?.canvas); return }     // 04 8.4: the keys stay with the page
        if autoButton.insetBy(dx: -3, dy: -3).contains(convert(e.locationInWindow, from: nil)) { host?.toggleInspAuto(); window?.makeFirstResponder(host?.canvas); return }
        window?.makeFirstResponder(host?.canvas)
        // ⌘-click on a schema name in the text: its definition on the page
        guard keymap.pointer(.pointerJump, e), let l = link(at: convert(e.locationInWindow, from: nil)) else { return }
        host?.pane?.controller?.specGoLocal(l.line, schema: l.schema)
    }
    func link(at p: NSPoint) -> SpecLink? {
        guard let v, let s = v.sel, let d = v.items[s].detail, p.y > SpecInspector.textTop else { return nil }
        return linkLine(d, width: bounds.width - 32, at: NSPoint(x: p.x - 16, y: p.y - SpecInspector.textTop + offset))
    }
    private var tracking: NSTrackingArea?
    private var handShown = false
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(t); tracking = t
    }
    func linkCursor(_ held: Bool) {
        var on = false
        if held, !isHidden, let w = window {
            let q = convert(w.mouseLocationOutsideOfEventStream, from: nil)
            on = bounds.contains(q) && link(at: q) != nil
        }
        if on { NSCursor.pointingHand.set(); handShown = true } else if handShown { NSCursor.arrow.set(); handShown = false }
    }
    override func mouseMoved(with e: NSEvent) { linkCursor(keymap.pointer(.pointerJump, e)) }
    override func mouseExited(with e: NSEvent) { if handShown { NSCursor.arrow.set(); handShown = false } }
    override init(frame: NSRect) { super.init(frame: frame); clipsToBounds = true }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirty: NSRect) {
        Pal.chrome.setFill(); bounds.fill()
        Pal.chromeLine.setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: 0.5).fill()
        if let v, let pane = v.pane, let host {
            // 04 8.4: the change review's "構成図での位置"
            let c = host.paneContent(pane, bounds.width)
            let title = sa(pane.title, SF.bodyBold, Pal.fg), right = sa(c.right, SF.smallBold, Pal.fg)
            let tw = ceil(title.size().width) + 2, rw = ceil(right.size().width) + 2
            title.draw(at: NSPoint(x: 16, y: 10))
            right.draw(at: NSPoint(x: bounds.width - 16 - rw, y: 11))
            sa(c.note, SF.small, Pal.comment, sPara(0, mode: .byTruncatingTail)).draw(with: NSRect(x: 16 + tw + 12, y: 12, width: max(10, bounds.width - 16 - tw - 12 - rw - 28), height: 16), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            textH = c.height; viewH = bounds.height - SpecInspector.textTop - 8
            offset = min(offset, max(0, textH - viewH))
            let ctx = NSGraphicsContext.current!.cgContext
            ctx.saveGState()
            ctx.clip(to: NSRect(x: 0, y: SpecInspector.textTop, width: bounds.width, height: bounds.height - SpecInspector.textTop))
            ctx.translateBy(x: 16, y: SpecInspector.textTop - offset)
            for p in c.prims { host.canvas.draw(p, v) }
            ctx.restoreGState()
            return
        }
        guard let v, let s = v.sel else { return }
        let it = v.items[s]
        var x: CGFloat = 16
        let y: CGFloat = 10
        let cw = chipW(it.kind)
        let c = chipColor(it.kind)
        c.withAlphaComponent(0.16).setFill()
        NSBezierPath(roundedRect: NSRect(x: x, y: y + 1, width: cw, height: chipH), xRadius: 3, yRadius: 3).fill()
        attr(it.kind, c, SF.chip).draw(at: NSPoint(x: x + 5, y: y + 2))
        x += cw + 8
        let ab = autoButton
        let on = host?.inspAuto ?? true
        (on ? Pal.mMod.withAlphaComponent(0.14) : Pal.chrome).setFill()
        let bp = NSBezierPath(roundedRect: ab, xRadius: 4, yRadius: 4); bp.fill()
        (on ? Pal.mMod.withAlphaComponent(0.5) : Pal.chromeLine).setStroke(); bp.lineWidth = 1; bp.stroke()
        autoLabel.draw(at: NSPoint(x: ab.minX + 7, y: ab.minY + 1.5))
        let right = sa("JSON 行 \(it.line)" + KeyHints.specInspector(it.enter.map { "\(($0.0 as NSString).lastPathComponent):\($0.1)" }) + (hint.map { "  ·  " + $0 } ?? ""), SF.small, Pal.comment)
        let rw = min(right.size().width + 4, bounds.width * 0.55 - ab.width)
        right.draw(with: NSRect(x: ab.minX - 12 - rw, y: y + 2, width: rw, height: 16), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        let t = sa(it.title, SF.bodyBold, Pal.fg, sPara(0, mode: .byTruncatingTail))
        t.draw(with: NSRect(x: x, y: y, width: max(40, ab.minX - 12 - rw - 16 - x), height: 18), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        if shownSel != s { shownSel = s; offset = 0 }
        if let d = it.detail {
            let r = NSRect(x: 16, y: SpecInspector.textTop, width: bounds.width - 32, height: max(0, bounds.height - SpecInspector.textTop - 8))
            textH = textSize(d, r.width).height; viewH = r.height
            offset = min(offset, max(0, textH - viewH))
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: r).addClip()
            d.draw(with: NSRect(x: r.minX, y: r.minY - offset, width: r.width, height: textH + 2), options: [.usesLineFragmentOrigin, .usesFontLeading])
            NSGraphicsContext.restoreGraphicsState()
            if textH > viewH + 1 {
                let h = max(16, r.height * viewH / textH)
                let yy = r.minY + (r.height - h) * (offset / max(1, textH - viewH))
                Pal.comment.withAlphaComponent(0.35).setFill()
                NSBezierPath(roundedRect: NSRect(x: bounds.width - 6, y: yy, width: 3.5, height: h), xRadius: 1.75, yRadius: 1.75).fill()
            }
        } else { textH = 0 }
    }
}

// MARK: - the host inside the code pane: canvas (+ inspector for the figure)

final class SpecHost: NSView {
    weak var pane: CodePane?
    let canvas = SpecCanvas()
    let inspector = SpecInspector()
    let side = SpecAttrPanel()
    let partSide = VerifyPanel()            // the verification pages' panel (03 5.9)
    // 11 5f: the panel's plate and its shadow (the panel lives in the plate)
    lazy var plate: SoftPlate = { let p = SoftPlate(); partSide.removeFromSuperview(); p.addSubview(partSide); addSubview(p, positioned: .above, relativeTo: canvas); return p }()
    lazy var plateShadow: SlabShadow = { let s = SlabShadow(); addSubview(s, positioned: .below, relativeTo: plate); return s }()
    var partSideWant: CGFloat = 300         // its width on the board (kept while the app runs)
    var rowSideWant: CGFloat = 380          // its width on a part detail
    enum SideKind { case none, attr, verify }
    var sideKind: SideKind {
        guard let v else { return .none }
        if let vp = v.verify {
            switch vp.kind {
            case .board: return bounds.width >= 650 + 260 ? .verify : .none
            case .part: return bounds.width >= 420 + 300 ? .verify : .none
            default: return .none
            }
        }
        if let s = v.sel, v.items[s].node != nil { return .attr }
        return .none
    }
    let sideDiv = SpecDivider(vertical: true)
    let inspDiv = SpecDivider(vertical: false)
    var v: SpecVisual?
    /// the sizes the two borders were dragged to (kept while the app runs, as the side panes' are)
    var sideWant: CGFloat = 400
    var inspWant: CGFloat = 118
    var inspWantDetails: CGFloat = 260     // an OpenAPI page's pane (a whole operation): its own height
    /// the pane's height follows its text (all of it, up to leaving 180 pt of the page); the button in its header,
    /// or dragging its border, fixes it at the dragged height (kept while the app runs)
    var inspAuto = true
    private var autoMemo: (ObjectIdentifier, Int, CGFloat, CGFloat)?   // page, item, width -> text height
    /// while a border is dragged the page keeps its layout (laid out again once, on release)
    var dragging = false
    override var isFlipped: Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame)
        canvas.host = self; inspector.host = self; side.host = self; partSide.host = self
        canvas.clipsToBounds = true      // 11 5f.5: nothing of the figure outside its area (the SDK's default is false)
        addSubview(canvas); addSubview(inspector); addSubview(side); addSubview(partSide); addSubview(sideDiv); addSubview(inspDiv)
        sideDiv.onDrag = { [weak self] x in
            guard let self else { return }
            self.dragging = true
            switch self.sideKind {
            case .verify: if self.v?.verify?.isBoard == true { self.partSideWant = self.bounds.width - x } else { self.rowSideWant = self.bounds.width - x }
            default: self.sideWant = self.bounds.width - x
            }
            self.needsLayout = true
        }
        inspDiv.onDrag = { [weak self] y in guard let self else { return }; self.dragging = true; self.inspAuto = false
            if self.v?.detailsBelow == true { self.inspWantDetails = self.bounds.height - y } else { self.inspWant = self.bounds.height - y }
            self.needsLayout = true }
        for d in [sideDiv, inspDiv] { d.onEnd = { [weak self] in self?.endDrag() } }
    }
    required init?(coder: NSCoder) { fatalError() }

    func endDrag() {
        guard dragging else { return }
        dragging = false
        needsLayout = true; layoutSubtreeIfNeeded()
        canvas.relayoutIfNeeded(); canvas.needsDisplay = true
    }

    /// the attributes beside the page: while a row of a layout component is selected
    var sideW: CGFloat {
        switch sideKind {
        case .none: return 0
        case .verify: return v?.verify?.isBoard == true ? min(max(partSideWant, 260), bounds.width - 650) : min(max(rowSideWant, 300), bounds.width - 420)
        case .attr: return min(max(sideWant, 260), max(260, bounds.width - 360))
        }
    }
    /// the pane below shows the whole text of a selected box of the figure (a row of the document shows it itself)
    /// 04 8.4: the pane's content, kept for one (width, stamp).
    private var paneMemo: (CGFloat, String, (prims: [SPrim], height: CGFloat, note: String, right: String))?
    func paneContent(_ pane: VPane, _ width: CGFloat) -> (prims: [SPrim], height: CGFloat, note: String, right: String) {
        let st = pane.stamp()
        if let m = paneMemo, abs(m.0 - width) < 0.5, m.1 == st { return m.2 }
        let r = pane.build(width)
        paneMemo = (width, st, r)
        return r
    }
    var inspectorH: CGFloat {
        if let v, let pane = v.pane {
            let r = paneContent(pane, bounds.width)
            return min(max(SpecInspector.textTop + r.height + 14, 60), max(60, bounds.height - 180))
        }
        if v?.verify != nil { return 0 }
        guard let v, let s = v.sel, v.items[s].boxed || v.paneShows(s) else { return 0 }
        if inspAuto {
            let cap = max(60, bounds.height - 180)
            let w = max(100, bounds.width - sideW - 32)
            var th: CGFloat = 0
            if let m = autoMemo, m.0 == ObjectIdentifier(v), m.1 == s, abs(m.2 - w) < 0.5 { th = m.3 }
            else { th = v.items[s].detail.map { textSize($0, w).height } ?? 0; autoMemo = (ObjectIdentifier(v), s, w, th) }
            return min(max(SpecInspector.textTop + th + 14, 60), cap)
        }
        return min(max(v.detailsBelow ? inspWantDetails : inspWant, 60), max(60, bounds.height - 140))
    }
    func toggleInspAuto() {
        if inspAuto, !inspector.isHidden {
            // fixed from here at the height it has now
            if v?.detailsBelow == true { inspWantDetails = inspector.frame.height } else { inspWant = inspector.frame.height }
        }
        inspAuto.toggle()
        needsLayout = true; layoutSubtreeIfNeeded()
        if let s = v?.sel { select(s) }
    }
    override func layout() {
        super.layout()
        let sw = sideW, ih = inspectorH
        let mainW = bounds.width - sw
        side.isHidden = sideKind != .attr; partSide.isHidden = sideKind != .verify; sideDiv.isHidden = sw == 0
        side.frame = NSRect(x: mainW, y: 0, width: sw, height: bounds.height)
        partSide.frame = side.frame
        sideDiv.frame = NSRect(x: mainW - 3, y: 0, width: 6, height: bounds.height)
        inspector.isHidden = ih == 0; inspDiv.isHidden = ih == 0 || v?.pane != nil
        inspector.frame = NSRect(x: 0, y: bounds.height - ih, width: mainW, height: ih)
        inspDiv.frame = NSRect(x: 0, y: bounds.height - ih - 3, width: mainW, height: 6)
        canvas.frame = NSRect(x: 0, y: 0, width: mainW, height: bounds.height - ih)
        layoutPlate(mainW: mainW, sw: sw)
        window?.invalidateCursorRects(for: sideDiv); window?.invalidateCursorRects(for: inspDiv)
        side.needsDisplay = true; inspector.needsDisplay = true; partSide.needsDisplay = true
    }

    func show(_ nv: SpecVisual) {
        if v !== nv { nv.verify?.panelPart = nil }      // 11 5k: another page or tab ends the right pane's part
        if v !== nv { nv.verify?.freeLook = false; nv.verify?.peekPart = nil }  // 11 5n: and board.freeLook's (a rebuild carries it after)
        paneMemo = nil                                  // 04 8.4: a page's pane is never taken from another page
        v = nv
        canvas.v = nv; inspector.v = nv
        canvas.clickItem = nil                          // 03 6.8 5: a first click on the page before is no first click here
        canvas.relatedPress = nil
        side.invalidate(); partSide.invalidate()
        needsLayout = true
        layoutSubtreeIfNeeded()
        canvas.relayoutIfNeeded()
        // 11 5h.5: a board whose selection was cleared comes back with none
        if nv.sel == nil, nv.verify?.cleared != true { nv.sel = nv.items.indices.first { nv.items[$0].rect != .zero } }
        nv.computeLit()
        canvas.needsDisplay = true; inspector.needsDisplay = true
    }

    /// select an item; `reveal` scrolls it into view (keeping `frac` of the pane above it when it is far)
    func select(_ i: Int, reveal: Bool = true, frac: CGFloat? = nil, keepPanel: Bool = false) {
        guard let v, i >= 0, i < v.items.count else { return }
        let t0 = Date()
        let changed = v.sel != i
        v.sel = i
        v.verify?.cleared = false
        if !keepPanel { v.verify?.panelPart = nil }     // 11 5k: a selection (the same part again too) ends it
        // 11 5n: and board.freeLook held (the pane shows the selection; its scroll is not given back)
        if !keepPanel, let vp = v.verify, vp.freeLook { vp.freeLook = false; vp.peekPart = nil; partSide.freeLookEnded(back: false) }
        if let vp = v.verify, vp.isPart, changed, v.items[i].rect != .zero, canvas.bounds.width > 50 {
            // 03 6.8 4: the result goes under the new row; keys keep the page's place, a click keeps the row's
            if reveal { v.layout(width: canvas.bounds.width); v.offsetY = min(canvas.maxOffset, v.offsetY) }
            else { canvas.relayoutIfNeeded() }
        }
        v.computeLit()
        let ih = inspectorH
        if inspector.isHidden == (ih > 0) || side.isHidden == (sideKind == .attr) || partSide.isHidden == (sideKind == .verify)
            || (ih > 0 && abs(inspector.frame.height - ih) > 0.5) { needsLayout = true; layoutSubtreeIfNeeded() }
        if reveal {
            var r = v.items[i].rect
            let h = canvas.bounds.height
            // 03 6.8 4: a key that leaves the selection where it was: no scroll while any of the row and its result is on
            // the screen (its result may be being read); with nothing of them on it, the row alone is shown
            var still = false
            if !changed, let vp = v.verify, vp.isPart, let u = vp.under, u.item == i {
                if r.maxY > v.offsetY && r.minY < v.offsetY + h { still = true } else { r.size.height = u.rowH }
            }
            if let f = frac { canvas.setOffset(r.minY - h * f) }
            else if still {}
            else if r.minY < v.offsetY + 8 || r.maxY > v.offsetY + h - 8 {
                canvas.setOffset(r.height > h * 0.6 ? r.minY - 12 : r.minY - h * 0.3)
            }
        }
        if reveal, v.verify?.isBoard == true {
            let r = v.items[i].rect, w = canvas.bounds.width
            if r.minX < v.offsetX + 8 || r.maxX > v.offsetX + w - 8 { canvas.setOffsetX(r.minX - 16) }
        }
        if !reveal, changed, v.verify?.isPart == true {
            // 03 6.8 4: after a click, as far down as the result shows, never taking the row's top above 8 pt
            let r = v.items[i].rect, h = canvas.bounds.height
            let d = min(r.maxY - (v.offsetY + h - 8), r.minY - (v.offsetY + 8))
            if d > 0 { canvas.setOffset(v.offsetY + d) }
        }
        canvas.needsDisplay = true; inspector.needsDisplay = true; side.needsDisplay = true
        partSide.invalidate()
        if let vp = v.verify, vTrace {
            let ms = Date().timeIntervalSince(t0) * 1000
            vp.selectMaxMs = max(vp.selectMaxMs, ms)
            if vp.isPart, changed { vp.selectMs.append(ms) }               // 03 10.2 VKEYS 4
        }
        pane?.controller?.caretChanged()
    }

    func select(line: Int, frac: CGFloat? = nil) {
        guard let v else { return }
        if v.reveal(line: line), canvas.bounds.width > 50 { v.layout(width: canvas.bounds.width) }
        guard let i = v.item(forLine: line) else { return }
        select(i, frac: frac)
    }
    /// an item itself, its folds opened first (a schema found by name: later-d D2)
    func select(item i: Int) {
        guard let v, v.items.indices.contains(i) else { return }
        if v.reveal(item: i), canvas.bounds.width > 50 { v.layout(width: canvas.bounds.width) }
        select(i, frac: nil)
    }

    /// the visible items in page order (top to bottom, then left to right)
    var order: [Int] {
        guard let v else { return [] }
        // top to bottom; inside the flow, column by column
        return v.items.indices.filter { v.items[$0].rect != .zero && !v.items[$0].mouseOnly }.sorted { a, b in
            let ra = v.items[a].rect, rb = v.items[b].rect
            let ca = v.items[a].col, cb = v.items[b].col
            if ca >= 0 && cb >= 0 { return ca != cb ? ca < cb : (abs(ra.minY - rb.minY) > 2 ? ra.minY < rb.minY : ra.minX < rb.minX) }
            if ca >= 0 || cb >= 0 {
                // a flow box against something outside the flow: by the flow band's top
                let fa = ca >= 0 ? flowTop : ra.minY, fb = cb >= 0 ? flowTop : rb.minY
                if fa != fb { return fa < fb }
                return ca >= 0
            }
            return abs(ra.minY - rb.minY) > 2 ? ra.minY < rb.minY : ra.minX < rb.minX
        }
    }
    var flowTop: CGFloat { v?.items.filter { $0.col >= 0 && $0.rect != .zero }.map { $0.rect.minY }.min() ?? 0 }

    func move(_ d: Int) {
        guard let v else { return }
        if let vp = v.verify, vp.isBoard, v.sel == nil { pane?.controller?.verifyReselect(); return }     // 11 5h.5
        let o = order
        guard !o.isEmpty else { return }
        let cur = v.sel.flatMap { o.firstIndex(of: $0) } ?? -1
        let n = max(0, min(o.count - 1, cur + d))
        select(o[n])
    }
    func edge(_ toEnd: Bool) { let o = order; if let i = toEnd ? o.last : o.first { select(i) } }

    /// ← →: in the flow, along the edges (upstream / downstream); elsewhere, close or open the fold under the selection
    func horizontal(_ right: Bool) {
        if let v, let vp = v.verify, vp.isBoard, v.sel == nil { pane?.controller?.verifyReselect(); return }   // 11 5h.5
        guard let v, let s = v.sel else { return }
        let it = v.items[s]
        if it.col >= 0 {
            let cands = right ? it.next : it.prev
            if let t = cands.filter({ v.items[$0].rect != .zero }).min(by: { v.items[$0].rect.minY < v.items[$1].rect.minY }) { select(t) } else { appBeep() }
            return
        }
        if it.toggles >= 0 { if folded(it.toggles) == right { toggleFold() } }
    }
    func folded(_ g: Int) -> Bool { v?.folded.contains(g) ?? false }

    func toggleFold() {
        guard let v, let s = v.sel, v.items[s].toggles >= 0 else { appBeep(); return }
        let panelWas = v.verify?.panelPart
        let g = v.items[s].toggles
        let anchor = v.items[s].rect.minY - v.offsetY
        if v.folded.contains(g) { v.folded.remove(g) } else { v.folded.insert(g) }
        v.layout(width: canvas.bounds.width)
        if v.verify?.panelPart != panelWas { partSide.invalidate() }     // 11 5k: folded away, the pane goes back
        // the fold row or heading stays where it was on screen
        if let s2 = v.sel { canvas.setOffset(v.items[s2].rect.minY - anchor) }
        canvas.v?.offsetY = min(canvas.maxOffset, v.offsetY)
        canvas.needsDisplay = true; inspector.needsDisplay = true
        pane?.controller?.caretChanged()
    }

    /// 03 15.11 (fold.open, fold.close): the fold under the selection opened or closed; already so, nothing; none there, as
    /// toggleFold (a beep)
    func setFold(open: Bool) {
        if let v, let s = v.sel, v.items[s].toggles >= 0, folded(v.items[s].toggles) != open { return }
        toggleFold()
    }

    /// Enter: the item's own raw JSON (the spec's line, or a layout node's line in its layout file)
    func activate() {
        // 11 5k: on the board, Enter opens the part the right pane shows, whatever is selected
        if let vp = v?.verify, vp.isBoard, vp.panelShown() != nil { pane?.controller?.verifyActivate(); return }
        guard let v, let s = v.sel else { if v?.verify != nil { appBeep() }; return }   // 11 5h.5
        let it = v.items[s]
        if it.kind == "fold" { toggleFold(); return }
        if let press = it.press { press(); return }                                   // 04 12
        if pane?.controller?.code.current.map({ if case .review = $0.view { return true }; return false }) == true { pane?.controller?.reviewEnter(it); return }
        if v.verify != nil { pane?.controller?.verifyActivate(); return }
        pane?.controller?.specEnter(it)
    }

    func find(_ term: String, _ dir: Int) -> Bool {
        guard let v, !term.isEmpty else { return false }
        let o = order
        guard !o.isEmpty else { return false }
        let cur = v.sel.flatMap { o.firstIndex(of: $0) } ?? (dir > 0 ? -1 : o.count)   // none selected: from an end
        for k in 1...max(1, o.count) {
            let j = ((cur + dir * k) % o.count + o.count) % o.count
            if v.items[o[j]].searchText.range(of: term, options: .caseInsensitive) != nil { select(o[j]); return true }
        }
        // folded rows too: open their fold, then select
        // 11 5i: never a part the related-only filter leaves out (going there would turn the filter off)
        for (i, it) in v.items.enumerated() where it.rect == .zero && !(v.verify?.hides(i) ?? false)
            && it.searchText.range(of: term, options: .caseInsensitive) != nil {
            v.folded.removeAll()
            v.layout(width: canvas.bounds.width)
            select(i); return true
        }
        return false
    }

    var crumb: [String] {
        if let v, v.verify?.isBoard == true, v.sel == nil { return [] }     // 11 5h.5: the lead's last word is the strong one
        guard let v, let s = v.sel else { return ["表示"] }
        let it = v.items[s]
        var segs = [it.section]
        if it.title != it.section { segs.append(oneLine(it.title, max: 48)) }
        return segs
    }
    /// how far down the pane the selection sits (for the switch to the raw JSON)
    var selFrac: CGFloat {
        guard let v, let s = v.sel, canvas.bounds.height > 0 else { return 0.3 }
        return max(0.05, min(0.9, (v.items[s].rect.minY - v.offsetY) / canvas.bounds.height))
    }
}

// MARK: - the board's lines (11 5g.8)

extension SpecCanvas {
    /// every polyline of the board whose rect meets `vr`, in three rounds: the faint ones (0.18), the weak ones (0.55), then the strong ones
    func drawBoardLines(_ v: SpecVisual, _ vr: NSRect, _ ctx: CGContext) {
        let idx = v.prims.indices.filter { v.prims[$0].k == .edge && v.prims[$0].sub == 2 && v.prims[$0].r.intersects(vr) }
        guard !idx.isEmpty else { return }
        let vp = v.verify
        let tier = { (i: Int) -> VLineTier in vp?.lineTier(v, v.prims[i].ea, v.prims[i].eb) ?? .weak }
        let scale = (vp?.zoom ?? 1) * (window?.backingScaleFactor ?? 2)
        // 11 5h.2: three rounds: the faint lines (0.18), the weak ones (0.55), each laid on as one transparent layer
        // (opaque inside, so a solid line over a dashed one stays solid), then the strong ones
        for (t, alpha) in [(VLineTier.faint, vFaintLineAlpha), (.weak, vWeakLineAlpha), (.strong, 1)] {
            let mine = idx.filter { tier($0) == t }
            guard !mine.isEmpty else { continue }
            if vTrace, vp?.drawn != nil { for i in mine { vp!.drawn!.lines[i] = t } }
            let lines = mine.map { v.prims[$0] }
            if t == .strong { vStrokeBoardLines(lines, strong: true, ctx: ctx, scale: scale); continue }
            // the layer only over these lines in view (their rects already hold the heads and the round ends)
            let area = lines.dropFirst().reduce(lines[0].r) { $0.union($1.r) }.intersection(vr)
            vBeginFaintLayer(ctx, alpha, area, vp, lines: true)     // notes the faint lines' alpha (not the weak ones')
            vStrokeBoardLines(lines, strong: false, ctx: ctx, scale: scale)
            ctx.endTransparencyLayer(); ctx.restoreGState()
        }
    }
}

/// One round of 5g.8: all dashed lines as one path, then all solid lines as one path, then all arrow heads as one
/// path (lines on the same way do not darken where they overlap). `scale` = the figure's scale x the screen's.
/// The weak colour is opaque here: drawBoardLines lays the faint and weak rounds on at 0.18 and 0.55, each as one layer.
func vStrokeBoardLines(_ lines: [SPrim], strong: Bool, ctx: CGContext, scale: CGFloat) {
    guard !lines.isEmpty else { return }
    let width: CGFloat = strong ? 1.8 : 1
    let col = strong ? Pal.mMod : Pal.comment
    let n = max(1, Int((width * scale).rounded()))
    let toDev = ctx.userSpaceToDeviceSpaceTransform, toUser = toDev.inverted()
    /// a coordinate across a straight piece, on the pixel centre (odd n) or the pixel edge (even n)
    func snapX(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
        let d = CGPoint(x: x, y: y).applying(toDev)
        let sx = n % 2 == 1 ? floor(d.x) + 0.5 : d.x.rounded()
        return CGPoint(x: sx, y: d.y).applying(toUser).x
    }
    func snapY(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
        let d = CGPoint(x: x, y: y).applying(toDev)
        let sy = n % 2 == 1 ? floor(d.y) + 0.5 : d.y.rounded()
        return CGPoint(x: d.x, y: sy).applying(toUser).y
    }
    let dashed = NSBezierPath(), solid = NSBezierPath(), heads = NSBezierPath()
    for p in lines where p.pts.count >= 2 {
        var q = p.pts
        // the points' coordinates across their pieces go to the pixel grid; the prims keep theirs
        let raw = p.pts
        for i in 0..<raw.count {
            let horizPrev = i > 0 && abs(raw[i - 1].y - raw[i].y) < 0.001
            let horizNext = i + 1 < raw.count && abs(raw[i + 1].y - raw[i].y) < 0.001
            let vertPrev = i > 0 && abs(raw[i - 1].x - raw[i].x) < 0.001
            let vertNext = i + 1 < raw.count && abs(raw[i + 1].x - raw[i].x) < 0.001
            if horizPrev || horizNext { q[i].y = snapY(raw[i].x, raw[i].y) }
            if vertPrev || vertNext { q[i].x = snapX(raw[i].x, raw[i].y) }
        }
        let b = p.dashed ? dashed : solid
        b.move(to: q[0])
        let last = q.count - 1
        for i in 1..<last {
            let a = q[i - 1], c = q[i], d = q[i + 1]
            let l0 = hypot(c.x - a.x, c.y - a.y), l1 = hypot(d.x - c.x, d.y - c.y)
            // radius 5, at most half the shorter piece; the last corner leaves the arrow's 6 straight
            let r = min(5, l0 / 2, l1 / 2, i + 1 == last ? max(0, l1 - 6) : l1)
            if r < 0.01 { b.line(to: c); continue }
            b.appendArc(from: c, to: d, radius: r)
        }
        b.line(to: q[last])
        // the head: 6 long, 3.5 each side, along the last piece
        let e = q[last], f = q[last - 1]
        let len = max(0.001, hypot(e.x - f.x, e.y - f.y))
        let ux = (e.x - f.x) / len, uy = (e.y - f.y) / len
        heads.move(to: e)
        heads.line(to: NSPoint(x: e.x - 6 * ux - 3.5 * uy, y: e.y - 6 * uy + 3.5 * ux))
        heads.line(to: NSPoint(x: e.x - 6 * ux + 3.5 * uy, y: e.y - 6 * uy - 3.5 * ux))
        heads.close()
    }
    col.setStroke(); col.setFill()
    if !dashed.isEmpty { dashed.lineWidth = width; dashed.setLineDash([4, 3], count: 2, phase: 0); dashed.stroke() }
    if !solid.isEmpty { solid.lineWidth = width; solid.stroke() }
    if !heads.isEmpty { heads.fill() }
}
