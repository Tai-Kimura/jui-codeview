import AppKit

// The legend (docs/verify/03-viewer-ui.md 7): the same marks and boxes as the pages, drawn by the same functions.
// Words live in VText.

final class LegendView: NSView {
    private var ops: [VOp] = []
    private(set) var contentH: CGFloat = 0
    private(set) var columns = 1
    var offset: CGFloat = 0
    override var isFlipped: Bool { true }
    override init(frame: NSRect) { super.init(frame: frame); clipsToBounds = true }
    required init?(coder: NSCoder) { fatalError() }

    func scroll(by d: CGFloat) {
        let n = min(max(0, contentH - bounds.height), max(0, offset + d))
        if abs(n - offset) > 0.25 { offset = n; needsDisplay = true }
    }
    override func scrollWheel(with e: NSEvent) {
        let dy = e.hasPreciseScrollingDeltas ? e.scrollingDeltaY : e.scrollingDeltaY * 16
        scroll(by: -dy)
    }

    override func draw(_ dirty0: NSRect) {
        let dirty = dirty0.intersection(bounds)
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.saveGState()
        ctx.translateBy(x: 0, y: -offset)
        vDraw(ops, in: dirty.offsetBy(dx: 0, dy: offset))
        ctx.restoreGState()
    }

    private var platforms: [String] = []
    func build(width w: CGFloat, platforms: [String]) {
        self.platforms = platforms
        columns = w >= 840 ? 2 : 1
        let colW = columns == 2 ? (w - 24) / 2 : w
        let left = VOpWriter(x: 0, y: 0, w: colW)
        let right = columns == 2 ? VOpWriter(x: colW + 24, y: 0, w: colW) : left
        section1(left); section2(left); sectionTiers(left); section3(left)
        section4(right); section5(right); section6(right); section7(right)
        ops = left.ops + (right === left ? [] : right.ops)
        contentH = max(left.y, right.y)
        needsDisplay = true
    }

    private func title(_ wr: VOpWriter, _ s: String) { wr.text(sa(s, SF.h2, Pal.fg), gap: 10) }

    private func section1(_ wr: VOpWriter) {
        title(wr, VText.lg1)
        var x = wr.x, rowTop = wr.y, rowH: CGFloat = 0
        for s in VText.lg1Samples {
            if x + 150 > wr.x + wr.w { x = wr.x; rowTop += rowH + 12; rowH = 0 }
            let box = NSRect(x: x, y: rowTop, width: 150, height: 106)
            wr.ops.append(.box(box, 56, VBoxStyle(rawValue: s.style) ?? .tests, Pal.vActCheck))
            wr.ops.append(.text(sa(s.top, SF.bodyBold, Pal.fg), NSRect(x: x + 10, y: rowTop + 7, width: 130, height: 16)))
            wr.ops.append(.text(sa(s.ident, SF.monoSmall, Pal.vInk2), NSRect(x: x + 10, y: rowTop + 25, width: 130, height: 14)))
            let none = s.style == 2
            wr.ops.append(.text(sa(s.low, SF.smallBold, none ? Pal.vActCheck : Pal.vBlue, sPara(1.5, mode: .byTruncatingTail)), NSRect(x: x + 10, y: rowTop + 62, width: 130, height: 16)))
            if s.style == 0 { for i in 0..<4 { wr.ops.append(.mark(.solid, NSRect(x: x + 10 + CGFloat(i) * 13, y: rowTop + 83, width: 10, height: 10), 2)) } }
            else { wr.ops.append(.text(sa(s.sub, none ? SF.smallBold : SF.small, none ? Pal.vActCheck : Pal.vInk2, sPara(1.5, mode: .byTruncatingTail)), NSRect(x: x + 10, y: rowTop + 80, width: 130, height: 16))) }
            let t = NSMutableAttributedString(attributedString: sa(s.bold, SF.bodyBold, Pal.fg)); t.append(sa(s.text, SF.body, Pal.fg))
            let th = textSize(t, 150).height
            wr.ops.append(.text(t, NSRect(x: x, y: box.maxY + 6, width: 150, height: th)))
            rowH = max(rowH, 106 + 6 + th)
            x += 150 + 12
        }
        wr.y = rowTop + rowH + 22
    }

