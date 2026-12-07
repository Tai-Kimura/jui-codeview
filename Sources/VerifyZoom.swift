import AppKit

// docs/verify/11 5a: zooming the board. The figure is laid out at 100 % and drawn through the scale (no bitmap
// is stretched: the text is drawn again at the scaled size); the items' rects are kept scaled, so hit tests,
// selection, > < and H L work on what is on screen.

extension SpecCanvas {
    var isBoardPage: Bool { v?.verify?.isBoard == true }

    /// the visible figure's centre, in view coordinates
    func figureCentre() -> NSPoint? {
        guard let v, let vp = v.verify else { return nil }
        let top = max(0, vp.figY - v.offsetY)
        return NSPoint(x: bounds.width / 2, y: top + (bounds.height - top) / 2)
    }

    /// a new scale (clamped to 40–200 %, no beep at the ends), keeping the figure's point under `at` where it was;
    /// changes in one frame are put together and drawn once
    func requestZoom(_ pct: Int, at: NSPoint? = nil) {
        guard isBoardPage else { return }
        let n = min(VZoom.maxPct, max(VZoom.minPct, pct))
        let first = zoomPending == nil
        zoomPending = (n, at ?? zoomPending?.at)
        if first { DispatchQueue.main.async { [weak self] in self?.applyZoom() } }
    }
    var targetPct: Int { zoomPending?.pct ?? VZoom.pct }

    func applyZoom() {
        guard let (n, at) = zoomPending else { return }
        zoomPending = nil
        guard let v, let vp = v.verify, vp.isBoard, n != VZoom.pct else { return }
        let a = at ?? figureCentre() ?? .zero
        let m = vp.zb(NSPoint(x: a.x + v.offsetX, y: a.y + v.offsetY))
        let t0 = Date()
        VZoom.pct = n
        v.layout(width: v.laidWidth > 0 ? v.laidWidth : bounds.width)
        let nd = vp.zfp(m)
        setOffsetX(nd.x - a.x); setOffset(nd.y - a.y)
        needsDisplay = true
        host?.partSide.invalidate()
        if vTrace { vp.zoomMs = max(vp.zoomMs, Date().timeIntervalSince(t0) * 1000) }
        host?.pane?.controller?.boardZoomChanged(n)
    }

    /// ⌥⌘0 and the 全体 button: the scale that shows the whole figure (the smaller of across and down, at most 100 %)
    func zoomToFit() {
        guard let v, let vp = v.verify, vp.isBoard else { return }
        let figW = vp.boardW, figH = max(1, vp.figH)
        let availH = bounds.height - (vp.colHeadH + 8) - 8
        let z = min(1, bounds.width / figW, availH / figH)
        let pct = max(VZoom.minPct, Int(floor(z * 100)))
        zoomPending = nil
        if pct != VZoom.pct { zoomPending = (pct, nil); applyZoom() }
        setOffsetX(0); setOffset(vp.colHeadY)
    }
    /// the figure fits in the view at the current scale
    var figureFits: Bool {
        guard let v, let vp = v.verify, vp.isBoard else { return false }
        return vp.boardW * vp.zoom <= bounds.width + 0.5 && vp.figH * vp.zoom <= bounds.height - (vp.colHeadH + 8) - 8 + 0.5
    }

    /// a trackpad's fine amounts add up to steps of 10 % (zoomAcc keeps the rest); a mouse wheel's notch is one step
    /// at once, by its sign, and drops the rest (03 3.5.7): a trackpad's rest would swallow a notch the other way
    func zoomWheel(_ e: NSEvent) {
        let dy = e.scrollingDeltaY
        var steps = 0
        if e.hasPreciseScrollingDeltas {
            zoomAcc += dy / 10
            while zoomAcc >= 1 { steps += 1; zoomAcc -= 1 }
            while zoomAcc <= -1 { steps -= 1; zoomAcc += 1 }
        } else {
            zoomAcc = 0
            steps = dy > 0 ? 1 : (dy < 0 ? -1 : 0)
        }
        guard steps != 0 else { return }
        requestZoom(targetPct + steps * 10, at: convert(e.locationInWindow, from: nil))
    }

