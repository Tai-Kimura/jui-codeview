import AppKit

// MARK: - 11 5l: the whole figure, board.map (VMAP; 09 V2-36). Launched with keys.json's preset fps, where board.map is
// shift+m; every key goes through the window as a real press does. The waits are the boards' loading only. The
// clipboard is never read, no process is started and no event is posted to the system.

extension Scenario {
    func vMap(_ done: @escaping () -> Void) {
        vBegin()
        let spec = cfg.str("VERIFY.spec"), x = cfg.str("VERIFY.method"), y = cfg.str("VERIFY.helper")
        let cv = c.code.spec.canvas
        func map() { key("M", code: 46, mods: .shift) }
        func n(_ v: CGFloat) -> Int { Int(v.rounded()) }
        /// one VMAP line: the scale, the place, the selection's part id, the whole figure's state, prefs and the band
        func line(_ tag: String, _ extra: String = "") {
            let v = cv.v, vp = v?.verify
            let sel = v.flatMap { v in vp.flatMap { c.boardPick(v, $0) } } ?? "-"
            let band = c.status.label.stringValue
            say("VMAP \(tag) pct=\(VZoom.pct) offX=\(n(v?.offsetX ?? 0)) offY=\(n(v?.offsetY ?? 0)) sel=\(sel)"
                + " map=\(c.boardMap != nil ? 1 : 0) prefs=\(c.prefs.p.boardZoom) mark=\(band.contains(VText.boardMapOn) ? VText.boardMapOn : "-")" + extra)
        }
        /// centre=1: the selected part's box has its middle within 1 pt of the visible figure's middle, or the board
        /// stopped at the end it would have to go past to get there (per way: left of the middle only at the left or top
        /// end, right of it only at the right or bottom end)
        func centre() -> String {
            guard let v = cv.v, let i = v.sel, let m = cv.figureCentre() else { return " centre=-" }
            let r = v.items[i].rect
            let dx = r.midX - v.offsetX - m.x, dy = r.midY - v.offsetY - m.y
            let xs = abs(dx) <= 1 || (dx < 0 && v.offsetX <= 0.5) || (dx > 0 && v.offsetX >= cv.maxOffsetX - 0.5)
            let ys = abs(dy) <= 1 || (dy < 0 && v.offsetY <= 0.5) || (dy > 0 && v.offsetY >= cv.maxOffset - 0.5)
            return " centre=\(xs && ys ? 1 : 0)"
        }
        vOpenBoard(spec) {
            // 1. 150 %, X chosen, then moved across and down
            self.vSelect(x)
            cv.requestZoom(150); cv.applyZoom()
            cv.setOffsetX(min(cv.maxOffsetX, 120)); cv.setOffset(min(cv.maxOffset, (cv.v?.offsetY ?? 0) + 90))
            line("start", " moved=\((cv.v?.offsetX ?? 0) > 0 && (cv.v?.offsetY ?? 0) > 0 ? 1 : 0)")   // both ways sent, so back1 means something
            let off0 = (cv.v?.offsetX ?? 0, cv.v?.offsetY ?? 0)
            // 2, 3. the whole figure, and back to the same place
            map(); line("map1")
            let fit = VZoom.pct
            map(); line("back1", " same=\(cv.v?.offsetX == off0.0 && cv.v?.offsetY == off0.1 ? 1 : 0)")
            // 4. Y chosen on the whole figure: back, Y in the middle
            map(); self.vSelect(y); map(); line("back2", centre())
            // 5. ⌘+ twice on the whole figure (applied as the next frame does): back to 150
            map()
            self.key("=", code: 24, mods: .command); self.key("=", code: 24, mods: .command); cv.applyZoom()
            line("zoomed", " d=\(VZoom.pct - fit)")
            map(); line("back3")
            // 6. the selection cleared on the whole figure: back to the place before
            let off6 = (cv.v?.offsetX ?? 0, cv.v?.offsetY ?? 0)
            map(); self.key("\u{1b}", code: 53); map()
            line("back4", " same=\(cv.v?.offsetX == off6.0 && cv.v?.offsetY == off6.1 ? 1 : 0)")
            // 7. the whole figure, then a page that is no board: shift+m only beeps, the whole figure stays
            map(); line("map2")
            self.specOpen(spec, line: nil)
            map(); line("beep", " page=\(self.c.code.current?.view == .board ? "board" : "other")")
            // 8. another tab's board: back to the scale, its selection in the middle, the whole figure ends
            let noRecord = self.cfg.str("VERIFY.noRecord")
            self.vOpenBoard(noRecord) {
                map(); line("other", centre())
                // 9. the whole figure, then g (the board closed: its tab dropped) and g (opened again, a new document):
                // forgotten at the drop, so shift+m makes a new whole figure there; and back
                map(); line("map3")
                self.key("g"); line("dropped")
                self.key("g")
                self.vWait({ self.vLoaded() && self.c.code.current?.view == .board }) {
                    map(); line("reopen")
                    map(); line("reback")
                    // 10. the whole figure on this board, then the first board shown and this one closed by its ×
                    // while not shown: forgotten, and the band says so at once (no timer waited for)
                    map(); line("map4")
                    guard let b = self.c.code.current,
                          let a = self.c.code.docs.first(where: { $0.rel == spec && $0.view == .board }) else { line("closed", " tab=-"); done(); return }
                    self.c.code.show(a)
                    self.vWait({ self.vLoaded() }) {
                        let s = self.c.code.tabStrip
                        guard let k = self.c.code.docs.firstIndex(where: { $0 === b }), k < s.frames().count else { line("closed", " tab=-"); done(); return }
                        let f = s.frames()[k].close, p = NSPoint(x: f.midX, y: f.midY)
                        func ev(_ t: NSEvent.EventType) -> NSEvent? {
                            NSEvent.mouseEvent(with: t, location: s.convert(p, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: self.c.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: t == .leftMouseDown ? 1 : 0)
                        }
                        if let e = ev(.mouseMoved) { s.mouseMoved(with: e) }      // the × is drawn (and taken) under the pointer only
                        if let e = ev(.leftMouseDown) { s.mouseDown(with: e) }
                        if let e = ev(.leftMouseUp) { s.mouseUp(with: e) }
                        line("closed", " gone=\(self.c.code.docs.contains { $0 === b } ? 0 : 1)")
                        done()
                    }
                }
            }
        }
    }
}
