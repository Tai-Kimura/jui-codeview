import AppKit

// docs/verify/11 6: the VWIDE scenario. One launch runs one phase (V_WIDE_PHASE); tools/run-verify.py starts the
// viewer again with the same --state-dir for the phases that check what was remembered.

extension Scenario {
    func vWideSay(_ s: String) { say("VWIDE " + s) }
    func vWideCols() -> String {
        c.split.layoutSubtreeIfNeeded()
        func w(_ v: NSView) -> String { v.isHidden ? "-" : String(format: "%.1f", v.frame.width) }
        return "nav=\(c.navHidden ? "hidden" : "shown") rail=\(c.railHidden ? "hidden" : "shown") navW=\(w(c.navBox)) railW=\(w(c.rail))"
    }

    /// 11 1: what the split's delegate answers for each divider: 1, 0, or - when it does not answer
    func vWideDividers() -> String {
        let s = c.split
        func hide(_ i: Int) -> String {
            guard let b = s.delegate?.splitView?(s, shouldHideDividerAt: i) else { return "-" }
            return b ? "1" : "0"
        }
        func grab(_ i: Int) -> String {
            let r = NSRect(x: 0, y: 0, width: max(1, s.dividerThickness), height: s.bounds.height)
            guard let x = s.delegate?.splitView?(s, effectiveRect: r, forDrawnRect: r, ofDividerAt: i) else { return "-" }
            return x.width > 0 ? "1" : "0"
        }
        return "hide=\(hide(0)),\(hide(1)) grab=\(grab(0)),\(grab(1))"
    }

    func vWide(_ done: @escaping () -> Void) {
        vBegin()
        let phase = ProcessInfo.processInfo.environment["V_WIDE_PHASE"] ?? "colors"
        vWideSay("phase=\(phase) prefs read=\(c.prefs.readAs)")
        switch phase {
        case "colors": vWideColors(done)
        case "a": vWideA(done)
        case "b": vWideB(done)
        case "keep": vWideKeep(done)
        case "zoom": vWideZoom(done)
        case "mem": vWideMem(done)
        case "look": vWideLook(done)
        default: vWideSay("unknown phase"); done()
        }
    }

    /// 4 and 5e: the board, its right column and the legend; then both columns hidden, scrolled to the bottom
    /// (all six kinds and the four tiers in one picture)
    func vWideColors(_ done: @escaping () -> Void) {
        let spec = cfg.str("VERIFY.spec")
        vOpenBoard(spec) {
            self.vWideTiers()
            // 11 5h.3: the faint layers, read from what was drawn
            self.vSelect(self.cfg.str("VERIFY.method"))
            self.vDrawAll()
            if let vp = self.vNow?.2 {
                let f = { (x: CGFloat?) in x.map { String(format: "%.2f", $0) } ?? "-" }
                self.vWideSay("faint part=\(f(vp.drawn?.partAlpha)) line=\(f(vp.drawn?.lineAlpha))")
                vp.drawn = nil
            }
            self.vState("VWIDE-colors-board")
            self.shot("VWIDE-colors-board") {
                self.key("Z")
                self.c.code.spec.canvas.setOffset(100_000)
                self.vState("VWIDE-colors-wide")
                self.shot("VWIDE-colors-wide") {
                    self.key("Z")
                    self.key("l")
                    self.shot("VWIDE-colors-legend") {
                        (self.c.overlay?.content as? LegendView)?.scroll(by: 10000)
                        self.c.overlay?.needsDisplay = true
                        self.shot("VWIDE-colors-legend-end") {
                            self.c.closeOverlay()
                            self.vSelect(self.cfg.str("VERIFY.method"))
                            self.key("\r", code: 36)
                            self.vWait({ self.vLoaded() }) {
                                self.vState("VWIDE-colors-part")
                                self.shot("VWIDE-colors-part") { done() }
                            }
                        }
                    }
                }
            }
        }
    }

    /// 5e: the totals by tier and the badges
    func vWideTiers() {
        guard let (_, _, vp) = vNow, vp.tierTotals.count == 5 else { vWideSay("tiers -"); return }
        let t = vp.tierTotals
        vWideSay("tiers now=\(t[0]) check=\(t[1]) unmeasured=\(t[2]) verified=\(t[3]) excluded=\(t[4])")
        vWideSay("badges " + vp.badges.map { "\($0.name)=now:\($0.now)|check:\($0.check)" }.joined(separator: " "))
    }

