import AppKit

// The part detail (docs/verify/03-viewer-ui.md 6): the head, the list of rows with their four checks, the side
// sections, and the panel beside it (test scope, the selected row's results). Words live in VText.

// MARK: - the marks cell (6.3)

struct DMarks { var marks: [VMark]; var bar = false; var label: NSAttributedString?; var caption: NSAttributedString? }

extension SpecVisual {
    /// Lays a marks cell out at (x, y) inside w; returns its height.
    func layoutMarksCell(_ m: DMarks, x: CGFloat, y: CGFloat, w: CGFloat, item: Int) -> CGFloat {
        let y0 = y + 5 + 3
        var mh: CGFloat
        if m.bar {
            for (i, k) in m.marks.enumerated() { addMark(k, NSRect(x: x + CGFloat(i) * 43, y: y0, width: 40, height: 10), radius: 3, item: item) }
            mh = 10
        } else {
            let per = max(1, Int(floor((w + 3) / 13)))
            for (i, k) in m.marks.enumerated() {
                addMark(k, NSRect(x: x + CGFloat(i % per) * 13, y: y0 + CGFloat(i / per) * 13, width: 10, height: 10), radius: k == .ring ? 5 : 2, item: item)
            }
            mh = CGFloat((max(1, m.marks.count) + per - 1) / per) * 13 - 3
            if let l = m.label {
                let lw = CGFloat(min(m.marks.count, per)) * 13 - 3 + 6
                addText(l, NSRect(x: x + lw, y: y + 5, width: max(10, w - lw), height: 16), item: item)
            }
        }
        var h = 3 + mh
        if let c = m.caption {
            let ch = textSize(c, w).height
            addText(c, NSRect(x: x, y: y0 + mh + 6, width: w, height: ch), item: item)
            h += 6 + ch
        }
        return h
    }
}

// MARK: - values and conditions (6.3)

/// One value of a when / then pair: strings quoted, nesting below two levels dropped, 80 characters at most.
func vValue(_ n: JNode, depth: Int = 0) -> String {
    func cut(_ s: String, _ max: Int) -> String { s.count > max ? String(s.prefix(max - 1)) + "…" : s }
    var out: String
    switch n.k {
    case .str:
        var e = ""
        for u in n.s.unicodeScalars {
            switch u { case "\\": e += "\\\\"; case "\"": e += "\\\""; case "\n": e += "\\n"; case "\t": e += "\\t"; default: e.unicodeScalars.append(u) }
        }
        if e.count > 60 { out = "\"" + String(e.prefix(59)) + "…\"" } else { out = "\"" + e + "\"" }
    case .num, .bool: out = n.s
    case .null: out = "null"
    case .arr:
        if n.vals.isEmpty { out = "[]" }
        else if depth >= 2 { out = "[…]" }
        else { out = "[" + n.vals.prefix(6).map { vValue($0, depth: depth + 1) }.joined(separator: ", ") + (n.vals.count > 6 ? ", …" : "") + "]" }
    case .obj:
        if n.vals.isEmpty { out = "{}" }
        else if depth >= 2 { out = "{…}" }
        else { out = "{" + n.members.prefix(8).map { "\($0.0): \(vValue($0.1, depth: depth + 1))" }.joined(separator: ", ") + (n.vals.count > 8 ? ", …" : "") + "}" }
    }
    return depth == 0 ? cut(out, 80) : out
}

/// key = value, one pair a line; cond's meaning after it; six pairs at most.
func vKV(_ pairs: [(String, JNode)], meaning: [String: String] = [:]) -> NSAttributedString {
    let a = NSMutableAttributedString()
    if pairs.isEmpty { a.append(sa(VText.dash, SF.monoSmall, Pal.vInk3)); return a }
    let shown = pairs.count > 6 ? Array(pairs.prefix(5)) : pairs
    for (i, (k, v)) in shown.enumerated() {
        if i > 0 { a.append(sa("\n", SF.monoSmall, Pal.fg)) }
        a.append(sa(k, SF.monoSmall, Pal.decl)); a.append(sa(" = ", SF.monoSmall, Pal.comment)); a.append(sa(vValue(v), SF.monoSmall, Pal.fg))
        if k == "cond", v.k == .str {
            let name = v.s.hasPrefix("!") ? String(v.s.dropFirst()) : v.s
            if let m = meaning[name] { a.append(sa("  — " + oneLine(m, max: 80), SF.small, Pal.vInk2)) }
        }
    }
    if pairs.count > 6 { a.append(sa("\n" + VText.moreItems(pairs.count - 5), SF.small, Pal.vInk3)) }
    return a
}

/// A value written whole: no nesting limit, no cut.
func vValueFull(_ n: JNode) -> String {
    switch n.k {
    case .str:
        var e = ""
        for u in n.s.unicodeScalars {
            switch u { case "\\": e += "\\\\"; case "\"": e += "\\\""; case "\n": e += "\\n"; case "\t": e += "\\t"; default: e.unicodeScalars.append(u) }
        }
        return "\"" + e + "\""
    case .num, .bool: return n.s
    case .null: return "null"
    case .arr: return "[" + n.vals.map { vValueFull($0) }.joined(separator: ", ") + "]"
    case .obj: return "{" + n.members.map { "\($0.0): \(vValueFull($0.1))" }.joined(separator: ", ") + "}"
    }
}

/// key = value, one pair a line, all of them (w)
func vKVFull(_ pairs: [(String, JNode)], meaning: [String: String] = [:]) -> NSAttributedString {
    let a = NSMutableAttributedString()
    for (i, (k, v)) in pairs.enumerated() {
        if i > 0 { a.append(sa("\n", SF.monoSmall, Pal.fg)) }
        a.append(sa(k, SF.monoSmall, Pal.decl)); a.append(sa(" = ", SF.monoSmall, Pal.comment)); a.append(sa(vValueFull(v), SF.monoSmall, Pal.fg))
        // cond's meaning where the table puts it, whole (6.1; the table cuts it at 80)
        if k == "cond", v.k == .str {
            let name = v.s.hasPrefix("!") ? String(v.s.dropFirst()) : v.s
            if let m = meaning[name] { mdInline("  — " + m, a, font: SF.small, color: Pal.vInk2, para: sBodyPara) }
        }
    }
    return a
}

func vKVLine(_ pairs: [(String, JNode)]) -> String {
    let s = pairs.map { "\($0.0) = \(vValue($0.1))" }.joined(separator: ", ")
    return s.count > 120 ? String(s.prefix(119)) + "…" : s
}

// MARK: - the four checks' caption (6.3)

func vRowCaption(_ r: VRow) -> NSAttributedString {
    let names = VText.itemNames
    switch r.state {
    case .verified: return sa(VText.capAll, SF.smallBold, Pal.vBlue)
    case .ineffective: return sa(VText.capDetect, SF.smallBold, Pal.vActNow)
    case .excluded: return sa(r.isOffPlatform ? VText.excludedWhy(r.why) : VText.capExcludedNoTest, SF.smallBold, Pal.vInk2)
    case .broken:
        // from the row and every also of it (a row can be broken by an also alone)
        let all = [r] + r.alsos
        let ng = r.platforms.filter { q in all.contains { $0.checks[q]?.test == .ng } }
        if !ng.isEmpty {
            return sa(VText.capNoTest(ng.count == r.platforms.count ? "" : ng.map { vPlatformName($0) }.joined(separator: VText.dot)), SF.smallBold, Pal.vActNow)
        }
        let failed = r.platforms.filter { q in all.contains { $0.checks[q]?.fresh == .ng } }
        return sa(VText.capFailed(failed.map { vPlatformName($0) }.joined(separator: VText.dot)), SF.smallBold, Pal.vActNow)
    default:
        let items = [r.items.spec, r.items.test, r.items.detect, r.items.fresh]
        let detectUnknown = r.platforms.filter { r.checks[$0]?.detect == .unknown }
        let naOnly = r.items.detect == .unknown && !detectUnknown.isEmpty && detectUnknown.allSatisfy { r.results[$0]?.detected == "not_applicable" }
        let words = items.enumerated().compactMap { i, c -> String? in
            guard c == .unknown else { return nil }
            return names[i] + (i == 2 && naOnly ? VText.naSuffix : "")
        }
        return sa(VText.capUnmeasured(words.joined(separator: VText.dot)), SF.smallBold, Pal.vInk2)
    }
}

extension VRow {
    var isOffPlatform: Bool { kind == .branch && platforms.isEmpty }
}

// MARK: - building the page (6.1, 6.4)

