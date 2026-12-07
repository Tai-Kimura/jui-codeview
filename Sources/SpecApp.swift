import AppKit

// The spec view in the app: which view a spec opens in, the one switch (m), Enter, b, w, and the SPEC / SPEC1
// scenarios (stills and measurement of the spec view against the raw JSON).

/// specs last read as raw JSON reopen as raw JSON (the view a spec was last read in is the one it opens in), for each
/// project: the keys are specRawKey's
nonisolated(unsafe) var specPreferRaw = Set<String>()
func specRawKey(_ projectId: String?, _ rel: String) -> String { (projectId ?? "") + "\u{0}" + rel }
/// the item and scroll a spec view had when it switched to the raw JSON: switching back at the same line gives the
/// same item (a box of the overview and a row of the document can share a JSON line)
nonisolated(unsafe) var specLastSel: [String: (line: Int, item: Int, offset: CGFloat)] = [:]   // keyed by specRawKey (6h)

extension MainController {
    /// open a spec in the spec view; false when it cannot be read as one (the raw JSON opens instead)
    @discardableResult func openSpecVisual(_ p: Project, _ rel: String, fileLine: Int?, frac: CGFloat? = nil) -> Bool {
        let doc: CodeDoc
        if let existing = code.docs.first(where: { $0.rel == rel && !$0.isDiff && $0.visual != nil && $0.view == .file && $0.projectId == p.id }) { doc = existing } else {
            let t0 = Date()
            guard let v = buildSpecVisual(p, rel: rel) else { return false }
            doc = CodeDoc(rel: rel)
            doc.projectId = p.id
            doc.visual = v
            doc.tag = "手書き"
            let b = DocBuilder(); b.add("", file: 0, kind: LK.msg); b.finish(into: doc)
            doc.special = [false]
            // the rail's outline: the page's sections (Enter selects them on the page)
            doc.decls = v.items.filter { $0.kind == "section" }.map { Decl(line: $0.line, label: $0.title, depth: 0) }
            if opts.scenario != nil { say("SPECVIEW built \((rel as NSString).lastPathComponent) items=\(v.items.count) in \(Int(Date().timeIntervalSince(t0) * 1000)) ms") }
        }
        if let (app, s) = p.screen(for: rel) { chain = chainFor(app, s) }
        code.show(doc)
        if let fl = fileLine {
            if let last = specLastSel[specRawKey(p.id, rel)], last.line == fl, let v = doc.visual, last.item < v.items.count, v.items[last.item].rect != .zero {
                v.offsetY = last.offset
                code.spec.select(last.item, reveal: false)
                code.spec.select(last.item)
            } else { code.spec.select(line: fl, frac: frac) }
        }
        updateStatus()
        return true
    }

    func rememberSpecPlace(_ v: SpecVisual, _ projectId: String?) {
        if let s = v.sel { specLastSel[specRawKey(projectId, v.rel)] = (v.items[s].line, s, v.offsetY) }
    }

    /// m: the spec view ↔ the raw JSON, at the same item and the same height on screen
    func toggleSpecView() {
        if let d = code.current, otherProjectTab(d) { refuseForeign(); return }      // 12 2.1: another project's tab
        guard let d = code.current, !d.isDiff, d.view == .file, isSpecFile(d.rel), let p = current else { appBeep(); return }
        if let v = d.visual {
            let line = v.selectedLine, frac = code.spec.selFrac
            rememberSpecPlace(v, p.id)
            specPreferRaw.insert(specRawKey(p.id, d.rel))
            openRawSpec(d.rel, line: line, frac: frac)
        } else {
            let fl = max(1, caretFileLine())
            var frac: CGFloat = 0.3
            let vis = code.text.visibleRect
            if let f = code.text.lineFrames(in: vis).first(where: { $0.0 == code.text.caretLine }), vis.height > 0 { frac = max(0.05, min(0.9, (f.1 - vis.minY) / vis.height)) }
            specPreferRaw.remove(specRawKey(p.id, d.rel))
            if !openSpecVisual(p, d.rel, fileLine: fl, frac: frac) { appBeep() }
        }
    }

    func openRawSpec(_ rel: String, line: Int, frac: CGFloat) {
        openFile(rel, fileLine: line, record: false, raw: true)
        if let nd = code.current, nd.visual == nil { code.goTo(displayLine: nd.displayLine(forFileLine: line), frac: frac) }
    }