    private func section2(_ wr: VOpWriter) {
        title(wr, VText.lg2)
        let cols: [CGFloat] = [44, 120, max(120, wr.w - 44 - 120 - 150), 150]
        var x = wr.x
        for (i, h) in VText.lg2Head.enumerated() { wr.ops.append(.text(sa(h, SF.smallBold, Pal.vInk3), NSRect(x: x, y: wr.y, width: cols[i] - 8, height: 16))); x += cols[i] }
        wr.y += 20
        let marks: [VMark] = [.solid, .half, .alert, .hollow, .hatch, .ring]
        for (i, row) in VText.lg2Rows.enumerated() {
            let a = sa(row.1, SF.body, Pal.fg), b = sa(row.2, SF.body, Pal.fg)
            let h = max(18, textSize(a, cols[2] - 8).height, textSize(b, cols[3]).height)
            wr.ops.append(.mark(marks[i], NSRect(x: wr.x, y: wr.y + 1, width: 28, height: 16), marks[i] == .ring ? 8 : 4))
            wr.ops.append(.text(sa(row.0, SF.bodyBold, Pal.fg), NSRect(x: wr.x + cols[0], y: wr.y, width: cols[1] - 8, height: h)))
            wr.ops.append(.text(a, NSRect(x: wr.x + cols[0] + cols[1], y: wr.y, width: cols[2] - 8, height: h)))
            wr.ops.append(.text(b, NSRect(x: wr.x + cols[0] + cols[1] + cols[2], y: wr.y, width: cols[3], height: h)))
            wr.y += h + 8
        }
        for n in VText.lg2Notes { wr.text(sa(n, SF.small, Pal.vInk3), gap: 4) }
        wr.space(18)
    }

    /// 11 5e 6: the four tiers and the states in each
    private func sectionTiers(_ wr: VOpWriter) {
        title(wr, VText.lgTiers)
        for t in VTier.allCases {
            let r = NSRect(x: wr.x, y: wr.y + 1, width: 28, height: 16)
            switch t {
            case .now: wr.ops.append(.mark(.alert, r, 4))
            case .check: wr.ops.append(.fill(r, Pal.vActCheck, 4))
            case .unmeasured: wr.ops.append(.mark(.hollow, r, 4))
            case .verified: wr.ops.append(.mark(.solid, r, 4))
            }
            let a = NSMutableAttributedString(attributedString: sa(t.name, SF.bodyBold, t.color))
            a.append(sa("　" + VText.lgTierStates[t.rawValue], SF.body, Pal.fg))
            let h = max(18, textSize(a, wr.w - 40).height)
            wr.ops.append(.text(a, NSRect(x: wr.x + 40, y: wr.y, width: wr.w - 40, height: h)))
            wr.y += h + 6
        }
        wr.text(sa(VText.lgTiersNote, SF.small, Pal.vInk3), gap: 18)
    }

    private func section3(_ wr: VOpWriter) {
        title(wr, VText.lg3)
        let qw = (wr.w - 24) / 4
        var maxH: CGFloat = 0
        let names = platforms.map { vPlatformName($0) }.joined(separator: VText.dot)
        for (i, it0) in VText.lg3Items.enumerated() {
            let it = (it0.0, i == 1 ? VText.lg3Test(names) : it0.1)
            let x = wr.x + CGFloat(i) * (qw + 8)
            wr.ops.append(.mark(.solid, NSRect(x: x, y: wr.y, width: qw, height: 12), 3))
            wr.ops.append(.text(sa(it.0, SF.bodyBold, Pal.fg), NSRect(x: x, y: wr.y + 18, width: qw, height: 18)))
            let d = sa(it.1, SF.small, Pal.vInk2)
            let dh = textSize(d, qw).height
            wr.ops.append(.text(d, NSRect(x: x, y: wr.y + 38, width: qw, height: dh)))
            maxH = max(maxH, 38 + dh)
        }
        wr.y += maxH + 10
        wr.ops.append(.rule(NSRect(x: wr.x, y: wr.y, width: wr.w, height: 0.5), Pal.chromeLine))
        wr.y += 10
        let bars: [[VMark]] = [[.solid, .solid, .gap, .solid], [.solid, .gap, .hollow, .hollow], [.solid, .solid, .solid, .hollow]]
        for (i, b) in bars.enumerated() {
            for (k, m) in b.enumerated() { wr.ops.append(.mark(m, NSRect(x: wr.x + CGFloat(k) * 31, y: wr.y + 4, width: 28, height: 10), 3)) }
            let t = sa(VText.lg3Bars[i], SF.body, Pal.fg)
            let th = textSize(t, wr.w - 132).height
            wr.ops.append(.text(t, NSRect(x: wr.x + 132, y: wr.y, width: wr.w - 132, height: th)))
            wr.y += max(18, th) + 6
        }
        wr.space(18)
    }

