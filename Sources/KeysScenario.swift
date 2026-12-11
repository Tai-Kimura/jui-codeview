import AppKit

/// T18 14: the scenarios' wheel events (handed to a view directly, never posted) are made here only, and this is the
/// one place their flags are set: VKEYMAP's pointer steps (turnWheel) and VSTRIP's S-wheelLine (11 5j.11). A phase or a
/// momentum phase goes into the event's own fields, as a trackpad's does. nil when the event cannot be made
func scenarioWheel(_ units: CGScrollEventUnit, _ up: Int32, _ side: Int32, command: Bool, phase: CGScrollPhase? = nil,
                   momentum: CGMomentumScrollPhase? = nil) -> CGEvent? {
    var made: CGEvent?
    func turn(_ name: String, _ flags: CGEventFlags, _ up: Int32, _ side: Int32, _ phase: CGScrollPhase? = nil,
              _ momentum: CGMomentumScrollPhase? = nil) {
        guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: units, wheelCount: 2, wheel1: up, wheel2: side, wheel3: 0) else { return }
        cg.flags = flags
        if let phase { cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue)) }
        if let momentum { cg.setIntegerValueField(.scrollWheelEventMomentumPhase, value: Int64(momentum.rawValue)) }
        made = cg
    }
    turn(command ? "cmd" : "-", command ? .maskCommand : [], up, side, phase, momentum)
    return made
}

// The scenario VKEYMAP (docs/verify/03 10.1, 11.2 T18). It only says what Keys.swift writes out and drives keys through
// the window; it reads no key itself (03 3.5.8).

extension Scenario {
    func vKeymap(_ done: @escaping () -> Void) {
        vBegin()
        if let phase = ProcessInfo.processInfo.environment["V_KEYMAP_PHASE"] { vKeymapPhase(phase, done); return }
        say("VDUMP begin VKEYMAP-grid")
        for l in KeyGrid.lines(KeyResolve.resolve) { say(l) }
        say("VDUMP begin VKEYMAP-table")
        for l in keymap.dumpTable() { say(l) }
        say("VDUMP begin VKEYMAP-wheel")
        vKeymapWheel()
        say("VDUMP begin VKEYMAP-text")
        vKeymapTexts()
        say("VDUMP begin VKEYMAP-probe")
        KeyText.probe = true
        vKeymapTexts()
        KeyText.probe = false
        say("VDUMP begin VKEYMAP-preset")
        for l in KeyGrid.presets() { say(l) }
        say("VDUMP begin VKEYMAP-repeat")
        for l in KeyGrid.repeats() { say(l) }
        say("VDUMP begin VKEYMAP-caps")
        for l in KeyGrid.caps() { say(l) }
        say("VDUMP begin VKEYMAP-hold")
        for l in KeyGrid.holds() { say(l) }
        vKeymapLive(done)
    }

    /// SpecCanvas.wheelWay's table (03 10.3 KEYWHEEL, 11.2 T18 16): runs of events, each run with whether the board
    /// scrolls sideways (side) and the way a gesture before it left (axis), given per run (not carried from the run
    /// before); each event with its own zoom (pointer.zoom's modifiers held on the board, 1 or 0). "-" has no phase (a
    /// mouse wheel); begin is the phase .began (maybegin .mayBegin, change .changed, end .ended, cancel .cancelled),
    /// momentum the momentum phase .changed (mbegin .began, mend .ended, mcancel .cancelled)
    func vKeymapWheel() {
        let runs: [(String, Bool, Int?, [(String, Int, Int, Int)])] = [
            ("cmd-pad", true, 1, [("begin", 1, 0, 0), ("change", 1, 0, 3), ("change", 1, 2, 0), ("change", 1, 1, -2), ("end", 1, 0, 0),
                                  ("mbegin", 1, 0, -2), ("momentum", 1, 0, -1), ("mend", 1, 0, 0)]),
            ("cmd-pad-sideways", true, nil, [("maybegin", 1, 0, 0), ("begin", 1, 4, 1), ("change", 1, 3, 2), ("change", 1, 0, 5), ("end", 1, 0, 0)]),
            ("cmd-after-sideways", true, 1, [("begin", 1, 0, 0), ("change", 1, 0, 3), ("change", 1, 3, 0)]),
            ("cmd-let-go", true, nil, [("begin", 1, 0, 0), ("change", 1, 0, 3), ("change", 0, 0, 2), ("change", 0, 2, 0), ("end", 0, 0, 0),
                                       ("mbegin", 0, 0, 2), ("momentum", 0, 0, 1), ("mend", 0, 0, 0)]),
            ("pad", true, nil, [("begin", 0, 0, 0), ("change", 0, 1, 6), ("change", 0, 3, 0), ("end", 0, 0, 0), ("mbegin", 0, 3, 1),
                                ("momentum", 0, 2, 1), ("mend", 0, 0, 1), ("change", 0, 3, 0)]),
            ("pad-then-cmd", true, nil, [("begin", 0, 0, 0), ("change", 0, 0, 4), ("change", 1, 0, 3), ("end", 1, 0, 0), ("mbegin", 1, 0, 3),
                                         ("momentum", 1, 0, 2), ("mend", 1, 0, 1)]),
            ("pad-maybe", true, 1, [("maybegin", 0, 0, 0), ("cancel", 0, 0, 0)]),
            ("pad-cancel", true, nil, [("begin", 0, 0, 2), ("momentum", 0, 3, 0), ("mcancel", 0, 0, 0)]),
            ("pad-narrow", false, 0, [("begin", 0, 5, 0), ("change", 0, 5, 1)]),
            ("cmd-pad-narrow", false, nil, [("begin", 1, 0, 0), ("change", 1, 0, 3), ("change", 1, 4, 0)]),
            ("wheel", true, 2, [("-", 0, 0, 1), ("-", 0, 1, 0), ("-", 0, 0, 0)]),
            ("cmd-wheel", true, nil, [("-", 1, 0, 1), ("-", 1, -1, 0), ("-", 1, 1, 1)]),
            ("cmd-wheel-narrow", false, nil, [("-", 1, 0, -1), ("-", 1, -1, 0)])]
        let an = { (a: Int?) in a.map { ["v", "h", "z"][$0] } ?? "-" }
        let phase: [String: NSEvent.Phase] = ["begin": .began, "maybegin": .mayBegin, "change": .changed, "end": .ended, "cancel": .cancelled]
        let momentum: [String: NSEvent.Phase] = ["mbegin": .began, "momentum": .changed, "mend": .ended, "mcancel": .cancelled]
        for (name, side, start, events) in runs {
            say("KEYWHEEL \(name) side=\(side ? 1 : 0) axis=\(an(start))")
            var axis = start
            for (i, (kind, zoom, dx, dy)) in events.enumerated() {
                let w = SpecCanvas.wheelWay(phase: phase[kind] ?? [], momentum: momentum[kind] ?? [], dx: CGFloat(dx), dy: CGFloat(dy),
                                            axis: axis, zoom: zoom == 1, sideways: side)
                say("KEYWHEEL \(name) \(i + 1) \(kind) zoom=\(zoom) dx=\(dx) dy=\(dy) -> \(w.route.rawValue) axis=\(an(w.axis))" + (w.begins ? " reset" : ""))
                axis = w.axis
            }
        }
    }

