import AppKit

// 03 15.12 (T18's step 23): emacs's and wordstar's keys, first the key input alone (KEYSEQ lines, SeqBench), then through the
// window (KEYLIVE lines): what waits in the status bar, what gives it up, the searches pressed again, the list of the tabs,
// the whole pages, the Ctrl keys in the lists and in the chat's input
private func liveLine(_ s: String) { say(s) }

extension Scenario {
    // MARK: - the key input alone

    func vEmacsSeqs() {
        let b = SeqBench(.emacs)
        let nav = KeyContext.page(.nav, .none), review = KeyContext.page(.code, .review), board = KeyContext.page(.code, .board)
        b.scene("done")
        b.press("x", 7, nav, .ctrl); b.press("f", 3, nav, .ctrl)
        b.press("x", 7, nav, .ctrl); b.press("b", 11, nav)
        b.press("x", 7, nav, .ctrl); b.press("b", 11, nav, .ctrl)
        b.press("x", 7, nav, .ctrl); b.press("p", 35, nav); b.press("p", 35, nav)
        b.press("g", 5, nav, .opt); b.press("g", 5, nav); b.press("g", 5, nav, .opt); b.press("g", 5, nav, .opt)
        b.press("c", 8, nav, .ctrl); b.press("3", 20, nav)
        b.press("x", 7, nav, .ctrl); b.press("c", 8, nav, .ctrl)
        b.scene("review")                  // a letter alone decides nothing, nor does Ctrl-C with the Ctrl still held
        for (ch, code) in [("a", 0), ("d", 2), ("u", 32)] as [(String, UInt16)] {
            b.press(ch, code, review); b.press("c", 8, review, .ctrl); b.press(ch, code, review, .ctrl)
            b.press("c", 8, review, .ctrl); b.press(ch, code, review)
        }
        b.scene("given up")                // Ctrl-G and Esc without a word, also where a sequence has not begun; an unknown key
        b.press("x", 7, nav, .ctrl); b.press("g", 5, nav, .ctrl); b.press("g", 5, nav, .ctrl)
        b.press("c", 8, board, .ctrl); b.press("g", 5, board, .ctrl); b.press("g", 5, board, .ctrl)
        b.press("x", 7, nav, .ctrl); b.press("\u{1b}", 53, nav)
        b.press("x", 7, nav, .ctrl); b.press("z", 6, nav); b.press("z", 6, nav)
        b.press("c", 8, .page(.code, .file), .ctrl); b.press("g", 5, review, .ctrl)      // another page in front meanwhile
        b.press("x", 7, nav, .ctrl); b.press("G", 5, nav, [.ctrl, .shift])               // with the ⇧ held (⇧M speaks)
        b.press("c", 8, nav, .ctrl); b.press("e", 14, nav, .ctrl)                        // no Ctrl it is not written with
        giveUpKeys()
        b.scene("late")                    // the letter of a Ctrl key pressed with the Ctrl late
        for (ch, code) in [("n", 45), ("p", 35), ("f", 3), ("b", 11), ("a", 0), ("e", 14), ("v", 9), ("s", 1), ("r", 15), ("g", 5), ("x", 7), ("c", 8)] as [(String, UInt16)] {
            b.press(ch, code, nav)
        }
        b.scene("windows")                 // a Ctrl key that is none of the window's does not act as its letter
        layoutWindows(b)
    }

