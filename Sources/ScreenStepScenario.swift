import AppKit

// MARK: - 09 V6-41 (later-d D3): ⇧J / ⇧K with the board as the screens' view (VSCREENSTEP). From register's board: the
// list's profile/profile_header row opened (as Enter on it does: profile's board, in a new tab), then K twice and J three
// times; the fixture's profile has two sub specs (profile/profile_form, profile/profile_header), listed after
// profile. After each move: the tab's title, the screen list's selected row, the spec the shown board is of, and the
// number of tabs. The keys go through the key table (key(), as typed); nothing is posted to the system.

extension Scenario {
    func vScreenStep(_ done: @escaping () -> Void) {
        c.setScreenView("board")
        c.setMode(.screens)
        func line(_ step: String) {
            let d = c.code.current
            let row = c.nav.selected.flatMap { $0.k == .screen ? $0.screen : nil } ?? "-"
            say("VSTEP \(step) title=\(d?.title ?? "-") list=\(row) shown=\(d?.rel ?? "-") tabs=\(c.code.docs.count)")
        }
        guard let (app, _) = p.screen(for: "docs/screens/json/register.spec.json") else { say("VSTEP no register"); done(); return }
        c.openScreen(app, "register")
        c.selectScreenRow(app, "register")
        // first the list's profile/profile_header row (its board is profile's), then the keys
        let moves = ["sub", "K", "K", "J", "J", "J"]
        func next(_ i: Int) {
            vWait({ self.vNow == nil || self.vLoaded() }) { [self] in
                after(0.3) { [self] in
                    line(i == 0 ? "0-start" : "\(i)-\(moves[i - 1])")
                    guard i < moves.count else { done(); return }
                    if moves[i] == "sub" {
                        let sub = "profile/profile_header"
                        c.selectScreenRow(app, sub)
                        c.openMaybeScreen(app.specPath(sub))
                    } else { key(moves[i]) }
                    next(i + 1)
                }
            }
        }
        next(0)
    }
}