    /// the texts with keys (03 10.3 KEYTEXT), each through the member the screen uses; the sample arguments are made up.
    /// With KeyText.probe the same rows with «id» marks; the help rows then from KeyHints.helpRows() ("<keys> | <desc>"),
    /// otherwise from the help as `?` opens it (keys, a tab, then the words: later-c C3); the help's hint from the opened help either way
    func vKeymapTexts() {
        let probe = KeyText.probe
        let t = { (name: String, s: String) in say("KEYTEXT \(name) \(s)") }
        t("header", KeyHints.header.map { $0.0 + " " + $0.1 }.joined(separator: " | "))
        t("welcome", KeyHints.welcome)
        t("status.pointer", KeyHints.statusPointer ?? "")
        t("status.shown", KeyHints.statusShown)
        t("status.raw", KeyHints.statusRaw)
        t("status.boardMap", VText.boardMapOn)                   // 11 5l
        t("status.freeLook", VText.freeLookOn ?? "")             // 11 5n (no key: an empty text)
        t("status.chatWheel", KeyHints.statusChatWheel)          // 12 14 (no key: an empty text)
        t("status.talkToInput", KeyHints.statusTalkToInput)      // 03 15.10 (I7)
        t("help.talkWhileMoving", KeyHints.helpTalkWhileMoving)  // 03 15.10 (I7; no button or key: an empty text)
        t("bind.api", KeyHints.bind("Sample.swift:12 ほか 2") ?? "")
        t("bind.apiNone", KeyHints.bind("API の定義が見つかりません") ?? "")
        t("bind.none", KeyHints.bind("見つかりません") ?? "")
        t("bind.file", KeyHints.bind("Sample.swift:12") ?? "")
        t("bind.symbol", KeyHints.bind("onSave の宣言") ?? "")
        t("bind.local", KeyHints.bind("スキーマ Sample") ?? "")
        t("chain.section", KeyHints.chainSection)
        t("chain.prev", KeyHints.chainPrev)
        t("overlay.switch", KeyHints.switcher)
        t("overlay.quick", KeyHints.quick)
        t("overlay.find", KeyHints.find)
        t("overlay.pfind", KeyHints.pfind)
        t("overlay.goto", KeyHints.goto)
        t("overlay.peek", KeyHints.closeOnly)
        t("overlay.helpScroll", KeyHints.helpScroll)
        t("overlay.bind", KeyHints.bindList)
        t("overlay.vsession", KeyHints.vsession)
        t("overlay.sessions", KeyHints.sessionBoard)              // I6 (03 15.8; no key for session.board: an empty text)
        c.setFocus(.nav)
        key("?")
        // the layout's line in fps (15.1) as the help shows it, then the rows
        // (15.12: a sequence's space in a description is one that does not break; here a plain one)
        let all = (c.overlay?.bodyText?.string ?? "").replacingOccurrences(of: "\u{a0}", with: " ").replacingOccurrences(of: "\u{2011}", with: "-").split(separator: "\n").filter { !$0.isEmpty }
        for (i, l) in KeyHints.presetLine.enumerated() { t("help.top", probe ? l : (i < all.count ? String(all[i]) : "-")) }
        if probe {
            for (i, r) in KeyHints.helpRows().enumerated() { t(String(format: "help#%02d", i + 1), r.keys + " | " + r.desc) }
        } else {
            // the layout's line and keys.json's notice (03 3.5.6) above the rows are not rows
            // nor is the last input under the rows (15.5): the rows end before it
            for (i, l) in all.dropFirst(KeyHints.helpHead().count).prefix(while: { !$0.hasPrefix(VText.lastInputHead) }).enumerated() {
                t(String(format: "help#%02d", i + 1), String(l))
            }
        }
        // 15.12: with its rows in sight the hint is how to close; the marks are longer than the keys, and so is the list
        // (the rows over the window: overlay.helpScroll above, shown by VHELP-low)
        t("overlay.help", (c.overlay?.bodyOver ?? 0) > 0 ? (c.overlay?.hint.stringValue == KeyHints.helpScroll ? KeyHints.closeOnly : "-") : c.overlay?.hint.stringValue ?? "-")
        key("\u{1b}", code: 53)
        t("dialog.plain", KeyHints.dialogPlain(pick: false))
        t("dialog.plainPick", KeyHints.dialogPlain(pick: true))
        t("dialog.send", KeyHints.dialogPrimary("で送信する", cancel: "でキャンセル", pick: false))
        t("dialog.sendPick", KeyHints.dialogPrimary("で送信する", cancel: "でキャンセル", pick: true))
        t("dialog.again", KeyHints.dialogPrimary("でもう一度送る", cancel: "で閉じる", pick: false))
        t("dialog.merge", KeyHints.dialogPrimary("でマージする", cancel: "でキャンセル", pick: false))
        t("dialog.closed", KeyHints.dialogClosed)
        t("dialog.ended", KeyHints.sessionEnded)
        t("dialog.link", KeyHints.dialogLink)
        t("code.generated", KeyHints.generated("layouts/sample.json"))
        t("code.noTabs", KeyHints.noTabs)
        let tabs = ModeTabs()
        t("mode.tabs", (0..<3).map { tabs.label($0).string }.joined(separator: " | "))
        t("nav.enterUp", KeyHints.navEnterUp ?? "")
        t("nav.enterDiff", KeyHints.navEnterDiff ?? "")
        t("nav.view", KeyHints.navView)
        t("nav.enterOnce", KeyHints.navEnterOnce ?? "")
        t("nav.slotMore", KeyHints.slotMore(3))
        t("nav.slotHead", KeyHints.slotHead(3))
        // K2b: the board, the part, the review, the spec page
        t("board.keys", VText.boardKeys)
        t("part.keys", VText.partKeys)
        t("board.failed", VText.boardFailed("screens/sample.json"))
        t("part.gone", VText.partGone("onSave"))
        t("board.gitFailed", VText.boardGitFailed("screens/sample.json"))
        t("board.noGit", VText.boardNoGit("worktrees/sample"))
        t("part.goneGit", VText.partGoneGit("screens/sample.json"))
        t("tip.navHide", VText.sideNavHide)
        t("tip.navShow", VText.sideNavShow)
        t("tip.railHide", VText.sideRailHide)
        t("tip.railShow", VText.sideRailShow)
        t("cols.nav", VText.colsNav)
        t("cols.rail", VText.colsRail)
        t("hover.changedOnly", VText.hoverButton)
        t("button.changedOnly", VText.changedOnlyKey ?? "")
        t("hover.relatedOnly", VText.hoverRelated)
        t("button.relatedOnly", VText.relatedOnlyKey ?? "")
        t("button.partEnter", VText.partOpenKey ?? "")
        t("hint.part", VText.hintPart ?? "")
        t("hint.toggle", VText.hintToggle ?? "")
        t("hint.spec", VText.hintSpec ?? "")
        t("hint.to", VText.hintTo("Sample.swift:12") ?? "")
        t("hint.detail", VText.hintDetail("onSave") ?? "")
        t("hint.b", VText.hintB("Sample.swift:12", more: 2) ?? "")
        t("hint.bFind", VText.hintBFind ?? "")
        t("hint.t", VText.hintT ?? "")
        t("hint.joined", VText.hintJoin(VText.hintPart, VText.hintB("Sample.swift:12", more: 0), VText.hintT))
        t("board.pick", VText.hintPick ?? "")
        t("panel.back", VText.panelBack ?? "")
        t("more.lines", VText.moreLines(3))
        t("legend.hint", VText.legendHint)
        t("review.kLayer", VReviewText.kLayer("wt-sample", 3))
        t("review.more", VReviewText.requestMore(120))
        t("review.fold", VReviewText.requestFold)
        t("review.status", VReviewText.statusKeys)
        t("review.buttons", [VDecision.approve, .fix, .hold].map { $0.keyLabel ?? "-" }.joined(separator: " | "))
        t("review.hits", VReviewText.hitsHint)
        t("canvas.foldOpen", KeyHints.specFold(open: true, more: 3))
        t("canvas.foldMore", KeyHints.specFold(open: false, more: 3))
        t("canvas.transitions", KeyHints.specTransitionsNote)
        t("canvas.inspector", KeyHints.specInspector("Sample.swift:12"))
        t("canvas.inspectorJSON", KeyHints.specInspector(nil))
        t("spec.methods", KeyHints.specMethodsKeys)
        t("spec.chip", KeyHints.specChip ?? "")
        t("spec.drawn", KeyHints.specDrawn)
        t("spec.include", KeyHints.specInclude)
        t("spec.bindingNote", KeyHints.specBindingNote)
        // 12 1.4, 1.5: the chat panel's (依頼 G), as the screen shows them (keys-b: the status bar's mark, the panel's
        // close, its empty note and the input's hint); with the marks from KeyHints, as the help's rows
        t("chat.mark", probe ? KeyHints.chatMark : c.status.chatMark.stringValue)
        t("chat.close", probe ? KeyHints.chatClose : c.chat.closeLabel.stringValue)
        t("chat.empty", probe ? KeyHints.chatEmpty : c.chat.emptyField.stringValue)
        t("chat.hint", probe ? KeyHints.chatHint : c.chat.input.hint)
    }