    func vWordstarSeqs() {
        let b = SeqBench(.wordstar)
        let nav = KeyContext.page(.nav, .none), review = KeyContext.page(.code, .review), board = KeyContext.page(.code, .board)
        b.scene("done")                    // the keys after the first with the Ctrl still held or not
        for m in [[], .ctrl] as [KeyMods] {
            b.press("k", 40, nav, .ctrl); b.press("d", 2, nav, m)
            b.press("q", 12, nav, .ctrl); b.press("f", 3, nav, m)
            b.press("q", 12, nav, .ctrl); b.press("r", 15, nav, m)
            b.press("o", 31, nav, .ctrl); b.press("3", 20, nav, m)
            b.press("k", 40, nav, .ctrl); b.press("t", 17, nav, m)
        }
        b.scene("decisions")               // quitting, the editor and the review's decisions: only as they are written
        b.press("k", 40, nav, .ctrl); b.press("x", 7, nav, .ctrl); b.press("k", 40, nav, .ctrl); b.press("x", 7, nav)
        b.press("o", 31, nav, .ctrl); b.press("e", 14, nav, .ctrl); b.press("o", 31, nav, .ctrl); b.press("e", 14, nav)
        for (ch, code) in [("a", 0), ("d", 2), ("h", 4)] as [(String, UInt16)] {
            b.press(ch, code, review); b.press("o", 31, review, .ctrl); b.press(ch, code, review, .ctrl)
            b.press("o", 31, review, .ctrl); b.press(ch, code, review)
        }
        b.scene("given up")                // Ctrl-U, and Esc; u without the Ctrl is a key like any other
        b.press("k", 40, nav, .ctrl); b.press("u", 32, nav, .ctrl); b.press("u", 32, nav, .ctrl)
        b.press("o", 31, board, .ctrl); b.press("u", 32, board, .ctrl); b.press("u", 32, board, .ctrl)
        b.press("q", 12, nav, .ctrl); b.press("\u{1b}", 53, nav)
        b.press("q", 12, nav, .ctrl); b.press("u", 32, nav); b.press("q", 12, nav, .ctrl); b.press("z", 6, nav, .ctrl)
        b.press("q", 12, nav, .ctrl); b.press("U", 32, nav, [.ctrl, .shift])
        b.scene("late")
        for (ch, code) in [("e", 14), ("x", 7), ("s", 1), ("d", 2), ("r", 15), ("c", 8), ("l", 37), ("q", 12), ("k", 40), ("o", 31), ("a", 0)] as [(String, UInt16)] {
            b.press(ch, code, nav)
        }
        b.scene("windows")
        layoutWindows(b)
    }

    /// the key that gives up as keys.json has it: one that goes on with the layout's sequences, one written with ⇧, a
    /// sequence of keys.json that goes on with it; and a letter, while ⇧ is held to speak and in the chat's input
    private func giveUpKeys() {
        let nav = KeyContext.page(.nav, .none)
        func bench(_ name: String, _ p: KeyPreset, _ binds: [String: Any]) -> SeqBench {
            let b = SeqBench(KeyMap.apply(binds, p))
            b.scene(name); b.map.problems.forEach { say("KEYSEQ problem \($0.code) \($0.id) \($0.chord) \($0.text)") }
            return b
        }
        var b = bench("ctrl+c gives up", .emacs, ["input.cancel": ["ctrl+c"]])
        b.press("x", 7, nav, .ctrl); b.press("c", 8, nav, .ctrl); b.press("x", 7, nav, .ctrl); b.press("g", 5, nav, .ctrl)
        b = bench("ctrl+shift+g gives up", .emacs, ["input.cancel": ["ctrl+shift+g"]])
        b.press("x", 7, nav, .ctrl); b.press("G", 5, nav, [.ctrl, .shift]); b.press("x", 7, nav, .ctrl); b.press("g", 5, nav, .ctrl)
        b = bench("keys.json's own ctrl+x ctrl+g", .emacs, ["diff.toggleView": ["ctrl+x ctrl+g"]])
        b.press("x", 7, nav, .ctrl); b.press("g", 5, nav, .ctrl); b.press("c", 8, nav, .ctrl); b.press("g", 5, nav, .ctrl)
        b = bench("q gives up", .vim, ["input.cancel": ["q", "ctrl+g"]])
        let gives = { (ch: String, code: UInt16, m: KeyMods) in KeyFake.key(ch, code: code, m).map { "\(b.map.givesUp($0)) typing=\(b.map.givesUp($0, typing: true))" } ?? "-" }
        say("KEYSEQ q=\(gives("q", 12, [])) ⇧Q=\(gives("Q", 12, .shift)) ctrl+g=\(gives("g", 5, .ctrl)) esc=\(gives("\u{1b}", 53, [])) r=\(gives("r", 15, []))")
        KeyFake.down = []
    }

