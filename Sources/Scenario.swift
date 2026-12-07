import AppKit

/// Drives the real UI through the UX-SPEC scenarios, captures in-app, then idles for measurement.
///
/// Every target (viz project id, files, lines, words) comes from the scenario config (`--scenario-config FILE`,
/// normally the git-ignored scenarios.local.json; see scenarios.example.json), so no project names live in this source.
///
/// Shot handshake (SHOT_PROTOCOL=1, used by measure.py): when a scene is ready the app prints "STATE <name>" and waits;
/// the script waits 10 s, measures `footprint <pid>`, writes "<MB>" to <state-dir>/mem.txt and sends SIGUSR2; the app
/// then stamps that value into the status bar ("mem 43 MB（10 秒後の計測）") and captures. So every shot carries the
/// footprint of exactly the state it shows, measured before the capture bitmap exists.
final class Scenario {
    let c: MainController
    let name: String
    let suffix: String
    var sig: DispatchSourceSignal?
    var sig2: DispatchSourceSignal?
    var pendingShot: (() -> Void)?
    /// V5G's misses (11 6): a wait out of time, a page width not reached, an opened page that is not a board, a part
    /// or the group not there, a still not in --shots or older than the run, a --shots folder that cannot be made,
    /// prefs not at their defaults at the start (and 1 when --appearance is not dark or light). Set to 0 by
    /// v5gStills and read by V5G only (V5G ends 1 when not 0); vWait (out of time), vSelect and vSelectGroup add to
    /// it in any scenario.
    var vMisses = 0
    let handshake = ProcessInfo.processInfo.environment["SHOT_PROTOCOL"] != nil
    var cfg: ScenarioConfig { c.opts.scenarioConfig }

    init(_ c: MainController, _ name: String) {
        self.c = c
        self.name = name
        self.suffix = ProcessInfo.processInfo.environment["SHOT_SUFFIX"] ?? ""
    }