    /// one phase with a keys.json (03 3.5.6, 11.2 T18 9-14): what was read, its problems, the table, then the phase's steps
    func vKeymapPhase(_ phase: String, _ done: @escaping () -> Void) {
        say("VERIFY keymap: read=\(keymap.readAs)")
        for p in keymap.problems { say("VERIFY keymap problem=\(p.code) id=\(p.idWord) chord=\(p.chordWord) text='\(p.text)'") }
        say("VDUMP begin VKEYMAP-table")
        for l in keymap.dumpTable() where l.hasPrefix("KEYTABLE ") { say(l) }
        say("VDUMP begin VKEYMAP-phase")
        let esc = { self.key("\u{1b}", code: 53) }
        let body = { (self.c.overlay?.bodyText?.string ?? "").components(separatedBy: "\n") }
        switch phase {
        case "errors":
            c.setFocus(.nav)
            key("?")
            for l in body().prefix(while: { !$0.isEmpty }) { say("VERIFY keymap notice '\(l)'") }
            esc()
            done()
        case "rebind":
            specOpen(cfg.str("VERIFY.spec"), line: nil)
            vState("KEYMAP-rebind-0")
            key("g"); vState("KEYMAP-rebind-1-g")
            key("G")
            vWait({ self.vLoaded() }) {
                self.vState("KEYMAP-rebind-2-G")
                self.key("?")
                let rows = body().filter { !$0.isEmpty }
                say("KEYTEXT help#17 " + (rows.count > 16 ? rows[16] : "-"))
                self.vState("KEYMAP-rebind-3-help")
                self.key("x"); self.vState("KEYMAP-rebind-4-x")
                self.key("?"); self.vState("KEYMAP-rebind-5-help")
                self.key("q"); self.vState("KEYMAP-rebind-6-q")
                esc(); self.vState("KEYMAP-rebind-7-esc")
                self.key("G"); self.vState("KEYMAP-rebind-8-G")
                // review, dialog and canvas through the resolve only: perform is not called, the clipboard not touched
                for (ctx, k) in [("page.code.review", "'A'"), ("page.code.review", "'a'"), ("dialog", "'z'"), ("dialog", "'y'"),
                                 ("canvas", "end"), ("canvas", "pagedown")] { say(KeyGrid.match(ctx, k, "plain")) }
                done()
            }
        case "texts":                    // 03 3.5.5 with keys moved (T18 13a-13g): the labels, every text, then with marks
            say("VDUMP begin VKEYMAP-labels")
            for l in keymap.dumpTable() where l.hasPrefix("KEYLABEL ") { say(l) }
            say("VDUMP begin VKEYMAP-text")
            vKeymapTexts()
            say("VDUMP begin VKEYMAP-probe")
            KeyText.probe = true
            vKeymapTexts()
            KeyText.probe = false
            done()
        case "statedir":
            specOpen(cfg.str("VERIFY.spec"), line: nil)
            key("g")
            vWait({ self.vLoaded() }) { self.vState("KEYMAP-statedir-1-g"); done() }
        case "pointer":                  // 03 3.5.7: the modifiers matched, ⌘-click no more, ⌥⌘-click as b, ⌘ with the wheel
            // pointer.jump (cmd+opt+click) against clicks made here, not sent: more modifiers held still match
            for (name, flags) in [("cmd", NSEvent.ModifierFlags.command), ("cmd+opt", [.command, .option]),
                                  ("cmd+opt+shift", [.command, .option, .shift])] {
                let e = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                                           context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
                say("VERIFY pointer match flags=\(name) -> \(e.map { keymap.pointer(.pointerJump, $0) } ?? false)")
            }
            // 11 5k: pointer.panel (opt+rightclick) against presses made here, not sent: the other button, or ⌃ with the left one
            for (left, name, flags) in [(false, "-", NSEvent.ModifierFlags()), (false, "opt", [.option]), (false, "cmd+opt", [.command, .option]),
                                        (true, "opt", [.option]), (true, "ctrl+opt", [.control, .option])] {
                let e = NSEvent.mouseEvent(with: left ? .leftMouseDown : .rightMouseDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                           windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
                say("VERIFY pointer panel type=\(left ? "left" : "right") flags=\(name) -> \(e.map { keymap.pointer(.pointerPanel, $0) } ?? false)")
            }
            let method = cfg.str("VERIFY.method")
            vOpenBoard(cfg.str("VERIFY.spec")) {
                self.vSelect(method)
                self.vState("KEYMAP-pointer-0")
                self.key("b"); self.vState("KEYMAP-pointer-1-b")      // a file page: vLoaded stays false, so no wait
                esc(); self.key("[")
                self.vWait({ self.vLoaded() }) {
                    self.vState("KEYMAP-pointer-2-back")
                    guard let (_, v, vp) = self.vNow, let pid = vp.screen?.parts.first(where: { $0.name == method })?.id,
                          let item = vp.partItem[pid] else { say("VERIFY no part \(method)"); done(); return }
                    let r = v.items[item].rect
                    let q = self.vCanvasPoint(NSPoint(x: r.minX + 10, y: r.minY + 10))
                    let hit = { say("VERIFY pointer hit=\(self.c.code.spec.canvas.hit(q) == item ? "same" : "other")") }
                    hit(); self.vClick(q, mods: .command); self.vState("KEYMAP-pointer-3-cmdclick")
                    hit(); self.vClick(q, mods: [.command, .option]); self.vState("KEYMAP-pointer-4-optcmdclick")
                    esc()
                    self.key("?")
                    let rows = Array(body().filter { !$0.isEmpty }.dropFirst(KeyHints.helpHead().count))   // nor is keys.json's notice a row
                    say("KEYTEXT help#08 " + (rows.count > 7 ? rows[7] : "-"))
                    // 11 5k: the help's row of pointer.panel (after D's Esc row), found by its key as this input shows it
                    let pk = KeyText.k(.pointerPanel) ?? "-"
                    if let n = rows.firstIndex(where: { $0.hasPrefix(pk) }) { say(String(format: "KEYTEXT help#%02d ", n + 1) + rows[n]) }
                    else { say("KEYTEXT help#-- no pointer.panel row") }
                    esc()
                    // the board's zoom: a wheel turn handed to the board itself, alone and with ⌘; when the zoom has
                    // come, a sideways turn with ⌘ (a mouse wheel with ⇧) from the left end, which scrolls the board
                    // and leaves the zoom. Then a trackpad's gestures the same way (the phases in the CGEvent's fields,
                    // amounts in pixels): a ⌘ gesture zooms and keeps zooming when it turns sideways, its momentum does
                    // not zoom; a gesture's start drops the zoom's rest; a notch the other way after a rest is one step
                    // back at once. Each event is put at one place, the middle of what the board shows (p), not where
                    // the real pointer is: the zoom keeps that place still. at= is where the board got it
                    self.key("[")
                    self.vWait({ self.vLoaded() }) {
                        let cv = self.c.code.spec.canvas, z0 = cv.targetPct
                        func turnWheel(_ name: String, _ command: Bool, _ up: Int32, _ side: Int32, _ phase: CGScrollPhase? = nil,
                                       _ momentum: CGMomentumScrollPhase? = nil) {
                            let pad = phase != nil || momentum != nil
                            guard let cg = scenarioWheel(pad ? .pixel : .line, up, side, command: command, phase: phase, momentum: momentum),
                                  let top = NSScreen.screens.first?.frame.maxY
                            else { say("VERIFY pointer wheel flags=\(name) no event"); return }
                            // the window's point on purpose, not the screen's: an event handed to the view directly has
                            // no window (e.window is nil), so its locationInWindow is the CGEvent's place in the screen's
                            // points (y turned to count from the bottom of the first screen) with no window's origin taken
                            // off. So the place given is wp, its y turned the other way to the CGEvent's top-left form, and
                            // the view reads p. The screen's point here puts at= off p by the window's origin: T18 red
                            let p = NSPoint(x: cv.visibleRect.midX, y: cv.visibleRect.midY)
                            let wp = cv.convert(p, to: nil)
                            cg.location = CGPoint(x: wp.x, y: top - wp.y)
                            let z = cv.targetPct, x = cv.v?.offsetX ?? -1
                            var at = "-", got = ""
                            if let e = NSEvent(cgEvent: cg) {
                                let q = cv.convert(e.locationInWindow, from: nil)
                                at = abs(q.x - p.x) <= 0.5 && abs(q.y - p.y) <= 0.5 ? "p" : "(\(q.x), \(q.y)) not p (\(p.x), \(p.y))"
                                // what the board is handed: the phases and the amounts as it reads them
                                let pn = { (f: NSEvent.Phase) -> String in
                                    let n = [(NSEvent.Phase.began, "began"), (.stationary, "stationary"), (.changed, "changed"), (.ended, "ended"),
                                             (.cancelled, "cancelled"), (.mayBegin, "maybegin")].filter { f.contains($0.0) }.map { $0.1 }
                                    return n.isEmpty ? "-" : n.joined(separator: "+")
                                }
                                if pad {
                                    got = " got=\(pn(e.phase))/\(pn(e.momentumPhase)) precise=\(e.hasPreciseScrollingDeltas ? 1 : 0)"
                                        + " dx=\(e.scrollingDeltaX) dy=\(e.scrollingDeltaY)"
                                }
                                cv.scrollWheel(with: e)
                            }
                            say("VERIFY pointer wheel flags=\(name) zoom=\(z) -> \(cv.targetPct)" + (side == 0 && !pad ? "" : " x=\(x) -> \(cv.v?.offsetX ?? -1)")
                                + " at=\(at)" + got)
                        }
                        turnWheel("-", false, 1, 0)
                        turnWheel("cmd", true, 1, 0)
                        self.vWait({ VZoom.pct != z0 }) {
                            say("VERIFY pointer zoomed \(VZoom.pct)")
                            cv.relayoutIfNeeded()
                            cv.setOffsetX(0)
                            turnWheel("cmd+sideways", true, 0, -1)
                            // a ⌘ gesture: up zooms one step; sideways later in it stays in the zoom (x does not move);
                            // its momentum does nothing
                            turnWheel("cmd+began", true, 0, 0, .began)
                            turnWheel("cmd+changed", true, 10, 0, .changed)
                            turnWheel("cmd+changed-sideways", true, 0, 5, .changed)
                            turnWheel("cmd+ended", true, 0, 0, .ended)
                            turnWheel("cmd+momentum-began", true, 10, 0, nil, .begin)
                            turnWheel("cmd+momentum-ended", true, 0, 0, nil, .end)
                            // a rest of 0.9 step: the next gesture's start drops it, so 0.2 step does not zoom
                            cv.zoomAcc = 0.9
                            turnWheel("cmd+began", true, 0, 0, .began)
                            turnWheel("cmd+changed", true, 2, 0, .changed)
                            // a notch down with that gesture's rest (0.2) left: one step back at once
                            turnWheel("cmd+down", true, -1, 0)
                            // the notch dropped the rest: ⌘ changed (up 9) with no began after it is 0.9 of a step
                            turnWheel("cmd+changed-after-notch", true, 9, 0, .changed)
                            // a zoom gesture carried to a page that is not the board (g closes the board): changed
                            // (down 10) scrolls that page up and down
                            self.key("g")
                            self.vWait({ cv.v != nil && cv.v?.verify?.isBoard != true }) {
                                cv.scrollAxis = 2
                                let y = cv.v?.offsetY ?? -1
                                turnWheel("changed-off-board", false, -10, 0, .changed)
                                // how far it went down (where the page starts is not fixed: the spec page keeps its place)
                                say("VERIFY pointer off-board moved=\((cv.v?.offsetY ?? -1) - y)")
                                done()
                            }
                        }
                    }
                }
            }
        case "fps":                      // 15.1: keys.json's preset fps, the grid, the table, every text, then with marks
            say("VDUMP begin VKEYMAP-grid")
            for l in KeyGrid.lines(KeyResolve.resolve) { say(l) }
            say("VDUMP begin VKEYMAP-fulltable")
            for l in keymap.dumpTable() { say(l) }
            say("VDUMP begin VKEYMAP-text")
            vKeymapTexts()
            say("VDUMP begin VKEYMAP-probe")
            KeyText.probe = true
            vKeymapTexts()
            KeyText.probe = false
            // a key held down through the window (3.6 of I): the OS's repeat of g (board.toggle) does nothing, g once
            // opens the board
            say("VDUMP begin VKEYMAP-held")
            specOpen(cfg.str("VERIFY.spec"), line: nil)
            c.setFocus(.code)
            vState("KEYMAP-fps-0")
            key("g", repeated: true)
            vState("KEYMAP-fps-1-g-held")
            key("g")
            vWait({ self.vLoaded() }) { self.vState("KEYMAP-fps-2-g"); done() }
        // 15.11, 15.12: the preset vim, emacs or wordstar as fps above, the sequences alone, then through the window
        case "vim", "emacs", "wordstar":
            say("VDUMP begin VKEYMAP-grid")
            for l in KeyGrid.lines(KeyResolve.resolve) { say(l) }
            say("VDUMP begin VKEYMAP-fulltable")
            for l in keymap.dumpTable() { say(l) }
            say("VDUMP begin VKEYMAP-text")
            vKeymapTexts()
            say("VDUMP begin VKEYMAP-probe")
            KeyText.probe = true
            vKeymapTexts()
            KeyText.probe = false
            say("VDUMP begin VKEYMAP-seqs")
            switch phase { case "vim": vKeymapSeqs(); case "emacs": vEmacsSeqs(); default: vWordstarSeqs() }
            say("VDUMP begin VKEYMAP-live")
            switch phase { case "vim": vKeymapVim(done); case "emacs": vEmacs(done); default: vWordstar(done) }
        case "repeat":                   // I 3.6: fps's repeat speed as keys.json's "repeat" left it
            say("KEYTIMING " + keymap.timing.line)
            done()
        default:                         // files: the lines above only
            done()
        }
    }

    /// 15.11: the key input alone with vim's keys: presses made here (KeyFake), each line the press, what it decided and
    /// the keys waiting after it (SeqBench)
    func vKeymapSeqs() {
        let b = SeqBench(.vim)
        let nav = KeyContext.page(.nav, .none), review = KeyContext.page(.code, .review), board = KeyContext.page(.code, .board)
        b.scene("done")                    // each whole sequence acts once; ⇧ of T and the Ctrl held through Ctrl-W Ctrl-W
        b.press("g", 5, nav); b.press("g", 5, nav)
        b.press("g", 5, nav); b.press("t", 17, nav)
        b.press("g", 5, nav); b.press("T", 17, nav, .shift)
        b.press("w", 13, nav, .ctrl); b.press("w", 13, nav)
        b.press("w", 13, nav, .ctrl); b.press("w", 13, nav, .ctrl)
        b.press("]", 30, nav); b.press("c", 8, nav)
        b.press(" ", 49, nav); b.press("\t", 48, nav)
        b.press(" ", 49, nav); b.press("3", 20, nav)
        b.scene("review")                  // the second key of one never acts alone: z a is the fold, not the approval
        b.press("z", 6, review); b.press("a", 0, review)
        b.press("a", 0, review); b.press("d", 2, review); b.press("u", 32, review); b.press("q", 12, review)
        b.press(" ", 49, review); b.press("a", 0, review)
        b.press(" ", 49, nav); b.press("a", 0, nav)
        b.press("d", 2, review, .ctrl); b.press("u", 32, review, .ctrl)
        b.scene("given up")                // Esc, a key that does not go on (it acts on nothing), ⌘Q, another page in front
        b.press("g", 5, nav); b.press("\u{1b}", 53, nav); b.press("\u{1b}", 53, nav)
        b.press("g", 5, nav); b.press("x", 7, nav); b.press("x", 7, nav)
        b.press(" ", 49, nav); b.press("q", 12, nav, .cmd); b.press("q", 12, nav, .cmd)
        b.press(" ", 49, nav); b.press("b", 11, board); b.press("b", 11, board)
        // the same focus: a page with keys of its own takes the key; one with the same keys (in a list, every one) goes on
        b.press(" ", 49, .page(.code, .file)); b.press("a", 0, review); b.press("a", 0, review)
        b.press("]", 30, .page(.code, .file)); b.press("c", 8, .page(.code, .diff))
        b.press("]", 30, .page(.nav, .file)); b.press("f", 3, .page(.nav, .review))
        b.press(" ", 49, nav); b.press("p", 35, nav, busy: true); b.press("p", 35, nav)
        b.press("g", 5, nav); b.send("mouse5", KeyFake.button(5), nav); b.send("mouse5 up", KeyFake.button(5, up: true), nav)
        b.press("g", 5, nav); b.note("away", b.inp.away("resign"), false); b.press("g", 5, nav)
        b.scene("held")                    // the OS's repeat of a key held: gg is g pressed twice; a whole one's last key once
        b.send("g", KeyFake.key("g", code: 5), nav); b.send("g repeat", KeyFake.key("g", code: 5, repeated: true), nav)
        b.send("g up", KeyFake.key("g", code: 5, up: true), nav); b.send("g", KeyFake.key("g", code: 5), nav)
        b.send("g repeat", KeyFake.key("g", code: 5, repeated: true), nav); b.send("g up", KeyFake.key("g", code: 5, up: true), nav)
        b.send("ctrl+d", KeyFake.key("d", code: 2, .ctrl), nav); b.send("ctrl+d repeat", KeyFake.key("d", code: 2, .ctrl, repeated: true), nav)
        b.send("ctrl+d up", KeyFake.key("d", code: 2, .ctrl, up: true), nav)
        b.scene("pair")                    // Tab waiting for its hold (session.board): a sequence's first key ends it as Tab alone
        b.send("tab", KeyFake.key("\t", code: 48), nav); b.press("g", 5, nav); b.press("g", 5, nav)
        b.scene("other places")            // a list, the dialog, the chat's input: no sequence begins there
        for (ctx, name) in [(KeyContext.overlay(typing: false), "list"), (.overlay(typing: true), "typing"), (.dialog(executing: false), "dialog"),
                            (.chat(box: false), "chat")] {
            say("KEYSEQ in \(name)")
            b.press("g", 5, ctx); b.press(" ", 49, ctx); b.press("d", 2, ctx, .ctrl)
        }
        b.scene("modifier")                // ⌥ alone while one waits does not begin board.freeLook
        b.press("g", 5, board); b.send("opt down", KeyFake.mods(.opt), board); b.note("the timer", b.inp.advance(to: b.t + 1, board, busy: false), false)
        b.send("opt up", KeyFake.mods([]), board); b.press("g", 5, board)
    }

    /// 15.11: vim's keys through the window: what a sequence shows in the status bar and what it does, the half pages,
    /// the folds, the list session.list leaves open, and what moves the focus or a window while one waits
    func vKeymapVim(_ done: @escaping () -> Void) {
        func bar(_ what: String) { say("KEYLIVE \(what) bar=\"" + (c.input.waiting == nil ? "-" : c.status.label.stringValue) + "\"") }
        func page() -> String {
            let d = c.code.current
            return "\((d?.rel as NSString?)?.lastPathComponent ?? "-") line=\(c.code.text.caretLine + 1) focus=\(c.focus) overlay=\(c.overlay?.kind ?? "-")"
        }
        func at(_ what: String) { say("KEYLIVE \(what) " + page()) }
        let ctrl = { (ch: String, code: UInt16) in self.key(ch, code: code, mods: .control) }
        specOpen(cfg.str("VERIFY.spec"), line: nil)
        c.setFocus(.code)
        for p in ["g", " ", "z", "]", "["] { key(p, code: p == " " ? 49 : 0); bar("\(p == " " ? "space" : p)"); key("\u{1b}", code: 53); bar("esc") }
        ctrl("w", 13); bar("ctrl+w"); key("\u{1b}", code: 53)
        // the focus moved, a list opened and the mouse pressed while one waits
        key(" ", code: 49); c.setFocus(.nav); bar("focus"); key("\u{1b}", code: 53); c.setFocus(.code)
        key(" ", code: 49); c.openQuick(); bar("window"); key("\u{1b}", code: 53); at("closed")
        // a button no action has, through the window: made and handed to it, not posted
        key(" ", code: 49)
        for up in [false, true] { if let e = KeyFake.button(6, up: up) { c.window.sendEvent(e) } }
        bar("mouse")
        // words that came while one waited are shown after it, and go at the next key; those seen before go at its first
        let word = { (w: String) in self.c.status.label.stringValue.contains(w) }
        c.slotNote("slot-0", warn: false); key("g"); c.followNote("word-1"); c.slotNote("slot-1", warn: false); key("\u{1b}", code: 53)
        say("KEYLIVE words after esc old=\(word("slot-0")) follow=\(word("word-1")) slot=\(word("slot-1"))")
        key("g"); c.followNote("word-2"); c.slotNote("slot-2", warn: false); key("g")
        say("KEYLIVE words after gg old=\(word("slot-1")) follow=\(word("word-2")) slot=\(word("slot-2"))")
        key("j"); say("KEYLIVE words after j follow=\(word("word-2")) slot=\(word("slot-2"))")
        // the review's page another than the one Space was pressed on: the key is taken and decides nothing
        let seen = c.code.current, fakeReview = { (id: String) in
            let d = messageDoc(id, [id]); d.view = .review(id); self.c.code.showTransient(d); self.c.setFocus(.code)
        }
        var beeps = 0
        let hook = recBeepHook
        recBeepHook = { beeps += 1 }
        fakeReview("one"); key(" ", code: 49); fakeReview("two"); key("a")
        say("KEYLIVE another review beeps=\(beeps) waiting=\(c.input.waiting != nil) last=\(VText.lastInput(c.lastInput?.0, c.lastInput?.1?.rawValue))")
        recBeepHook = hook
        if let d = seen { c.code.show(d) }
        key("g"); key("x"); key("?")
        say("KEYLIVE help " + ((c.overlay?.bodyText?.string ?? "").components(separatedBy: "\n").last ?? "-")); key("q"); at("q closes the help")
        key("q"); at("q alone")
        // the code's text: G gg, half pages and back
        let file = cfg.str("VERIFY.longFile")
        c.openFile(file); c.setFocus(.code)
        vWait({ self.c.code.current?.rel == file }) { [self] in
            let half = max(1, Int(c.code.scroll.contentView.bounds.height / Fonts.lineH / 2)), n = c.code.current?.lineCount ?? 0
            let line = { self.c.code.text.caretLine }
            let top = { Int((self.c.code.scroll.contentView.bounds.minY / Fonts.lineH).rounded()) }
            key("g"); key("g"); at("gg")
            ctrl("d", 2); say("KEYLIVE half down caret=\(line() == min(n - 1, half)) scrolled=\(top() == min(half, top()) && top() > 0)")
            ctrl("u", 32); say("KEYLIVE half up caret=\(line() == 0) top=\(top())")
            ctrl("u", 32); say("KEYLIVE half up at the top caret=\(line())")
            key("G", mods: .shift); say("KEYLIVE G last=\(line() == n - 1)")
            ctrl("d", 2); say("KEYLIVE half down at the end last=\(line() == n - 1)")
            // the caret at its height in the window; scrolled out of sight by the wheel, the one of the edge
            let clip = c.code.scroll.contentView
            key("g"); key("g"); key("j"); key("j"); ctrl("d", 2); say("KEYLIVE half down from line 3 top=\(top() == half) caret=\(line() == half + 2)")
            let wheel = { (row: Int) in
                self.c.code.text.tlm.textViewportLayoutController.layoutViewport()          // drawn before the wheel turns
                clip.scroll(to: NSPoint(x: 0, y: CGFloat(row) * Fonts.lineH)); self.c.code.scroll.reflectScrolledClipView(clip)
            }
            // the wheel before gg was drawn: what gg asked to be shown moves first, not after the half page
            key("g"); key("g"); clip.scroll(to: NSPoint(x: 0, y: 60 * Fonts.lineH)); ctrl("d", 2)
            say("KEYLIVE half down before gg is drawn moved=\(top() >= half) caret=\(line() == top())")
            key("g"); key("g"); wheel(60); ctrl("d", 2); say("KEYLIVE half down after the wheel top=\(top() == 60 + half) caret=\(line() == 60 + half)")
            key("G", mods: .shift); wheel(60); ctrl("u", 32); say("KEYLIVE half up after the wheel top=\(top() == 60 - half) caret in sight=\(line() >= top() && line() < top() + 2 * half + 1)")
            vKeymapWrapped(half, ctrl)
            // the list: folds opened and closed, the one a row is in closed from inside, half of the rows
            key("t"); c.setFocus(.nav)
            let o = c.nav.outline
            let row = { (it: NavItem?) in it.map { ($0.rel as NSString?)?.lastPathComponent ?? "-" } ?? "-" }
            func list(_ what: String) {
                say("KEYLIVE \(what) row=\(row(c.nav.selected)) open=\(c.nav.selected.map { o.isItemExpanded($0) } ?? false)")
            }
            if let dir = c.nav.roots.first(where: { $0.k == .dir && $0.expandable }) {
                o.collapseItem(dir); c.nav.select(dir); list("list")
                key("z"); key("o"); list("zo"); key("z"); key("o"); list("zo again")
                key("j"); say("KEYLIVE j inside=\((o.parent(forItem: c.nav.selected) as? NavItem) === dir)")
                if let it = c.nav.selected, o.isItemExpanded(it) { o.collapseItem(it) }
                key("z"); key("c"); list("zc"); key("z"); key("c"); list("zc again"); key("z"); key("a"); list("za")
            } else { say("KEYLIVE list no folder") }
            key("g"); key("g"); let r0 = o.selectedRow, rows = o.numberOfRows
            ctrl("d", 2); say("KEYLIVE list half down=\(o.selectedRow - r0 == min(rows - 1, c.nav.halfRows))")
            ctrl("u", 32); say("KEYLIVE list half up=\(o.selectedRow == r0)")
            let rh = o.rowHeight; o.rowHeight = rh * 5                 // the rows' own heights (the list's delegate) stay
            say("KEYLIVE list half is of the rows shown=\(abs(c.nav.halfRows * 2 - min(rows, Int(o.visibleRect.height / o.rect(ofRow: 0).height))) <= 1)")
            o.rowHeight = rh
            c.fileStepInterrupt(keep: false)
            // ]f ]f: what the first stopped on does not open while the second waits
            c.stepClock.manual = true
            let shown = { (self.c.code.current?.rel as NSString?)?.lastPathComponent ?? "-" }, first = shown()
            key("]"); key("f"); let one = row(c.nav.selected); key("]"); c.stepClock.advance(1)
            say("KEYLIVE ]f ] opened=\(shown() != first) waiting=\(c.input.waiting != nil)")
            key("f"); let two = row(c.nav.selected); c.stepClock.advance(1)
            say("KEYLIVE ]f ]f steps=\(one != two) opened=\(shown() == two)")
            key("]"); key("f"); key("]"); c.stepClock.advance(1); key("\u{1b}", code: 53); c.stepClock.advance(1)
            say("KEYLIVE ]f ] esc opened=\(shown() == row(c.nav.selected))")
            c.stepClock.manual = false
            // a spec's page: half of what is shown, the selection as it was; a fold opened and closed
            specOpen(cfg.str("VERIFY.large"), line: nil); c.setFocus(.code)
            let cv = c.code.spec.canvas
            cv.setOffset(0)
            let sel = cv.v?.sel
            ctrl("d", 2); say("KEYLIVE figure half down=\(cv.v?.offsetY == cv.bounds.height / 2) sel=\(cv.v?.sel == sel)")
            ctrl("u", 32); say("KEYLIVE figure half up=\(cv.v?.offsetY == 0)")
            if let v = cv.v, let i = v.items.firstIndex(where: { $0.toggles >= 0 }) {
                let fold = v.items[i].toggles
                c.code.spec.select(i)
                var beeps = 0
                let hook = recBeepHook
                recBeepHook = { beeps += 1 }
                defer { recBeepHook = hook }
                let open = { (what: String) in say("KEYLIVE figure \(what) open=\(!self.c.code.spec.folded(fold)) beeps=\(beeps)") }
                open("fold"); key("z"); key("c"); open("zc"); key("z"); key("c"); open("zc again"); key("z"); key("o"); open("zo")
                key("z"); key("o"); open("zo again"); key("z"); key("a"); open("za")
            } else { say("KEYLIVE figure no fold") }
            specOpen(cfg.str("VERIFY.spec"), line: nil)
            key(" ", code: 49); key("b")                // vOpenBoard's g begins a sequence in vim
            vWait({ self.vLoaded() }) { [self] in
                let board = { self.vNow?.2.isBoard == true }
                say("KEYLIVE space b board=\(board())")
                key(" ", code: 49); bar("space on the board"); key("b"); say("KEYLIVE space b again board=\(board())")
                // the session list: up until Esc (no release closes it)
                key(" ", code: 49); key("s"); at("space s")
                say("KEYLIVE sessions held=\(c.sessionBoardOpened != nil) hint=\"\(c.overlay?.hint.stringValue ?? "-")\"")
                key("\u{1b}", code: 53); at("esc")
                key(" ", code: 49); key("p"); at("space p"); key("\u{1b}", code: 53)
                key(" ", code: 49); key("c"); at("space c"); c.setFocus(.code)
                key(" ", code: 49); c.setFocus(.chat); bar("the chat's input"); c.setFocus(.code)
                vKeymapProjects { say("VDUMP end"); done() }
            }
        }
    }

    /// 15.11: ]p ]p with the first switch (0.3 s) landing between the second ] and its p, and the page that project was
    /// left on shown after the p: it moves two projects on; and gt after ]p acts in the project switched to
    func vKeymapProjects(_ done: @escaping () -> Void) {
        guard let a = c.current else { say("KEYLIVE projects none"); done(); return }
        for n in ["b", "c"] { c.projects.append(Project(id: a.id + "-" + n, name: n + "/", displayRoot: a.displayRoot, root: a.root, jsonui: a.jsonui)) }
        let all = c.projects, name = { (p: Project?) in p.flatMap { q in all.firstIndex { $0 === q } }.map { ["a", "b", "c"][$0 % 3] } ?? "-" }
        c.places.note(a.id + "-b", app: nil, VPlace(view: "file", path: cfg.str("VERIFY.spec"), line: 2))
        c.switchSettle.fakeNow = 0
        func line(_ what: String) { say("KEYLIVE \(what) project=\(name(c.current)) next=\(name(c.pendingProject)) waiting=\(c.input.waiting != nil) last=\(VText.lastInput(c.lastInput?.0, c.lastInput?.1?.rawValue))") }
        key("]"); key("p"); line("]p"); c.switchSettle.advance(0.2); key("]"); c.switchSettle.advance(0.1); line("]p ] 0.3 s")
        key("p"); line("]p ]p")                          // before the load of b lands (it ends on this thread)
        vWait({ self.c.current?.table != nil }) { [self] in
            line("b loaded, its page shown=\(c.code.current?.projectId == a.id + "-b")"); c.switchSettle.advance(0.3); line("0.3 s")
            vWait({ self.c.current?.table != nil }) { [self] in
                key("]"); key("p"); key("g"); c.switchSettle.advance(0.3); line("]p g 0.3 s"); key("t"); line("gt"); c.switchSettle.advance(0.3); line("0.3 s")
                c.switchSettle.fakeNow = nil
                done()
            }
        }
    }
    /// 15.11: the half pages in a page whose lines wrap (one of them longer than the window): each press moves the text half
    /// of what is shown and no more, down to the last line and back, the caret in sight or its line across the window
    func vKeymapWrapped(_ half: Int, _ ctrl: (String, UInt16) -> Void) {
        let words = { (n: Int) in String(repeating: "word ", count: n) }
        func fresh(_ lines: [String]? = nil) {
            let d = messageDoc("wrapped", lines ?? (0..<40).map { $0 == 12 ? words(3000) : words(120) })
            d.wrap = true
            c.code.showTransient(d); c.setFocus(.code)
        }
        let text = c.code.text, clip = c.code.scroll.contentView
        // the rows above each line, from a page laid out whole; the pages walked are laid out as they are shown
        fresh()
        var above: [Int: Double] = [:], sum = 0.0
        for f in text.lineFrames(in: NSRect(x: 0, y: 0, width: 1, height: 1e7)) { above[f.0] = sum; sum += Double(f.2 / Fonts.lineH) }
        func at() -> Double {
            guard let f = text.lineFrames(in: clip.bounds).first else { return -1 }
            return (above[f.0] ?? -1) + Double((clip.bounds.minY - f.1) / Fonts.lineH)
        }
        func walk(_ name: String, _ ch: String, _ code: UInt16, to end: Int) {
            var odd: [String] = [], n = 0, hidden = 0, p = at()
            while text.caretLine != end, n < 200 {
                ctrl(ch, code); n += 1
                let q = at(), moved = abs(q - p)
                p = q
                let edge = ch == "d" && clip.bounds.maxY >= text.frame.height - 1
                if abs(moved - Double(half)) > 0.1, !edge, text.caretLine != end { odd.append(String(format: "%d:%.1f", n, moved)) }
                if !text.lineFrames(in: clip.bounds).contains(where: { $0.0 == text.caretLine }) { hidden += 1 }
            }
            say("KEYLIVE wrapped \(name) end=\(text.caretLine == end) enough=\(Double(n * half) < sum + Double(6 * half)) odd=\(odd.prefix(8)) hidden=\(hidden)")
        }
        fresh()
        walk("down", "d", 2, to: 39); walk("up", "u", 32, to: 0)
        fresh(); key("G", mods: .shift); walk("up from the end", "u", 32, to: 0)
        // a last line of half the window (as long as a line is shown: words(1000)) and the empty one after it: the caret
        // stays on the empty one
        fresh((0..<8).map { _ in words(120) } + [words(1000), ""]); key("G", mods: .shift)
        let ends = (0..<4).map { _ -> Int in ctrl("d", 2); return text.caretLine }
        say("KEYLIVE wrapped end with an empty line carets=\(ends)")
        // the caret's line over the top, five of its rows still shown: the caret counts as at the top, not as under it
        fresh([words(1000)] + (0..<80).map { _ in "word" }); key("g"); key("g")
        text.tlm.textViewportLayoutController.layoutViewport()
        let tall = text.lineFrames(in: clip.bounds).first?.2 ?? 0
        clip.scroll(to: NSPoint(x: 0, y: tall - 5 * Fonts.lineH)); c.code.scroll.reflectScrolledClipView(clip)
        ctrl("d", 2)
        let top = text.lineFrames(in: clip.bounds).first { $0.0 == text.caretLine }.map { Int((($0.1 - clip.bounds.minY) / Fonts.lineH).rounded()) }
        say("KEYLIVE wrapped line over the top row=\(top ?? -1)")
        c.code.show(c.code.docs.last!)
    }

    /// The scenario VHOLD (09 V2-38; I 3.5, 3.6): the key input's pure part, handed events made here (KeyFake) and the
    /// times of a clock of its own (nothing waits). The four reserved actions held are taken as real in its maps
    /// (KeyMap.apply's live) with their planned keys. Each event's line ("VHOLD <time> <what>", " taken" when the key
    /// input took it), then the lines of what it decided
    func vHold(_ done: @escaping () -> Void) {
        vBegin()
        say("VDUMP begin VHOLD-pure")
        let live: Set<KeyAction> = [.chatTalk, .sessionBoard, .boardFreeLook, .chatWheel]
        let planned: [String: Any] = ["chat.talk": ["t", "T", "mouse4"], "session.board": ["tab"], "board.freeLook": ["opt"], "chat.wheel": ["V"]]
        let fps = KeyMap.apply(planned, .fps, live: live)
        var slow = KeyMap.apply(planned, .fps, live: live)
        slow.timing = KeyTiming(delay: 0.5, rate: 4, fastRate: 8, fastAfter: 1)
        let page = KeyContext.page(.nav, .none), overlay = KeyContext.overlay(typing: false), dialog = KeyContext.dialog(executing: false)
        // ⌥ alone is pressed on the board with the focus in the figure: board.freeLook's scope (I11)
        let board = KeyContext.page(.code, .board)
        var inp = KeyInput(fps)
        let ts = { (t: Double) in String(format: "%.3f", t) }
        // each scene begins with no key down (KeyFake.down; I2d). The keys still down are written after it is emptied,
        // so nothing is added as a rule; without the emptying, a key left down with no release by the scene before
        // shows as " down=<codes>" (the shift scene after away: " down=9")
        func scene(_ name: String, _ m: KeyMap = fps) { KeyFake.down = []; KeyFake.buttons = []; inp = KeyInput(m); say("VHOLD scene \(name)" + KeyFake.downText) }
        func send(_ what: String, _ e: NSEvent?, _ ctx: KeyContext = page, at t: Double, busy: Bool = false) {
            guard let e else { say("VHOLD \(ts(t)) \(what) no event"); return }
            var s = inp.handle(e, ctx, busy: busy, at: t)
            var outs = s.outs
            // I6b: a pair's short press the press ended comes alone (again); the press handed again (one context here)
            if s.again { s = inp.handle(e, ctx, busy: busy, at: t); outs += s.outs }
            say("VHOLD \(ts(t)) \(what)" + (s.taken ? " taken" : ""))
            for o in outs { say(o.line) }
        }
        // the key input's timer: each deadline up to t, as the window's timer would fire at it
        func run(_ t: Double, _ ctx: KeyContext = page, busy: Bool = false) {
            while let d = inp.deadline, d <= t + 1e-9 {
                for o in inp.advance(to: d, ctx, busy: busy) { say("VHOLD \(ts(d)) timer " + o.line) }
            }
        }
        func away(_ reason: String, at t: Double) { say("VHOLD \(ts(t)) away \(reason)"); for o in inp.away(reason) { say(o.line) } }
        let key = { (c: String, code: UInt16, m: KeyMods, up: Bool) in KeyFake.key(c, code: code, m, up: up) }
        let os = { (c: String, code: UInt16) in KeyFake.key(c, code: code, repeated: true) }

        // 1 press and release: t, ⇧T, V, a mouse's button 4 (chat.talk), 5 (history.back, once), 3 (chat.addPlace, once;
        // I9b) and 6 (nothing)
        scene("press")
        send("t down", key("t", 17, [], false), at: 0); send("t up", key("t", 17, [], true), at: 0.5)
        send("⇧T down", key("T", 17, .shift, false), at: 1); send("⇧T up", key("T", 17, .shift, true), at: 1.4)
        send("V down", key("V", 9, .shift, false), at: 2); send("V up", key("V", 9, .shift, true), at: 2.3)
        send("mouse4 down", KeyFake.button(4), at: 3); send("mouse4 up", KeyFake.button(4, up: true), at: 3.6)
        send("mouse5 down", KeyFake.button(5), at: 4); send("mouse5 up", KeyFake.button(5, up: true), at: 4.1)
        send("mouse3 down", KeyFake.button(3), at: 5); send("mouse3 up", KeyFake.button(3, up: true), at: 5.1)
        send("mouse6 down", KeyFake.button(6), at: 6); send("mouse6 up", KeyFake.button(6, up: true), at: 6.1)
        send("t down", key("t", 17, [], false), at: 7); send("t repeat", os("t", 17), at: 7.5)
        send("t up", key("t", 17, [], true), at: 7.6)
        // 2 the release that does not come: the two that send are cancelled, the others end as let go; a modifier alone
        // not begun is cancelled; a release after it does nothing
        scene("away")
        send("t down", key("t", 17, [], false), at: 0); away("resign", at: 0.4); send("t up", key("t", 17, [], true), at: 0.6)
        send("V down", key("V", 9, .shift, false), at: 1); away("deactivate", at: 1.3)
        send("mouse4 down", KeyFake.button(4), at: 2); away("sleep", at: 2.5); send("mouse4 up", KeyFake.button(4, up: true), at: 2.6)
        send("tab down", key("\t", 48, [], false), at: 3); run(3.3); away("sleep", at: 3.5); send("tab up", key("\t", 48, [], true), at: 3.6)
        send("opt down", KeyFake.mods(.opt), board, at: 4); run(4.3); away("resign", at: 4.5); send("opt up", KeyFake.mods([]), at: 4.6)
        send("opt down", KeyFake.mods(.opt), board, at: 5); away("deactivate", at: 5.1); send("opt up", KeyFake.mods([]), at: 5.2); run(6)
        send("tab down", key("\t", 48, [], false), at: 7); away("resign", at: 7.1); run(8); send("tab up", key("\t", 48, [], true), at: 8.1)
        // 3 ⇧ added while t is held: the release comes as T, matched by the key's place
        scene("shift")
        send("t down", key("t", 17, [], false), at: 0); send("shift down", KeyFake.mods(.shift), at: 0.2)
        send("T up", key("T", 17, .shift, true), at: 0.5); send("shift up", KeyFake.mods([]), at: 0.6)
        // 4 Tab: let go before 0.25 s focus.next, held 0.25 s session.board; ⇧Tab at once; another key ends the wait as
        // the short press; the OS's repeat while it waits is taken
        scene("pair")
        send("tab down", key("\t", 48, [], false), at: 0); run(0.1); send("tab up", key("\t", 48, [], true), at: 0.1)
        send("tab down", key("\t", 48, [], false), at: 1); run(1.4); send("tab repeat", os("\t", 48), at: 1.5); send("tab up", key("\t", 48, [], true), at: 1.6)
        send("⇧tab down", key("\t", 48, .shift, false), at: 2); run(2.5); send("⇧tab up", key("\t", 48, .shift, true), at: 2.5)
        send("tab down", key("\t", 48, [], false), at: 3); send("j down", key("j", 38, [], false), at: 3.1)
        send("j up", key("j", 38, [], true), at: 3.15); send("tab up", key("\t", 48, [], true), at: 3.2); run(4)
        send("tab down", key("\t", 48, [], false), at: 5); send("mouse5 down", KeyFake.button(5), at: 5.1)
        send("mouse5 up", KeyFake.button(5, up: true), at: 5.15); send("tab up", key("\t", 48, [], true), at: 5.2); run(6)
        send("tab down (list)", key("\t", 48, [], false), overlay, at: 7); run(7.5, overlay); send("tab up", key("\t", 48, [], true), overlay, at: 7.5)
        // 5 ⌥ alone: held 0.2 s board.freeLook; another key, a button or a modifier before then cancel it (otherKey)
        // and that key acts with ⌥ (⌥E: editor.open; ⌥ with mouse5 is no key); let go before then, nothing; ⇧ let go
        // after does not begin it again; in a list, nothing; once begun, ⇧ added does not end it
        scene("modifiers")
        send("opt down", KeyFake.mods(.opt), board, at: 0); run(0.3); send("opt up", KeyFake.mods([]), at: 0.4)
        send("opt down", KeyFake.mods(.opt), board, at: 1); send("⌥E down", key("e", 14, .opt, false), at: 1.1)
        send("⌥E up", key("e", 14, .opt, true), at: 1.15); send("opt up", KeyFake.mods([]), at: 1.2); run(2)
        send("opt down", KeyFake.mods(.opt), board, at: 2); send("mouse5 down", KeyFake.button(5, .opt), at: 2.05)
        send("mouse5 up", KeyFake.button(5, .opt, up: true), at: 2.1); send("opt up", KeyFake.mods([]), at: 2.15); run(3)
        send("opt down", KeyFake.mods(.opt), board, at: 3); send("opt up", KeyFake.mods([]), at: 3.1); run(4)
        send("opt down", KeyFake.mods(.opt), board, at: 4); send("shift down", KeyFake.mods([.opt, .shift]), at: 4.1); run(5)
        send("shift up", KeyFake.mods(.opt), at: 5); run(5.5); send("opt up", KeyFake.mods([]), at: 5.5)
        send("opt down (list)", KeyFake.mods(.opt), overlay, at: 6); run(6.5, overlay); send("opt up", KeyFake.mods([]), overlay, at: 6.5)
        send("opt down", KeyFake.mods(.opt), board, at: 7); run(7.3); send("shift down", KeyFake.mods([.opt, .shift]), at: 7.4)
        send("opt up", KeyFake.mods(.shift), at: 7.5); send("shift up", KeyFake.mods([]), at: 7.6)
        // 6 fps's own repeat of a move: 0.2 s, then 20 a second, from 1 s 40 a second; it stops on the release, on
        // another key, on going away, on another context (a list, the focus moving; not another page's kind); the
        // OS's repeat is taken (also when it goes on after going away: in fps it never does a move); a tap that does
        // not move and a button do not repeat
        scene("repeat")
        send("s down", key("s", 1, [], false), at: 0); run(0.5); send("s repeat", os("s", 1), at: 0.5); run(1.1)
        send("s up", key("s", 1, [], true), at: 1.11); run(2)
        send("d down", key("d", 2, [], false), at: 3); run(3.3); send("s down", key("s", 1, [], false), at: 3.3)
        send("d up", key("d", 2, [], true), at: 3.35); run(3.55); send("s up", key("s", 1, [], true), at: 3.6); run(4)
        send("s down", key("s", 1, [], false), at: 5); run(5.25); away("resign", at: 5.3); run(6)
        send("s repeat", os("s", 1), at: 6.5); send("s up", key("s", 1, [], true), at: 6.6)
        send("s down", key("s", 1, [], false), at: 7); run(7.2); say("VHOLD 7.200 a list opens"); run(8, overlay)
        send("s up", key("s", 1, [], true), overlay, at: 8)
        // the page's kind changes under the same focus (the list's move opened a figure): it goes on (03 15.5)
        send("s down", key("s", 1, [], false), at: 8.5); run(8.7); say("VHOLD 8.700 another page")
        run(8.8, .page(.nav, .board)); send("s up", key("s", 1, [], true), .page(.nav, .board), at: 8.8)
        send("g down", key("g", 5, [], false), at: 9); run(10); send("g up", key("g", 5, [], true), at: 10)
        send("mouse5 down", KeyFake.button(5), at: 11); run(12); send("mouse5 up", KeyFake.button(5, up: true), at: 12)
        send("t down", key("t", 17, [], false), at: 13); send("s down", key("s", 1, [], false), at: 13.1); run(13.35)
        send("s up", key("s", 1, [], true), at: 13.4); send("t up", key("t", 17, [], true), at: 13.5)
        // the focus moves (item.open takes it to the code): it stops
        send("s down", key("s", 1, [], false), at: 14); run(14.2); say("VHOLD 14.200 the focus moves to the code")
        run(14.3, .page(.code, .none)); send("s up", key("s", 1, [], true), .page(.code, .none), at: 14.3)
        // keys.json's speed: 0.5 s, 4 a second, from 1 s 8 a second
        scene("repeat-speed", slow)
        send("s down", key("s", 1, [], false), at: 0); run(1.3); send("s up", key("s", 1, [], true), at: 1.3)
        // classic: the OS repeats the moves (j), the others do nothing (x); nothing of its own
        scene("repeat-classic", KeyMap.apply([:], .classic))
        send("j down", key("j", 38, [], false), at: 0); send("j repeat", os("j", 38), at: 0.5); run(2)
        send("j up", key("j", 38, [], true), at: 2); send("x repeat", os("x", 7), at: 3)
        // 7 a window up: nothing on a button (a list, the dialog), nor does an action held begin; a release is seen first
        scene("window")
        send("mouse5 down (list)", KeyFake.button(5), overlay, at: 0); send("mouse5 up", KeyFake.button(5, up: true), overlay, at: 0.1)
        send("mouse4 down (dialog)", KeyFake.button(4), dialog, at: 1); send("mouse4 up", KeyFake.button(4, up: true), dialog, at: 1.1)
        send("t down (list)", key("t", 17, [], false), overlay, at: 2); send("t up", key("t", 17, [], true), overlay, at: 2.1)
        send("mouse4 down", KeyFake.button(4), at: 3); say("VHOLD 3.100 a list opens")
        send("mouse4 up (list)", KeyFake.button(4, up: true), overlay, at: 3.5)
        send("t down", key("t", 17, [], false), at: 4); send("t up (dialog)", key("t", 17, [], true), dialog, at: 4.5)
        // a pair or ⌥ waiting when a list opens: it does not begin (I2b)
        send("tab down", key("\t", 48, [], false), at: 5); say("VHOLD 5.100 a list opens"); run(5.5, overlay)
        send("tab up (list)", key("\t", 48, [], true), overlay, at: 5.5)
        send("opt down", KeyFake.mods(.opt), board, at: 6); say("VHOLD 6.100 a list opens"); run(6.5, overlay)
        send("opt up (list)", KeyFake.mods([]), overlay, at: 6.5)
        // 8 a send or a merge being prepared: a press waits, ⌥ alone does not begin, a release is seen; the repeat stops
        // on a press while busy and at its turn while busy; a pair waiting ends as its short press on a press while busy;
        // a pair or ⌥ waiting does not begin while busy (I2b)
        scene("busy")
        send("t down", key("t", 17, [], false), at: 0); send("s down (busy)", key("s", 1, [], false), at: 0.1, busy: true)
        send("mouse5 down (busy)", KeyFake.button(5), at: 0.2, busy: true); send("t up (busy)", key("t", 17, [], true), at: 0.3, busy: true)
        send("opt down (busy)", KeyFake.mods(.opt), board, at: 1, busy: true); run(1.5); send("opt up (busy)", KeyFake.mods([]), at: 1.5, busy: true)
        send("s down", key("s", 1, [], false), at: 2); run(2.2); send("d down (busy)", key("d", 2, [], false), at: 2.22, busy: true)
        run(2.4); send("d up", key("d", 2, [], true), at: 2.4); send("s up", key("s", 1, [], true), at: 2.4)
        send("s down", key("s", 1, [], false), at: 3); run(3.2); say("VHOLD 3.200 busy"); run(3.4, busy: true)
        send("s up", key("s", 1, [], true), at: 3.4)
        send("tab down", key("\t", 48, [], false), at: 4); send("s down (busy)", key("s", 1, [], false), at: 4.1, busy: true)
        send("s up", key("s", 1, [], true), at: 4.15); send("tab up", key("\t", 48, [], true), at: 4.2); run(4.5)
        send("tab down", key("\t", 48, [], false), at: 5); say("VHOLD 5.100 busy"); run(5.5, busy: true)
        send("tab up", key("\t", 48, [], true), at: 5.5)
        send("opt down", KeyFake.mods(.opt), board, at: 6); say("VHOLD 6.100 busy"); run(6.5, busy: true)
        send("opt up", KeyFake.mods([]), at: 6.5)
        // a button that is no key in the map (classic has none): not taken, no BUSY (I2c)
        scene("buttons-classic", KeyMap.apply([:], .classic))
        send("mouse4 down (list)", KeyFake.button(4), overlay, at: 0); send("mouse4 up", KeyFake.button(4, up: true), overlay, at: 0.1)
        send("mouse5 down (busy)", KeyFake.button(5), at: 1, busy: true); send("mouse5 up", KeyFake.button(5, up: true), at: 1.1, busy: true)
        send("mouse3 down", KeyFake.button(3), at: 2); send("mouse3 up", KeyFake.button(3, up: true), at: 2.1)
        // the chat panel's input (I2e): fps does not repeat there itself; the OS's repeat acts once each for an action
        // that repeats (chat.newline, ⇧Return) and is taken for the others (chat.send, Return)
        scene("chat")
        let chatIn = KeyContext.chat(box: false)
        send("⇧return down", key("\r", 36, .shift, false), chatIn, at: 0)
        send("⇧return repeat", KeyFake.key("\r", code: 36, .shift, repeated: true), chatIn, at: 0.5); run(1, chatIn)
        send("⇧return up", key("\r", 36, .shift, true), chatIn, at: 1.1)
        send("return down", key("\r", 36, [], false), chatIn, at: 2); send("return repeat", os("\r", 36), chatIn, at: 2.5)
        send("return up", key("\r", 36, [], true), chatIn, at: 2.6)
        // 9 ⌘ pressed while a key is held (I2b): the key's release does not come (AppKit keeps it while ⌘ is held), so
        // what the key began ends there: the two that send are cancelled (otherKey), the others end; a pair waiting is
        // dropped; the repeat stops. A button's goes on (its release comes), as does ⌥'s. A move pressed with ⌘ is left
        // to the OS's repeat
        scene("cmd")
        send("t down", key("t", 17, [], false), at: 0); send("cmd down", KeyFake.mods(.cmd), at: 0.2)
        say("VHOLD 0.300 t up (not delivered)"); send("cmd up", KeyFake.mods([]), at: 0.4)
        send("tab down", key("\t", 48, [], false), at: 1); run(1.3); send("cmd down", KeyFake.mods(.cmd), at: 1.4)
        say("VHOLD 1.500 tab up (not delivered)"); send("cmd up", KeyFake.mods([]), at: 1.6)
        send("tab down", key("\t", 48, [], false), at: 2); send("cmd down", KeyFake.mods(.cmd), at: 2.1); run(2.5)
        send("cmd up", KeyFake.mods([]), at: 2.6)
        send("s down", key("s", 1, [], false), at: 3); run(3.2); send("cmd down", KeyFake.mods(.cmd), at: 3.22); run(3.5)
        send("cmd up", KeyFake.mods([]), at: 3.5)
        send("mouse4 down", KeyFake.button(4), at: 4); send("cmd down", KeyFake.mods(.cmd), at: 4.1)
        send("mouse4 up", KeyFake.button(4, .cmd, up: true), at: 4.2); send("cmd up", KeyFake.mods([]), at: 4.3)
        send("opt down", KeyFake.mods(.opt), board, at: 5); run(5.3); send("cmd down", KeyFake.mods([.opt, .cmd]), at: 5.4)
        send("cmd up", KeyFake.mods(.opt), at: 5.5); send("opt up", KeyFake.mods([]), at: 5.6)
        // a move pressed with ⌘ (cmd+g, find.next): fps does not repeat it itself (no REPEAT in 1 s); the OS's repeat
        // does it, once each
        send("cmd down", KeyFake.mods(.cmd), at: 6); send("cmd+g down", key("g", 5, .cmd, false), at: 6.1); run(7.1)
        send("cmd+g repeat", KeyFake.key("g", code: 5, .cmd, repeated: true), at: 7.1)
        send("cmd+g repeat", KeyFake.key("g", code: 5, .cmd, repeated: true), at: 7.15)
        say("VHOLD 7.200 g up (not delivered)"); send("cmd up", KeyFake.mods([]), at: 7.3)
        // later-a (I6b): a pair made in keys.json on another key: session.board on q (session.previous's): let go
        // before 0.25 s session.previous, held session.board; another key ends the wait as the short press; Tab alone
        // is focus.next at once
        var qPlan = planned; qPlan["session.board"] = ["q"]
        scene("pair-q", KeyMap.apply(qPlan, .fps, live: live))
        send("q down", key("q", 12, [], false), at: 0); run(0.1); send("q up", key("q", 12, [], true), at: 0.1)
        send("q down", key("q", 12, [], false), at: 1); run(1.4); send("q up", key("q", 12, [], true), at: 1.5)
        send("q down", key("q", 12, [], false), at: 2); send("j down", key("j", 38, [], false), at: 2.1)
        send("j up", key("j", 38, [], true), at: 2.15); send("q up", key("q", 12, [], true), at: 2.2); run(3)
        send("tab down", key("\t", 48, [], false), at: 3); send("tab up", key("\t", 48, [], true), at: 3.1)
        say("VHOLD end")
        vHoldWindow(done)
    }

    /// 09 V2-38's window part (03 15.5, I2b): the window's entry and the part that connects the key input to the
    /// actions, with the scenario's clock: the events made here go through the window (sendEvent; nothing is posted to
    /// the system), the timer's turns are called at the clock's times, going away comes as the notifications posted in
    /// this process (a menu's too). The four reserved actions held are real in memory, as in VHOLD-pure. The scenes:
    /// the board's canvas (its repeat, busy, ⌥ waiting the page's), press (through the window; buttons not in front),
    /// away (resign, deactivate, sleep, a menu; a repeat whose key went up with no release), repeat (in the list), last
    /// (the help's last line, with fps's defaults; keys with no character), strip (a wheel's release over the tab strip)
    /// and marked (a field's text being composed: its presses are the field's, a release still ends a hold)
    func vHoldWindow(_ done: @escaping () -> Void) {
        say("VDUMP begin VHOLD-window")
        KeyFake.down = []; KeyFake.buttons = []
        vOpenBoard(cfg.str("VERIFY.spec")) { [self] in
            let saved = keymap, clock = c.inputClock
            var now = 0.0
            c.inputClock = { now }
            let live: Set<KeyAction> = [.chatTalk, .sessionBoard, .boardFreeLook, .chatWheel]
            let planned: [String: Any] = ["chat.talk": ["t", "T", "mouse4"], "session.board": ["tab"], "board.freeLook": ["opt"], "chat.wheel": ["V"]]
            func use(_ m: KeyMap) { keymap = m; c.input = KeyInput(m); c.armInput() }
            let ts = { (t: Double) in String(format: "%.3f", t) }
            let w = c.window.windowNumber
            let key = { (ch: String, code: UInt16, m: KeyMods, up: Bool) in KeyFake.key(ch, code: code, m, up: up, window: w) }
            func outs() { for o in c.lastOuts { say(o.line) } }
            // I3b: s in the list (scenes 3 and 4) makes a run of the list, whose stop is the step clock's: by hand there
            // (manual), moved on with the scene's time before each event and turn (a hundredth at a time), so that no
            // real timer opens a row at an odd moment. The stops write no line: the run is VFILES's (V2-39)
            let stops = c.stepClock
            func stopsTo(_ t: Double) {
                guard stops.manual else { return }
                while stops.now < t - 1e-9 { stops.advance(min(0.01, t - stops.now)) }
            }
            func send(_ what: String, _ e: NSEvent?, at t: Double) {
                stopsTo(t); now = t
                guard let e else { say("VHOLD \(ts(t)) \(what) no event"); return }
                c.lastOuts = []; c.window.sendEvent(e)
                say("VHOLD \(ts(t)) \(what)"); outs()
            }
            func tick(_ t: Double) { stopsTo(t); now = t; c.lastOuts = []; c.inputTick(); say("VHOLD \(ts(t)) timer"); outs() }
            func timer() { say("VHOLD timer " + (c.inputTimer?.isValid == true ? "armed at=" + (c.input.deadline.map(ts) ?? "-") : "none")) }
            // the contexts the timer's last turn did its lines in (lastCtxs; I2d)
            func acted() { say("VHOLD done in " + c.lastCtxs.map(\.name).joined(separator: " ")) }
            func away(_ reason: String, at t: Double, _ post: () -> Void) {
                now = t; c.lastOuts = []; post(); say("VHOLD \(ts(t)) away \(reason)"); outs()
            }
            func doc() {
                guard let d = c.code.current else { say("VHOLD doc=-"); return }
                say("VHOLD doc=\((d.rel as NSString).lastPathComponent) view=\(d.view)")
            }
            func last() { say("VHOLD last " + VText.lastInput(c.lastInput?.label, c.lastInput?.action?.rawValue)) }
            func help() {
                guard let o = c.overlay, o.kind == "help" else { say("VHOLD help closed"); return }
                say("VHOLD help " + ((o.bodyText?.string ?? "").components(separatedBy: "\n").last ?? "-"))
            }
            use(KeyMap.apply(planned, .fps, live: live))
            // 1 the board's PageDown (the canvas's keyDown, after the window passed it on): the same key input, which
            // repeats it in fps; the timer's context is the canvas while the canvas is in front
            say("VHOLD scene canvas" + KeyFake.downText)
            c.setFocus(.code)
            say("VHOLD canvas " + (c.window.firstResponder === c.code.spec.canvas ? "focused" : "not focused"))
            c.lastInput = nil
            send("pagedown down", key("\u{F72D}", 121, [], false), at: 0); timer(); last()
            tick(0.2); timer()
            send("pagedown up", key("\u{F72D}", 121, [], true), at: 0.3); timer()
            // I2c: busy stops the canvas's repeat too; ⌥ waiting while the canvas repeats is the page's (it begins)
            send("pagedown down", key("\u{F72D}", 121, [], false), at: 0.4); tick(0.6)
            c.actions.busy = true; say("VHOLD 0.610 busy"); tick(0.65); timer(); c.actions.busy = false
            send("pagedown up", key("\u{F72D}", 121, [], true), at: 0.7)
            send("pagedown down", key("\u{F72D}", 121, [], false), at: 0.75); send("opt down", KeyFake.mods(.opt, window: w), at: 0.76)
            tick(0.95); acted(); timer(); tick(0.96); acted()
            send("opt up", KeyFake.mods([], window: w), at: 0.97); send("pagedown up", key("\u{F72D}", 121, [], true), at: 0.98)
            // 2 through the window: t and the mouse's button 4 held (chat.talk), Tab held (session.board, at the timer;
            // since I6 the session list opens and its release closes it)
            // and short (focus.next, done), the mouse's button 5 (history.back, done: back to the file opened before)
            say("VHOLD scene press")
            c.setFocus(.nav)
            send("t down", key("t", 17, [], false), at: 1); timer()
            send("t up", key("t", 17, [], true), at: 1.5)
            send("mouse4 down", KeyFake.button(4), at: 2); send("mouse4 up", KeyFake.button(4, up: true), at: 2.5)
            // I6 (03 15.8): Tab's LONG opens the session list, its release closes it
            func sessions() { say("VHOLD sessions " + (c.overlay?.kind == "sessions" ? "up" : "closed")) }
            send("tab down", key("\t", 48, [], false), at: 3); timer(); tick(3.25); sessions()
            send("tab up", key("\t", 48, [], true), at: 3.4); sessions()
            send("tab down", key("\t", 48, [], false), at: 4); send("tab up", key("\t", 48, [], true), at: 4.1)
            say("VHOLD focus=\(c.focus)"); timer()
            let files = cfg.list("VERIFY.tabFiles")
            if files.count > 1 { c.openFile(files[0]); c.openFile(files[1]) }
            c.setFocus(.nav)
            doc(); send("mouse5 down", KeyFake.button(5), at: 5); send("mouse5 up", KeyFake.button(5, up: true), at: 5.1); doc()
            // I2c: CodeView not in front: a button's press is handed on; a release still ends what was begun
            send("mouse4 down", KeyFake.button(4), at: 5.2); c.front = false; say("VHOLD front=no")
            send("mouse4 up", KeyFake.button(4, up: true), at: 5.3)
            send("mouse5 down", KeyFake.button(5), at: 5.4); send("mouse5 up", KeyFake.button(5, up: true), at: 5.5); doc()
            c.front = true; say("VHOLD front=yes")
            // 3 the releases that do not come: the window's resign, the app's, the Mac's sleep (the notifications)
            stops.manual = true; stops.advance(now - stops.now)
            say("VHOLD scene away")
            c.setFocus(.nav)
            send("t down", key("t", 17, [], false), at: 6)
            away("resign", at: 6.4) { NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: c.window) }
            send("t up", key("t", 17, [], true), at: 6.6)
            send("V down", key("V", 9, .shift, false), at: 7)
            away("deactivate", at: 7.3) { NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: NSApp) }
            send("V up", key("V", 9, .shift, true), at: 7.4)
            send("mouse4 down", KeyFake.button(4), at: 8)
            away("sleep", at: 8.5) { NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.willSleepNotification, object: NSWorkspace.shared) }
            send("mouse4 up", KeyFake.button(4, up: true), at: 8.6)
            // I2c: a menu opens while t is held and s repeats (it takes their releases); s let go with no keyUp
            send("t down", key("t", 17, [], false), at: 9); send("s down", key("s", 1, [], false), at: 9.1); tick(9.3)
            away("menu", at: 9.35) { NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: NSMenu()) }
            timer(); KeyFake.lift(17); KeyFake.lift(1); say("VHOLD 9.400 t and s let go in the menu")
            send("s down", key("s", 1, [], false), at: 9.5); tick(9.7); KeyFake.lift(1); say("VHOLD 9.710 s let go, no keyUp")
            tick(9.75); timer()
            // 4 fps's repeat through the timer: done (the list's row moves), stopped by the release, by a list opening
            say("VHOLD scene repeat")
            c.setFocus(.nav)
            c.nav.outline.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            let r0 = c.nav.outline.selectedRow
            send("s down", key("s", 1, [], false), at: 10); timer()
            tick(10.2); timer(); tick(10.25)
            send("s up", key("s", 1, [], true), at: 10.3); timer()
            say("VHOLD moved=\(c.nav.outline.selectedRow > r0 ? "yes" : "no")")
            send("s down", key("s", 1, [], false), at: 11); tick(11.2)
            c.openHelp(); say("VHOLD 11.210 a list opens")
            tick(11.25); timer()
            c.closeOverlay()
            send("s up", key("s", 1, [], true), at: 11.4)
            stopsTo(11.55); stops.cancel(); stops.manual = false
            // 5 the help's last line (fps's defaults): none yet; a button while the help is up (it does nothing there),
            // shown as the page would take it; a key; the Esc that closed it; the ? that opened it is not counted (nor
            // after the help is closed by a click and opened again)
            say("VHOLD scene last")
            use(KeyMap.apply([:], .fps)); c.lastInput = nil; c.setFocus(.nav)
            send("? down", key("?", 44, [], false), at: 20); help()
            send("mouse4 down", KeyFake.button(4), at: 21); help(); send("mouse4 up", KeyFake.button(4, up: true), at: 21.1)
            let d0 = c.code.current?.rel
            send("mouse5 down", KeyFake.button(5), at: 22); help(); send("mouse5 up", KeyFake.button(5, up: true), at: 22.1)
            say("VHOLD doc same=\(c.code.current?.rel == d0)")
            send("j down", key("j", 38, [], false), at: 23); help()
            // I2c: keys with no character: their names, else the key's number
            send("F1 down", key("\u{F704}", 122, [], false), at: 23.2); help()
            send("⌦ down", key("\u{F728}", 117, [], false), at: 23.3); help()
            send("英数 down", key("", 102, [], false), at: 23.4); help()
            send("help key down", key("\u{F746}", 114, [], false), at: 23.5); help()
            send("esc down", key("\u{1b}", 53, [], false), at: 24); help()
            send("? down", key("?", 44, [], false), at: 25); help()
            c.closeOverlay(); say("VHOLD help closed by a click")
            send("? down", key("?", 44, [], false), at: 26); help()
            c.closeOverlay(); c.lastInput = nil
            // 6 I2c: the wheel's press begun off the tab strip and let go over it ends at the key input
            say("VHOLD scene strip")
            // I9b: chat.addPlace's mouse3 taken off, so the scene sees what it saw before (chat.talk's press alone)
            use(KeyMap.apply(["chat.talk": ["mouse3"], "chat.addPlace": ["shift+y"]], .fps, live: [.chatTalk]))
            let strip = c.code.tabStrip, sp = strip.convert(NSPoint(x: strip.bounds.midX, y: strip.bounds.midY), to: nil)
            send("mouse3 down (off the strip)", KeyFake.button(3), at: 30)
            say("VHOLD strip at the release=" + (KeyFake.button(3, up: true, at: sp).map { c.stripTakes($0) } == true ? "yes" : "no"))
            send("mouse3 up (over the strip)", KeyFake.button(3, up: true, at: sp), at: 30.1)
            // 7 I2c: a field's text being composed (marked text) keeps ↓ and Return (no TAP); I2d: t pressed on the
            // page before the list opened ends at its release while the text is composed
            say("VHOLD scene marked")
            use(KeyMap.apply(planned, .fps, live: live))
            c.setFocus(.nav)
            func mark() {
                (c.window.firstResponder as? NSTextView)?.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0),
                                                                        replacementRange: NSRange(location: NSNotFound, length: 0))
                say("VHOLD marked=" + (composing(c.window) ? "yes" : "no"))
            }
            send("t down", key("t", 17, [], false), at: 31)
            c.openGoto(); mark(); send("t up (marked)", key("t", 17, [], true), at: 31.05)
            mark(); send("down (marked)", key("\u{F701}", 125, [], false), at: 31.1); send("down up", key("\u{F701}", 125, [], true), at: 31.15)
            mark(); send("return (marked)", key("\r", 36, [], false), at: 31.2); send("return up", key("\r", 36, [], true), at: 31.25)
            if c.overlay != nil { c.closeOverlay() }
            c.lastInput = nil
            c.inputClock = clock; use(saved)
            say("VHOLD window end")
            done()
        }
    }

    /// the contexts handleInput makes on the real page (03 3.5.4): "VERIFY keyctx <tag>: <context>"
    func vKeymapLive(_ done: @escaping () -> Void) {
        say("VDUMP begin VKEYMAP-live")
        let esc = { self.key("\u{1b}", code: 53) }
        let ctx = { (tag: String) in say("VERIFY keyctx \(tag): \(self.c.keyContext().name)") }
        specOpen(cfg.str("VERIFY.spec"), line: nil)
        c.setFocus(.code); ctx("spec")
        c.setFocus(.nav); ctx("nav")
        c.setFocus(.rail); ctx("rail")
        c.setFocus(.code)
        key("g")
        vWait({ self.vLoaded() }) {
            ctx("board")
            self.key("?"); ctx("help"); esc()
            self.key("F"); ctx("find")
            if let o = self.c.overlay { self.c.window.makeFirstResponder(o.table) }
            ctx("table"); esc()
            // the first selection after g is not fixed (03 3.3): select the method, then Enter opens its part
            self.vSelect(self.cfg.str("VERIFY.method"))
            self.c.setFocus(.code)
            self.key("\r", code: 36)
            self.vWait({ if case .part? = self.c.code.current?.view { return self.vLoaded() }; return false }) {
                ctx("part")
                // 12 5.2 4: the chat panel's input, then a box of it (the message box, its text shown)
                self.c.toggleChat(); ctx("chat")
                let ch = self.c.chat
                if !ch.messageOpen { ch.toggleMessage() }
                self.c.window.makeFirstResponder(ch.messageText); ctx("chatBox")
                self.c.toggleChat()
                done()
            }
        }
    }
}