    /// every Ctrl letter in a list without a field, in one with it, in the dialog and in the chat's input: those that do
    /// something, one line each
    private func layoutWindows(_ b: SeqBench) {
        let codes: [UInt16] = [0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46, 45, 31, 35, 12, 15, 1, 17, 32, 9, 13, 7, 16, 6]
        for (ctx, name) in [(KeyContext.overlay(typing: false), "list"), (.overlay(typing: true), "typing"), (.dialog(executing: false), "dialog"),
                            (.chat(box: false), "chat")] {
            var acts: [String] = []
            for (i, code) in codes.enumerated() {
                let ch = String(UnicodeScalar(UInt8(97 + i)))
                if let e = KeyFake.key(ch, code: code, .ctrl) {
                    for o in b.inp.handle(e, ctx, busy: false, at: Double(i)).outs { acts.append("\(ch):\(o.line)") }
                }
                _ = KeyFake.key(ch, code: code, .ctrl, up: true).map { b.inp.handle($0, ctx, busy: false, at: Double(i) + 0.1) }
            }
            say("KEYSEQ ctrl in \(name) " + (acts.isEmpty ? "-" : acts.joined(separator: " ")))
        }
    }

    // MARK: - through the window

    /// the keys and the page as the window has them, for the KEYLIVE lines; the beeps since the last line
    private final class Live {
        let s: Scenario
        var beeps = 0
        let hook: (() -> Void)?
        init(_ s: Scenario) { self.s = s; hook = recBeepHook; recBeepHook = { [weak self] in self?.beeps += 1 } }
        func end() { recBeepHook = hook }
        var c: MainController { s.c }
        var line: Int { c.code.text.caretLine }
        var top: Int { Int((c.code.scroll.contentView.bounds.minY / Fonts.lineH).rounded()) }
        /// a press of the mouse through the window (a scenario's window hands it to no view): the click that ends a search
        func click() {
            guard let p = s.followPoint("code")?.0 else { say("no place to click"); return }
            for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { KeyFake.mouse(t, at: p, window: c.window.windowNumber).map { c.window.sendEvent($0) } }
        }
        func type(_ t: String) { c.overlay?.input?.stringValue = t }
        /// the figure in front: what is selected (with none, the part its arrows take back), its scroll, its folds
        var figure: String {
            guard let v = c.code.specOn?.v else { return "-" }
            return "\(v.sel.map(String.init) ?? "none " + (v.verify?.lastPick ?? "-")) \(Int(v.offsetX)),\(Int(v.offsetY)) \(v.folded.sorted())"
        }
        var name: String { ((c.code.current?.rel ?? "-") as NSString).lastPathComponent }
        func ctrl(_ ch: String, _ code: UInt16) { s.key(ch, code: code, mods: .control) }
        func opt(_ ch: String, _ code: UInt16) { s.key(ch, code: code, mods: .option) }
        func say(_ what: String) { liveLine("KEYLIVE \(what)" + (beeps > 0 ? " beeps=\(beeps)" : "")); beeps = 0 }
        func bar(_ what: String) { say("\(what) bar=\"" + (c.input.waiting == nil ? "-" : c.status.label.stringValue) + "\"") }
        func at(_ what: String) { say("\(what) \(name) line=\(line + 1) focus=\(c.focus) overlay=\(c.overlay?.kind ?? "-")") }
        /// the text selected, and which of the matches of it in the page it is
        func match(_ what: String) {
            let r = c.code.text.selectedRange(), ns = (c.code.current?.text ?? "") as NSString
            let t = r.length > 0 && r.location + r.length <= ns.length ? ns.substring(with: r) : ""
            var n = 0, from = 0
            while !t.isEmpty, from < r.location {
                let h = ns.range(of: t, options: .caseInsensitive, range: NSRange(location: from, length: ns.length - from))
                if h.location == NSNotFound || h.location >= r.location { break }
                n += 1; from = h.location + h.length
            }
            say("\(what) overlay=\(c.overlay?.kind ?? "-")" + (t.isEmpty ? " line=\(line + 1)" : " match=\"\(t)\" no=\(n + 1)"))
        }
        func list(_ what: String) {
            let o = c.overlay
            say("\(what) overlay=\(o?.kind ?? "-") row=\(o?.table.selectedRow ?? -1) of \(o?.items.count ?? 0)")
        }
    }