    /// Enter on an item: its raw JSON (a layout node: its line in the layout file)
    func specEnter(_ it: SItem) {
        guard let d = code.current else { return }
        if otherProjectTab(d) { refuseForeign(); return }                            // 12 2.1: another project's tab
        recordPage(PagePos(rel: d.rel, view: .file, line: it.line, anchor: nil, projectId: d.projectId ?? current?.id))
        if let (rel, line) = it.enter { openFile(rel, fileLine: line, record: false); return }
        if let v = d.visual { rememberSpecPlace(v, current?.id) }
        specPreferRaw.insert(specRawKey(current?.id, d.rel))
        openRawSpec(d.rel, line: it.line, frac: code.spec.selFrac)
    }

    var specChain: Chain? {
        guard let d = code.current, let p = current else { return chain }
        return p.screen(for: d.rel).map { chainFor($0.0, $0.1) } ?? chain
    }

    /// to another item of the page on screen (a schema, a tag), back to here with [. A schema named: that schema's own
    /// item, its folded section opened, even when its line holds other items too (later-d D2); else the line's item
    func specGoLocal(_ line: Int, schema: String? = nil) {
        guard let v = code.current?.visual else { return }
        recordPage(PagePos(rel: v.rel, view: .file, line: v.selectedLine, anchor: nil, projectId: code.current?.projectId ?? current?.id))
        rememberSpecPlace(v, code.current?.projectId ?? current?.id)     // [ comes back to this item, not the line's first (later-d D2)
        if let s = schema, let i = v.schemaItem(s, line: line) { code.spec.select(item: i) } else { code.spec.select(line: line) }
    }

    /// the app of the spec on screen (its api folder: where the API boxes jump)
    var specApp: JApp? { specChain?.app ?? current?.app(for: code.current?.rel ?? "") }
    /// the endpoint the selected item stands for
    func specApi() -> (String, String)? {
        guard let v = code.current?.visual, let s = v.sel, case .api(let m, let path)? = v.items[s].target else { return nil }
        return (m, path)
    }

    /// the binding name the selected item stands for (status hint and b, as for @{name} in a layout)
    func specBinding() -> String? {
        guard let v = code.current?.visual, let s = v.sel, case .binding(let n)? = v.items[s].target else { return nil }
        return n
    }
    /// the hint for a target that is not a binding
    func specStaticHint() -> String? {
        guard let v = code.current?.visual, let s = v.sel else { return nil }
        switch v.items[s].target {
        case .file(let rel, let line)?: return KeyHints.bind("\((rel as NSString).lastPathComponent)\(line > 0 ? ":\(line)" : "")") ?? ""
        case .symbol(let n)?: return KeyHints.bind("\(n) の宣言") ?? ""
        case .api?: return nil            // resolved in the background (resolveHint)
        case .local(let what, _)?: return KeyHints.bind(what) ?? ""
        case .binding?: return nil
        case nil: return ""
        }
    }

    /// b on an item: the binding jump (VM), the declaration of a UseCase / Repository, a file or another screen
    func specJump(_ i: Int? = nil) {
        if let d = code.current, case .review = d.view { reviewJump(); return }        // 04 8.7
        guard let v = code.current?.visual, let s = i ?? v.sel, let p = current else { return }
        switch v.items[s].target {
        case .binding(let name)?: openHits(p.bindingHits(name, chain: specChain), title: "\(name) の行き先")
        case .symbol(let name)?: openHits(symbolHits(p, name), title: "\(name) の宣言")
        case .api(let m, let path)?: openHits(p.apiHits(m, path, app: specApp), title: "\(m) \(path) の定義")
        case .local(let what, let line)?: specGoLocal(line, schema: what.hasPrefix(OpenAPIDocBuilder.schemaWord) ? String(what.dropFirst(OpenAPIDocBuilder.schemaWord.count)) : nil)
        case .file(let rel, let line)?: openFile(rel, fileLine: line > 0 ? line : nil)
        case nil: appBeep()
        }
    }