/// 15.11, 15.12: the key input alone with a layout's keys, for T18's KEYSEQ lines: the presses are made here (KeyFake) and
/// handed to it, nothing is performed
final class SeqBench {
    let map: KeyMap
    var inp: KeyInput, t = 0.0
    convenience init(_ p: KeyPreset) { self.init(KeyMap.defaults(p)) }
    init(_ m: KeyMap) { map = m; inp = KeyInput(m) }
    func scene(_ name: String) { KeyFake.down = []; KeyFake.buttons = []; inp = KeyInput(map); t = 0; say("KEYSEQ scene \(name)") }
    func note(_ what: String, _ outs: [KeyOut], _ taken: Bool) {
        let wait = inp.waiting.map { " wait=\"" + KeySeq.label($0.keys, map.preset) + "\"" } ?? ""
        say("KEYSEQ \(what) -> " + (outs.isEmpty ? "-" : outs.map(\.line).joined(separator: ", ")) + (taken ? " taken" : "") + wait)
    }
    func send(_ what: String, _ e: NSEvent?, _ ctx: KeyContext, busy: Bool = false) {
        guard let e else { say("KEYSEQ \(what) no event"); return }
        t += 1
        var s = inp.handle(e, ctx, busy: busy, at: t)
        var outs = s.outs
        if s.again { s = inp.handle(e, ctx, busy: busy, at: t); outs += s.outs }
        note(what, outs, s.taken)
    }
    /// a key pressed and let go
    func press(_ ch: String, _ code: UInt16, _ ctx: KeyContext, _ m: KeyMods = [], busy: Bool = false) {
        send(Chord.prefix(m) + (ch == "\u{1b}" ? "esc" : ch == " " ? "space" : ch == "\t" ? "tab" : ch), KeyFake.key(ch, code: code, m), ctx, busy: busy)
        _ = KeyFake.key(ch, code: code, m, up: true).map { inp.handle($0, ctx, busy: busy, at: t + 0.1) }
    }
}