    func after(_ s: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: f) }

    func shot(_ n: String, _ then: @escaping () -> Void) {
        after(0.5) {
            let full = n + self.suffix
            guard self.handshake, !self.c.opts.shotDir.isEmpty else { self.c.capture(full); self.after(0.1, then); return }
            relieve()
            self.pendingShot = {
                let mb = (try? String(contentsOfFile: self.c.opts.stateDir + "/mem.txt", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "?"
                let settle = ProcessInfo.processInfo.environment["SHOT_SETTLE"] ?? "10"
                self.c.capture(full, stamp: "mem \(mb) MB（\(settle) 秒後の計測）")
                self.after(0.1, then)
            }
            say("STATE \(full)")
        }
    }

    func ready() {
        // SIGUSR1: close every tab (to check that closing returns memory)
        signal(SIGUSR1, SIG_IGN)
        let s = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
        s.setEventHandler { [weak self] in
            guard let self else { return }
            for d in self.c.code.docs { self.c.code.close(d) }
            say("CLOSED tabs=\(self.c.code.docs.count)")
        }
        s.resume(); sig = s
        say("READY \(getpid()) tabs=\(c.code.docs.count) mem=\(Int(Double(physFootprintBytes()) / 1048576)) MB")
    }

    var p: Project { c.current! }

    /// tracked path by suffix, under the config's app folder
    func find(_ suffix: String, under: String? = nil) -> String {
        let under = under ?? cfg.app + "/"
        guard let t = p.table else { return suffix }
        var hit = suffix
        t.forEach(in: t.prefixRange(under)) { _, ptr, n in
            let s = String(decoding: UnsafeBufferPointer(start: ptr, count: n), as: UTF8.self)
            if s.hasSuffix(suffix) { hit = s; return false }
            return true
        }
        return hit
    }

    func run() {
        // I2c: no scenario reads the real keys' state (the scenario's own events say which keys are down), and the
        // window counts as in front (a mouse's button acts; V2-38 sets it otherwise)
        KeyFake.takeKeyState()
        c.front = true
        if handshake {
            signal(SIGUSR2, SIG_IGN)
            let s2 = DispatchSource.makeSignalSource(signal: SIGUSR2, queue: .main)
            s2.setEventHandler { [weak self] in let f = self?.pendingShot; self?.pendingShot = nil; f?() }
            s2.resume(); sig2 = s2
        }
        c.start { [self] in
            let go = { self.after(0.3) { self.steps() } }
            if self.c.current?.ai != nil { go() } else { self.c.aiReady = go }
        }
    }

    func steps() {
        say("PROJECT \(p.name) files=\(p.table?.count ?? 0) load=\(p.loadMs)ms viz=\(c.viz.ok) vizMs=\(c.viz.fetchMs) vizBytes=\(c.viz.bytes) ai=\(p.ai?.edits.count ?? -1) aiDay=\(p.ai.map { fmt($0.day, "yyyy-MM-dd") } ?? "-") scanned=\(p.ai?.filesScanned ?? 0)")
        switch name {
        case "S1": s1 { self.ready() }
        case "S2": s2 { self.ready() }
        case "S3": s3 { self.ready() }
        case "S4": s4 { self.ready() }
        case "S5": s5 { self.ready() }
        case "S5x": s5x { self.ready() }
        case "KEYS": keys { self.ready() }
        case "WAIT": waitScene { self.ready() }
        case "SPEC": specStills { self.ready() }
        case "SPEC1": specOne { self.ready() }
        case "ATTR": attrStills { self.ready() }
        case "API": apiStills { self.ready() }
        case "VMODEL": vmodel { self.ready() }
        case "VBOARD": vBoardStills { self.ready() }
        case "VPART": vPartStills { self.ready() }
        case "VLEGEND": vLegendStills { self.ready() }
        case "VKEYS": vKeys { self.ready() }
        case "VSTRIP": vStrip { self.ready() }
        case "VFILES": vFiles { self.ready() }
        case "VSTALE": vStale { self.ready() }
        case "VGITFAIL": vGitFailPage { self.ready() }
        case "VCHAIN": vChain { self.ready() }
        case "VGONE": vGoneBack { self.ready() }
        case "VRACE": vRace { self.ready() }
        case "VWIDE": vWide { self.ready() }
        case "VKEYMAP": vKeymap { self.ready() }
        case "VMAP": vMap { self.ready() }                 // 11 5l, 09 V2-36
        case "VATTN": vAttn { self.ready() }
        case "VHOLD": vHold { self.ready() }
        case "VPLACES": vPlaces { self.ready() }
        case "VSLOTS": vSlots { self.ready() }             // I5, 09 V2-41
        case "VFREE": vFree { self.ready() }               // 11 5n, 09 V2-42
        case "VSBOARD": vSessionBoard { self.ready() }     // I6, 09 V2-43
        case "VFEED": vFeed { self.ready() }               // I10 (03 15.9), 09 V2-44
        case "REC": recRun { self.ready() }                // the introduction video's frames (build/reports/video), 09 V6-39
        case "VSCHEMA": vSchemaJump { self.ready() }       // later-d D2, 09 V6-41
        case "VSCREENSTEP": vScreenStep { self.ready() }       // later-d D3, 09 V6-41
        case "VHELP": vHelp { self.ready() }               // later-c C3, 09 V2-46
        case "V5G": v5gStills { ok in self.ready(); self.after(0.5) { exit(ok ? 0 : 1) } }   // stills only; ends itself
        case "V1": vOne { self.ready() }
        case "REVIEW": reviewStills { self.ready() }
        case "VSEND": vSend { self.ready() }
        case "VMERGE": vMerge { self.ready() }
        case "VPRIMARY": vPrimaryCheck { self.ready() }
        case "VCHATTEXT", "VCHAT": chatSteps { self.ready() }      // 12 8.5, 8.6
        case "REVIEW0": ready()
        case "ALL":
            s1(noShot: true) { self.c.closeOverlay(); self.s2(noShot: true) { self.s3(noShot: true) { self.c.closeOverlay(); self.s4(noShot: true) { self.s5(noShot: true) { self.s5x(noShot: true) {
                self.c.setMode(.tree)
                self.c.closeOverlay()
                say("TABS " + self.c.code.docs.map { $0.title }.joined(separator: " | "))
                self.shot("ALL-8-tabs") { self.ready() }
            } } } } } }
        default: ready()
        }
    }

    // MARK: keys — synthesized key events through the window, exactly the path a real key press takes
    /// repeated: the OS's repeat of a key held down (isARepeat)
    func key(_ ch: String, code: UInt16 = 0, mods: NSEvent.ModifierFlags = [], repeated: Bool = false) {
        guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: c.window.windowNumber, context: nil, characters: ch, charactersIgnoringModifiers: ch,
                                       isARepeat: repeated, keyCode: code) else { return }
        c.window.sendEvent(e)
    }
    func state(_ tag: String) {
        let d = c.code.current
        say("KEY \(tag): mode=\(c.mode) doc=\((d?.rel as NSString?)?.lastPathComponent ?? "-"):\(c.caretFileLine()) kind=\(d?.diffKind ?? .none) tabs=\(c.code.docs.count) overlay=\(c.overlay?.kind ?? "-") noise=\(c.showNoise) rail=\(!c.rail.isHidden) navSel=\((c.nav.selected?.rel as NSString?)?.lastPathComponent ?? "-")")
    }
    func keys(_ done: @escaping () -> Void) {
        key("s"); state("s")
        if let appRow = c.nav.roots.first(where: { $0.app?.dir == cfg.app }), let scr = appRow.kids().first(where: { $0.screen == cfg.screen }) {
            c.nav.select(scr); c.setFocus(.nav)
        }
        key("\r", code: 36); state("Enter on \(cfg.screen)")
        key("3"); state("3")
        c.code.goTo(fileLine: cfg.int("S3.layoutLine"))
        if let d = c.code.current {
            let lr = d.lineRange(c.code.text.caretLine)
            let r = ((d.text as NSString).substring(with: lr) as NSString).range(of: cfg.str("S3.binding"))
            c.code.text.setSelectedRange(NSRange(location: lr.location + r.location + 2, length: 0))
        }
        c.setFocus(.code)
        key("b"); state("b")
        key("\u{1b}", code: 53); state("Esc")
        key("["); state("[")
        key("]"); state("]")
        key("7"); state("7")
        key("6"); state("6 again→VM swift")
        key("6"); state("6 again→Protocol")
        key("j"); key("j"); key("k"); state("j j k")
        key("c"); state("c")
        // rail: Tab to it, pick the first AI step of the selected diff
        key("t"); state("t")
        key("z"); state("z")
        key("z"); state("z")
        key("r"); state("r"); key("r"); state("r")
        key("x"); state("x")
        key("p"); state("p"); key("j"); key("\u{1b}", code: 53); state("p j Esc")
        key("1"); state("1")
        key("m"); state("m (raw)"); key("m"); state("m (view)")
        key("o"); state("o")
        if let o = c.overlay, let f = o.filter {
            let q = cfg.str("KEYS.quickOpen")
            let t0 = Date(); let items = f(q); let ms = Int(Date().timeIntervalSince(t0) * 1000)
            say("KEY quick-open '\(q)' \(ms) ms top=" + items.prefix(3).map { $0.title.string.components(separatedBy: "   ").first ?? "" }.joined(separator: ", "))
            o.setItems(items)
        }
        key("\u{1b}", code: 53)
        let term = cfg.str("KEYS.find"), line = cfg.str("KEYS.goto", "120")
        c.findTerm = term; key("n"); state("n (find \(term))"); key("n"); state("n again")
        key(":"); c.overlay?.onSubmitText?(line); state(": \(line)")
        let t1 = Date(); let hits = p.grepProject(term)
        say("KEY F '\(term)' hits=\(hits.count) in \(Int(Date().timeIntervalSince(t1) * 1000)) ms first=" + hits.prefix(2).map { "\(($0.rel as NSString).lastPathComponent):\($0.line)" }.joined(separator: ", "))
        key("?"); state("?")
        shot("S6-keys-help") {
            self.key("\u{1b}", code: 53); self.state("Esc")
            done()
        }
    }

    func s1(noShot: Bool = false, _ done: @escaping () -> Void) {
        c.setMode(.tree)
        c.openSwitcher()
        say("S1 projects=" + c.projects.map { $0.name }.joined(separator: ",") + " header=" + c.header.work.attributedStringValue.string)
        if noShot { done() } else { shot("S1-project-switch", done) }
    }

    func firstUnder(_ pre: String, containing: String) -> String {
        guard let t = p.table else { return "" }
        var hit = ""
        t.forEach(in: t.prefixRange(pre)) { _, ptr, n in
            let s = String(decoding: UnsafeBufferPointer(start: ptr, count: n), as: UTF8.self)
            if s.contains(containing) { hit = s; return false }
            return true
        }
        return hit
    }

    func scrollRowToTop(_ it: NavItem?) {
        guard let it else { return }
        let r = c.nav.outline.row(forItem: it)
        guard r >= 0 else { return }
        c.nav.outline.scroll(NSPoint(x: 0, y: c.nav.outline.rect(ofRow: r).minY))
        c.updateCrumb()
    }

    func s2(noShot: Bool = false, _ done: @escaping () -> Void) {
        c.closeOverlay()
        c.setMode(.tree)
        let gen = find(cfg.str("S2.generatedSuffix"))
        let appDir = cfg.app
        // S2a: the generated file is open (banner); the tree is scrolled back to the app folder with the path open to
        // its layouts folder and the folded docs/html row in view
        c.openFile(gen)
        c.selectRel(cfg.str("S2.layoutsDir"))
        scrollRowToTop(c.nav.roots.first { $0.rel == appDir })
        say("S2 gen=\(gen) generated=\(c.code.current?.generated ?? false) changes=\(p.status.keys.filter { $0.hasPrefix(appDir + "/") }.sorted())")
        let changesShot = {
            // S2c: the app folder of the two working-tree changes; hotloader.json open with its old line shown inline
            let ch = self.p.status.keys.filter { $0.hasPrefix(appDir + "/") }.sorted()
            for x in ch { self.c.selectRel(x) }
            let genDir = self.firstUnder(appDir + "/", containing: "/app/src/main/kotlin/com/kotlinjsonui/generated/")
            if !genDir.isEmpty { self.c.selectRel(genDir) }
            if let hot = ch.first(where: { $0.hasSuffix("hotloader.json") }) {
                self.c.openFile(hot)
                if let d = self.c.code.current, !d.gitHunks.isEmpty { self.c.toggleHunk(0) }
            }
            say("S2c hunks=\(self.c.code.current?.gitHunks.count ?? 0) open=\(self.c.code.current?.openHunks.sorted() ?? []) crumb=\(self.c.navCrumb.attributedStringValue.string)")
            let next = {
                self.c.setMode(.screens)
                let open = self.cfg.list("openApps")
                for it in self.c.nav.roots where !open.contains(it.app?.dir ?? "") { self.c.nav.outline.collapseItem(it) }
                if let appRow = self.c.nav.roots.first(where: { $0.app?.dir == appDir }) {
                    self.c.nav.outline.expandItem(appRow)
                    if let scr = appRow.kids().first(where: { $0.screen == self.cfg.screen }) {
                        self.c.nav.center(scr)
                        self.c.navSelected(scr, activate: true)     // Enter: the spec opens, the rail shows its chain
                    }
                }
                say("S2b apps=" + self.p.apps.map { "\($0.name):\($0.specs.count)/\($0.withRelated ?? -1)" }.joined(separator: ","))
                if noShot { done() } else { self.shot("S2b-screens", done) }
            }
            if noShot { next() } else { self.shot("S2c-tree-changes", next) }
        }
        if noShot { changesShot() } else { shot("S2a-tree", changesShot) }
    }

    func s3(noShot: Bool = false, _ done: @escaping () -> Void) {
        c.setMode(.screens)
        guard let app = p.apps.first(where: { $0.dir == cfg.app }) else { done(); return }
        let ch = c.chainFor(app, cfg.screen)
        c.chain = ch
        say("S3 related=\(ch.relatedCount) md=\(ch.mdRefs) slots=" + ch.slots.map { String($0.count) }.joined(separator: ",") + " missing=\(ch.slots.flatMap { $0 }.filter { !$0.exists }.map { $0.path })")
        c.openFile(app.specPath(cfg.screen), fileLine: cfg.int("S3.specLine"))
        let a = {
            self.c.slot(3)
            self.c.code.goTo(fileLine: self.cfg.int("S3.layoutLine"))
            if let d = self.c.code.current {
                let l = self.c.code.text.caretLine
                let lr = d.lineRange(l)
                let s = (d.text as NSString).substring(with: lr) as NSString
                let r = s.range(of: self.cfg.str("S3.binding"))
                if r.location != NSNotFound { self.c.code.text.setSelectedRange(NSRange(location: lr.location + r.location + 2, length: 0)) }
            }
            self.c.setFocus(.code)
            let b = {
                self.c.bindingJump()
                self.c.code.updateCrumb()
                say("S3c at=\(self.c.code.current?.rel ?? "-"):\(self.c.caretFileLine()) chooser=\(self.c.overlay?.items.count ?? 0) crumb=\(self.c.code.crumb.segs)")
                let bn = self.cfg.str("S3.checkBinding")
                let hits = self.p.bindingHits(bn, chain: ch)
                say("CHECK \(bn) -> " + hits.map { "\(($0.rel as NSString).lastPathComponent):\($0.line)" }.joined(separator: ","))
                if noShot { done() } else { self.shot("S3c-binding-jump", done) }
            }
            if noShot { b() } else { self.after(0.4) { say("S3b hint=\(self.c.bindingHint ?? "-") crumb=\(self.c.code.crumb.segs)"); self.shot("S3b-layout-binding", b) } }
        }
        if noShot { a() } else { shot("S3a-spec-view", a) }
    }

    /// the change row of a file (inside its app · screen group when it has one)
    func changeRow(_ target: String) -> NavItem? {
        func find(_ items: [NavItem]) -> NavItem? {
            for it in items {
                if it.k == .change && it.rel == target { return it }
                if it.k == .session || it.k == .agent || (it.k == .group && (it.rel ?? "").hasPrefix("scr:")), let f = find(it.kids()) { return f }
            }
            return nil
        }
        return find(c.nav.roots)
    }

    func s4(noShot: Bool = false, _ done: @escaping () -> Void) {
        c.closeOverlay()
        c.setMode(.changes)
        let target = cfg.str("S4.file")
        let found = changeRow(target)
        if let f = found {
            c.nav.select(f)
            c.openDiff(target, edits: f.edits)      // まとめ (the day's net diff) is the default
            c.setFocus(.code)
            // the top of the list (header, first session) stays in view
            c.nav.outline.scroll(NSPoint(x: 0, y: 0))
            c.updateCrumb()
        }
        let ai = p.ai
        say("S4 day=\(ai.map { fmt($0.day, "yyyy-MM-dd") } ?? "-") fellBack=\(ai?.fellBack ?? false) edits=\(ai?.edits.count ?? 0) sessions=\(Set(ai?.edits.map { $0.session } ?? []).count) titles=\(ai?.sessionTitles.count ?? 0) agentTitles=\(ai?.agentTitles.count ?? 0) commits=\(p.commits?.count ?? 0)/\(p.commits?.files.count ?? 0) mech=\(p.commits?.files.filter { p.mechanicalKind($0) != nil }.count ?? 0) found=\(found != nil) kind=\(c.code.current?.diffKind ?? .none) hunks=\(c.code.current?.hunkLines.count ?? 0) lines=\(c.code.current?.lineCount ?? 0)")
        say("S4 aiCommits=\(p.aiCommitCount)/\(p.dayCommits.count) aiCommitFiles=\(p.aiCommitFiles.count) aiCommitScreens=\(p.aiCommitScreens.count) aiEditScreens=\(p.aiScreens.count)")
        say("S4 header=" + (c.code.current.map { ($0.text as NSString).substring(with: $0.lineRange(0)) } ?? "-"))
        say("S4 hunks=" + (c.code.current?.hunkLines.map { l in (c.code.current!.text as NSString).substring(with: c.code.current!.lineRange(l)) }.joined(separator: " | ") ?? "-"))
        let steps = {
            // S4b: `v` switches to 時系列 (the transcript hunks in time order), framed on edit 2, where −87 pairs with +92;
            // the rest of the list (copies, git) is in view
            self.key("v")
            if let d = self.c.code.current, d.hunkLines.count > 1 { self.c.code.goTo(displayLine: d.hunkLines[1], frac: 0.0) }
            let n = self.c.nav.outline.numberOfRows
            if n > 0 { self.c.nav.outline.scrollRowToVisible(n - 1) }
            self.c.updateCrumb()
            if let d = self.c.code.current {
                let marked = d.underlines.keys.sorted().map { l in "\(d.kind[l] == LK.del ? "-" : "+")\(d.fileLine[l])" }
                say("S4b kind=\(d.diffKind) hunks=\(d.hunkLines.count) rows=\(n) wordMarks=\(marked)")
            }
            let tree = {
                // S4c: the same file in the Tree view: AI badge in the tree, AI dots in the gutter, the AI edits in the rail
                self.c.setMode(.tree)
                self.c.openFile(target)
                if let d = self.c.code.current, let first = d.aiLines.min() { self.c.code.goTo(fileLine: max(1, first - 3)) }
                say("S4c aiLines=\(self.c.code.current?.aiLines.sorted() ?? []) navSel=\(self.c.nav.selected?.rel ?? "-")")
                if noShot { done() } else { self.shot("S4c-tree-ai", done) }
            }
            if noShot { tree() } else { self.shot("S4b-ai-steps", tree) }
        }
        if noShot { steps() } else { after(0.3) { self.shot("S4-ai-changes", steps) } }
    }

    func s5(noShot: Bool = false, _ done: @escaping () -> Void) {
        c.closeOverlay()
        c.setMode(.tree)
        let kt = find(cfg.str("S5.longSuffix"))
        let ktLine = cfg.int("S5.longLine")
        c.openFile(kt)
        c.setFocus(.code)
        let t0 = Date()
        c.code.scrollThrough { [self] in
            say("S5 scrolled-to-end-and-back ms=\(Int(Date().timeIntervalSince(t0) * 1000)) lines=\(c.code.current?.lineCount ?? 0) mem=\(Int(Double(physFootprintBytes()) / 1048576)) MB")
            c.code.goTo(fileLine: ktLine)
            let b = {
                self.c.openFile(self.cfg.str("S5.layout"))
                let cc = {
                    self.c.openFile(self.find(self.cfg.str("S5.japaneseSuffix")), fileLine: self.cfg.int("S5.japaneseLine"))
                    self.c.code.updateCrumb()
                    say("S5c crumb=\(self.c.code.crumb.segs) navCrumb=\(self.c.navCrumb.attributedStringValue.string) rail=\(self.c.rail.titleLabel.stringValue)")
                    let back = {
                        if let d = self.c.code.docs.first(where: { $0.rel == kt }) { self.c.code.show(d); self.c.code.goTo(fileLine: ktLine) }
                        done()
                    }
                    if noShot { back() } else { self.shot("S5c-japanese", back) }
                }
                if noShot { cc() } else { self.shot("S5b-layout-json", cc) }
            }
            if noShot { b() } else { shot("S5a-long-kotlin", b) }
        }
    }

    /// WAIT: an agent waiting for the person (viz: agent state "waiting"; a question has waitingOn "question").
    /// Nobody can make one on purpose, so this polls the viz snapshot (GET only, as the app always does) every 2 s for up
    /// to --wait-timeout seconds (default 60), then shows the first project that has one (the scenario's own project
    /// first), captures the header (WAIT-header) and the project switcher (WAIT-switcher). When none shows up in time it
    /// says so and captures the switcher as WAIT-none-switcher.
    func waitScene(_ done: @escaping () -> Void) {
        let t0 = Date()
        let limit = TimeInterval(c.opts.waitTimeout)
        func describe(_ p: Project) -> String {
            let q = c.viz.waiting(p.id)
            return "project=\(p.name) asks=\(q.filter { $0.waitingOn == "question" }.count) perms=\(q.filter { $0.waitingOn != "question" }.count) sessions=\(Set(q.map { $0.sessionId }).count)"
        }
        func capture(_ p: Project) {
            say("WAIT found \(describe(p)) after=\(Int(Date().timeIntervalSince(t0)))s header=\(c.header.work.attributedStringValue.string)")
            c.closeOverlay()
            c.updateHeader()
            shot("WAIT-header") {
                self.c.openSwitcher()
                say("WAIT switcher header=\(self.c.header.work.attributedStringValue.string)")
                self.shot("WAIT-switcher", done)
            }
        }
        func poll() {
            DispatchQueue.global(qos: .utility).async {
                self.c.viz.fetch()
                DispatchQueue.main.async {
                    let order = [self.c.current].compactMap { $0 } + self.c.projects.filter { $0 !== self.c.current }
                    if let p = order.first(where: { !self.c.viz.waiting($0.id).isEmpty }) {
                        if p === self.c.current { capture(p) } else { self.c.selectProject(p) { capture(p) } }
                    } else if Date().timeIntervalSince(t0) >= limit {
                        say("WAIT none after=\(Int(limit))s viz=\(self.c.viz.ok) (no agent in state waiting, no session in status waiting)")
                        self.c.updateHeader()
                        self.c.openSwitcher()
                        self.shot("WAIT-none-switcher", done)
                    } else {
                        self.after(2) { poll() }
                    }
                }
            }
        }
        say("WAIT polling viz for up to \(Int(limit)) s")
        poll()
    }

    func s5x(noShot: Bool = false, _ done: @escaping () -> Void) {
        c.closeOverlay()
        c.setMode(.tree)
        c.openFile(find(cfg.str("S5x.minifiedSuffix")))
        let e = {
            self.c.openFile(self.cfg.str("S5x.longLineFile"), fileLine: self.cfg.int("S5x.longLine"), raw: true)
            self.c.setFocus(.code)
            self.c.code.scrollToLineEnd()
            self.c.updateStatus()
            say("S5e layer=\(self.c.code.layerLine ?? -1) cols=\(self.c.code.layerCols.map { "\($0.0)-\($0.1)/\($0.2)" } ?? "-")")
            let f = {
                self.c.code.scrollToLineStart()
                self.c.peekLine()
                if noShot { self.c.closeOverlay(); done() } else { self.shot("S5f-peek-long-line", done) }
            }
            if noShot { f() } else { self.shot("S5e-cut-line", f) }
        }
        if noShot { e() } else { shot("S5d-minified-json", e) }
    }
}

/// The scenario targets: a small JSON file kept out of git (scenarios.local.json). Keys with a dot ("S3.layoutLine")
/// read a nested object. Missing keys give empty values, so a scenario on another project degrades instead of crashing.
struct ScenarioConfig {
    var d: [String: Any] = [:]
    var path = ""
    init() {}
    init(path: String) {
        self.path = path
        if let data = FileManager.default.contents(atPath: path), let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] { d = j }
        else { log("scenario config not readable: \(path)") }
    }
    func value(_ k: String) -> Any? {
        var cur: Any? = d
        for part in k.split(separator: ".") { cur = (cur as? [String: Any])?[String(part)] }
        return cur
    }
    func str(_ k: String, _ def: String = "") -> String {
        if let s = value(k) as? String { return s }
        if let n = value(k) as? NSNumber { return n.stringValue }
        return def
    }
    func int(_ k: String, _ def: Int = 1) -> Int { (value(k) as? NSNumber)?.intValue ?? Int(str(k)) ?? def }
    func list(_ k: String) -> [String] { value(k) as? [String] ?? [] }
    var app: String { str("app") }
    var screen: String { str("screen") }
}