extension MainController {
    func buildPartVisual(_ vs: VScreen, _ id: String) -> SpecVisual {
        let v = SpecVisual(rel: vs.specRel, isComponent: false)
        let vp = VerifyPage(.part(id))
        vp.screen = vs
        v.verify = vp
        guard let p = vs.parts.first(where: { $0.id == id }) else { return v }
        let col = p.column == 5 ? VText.appWide : VText.colTitles[min(p.column, 4)]
        v.crumbLead = [vs.title, col]
        let H = p.places.first?.line ?? 1
        let head = v.add(H, "parthead", p.name, col, detail: vPartDesc(p, color: Pal.fg), target: p.fallback)
        v.blocks = [(.partHead, -1)]
        _ = head
        var sg = -1
        var section = ""
        func h2(_ text: String, count: Int? = nil, countText: String? = nil, folded: Bool = false, shown: String? = nil) {
            section = text
            let it = v.add(H, "section", text, text)
            let g = v.group(folded: folded)
            v.items[it].toggles = g
            v.blocks.append((.heading(it, 2, shown ?? (text + (countText.map { "  " + $0 } ?? count.map { "  \($0)" } ?? "")), ""), -1))
            sg = g
        }
        func prose(_ text: String, small: Bool = false) {
            let a = sa(text, small ? SF.small : SF.body, small ? Pal.vInk3 : Pal.vInk2)
            let it = v.add(H, "text", section, section, detail: a)
            v.blocks.append((.prose(it, a, false, 0), sg))
        }
        func table(_ t: DTable, foldAfter: Int? = nil) {
            if let f = foldAfter, t.rows.count > f {
                t.group = v.group(folded: true)
                t.shown = f - 2
                let fi = v.add(H, "fold", VText.more(t.rows.count - t.shown), section)
                v.items[fi].toggles = t.group
                t.foldItem = fi
            }
            v.blocks.append((.table(t), sg))
        }
        func rowItem(_ r: VRow) -> Int {
            let d = NSMutableAttributedString()
            // w: every pair, every value whole (6.1; the table's vKV cuts both)
            if !r.when.isEmpty { d.append(vKVFull(r.when, meaning: r.condMeaning)); d.append(NSAttributedString(string: "\n")) }
            if !r.then.isEmpty { d.append(vKVFull(r.then)); d.append(NSAttributedString(string: "\n")) }
            if let n = r.notes { d.append(mdAttr(n)) }      // w shows the whole note
            let it = v.add(max(1, r.specLine), "vrow", rowCall(r), p.name, detail: d, target: r.kind == .uiCase ? vs.parts.first { $0.kind == .screen }?.fallback : p.fallback)
            vp.rowItem[r.key] = it; vp.itemRow[it] = r.key
            return it
        }
        func bars(_ r: VRow) -> DCell {
            let ex = r.state == .excluded
            let ms = [r.items.spec, r.items.test, r.items.detect, r.items.fresh].map { vCheckMark($0, rowExcluded: ex) }
            return .marks(DMarks(marks: ms, bar: true, label: nil, caption: vRowCaption(r)))
        }
        let pnames = vs.platforms.map { vPlatformName($0) }.joined(separator: VText.dot)
        func unspecSection() {
            guard !p.unspecified.isEmpty else { return }
            h2(VText.secUnspec, countText: VText.unspecCount(p.unspecified.count, vUnspecCounts(p)))
            prose(VText.unspecIntro)
            let t = DTable(VText.headUnspec)
            t.fixed = [20, nil, nil, nil, 70]; t.weights = [1, 1, 1, 2, 1]
            for u in p.unspecified {
                let dim = u.tags.contains("defensive")
                let file = (u.rel as NSString).lastPathComponent
                let it = v.add(u.line, "vunspec", "\(file):\(u.line)", VText.secUnspec,
                               detail: sa("\(vPlatformName(u.platform))  \(VText.unspecKinds[u.kind] ?? u.kind)\n\(u.excerpt)", SF.body, Pal.fg), target: .file(u.rel, u.line))
                vp.itemUnspec[it] = u
                t.rows.append(DRow(item: it, cells: [
                    .marks(DMarks(marks: [.ring])),
                    .text(sa("\(file):\(u.line)", SF.mono, dim ? Pal.vInk3 : Pal.fg)),
                    .text(sa((VText.unspecKinds[u.kind] ?? u.kind) + (dim ? VText.unreachable : ""), SF.body, dim ? Pal.vInk3 : Pal.fg)),
                    .text(sa(oneLine(u.excerpt, max: 120), SF.monoSmall, dim ? Pal.vInk3 : Pal.fg, sPara(1.5, mode: .byTruncatingTail))),
                    .chips([(vPlatformName(u.platform), Pal.comment)])]))
            }
            table(t, foldAfter: 22)
        }
        func noiseSection() {
            guard !p.suppressed.isEmpty else { return }
            h2(VText.secNoise, count: p.suppressed.count, folded: true)
            let t = DTable(VText.headNoise)
            for u in p.suppressed {
                let file = (u.rel as NSString).lastPathComponent
                let it = v.add(u.line, "vnoise", "\(file):\(u.line)", VText.secNoise,
                               detail: sa("\(vPlatformName(u.platform))  \(VText.unspecKinds[u.kind] ?? u.kind)\n\(u.excerpt)\n\(u.suppressed ?? "")", SF.body, Pal.fg), target: .file(u.rel, u.line))
                vp.itemUnspec[it] = u
                t.rows.append(DRow(item: it, cells: [.text(sa("\(file):\(u.line)", SF.mono, Pal.fg)), .text(sa(VText.unspecKinds[u.kind] ?? u.kind, SF.body, Pal.fg)),
                                                    .text(sa(oneLine(u.excerpt, max: 120), SF.monoSmall, Pal.fg)), .text(sa(u.suppressed ?? "", SF.body, Pal.vInk2))]))
            }
            table(t)
        }
        func mutantSection() {
            guard !p.mutants.isEmpty else { return }
            h2(VText.secMutants, count: p.mutants.count)
            prose(VText.mutantsIntro)
            let t = DTable(VText.headMutants)
            for m in p.mutants {
                let file = (m.rel as NSString).lastPathComponent
                let it = v.add(m.line, "vmutant", "\(m.op) \(file):\(m.line)", VText.secMutants,
                               detail: sa("\(vPlatformName(m.platform))\n\(m.before)\n\(m.after)\n\(m.status)", SF.body, Pal.fg), target: .file(m.rel, m.line))
                vp.itemMutant[it] = m
                func c40(_ s: String) -> String { s.count > 40 ? String(s.prefix(39)) + "…" : s }
                t.rows.append(DRow(item: it, cells: [.text(sa(VText.operators[m.op] ?? m.op, SF.body, Pal.fg)), .text(sa("\(file):\(m.line)", SF.mono, Pal.fg)),
                                                    .text(sa(c40(m.before) + " → " + c40(m.after), SF.monoSmall, Pal.fg)),
                                                    .text(sa(m.status == "survived" ? VText.mutSurvived : VText.mutNoCoverage, SF.body, Pal.fg)),
                                                    .chips([(vPlatformName(m.platform), Pal.comment)])]))
            }
            table(t, foldAfter: 12)
        }
        switch p.verify {
        case .tests(.branch):
            h2(VText.secBranches, count: p.rows.count)
            prose(VText.branchesIntro)
            prose(VText.fourItems(VText.testGenerated(pnames)), small: true)
            let t = DTable(VText.headBranch)
            t.fixed = [44, nil, nil, 172]; t.weights = [1, 1, 1.3, 1]
            for r in p.rows {
                let it = rowItem(r)
                let cond = NSMutableAttributedString(), then = NSMutableAttributedString()
                switch r.kind {
                case .note where r.state == .excluded:      // a note-only row; one from an unreadable element is unmeasured (B10)
                    cond.append(vNoteCell(r.notes ?? ""))
                    then.append(sa(VText.exclNote, SF.bodyBold, Pal.fg))
                    if let tg = r.tag { vAppendTag(then, tg, long: false) }      // the tag ends the first line
                case .excluded:
                    if r.key.hasPrefix("u:") { cond.append(sa(VText.unreachedCond(r.title), SF.monoSmall, Pal.fg)) }
                    else { cond.append(sa(VText.exclCond("api." + (r.key.split(separator: ":").dropFirst().first.map(String.init) ?? ""), r.title), SF.monoSmall, Pal.fg)) }
                    then.append(sa(VText.excludedSpec, SF.bodyBold, Pal.fg))
                    if let tg = r.tag { vAppendTag(then, tg, long: false) }      // the tag ends the first line
                    if let e = r.excluded { then.append(sa("\n" + VText.byLine(e.by), SF.monoSmall, Pal.vInk2)); if !e.reason.isEmpty { then.append(sa("\n", SF.body, Pal.fg)); then.append(vReasonText(e.reason)) } }
                default:
                    if let n = r.notes { cond.append(mdAttr(vNote600(n))); cond.append(NSAttributedString(string: "\n")) }
                    cond.append(vKV(r.when, meaning: r.condMeaning))
                    if !r.alsos.isEmpty { cond.append(sa("\n" + VText.alsoLine(r.alsos.map { $0.title }.joined(separator: VText.dot)), SF.monoSmall, Pal.vInk2)) }
                    then.append(vKV(r.then))
                    if let tg = r.tag { vAppendTag(then, tg, long: false) }
                }
                t.rows.append(DRow(item: it, cells: [.marks(DMarks(marks: [vStateMark(r.state)], label: sa(r.title, SF.monoSmall, Pal.vInk3))), .text(cond), .text(then), bars(r)]))
            }
            table(t)
            if !p.elsewhere.isEmpty {
                h2(VText.secByUnit, folded: true, shown: VText.byUnitCount(p.elsewhere.count))
                prose(VText.byUnitIntro)
                let et = DTable(VText.headByUnit)
                et.weights = [1, 0.6, 2]
                for r in p.elsewhere {
                    let it = rowItem(r)
                    let op = "api." + (r.key.split(separator: ":").dropFirst().first.map(String.init) ?? "")
                    et.rows.append(DRow(item: it, cells: [.text(sa(op, SF.mono, Pal.decl)), .text(sa(r.title, SF.mono, Pal.fg)),
                                                         .text((r.excluded?.reason).flatMap { $0.isEmpty ? nil : vReasonText($0) } ?? sa(VText.dash, SF.body, Pal.fg))]))
                }
                table(et)
            }
            unspecSection(); mutantSection(); noiseSection()
        case .tests(.unit), .tests(.appUnit):
            h2(VText.secCases, count: p.rows.count)
            prose(VText.casesIntro)
            prose(VText.fourItems(VText.testExists(pnames)), small: true)
            let t = DTable(VText.headCase)
            t.fixed = [20, nil, nil, 172]; t.weights = [1, 1, 1.3, 1]
            for r in p.rows {
                let it = rowItem(r)
                t.rows.append(DRow(item: it, cells: [.marks(DMarks(marks: [vStateMark(r.state)])), .text(sa(r.title, SF.mono, Pal.decl)),
                                                    .text(r.notes.map { mdAttr(vNote600($0)) } ?? sa(VText.dash, SF.body, Pal.vInk3)), bars(r)]))
            }
            table(t)
            unspecSection(); mutantSection(); noiseSection()
        case .tests(.screen):
            h2(VText.secUICases, count: p.rows.count)
            prose(VText.uiIntro)
            let t = DTable(VText.headUI)
            t.fixed = [20, nil, nil]
            for r in p.rows {
                let it = rowItem(r)
                let chips: [(String, NSColor)] = r.platforms.map { q in
                    switch r.results[q]?.test { case "passed": return (VText.uiChip(vPlatformName(q), VText.uiOK), Pal.vBlue)
                    case "failed": return (VText.uiChip(vPlatformName(q), VText.uiNG), Pal.vOrange)
                    default: return (VText.uiChip(vPlatformName(q), VText.uiNone), Pal.comment) }
                }
                t.rows.append(DRow(item: it, cells: [.marks(DMarks(marks: [vStateMark(r.state)])), .text(sa(r.title, SF.mono, Pal.decl)), .chips(chips)]))
            }
            table(t)
        case .tests(.response):
            h2(VText.secResponses, count: p.rows.count)
            prose(VText.respIntro)
            let t = DTable(VText.headResp)
            t.fixed = [20, 80, nil, nil]
            for r in p.rows {
                let it = rowItem(r)
                let st = NSMutableAttributedString()
                switch r.state {
                case .verified: st.append(sa(VText.respCovered, SF.body, Pal.fg))
                case .excluded:
                    st.append(sa(VText.excludedPlain, SF.body, Pal.fg))
                    if let e = r.excluded { st.append(sa("\n" + VText.byLine(e.by), SF.monoSmall, Pal.vInk2)); if !e.reason.isEmpty { st.append(sa("\n", SF.body, Pal.fg)); st.append(vReasonText(e.reason)) } }
                case .broken: st.append(sa(VText.respUncovered, SF.body, Pal.fg))
                default:
                    st.append(sa(VText.unmeasured, SF.body, Pal.fg))
                    if !r.why.isEmpty { st.append(sa("\n" + r.why, SF.small, Pal.vInk2)) }
                }
                let by: DCell = r.responseOf.flatMap { o in o.branch.map { DCell.text(sa(VText.branchOf(o.method, $0), SF.mono, Pal.decl)) } } ?? .text(sa(VText.dash, SF.mono, Pal.vInk3))
                t.rows.append(DRow(item: it, cells: [.marks(DMarks(marks: [vStateMark(r.state)])), .text(sa(r.title, SF.mono, Pal.fg)), .text(st), by]))
            }
            table(t)
        case .byCallers(let c):
            let callers = c.compactMap { cid in vs.parts.first { $0.id == cid } }
            if !callers.isEmpty {
                h2(VText.secCallers, count: callers.count)
                prose(VText.callersIntro)
                let t = DTable(VText.headCallers)
                for cp in callers {
                    let it = v.add(cp.places.first?.line ?? 1, "vcaller", cp.name, VText.secCallers, detail: sa(vVerdict(cp, vs), SF.body, Pal.fg), target: cp.fallback)
                    vp.partItem[cp.id] = it; vp.itemPart[it] = cp.id
                    t.rows.append(DRow(item: it, cells: [.text(sa(cp.name, SF.monoBold, Pal.decl)), .marks(DMarks(marks: cp.rows.map { vStateMark($0.state) }))]))
                }
                table(t)
            }
            unspecSection()
        default:
            if p.unspecified.isEmpty && p.suppressed.isEmpty {
                let a = sa(VText.nothingListed, SF.body, Pal.vInk2)
                let it = v.add(H, "text", p.name, p.name, detail: a)
                v.blocks.append((.prose(it, a, false, 0), -1))
            } else { unspecSection(); noiseSection() }
        }
        // the first selection (6.1)
        let firstNeed = p.rows.first { $0.state == .broken || $0.state == .ineffective || $0.state == .unmeasured }
        if let r = firstNeed ?? nil, let i = vp.rowItem[r.key] { v.sel = i }
        else if let i = v.items.firstIndex(where: { $0.kind == "vunspec" }) { v.sel = i }
        else if let r = p.rows.first, let i = vp.rowItem[r.key] { v.sel = i }
        else { v.sel = 0 }
        return v
    }
}