    func symbolHits(_ p: Project, _ name: String) -> [Hit] {
        let esc = NSRegularExpression.escapedPattern(for: name)
        let dir = specChain?.app.dir ?? p.app(for: code.current?.rel ?? "")?.dir ?? ""
        let spec = codeExts.map { (dir.isEmpty ? "" : dir + "/") + "*." + $0 }
        let out = git(["grep", "-n", "-I", "-E", "--recurse-submodules", "-e", "(class|struct|protocol|interface|object|enum|type|function)[[:space:]]+\(esc)([^A-Za-z0-9_]|$)", "--"] + spec, in: p.top, maxLines: 200)
        var hits: [Hit] = []
        for l in String(decoding: out, as: UTF8.self).split(separator: "\n") {
            let parts = l.split(separator: ":", maxSplits: 2)
            guard parts.count == 3, let n = Int(parts[1]), !p.isGenerated(String(parts[0])) else { continue }
            hits.append(Hit(rel: String(parts[0]), line: n, text: parts[2].trimmingCharacters(in: .whitespaces)))
            if hits.count >= 30 { break }
        }
        return hits
    }

    /// open the first hit; more than one: the chooser at the bottom (as the binding jump does)
    func openHits(_ hits: [Hit], title: String) {
        guard let first = hits.first else { appBeep(); return }
        openFile(first.rel, fileLine: first.line); specSelectHit(first)
        guard hits.count > 1 else { return }
        let o = Overlay(kind: "bind", title: "\(title) — \(hits.count) 件", withInput: false, hintText: KeyHints.bindList)
        o.setItems(hits.map { h in
            let ext = (h.rel as NSString).pathExtension
            let plat = ext == "swift" ? "iOS" : (ext == "kt" ? "Android" : (webScriptExts.contains(ext) ? "web" : ""))
            return OverlayItem(title: line([(plat.padding(toLength: 9, withPad: " ", startingAt: 0), Pal.comment, Fonts.uiMono), ("\((h.rel as NSString).lastPathComponent):\(h.line)", Pal.fg, Fonts.uiMono), ("   " + h.text, Pal.decl, Fonts.uiMono)], mid: 1)) { [weak self] in
                self?.closeOverlay(); self?.openFile(h.rel, fileLine: h.line); self?.specSelectHit(h)
            }
        })
        present(o)
        o.frame = bottomListFrame(o, rows: hits.count)
    }

    /// a hit opened on a spec page: the item of its line whose title is the hit's text (an OpenAPI operation, "POST
    /// /members"), when the line holds other items too (a tag's row on the same line: later-d D2); else the line's item stays
    func specSelectHit(_ h: Hit) {
        guard let v = code.current?.visual, v.rel == h.rel,
              let i = v.items.firstIndex(where: { $0.line == h.line && $0.title == h.text }), v.sel != i else { return }
        code.spec.select(item: i)
    }

    /// w on an item: its whole text
    func peekSpecItem(_ i: Int? = nil) {
        guard let v = code.current?.visual, let s = i ?? v.verify?.panelShown() ?? v.sel else { if code.current?.visual?.verify != nil { appBeep() }; return }   // 11 5h.5
        let it = v.items[s]
        let isReview: Bool = { if let d = code.current, case .review = d.view { return true }; return false }()
        let title = isReview ? reviewPeekTitle(it) : (v.verify != nil ? verifyPeekTitle(it) : "\(it.kind) · \(oneLine(it.title, max: 60))（JSON 行 \(it.line)）")
        let o = Overlay(kind: "peek", title: title, withInput: false, hintText: KeyHints.closeOnly)
        let body = NSMutableAttributedString(string: "")
        if let d = it.detail { body.append(d) } else { body.append(sa(it.title)) }
        o.bodyText = body
        present(o)
        let need = body.boundingRect(with: NSSize(width: o.frame.width - 32, height: 10000), options: [.usesLineFragmentOrigin, .usesFontLeading]).height + 80
        o.frame.size.height = min(root.bounds.height - 80, max(160, need))
    }
}

// MARK: - scenarios: SPEC (stills on three specs, the overview and the document, with the raw JSON of the same spot
// and back) and SPEC1 (one file in one view, measured)

