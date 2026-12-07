import AppKit

// The change review's page (docs/verify/04-viewer-review.md 8): one column of blocks L1-L10 on the spec page's canvas,
// and the controller side (opening, deciding, Enter, b, the rail, the status). Words live in VReviewText.

extension VCategory {
    /// 8.3: the category chip.
    func chip() -> (fill: NSColor?, line: NSColor?, text: NSColor, pad: CGFloat) {
        switch self {
        case .broken: return (Pal.vOrange, nil, Pal.bg, 8)
        case .excluded: return (Pal.vOrangeText, nil, Pal.bg, 8)
        case .unverified: return (nil, Pal.vOrange, Pal.vOrangeText, 6)
        case .expected: return (Pal.fg, nil, Pal.bg, 8)
        case .ineffective: return (nil, Pal.vBlue, Pal.vBlue, 6)
        case .added: return (Pal.vBlue, nil, Pal.vOnBlue, 8)
        }
    }
}

/// 9.3: the file's decisions; only what could not be saved is kept from memory: a key whose decision was refused or
/// failed keeps the memory's decision, a key whose removal could not be saved stays removed. Saved decisions are as
/// the file has them (another viewer's removal shows here too).
func vMergeDecisions(file: [String: VDecisionEntry], memory: [String: VDecisionEntry], unsavedSet: Set<String>, unsavedUndo: Set<String>, keys: Set<String>) -> [String: VDecisionEntry] {
    var out = file
    for k in unsavedSet where keys.contains(k) { if let e = memory[k] { out[k] = e } }
    for k in unsavedUndo { out[k] = nil }
    return out
}

extension MainController {
    // MARK: building the page (8.3)

    /// 04 8.3: the header's time. An uncommitted change: its author session's last edit, taken from the review's own
    /// project when the review was built (VReview.authorLast, 12 2.1 6j), not from the current one; a commit: its time
    func reviewMadeAt(_ r: VReview) -> String? {
        guard r.change.kind == .uncommitted else { return vDateText(r.change.tipTime, "MM/dd HH:mm") }
        guard let last = r.authorLast, last != .distantPast else { return nil }
        return vDateText(last, "MM/dd HH:mm")
    }