    override func magnify(with e: NSEvent) {
        guard isBoardPage else { super.magnify(with: e); return }
        if e.phase.contains(.began) || pinch == nil { pinch = CGFloat(VZoom.pct) }
        pinch! += e.magnification * 100
        pinch = min(CGFloat(VZoom.maxPct), max(CGFloat(VZoom.minPct), pinch!))
        let pct = Int((pinch! / 5).rounded()) * 5
        if pct != targetPct { requestZoom(pct, at: convert(e.locationInWindow, from: nil)) }
        if e.phase.contains(.ended) || e.phase.contains(.cancelled) { pinch = nil }
    }

    /// − / NN% / + / 全体, floating at the figure's top right (below the column names, left of the panel; the same
    /// place while the figure scrolls), so the five column names stay readable
    func zoomButtons() -> [(NSRect, Int, NSAttributedString)] {
        guard let v, let vp = v.verify, vp.isBoard, !vp.colHead.isEmpty else { return [] }
        let sticky = v.offsetY > vp.colHeadY
        let below: CGFloat = sticky ? vp.colHeadH + 8 : 0
        let y = max(vp.figY - VZoom.strip + 4 - v.offsetY, below + 8)
        guard y < bounds.height - 18 else { return [] }
        let words = ["−", "\(VZoom.pct)%", "+", VText.zoomFit]
        var x = bounds.width - 14
        var out: [(NSRect, Int, NSAttributedString)] = []
        for (i, w) in words.enumerated().reversed() {
            let color: NSColor = i == 1 ? (VZoom.pct == 100 ? Pal.comment : Pal.fg) : Pal.fg
            let a = NSAttributedString(string: w, attributes: [.font: Fonts.uiSmall, .foregroundColor: color])
            let bw = max(22, ceil(a.size().width) + 14)
            x -= bw
            out.append((NSRect(x: x, y: y, width: bw, height: 18), i, a))
            x -= 4
        }
        return out
    }

    /// 03 4.7 9: the scope's caption, on the zoom buttons' row at x 16, at 100 %, fixed to the window; cut with …
    /// 12 pt before the buttons' plate; on a plate of the page colour; not drawn when the buttons are not
    func drawScopeCaption() {
        captionPlate = .zero
        guard let v, let vp = v.verify, vp.isBoard, let c = vp.caption else { return }
        let bs = zoomButtons()
        guard var u = bs.first?.0 else { return }
        for b in bs.dropFirst() { u = u.union(b.0) }
        let maxW = u.insetBy(dx: -5, dy: -4).minX - 12 - 16
        let font = c.length > 0 ? (c.attribute(.font, at: 0, effectiveRange: nil) as? NSFont ?? SF.smallBold) : SF.smallBold
        guard maxW >= ceil(("…" as NSString).size(withAttributes: [.font: font]).width) else { return }   // not even …
        let one = NSMutableAttributedString(attributedString: c)
        let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
        one.addAttribute(.paragraphStyle, value: para, range: NSRange(location: 0, length: one.length))
        let s = one.size()
        let w = min(ceil(s.width) + 1, maxW)
        let r = NSRect(x: 16, y: u.minY + (18 - s.height) / 2, width: w, height: s.height)
        captionPlate = NSRect(x: r.minX - 6, y: u.minY, width: w + 12, height: 18)
        Pal.bg.setFill(); NSBezierPath(roundedRect: captionPlate, xRadius: 4, yRadius: 4).fill()
        one.draw(with: r, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    func drawZoomButtons() {
        let bs = zoomButtons()
        zoomRects = bs.map { ($0.0, $0.1) }
        if var u = bs.first?.0 {          // one plate under the group (the figure runs under it)
            for b in bs.dropFirst() { u = u.union(b.0) }
            let g = NSBezierPath(roundedRect: u.insetBy(dx: -5, dy: -4), xRadius: 9, yRadius: 9)
            Pal.bg.setFill(); g.fill(); g.lineWidth = 0.5; Pal.chromeLine.setStroke(); g.stroke()
        }
        for (r, _, a) in bs {
            Pal.bg.setFill(); NSBezierPath(roundedRect: r, xRadius: 5, yRadius: 5).fill()
            let p = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5); p.lineWidth = 1
            Pal.vBtnLine.setStroke(); p.stroke()
            let s = a.size()
            a.draw(at: NSPoint(x: r.midX - s.width / 2, y: r.midY - s.height / 2))
        }
    }

    func zoomClick(_ q: NSPoint) -> Bool {
        guard isBoardPage, let (_, i) = zoomRects.first(where: { $0.0.contains(q) }) else { return false }
        switch i {
        case 0: requestZoom(targetPct - 10)
        case 1: if VZoom.pct != 100 { requestZoom(100) }
        case 2: requestZoom(targetPct + 10)
        default: zoomToFit()
        }
        return true
    }
}

enum BoardZoomStep { case zoomIn, zoomOut, reset, fit }

extension MainController {
    /// board.zoomIn, zoomOut, zoomReset, zoomFit (⌘+ ⌘= ⌘- ⌘0 ⌥⌘0 by default) on a board (false: not a board, the key
    /// keeps its old meaning)
    func boardZoom(_ s: BoardZoomStep) -> Bool {
        let cv = code.spec.canvas
        guard code.current?.view == .board || cv.isBoardPage, cv.isBoardPage else { return false }
        switch s {
        case .zoomIn: cv.requestZoom(cv.targetPct + 10)
        case .zoomOut: cv.requestZoom(cv.targetPct - 10)
        case .reset: cv.requestZoom(100)
        case .fit: cv.zoomToFit()
        }
        return true
    }
    func boardZoomChanged(_ pct: Int) {
        // 11 5l: not while the whole figure is up (prefs keeps the scale before it; it is written when it ends)
        if boardMap == nil { prefs.update { $0.boardZoom = pct } }
        updateStatus()
    }