extension Scenario {
    func specOpen(_ rel: String, line: Int?) {
        c.closeOverlay()
        let screen = c.current?.screen(for: rel) != nil
        if c.mode != (screen ? .screens : .tree) { c.setMode(screen ? .screens : .tree) }
        c.openFile(rel, fileLine: line)
        c.setFocus(.code)
        c.updateCrumb()
    }
    /// select the box of the overview for a JSON line (the document's row of the same line is the default)
    func specSelectBox(_ line: Int) {
        guard let v = c.code.current?.visual else { return }
        var best: Int?
        for (i, it) in v.items.enumerated() where it.boxed && it.rect != .zero && it.line <= line {
            if best == nil || it.line > v.items[best!].line { best = i }
        }
        if let b = best { c.code.spec.select(b) } else { c.code.spec.select(line: line) }   // a page without a figure: its row
    }
    func specState(_ tag: String) {
        let d = c.code.current
        let v = d?.visual
        let sel = v?.sel.map { v!.items[$0] }
        say("SPEC \(tag): view=\(v != nil ? "view" : "raw") file=\((d?.rel as NSString?)?.lastPathComponent ?? "-") line=\(c.caretFileLine()) sel=\(sel.map { "\($0.kind)\($0.boxed ? "[box]" : "") '\(oneLine($0.title, max: 40))'" } ?? "-") height=\(Int(v?.height ?? 0)) offset=\(Int(v?.offsetY ?? 0)) pane=\(c.code.spec.inspector.isHidden ? 0 : Int(c.code.spec.inspector.frame.height))\(c.code.spec.inspAuto ? "auto" : "fixed") selVisible=\(v?.sel.map { v!.items[$0].rect.maxY <= v!.offsetY + c.code.spec.canvas.bounds.height } ?? false)")
    }