func vAppendTag(_ a: NSMutableAttributedString, _ t: VTag, long: Bool) {
    let word = long ? (t == .changed ? VText.tagChangedLong() : VText.tagNewLong()) : (t == .changed ? VText.tagChanged : VText.tagNew)
    a.append(NSAttributedString(string: " "))
    let tag = NSMutableAttributedString(attributedString: attr("\u{2009}" + word + "\u{2009}", Pal.bg, SF.chip))
    tag.addAttribute(.backgroundColor, value: Pal.fg, range: NSRange(location: 0, length: tag.length))
    a.append(tag)
}

// MARK: - the head (6.2)

/// 6.2: the part's description as drawn (the spec view's Markdown); nil when there is none
func vPartDesc(_ p: VPart, color: NSColor) -> NSAttributedString? {
    guard let l = p.label, !l.isEmpty else { return nil }
    let m = NSMutableAttributedString(attributedString: mdAttr(l, font: SF.body, color: color))
    // mdAttr's paragraph breaks carry no colour; the cut line's "…" takes the colour where it cuts
    m.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: m.length)) { v, r, _ in
        if v == nil { m.addAttribute(.foregroundColor, value: color, range: r) } }
    return m
}
/// the lines of `a` laid `width` wide: how many, and the height down to the bottom of line `n` (all of it when shorter)
func vLineCut(_ a: NSAttributedString, width: CGFloat, max n: Int) -> (height: CGFloat, lines: Int) {
    let ts = NSTextStorage(attributedString: a)
    let lm = NSLayoutManager()
    let tc = NSTextContainer(size: NSSize(width: max(8, width), height: 1e6))
    tc.lineFragmentPadding = 0
    lm.addTextContainer(tc); ts.addLayoutManager(lm)
    lm.ensureLayout(for: tc)
    var count = 0
    var bottom: CGFloat = 0
    lm.enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: lm.numberOfGlyphs)) { r, _, _, _, _ in
        count += 1
        if count == n { bottom = r.maxY }
    }
    return count > n ? (ceil(bottom), count) : (textSize(a, width).height, count)
}
/// the number of "**" plus the number of "`"
func vMarkCount(_ s: String) -> Int { s.components(separatedBy: "**").count - 1 + s.filter { $0 == "`" }.count }
/// 10.3: the head as laid out, for VDUMP title
struct VHeadDump { var title: String; var titleSize: CGFloat; var ident: String?; var shown: Int; var total: Int; var descSize: CGFloat?; var marks: Int; var more: Bool }

extension SpecVisual {
    /// 03 6.8: the selected row's result under the row (the part detail): its height, 0 when there is none to show
    func layoutUnder(_ item: Int, x: CGFloat, w: CGFloat, top: CGFloat, rowH: CGFloat) -> CGFloat {
        guard let vp = verify, vp.isPart, ["vrow", "vunspec", "vnoise", "vmutant", "vcaller"].contains(items[item].kind) else { return 0 }
        let wr = VOpWriter(x: x, y: top + 8, w: w)
        vResultBody(wr, self, vp, rowCall: nil)
        guard wr.ops.contains(where: { if case .text = $0 { return true }; return false }) else { return 0 }
        let bh = ceil(wr.y - top) + 2
        vp.under = (item, rowH, bh, x, w, [.rule(NSRect(x: x, y: top, width: w, height: 0.5), Pal.chromeLine)] + wr.ops)
        return bh
    }

    func layoutPartHead(x0: CGFloat, W: CGFloat, y y0: CGFloat) -> CGFloat {
        guard let vp = verify, let vs = vp.screen, case .part(let id) = vp.kind, let p = vs.parts.first(where: { $0.id == id }) else { return y0 }
        var y = y0
        // 1: the title (the name), the identifier (methods only), the tag, the description
        vp.moreRect = .zero
        let title = sa(breakable(p.name), SF.title, Pal.fg, sTightPara)
        let ident: NSAttributedString? = p.owner.map { sa($0 + "." + p.name, SF.mono, Pal.vInk2) }
        let ts = textSize(title, W), isz = ident.map { textSize($0, W) } ?? .zero
        let tagWord: String? = p.tag.map { $0 == .changed ? VText.tagChangedLong() : VText.tagNewLong() }
        let tagW: CGFloat = tagWord.map { ceil(($0 as NSString).size(withAttributes: [.font: SF.chip]).width) + 10 } ?? 0
        let titleY = y
        addText(title, NSRect(x: x0, y: y, width: W, height: ts.height))
        let identW: CGFloat = ident == nil ? 0 : 12 + isz.width
        let tagGap: CGFloat = ident == nil ? 12 : 10
        if ts.width + identW + (tagW > 0 ? tagGap + tagW : 0) <= W {
            if let ident { addText(ident, NSRect(x: x0 + ts.width + 12, y: y + ts.height - isz.height - 2, width: isz.width + 2, height: isz.height)) }
            if let t = tagWord { addTag(t, x: x0 + ts.width + identW + tagGap, y: y + ts.height - 18) }
            y += ts.height + 10
        } else {
            y += ts.height + 4
            if let ident { addText(ident, NSRect(x: x0, y: y, width: isz.width + 2, height: isz.height)) }
            if let t = tagWord { addTag(t, x: x0 + (ident == nil ? 0 : isz.width + 10), y: y) }
            y += max(isz.height, tagWord == nil ? 0 : chipH) + 10
        }
        let hi = items.firstIndex(where: { $0.kind == "parthead" })
        var headBottom = titleY + ts.height + 4
        var shown = 0, total = 0, descMarks = 0
        if let d = vPartDesc(p, color: Pal.vInk2) {
            let cut = vLineCut(d, width: W, max: 6)
            total = cut.lines; shown = min(6, cut.lines); descMarks = vMarkCount(d.string)
            addText(d, NSRect(x: x0, y: y, width: W, height: cut.height))
            var bottom = y + cut.height
            if cut.lines > 6 {
                let more = sa(VText.showMore, SF.small, Pal.mMod), ms = textSize(more, W)
                let r = NSRect(x: x0, y: bottom + 4, width: ms.width + 2, height: ms.height)
                addText(more, r)
                vp.moreRect = r
                bottom = r.maxY
            }
            headBottom = bottom + 4
            y = bottom + 10
        }
        if let hi { items[hi].rect = NSRect(x: x0 - 10, y: titleY - 4, width: W + 20, height: headBottom - (titleY - 4)) }
        vp.headDump = VHeadDump(title: title.string.replacingOccurrences(of: "\u{200B}", with: ""), titleSize: SF.title.pointSize,
                                ident: ident?.string, shown: shown, total: total, descSize: p.label?.isEmpty == false ? SF.body.pointSize : nil,
                                marks: descMarks + vMarkCount(hi.flatMap { items[$0].detail?.string } ?? ""), more: total > 6)
        // 2: the two boxes
        let isBranch: Bool = { if case .tests(.branch) = p.verify { return true }; return false }()
        let bridge = W >= 700 && isBranch
        let implLines: [NSAttributedString] = {
            var ls = [sa(VText.implHead, SF.smallBold, Pal.vInk3), sa(VText.kindWords[vKindKey(p.kind)] ?? "", SF.h3, Pal.fg), sa(vImplLine(p), SF.body, Pal.vInk2)]
            if !p.rows.isEmpty { ls.append(sa(VText.codeHint, SF.small, Pal.vInk3)) }
            return ls
        }()
        let isNone: Bool = { if case .none = p.verify { return true }; return false }()
        var verLines = [sa(VText.verifyHead, SF.smallBold, Pal.vInk3), sa((isNone ? "" : "● ") + p.verifyLabel, SF.h3, vPartTier(p)?.color ?? Pal.vGrey), sa(vVerifyNote(p, vs), SF.small, Pal.vInk2)]
        if !p.rows.isEmpty { for l in vRecordLines(p, vs) { verLines.append(sa(l, SF.small, Pal.vInk2)) } }
        if isBranch && !bridge { verLines.append(sa(VText.fromSpecInline, SF.small, Pal.vInk2)) }
        func boxH(_ ls: [NSAttributedString], _ w: CGFloat) -> CGFloat { 28 + ls.reduce(0) { $0 + textSize($1, w - 32).height } + CGFloat(max(0, ls.count - 1)) * 3 }
        let tint = VTint(p.kind)
        func drawBox(_ ls: [NSAttributedString], _ r: NSRect, fill: NSColor) {
            addFill(r, fill, radius: 12)
            // 11 4 and 5f.1: the implementation box carries the kind's ground (no band on the left), as on the board
            addStroke(r.insetBy(dx: 0.75, dy: 0.75), Pal.fg, radius: 12, width: 1.5)
            var yy = r.minY + 14
            for l in ls { let h = textSize(l, r.width - 32).height; addText(l, NSRect(x: r.minX + 16, y: yy, width: r.width - 32, height: h)); yy += h + 3 }
        }
        let verFill: NSColor = { switch p.verify { case .tests: return Pal.vTier; case .none: return (vPartTier(p)?.color ?? Pal.vActNow).withAlphaComponent(0.14); default: return Pal.vTierSoft } }()
        if bridge {
            let bw = (W - 154) / 2
            let h = max(boxH(implLines, bw), boxH(verLines, bw))
            drawBox(implLines, NSRect(x: x0, y: y, width: bw, height: h), fill: tint.fill)
            let bx = x0 + bw + 12, bwid: CGFloat = 130
            let t1 = sa(VText.fromSpec, SF.smallBold, Pal.fg), t2 = sa("branchContracts", SF.monoSmall, Pal.vInk2)
            let mid = y + h / 2
            let s1 = t1.size(), s2 = t2.size()
            addText(t1, NSRect(x: bx + (bwid - s1.width) / 2, y: mid - s1.height - 4, width: s1.width + 2, height: s1.height))
            addRule(NSRect(x: bx, y: mid - 1, width: bwid, height: 2), Pal.fg)
            addText(t2, NSRect(x: bx + (bwid - s2.width) / 2, y: mid + 5, width: s2.width + 2, height: s2.height))
            drawBox(verLines, NSRect(x: bx + bwid + 12, y: y, width: bw, height: h), fill: verFill)
            y += h + 12
        } else if W >= 480 {
            let bw = (W - 12) / 2
            let h = max(boxH(implLines, bw), boxH(verLines, bw))
            drawBox(implLines, NSRect(x: x0, y: y, width: bw, height: h), fill: tint.fill)
            drawBox(verLines, NSRect(x: x0 + bw + 12, y: y, width: bw, height: h), fill: verFill)
            y += h + 12
        } else {
            let h1 = boxH(implLines, W), h2 = boxH(verLines, W)
            drawBox(implLines, NSRect(x: x0, y: y, width: W, height: h1), fill: tint.fill)
            drawBox(verLines, NSRect(x: x0, y: y + h1 + 8, width: W, height: h2), fill: verFill)
            y += h1 + 8 + h2 + 12
        }
        // 3: the breakdown
        if !p.rows.isEmpty {
            let lead = sa(VText.breakdown(p.rows.count, vUnitWord(p)), SF.bodyBold, Pal.fg)
            let ls = lead.size()
            addText(lead, NSRect(x: x0, y: y, width: ls.width + 2, height: ls.height))
            var cx = x0 + ls.width + 12, cy = y
            let c = p.counts()
            for st in [VState.verified, .ineffective, .broken, .unmeasured, .excluded] {
                let n = p.rows.filter { $0.state == st }.count
                guard n > 0 else { continue }
                let t = attr("\(VText.stateNames[Int(st.rawValue)]) \(n)", VTier(st)?.color ?? Pal.fg, SF.body)
                let w = 16 + ceil(t.size().width)
                if cx + w > x0 + W { cx = x0; cy += 20 }
                addMark(vStateMark(st), NSRect(x: cx, y: cy + 4, width: 10, height: 10))
                addText(t, NSRect(x: cx + 16, y: cy, width: ceil(t.size().width) + 2, height: 18))
                cx += w + 18
            }
            _ = c
            if !p.unspecified.isEmpty {
                let t = attr(VText.verdictUnspec(vUnspecCounts(p)), Pal.vActCheck, SF.body)
                let w = 16 + ceil(t.size().width)
                if cx + w > x0 + W { cx = x0; cy += 20 }
                addMark(.ring, NSRect(x: cx, y: cy + 4, width: 10, height: 10), radius: 5)
                addText(t, NSRect(x: cx + 16, y: cy, width: ceil(t.size().width) + 2, height: 18))
                cx += w + 18
            }
            if !p.elsewhere.isEmpty {
                let t = attr(VText.byUnitCount(p.elsewhere.count), Pal.vInk3, SF.small)
                let w = ceil(t.size().width) + 2
                if cx + w > x0 + W { cx = x0; cy += 20 }
                addText(t, NSRect(x: cx, y: cy + 2, width: w, height: 16))
            }
            y = cy + 20 + 6
        }
        return y
    }
}