    func vWideView() -> String {
        guard let d = c.code.current else { return "-" }
        switch d.view { case .board: return "board"; case .part: return "part"; case .file: return d.rel.hasSuffix(".spec.json") ? "spec" : "file"; default: return "other" }
    }
    func vWideScreen() -> String { c.currentScreen().map { $0.1 } ?? "-" }
    func vWidePrefs() -> String {
        let p = c.prefs.p
        return "screenView=\(p.screenView) nav=\(p.navHidden ? "hidden" : "shown") rail=\(p.railHidden ? "hidden" : "shown") zoom=\(p.boardZoom)"
    }
    /// waits for a board or part to finish loading (a spec is there at once)
    func vWideSettled(_ then: @escaping () -> Void) {
        vWait({ self.vNow == nil || self.vLoaded() }, then)
    }
    func vWideMove(_ k: String, _ then: @escaping () -> Void) {
        let before = vWideScreen()
        key(k)
        vWideSettled {
            let now = self.vWideScreen()
            self.vWideSay(now == before ? "edge key=\(k) screen=\(now)" : "screen=\(now) view=\(self.vWideView())")
            then()
        }
    }

    /// 6 1-2 and 5b: the columns, moving between screens, the button band
    func vWideA(_ done: @escaping () -> Void) {
        vWideSay("start \(vWideCols()) \(vWidePrefs())")
        let spec = cfg.str("VERIFY.spec")
        specOpen(spec, line: nil)
        key("Z"); vWideSay("Z \(vWideCols())")
        key("Z"); vWideSay("Z \(vWideCols())")
        key("R"); vWideSay("R \(vWideCols())")
        key("Z"); vWideSay("Z \(vWideCols())")
        key("Z"); vWideSay("Z \(vWideCols())")
        vWideWidthSteps()
        vWideButtons { self.vWideA2(done) }
    }
    /// 11 1 (2026-12-04): r and r leave the nav's width; the nav at 220, then back to 280 and hidden as before
    func vWideWidthSteps() {
        key("R")
        c.split.setPosition(220, ofDividerAt: 0)
        vWideSay("hold nav-220 \(vWideCols())")
        key("r"); vWideSay("hold rail-hidden \(vWideCols())")
        vWideSay("dividers rail-hidden \(vWideDividers())")     // the rail hidden, the nav shown (as the requester first saw the line)
        key("r"); vWideSay("hold rail-shown \(vWideCols())")
        key("R"); key("R"); vWideSay("hold nav-again \(vWideCols())")   // back to the remembered 220, not to the default 280
        c.split.setPosition(280, ofDividerAt: 0)
        key("R")
    }
    /// 11 1.1: the top row's two buttons do what R and r do; a still with both shown and one with both hidden
    func vWideButtons(_ then: @escaping () -> Void) {
        let h = c.header
        func click(_ b: SideButton, _ tag: String) {
            b.onClick?()
            c.root.layoutSubtreeIfNeeded()
            vWideSay("button \(tag) \(vWideCols()) tips='\(h.navButton.toolTip ?? "")|\(h.railButton.toolTip ?? "")' shown=\(h.navButton.shown)|\(h.railButton.shown)")
            vWideSay("dividers \(tag) \(vWideDividers())")
        }
        click(h.navButton, "left")
        vState("VWIDE-buttons-shown")
        shot("VWIDE-buttons-shown") {
            click(h.navButton, "left")
            click(h.railButton, "right")
            self.vState("VWIDE-buttons-hidden")
            self.shot("VWIDE-buttons-hidden") {
                click(h.railButton, "right")
                then()
            }
        }
    }
    func vWideA2(_ done: @escaping () -> Void) {
        key("g")
        vWideSettled {
            self.vWideSay("g view=\(self.vWideView()) \(self.vWidePrefs())")
            self.vWideMove("J") {
                self.vWideMove("K") {
                    self.vWideEdge {
                        self.vWideMove("J") {
                            self.vWideBand { done() }
                        }
                    }
                }
            }
        }
    }
    /// K until the first screen, then once more (the edge)
    func vWideEdge(_ then: @escaping () -> Void) {
        let before = vWideScreen()
        key("K")
        vWideSettled {
            if self.vWideScreen() == before { self.vWideSay("edge key=K screen=\(before)"); then() } else { self.vWideEdge(then) }
        }
    }
    /// 5b: the button band stays at the panel's bottom, scrolled or not
    func vWideBand(_ then: @escaping () -> Void) {
        let spec = cfg.str("VERIFY.spec")
        c.openFile(spec)
        key("g")
        vWideSettled {
            self.vSelect(self.cfg.str("VERIFY.method"))
            let ps = self.c.code.spec.partSide
            ps.invalidate(); ps.display()
            func line(_ tag: String) {
                guard let f = ps.footerFrame else { self.vWideSay("action \(tag) none"); return }
                let vis = ps.visibleRect.contains(f)
                self.vWideSay("action \(tag) bottom=\(Int(f.maxY.rounded())) pane=\(Int(ps.bounds.height.rounded())) visible=\(vis)")
            }
            line("top")
            ps.scroll(to: 100_000)
            line("scrolled")
            self.vState("VWIDE-band")
            self.shot("VWIDE-band") { then() }
        }
    }

