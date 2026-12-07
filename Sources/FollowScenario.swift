import AppKit

// The follow's scenario steps (03 15.7 (I13), 09's T-FO; run under VCHAT by tools/run-chat.py). The follow reads only
// when a step says so (followManual), its 3 s wait and the key input's clock move with the steps (foAdvance), and the
// left button's state is the step's (foPressed). What the steps print is read only: the tab, its lines, the header.

extension Scenario {
    /// the scenario's time (the key input's clock and the follow's wait move with it) and the left button's state
    nonisolated(unsafe) static var followNow = 0.0
    nonisolated(unsafe) static var loadHeld = false     // I13w-b: foLoadHold (read on the load's thread)
    nonisolated(unsafe) static var followPressed = 0

    /// the follow's steps; false: not one of them
    func followStep(_ s: [String: Any], _ next: @escaping () -> Void) -> Bool {
        func str(_ k: String) -> String { (s[k] as? String) ?? ((s[k] as? NSNumber)?.stringValue ?? "") }
        func int(_ k: String, _ d: Int = 0) -> Int { (s[k] as? NSNumber)?.intValue ?? Int(str(k)) ?? d }
        func num(_ k: String) -> Double { (s[k] as? NSNumber)?.doubleValue ?? Double(str(k)) ?? 0 }
        switch str("do") {
        case "foSetup":                                // the follow reads by the steps, its clocks are the steps', in front
            c.followManual = true
            c.followClock.manual = true
            c.stepClock.manual = true                  // ⇧W ⇧S's stop moves with the steps too (T-FO 10)
            Scenario.followNow = 1000; Scenario.followPressed = 0
            c.inputClock = { Scenario.followNow }
            c.pressedMouse = { Scenario.followPressed }
            c.front = true
            c.switchSettle.fakeNow = 0                 // project.next's switch moves with the steps too (T-FO-14)
            next()
        case "foTick":                                 // the 2 s timer's turn, as the timer calls it (a read when in front)
            if c.following == nil { say("FOLLOW tick off") }
            c.followTick { next() }
        case "foFront":                                // in front (on: 1, read at once as when the window comes back) or not
            if int("on") == 1 { c.front = true; c.followFront { next() } } else { c.front = false; c.followBack(); next() }
        case "foAdvance":                              // the clocks move on by s seconds; what is due then is done
            Scenario.followNow += num("s"); c.followClock.advance(num("s")); c.stepClock.advance(num("s")); c.switchSettle.advance(num("s"))
            next()
        case "foPressed": Scenario.followPressed = int("n"); next()     // 3.6: the left button held (1) or not (0)
        case "foRelease": c.followReleased(); next()                     // 3.6: AppKit's tracking ended (let go)
        case "foPerform":                              // an action as its key gives it (perform: the follow sees it first)
            if let a = KeyAction(rawValue: str("action")) { _ = c.perform(a) } else { say("FOLLOW no action \(str("action"))") }
            next()
        case "foQuietOpen":                            // later-a (c5): a page shown not by the user (navQuiet, as a
            c.navQuietly { c.openFile(str("rel")) }; next()      // number's slotOpenLast or a review's build landing)
        case "foBoardOpen": c.sessionBoardBegin(); next()       // later-a A6: session.board's hold (the list)
        case "foBoardDigit":                           // later-a A6: a number in the list of sessions (overlay.slotN)
            if c.overlay?.kind == "sessions" { c.sessionBoardDigit(int("n")) } else { say("FOLLOW no list") }
            next()
        case "foPress":                                // a made press at a place, through the window's door for the
            // follow (MainWindow.followDoor, sendEvent's first part); AppKit does not get it (no tracking, no key window).
            // Made now (its time the uptime, as AppKit's); before: made just before the window came in front (I13b)
            guard let (pt, type, mods) = followPoint(str("at")) else { say("FOLLOW no place \(str("at"))"); next(); return true }
            let t = int("before") == 1 ? c.frontSince - 0.05 : ProcessInfo.processInfo.systemUptime
            guard let e = NSEvent.mouseEvent(with: type, location: pt, modifierFlags: mods, timestamp: t, windowNumber: c.window.windowNumber,
                                             context: nil, eventNumber: 0, clickCount: max(1, int("count", 1)), pressure: 1) else { next(); return true }
            let look = c.window.followDoor(e)
            if look && !(s["hold"] as? Bool ?? false) { c.followReleased() }
            next()
        case "foWheel":                                // a made wheel turn at a place, handed to the window (sendEvent)
            guard let (pt, _, _) = followPoint(str("at")), let cg = scenarioWheel(.line, -3, 0, command: false),
                  let top = NSScreen.screens.first?.frame.maxY else { say("FOLLOW no wheel"); next(); return true }
            cg.location = CGPoint(x: pt.x, y: top - pt.y)       // an event with no window: its locationInWindow is this
            if let e = NSEvent(cgEvent: cg) { c.window.sendEvent(e) }
            next()
        case "foClass":                                // 3.5's function, row by row (the runner wrote what each gives)
            for r in (s["rows"] as? [[Any]]) ?? [] {
                guard r.count == 6, let k = FollowEvent(rawValue: (r[0] as? String) ?? ""), let h = FollowHit(rawValue: (r[1] as? String) ?? "")
                else { say("FOLLOW class bad row"); continue }
                func b(_ i: Int) -> Bool { (r[i] as? NSNumber)?.boolValue ?? false }
                say("FOLLOW class \(k.rawValue) \(h.rawValue) jump=\(b(2) ? 1 : 0) double=\(b(3) ? 1 : 0) front=\(b(4) ? 1 : 0) code=\(b(5) ? 1 : 0)"
                    + " -> \(followClass(k, hit: h, jump: b(2), double: b(3), front: b(4), codeFirst: b(5)).rawValue)")
            }
            next()
        case "foScrollTo":                             // the scroll put by hand (not a look): file line n at off below the top
            let cp = c.code
            if let d = cp.current, cp.specOn == nil {
                if int("line") == 0 { followPut(0) }   // line 0: the top
                else { let l = d.displayLine(forFileLine: int("line")); followPut(l, off: -num("off")) }
            }
            next()
        case "foTopLine":                              // the scroll put by hand with the hunk header (kind: hunk) or the
            let cp = c.code                            // deleted line (kind: del) nearest above file line n at the top
            // (back: that many lines further up, a line of the same kind: T-FO-16's run of deleted lines)
            if let d = cp.current, cp.specOn == nil, let at = d.fileLine.firstIndex(where: { Int($0) == int("line") }) {
                let want: UInt8 = str("kind") == "del" ? LK.del : LK.hunk
                if let l0 = (0..<at).reversed().first(where: { d.kind[$0] == want }), l0 - int("back") >= 0, d.kind[l0 - int("back")] == want {
                    let l = l0 - int("back")
                    followPut(l, off: num("off"))
                    say("FOLLOW topline kind=\(str("kind")) line=\(l)")
                } else { say("FOLLOW no line \(str("kind"))") }
            } else { say("FOLLOW no line \(int("line"))") }
            next()
        case "foHold":                                 // what the reads find is held until foLetGo (T-FO-15)
            c.followHold = true; next()
        case "foTickHeld":                             // the 2 s timer's turn, its read held: on with the steps at once
            c.followTick(); next()
        case "foLetGo":                                // the held read acted on (after it came back)
            func poll() {
                guard let h = c.followHeld else { after(0.05) { poll() }; return }
                c.followHold = false; c.followHeld = nil; h(); next()
            }
            poll()
        case "foTargetGone":                           // I13d: the panel's target gone as a viz read drops its default
            c.chat.target = nil; c.chat.renderTargets(); next()                // (T-FO-7's way), not the user's pick
        case "foTable":                                // the tracked list read again (the 5 s timer's, .git/index moved)
            if let p = c.current { c.applyTable(p, p.readTable()) }
            next()
        case "foCaret":                                // the caret (len: a selection) at file line n, column col
            if let d = c.code.current, let l = d.fileLine.firstIndex(where: { Int($0) == int("line") }) {
                c.code.text.setSelectedRange(NSRange(location: Int(d.lineStarts[l]) + int("col"), length: int("len")))
            } else { say("FOLLOW no line \(int("line"))") }
            next()
        case "foGitOpen":                              // later-c C4: a file's git diff as the git list opens it (no follow)
            if let p = c.current { c.code.show(buildGitDiffDoc(p, rel: str("rel"))) }
            next()
        case "foOpen":                                 // a page opened by something that is not a key nor a press the
            c.openFile(str("rel")); next()             // window sorted (as a list's window or a chat link opens one)
        case "foViz":                                  // viz read again (the 15 s timer's): the follow's check, the chat's list
            DispatchQueue.global(qos: .userInitiated).async {
                let v = Viz(); v.fetch()
                DispatchQueue.main.async {
                    self.c.viz.take(v)
                    if self.c.chatOpen && v.ok { self.c.chatTargetsRebuild(v) }
                    self.c.followVizRead(v)
                    next()
                }
            }
        case "foLoadHold":                             // I13w-b: a first read's checkouts and AI read held (1) or let go (0)
            Scenario.loadHeld = int("on") == 1; next()
        case "foWaitOn":                               // I13w: a follow started (after a move) and its start's read done
            vWait({ self.c.following?.started == true && self.c.following?.reading == false }, next, limit: 60, step: 0.05)
        case "foWait":                                 // the read in flight done (the start's, after the key)
            func poll() { if let f = c.following, !f.started || f.reading { after(0.05) { poll() } } else { next() } }
            poll()
        case "foToggle": c.followToggle(); next()      // session.follow as its key calls it (classic has no key for it)
        case "foState": say(followLine(str("tag"))); next()
        default: return false
        }
        return true
    }