    func specStills(_ done: @escaping () -> Void) {
        let mid = cfg.str("SPEC.mid"), large = cfg.str("SPEC.large"), comp = cfg.str("SPEC.component")
        let midLine = cfg.int("SPEC.midLine")
        // the overview of the mid spec, an action selected: its path through the flow lit
        specOpen(mid, line: nil)
        specSelectBox(midLine)
        specState("mid overview")
        shot("SPEC-1-mid-overview") {
            self.key("m"); self.specState("mid m→raw")
            self.shot("SPEC-2-mid-raw") {
                self.key("m"); self.specState("mid m→back")
                self.shot("SPEC-3-mid-back") {
                    // the document below: the same action as a row
                    self.c.code.goTo(fileLine: midLine)
                    self.specState("mid row")
                    self.shot("SPEC-4-mid-row") {
                        self.specOpen(large, line: nil)
                        self.specSelectBox(self.cfg.int("SPEC.large2Line"))
                        self.specState("large overview")
                        self.shot("SPEC-5-large-overview") {
                            self.specSelectBox(self.cfg.int("SPEC.large3Line"))
                            self.specState("large transitions")
                            self.shot("SPEC-6-large-transitions") {
                                self.c.code.goTo(fileLine: self.cfg.int("SPEC.largeLine"))
                                self.specState("large structure")
                                self.shot("SPEC-7-large-structure") {
                                    self.key("m"); self.specState("large m→raw")
                                    self.shot("SPEC-8-large-raw") {
                                        self.specOpen(comp, line: nil)
                                        self.specSelectBox(self.cfg.int("SPEC.componentLine"))
                                        self.specState("component")
                                        self.shot("SPEC-9-component") {
                                            self.key("m"); self.specState("component m→raw")
                                            self.shot("SPEC-10-component-raw") { self.specKeys(); done() }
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

    /// the keys on the spec view, through the window as a real key press goes (logged, no stills)
    func specKeys() {
        let mid = cfg.str("SPEC.mid")
        specOpen(mid, line: cfg.int("SPEC.midLine"))
        specState("keys start")
        key("j"); specState("j")
        key("k"); specState("k")
        specSelectBox(cfg.int("SPEC.midLine")); specState("box")
        key("", code: 124); specState("→")
        key("", code: 123); specState("←")
        key("/"); c.overlay?.onSubmitText?("onSignIn"); specState("/ find")
        key("n"); specState("n")
        c.code.goTo(fileLine: cfg.int("SPEC.midLine"))
        key("\r", code: 36); specState("Enter (raw JSON)")
        key("m"); specState("m (back)")
        key("j"); specState("j after m back (the page has the keys)")
        key("k")
        key("b"); specState("b (target)")
        key("["); specState("[ (back)")
        key(" ", code: 49); specState("Space")
        key("w"); say("SPEC w: overlay=\(c.overlay?.kind ?? "-")"); key("\u{1b}", code: 53)
    }

    /// one file in one view (SPEC1_FILE: mid / large / component; SPEC1_RAW=1: the raw JSON), then idle for measuring
    func specOne(_ done: @escaping () -> Void) {
        let env = ProcessInfo.processInfo.environment
        let which = env["SPEC1_FILE"] ?? "mid"
        let rel = cfg.str("SPEC." + which)
        if env["SPEC1_RAW"] != nil { specPreferRaw.insert(specRawKey(c.current?.id, rel)) }
        specOpen(rel, line: nil)
        if let id = env["SPEC1_ATTR"] { specSelectNode(id); attrState("one") }
        else if env["SPEC1_RAW"] == nil { specSelectBox(cfg.int("SPEC." + which + (which == "large" ? "2Line" : "Line"))) }
        else { c.code.goTo(fileLine: cfg.int("SPEC." + which + (which == "large" ? "2Line" : "Line"))) }
        specState("one \(which)")
        shot("SPEC1") { done() }      // named by the run's suffix ("-mid-view")
    }
}

// MARK: - scenario: ATTR (the attributes beside the page for a few layout components, the borders dragged)

extension Scenario {
    /// select a structure row by its layout node's id (its fold opened when it is folded away)
    func specSelectNode(_ id: String) {
        guard let v = c.code.current?.visual, let i = v.items.indices.first(where: { v.items[$0].node?.id == id }) else { say("ATTR no row for \(id)"); return }
        if v.items[i].rect == .zero { v.folded.removeAll(); v.layout(width: c.code.spec.canvas.bounds.width) }
        c.code.spec.select(i, frac: 0.3)
    }
    func attrState(_ tag: String) {
        let h = c.code.spec
        let v = h.v
        let sel = v?.sel.map { v!.items[$0] }
        say("ATTR \(tag): sel=\(sel.map { "\($0.kind) '\(oneLine($0.title, max: 40))' node=\($0.node?.id ?? "-")" } ?? "-") side=\(h.side.isHidden ? 0 : Int(h.side.frame.width)) insp=\(h.inspector.isHidden ? 0 : Int(h.inspector.frame.height)) canvas=\(Int(h.canvas.frame.width))x\(Int(h.canvas.frame.height)) focus=\(c.window.firstResponder === h.canvas ? "page" : "other") page=\(Int(v?.laidWidth ?? 0))w \(Int(v?.height ?? 0))h off=\(Int(v?.offsetY ?? 0)) prims=\(v?.prims.count ?? 0) selRect=\(sel.map { "\(Int($0.rect.minX)),\(Int($0.rect.minY)) \(Int($0.rect.width))x\(Int($0.rect.height))" } ?? "-")")
    }
    /// a border dragged by the mouse through the window, as a real drag goes
    func dragBorder(_ d: SpecDivider, by delta: CGFloat) {
        let host = c.code.spec
        let start = NSPoint(x: d.frame.midX, y: d.frame.midY)
        func post(_ t: NSEvent.EventType, _ p: NSPoint) {
            let wp = host.convert(p, to: nil)
            if let e = NSEvent.mouseEvent(with: t, location: wp, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: c.window.windowNumber,
                                          context: nil, eventNumber: 0, clickCount: 1, pressure: t == .leftMouseUp ? 0 : 1) { c.window.postEvent(e, atStart: false) }
        }
        for i in 1...6 {
            let k = CGFloat(i) / 6
            post(.leftMouseDragged, d.vertical ? NSPoint(x: start.x + delta * k, y: start.y) : NSPoint(x: start.x, y: start.y + delta * k))
        }
        post(.leftMouseUp, d.vertical ? NSPoint(x: start.x + delta, y: start.y) : NSPoint(x: start.x, y: start.y + delta))
        // the window of a scenario is never shown, and a window that is not shown does not hand out a press: the press
        // goes to the view the window's hit test finds (logged), the drag and the release come through the event queue
        let wp = host.convert(start, to: nil)
        let hit = c.window.contentView?.superview?.hitTest(wp)
        say("ATTR drag at \(wp) hits \(hit.map { String(describing: type(of: $0)) } ?? "nothing")")
        if let e = NSEvent.mouseEvent(with: .leftMouseDown, location: wp, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: c.window.windowNumber,
                                      context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { hit?.mouseDown(with: e) }
    }

    func attrStills(_ done: @escaping () -> Void) {
        let spec = cfg.str("ATTR.spec", cfg.str("SPEC.mid"))
        let ids = cfg.list("ATTR.ids")
        specOpen(spec, line: nil)
        var steps: [(String, () -> Void)] = []
        for (i, id) in ids.enumerated() {
            steps.append(("ATTR-\(i + 1)-\(id)", { self.specSelectNode(id); self.attrState(id) }))
        }
        // the attributes' border dragged 160 pt to the left (wider), then the details' border 150 pt up on a box of the figure
        steps.append(("ATTR-\(ids.count + 1)-wider", {
            if let first = ids.first { self.specSelectNode(first) }
            let before = self.c.code.spec.side.frame.width
            self.dragBorder(self.c.code.spec.sideDiv, by: -160)
            self.attrState("dragged the side border (was \(Int(before)))")
        }))
        steps.append(("ATTR-\(ids.count + 2)-details", {
            self.c.code.spec.edge(false)
            self.specSelectBox(self.cfg.int("SPEC.midLine"))
            let before = self.c.code.spec.inspector.frame.height
            self.attrState("box before the drag")
            self.dragBorder(self.c.code.spec.inspDiv, by: -150)
            self.attrState("dragged the details' border (was \(Int(before)))")
        }))
        // nodes of other specs: { "spec": …, "id": … } (a collection's cells, an included layout)
        for (i, m) in ((cfg.value("ATTR.more") as? [[String: Any]]) ?? []).enumerated() {
            guard let s = m["spec"] as? String, let id = m["id"] as? String else { continue }
            steps.append(("ATTR-more-\(i + 1)-\(id)", { self.specOpen(s, line: nil); self.specSelectNode(id); self.attrState("more " + id) }))
        }
        func run(_ i: Int) {
            guard i < steps.count else { specOpen(spec, line: nil); attrKeys(); done(); return }
            steps[i].1()
            shot(steps[i].0) { run(i + 1) }
        }
        run(0)
    }

    /// ⌘-click on the link `name` (a schema name in a type) in the pane's text or on the page, as a mouse does
    func cmdClickLink(_ name: String, inPane: Bool) -> Bool {
        let h = c.code.spec
        guard let v = h.v else { return false }
        let win = c.window
        func rect(_ a: NSAttributedString, _ w: CGFloat) -> NSRect? {
            let s = a.string as NSString
            var from = 0
            while from < s.length {
                let r = s.range(of: name, range: NSRange(location: from, length: s.length - from))
                guard r.location != NSNotFound else { return nil }
                var er = NSRange()
                if a.attribute(specLinkKey, at: r.location, effectiveRange: &er) != nil, er == r {   // the whole link, not part of a longer name
                    let ts = NSTextStorage(attributedString: a), lm = NSLayoutManager()
                    let tc = NSTextContainer(size: NSSize(width: max(8, w), height: 1e6)); tc.lineFragmentPadding = 0
                    lm.addTextContainer(tc); ts.addLayoutManager(lm); lm.ensureLayout(for: tc)
                    return lm.boundingRect(forGlyphRange: lm.glyphRange(forCharacterRange: r, actualCharacterRange: nil), in: tc)
                }
                from = r.location + r.length
            }
            return nil
        }
        func click(_ view: NSView, _ p: NSPoint) {
            let wp = view.convert(p, to: nil)
            if let e = NSEvent.mouseEvent(with: .leftMouseDown, location: wp, modifierFlags: keymap.pointerFlags(.pointerJump), timestamp: 0, windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { view.mouseDown(with: e) }
        }
        if inPane {
            guard let s = v.sel, let d = v.items[s].detail, let r = rect(d, h.inspector.bounds.width - 32) else { return false }
            click(h.inspector, NSPoint(x: r.midX + 16, y: r.midY + 34 - h.inspector.offset)); return true
        }
        for p in v.prims where p.k == .text && p.r.minY >= v.offsetY && p.r.maxY <= v.offsetY + h.canvas.bounds.height {
            guard let a = p.a, let r = rect(a, p.r.width) else { continue }
            click(h.canvas, NSPoint(x: p.r.minX + r.midX, y: p.r.minY + r.midY - v.offsetY)); return true
        }
        return false
    }

    /// API boxes of the "API" block's spec (its JSON lines): the hint, then b into the OpenAPI file, a still of each
    func apiStills(_ done: @escaping () -> Void) {
        let spec = cfg.str("API.spec", cfg.str("SPEC.mid"))
        let lines = (cfg.value("API.lines") as? [Any] ?? []).compactMap { ($0 as? Int) ?? Int("\($0)") }
        func run(_ i: Int) {
            guard i < lines.count else { specOpen(spec, line: nil); done(); return }
            specOpen(spec, line: nil)
            specSelectBox(lines[i])
            specState("api \(lines[i])")
            after(0.6) {
                say("API hint=\(self.c.bindingHint ?? "-")")
                self.c.bindingJump()
                say("API at=\(self.c.code.current?.rel ?? "-"):\(self.c.caretFileLine()) chooser=\(self.c.overlay?.items.count ?? 0)")
                self.specState("api landed")
                // "follow": b again that many times from where it landed (an OpenAPI page: operation -> schema -> …)
                let follow = self.cfg.int("API.follow")
                // "cmdPane" / "cmdPage": ⌘-click on that schema name in the pane, then (back) on the page
                func clicks(_ then: @escaping () -> Void) {
                    let pane = self.cfg.str("API.cmdPane"), page = self.cfg.str("API.cmdPage")
                    guard !pane.isEmpty || !page.isEmpty else { then(); return }
                    let landed = self.c.code.current?.visual?.selectedLine ?? 0
                    let ok1 = !pane.isEmpty && self.cmdClickLink(pane, inPane: true)
                    self.specState("api ⌘ pane \(pane) clicked=\(ok1)")
                    self.shot("API-\(i + 1)-cmd-pane") {
                        self.c.goBack()
                        self.specState("api back (was \(landed))")
                        let ok2 = !page.isEmpty && self.cmdClickLink(page, inPane: false)
                        self.specState("api ⌘ page \(page) clicked=\(ok2)")
                        self.shot("API-\(i + 1)-cmd-page") { self.c.goBack(); then() }
                    }
                }
                func more(_ k: Int) {
                    guard k < follow else { self.c.closeOverlay(); run(i + 1); return }
                    say("API hint=\(self.c.bindingHint ?? "-")")
                    self.c.bindingJump()
                    self.specState("api b \(k + 1)")
                    self.shot("API-\(i + 1)-\(lines[i])-b\(k + 1)") { more(k + 1) }
                }
                // "toggle": the pane's 自動 / 固定 button clicked, a still, clicked back
                func toggle(_ then: @escaping () -> Void) {
                    guard self.cfg.str("API.toggle") == "true" || (self.cfg.value("API.toggle") as? Bool) == true else { then(); return }
                    let ins = self.c.code.spec.inspector
                    let b = ins.autoButton
                    if let e = NSEvent.mouseEvent(with: .leftMouseDown, location: ins.convert(NSPoint(x: b.midX, y: b.midY), to: nil), modifierFlags: [], timestamp: 0, windowNumber: self.c.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { ins.mouseDown(with: e) }
                    self.specState("api pane button → fixed")
                    self.shot("API-\(i + 1)-pane-fixed") {
                        if let e = NSEvent.mouseEvent(with: .leftMouseDown, location: ins.convert(NSPoint(x: b.midX, y: b.midY), to: nil), modifierFlags: [], timestamp: 0, windowNumber: self.c.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { ins.mouseDown(with: e) }
                        self.specState("api pane button → auto")
                        then()
                    }
                }
                self.shot("API-\(i + 1)-\(lines[i])") { toggle { clicks { more(0) } } }
            }
        }
        run(0)
    }

    /// the keys with the attributes open: j / k keep the page's focus and move the attributes along; m and back
    func attrKeys() {
        guard let first = cfg.list("ATTR.ids").first else { return }
        specSelectNode(first)
        attrState("keys start")
        key("j"); attrState("j")
        key("j"); attrState("j")
        key("k"); attrState("k")
        key("m"); say("ATTR m: view=\(c.code.current?.visual != nil ? "view" : "raw")")
        key("m"); attrState("m back")
        key("b"); say("ATTR b: doc=\((c.code.current?.rel as NSString?)?.lastPathComponent ?? "-"):\(c.caretFileLine())")
    }
}