    /// 6 3-4: what was remembered, Enter on a screen row, g closing the board, J on the spec
    func vWideB(_ done: @escaping () -> Void) {
        vWideSay("restart \(vWideCols()) \(vWidePrefs())")
        c.setMode(.screens)
        let target = cfg.str("screen")
        guard let p = c.current, let app = p.apps.first, app.specs.contains(target) else { vWideSay("no screen row"); done(); return }
        c.navSelected({ let it = NavItem(.screen, NSAttributedString(string: target)); it.app = app; it.screen = target; it.rel = app.specPath(target); return it }(), activate: true)
        vWideSettled {
            self.vWideSay("enter screen=\(self.vWideScreen()) view=\(self.vWideView())")
            self.key("g")
            self.vWideSettled {
                self.vWideSay("g view=\(self.vWideView()) \(self.vWidePrefs())")
                self.vWideMove("J") { done() }
            }
        }
    }

    /// 6 5-6: a prefs file not ours (or no --state-dir): the defaults, and g and Z change nothing on disk
    func vWideKeep(_ done: @escaping () -> Void) {
        vWideSay("keep \(vWideCols()) \(vWidePrefs())")
        vOpenBoard(cfg.str("VERIFY.spec")) {
            self.key("Z")
            self.vWideSay("after g Z \(self.vWideCols()) \(self.vWidePrefs())")
            self.key("Z")
            done()
        }
    }

    // MARK: 5a

    func vWideZoomSay(_ tag: String) {
        let cv = c.code.spec.canvas
        vWideSay("zoom \(tag) zoom=\(VZoom.pct) fits=\(cv.figureFits) ms=\(Int((vNow?.2.zoomMs ?? 0).rounded()))")
    }
    /// a ⌘ key, then the next frame (the change is put together and drawn once per frame)
    func vWideCmd(_ ch: String, _ code: UInt16, opt: Bool = false, times: Int = 1, _ then: @escaping () -> Void) {
        for _ in 0..<times { key(ch, code: code, mods: opt ? [.command, .option] : [.command]); c.code.spec.canvas.applyZoom() }
        after(0.05, then)
    }
    /// the item of the selected method and the name a click on its centre selects
    func vWideClickMethod() -> String {
        guard let (_, v, vp) = vNow, let pid = vp.screen?.parts.first(where: { $0.name == cfg.str("VERIFY.method") })?.id,
              let i = vp.partItem[pid] else { return "-" }
        let r = v.items[i].rect
        c.code.spec.canvas.setOffset(r.minY - 40); c.code.spec.canvas.setOffsetX(max(0, r.minX - 40))
        vSelectScreen()
        vClick(vCanvasPoint(NSPoint(x: r.midX, y: r.midY)))
        guard let (_, v2, vp2) = vNow else { return "-" }
        return vSelName(c.code.current!, v2, vp2)
    }