    /// 11 5l: the selection compared when the whole figure ends: the part's id, or the heading's pick; nil for none
    func boardPick(_ v: SpecVisual, _ vp: VerifyPage) -> String? {
        v.sel.flatMap { vp.itemPart[$0] ?? ($0 == vp.restItem ? VerifyPage.headingPick : nil) }
    }

    /// 11 5l: board.map. On a board: the whole figure (zoomToFit's scale and place), and again back to the scale and
    /// place before it; a part chosen in between is put in the middle of the figure instead. false: not a board
    func boardMapToggle() -> Bool {
        let cv = code.spec.canvas
        // a guard behind forgetMap: the tab it was made on is gone (an ObjectIdentifier is reused once its document is freed)
        if let m = boardMap, !code.docs.contains(where: { ObjectIdentifier($0) == m.doc }) { boardMap = nil; updateStatus() }
        guard let d = code.current, d.view == .board, cv.isBoardPage, let v = d.visual, let vp = v.verify, vp.isBoard else { return false }
        guard let m = boardMap else {
            cv.applyZoom()                                     // a scale still waiting goes first: it is the one before
            boardMap = (ObjectIdentifier(d), VZoom.pct, v.offsetX, v.offsetY, boardPick(v, vp))
            cv.zoomToFit()
            updateStatus()
            return true
        }
        boardMap = nil
        cv.zoomPending = nil
        if m.pct != VZoom.pct { cv.zoomPending = (m.pct, nil); cv.applyZoom() }   // writes prefs (boardZoomChanged)
        else { boardZoomChanged(m.pct) }
        let pick = boardPick(v, vp)
        let item = pick.flatMap { p in p == VerifyPage.headingPick ? (vp.restItem >= 0 ? vp.restItem : nil) : vp.partItem[p] }
        let same = ObjectIdentifier(d) == m.doc
        if let i = item, pick != m.pick || !same, v.items[i].rect != .zero {
            cv.centreOn(v.items[i].rect)
        } else if same {
            cv.setOffsetX(m.offX); cv.setOffset(m.offY)
        }
        cv.needsDisplay = true
        updateStatus()
        return true
    }
}

extension SpecCanvas {
    /// 11 5l: r's middle on the visible figure's middle (figureCentre), as far as the ends let it go
    func centreOn(_ r: NSRect) {
        setOffsetX(r.midX - bounds.width / 2)
        for _ in 0..<2 {                                       // figureCentre moves with the offset near the top
            guard let c = figureCentre() else { return }
            setOffset(r.midY - c.y)
        }
    }
}