    func buildReviewVisual(_ r: VReview, status: VActionStatus? = nil) -> SpecVisual {
        let v = SpecVisual(rel: "", isComponent: false)
        let sec = VReviewText.pageSection
        var n = 0
        func add(_ kind: String, _ title: String, detail: String? = nil) -> Int {
            n += 1
            return v.add(n, kind, title, sec, detail: detail.map { sa($0, SF.body, Pal.fg) })
        }
        let ch = r.change
        let madeAt = reviewMadeAt(r)            // 04 8.3: the header's time (12 2.1, 6j)
        // L1 + L2
        v.blocks.append((.custom({ v, x0, W, y0 in
            var y = y0
            let t = sa(vChangeTitle(ch), SF.title, Pal.fg)
            let th = textSize(t, W).height
            v.addText(t, NSRect(x: x0, y: y, width: W, height: th)); y += th + 6
            // meta 1
            var metas: [NSAttributedString] = []
            let who: String
            if r.author.sessionId != nil, let t = r.author.title, !t.isEmpty { who = VReviewText.aiAgentNamed(String(t.prefix(30))) }
            else if r.author.sessionId != nil || r.author.isAI { who = VReviewText.aiAgent } else { who = VReviewText.unknownAuthor }
            metas.append(sa(VReviewText.madeBy(who, madeAt), SF.body, Pal.vInk2))
            let codeFiles = r.files.filter { [.implementation, .unitTest, .harness].contains($0.role) }
            let ca = codeFiles.reduce(0) { $0 + $1.added }, cd = codeFiles.reduce(0) { $0 + $1.deleted }
            if ca + cd > 0 {
                var by: [String: (Int, Int)] = [:]
                for f in codeFiles { if let q = f.platform { var x = by[q] ?? (0, 0); x.0 += f.added; x.1 += f.deleted; by[q] = x } }
                let qs = vPlatOrder(Array(by.keys)).filter { by[$0]!.0 + by[$0]!.1 > 0 }
                let detail = qs.count == 1 ? vPlatformName(qs[0]) : qs.map { "\(vPlatformName($0)) +\(by[$0]!.0) −\(by[$0]!.1)" }.joined(separator: VText.dot)
                metas.append(sa(VReviewText.codeLinesMeta(ca, cd, detail), SF.body, Pal.vInk2))
            }
            let specFiles = r.files.filter { [.spec, .appSpec, .texts, .baseline].contains($0.role) }
            let sa2 = specFiles.reduce(0) { $0 + $1.added }, sd2 = specFiles.reduce(0) { $0 + $1.deleted }
            if sa2 + sd2 > 0 { metas.append(sa(VReviewText.specLinesMeta(sa2, sd2), SF.body, Pal.vInk2)) }
            metas.append(sa(r.overflow > 0 ? VReviewText.itemsMetaOver(r.overflow) : VReviewText.itemsMeta(r.items.count), SF.bodyBold, Pal.fg))
            var x = x0, rowH: CGFloat = 0
            for m in metas {
                let s = m.size()
                if x > x0 && x + s.width > x0 + W { x = x0; y += rowH + 4; rowH = 0 }
                v.addText(m, NSRect(x: x, y: y, width: min(W, ceil(s.width) + 2), height: s.height)); x += ceil(s.width) + 18; rowH = max(rowH, s.height)
            }
            y += rowH + 4
            // meta 2
            var m2: String
            switch ch.kind {
            case .branch:
                m2 = VReviewText.meta2Branch(ch.branch ?? "", ch.ahead, ch.base?.name ?? "", String(ch.before.prefix(7)), String(ch.tip.prefix(7)))
                if let tried = ch.base?.tried, tried.count >= 2 { m2 += VReviewText.meta2Cands(tried.map { "\($0.name) \($0.ahead.map(String.init) ?? VText.dash)" }.joined(separator: VText.dot)) }
            case .unpushed: m2 = VReviewText.meta2Unpushed(ch.branch ?? "", ch.ahead, ch.base?.name ?? "", String(ch.before.prefix(7)), String(ch.tip.prefix(7)))
            case .uncommitted:
                m2 = VReviewText.meta2Uncommitted(ch.checkout?.isMain == true ? VReviewText.mainCheckout : (ch.checkout?.shownKey ?? ""), ch.branch ?? VReviewText.detached, String(ch.before.prefix(7)), r.files.count)
            }
            if let rb = r.rebuilt { m2 += VReviewText.meta2Rebuilt(vDateText(rb.at, "HH:mm:ss"), rb.before, rb.after, rb.lost) }
            let ma = sa(m2, SF.small, Pal.comment)
            let mh = textSize(ma, W).height
            v.addText(ma, NSRect(x: x0, y: y, width: W, height: mh))
            return y + mh + 12
        }), -1))
        // L3 notices
        for (ni, nt) in r.notices.enumerated() {
            let it = add("notice", String(nt.text.prefix(60)), detail: nt.text)
            v.items[it].boxed = true
            let orange = [.unreadableSpec, .records, .uncommittedLayer, .truncated, .otherCode, .stateFile].contains(nt.kind)
            _ = nt.openChange      // K1 opens on Enter / double click (reviewEnter), not on a single click (8.3)
            v.blocks.append((.custom({ v, x0, W, y in
                let a = sa(nt.text, SF.body, Pal.fg)
                let h = textSize(a, W - 24).height + 16
                let rr = NSRect(x: x0, y: y, width: W, height: h)
                v.items[it].rect = rr
                v.addStroke(rr, orange ? Pal.vOrange : Pal.chromeLine, radius: 8, width: 1, item: it)
                v.addText(a, NSRect(x: x0 + 12, y: y + 8, width: W - 24, height: h - 16), item: it)
                return rr.maxY + (ni == r.notices.count - 1 ? 8 : 6)
            }), -1))
        }
        // L4 the request
        let q = r.request
        let reqIt = add("request", VReviewText.requestHead, detail: q.kind == nil ? VReviewText.requestMissing(q.missing) : q.text)
        v.items[reqIt].boxed = true
        let reqFold = v.group(folded: true)
        if q.kind != nil && q.text.count > 600 { v.items[reqIt].toggles = reqFold }
        v.blocks.append((.custom({ v, x0, W, y in
            let w = min(W, 860)
            let head = sa(VReviewText.requestHead, SF.smallBold, Pal.comment)
            var right = ""
            if let k = q.kind {
                var parts = [q.kindName ?? VReviewText.requestKinds[k.rawValue] ?? ""]
                if let t = r.author.title, !t.isEmpty { parts.append(String(t.prefix(24))) }
                if let at = q.at { parts.append(vDateText(at, "MM/dd HH:mm")) }
                right = parts.joined(separator: VText.dot)
            }
            var body: NSMutableAttributedString
            if q.kind == nil { body = NSMutableAttributedString(attributedString: sa(VReviewText.requestMissing(q.missing), SF.body, Pal.comment)) }
            else {
                var text = q.text
                var more: String?
                if text.count > 600 {
                    let open = !v.folded.contains(reqFold)
                    if !open {
                        let head600 = String(text.prefix(600))
                        let cut = head600.dropFirst(300).lastIndex(of: "\n").map { head600.distance(from: head600.startIndex, to: $0) } ?? 600
                        let shown = String(text.prefix(cut))
                        more = VReviewText.requestMore(text.count - shown.count)
                        text = shown
                    } else { more = VReviewText.requestFold }
                }
                body = NSMutableAttributedString(attributedString: sa(text, SF.sub, Pal.fg))
                if q.truncated { body.append(sa("\n" + VReviewText.requestCut(q.chars - 20_000), SF.small, Pal.comment)) }
                if let m = more { body.append(sa("\n" + m, SF.small, Pal.mMod)) }
            }
            let hh = head.size().height
            let bh = textSize(body, w - 32).height
            let rr = NSRect(x: x0, y: y, width: w, height: 12 + hh + 6 + bh + 12)
            v.items[reqIt].rect = rr
            v.addStroke(rr, Pal.chromeLine, radius: 10, width: 1, item: reqIt)
            v.addText(head, NSRect(x: x0 + 16, y: y + 12, width: head.size().width + 2, height: hh), item: reqIt)
            if !right.isEmpty {
                let ra = sa(right, SF.small, Pal.comment)
                let rw = min(w - 32 - head.size().width - 12, ceil(ra.size().width) + 2)
                v.addText(ra, NSRect(x: rr.maxX - 16 - rw, y: y + 12, width: rw, height: hh), item: reqIt)
            }
            v.addText(body, NSRect(x: x0 + 16, y: y + 12 + hh + 6, width: w - 32, height: bh), item: reqIt)
            return rr.maxY + 18
        }), -1))
        // L5
        v.blocks.append((.custom({ v, x0, W, y0 in
            var y = y0
            let h = sa(VReviewText.itemsTitle, SF.h2, Pal.fg), lead = sa(VReviewText.itemsLead, SF.body, Pal.vInk2)
            let hs = h.size()
            v.addText(h, NSRect(x: x0, y: y, width: ceil(hs.width) + 2, height: hs.height))
            if hs.width + 16 + lead.size().width <= W {
                v.addText(lead, NSRect(x: x0 + ceil(hs.width) + 16, y: y + hs.height - lead.size().height - 1, width: W - hs.width - 16, height: lead.size().height))
                y += hs.height
            } else {
                y += hs.height + 2
                let lh = textSize(lead, W).height
                v.addText(lead, NSRect(x: x0, y: y, width: W, height: lh)); y += lh
            }
            if r.items.isEmpty {
                var t = VReviewText.noItems
                if r.screens.isEmpty && r.unmapped.isEmpty { t += "\n" + VReviewText.noScreens }
                let a = sa(t, SF.body, Pal.comment)
                let ah = textSize(a, W).height
                v.addText(a, NSRect(x: x0, y: y + 6, width: W, height: ah)); y += 6 + ah
            }
            return y + 10
        }), -1))
        // L6 cards
        for (idx, f) in r.items.enumerated() {
            let detail = [f.category.label, f.whereText, f.idText, f.before ?? "", f.after, f.note, f.checks.joined(separator: "\n"), f.evidence].filter { !$0.isEmpty }.joined(separator: "\n")
            let it = add("card", f.whereText, detail: detail)
            v.items[it].boxed = true
            v.items[it].key = f.key
            let words = VReviewText.buttons(f.rule)
            var btnItems: [(Int, String, VDecision?)] = []
            for (label, dec) in [(words.a, VDecision.approve), (words.d, .fix), (words.u, .hold)] {
                let b = add("button", label); v.items[b].mouseOnly = true; v.items[b].parent = it
                v.items[b].press = { [weak self] in self?.reviewDecideAt(idx, dec) }
                btnItems.append((b, label, dec))
            }
            let bb = add("button", VReviewText.showOnBoard); v.items[bb].mouseOnly = true; v.items[bb].parent = it
            v.items[bb].press = { [weak self] in guard let self, let d = self.code.current else { return }; r.focus = idx; self.reviewToggleBoard(d) }
            btnItems.append((bb, VReviewText.showOnBoard, nil))
            v.blocks.append((.custom({ v, x0, W, y in self.layoutCard(v, r, f, it, btnItems, x0: x0, W: W, y: y, last: idx == r.items.count - 1) }), -1))
        }
        // L7 unaffected parts
        for x in r.rest {
            let it = add("rest", vRestText(r, x), detail: ([vRestText(r, x)] + x.lines).joined(separator: "\n"))
            v.items[it].boxed = true
            let g = v.group(folded: true)
            v.items[it].toggles = g
            v.blocks.append((.custom({ v, x0, W, y in self.layoutRest(v, r, x, it, g, x0: x0, W: W, y: y, last: x.screenKey == r.rest.last?.screenKey) }), -1))
        }
        // L8 code to check
        if !r.screens.isEmpty {
            v.blocks.append((.custom({ v, x0, W, y0 in
                var y = y0
                let h = sa(VReviewText.codeTitle, SF.h2, Pal.fg)
                v.addText(h, NSRect(x: x0, y: y, width: W, height: h.size().height)); y += h.size().height + 6
                let t = sa(vCodeText(r), SF.body, Pal.vInk2)
                let th = textSize(t, W).height
                v.addText(t, NSRect(x: x0, y: y, width: W, height: th)); y += th + 8
                return y
            }), -1))
            for (gi, g) in r.code.groups.enumerated() {
                let locs = g.locs.map { "\(vPlatformName($0.platform ?? "")) \($0.rel):\($0.line)" }.joined(separator: "\n")
                let it = add("code", g.label, detail: g.label + "\n" + locs)
                v.items[it].key = "group:" + g.ident        // by identity: the selection stays on it across a rebuild
                v.blocks.append((.custom({ v, x0, W, y in
                    let rr = NSRect(x: x0, y: y, width: W, height: 24)
                    v.items[it].rect = rr
                    let mark: VMark = g.kind == .unspecified ? vStateMark(.unspecified) : (g.kind == .excludedHandler ? vStateMark(.excluded) : vStateMark(.ineffective))
                    v.addMark(mark, NSRect(x: x0, y: y + 7, width: 10, height: 10), radius: mark == .ring ? 5 : 2, item: it)
                    let right = sa(vPlatOrder(Array(g.linesBy.keys)).map { VReviewText.codeLines(vPlatformName($0), g.linesBy[$0]!) }.joined(separator: VText.dot), SF.bodyBold, Pal.fg)
                    let rw = ceil(right.size().width) + 2
                    v.addText(right, NSRect(x: rr.maxX - rw, y: y + 3, width: rw, height: 18), item: it)
                    v.addText(sa(g.label, SF.body, Pal.fg, sPara(1.5, mode: .byTruncatingMiddle)), NSRect(x: x0 + 18, y: y + 3, width: W - 18 - rw - 12, height: 18), item: it)
                    return rr.maxY + (gi == r.code.groups.count - 1 ? 22 : 0)
                }), -1))
            }
            if r.code.groups.isEmpty { v.blocks.append((.gap(14), -1)) }
        }
        // L9 changed files
        let filesIt = add("section", VReviewText.filesTitle(r.files.count, open: false))
        let filesFold = v.group(folded: true)
        v.items[filesIt].toggles = filesFold
        let order: [VChangeFile.Role] = [.spec, .texts, .appSpec, .layout, .screenTest, .generatedTest, .harness, .unitTest, .mock, .openapi, .baseline, .implementation, .other]
        let files = r.files.sorted { a, b in
            let ia = order.firstIndex(of: a.role)!, ib = order.firstIndex(of: b.role)!
            return ia != ib ? ia < ib : a.rel < b.rel
        }
        v.blocks.append((.custom({ v, x0, W, y0 in
            let open = !v.folded.contains(filesFold)
            v.items[filesIt].title = VReviewText.filesTitle(r.files.count, open: open)
            let h = sa(v.items[filesIt].title, SF.h2, Pal.fg)
            let rr = NSRect(x: x0, y: y0, width: W, height: h.size().height + 6)
            v.items[filesIt].rect = rr
            v.addText(h, NSRect(x: x0, y: y0, width: W, height: h.size().height), item: filesIt)
            v.addRule(NSRect(x: x0, y: rr.maxY, width: W, height: 1))
            return rr.maxY + 8
        }), -1))
        for f in files.prefix(200) {
            let it = add("file", f.rel, detail: f.rel + "\n" + VReviewText.roleNames[order.firstIndex(of: f.role)!])
            v.blocks.append((.custom({ v, x0, W, y in
                let rr = NSRect(x: x0, y: y, width: W, height: 22)
                v.items[it].rect = rr
                let sc: NSColor = f.status == "A" ? Pal.mAdd : (f.status == "D" ? Pal.mDel : Pal.mMod)
                v.addText(sa(String(f.status), SF.monoBoldS, sc), NSRect(x: x0, y: y + 3, width: 14, height: 16), item: it)
                let pm = NSMutableAttributedString(attributedString: sa("+\(f.added)", SF.small, Pal.mAdd)); pm.append(sa(" −\(f.deleted)", SF.small, Pal.mDel))
                let pw = ceil(pm.size().width) + 2
                v.addText(pm, NSRect(x: rr.maxX - pw, y: y + 4, width: pw, height: 16), item: it)
                let pc: NSColor = (f.role == .generatedTest || f.role == .other) ? Pal.gen : Pal.fg
                v.addText(sa(f.rel, SF.mono, pc, sPara(1.5, mode: .byTruncatingMiddle)), NSRect(x: x0 + 18, y: y + 3, width: W - 18 - pw - 12, height: 16), item: it)
                return rr.maxY
            }), filesFold))
        }
        if files.count > 200 {
            v.blocks.append((.custom({ v, x0, W, y in
                v.addText(sa(VReviewText.filesMore(files.count - 200), SF.small, Pal.comment), NSRect(x: x0, y: y + 3, width: W, height: 16)); return y + 22
            }), filesFold))
        }
        v.blocks.append((.gap(22), -1))
        // L10 review status
        let prim = reviewPrimary(r)
        let actIt: Int? = prim == .reviewOnly ? nil : add("action", prim.label)
        // 12 2.1 (6i): whether it can be pressed is decided when it is pressed (reviewAction), not when the page is
        // built; reviewCanPress only colours it
        if let a = actIt, prim.verb != nil { v.items[a].press = { [weak self] in self?.reviewAction(r) } }
        v.blocks.append((.custom({ v, x0, W, y0 in self.layoutStatus(v, r, actIt, status: status, x0: x0, W: W, y: y0) }), -1))
        v.crumbLead = []
        v.pane = VPane(title: VReviewText.paneTitle,
                       stamp: { "\(ObjectIdentifier(r).hashValue)|\(r.focus)|\(r.decisions.count)|\(r.decisions.keys.sorted().map { $0 + (r.decisions[$0]?.d.rawValue ?? "") }.joined().hashValue)" },
                       build: { [weak self] w in self?.reviewPane(r, w) ?? ([], 0, "", "") })
        // the first selection: the first card, else the first item
        v.sel = v.items.firstIndex { $0.kind == "card" } ?? v.items.firstIndex { !$0.mouseOnly }
        return v
    }