    /// the steps both layouts have, with each one's keys
    private struct LiveKeys {
        var begins: [(String, () -> Void)] = []                          // each key that begins sequences
        var giveUp: () -> Void = {}
        var pageDown: () -> Void = {}, pageUp: () -> Void = {}, top: () -> Void = {}, bottom: () -> Void = {}
        var down: () -> Void = {}, up: () -> Void = {}
        var tabs: () -> Void = {}, board: () -> Void = {}, chat: () -> Void = {}, sessions: () -> Void = {}, quick: () -> Void = {}
        var find: () -> Void = {}, findNext: () -> Void = {}             // the find's window, and the next match from it
        var rows: [() -> Void] = []                                      // the searches' keys in a list: its rows
        var none: () -> Void = {}                                        // a Ctrl key with no action
    }

    func vEmacs(_ done: @escaping () -> Void) {
        let l = Live(self)
        var k = LiveKeys()
        k.begins = [("ctrl+x", { l.ctrl("x", 7) }), ("ctrl+c", { l.ctrl("c", 8) }), ("opt+g", { l.opt("g", 5) }), ("ctrl+h", { l.ctrl("h", 4) })]
        k.giveUp = { l.ctrl("g", 5) }
        k.pageDown = { l.ctrl("v", 9) }; k.pageUp = { l.opt("v", 9) }; k.top = { l.opt("<", 43) }; k.bottom = { l.opt(">", 47) }
        k.down = { l.ctrl("n", 45) }; k.up = { l.ctrl("p", 35) }
        k.tabs = { l.ctrl("x", 7); self.key("b", code: 11) }
        k.board = { l.ctrl("c", 8); self.key("b", code: 11) }
        k.chat = { l.ctrl("c", 8); self.key("c", code: 8) }
        k.sessions = { l.ctrl("c", 8); self.key("s", code: 1) }
        k.quick = { l.ctrl("x", 7); l.ctrl("f", 3) }
        k.find = { l.ctrl("s", 1) }; k.findNext = { l.ctrl("s", 1) }; k.rows = [k.findNext, { l.ctrl("r", 15) }]; k.none = { l.ctrl("t", 17); l.opt("w", 13) }
        liveSteps(l, k, searches: { [self] in
            let word = "import"
            let type = l.type, end = { self.key("\r", code: 36) }
            k.top(); k.down(); k.down(); l.at("before the search")
            l.ctrl("s", 1); l.match("ctrl+s"); l.ctrl("s", 1); l.match("ctrl+s with nothing typed")
            type(word); l.ctrl("s", 1); l.match("ctrl+s"); l.ctrl("s", 1); l.match("ctrl+s"); l.ctrl("s", 1); l.match("ctrl+s")
            l.ctrl("r", 15); l.match("ctrl+r"); l.ctrl("g", 5); l.match("ctrl+g, back where it began"); l.ctrl("g", 5); l.match("ctrl+g again")
            // the window again after Enter, after another key, after a click; a match shown is not found again
            l.ctrl("s", 1); l.match("ctrl+s later"); end(); l.match("enter"); l.ctrl("s", 1); l.match("ctrl+s after enter")
            l.ctrl("s", 1); l.match("ctrl+s from a match"); k.down(); l.ctrl("s", 1); l.match("ctrl+s after a move"); l.ctrl("g", 5); l.match("ctrl+g closes it")
            l.ctrl("s", 1); l.ctrl("s", 1); l.match("ctrl+s ctrl+s"); l.click(); l.ctrl("s", 1); l.match("ctrl+s after a click"); l.ctrl("g", 5)
            // back where it began after Enter and after the keys of find.next too, not after a click
            k.top(); l.ctrl("s", 1); type(word); end(); l.match("enter"); key("g", code: 5, mods: .command); l.match("cmd+g")
            l.ctrl("g", 5); l.match("ctrl+g, back where it began"); l.ctrl("s", 1); end(); l.click(); l.ctrl("g", 5); l.match("ctrl+g after a click")
            k.bottom(); l.ctrl("r", 15); l.say("ctrl+r title=\"\(c.overlay?.titleText ?? "-")\""); end(); l.match("enter, up")
            l.ctrl("r", 15); type("no such word"); l.ctrl("r", 15); l.match("ctrl+r with none"); l.ctrl("r", 15); l.match("ctrl+r after none"); l.ctrl("g", 5)
            // keys.json's sequences: all the keys of one are one press
            let was = keymap
            keymap = KeyMap.apply(["find.forward": ["ctrl+x y"], "page.cancel": ["ctrl+x z"]], .emacs)
            k.top(); l.ctrl("x", 7); key("y", code: 16); l.match("ctrl+x y"); type(word); l.ctrl("s", 1); l.match("ctrl+s in the window")
            l.ctrl("x", 7); key("y", code: 16); l.match("ctrl+x y again"); l.ctrl("x", 7); key("z", code: 6); l.match("ctrl+x z, back where it began")
            keymap = was
            c.findTerm = ""
        }, done)
    }