/// 6.2's per-platform record lines of a part with rows.
func vRecordLines(_ p: VPart, _ vs: VScreen) -> [String] {
    let recs = p.kind == .appWide ? vs.appRecords : vs.records
    let qs = p.kind == .appWide ? vPlatforms.filter { recs[$0] != nil } : vs.platforms
    let isUI: Bool = { if case .tests(.screen) = p.verify { return true }; return false }()
    let isResp: Bool = { if case .tests(.response) = p.verify { return true }; return false }()
    func at(_ d: Date?) -> String { d.map { vDateText($0, "MM/dd HH:mm") } ?? "" }
    func counts(_ q: String) -> String {
        var ok = 0, ng = 0, skip = 0, none = 0
        for r in p.rows where r.state != .excluded {
            for x in [r] + r.alsos {
                switch x.results[q]?.test { case "passed": ok += 1; case "failed": ng += 1; case "skipped": skip += 1; default: none += 1 }
            }
        }
        var s = ng == 0 ? (isUI ? VText.uiPassedAll(ok) : VText.passedAll(ok)) : VText.passedSome(ok, ng)
        if skip > 0 { s += VText.skippedN(skip) }
        if none > 0 && !isUI { s += VText.noTestN(none) }
        return s
    }
    return qs.compactMap { q -> String? in
        let name = vPlatformName(q)
        if isUI {
            let latest = p.rows.compactMap { $0.results[q]?.runAt }.max()
            guard let l = latest else { return VText.recLineNoResult(name) }
            return VText.recLineNoHash(name, at(l), counts(q))
        }
        guard let r = recs[q] else { return nil }
        if isResp {
            if r.api == .fresh { return VText.recLineApi(name, r.hash7 ?? "", at(r.runAt)) }
            if r.api == .stale { return VText.recLineApiStale(name, VText.moreFiles(r.apiChanged.first ?? "", max(0, r.apiChanged.count - 1))) }
        }
        switch r.run {
        case .fresh: return VText.recLine(name, r.hash7 ?? "", at(r.runAt), counts(q))
        case .stale: return VText.recLineStale(name, r.changed.count, at(r.runAt))
        case .missing: return VText.recLineMissing(name)
        case .unreadable: return VText.recLineUnreadable(name)
        }
    }
}

// MARK: - the panel beside the part detail (6.5, 6.6)

extension MainController {
    func buildPartPanel(_ v: SpecVisual, _ vp: VerifyPage, _ wr: VOpWriter) {
        guard let vs = vp.screen, case .part(let id) = vp.kind, let p = vp.part(id) else { return }
        let sel = v.sel
        let row: VRow? = sel.flatMap { s in vp.itemRow[s].flatMap { k in p.rows.first { $0.key == k } ?? p.elsewhere.first { $0.key == k } } }
        // 6.5: the test scope
        wr.head(VText.scopeHead, first: true)
        var intro = VText.scopeIntro
        if let r = row, r.kind == .branch { intro += VText.scopeEmph(rowCall(r)) }
        wr.text(sa(intro, SF.body, Pal.vInk2), gap: 10)
        let boxTop = wr.y
        let inner = VOpWriter(x: wr.x + 12, y: boxTop + 10, w: wr.w - 24)
        inner.text(sa(VText.inScope, SF.smallBold, Pal.vBlue), gap: 6)
        let (ids, strongIds) = vPanelScope(p, row, vs, vp)
        if case .tests(.response) = p.verify { inner.text(sa(VText.realNone, SF.small, Pal.vInk2), gap: 4) }
        else {
            if !p.scope.measured && p.kind == .method { inner.text(sa(VText.realUnmeasured, SF.small, Pal.vInk2), gap: 6) }
            let emph = scopeEmphasis(p, row, vs)
            let parts = vs.parts.filter { ids.contains($0.id) }.sorted { $0.column < $1.column }
            for (k, q) in parts.enumerated() {
                if k > 0 { inner.text(sa("↓", SF.small, Pal.vInk3, centered), gap: 2) }
                let strong = strongIds.contains(q.id)
                let r = NSRect(x: inner.x, y: inner.y, width: inner.w, height: 34)
                inner.ops.append(.fill(r, strong ? Pal.bg : Pal.vFadeTop, 8))
                inner.ops.append(.stroke(r, strong ? Pal.fg : Pal.vFadeLine, 8, 1.5, []))
                let name = attr(q.name, Pal.fg, SF.bodyBold), kind = attr("  " + (VText.kindShort[vKindKey(q.kind)] ?? ""), Pal.vInk2, SF.small)
                let line = NSMutableAttributedString(attributedString: name); line.append(kind)
                inner.ops.append(.text(line, NSRect(x: r.minX + 12, y: r.minY + 8, width: r.width - 110, height: 18)))
                if let row, let e = emph, e.contains(q.id), p.scope.measured {
                    let t = attr(VText.runBy(rowCall(row)), Pal.vBlue, SF.smallBold)
                    inner.ops.append(.text(t, NSRect(x: r.maxX - 12 - t.size().width, y: r.minY + 9, width: t.size().width + 2, height: 16)))
                }
                inner.y = r.maxY + 2
            }
        }
        let box = NSRect(x: wr.x, y: boxTop, width: wr.w, height: inner.y + 10 - boxTop)
        wr.ops.append(.fill(box, Pal.vBlue.withAlphaComponent(0.08), 14))
        wr.ops.append(.stroke(box, Pal.vBlue, 14, 2, [6, 4]))
        wr.ops += inner.ops
        wr.y = box.maxY + 10
        if !p.scope.mocked.isEmpty {
            wr.text(sa(VText.mockFrom, SF.smallBold, Pal.vInk3, centered), gap: 6)
            for m in p.scope.mocked {
                let a = NSMutableAttributedString(attributedString: attr(VText.mockWord + "  ", Pal.fg, SF.bodyBold))
                a.append(attr(VText.mockLine(m.method + " " + m.path, m.scenarios.joined(separator: VText.dot)), Pal.vInk2, SF.small))
                let h = max(34, textSize(a, wr.w - 130).height + 16)
                let r = NSRect(x: wr.x, y: wr.y, width: wr.w, height: h)
                wr.ops.append(.fill(r, Pal.bg, 8)); wr.ops.append(.stroke(r, Pal.fg, 8, 1.5, [4, 3]))
                wr.ops.append(.text(a, NSRect(x: r.minX + 12, y: r.minY + 8, width: r.width - 130, height: h - 16)))
                if let row, let o = row.ops.first(where: { $0.op == m.op }) {
                    let t = o.called ? attr(VText.runBy(rowCall(row)), Pal.vBlue, SF.smallBold) : attr(VText.notCalled, Pal.vInk3, SF.smallBold)
                    wr.ops.append(.text(t, NSRect(x: r.maxX - 12 - t.size().width, y: r.minY + 9, width: t.size().width + 2, height: 16)))
                }
                wr.y = r.maxY + 6
            }
        }
        var outs: [(String, String)] = []
        if p.kind == .method, vs.parts.contains(where: { $0.kind == .screen && !$0.rows.isEmpty }) { outs.append((VText.outScreenL, VText.outScreenR)) }
        if !p.scope.appStatuses.isEmpty { outs.append((VText.outAppL(p.scope.appStatuses.joined(separator: VText.dot)), VText.outAppR)) }
        if !outs.isEmpty {
            wr.ops.append(.rule(NSRect(x: wr.x, y: wr.y + 4, width: wr.w, height: 0.5), Pal.chromeLine)); wr.space(10)
            wr.text(sa(VText.outOfScope, SF.smallBold, Pal.vInk3), gap: 4)
            for (l, r) in outs {
                let a = attr(l, Pal.fg, SF.body), b = attr(r, Pal.vBlue, SF.bodyBold)
                wr.ops.append(.text(a, NSRect(x: wr.x, y: wr.y, width: wr.w - b.size().width - 8, height: 18)))
                wr.ops.append(.text(b, NSRect(x: wr.x + wr.w - b.size().width, y: wr.y, width: b.size().width + 2, height: 18)))
                wr.y += 20
            }
        }
        // 6.6: the selected row
        wr.ops.append(.rule(NSRect(x: wr.x, y: wr.y + 8, width: wr.w, height: 0.5), Pal.chromeLine)); wr.space(18)
        let heading: String = {
            if let r = row { switch r.kind { case .unitCase, .uiCase: return VText.selCase; case .response: return VText.selResponse; default: return VText.selBranch } }
            switch p.verify { case .tests(.response): return VText.selResponse; case .tests(.branch): return VText.selBranch; case .tests: return VText.selCase; default: return VText.selBranch }
        }()
        wr.head(heading)
        vResultBody(wr, v, vp, rowCall: rowCall)
    }