    func layoutCard(_ v: SpecVisual, _ r: VReview, _ f: VReviewItem, _ it: Int, _ btns: [(Int, String, VDecision?)], x0: CGFloat, W: CGFloat, y: CGFloat, last: Bool) -> CGFloat {
        let Wi = W - 32
        let ix = x0 + 16
        var yy = y + 14
        // A: the chip, the title, the decision
        let chip = f.category.chip()
        let cl = sa(f.category.label, SF.smallBold, chip.text)
        let cw = ceil(cl.size().width) + chip.pad * 2
        let dec = r.decisions[f.key].map { d -> String in let w = VReviewText.buttons(f.rule); return VReviewText.decided(d.d == .approve ? w.a : (d.d == .fix ? w.d : w.u)) }
        let da = dec.map { sa($0, SF.smallBold, Pal.vBlue) }
        let dw = da.map { ceil($0.size().width) + 2 } ?? 0
        let title = sa(f.whereText, SF.h3, Pal.fg)
        let tw = Wi - cw - 10 - (dw > 0 ? dw + 10 : 0)
        let th = max(20, textSize(title, tw).height)
        // the card's outline is drawn after its height is known: draw into a list first
        var later: [() -> Void] = []
        let cr = NSRect(x: ix, y: yy, width: cw, height: 20)
        let titleY = yy
        later.append {
            if let fill = chip.fill { v.addFill(cr, fill, radius: 6, item: it) }
            if let line = chip.line { v.addStroke(cr.insetBy(dx: 1, dy: 1), line, radius: 6, width: 2, item: it) }
            v.addText(cl, NSRect(x: cr.minX + chip.pad, y: cr.minY + 2, width: cw - chip.pad * 2 + 2, height: 16), item: it)
            v.addText(title, NSRect(x: cr.maxX + 10, y: titleY, width: tw, height: th), item: it)
        }
        if let da { later.append { v.addText(da, NSRect(x: ix + Wi - dw, y: titleY + 2, width: dw, height: 16), item: it) } }
        yy += th + 2
        let idA = sa(f.idText, SF.monoSmall, Pal.comment)
        let idY = yy
        later.append { v.addText(idA, NSRect(x: cr.maxX + 10, y: idY, width: tw, height: 14), item: it) }
        yy += 14 + 10
        // B: before / after
        func pair(_ head: String, _ body: NSAttributedString) {
            let hy = yy, bh = textSize(body, Wi - 54).height
            later.append {
                v.addText(sa(head, SF.smallBold, Pal.comment), NSRect(x: ix, y: hy + 2, width: 44, height: 16), item: it)
                v.addText(body, NSRect(x: ix + 54, y: hy, width: Wi - 54, height: bh), item: it)
            }
            yy += max(18, bh) + 4
        }
        if let b = f.before {
            let ba = NSMutableAttributedString(attributedString: sa(b, SF.body, Pal.vInk2))
            ba.addAttributes([.strikethroughStyle: NSUnderlineStyle.single.rawValue, .strikethroughColor: Pal.comment], range: NSRange(location: 0, length: ba.length))
            pair(VReviewText.beforeHead, ba)
        }
        pair(f.before == nil ? VReviewText.contentHead : VReviewText.afterHead, sa(f.after, SF.bodyBold, Pal.fg))
        // C: the note
        if !f.note.isEmpty {
            yy += 6
            let na = sa(f.note, SF.body, Pal.vInk2)
            let nh = textSize(na, Wi).height, ny = yy
            later.append { v.addText(na, NSRect(x: ix, y: ny, width: Wi, height: nh), item: it) }
            yy += nh
        }
        // D: the checks
        if !f.checks.isEmpty {
            yy += 8
            for c in f.checks {
                let ca = sa(c, SF.bodyBold, Pal.vOrangeText)
                let chh = textSize(ca, Wi - 18).height, cy = yy
                let lineH = linesH(ca, 1)
                later.append {
                    let dot = NSRect(x: ix, y: cy + (lineH - 10) / 2, width: 10, height: 10)
                    v.addFill(dot, Pal.bg, radius: 5, item: it)
                    v.addStroke(dot, Pal.vOrange, radius: 5, width: 2, item: it)
                    v.addText(ca, NSRect(x: ix + 18, y: cy, width: Wi - 18, height: chh), item: it)
                }
                yy += chh + 4
            }
            yy -= 4
        }
        // E: the evidence
        if !f.evidence.isEmpty {
            yy += 8
            let ey = yy
            later.append { v.addText(sa(f.evidence, SF.small, Pal.lineNo, sPara(1.5, mode: .byTruncatingTail)), NSRect(x: ix, y: ey, width: Wi, height: 16), item: it) }
            yy += 16
        }
        // F: the buttons
        yy += 10
        var bx = ix
        for (b, label, dec) in btns {
            let on = dec != nil && r.decisions[f.key]?.d == dec
            let la = sa(label, SF.smallBold, dec == nil ? Pal.vInk2 : (on ? Pal.bg : Pal.fg))
            let key = dec.flatMap { d in d.keyLabel.map { attr($0, on ? Pal.bg.withAlphaComponent(0.7) : Pal.comment, SF.monoSmall) } }
            let w = 12 + ceil(la.size().width) + (key.map { 6 + ceil($0.size().width) } ?? 0) + 12
            if bx > ix && bx + w > ix + Wi { bx = ix; yy += 26 + 6 }
            let br = NSRect(x: bx, y: yy, width: w, height: 26), byy = yy
            v.items[b].rect = br
            later.append {
                v.addFill(br, on ? Pal.fg : Pal.bg, radius: 6, item: b)
                v.addStroke(br.insetBy(dx: 0.75, dy: 0.75), dec == nil ? Pal.vBtnLine : Pal.fg, radius: 6, width: 1.5, item: b)
                v.addText(la, NSRect(x: br.minX + 12, y: byy + 5, width: ceil(la.size().width) + 2, height: 16), item: b)
                if let key { v.addText(key, NSRect(x: br.minX + 12 + ceil(la.size().width) + 6, y: byy + 5, width: ceil(key.size().width) + 2, height: 16), item: b) }
            }
            bx += w + 8
        }
        yy += 26 + 14
        let card = NSRect(x: x0, y: y, width: W, height: yy - y)
        v.items[it].rect = card
        v.addFill(card, Pal.bg, radius: 10, item: it)
        v.addStroke(card, Pal.chromeLine, radius: 10, width: 1, item: it)
        for f in later { f() }
        return card.maxY + (last ? 12 : 12)
    }

