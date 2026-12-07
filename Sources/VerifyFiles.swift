import AppKit

// MARK: - 03 15.3 (I3): ⇧W ⇧S through the left list's files in one tab used again, ⇧A ⇧D round the tabs, ⌘⇧T opens
// the closed tabs again (VFILES; 09 V2-39). The keys are the fps layout (--keys with "preset": "fps"); the 0.15 s stop
// is on the controller's StepClock in its manual mode, moved on by the scenario (never waited). ⇧W ⇧S held or tapped
// go through I2's key input (03 15.5) on the scenario's clock for it: fps repeats a move itself, the timer's turns are
// called at the input's deadlines; while the key is held nothing opens (the stop only notes it is due), its release
// opens what the list stopped on when the press repeated or the stop came (a tap's does not: the stop opens it; I2i).
// The scenes of a key held at the end (H1 to H4) move both clocks on together; then a button bound to file.next goes
// on with a run (M1, M2), fps's button 5 (back) ends one unopened before it acts (K; I2j), and a button bound to
// file.prev goes on with a run of ⇧W (M3, M4; I2k). After the changes list is there, every step is synchronous but the
// board's: its model is waited for. The clipboard is never read, no process is started, no event is posted to the
// system: the keys, the two mouse presses (NSEvent's, over the status bar) and the buttons 6, 5 and 7 pressed and let
// go (KeyFake.button's) are events made here and handed to the window, as key() does.
// The scenes of ↑↓ in the left list (L; I3b, I3c) are classic's first (KeyMap.apply([:], .classic): the table and the
// key input changed for them), then fps's again (the keys.json's; L's M with mouse6 added to cursor.down). Their keys are
// KeyFake.key's handed to the window (a tap: the press and the release; held: the press, then presses marked as the OS's
// repeat), the button 6 KeyFake.button's. A click on a row is a left mouse press (NSEvent's, at the row) handed to the
// window, which ends a run there; the window of a scenario is not shown and hands it to no view, so the scene then does
// the outline's part of a click itself: selectRowIndexes (onSelect) and the row's action (onActivate), called directly.
// The list is made again by rebuildNav, called directly; another project's tab is a document of this project's file
// with another id, shown by code.show.

extension Scenario {
    func vFiles(_ done: @escaping () -> Void) {
        guard keymap.preset == .fps, c.code.docs.isEmpty else {
            say("VFILES skipped preset=\(keymap.preset) tabs=\(c.code.docs.count)"); done(); return
        }
        vWait({ [self] in !p.changesBusy }) { [self] in vFilesSteps(done) }
    }

