import AppKit

// MARK: - 09 V2-43 (03 15.8, I6): the session list with viz never read (VSBOARD). Launched with --no-viz, keys.json's
// preset fps (session.board on Tab held 0.25 s) and a state folder whose slots.json the runner wrote (numbers 1, 3 and
// 10). The key events are made here (KeyFake) and handed to the window's entry (sendEvent); the key input's clock is
// the scenario's and its timer's turns are called at the clock's times: nothing is posted to the system, the real
// pointer never moves, the clipboard is never read. One still of the list up (VSBOARD-open).

extension Scenario {
    func vSessionBoard(_ done: @escaping () -> Void) {
        let w = c.window.windowNumber
        var now = 0.0
        c.inputClock = { now }
        /// what the key input decided on the last event or timer
        func outs(_ step: String) { for o in c.lastOuts { say("VSBOARD \(step) \(o.line)") } }
        func ev(_ step: String, _ ch: String, _ code: UInt16, up: Bool, at t: Double) {
            now = t; c.lastOuts = []
            if let e = KeyFake.key(ch, code: code, [], up: up, window: w) { c.window.sendEvent(e); outs(step) }
            else { say("VSBOARD \(step) no event") }
        }
        func press(_ step: String, _ ch: String, _ code: UInt16, at t: Double) {
            ev(step, ch, code, up: false, at: t); ev(step + "-up", ch, code, up: true, at: t)
        }
        func tick(_ step: String, at t: Double) { now = t; c.lastOuts = []; c.inputTick(); outs(step) }
        /// the list's line (up, the row chosen, the width, the first line, the note line, the rows), the first
        /// responder and the number chosen now
        func line(_ step: String) {
            say("VSBOARD \(step) " + c.sessionBoardLine() + " focus=\(c.sessionBoardFocus()) now=\(c.slotNow.map(String.init) ?? "-")")
        }
        vResize(1200, 760)
        say("VSBOARD start key=\(KeyText.k(.sessionBoard) ?? "-") read=\(c.viz.fetchedAt == nil ? 0 : 1)")
        c.setFocus(.nav)
        // 1. Tab held 0.25 s: the list (the numbered sessions only, by number and name, the state —; no first line)
        ev("1-down", "\t", 48, up: false, at: 0); tick("1-long", at: 0.25); line("1-open")
        shot("VSBOARD-open") { [self] in
            // 2. s: the next row; 3. let go: closed, the focus back in the nav
            press("2-s", "s", 1, at: 0.5); line("2-down")
            ev("3-up", "\t", 48, up: true, at: 1); line("3-closed")
            // 4. from the right column: Esc closes it, the focus back there; the release after it does nothing
            c.setFocus(.rail)
            ev("4-down", "\t", 48, up: false, at: 2); tick("4-long", at: 2.25); line("4-open")
            press("4-esc", "\u{1b}", 53, at: 2.3); line("4-esc")
            ev("4-up", "\t", 48, up: true, at: 2.5); line("4-after")
            // 5. a short Tab: the next column, at its release
            c.setFocus(.nav)
            ev("5-down", "\t", 48, up: false, at: 3); ev("5-up", "\t", 48, up: true, at: 3.1); line("5-short")
            // 6. a window 900 wide: the list 80 narrower; 3 chooses the number's session and closes it
            vResize(900, 600)
            c.setFocus(.nav)
            ev("6-down", "\t", 48, up: false, at: 4); tick("6-long", at: 4.25); line("6-narrow")
            press("6-3", "3", 20, at: 4.3); line("6-number")
            ev("6-up", "\t", 48, up: true, at: 4.5); line("6-after")
            done()
        }
    }
}