    func layoutRest(_ v: SpecVisual, _ r: VReview, _ x: VRestScreen, _ it: Int, _ g: Int, x0: CGFloat, W: CGFloat, y: CGFloat, last: Bool) -> CGFloat {
        let open = !v.folded.contains(g)
        let full = vRestText(r, x)
        let colon = full.range(of: ": ", options: .backwards).map { full.distance(from: full.startIndex, to: $0.lowerBound) } ?? full.count
        let t = NSMutableAttributedString(attributedString: sa(String(full.prefix(colon)), SF.bodyBold, Pal.fg))
        t.append(sa(String(full.dropFirst(colon)), SF.body, Pal.fg))
        let btn = sa(open ? VReviewText.closeList : VReviewText.openList, SF.smallBold, Pal.vInk2)
        let bw = ceil(btn.size().width) + 24
        let th = textSize(t, W - 32 - 18 - bw - 12).height
        let box = NSRect(x: x0, y: y, width: W, height: max(26, th) + 24)
        v.items[it].rect = box
        v.addFill(box, Pal.bg, radius: 10, item: it)
        v.addStroke(box, Pal.vFadeLine, radius: 10, width: 1, dashed: true, item: it)
        let mr = NSRect(x: x0 + 16, y: y + 12 + 4, width: 10, height: 10)
        switch x.mark {
        case nil: v.addFill(mr, Pal.vBlue, radius: 2, item: it)
        case .unmeasured?: v.addStroke(mr, Pal.vGrey, radius: 2, width: 1.5, item: it)
        default: v.addStroke(mr, Pal.vOrange, radius: 5, width: 2, item: it)
        }
        v.addText(t, NSRect(x: x0 + 16 + 18, y: y + 12, width: W - 32 - 18 - bw - 12, height: th), item: it)
        let br = NSRect(x: box.maxX - 16 - bw, y: y + 12, width: bw, height: 24)
        v.addStroke(br, Pal.vBtnLine, radius: 6, width: 1.5, item: it)
        v.addText(btn, NSRect(x: br.minX + 12, y: br.minY + 4, width: bw - 20, height: 16), item: it)
        var yy = box.maxY
        if open && !x.lines.isEmpty {
            let cols = W >= 560 ? 2 : 1
            let cw = (W - 32 - CGFloat(cols - 1) * 16) / CGFloat(cols)
            let rows = (x.lines.count + cols - 1) / cols
            let lh: CGFloat = 20
            let lb = NSRect(x: x0, y: yy + 6, width: W, height: CGFloat(rows) * (lh + 6) - 6 + 24)
            v.addStroke(lb, Pal.chromeLine, radius: 10, width: 1)
            for (i, l) in x.lines.enumerated() {
                let c = i / rows, rr = i % rows
                v.addText(sa(l, SF.body, Pal.fg, sPara(1.5, mode: .byTruncatingTail)), NSRect(x: x0 + 16 + CGFloat(c) * (cw + 16), y: lb.minY + 12 + CGFloat(rr) * (lh + 6), width: cw, height: lh))
            }
            yy = lb.maxY
        }
        return yy + (last ? 22 : 8)
    }

    func layoutStatus(_ v: SpecVisual, _ r: VReview, _ actIt: Int?, status: VActionStatus? = nil, x0: CGFloat, W: CGFloat, y y0: CGFloat) -> CGFloat {
        var y = y0
        let N = r.items.count
        let done = r.items.filter { r.decisions[$0.key] != nil }.count
        let h = sa(VReviewText.statusTitle, SF.h2, Pal.fg), right = sa(VReviewText.doneOf(done, N), SF.bodyBold, Pal.fg)
        v.addText(h, NSRect(x: x0, y: y, width: W, height: h.size().height))
        let rw = ceil(right.size().width) + 2
        v.addText(right, NSRect(x: x0 + W - rw, y: y + h.size().height - right.size().height - 1, width: rw, height: right.size().height))
        y += h.size().height + 10
        if N > 0 && N <= 40 {
            let sw = (W - CGFloat(N - 1) * 4) / CGFloat(N)
            for (i, it) in r.items.enumerated() { v.addFill(NSRect(x: x0 + CGFloat(i) * (sw + 4), y: y, width: sw, height: 8), r.decisions[it.key] != nil ? Pal.fg : Pal.chromeLine, radius: 4) }
            y += 18
        } else if N > 40 {
            v.addFill(NSRect(x: x0, y: y, width: W, height: 8), Pal.chromeLine, radius: 4)
            v.addFill(NSRect(x: x0, y: y, width: W * CGFloat(done) / CGFloat(N), height: 8), Pal.fg, radius: 4)
            y += 18
        }
        var lines = [sa(N > 0 ? VReviewText.statusLead(N) : VReviewText.noItems, SF.body, Pal.vInk2)]
        let k = r.screens.reduce(0) { acc, s in acc + (s.model?.parts.filter { s.touch[$0.id] != nil }.reduce(0) { $0 + $1.rows.filter { $0.state == .unmeasured }.count } ?? 0) }
        if k > 0 { lines.append(sa(VReviewText.unmeasuredRows(k), SF.body, Pal.vInk2)) }
        if !r.blockers.isEmpty { lines.append(sa(VReviewText.blockedBy(r.blockers.joined(separator: "、")), SF.body, Pal.vOrangeText)) }
        for l in lines { let lh = textSize(l, W).height; v.addText(l, NSRect(x: x0, y: y, width: W, height: lh)); y += lh + 2 }
        y += 8
        let prim = reviewPrimary(r)
        if let a = actIt {
            let enabled = reviewCanPress(r, prim)
            let la = sa(prim.label, SF.bodyBold, enabled ? Pal.bg : Pal.vInk2)
            let bw = ceil(la.size().width) + 32
            let br = NSRect(x: x0, y: y, width: bw, height: 30)
            v.items[a].rect = br
            v.addFill(br, enabled ? Pal.fg : Pal.chip, radius: 8, item: a)
            if !enabled { v.addStroke(br.insetBy(dx: 0.75, dy: 0.75), Pal.vBtnLine, radius: 8, width: 1.5, item: a) }
            v.addText(la, NSRect(x: br.minX + 16, y: br.minY + 6, width: bw - 30, height: 18), item: a)
            y = br.maxY
        } else {
            let la = sa(VReviewText.reviewOnly, SF.bodyBold, Pal.vInk2)
            v.addText(la, NSRect(x: x0, y: y, width: W, height: 20)); y += 20
        }
        if let st = status {   // 05 2.2 (1): the actions' 1 line, 6 pt under the button
            y += 6
            let color: NSColor = st.tone == .info ? Pal.comment : (st.tone == .ok ? Pal.vBlue : Pal.vOrangeText)
            v.addText(sa(st.text, st.tone == .bad ? SF.smallBold : SF.small, color, sPara(1.3, mode: .byTruncatingTail)),
                      NSRect(x: x0, y: y, width: W, height: 18))
            y += 18
        }
        return y + 28
    }

    // MARK: opening (8.1)

    /// 9.3 / 9.4 8: every open review takes the decisions the store holds now; the shown page is laid out again.
    func reviewReloadDecisions() {
        for (_, rr) in reviews { rr.decisions = vMergeDecisions(file: reviewStore.decisions(project: rr.projectId, change: rr.change.id, keys: Set(rr.items.map { $0.key })), memory: rr.decisions, unsavedSet: rr.unsavedSet, unsavedUndo: rr.unsavedUndo, keys: Set(rr.items.map { $0.key })) }
        if let r = reviewOn { reviewRelayout(r) }
    }

