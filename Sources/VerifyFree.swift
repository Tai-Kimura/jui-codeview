import AppKit

// MARK: - 11 5n: board.freeLook, the part under the pointer in the right pane while ⌥ is held (VFREE; 09 V2-42).
// Launched with keys.json's preset fps, where board.freeLook is ⌥ alone (I11b's steps put other keymaps in memory
// for a while: a pair's key, a mouse's button, another action on ⌥). The key and button events are made here
// (KeyFake) and handed to the window's entry (sendEvent), the key input's clock is the scenario's, its timer's turns
// are called at the clock's times; the pointer is a point of the canvas handed to its mouseMoved (with a button held,
// an otherMouseDragged handed to the window's sendEvent; I11c), a click and a right click are handed to the view, a menu's opening is the app's own
// notification posted in this process: nothing is posted to the system and the real pointer never moves. The
// clipboard is never read and no process is started.

extension Scenario {
    func vFree(_ done: @escaping () -> Void) {
        vBegin()
        let spec = cfg.str("VERIFY.spec")
        // A selected, B C and E under the pointer, D right-clicked (the fixture's parts)
        let a = cfg.str("VERIFY.method"), b = cfg.str("VERIFY.passThrough"), cc = cfg.str("VERIFY.helper"),
            d = cfg.str("VERIFY.api"), e = cfg.str("VERIFY.noTests")
        let cv = c.code.spec.canvas, ps = c.code.spec.partSide
        let w = c.window.windowNumber
        let clock = c.inputClock
        var now = 0.0
        c.inputClock = { now }
        /// one line: what the right pane shows (its part's id), the part under the pointer, the selection, the pane's
        /// heading and the band's notice
        func line(_ step: String) {
            guard let (_, v, vp) = vNow else { say("VFREE \(step) panel=- peek=- sel=- head=- band=-"); return }
            _ = ps.maxOffset                                       // the pane built for what it shows now
            let panel = vp.panelItem(v).flatMap { vp.itemPart[$0] ?? ($0 == vp.restItem ? VerifyPage.headingPick : nil) } ?? "-"
            let band = VText.freeLookOn.map { c.status.label.stringValue.contains($0) ? $0 : "-" } ?? "-"
            say("VFREE \(step) panel=\(panel) peek=\(vp.peekPart ?? "-") sel=\(c.boardPick(v, vp) ?? "-") head=\(vp.panelNote?.head ?? "-") band=\(band)")
        }
        /// what the key input decided on the last event, timer or move
        func outs(_ step: String) { for o in c.lastOuts { say("VFREE \(step) \(o.line)") } }
        func mods(_ step: String, _ m: KeyMods, at t: Double) {
            now = t; c.lastOuts = []
            if let ev = KeyFake.mods(m, window: w) { c.window.sendEvent(ev) } else { say("VFREE \(step) no event"); vMisses += 1 }
            outs(step)
        }
        func press(_ step: String, _ ch: String, code: UInt16, _ m: KeyMods, at t: Double) {
            now = t; c.lastOuts = []
            for up in [false, true] {
                if let ev = KeyFake.key(ch, code: code, m, up: up, window: w) { c.window.sendEvent(ev); outs(step); c.lastOuts = [] }
                else { say("VFREE \(step) no event"); vMisses += 1 }
            }
        }
        /// one key's press or release alone (a pair's key held)
        func keyEv(_ step: String, _ ch: String, code: UInt16, up: Bool, at t: Double) {
            now = t; c.lastOuts = []
            if let ev = KeyFake.key(ch, code: code, [], up: up, window: w) { c.window.sendEvent(ev); outs(step) }
            else { say("VFREE \(step) no event"); vMisses += 1 }
        }
        /// the mouse's button n pressed or let go (handed to the window, as a key)
        func button(_ step: String, _ n: Int, up: Bool, at t: Double) {
            now = t; c.lastOuts = []
            if let ev = KeyFake.button(n, up: up) { c.window.sendEvent(ev); outs(step) } else { say("VFREE \(step) no event"); vMisses += 1 }
        }
        /// the pointer at q with the mouse's button held (otherMouseDragged handed to the window, as the system would: its
        /// press was the key input's, so AppKit (super.sendEvent) never saw it; I11c)
        func drag(_ step: String, _ q: NSPoint?, at t: Double) {
            guard let q else { say("VFREE \(step) no point"); vMisses += 1; return }
            now = t; c.lastOuts = []
            guard let ev = NSEvent.mouseEvent(with: .otherMouseDragged, location: cv.convert(q, to: nil), modifierFlags: [],
                                              timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w, context: nil,
                                              eventNumber: 0, clickCount: 0, pressure: 0) else { say("VFREE \(step) no event"); vMisses += 1; return }
            c.window.sendEvent(ev)
            outs(step)
        }
        /// another keymap in memory for a step (a fresh key input); saved is the launch's
        let saved = keymap
        func use(_ m: KeyMap) { keymap = m; c.input = KeyInput(m); c.armInput() }
        /// ⌥ alone still waiting in the key input (a press the window passed on to the canvas enters the key input again
        /// there, whose decisions replace the window's in lastOuts: the wait's end is seen here)
        func waits(_ step: String) { say("VFREE \(step) waits=\(c.input.held.filter { !$0.started && $0.tap == nil }.count)") }
        func tick(_ step: String, at t: Double) { now = t; c.lastOuts = []; c.inputTick(); outs(step) }
        /// the pointer at q (a canvas point), with the modifiers held, at the clock's t
        func move(_ step: String, _ q: NSPoint?, _ m: NSEvent.ModifierFlags = [.option], at t: Double) {
            guard let q else { say("VFREE \(step) no point"); vMisses += 1; return }
            now = t; c.lastOuts = []
            guard let ev = NSEvent.mouseEvent(with: .mouseMoved, location: cv.convert(q, to: nil), modifierFlags: m,
                                              timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w, context: nil,
                                              eventNumber: 0, clickCount: 0, pressure: 0) else { say("VFREE \(step) no event"); vMisses += 1; return }
            cv.mouseMoved(with: ev)
            outs(step)
            // the context it was done in, when the move decided something (inputPointerMoved's lastCtxs; I11c)
            if !c.lastOuts.isEmpty { say("VFREE \(step) done in " + c.lastCtxs.map(\.name).joined(separator: " ")) }
        }
        /// a point of the figure with no part, mark nor button under it (the first of a 16 pt grid from the middle down)
        func empty() -> NSPoint? {
            let bw = cv.bounds.width, bh = cv.bounds.height
            for y in stride(from: bh * 0.5, to: bh - 24, by: 16) {
                for x in stride(from: CGFloat(40), to: bw - 40, by: 16) {
                    let q = NSPoint(x: x, y: y)
                    if cv.partUnder(q) == nil, cv.hit(q) == nil, cv.markAt(q) == nil, !cv.zoomRects.contains(where: { $0.0.contains(q) }) { return q }
                }
            }
            return nil
        }
        func loaded(_ then: @escaping () -> Void) { vWait({ self.vLoaded() }, then) }

        vOpenBoard(spec) {
            if self.vNow?.2.changedOnly == true { _ = self.c.verifyToggleChangedOnly() }
            self.c.setFocus(.code)
            self.vSelect(a)
            cv.setOffsetX(0); cv.setOffset(0)
            say("VFREE start canvas=\(self.c.window.firstResponder === cv ? "focused" : "not focused") key=\(KeyText.k(.boardFreeLook) ?? "-")")
            line("0")
            // 1. ⌥, 0.1 s, the pointer onto B: it begins then; the pane's scroll (moved first) is kept for 3
            ps.scroll(to: 60)
            let scroll0 = ps.offset
            move("1-off", empty(), [], at: 0)        // where the pointer is when ⌥ is pressed (I11c)
            mods("1-press", .opt, at: 0); line("1-press")
            move("1-move", self.vPartPoint(b), at: 0.1); line("1-move")
            self.shot("VFREE-peek") {
                // 2. onto C; onto nothing: C stays
                move("2-c", self.vPartPoint(cc), at: 0.5); line("2-c")
                move("2-nothing", empty(), at: 0.7); line("2-nothing")
                // 3. let go: back to A (the selection), its scroll given back
                mods("3-release", [], at: 1); line("3-release")
                say("VFREE 3-scroll moved=\(scroll0 > 0 ? 1 : 0) back=\(abs(ps.offset - scroll0) < 0.5 ? 1 : 0)")
                // 3b. held 0.2 s with the pointer over nothing: it begins, nothing passed over yet: the pane as before
                move("3b-nothing", empty(), [], at: 2)
                mods("3b-press", .opt, at: 3); tick("3b-held", at: 3.2); line("3b-held")
                mods("3b-release", [], at: 3.5); line("3b-release")
                // 4. D right-clicked, the pointer onto E, ⌥ held 0.2 s: E; let go: D again
                if let q = self.vPartPoint(d) { self.vRightClick(q) } else { say("VFREE 4 no box \(d)"); self.vMisses += 1 }
                line("4-right")
                move("4-e", self.vPartPoint(e), [], at: 9.9)
                mods("4-press", .opt, at: 10); tick("4-held", at: 10.2); line("4-held")
                mods("4-release", [], at: 10.5); line("4-release")
                self.key("\u{1b}", code: 53); line("4-esc")
                // 5. ⌥, then R before 0.2 s: not begun (cancelled), ⌥R done (column.both); again to put the columns back
                mods("5-press", .opt, at: 20); waits("5-press"); press("5-r", "r", code: 15, .opt, at: 20.1); waits("5-r"); line("5-r")
                mods("5-release", [], at: 20.15); tick("5-tick", at: 20.5); line("5-tick")
                mods("5-press2", .opt, at: 21); press("5-r2", "r", code: 15, .opt, at: 21.1)
                mods("5-release2", [], at: 21.15); line("5-r2")
                // 5b. ⌥, then J (no key there; ⌥3 is fps's session.assign3 since I5): cancelled, nothing done
                mods("5b-press", .opt, at: 22); waits("5b-press")
                press("5b-3", "j", code: 38, .opt, at: 22.1); waits("5b-3")
                mods("5b-release", [], at: 22.15); tick("5b-tick", at: 22.5); line("5b-3")
                // 6. B shown, the window goes away (resign): back
                mods("6-press", .opt, at: 30); move("6-move", self.vPartPoint(b), at: 30.05); line("6-move")
                now = 30.3; self.c.lastOuts = []
                NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: self.c.window)
                outs("6-away"); line("6-away")
                mods("6-release", [], at: 30.5)
                // 7. B shown, a click on C: it ends there, C selected and shown; the pointer back on B shows nothing
                move("7-off", empty(), [], at: 39.9)
                mods("7-press", .opt, at: 40); move("7-move", self.vPartPoint(b), at: 40.05); line("7-move")
                if let q = self.vPartPoint(cc) { self.vClick(q, mods: [.option]) } else { say("VFREE 7 no box \(cc)"); self.vMisses += 1 }
                line("7-click")
                move("7-again", self.vPartPoint(b), at: 40.3); line("7-again")
                mods("7-release", [], at: 40.5); line("7-release")
                self.vSelect(a)
                // 8. a file's page: ⌥ held 0.3 s does nothing (no wait, no BUSY)
                let files = self.cfg.list("VERIFY.tabFiles")
                guard let f = files.first else { say("VFREE 8 no file"); self.vMisses += 1; self.vFreeEnd(clock, done); return }
                self.c.openFile(f)
                self.c.setFocus(.code)
                say("VFREE 8 page=\(self.c.code.current?.view == .board ? "board" : "other")")
                mods("8-press", .opt, at: 50); waits("8-press"); tick("8-tick", at: 50.3); mods("8-release", [], at: 50.35); line("8-code")
                self.key("[")
                loaded {
                    self.c.setFocus(.code)
                    say("VFREE 9 page=\(self.c.code.current?.view == .board ? "board" : "other")")
                    self.vSelect(a)
                    // 9. related to A only: a part hidden by it, where it was (nothing there now): the last part stays
                    let before: [(String, NSPoint)] = {
                        guard let (_, v, vp) = self.vNow, let vs = vp.screen else { return [] }
                        return vs.parts.compactMap { p in vp.partItem[p.id].flatMap { i in v.items[i].rect != .zero ? (p.name, NSPoint(x: v.items[i].rect.midX, y: v.items[i].rect.midY)) : nil } }
                    }()
                    self.key("f")
                    let hidden = before.first { n, pt in
                        guard let (_, v, vp) = self.vNow, let p = vp.screen?.parts.first(where: { $0.name == n }), let i = vp.partItem[p.id], vp.hides(i) else { return false }
                        let q = NSPoint(x: pt.x - v.offsetX, y: pt.y - v.offsetY)
                        return cv.bounds.contains(q) && cv.partUnder(q) == nil
                    }
                    say("VFREE 9 related=\(self.vNow?.2.relatedOf != nil ? 1 : 0) hidden=\(hidden?.0 ?? "-")")
                    // the selected part itself (its own outline; the pane's heading is the pointer's), then B
                    move("9-off", empty(), [], at: 59.9)
                    mods("9-press", .opt, at: 60); move("9-a", self.vPartPoint(a), at: 60.05); line("9-a")
                    move("9-b", self.vPartPoint(b), at: 60.1); line("9-b")
                    move("9-hidden", hidden.flatMap { _, pt in self.vNow.map { NSPoint(x: pt.x - $0.1.offsetX, y: pt.y - $0.1.offsetY) } }, at: 60.2)
                    line("9-hidden")
                    mods("9-release", [], at: 60.5); line("9-release")
                    self.key("f")
                    // 10. B shown, another page: it ends; back on the board with ⌥ still held, a move shows nothing
                    mods("10-press", .opt, at: 70); move("10-move", self.vPartPoint(b), at: 70.05); line("10-move")
                    self.c.openFile(f); line("10-file")
                    self.key("[")
                    loaded {
                        self.c.setFocus(.code)
                        move("10-back", self.vPartPoint(b), at: 70.4); line("10-back")
                        mods("10-release", [], at: 70.5); line("10-release")
                        // I11b (the review's fixes). 11. the part shown is hidden before the release (the related-only
                        // button pressed with ⌥ held hides it): the pane's scroll is given back all the same
                        self.vSelect(a)
                        ps.scroll(to: 60)
                        let scroll1 = ps.offset
                        move("11-off", empty(), [], at: 79.9)
                        mods("11-press", .opt, at: 80); move("11-move", self.vPartPoint(hidden?.0 ?? "-"), at: 80.05); line("11-move")
                        if let (_, _, vp) = self.vNow, vp.isBoard {
                            self.vClick(self.vCanvasPoint(NSPoint(x: vp.relatedRect.midX, y: vp.relatedRect.midY)), mods: [.option])
                        }
                        line("11-related")
                        mods("11-release", [], at: 80.5); line("11-release")
                        say("VFREE 11-scroll moved=\(scroll1 > 0 ? 1 : 0) back=\(abs(ps.offset - scroll1) < 0.5 ? 1 : 0)")
                        self.key("f")
                        // 12. the point is the pointer's own: over B on the board, moved on A's page over a place where
                        // the board has nothing, back on the board by a key: ⌥ held 0.2 s without a move shows nothing
                        let none = empty()
                        move("12-b", self.vPartPoint(b), [], at: 89)
                        self.vOpenPart(a) {
                            say("VFREE 12 page=\(self.vNow?.2.isPart == true ? "part" : "other")")
                            move("12-part", none, [], at: 89.5)
                            self.key("[")
                            loaded {
                                self.c.setFocus(.code)
                                mods("12-press", .opt, at: 90); tick("12-held", at: 90.2); line("12-held")
                                mods("12-release", [], at: 90.5)
                                // a menu opens: it is forgotten too
                                move("12-b2", self.vPartPoint(b), [], at: 91)
                                now = 91.1; self.c.lastOuts = []
                                NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: NSMenu())
                                outs("12-menu-open")
                                mods("12-press2", .opt, at: 92); tick("12-menu", at: 92.2); line("12-menu")
                                mods("12-release2", [], at: 92.5)
                                // a file's page (no canvas there) and back: forgotten
                                move("12-b3", self.vPartPoint(b), [], at: 93)
                                self.c.openFile(f)
                                self.key("[")
                                loaded {
                                    self.c.setFocus(.code)
                                    mods("12-press3", .opt, at: 94); tick("12-file", at: 94.2); line("12-file")
                                    mods("12-release3", [], at: 94.5)
                                    // 13. board.freeLook on a pair's key (f, board.relatedOnly when short): held
                                    // 0.25 s it begins (LONG) with B under the pointer; let go, back
                                    use(KeyMap.apply(["board.freeLook": ["f"]], .fps))
                                    say("VFREE 13 key=\(KeyText.k(.boardFreeLook) ?? "-")")
                                    move("13-b", self.vPartPoint(b), [], at: 99)
                                    keyEv("13-down", "f", code: 3, up: false, at: 100); tick("13-long", at: 100.25); line("13-long")
                                    keyEv("13-up", "f", code: 3, up: true, at: 100.5); line("13-up")
                                    // 14. on the mouse's button 4: pressed it begins (C under the pointer); moved
                                    // with the button held (otherMouseDragged) onto B; let go, back
                                    use(KeyMap.apply(["board.freeLook": ["mouse4"]], .fps))
                                    move("14-c", self.vPartPoint(cc), [], at: 109)
                                    button("14-down", 4, up: false, at: 110); line("14-down")
                                    drag("14-drag", self.vPartPoint(b), at: 110.1); line("14-drag")
                                    // 14b. (I11d) the button held, a drag over the right pane (off the canvas's visible
                                    // part): not the canvas's, B stays and the pointer's point is not written
                                    let kept = cv.pointer
                                    let off = cv.convert(NSPoint(x: ps.bounds.midX, y: ps.bounds.midY), from: ps)
                                    say("VFREE 14-off inside=\(cv.visibleRect.contains(off) ? 1 : 0)")
                                    drag("14-off", off, at: 110.2); line("14-off")
                                    say("VFREE 14-off pointer=\(cv.pointer == kept ? "kept" : "moved")")
                                    button("14-up", 4, up: true, at: 110.5); line("14-up")
                                    use(saved)
                                    // 15. ⌥, the pointer 2 pt from where it was at the press, ⌥R before 0.2 s: not
                                    // begun (cancelled), ⌥R done (twice: the columns back); ⌥ again, 5 pt: it begins
                                    let p0 = self.vPartPoint(b)
                                    move("15-b", p0, [], at: 119)
                                    mods("15-press", .opt, at: 120)
                                    move("15-2pt", p0.map { NSPoint(x: $0.x + 2, y: $0.y) }, at: 120.05); line("15-2pt")
                                    press("15-r", "r", code: 15, .opt, at: 120.1); press("15-r2", "r", code: 15, .opt, at: 120.12)
                                    line("15-r2")
                                    mods("15-release", [], at: 120.15)
                                    // the columns went and came back: B's place is measured again, ⌥ pressed there
                                    let p1 = self.vPartPoint(b)
                                    move("15-b2", p1, [], at: 120.9)
                                    mods("15-press2", .opt, at: 121)
                                    move("15-5pt", p1.map { NSPoint(x: $0.x + 5, y: $0.y) }, at: 121.05); line("15-5pt")
                                    mods("15-release2", [], at: 121.5); line("15-release2")
                                    // 16. ⌥ alone of another action (chat.talk made real in memory on ⌥, classic: no
                                    // board.freeLook): a move does not begin it, it begins at 0.2 s; the pane stays
                                    use(KeyMap.apply(["chat.talk": ["opt"]], .classic, live: [.chatTalk]))
                                    move("16-off", empty(), [], at: 129)
                                    mods("16-press", .opt, at: 130); move("16-move", self.vPartPoint(b), at: 130.05); waits("16-move")
                                    tick("16-held", at: 130.2); line("16-held")
                                    mods("16-release", [], at: 130.5)
                                    use(saved)
                                    // 17. ⌥, then the left list made the first responder before 0.2 s (as a click
                                    // there: the controller's focus is not written): the key input begins it at 0.2 s,
                                    // the board does not (not the board's context); let go. Then the other way (I11c):
                                    // the controller's focus left at the list, the figure the first responder: it begins
                                    func responder() {
                                        let r = self.c.window.firstResponder
                                        say("VFREE 17 responder=\(r === cv ? "canvas" : (r === self.c.nav.outline ? "nav" : "other")) focus=\(self.c.focus == .code ? "code" : (self.c.focus == .nav ? "nav" : "rail"))")
                                    }
                                    move("17-b", self.vPartPoint(b), [], at: 139)
                                    mods("17-press", .opt, at: 140); self.c.window.makeFirstResponder(self.c.nav.outline); responder()
                                    tick("17-held", at: 140.2); line("17-held")
                                    mods("17-release", [], at: 140.5)
                                    self.c.focus = .nav; self.c.window.makeFirstResponder(cv); responder()
                                    mods("17b-press", .opt, at: 141); tick("17b-held", at: 141.2); line("17b-held")
                                    mods("17b-release", [], at: 141.5); line("17b-release")
                                    self.c.setFocus(.code)
                                    // 18. B shown, a list comes up (the help): a move under it onto C leaves the
                                    // pane; let go, back
                                    move("18-off", empty(), [], at: 149)
                                    mods("18-press", .opt, at: 150); move("18-b", self.vPartPoint(b), at: 150.05); line("18-b")
                                    self.c.openHelp(); say("VFREE 18 list=\(self.c.overlay?.kind ?? "-")")
                                    move("18-c", self.vPartPoint(cc), at: 150.1); line("18-c")
                                    self.c.closeOverlay()
                                    mods("18-release", [], at: 150.5); line("18-release")
                                    // 19. (I11c) board.freeLook on two buttons (4 and 7): the second press while it is
                                    // held does nothing (what the first remembered stays), a drag with both held comes
                                    // through the window (I11d); the first release ends it,
                                    // the pane's scroll given back; the other release does nothing
                                    use(KeyMap.apply(["board.freeLook": ["mouse4", "mouse7"]], .fps))
                                    self.vSelect(a)
                                    ps.scroll(to: 60)
                                    let scroll3 = ps.offset
                                    move("19-b", self.vPartPoint(b), [], at: 159)
                                    button("19-down4", 4, up: false, at: 160); line("19-down4")
                                    button("19-down7", 7, up: false, at: 160.1); line("19-down7")
                                    drag("19-drag", self.vPartPoint(cc), at: 160.2); line("19-drag")
                                    button("19-up7", 7, up: true, at: 160.5); line("19-up7")
                                    button("19-up4", 4, up: true, at: 160.6)
                                    say("VFREE 19-scroll moved=\(scroll3 > 0 ? 1 : 0) back=\(abs(ps.offset - scroll3) < 0.5 ? 1 : 0)")
                                    // 19b. (I11d) board.freeLook on ⌥ and button 4: 4 begins it (B); ⌥, then R before
                                    // 0.2 s: ⌥'s wait is cancelled and ⌥R done, what 4 began goes on; ⌥R again puts the
                                    // columns back; 4 let go ends it
                                    use(KeyMap.apply(["board.freeLook": ["opt", "mouse4"]], .fps))
                                    move("19b-b", self.vPartPoint(b), [], at: 162)
                                    button("19b-down4", 4, up: false, at: 163); line("19b-down4")
                                    mods("19b-press", .opt, at: 163.1); waits("19b-press")
                                    press("19b-r", "r", code: 15, .opt, at: 163.2); waits("19b-r"); line("19b-r")
                                    mods("19b-release", [], at: 163.25)
                                    mods("19b-press2", .opt, at: 164); press("19b-r2", "r", code: 15, .opt, at: 164.1)
                                    mods("19b-release2", [], at: 164.15); line("19b-r2")
                                    button("19b-up4", 4, up: true, at: 164.5); line("19b-up4")
                                    use(saved)
                                    // 20. (I11c) no point at the press (another page and back by [, not moved since):
                                    // the wait's first move is where it is measured from, it does not begin; 2 pt on,
                                    // still waiting; 5 pt from the first: it begins
                                    self.c.openFile(f)
                                    self.key("[")
                                    loaded {
                                        self.c.setFocus(.code)
                                        let q0 = self.vPartPoint(b)
                                        mods("20-press", .opt, at: 170)
                                        move("20-first", q0, at: 170.02); waits("20-first"); line("20-first")
                                        move("20-2pt", q0.map { NSPoint(x: $0.x + 2, y: $0.y) }, at: 170.04); waits("20-2pt")
                                        move("20-5pt", q0.map { NSPoint(x: $0.x + 5, y: $0.y) }, at: 170.06); line("20-5pt")
                                        mods("20-release", [], at: 170.5); line("20-release")
                                        // I11b. The run of ⇧W ⇧S waits on its own clock, moved here by hand (StepClock's
                                        // manual mode): nothing opens unless the scene moves it. run: a run left;
                                        // opens: the runs' opens since the scene began
                                        let sc = self.c.stepClock
                                        sc.manual = true
                                        var opens0 = vStepOpens, beeps0 = vStepBeeps
                                        func run(_ step: String) {
                                            say("VFREE \(step) opens+=\(vStepOpens - opens0) beeps+=\(vStepBeeps - beeps0) run=\(self.c.fileRun == nil ? 0 : 1) page=\(self.vNow?.2.isBoard == true ? "board" : "other") row=\(self.c.nav.selected?.screen ?? self.c.nav.selected?.rel ?? "-")")
                                        }
                                        // 21. file.next on the mouse's button 6 (a tap: the key input's press, which
                                        // AppKit never saw), held on the board; ⌥ meanwhile: a drag with the button
                                        // held comes through the window to the board (dragsToBoard: a tap's button
                                        // too) and the pane follows it; let go, back. The run is ended by the scenario
                                        use(KeyMap.apply(["file.next": ["mouse6"]], .fps))
                                        move("21-off", empty(), [], at: 179)
                                        button("21-down6", 6, up: false, at: 180); run("21-down6")
                                        mods("21-press", .opt, at: 180.1); waits("21-press")
                                        drag("21-drag", self.vPartPoint(b), at: 180.15); line("21-drag")
                                        drag("21-drag2", self.vPartPoint(cc), at: 180.2); line("21-drag2")
                                        mods("21-release", [], at: 180.3); line("21-release")
                                        button("21-up6", 6, up: true, at: 180.4); run("21-up6")
                                        self.c.fileStepInterrupt(keep: false)
                                        // 22. file.next and board.freeLook on button 6 (a pair on the board): tapped,
                                        // the list steps (at the release); pressed again and held: the stop (0.15 s)
                                        // and the next do not open while it is held, board.freeLook begins at 0.25 s
                                        // (LONG, B under the pointer); let go: it ends, and what the list stopped on
                                        // opens at once (the stop came while held, I2i); back to the board by [
                                        use(KeyMap.apply(["file.next": ["mouse6"], "board.freeLook": ["mouse6"]], .fps))
                                        if let d = self.c.code.current { self.c.revealInNav(d) }     // the list on the board's row
                                        opens0 = vStepOpens; beeps0 = vStepBeeps
                                        move("22-b", self.vPartPoint(b), [], at: 189)
                                        button("22-down", 6, up: false, at: 190); button("22-up", 6, up: true, at: 190.05); run("22-tap")
                                        button("22-down2", 6, up: false, at: 190.1)
                                        sc.advance(0.15); run("22-stop")
                                        tick("22-long", at: 190.35); line("22-long")
                                        sc.advance(0.15); run("22-stop2")
                                        button("22-up2", 6, up: true, at: 190.6); run("22-up2")
                                        sc.manual = false
                                        use(saved)
                                        self.key("[")
                                        loaded {
                                            self.c.setFocus(.code)
                                            run("22-back")
                                            // 22b. the pair's wait ended by another press (⌥J: no action; ⌥3 is session.assign3 since I5) as its tap:
                                            // the button still down is a tap not let go yet (taps): the stop opens
                                            // nothing while it is held; let go, what the list stopped on opens at once
                                            use(KeyMap.apply(["file.next": ["mouse6"], "board.freeLook": ["mouse6"]], .fps))
                                            sc.manual = true
                                            if let d = self.c.code.current { self.c.revealInNav(d) }
                                            opens0 = vStepOpens; beeps0 = vStepBeeps
                                            button("22b-down", 6, up: false, at: 200)
                                            press("22b-3", "j", code: 38, .opt, at: 200.1); run("22b-3")
                                            sc.advance(0.15); run("22b-stop")
                                            button("22b-up", 6, up: true, at: 200.4); run("22b-up")
                                            sc.manual = false
                                            use(saved)
                                            self.key("[")
                                            loaded {
                                                self.c.setFocus(.code)
                                                run("22b-back")
                                                // 22c. (I11e) the same pair, the list from the screen home: tapped, the
                                                // list steps; pressed again: the stop comes while held and opens
                                                // nothing; let go before 0.25 s (a short press): its TAP steps the list
                                                // once more, nothing opens at the release, the new stop opens it
                                                use(KeyMap.apply(["file.next": ["mouse6"], "board.freeLook": ["mouse6"]], .fps))
                                                sc.manual = true
                                                if let app = self.c.nav.roots.first(where: { $0.app != nil }) {
                                                    self.c.nav.outline.expandItem(app)
                                                    if let r = app.kids().first(where: { $0.k == .screen && $0.screen == "home" }) { self.c.nav.select(r) }
                                                }
                                                opens0 = vStepOpens; beeps0 = vStepBeeps
                                                run("22c-home")
                                                button("22c-down", 6, up: false, at: 210); button("22c-up", 6, up: true, at: 210.05); run("22c-tap")
                                                button("22c-down2", 6, up: false, at: 210.1)
                                                sc.advance(0.15); run("22c-stop")
                                                button("22c-up2", 6, up: true, at: 210.2); run("22c-up2")
                                                sc.advance(0.15); run("22c-stop2")
                                                sc.manual = false
                                                use(saved)
                                                self.key("[")
                                                loaded {
                                                    self.c.setFocus(.code)
                                                    run("22c-back")
                                                    // 23. (I11e) file.next on button 6, pressed while the help is up (the
                                                    // key input takes it for nothing and keeps it until its release:
                                                    // dropped); the help closed, ⌥ held: a drag with the button still
                                                    // held comes to the board and the pane follows it; let go, back
                                                    use(KeyMap.apply(["file.next": ["mouse6"]], .fps))
                                                    opens0 = vStepOpens; beeps0 = vStepBeeps
                                                    move("23-off", empty(), [], at: 219)
                                                    self.c.openHelp(); say("VFREE 23 list=\(self.c.overlay?.kind ?? "-")")
                                                    button("23-down6", 6, up: false, at: 220)
                                                    say("VFREE 23-down6 button=\(self.c.input.holdsButton ? 1 : 0)"); run("23-down6")
                                                    self.c.closeOverlay(); say("VFREE 23-closed list=\(self.c.overlay?.kind ?? "-")")
                                                    mods("23-press", .opt, at: 220.1); waits("23-press")
                                                    drag("23-drag", self.vPartPoint(b), at: 220.15); line("23-drag")
                                                    drag("23-drag2", self.vPartPoint(cc), at: 220.2); line("23-drag2")
                                                    mods("23-release", [], at: 220.3); line("23-release")
                                                    button("23-up6", 6, up: true, at: 220.4)
                                                    say("VFREE 23-up6 button=\(self.c.input.holdsButton ? 1 : 0)"); run("23-up6")
                                                    use(saved)
                                                    self.vFreeEnd(clock, done)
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
        }
    }

    private func vFreeEnd(_ clock: @escaping () -> TimeInterval, _ done: @escaping () -> Void) {
        c.inputClock = clock
        c.armInput()
        say("VFREE misses=\(vMisses)")
        done()
    }
}