    /// 6.5: the parts in the scope box, and which of them are drawn strong. Only two cases fade a part: a method
    /// whose scope is unmeasured (all of them), and a selected branch row (the parts not on its way).
    func vPanelScope(_ p: VPart, _ row: VRow?, _ vs: VScreen, _ vp: VerifyPage) -> ([String], Set<String>) {
        var ids: [String]
        if case .tests(.response) = p.verify { ids = [] }
        else if p.kind == .screen { ids = vs.parts.filter { $0.column <= 3 }.map { $0.id } }
        else if p.scope.measured { ids = p.scope.real }
        else { ids = vp.scopeIds(p) }
        if p.kind == .method && !p.scope.measured { return (ids, []) }
        if let e = scopeEmphasis(p, row, vs) { return (ids, e) }
        return (ids, Set(ids))
    }

    /// 6.5: the parts a branch row's test runs (P and the parts on the way to the operations it calls); nil = all.
    func scopeEmphasis(_ p: VPart, _ r: VRow?, _ vs: VScreen) -> Set<String>? {
        guard let r, r.kind == .branch else { return nil }
        var out: Set<String> = [p.id]
        func reach(_ from: String) -> Set<String> {
            var seen: Set<String> = [from], todo = [from]
            while let a = todo.popLast() { for e in vs.edges where e.from == a && seen.insert(e.to).inserted { todo.append(e.to) } }
            return seen
        }
        let fromP = reach(p.id)
        for o in r.ops where o.called {
            guard let api = p.scope.mocked.first(where: { $0.op == o.op })?.apiPart else { continue }
            for x in p.scope.real where fromP.contains(x) && reach(x).contains(api) { out.insert(x) }
        }
        return out
    }
}

// MARK: - 6.6 after its heading: the selected row's result, in the rail and under the row in the list (03 6.8)

/// 6.6's content after its heading. rowCall makes the rail's row name (6.6 1); nil is the row in the list (6.8),
/// which is shorter and shows the numbered items in another order. Everything that differs follows from `left`.
func vResultBody(_ wr: VOpWriter, _ v: SpecVisual, _ vp: VerifyPage, rowCall: ((VRow) -> String)?) {
    guard let vs = vp.screen, case .part(let id) = vp.kind, let p = vp.part(id) else { return }
    let sel = v.sel
    let row: VRow? = sel.flatMap { s in vp.itemRow[s].flatMap { k in p.rows.first { $0.key == k } ?? p.elsewhere.first { $0.key == k } } }
    let it = sel.map { v.items[$0] }
    let left = rowCall == nil                                         // 03 6.8: the row in the list; otherwise the right rail (6.6)
    let order = left ? [5, 3, 2, 6, 7, 8] : [2, 3, 4, 5, 6, 7, 8, 9]  // 6.6's numbered items, in the order this side shows them
    if let it, let s = sel, ["vunspec", "vnoise"].contains(it.kind), let u = vp.itemUnspec[s] {
        if !left { vChip(wr, it.kind == "vnoise" ? VText.chipNoise : VText.chipUnspec) }   // the list: its section heading says it
        var pairs = [(VText.lPlace, "\(u.rel):\(u.line)"), (VText.lKind, VText.unspecKinds[u.kind] ?? u.kind), (VText.lExcerpt, u.excerpt), (VText.lPlatform, vPlatformName(u.platform))]
        if it.kind == "vnoise" { pairs.append((VText.lReason, u.suppressed ?? "")) }
        vPairs(wr, pairs)
        return
    }
    if let it, let s = sel, it.kind == "vmutant", let m = vp.itemMutant[s] {
        vPairs(wr, [(VText.lOp, VText.operators[m.op] ?? m.op), (VText.lPlace, "\(m.rel):\(m.line)"), (VText.lBefore, m.before), (VText.lAfter, m.after),
                    (VText.lResult, m.status == "survived" ? VText.mutSurvived : VText.mutNoCoverage), (VText.lPlatform, vPlatformName(m.platform))])
        return
    }
    if let it, it.kind == "vcaller", let s = sel, let cid = vp.itemPart[s], let cp = vp.part(cid) {
        wr.text(sa(vVerdict(cp, vs), SF.body, Pal.fg))
        return
    }
    guard let r = row else { if !left { wr.text(sa(VText.pickRowHint, SF.small, Pal.vInk3)) }; return }
    // 1: the head (the list: the row itself is the head, so no name, and only what the table's row does not show)
    if let rowCall { vChip(wr, rowCall(r)) }
    let top = wr.y
    if !r.when.isEmpty || !r.then.isEmpty, !left || (r.kind != .branch && r.kind != .note) {
        let a = NSMutableAttributedString(attributedString: sa(vKVLine(r.when) + " → ", SF.body, Pal.fg))
        a.append(sa(vKVLine(r.then), SF.bodyBold, Pal.fg))
        wr.text(a, maxLines: 3, gap: 4)
    }
    if let n = r.notes, !left || ![VRow.Kind.branch, .note, .unitCase, .uiCase].contains(r.kind) { wr.text(vPanelNote(n), gap: 8) }
    if !left || wr.y > top { wr.space(4) }                            // the list: only after something was written
    let recs = p.kind == .appWide ? vs.appRecords : vs.records
    let isElsewhere = p.elsewhere.contains { $0.key == r.key }
    let off = r.kind == .excluded || (r.kind == .note && r.state == .excluded) || r.isOffPlatform
    if r.kind == .uiCase {
        var lines: [String] = []
        for q in r.platforms {
            let res = r.results[q]
            let st = res?.test == "passed" ? VText.uiOK : (res?.test == "failed" ? VText.uiNG : VText.uiNone)
            lines.append(VText.uiRun(vPlatformName(q), st, res?.runAt.map { vDateText($0, "MM/dd HH:mm") } ?? ""))
        }
        if left {
            let desc: (String, Bool) = r.notes.map { ($0, false) }                   // (the value, dim)
                ?? r.descFile.map { ($0.noSummary ? VText.uiDescNoSummary($0.path) : VText.uiDescFileBad($0.path), true) }
                ?? (VText.uiNoDesc, true)
            // the case's own text loses its ** and ` as on the rail (03 4.2); the faint sentences show the path as written
            vPairs(wr, [(VText.lDesc, desc.0), (VText.lastRunHead, lines.joined(separator: "\n"))],
                   dim: desc.1 ? [0] : [], rich: desc.1 ? nil : (0, mdAttr(desc.0, color: Pal.fg)))
        } else { vPairs(wr, [(VText.lastRunHead, lines.joined(separator: "\n"))]) }
        wr.text(sa(VText.uiNoMutation, SF.small, Pal.vInk3), gap: 8)
        return
    }
    if r.kind == .response {
        let lines = r.platforms.map { q -> String in
            let res = r.results[q]
            let s: String
            switch res?.state {
            case .verified?: s = r.responseOf.flatMap { o in o.branch.map { VText.respCoveredRow(o.method, $0) } } ?? VText.respCovered
            case .excluded?: s = VText.excludedPlain
            case .broken?: s = VText.respUncovered
            default: s = VText.respUnmeasuredWhy(res?.why ?? "")
            }
            return VText.respState(vPlatformName(q), s)
        }
        vPairs(wr, [(VText.stateHead, lines.joined(separator: "\n"))])
        if r.state == .excluded, let e = r.excluded { vExclBox(wr, [VText.byColon(e.by)] + (e.reason.isEmpty ? [] : [e.reason])) }
        return
    }
    if isElsewhere {
        for n in order where n == 7 || n == 9 {
            if n == 7, let e = r.excluded { vExclBox(wr, [VText.byColon(e.by)] + (e.reason.isEmpty ? [] : [e.reason])) }   // by: and the reason
            if n == 9 { vSpecText(wr, r) }
        }
        return
    }
    func item(_ n: Int) {
        switch n {
        case 2:     // the mutation line of each platform
            guard !off else { return }
            vPairs(wr, [(VText.mutationHead, vMutLines(r, recs).joined(separator: "\n"))])
        case 3:     // the chips and the verdict under them
            guard !off else { return }
            let chips = vMutChips(r)   // kind: 0 failed, 1 passed, 2 no test, 3 unmeasured
            wr.text(sa(VText.bugHead, SF.body, Pal.vInk3), gap: 4)
            var cx = wr.x
            for (t, k) in chips {
                let a = attr(t, k == 0 ? Pal.vOnBlue : (k == 1 ? Pal.vActNow : (k == 2 ? Pal.chipText : Pal.vInk2)), SF.smallBold)
                let w = ceil(a.size().width) + 16
                if cx + w > wr.x + wr.w { cx = wr.x; wr.y += 26 }
                let r0 = NSRect(x: cx, y: wr.y, width: w, height: 20)
                switch k {
                case 0: wr.ops.append(.fill(r0, Pal.vBlue, 6))
                case 1: wr.ops.append(.fill(r0, Pal.bg, 6)); wr.ops.append(.stroke(r0, Pal.vActNow, 6, 2, []))
                case 2: wr.ops.append(.fill(r0, Pal.chip, 6))
                default: wr.ops.append(.stroke(r0, Pal.vGrey, 6, 1.5, []))
                }
                wr.ops.append(.text(a, NSRect(x: r0.minX + 8, y: r0.minY + 2, width: w - 14, height: 16)))
                cx += w + 6
            }
            wr.y += 26
            let verdict = vMutVerdict(r, chips)
            wr.text(sa(verdict.0, SF.bodyBold, verdict.1), gap: 8)
        case 4:     // the mutation run of each platform
            guard !off else { return }
            let runs = r.platforms.map { q -> String in
                let name = vPlatformName(q)
                guard let rec = recs[q] else { return VText.mutRunMissing(name) }
                switch rec.mutation {
                case .fresh: return VText.mutRunAt(name, rec.mutationAt.map { vDateText($0, "MM/dd HH:mm") } ?? "", cut: !rec.mutationComplete)
                case .stale: return VText.mutRunOld(name)
                case .unreadable: return VText.mutRunBad(name)
                case .missing: return VText.mutRunMissing(name)
                }
            }
            vPairs(wr, [(VText.mutRunHead, runs.joined(separator: "\n"))])
        case 5:     // the last run
            let lastRun: [String]
            if off { lastRun = [VText.runNoBranchTest] }
            else {
                lastRun = r.platforms.map { q -> String in
                    let name = vPlatformName(q), res = r.results[q], rec = recs[q]
                    let at = res?.runAt.map { vDateText($0, "MM/dd HH:mm") } ?? ""
                    switch rec?.run {
                    case .fresh?:
                        switch res?.test {
                        case "passed"?: return VText.runOK(name, res?.hash7 ?? "", at)
                        case "failed"?: return VText.runNG(name, res?.hash7 ?? "", at) + (res?.failure.map { "\n" + $0.split(separator: "\n").prefix(4).joined(separator: "\n") } ?? "")
                        case "skipped"?: return VText.runSkipped(name)
                        case "missing"?: return VText.runNoTest(name)
                        default: return VText.runNotInRecord(name)      // the record is fresh but has no result for this row (B8)
                        }
                    case .stale?: return VText.runOld(name, at)
                    case .unreadable?: return VText.runBad(name)
                    default: return VText.runMissing(name)
                    }
                }
            }
            vPairs(wr, [(VText.lastRunHead, lastRun.joined(separator: "\n"))])
        case 6:     // the four checks per platform
            wr.text(sa(VText.fourHead, SF.body, Pal.vInk3), gap: 4)
            let labelW: CGFloat = 64
            for (i, n) in VText.itemNames.enumerated() {
                let a = attr(n, Pal.vInk3, SF.smallBold)
                wr.ops.append(.text(a, NSRect(x: wr.x + labelW + CGFloat(i) * 43, y: wr.y, width: 42, height: 14)))
            }
            wr.y += 16
            for q in (r.platforms.isEmpty ? [] : r.platforms) {
                let c = r.checks[q] ?? VChecks(spec: .na, test: .na, detect: .na, fresh: .na)
                wr.ops.append(.text(attr(vPlatformName(q), Pal.fg, SF.body), NSRect(x: wr.x, y: wr.y, width: labelW, height: 16)))
                for (i, k) in [c.spec, c.test, c.detect, c.fresh].enumerated() {
                    wr.ops.append(.mark(vCheckMark(k, rowExcluded: r.state == .excluded), NSRect(x: wr.x + labelW + CGFloat(i) * 43, y: wr.y + 3, width: 40, height: 10), 3))
                }
                wr.y += 20
            }
            wr.space(6)
        case 7:     // why excluded
            guard off else { return }
            if r.isOffPlatform { vExclBox(wr, [r.why]) }
            else if r.kind == .note && r.state == .excluded { vExclBox(wr, [VText.noteOnly]) }
            else if let e = r.excluded { vExclBox(wr, [VText.byColon(r.key.hasPrefix("u:") ? "unreachedOps" : e.by)] + (e.reason.isEmpty ? [] : [e.reason])) }
        case 8:     // alsos
            guard !r.alsos.isEmpty else { return }
            wr.head(VText.alsoHead)
            for a in r.alsos {
                wr.ops.append(.mark(vStateMark(a.state), NSRect(x: wr.x, y: wr.y + 4, width: 10, height: 10), 2))
                wr.ops.append(.text(attr(a.title + "  " + VText.stateNames[Int(a.state.rawValue)], Pal.fg, SF.body), NSRect(x: wr.x + 18, y: wr.y, width: wr.w - 18, height: 18)))
                wr.y += 20
            }
            wr.space(6)
        case 9: vSpecText(wr, r)
        default: break
        }
    }
    for n in order { item(n) }
}