    /// 10.1: a review whose inputs moved; while its build runs, it is built once more after that build lands.
    func markReviewStale(_ rk: String) {
        reviewStale.insert(rk)
        if reviewBusy.contains(rk) { reviewRestale.insert(rk) }
    }

    /// 10.1: a background tab shown again is rebuilt when its change moved meanwhile (docChanged).
    func reviewShownStale() {
        guard let p = current, let d = code.current, case .review(let id) = d.view, d.reviewProject == p.id else { return }
        let rk = rkey(p.id, id)
        if reviewStale.contains(rk) && !reviewBusy.contains(rk) { navQuietly { openReview(id, record: false) } }
    }

    func reviewForget() {
        let open = Set(code.docs.compactMap { d -> String? in if case .review(let id) = d.view { return rkey(d.reviewProject ?? "", id) }; return nil })
        for k in reviews.keys where !open.contains(k) { reviews[k] = nil; reviewStale.remove(k) }
        // 11 5j: a build still running for a closed tab is not run once more when it lands (reviewGen stays)
        reviewRestale = reviewRestale.filter { open.contains($0) }
    }

    /// The tab of change `id` of project `pid` (the current project when nil).
    func reviewDoc(_ id: String, project pid: String? = nil) -> CodeDoc? {
        let key = "review|" + (pid ?? current?.id ?? "") + "|" + id
        return code.docs.first { $0.pageKey == key }
    }

    func vOpenReviewPage(_ id: String, item: String?, record: Bool) {
        guard let p = current else { appBeep(); return }
        // 11 5m: showing and selecting on the page keep attention.next's line for it (another page's goes in docChanged)
        attnHold += 1; defer { attnHold -= 1 }
        if record { rescanTranscripts(p) }                 // 4.9 U5
        if record { recordPage() }
        let rk = rkey(p.id, id)
        // a build is starting: mark it before any show (show → docChanged → reviewShownStale must not start another)
        let existing = reviewDoc(id, project: p.id)
        let willBuild = existing == nil || reviewStale.contains(rk) || reviews[rk] == nil
        if willBuild { if reviewBusy.contains(rk) && existing != nil { code.show(existing!); return }; reviewBusy.insert(rk) }
        if let d = existing {
            code.show(d)
            if let item, let v = d.visual { reviewSelect(v, item) }
            // a tab with no built review (it failed, 10.1) is built again, like a stale one
            if !reviewStale.contains(rk) && reviews[rk] != nil { reviewForget(); return }
        } else {
            guard let ch = p.changes.first(where: { $0.id == id }) else { reviewBusy.remove(rk); code.showTransient(messageDoc(VReviewText.pageSection, [VReviewText.notFound])); return }
            let doc = CodeDoc(rel: "")
            doc.view = .review(id)
            doc.reviewProject = p.id; doc.projectId = p.id
            doc.title = VReviewText.tabTitle(vChangeTitle(ch)); doc.tag = ""
            let b = DocBuilder(); b.add("", file: 0, kind: LK.msg); b.finish(into: doc)
            doc.special = [false]
            doc.visual = reviewPlainVisual(vChangeTitle(ch), VReviewText.loading, Pal.comment)
            code.show(doc)
        }
        reviewForget()
        // the change: the list, else the built review, else the one this tab's last build started from (10.1: a failed
        // tab is built again even when the list has lost its change)
        guard let ch = p.changes.first(where: { $0.id == id }) ?? reviews[rk]?.change ?? reviewDoc(id, project: p.id)?.reviewChange else { reviewBusy.remove(rk); return }
        reviewDoc(id, project: p.id)?.reviewChange = ch
        reviewGen[rk, default: 0] += 1
        let gen = reviewGen[rk]!
        let input = VReviewInput(change: ch, disk: VDiskFiles(p), ai: p.ai, sessions: viz.sessions, author: p.changeAuthors[id], now: Date())
        let t0 = Date()
        let asked = VStore.now(), wk = reviewWaitKey(p.id, id)     // 02 8.4.1 8: the wait counts from when this build was asked for
        DispatchQueue.global(qos: .userInitiated).async {
            let res = buildReview(p, input)
            DispatchQueue.main.async {
                self.navQuiet += 1; defer { self.navQuiet -= 1 }           // I5c (5): a build landing shows its page again
                let builtMs = Int(Date().timeIntervalSince(t0) * 1000)     // 13.3: from step 4 to step 5 (no layout)
                // 02 8.4.1 8: every build's outcome moves the tab's wait, whether or not its generation is current
                if case .failed(let m) = res { VStore.noteRetry(wk, m, asked: asked) } else { VStore.clearRetry(wk) }
                guard self.reviewGen[rk] == gen else { return }
                self.reviewBusy.remove(rk)
                guard let doc = self.reviewDoc(id, project: p.id) else { return }
                switch res {
                case .ready(let r): r.projectId = p.id; self.reviewReady(p, id, doc, r, item: item, builtMs: builtMs)
                case .gone:
                    if let old = self.reviews[rk] {
                        if !old.notices.contains(where: { $0.kind == .gone }) {
                            old.notices.insert(VNotice(kind: .gone, text: VReviewText.kGone(vDateText(old.builtAt, "HH:mm:ss")), openChange: nil), at: 0)
                            old.blockers.insert(VReviewText.blockNoChange, at: 0)
                        }
                        self.reviewRelayout(old)
                    } else {
                        // no built page: the tab closes; the message replaces only a tab that was shown
                        let shown = self.code.current === doc
                        self.code.close(doc)
                        if shown { self.code.showTransient(messageDoc(VReviewText.pageSection, [VReviewText.notFound])) }
                    }
                    self.reviewStale.remove(rk)
                    if vTrace { say("REVIEW built \(id) gone") }
                case .failed(let msg):
                    vLastReviewFailure = msg
                    // 9.3 / 10.1: what review.json does not hold goes to the tab; with no page (a second failure) the tab keeps its own
                    if let old = self.reviews[rk] { doc.reviewUnsaved = VUnsaved(old) }
                    self.reviews[rk] = nil
                    self.reviewStale.remove(rk)
                    // 10.1: under the reason, the K7 notices of what the tab holds unsaved (9.3)
                    doc.visual = self.reviewPlainVisual(vChangeTitle(ch), msg, Pal.wait,
                        more: [(VReviewText.failedLater, Pal.comment)] + (doc.reviewUnsaved?.notices ?? []).map { ($0.text, Pal.fg) })
                    if self.code.current === doc { self.code.show(doc) }
                    if vTrace { say("REVIEW built \(id) failed \(msg)") }
                case .noCommit:
                    // 7.1 1: the checkout has no commit yet: no page; a page built while HEAD resolved goes with its tab
                    self.reviews[rk] = nil
                    self.reviewStale.remove(rk)
                    let shown = self.code.current === doc
                    self.code.close(doc)
                    if shown { self.code.showTransient(messageDoc(VReviewText.pageSection, [VReviewText.noCommit])) }
                    if vTrace { say("REVIEW built \(id) nocommit") }
                }
            }
        }
    }

    /// 10.1: the title and one line (loading, or why the build failed); `more`: lines under it, each its own item
    func reviewPlainVisual(_ title: String, _ line: String, _ color: NSColor, more: [(String, NSColor)] = []) -> SpecVisual {
        let v = SpecVisual(rel: "", isComponent: false)
        let t = v.add(1, "vtitle", title, VReviewText.pageSection)
        let x = v.add(2, "vtext", line, VReviewText.pageSection, detail: sa(line, SF.body, color))
        v.blocks = [(.title(t, sa(title, SF.title, Pal.fg), [], nil), -1), (.prose(x, sa(line, SF.body, color), false, 0), -1)]
        for (i, m) in more.enumerated() {
            let y = v.add(3 + i, "vtext", m.0, VReviewText.pageSection, detail: sa(m.0, SF.body, m.1))
            v.blocks.append((.prose(y, sa(m.0, SF.body, m.1), false, 0), -1))
        }
        v.sel = x
        return v
    }