    func vWordstar(_ done: @escaping () -> Void) {
        let l = Live(self)
        var k = LiveKeys()
        k.begins = [("ctrl+q", { l.ctrl("q", 12) }), ("ctrl+k", { l.ctrl("k", 40) }), ("ctrl+o", { l.ctrl("o", 31) })]
        k.giveUp = { l.ctrl("u", 32) }
        k.pageDown = { l.ctrl("c", 8) }; k.pageUp = { l.ctrl("r", 15) }
        k.top = { l.ctrl("q", 12); l.ctrl("r", 15) }; k.bottom = { l.ctrl("q", 12); self.key("c", code: 8) }
        k.down = { l.ctrl("x", 7) }; k.up = { l.ctrl("e", 14) }
        k.tabs = { l.ctrl("k", 40); l.ctrl("t", 17) }
        k.board = { l.ctrl("o", 31); self.key("b", code: 11) }
        k.chat = { l.ctrl("o", 31); l.ctrl("c", 8) }
        k.sessions = { l.ctrl("o", 31); self.key("s", code: 1) }
        k.quick = { l.ctrl("k", 40); self.key("e", code: 14) }
        k.find = { l.ctrl("q", 12); self.key("f", code: 3) }; k.findNext = { l.ctrl("l", 37) }; k.rows = [k.findNext]; k.none = { l.ctrl("v", 9) }
        liveSteps(l, k, searches: { [self] in
            let type = l.type
            k.top(); l.ctrl("q", 12); l.ctrl("f", 3); l.match("ctrl+q ctrl+f"); type("import"); l.ctrl("l", 37); l.match("ctrl+l in the window")
            l.ctrl("l", 37); l.match("ctrl+l"); l.ctrl("l", 37); l.match("ctrl+l"); l.ctrl("u", 32); l.match("ctrl+u, back where it began")
            k.down(); l.ctrl("q", 12); l.ctrl("f", 3); type("import"); key("\r", code: 36); l.match("enter"); l.ctrl("u", 32); l.match("ctrl+u, back where it began")
            l.ctrl("u", 32); l.match("ctrl+u again")
            c.findTerm = ""
        }, done)
    }