    private func vFilesSteps(_ done: @escaping () -> Void) {
        let clock = c.stepClock
        clock.manual = true
        vStepBeeps = 0
        func name(_ rel: String) -> String { (rel as NSString).lastPathComponent }
        /// a tab: its file's name; a spec page "spec:", a diff its kind, a verification page its kind
        func page(_ d: CodeDoc?) -> String {
            guard let d else { return "-" }
            switch d.view {
            case .file: return (d.visual != nil ? "spec:" : "") + name(d.rel)
            case .diff: return "\(d.diffKind):" + name(d.rel)
            case .board: return "board:" + name(d.rel)
            case .part(let id): return "part:" + id
            case .review(let id): return "review:" + id
            }
        }
        func sel() -> String {
            guard let it = c.nav.selected else { return "-" }
            return "\(it.k):" + (it.k == .screen ? it.screen ?? "-" : it.rel.map(name) ?? "-")
        }
        /// one VFILES line: the list, the tabs (in the strip's order; reuse is the index of the tab used again), the
        /// stop waiting, the focus, the beeps so far, the current project's back's length (each project has its own;
        /// 12 2.1), the closed tabs kept, the caret's line
        func line(_ tag: String) {
            let ri = c.code.reuse.flatMap { r in c.code.docs.firstIndex { $0 === r } }
            say("VFILES \(tag) mode=\(c.mode) sel=\(sel()) tabs=\(c.code.docs.count) tab=\(page(c.code.current))"
                + " reuse=\(ri.map(String.init) ?? "-") pending=\(clock.pending ? 1 : 0) focus=\(c.focus) beeps=\(vStepBeeps)"
                + " back=\(c.backBy[c.current?.id ?? ""]?.count ?? 0) closed=\(c.closedTabs.count) line=\(c.caretFileLine())"
                + " strip='" + c.code.docs.map { page($0) }.joined(separator: "|") + "'")
        }
        /// the rows ⇧W ⇧S stop on in the list shown, in order (the screens list: its screens)
        func rows(_ tag: String) {
            let names = c.mode == .screens ? c.screenOrder().map { $0.1 } : c.fileStepRows().map { "\($0.item.k):" + name($0.item.rel ?? "") }
            say("VFILES \(tag) rows=\(names.count) '" + names.joined(separator: "|") + "'")
        }
        func S() { key("S", mods: .shift) }
        func W() { key("W", mods: .shift) }
        func D() { key("D", mods: .shift) }
        func A() { key("A", mods: .shift) }
        func reopen() { key("T", mods: [.command, .shift]) }
        func closeTab() { key("w", mods: .command) }
        let stop = 0.15                                        // I-fps-design 3.1's stop, written here (not the constant)
        // ⇧S pressed and let go through the key input (I2, 03 15.5), on the scenario's clock for it, which is the
        // session's again after the release; KeyFake keeps the key down for the repeat's turns (no real key is read).
        // fps's own repeat: the first 0.2 s after the press, then 20 a second; the OS's repeat of the key does nothing
        let session = c.inputClock
        var now = 0.0
        func shiftS(up: Bool = false, repeated: Bool = false, at t: Double) {
            now = t; c.inputClock = { now }
            if let e = KeyFake.key("S", code: 1, .shift, up: up, repeated: repeated, window: c.window.windowNumber) { c.window.sendEvent(e) }
            if up { c.inputClock = session }
        }
        /// the key input's timer turns up to t, each at its deadline (one repeat a turn)
        func repeats(to t: Double) { while let d = c.input.deadline, d <= t + 1e-9 { now = d; c.inputTick() } }

        /// I3e (03 15.3; VFILES-agents, 09 V2-39: V_AGENTS set, only this scene): the changes list of a day when one
        /// session's own agent (main) and its sub-agent wrote one file (run-verify's transcripts): each agent has a row of
        /// that file, of the same kind and path; the row the run is on is found again by its agent too, after the list
        /// is made again; a click on the lower agent's row of it keeps that row (I3f). of: the agent above the row
        /// selected (a change's)
        func agentScenes() {
            c.inputClock = { now }
            now = 10
            func tap(_ ch: String, _ code: UInt16) {
                for up in [false, true] {
                    now += 0.01
                    if let e = KeyFake.key(ch, code: code, up: up, window: c.window.windowNumber) { c.window.sendEvent(e) }
                }
            }
            func of() -> String { c.nav.selected?.agentRel.map { String($0.split(separator: ":").last ?? "") } ?? "-" }
            func ln(_ tag: String) {
                say("VFILES \(tag) sel=\(sel()) of=\(of()) tabs=\(c.code.docs.count) tab=\(page(c.code.current)) pending=\(clock.pending ? 1 : 0)")
            }
            key("c"); c.setFocus(.nav)
            rows("LA-rows")
            // s from the session's own agent's row: its row of the file (the lower one) stopped on, opened; the list made
            // again, s goes on from that row (main's part), not from the agent above's
            if let a = (0..<c.nav.outline.numberOfRows).compactMap({ c.nav.outline.item(atRow: $0) as? NavItem })
                .first(where: { $0.k == .agent && $0.rel?.hasSuffix(":main") == true }) { c.nav.select(a) }
            tap("s", 1); clock.advance(stop); ln("LA-stop")
            c.rebuildNav(keepExpansion: true); ln("LA-rebuild")
            tap("s", 1); ln("LA-next")
            clock.advance(stop); ln("LA-next-stop")
            // w back to main's row of the file, the list made again before the stop: the stop opens that row's page and
            // selects that row again (main's), not the agent above's. From main's .gitignore whatever the step before did
            // (selected without onSelect: the run goes on), so that this part is apart from it
            if let g = (0..<c.nav.outline.numberOfRows).compactMap({ c.nav.outline.item(atRow: $0) as? NavItem })
                .first(where: { $0.k == .change && $0.rel == ".gitignore" && $0.agentRel?.hasSuffix(":main") == true }) { c.nav.select(g) }
            tap("w", 13); c.rebuildNav(keepExpansion: true); ln("LA-up-rebuild")
            clock.advance(stop); ln("LA-up-stop")
            // I3f: a click on main's row of the file (the press handed to the window, which ends the run, then the
            // outline's part of the click: selectRowIndexes (onSelect), then onActivate). Each opens that file's page, and
            // revealInNav leaves the row chosen as it is, one of that file's: not the agent above's. ↓ goes on from it.
            // main's .gitignore selected first (without onSelect), so that the click changes the selection
            func changeRow(_ rel: String, of agent: String) -> NavItem? {
                (0..<c.nav.outline.numberOfRows).compactMap { c.nav.outline.item(atRow: $0) as? NavItem }
                    .first { $0.k == .change && $0.rel == rel && $0.agentRel?.hasSuffix(":" + agent) == true }
            }
            if let g = changeRow(".gitignore", of: "main") { c.nav.select(g) }
            if let it = changeRow("web/vitest.config.mjs", of: "main") {
                let r = c.nav.outline.row(forItem: it), rect = c.nav.outline.rect(ofRow: r)
                if let e = NSEvent.mouseEvent(with: .leftMouseDown, location: c.nav.outline.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil),
                                              modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: c.window.windowNumber,
                                              context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { c.window.sendEvent(e) }
                c.nav.outline.selectRowIndexes(IndexSet(integer: r), byExtendingSelection: false); ln("LA-click-sel")
                c.nav.onActivate?(it); ln("LA-click")
            } else { say("VFILES no row web/vitest.config.mjs of main") }
            tap("s", 1); ln("LA-click-down")
            clock.advance(stop); ln("LA-click-stop")
            // I3g: the file's git row chosen (the outline's selection change: onSelect) opens its git diff in the tab of
            // the file's diffs (the steps page's); revealInNav leaves that row, the page's own. seen: the row chosen is in
            // the list's view
            func seen() -> String {
                guard let s = c.nav.selected else { return "-" }
                let r = c.nav.outline.row(forItem: s)
                return r >= 0 && c.nav.scroll.contentView.bounds.intersects(c.nav.outline.rect(ofRow: r)) ? "1" : "0"
            }
            func lk(_ tag: String) {
                say("VFILES \(tag) sel=\(sel()) of=\(of()) tabs=\(c.code.docs.count) tab=\(page(c.code.current)) seen=\(seen())")
            }
            let vitest = "web/vitest.config.mjs"
            if let g = (0..<c.nav.outline.numberOfRows).compactMap({ c.nav.outline.item(atRow: $0) as? NavItem })
                .first(where: { $0.k == .gitFile && $0.rel == vitest }) {
                c.nav.outline.selectRowIndexes(IndexSet(integer: c.nav.outline.row(forItem: g)), byExtendingSelection: false)
            } else { say("VFILES no git row web/vitest.config.mjs") }
            lk("LK-git")
            // a file's tab (no diff: the list is left as it is); the window made low (its least height let go for it), so
            // that the list is longer than its view, and the list scrolled to its top, the git row out of sight. ⇧D's step
            // round to the git diff's tab: the row stays and is centred, in sight again
            c.openFile(".gitignore"); lk("LK-file")
            c.window.minSize = NSSize(width: 900, height: 200)
            vResize(900, 240)
            let clip = c.nav.scroll.contentView
            clip.scroll(to: .zero); c.nav.scroll.reflectScrolledClipView(clip); lk("LK-top")
            c.tabStep(1); lk("LK-back")
            // the file's AI diff in the same tab (the rail's AI edit row: openDiff): the git row no longer shows the page,
            // and the list goes to the file's first AI change's row (a39's)
            c.openDiff(vitest); lk("LK-ai")
            // I3h: the git row chosen again (its git diff in that tab), the tab closed (tab.close: the file's tab, the one
            // seen last, is shown; the list stays), main's .gitignore chosen (without onSelect) and the git diff opened
            // again (tab.reopen): the row chosen does not show it, and the list goes to the first row that does, the
            // file's git row, not to the first row of its path (a39's)
            if let g = (0..<c.nav.outline.numberOfRows).compactMap({ c.nav.outline.item(atRow: $0) as? NavItem })
                .first(where: { $0.k == .gitFile && $0.rel == vitest }) {
                c.nav.outline.selectRowIndexes(IndexSet(integer: c.nav.outline.row(forItem: g)), byExtendingSelection: false)
            }
            lk("LR-git")
            if let d = c.code.current { c.closeTab(d) }; lk("LR-close")
            if let g = changeRow(".gitignore", of: "main") { c.nav.select(g) }; lk("LR-sel")
            c.reopenTab(); lk("LR-reopen")
            c.inputClock = session
        }
        if ProcessInfo.processInfo.environment["V_AGENTS"] != nil {
            vWait({ [self] in !(p.ai?.edits.isEmpty ?? true) }) { agentScenes(); clock.manual = false; done() }
            return
        }

        // the welcome page is no tab (showTransient): ⌘W keeps nothing for ⌘⇧T, which beeps
        line("W-start")
        closeTab(); line("W-close")
        reopen(); line("W-reopen")

        // the tree: one tab open (web's ApiClient.ts), the list on ios's ApiClient.swift (not opened), the focus in it
        key("z"); c.openFile("web/src/api/ApiClient.ts")
        c.selectRel("ios/Sources/VerifyApp/ApiClient.swift"); c.setFocus(.nav)
        rows("T-rows"); line("T-start")
        W(); line("T-W-top")                                   // the first file row: a beep, nothing moves
        S(); line("T-S")                                       // the list moves, nothing opens yet
        clock.advance(0.149); line("T-0.149")                  // not yet
        clock.advance(0.001); line("T-0.150")                  // opens in a new tab: the one used again
        shiftS(at: 0); shiftS(repeated: true, at: 0.1)         // held from here; the OS's repeat does nothing
        clock.advance(stop); line("T-S2")                      // stopped 0.15 s, the key still down: nothing opens
        repeats(to: 0.2); line("T-held1"); repeats(to: 0.25); line("T-held2")   // fps's repeat: only the list moves
        shiftS(up: true, at: 0.27); line("T-held-stop")        // let go: what the list stopped on opens, in the same tab
        // tapped three times, 0.08 s apart (each let go before the repeat, the stop not reached): the releases open
        // nothing, the list moves; the stop after the last opens it once (I2i). Then the list goes back to where the
        // hold stopped, for the steps after
        shiftS(at: 1); shiftS(up: true, at: 1.03); clock.advance(0.08); line("T-tap1")
        shiftS(at: 1.08); shiftS(up: true, at: 1.11); clock.advance(0.08); line("T-tap2")
        shiftS(at: 1.16); shiftS(up: true, at: 1.19); clock.advance(0.08); line("T-tap3")
        clock.advance(stop); line("T-tap-stop")
        c.selectRel("ios/Sources/VerifyApp/RegisterViewModel.swift")
        key("", code: 125, mods: .shift); clock.advance(stop); line("T-shift-down")
        S(); clock.advance(stop); line("T-open-tab")          // a file with a tab of its own: that tab, no new one
        // the 8-tab limit never closes the tab used again, and what it closes is not kept for ⌘⇧T: the run goes on
        // while files open without a key (no action ends it)
        for f in ["ios/Tests/Unit/ApiClientContractTests.swift", "ios/Tests/Unit/PasswordStrengthContractTests.swift",
                  "web/src/helpers/EmailNormalizer.ts", "web/src/helpers/PasswordStrength.ts",
                  "web/src/repositories/UserRepository.ts", "web/src/usecases/RegisterUseCase.ts",
                  "web/src/viewmodels/RegisterViewModel.ts"] { c.openFile(f, record: false) }
        line("T-limit")
        c.selectRel("ios/Sources/VerifyApp/ApiClient.swift"); S(); clock.advance(stop); line("T-after-limit")
        c.setFocus(.code); S(); clock.advance(stop); line("T-focus-code")      // the focus stays in the code
        S(); key("r"); line("T-other-key")                    // another key: what the list stopped on opens first, the run ends
        key("r"); S(); clock.advance(stop); line("T-new-run")  // a new run: a new tab
        c.setFocus(.nav); S(); key("e"); line("T-e")           // e opens it in the run's tab, which becomes an ordinary tab
        c.setFocus(.nav); S(); clock.advance(stop); line("T-after-e")
        S(); line("T-mouse-pending")
        if let e = NSEvent.mouseEvent(with: .otherMouseDown, location: c.status.convert(NSPoint(x: 4, y: 4), to: nil), modifierFlags: [],
                                      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: c.window.windowNumber, context: nil,
                                      eventNumber: 0, clickCount: 1, pressure: 1) { c.window.sendEvent(e) }
        clock.advance(stop); line("T-mouse")                   // a mouse press ends the run; what was not opened stays so
        c.selectRel("jui.config.json"); S(); line("T-S-bottom") // the last file row: a beep
        c.selectRel("web/vitest.config.mjs"); S(); clock.advance(stop); line("T-S-root")

        // the screens: x, the list on the first screen (not opened)
        key("x")
        if let app = c.nav.roots.first(where: { $0.app != nil }) {
            c.nav.outline.expandItem(app)
            if let first = app.kids().first(where: { $0.k == .screen }) { c.nav.select(first) }
        }
        c.setFocus(.nav)
        rows("X-rows"); line("X-start")
        W(); line("X-W-top")
        S(); clock.advance(stop); line("X-S")
        shiftS(at: 0); clock.advance(stop); line("X-S2")      // held from here
        repeats(to: 0.55); line("X-held-end")                  // 8 repeats (0.2 to 0.55 s)
        shiftS(up: true, at: 0.58); line("X-end-open")         // let go

        // the changes: c, no row selected: ⇧S from the top, ⇧W from the bottom
        key("c")
        c.nav.outline.deselectAll(nil); c.setFocus(.nav)
        rows("C-rows"); line("C-start")
        S(); clock.advance(stop); line("C-S")
        // the list made again in the middle of the run (as the status's refresh does): its rows are new; the next ⇧S
        // goes on from the row the run stopped on, found again by its kind and path
        c.rebuildNav(keepExpansion: true); line("C-rebuild")
        S(); clock.advance(stop); line("C-S2")
        S(); clock.advance(stop); line("C-S3")
        S(); line("C-S-end")
        c.nav.outline.deselectAll(nil); W(); line("C-W-none")  // no row selected: ⇧W from the bottom
        clock.advance(stop); line("C-W-open")
        key("z")

        // the tabs: ⇧D ⇧A round at both ends (and ⇧→ ⇧← ⌃Tab ⌃⇧Tab)
        c.code.select(c.code.docs.count - 1); line("D-last")
        D(); line("D-round")
        A(); line("A-round")
        key("", code: 123, mods: .shift); line("A-shift-left")
        key("", code: 124, mods: .shift); line("D-shift-right")
        key("\t", code: 48, mods: .control); line("D-ctrl-tab")
        key("\t", code: 48, mods: [.control, .shift]); line("A-ctrl-shift-tab")

        // ⌘W then ⌘⇧T: the last 10 closed, newest first, at their place; the 11th is a beep
        c.code.select(0); closeTab(); line("R-close1")
        while !c.code.docs.isEmpty { closeTab() }
        line("R-closed-all")
        for f in ["ios/Sources/VerifyApp/EmailNormalizer.swift", "ios/Sources/VerifyApp/PasswordStrength.swift"] { c.openFile(f); closeTab() }
        c.openFile("ios/Sources/VerifyApp/RegisterViewModel.swift"); c.code.goTo(fileLine: 12); line("R-line")
        closeTab(); line("R-closed11")
        for i in 1...10 { reopen(); line("R-reopen\(i)") }
        reopen(); line("R-reopen11")

        // ⌘⇧T opens the newest closed tab that can open now, and takes only it off: a tab of a project that is gone
        // (put on the list here: the fixture has one project) stays, and with only it left, a beep
        closeTab(); line("R2-close")
        c.closedTabs.append(ClosedTab(pos: PagePos(rel: "README.md", view: .file, line: 1, anchor: nil, projectId: "gone"), diff: .none,
                                      step: nil, changeId: nil))
        line("R2-gone")
        reopen(); line("R2-reopen")
        reopen(); line("R2-none")

        // an untracked file's row opens a message, not the file: back gets nothing from it, ⌘W keeps nothing, and
        // ⌘⇧T never reads the file
        c.selectRel("draft.txt"); c.setFocus(.nav); key("e"); line("U-open")
        c.openFile("jui.config.json"); line("U-back")
        A(); line("U-tab")
        closeTab(); line("U-close")
        reopen(); line("U-reopen")
        say("VFILES U-read read=\(c.code.docs.contains { $0.text.contains("draft text 7") } || c.code.current?.text.contains("draft text 7") == true ? 1 : 0)")

        // I2i: ⇧W ⇧S held open nothing while held, in the screens list (its rows are the same whatever the tree shows).
        // Both clocks move on together, a hundredth of a second at a time (the stop's when due, the key input's turns
        // at their deadlines). Each line: the list, the tab, the stop waiting, and the opens, beeps and back's length
        // since the scenes began
        func heldScenes() {
            c.inputClock = { now }
            func fake(_ ch: String, _ code: UInt16, up: Bool = false, _ m: KeyMods = .shift, at t: Double) {
                now = t
                if let e = KeyFake.key(ch, code: code, m, up: up, window: c.window.windowNumber) { c.window.sendEvent(e) }
            }
            func both(to t: Double) {
                while now < t - 1e-9 {
                    let n = min(t, now + 0.01)
                    while let d = c.input.deadline, d <= n + 1e-9 { clock.advance(max(0, d - now)); now = max(now, d); c.inputTick() }
                    clock.advance(n - now); now = n
                }
            }
            func backNow() -> Int { c.backBy[c.current?.id ?? ""]?.count ?? 0 }
            let base = (opens: vStepOpens, beeps: vStepBeeps, back: backNow())
            func held(_ tag: String) {
                say("VFILES \(tag) sel=\(sel()) tab=\(page(c.code.current)) pending=\(clock.pending ? 1 : 0) opens=\(vStepOpens - base.opens)"
                    + " beeps=+\(vStepBeeps - base.beeps) back=+\(backNow() - base.back)")
            }
            let saved = keymap
            func use(_ m: KeyMap) { keymap = m; c.input = KeyInput(m); c.armInput() }
            key("x")
            guard let app = c.nav.roots.first(where: { $0.app != nil }) else { return }
            c.nav.outline.expandItem(app)
            func from(_ first: Bool) {
                let kids = app.kids().filter { $0.k == .screen }
                if let r = first ? kids.first : kids.last { c.nav.select(r) }
                c.setFocus(.nav)
            }
            // H1: the defaults, ⇧S held 1 s from the first screen: the stop at 0.15 s opens nothing, the repeat goes to
            // the last screen and beeps after it (the stop comes again there: nothing); let go, it opens once
            from(true); now = 0
            fake("S", 1, at: 0); both(to: 0.15); held("H1-0.15")
            both(to: 1); held("H1-1s")
            fake("S", 1, up: true, at: 1); held("H1-up")
            // H2: keys.json's repeat at 2 a second (its "repeat", read as the file's): the stop comes between the
            // repeats, and nothing opens while held; let go, it opens once
            var slow = saved
            slow.timing = KeyTiming.read(["rate": 2, "fastRate": 2], .fps).timing
            use(slow); say("VFILES H2-timing \(keymap.timing.line)")
            from(true); now = 0
            fake("S", 1, at: 0); both(to: 0.4); held("H2-0.4")
            both(to: 1.1); held("H2-1.1")
            fake("S", 1, up: true, at: 1.1); held("H2-up")
            // H3: ⇧S held, then t held (chat.talk, real since I7: an action held, not the step's): its press ends the
            // run and opens at once (03 15.3); ⇧S let go after it opens nothing more
            use(KeyMap.apply(["chat.talk": ["t", "T", "mouse4"]], .fps))
            from(true); now = 0
            fake("S", 1, at: 0); fake("T", 17, at: 0.1); both(to: 0.5); held("H3-held")
            fake("S", 1, up: true, at: 0.5); held("H3-up")
            fake("T", 17, up: true, at: 0.6)
            // H4: ⇧W held from the last screen past its first repeat: nothing opens; let go, it opens at once
            use(saved)
            from(false); now = 0
            fake("W", 13, at: 0); both(to: 0.2); held("H4-held")
            fake("W", 13, up: true, at: 0.22); held("H4-up")
            // I2j: a button. Each line: the list, the tab, the stop waiting, the opens and back's length since M0, and
            // the strip's last two tabs. The window is in front for the scenes (front: the key input takes buttons)
            var mark = (opens: 0, back: 0)
            func btnLine(_ tag: String) {
                let last = c.code.docs.suffix(2).map { page($0) }.joined(separator: "|")
                say("VFILES \(tag) sel=\(sel()) tab=\(page(c.code.current)) pending=\(clock.pending ? 1 : 0) opens=\(vStepOpens - mark.opens)"
                    + " back=+\(backNow() - mark.back) last2='\(last)'")
            }
            func button(_ n: Int, up: Bool = false, at t: Double) {
                now = t
                if let e = KeyFake.button(n, up: up) { c.window.sendEvent(e) }
            }
            c.front = true
            // M: keys.json's mouse6 on file.next too (its bindings read as the file's), after a mouse press ends H4's
            // run: pressed twice, 1 s apart (each let go at once, opened at the stop): one run, the same tab, back once
            let buttons = KeyMap.apply(["file.next": ["S", "shift+down", "mouse6"], "file.prev": ["W", "shift+up", "mouse7"]], .fps)
            use(buttons)
            if let e = NSEvent.mouseEvent(with: .otherMouseDown, location: c.status.convert(NSPoint(x: 4, y: 4), to: nil), modifierFlags: [],
                                          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: c.window.windowNumber, context: nil,
                                          eventNumber: 0, clickCount: 1, pressure: 1) { c.window.sendEvent(e) }
            mark = (vStepOpens, backNow())
            from(true); now = 0
            button(6, at: 0); button(6, up: true, at: 0.05); both(to: 0.3); btnLine("M1")
            button(6, at: 1); button(6, up: true, at: 1.05); both(to: 1.3); btnLine("M2")
            // K: fps's button 5 (history.back) in a run, the list moved and not opened yet: the window ends the run
            // first (unopened), then back acts
            use(saved)
            fake("S", 1, at: 2); fake("S", 1, up: true, at: 2.03); btnLine("K-moved")
            button(5, at: 2.1); button(5, up: true, at: 2.15); btnLine("K-back")
            // M3, M4 (I2k): keys.json's mouse7 on file.prev too: a new run of ⇧W (from the page K went back to), then
            // the button pressed in it: the run goes on (the same tab, back once since M3's mark)
            use(buttons)
            mark = (vStepOpens, backNow())
            fake("W", 13, at: 3); fake("W", 13, up: true, at: 3.03); both(to: 3.3); btnLine("M3")
            button(7, at: 4); button(7, up: true, at: 4.05); both(to: 4.3); btnLine("M4")
            use(saved)
            c.front = nil
            c.inputClock = session
        }

        // I3b (03 15.3): ↑↓ (and k j, fps's w s) with the focus in the left list make a run as ⇧W ⇧S do: nothing opens
        // while the keys go on, the row stopped on does at the stop or the release what it did when selected, in one tab
        // used again. Classic first (its keys made here: KeyMap.apply), then fps (keys.json's). The keys go through the
        // window (KeyFake: a tap is its press and its release), the stop's clock is moved by hand. Each line: the list,
        // the tabs, the tab shown, the one used again, the stop waiting, and the opens and back's length since L-start;
        // on the screens list, the chains a stop set since L-start and the rail's chain
        func listScenes() {
            let saved = keymap
            func use(_ m: KeyMap) { keymap = m; c.input = KeyInput(m); c.armInput() }
            c.inputClock = { now }
            now = 10
            func backNow() -> Int { c.backBy[c.current?.id ?? ""]?.count ?? 0 }
            func press(_ ch: String, _ code: UInt16, _ m: KeyMods = [], up: Bool = false, repeated: Bool = false) {
                now += 0.01
                if let e = KeyFake.key(ch, code: code, m, up: up, repeated: repeated, window: c.window.windowNumber) { c.window.sendEvent(e) }
            }
            func tap(_ ch: String, _ code: UInt16, _ m: KeyMods = []) { press(ch, code, m); press(ch, code, m, up: true) }
            func gap() { clock.advance(0.08) }                 // taps 0.08 s apart: the stop is not reached
            func button(_ n: Int, up: Bool = false) { now += 0.01; if let e = KeyFake.button(n, up: up) { c.window.sendEvent(e) } }
            /// a click on a row: the press handed to the window (which ends a run), then the outline's part of the click
            /// as it does it (the window of a scenario is not shown, and hands the press to no view): the row selected
            /// (its selection's change: onSelect), then its action (single: onActivate)
            func click(_ rel: String) {
                guard let r = (0..<c.nav.outline.numberOfRows).first(where: { (c.nav.outline.item(atRow: $0) as? NavItem)?.rel == rel }),
                      let it = c.nav.outline.item(atRow: r) as? NavItem else { say("VFILES no row \(rel)"); return }
                let rect = c.nav.outline.rect(ofRow: r)
                if let e = NSEvent.mouseEvent(with: .leftMouseDown, location: c.nav.outline.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil),
                                              modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: c.window.windowNumber,
                                              context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { c.window.sendEvent(e) }
                c.nav.outline.selectRowIndexes(IndexSet(integer: r), byExtendingSelection: false)
                c.nav.onActivate?(it)
            }
            var base = (opens: 0, back: 0, chains: 0)
            func ln(_ tag: String) {
                let ri = c.code.reuse.flatMap { r in c.code.docs.firstIndex { $0 === r } }
                say("VFILES \(tag) sel=\(sel()) tabs=\(c.code.docs.count) tab=\(page(c.code.current)) reuse=\(ri.map(String.init) ?? "-")"
                    + " pending=\(clock.pending ? 1 : 0) opens=\(vStepOpens - base.opens) back=+\(backNow() - base.back)")
            }
            func chainLn(_ tag: String) {
                say("VFILES \(tag) sel=\(sel()) tab=\(page(c.code.current)) pending=\(clock.pending ? 1 : 0) opens=\(vStepOpens - base.opens)"
                    + " chains=\(vStepChains - base.chains) chain=\(c.chain?.screen ?? "-")")
            }
            /// the tree, the tabs closed (⌘W: fps's closes the tab only) and one file opened, the list on ios's
            /// ApiClient.swift
            func fresh() {
                use(saved)
                key("z")
                while !c.code.docs.isEmpty { closeTab() }
                c.openFile("web/src/api/ApiClient.ts")
                c.selectRel("ios/Sources/VerifyApp/ApiClient.swift"); c.setFocus(.nav)
            }
            fresh()
            use(KeyMap.apply([:], .classic))
            base = (vStepOpens, backNow(), vStepChains)
            ln("L-start")
            // L1: ↓ ↓ j tapped: the list moves three rows, nothing opens until the stop; then one open, in a new tab (the
            // one used again), back once
            tap("\u{F701}", 125); gap(); tap("\u{F701}", 125); gap(); tap("j", 38); ln("L1-taps")
            clock.advance(0.149); ln("L1-0.149")
            clock.advance(0.001); ln("L1-stop")
            // L2: ↓ held (the OS's repeat): the stop comes while it is held, nothing opens; let go, it opens at once, in
            // the same tab
            press("\u{F701}", 125); clock.advance(0.15); ln("L2-held-stop")
            press("\u{F701}", 125, repeated: true); clock.advance(0.1); ln("L2-held")
            press("\u{F701}", 125, up: true); ln("L2-up")
            // L5: a folder's row stopped on: nothing opens, the tab keeps its file, the run goes on (k back to the file:
            // the same tab)
            tap("\u{F701}", 125); clock.advance(0.15); ln("L5-folder")
            tap("k", 40); clock.advance(0.15); ln("L5-back")
            // an untracked file's row: its message, in the run's tab
            c.selectRel("web/vitest.config.mjs")
            tap("\u{F701}", 125); clock.advance(0.15); ln("L-untracked")
            // L7: Return on the row the list stopped on before the stop: it opens in the run's tab, which becomes an
            // ordinary tab (the focus goes to the code, as Return does); the next ↓ is a new run, in a new tab
            tap("\u{F701}", 125); tap("\r", 36); ln("L7-return")
            c.setFocus(.nav)
            tap("\u{F701}", 125); clock.advance(0.15); ln("L7-new")
            // L6: a click on a row in the middle of a run: the row the keys stopped on is not opened, the clicked row
            // opens at once, the run ends; the next ↑ is a new run, in a new tab
            tap("\u{F700}", 126); ln("L6-moved")
            click("web/vitest.config.mjs"); ln("L6-click")
            tap("\u{F700}", 126); clock.advance(0.15); ln("L6-next")
            // L4: the screens list: a stop on a screen's row sets the rail's chain only (no open, nothing on back); the
            // screens passed do not set it; held, the stop sets nothing, the release does
            tap("s", 1)
            if let app = c.nav.roots.first(where: { $0.app != nil }) { c.nav.outline.expandItem(app); c.nav.select(app) }
            c.setFocus(.nav)
            tap("\u{F701}", 125); clock.advance(0.15); chainLn("L4-first")
            tap("\u{F701}", 125); gap(); tap("j", 38); chainLn("L4-taps")
            clock.advance(0.15); chainLn("L4-stop")
            press("\u{F701}", 125); clock.advance(0.15); chainLn("L4-held")
            press("\u{F701}", 125, up: true); chainLn("L4-up")
            // fps: s ↓ j tapped from a fresh strip, then the button 6 on cursor.down too (keys.json's bindings read as
            // the file's), pressed in the run: it goes on (the same tab)
            fresh()
            ln("L1f-start")
            tap("s", 1); gap(); tap("\u{F701}", 125); gap(); tap("j", 38); clock.advance(0.15); ln("L1f")
            use(KeyMap.apply(["cursor.down": ["s", "down", "j", "mouse6"]], .fps))
            c.front = true
            button(6); button(6, up: true); ln("LM-pressed")
            clock.advance(0.15); ln("LM")
            c.front = nil
            use(saved)
            // L3: ↓ then ⇧S: one run, the same tab
            c.selectRel("ios/Sources/VerifyApp/EmailNormalizer.swift")
            tap("\u{F701}", 125); gap(); tap("S", 1, .shift); ln("L3-moved")
            clock.advance(0.15); ln("L3")
            // L7 (fps): e on the row before the stop: the run's tab becomes ordinary; the next s, a new tab
            tap("w", 13); tap("e", 14); ln("L7f-e")
            c.setFocus(.nav)
            tap("s", 1); clock.advance(0.15); ln("L7f-new")
            // another project's tab in front (a document made here, of another project's id): s opens the row at once,
            // no run (12 2.1: the list's row is the current project's); with that page in front, the next s is a run
            if let p = c.current {
                let d = buildFileDoc(p, rel: "jui.config.json")
                d.projectId = "another"
                c.code.show(d)
            }
            ln("L-foreign-front")
            tap("s", 1); ln("L-foreign")
            tap("s", 1); clock.advance(0.15); ln("L-foreign-next")
            // the changes list made again in the middle of a run (rebuildNav): the next s goes on from the row stopped
            // on, found again by its kind and path; a row with no path is not looked for: the run ends unopened, and s
            // steps from the list's selection (none after the rebuild: the first row) as a new run
            tap("c", 8)
            if let g = (0..<c.nav.outline.numberOfRows).compactMap({ c.nav.outline.item(atRow: $0) as? NavItem })
                .first(where: { $0.k == .gitFile && $0.rel == "ios/Sources/VerifyApp/PasswordStrength.swift" }) { c.nav.select(g) }
            c.setFocus(.nav)
            tap("s", 1); ln("L-C-moved")
            c.rebuildNav(keepExpansion: true); ln("L-C-rebuild")
            tap("s", 1); clock.advance(0.15); ln("L-C-next")
            tap("s", 1); tap("s", 1); ln("L-C-norel")
            c.rebuildNav(keepExpansion: true)
            tap("s", 1); ln("L-C-norel-next")
            clock.advance(0.15); ln("L-C-norel-stop")
            /// a row of the list now, by its kind and path (or screen), selected without onSelect
            func pick(_ k: NavItem.K, _ rel: String? = nil, screen: String? = nil) {
                let rows = (0..<c.nav.outline.numberOfRows).compactMap { c.nav.outline.item(atRow: $0) as? NavItem }
                if let it = rows.first(where: { $0.k == k && (rel == nil || $0.rel == rel) && (screen == nil || $0.screen == screen) }) {
                    c.nav.select(it)
                } else { say("VFILES no row \(k) \(rel ?? screen ?? "-")") }
            }
            func up(_ n: Int) { for i in 0..<n { if i > 0 { gap() }; tap("w", 13) } }
            // I3c: ⇧S and ⇧W, as ↑↓, after the list is made again while the run is on a row with no path: a header (its
            // kind alone would find the first header, at the top). The run first opens EmailNormalizer.ts (its tab is the
            // one used again), then w goes up to the header of the fifth row and stops there (nothing opens). Made
            // again, ⇧S ends the run unopened and steps from the list's selection (none: the first file) as a new run,
            // in a new tab; then the same with ⇧W (none: the last file)
            fresh(); tap("c", 8); c.setFocus(.nav)
            base = (vStepOpens, backNow(), vStepChains)
            pick(.gitFile, "ios/Sources/VerifyApp/PasswordStrength.swift")
            tap("s", 1); clock.advance(0.15); ln("L-CS-open")
            up(6); clock.advance(0.15); ln("L-CS-header")
            c.rebuildNav(keepExpansion: true); ln("L-CS-rebuild")
            tap("S", 1, .shift); ln("L-CS")
            clock.advance(0.15); ln("L-CS-stop")
            up(5); clock.advance(0.15); ln("L-CW-header")
            c.rebuildNav(keepExpansion: true)
            tap("W", 13, .shift); ln("L-CW")
            clock.advance(0.15); ln("L-CW-stop")
            // I3c (the spec's 5.2 and 5.3): the screens list (fps's x). ↓ then ⇧S before the stop: one run, whose stop is
            // the key's that moved the list last: ⇧S's screen opens (its spec page; no stop of the chain). Then a new run
            // (x again ends the one before): ↓ stopped on a screen sets the chain only, then ⇧S's screen opens, the run's
            // first open (opens 1, back 1, a new tab)
            func both(_ tag: String, chain: Bool = true) {
                let ri = c.code.reuse.flatMap { r in c.code.docs.firstIndex { $0 === r } }
                say("VFILES \(tag) sel=\(sel()) tabs=\(c.code.docs.count) tab=\(page(c.code.current)) reuse=\(ri.map(String.init) ?? "-")"
                    + " pending=\(clock.pending ? 1 : 0) opens=\(vStepOpens - base.opens) back=+\(backNow() - base.back)"
                    + " chains=\(vStepChains - base.chains)" + (chain ? " chain=\(c.chain?.screen ?? "-")" : ""))
            }
            func screens() {
                tap("x", 7)
                if let app = c.nav.roots.first(where: { $0.app != nil }) { c.nav.outline.expandItem(app); c.nav.select(app) }
                c.setFocus(.nav)
                base = (vStepOpens, backNow(), vStepChains)
            }
            screens()
            tap("s", 1); gap(); tap("S", 1, .shift); both("LS-moved", chain: false)
            clock.advance(0.15); both("LS")
            screens()
            pick(.screen, screen: "login")
            tap("s", 1); clock.advance(0.15); both("LT-chain")
            tap("S", 1, .shift); clock.advance(0.15); both("LT-open")
            // LU (I3e): the run goes on after a stop that sets the chain only: ⇧S opens A (a new tab, back once), ↓ stops on
            // B (the chain only), ⇧S opens C in the same tab (back no more, the tabs as many)
            screens()
            pick(.screen, screen: "login")
            tap("S", 1, .shift); clock.advance(0.15); both("LU-A")
            tap("s", 1); clock.advance(0.15); both("LU-B")
            tap("S", 1, .shift); clock.advance(0.15); both("LU-C")
            tap("z", 6)
            use(saved)
            c.inputClock = session
        }

        // a board's tab closed and opened again: its page carries the current project (closedPos, as currentPos), so
        // openPage, which refuses another project's page (12 2.1), opens it; the part selected when it closed is the
        // page's anchor, selected again once the model is there (not the part the board opens with: another one is chosen)
        func part(_ tag: String) {
            say("VFILES \(tag) tab=\(page(c.code.current)) part=\(c.code.current.flatMap { c.selectedPartId($0) } ?? "-")")
        }
        func loaded() -> Bool { vLoaded() && c.code.current?.vThen.isEmpty == true }
        guard let app = c.current?.apps.first else { clock.manual = false; done(); return }
        c.openBoard(app: app, screen: "home"); line("B-open")
        vWait(loaded) { [self] in
            part("B-loaded")
            if let d = c.code.current { c.selectPart("vm:onSearchChanged", in: d) }
            part("B-sel")
            closeTab(); line("B-close")
            reopen(); line("B-reopen")
            vWait(loaded) { part("B-reopen-sel"); heldScenes(); listScenes(); clock.manual = false; done() }
        }

    }
}