    func reviewReady(_ p: Project, _ id: String, _ doc: CodeDoc, _ r: VReview, item: String?, builtMs: Int) {
        // 11 5m: the page's build selects and shows it again: attention.next's line for it stays
        attnHold += 1; defer { attnHold -= 1 }
        // 6: evidence (local times, main thread) and the stored decisions
        for (i, it) in r.items.enumerated() {
            guard let s = r.screens.first(where: { $0.screenKey == it.screenKey }), let m = s.model else { continue }
            let recs = s.screen == "_app" ? m.appRecords : m.records
            let parts = m.platforms.map { q -> String in
                let name = vPlatformName(q)
                guard let st = recs[q] else { return VReviewText.evNone(name) }
                var t: String
                switch st.run {
                case .fresh: t = VReviewText.evRun(name, st.runAt.map { vDateText($0, "MM/dd HH:mm") } ?? "", st.hash7 ?? "")
                case .stale: t = VReviewText.evRun(name, st.runAt.map { vDateText($0, "MM/dd HH:mm") } ?? "", st.hash7 ?? "") + VReviewText.evOld
                case .unreadable: t = VReviewText.evUnreadable(name)
                case .missing: t = VReviewText.evNone(name)
                }
                if st.mutation != .missing, let at = st.mutationAt {
                    t += VReviewText.evMutation(vDateText(at, "MM/dd HH:mm"))
                    if st.mutation == .stale { t += VReviewText.evOld } else if !st.mutationComplete { t += VReviewText.evPartial }
                }
                return t
            }
            r.items[i].evidence = parts.joined(separator: "／")
        }
        // 12 2.1 (6j): the header's time, from the review's project (not the one current when it is laid out again)
        if let sid = r.author.sessionId { r.authorLast = projects.first { $0.id == r.projectId }?.ai?.touch[sid]?.last }
        if reviewStore.stamp == nil { reviewStore.load() }
        r.decisions = reviewStore.decisions(project: r.projectId, change: id, keys: Set(r.items.map { $0.key }))
        // 10.1: decisions made meanwhile stay when the new page has the same key; a decision the file does not
        // hold (not writable, or its write failed) is kept from the old page, as are its K7 notices
        if let old = reviews[rkey(r.projectId, id)] {
            r.unsavedUndo = old.unsavedUndo; r.unsavedSet = old.unsavedSet
            r.decisions = vMergeDecisions(file: r.decisions, memory: old.decisions, unsavedSet: old.unsavedSet, unsavedUndo: old.unsavedUndo, keys: Set(r.items.map { $0.key }))
            for n in old.notices where n.kind == .stateFile && !r.notices.contains(where: { $0.text == n.text }) { r.notices.append(n) }
        } else if let u = doc.reviewUnsaved {
            // 10.1: the first page after a failed rebuild takes what the tab kept, by the same rule (9.3); focus and rebuilt are not carried
            r.unsavedUndo = u.unsavedUndo; r.unsavedSet = u.unsavedSet
            r.decisions = vMergeDecisions(file: r.decisions, memory: u.decisions, unsavedSet: u.unsavedSet, unsavedUndo: u.unsavedUndo, keys: Set(r.items.map { $0.key }))
            for n in u.notices where !r.notices.contains(where: { $0.text == n.text }) { r.notices.append(n) }
        }
        doc.reviewUnsaved = nil
        if let k = reviewStore.newerVersion, !r.notices.contains(where: { $0.kind == .stateFile }) {
            r.notices.append(VNotice(kind: .stateFile, text: VReviewText.k7Newer(k), openChange: nil))
        }
        let prevSel = doc.visual.flatMap { v in v.sel.map { v.items[$0].key } }
        let rk = rkey(r.projectId, id)
        if let old = reviews[rk] {
            if let fk = old.items.indices.contains(old.focus) ? old.items[old.focus].key : nil, let i = r.items.firstIndex(where: { $0.key == fk }) { r.focus = i }
            let lost = old.decisions.keys.filter { k in !r.items.contains { $0.key == k } }.count
            r.rebuilt = (Date(), old.items.count, r.items.count, lost)
        }
        reviews[rk] = r
        reviewStale.remove(rk)
        if reviewRestale.remove(rk) != nil {
            reviewStale.insert(rk)
            DispatchQueue.main.async { [weak self] in if self?.reviewOn === r { self?.navQuietly { self?.openReview(id, record: false) } } }
        }
        let v = buildReviewVisual(r, status: reviewActionStatus(r))
        doc.visual = v
        doc.decls = v.items.filter { $0.kind == "card" }.map { Decl(line: $0.line, label: $0.title, depth: 0) }
        if let k = item ?? prevSel, !k.isEmpty { reviewSelect(v, k) }
        if code.current === doc { code.show(doc) }
        rebuildNav(keepExpansion: true)
        updateStatus()
        code.updateCrumb()
        if vTrace { say("REVIEW built \(id) items=\(r.items.count) overflow=\(r.overflow) in \(builtMs) ms") }
    }

    /// Select by an item key, or "#<n>" for the n-th item of the page.
    func reviewSelect(_ v: SpecVisual, _ k: String) {
        if k.hasPrefix("#"), let n = Int(k.dropFirst()), let i = v.items.firstIndex(where: { $0.line == n }) { v.sel = i }
        else if let i = v.items.firstIndex(where: { $0.key == k }) { v.sel = i }
        if code.current?.visual === v, let s = v.sel { code.spec.select(s) }
    }

    /// Lays the shown review out again at the same width, keeping the selection and scroll.
    /// bars false: the status bar and the rail are left to the caller (selectProject draws them once after all, 6k)
    func reviewRelayout(_ r: VReview, bars: Bool = true) {
        guard let d = reviewDoc(r.change.id, project: r.projectId), let old = d.visual else { return }
        attnHold += 1; defer { attnHold -= 1 }        // 11 5m: as in reviewReady
        let v = buildReviewVisual(r, status: reviewActionStatus(r))
        // 8.7 4: the selection and the folds stay on the same items (a notice added in front moves every index)
        func ident(_ x: SItem) -> String { x.kind + "\u{1F}" + (x.key.isEmpty ? x.title : x.key) }
        let idx = Dictionary(v.items.indices.map { (ident(v.items[$0]), $0) }, uniquingKeysWith: { a, _ in a })
        v.folded = old.folded             // fold ids are the groups' ids, not item numbers: kept as they are
        v.sel = old.sel.flatMap { old.items.indices.contains($0) ? idx[ident(old.items[$0])] : nil } ?? old.sel
        v.offsetY = old.offsetY
        d.visual = v
        if code.current === d {
            code.spec.show(v)
            code.spec.canvas.setOffset(min(code.spec.canvas.maxOffset, old.offsetY))
            if let s = v.sel { code.spec.select(s, reveal: false) }
        }
        if bars {
            updateStatus()
            updateRail()          // the rail's marks and count follow the decisions (8.8)
        }
    }

    // MARK: deciding (8.7)

    func reviewDecideAt(_ idx: Int, _ dec: VDecision) {
        guard let r = reviewOn, let d = code.current, let v = d.visual, let i = v.items.firstIndex(where: { $0.kind == "card" && $0.key == r.items[idx].key }) else { appBeep(); return }
        v.sel = i
        reviewDecide(r, dec)
    }

    func reviewDecide(_ r: VReview, _ dec: VDecision) {
        if reviewForeign(r) { refuseForeign(); return }                   // 8.1, 12 2.1 (6i): another project's tab
        guard let v = code.current?.visual, let s = v.sel, v.items[s].kind == "card",
              let idx = r.items.firstIndex(where: { $0.key == v.items[s].key }) else { appBeep(); return }
        let f = r.items[idx]
        let entry: VDecisionEntry? = r.decisions[f.key]?.d == dec ? nil : VDecisionEntry(d: dec, at: Date())
        r.decisions[f.key] = entry
        r.focus = idx
        let ok = reviewStore.set(project: r.projectId, change: r.change.id, title: vChangeTitle(r.change), key: f.key, entry: entry, cat: f.category.id, whereText: f.whereText, keep: Set(r.items.map { $0.key }))
        // 9.3: what could not be saved is remembered; a key saved later is forgotten
        if ok { r.unsavedSet.remove(f.key); r.unsavedUndo.remove(f.key) }
        else if entry == nil { r.unsavedUndo.insert(f.key); r.unsavedSet.remove(f.key) }
        else { r.unsavedSet.insert(f.key); r.unsavedUndo.remove(f.key) }
        if !ok, reviewStore.writable || reviewStore.newerVersion != nil, let e = reviewStore.lastError ?? reviewStore.newerVersion.map({ VReviewText.k7Newer($0) }),
           !r.notices.contains(where: { $0.text == e }) {
            r.notices.append(VNotice(kind: .stateFile, text: e, openChange: nil))
        }
        reviewRelayout(r)
        rebuildNav(keepExpansion: true)
        if vTrace { say("REVIEW decide \(f.key) \(entry?.d.rawValue ?? "-")") }
    }

