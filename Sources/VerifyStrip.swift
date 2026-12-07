import AppKit

// MARK: - 11 5j.10-5j.16: the tab strip scrolls sideways (VSTRIP; 09 V2-33, and V2-32's held × in its last steps). Every step is synchronous; the only waits
// are the stills. The clipboard is never read, no process is started and no event is posted to the system.

extension Scenario {
    func vStrip(_ done: @escaping () -> Void) {
        let s = c.code.tabStrip
        let files = cfg.list("VERIFY.tabFiles")
        func skipped() { say("VSTRIP skipped n=\(c.code.docs.count) files=\(files.count)"); done() }
        guard c.code.docs.isEmpty, files.count == 8 else { skipped(); return }
        for f in files { c.openFile(f) }
        guard c.code.docs.count == 8, s.tabs.last?.active == true else { skipped(); return }

        func n(_ v: CGFloat) -> Int { Int(v.rounded()) }
        /// the x range no end button covers (the 6 pt margins where there is none), from ends() and the width only
        func room() -> (lo: CGFloat, hi: CGFloat) {
            let e = s.ends()
            return (e.left != nil ? TabStrip.endW : 6, s.bounds.width - (e.right != nil ? TabStrip.endW : 6))
        }
        func whole(_ i: Int) -> Bool {
            let f = s.frames(), r = room()
            return i < f.count && f[i].tab.minX >= r.lo - 0.5 && f[i].tab.maxX <= r.hi + 0.5
        }
        func firstWholeOther() -> Int? { s.tabs.indices.first { whole($0) && !s.tabs[$0].active } }
        func lastWhole() -> Int? { s.tabs.indices.last { whole($0) } }
        var prev: CGFloat?
        /// one VSTRIP line from frames(), ends(), closeShown(), hotShown() and the width (never from the offset itself)
        func line(_ tag: String, _ extra: String = "") {
            let fr = s.frames(), w = s.bounds.width, e = s.ends(), r = room()
            let ai = s.tabs.firstIndex { $0.active }
            let off = fr.first.map { 6 - $0.tab.minX } ?? 0
            let mx = fr.isEmpty ? 0 : max(0, fr[fr.count - 1].tab.maxX - fr[0].tab.minX + 12 - w)
            let first = s.tabs.indices.first(where: whole), last = lastWhole()
            func ix(_ i: Int?) -> String { i.map(String.init) ?? "-" }
            func pt(_ v: CGFloat?) -> String { v.map { String(n($0)) } ?? "-" }
            let gap = fr.last.map { max(0, w - 6 - $0.tab.maxX) } ?? 0
            say("VSTRIP \(tag) n=\(s.tabs.count) active=\(ix(ai)) w=\(n(w)) off=\(n(off)) max=\(n(mx)) moved=\(n(off - (prev ?? off)))"
                + " left=\(off > 0.5 ? 1 : 0) right=\(off < mx - 0.5 ? 1 : 0) btn=\(e.left != nil ? 1 : 0),\(e.right != nil ? 1 : 0) hot=\(s.hotShown())"
                + " first=\(ix(first)) last=\(ix(last)) al=\(pt(ai.map { fr[$0].tab.minX - r.lo })) ar=\(pt(ai.map { r.hi - fr[$0].tab.maxX }))"
                + " fl=\(pt(first.map { fr[$0].tab.minX - r.lo })) lr=\(pt(last.map { r.hi - fr[$0].tab.maxX }))"
                + " aw=\(ai.map { whole($0) ? "1" : "0" } ?? "-") gap=\(n(gap)) marks=\(s.closeShown().map(String.init).joined(separator: ","))" + extra)
            prev = off
        }
        func event(_ t: NSEvent.EventType, _ p: NSPoint) -> NSEvent? {
            NSEvent.mouseEvent(with: t, location: s.convert(p, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: c.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: t == .leftMouseDown ? 1 : 0)
        }
        func move(_ p: NSPoint) { if let e = event(.mouseMoved, p) { s.mouseMoved(with: e) } }
        /// down and up at p without moving the pointer first
        func click(_ p: NSPoint) {
            if let e = event(.leftMouseDown, p) { s.mouseDown(with: e) }
            if let e = event(.leftMouseUp, p) { s.mouseUp(with: e) }
        }
        /// the pointer moves to p, then down and up there, as a real pointer does
        func press(_ p: NSPoint) { move(p); click(p) }
        func wheelClick(_ p: NSPoint) { s.wheelDown(at: p, button: 3); s.wheelUp(at: p, button: 3) }
        /// (0,0) when there is no such tab: it takes nothing (the tabs and the buttons start at y 4)
        func title(_ i: Int?) -> NSPoint { let f = s.frames(); guard let i, i < f.count else { return .zero }; return NSPoint(x: f[i].tab.minX + 20, y: f[i].tab.midY) }
        func xMid(_ i: Int) -> NSPoint { let f = s.frames(); guard i < f.count else { return .zero }; return NSPoint(x: f[i].close.midX, y: f[i].close.midY) }
        let y = 4 + TabStrip.xInset                                // the ‹ › centre: the ×'s height
        func leftEnd() -> NSPoint { NSPoint(x: TabStrip.endMark, y: y) }
        func rightEnd(_ inset: CGFloat) -> NSPoint { NSPoint(x: s.bounds.width - inset, y: y) }
        let inside = NSPoint(x: TabStrip.endW + 10, y: y)          // 10 pt right of the left button's inner edge
        /// S-wheelLine / S-wheelPixel (5j.11): an event made here (never posted) goes through scrollWheel(with:) itself;
        /// the line one has ⌘ set on it (set, never read). p = the event's precise flag; ok=1 when the tabs moved by
        /// the event's own delta (points when precise, lines × TabStrip.lineStep, 40) and by more than 0.5 pt
        func wheelEvent(_ tag: String, _ units: CGScrollEventUnit, _ v: Int32, command: Bool) {
            guard let cg = scenarioWheel(units, v, 0, command: command) else { line(tag, " p=- ok=0"); return }
            guard let e = NSEvent(cgEvent: cg) else { line(tag, " p=- ok=0"); return }
            let before = s.frames().first?.tab.minX ?? 0
            s.scrollWheel(with: e)
            let shift = (s.frames().first?.tab.minX ?? 0) - before
            let d = abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) ? e.scrollingDeltaX : e.scrollingDeltaY
            let want = d * (e.hasPreciseScrollingDeltas ? 1 : TabStrip.lineStep)
            line(tag, " p=\(e.hasPreciseScrollingDeltas ? 1 : 0) ok=\(abs(shift) > 0.5 && abs(shift - want) < 0.5 ? 1 : 0)")
        }
        /// S-nudge (5j.13): at the start, the first tab more than 4 pt past the right button's inner edge is scrolled
        /// to 4 pt hidden; › then aligns the tab beyond it
        func nudge() {
            s.scroll(dx: 0, dy: 10000, precise: true)
            let hi = s.bounds.width - TabStrip.endW
            guard let i = s.frames().firstIndex(where: { $0.tab.maxX > hi + 4.5 }) else { line("S-nudge", " cut=- next=-"); return }
            s.scroll(dx: -(s.frames()[i].tab.maxX - hi - 4), dy: 0, precise: true)
            let cut = s.frames()[i].tab.maxX - hi
            press(rightEnd(TabStrip.endMark))
            line("S-nudge", " cut=\(n(cut)) next=\(lastWhole().map { String($0 - i) } ?? "-")")
        }
        /// S-underX (5j.13): the active tab's right end goes 10 pt past the left button, so its × square (maxX − 23 …
        /// − 3) reaches under the button; a press inside that square but outside the button must not close it
        func underX() {
            guard let a = s.tabs.firstIndex(where: { $0.active }) else { line("S-underX", " under=-"); return }
            s.scroll(dx: TabStrip.endW + 10 - s.frames()[a].tab.maxX, dy: 0, precise: true)
            let f = s.frames()[a], under = s.ends().left.map { $0.intersects(f.close) } ?? false
            press(NSPoint(x: f.close.maxX - 2, y: y))
            line("S-underX", " under=\(under ? 1 : 0)")
        }
        /// S-reshow (5j.14): the shown page shown again, as a review's rebuild does; the strip stays
        func reshow() { if let d = c.code.current { c.code.show(d) }; line("S-reshow") }
        /// S-rebuild (handoff 17, 11 5j.14): the shown tab's page made again as a new document (a diff hunk opened from the
        /// right column does this) while the user has scrolled it out of view: the strip stays
        func rebuild() {
            // built as opening a file does (its lines counted), never a bare CodeDoc: the hint's timer reads the lines
            guard let p = c.current, let d = c.code.current, case .file = d.view else { line("S-rebuild", " file=0"); return }
            c.code.show(buildFileDoc(p, rel: d.rel)); line("S-rebuild", " file=1")
        }
        /// S-retitle (5j.14): the shown tab's title grows as a part's name arriving does, then comes back
        func retitle() {
            guard let d = c.code.current else { line("S-retitle"); return }
            let t = d.title
            d.title = t + "-with-a-longer-name"; c.code.refreshTabs()
            line("S-retitle")
            d.title = t; c.code.refreshTabs()
        }
        /// S-endWheel (5j.13): a left tab k is scrolled so its left end is 20 pt left of the ‹ centre: x 9 is on ‹ and
        /// on k, `inside` (x 38) is on k's visible part. The wheel button down on ‹ and up on k closes nothing
        func endWheel() {
            guard let k = s.frames().lastIndex(where: { $0.tab.minX <= TabStrip.endMark - 20 }) else { line("S-endWheel", " k=-"); return }
            s.scroll(dx: TabStrip.endMark - 20 - s.frames()[k].tab.minX, dy: 0, precise: true)
            s.wheelDown(at: leftEnd(), button: 3); s.wheelUp(at: inside, button: 3)
            line("S-endWheel", " k=\(k)")
        }

        /// 11 5j.2: the shown tab's × that came under a still pointer is held (09 V2-32, V2-32-held). n, the active
        /// tab, whether its × square holds q and whether its × is drawn
        func heldLine(_ tag: String, _ q: NSPoint, _ extra: String = "") {
            let a = s.tabs.firstIndex { $0.active }
            line(tag, " x=\(a.map { s.frames()[$0].close.contains(q) ? 1 : 0 } ?? 0) shown=\(a.map { s.closeShown().contains($0) ? 1 : 0 } ?? 0)" + extra)
        }
        /// narrow, at the start, a tab on the left shown; k: the first tab across ›, not shown, with a tab after it
        func heldStart() -> Int? {
            vResize(900, 560)
            s.scroll(dx: 0, dy: 10000, precise: true)
            press(title(0))
            let hi = s.bounds.width - TabStrip.endW
            guard let k = s.frames().firstIndex(where: { $0.tab.maxX > hi + 0.5 }), k + 1 < s.tabs.count, !s.tabs[k].active else { return nil }
            return k
        }
        /// the last tab shown with the strip at its start, the pointer 15 pt in from the right (inside › and, at the
        /// end, inside the last tab's × square); › pressed until the end: the last step brings that × under the pointer
        func heldByStep() -> NSPoint {
            vResize(900, 560)
            s.scroll(dx: 0, dy: -10000, precise: true)
            press(title(s.tabs.count - 1))
            s.scroll(dx: 0, dy: 10000, precise: true)
            let p = rightEnd(15)
            move(p)
            for _ in 0..<12 where s.ends().right != nil { click(p) }
            return p
        }
        func held() {
            // S-held0 / S-held0b / S-held0Move: at the start, the part of tab k left of › pressed: k is chosen and the
            // tabs' change (k grows to its full width) puts its × under the still pointer
            if let k = heldStart() {
                let p = NSPoint(x: s.bounds.width - TabStrip.endW - 5, y: y)
                press(p); heldLine("S-held0", p, " k=\(k) off0=\(Int(s.offset.rounded())) ak=\(s.tabs[k].active ? 1 : 0)")
                click(p); heldLine("S-held0b", p)
                move(NSPoint(x: p.x + 1, y: p.y)); heldLine("S-held0Move", NSPoint(x: p.x + 1, y: p.y))
            } else { line("S-held0", " k=-") }
            // S-held / S-held2 / S-heldWheel: k scrolled so 40 pt of it shows left of ›, that part pressed: reveal scrolls
            // k into view and brings its × under the still pointer. The wheel there (-30, +30) lets it go
            if let k = heldStart() {
                let hi = s.bounds.width - TabStrip.endW
                s.scroll(dx: (hi - 40) - s.frames()[k].tab.minX, dy: 0, precise: true)
                let off = s.offset, vis = hi - s.frames()[k].tab.minX
                let p = NSPoint(x: hi - 5, y: y)
                press(p)
                heldLine("S-held", p, " k=\(k) scrolled=\(off > 0 ? 1 : 0) vis=\(Int(vis.rounded())) revealed=\(s.offset != off ? 1 : 0) ak=\(s.tabs[k].active ? 1 : 0)")
                click(p); heldLine("S-held2", p)
                s.scroll(dx: -30, dy: 0, precise: true); s.scroll(dx: 30, dy: 0, precise: true); heldLine("S-heldWheel", p)
                // S-wheelUnder (16): the wheel brings the × back under a still pointer: it stays drawn
                let q = NSPoint(x: p.x + 1, y: p.y)
                s.scroll(dx: -30, dy: 0, precise: true); move(q); s.scroll(dx: 30, dy: 0, precise: true)
                heldLine("S-wheelUnder", q)
            } else { line("S-held", " k=-") }
            // S-heldRetitle: the last tab shown at the end, the pointer on its ×; its title grows. The strip settles back
            // to the same place, so the × did not move under the pointer and stays drawn
            vResize(900, 560)
            s.scroll(dx: 0, dy: -10000, precise: true)
            press(title(s.tabs.count - 1))
            if let d = c.code.current {
                let a = s.tabs.count - 1, m = xMid(a)
                move(m)
                let t0 = d.title
                d.title = t0 + "-with-a-longer-name"; c.code.refreshTabs()
                line("S-heldRetitle", " x=\(s.frames()[a].close.contains(m) ? 1 : 0) shown=\(s.closeShown().contains(a) ? 1 : 0)")
                d.title = t0; c.code.refreshTabs()
            } else { line("S-heldRetitle", " d=-") }
            // S-heldStep: › to the end holds the last tab's ×; three presses there (the first is D9's) close nothing
            var p = heldByStep()
            heldLine("S-heldStepHeld", p, " end=\(s.offset == s.maxOffset() ? 1 : 0)")
            for _ in 0..<3 { click(p) }
            heldLine("S-heldStep", p)
            // S-heldExit: the pointer leaves the strip: the held × shows
            p = heldByStep()
            heldLine("S-heldExit", p, " pre")
            if let e = NSEvent.enterExitEvent(with: .mouseExited, location: s.convert(p, to: nil), modifierFlags: [],
                                              timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: c.window.windowNumber,
                                              context: nil, eventNumber: 0, trackingNumber: 0, userData: nil) { s.mouseExited(with: e) }
            heldLine("S-heldExit", p)
            // S-heldElse: a press where nothing is (y 1, above the tabs) lets the held × go
            p = heldByStep()
            heldLine("S-heldElse", p, " pre")
            click(NSPoint(x: 1, y: 1)); heldLine("S-heldElse", p)
            // S-heldBang: 3 pt left of the held point, inside the held × square, without moving: chooses, closes nothing
            p = heldByStep()
            click(p)                                              // D9's dropped press first
            let n0 = s.tabs.count
            click(NSPoint(x: p.x - 3, y: p.y)); heldLine("S-heldBang", p, " closed=\(n0 - s.tabs.count)")
            // S-heldKey: the window stops being the key window (what its notification calls): the held × shows
            p = heldByStep()
            heldLine("S-heldKey", p, " pre")
            s.pointerForgotten(); heldLine("S-heldKey", p)
            // S-heldDrag (handoff 30, 11 5j.2): a press on the held × (it only chooses: nothing is pressed), then a drag handed to
            // the view 30 pt to the left and the release there: the pointer moved, so the × shows
            p = heldByStep()
            click(p)                                              // D9's dropped press first
            heldLine("S-heldDrag", p, " pre")
            let dp = NSPoint(x: p.x - 30, y: p.y)
            if let e = event(.leftMouseDown, p) { s.mouseDown(with: e) }
            if let e = event(.leftMouseDragged, dp) { s.mouseDragged(with: e) }
            heldLine("S-heldDrag", p, " mid")                      // the drag itself lets it go
            if let e = event(.leftMouseUp, dp) { s.mouseUp(with: e) }
            heldLine("S-heldDrag", p)
            // S-heldUp (handoff 30, 11 5j.2): the same without the drag event (a release away from the press, the drags not seen):
            // the release lets it go
            p = heldByStep()
            click(p)
            heldLine("S-heldUp", p, " pre")
            if let e = event(.leftMouseDown, p) { s.mouseDown(with: e) }
            if let e = event(.leftMouseUp, dp) { s.mouseUp(with: e) }
            heldLine("S-heldUp", p)
            // S-endSliver (handoff 31, 11 5j.10): from the end, the wheel stops 0.5 pt short of the grid's end m. When m is above the
            // raw end r (pre=1, the premise), that stop is within 0.5 pt of r, so the strip goes to the end and › does not
            // come back; measured from m it would stay there with › (end=0 btn=1,1)
            vResize(900, 560)
            s.scroll(dx: 0, dy: -10000, precise: true)
            let mEnd = s.maxOffset(), rEnd = s.rawMaxOffset()
            s.scroll(dx: s.offset - (mEnd - 0.5), dy: 0, precise: true)
            line("S-endSliver", " pre=\(mEnd > rEnd ? 1 : 0) end=\(s.offset == s.maxOffset() ? 1 : 0)")
            // S-heldResize: the last tab shown at the end, the pointer in its × square; the window 1 pt wider moves
            // that × 1 pt under the still pointer: held; moving shows it
            vResize(900, 560)
            s.scroll(dx: 0, dy: -10000, precise: true)
            press(title(s.tabs.count - 1))
            p = rightEnd(15); move(p)
            vResize(901, 560); heldLine("S-heldResize", p)
            move(NSPoint(x: p.x + 1, y: p.y)); heldLine("S-heldResizeMove", NSPoint(x: p.x + 1, y: p.y))
            // S-grid (handoff 23, 11 5j.10): the end raised onto the pixel grid; the strip's own end is that of its raw end; the
            // window's scale (2 on the machines these run on: the expectation fixes it)
            func g(_ m: CGFloat, _ sc: CGFloat) -> String { String(format: "%g", TabStrip.gridEnd(m, scale: sc)) }
            let sc = s.window?.backingScaleFactor ?? 1
            line("S-grid", " g=\(g(100.7, 1)),\(g(100.2, 1)),\(g(0.3, 1)),\(g(100.7, 2)),\(g(100.2, 2)) real=\(s.maxOffset() == TabStrip.gridEnd(s.rawMaxOffset(), scale: sc) ? 1 : 0) scale=\(String(format: "%g", sc))")
            // S-closeEnd: at the end, the last tab shown (the one before it seen just before), its × pressed: it closes
            // and the tab before it, shown next, has its × where the closed one was, under the still pointer: held.
            // The same point pressed again closes nothing; moving shows it
            vResize(900, 560)
            s.scroll(dx: 0, dy: -10000, precise: true)
            press(title(s.tabs.count - 2)); press(title(s.tabs.count - 1))
            let m = xMid(s.tabs.count - 1), n0e = s.tabs.count
            move(m); click(m); heldLine("S-closeEnd", m, " closed=\(n0e - s.tabs.count)")
            click(m); heldLine("S-closeEnd2", m, " closed=\(n0e - s.tabs.count)")
            move(NSPoint(x: m.x + 1, y: m.y)); heldLine("S-closeEndMove", NSPoint(x: m.x + 1, y: m.y))
            // S-sameWidth (handoff 29, 11 5j.2): wide, at the start; tabs 0 and 1 given titles past maxW (both as wide when shown);
            // 1 seen, then 0; 0's × pressed: 0 closes and 1, shown next at index 0 with the same width, has its × where
            // 0's was, under the still pointer: held, though index and place are the same. The same point again closes
            // nothing
            vResize(1440, 900)
            s.scroll(dx: 0, dy: 10000, precise: true)
            if c.code.docs.count > 2 {
                let d0 = c.code.docs[0], d1 = c.code.docs[1], t1 = d1.title
                d0.title = String(repeating: "w", count: 80); d1.title = String(repeating: "w", count: 81); c.code.refreshTabs()
                press(title(1)); press(title(0))
                let w0 = s.frames()[0].tab.width, x0 = s.frames()[0].close
                let q = xMid(0), n0s = s.tabs.count
                move(q); click(q)
                // xsame: the × after the close is where the closed one's was (the premise for the index's red)
                let x1 = s.frames()[0].close
                let xsame = abs(x1.minX - x0.minX) < 0.5 && abs(x1.minY - x0.minY) < 0.5 ? 1 : 0
                heldLine("S-sameWidth", q, " closed=\(n0s - s.tabs.count) same=\(abs(s.frames()[0].tab.width - w0) < 0.5 ? 1 : 0) xsame=\(xsame)")
                click(q); heldLine("S-sameWidth2", q, " closed=\(n0s - s.tabs.count)")
                d1.title = t1; c.code.refreshTabs()
            } else { line("S-sameWidth", " n=-") }
        }

        vResize(900, 560)
        line("S-0", " clip=\(s.clipsToBounds ? 1 : 0)")
        let steps: [(act: () -> Void, still: String?)] = [
            ({}, "VSTRIP-1-end"),
            ({ s.scroll(dx: 0, dy: 3, precise: false); line("S-line") }, nil),
            ({ s.scroll(dx: 30, dy: 0, precise: true); line("S-pixel") }, nil),
            ({ s.scroll(dx: 5, dy: -20, precise: true); line("S-diag") }, nil),
            ({ wheelEvent("S-wheelLine", .line, 1, command: true) }, nil),
            ({ wheelEvent("S-wheelPixel", .pixel, -10, command: false) }, nil),
            ({ move(title(firstWholeOther())); line("S-hover") }, nil),
            ({ s.scroll(dx: 0, dy: 10000, precise: true); line("S-start") }, "VSTRIP-2-start"),
            ({ self.key("["); line("S-back") }, nil),
            ({ self.key("]"); line("S-fwd") }, nil),
            ({ for _ in 0..<6 { self.key("[") }; line("S-back6") }, "VSTRIP-3-both"),
            ({ move(rightEnd(TabStrip.endMark)); line("S-hot") }, "VSTRIP-4-hot"),
            ({ press(rightEnd(TabStrip.endMark)); line("S-right") }, nil),
            ({ press(leftEnd()); line("S-left") }, nil),
            ({ nudge() }, nil),
            ({ underX() }, nil),          // tab 1 shown: about 120 pt to scroll it right
            ({ let k = firstWholeOther(); press(title(k))
               line("S-click", " hit=\(k.map { $0 < s.tabs.count && s.tabs[$0].active ? 1 : 0 } ?? 0)") }, nil),
            ({ s.scroll(dx: 0, dy: -10000, precise: true); line("S-end") }, nil),
            ({ reshow() }, nil),
            ({ rebuild() }, nil),
            ({ wheelClick(title(lastWhole())); line("S-closeWheel") }, nil),
            ({ press(title(lastWhole())); line("S-last") }, nil),
            // 15 pt in: inside the right button, and once it is gone, on the last tab (its × square is width - 29 … - 9).
            // The tab before the last is the shown one, so only D9 stops the second press: without it the last tab is chosen
            ({ press(title(s.tabs.count - 2)); s.scroll(dx: 0, dy: 3, precise: false)
               press(rightEnd(15)); click(rightEnd(15)); line("S-dead") }, nil),
            // the same with the wheel button: its press where › just went closes nothing (5j.13)
            ({ s.scroll(dx: 0, dy: 3, precise: false); press(rightEnd(15)); wheelClick(rightEnd(15)); line("S-deadWheel") }, nil),
            ({ retitle() }, nil),
            ({ if let a = s.tabs.firstIndex(where: { $0.active }), a > 0 { move(xMid(a - 1)); click(xMid(a - 1)) }
               line("S-closeX") }, nil),
            ({ endWheel() }, nil),
            ({ s.wheelDown(at: inside, button: 3); s.wheelUp(at: leftEnd(), button: 3); line("S-wheelOut") }, nil),
            ({ self.vResize(1440, 900); line("S-wide") }, "VSTRIP-5-fits"),
            ({ held() }, nil),
        ]
        var k = 0
        func next() {
            guard k < steps.count else { done(); return }
            let st = steps[k]; k += 1
            st.act()
            if let still = st.still { shot(still) { next() } } else { next() }
        }
        next()
    }
}