/// 6.6 2: the mutation line of each platform
func vMutLines(_ r: VRow, _ recs: [String: VRecState]) -> [String] {
    r.platforms.map { q -> String in
        let name = vPlatformName(q), res = r.results[q], rec = recs[q]
        // unknown, or a fresh record without this row's key: a run that was cut short says so (6.6 2)
        let notRun = rec?.mutation == .fresh && rec?.mutationComplete == false ? VText.mutIncomplete(name) : VText.mutUnknown(name)
        switch res?.detected {
        case "yes"?:
            if let k = res?.killer { return VText.mutYes(name, VText.operators[k.op] ?? k.op, "\((k.rel as NSString).lastPathComponent):\(k.line)") + "\n" + VText.mutBeforeAfter(String(k.before.prefix(60)), String(k.after.prefix(60))) }
            return VText.mutYes(name, "", "")
        case "no"?: return VText.mutNo(name, res?.mutantsTried ?? 0)
        case "not_applicable"?: return VText.mutNA(name)
        case "unknown"?: return notRun
        default:
            switch rec?.mutation {
            case .stale?: return VText.mutOld(name)
            case .unreadable?: return VText.mutBad(name)
            case .fresh?: return notRun
            default: return VText.mutNoRecord(name)
            }
        }
    }
}

/// 6.6 3: one chip a platform (kind: 0 failed, 1 still passing, 2 no test, 3 unmeasured).
func vMutChips(_ r: VRow) -> [(String, Int)] {
    r.platforms.map { q in
        let name = vPlatformName(q), res = r.results[q]
        if r.checks[q]?.test == .ng { return (VText.chipNoTest(name), 2) }
        if res?.detected == "yes" { return (VText.chipFailed(name), 0) }
        if res?.detected == "no" { return (VText.chipPassed(name), 1) }
        return (VText.chipUnmeasured(name), 3)
    }
}

/// 6.6 4: the verdict under the chips.
func vMutVerdict(_ r: VRow, _ chips: [(String, Int)]) -> (String, NSColor) {
    let kinds = Set(chips.map { $0.1 })
    let n = chips.count
    let one = r.platforms.first.map { vPlatformName($0) } ?? ""
    if kinds == [0] { return (VText.allFailed(n, one), Pal.vBlue) }
    if kinds == [1] { return (VText.allPassed(n, one), Pal.vActNow) }
    if kinds == [2] { return (VText.allNoTest, Pal.vInk2) }
    if kinds == [3] { return (VText.allUnmeasured, Pal.vInk2) }
    let labels = [(0, VText.wFailed), (1, VText.wPassed), (2, VText.wNoTest), (3, VText.wUnmeasured)]
    let parts = labels.compactMap { k, l -> String? in
        let ps = chips.enumerated().filter { $0.element.1 == k }.map { vPlatformName(r.platforms[$0.offset]) }
        return ps.isEmpty ? nil : VText.mixedPart(l, ps.joined(separator: VText.dot))
    }
    return (VText.mixed(parts), kinds.contains(1) ? Pal.vActNow : Pal.vInk2)
}

private let centered: NSParagraphStyle = { let p = NSMutableParagraphStyle(); p.alignment = .center; return p }()

func vChip(_ wr: VOpWriter, _ s: String) {
    let a = attr(s, Pal.fg, SF.smallBold)
    let w = ceil(a.size().width) + 12
    let r = NSRect(x: wr.x, y: wr.y, width: w, height: 18)
    wr.ops.append(.stroke(r, Pal.fg, 4, 1, []))
    wr.ops.append(.text(a, NSRect(x: r.minX + 6, y: r.minY + 1, width: w - 8, height: 16)))
    wr.y += 18 + 6
}

/// name / value pairs: names in the left column (as wide as the longest), values on the right; the pairs whose
/// index is in dim show their value in the faint ink (03 6.8: a case without a description); the pair at
/// rich.index shows rich.value as it is (03 4.2: a case's description through mdAttr)
func vPairs(_ wr: VOpWriter, _ pairs: [(String, String)], dim: Set<Int> = [], rich: (index: Int, value: NSAttributedString)? = nil) {
    let nameW = min(wr.w * 0.4, (pairs.map { attr($0.0, Pal.vInk3, SF.body).size().width }.max() ?? 0) + 10)
    for (i, (n, v)) in pairs.enumerated() {
        let a = attr(n, Pal.vInk3, SF.body)
        let b = rich.flatMap { $0.index == i ? $0.value : nil } ?? sa(v, SF.body, dim.contains(i) ? Pal.vInk3 : Pal.fg)
        let h = max(18, textSize(b, wr.w - nameW).height)
        wr.ops.append(.text(a, NSRect(x: wr.x, y: wr.y, width: nameW - 4, height: 18)))
        wr.ops.append(.text(b, NSRect(x: wr.x + nameW, y: wr.y, width: wr.w - nameW, height: h)))
        wr.y += h + 8
    }
}

func vExclBox(_ wr: VOpWriter, _ lines: [String]) {
    let inner = VOpWriter(x: wr.x + 12, y: wr.y + 10, w: wr.w - 24)
    inner.text(sa(VText.exclHead, SF.bodyBold, Pal.fg), gap: 3)
    for (i, l) in lines.enumerated() { inner.text(i == 0 && l.hasPrefix("by") ? sa(l, SF.mono, Pal.fg) : vReasonText(l), gap: 3) }
    let r = NSRect(x: wr.x, y: wr.y, width: wr.w, height: inner.y + 10 - wr.y)
    wr.ops.append(.stroke(r, Pal.fg, 10, 1.5, []))
    wr.ops += inner.ops
    wr.y = r.maxY + 8
}

func vSpecText(_ wr: VOpWriter, _ r: VRow) {
    guard !r.specText.isEmpty else { return }
    wr.text(sa(VText.specHead, SF.h4, Pal.fg), gap: 4)
    let lines = r.specText.split(separator: "\n", omittingEmptySubsequences: false)
    var text = lines.prefix(14).joined(separator: "\n")
    if lines.count > 14 { text += "\n" + VText.moreLines(lines.count - 14) }
    let a = sa(text, SF.monoSmall, Pal.fg)
    let h = textSize(a, wr.w - 24).height
    let rr = NSRect(x: wr.x, y: wr.y, width: wr.w, height: h + 20)
    wr.ops.append(.fill(rr, Pal.bgGen, 8))
    wr.ops.append(.text(a, NSRect(x: rr.minX + 12, y: rr.minY + 10, width: rr.width - 24, height: h)))
    wr.y = rr.maxY + 8
}

// MARK: - the part detail's dump and the VPART scenario (03 10.2, 10.3)

func vRowKindName(_ r: VRow, elsewhere: Bool) -> String {
    if elsewhere { return "byunit" }
    switch r.kind { case .branch: return "branch"; case .note: return "note"; case .excluded: return "excluded"
    case .unitCase: return "unitCase"; case .uiCase: return "uiCase"; case .response: return "response" }
}

func vStateName(_ s: VState) -> String {
    switch s { case .verified: return "verified"; case .ineffective: return "ineffective"; case .excluded: return "excluded"
    case .unspecified: return "unspecified"; case .unmeasured: return "unmeasured"; case .broken: return "broken" }
}

/// the condition and the expected result as the table shows them, on one line each
func vRowWhenThen(_ r: VRow) -> (String, String) {
    switch r.kind {
    case .note where r.state == .excluded: return (vDumpText(vNoteCell(r.notes ?? "").string), VText.exclNote)
    case .excluded:
        let when = r.key.hasPrefix("u:") ? VText.unreachedCond(r.title)
            : VText.exclCond("api." + (r.key.split(separator: ":").dropFirst().first.map(String.init) ?? ""), r.title)
        return (when, VText.excludedSpec)
    default: return (vKVLine(r.when), vKVLine(r.then))
    }
}