    func vReviewKeyBody(_ d: VDecision) {
        guard let r = reviewOn else { appBeep(); return }
        reviewDecide(r, d)
    }

    // MARK: Enter, b (8.7)

    func reviewEnter(_ it: SItem) {
        guard let r = reviewOn else { appBeep(); return }
        if reviewForeign(r) { refuseForeign(); return }                   // 8.1, 12 2.1 (6i): another project's tab is inert
        switch it.kind {
        case "card":
            guard let f = r.items.first(where: { $0.key == it.key }), let loc = f.specLoc else { appBeep(); return }
            openChangeFile(r, loc.rel, line: loc.line)
        case "code":
            // the group by its index (two screens can have groups of the same label; 8.5.1 6)
            guard it.key.hasPrefix("group:"), let g = r.code.groups.first(where: { "group:" + $0.ident == it.key }) else { appBeep(); return }
            reviewOpenLocs(r, g.locs, title: g.label)
        case "file":
            // 8.7: opened the 8.5.3 way, at its first hunk
            openChangeFile(r, it.title, line: r.firstChanged[it.title] ?? 1)       // the usual file opens at its first change
            if let d = code.current, d.isDiff, let h = d.hunkLines.first { code.goTo(displayLine: h) }
        case "request": peekSpecItem()                   // 8.7: the whole request, as w
        case "rest", "section": code.spec.toggleFold()
        case "notice":
            // 8.3 K1: Enter (or a double click) opens the uncommitted change; a single click only selects
            if let oc = r.notices.first(where: { $0.text == it.title || it.detail?.string == $0.text })?.openChange { openReview(oc) } else { appBeep() }
        default: appBeep()
        }
    }

    func reviewJump() {
        if let r = reviewOn, reviewForeign(r) { refuseForeign(); return }   // 8.1, 12 2.1 (6i): another project's tab
        guard let r = reviewOn, let v = code.current?.visual, let s = v.sel, v.items[s].kind == "card",
              let f = r.items.first(where: { $0.key == v.items[s].key }), !f.code.isEmpty else { appBeep(); return }
        reviewOpenLocs(r, f.code, title: f.whereText)
    }

    func reviewOpenLocs(_ r: VReview, _ locs: [VLoc], title: String) {
        let sorted = locs.sorted { a, b in
            let pa = vPlatforms.firstIndex(of: a.platform ?? "") ?? 9, pb = vPlatforms.firstIndex(of: b.platform ?? "") ?? 9
            return pa != pb ? pa < pb : (a.rel != b.rel ? a.rel < b.rel : a.line < b.line)
        }
        guard let first = sorted.first else { appBeep(); return }
        openChangeFile(r, first.rel, line: first.line)
        if sorted.count > 1 {
            let hits = sorted.map { Hit(rel: $0.rel, line: $0.line, text: $0.text) }
            openReviewHits(r, hits, sorted.map { $0.platform ?? "" }, title: title)
        }
    }

    // MARK: hooks' bodies (8.8)

    func vReviewRailBody(_ d: CodeDoc) {
        guard case .review(let id) = d.view, let r = reviews[rkey(d.reviewProject ?? "", id)], let v = d.visual else { rail.show(title: "—", items: []); return }
        let done = r.items.filter { r.decisions[$0.key] != nil }.count
        var items = [sectionRow(VReviewText.railTitle, "  \(done)/\(r.items.count)")]
        for it in v.items where it.kind == "card" {
            let dec = r.decisions[it.key]?.d
            let (mark, color): (String, NSColor) = dec == .approve ? ("✓ ", Pal.vBlue) : (dec == .fix ? ("↩ ", Pal.vOrangeText) : (dec == .hold ? ("– ", Pal.comment) : ("○ ", Pal.comment)))
            let t = NSMutableAttributedString(attributedString: attr(mark, color, Fonts.uiSmall))
            t.append(nameRun(it.title, Pal.fg, Fonts.uiSmall))
            let row = NavItem(.decl, t); row.height = 19; row.line = it.line
            items.append(row)
        }
        rail.show(title: VReviewText.railTitle, items: items)
    }

    func vReviewStatusBody(_ d: CodeDoc) -> NSAttributedString? {
        guard case .review(let id) = d.view else { return nil }
        let s = NSMutableAttributedString()
        s.add(VReviewText.statusLead1, Pal.fg, Fonts.uiMono)
        let r = reviews[rkey(d.reviewProject ?? "", id)]
        let ch = r?.change ?? projects.first { $0.id == d.reviewProject }?.changes.first { $0.id == id }      // 12 2.1 (6j)
        s.add("  ·  " + (ch?.kind == .uncommitted ? VReviewText.uncommittedTitle : (ch?.branch ?? "")), Pal.fg, Fonts.ui)
        if let r { s.add(VReviewText.statusItems(r.items.count, r.items.filter { r.decisions[$0.key] != nil }.count), Pal.comment, Fonts.ui) }
        s.add(VReviewText.statusKeys, Pal.comment, Fonts.ui)
        return s
    }

    func vReviewLocationBody() -> (rel: String, line: Int)? {
        guard let r = reviewOn, let v = code.current?.visual, let s = v.sel, v.items[s].kind == "card",
              let loc = r.items.first(where: { $0.key == v.items[s].key })?.specLoc else { return nil }
        return (loc.rel, loc.line)
    }

    func vReviewAnchorBody(_ d: CodeDoc) -> String? {
        guard let v = d.visual, let s = v.sel else { return nil }
        return v.items[s].kind == "card" ? v.items[s].key : "#\(v.items[s].line)"
    }

    func vRevealReviewInNavBody(_ d: CodeDoc) {
        guard case .review(let id) = d.view, mode == .changes, d.reviewProject == current?.id else { return }      // 8.1
        let rel = "review:" + id
        if let it = nav.find(rel: rel) { nav.center(it) }
        else {
            for g in nav.roots where g.rel == "review:old" || g.rel == "review:more" {
                guard g.kids().contains(where: { $0.rel == rel }) else { continue }
                nav.outline.expandItem(g)
                if let it = nav.find(rel: rel) { nav.center(it) }
            }
        }
    }

    func vReviewToggleBoardBody(_ d: CodeDoc) {
        if let r = reviewOn, reviewForeign(r) { refuseForeign(); return }   // 8.1, 12 2.1 (6i): another project's tab
        guard let r = reviewOn, r.items.indices.contains(r.focus) else { appBeep(); return }
        let f = r.items[r.focus]
        guard !f.screenKey.isEmpty, let s = r.screens.first(where: { $0.screenKey == f.screenKey }), let m = s.model else { appBeep(); return }
        let sel = s.screen == "_app" ? m.parts.first { $0.kind == .appWide }?.id : f.related.first
        openBoard(app: m.app, screen: m.screen, selectPart: sel, change: r.change, changedOnly: true)
    }
}

extension NavOutline {
    /// The row with this rel among the shown rows (the top rows and the open groups' children).
    func find(rel: String) -> NavItem? {
        func walk(_ xs: [NavItem]) -> NavItem? {
            for x in xs {
                if x.rel == rel, outline.row(forItem: x) >= 0 { return x }
                if let c = x.children, let hit = walk(c) { return hit }
            }
            return nil
        }
        return walk(roots)
    }
}