    private func liveSteps(_ l: Live, _ k: LiveKeys, searches: @escaping () -> Void, _ done: @escaping () -> Void) {
        specOpen(cfg.str("VERIFY.spec"), line: nil)
        c.setFocus(.code)
        for (n, p) in k.begins { p(); l.bar(n); k.giveUp(); l.bar("given up") }
        k.begins[0].1(); key("\u{1b}", code: 53); l.bar("esc"); k.begins[0].1(); key("z", code: 6); l.bar("z")
        let file = cfg.str("VERIFY.longFile")
        c.openFile(file); c.setFocus(.code)
        vWait({ self.c.code.current?.rel == file }) { [self] in
            let page = max(1, Int(c.code.scroll.contentView.bounds.height / Fonts.lineH) - 2), last = (c.code.current?.lineCount ?? 1) - 1
            k.bottom(); l.say("bottom last=\(l.line == last)"); k.pageDown(); l.say("page down at the end last=\(l.line == last)")
            k.top(); l.say("top line=\(l.line + 1) top=\(l.top)"); k.pageUp(); l.say("page up at the top line=\(l.line + 1)")
            k.down(); k.down(); k.down(); k.up(); l.at("down down down up")
            k.pageDown(); l.say("page down a screen but two=\(l.top == page) caret at its height=\(l.line == page + 2)")
            k.pageDown(); l.say("page down again=\(l.top == 2 * page) caret=\(l.line == 2 * page + 2)")
            k.pageUp(); k.pageUp(); l.say("page up twice top=\(l.top) line=\(l.line + 1)")
            searches()
            // far from where it began: the page goes back as it was too; a Ctrl key with no action moves nothing
            k.top(); k.pageDown(); k.pageDown(); k.pageDown()
            let from = (l.line, l.top); k.find(); l.type("import"); k.findNext(); l.say("a search far away moved=\(l.top < from.1)")
            k.giveUp(); l.say("back line=\(l.line == from.0) top=\(l.top == from.1)"); k.none(); l.say("no action line=\(l.line == from.0) top=\(l.top == from.1)")
            // lines of several rows: their heights are estimates until drawn. With the match in the middle the scroll's number
            // alone did not bring the page back (measured: it stayed at the match); with one near the top it did
            let long = messageDoc("long lines", (0..<6000).map { $0 == 3000 ? "needle" : String(repeating: "word ", count: $0 * 7 % 90 + 1) })
            long.wrap = true; c.code.show(long); k.bottom(); k.pageUp(); k.pageUp()
            let seen = (l.line, c.code.topLine()); k.find(); l.type("needle"); k.findNext(); l.say("a search in the middle of long lines line=\(l.line + 1)")
            k.giveUp(); let now = c.code.topLine()
            l.say("back line=\(l.line == seen.0) top=\(now?.line == seen.1?.line && abs((now?.off ?? 0) - (seen.1?.off ?? 99)) < 1)"); c.code.close(long)
            c.findTerm = ""
            // the list at the side: the rows shown but for two; a spec's page
            key("t"); c.setFocus(.nav)
            let o = c.nav.outline
            if let first = c.nav.roots.first { c.nav.select(first) }; let r0 = o.selectedRow, rows = o.numberOfRows
            k.pageDown(); l.say("list page down=\(o.selectedRow - r0 == min(rows - 1 - r0, c.nav.pageRows)) rows=\(c.nav.pageRows > 2)")
            k.pageUp(); l.say("list page up=\(o.selectedRow == r0)")
            c.fileStepInterrupt(keep: false)
            specOpen(cfg.str("VERIFY.large"), line: nil); c.setFocus(.code)
            let cv = c.code.spec.canvas
            cv.setOffset(0)
            k.pageDown(); l.say("figure page down=\(abs((cv.v?.offsetY ?? 0) - min(cv.maxOffset, cv.bounds.height * 0.9)) < 1)"); k.pageUp(); l.say("figure page up=\(cv.v?.offsetY == 0)")
            let was = keymap
            keymap = KeyMap.apply(["canvas.pageDown": ["ctrl+z"]], was.preset)          // keys.json: a Ctrl key for the figure alone
            l.ctrl("z", 6); l.say("keys.json's figure page down=\((cv.v?.offsetY ?? 0) > 0)"); keymap = was; cv.setOffset(0)
            // a search in the figure, its match in a fold: back with the selection, the scroll and the folds as they were
            figureSearch(l, k)
            // the tabs: the one shown before first, the one in front last
            c.openFile(file); c.setFocus(.code)
            vWait({ self.c.code.current?.rel == file }) { [self] in
                k.tabs(); l.list("tabs")
                let titles = { self.c.overlay?.items.map(\.title.string) ?? [] }
                l.say("tabs first is another=\(!(titles().first ?? "").contains("いまのタブ")) last is this=\((titles().last ?? "").contains("いまのタブ"))")
                key("\r", code: 36); l.at("enter"); k.tabs(); key("\r", code: 36); l.at("tabs enter")
                k.tabs(); let all = titles().count
                c.overlay?.input?.stringValue = "branchruntime"; c.overlay?.setItems(c.overlay?.filter?("branchruntime") ?? [])
                l.say("tabs filtered=\(titles().count < all && titles().count > 0)"); k.giveUp(); l.list("given up")
                // a tab whose document is another one now (built again, with another path): still that tab, at its place in the list
                let last = c.code.docs.filter { $0 !== c.code.current }.min { $0.visitedAt < $1.visitedAt }
                let before = { k.tabs(); let t = titles(); k.giveUp(); return t }(), again = messageDoc("built again", ["built again"])
                k.tabs(); last.map { c.code.replace($0, with: again) }; let at = before.count - 2
                for _ in 0..<at { c.overlay?.move(1) }
                key("\r", code: 36); l.say("a tab built again meanwhile in front=\(c.code.current === again)"); c.code.close(again)
                let old = messageDoc("old", ["old"]), new = messageDoc("new", ["new"]), keep = c.code.current
                c.code.show(old); keep.map { c.code.show($0) }; old.visitedAt = .distantPast
                c.code.replace(old, with: new); k.tabs()
                l.say("a tab built again keeps its place=\(titles().dropLast().last?.hasPrefix("new") == true)"); k.giveUp(); c.code.close(new)
                k.tabs(); let gone = c.code.docs.filter { $0 !== c.code.current }.max { $0.visitedAt < $1.visitedAt }
                gone.map { c.code.close($0) }; key("\r", code: 36); l.at("a tab closed meanwhile")
                // a list with a field: the moves there, the rest the field's
                k.quick(); c.overlay?.setItems(c.overlay?.filter?("s") ?? []); l.list("quick"); k.down(); l.list("down"); k.up(); l.list("up")
                k.rows.forEach { $0(); l.list("the searches' key") }; k.giveUp(); l.list("given up")
                // a list without one: the key that begins a sequence does nothing there
                k.sessions(); l.list("sessions"); k.begins[0].1(); l.list(k.begins[0].0); k.begins[1].1(); l.list(k.begins[1].0); k.giveUp(); l.list("given up")
                k.chat(); l.say("chat focus=\(c.focus)"); k.begins[0].1(); l.bar("\(k.begins[0].0) in the chat"); k.giveUp(); l.say("given up focus=\(c.focus)")
                specOpen(cfg.str("VERIFY.spec"), line: nil)
                k.board()
                vWait({ self.vLoaded() }) { [self] in
                    let v = { self.vNow?.1 }
                    l.say("board=\(vNow?.2.isBoard == true) selected=\(v()?.sel != nil)"); if v()?.sel == nil { key("j") }
                    l.say("a part selected=\(v()?.sel != nil)"); k.giveUp(); l.say("given up selected=\(v()?.sel != nil)"); k.giveUp(); l.say("again")
                    // a search on the board: back to no selection, and to the part selected; built again meanwhile, no way back
                    let size = c.window.contentView?.bounds.size ?? .zero
                    c.window.setContentSize(NSSize(width: 900, height: size.height)); c.layoutRoot()
                    for _ in 0..<6 { key("+", code: 24, mods: .command) }       // wider than the window
                    let cv = c.code.spec.canvas
                    vWait({ VZoom.pct > 100 && VZoom.pct == cv.targetPct }) { [self] in
                        boardSearch(l, k, "from none"); c.code.specOn.map { $0.select($0.order[0]) }; boardSearch(l, k, "from a part")
                        boardScaled(l, k) { [self] in
                            key("0", code: 29, mods: .command); c.window.setContentSize(size); c.layoutRoot()
                            vWait({ VZoom.pct == 100 }) { [self] in
                                k.begins[1].1(); l.bar("\(k.begins[1].0) on the board"); k.giveUp()
                                k.find(); l.type(v().flatMap { b in b.items.last { $0.rect != .zero && !$0.mouseOnly }?.title } ?? ""); k.findNext()
                                let old = v(), found = old?.sel != nil
                                if let d = c.code.current { c.loadVerify(d) }
                                vWait({ v() != nil && v() !== old }) {
                                    k.giveUp(); l.say("a search on the board, built again in between found=\(found) selected=\(v()?.sel != nil)")
                                    l.end()
                                    say("VDUMP end"); done()
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// a match in a fold of the spec's page (every fold closed, scrolled a little), then back
    private func figureSearch(_ l: Live, _ k: LiveKeys) {
        guard let f = c.code.specOn, let v = f.v else { l.say("no figure"); return }
        v.folded = Set(v.items.map(\.toggles).filter { $0 >= 0 }); v.layout(width: f.canvas.bounds.width)
        let shown = f.order.map { v.items[$0].searchText.lowercased() }
        guard let first = f.order.first, let hid = v.items.last(where: { i in i.rect == .zero && i.title.count > 3 && !shown.contains { $0.contains(i.title.lowercased()) } })
        else { l.say("no fold hides a word"); return }
        f.select(first); f.canvas.setOffset(30)
        let was = l.figure
        k.find(); l.type(hid.title); k.findNext(); l.say("a search in the figure opened=\(v.folded.isEmpty) moved=\(l.figure != was && v.sel != first)")
        k.giveUp(); l.say("back as it was=\(l.figure == was)"); c.findTerm = ""
    }
    /// the board's part furthest to the right (of those only one has the name of), searched for from what is selected, then back
    private func boardSearch(_ l: Live, _ k: LiveKeys, _ what: String) {
        guard let f = c.code.specOn, let v = f.v else { l.say("no board"); return }
        let one = { (i: Int) in !f.order.contains { $0 != i && v.items[$0].searchText.range(of: v.items[i].title, options: .caseInsensitive) != nil } }
        guard let far = f.order.filter({ v.items[$0].title.count > 3 && $0 != v.sel && one($0) }).max(by: { v.items[$0].rect.minX < v.items[$1].rect.minX }) else { l.say("no part"); return }
        f.canvas.setOffsetX(0)
        let was = l.figure
        k.find(); l.type(v.items[far].title); k.findNext(); l.say("a search on the board \(what) selected=\(v.sel != nil) moved=\(l.figure != was) sideways=\(v.offsetX > 0)")
        k.giveUp(); l.say("back as it was=\(l.figure == was)"); c.findTerm = ""
    }
    /// from the part furthest from the corner to the first one, the scale changed there (no key), then back: that part in sight
    private func boardScaled(_ l: Live, _ k: LiveKeys, _ done: @escaping () -> Void) {
        guard let f = c.code.specOn, let v = f.v, let first = f.order.first,
              let far = f.order.max(by: { v.items[$0].rect.minX + v.items[$0].rect.minY < v.items[$1].rect.minX + v.items[$1].rect.minY }) else { l.say("no part"); return done() }
        f.select(far)
        k.find(); l.type(v.items[first].title); k.findNext()
        let moved = v.sel != far, pct = VZoom.pct
        f.canvas.requestZoom(pct * 2)
        vWait({ VZoom.pct != pct }) {
            k.giveUp()
            let b = NSRect(x: v.offsetX, y: v.offsetY, width: f.canvas.bounds.width, height: f.canvas.bounds.height)
            l.say("another scale after the search moved=\(moved) back=\(v.sel == far) in sight=\(b.intersects(v.items[far].rect))")
            self.c.findTerm = ""; done()
        }
    }
}