/// 03 10.3: the strings of the text ops in the order they were written, joined with | (\ as \\, | as \|, a line break as \n)
func vJoinTexts(_ ops: [VOp]) -> String {
    ops.compactMap { op -> String? in
        guard case .text(let a, _) = op else { return nil }
        return a.string.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: "\\n")
    }.joined(separator: "|")
}

extension Scenario {
    func vDumpPart(_ v: SpecVisual, _ vp: VerifyPage, _ vs: VScreen, _ p: VPart) {
        let records = p.rows.isEmpty ? "-" : vRecordLines(p, vs).joined(separator: "|")
        if let h = vp.headDump {
            say("VDUMP title text='\(h.title)' font=\(Int(h.titleSize.rounded())) ident='\(h.ident ?? "-")' desc=\(h.shown)/\(h.total) descFont=\(h.descSize.map { String(Int($0.rounded())) } ?? "-") marks=\(h.marks) more=\(h.more ? 1 : 0)")
        } else { say("VDUMP title -") }
        say("VDUMP head kind='\(VText.kindWords[vKindKey(p.kind)] ?? "")' verify='\(p.verifyLabel)' note='\(vVerifyNote(p, vs))' records=\(records)")
        let uiOrResp: Bool = { switch p.verify { case .tests(.screen), .tests(.response): return true; default: return false } }()
        for (r, other) in p.rows.map({ ($0, false) }) + p.elsewhere.map({ ($0, true) }) {
            if other && r.key == p.elsewhere.first?.key {
                // the folded by-unit list: its heading and whether it is open (10.3)
                let open = v.items.first { $0.kind == "section" && $0.title == VText.secByUnit }.map { $0.toggles >= 0 && !v.folded.contains($0.toggles) } ?? false
                say("VDUMP fold byunit head='\(VText.byUnitCount(p.elsewhere.count))' open=\(open ? 1 : 0)")
            }
            let bars = uiOrResp || other ? "-" : [r.items.spec, r.items.test, r.items.detect, r.items.fresh].map { r.state == .excluded ? "N" : vBarLetter($0) }.joined()
            let (w, t) = vRowWhenThen(r)
            let tag = r.tag.map { $0 == .changed ? "changed" : "new" } ?? "-"
            let caption = other ? vDumpText(vReasonText(r.excluded?.reason ?? "").string) : (uiOrResp ? "" : vRowCaption(r).string)   // byunit: the reason as drawn
            say("VDUMP row \(r.title) kind=\(vRowKindName(r, elsewhere: other)) state=\(vStateName(r.state)) bars=\(bars) caption='\(caption)' when='\(w)' then='\(t)' tag=\(tag)")
        }
        for it in v.items {
            switch it.kind {
            case "vunspec":     // caption: the row's platform chip
                let i = v.items.firstIndex { $0 === it }
                let q = i.flatMap { vp.itemUnspec[$0] }.map { vPlatformName($0.platform) } ?? ""
                say("VDUMP row \(it.title) kind=unspec state=unspecified bars=- caption='\(q)' when='' then='' tag=-")
            case "vmutant": say("VDUMP row \(it.title) kind=mutant state=- bars=- caption='' when='' then='' tag=-")
            case "vnoise": say("VDUMP row \(it.title) kind=noise state=- bars=- caption='' when='' then='' tag=-")
            case "vcaller": say("VDUMP row \(it.title) kind=caller state=- bars=- caption='' when='' then='' tag=-")
            default: break
            }
        }
        // a table's fold line (its "N more" line, or its "fold" line when open): its section and whether the table is open (10.3)
        for it in v.items where it.kind == "fold" {
            say("VDUMP fold more section='\(it.section)' open=\(it.toggles >= 0 && !v.folded.contains(it.toggles) ? 1 : 0)")
        }
        // a heading with a fold: its title and whether it is open (10.3)
        for it in v.items where it.kind == "section" && it.toggles >= 0 {
            say("VDUMP fold head section='\(it.title)' open=\(v.folded.contains(it.toggles) ? 0 : 1)")
        }
        // the panel (6.5, 6.6)
        let row: VRow? = v.sel.flatMap { s in vp.itemRow[s].flatMap { k in p.rows.first { $0.key == k } ?? p.elsewhere.first { $0.key == k } } }   // as the panel (6.6)
        let (ids, strongIds) = c.vPanelScope(p, row, vs, vp)
        let names = { (xs: [String]) in xs.compactMap { id in vs.parts.first { $0.id == id }?.name }.joined(separator: ",") }
        let emph = ids.filter { strongIds.contains($0) }
        let mocked = p.scope.mocked.map { m -> String in
            guard let r = row, let o = r.ops.first(where: { $0.op == m.op }) else { return m.op + ":-" }
            return m.op + ":" + (o.called ? VText.runBy(c.rowCall(r)) : VText.notCalled)
        }.joined(separator: ",")
        var chips = "-", verdict = ""
        if let r = row, r.kind == .branch || r.kind == .unitCase, !r.isOffPlatform {
            let cs = vMutChips(r)
            chips = zip(r.platforms, cs).map { q, c in
                let w = c.1 == 0 ? VText.wFailed : (c.1 == 1 ? VText.wPassed : (c.1 == 2 ? VText.wNoTest : VText.wUnmeasured))
                return vPlatformName(q) + ":" + w
            }.joined(separator: ",")
            verdict = vMutVerdict(r, cs).0
        }
        // 6.6 2's mutation lines, joined with | (empty when no row is selected or the row has none)
        var mutation = ""
        let offRow = { (r: VRow) in r.kind == .excluded || (r.kind == .note && r.state == .excluded) || r.isOffPlatform }
        if let r = row, r.kind != .uiCase, r.kind != .response, !offRow(r), !p.elsewhere.contains(where: { $0.key == r.key }) {
            mutation = vMutLines(r, p.kind == .appWide ? vs.appRecords : vs.records).map { $0.replacingOccurrences(of: "\n", with: " ") }.joined(separator: "|")
        }
        // 6.8: the result under a row in the list (10.3); printed whether or not its item is the selection, so that
        // a result under another row shows as a title other than the selection's (09 V2-29)
        if let u = vp.under {
            let it = v.items[u.item]
            var title = it.title, kind = "-"
            switch it.kind {
            case "vunspec": kind = "unspec"
            case "vmutant": kind = "mutant"
            case "vnoise": kind = "noise"
            case "vcaller": kind = "caller"
            default:
                if let k = vp.itemRow[u.item] {
                    if let r = p.rows.first(where: { $0.key == k }) { title = r.title; kind = vRowKindName(r, elsewhere: false) }
                    else if let r = p.elsewhere.first(where: { $0.key == k }) { title = r.title; kind = vRowKindName(r, elsewhere: true) }
                }
            }
            // the top of the row placed next in the same table, else of its fold line
            var next: CGFloat?
            for case (.table(let t), _) in v.blocks {
                guard let k = t.rows.firstIndex(where: { $0.item == u.item }) else { continue }
                let shown = t.group < 0 || !v.folded.contains(t.group) ? t.rows.count : min(t.rows.count, t.shown)
                if k + 1 < shown { next = v.items[t.rows[k + 1].item].rect.minY }
                else if t.foldItem >= 0 { next = v.items[t.foldItem].rect.minY }
                break
            }
            let n = { (x: CGFloat) in String(Int(x.rounded())) }
            say("VDUMP under \(title) kind=\(kind) top=\(n(it.rect.minY)) row=\(n(u.rowH)) block=\(n(u.blockH)) next=\(next.map(n) ?? "-") x=\(n(u.x)) w=\(n(u.w)) text='\(vJoinTexts(u.ops))'")
        } else { say("VDUMP under -") }
        say("VDUMP panel scope=\(names(ids)) emphasised=\(names(emph)) mocked=\(mocked.isEmpty ? "-" : mocked) chips=\(chips) verdict='\(verdict)' mutation='\(mutation)' note='\(row?.notes.map { vDumpText(vPanelNote($0).string) } ?? "")'")
        // the rail's 6.6 from its heading to the end, as buildPartPanel writes it (10.3); also at widths without the rail
        let side = VOpWriter(x: 16, y: 16, w: 348)
        c.buildPartPanel(v, vp, side)
        let heads: Set<String> = [VText.selBranch, VText.selCase, VText.selResponse]
        let from = side.ops.firstIndex { if case .text(let a, _) = $0 { return heads.contains(a.string) }; return false }
        say("VDUMP side text='\(from.map { vJoinTexts(Array(side.ops[$0...])) } ?? "")'")
    }

    /// the item of the part detail's row with this title (the item whose itemRow is the row's key)
    func vRowItem(_ title: String) -> Int? {
        guard let (_, v, vp) = vNow, case .part(let id) = vp.kind, let p = vp.part(id),
              let r = (p.rows + p.elsewhere).first(where: { $0.title == title }) else { return nil }
        return v.items.indices.first(where: { vp.itemRow[$0] == r.key })
    }

    /// 03 10.2 VPART 2: scroll so that the row's top is `y` below the canvas's top (as far as it goes), press it 6 pt
    /// below its top in the middle, and print where its top was on the screen before and after the click
    func vClickRow(_ title: String, at y: CGFloat, _ pos: String, _ tag: String) {
        guard let (_, v, _) = vNow, let i = vRowItem(title) else { say("VERIFY no row \(title)"); return }
        c.code.spec.canvas.setOffset(v.items[i].rect.minY - y)
        let rect = v.items[i].rect, before = rect.minY - v.offsetY
        vClick(vCanvasPoint(NSPoint(x: rect.midX, y: rect.minY + 6)))
        say("VERIFY \(pos): before=\(Int(before.rounded())) after=\(Int((v.items[i].rect.minY - v.offsetY).rounded()))")
        vState(tag); vDump(tag)
    }