    private func section4(_ wr: VOpWriter) {
        title(wr, VText.lg4)
        let twoCols = columns == 2      // the out-of-scope box: right of the scope in two columns, below it in one
        let leftW = twoCols ? wr.w * 0.6 : wr.w
        let top = wr.y
        let inner = VOpWriter(x: wr.x + 12, y: top + 10, w: leftW - 24)
        inner.text(sa(VText.inScope, SF.smallBold, Pal.vBlue), gap: 6)
        var cx = inner.x
        for c in VText.lg4Chips {
            let a = attr(c, Pal.fg, SF.bodyBold)
            let w = ceil(a.size().width) + 20
            if cx + w > inner.x + inner.w { cx = inner.x; inner.y += 34 }
            let r = NSRect(x: cx, y: inner.y, width: w, height: 28)
            inner.ops.append(.fill(r, Pal.bg, 8)); inner.ops.append(.stroke(r, Pal.fg, 8, 1.5, []))
            inner.ops.append(.text(a, NSRect(x: r.minX + 10, y: r.minY + 6, width: w - 16, height: 18)))
            cx += w + 8
        }
        inner.y += 34
        let box = NSRect(x: wr.x, y: top, width: leftW, height: inner.y + 6 - top)
        wr.ops.append(.fill(box, Pal.vBlue.withAlphaComponent(0.08), 14)); wr.ops.append(.stroke(box, Pal.vBlue, 14, 2, [6, 4]))
        wr.ops += inner.ops
        var y = box.maxY + 8
        let m = attr(VText.lg4Mock, Pal.fg, SF.body)
        let mh = textSize(m, leftW - 20).height + 12
        let mr = NSRect(x: wr.x, y: y, width: leftW, height: mh)
        wr.ops.append(.fill(mr, Pal.bg, 8)); wr.ops.append(.stroke(mr, Pal.fg, 8, 1.5, [4, 3]))
        wr.ops.append(.text(m, NSRect(x: mr.minX + 10, y: mr.minY + 6, width: leftW - 20, height: mh - 12)))
        y = mr.maxY + 10
        let ox = twoCols ? wr.x + leftW + 12 : wr.x, ow = twoCols ? wr.w - leftW - 12 : wr.w
        let oy = twoCols ? top : y
        let lines = VText.lg4Out.enumerated().map { sa($0.element, $0.offset == 0 ? SF.smallBold : SF.body, $0.offset == 0 ? Pal.vInk3 : Pal.fg) }
        let oh = lines.reduce(CGFloat(20)) { $0 + textSize($1, ow - 24).height + 4 }
        let orr = NSRect(x: ox, y: oy, width: ow, height: oh)
        wr.ops.append(.fill(orr, Pal.bgGen, 14))
        var ly = oy + 10
        for l in lines { let h = textSize(l, ow - 24).height; wr.ops.append(.text(l, NSRect(x: ox + 12, y: ly, width: ow - 24, height: h))); ly += h + 4 }
        wr.y = max(y, twoCols ? orr.maxY + 10 : orr.maxY + 10)
        wr.text(sa(VText.lg4Note, SF.small, Pal.vInk3), gap: 18)
    }

    private func section5(_ wr: VOpWriter) {
        title(wr, VText.lg5)
        for (i, it) in VText.lg5Items.enumerated() {
            let last = i == VText.lg5Items.count - 1
            let a = sa(it.0, SF.bodyBold, Pal.fg), b = sa(it.1, SF.small, Pal.vInk2)
            let h = 20 + textSize(a, wr.w - 20).height + textSize(b, wr.w - 20).height
            let r = NSRect(x: wr.x, y: wr.y, width: wr.w, height: h)
            if last { wr.ops.append(.fill(r, Pal.bgGen, 10)) }
            wr.ops.append(.stroke(r, Pal.chromeLine, 10, 1, last ? [4, 3] : []))
            let ah = textSize(a, wr.w - 20).height
            wr.ops.append(.text(a, NSRect(x: r.minX + 10, y: r.minY + 10, width: wr.w - 20, height: ah)))
            wr.ops.append(.text(b, NSRect(x: r.minX + 10, y: r.minY + 10 + ah, width: wr.w - 20, height: textSize(b, wr.w - 20).height)))
            wr.y = r.maxY + 6
        }
        wr.text(sa(VText.lg5Note, SF.small, Pal.vInk3), gap: 18)
    }