extension MainController {
    /// 8.4: the small board of the focused item's screen.
    func reviewPane(_ r: VReview, _ width: CGFloat) -> (prims: [SPrim], height: CGFloat, note: String, right: String) {
        let done = r.items.filter { r.decisions[$0.key] != nil }.count
        let right = VReviewText.doneOf(done, r.items.count)
        guard !r.items.isEmpty else { return ([], 0, VReviewText.noItems, right) }
        let f = r.items[min(max(0, r.focus), r.items.count - 1)]
        let v = SpecVisual(rel: "", isComponent: false)
        let Wp = width - 32
        guard let s = r.screens.first(where: { $0.screenKey == f.screenKey }), let m = s.model else {
            v.addText(sa(VReviewText.paneNoScreen, SF.body, Pal.comment), NSRect(x: 0, y: 0, width: Wp, height: 18))
            return (v.prims, 20, "", right)
        }
        let note = f.related.isEmpty ? VReviewText.paneNoPart : VReviewText.paneNote(f.category.label)
        let cw = floor((Wp - 32) / 5)
        func band(_ part: VPart, _ rr: NSRect) {
            let b = NSRect(x: rr.minX + 1, y: rr.maxY - 7, width: rr.width - 2, height: 6)
            if part.rows.isEmpty {
                let c: NSColor = { switch part.verify { case .byCallers: return Pal.vOKSoft; case .none: return Pal.vOrange; default: return Pal.chromeLine } }()
                v.addFill(b, c, radius: 2); return
            }
            let groups: [(Int, NSColor)] = [
                (part.rows.filter { $0.state == .verified }.count, Pal.vBlue),
                (part.rows.filter { [.ineffective, .unspecified, .broken].contains($0.state) }.count + part.unspecified.count, Pal.vOrange),
                (part.rows.filter { $0.state == .excluded }.count, Pal.vGrey),
                (part.rows.filter { $0.state == .unmeasured }.count, Pal.chromeLine)].filter { $0.0 > 0 }
            let total = CGFloat(groups.reduce(0) { $0 + $1.0 })
            var x = b.minX
            for (i, g) in groups.enumerated() {
                let w = i == groups.count - 1 ? b.maxX - x : floor(b.width * CGFloat(g.0) / total)
                v.addFill(NSRect(x: x, y: b.minY, width: w, height: b.height), g.1, radius: 0); x += w
            }
        }
        func box(_ part: VPart, _ rr: NSRect) {
            let strong = f.related.contains(part.id)
            v.addFill(rr, Pal.bg, radius: 8)
            v.addStroke(rr, strong ? Pal.fg : Pal.vBtnLine, radius: 8, width: strong ? 2.5 : 1)
            var nameW = rr.width - 12
            if let t = s.touch[part.id] {
                let w = v.addTag(t.isNew ? VText.tagNew : VText.tagChanged, x: rr.maxX - 4, y: rr.minY + 4)
                if let i = v.prims.indices.last { v.prims[i].r.origin.x = rr.maxX - 4 - w }
                nameW -= w + 4
            }
            let name = part.label.flatMap { $0.isEmpty ? nil : $0 } ?? part.name
            v.addText(sa(name, SF.smallBold, Pal.fg, sPara(0, mode: .byTruncatingTail)), NSRect(x: rr.minX + 6, y: rr.minY + 4, width: max(10, nameW), height: 16))
            band(part, rr)
        }
        var bottom: CGFloat = 0
        let isApp = s.screen == "_app"
        if !isApp {
            for col in 0...4 {
                let ps = m.parts.filter { $0.column == col }
                let ordered = ps.filter { f.related.contains($0.id) } + ps.filter { !f.related.contains($0.id) && s.touch[$0.id] != nil } + ps.filter { !f.related.contains($0.id) && s.touch[$0.id] == nil }
                var y: CGFloat = 0
                let x = CGFloat(col) * (cw + 8)
                for part in ordered.prefix(5) { box(part, NSRect(x: x, y: y, width: cw, height: 36)); y += 42 }
                if ordered.count > 5 { v.addText(sa(VReviewText.paneMore(ordered.count - 5), SF.small, Pal.comment), NSRect(x: x, y: y, width: cw, height: 16)); y += 16 }
                bottom = max(bottom, y)
            }
        }
        let wide = m.parts.filter { $0.column == 5 }
        if !wide.isEmpty {
            var y = bottom + (isApp ? 0 : 8)
            if !isApp { v.addRule(NSRect(x: 0, y: y, width: Wp, height: 1)); y += 8 }
            v.addText(sa(VReviewText.paneAppWide, SF.small, Pal.comment), NSRect(x: 0, y: y + 10, width: 76, height: 16))
            for (i, part) in wide.prefix(4).enumerated() { box(part, NSRect(x: 80 + CGFloat(i) * (cw + 8), y: y, width: cw, height: 36)) }
            if wide.count > 4 { v.addText(sa(VReviewText.paneMore(wide.count - 4), SF.small, Pal.comment), NSRect(x: 80 + 4 * (cw + 8), y: y + 10, width: cw, height: 16)) }
            bottom = y + 36
        }
        let legend = sa(VReviewText.paneLegend, SF.small, Pal.comment)
        let lh = textSize(legend, Wp).height
        v.addText(legend, NSRect(x: 0, y: bottom + 8, width: Wp, height: lh))
        return (v.prims, bottom + 8 + lh, note, right)
    }

    /// 8.4: the pane follows the selected card (other items keep the last card's place).
    func reviewSelectionChanged() {
        guard let r = reviewOn, let v = code.current?.visual, let s = v.sel, v.items[s].kind == "card",
              let i = r.items.firstIndex(where: { $0.key == v.items[s].key }), i != r.focus else { return }
        r.focus = i
        code.spec.needsLayout = true
        code.spec.inspector.needsDisplay = true
    }
}

extension MainController {
    /// 8.3: w's title on a review page.
    func reviewPeekTitle(_ it: SItem) -> String {
        switch it.kind {
        case "notice": return VReviewText.wNotice
        case "request": return VReviewText.wRequest(reviewOn?.request.kindName ?? "")
        case "card":
            guard let f = reviewOn?.items.first(where: { $0.key == it.key }) else { return it.title }
            return f.category.label + " · " + f.whereText
        case "rest": return VReviewText.wRest
        default: return it.title
        }
    }

    /// 4.9 U3/U4 for the review: list again in the changes mode or on a review page; check the shown review (10.1) and
    /// review.json's stamp (9.3).
    func reviewTick(force: Bool = false) {
        guard frontmost || force, let p = current, p.table != nil else { return }
        navQuiet += 1; defer { navQuiet -= 1 }                          // I5c (5): the timer's pages are not the user's move
        let onReview: Bool = { if let d = code.current, case .review = d.view { return true }; return false }()
        guard mode == .changes || onReview else { return }
        if Date().timeIntervalSince(p.changesAt) >= 10 { refreshChangesAsync(p) }
        // 10.1 failed → the first U4 after the tab's wait (02 8.4.1 8): a shown review tab of this project with no built
        // review is tried again; before its wait has passed nothing is asked of git for it
        if onReview, reviewOn == nil, let d = code.current, case .review(let id) = d.view, d.reviewProject == p.id,
           reviewBusy.contains(rkey(p.id, id)) == false {
            if VStore.retryDue(reviewWaitKey(p.id, id)) { openReview(id, record: false) }
            return
        }
        guard onReview, let r = reviewOn, !reviewForeign(r), let d = code.current, case .review(let id) = d.view else { return }
        let rk = rkey(r.projectId, id)
        // review.json changed (another viewer): swap the decisions only, each review under its own project
        if fileStamp(reviewStore.path) != reviewStore.stamp { reviewStore.load(); reviewReloadDecisions() }
        // 10.1: rebuild when the change moved, the working tree's signature changed, or a record went stale
        if reviewBusy.contains(rk) { return }                       // a build is running: it lands first (10.1)
        if reviewStale.contains(rk) { openReview(id, record: false); return }
        // 02 9: a built page whose uncommitted change's folder lost its .git is checked again at once: the re-check answers
        // .gone by a stat, without git (K6 and the stopped sends come before the next reload of the list)
        if r.change.kind == .uncommitted, !FileManager.default.fileExists(atPath: r.change.dir + "/.git"), !r.notices.contains(where: { $0.kind == .gone }) {
            markReviewStale(rk); openReview(id, record: false); return
        }
        if r.change.kind == .uncommitted, FileManager.default.fileExists(atPath: r.change.dir + "/.git") {   // 02 9: no git in a folder with no .git
            let ch = r.change
            DispatchQueue.global(qos: .utility).async {
                let ns = gitRead(["diff", "--no-renames", "--name-status", "-z", "HEAD"], in: ch.dir, maxBytes: 4 << 20, timeout: 10)
                let num = gitRead(["diff", "--no-renames", "--numstat", "-z", "HEAD"], in: ch.dir, maxBytes: 4 << 20, timeout: 10)
                guard ns.ok, num.ok else { return }
                var sig = ns.out + num.out
                for f in r.files { sig.append(Data((r.after.stamp(f.rel) ?? "-").utf8)) }
                let now = String(VStore.sha256Hex([UInt8](sig)).prefix(16))
                DispatchQueue.main.async {
                    guard now != r.workSig else { return }
                    self.markReviewStale(rk)
                    if self.reviewOn === r && !self.reviewBusy.contains(rk) { self.navQuietly { self.openReview(id, record: false) } }
                }
            }
        }
        // condition 3 holds for every kind: records rewritten by verify run / mutate (an uncommitted page too)
        for s in r.screens { if let m = s.model { VStore.isStale(m) { [weak self] stale in if stale, let self { self.markReviewStale(rk); if self.reviewOn === r && !self.reviewBusy.contains(rk) { self.navQuietly { self.openReview(id, record: false) } } } } } }
    }
}