    /// 03 10.2 VPART 4 (09 V2-29): double clicks on the method's rows (6.8 5); each scene that opens a spec line comes back
    func vPartDoubleClicks(_ done: @escaping () -> Void) {
        let method = cfg.str("VERIFY.method")
        // the row's point 6 pt below its top in the middle, the row's top scrolled to 200 below the canvas's top
        func at(_ title: String) -> NSPoint? {
            guard let (_, v, _) = vNow, let i = vRowItem(title) else { say("VERIFY no row \(title)"); return nil }
            c.code.spec.canvas.setOffset(v.items[i].rect.minY - 200)
            let r = v.items[i].rect
            return vCanvasPoint(NSPoint(x: r.midX, y: r.minY + 6))
        }
        let back = { (then: @escaping () -> Void) in self.key("["); self.vWait({ self.vNow?.2.isPart == true && self.vLoaded() }, then) }
        let now = { ProcessInfo.processInfo.systemUptime }, gap = NSEvent.doubleClickInterval
        // (a) row 5 pressed, then a second click at the same point: row 5's spec line
        var t = now()
        if let q = at("5") { vClick(q, at: t); vClick(q, count: 2, at: t + 0.1) }
        vState("VPART-dbl")
        back {
            // (b) a first click where nothing is, then the second: nothing changes
            let cv = self.c.code.spec.canvas
            t = now()
            if let q = stride(from: CGFloat(100), to: cv.bounds.height - 20, by: 10).lazy.map({ NSPoint(x: 2, y: $0) }).first(where: { cv.hit($0) == nil }) {
                self.vState("VPART-dblnone0"); self.vClick(q, at: t); self.vClick(q, count: 2, at: t + 0.1); self.vState("VPART-dblnone")
            } else { say("VERIFY no empty point") }
            // (c) row 2 pressed, then the second click on row 5 later than the double-click interval: row 5's spec line
            t = now()
            if let q2 = at("2") { self.vClick(q2, at: t) }
            if let q5 = at("5") { self.vClick(q5, count: 2, at: t + gap + 0.2) }
            self.vState("VPART-dbltime")
            back {
                // (e) row 5 pressed, then the second click on row 2's point 0.1 later: row 5's spec line (not hit-tested again)
                t = now()
                if let q5 = at("5") { self.vClick(q5, at: t) }
                if let q2 = at("2") { self.vClick(q2, count: 2, at: t + 0.1) }
                self.vState("VPART-dblhit")
                back {
                    // (f) row 5 held down longer than the interval, then the second click on row 2's point 0.1 after the
                    // release: row 5's spec line (the interval counts from the release)
                    t = now()
                    if let q5 = at("5") { self.vClick(q5, at: t); self.vRelease(q5, at: t + gap + 0.3) }
                    if let q2 = at("2") { self.vClick(q2, count: 2, at: t + gap + 0.4) }
                    self.vState("VPART-dbllong")
                    back {
                        // (d) row 2 pressed, to the board and back, then only the second click on row 5, 0.1 later: row 5's spec line
                        t = now()
                        if let q2 = at("2") { self.vClick(q2, at: t) }
                        self.key("g")
                        self.vWait({ self.vNow?.2.isBoard == true && self.vLoaded() }) {
                            self.vOpenPart(method) {
                                if let q5 = at("5") { self.vClick(q5, count: 2, at: t + 0.1) }
                                self.vState("VPART-dblpage")
                                back {
                                    // (g) a double click on the first open heading with a fold: the page stays, the heading
                                    // closes once; a click later than the interval opens it again
                                    guard let (_, v, _) = self.vNow, let i = v.items.indices.first(where: {
                                        v.items[$0].kind == "section" && v.items[$0].toggles >= 0 && v.items[$0].rect != .zero && !v.folded.contains(v.items[$0].toggles) })
                                    else { say("VERIFY no open heading"); done(); return }
                                    self.c.code.spec.canvas.setOffset(v.items[i].rect.minY - 200)
                                    let r = v.items[i].rect
                                    let q = self.vCanvasPoint(NSPoint(x: r.midX, y: r.minY + 6))
                                    self.vDump("VPART-dblhead0"); self.vState("VPART-dblhead0")
                                    t = now()
                                    self.vClick(q, at: t); self.vClick(q, count: 2, at: t + 0.1)
                                    self.vDump("VPART-dblhead"); self.vState("VPART-dblhead")
                                    self.vClick(q, at: t + gap + 1)
                                    done()
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    func vPartStills(_ done: @escaping () -> Void) {
        vBegin()
        let short = ProcessInfo.processInfo.environment["V_SHORT"] != nil
        let method = cfg.str("VERIFY.method"), row = cfg.str("VERIFY.row")
        vOpenBoard(cfg.str("VERIFY.spec")) {
            self.vOpenPart(method) {
                self.vDump("VPART-1")
                self.vState("VPART-1-method")
                self.shot("VPART-1-method") {
                    // 10.2: a head whose description is cut: the pointer over its drawn more line, then a click there
                    if let (_, v, vp) = self.vNow, vp.headDump?.more == true {
                        if let m = v.prims.first(where: { $0.k == .text && $0.a?.string == VText.showMore }) {
                            let q = self.vCanvasPoint(NSPoint(x: m.r.midX, y: m.r.midY))   // the point from the drawn text, as T13 takes its mark
                            say("VERIFY VPART-more-hand: hand=\(self.c.code.spec.canvas.verifyPressable(at: q) ? 1 : 0)")
                            self.vClick(q)                 // the same click as T13
                            self.vState("VPART-more")
                            // the opened text is the head's whole text (the head item's detail, as w shows it)
                            let head = v.items.first(where: { $0.kind == "parthead" })?.detail?.string
                            let same = head != nil && self.c.overlay?.bodyText?.string == head
                            say("VERIFY VPART-more-peek: title='\(self.c.overlay?.titleText ?? "-")' body=\(same ? 1 : 0)")
                            self.c.closeOverlay()
                        } else { say("VERIFY VPART-more-hand: hand=-") }
                    }
                    if short {
                        let env = ProcessInfo.processInfo.environment
                        // V_WINDOW="900x560": the window's content at that size first (09 V2-29)
                        if let wh = env["V_WINDOW"]?.split(separator: "x").compactMap({ Double($0) }), wh.count == 2 { self.vResize(CGFloat(wh[0]), CGFloat(wh[1])) }
                        // V_ROWS="1,2,3": select those rows one by one, dump each and print its state (09 V2-23, V2-29)
                        for t in (env["V_ROWS"] ?? "").split(separator: ",").map(String.init) where !t.isEmpty {
                            self.vSelectRow(t); self.vDump("VPART-row-" + t); self.vState("VPART-row-" + t)
                        }
                        // V_FOLD=1: the first fold line (a table's "N more" line) 200 below the top: a click, then a second click (09 V2-29)
                        if env["V_FOLD"] != nil, let (_, v, _) = self.vNow, let i = v.items.indices.first(where: { v.items[$0].kind == "fold" && v.items[$0].rect != .zero }) {
                            self.c.code.spec.canvas.setOffset(v.items[i].rect.minY - 200)
                            let r = v.items[i].rect
                            let q = self.vCanvasPoint(NSPoint(x: r.midX, y: r.minY + 6))
                            let t = ProcessInfo.processInfo.systemUptime
                            self.vClick(q, at: t); self.vDump("VPART-fold1"); self.vState("VPART-fold1")
                            self.vClick(q, count: 2, at: t + 0.1); self.vDump("VPART-fold2"); self.vState("VPART-fold2")
                        }
                        done(); return
                    }
                    let steps: [(String?, () -> Void)] = [
                        ("VPART-2-row", {
                            self.vSelectRow("1"); self.vDump("T7-row1")
                            self.vSelectRow("4"); self.vDump("T7-row4")
                            // 03 6.8 4: a click keeps the pressed row where it was, then shows its result.
                            // (a) no scroll: row 4 selected, so row 4's result above row 5 goes away and row 5 must not go up with it
                            self.vClickRow("5", at: 200, "VPART-clickpos", "VPART-click")
                            // (b) a scroll: a low window, so the result runs off the bottom even after row 5's result goes
                            self.vResize(1440, 640)
                            self.vClickRow("6", at: self.c.code.spec.canvas.bounds.height - 80, "VPART-clickpos2", "VPART-click2")
                            self.vResize(1440, 900)
                            if let (_, v, _) = self.vNow, let i = self.c.code.spec.order.first(where: { v.items[$0].kind == "vmutant" }) {
                                self.c.code.spec.select(i); self.vDump("T7-mutant")
                                // Home onto the head (no result): the row's result goes, and the next row comes back up under the row
                                self.key("", code: 115)
                                self.vDump("T7-home")
                                let t = v.blocks.lazy.compactMap { b -> DTable? in
                                    if case .table(let t) = b.0, t.rows.contains(where: { $0.item == i }) { return t }; return nil }.first
                                let next = t.flatMap { t in t.rows.firstIndex(where: { $0.item == i }).flatMap { k in k + 1 < t.rows.count ? v.items[t.rows[k + 1].item].rect.minY : nil } }
                                say("VERIFY T7-homepos: top=\(Int(v.items[i].rect.minY.rounded())) next=\(next.map { String(Int($0.rounded())) } ?? "-")")
                            }
                            self.vSelectRow(row)
                        }),
                        ("VPART-3-excluded", { self.vSelectRow(self.cfg.str("VERIFY.excludedRow")); self.vDump("VPART-3") })]
                    self.vSteps(steps) { self.vPartDoubleClicks {
                        let screenName = self.vNow?.2.screen?.parts.first { $0.kind == .screen }?.name ?? ""
                        let parts: [(String, String)] = [("VPART-4-helper", self.cfg.str("VERIFY.helper")), ("VPART-5-no-tests", self.cfg.str("VERIFY.noTests")),
                                                         ("VPART-6-pass-through", self.cfg.str("VERIFY.passThrough")), ("VPART-7-api", self.cfg.str("VERIFY.api")),
                                                         ("VPART-8-screen", screenName), ("VPART-9-app-wide", self.cfg.str("VERIFY.appWide"))]
                        var k = 0
                        func next() {
                            guard k < parts.count else {
                                // VPART-10: the first method with rows on the screen without records
                                self.vOpenBoard(self.cfg.str("VERIFY.noRecord")) {
                                    let first = self.vNow?.2.screen?.parts.first { $0.kind == .method && !$0.rows.isEmpty }?.name ?? ""
                                    self.vOpenPart(first) { self.vState("VPART-10-no-record"); self.shot("VPART-10-no-record", done) }
                                }
                                return
                            }
                            let (shotName, name) = parts[k]; k += 1
                            // back to the board, then into the part
                            self.key("g")
                            self.vWait({ self.vNow?.2.isBoard == true && self.vLoaded() }) {
                                self.vOpenPart(name) {
                                    let tag = String(shotName.prefix(7))
                                    self.vDump(tag); self.vState(tag)
                                    // the head selected first: the first item that has a result under it (03 6.8 1)
                                    if let (_, v, _) = self.vNow, let s = v.sel, v.items[s].kind == "parthead",
                                       let i = self.c.code.spec.order.first(where: { ["vrow", "vunspec", "vnoise", "vmutant", "vcaller"].contains(v.items[$0].kind) }) {
                                        self.c.code.spec.select(i); self.vDump(tag + "c"); self.vState(tag + "c")
                                    }
                                    self.vState(shotName)
                                    self.shot(shotName, next)
                                }
                            }
                        }
                        next()
                    } }
                }
            }
        }
    }
}

/// 6.3: a note in the table is cut at 600 characters (w shows all of it)
func vNote600(_ s: String) -> String { s.count > 600 ? String(s.prefix(599)) + "…" : s }
/// 03 4.2: person-written text on the part detail, with the spec view's Markdown; the dump calls the same function
func vNoteCell(_ n: String) -> NSAttributedString { mdAttr(vNote600(n), color: Pal.vInk2) }  // a note-only row's condition (6.3)
func vPanelNote(_ n: String) -> NSAttributedString { mdAttr(n, color: Pal.vInk2) }          // the panel's notes (6.6 1)
func vReasonText(_ s: String) -> NSAttributedString { mdAttr(s) }                             // excluded.reason (6.3, 6.4, 6.6 7)
func vDumpText(_ s: String) -> String { String(jsonString(s).dropFirst().dropLast()) }      // one dump line: \, ", line ends escaped