    /// the scroll put by hand with display line l at off below the top (line 0, no off: the top), laid out where it is
    /// (lineTopAt; not from the head: T-FO-16 reads what is laid out), measured again after the viewport's layout
    func followPut(_ l: Int, off: CGFloat = 0) {
        let cp = c.code
        func put() {
            let y = l == 0 && off == 0 ? 0 : (cp.lineTopAt(l) ?? 0) + off
            cp.scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, min(y, cp.text.frame.height - cp.scroll.contentView.bounds.height))))
            cp.scroll.reflectScrolledClipView(cp.scroll.contentView)
            cp.text.tlm.textViewportLayoutController.layoutViewport()
        }
        put()
        if l > 0, let t = cp.fragTop(l), abs(t + off - cp.scroll.contentView.bounds.minY) > 0.5 { put() }
    }

    /// a place in the window for a made press or wheel: the code's text (code), the vertical scroller (scroller), the
    /// left list (nav), the follow's tab (tab), its × (tabClose), the header's work words (header), the band (band),
    /// the chat's conversation (chat); a ⌘ (pointer.jump's) press on the text (jump)
    func followPoint(_ at: String) -> (NSPoint, NSEvent.EventType, NSEvent.ModifierFlags)? {
        let cp = c.code
        func mid(_ v: NSView, _ r: NSRect? = nil) -> NSPoint { let b = r ?? v.bounds; return v.convert(NSPoint(x: b.midX, y: b.midY), to: nil) }
        switch at {
        case "code": return (mid(cp.scroll, cp.scroll.contentView.frame.insetBy(dx: 40, dy: 40)), .leftMouseDown, [])
        case "jump": return (mid(cp.scroll, cp.scroll.contentView.frame.insetBy(dx: 40, dy: 40)), .leftMouseDown, keymap.pointerFlags(.pointerJump))
        case "right": return (mid(cp.scroll, cp.scroll.contentView.frame.insetBy(dx: 40, dy: 40)), .rightMouseDown, [])
        case "scroller":
            guard let s = cp.scroll.verticalScroller, !s.isHidden, s.frame.width > 0 else { return nil }
            return (mid(s), .leftMouseDown, [])
        case "nav": return (mid(c.nav.scroll), .leftMouseDown, [])
        case "header": return (mid(c.header.work), .leftMouseDown, [])
        case "feedButton": return (mid(c.header.feedButton), .leftMouseDown, [])     // later-a A1: 「通知」 (the feed closed)
        case "band": return (mid(c.status.label), .leftMouseDown, [])
        case "chat": return (mid(c.chat), .leftMouseDown, [])
        case "tab", "tabClose":
            guard let fd = cp.follow, let i = cp.docs.firstIndex(where: { $0 === fd }) else { return nil }
            let fr = cp.tabStrip.frames()
            guard i < fr.count else { return nil }
            let r = at == "tab" ? NSRect(x: fr[i].tab.minX + 4, y: fr[i].tab.midY - 2, width: 4, height: 4) : fr[i].close
            return (mid(cp.tabStrip, r), .leftMouseDown, [])
        default: return nil
        }
    }

    /// what the follow shows: on, the header's words (I13c: its number's digit by colour; the project), the band's word, the chip, the tab in front (the follow's or not,
    /// its page, lines, a short sha of its text), the place in sight (top: at the top; else the kept line and its
    /// height), the caret and the selection by file lines, the tabs, back, refusals, reads, opens and rebuilds
    func followLine(_ tag: String) -> String {
        let cp = c.code, f = c.following
        var view = "-", caret = "-"
        if let d = cp.current, cp.specOn == nil, !d.fileLine.isEmpty {
            // 5.3's place in sight, read here on its own (not by followView, which the reds change): the top; else the
            // first line with a file line's number from the line at the top down, and its height below the top
            let vis = cp.scroll.contentView.bounds
            if vis.minY <= 0 { view = "top" } else if let t = cp.text.lineFrames(in: vis).first(where: { $0.1 + $0.2 > vis.minY }),
                      let l = (t.0..<d.lineCount).first(where: { d.fileLine[$0] > 0 }), let m = cp.linesDown(from: t.0, to: l) {
                view = "\(d.fileLine[l])@\(Int((m.1 - m.0 + t.1 - vis.minY).rounded()))"
            } else { view = "none" }
            let r = cp.text.selectedRange()
            func at(_ o: Int) -> String {
                let l = d.lineIndex(forOffset: o)
                return l < d.fileLine.count && d.fileLine[l] > 0 ? "\(d.fileLine[l]):\(o - Int(d.lineStarts[l]))" : "d\(l):\(o - Int(d.lineStarts[l]))"
            }
            caret = r.length > 0 ? at(r.location) + "-" + at(NSMaxRange(r)) : at(r.location)
        }
        let d = cp.current
        let pid = c.current?.id ?? ""
        // I13c: the header's number (I5) and whether its digit has its heading square's colour
        var headNum = "-"
        if let f, let n = c.slots.number(of: f.id) {
            let a = c.header.follow.attributedStringValue, at = (VText.followHeadLead as NSString).length
            let col = at < a.length ? a.attribute(.foregroundColor, at: at, effectiveRange: nil) as? NSColor : nil
            headNum = "\(n):" + (col == SlotStrip.color(c.slotState(f.id)) ? "square" : "other")
        }
        return "FOLLOW state tag=\(tag) on=\(f != nil ? 1 : 0) head=\(jsonString(c.header.follow.stringValue)) headNum=\(headNum)"
            + " project=\(c.current?.name ?? "-")"
            + " note=\(jsonString(vFollowNote ?? "")) chip=\(jsonString(c.chat.chipField.stringValue))"
            + " want=\(c.followWant.map { "\($0.sid.prefix(8))@\($0.project)" } ?? "-")"
            + " front=\(d != nil && d === cp.follow ? 1 : 0) followTab=\(cp.follow.map { $0.pageKey } ?? "-") page=\(d?.pageKey ?? "-")"
            + " lines=\(d?.lineCount ?? 0) sha=\(chatSha8(d?.text ?? "")) view=\(view) caret=\(caret) tabs=\(cp.docs.count)"
            + " tabkeys=\(cp.docs.map { $0.pageKey }.joined(separator: ","))"
            + " back=\(c.backBy[pid]?.count ?? 0) refusals=\(vFollowRefusals) foreign=\(vForeignRefused) reads=\(f?.reads ?? 0) opens=\(f?.opens ?? 0) rebuilds=\(f?.rebuilds ?? 0)"
            + " next=\(f?.next ?? "-")"
            + " first=\(jsonString((d?.text ?? "").components(separatedBy: "\n").first ?? ""))"     // later-c C4: the page's first line
    }
}