    func vWideZoom(_ done: @escaping () -> Void) {
        vWideSay("zoom start \(vWidePrefs())")
        vOpenBoard(cfg.str("VERIFY.spec")) {
            let at100 = self.vWideClickMethod()
            self.vWideCmd("=", 24, times: 2) {
                self.vWideZoomSay("plus2")
                self.vWideCmd("0", 29) {
                    self.vWideZoomSay("reset")
                    self.vWideCmd("-", 27, times: 7) {
                        self.vWideZoomSay("minus7")
                        self.vWideCmd("0", 29, opt: true) {
                            self.vWideZoomSay("fit")
                            self.c.code.spec.canvas.requestZoom(60); self.c.code.spec.canvas.applyZoom()
                            self.c.code.spec.canvas.setOffset(0); self.c.code.spec.canvas.setOffsetX(0)
                            self.vWideZoomSay("set60")
                            self.shot("VWIDE-zoom-60") {
                                self.c.code.spec.canvas.requestZoom(150); self.c.code.spec.canvas.applyZoom()
                                let at150 = self.vWideClickMethod()
                                self.vWideZoomSay("set150")
                                self.vWideSay("zoom click at100=\(at100) at150=\(at150) same=\(at100 == at150)")
                                self.shot("VWIDE-zoom-150") { done() }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: 5c (not a test: the memory with 1, 3 and 8 boards open and after closing them all)

    /// "STATE <name>" and wait for SIGUSR2, without a capture (the measuring script looks at the process meanwhile)
    func vWideHold(_ n: String, _ then: @escaping () -> Void) {
        after(0.5) {
            relieve()
            self.pendingShot = { self.after(0.1, then) }
            say("STATE \(n)")
        }
    }

    /// V_MEM_SPECS: the specs (comma-separated) whose boards are opened one after another; V_MEM_SIZE "WxH" the
    /// window's content size; V_MEM_HOLD the counts to hold at (default 1,3,8); V_MEM_MOVES the screen moves (J, and K
    /// back from the last screen) made after the last board, held as VMEM-J<n>
    func vWideMem(_ done: @escaping () -> Void) {
        let env = ProcessInfo.processInfo.environment
        let specs = (env["V_MEM_SPECS"] ?? "").split(separator: ",").map(String.init)
        let holds = (env["V_MEM_HOLD"] ?? "1,3,8").split(separator: ",").compactMap { Int($0) }
        let moves = Int(env["V_MEM_MOVES"] ?? "") ?? 0
        if let sz = env["V_MEM_SIZE"]?.split(separator: "x").compactMap({ Double($0) }), sz.count == 2 { vResize(sz[0], sz[1]) }
        if moves > 0 { c.prefs.update { $0.screenView = "board" } }      // J opens the next screen's board
        let cs = c.window.contentView?.bounds.size ?? .zero
        vWideSay("mem window=\(Int(cs.width))x\(Int(cs.height)) scale=\(c.window.backingScaleFactor)")
        if env["V_MEM_PRE"] == "1" { vWideHold("VMEM-start") { self.vWideMemRun(specs, holds, moves, done) }; return }
        vWideMemRun(specs, holds, moves, done)
    }
    func vWideMemRun(_ specs: [String], _ holds: [Int], _ moves: Int, _ done: @escaping () -> Void) {
        var i = 0
        func closeAll() {
            for d in self.c.code.docs { self.c.code.close(d) }
            self.vWideSay("mem closed tabs=\(self.c.code.docs.count)")
            self.vWideHold("VMEM-0", done)
        }
        func move(_ k: Int, _ dir: String) {
            guard k < moves else {
                vWideSay("mem moved \(moves) tabs=\(c.code.docs.count) screen=\(vWideScreen())")
                vWideHold("VMEM-J\(moves)", closeAll); return
            }
            let before = vWideScreen()
            key(dir)
            vWideSettled {
                if self.vWideScreen() == before { move(k, dir == "J" ? "K" : "J") }   // an end: turn back (not counted)
                else { move(k + 1, dir) }
            }
        }
        func next() {
            guard i < specs.count else {
                if moves > 0 { move(0, "J") } else { closeAll() }
                return
            }
            let rel = specs[i]; i += 1
            guard let (app, scr) = p.screen(for: rel) else { vWideSay("mem no screen \(rel)"); done(); return }
            c.openBoard(app: app, screen: scr)    // the board only (no spec tab: 8 boards stay within the 8 tabs)
            vWait({ self.vLoaded() }) {
                self.vWideSay("mem open \(i) tabs=\(self.c.code.docs.count) parts=\(self.vNow?.2.screen?.parts.count ?? 0)")
                if holds.contains(i) { self.vWideHold("VMEM-\(i)", next) } else { next() }
            }
        }
        next()
    }

    // MARK: 5f.3 (not a test: the look measured on the large and the partial sample)

    /// one frame's work: the change, then the figure (the canvas, which a scroll or a zoom draws again whole) drawn
    /// into a bitmap (off screen the window draws nothing by itself, so the drawing is done here)
    func vFrame(_ rep: NSBitmapImageRep, _ change: () -> Void) -> Double {
        let cv = c.code.spec.canvas
        let t0 = Date()
        change()
        cv.cacheDisplay(in: cv.bounds, to: rep)
        return Date().timeIntervalSince(t0) * 1000
    }
    func vPct(_ xs: [Double], _ q: Double) -> Double {
        guard !xs.isEmpty else { return 0 }
        let s = xs.sorted(); return s[min(s.count - 1, Int((Double(s.count - 1) * q).rounded()))]
    }

    /// V_LOOK_SPEC: spec (the partial sample's register) or large; the board, a hold for the memory and the idle CPU,
    /// then 40 pt per frame top to bottom and left to right (at 150 %, so there is a way across), then ⌘+ six times
    func vWideLook(_ done: @escaping () -> Void) {
        let which = ProcessInfo.processInfo.environment["V_LOOK_SPEC"] ?? "spec"
        let rel = cfg.str(which == "large" ? "VERIFY.large" : "VERIFY.spec")
        let t0 = Date()
        vOpenBoard(rel) {
            self.c.window.contentView?.displayIfNeeded()
            self.vWideSay(String(format: "look ready ms=%.0f", Date().timeIntervalSince(t0) * 1000))
            if which != "large" { self.vSelect(self.cfg.str("VERIFY.method")) }
            self.vWideSay("look \(which) parts=\(self.vNow?.2.screen?.parts.count ?? 0)")
            self.vWideHold("LOOK-open") {
                self.shot("LOOK-\(which)") {
                    let cv = self.c.code.spec.canvas
                    guard let rep = cv.bitmapImageRepForCachingDisplay(in: cv.bounds) else { done(); return }
                    let idle = (0..<5).map { _ in self.vFrame(rep) {} }      // the same draw with nothing changed
                    self.vWideSay(String(format: "look still median=%.1f", self.vPct(idle, 0.5)))
                    cv.requestZoom(150); cv.applyZoom()
                    cv.setOffset(0); cv.setOffsetX(0)
                    var ys: [Double] = [], xs: [Double] = []
                    var y: CGFloat = 0
                    while y < cv.maxOffset { y += 40; ys.append(self.vFrame(rep) { cv.setOffset(y) }) }
                    cv.setOffset(0)
                    var x: CGFloat = 0
                    while x < cv.maxOffsetX { x += 40; xs.append(self.vFrame(rep) { cv.setOffsetX(x) }) }
                    cv.setOffsetX(0)
                    cv.requestZoom(100); cv.applyZoom()
                    let all = ys + xs
                    self.vWideSay(String(format: "look frames n=%d down=%d across=%d p95=%.1f max=%.1f median=%.1f", all.count, ys.count, xs.count, self.vPct(all, 0.95), all.max() ?? 0, self.vPct(all, 0.5)))
                    var zs: [Double] = []
                    for _ in 0..<6 { zs.append(self.vFrame(rep) { cv.requestZoom(cv.targetPct + 10); cv.applyZoom() }) }
                    self.vWideSay(String(format: "look zoom n=%d max=%.1f median=%.1f pct=%d", zs.count, zs.max() ?? 0, self.vPct(zs, 0.5), VZoom.pct))
                    cv.requestZoom(150); cv.applyZoom(); cv.needsDisplay = true
                    self.vWideHold("LOOK-150", done)     // the memory at 150 %
                }
            }
        }
    }

    // MARK: 11 5j: closing tabs (VKEYS after T13; 09 V2-32). Every step is synchronous: no waits.

    /// the tab strip in one line: the tabs, the active tab's × square, the tabs whose × is drawn, the default view
    func vTabsLine(_ tag: String) {
        let s = c.code.tabStrip
        let fr = s.frames()
        let ai = s.tabs.firstIndex { $0.active }
        let x = ai.map { fr[$0].close } ?? .zero
        func n(_ v: CGFloat) -> Int { Int(v.rounded()) }
        say("VTABS \(tag) n=\(s.tabs.count) active='\(ai.map { s.tabs[$0].title } ?? "")' titles='\(s.tabs.map { $0.title }.joined(separator: "|"))' close=\(n(x.minX)),\(n(x.minY)) \(n(x.width))x\(n(x.height)) inside=\(ai != nil && s.bounds.contains(x) ? 1 : 0) marks=\(s.closeShown().map(String.init).joined(separator: ",")) screenView=\(c.prefs.p.screenView)")
    }

    func vTabsClose(_ done: @escaping () -> Void) {
        let s = c.code.tabStrip
        func event(_ t: NSEvent.EventType, _ p: NSPoint) -> NSEvent? {
            NSEvent.mouseEvent(with: t, location: s.convert(p, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: c.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: t == .leftMouseDown ? 1 : 0)
        }
        /// the pointer moves to p first, as a real pointer does before a press
        func move(_ p: NSPoint) { if let e = event(.mouseMoved, p) { s.mouseMoved(with: e) } }
        func click(_ down: NSPoint, _ up: NSPoint) {
            if let e = event(.leftMouseDown, down) { s.mouseDown(with: e) }
            if let e = event(.leftMouseUp, up) { s.mouseUp(with: e) }
        }
        func xMid(_ i: Int) -> NSPoint { let f = s.frames(); guard i < f.count else { return .zero }; return NSPoint(x: f[i].close.midX, y: f[i].close.midY) }
        func title(_ i: Int) -> NSPoint { let f = s.frames(); guard i < f.count else { return .zero }; return NSPoint(x: f[i].tab.minX + 20, y: f[i].tab.midY) }
        guard s.tabs.count == 5, s.tabs[4].active else { say("VTABS skipped n=\(s.tabs.count)"); done(); return }
        vTabsLine("TABS-0")
        move(title(0))
        vTabsLine("TABS-hover")
        move(xMid(3)); click(xMid(3), title(3)); vState("TABS-1")          // down on a background tab's × (drawn: the pointer is on it), up off it
        click(xMid(4), xMid(4)); vState("TABS-2"); vTabsLine("TABS-2")      // the shown board's ×
        move(xMid(3)); click(xMid(3), xMid(3)); vState("TABS-3"); vTabsLine("TABS-3")  // a background tab's ×, the pointer moved onto it
        let w = title(2)
        s.wheelDown(at: w, button: 4); s.wheelUp(at: w, button: 4); vState("TABS-4a")
        s.wheelDown(at: w, button: 3); s.wheelUp(at: w, button: 3); vState("TABS-4"); vTabsLine("TABS-4")
        // where tab 0's × would be: not drawn (the pointer has not moved since the wheel's close), so it selects
        click(xMid(0), xMid(0)); vState("TABS-4b")
        // down on the shown tab's ×, then a tab's title changes and comes back before the release (as a part's name
        // arriving in loadVerify does): the press is dropped, nothing closes. Tab 0 does not move while the button is
        // down; its × moved when it became the shown tab (TABS-4b), so the pointer goes to its title and back first, and
        // TABS-pressDown shows that × drawn and not held (marks=0) before the press
        let p0 = xMid(0)
        move(title(0)); move(p0)
        vTabsLine("TABS-pressDown")
        if let e = event(.leftMouseDown, p0) { s.mouseDown(with: e) }
        if c.code.docs.count > 1 {
            let d = c.code.docs[1], t = d.title
            d.title = t + " *"; c.code.refreshTabs()
            d.title = t; c.code.refreshTabs()
        }
        if let e = event(.leftMouseUp, p0) { s.mouseUp(with: e) }
        vState("TABS-press")
        key("w", mods: .command); vState("TABS-5")
        key("x"); vState("TABS-6")
        key("w", mods: .command); vState("TABS-7")
        done()
    }
}