    private func section6(_ wr: VOpWriter) {
        title(wr, VText.lg6)
        for (i, it) in VText.lg6Items.enumerated() {
            let r = NSRect(x: wr.x, y: wr.y + 1, width: 28, height: 16)
            switch i {
            case 0: wr.ops.append(.mark(.solid, r, 4))
            case 1:
                wr.ops.append(.fill(NSRect(x: r.minX, y: r.minY, width: r.width / 2, height: r.height), Pal.vActNow, 0))
                wr.ops.append(.fill(NSRect(x: r.midX, y: r.minY, width: r.width / 2, height: r.height), Pal.vActCheck, 0))
            case 2: wr.ops.append(.fill(r, Pal.vOrangeBg, 4)); wr.ops.append(.stroke(r.insetBy(dx: 1, dy: 1), Pal.vOrange, 3, 2, []))
            case 3: wr.ops.append(.mark(.hatch, r, 4))
            case 4: wr.ops.append(.mark(.hollow, r, 4))
            default: wr.ops.append(.fill(r, Pal.fg, 4))
            }
            let t = NSMutableAttributedString(attributedString: sa(it.0, SF.bodyBold, Pal.fg)); t.append(sa(it.1, SF.body, Pal.fg))
            let th = textSize(t, wr.w - 40).height
            wr.ops.append(.text(t, NSRect(x: wr.x + 40, y: wr.y, width: wr.w - 40, height: th)))
            wr.y += max(20, th) + 6
        }
        wr.text(sa(VText.lg6Note, SF.small, Pal.vInk3), gap: 18)
    }

    /// 11 4 and 5f.1: the parts' kinds, a rounded square in the kind's ground and the name per row
    private func section7(_ wr: VOpWriter) {
        title(wr, VText.lg7)
        for t in VTint.allCases {
            let r = NSRect(x: wr.x, y: wr.y + 1, width: 28, height: 16)
            wr.ops.append(.fill(r, t.fill, 4))
            wr.ops.append(.stroke(r.insetBy(dx: 0.5, dy: 0.5), Pal.vFadeLine, 4, 1, []))
            wr.ops.append(.text(sa(t.name, SF.bodyBold, Pal.fg), NSRect(x: wr.x + 40, y: wr.y, width: wr.w - 40, height: 18)))
            wr.y += 24
        }
        wr.text(sa(VText.lg7Note, SF.small, Pal.vInk3), gap: 0)
    }
}

extension MainController {
    /// l
    func openLegend() {
        if overlay?.kind == "legend" { closeOverlay(); return }
        let o = Overlay(kind: "legend", title: VText.legendTitle, withInput: false, hintText: VText.legendHint)
        o.preferredWidth = 960
        let lv = LegendView(frame: .zero)
        o.content = lv
        present(o)
        lv.build(width: o.frame.width - 32, platforms: vScreenOnPage?.platforms ?? vPlatforms)
        o.contentHeight = lv.contentH
        o.frame = overlayFrame(o)
        if vTrace { say("VDUMP legend columns=\(lv.columns) sections=8 states=6 height=\(Int(lv.contentH.rounded()))") }
    }
}

// MARK: - the VLEGEND scenario (03 10.2)

extension Scenario {
    func vLegendStills(_ done: @escaping () -> Void) {
        vBegin()
        vOpenBoard(cfg.str("VERIFY.spec")) {
            say("VDUMP begin VLEGEND-1")
            self.key("l")
            self.vState("VLEGEND-1-top")
            self.shot("VLEGEND-1-top") {
                self.c.closeOverlay()
                self.vResize(900, 560)
                say("VDUMP begin VLEGEND-narrow")
                self.key("l")
                self.c.closeOverlay()
                self.vResize(1440, 900)
                self.key("l")
                (self.c.overlay?.content as? LegendView)?.scroll(by: 10000)
                self.vState("VLEGEND-2-end")
                self.shot("VLEGEND-2-end", done)
            }
        }
    }
}
