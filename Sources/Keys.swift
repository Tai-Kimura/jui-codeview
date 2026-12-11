import AppKit

// docs/verify/03 3.5: the only place that reads keyCode, characters and modifierFlags.
enum KeyAction: String, CaseIterable {
    // dialog (VConfirm.perform)
    case dialogCancel = "dialog.cancel", dialogPress = "dialog.press", dialogPrimary = "dialog.primary",
         dialogNext = "dialog.next", dialogPrev = "dialog.prev", dialogDown = "dialog.down", dialogUp = "dialog.up",
         dialogPageDown = "dialog.pageDown", dialogPageUp = "dialog.pageUp", dialogTop = "dialog.top",
         dialogBottom = "dialog.bottom", dialogCopy = "dialog.copy", dialogPickTarget = "dialog.pickTarget",
         dialogToggleCheck = "dialog.toggleCheck"
    // overlay (MainController.performOverlay)
    case overlayClose = "overlay.close", overlayUp = "overlay.up", overlayDown = "overlay.down", overlayPick = "overlay.pick",
         overlayNextProject = "overlay.nextProject", overlayPrevProject = "overlay.prevProject", overlayCloseLegend = "overlay.closeLegend"
    // 03 15.12: the in-page find's window: what is typed searched for down or up; the other lists do nothing with them
    case overlayFindNext = "overlay.findNext", overlayFindPrev = "overlay.findPrev"
    // the session list's (I6, 03 15.8): its numbers and their assignments; the other lists do nothing with them
    case overlaySlot1 = "overlay.slot1", overlaySlot2 = "overlay.slot2", overlaySlot3 = "overlay.slot3",
         overlaySlot4 = "overlay.slot4", overlaySlot5 = "overlay.slot5", overlaySlot6 = "overlay.slot6",
         overlaySlot7 = "overlay.slot7", overlaySlot8 = "overlay.slot8", overlaySlot9 = "overlay.slot9",
         overlaySlot10 = "overlay.slot10",
         overlayAssign1 = "overlay.assign1", overlayAssign2 = "overlay.assign2", overlayAssign3 = "overlay.assign3",
         overlayAssign4 = "overlay.assign4", overlayAssign5 = "overlay.assign5", overlayAssign6 = "overlay.assign6",
         overlayAssign7 = "overlay.assign7", overlayAssign8 = "overlay.assign8", overlayAssign9 = "overlay.assign9",
         overlayAssign10 = "overlay.assign10"
    // review (the change review's page with the focus in it)
    case reviewApprove = "review.approve", reviewSendBack = "review.sendBack", reviewHold = "review.hold"
    // canvas (SpecCanvas.keyDown)
    case canvasPageUp = "canvas.pageUp", canvasPageDown = "canvas.pageDown"
    // global (MainController.perform)
    case appQuit = "app.quit", appHelp = "app.help", projectSwitcher = "project.switcher", projectNext = "project.next",
         projectPrev = "project.prev", appNext = "app.next", appPrev = "app.prev", modeTree = "mode.tree", modeScreens = "mode.screens", modeChanges = "mode.changes",
         focusNext = "focus.next", focusPrev = "focus.prev", cursorUp = "cursor.up", cursorDown = "cursor.down",
         cursorLeft = "cursor.left", cursorRight = "cursor.right", itemOpen = "item.open", itemFold = "item.fold",
         foldOpen = "fold.open", foldClose = "fold.close",          // 03 15.11 (vim's zo zc)
         attentionNext = "attention.next", pageTop = "page.top", pageBottom = "page.bottom",
         pageHalfDown = "page.halfDown", pageHalfUp = "page.halfUp", // 03 15.11 (vim's Ctrl-D Ctrl-U)
         pageDown = "page.down", pageUp = "page.up",                 // 03 15.12 (Emacs' Ctrl-V, WordStar's Ctrl-C)
         pageCancel = "page.cancel",                                 // 03 15.12 (Emacs' Ctrl-G on the page)
         lineStart = "line.start", lineEnd = "line.end",
         noiseToggle = "noise.toggle", fileQuickOpen = "file.quickOpen",
         chainSlot1 = "chain.slot1", chainSlot2 = "chain.slot2", chainSlot3 = "chain.slot3", chainSlot4 = "chain.slot4",
         chainSlot5 = "chain.slot5", chainSlot6 = "chain.slot6", chainSlot7 = "chain.slot7", chainSlot8 = "chain.slot8",
         chainSlot9 = "chain.slot9", jumpBinding = "jump.binding", jumpTest = "jump.test",
         historyBack = "history.back", historyForward = "history.forward", findOpen = "find.open", findNext = "find.next",
         findPrev = "find.prev",
         findForward = "find.forward", findBackward = "find.backward",   // 03 15.12 (Emacs' Ctrl-S Ctrl-R)
         findProject = "find.project", gotoLine = "goto.line", changeNext = "change.next",
         changePrev = "change.prev", editorOpen = "editor.open", locationCopy = "location.copy",
         specToggleView = "spec.toggleView", diffToggleView = "diff.toggleView", peekOpen = "peek.open",
         tabClose = "tab.close", tabCloseOrWindow = "tab.closeOrWindow", columnRail = "column.rail", columnNav = "column.nav",
         columnBoth = "column.both", screenNext = "screen.next", screenPrev = "screen.prev",
         fileNext = "file.next", filePrev = "file.prev", tabNext = "tab.next", tabPrev = "tab.prev", tabReopen = "tab.reopen",
         tabList = "tab.list",                                           // 03 15.12 (Emacs' Ctrl-X b)
         boardToggle = "board.toggle",
         legendOpen = "legend.open", boardChangedOnly = "board.changedOnly", boardRelatedOnly = "board.relatedOnly",
         tagNext = "tag.next", tagPrev = "tag.prev",
         boardScrollStart = "board.scrollStart", boardScrollEnd = "board.scrollEnd", boardZoomIn = "board.zoomIn",
         boardZoomOut = "board.zoomOut", boardZoomReset = "board.zoomReset", boardZoomFit = "board.zoomFit",
         boardMap = "board.map"
    // board (the board with the focus in it; 11 5h.4)
    case boardDeselect = "board.deselect"
    // chat (12 5.1): chat.toggle and chat.focus are global; the others are the chat panel's (its input, and its boxes
    // that are only read: chat.edit.copy and chat.leave there, with chat.toggle). chat.attachImage (J2): the input's,
    // no key by default (keys.json gives one)
    case chatToggle = "chat.toggle", chatSend = "chat.send", chatNewline = "chat.newline", chatFocus = "chat.focus",
         chatLeave = "chat.leave", chatEditCut = "chat.edit.cut", chatEditCopy = "chat.edit.copy", chatEditPaste = "chat.edit.paste",
         chatEditSelectAll = "chat.edit.selectAll", chatEditUndo = "chat.edit.undo", chatEditRedo = "chat.edit.redo",
         chatAttachImage = "chat.attachImage",
         chatAddPlace = "chat.addPlace",             // 12 12 (I9): global, so the input types its key (I9b: a button acts there too)
         chatSendLeave = "chat.sendLeave",           // I5: the input's (chat), sends and goes back to the page
         chatSendFromPage = "chat.sendFromPage"      // I5 (03 15.6): global (the page's), sends the input's words
    // the sessions' numbers (I5, I-fps-design 3.3; 03 15.6): global
    case sessionSlot1 = "session.slot1", sessionSlot2 = "session.slot2", sessionSlot3 = "session.slot3",
         sessionSlot4 = "session.slot4", sessionSlot5 = "session.slot5", sessionSlot6 = "session.slot6",
         sessionSlot7 = "session.slot7", sessionSlot8 = "session.slot8", sessionSlot9 = "session.slot9",
         sessionSlot10 = "session.slot10",
         sessionAssign1 = "session.assign1", sessionAssign2 = "session.assign2", sessionAssign3 = "session.assign3",
         sessionAssign4 = "session.assign4", sessionAssign5 = "session.assign5", sessionAssign6 = "session.assign6",
         sessionAssign7 = "session.assign7", sessionAssign8 = "session.assign8", sessionAssign9 = "session.assign9",
         sessionAssign10 = "session.assign10",
         sessionPrevious = "session.previous", sessionNextWaiting = "session.nextWaiting"
    // 03 15.11: the session list opened by a press and up until it is closed (session.board's is up while held)
    case sessionList = "session.list"
    // 03 15.7 (I13): follow the chat target's session (fps ⇧O, classic none); global, so the input types its key
    case sessionFollow = "session.follow"
    // I10 (03 15.9): the feed of corner notifications shown or hidden; no key by default (keys.json gives one)
    case feedToggle = "feed.toggle"
    // reserved (03 3.5.2): in the table with no key; nothing is bound to them yet. They act while held (I 3.6);
    // board.freeLook is no longer reserved (I11: the board with the focus in it, fps's ⌥ held)
    // chat.wheel is no longer reserved (I12: fps's ⇧V held), nor chat.talk (I7: fps's t, ⇧T and the button 4 held)
    // session.board is no longer reserved (I6: fps's Tab held, a pair with focus.next)
    case chatTalk = "chat.talk", sessionBoard = "session.board", boardFreeLook = "board.freeLook", chatWheel = "chat.wheel"
    // 03 15.12: gives up what is under way: a sequence that waits for its next key, the words being spoken (chat.talk), the
    // cards of chat.wheel; looked up only then
    case inputCancel = "input.cancel"
    // pointer (the mouse: SpecCanvas, VerifyBoard, Code; 03 3.5.7)
    case pointerJump = "pointer.jump", pointerZoom = "pointer.zoom", pointerPanel = "pointer.panel"
    static func slot(_ n: Int) -> KeyAction? { (1...9).contains(n) ? KeyAction(rawValue: "chain.slot\(n)") : nil }
    var slotNumber: Int? { rawValue.hasPrefix("chain.slot") ? Int(rawValue.dropFirst(10)) : nil }
    /// session.slot1 … 10 and session.assign1 … 10 (I5): the session's number, 1 … 10 (10 is the key 0)
    static func sessionSlot(_ n: Int) -> KeyAction? { (1...10).contains(n) ? KeyAction(rawValue: "session.slot\(n)") : nil }
    static func sessionAssign(_ n: Int) -> KeyAction? { (1...10).contains(n) ? KeyAction(rawValue: "session.assign\(n)") : nil }
    var sessionSlotNumber: Int? { rawValue.hasPrefix("session.slot") ? Int(rawValue.dropFirst(12)) : nil }
    var sessionAssignNumber: Int? { rawValue.hasPrefix("session.assign") ? Int(rawValue.dropFirst(14)) : nil }
    /// overlay.slot1 … 10 and overlay.assign1 … 10 (I6): the session list's number, 1 … 10 (10 is the key 0)
    static func overlaySlot(_ n: Int) -> KeyAction? { (1...10).contains(n) ? KeyAction(rawValue: "overlay.slot\(n)") : nil }
    static func overlayAssign(_ n: Int) -> KeyAction? { (1...10).contains(n) ? KeyAction(rawValue: "overlay.assign\(n)") : nil }
    var overlaySlotNumber: Int? { rawValue.hasPrefix("overlay.slot") ? Int(rawValue.dropFirst(12)) : nil }
    var overlayAssignNumber: Int? { rawValue.hasPrefix("overlay.assign") ? Int(rawValue.dropFirst(14)) : nil }
}

/// what the page in the code column shows, for the key context (03 3.5.4)
enum KeyPage: String, CaseIterable { case none, file, diff, board, part, review
    init(_ v: DocView?) { switch v { case .file?: self = .file; case .diff?: self = .diff; case .board?: self = .board
                                     case .part?: self = .part; case .review?: self = .review; case nil: self = .none } }
}

/// where a key press lands (03 3.5.4): 25 contexts. chat: the first responder is in the chat panel (12 5.2 4), its
/// input or one of the boxes that are only read
enum KeyContext: Equatable {
    case dialog(executing: Bool), overlay(typing: Bool), page(Focus, KeyPage), chat(box: Bool), canvas
    /// fps's repeat goes on while the context stays the press's (I 3.6): the dialog, a list, the canvas, the page's
    /// focus. The page's kind is not compared: a move in the list opens the file under it, which can change the kind
    func sameRoom(_ o: KeyContext) -> Bool {
        if case .page(let f, _) = self, case .page(let g, _) = o { return f == g }
        return self == o
    }
    static let focusNames: [(Focus, String)] = [(.nav, "nav"), (.code, "code"), (.rail, "rail")]
    var name: String {
        switch self {
        case .dialog(let x): return x ? "dialog.executing" : "dialog"
        case .overlay(let t): return t ? "overlay.typing" : "overlay"
        case .page(let f, let p): return "page." + (KeyContext.focusNames.first { $0.0 == f }?.1 ?? "nav") + "." + p.rawValue
        case .chat(let box): return box ? "page.chat.box" : "page.chat.input"
        case .canvas: return "canvas"
        }
    }
    init?(name: String) {
        switch name {
        case "dialog": self = .dialog(executing: false)
        case "dialog.executing": self = .dialog(executing: true)
        case "overlay": self = .overlay(typing: false)
        case "overlay.typing": self = .overlay(typing: true)
        case "canvas": self = .canvas
        case "page.chat.input": self = .chat(box: false)
        case "page.chat.box": self = .chat(box: true)
        default:
            let p = name.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            guard p.count == 3, p[0] == "page", let f = KeyContext.focusNames.first(where: { $0.1 == p[1] })?.0,
                  let pg = KeyPage(rawValue: p[2]) else { return nil }
            self = .page(f, pg)
        }
    }
}

enum KeyResolve {
    static func resolve(_ e: NSEvent, _ ctx: KeyContext) -> KeyAction? { keymap.resolve(e, ctx) }
    /// the OS's repeat of a key held down, for an action that does not repeat (03 3.6 of I): where it lands it is
    /// taken and nothing is done (not passed on), in both layouts. The actions marked repeat (KeyDef.repeats): the
    /// moves, and the chat input's newline, undo and redo as a text field's (12 5.2)
    static func dropped(_ e: NSEvent, _ a: KeyAction) -> Bool { e.isARepeat && !KeyMap.repeats(a) }
}

/// The scenario VKEYMAP's grid (03 10.3 KEYGRID, 11.2 T18): every key of the grid, with every modifier, in every
/// context, through a resolve; nothing is performed.
enum KeyGrid {
    /// the named keys of the grid, with the key codes and characters of the real keys
    static let named: [(name: String, code: UInt16, chars: String)] = [
        ("escape", 53, "\u{1b}"), ("return", 36, "\r"), ("kpenter", 76, "\u{3}"), ("tab", 48, "\t"), ("space", 49, " "),
        ("delete", 51, "\u{7f}"), ("up", 126, "\u{F700}"), ("down", 125, "\u{F701}"), ("left", 123, "\u{F702}"),
        ("right", 124, "\u{F703}"), ("home", 115, "\u{F729}"), ("end", 119, "\u{F72B}"), ("pageup", 116, "\u{F72C}"),
        ("pagedown", 121, "\u{F72D}")]
    /// the 114 keys: the named ones, ASCII 0x20-0x7E, ¥ é あ, f1 and the empty character; label as the lines write it
    static let keys: [(label: String, code: UInt16, chars: String)] = {
        var k = named.map { (label: $0.name, code: $0.code, chars: $0.chars) }
        for u in UInt8(0x20)...UInt8(0x7E) { let s = String(UnicodeScalar(u)); k.append((label: "'" + s + "'", code: 0, chars: s)) }
        for s in ["¥", "é", "あ"] { k.append((label: "'" + s + "'", code: 0, chars: s)) }
        k.append((label: "f1", code: 122, chars: "\u{F704}"))
        k.append((label: "''", code: 0, chars: ""))
        return k
    }()
    static let contexts: [KeyContext] = {
        var c: [KeyContext] = [.dialog(executing: false), .dialog(executing: true), .overlay(typing: false), .overlay(typing: true)]
        for f in [Focus.nav, .code, .rail] { for p in KeyPage.allCases { c.append(.page(f, p)) } }
        c.append(.chat(box: false)); c.append(.chat(box: true))
        c.append(.canvas)
        return c
    }()
    /// m = 0…15: cmd = m & 8, ctrl = m & 4, opt = m & 2, shift = m & 1
    static func modsName(_ m: Int) -> String {
        let n = [(8, "cmd"), (4, "ctrl"), (2, "opt"), (1, "shift")].filter { m & $0.0 != 0 }.map { $0.1 }
        return n.isEmpty ? "plain" : n.joined(separator: "+")
    }
    static func modsValue(_ name: String) -> Int? {
        if name == "plain" { return 0 }
        var m = 0
        for p in name.split(separator: "+", omittingEmptySubsequences: false) {
            switch p { case "cmd": m |= 8; case "ctrl": m |= 4; case "opt": m |= 2; case "shift": m |= 1; default: return nil }
        }
        return m
    }
    static func flags(_ m: Int) -> NSEvent.ModifierFlags {
        var f: NSEvent.ModifierFlags = []
        if m & 8 != 0 { f.insert(.command) }
        if m & 4 != 0 { f.insert(.control) }
        if m & 2 != 0 { f.insert(.option) }
        if m & 1 != 0 { f.insert(.shift) }
        return f
    }
    static func event(_ chars: String, code: UInt16, _ m: Int, caps: Bool = false, repeated: Bool = false) -> NSEvent? {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: caps ? flags(m).union(.capsLock) : flags(m), timestamp: 0,
                         windowNumber: 0, context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: repeated,
                         keyCode: code)
    }
    /// every KEYGRID line: per context the keys with a result, or "same-as" an earlier context, then its sum
    static func lines(_ resolve: (NSEvent, KeyContext) -> KeyAction?) -> [String] {
        var out: [String] = [], shown: [(String, [String])] = []
        for ctx in contexts {
            var rows: [String] = [], errors: [String] = [], bound = 0
            for k in keys {
                var hits: [String] = []
                for m in 0..<16 {
                    guard let e = event(k.chars, code: k.code, m) else { errors.append("KEYGRID error \(ctx.name) \(k.label) \(modsName(m))"); continue }
                    if let a = resolve(e, ctx) { hits.append("\(modsName(m))=\(a.rawValue)"); bound += 1 }
                }
                if !hits.isEmpty { rows.append(k.label + " " + hits.joined(separator: " ")) }
            }
            if let same = shown.first(where: { $0.1 == rows }) {
                out.append("KEYGRID \(ctx.name) same-as \(same.0)")
            } else {
                out += rows.map { "KEYGRID \(ctx.name) " + $0 }
                shown.append((ctx.name, rows))
            }
            out += errors
            out.append("KEYGRID sum \(ctx.name) events=\(keys.count * 16) bound=\(bound)")
        }
        return out
    }
    /// KeyPreset.choose's table (03 3.5.6, 15.1; T18's KEYPRESET): the launch default in this build, then for each
    /// default (both, whatever launchDefault is), scenario or not, and what was read with what preset was written,
    /// the layout, where it came from and the problem's code and key
    static func presets() -> [String] {
        var out = ["KEYPRESET launch-default=\(KeyPreset.launchDefault.rawValue)"]
        // the launch's own way (forLaunch): not a scenario, no keys.json read -> launchDefault, from default. I-default
        // changes this expected line
        let l = KeyPreset.forLaunch(scenario: false, read: "off", written: nil)
        out.append("KEYPRESET launch scenario=0 read=off -> \(l.preset.rawValue) from=\(l.from)")
        let reads: [(String, Any?)] = [("off", nil), ("missing", nil), ("unreadable", nil), ("format", "fps"), ("newer", "fps"), ("ok", nil),
                                        ("ok", "fps"), ("ok", "classic"), ("ok", "FPS"), ("ok", "wasd"), ("ok", ""), ("ok", 1),
                                        ("ok", NSNull()), ("ok", ["fps"]), ("ok", ["preset": "fps"])]
        for def in KeyPreset.allCases { for scenario in [false, true] { for (read, w) in reads {
            let r = KeyPreset.choose(def: def, scenario: scenario, read: read, written: w)
            out.append("KEYPRESET def=\(def.rawValue) scenario=\(scenario ? 1 : 0) read=\(read) written=\(w.map(KeyPreset.jsonText) ?? "-")"
                       + " -> \(r.preset.rawValue) from=\(r.from)" + (r.problem.map { " problem=\($0.code) chord=\($0.chordWord)" } ?? ""))
        } } }
        return out
    }
    /// the repeat mark (03 3.6 of I; T18's KEYREPEAT): the actions that repeat, in the table's order, then keys held
    /// down (the OS's repeat) and pressed once through the resolve and KeyResolve.dropped, as the windows take them
    static func repeats() -> [String] {
        var out = ["KEYREPEAT repeat " + KeyMap.table.filter { $0.repeats }.map { $0.action.rawValue }.joined(separator: " ")]
        let cases: [(String, String, Bool)] = [("page.nav.none", "'j'", true), ("page.nav.none", "down", true), ("page.code.board", "'>'", true),
                                               ("page.nav.none", "'x'", true), ("page.nav.none", "'x'", false), ("page.nav.none", "'1'", true),
                                               ("page.nav.none", "space", true), ("page.code.review", "'a'", true), ("overlay", "'j'", true),
                                               ("overlay", "'q'", true), ("overlay", "return", true), ("overlay.typing", "'j'", true),
                                               ("dialog", "'j'", true), ("dialog", "pagedown", true), ("dialog", "return", true),
                                               ("dialog", "return", false), ("dialog", "tab", true), ("dialog", "right", true),
                                               ("dialog", "left", true), ("page.nav.none", "'['", true), ("page.nav.none", "']'", true),
                                               ("page.nav.none", "tab", true), ("canvas", "pagedown", true)]
        for (ctx, key, repeated) in cases {
            guard let c = KeyContext(name: ctx), let k = keys.first(where: { $0.label == key }),
                  let e = event(k.chars, code: k.code, 0, repeated: repeated) else { out.append("KEYREPEAT error \(ctx) \(key)"); continue }
            let a = KeyResolve.resolve(e, c)
            out.append("KEYREPEAT \(ctx) \(key) repeat=\(repeated ? 1 : 0) -> \(a?.rawValue ?? "-")"
                       + (a.map { KeyResolve.dropped(e, $0) ? " dropped" : " done" } ?? ""))
        }
        return out
    }
    /// Caps Lock (03 15.1; T18's KEYCAPS): in each layout's default keys, the characters a letter key gives with and
    /// without Caps Lock and ⇧, through the resolve on the page and in a list without an input field, and ⌃ with it
    static func caps() -> [String] {
        var out: [String] = []
        for p in KeyPreset.allCases {
            let m = KeyMap.defaults(p)
            for (ctx, chars, mods) in [("page.nav.none", "w", 0), ("page.nav.none", "W", 0), ("page.nav.none", "W", 1), ("page.nav.none", "w", 1),
                                       ("page.nav.none", "j", 0), ("page.nav.none", "J", 0), ("page.nav.none", "J", 1), ("page.nav.none", "1", 0),
                                       ("overlay", "S", 4), ("overlay", "s", 4)] {
                for caps in [false, true] {
                    guard let c = KeyContext(name: ctx), let e = event(chars, code: 0, mods, caps: caps) else { continue }
                    out.append("KEYCAPS \(p.rawValue) \(ctx) '\(chars)' \(modsName(mods)) caps=\(caps ? 1 : 0) -> \(m.resolve(e, c)?.rawValue ?? "-")")
                }
            }
        }
        return out
    }
    /// the actions held (I 3.6; T18's KEYHOLD): with the reserved ones taken as real (KeyMap.apply's live; no launch
    /// makes chat.talk real before I7; board.freeLook is real since I11, chat.wheel since I12, session.board since I6), bindings applied in
    /// memory, each case's problems and the table's lines of the ids it writes; then what presses resolve to: the tap,
    /// the action held (a pair: both); then what ⌥ alone waits for in some contexts
    static func holds() -> [String] {
        var out: [String] = []
        let live: Set<KeyAction> = [.chatTalk, .sessionBoard, .boardFreeLook, .chatWheel]
        let planned: [String: Any] = ["chat.talk": ["t", "T", "mouse4"], "session.board": ["tab"], "board.freeLook": ["opt"], "chat.wheel": ["V"]]
        let cases: [(String, KeyPreset, [String: Any])] = [
            // the planned keys: no problem; tab is session.board's and focus.next's (a pair), t and T stay chat.talk's
            ("planned", .fps, planned),
            // ⌘ for an action held (hold-cmd), the modifier alone in another spelling with ? (fixed, taken off), a
            // modifier alone for a tap (bad-chord), ⇧Tab as a pair with focus.prev
            ("problems", .fps, ["chat.talk": ["t", "cmd+t"], "chat.wheel": ["cmd+shift+v"], "board.freeLook": ["Alt", "?"],
                                "session.board": ["shift+tab"], "tab.close": ["opt"], "legend.open": ["l", "OPTION"]]),
            // two actions held on a key overlap (the file's first wins); two taps on tab overlap (the file's wins), the
            // action held keeps tab
            ("overlap", .fps, ["session.board": ["tab", "g"], "chat.wheel": ["g"], "board.toggle": ["tab"]]),
            // classic plans no key for them; written, they are taken as in fps (t is mode.tree's there: a pair)
            ("classic", .classic, ["chat.talk": ["t"], "board.freeLook": ["opt"]])]
        for (name, p, b) in cases {
            let m = KeyMap.apply(b, p, live: live)
            for q in m.problems { out.append("KEYHOLD \(name) problem=\(q.code) id=\(q.idWord) chord=\(q.chordWord) text='\(q.text)'") }
            let ids = Set(b.keys).union(["focus.next", "focus.prev", "board.toggle", "mode.tree"])
            out += m.dumpTable().filter { l in l.hasPrefix("KEYTABLE ") && ids.contains(String(l.split(separator: " ")[1])) }.map { "KEYHOLD \(name) " + $0 }
        }
        let m = KeyMap.apply(planned, .fps, live: live)
        for (ctx, key, mods) in [("page.nav.none", "tab", 0), ("page.nav.none", "tab", 1), ("page.nav.none", "'t'", 0), ("page.nav.none", "'T'", 1),
                                 ("page.nav.none", "'T'", 0), ("page.nav.none", "'t'", 8), ("page.code.board", "'V'", 0), ("page.nav.none", "'v'", 0),
                                 ("overlay", "'t'", 0), ("overlay", "tab", 0), ("dialog", "tab", 0), ("canvas", "'t'", 0)] {
            guard let c = KeyContext(name: ctx), let k = keys.first(where: { $0.label == key }), let e = event(k.chars, code: k.code, mods) else {
                out.append("KEYHOLD press error \(ctx) \(key)"); continue
            }
            let r = m.press(KeyEv(e), c)
            out.append("KEYHOLD press \(ctx) \(key) \(modsName(mods)) -> tap=\(r.tap?.rawValue ?? "-") hold=\(r.hold?.rawValue ?? "-")")
        }
        // I7: the button 4 in the chat's input holds chat.talk too (a button types nothing there)
        for (ctx, n, mods) in [("page.nav.none", 4, 0), ("page.nav.none", 5, 0), ("page.nav.none", 3, 0), ("page.nav.none", 4, 8),
                               ("page.chat.input", 4, 0)] {
            guard let c = KeyContext(name: ctx) else { continue }
            let r = m.press(KeyEv(key: .button(n), mods: KeyMods(rawValue: mods)), c)
            out.append("KEYHOLD press \(ctx) mouse\(n) \(modsName(mods)) -> tap=\(r.tap?.rawValue ?? "-") hold=\(r.hold?.rawValue ?? "-")")
        }
        // ⌥ alone: board.freeLook's scope is the board with the focus in it (I11): there it waits, elsewhere nothing
        for (ctx, mods) in [("page.code.board", 2), ("page.code.board", 3), ("page.nav.board", 2), ("page.code.file", 2),
                            ("page.nav.none", 2), ("page.nav.none", 3), ("overlay", 2)] {
            guard let c = KeyContext(name: ctx) else { continue }
            out.append("KEYHOLD modifiers \(ctx) \(modsName(mods)) -> \(m.modifiersHold(KeyMods(rawValue: mods), c)?.rawValue ?? "-")")
        }
        return out
    }
    /// "KEYMATCH <ctx> <key> <mods> <id|->": one key of the grid's form through the resolve (K3's rebind)
    static func match(_ ctx: String, _ key: String, _ mods: String) -> String {
        var id = "-"
        if let c = KeyContext(name: ctx), let m = modsValue(mods), let k = keys.first(where: { $0.label == key }),
           let e = event(k.chars, code: k.code, m), let a = KeyResolve.resolve(e, c) {
            id = a.rawValue
        }
        return "KEYMATCH \(ctx) \(key) \(mods) \(id)"
    }
}

// MARK: - the action table (03 3.5.2)

enum KeyScope: String { case dialog, overlay, review, board, global, canvas, chat, waiting, pointer }

struct KeyMods: OptionSet, Hashable {
    let rawValue: Int
    static let cmd = KeyMods(rawValue: 8), ctrl = KeyMods(rawValue: 4), opt = KeyMods(rawValue: 2), shift = KeyMods(rawValue: 1)
    init(rawValue: Int) { self.rawValue = rawValue }
    /// the four modifiers of an event
    init(_ f: NSEvent.ModifierFlags) {
        var m: KeyMods = []
        if f.contains(.command) { m.insert(.cmd) }
        if f.contains(.control) { m.insert(.ctrl) }
        if f.contains(.option) { m.insert(.opt) }
        if f.contains(.shift) { m.insert(.shift) }
        self = m
    }
    var count: Int { rawValue.nonzeroBitCount }
    /// ⌘, else ⌃, else ⌥, else none
    var lead: KeyMods? { contains(.cmd) ? .cmd : (contains(.ctrl) ? .ctrl : (contains(.opt) ? .opt : nil)) }
}

/// the keys with a name; their key codes are those of the real keys (the keypad's Enter is return)
enum KeyName: String, CaseIterable {
    case escape, `return`, tab, space, delete, up, down, left, right, home, end, pageup, pagedown
    var codes: [UInt16] {
        switch self {
        case .escape: return [53]
        case .return: return [36, 76]
        case .tab: return [48]
        case .space: return [49]
        case .delete: return [51]
        case .up: return [126]
        case .down: return [125]
        case .left: return [123]
        case .right: return [124]
        case .home: return [115]
        case .end: return [119]
        case .pageup: return [116]
        case .pagedown: return [121]
        }
    }
    var label: String {
        switch self {
        case .escape: return "Esc"
        case .return: return "Enter"
        case .tab: return "Tab"
        case .space: return "Space"
        case .delete: return "Delete"
        case .up: return "↑"
        case .down: return "↓"
        case .left: return "←"
        case .right: return "→"
        case .home: return "Home"
        case .end: return "End"
        case .pageup: return "PageUp"
        case .pagedown: return "PageDown"
        }
    }
    static func of(code: UInt16) -> KeyName? { allCases.first { $0.codes.contains(code) } }
    /// a name as keys.json may write it (case does not matter; esc and enter too)
    static func named(_ s: String) -> KeyName? {
        switch s.lowercased() {
        case "esc": return .escape
        case "enter": return .return
        default: return KeyName(rawValue: s.lowercased())
        }
    }
}

/// which of an action's keys a text shows (03 3.5.5)
/// the kinds of KeyText.k (03 3.5.5); field: the first key that acts in a list's input field (Chord.actsInField)
enum KeyKind: String, CaseIterable { case first, char, named, cmd, ctrl, opt, field }

/// one key with its modifiers (03 3.5.3)
struct Chord: Hashable {
    /// button: the mouse's button N of mouseN, 3 to 8 (NSEvent's buttonNumber + 1; I 3.5). modifiers: a modifier key
    /// held alone, its key in mods (only opt reads; I 3.6)
    enum Key: Hashable { case named(KeyName), char(String), click, wheel, rightClick, button(Int), modifiers }
    let key: Key
    let mods: KeyMods
    /// the mouse's buttons keys.json can name (mouse3: the wheel's press; I 2.5)
    static let buttons = 3...8

    /// nil: not a key. "cmd+shift+p", "J", "shift+tab", "escape", "cmd+plus", "mouse4", "opt"
    static func parse(_ s: String) -> Chord? {
        // a modifier alone (I 3.6): opt only, one word
        if ["opt", "option", "alt"].contains(s.lowercased()) { return Chord(key: .modifiers, mods: .opt) }
        let parts = s.split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        guard let last = parts.last, !parts.contains(where: { $0.isEmpty }) else { return nil }
        var mods: KeyMods = []
        for p in parts.dropLast() {
            switch p.lowercased() {
            case "cmd", "command": mods.insert(.cmd)
            case "ctrl", "control": mods.insert(.ctrl)
            case "opt", "option", "alt": mods.insert(.opt)
            case "shift": mods.insert(.shift)
            default: return nil
            }
        }
        if let n = KeyName.named(last) { return Chord(key: .named(n), mods: mods) }
        switch last.lowercased() {
        case "click": return Chord(key: .click, mods: mods)
        case "wheel": return Chord(key: .wheel, mods: mods)
        case "rightclick": return Chord(key: .rightClick, mods: mods)      // 11 5k: pointer.panel
        default: break
        }
        let low = last.lowercased()
        if low.hasPrefix("mouse"), let n = Int(low.dropFirst(5)), buttons.contains(n), low == "mouse\(n)" { return Chord(key: .button(n), mods: mods) }
        let ch: String
        if last.lowercased() == "plus" { ch = "+" } else {
            // one character of at most 4 scalars: a letter with thousands of combining marks is not a key (03 3.5.3)
            guard last.count == 1, last.unicodeScalars.count <= 4, let c = last.first, !c.isWhitespace, c != "+",
                  !c.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || (0xF700...0xF8FF).contains($0.value) })
            else { return nil }
            ch = last
        }
        let letter = isLetter(ch)
        if mods.contains(.shift) && !letter { return nil }          // what shift gives depends on the layout
        if mods.contains(.cmd) { return Chord(key: .char(letter ? ch.lowercased() : ch), mods: mods) }
        if mods.contains(.shift) { mods.remove(.shift); return Chord(key: .char(ch.uppercased()), mods: mods) }
        return Chord(key: .char(ch), mods: mods)
    }

    /// a letter with one character for each case (not ß, whose capital is SS)
    static func isLetter(_ s: String) -> Bool {
        let up = s.uppercased(), low = s.lowercased()
        return up != low && up.unicodeScalars.count == 1 && low.unicodeScalars.count == 1
    }

    var lead: KeyMods? { mods.lead }
    var isPointer: Bool { key == .click || key == .wheel || key == .rightClick }
    var isButton: Bool { if case .button = key { return true }; return false }
    /// a key of the keyboard (a named key or a character), not the mouse's nor a modifier alone
    var isKeyboard: Bool { switch key { case .named, .char: return true; default: return false } }

    /// the written form: the modifiers in the order cmd, ctrl, opt, shift, then the key ("+" is plus); a modifier
    /// alone is its name
    var text: String {
        if key == .modifiers { return "opt" }
        var p: [String] = []
        if mods.contains(.cmd) { p.append("cmd") }
        if mods.contains(.ctrl) { p.append("ctrl") }
        if mods.contains(.opt) { p.append("opt") }
        if mods.contains(.shift) { p.append("shift") }
        switch key {
        case .named(let n): p.append(n.rawValue)
        case .char(let c): p.append(c == "+" ? "plus" : c)
        case .click: p.append("click")
        case .wheel: p.append("wheel")
        case .rightClick: p.append("rightclick")
        case .button(let n): p.append("mouse\(n)")
        case .modifiers: break
        }
        return p.joined(separator: "+")
    }

    /// the shown form: ⌃⌥⇧⌘ in that order (⌃ written Ctrl-), a letter after a modifier in capitals (when its capital
    /// is one character). In fps a capital letter alone is ⇧ and the letter ("⇧W": "W" alone reads too much like w;
    /// 03 15.1)
    func label(_ p: KeyPreset) -> String {
        var m = mods
        let k: String
        switch key {
        case .named(let n): k = n.label
        case .click: k = "クリック"
        case .wheel: k = "ホイール"
        case .rightClick: k = "右クリック"
        case .button(let n): k = "マウスのボタン \(n)"
        case .modifiers: return "⌥"
        case .char(let c):
            let u = c.uppercased()
            if let l = lead, u.unicodeScalars.count == 1 {
                if l != .cmd && c != c.lowercased() { m.insert(.shift) }
                k = u
            } else {
                if p == .fps, lead == nil, Chord.isLetter(c), c != c.lowercased() { m.insert(.shift) }
                k = c
            }
        }
        return Chord.prefix(m) + k
    }
    /// the modifiers as a label writes them before the key ("Ctrl-⌥⇧⌘")
    static func prefix(_ m: KeyMods) -> String {
        (m.contains(.ctrl) ? "Ctrl-" : "") + (m.contains(.opt) ? "⌥" : "") + (m.contains(.shift) ? "⇧" : "") + (m.contains(.cmd) ? "⌘" : "")
    }

    /// the kinds of KeyText.k (03 3.5.5); a mouse's button and a modifier alone are first only (I 3.5, 3.6)
    func isKind(_ kind: KeyKind) -> Bool {
        if kind != .first, isButton || key == .modifiers { return false }
        switch kind {
        case .first: return true
        case .char: if case .char = key { return lead == nil }; return false
        case .named: if case .named = key { return true }; return false
        case .cmd: return lead == .cmd
        case .ctrl: return lead == .ctrl
        case .opt: return lead == .opt
        case .field: return actsInField
        }
    }
    /// acts in a list's input field (quick, find, pfind, goto; 03 3.5.6 D6): Esc, Return, ↑, ↓, or led by ⌘ or ⌃.
    /// The same rule as KeyMap.resolve's .overlay(typing: true); the other keys go into the field. wordstar leaves more to
    /// it (KeyMap.actsInField)
    var actsInField: Bool {
        if !isKeyboard { return false }             // a click, a wheel turn, a button or a modifier alone is not typed
        if case .named(let n) = key, [.escape, .return, .up, .down].contains(n) { return true }
        return lead == .cmd || lead == .ctrl
    }
}

/// keys pressed one after another (03 15.11): vim's gg, ]c, Space p. Another form than the list of an action's keys,
/// whose items are ways of doing it: one item of that list may be a sequence. Written as one string, its keys separated
/// by one space each ("g g", "space p", "ctrl+w w"), which no single key is written with
struct KeySeq: Hashable {
    let chords: [Chord]
    static let lengths = 2...4
    /// where a sequence may be written: the actions of the page done on a press. A list's, the dialog's and the chat's
    /// keys are typed or chosen with, an action held has one key to hold
    static let scopes: Set<KeyScope> = [.review, .board, .global]
    static func takes(_ d: KeyDef) -> Bool { scopes.contains(d.scope) && !d.hold }
    /// nil: not a sequence. Keys of the keyboard only, and no Esc (it gives a sequence up)
    static func parse(_ s: String) -> KeySeq? {
        let parts = s.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard lengths.contains(parts.count) else { return nil }
        let cs = parts.compactMap { Chord.parse($0) }
        guard cs.count == parts.count, cs.allSatisfy({ $0.isKeyboard && $0.key != .named(.escape) }) else { return nil }
        return KeySeq(chords: cs)
    }
    var text: String { chords.map(\.text).joined(separator: " ") }
    /// the texts of its beginnings, shortest first, then its own ("g", "g g")
    var heads: [String] { (1...chords.count).map { n in chords.prefix(n).map(\.text).joined(separator: " ") } }
    /// characters alone side by side, as vim writes them (gg, ]c); else by one space (Space p, Ctrl-W w)
    static func label(_ cs: [Chord], _ p: KeyPreset) -> String {
        let plain = cs.allSatisfy { c in if case .char = c.key { return c.mods.isEmpty }; return false }
        return cs.map { $0.label(p) }.joined(separator: plain ? "" : " ")
    }
    func label(_ p: KeyPreset) -> String { KeySeq.label(chords, p) }
}

/// one item of an action's list of keys (03 15.11): a key or a sequence
enum KeyBind {
    case chord(Chord), seq(KeySeq)
    static func parse(_ s: String) -> KeyBind? { Chord.parse(s).map { .chord($0) } ?? KeySeq.parse(s).map { .seq($0) } }
    var text: String { switch self { case .chord(let c): return c.text; case .seq(let q): return q.text } }
    func label(_ p: KeyPreset) -> String { switch self { case .chord(let c): return c.label(p); case .seq(let q): return q.label(p) } }
    /// the texts show a sequence where they show an action's first key or its letter key
    func isKind(_ k: KeyKind) -> Bool { switch self { case .chord(let c): return c.isKind(k); case .seq: return k == .first || k == .char } }
}

/// the layouts of default keys (03 3.5.2, 15.1): classic (the keys before I), fps (WASD and the keys moved around them),
/// vim (classic with vim's keys and what they push aside: 15.11), emacs and wordstar (classic with those editors' keys:
/// 15.12, KeyLayouts). keys.json's "preset" picks one (3.5.6)
enum KeyPreset: String, CaseIterable {
    case classic, fps, vim, emacs, wordstar
    /// 15.12: a sequence's keys after its first may be pressed with Ctrl still held (^K^D is ^K D), as in WordStar
    var ctrlMayStay: Bool { self == .wordstar }
    /// 15.12: the layouts whose moves are Ctrl's keys: the texts show those where another layout's letters are
    var ctrlMoves: Bool { self == .emacs || self == .wordstar }
    /// the layout of a launch that is not a scenario and has no preset in keys.json: fps since I-default, the last
    /// of I's commits (classic before it, while the keys fps moves to were still empty). 03 15.1
    static let launchDefault: KeyPreset = .fps
    /// the layout of this launch (KeyMap.load; T18's KEYPRESET launch line): choose with the launch's default
    static func forLaunch(scenario: Bool, read: String, written: Any?) -> (preset: KeyPreset, from: String, problem: KeyProblem?) {
        choose(def: launchDefault, scenario: scenario, read: read, written: written)
    }
    /// which layout a launch uses and where it came from (03 3.5.6, 15.1; T18's KEYPRESET table): keys.json's
    /// preset when the file was read (read ok) and names one ("keys.json"); else the default: classic in a scenario
    /// (its keys are written for classic; "scenario"), else `def` ("default"). A preset that is not a layout's
    /// name (or not a string) is a problem, and the default is used. `written` is keys.json's "preset" as read,
    /// nil when it has none
    static func choose(def: KeyPreset, scenario: Bool, read: String, written: Any?) -> (preset: KeyPreset, from: String, problem: KeyProblem?) {
        let fallback: (KeyPreset, String) = scenario ? (.classic, "scenario") : (def, "default")
        guard read == "ok", let w = written else { return (fallback.0, fallback.1, nil) }
        if let s = w as? String, let p = KeyPreset(rawValue: s) { return (p, "keys.json", nil) }
        let shown = (w as? String).map { KeyMap.shown($0) } ?? KeyMap.shown(jsonText(w))
        let text = "キーの設定（keys.json）の preset「\(shown)」はこの版にありません。\(fallback.0.rawValue) の配置を使っています。"
        return (fallback.0, fallback.1, KeyProblem(code: "preset", id: "-", chord: w is String ? shown : "-", text: text))
    }
    /// a JSON value as JSON text: "fps" with its quotes, 1, null, ["fps"]
    static func jsonText(_ v: Any) -> String {
        (try? JSONSerialization.data(withJSONObject: v, options: [.fragmentsAllowed, .sortedKeys])).map { String(decoding: $0, as: UTF8.self) } ?? "?"
    }
}

/// one row of the action table: the id, the scope it is looked up in, the default keys (classic's; fps's and vim's when
/// they differ; emacs's and wordstar's are KeyLayouts', classic's when they have none there), the keys that cannot be taken off (keys.json cannot remove them nor give them to another action), whether
/// it is reserved and its keys planned (classic's, may be none; fps's when they differ), whether a key held down
/// repeats the action (03 3.6 of I: the moves, and the chat input's newline, undo and redo (12 5.2); any other action
/// does nothing on the OS's repeat), and whether it acts while held: from the press to the release (hold; I 3.6)
struct KeyDef {
    let action: KeyAction
    let scope: KeyScope
    let defaults: [String]
    let fps: [String]?
    let vim: [String]?
    let fixed: [String]
    let reserved: Bool
    let planned: [String]
    let fpsPlanned: [String]?
    let repeats: Bool
    let hold: Bool
    init(_ a: KeyAction, _ s: KeyScope, _ d: [String], fps: [String]? = nil, vim: [String]? = nil, fixed: [String] = [], reserved: Bool = false,
         planned: [String] = [], fpsPlanned: [String]? = nil, repeats: Bool = false, hold: Bool = false) {
        precondition(reserved || (planned.isEmpty && fpsPlanned == nil), "\(a.rawValue): keys planned on a row that is not reserved")
        precondition(!(hold && repeats), "\(a.rawValue): an action held does not repeat")
        action = a; scope = s; defaults = d; self.fps = fps; self.vim = vim; self.fixed = fixed; self.reserved = reserved; self.planned = planned
        self.fpsPlanned = fpsPlanned; self.repeats = repeats; self.hold = hold
    }
    /// reserved: in the table with no key, nothing bound to it yet (03 3.5.2 D9); in both layouts alike
    var isReserved: Bool { reserved }
    /// the default keys of a layout
    func keys(_ p: KeyPreset) -> [String] {
        switch p {
        case .classic: return defaults
        case .fps: return fps ?? defaults
        case .vim: return vim ?? defaults
        case .emacs: return KeyLayouts.emacs[action] ?? defaults
        case .wordstar: return KeyLayouts.wordstar[action] ?? defaults
        }
    }
    /// the keys planned in a layout ([] when not reserved, isReserved, or none planned there)
    func plannedKeys(_ p: KeyPreset) -> [String] { isReserved ? (p == .fps ? (fpsPlanned ?? planned) : planned) : [] }
}

/// one key event as the table compares it
private struct KeyEv {
    let key: Chord.Key
    let mods: KeyMods
    init(_ e: NSEvent) {
        mods = KeyMods(e.modifierFlags).intersection([.cmd, .ctrl, .opt, .shift])
        if let n = KeyName.of(code: e.keyCode) { key = .named(n); return }
        var c = e.charactersIgnoringModifiers ?? ""
        // Caps Lock on: a letter's case by ⇧ alone, so that w is still w (and J still J, ⇧ with j; 15.1). Without it
        // the case is the character's, as it was (a scenario sends "T" with no ⇧)
        if e.modifierFlags.contains(.capsLock), Chord.isLetter(c) { c = mods.contains(.shift) ? c.uppercased() : c.lowercased() }
        key = .char(c)
    }
    init(key: Chord.Key, mods: KeyMods) { self.key = key; self.mods = mods }
    /// the modifiers a label writes: a character's own ⇧ is not written (?, not ⇧?)
    var shown: KeyMods { if case .char = key, mods.isDisjoint(with: [.cmd, .ctrl, .opt]) { return mods.subtracting(.shift) }; return mods }
}

/// one problem of keys.json (03 3.5.6): its code, the id ("-" for the file's own), the key (as written, or its text
/// form; "-" when none), the words the help and stderr show
struct KeyProblem {
    let code: String, id: String, chord: String, text: String
    /// the id and chord fields of a KEYMAP or VERIFY keymap line: one word each, "" for an empty one (03 3.5.6)
    var idWord: String { id.isEmpty ? "\"\"" : id }
    var chordWord: String { chord.isEmpty ? "\"\"" : chord }
}

struct KeyMap {
    /// the keys in effect, in the order of each action's list
    var chords: [KeyAction: [Chord]]
    /// the sequences in effect (03 15.11), and each action's list as written, keys and sequences, in its order (the
    /// texts show the first there)
    let seqs: [KeyAction: [KeySeq]]
    let order: [KeyAction: [String]]
    /// the layout whose default keys these are (and whose labels the texts show)
    let preset: KeyPreset
    /// the actions keys.json wrote (03 3.5.6)
    var fromFile: Set<KeyAction> = []
    /// what the launch's read of keys.json gave: off, missing, ok, unreadable, format, newer (03 3.5.6)
    var readAs = "off"
    /// keys.json's problems, in 03 3.5.6's order
    var problems: [KeyProblem] = []
    /// the speed of fps's own repeat (I 3.6; keys.json's "repeat")
    var timing = KeyTiming()
    /// reserved actions taken as real ones (a scenario's map only, KeyMap.apply's live; I2's tests)
    let live: Set<KeyAction>
    private var labels: [KeyAction: [KeyKind: String]] = [:]
    /// the keys of the actions done on a press (lists) and of those held (holdLists), by scope
    private var lists: [KeyScope: [(KeyAction, Chord)]] = [:]
    private var holdLists: [KeyScope: [(KeyAction, Chord)]] = [:]
    private var seqLists: [KeyScope: [(KeyAction, KeySeq)]] = [:]

    // vim's keys (15.11): classic's, but vim's own motions and what they push aside. g, z, [, ], Space and Ctrl-W begin
    // sequences, so none of them acts alone. The digits are left without an action (the counts of a later version: 10j);
    // the review's decisions are two keys, as a Ctrl-D or Ctrl-U typed with the Ctrl late is d or u
    static let table: [KeyDef] = [
        KeyDef(.dialogCancel, .dialog, ["escape"], fixed: ["escape"]),
        KeyDef(.dialogPress, .dialog, ["return"]),
        KeyDef(.dialogPrimary, .dialog, ["cmd+return"]),
        KeyDef(.dialogNext, .dialog, ["right", "tab"], repeats: true),
        KeyDef(.dialogPrev, .dialog, ["left", "shift+tab"], repeats: true),
        KeyDef(.dialogDown, .dialog, ["down", "j"], fps: ["down", "j", "s"], repeats: true),
        KeyDef(.dialogUp, .dialog, ["up", "k"], fps: ["up", "k", "w"], repeats: true),
        KeyDef(.dialogPageDown, .dialog, ["space", "pagedown"], vim: ["space", "pagedown", "ctrl+d"], repeats: true),
        KeyDef(.dialogPageUp, .dialog, ["pageup"], vim: ["pageup", "ctrl+u"], repeats: true),
        KeyDef(.dialogTop, .dialog, ["home"]),
        KeyDef(.dialogBottom, .dialog, ["end"]),
        KeyDef(.dialogCopy, .dialog, ["y", "cmd+c"]),
        KeyDef(.dialogPickTarget, .dialog, ["s"], fps: ["p"]),
        KeyDef(.dialogToggleCheck, .dialog, ["c"]),           // 12 4.9: the link dialog's 次回から確かめずに開く
        KeyDef(.overlayClose, .overlay, ["escape", "q", "p"], vim: ["escape", "q"], fixed: ["escape"]),
        KeyDef(.overlayUp, .overlay, ["up", "k"], fps: ["w", "up", "k", "ctrl+w"], vim: ["up", "k", "ctrl+p"], repeats: true),
        KeyDef(.overlayDown, .overlay, ["down", "j"], fps: ["s", "down", "j", "ctrl+s"], vim: ["down", "j", "ctrl+n"], repeats: true),
        KeyDef(.overlayPick, .overlay, ["return"], fps: ["return", "e"]),
        KeyDef(.overlayNextProject, .overlay, ["}"], fps: ["}", "cmd+shift+d"]),
        KeyDef(.overlayPrevProject, .overlay, ["{"], fps: ["{", "cmd+shift+a"]),
        KeyDef(.overlayCloseLegend, .overlay, ["l"]),
        KeyDef(.overlayFindNext, .overlay, []),
        KeyDef(.overlayFindPrev, .overlay, []),
        // I6 (03 15.8): the session list's numbers (fps 1–9 and 0, as the page's session.slotN) and the assignment of
        // the row chosen to a number (fps ⌥1–⌥0, as session.assignN); classic none
        KeyDef(.overlaySlot1, .overlay, [], fps: ["1"], vim: ["1"]),
        KeyDef(.overlaySlot2, .overlay, [], fps: ["2"], vim: ["2"]),
        KeyDef(.overlaySlot3, .overlay, [], fps: ["3"], vim: ["3"]),
        KeyDef(.overlaySlot4, .overlay, [], fps: ["4"], vim: ["4"]),
        KeyDef(.overlaySlot5, .overlay, [], fps: ["5"], vim: ["5"]),
        KeyDef(.overlaySlot6, .overlay, [], fps: ["6"], vim: ["6"]),
        KeyDef(.overlaySlot7, .overlay, [], fps: ["7"], vim: ["7"]),
        KeyDef(.overlaySlot8, .overlay, [], fps: ["8"], vim: ["8"]),
        KeyDef(.overlaySlot9, .overlay, [], fps: ["9"], vim: ["9"]),
        KeyDef(.overlaySlot10, .overlay, [], fps: ["0"], vim: ["0"]),
        KeyDef(.overlayAssign1, .overlay, [], fps: ["opt+1"], vim: ["opt+1"]),
        KeyDef(.overlayAssign2, .overlay, [], fps: ["opt+2"], vim: ["opt+2"]),
        KeyDef(.overlayAssign3, .overlay, [], fps: ["opt+3"], vim: ["opt+3"]),
        KeyDef(.overlayAssign4, .overlay, [], fps: ["opt+4"], vim: ["opt+4"]),
        KeyDef(.overlayAssign5, .overlay, [], fps: ["opt+5"], vim: ["opt+5"]),
        KeyDef(.overlayAssign6, .overlay, [], fps: ["opt+6"], vim: ["opt+6"]),
        KeyDef(.overlayAssign7, .overlay, [], fps: ["opt+7"], vim: ["opt+7"]),
        KeyDef(.overlayAssign8, .overlay, [], fps: ["opt+8"], vim: ["opt+8"]),
        KeyDef(.overlayAssign9, .overlay, [], fps: ["opt+9"], vim: ["opt+9"]),
        KeyDef(.overlayAssign10, .overlay, [], fps: ["opt+0"], vim: ["opt+0"]),
        KeyDef(.reviewApprove, .review, ["a"], fps: ["opt+a"], vim: ["space a"]),
        KeyDef(.reviewSendBack, .review, ["d"], fps: ["opt+d"], vim: ["space d"]),
        KeyDef(.reviewHold, .review, ["u"], fps: ["opt+s"], vim: ["space u"]),
        KeyDef(.canvasPageUp, .canvas, ["pageup"], repeats: true),
        KeyDef(.canvasPageDown, .canvas, ["pagedown"], repeats: true),
        KeyDef(.appQuit, .global, ["q", "cmd+q"], fps: ["cmd+q"], vim: ["cmd+q"], fixed: ["cmd+q"]),
        KeyDef(.appHelp, .global, ["?"], fixed: ["?"]),
        KeyDef(.projectSwitcher, .global, ["p", "cmd+shift+p"], vim: ["space p", "cmd+shift+p"]),
        KeyDef(.projectNext, .global, ["}"], fps: ["cmd+shift+d", "}"], vim: ["] p"]),
        KeyDef(.projectPrev, .global, ["{"], fps: ["cmd+shift+a", "{"], vim: ["[ p"]),
        // I4 (I-fps-design 3.2): the apps of the project, in folder name order; classic has no key for them
        KeyDef(.appNext, .global, [], fps: ["cmd+shift+s"], vim: ["] a"]),
        KeyDef(.appPrev, .global, [], fps: ["cmd+shift+w"], vim: ["[ a"]),
        KeyDef(.modeTree, .global, ["t"], fps: ["z", "Z"]),
        KeyDef(.modeScreens, .global, ["s"], fps: ["x", "X"]),
        KeyDef(.modeChanges, .global, ["c"]),
        KeyDef(.focusNext, .global, ["tab"], vim: ["tab", "ctrl+w w", "ctrl+w ctrl+w"]),
        KeyDef(.focusPrev, .global, ["shift+tab"], vim: ["shift+tab", "ctrl+w W"]),
        KeyDef(.cursorUp, .global, ["up", "k"], fps: ["w", "up", "k"], repeats: true),
        KeyDef(.cursorDown, .global, ["down", "j"], fps: ["s", "down", "j"], repeats: true),
        KeyDef(.cursorLeft, .global, ["left"], fps: ["a", "left"], vim: ["h", "left"], repeats: true),
        KeyDef(.cursorRight, .global, ["right"], fps: ["d", "right"], vim: ["l", "right"], repeats: true),
        KeyDef(.itemOpen, .global, ["return"], fps: ["e", "E", "return"]),
        KeyDef(.itemFold, .global, ["space"], fps: ["shift+space"], vim: ["z a"]),
        // 15.11: the fold opened or closed whatever it is (item.fold turns it over); no key in classic and fps
        KeyDef(.foldOpen, .global, [], vim: ["z o"]),
        KeyDef(.foldClose, .global, [], vim: ["z c"]),
        KeyDef(.attentionNext, .global, [], fps: ["space"], vim: ["] d"]),          // 11 5m: no repeat (held, it would jump dozens)
        KeyDef(.pageTop, .global, ["home"], vim: ["g g", "home"]),
        KeyDef(.pageBottom, .global, ["end"], vim: ["G", "end"]),
        // 15.11: half of what is shown, the caret (in a list, the row) going with it; no key in classic and fps
        KeyDef(.pageHalfDown, .global, [], vim: ["ctrl+d"], repeats: true),
        KeyDef(.pageHalfUp, .global, [], vim: ["ctrl+u"], repeats: true),
        // 15.12: one screen but for two lines, in the same way; no key in classic, fps and vim
        KeyDef(.pageDown, .global, [], repeats: true),
        KeyDef(.pageUp, .global, [], repeats: true),
        KeyDef(.pageCancel, .global, []),       // 15.12: back to where a search began, the board's selection off; no key there
        KeyDef(.lineStart, .global, ["0"], fps: ["^"], vim: ["0", "^"]),
        KeyDef(.lineEnd, .global, ["$"]),
        KeyDef(.noiseToggle, .global, ["z"], fps: ["h"], vim: ["z i"]),
        KeyDef(.fileQuickOpen, .global, ["o", "ctrl+p", "cmd+p"]),
        KeyDef(.chainSlot1, .global, ["1", "cmd+1"], fps: ["cmd+1"], vim: ["cmd+1"]),
        KeyDef(.chainSlot2, .global, ["2", "cmd+2"], fps: ["cmd+2"], vim: ["cmd+2"]),
        KeyDef(.chainSlot3, .global, ["3", "cmd+3"], fps: ["cmd+3"], vim: ["cmd+3"]),
        KeyDef(.chainSlot4, .global, ["4", "cmd+4"], fps: ["cmd+4"], vim: ["cmd+4"]),
        KeyDef(.chainSlot5, .global, ["5", "cmd+5"], fps: ["cmd+5"], vim: ["cmd+5"]),
        KeyDef(.chainSlot6, .global, ["6", "cmd+6"], fps: ["cmd+6"], vim: ["cmd+6"]),
        KeyDef(.chainSlot7, .global, ["7", "cmd+7"], fps: ["cmd+7"], vim: ["cmd+7"]),
        KeyDef(.chainSlot8, .global, ["8", "cmd+8"], fps: ["cmd+8"], vim: ["cmd+8"]),
        KeyDef(.chainSlot9, .global, ["9", "cmd+9"], fps: ["cmd+9"], vim: ["cmd+9"]),
        KeyDef(.jumpBinding, .global, ["b"], vim: ["b", "g d"]),
        KeyDef(.jumpTest, .global, ["T"], fps: ["B"]),
        KeyDef(.historyBack, .global, ["[", "cmd+["], fps: ["[", "cmd+[", "mouse5"], vim: ["ctrl+o", "cmd+[", "mouse5"]),
        KeyDef(.historyForward, .global, ["]", "cmd+]"], vim: ["ctrl+i", "cmd+]"]),
        KeyDef(.findOpen, .global, ["/", "cmd+f"]),
        KeyDef(.findNext, .global, ["n", "cmd+g"], repeats: true),
        KeyDef(.findPrev, .global, ["N", "cmd+shift+g"], repeats: true),
        // 15.12: the find's window, or, pressed again after a search, the next match; no key in classic, fps and vim
        KeyDef(.findForward, .global, []),      // held, it does not go on: its first press may have opened the window
        KeyDef(.findBackward, .global, []),
        KeyDef(.findProject, .global, ["F", "cmd+shift+f"], fps: ["cmd+shift+f"]),
        KeyDef(.gotoLine, .global, [":", "cmd+l"]),
        KeyDef(.changeNext, .global, ["."], vim: ["] c", "."], repeats: true),
        KeyDef(.changePrev, .global, [","], vim: ["[ c", ","], repeats: true),
        KeyDef(.editorOpen, .global, ["e", "cmd+opt+e"], fps: ["opt+e", "cmd+opt+e"]),
        KeyDef(.locationCopy, .global, ["y", "cmd+opt+c"]),
        KeyDef(.specToggleView, .global, ["m"]),
        KeyDef(.diffToggleView, .global, ["v"]),
        KeyDef(.peekOpen, .global, ["w"], fps: ["i"]),
        KeyDef(.tabClose, .global, ["x"], fps: ["cmd+w", "opt+x"]),
        KeyDef(.tabCloseOrWindow, .global, ["cmd+w"], fps: []),
        KeyDef(.columnRail, .global, ["r"]),
        KeyDef(.columnNav, .global, ["R"]),
        KeyDef(.columnBoth, .global, ["Z"], fps: ["opt+r"]),
        KeyDef(.screenNext, .global, ["J", "shift+down"], fps: ["J"], repeats: true),
        KeyDef(.screenPrev, .global, ["K", "shift+up"], fps: ["K"], repeats: true),
        // I3 (I-fps-design 3.1): the left list's files and the tabs; fps only (classic has no default key for them)
        KeyDef(.fileNext, .global, [], fps: ["S", "shift+down"], vim: ["] f"], repeats: true),
        KeyDef(.filePrev, .global, [], fps: ["W", "shift+up"], vim: ["[ f"], repeats: true),
        KeyDef(.tabNext, .global, [], fps: ["D", "shift+right", "ctrl+tab"], vim: ["g t", "ctrl+tab"], repeats: true),
        KeyDef(.tabPrev, .global, [], fps: ["A", "shift+left", "ctrl+shift+tab"], vim: ["g T", "ctrl+shift+tab"], repeats: true),
        KeyDef(.tabReopen, .global, [], fps: ["cmd+shift+t"], vim: ["cmd+shift+t"]),
        KeyDef(.tabList, .global, []),                                      // 15.12: no key in classic, fps and vim
        KeyDef(.boardToggle, .global, ["g"], vim: ["space b"]),
        KeyDef(.legendOpen, .global, ["l"], vim: ["space l"]),
        KeyDef(.boardChangedOnly, .global, ["f"], fps: ["F"]),
        KeyDef(.boardRelatedOnly, .global, ["i"], fps: ["f"]),
        KeyDef(.tagNext, .global, [">"], repeats: true),
        KeyDef(.tagPrev, .global, ["<"], repeats: true),
        KeyDef(.boardScrollStart, .global, ["H"]),
        KeyDef(.boardScrollEnd, .global, ["L"]),
        KeyDef(.boardZoomIn, .global, ["cmd+plus", "cmd+="], repeats: true),
        KeyDef(.boardZoomOut, .global, ["cmd+-"], repeats: true),
        KeyDef(.boardZoomReset, .global, ["cmd+0"]),
        KeyDef(.boardZoomFit, .global, ["cmd+opt+0"]),
        KeyDef(.boardMap, .global, [], fps: ["shift+m"], vim: ["space m"]),             // 11 5l: the whole figure and back
        KeyDef(.boardDeselect, .board, ["escape"]),
        KeyDef(.chatToggle, .global, ["C"]),
        // I5: fps sends with ⌘Return and stays; its Return sends and goes back to the page (chat.sendLeave)
        KeyDef(.chatSend, .chat, ["return"], fps: ["cmd+return"]),
        KeyDef(.chatNewline, .chat, ["shift+return"], repeats: true),       // 12 5.2 (6j): held, as a text field's
        KeyDef(.chatFocus, .global, [], vim: ["space c"]),
        KeyDef(.chatLeave, .chat, ["escape"]),
        KeyDef(.chatEditCut, .chat, ["cmd+x"]),
        KeyDef(.chatEditCopy, .chat, ["cmd+c"]),
        KeyDef(.chatEditPaste, .chat, ["cmd+v"]),
        KeyDef(.chatEditSelectAll, .chat, ["cmd+a"]),
        KeyDef(.chatEditUndo, .chat, ["cmd+z"], repeats: true),             // 12 5.2 (6j): held, as a text field's
        KeyDef(.chatEditRedo, .chat, ["cmd+shift+z"], repeats: true),       // 12 5.2 (6k): held, as a text field's
        KeyDef(.chatAttachImage, .chat, []),                                // J2: the image button's, no key by default
        KeyDef(.chatAddPlace, .global, [], fps: ["shift+y", "mouse3"], vim: ["shift+y", "mouse3"]),        // I9b: a button adds the place under the pointer
        KeyDef(.chatSendLeave, .chat, [], fps: ["return"]),
        KeyDef(.chatSendFromPage, .global, [], fps: ["cmd+return"], vim: ["cmd+return"]),
        // I5 (I-fps-design 3.3): the sessions' numbers; classic has no key for them. None repeats (held, the OS's repeat
        // is dropped)
        KeyDef(.sessionSlot1, .global, [], fps: ["1"], vim: ["space 1"]),
        KeyDef(.sessionSlot2, .global, [], fps: ["2"], vim: ["space 2"]),
        KeyDef(.sessionSlot3, .global, [], fps: ["3"], vim: ["space 3"]),
        KeyDef(.sessionSlot4, .global, [], fps: ["4"], vim: ["space 4"]),
        KeyDef(.sessionSlot5, .global, [], fps: ["5"], vim: ["space 5"]),
        KeyDef(.sessionSlot6, .global, [], fps: ["6"], vim: ["space 6"]),
        KeyDef(.sessionSlot7, .global, [], fps: ["7"], vim: ["space 7"]),
        KeyDef(.sessionSlot8, .global, [], fps: ["8"], vim: ["space 8"]),
        KeyDef(.sessionSlot9, .global, [], fps: ["9"], vim: ["space 9"]),
        KeyDef(.sessionSlot10, .global, [], fps: ["0"], vim: ["space 0"]),
        KeyDef(.sessionAssign1, .global, [], fps: ["opt+1"], vim: ["opt+1"]),
        KeyDef(.sessionAssign2, .global, [], fps: ["opt+2"], vim: ["opt+2"]),
        KeyDef(.sessionAssign3, .global, [], fps: ["opt+3"], vim: ["opt+3"]),
        KeyDef(.sessionAssign4, .global, [], fps: ["opt+4"], vim: ["opt+4"]),
        KeyDef(.sessionAssign5, .global, [], fps: ["opt+5"], vim: ["opt+5"]),
        KeyDef(.sessionAssign6, .global, [], fps: ["opt+6"], vim: ["opt+6"]),
        KeyDef(.sessionAssign7, .global, [], fps: ["opt+7"], vim: ["opt+7"]),
        KeyDef(.sessionAssign8, .global, [], fps: ["opt+8"], vim: ["opt+8"]),
        KeyDef(.sessionAssign9, .global, [], fps: ["opt+9"], vim: ["opt+9"]),
        KeyDef(.sessionAssign10, .global, [], fps: ["opt+0"], vim: ["opt+0"]),
        KeyDef(.sessionPrevious, .global, [], fps: ["q"], vim: ["space tab"]),
        KeyDef(.sessionNextWaiting, .global, [], fps: ["shift+q"], vim: ["space w"]),
        KeyDef(.sessionList, .global, [], vim: ["space s"]),                // 15.11: the session list, up until closed
        KeyDef(.sessionFollow, .global, [], fps: ["shift+o"], vim: ["space f"]),              // 03 15.7 (I13)
        KeyDef(.feedToggle, .global, []),                                   // I10: no key by default
        // acting while held (I 3.6); classic plans no key for them. chat.talk (I7, 03 15.10): speak while held; fps t,
        // ⇧T and the button 4 (the button in the chat's input too), classic none. session.board (I6, 03 15.8): the
        // session list while held; fps Tab (a pair with focus.next: a short press moves the focus at the release),
        // classic none. board.freeLook (I11, 11 5n): the right pane shows the part under the pointer while held; on the
        // board with the focus in it, fps's ⌥ alone, classic none
        KeyDef(.chatTalk, .global, [], fps: ["t", "T", "mouse4"], vim: ["M", "mouse4"], hold: true),
        KeyDef(.sessionBoard, .global, [], fps: ["tab"], vim: ["tab"], hold: true),
        KeyDef(.boardFreeLook, .board, [], fps: ["opt"], vim: ["opt"], hold: true),
        // 12 14 (I12): the canned lines around the pointer while held, the one in the direction moved sent on the
        // release; fps ⇧V, classic none
        KeyDef(.chatWheel, .global, [], fps: ["V"], vim: ["V"], hold: true),
        KeyDef(.inputCancel, .waiting, ["escape"], fixed: ["escape"]),
        KeyDef(.pointerJump, .pointer, ["cmd+click"]),
        KeyDef(.pointerZoom, .pointer, ["cmd+wheel"]),
        KeyDef(.pointerPanel, .pointer, ["rightclick"]),
    ]
    /// 12 2.1 (6h): while another project's tab is in front (MainController.otherProjectTab), only these are done; any
    /// other action is refused there (refuseForeign), and so is an action added to the table until it is put here.
    /// What stays within the tab, and what works on the current project whatever the tab is; one in doubt is refused
    static let onOtherProjectTab: Set<KeyAction> = [
        // not the tab's: a dialog's, an overlay's, the spec canvas's own page keys and the chat panel's (they do not
        // come to perform)
        .dialogCancel, .dialogPress, .dialogPrimary, .dialogNext, .dialogPrev, .dialogDown, .dialogUp, .dialogPageDown,
        .dialogPageUp, .dialogTop, .dialogBottom, .dialogCopy, .dialogPickTarget, .dialogToggleCheck,
        .overlayClose, .overlayUp, .overlayDown, .overlayPick, .overlayNextProject, .overlayPrevProject, .overlayCloseLegend,
        .overlaySlot1, .overlaySlot2, .overlaySlot3, .overlaySlot4, .overlaySlot5, .overlaySlot6, .overlaySlot7, .overlaySlot8,
        .overlaySlot9, .overlaySlot10, .overlayAssign1, .overlayAssign2, .overlayAssign3, .overlayAssign4, .overlayAssign5,
        .overlayAssign6, .overlayAssign7, .overlayAssign8, .overlayAssign9, .overlayAssign10,
        .overlayFindNext, .overlayFindPrev, .inputCancel,
        .canvasPageUp, .canvasPageDown,
        .chatSend, .chatNewline, .chatLeave, .chatEditCut, .chatEditCopy, .chatEditPaste, .chatEditSelectAll, .chatEditUndo, .chatEditRedo,
        .chatAttachImage,       // J2: the image is added to the input; nothing of the tab is read
        // within the tab: the caret, lines and pages (the doc's own marks too), the page's find, folding, the place
        // copied, a line's whole, the board's zoom and its ends, its whole figure, its selection cleared and a part shown
        // in its right pane (6k: the pane is built from the tab's own data; what opens from it is refused), its changed
        // only and related only filters (6l: the tab's VerifyPage only, as Esc and the board's buttons), the part under
        // the pointer in its right pane while held (I11: board.freeLook, the same pane), the tab closed
        .cursorUp, .cursorDown, .cursorLeft, .cursorRight, .pageTop, .pageBottom, .pageHalfDown, .pageHalfUp,
        .pageDown, .pageUp, .pageCancel, .foldOpen, .foldClose, .lineStart, .lineEnd, .gotoLine,
        .changeNext, .changePrev, .findOpen, .findNext, .findPrev, .findForward, .findBackward, .itemFold, .locationCopy, .peekOpen,
        .boardZoomIn, .boardZoomOut, .boardZoomReset, .boardZoomFit, .boardScrollStart, .boardScrollEnd, .pointerZoom,
        .boardMap, .boardDeselect, .pointerPanel, .boardChangedOnly, .boardRelatedOnly, .boardFreeLook,
        .tabClose, .tabCloseOrWindow,
        // whatever the tab: the project and the app (I4: they open the current project's own remembered page), the lists
        // and the columns, a file opened from the list or the project's find, back and forward (each project's), the
        // focus, the keys' list, the chat panel, quitting
        .appQuit, .appHelp, .projectSwitcher, .projectNext, .projectPrev, .appNext, .appPrev, .modeTree, .modeScreens, .modeChanges,
        .noiseToggle, .columnRail, .columnNav, .columnBoth, .fileQuickOpen, .findProject, .historyBack, .historyForward,
        .focusNext, .focusPrev, .chatToggle, .chatFocus,
        // I5: the sessions' numbers, q and ⇧Q switch the project (as project.next does), and the page's send sends the
        // chat's words (the chat panel's, not the tab's); sendLeave is the input's
        .sessionSlot1, .sessionSlot2, .sessionSlot3, .sessionSlot4, .sessionSlot5, .sessionSlot6, .sessionSlot7,
        .sessionSlot8, .sessionSlot9, .sessionSlot10, .sessionAssign1, .sessionAssign2, .sessionAssign3, .sessionAssign4,
        .sessionAssign5, .sessionAssign6, .sessionAssign7, .sessionAssign8, .sessionAssign9, .sessionAssign10,
        .sessionPrevious, .sessionNextWaiting, .chatSendFromPage, .chatSendLeave,
        // I6: the session list while held, as the numbers (it acts on the current project and the chat, not the tab)
        .sessionBoard, .sessionList,
        .feedToggle,            // I10: the feed only; nothing of the tab is read
        // and the tabs (03 15.3): the tab to the right or left (onto another project's tab too), and a closed tab opened
        // again (its own project's page; the page left goes on its own project's back). file.next and file.prev are
        // refused: a run opens the current project's files one after another in one tab, as J K open its screens
        .tabNext, .tabPrev, .tabReopen, .tabList,
    ]
    /// the actions decided by where the key lands, not by the list (12 2.1, 6i): item.open (Enter) is refused in the
    /// code column's page only; a row of the nav is the current project's and opens; the rail's rows are railActivated's
    static func allowedOnOtherProjectTab(_ a: KeyAction, _ ctx: KeyContext) -> Bool {
        if a == .itemOpen { if case .page(.code, _) = ctx { return false } else { return true } }
        return onOtherProjectTab.contains(a)
    }
    /// each action's row in the table
    static let row: [KeyAction: Int] = Dictionary(table.enumerated().map { ($1.action, $0) }, uniquingKeysWith: { a, _ in a })
    static let def: [KeyAction: KeyDef] = Dictionary(table.map { ($0.action, $0) }, uniquingKeysWith: { a, _ in a })
    /// the default keys of a layout that cannot be read (03 3.5.2: none; T18's KEYCHECK and K-table catch one)
    static func badDefaults(_ p: KeyPreset) -> [(KeyAction, String)] {
        table.flatMap { d in d.keys(p).filter { Chord.parse($0) == nil && !(KeySeq.takes(d) && KeySeq.parse($0) != nil) }.map { (d.action, $0) } }
    }
    private static func made(_ p: KeyPreset) -> KeyMap {
        for (a, s) in badDefaults(p) { log("KEYMAP bad-default \(p.rawValue) \(a.rawValue) \(s)") }
        func all<T>(_ read: (KeyDef) -> [T]) -> [KeyAction: [T]] { Dictionary(table.map { ($0.action, read($0)) }, uniquingKeysWith: { a, _ in a }) }
        return KeyMap(all { $0.keys(p).compactMap { Chord.parse($0) } }, p,
                      seqs: all { d in KeySeq.takes(d) ? d.keys(p).compactMap { KeySeq.parse($0) } : [] },
                      order: all { $0.keys(p).compactMap { KeyBind.parse($0)?.text } })
    }
    private static let classicDefaults = made(.classic), fpsDefaults = made(.fps), vimDefaults = made(.vim),
                       emacsDefaults = made(.emacs), wordstarDefaults = made(.wordstar)
    /// a layout's default keys, with nothing of keys.json
    static func defaults(_ p: KeyPreset) -> KeyMap {
        switch p {
        case .classic: return classicDefaults
        case .fps: return fpsDefaults
        case .vim: return vimDefaults
        case .emacs: return emacsDefaults
        case .wordstar: return wordstarDefaults
        }
    }
    /// whether a key held down repeats the action (03 3.6 of I)
    static func repeats(_ a: KeyAction) -> Bool { def[a]?.repeats ?? false }
    /// whether the action acts while held (I 3.6)
    static func holds(_ a: KeyAction) -> Bool { def[a]?.hold ?? false }

    init(_ chords: [KeyAction: [Chord]], _ preset: KeyPreset, live: Set<KeyAction> = [], seqs: [KeyAction: [KeySeq]] = [:],
         order: [KeyAction: [String]] = [:]) {
        self.chords = chords
        self.seqs = seqs
        self.order = order
        self.preset = preset
        self.live = live
        for d in KeyMap.table where !d.isReserved || live.contains(d.action) {
            let cs = chords[d.action] ?? []
            if d.hold { holdLists[d.scope, default: []] += cs.map { (d.action, $0) } } else { lists[d.scope, default: []] += cs.map { (d.action, $0) } }
            let qs = seqs[d.action] ?? []
            seqLists[d.scope, default: []] += qs.map { (d.action, $0) }
            var binds = cs.map { KeyBind.chord($0) }
            if !qs.isEmpty {                        // the list's own order; a fixed key put back (apply's 4) at the end
                let at = Dictionary((order[d.action] ?? []).enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
                binds = (binds + qs.map { KeyBind.seq($0) }).enumerated().sorted { a, b in
                    let (x, y) = (at[a.element.text] ?? Int.max, at[b.element.text] ?? Int.max)
                    return x != y ? x < y : a.offset < b.offset
                }.map(\.element)
            }
            var l: [KeyKind: String] = [:]
            for k in KeyKind.allCases { if let b = binds.first(where: { isKind(d.action, $0, k) }) { l[k] = b.label(preset) } }
            labels[d.action] = l
        }
    }
    /// whether the mouse's button n is any action's key in this map, in any context and with any modifiers (I2c: a
    /// button that is none is handed on as before, not taken nor beeped at)
    func binds(button n: Int) -> Bool {
        (Array(lists.values) + Array(holdLists.values)).contains { l in l.contains { $0.1.key == .button(n) } }
    }
    /// reserved in this map: in the table as reserved and not taken as real (live)
    func isReserved(_ d: KeyDef) -> Bool { d.isReserved && !live.contains(d.action) }

    func labelOf(_ a: KeyAction, _ k: KeyKind) -> String? { labels[a]?[k] }

    /// a click, a right click or a wheel turn of a pointer action (03 3.5.7): true when all the modifiers of one of its
    /// keys are held (more held still match, as contains(.command) did). A right click is the other button, or a ⌃-click
    /// (macOS makes it the right click; ⌃ is never in a pointer key, pointer-mods)
    func pointer(_ a: KeyAction, _ e: NSEvent) -> Bool {
        let held = KeyMods(e.modifierFlags)
        let right = e.type == .rightMouseDown || (e.type == .leftMouseDown && held.contains(.ctrl))
        return (chords[a] ?? []).contains { c in
            guard c.isPointer, c.mods.isSubset(of: held) else { return false }
            return c.key != .rightClick || right
        }
    }
    /// the number of an event's mouse button as keys.json's mouseN names it (buttonNumber + 1: the wheel is 3), read in
    /// this file only (03 3.5.8); request C's wheel button on the tab strip asks it here
    static func button(_ e: NSEvent) -> Int { e.buttonNumber + 1 }
    /// the mouse's buttons held now (bit 0: the left), read in this file only (03 3.5.8); I13 3.6's wait asks it
    static func buttonsHeld() -> Int { NSEvent.pressedMouseButtons }
    /// 12 14.5 (I12): the place of a fresh press (a key's code, a mouse's button), nil for a repeat or anything else;
    /// chat.wheel tells its own key from another by it
    static func freshPress(_ e: NSEvent) -> KeyPlace? {
        switch e.type {
        case .keyDown: return e.isARepeat ? nil : .key(e.keyCode)
        case .otherMouseDown: return .button(button(e))
        default: return nil
        }
    }
    /// the first key's modifiers, for a scenario's synthesized click
    func pointerFlags(_ a: KeyAction) -> NSEvent.ModifierFlags {
        let m = chords[a]?.first?.mods ?? []
        var f: NSEvent.ModifierFlags = []
        if m.contains(.cmd) { f.insert(.command) }
        if m.contains(.ctrl) { f.insert(.control) }
        if m.contains(.opt) { f.insert(.option) }
        if m.contains(.shift) { f.insert(.shift) }
        return f
    }
    /// the key whose label labelOf gives
    func chordOf(_ a: KeyAction, _ k: KeyKind) -> Chord? { (chords[a] ?? []).first { isKind(a, .chord($0), k) } }
    /// KeyBind.isKind, but the kind field as this layout takes it (actsInField; 15.12)
    private func isKind(_ a: KeyAction, _ b: KeyBind, _ k: KeyKind) -> Bool {
        if k == .field, case .chord(let c) = b { return actsInField(a, c) }
        return b.isKind(k)
    }
    func list(_ s: KeyScope) -> [(KeyAction, Chord)] { lists[s] ?? [] }

    /// the keys of a scope's actions that cannot be taken off (03 3.5.2)
    static func fixedChords(_ a: KeyAction) -> [Chord] { (def[a]?.fixed ?? []).compactMap { Chord.parse($0) } }

    // MARK: matching (03 3.5.4)

    /// the lead's match: the same key (a typed letter lowercased when ⌘ leads; a button by its number), the same lead,
    /// the key's modifiers among those pressed; the one with the most modifiers, else the first in the list
    private static func lead(_ ev: KeyEv, _ list: [(KeyAction, Chord)]) -> (KeyAction, Chord)? {
        let evLead = ev.mods.lead
        var best: (KeyAction, Chord)?
        for (a, c) in list where c.lead == evLead && c.mods.isSubset(of: ev.mods) {
            switch (c.key, ev.key) {
            case (.named(let x), .named(let y)): if x != y { continue }
            case (.char(let x), .char(let y)): if x != (evLead == .cmd ? y.lowercased() : y) { continue }
            case (.button(let x), .button(let y)): if x != y { continue }
            default: continue
            }
            if best == nil || c.mods.count > best!.1.mods.count { best = (a, c) }
        }
        return best
    }
    /// the bare fallback: ⌘⌃⌥ taken off, ⇧ kept, the character as typed
    private static func bare(_ ev: KeyEv, _ list: [(KeyAction, Chord)]) -> (KeyAction, Chord)? {
        lead(KeyEv(key: ev.key, mods: ev.mods.intersection(.shift)), list)
    }
    /// the page's scopes in the order they are looked up (03 3.5.4)
    private static func pageScopes(_ f: Focus, _ p: KeyPage) -> [KeyScope] {
        (f == .code && p == .review ? [.review] : []) + (f == .code && p == .board ? [.board] : []) + [.global]
    }
    /// 03 15.11: whether a key is looked up the same in both: the same place, or the page's with the same scopes (a file and
    /// a diff; with the focus in a list every page)
    fileprivate static func sameKeys(_ a: KeyContext, _ b: KeyContext) -> Bool {
        if case .page(let f, let p) = a, case .page(let g, let q) = b { return pageScopes(f, p) == pageScopes(g, q) }
        return a == b
    }
    /// whether the page in front has keys of its own there (the review's and the board's, the focus in them)
    static func ownKeys(_ c: KeyContext) -> Bool {
        if case .page(let f, let p) = c { return pageScopes(f, p).count > 1 }
        return false
    }

    func resolve(_ e: NSEvent, _ ctx: KeyContext) -> KeyAction? { hit(KeyEv(e), ctx)?.0 }
    /// I7 (03 15.10): whether a press is one of chat.talk's (the window takes its button while a text is composed)
    func talks(_ e: NSEvent) -> Bool {
        let ev = e.type == .otherMouseDown ? KeyEv(key: .button(KeyMap.button(e)), mods: KeyMods(e.modifierFlags)) : KeyEv(e)
        return KeyMap.lead(ev, (chords[.chatTalk] ?? []).map { (KeyAction.chatTalk, $0) }) != nil
    }
    /// 15.12: in emacs and wordstar a character with Ctrl, ⌥ or ⌘ is a key of its own, also in the dialog and the lists:
    /// one that is none of theirs does nothing, not what the character alone does (⌘A on a link's dialog: a, "open
    /// without asking from now on")
    private func ownCtrl(_ ev: KeyEv) -> Bool {
        guard preset.ctrlMoves, case .char = ev.key else { return false }
        return !ev.mods.isDisjoint(with: [.ctrl, .opt, .cmd])
    }
    /// 15.12: in emacs and wordstar a character pressed with Ctrl or ⌥: on the page the window keeps one that has no
    /// action (a beep), where AppKit would move the text by its own Ctrl keys (Ctrl-V, Ctrl-A)
    func keepsCtrl(_ e: NSEvent) -> Bool {
        guard preset.ctrlMoves, e.type == .keyDown else { return false }
        let ev = KeyEv(e)
        guard case .char(let c) = ev.key, KeyInput.readable(c) else { return false }
        return !ev.mods.isDisjoint(with: [.ctrl, .opt]) && !ev.mods.contains(.cmd)
    }
    /// whether a key acts in a list's input field (Chord.actsInField). 15.12: in wordstar the field keeps its Ctrl keys (its
    /// own editing: Ctrl-E the end of the line) but those that close the list or search
    func actsInField(_ a: KeyAction, _ c: Chord) -> Bool {
        c.actsInField && !(preset == .wordstar && c.lead == .ctrl && ![.overlayClose, .overlayFindNext, .overlayFindPrev].contains(a))
    }
    /// the action done on a press and the key it matched (03 3.5.4)
    private func hit(_ ev: KeyEv, _ ctx: KeyContext) -> (KeyAction, Chord)? {
        switch ctx {
        case .dialog(let executing):
            if let a = KeyMap.lead(ev, KeyMap.fixedChords(.appQuit).map { (KeyAction.appQuit, $0) }) { return a }
            if executing { return nil }
            return KeyMap.lead(ev, list(.dialog)) ?? (ownCtrl(ev) ? nil : KeyMap.bare(ev, list(.dialog)))
        case .overlay(let typing):
            let l = list(.overlay)
            // I6 (03 15.8): ⌥ with a digit is overlay.assign's; with its key taken off, the bare fallback does not make
            // it overlay.slot's (choosing a session where a number was meant to be given)
            if !typing {
                return KeyMap.lead(ev, l) ?? (ownCtrl(ev) ? nil : KeyMap.bare(ev, ev.mods.contains(.opt) ? l.filter { $0.0.overlaySlotNumber == nil } : l))
            }
            if case .named(let n) = ev.key, [.escape, .return, .up, .down].contains(n) { return KeyMap.lead(ev, l) ?? KeyMap.bare(ev, l) }
            if ev.mods.lead == .cmd || ev.mods.lead == .ctrl { return KeyMap.lead(ev, l.filter { actsInField($0.0, $0.1) }) }
            return nil                                  // to the field (an ⌥ letter is a character there)
        case .page(let f, let p):
            for s in KeyMap.pageScopes(f, p) { if let h = KeyMap.lead(ev, list(s)) { return h } }
            return nil
        case .chat(let box):
            // 12 12 (I9b): a mouse's button types nothing: in the input and a box it is chat.addPlace's too (its keys are
            // not: ⇧Y types Y there; the other buttons' actions are not looked up here)
            if case .button = ev.key, let a = KeyMap.lead(ev, (chords[.chatAddPlace] ?? []).map { (KeyAction.chatAddPlace, $0) }) { return a }
            // 12 5.2 4: the input looks in the chat scope; a box only at chat.edit.copy, chat.toggle and chat.leave. By
            // the lead only (no bare: ⌥Return does not send). Then app.quit's fixed keys (⌘Q goes on to the menu)
            let l = box ? KeyMap.table.filter { KeyMap.boxActions.contains($0.action) }.flatMap { d in (chords[d.action] ?? []).map { (d.action, $0) } }
                        : list(.chat)
            return KeyMap.lead(ev, l) ?? KeyMap.lead(ev, KeyMap.fixedChords(.appQuit).map { (KeyAction.appQuit, $0) })
        case .canvas:
            return KeyMap.lead(ev, list(.canvas)) ?? KeyMap.bare(ev, list(.canvas))
        }
    }
    /// a press of a key or a button (I 3.6): the action done on it (tap) and the one held from it (hold), the latter on
    /// the page only. Both only when their keys are written alike (a pair: a short press is the tap, one held 0.25 s
    /// the hold); else the one whose key has more modifiers (the tap on a tie)
    fileprivate func press(_ ev: KeyEv, _ ctx: KeyContext) -> (tap: KeyAction?, hold: KeyAction?) {
        let t = hit(ev, ctx)
        var h: (KeyAction, Chord)?
        if case .page(let f, let p) = ctx {
            for s in KeyMap.pageScopes(f, p) { if let x = KeyMap.lead(ev, holdLists[s] ?? []) { h = x; break } }
        }
        // I7 (03 15.10): a mouse's button types nothing, so in the chat's input a button's press looks up the global
        // actions held too (chat.talk's button 4); its keys do not (t types t there), nor the read-only boxes
        if case .chat(box: false) = ctx, case .button = ev.key, let x = KeyMap.lead(ev, holdLists[.global] ?? []) { h = x }
        switch (t, h) {
        case let (t?, h?):
            if t.1.text == h.1.text { return (t.0, h.0) }
            return h.1.mods.count > t.1.mods.count ? (nil, h.0) : (t.0, nil)
        default: return (t?.0, h?.0)
        }
    }
    /// the sequences a press begins (03 15.11): on the page only, those of every scope looked up there (in its order),
    /// whose first key the press matches; nil when none does, or when a single key with more modifiers is meant (Space's
    /// sequences and ⇧Space's action). A single key and a sequence that begins with it never meet here (apply, checks)
    fileprivate func begins(_ ev: KeyEv, _ ctx: KeyContext) -> [(KeyAction, KeySeq)]? {
        guard case .page(let f, let p) = ctx else { return nil }
        let scopes = KeyMap.pageScopes(f, p)
        let found = KeyMap.going(on: scopes.flatMap { seqLists[$0] ?? [] }, at: 0, ev)
        guard let n = found.first?.1.chords[0].mods.count else { return nil }
        let single = scopes.lazy.compactMap { s in KeyMap.lead(ev, (self.lists[s] ?? []) + (self.holdLists[s] ?? [])) }.first
        if let s = single, s.1.mods.count > n { return nil }
        return found
    }
    /// of the sequences, those whose key at i the press matches, by the lead's match; with more than one key matching,
    /// the one with the most modifiers
    fileprivate static func going(on list: [(KeyAction, KeySeq)], at i: Int, _ ev: KeyEv) -> [(KeyAction, KeySeq)] {
        let hit = list.filter { $0.1.chords.count > i && lead(ev, [($0.0, $0.1.chords[i])]) != nil }
        let n = hit.map { $0.1.chords[i].mods.count }.max() ?? 0
        return hit.filter { $0.1.chords[i].mods.count == n }
    }
    /// the sequences waiting (going on) that the press, their key at i, goes on with (03 15.11). 15.12: in a layout where
    /// Ctrl may stay (WordStar's), a key none of them has with Ctrl is the one without it (Ctrl-K Ctrl-D: Ctrl-K D); but
    /// the key that gives a sequence up is that first (gives)
    fileprivate func goesOn(_ w: [(KeyAction, KeySeq)], at i: Int, _ ev: KeyEv) -> [(KeyAction, KeySeq)] {
        let hit = KeyMap.going(on: w, at: i, ev)
        guard hit.isEmpty, preset.ctrlMayStay, ev.mods.contains(.ctrl), !gives(ev) else { return hit }
        return KeyMap.going(on: w.filter { !KeyMap.noCtrl.contains($0.0) }, at: i, KeyEv(key: ev.key, mods: ev.mods.subtracting(.ctrl)))
    }
    /// 15.12: the actions whose sequence takes no Ctrl it is not written with: the review's decisions, quitting, the chat's
    /// send and starting the editor. A Ctrl-K left waiting, then Ctrl-X to go down, does not quit: it beeps. (Closing a tab
    /// takes it: ^K^D is how WordStar's hands write it, and tab.reopen takes it back)
    private static let noCtrl: Set<KeyAction> = [.reviewApprove, .reviewSendBack, .reviewHold, .appQuit, .chatSendFromPage, .editorOpen]
    /// 15.12: whether the press gives a waiting sequence up (input.cancel: Esc, with any modifiers, and the layout's)
    /// (with ⇧ too: chat.talk is ⇧'s letter in some layouts, so ⇧ is down while one speaks): the key it is there, or nil
    fileprivate func giver(_ ev: KeyEv) -> Chord? {
        let l = list(.waiting)
        if let h = KeyMap.lead(ev, l) ?? KeyMap.bare(ev, l) { return h.1 }
        guard case .char(let ch) = ev.key else { return nil }
        let low = KeyEv(key: .char(ch.lowercased()), mods: ev.mods.subtracting(.shift))
        return (KeyMap.lead(low, l) ?? KeyMap.bare(low, l))?.1
    }
    fileprivate func gives(_ ev: KeyEv) -> Bool { giver(ev) != nil }
    /// whether a key's press is input.cancel's: what is spoken, or chat.wheel's cards, given up by it (12 14.5, 03 15.10).
    /// typing: in the chat's input, where only a key that types nothing is (keys.json may give it a letter, or Enter)
    func givesUp(_ e: NSEvent, typing: Bool = false) -> Bool {
        guard e.type == .keyDown, let c = giver(KeyEv(e)) else { return false }
        return !typing || KeyMap.typesNothing(c)
    }
    private static func typesNothing(_ c: Chord) -> Bool { c.key == .named(.escape) || c.lead == .cmd || c.lead == .ctrl }
    /// the first of input.cancel's keys that is one in the chat's input too, as the texts show it
    func cancelLabel() -> String? { (chords[.inputCancel] ?? []).first(where: KeyMap.typesNothing)?.label(preset) }
    /// the action held while one modifier alone is held (I 3.6): its key is that modifier alone; on the page only
    fileprivate func modifiersHold(_ m: KeyMods, _ ctx: KeyContext) -> KeyAction? {
        guard case .page(let f, let p) = ctx else { return nil }
        for s in KeyMap.pageScopes(f, p) {
            if let x = (holdLists[s] ?? []).first(where: { $0.1.key == .modifiers && $0.1.mods == m }) { return x.0 }
        }
        return nil
    }
    /// what a box of the chat panel that is only read looks up (12 5.2 4-5); any other key is eaten there
    static let boxActions: [KeyAction] = [.chatToggle, .chatLeave, .chatEditCopy]

    // MARK: the table's lines (VKEYMAP-table, 03 10.3)

    func dumpTable() -> [String] {
        var out: [String] = []
        for d in KeyMap.table {
            let hold = d.hold ? " hold" : ""
            if isReserved(d) {
                out.append("KEYTABLE \(d.action.rawValue) scope=\(d.scope.rawValue) keys=''\(hold) reserved planned='\(d.plannedKeys(preset).joined(separator: " "))'")
                continue
            }
            var l = "KEYTABLE \(d.action.rawValue) scope=\(d.scope.rawValue) keys='\((chords[d.action] ?? []).map { $0.text }.joined(separator: " "))'" + hold
            if !d.fixed.isEmpty { l += " fixed='\(KeyMap.fixedChords(d.action).map { $0.text }.joined(separator: " "))'" }
            if let q = seqs[d.action], !q.isEmpty { l += " seqs='\(q.map { $0.text }.joined(separator: ", "))'" }
            out.append(l)
        }
        for d in KeyMap.table where !(chords[d.action] ?? []).isEmpty || !(seqs[d.action] ?? []).isEmpty {
            out.append("KEYLABEL \(d.action.rawValue) " + KeyKind.allCases.compactMap { k in labelOf(d.action, k).map { "\(k.rawValue)='\($0)'" } }.joined(separator: " "))
        }
        return out + KeyMap.checks(preset)
    }

    /// the paths a key is looked up on (03 3.5.4): dialog (app.quit's fixed keys and dialog), overlay, page (review,
    /// board and global), canvas, chat (the chat panel's input; 12 5.2 4), waiting (while a sequence waits; 15.12)
    static let paths: [(String, [KeyScope])] = [("dialog", [.dialog]), ("overlay", [.overlay]), ("page", [.review, .board, .global]),
                                                 ("canvas", [.canvas]), ("chat", [.chat]), ("waiting", [.waiting])]
    /// the scopes where the fixed key c of d cannot be given to another action (03 3.5.2): cmd+q every scope, ? the
    /// page's (review, board, global), escape d's own scope (overlay or dialog)
    static func fixedReach(_ d: KeyDef, _ c: Chord) -> [KeyScope] {
        switch c.text {
        case "cmd+q": return [.dialog, .overlay, .review, .board, .global, .canvas, .chat, .waiting, .pointer]
        case "?": return [.review, .board, .global]
        default: return [d.scope]
        }
    }

    /// the table's own checks, for a layout's default keys: the order, no default key twice on a path, the planned
    /// keys free, the fixed keys
    static func checks(_ p: KeyPreset) -> [String] {
        var out: [String] = []
        let ids = table.map { $0.action }, all = KeyAction.allCases
        if ids == all { out.append("KEYCHECK order ok") } else {
            let i = (0..<min(ids.count, all.count)).first { ids[$0] != all[$0] } ?? min(ids.count, all.count)
            out.append("KEYCHECK order \(i < ids.count ? ids[i].rawValue : all[i].rawValue)")
        }
        let parsed = { (d: KeyDef) in d.keys(p).compactMap { Chord.parse($0) } }
        // an action held and one done on a press may share a key (a pair, I 3.6): the overlaps are among the ones held
        // and among the others, each on its own
        var dup: [String] = []
        for (name, scopes) in paths {
            var seen: [Bool: [Chord: KeyAction]] = [:]
            var rows = table.filter { scopes.contains($0.scope) }.map { ($0.action, parsed($0)) }
            if name == "dialog" { rows.insert((.appQuit, fixedChords(.appQuit)), at: 0) }
            for (a, cs) in rows { for c in cs {
                if let o = seen[holds(a)]?[c], o != a { dup.append("KEYCHECK duplicates \(name) \(c.text) \(o.rawValue) \(a.rawValue)") } else { seen[holds(a), default: [:]][c] = a }
            } }
        }
        // 12 5.2 (keys-b): a box of the chat panel looks across scopes, at boxActions only
        var seenBox: [Chord: KeyAction] = [:]
        for d in table where boxActions.contains(d.action) { for c in parsed(d) {
            if let o = seenBox[c], o != d.action { dup.append("KEYCHECK duplicates box \(c.text) \(o.rawValue) \(d.action.rawValue)") } else { seenBox[c] = d.action }
        } }
        out += dup.isEmpty ? ["KEYCHECK duplicates none"] : dup
        var planned: [String] = []
        for d in table { for k in d.plannedKeys(p) {
            guard let c = Chord.parse(k) else { planned.append("KEYCHECK planned-free \(d.action.rawValue) \(k) unreadable"); continue }
            let scopes = paths.first { $0.1.contains(d.scope) }?.1 ?? [d.scope]
            if let o = table.first(where: { scopes.contains($0.scope) && $0.hold == d.hold && parsed($0).contains(c) }) {
                planned.append("KEYCHECK planned-free \(d.action.rawValue) \(k) \(o.action.rawValue)")
            }
        } }
        out += planned.isEmpty ? ["KEYCHECK planned-free ok"] : planned
        var fixed: [String] = []
        for d in table { for c in fixedChords(d.action) {
            if !parsed(d).contains(c) { fixed.append("KEYCHECK fixed \(d.action.rawValue) \(c.text) not-in-defaults") }
            let reach = fixedReach(d, c)
            for o in table where o.action != d.action && reach.contains(o.scope) && parsed(o).contains(c) {
                fixed.append("KEYCHECK fixed \(d.action.rawValue) \(c.text) \(o.action.rawValue)")
            }
        } }
        out += fixed.isEmpty ? ["KEYCHECK fixed ok"] : fixed
        let bad = badDefaults(p)
        out += bad.isEmpty ? ["KEYCHECK defaults parsed"] : bad.map { "KEYCHECK bad-default \($0.0.rawValue) \($0.1)" }
        let label = { (s: String) in Chord.parse(s)?.label(p) }
        let wrong = chordSamples.first { s, text, cl, fl in Chord.parse(s)?.text != text || label(s) != (p == .fps ? fl : cl) }
        out.append(wrong.map { s, _, _, _ in "KEYCHECK chords \(s) text=\(Chord.parse(s)?.text ?? "-") label=\(label(s) ?? "-")" }
                   ?? "KEYCHECK chords ok")
        // I 3.6: an action held has no key led by ⌘ (its release does not come while ⌘ is held), default or planned;
        // a modifier alone is only an action held's, a mouse's button is not a window's nor the canvas's (I 3.5)
        let every = { (d: KeyDef) -> [Chord] in (d.keys(p) + d.plannedKeys(p)).compactMap { Chord.parse($0) } }
        let cmd = table.filter { $0.hold }.flatMap { d in every(d).filter { $0.lead == KeyMods.cmd }.map { "KEYCHECK hold-cmd \(d.action.rawValue) \($0.text)" } }
        out += cmd.isEmpty ? ["KEYCHECK hold-cmd ok"] : cmd
        let forms = table.flatMap { d in every(d).filter { formProblem(d, $0) != nil }.map { "KEYCHECK forms \(d.action.rawValue) \($0.text)" } }
        out += forms.isEmpty ? ["KEYCHECK forms ok"] : forms
        // I2b: the keys an action done on a press and an action held share (a pair, 15.5), default or planned, by path:
        // a new pair shows here, not only in the press's lines
        var pairs: [String] = []
        for (name, scopes) in paths {
            let rows = table.filter { scopes.contains($0.scope) }
            for h in rows where h.hold { for c in every(h) {
                for d in rows where !d.hold && every(d).contains(c) {
                    pairs.append("KEYCHECK pairs \(name) \(c.text) \(d.action.rawValue) \(h.action.rawValue)")
                }
            } }
        }
        out += pairs.isEmpty ? ["KEYCHECK pairs none"] : pairs
        return out + seqChecks(p)
    }
    /// 03 15.11, for a layout with sequences: none is another's beginning nor begins with a key that acts alone on the
    /// page, and every action of one has its words for the status bar
    static func seqChecks(_ p: KeyPreset) -> [String] {
        let m = defaults(p)
        if m.seqs.values.allSatisfy({ $0.isEmpty }) { return [] }
        let hits = seqConflicts(m.chords, m.seqs).map { "KEYCHECK sequences \($0.text) \($0.a.rawValue) \($0.b.rawValue)" }
        let words = table.filter { !(m.seqs[$0.action] ?? []).isEmpty && KeyHints.actionWords[$0.action] == nil
                                      && $0.action.sessionSlotNumber == nil && $0.action.sessionAssignNumber == nil }
            .map { "KEYCHECK sequence-words \($0.action.rawValue)" }
        return (hits.isEmpty ? ["KEYCHECK sequences ok"] : hits) + (words.isEmpty ? ["KEYCHECK sequence-words ok"] : words)
    }
    /// whether two scopes are looked up on one page (review and board are never together)
    private static func meet(_ a: KeyScope, _ b: KeyScope) -> Bool { a == b || a == .global || b == .global }
    /// the sequences that cannot be typed beside another key of the page (03 15.11), in the table's order: a (the
    /// sequence q) and b, with b's key or sequence (text) being q's beginning, or q itself. Looked up by the written
    /// forms, so that a long file is not compared key by key
    static func seqConflicts(_ chords: [KeyAction: [Chord]], _ seqs: [KeyAction: [KeySeq]]) -> [(a: KeyAction, q: KeySeq, b: KeyAction, text: String)] {
        var at: [String: [KeyDef]] = [:]
        for d in table where KeySeq.scopes.contains(d.scope) {
            for t in (chords[d.action] ?? []).map(\.text) + (seqs[d.action] ?? []).map(\.text) { at[t, default: []].append(d) }
        }
        var out: [(a: KeyAction, q: KeySeq, b: KeyAction, text: String)] = []
        for d in table { for q in seqs[d.action] ?? [] { for t in q.heads {
            for o in at[t] ?? [] where meet(d.scope, o.scope) && (o.action != d.action || t != q.text) { out.append((d.action, q, o.action, t)) }
        } } }
        return out
    }
    /// a form an action does not take (I 3.5, 3.6): a modifier alone on an action not held ("mods"), a mouse's button
    /// on a window's action, the canvas's or the one that gives a sequence up ("window", "canvas"); nil when it takes it
    static func formProblem(_ d: KeyDef, _ c: Chord) -> String? {
        if c.key == .modifiers && !d.hold { return "mods" }
        if c.isButton && [.dialog, .overlay].contains(d.scope) { return "window" }
        if c.isButton && [.canvas, .waiting].contains(d.scope) { return "canvas" }
        return nil
    }

    /// Chord.parse and label on samples (03 3.5.3): what is written, its text, its label in classic and in fps (nil:
    /// not a key)
    static let chordSamples: [(String, String?, String?, String?)] = [
        ("ctrl+shift+p", "ctrl+P", "Ctrl-⇧P", "Ctrl-⇧P"), ("opt+E", "opt+E", "⌥⇧E", "⌥⇧E"), ("opt+e", "opt+e", "⌥E", "⌥E"),
        ("Command+Shift+P", "cmd+shift+p", "⇧⌘P", "⇧⌘P"), ("ESC", "escape", "Esc", "Esc"), ("shift+tab", "shift+tab", "⇧Tab", "⇧Tab"),
        ("J", "J", "J", "⇧J"), ("shift+w", "W", "W", "⇧W"), ("w", "w", "w", "w"), ("cmd+plus", "cmd+plus", "⌘+", "⌘+"),
        ("ctrl+ß", "ctrl+ß", "Ctrl-ß", "Ctrl-ß"), ("ß", "ß", "ß", "ß"), ("{", "{", "{", "{"),
        ("alt+enter", "opt+return", "⌥Enter", "⌥Enter"), ("shift+space", "shift+space", "⇧Space", "⇧Space"),
        ("mouse4", "mouse4", "マウスのボタン 4", "マウスのボタン 4"), ("Mouse8", "mouse8", "マウスのボタン 8", "マウスのボタン 8"),
        ("cmd+shift+mouse3", "cmd+shift+mouse3", "⇧⌘マウスのボタン 3", "⇧⌘マウスのボタン 3"), ("opt", "opt", "⌥", "⌥"),
        ("Alt", "opt", "⌥", "⌥"), ("mouse2", nil, nil, nil), ("mouse9", nil, nil, nil), ("mouse04", nil, nil, nil),
        ("shift+opt", nil, nil, nil), ("cmd", nil, nil, nil),
        ("RightClick", "rightclick", "右クリック", "右クリック"), ("opt+rightclick", "opt+rightclick", "⌥右クリック", "⌥右クリック"),
        ("shift+cmd+rightclick", "cmd+shift+rightclick", "⇧⌘右クリック", "⇧⌘右クリック"), ("right+click", nil, nil, nil),
        ("rclick", nil, nil, nil),
        ("shift+ß", nil, nil, nil), ("cmd++", nil, nil, nil), ("shift+/", nil, nil, nil), ("\u{F704}", nil, nil, nil), ("hyper+a", nil, nil, nil)]
}

nonisolated(unsafe) var keymap = KeyMap.defaults(.launchDefault)   // like Base.swift's fmtCache; set once at launch (KeyMap.load)

// MARK: - keys.json (03 3.5.6): read once at launch; never written, not watched

extension KeyMap {
    /// a mouse action's form, its default key's (click, right click or wheel; 03 3.5.7)
    static func pointerForm(_ a: KeyAction) -> Chord.Key? { def[a]?.defaults.first.flatMap { Chord.parse($0)?.key } }
    /// keys.json's largest size (03 3.5.6): a larger file is unreadable
    static let fileLimit = 256 * 1024
    /// a written key or name as the notice and stderr show it (03 3.5.6): control characters and white space as
    /// \u{XX}, cut at 40 characters with "…" (an escape is not cut), so that a problem is one line and its fields one word
    static func shown(_ s: String) -> String {
        var out = "", n = 0
        for u in s.unicodeScalars {
            let piece = CharacterSet.controlCharacters.contains(u) || u.properties.isWhitespace ? escaped(u) : String(u)
            if n + piece.unicodeScalars.count > 40 { return out + "…" }
            out += piece
            n += piece.unicodeScalars.count
        }
        return out
    }
    /// \u{XX}: the scalar's value in hex, upper case, at least two digits
    static func escaped(_ u: Unicode.Scalar) -> String { "\\u{" + String(format: "%02X", u.value) + "}" }
    /// keys.json's path on stderr (03 3.5.6): the rest of the line, only its control characters as \u{XX}
    static func shownPath(_ s: String) -> String {
        s.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) ? escaped($0) : String($0) }.joined()
    }
    static let fileWords = ["unreadable": "キーの設定（keys.json）を読めませんでした。既定のキーを使っています。",
                            "format": "キーの設定（keys.json）の形式が違います。既定のキーを使っています。",
                            "newer": "キーの設定（keys.json）はこの版より新しい形式です。既定のキーを使っています。"]
    /// what a fixed key is for, in the fixed problem's words
    static func fixedWhy(_ a: KeyAction) -> String {
        switch a { case .appQuit: return "終了のキー"; case .appHelp: return "キー一覧を出すキー"
                   case .inputCancel: return "途中でやめるキー"; default: return "閉じるためのキー" }
    }

    /// --keys FILE, else <state-dir>/keys.json; in a scenario only --keys. Read as Prefs.swift reads prefs.json
    static func load(_ o: Options) -> KeyMap {
        let path = o.keysPath ?? (o.scenario == nil ? o.stateDir + "/keys.json" : nil)
        var bindings: [String: Any] = [:]
        var written: Any?                       // keys.json's "preset" (15.1), nil when it has none
        var repeatRaw: Any?                     // keys.json's "repeat" (I 3.6), nil when it has none
        let read: String = {
            guard let path else { return "off" }
            // a regular file (a link followed) of at most fileLimit bytes: a FIFO or a device would block or not end
            // before the window shows. Looked at by its path first (anything else is not opened), then opened without
            // waiting and looked at again through the same descriptor (the check that counts: the path may change between)
            var st = stat()
            guard stat(path, &st) == 0 else { return FileManager.default.fileExists(atPath: path) ? "unreadable" : "missing" }
            guard (st.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else { return "unreadable" }
            let fd = Darwin.open(path, O_RDONLY | O_NONBLOCK | O_NOCTTY | O_CLOEXEC)
            guard fd >= 0 else { return FileManager.default.fileExists(atPath: path) ? "unreadable" : "missing" }
            defer { Darwin.close(fd) }
            guard fstat(fd, &st) == 0, (st.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG), st.st_size <= off_t(fileLimit),
                  let d = try? FileHandle(fileDescriptor: fd, closeOnDealloc: false).read(upToCount: fileLimit + 1),
                  d.count <= fileLimit else { return "unreadable" }
            guard let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return "unreadable" }
            guard j["format"] as? String == "jui-codeview-keys" else { return "format" }
            guard let v = j["version"] as? Int, v <= 1 else { return "newer" }
            written = j["preset"]
            repeatRaw = j["repeat"]
            guard let b = j["bindings"] else { return "ok" }
            guard let bo = b as? [String: Any] else { return "format" }
            bindings = bo
            return "ok"
        }()
        let layout = KeyPreset.forLaunch(scenario: o.scenario != nil, read: read, written: written)
        var m = read == "ok" ? apply(bindings, layout.preset) : KeyMap.defaults(layout.preset)
        m.readAs = read
        if let w = fileWords[read] { m.problems = [KeyProblem(code: read, id: "-", chord: "-", text: w)] }
        // the file's own problems first (3.5.6): the preset's, then the repeat's (I 3.6), then the bindings'
        if read == "ok", let r = repeatRaw {
            let t = KeyTiming.read(r, layout.preset)
            m.timing = t.timing
            m.problems.insert(contentsOf: t.problems, at: 0)
        }
        if let p = layout.problem { m.problems.insert(p, at: 0) }
        log("KEYMAP read=\(read) path=\(path.map(shownPath) ?? "-")")
        log("KEYMAP preset=\(layout.preset.rawValue) from=\(layout.from)")
        for p in m.problems { log("KEYMAP problem=\(p.code) id=\(p.idWord) chord=\(p.chordWord) \(p.text)") }
        return m
    }

    /// the bindings onto the layout's default keys: 1 each id read, 2 the fixed keys of others taken off, 3 the
    /// overlaps in a scope (and among boxActions, which a box of the chat panel looks up across scopes: 12 5.2), 4 an
    /// action's own fixed keys back at the end. The problems: 1, 2 and 4 by the table's order (the unknown names last,
    /// by name), then 3. live: reserved actions taken as real ones (a scenario's map only)
    static func apply(_ bindings: [String: Any], _ preset: KeyPreset, live: Set<KeyAction> = []) -> KeyMap {
        var chords = KeyMap.defaults(preset).chords, seqs = KeyMap.defaults(preset).seqs, order = KeyMap.defaults(preset).order
        var fromFile: Set<KeyAction> = []
        var per: [KeyAction: [KeyProblem]] = [:], conflicts: [KeyProblem] = []
        let reserved = { (d: KeyDef) in d.isReserved && !live.contains(d.action) }
        for d in table {
            let id = d.action.rawValue
            guard let v = bindings[id] else { continue }
            func problem(_ code: String, _ chord: String, _ text: String) {
                per[d.action, default: []].append(KeyProblem(code: code, id: id, chord: chord, text: text))
            }
            if reserved(d) { problem("reserved", "-", "\(id) はまだ使えない操作です。この指定は使っていません。"); continue }
            guard let written = v as? [String] else {
                problem("not-a-list", "-", "\(id) の指定がキーの一覧（[ ] で囲んだ形）になっていません。既定のキーのままにしています。"); continue
            }
            // 03 15.11: the keys pressed one after another ("g g") apart from the single keys; the page's actions done on
            // a press only, and none with ⌘Q in it or ? at its beginning (fixed keys)
            let runs = written.compactMap { w in KeySeq.parse(w).map { (w, $0) } }, list = written.filter { KeySeq.parse($0) == nil }
            if let (w, _) = runs.first, !KeySeq.takes(d) {
                problem("bad-chord", shown(w), "\(id) には続けて押すキー（「\(w)」）は書けません。書けるのは、ページで押した時に効く操作（docs/keys.md の効く所が global・review・board で、「押している間」でないもの）だけです。\(id) は既定のままにしています。"); continue
            }
            // a key that does not read, a mouse form for a key's action, or for a mouse action anything but its own
            // form (pointer.jump clicks, pointer.zoom turns the wheel, pointer.panel right-clicks; 3.5.7): bad-chord
            if let bad = list.first(where: { s in
                Chord.parse(s).map { c in d.scope == .pointer ? c.key != pointerForm(d.action) : c.isPointer } ?? true
            }) {
                let b = shown(bad)
                // the words say which of the three it is: not a key, a form a mouse action does not take, a mouse form
                // for a key's action (03 3.5.6)
                let text: String
                if Chord.parse(bad) == nil {
                    text = "\(id) の「\(b)」はキーとして読めません。\(id) は既定のキーのままにしています。"
                } else if d.scope == .pointer {
                    let form: String
                    switch pointerForm(d.action) {
                    case .wheel?: form = "ホイール"
                    case .rightClick?: form = "右クリック"
                    default: form = "クリック"
                    }
                    text = "\(id) には\(form)の形（例: \(d.defaults.first ?? "")）だけを書けます。「\(b)」は使えないので、既定のままにしています。"
                } else {
                    text = "\(id) にはキーボードのキーだけを書けます。「\(b)」は使えないので、既定のままにしています。"
                }
                problem("bad-chord", b, text); continue
            }
            // I 3.5, 3.6: a modifier alone for an action not held, a mouse's button for a window's action (nothing is
            // done on a button while a window is up) or the canvas's (its keys come by the keyboard only): bad-chord
            if let bad = list.first(where: { s in Chord.parse(s).map { formProblem(d, $0) != nil } ?? false }), let c = Chord.parse(bad) {
                let b = shown(bad)
                let text: String
                switch formProblem(d, c) {
                case "mods"?: text = "\(id) には「\(b)」（修飾キーだけの形）は書けません。修飾キーだけの形は、押している間の操作だけに書けます。\(id) は既定のままにしています。"
                case "window"?: text = "\(id) は窓の中の操作なので、マウスのボタン（「\(b)」）は書けません。窓が出ている間は、ボタンでは何もしません。\(id) は既定のままにしています。"
                default: text = "\(id) はキーでだけ動く操作なので、マウスのボタン（「\(b)」）は書けません。\(id) は既定のままにしています。"
                }
                problem("bad-chord", b, text); continue
            }
            // a right click needs no ⌘: it never changes the selection (11 5k.5)
            if let bad = list.first(where: { Chord.parse($0).map { $0.isPointer && $0.key != .rightClick && !$0.mods.contains(.cmd) } ?? false }) {
                let b = shown(bad)
                problem("pointer-needs-cmd", b, "\(id) の「\(b)」は ⌘ を含まないので使えません。\(id) は既定のままにしています。"); continue
            }
            // modifiers the mouse does not keep (3.5.7): ⌃ (a ⌃-click is a right click) and ⇧ with the wheel (it turns
            // the wheel sideways, so the zoom's step is 0)
            if let bad = list.first(where: { Chord.parse($0).map { $0.isPointer && ($0.mods.contains(.ctrl) || ($0.key == .wheel && $0.mods.contains(.shift))) } ?? false }) {
                let b = shown(bad)
                problem("pointer-mods", b, "\(id) の「\(b)」は、マウスでは効かない修飾キー（⌃、ホイールでの ⇧）を含むので使えません。\(id) は既定のままにしています。"); continue
            }
            // I 3.6: an action held takes no key led by ⌘ (while ⌘ is held, the key's release does not come to the window)
            if d.hold, let bad = list.first(where: { Chord.parse($0)?.lead == .cmd }) {
                let b = shown(bad)
                problem("hold-cmd", b, "\(id) は押している間の操作なので、⌘ で始まるキー（「\(b)」）は書けません。⌘ を押している間は、キーを離したことが届かないためです。\(id) は既定のキーのままにしています。"); continue
            }
            var keep: [Chord] = [], seen: Set<String> = []
            for s in list {
                guard let c = Chord.parse(s), seen.insert(c.text).inserted else { continue }
                if let owner = table.first(where: { o in
                    o.action != d.action && fixedChords(o.action).contains { $0.text == c.text } && fixedReach(o, c).contains(d.scope)
                }) {
                    problem("fixed", shown(s), "\(c.label(preset)) は\(fixedWhy(owner.action))なので、ほかの操作には使えません（\(id)）。"); continue
                }
                keep.append(c)
            }
            var keepSeqs: [KeySeq] = []
            for (w, q) in runs where seen.insert(q.text).inserted {
                let all = KeyMap.fixedChords(.appQuit).map(\.text), first = KeyMap.fixedChords(.appHelp).map(\.text)
                if let c = q.chords.first(where: { all.contains($0.text) }) ?? (first.contains(q.chords[0].text) ? q.chords[0] : nil) {
                    problem("fixed", shown(w), "\(c.label(preset)) は\(fixedWhy(all.contains(c.text) ? .appQuit : .appHelp))なので、続けて押すキー「\(q.label(preset))」には使えません（\(id)）。"); continue
                }
                keepSeqs.append(q)
            }
            chords[d.action] = keep
            seqs[d.action] = keepSeqs
            order[d.action] = written.compactMap { KeyBind.parse($0)?.text }
            fromFile.insert(d.action)
        }
        let unknown = bindings.keys.filter { KeyAction(rawValue: $0) == nil }.sorted().map {
            KeyProblem(code: "unknown-id", id: shown($0), chord: "-", text: "「\(shown($0))」という操作はありません。この指定は使っていません。")
        }
        // 3: an earlier action has kept or lost each of its keys already, so the others holding one come later in the table.
        // Each action's keys as a set of their written forms, so that a long file is not compared key by key
        var held: [KeyAction: Set<String>] = [:]
        for (a, cs) in chords { held[a] = Set(cs.map(\.text)) }
        // An action held and one done on a press do not overlap: one of each on a key is a pair (I 3.6)
        for d in table where !reserved(d) {
            for c in chords[d.action] ?? [] where held[d.action]?.contains(c.text) == true {
                let rivals = table.filter { o in
                    (o.scope == d.scope && o.hold == d.hold || (boxActions.contains(d.action) && boxActions.contains(o.action)))
                        && o.action != d.action && held[o.action]?.contains(c.text) == true
                }
                if rivals.isEmpty { continue }
                let all = [d] + rivals
                let win = all.first { fromFile.contains($0.action) } ?? d
                for l in all where l.action != win.action {
                    chords[l.action]?.removeAll { $0.text == c.text }
                    held[l.action]?.remove(c.text)
                    let w = win.action.rawValue, lo = l.action.rawValue
                    conflicts.append(fromFile.contains(l.action)
                        ? KeyProblem(code: "conflict-file", id: w, chord: c.text, text: "\(c.label(preset)) が \(w) と \(lo) の両方に指定されています。\(w) に使います。")
                        : KeyProblem(code: "conflict-default", id: w, chord: c.text, text: "\(c.label(preset)) を \(w) に使うため、\(lo) から外しました。"))
                }
            }
        }
        // 03 15.11: a sequence and what is its beginning (a single key, an action held's too, or a shorter sequence), or the
        // same sequence, on one page: one of the two goes, as above the one keys.json did not write, else the later in the
        // table (of one action's own two, the sequence). The layout's sequences one key of keys.json takes the beginning of
        // are one problem (Space in vim: some twenty)
        // Those between two of keys.json's are settled first: the one that goes takes no key of the layout with it
        var lost: [(at: Int, labels: [String], ids: [String])] = [], lostAt: [String: Int] = [:]
        let found = seqConflicts(chords, seqs), ours = { (a: KeyAction, b: KeyAction) in fromFile.contains(a) && fromFile.contains(b) }
        for (a, q, b, t) in found.filter({ ours($0.a, $0.b) }) + found.filter({ !ours($0.a, $0.b) }) {
            func has(_ x: KeyAction, _ text: String) -> Bool {
                (chords[x] ?? []).contains { $0.text == text } || (seqs[x] ?? []).contains { $0.text == text }
            }
            guard has(a, q.text), has(b, t) else { continue }             // taken off by one before
            let fa = fromFile.contains(a), fb = fromFile.contains(b)
            let seqWins = a != b && (fa != fb ? fa : (row[a] ?? 0) < (row[b] ?? 0))
            let (win, lose) = seqWins ? (a, b) : (b, a), gone = seqWins ? t : q.text
            chords[lose]?.removeAll { $0.text == gone }
            seqs[lose]?.removeAll { $0.text == gone }
            let w = win.rawValue, lo = lose.rawValue, ql = q.label(preset)
            let tl = KeySeq.label(Array(q.chords.prefix(t.split(separator: " ").count)), preset)
            let both = fa && fb
            let text: String
            if t == q.text { text = both ? "\(ql) が \(w) と \(lo) の両方に指定されています。\(w) に使います。" : "\(ql) を \(w) に使うため、\(lo) から外しました。" }
            else if seqWins { text = "\(tl) は「\(ql)」（\(w)）の始まりなので、\(lo) には使えません。\(lo) から外しました。" }
            else if both { text = "\(tl) を \(w) に使うため、\(tl) で始まる「\(ql)」は使えません。\(lo) から外しました。" }
            else {
                let key = w + " " + t, i = lostAt[key] ?? lost.count
                if i == lost.count {
                    lost.append((conflicts.count, [], []))
                    lostAt[key] = i
                    conflicts.append(KeyProblem(code: "conflict-default", id: w, chord: shown(gone), text: ""))
                }
                lost[i].labels.append("「\(ql)」")
                if !lost[i].ids.contains(lo) { lost[i].ids.append(lo) }
                let some = { (xs: [String], sep: String) in xs.prefix(4).joined(separator: sep) + (xs.count > 4 ? " ほか \(xs.count - 4) 件" : "") }
                let (l, ids) = (some(lost[i].labels, ""), some(lost[i].ids, "、"))
                conflicts[lost[i].at] = KeyProblem(code: "conflict-default", id: w, chord: shown(t),
                                                   text: "\(tl) を \(w) に使うため、\(tl) で始まる\(l)は使えません。\(ids)\(lost[i].ids.count > 4 ? "" : " ")から外しました。")
                continue
            }
            conflicts.append(KeyProblem(code: both ? "conflict-file" : "conflict-default", id: w, chord: shown(gone), text: text))
        }
        // 15.12: a key keys.json gives to input.cancel gives a sequence up: the layout's that go on with it go (one keys.json
        // wrote stays, and is gone on with first: KeyInput.next)
        if fromFile.contains(.inputCancel) {
            for d in table where !fromFile.contains(d.action) {
                for q in seqs[d.action] ?? [] {
                    guard let c = (chords[.inputCancel] ?? []).first(where: { c in q.chords.dropFirst().contains { $0.text == c.text } }) else { continue }
                    seqs[d.action]?.removeAll { $0.text == q.text }
                    conflicts.append(KeyProblem(code: "conflict-default", id: KeyAction.inputCancel.rawValue, chord: shown(q.text),
                        text: "\(c.label(preset)) を \(KeyAction.inputCancel.rawValue) に使うため、「\(q.label(preset))」は使えません。\(d.action.rawValue) から外しました。"))
                }
            }
        }
        for d in table where fromFile.contains(d.action) {
            for f in fixedChords(d.action) where !(chords[d.action] ?? []).contains(where: { $0.text == f.text }) {
                chords[d.action, default: []].append(f)
                per[d.action, default: []].append(KeyProblem(code: "fixed-kept", id: d.action.rawValue, chord: f.text,
                                                             text: "\(f.label(preset)) は外せないので、残しています（\(d.action.rawValue)）。"))
            }
        }
        var m = KeyMap(chords, preset, live: live, seqs: seqs, order: order)
        m.fromFile = fromFile
        m.problems = table.flatMap { per[$0.action] ?? [] } + unknown + conflicts
        return m
    }
}

// MARK: - fps's own repeat (I 3.6)

/// fps's repeat of a move held down, made by CodeView itself: the first one delay seconds after the press, then rate a
/// second, and fastRate a second from fastAfter seconds after the press. keys.json's "repeat" changes each; classic
/// and vim keep the OS's repeat
struct KeyTiming: Equatable {
    var delay = 0.2, rate = 20.0, fastRate = 40.0, fastAfter = 1.0
    /// the items keys.json's "repeat" may write, in this order, with the numbers each takes and their unit
    static let items: [(name: String, lo: Double, hi: Double, unit: String)] = [
        ("delay", 0.05, 2, "秒"), ("rate", 1, 100, "回"), ("fastRate", 1, 200, "回"), ("fastAfter", 0, 10, "秒")]
    subscript(_ name: String) -> Double {
        get { switch name { case "delay": return delay; case "rate": return rate; case "fastRate": return fastRate; default: return fastAfter } }
        set { switch name { case "delay": delay = newValue; case "rate": rate = newValue; case "fastRate": fastRate = newValue; default: fastAfter = newValue } }
    }
    /// a number as the lines and the words write it ("0.2", "20")
    static func num(_ v: Double) -> String { String(format: "%g", v) }
    /// a value written for an item, as the problem shows it: a number as written (its shortest form: 0.3, not the
    /// 17 digits JSON gives inside an array), anything else in its JSON form ("20" with its quotes, true)
    static func valueText(_ v: Any) -> String {
        if let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() {
            let d = n.doubleValue
            return d == d.rounded() && abs(d) < 1e15 ? String(Int64(d)) : "\(d)"
        }
        return KeyPreset.jsonText(v)
    }
    var line: String { KeyTiming.items.map { "\($0.name)=\(KeyTiming.num(self[$0.name]))" }.joined(separator: " ") }
    /// keys.json's "repeat" (I 3.6): in fps each item that is a number in its range; the others keep the default with
    /// a bad-repeat problem each (one for a "repeat" that is not an object; the names not known after the four, by
    /// name). In classic and vim nothing is taken: one repeat-classic problem
    static func read(_ v: Any, _ preset: KeyPreset) -> (timing: KeyTiming, problems: [KeyProblem]) {
        var t = KeyTiming(), out: [KeyProblem] = []
        if preset != .fps {
            return (t, [KeyProblem(code: "repeat-classic", id: "repeat", chord: "-",
                                   text: "keys.json の repeat は fps の配置だけで効きます。\(preset.rawValue) では OS の繰り返しを使っています。")])
        }
        guard let o = v as? [String: Any] else {
            return (t, [KeyProblem(code: "bad-repeat", id: "repeat", chord: "-",
                                   text: "keys.json の repeat が { } で囲んだ形になっていません。繰り返しの速さは既定のままにしています。")])
        }
        for it in items {
            guard let w = o[it.name] else { continue }
            // a JSON number, not true or false (JSONSerialization gives those as NSNumber too)
            if let n = w as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue >= it.lo, n.doubleValue <= it.hi {
                t[it.name] = n.doubleValue; continue
            }
            let s = KeyMap.shown(valueText(w))
            // seconds: "0.05〜2 秒の数", "0.2 秒"; counts: "1 秒あたりの回数（1〜100）", "20 回"
            let range = it.unit == "秒" ? "\(num(it.lo))〜\(num(it.hi)) 秒の数" : "1 秒あたりの回数（\(num(it.lo))〜\(num(it.hi))）"
            out.append(KeyProblem(code: "bad-repeat", id: "repeat." + it.name, chord: s,
                                  text: "keys.json の repeat の \(it.name)「\(s)」は使えません。\(range)で書いてください。\(it.name) は既定の \(num(KeyTiming()[it.name])) \(it.unit)のままにしています。"))
        }
        for k in o.keys.filter({ k in !items.contains { $0.name == k } }).sorted() {
            let s = KeyMap.shown(k)
            out.append(KeyProblem(code: "bad-repeat", id: "repeat." + s, chord: "-",
                                  text: "keys.json の repeat に「\(s)」という項目はありません。この指定は使っていません。"))
        }
        return (t, out)
    }
}

// MARK: - the key input (I 3.5, 3.6): presses, releases, the mouse's buttons, a modifier alone, the window going away

/// a press's place (12 14.5): a key by its code, a mouse's button by its number
enum KeyPlace: Equatable { case key(UInt16), button(Int) }

/// what the key input decided, in the order it happened (I 3.6). The scenario writes each as its line. An action
/// held names the key, button or modifiers that hold it (src; not in the line): one press's begin and end (I2g)
enum KeyOut: Equatable {
    case tap(KeyAction)                         // done once, now
    case holdDown(KeyAction, KeyInput.Source), holdUp(KeyAction, KeyInput.Source)   // an action held begins, ends
    case holdCancel(KeyAction, String, KeyInput.Source)   // ends without its release (resign, deactivate, sleep, menu, otherKey)
    case long(KeyAction, KeyInput.Source)       // a pair's key held 0.25 s: its action held begins (it ends with holdUp)
    case tick(KeyAction, Int, TimeInterval)     // fps's own repeat: the n-th, at seconds after the press
    case busy                                   // a send or a merge is being prepared: a press waits (a beep)
    // 03 15.11: a sequence waits for its next key (the keys so far); it is given up (esc, or what came between); the key
    // pressed goes on with none (a beep). Done, it is a tap
    case seqWait(String), seqCancel(String), seqUnknown(String)
    var line: String {
        switch self {
        case .tap(let a): return "TAP \(a.rawValue)"
        case .holdDown(let a, _): return "HOLD down \(a.rawValue)"
        case .holdUp(let a, _): return "HOLD up \(a.rawValue)"
        case .holdCancel(let a, let r, _): return "HOLD cancel \(a.rawValue) reason=\(r)"
        case .long(let a, _): return "LONG \(a.rawValue)"
        case .tick(let a, let n, let at): return "REPEAT \(a.rawValue) n=\(n) at=" + String(format: "%.3f", at)
        case .busy: return "BUSY"
        case .seqWait(let t): return "SEQ wait \(t)"
        case .seqCancel(let r): return "SEQ cancel reason=\(r)"
        case .seqUnknown(let t): return "SEQ unknown \(t)"
        }
    }
}

/// what one event gave: the decisions, and whether the key input took the event itself (a hold, a pair waiting, a
/// repeat dropped, a button while a window is up), so that it is not handed on. A tap's event is taken or not by what
/// performs it: own is the press's own tap (the key's or the button's action, after the waits the press ended), whose
/// result the connecting part gives back (03 15.5). released: a release's, the tap of the key or button let go (the
/// last fresh press of that key or button, whatever was pressed since; and whether it repeated: ⇧W ⇧S open on it,
/// 03 15.3). repeated: the OS's repeat that acted (its tap is a repeat's: another project's tab refuses it without a
/// sound, I2i). again (I6b): a fresh press ended a pair's wait as its short press, and the step is that tap only: the
/// caller does it and hands the same press again, looked at in the context the tap leaves (Tab's focus.next moves the
/// focus; the press is the new focus's, as when the short press came alone)
struct KeyStep {
    var outs: [KeyOut] = []; var taken = false; var own: KeyAction? = nil; var released: KeyInput.Tap? = nil; var repeated = false
    var again = false
    /// 12 12 (I9b): by the index in outs, a tap of a mouse's button's press (otherMouseDown): where it was pressed (the
    /// event's locationInWindow, the window's points), also for a pair's short press at its release. A tap a wait's
    /// end or the timer gives has none (the keys' way)
    var points: [Int: NSPoint] = [:]
    /// 03 15.11: the press was a sequence's key: the keys so far as the help's last line shows them ("gg"; "g …" while
    /// it waits)
    var seq: String? = nil
    /// a tap among outs: what waits ended as a pair's short press (endWaits gives no other tap)
    var endedPair: Bool { outs.contains { if case .tap = $0 { return true }; return false } }
}

/// The key input's pure part (I 3.5, 3.6). The window's one door hands it each key press and release, each press and
/// release of the mouse's buttons 3 to 8, the modifiers' changes and the window going away, with the context and the
/// time; it says what happens. Its times are the caller's (the uptime, or a scenario's clock): deadline is when
/// advance has something to do (nothing waits: nil)
struct KeyInput {
    enum Source: Hashable { case key(UInt16), button(Int), modifiers(KeyMods) }
    /// a key, a button or a modifier held: its action held, the tap of its pair, since when, begun or still waiting
    /// (a pair before pairTime, a modifier alone before modifiersTime). tapForgotten: a pair begun (LONG) whose tap was
    /// forgotten (forget; I11b): its release ends the action held and says no tap (KeyStep.released). at: a button's,
    /// where it was pressed (I9b)
    struct Held { let source: Source; let action: KeyAction; let tap: KeyAction?; let since: TimeInterval; var started: Bool; var tapForgotten = false; var at: NSPoint? = nil }
    /// fps's own repeat of a move held down: its key, action and context, the press's time, the count, the next time
    struct Rep { let code: UInt16; let action: KeyAction; let ctx: KeyContext; let since: TimeInterval; var n: Int; var next: TimeInterval }
    var map: KeyMap
    private(set) var held: [Held] = []
    private(set) var rep: Rep?
    /// a fresh press that was a tap, and whether it repeated at least once (fps's own repeat, or the OS's that acted)
    struct Tap { let source: Source; let action: KeyAction; var repeated = false }
    /// the taps not let go yet, by their key or button (each its last fresh press; another key pressed meanwhile does
    /// not take one away): a release says its own (KeyStep.released); going away forgets them all
    private var taps: [Source: Tap] = [:]
    /// the presses forgotten (forget; I2j: a key's or a button's) and not let go yet: their OS repeats and their
    /// releases do nothing. A button's press taken for nothing (I11e: while busy, while a window is up, a pair's wait
    /// dropped by advance) is kept here too until its release (holdsButton); a key's is not
    private var dropped: Set<Source> = []
    /// whether a key (by its place) is still down, asked at each repeat's turn: its release may not come (a menu took
    /// it; I2c). The session's own state, read in this file only; a scenario puts KeyFake's in (KeyFake.takeKeyState:
    /// it never reads the real keys)
    nonisolated(unsafe) fileprivate static var keyState: (UInt16) -> Bool = { CGEventSource.keyState(.combinedSessionState, key: CGKeyCode($0)) }
    /// I7 (03 15.10): whether a mouse's button N is still down, read only (no event is sent); a scenario puts KeyFake's in
    nonisolated(unsafe) fileprivate static var buttonState: (Int) -> Bool = { NSEvent.pressedMouseButtons & (1 << ($0 - 1)) != 0 }
    private var mods: KeyMods = []
    /// 03 15.11: the keys of a sequence pressed so far, the sequences that go on with them, and where they were pressed.
    /// It waits with no time limit, as vim's own two-key commands: after one, a second key pressed late would act alone
    /// (z, then a a moment later: the review approved). The next key, a mouse's press, the input focused, a window up and
    /// going away end it; what ends it does not go on to be another action's key, but a mouse's press
    struct Waiting { let keys: [Chord]; let left: [(KeyAction, KeySeq)]; let ctx: KeyContext; var moved = false }
    private(set) var waiting: Waiting?
    static let pairTime: TimeInterval = 0.25, modifiersTime: TimeInterval = 0.2
    /// times compared with this much room (the sums of a repeat's steps)
    private static let eps = 1e-6
    /// the two actions held that send on their release (I 3.4, P12): going away cancels them, it does not release them
    static let sends: Set<KeyAction> = [.chatTalk, .chatWheel]
    init(_ map: KeyMap) { self.map = map }

    /// one event of the window (keyDown, keyUp, otherMouseDown, otherMouseUp, flagsChanged; the others give nothing).
    /// busy: a send or a merge is being prepared and no window is up (a press waits)
    mutating func handle(_ e: NSEvent, _ ctx: KeyContext, busy: Bool = false, at t: TimeInterval) -> KeyStep {
        switch e.type {
        case .keyDown: return down(.key(e.keyCode), KeyEv(e), repeated: e.isARepeat, ctx, busy, t)
        case .keyUp: return up(.key(e.keyCode))
        case .otherMouseDown:
            // a button that is no action's key in this map is not the key input's (classic as before: handed on)
            let n = KeyMap.button(e)
            guard Chord.buttons.contains(n), map.binds(button: n) else { return KeyStep() }
            return down(.button(n), KeyEv(key: .button(n), mods: KeyMods(e.modifierFlags)), repeated: false, ctx, busy, t, at: e.locationInWindow)
        case .otherMouseUp: return up(.button(KeyMap.button(e)))
        case .flagsChanged: return KeyStep(outs: flags(KeyMods(e.modifierFlags), ctx, busy, t))
        default: return KeyStep()
        }
    }

    private mutating func down(_ src: Source, _ ev: KeyEv, repeated: Bool, _ ctx: KeyContext, _ busy: Bool, _ t: TimeInterval,
                               at: NSPoint? = nil) -> KeyStep {
        var s = KeyStep()
        // 03 15.11: while a sequence waits, the OS's repeat of any key does nothing (gg is g pressed twice)
        if repeated, waiting != nil { s.taken = true; return s }
        // busy: the press waits (BUSY); a fresh one first ends what waits and stops the repeat, as below (I2b)
        if busy {
            s.outs += endSequence("busy")
            if !repeated { endWaits(&s); if s.endedPair { s.again = true; return s }; rep = nil }
            // a button's press taken is kept until its release (I11e: holdsButton); a key's is not (its OS repeats go on)
            if case .button = src { dropped.insert(src) }
            s.outs.append(.busy); s.taken = true; return s
        }
        if repeated {
            // a press forgotten (the project changed; I2j): its OS repeats do nothing, with no sound
            if dropped.contains(src) { s.taken = true; return s }
            // the OS's repeat of a key held down: taken when that key is held or repeated here; the actions that repeat
            // act once each where the OS repeats (osRepeats; fps repeats the others itself); the others do nothing
            // (KeyResolve.dropped's rule)
            if held.contains(where: { $0.source == src }) || rep.map({ Source.key($0.code) == src }) == true { s.taken = true; return s }
            let p = map.press(ev, ctx)
            if p.hold != nil { s.taken = true }
            guard let a = p.tap else { return s }
            if KeyInput.osRepeats(map.preset, ev, ctx) && KeyMap.repeats(a) {
                s.outs = [.tap(a)]; s.own = a; s.repeated = true
                taps[src]?.repeated = true
            } else { s.taken = true }
            return s
        }
        // a fresh press: one still held is taken again and nothing is done (its release did not come); what waits ends
        // first (a pair as its short press, a modifier alone does not begin), and the repeat stops
        if held.contains(where: { $0.source == src }) { s.taken = true; return s }
        endWaits(&s)
        if s.endedPair { s.again = true; return s }       // I6b: the pair's short press first, the press after it (again)
        rep = nil
        taps[src] = nil
        dropped.remove(src)
        // 03 15.11: a mouse's button gives a waiting sequence up and acts (it is no key typed); a key is the sequence's
        if case .button = src { s.outs += endSequence("mouse") } else if next(src, ev, ctx, &s) { return s }
        // nothing on a button while a window is up (I 3.5); its press is kept until its release (I11e: holdsButton)
        if case .button = src {
            switch ctx { case .dialog, .overlay: dropped.insert(src); s.taken = true; return s; default: break }
        }
        let p = map.press(ev, ctx)
        switch (p.tap, p.hold) {
        case let (tap?, hold?):
            held.append(Held(source: src, action: hold, tap: tap, since: t, started: false, at: at)); s.taken = true
        case let (nil, hold?):
            held.append(Held(source: src, action: hold, tap: nil, since: t, started: true)); s.outs.append(.holdDown(hold, src)); s.taken = true
        case let (tap?, nil):
            s.outs.append(.tap(tap)); s.own = tap; taps[src] = Tap(source: src, action: tap)
            if let at { s.points[s.outs.count - 1] = at }
            // fps repeats it itself, but where the OS's repeat does (osRepeats)
            if !KeyInput.osRepeats(map.preset, ev, ctx), KeyMap.repeats(tap), case .key(let code) = src {
                rep = Rep(code: code, action: tap, ctx: ctx, since: t, n: 0, next: t + map.timing.delay)
            }
        default: break
        }
        return s
    }

    /// 03 15.11: a key's fresh press as a sequence's: the next key of the one waiting, else the first of one. True: the
    /// press was a sequence's and is taken (done, waiting on, or given up: nothing else is done on it). It is kept in
    /// dropped until its release, so that the OS's repeats of it do nothing
    private mutating func next(_ src: Source, _ ev: KeyEv, _ ctx: KeyContext, _ s: inout KeyStep) -> Bool {
        let was = waiting
        waiting = nil
        guard was != nil || map.begins(ev, ctx) != nil else { return false }
        dropped.insert(src)
        s.taken = true
        let n = was?.keys.count ?? 0
        let left = was.map { map.goesOn($0.left, at: n, ev) } ?? map.begins(ev, ctx) ?? []
        if let w = was {
            // 15.12: given up by its key (Esc; Ctrl-G in emacs, Ctrl-U in wordstar), but where keys.json wrote a sequence
            // that goes on with that key (Esc is in none)
            if left.isEmpty, map.gives(ev) { s.outs.append(.seqCancel("esc")); return true }
            // a page with other keys came in front meanwhile (the review, the board; a page that finished loading, a
            // project's), or another review: the key was meant for the one before, and given up before the press it would
            // act alone
            if w.moved || !KeyMap.sameKeys(w.ctx, ctx) { s.outs.append(.seqCancel("moved")); return true }
        }
        guard let key = left.first?.1.chords[n] else {
            var typed = Chord(key: ev.key, mods: ev.shown)
            if case .char(let c) = ev.key, !KeyInput.readable(c) { typed = Chord(key: .char("?"), mods: []) }     // F1
            let text = KeySeq.label((was?.keys ?? []) + [typed], map.preset)
            s.outs.append(.seqUnknown(text)); s.seq = text
            return true
        }
        let keys = (was?.keys ?? []) + [key], text = KeySeq.label(keys, map.preset)
        if let done = left.first(where: { $0.1.chords.count == n + 1 }) {
            s.outs.append(.tap(done.0)); s.own = done.0; s.seq = text
        } else {
            waiting = Waiting(keys: keys, left: left, ctx: ctx)
            s.outs.append(.seqWait(text)); s.seq = text + " …"
        }
        return true
    }
    /// 03 15.11: the page the sequence was begun on is gone, and the one in front has keys of its own: the next key is taken
    mutating func pageChanged() { waiting?.moved = true }
    /// 03 15.11: the sequence waiting given up, by something that is no key (the mouse, the focus, a window, going away)
    mutating func endSequence(_ reason: String) -> [KeyOut] {
        guard waiting != nil else { return [] }
        waiting = nil
        return [.seqCancel(reason)]
    }

    /// whether a press's repeat is the OS's (its isARepeat, once each for the actions that repeat), not fps's own: in
    /// classic and vim; with ⌘ (its release does not come while ⌘ is held; I2b); in the chat panel's input, as a text field's
    /// (its newline, undo and redo at the speed of any field; G's 6k, I2e)
    fileprivate static func osRepeats(_ p: KeyPreset, _ ev: KeyEv, _ ctx: KeyContext) -> Bool {
        if case .chat = ctx { return true }
        return p != .fps || ev.mods.contains(.cmd)
    }

    /// what waits ends, on another press: a pair as its short press (I9b: with no point, a button's too: the press that
    /// ended it is another's), a modifier alone is cancelled (otherKey); put first in s. A pair so ended is still down:
    /// it is a tap not let go yet from now (taps; I11b: holding, forget and its release see it)
    private mutating func endWaits(_ s: inout KeyStep) {
        for i in held.indices.reversed() where !held[i].started {
            let h = held.remove(at: i)
            if let tap = h.tap { s.outs.append(.tap(tap)); taps[h.source] = Tap(source: h.source, action: tap) }
            else { s.outs.append(.holdCancel(h.action, "otherKey", h.source)) }
        }
    }

    /// a release, matched by the key's place (a key that turned from t to T with ⇧ is the same key) or the button
    private mutating func up(_ src: Source) -> KeyStep {
        var s = KeyStep()
        if let r = rep, src == .key(r.code) { rep = nil }
        s.released = taps.removeValue(forKey: src)
        dropped.remove(src)
        guard let i = held.firstIndex(where: { $0.source == src }) else { return s }
        let h = held.remove(at: i)
        s.taken = true
        if h.started { s.outs.append(.holdUp(h.action, h.source)) } else if let tap = h.tap {
            s.outs.append(.tap(tap))
            if let p = h.at { s.points[s.outs.count - 1] = p }   // I9b: a button's short press: where it was pressed
        }
        // a pair's release says its tap, as a tap's does (short: its tap was done now; begun: LONG), unless forgotten
        // (I11b: ⇧W ⇧S's rules of I2i hold for a pair's press too)
        if let tap = h.tap, !h.tapForgotten { s.released = Tap(source: src, action: tap) }
        return s
    }

    /// the modifiers changed: a modifier alone pressed waits modifiersTime (I 3.6, P6); let go before, nothing; another
    /// modifier added before, otherKey; let go after, its action held ends. While busy it does not begin.
    /// ⌘ added (I2b): the keys' releases do not come while ⌘ is held (AppKit keeps their keyUp), so what a key began
    /// ends now, as on going away: the two that send are cancelled (otherKey), the others end; a key's pair waiting is
    /// dropped; the repeat stops. A button's and a modifier's go on (their releases come); ⌥ waiting is cancelled below
    private mutating func flags(_ m: KeyMods, _ ctx: KeyContext, _ busy: Bool, _ t: TimeInterval) -> [KeyOut] {
        var outs: [KeyOut] = []
        let was = mods
        mods = m
        if m.contains(.cmd) && !was.contains(.cmd) {
            let byKey = { (h: Held) -> Bool in if case .key = h.source { return true }; return false }
            for h in held where byKey(h) && h.started {
                outs.append(KeyInput.sends.contains(h.action) ? .holdCancel(h.action, "otherKey", h.source) : .holdUp(h.action, h.source))
            }
            held.removeAll(where: byKey)
            rep = nil
        }
        if let i = held.firstIndex(where: { if case .modifiers = $0.source { return true }; return false }), case .modifiers(let k) = held[i].source {
            let h = held[i]
            if !m.isSuperset(of: k) {
                held.remove(at: i)
                if h.started { outs.append(.holdUp(h.action, h.source)) }
            } else if !h.started && m != k {
                held.remove(at: i)
                outs.append(.holdCancel(h.action, "otherKey", h.source))
            }
            return outs
        }
        // nor while a sequence waits (15.11): the modifier is its next key's
        if !busy, waiting == nil, !was.isSuperset(of: m), let a = map.modifiersHold(m, ctx) {
            held.append(Held(source: .modifiers(m), action: a, tap: nil, since: t, started: false))
        }
        return outs
    }

    /// the window or the app went away, or the Mac sleeps (the releases may not come): each action held ends as let
    /// go, but the two that send are cancelled; a modifier alone still waiting is cancelled, a pair still waiting does
    /// nothing; the repeat stops
    mutating func away(_ reason: String) -> [KeyOut] {
        var outs = endSequence(reason)
        for h in held {
            if h.started { outs.append(KeyInput.sends.contains(h.action) ? .holdCancel(h.action, reason, h.source) : .holdUp(h.action, h.source)) }
            else if h.tap == nil { outs.append(.holdCancel(h.action, reason, h.source)) }
        }
        held = []
        rep = nil
        taps = [:]
        dropped = []
        mods = []
        return outs
    }

    /// the pointer moved over the board at t (I11, P6): the modifier alone of the action `only` still waiting (pressed
    /// at t or before) begins now, without waiting for modifiersTime, by the rule of advance (on the page and not busy;
    /// else it keeps waiting and advance decides at its time). Nothing else changes: another action's modifier alone
    /// (it begins at its time; I11b), a pair waiting, the repeat and what has begun go on
    mutating func pointerMoved(at t: TimeInterval, _ ctx: KeyContext, only a: KeyAction, busy: Bool = false) -> [KeyOut] {
        guard case .page = ctx, !busy else { return [] }
        var outs: [KeyOut] = []
        for i in held.indices where !held[i].started && held[i].tap == nil && held[i].action == a && held[i].since <= t + KeyInput.eps {
            guard case .modifiers = held[i].source else { continue }
            held[i].started = true
            outs.append(.holdDown(held[i].action, held[i].source))
        }
        return outs
    }

    /// the project changed (I2j): the taps of these actions not let go yet are forgotten and their repeat (fps's own)
    /// stops; until let go, their OS repeats do nothing and their releases say nothing. The other presses go on.
    /// A pair whose tap is one of them (I11b): still waiting, its press is dropped whole (its release says nothing, its
    /// LONG never comes: begun before the switch, it does nothing after it); begun (LONG), its action held goes on, its
    /// release ends it and says no tap
    mutating func forget(_ actions: Set<KeyAction>) {
        for (src, t) in taps where actions.contains(t.action) { taps[src] = nil; dropped.insert(src) }
        if let r = rep, actions.contains(r.action) { rep = nil }
        for i in held.indices.reversed() {
            guard let tap = held[i].tap, actions.contains(tap) else { continue }
            if held[i].started { held[i].tapForgotten = true } else { dropped.insert(held.remove(at: i).source) }
        }
    }

    /// I7 (03 15.10, 5): whether a source is still down by the session's state (a release that did not come: a small
    /// menu of another app took it). A modifier alone is not read (its release comes as flagsChanged): nil
    static func stillDown(_ src: Source) -> Bool? {
        switch src {
        case .key(let c): return keyState(c)
        case .button(let n): return buttonState(n)
        case .modifiers: return nil
        }
    }
    /// I7: the source's press let go here (its release did not come): its action held is cancelled with reason lost,
    /// and its button is no longer held (holdsButton), so that its next press begins again
    mutating func lost(_ src: Source) -> [KeyOut] {
        var outs: [KeyOut] = []
        for h in held where h.source == src && h.started { outs.append(.holdCancel(h.action, "lost", h.source)) }
        held.removeAll { $0.source == src }
        taps[src] = nil
        dropped.remove(src)
        if let r = rep, src == .key(r.code) { rep = nil }
        return outs
    }

    /// whether a tap of these actions is held now: its key still down (the session's key state, asked as the repeat
    /// asks it: a release that did not come is not held; a scenario's KeyFake) or its button not let go (I2i: ⇧W ⇧S
    /// open nothing while held). A pair's press of one of them counts too, waiting or begun, until its tap is
    /// forgotten (I11b)
    func holding(_ actions: Set<KeyAction>) -> Bool {
        func down(_ src: Source) -> Bool {
            if case .key(let c) = src { return KeyInput.keyState(c) }
            return true
        }
        return taps.values.contains { actions.contains($0.action) && down($0.source) }
            || held.contains { h in h.tap.map { actions.contains($0) } == true && !h.tapForgotten && down(h.source) }
    }

    /// whether the key input has a mouse's button's press not let go yet (AppKit never saw it, so no view takes the
    /// drags while it is held; the window hands them to the board: dragsToBoard, 03 15.5): an action held or a pair on
    /// it, a tap (I11b: file.next on a button, ⌥ held meanwhile), or a press forgotten (I11b) or taken for nothing
    /// (I11e: while busy, while a window is up, a pair's wait dropped by advance), kept in dropped until its release.
    /// These three ways put a button's press only: a key's press taken so is not put in dropped, so that its OS repeats
    /// go on as before (forget puts a key's and a button's, as before)
    var holdsButton: Bool {
        func button(_ src: Source) -> Bool { if case .button = src { return true }; return false }
        return held.contains { button($0.source) } || taps.keys.contains(where: button) || dropped.contains(where: button)
    }

    /// when advance has something to do: a pair's or a modifier's wait ends, the repeat's next one
    var deadline: TimeInterval? {
        let waits = held.filter { !$0.started }.map { $0.since + ($0.tap != nil ? KeyInput.pairTime : KeyInput.modifiersTime) }
        return (waits + (rep.map { [$0.next] } ?? [])).min()
    }

    /// the time is t: the waits that ended begin their actions held (a pair's as LONG), on the page and not busy (else
    /// they are dropped: a list or the dialog came up, or a send is being prepared; I2b); the repeat gives its next one
    /// if its context (repCtx, else ctx: the canvas's while the canvas repeats, I2c) is still the press's
    /// (KeyContext.sameRoom), not busy and its key still down (keyState), else it stops. One repeat at most: after a
    /// stall it goes on from t, it does not catch up
    mutating func advance(to t: TimeInterval, _ ctx: KeyContext, rep repCtx: KeyContext? = nil, busy: Bool = false) -> [KeyOut] {
        var outs: [KeyOut] = [], keep: [Held] = []
        var onPage = false
        if case .page = ctx { onPage = true }
        for var h in held {
            if !h.started && t >= h.since + (h.tap != nil ? KeyInput.pairTime : KeyInput.modifiersTime) - KeyInput.eps {
                // dropped: a button's press is kept until its release (I11e: holdsButton); a key's is not
                guard onPage && !busy else { if case .button = h.source { dropped.insert(h.source) }; continue }
                h.started = true
                outs.append(h.tap != nil ? .long(h.action, h.source) : .holdDown(h.action, h.source))
            }
            keep.append(h)
        }
        held = keep
        guard var r = rep, t >= r.next - KeyInput.eps else { return outs }
        if busy || !(repCtx ?? ctx).sameRoom(r.ctx) || !KeyInput.keyState(r.code) { rep = nil; return outs }
        r.n += 1
        let at = r.next - r.since
        outs.append(.tick(r.action, r.n, at))
        taps[.key(r.code)]?.repeated = true
        let step = at >= map.timing.fastAfter - KeyInput.eps ? 1 / map.timing.fastRate : 1 / map.timing.rate
        r.next += step
        if r.next < t - KeyInput.eps { r.next = t + step }
        rep = r
        return outs
    }
}

extension KeyInput {
    /// what a button's press taps in ctx, read as handle reads it (nil: not a press of a button 3 to 8 this map has):
    /// the window's entry asks it before the key input (I2j: a button that steps the list goes on with a run)
    static func buttonTap(_ e: NSEvent, _ map: KeyMap, _ ctx: KeyContext) -> KeyAction? {
        guard e.type == .otherMouseDown else { return nil }
        let n = KeyMap.button(e)
        guard Chord.buttons.contains(n), map.binds(button: n) else { return nil }
        return map.press(KeyEv(key: .button(n), mods: KeyMods(e.modifierFlags)), ctx).tap
    }

    /// the help's last line (03 15.5; I2 9): a key or a mouse's button 3 to 8 pressed, as the help writes it, and what
    /// it does in ctx (the page, also under the help); nil for anything else (a release, a modifier, another button).
    /// A character's own ⇧ is not written (?, not ⇧?); the layout's label puts ⇧ before a capital letter in fps
    static func noted(_ e: NSEvent, _ map: KeyMap, _ ctx: KeyContext) -> (label: String, action: KeyAction?)? {
        let ev: KeyEv
        var name: String?
        switch e.type {
        case .keyDown:
            ev = KeyEv(e)
            if case .char(let c) = ev.key { name = unnamed[e.keyCode] ?? (readable(c) ? nil : "キー番号 \(e.keyCode)") }
        case .otherMouseDown:
            let n = KeyMap.button(e)
            guard Chord.buttons.contains(n) else { return nil }
            ev = KeyEv(key: .button(n), mods: KeyMods(e.modifierFlags))
        default: return nil
        }
        var mods = ev.mods
        if case .char = ev.key, name == nil, mods.isDisjoint(with: [.cmd, .ctrl, .opt]) { mods.remove(.shift) }
        let p = map.press(ev, ctx)
        let label = name.map { Chord.prefix(mods) + $0 } ?? Chord(key: ev.key, mods: mods).label(map.preset)
        if e.type == .keyDown, map.begins(ev, ctx) != nil { return (label + " …", nil) }      // 15.11: it waits for the next
        return (label, p.tap ?? p.hold)
    }
    /// the keys with no character to show, by their place (I2c): F1 to F12, ⌦, 英数, かな; another key whose character
    /// cannot be shown is "キー番号 <n>"
    static let unnamed: [UInt16: String] = [122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
                                            101: "F9", 109: "F10", 103: "F11", 111: "F12", 117: "⌦", 102: "英数", 104: "かな"]
    /// a character the help can show: not empty, no control character, none of the private use area AppKit gives to
    /// the function keys (F1 is U+F704)
    static func readable(_ c: String) -> Bool {
        !c.isEmpty && !c.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7F || (0xF700...0xF8FF).contains($0.value) }
    }
}

/// a scenario's own events (I 3.6; 03 3.5.8): made here, handed to the key input or to the window, never posted
enum KeyFake {
    /// the keys the scenario's events hold down (a press adds its key, a release takes it away; lift without an
    /// event; a scene begins with none): the key input's keyState in a scenario, so that no test reads the real keys
    /// (I2c)
    nonisolated(unsafe) static var down: Set<UInt16> = []
    /// I7: the buttons the scenario's events hold (a press adds, a release or liftButton takes away)
    nonisolated(unsafe) static var buttons: Set<Int> = []
    static func isDown(_ code: UInt16) -> Bool { down.contains(code) }
    /// the scenario's keys in place of the session's, for the key input's repeat (Scenario.run, before any scene)
    static func takeKeyState() {
        KeyInput.keyState = isDown
        KeyInput.buttonState = { buttons.contains($0) }
    }
    /// the button let go with no event
    static func liftButton(_ n: Int) { buttons.remove(n) }
    /// " down=<codes>" when keys are down, else "": a scene's first line, written after down is emptied (I2d), so it
    /// shows only when the emptying is gone
    static var downText: String { down.isEmpty ? "" : " down=" + down.sorted().map(String.init).joined(separator: ",") }
    /// the key let go with no keyUp (a menu took it)
    static func lift(_ code: UInt16) { down.remove(code) }
    static func key(_ chars: String, code: UInt16, _ m: KeyMods = [], up: Bool = false, repeated: Bool = false, window: Int = 0) -> NSEvent? {
        if !repeated { if up { down.remove(code) } else { down.insert(code) } }
        return NSEvent.keyEvent(with: up ? .keyUp : .keyDown, location: .zero, modifierFlags: KeyGrid.flags(m.rawValue), timestamp: 0,
                         windowNumber: window, context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: repeated, keyCode: code)
    }
    /// the modifiers now held (the key code of the left ⌥ when ⌥ is among them, else of the left ⇧)
    static func mods(_ m: KeyMods, window: Int = 0) -> NSEvent? {
        return NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: KeyGrid.flags(m.rawValue), timestamp: 0, windowNumber: window,
                         context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: m.contains(.opt) ? 58 : 56)
    }
    /// the pointer entering or leaving a view at p (REC's moves: mouseEntered / mouseExited to the views under it)
    static func enterExit(_ type: NSEvent.EventType, at p: NSPoint, _ m: KeyMods = [], window: Int) -> NSEvent? {
        NSEvent.enterExitEvent(with: type, location: p, modifierFlags: KeyGrid.flags(m.rawValue), timestamp: 0,
                               windowNumber: window, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)
    }
    /// a left or right press, release, drag or move at p (the window's points) with the modifiers m (the scenario REC)
    static func mouse(_ type: NSEvent.EventType, at p: NSPoint, _ m: KeyMods = [], window: Int, count: Int = 1) -> NSEvent? {
        NSEvent.mouseEvent(with: type, location: p, modifierFlags: KeyGrid.flags(m.rawValue), timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: window, context: nil, eventNumber: 0, clickCount: count, pressure: 1)
    }
    /// the mouse's button N (mouseN) pressed or let go (or moved held: drag) at p, the place in the window's points (a
    /// CGEvent made, not posted: no other way gives an event its button's number)
    static func button(_ n: Int, _ m: KeyMods = [], up: Bool = false, drag: Bool = false, at p: NSPoint = .zero) -> NSEvent? {
        guard let top = NSScreen.screens.first?.frame.maxY,
              let cg = CGEvent(mouseEventSource: nil, mouseType: drag ? .otherMouseDragged : up ? .otherMouseUp : .otherMouseDown,
                               mouseCursorPosition: CGPoint(x: p.x, y: top - p.y), mouseButton: .center) else { return nil }
        cg.setIntegerValueField(.mouseEventButtonNumber, value: Int64(n - 1))
        if !drag { if up { buttons.remove(n) } else { buttons.insert(n) } }
        var f: CGEventFlags = []
        if m.contains(.cmd) { f.insert(.maskCommand) }
        if m.contains(.ctrl) { f.insert(.maskControl) }
        if m.contains(.opt) { f.insert(.maskAlternate) }
        if m.contains(.shift) { f.insert(.maskShift) }
        cg.flags = f
        return NSEvent(cgEvent: cg)
    }
}

// MARK: - texts with keys (03 3.5.5)

/// the keys inside texts: «id» or «id:kind» filled with the label of the action's key of that kind; a part whose key
/// is missing drops out
enum KeyText {
    /// the scenario only: «id» marks in place of the labels (T18's probe)
    nonisolated(unsafe) static var probe = false
    static func mark(_ a: KeyAction, _ kind: KeyKind) -> String { "«" + a.rawValue + (kind == .first ? "" : ":" + kind.rawValue) + "»" }
    static func k(_ a: KeyAction, _ kind: KeyKind = .first) -> String? {
        guard let l = keymap.labelOf(a, kind) else { return nil }
        return probe ? mark(a, kind) : l
    }
    /// every «id» and «id:kind» filled; nil when one of them has no key
    static func fill(_ t: String) -> String? {
        var out = "", rest = Substring(t)
        while let open = rest.firstIndex(of: "«") {
            out += rest[..<open]
            guard let close = rest[open...].firstIndex(of: "»") else { return nil }
            let body = rest[rest.index(after: open)..<close].split(separator: ":", maxSplits: 1).map(String.init)
            guard let a = KeyAction(rawValue: body[0]), let kind = body.count > 1 ? KeyKind(rawValue: body[1]) : .first,
                  let l = k(a, kind) else { return nil }
            out += l
            rest = rest[rest.index(after: close)...]
        }
        return out + rest
    }
    /// the parts that fill, joined by sep; nil when none does
    static func any(_ parts: [String], sep: String = " ") -> String? {
        let f = parts.compactMap { fill($0) }
        return f.isEmpty ? nil : f.joined(separator: sep)
    }
    /// the kind to show in a list with an input field (quick, find, pfind, goto; Chord.actsInField): the kind itself
    /// when its key acts in the field; for .first, else the first key of any kind that does (.field); for .named, else
    /// .field when the first key that acts there is a named key (the first named key that does: no other kind names
    /// it); else nil
    static func fieldKind(_ a: KeyAction, _ kind: KeyKind) -> KeyKind? {
        if let c = keymap.chordOf(a, kind), keymap.actsInField(a, c) { return kind }
        guard let f = keymap.chordOf(a, .field) else { return nil }
        switch kind {
        case .first: return .field
        case .named: return f.isKind(.named) ? .field : nil
        default: return nil
        }
    }
    /// k(a) in a list with an input field: the first key when it acts there («id»), else the first that does
    /// («id:field»), else nil
    static func kf(_ a: KeyAction) -> String? { fieldKind(a, .first).flatMap { k(a, $0) } }
    /// two keys side by side: no space between only when both are named keys of one character (the arrows, "↑↓"),
    /// else one space ("⇧↑ ⇧↓", "j k"); nil when one has no key. With field, each kind as fieldKind gives it (nil when
    /// one has none). The probe joins the marks by the same rule
    static func duo(_ a: KeyAction, _ ka: KeyKind, _ b: KeyAction, _ kb: KeyKind, field: Bool = false) -> String? {
        guard let fa = field ? fieldKind(a, ka) : ka, let fb = field ? fieldKind(b, kb) : kb,
              let ca = keymap.chordOf(a, fa), let cb = keymap.chordOf(b, fb) else { return nil }
        let tight = [ca, cb].allSatisfy { c in if case .named = c.key { return c.label(keymap.preset).count == 1 }; return false }
        let sep = tight ? "" : " "
        return probe ? mark(a, fa) + sep + mark(b, fb) : ca.label(keymap.preset) + sep + cb.label(keymap.preset)
    }
    /// "key word" parts (the key alone when the word is empty) without the parts whose key is nil
    static func list(_ parts: [(String?, String)], sep: String = " · ", open: String = "", close: String = "") -> String {
        let f = parts.compactMap { k, w in k.map { w.isEmpty ? $0 : $0 + " " + w } }
        return f.isEmpty ? "" : open + f.joined(separator: sep) + close
    }
    /// "R 一覧", or "一覧" without a key
    static func lead(_ keys: String?, _ text: String) -> String { keys.map { $0 + " " + text } ?? text }
    /// "（R）", or "" without a key
    static func paren(_ keys: String?) -> String { keys.map { "（" + $0 + "）" } ?? "" }
    /// 11 5k.5: the ⌃-click that does pointer.panel on the board: ⌃, then its first key's modifiers in Chord.label's
    /// order, then クリック ("⌃クリック", "⌃⌥クリック"); nil when that key is not a right click, or there is none. The
    /// probe writes it as it is (no kind of key names it)
    static func ctrlClick() -> String? {
        guard let c = keymap.chordOf(.pointerPanel, .first), c.key == .rightClick else { return nil }
        return "⌃" + Chord(key: .click, mods: c.mods).label(keymap.preset)
    }
    /// I5: session.slot1 … 10 or session.assign1 … 10 (make): when all ten are one prefix and their digit, "1〜9・0"
    /// (short: "⌥1〜⌥0", as the handoff's line writes the assignments; sequences: "Space 1〜9・0", "Ctrl-C ⌥1〜⌥0"), else the keys there by spaces; nil when none
    static func sessionKeys(_ make: (Int) -> KeyAction?, short: Bool = false) -> String? {
        let ls = (1...10).map { keymap.labelOf(make($0)!, .first) }
        let have = ls.compactMap { $0 }
        if have.isEmpty { return nil }
        if have.count == 10, let first = ls[0], let p = Optional(String(first.dropLast())),
           (1...10).allSatisfy({ ls[$0 - 1] == p + ($0 == 10 ? "0" : "\($0)") }) {
            if let sp = p.lastIndex(of: " ") {
                let m = p[p.index(after: sp)...]                    // the last key's modifier: "Ctrl-C ⌥1〜⌥0"
                return (probe ? mark(make(1)!, .first) : first) + (m.isEmpty ? "〜9・0" : "〜\(m)0")
            }
            if probe { func m(_ n: Int) -> String { mark(make(n)!, .first) }; return short ? m(1) + "〜" + m(10) : m(1) + "〜" + m(9) + "・" + m(10) }
            return short ? first + "〜" + ls[9]! : first + "〜" + ls[8]! + "・" + ls[9]!
        }
        return probe ? (1...10).compactMap { k(make($0)!, .first) }.joined(separator: " ") : have.joined(separator: " ")
    }
    /// chain.slot1 … 9: "1 – 9" when all nine follow one prefix, else the ones there by spaces
    static func slots(_ kind: KeyKind, _ sep: String) -> String? {
        let ls = (1...9).map { keymap.labelOf(KeyAction.slot($0)!, kind) }
        let have = ls.compactMap { $0 }
        if have.isEmpty { return nil }
        if have.count == 9, let first = ls[0], let p = Optional(String(first.dropLast())),
           (1...9).allSatisfy({ ls[$0 - 1] == p + "\($0)" }) {
            return probe ? mark(.chainSlot1, kind) + sep + mark(.chainSlot9, kind) : first + sep + ls[8]!
        }
        return probe ? (1...9).compactMap { k(KeyAction.slot($0)!, kind) }.joined(separator: " ") : have.joined(separator: " ")
    }
}

/// the texts with keys (03 3.5.5), built from the table: with the default keys, the same characters as before. The
/// scenario VKEYMAP writes each of them out (KEYTEXT) through these same members.
enum KeyHints {
    private typealias T = KeyText
    /// "↑↓ / j k": the named pair and the letter pair that are there; neither there, the first keys, down then up as
    /// the letters ("j k"). In fps the letters and the first keys are up then down, as W is above S ("↑↓ / w s"; 15.1)
    static var updown: String? {
        let p = [T.duo(.overlayUp, .named, .overlayDown, .named), letterPair(.overlayUp, .overlayDown)].compactMap { $0 }
        return p.isEmpty ? firstPair(.overlayUp, .overlayDown) : p.joined(separator: " / ")
    }
    /// two ways' letter keys, the second way first ("j k" for up and down), in fps the first way first ("w s"; 15.1;
    /// the help's 01 has left and right this way, "a d", 15.2), and in the other layouts but classic left and right too
    /// ("h l", 15.11). 15.12: in emacs and wordstar their Ctrl keys ("Ctrl-N Ctrl-P"), in wordstar the first way first
    /// (Ctrl-E is above Ctrl-X); nil when one has none
    private static func letterPair(_ first: KeyAction, _ second: KeyAction) -> String? {
        let p = keymap.preset, firstFirst = p == .fps || p == .wordstar || p != .classic && first == .cursorLeft
        let (a, b) = firstFirst ? (first, second) : (second, first)
        func pair(_ kind: KeyKind) -> String? { T.fill("«\(a.rawValue):\(kind.rawValue)» «\(b.rawValue):\(kind.rawValue)»") }
        return (p.ctrlMoves ? pair(.ctrl) : nil) ?? pair(.char)
    }
    /// up's and down's first keys in the same order as letterPair (field: as KeyText.fieldKind gives them)
    private static func firstPair(_ up: KeyAction, _ down: KeyAction, field: Bool = false) -> String? {
        keymap.preset == .fps ? T.duo(up, .first, down, .first, field: field) : T.duo(down, .first, up, .first, field: field)
    }
    /// "↑↓": the named pair, else the first keys down then up (in fps up then down); in a list with an input field
    /// (field) as KeyText.fieldKind gives them (the named pair when both act there, else the first keys that do, in
    /// that order), else nil
    static func arrows(field: Bool) -> String? {
        T.duo(.overlayUp, .named, .overlayDown, .named, field: field) ?? firstPair(.overlayUp, .overlayDown, field: field)
    }
    /// "} { 次・前" as one part when both keys are there; else the one there as "次" or "前" (a lone key would read as both)
    private static func nextPrev(_ n: String?, _ p: String?, sep: String = " ") -> [(String?, String)] {
        if let n, let p { return [(n + sep + p, "次・前")] }
        return [(n, "次"), (p, "前")]
    }

    // overlays
    static var switcher: String {
        T.list([(updown, "で選ぶ"), (T.k(.overlayPick), "で切り替え")] + nextPrev(T.k(.overlayNextProject), T.k(.overlayPrevProject))
               + [(T.k(.overlayClose), "閉じる")])
    }
    // quick, find, pfind and goto have an input field: pick and close as KeyText.kf gives them, the part left out when
    // pick has no key that acts there (close always has Esc)
    static var quick: String { T.list([(arrows(field: true), "選ぶ"), (T.kf(.overlayPick), "開く"), (T.kf(.overlayClose), "閉じる")]) }
    /// the letter keys of find.next and find.prev; neither there, their first keys (they act on the page after Enter
    /// has closed the field, so not held to it). No pick key that acts in the field: no next and previous either (the
    /// search cannot be made from the field, so there is nothing to go to)
    static var find: String {
        let pick = T.kf(.overlayPick)
        let c = [T.k(.findNext, .char), T.k(.findPrev, .char)]
        let np = pick == nil ? [nil, nil] : c.allSatisfy { $0 == nil } ? [T.k(.findNext), T.k(.findPrev)] : c
        // 15.12: the field's own keys that search down and up, when there are some (emacs)
        let ways = [(T.kf(.overlayFindNext), "で下へ探す"), (T.kf(.overlayFindPrev), "で上へ探す")]
        return T.list([(pick, "で探す")] + ways + nextPrev(np[0], np[1], sep: " / ") + [(T.kf(.overlayClose), "閉じる")])
    }
    static var pfind: String {
        let results = T.kf(.overlayPick).flatMap { p in arrows(field: true).map { "結果は \($0) と \(p)" } }
        return T.list([(T.kf(.overlayPick), "で探す"), (results, ""), (T.kf(.overlayClose), "閉じる")])
    }
    static var goto: String { T.list([(T.kf(.overlayPick), "で移動"), (T.kf(.overlayClose), "閉じる")]) }
    static var closeOnly: String { T.list([(T.k(.overlayClose), "閉じる")]) }
    /// the key list's in a window lower than its rows (03 15.12)
    static var helpScroll: String { T.list([(updown, "で送る"), (T.k(.overlayClose), "閉じる")]) }
    static var bindList: String {
        T.list([(arrows(field: false), "選ぶ"), (T.k(.overlayPick), "で開く"), (T.k(.overlayClose), "閉じる（いまは 1 件目を開いています）")])
    }
    static var vsession: String { T.list([(updown, "で選ぶ"), (T.k(.overlayPick), "で決める"), (T.k(.overlayClose), "でやめる")]) }
    /// I6 (03 15.8): the session list's: a part without its key left out; 離すと閉じる always (the list is up while
    /// session.board is held). Empty when session.board has no key (classic's defaults): the list does not open
    static var sessionBoard: String {
        guard T.k(.sessionBoard) != nil else { return "" }
        return sessionBoardKeys([("離すと閉じる", "")])
    }
    /// 15.11: the list session.list opened, up until it is closed
    static var sessionList: String { sessionBoardKeys([(T.k(.overlayClose), "閉じる")]) }
    private static func sessionBoardKeys(_ end: [(String?, String)]) -> String {
        T.list([(updown, "で選ぶ"), (T.sessionKeys(KeyAction.overlaySlot), "で跳ぶ"),
                (T.sessionKeys(KeyAction.overlayAssign, short: true), "で番号を付ける"), (T.k(.overlayPick), "で選ぶ")] + end)
    }

    /// 03 15.11: the status bar while a sequence waits: the keys so far, then each key that goes on with its action, in
    /// the table's order (the sessions' ten numbers as one, and the ten that give a number). A key that does not end a
    /// sequence has "…" after it
    static func waiting(_ w: KeyInput.Waiting) -> (keys: String, next: [(key: String, word: String)]) {
        let n = w.keys.count
        var next: [(key: String, word: String)] = [], tens: [String: [String]] = [:], more: [String: Int] = [:]
        for (a, q) in w.left.sorted(by: { (KeyMap.row[$0.0] ?? 0) < (KeyMap.row[$1.0] ?? 0) }) {
            var key = q.chords[n].label(keymap.preset)
            if q.chords.count > n + 1 {                     // a key that does not end one: once, with how many go on from it
                key += " …"
                more[key, default: 0] += 1
                if more[key] == 1 { next.append((key, actionWords[a] ?? a.rawValue)) }
                continue
            }
            let ten = a.sessionSlotNumber != nil ? "番号のセッション" : a.sessionAssignNumber != nil ? "送り先をその番号に" : nil
            if let ten {
                if tens[ten] == nil { next.append(("", ten)) }
                tens[ten, default: []].append(key); continue
            }
            let word = actionWords[a] ?? a.rawValue
            if let last = next.last, last.word == word { next[next.count - 1].key += " " + key } else { next.append((key, word)) }
        }
        for i in next.indices {
            if let m = more[next[i].key], m > 1 { next[i].word += " ほか \(m - 1) つ" }
            guard let ks = tens[next[i].word] else { continue }
            let m = ks[0].dropLast(), all = ks == (1...10).map { m + "\($0 % 10)" }       // m: "" or "⌥"
            next[i].key = !all ? ks.joined(separator: " ") : m.isEmpty ? "1〜9・0" : m + "1〜" + m + "0"
        }
        return (KeySeq.label(w.keys, keymap.preset) + " …", next)
    }
    /// the page's actions in a few words, for the status bar while a sequence waits (an action with none: its name in
    /// keys.json). Those vim gives a sequence all have one (KEYCHECK sequence-words)
    static let actionWords: [KeyAction: String] = [
        .reviewApprove: "承認", .reviewSendBack: "差し戻し・依頼", .reviewHold: "保留", .appQuit: "終了", .appHelp: "キー一覧",
        .projectSwitcher: "プロジェクト", .projectNext: "次のプロジェクト", .projectPrev: "前のプロジェクト",
        .appNext: "次のアプリ", .appPrev: "前のアプリ", .modeTree: "ツリー", .modeScreens: "画面", .modeChanges: "変更",
        .focusNext: "次の欄へ", .focusPrev: "前の欄へ", .cursorUp: "上へ", .cursorDown: "下へ", .cursorLeft: "左へ", .cursorRight: "右へ",
        .itemOpen: "開く", .itemFold: "開閉", .foldOpen: "開く", .foldClose: "閉じる", .attentionNext: "次に見る所へ",
        .pageTop: "先頭へ", .pageBottom: "末尾へ", .pageHalfDown: "半画面下へ", .pageHalfUp: "半画面上へ",
        .pageDown: "1 画面下へ", .pageUp: "1 画面上へ", .pageCancel: "検索・選択をやめる",
        .lineStart: "行頭へ", .lineEnd: "行末へ", .noiseToggle: "折りたたんだ雑音を見せる", .fileQuickOpen: "ファイルを開く",
        .jumpBinding: "バインディングへ", .jumpTest: "spec の行・テストへ", .historyBack: "戻る", .historyForward: "進む",
        .findOpen: "ファイル内検索", .findNext: "次の一致", .findPrev: "前の一致", .findForward: "下へ探す", .findBackward: "上へ探す", .findProject: "プロジェクト内検索", .gotoLine: "行へ",
        .changeNext: "次の変更", .changePrev: "前の変更", .editorOpen: "エディタで開く", .locationCopy: "path:line をコピー",
        .specToggleView: "表示 ↔ JSON", .diffToggleView: "まとめ ↔ 時系列", .peekOpen: "全文を覗く",
        .tabClose: "タブを閉じる", .tabCloseOrWindow: "タブを閉じる", .tabNext: "次のタブ", .tabPrev: "前のタブ", .tabReopen: "閉じたタブを開き直す",
        .tabList: "タブの一覧",
        .columnRail: "右の列", .columnNav: "左の一覧", .columnBoth: "両方の列", .screenNext: "次の画面", .screenPrev: "前の画面",
        .fileNext: "次のファイル", .filePrev: "前のファイル", .boardToggle: "構成図", .legendOpen: "凡例",
        .boardChangedOnly: "変更箇所のみ", .boardRelatedOnly: "関連する部品のみ", .tagNext: "次のタグ", .tagPrev: "前のタグ",
        .boardScrollStart: "横の左端", .boardScrollEnd: "横の右端", .boardMap: "全体図", .boardDeselect: "選択を外す",
        .chatToggle: "チャットの欄", .chatFocus: "チャットへ", .chatAddPlace: "場所をチャットに足す", .chatSendFromPage: "チャットを送る",
        .sessionPrevious: "直前", .sessionNextWaiting: "回答待ち", .sessionList: "セッション一覧", .sessionFollow: "追って開く",
        .feedToggle: "隅の通知"]

    // the chat panel (12 1.4, 1.5): a key taken off leaves the words without it (the words of 0.5 when chat.send has none)
    static var chatMark: String { T.fill("チャット «chat.toggle»") ?? ChatText.title }
    static var chatClose: String { T.fill("閉じる «chat.toggle»") ?? ChatText.close }
    static var chatEmpty: String { T.fill("まだ何も送っていない。右の欄に書いて «chat.send» で送る。よく使う文は押すとすぐ送る。") ?? ChatText.empty }
    static var chatHint: String {
        ChatText.placeholder + T.list([(T.k(.chatSend), "で送る"), (T.k(.chatNewline), "で改行")], sep: "・", open: "（", close: "）")
    }

    // the confirmation dialog (05 7.5)
    static func dialogPlain(pick: Bool) -> String {
        T.list([(T.k(.dialogPress), "で押す"), (T.k(.dialogCopy), "でコピー"), (T.k(.dialogCancel), "で閉じる")]
               + (pick ? [(T.k(.dialogPickTarget), "で送信先を選ぶ")] : []))
    }
    static func dialogPrimary(_ verb: String, cancel: String, pick: Bool) -> String {
        T.list([(T.any(["«dialog.prev:named»", "«dialog.next:named»"]) ?? T.any(["«dialog.prev»", "«dialog.next»"]), "で選ぶ"), (T.k(.dialogPress), "で押す"), (T.k(.dialogPrimary), verb),
                (T.k(.dialogCopy), "でコピー"), (T.k(.dialogCancel), cancel)] + (pick ? [(T.k(.dialogPickTarget), "で送信先を選ぶ")] : []))
    }
    /// 12 4.9: the link dialog (開く is pressed first; the check box has its own key)
    static var dialogLink: String {
        T.list([(T.k(.dialogPress), "で押す"), (T.k(.dialogToggleCheck), "で「次回から確かめずに開く」を切り替える"), (T.k(.dialogCancel), "でやめる")])
    }
    static var dialogClosed: String { T.fill("«dialog.cancel» で閉じる") ?? "" }
    static var sessionEnded: String {
        "送信先のセッションが終了している。" + (T.k(.dialogPickTarget).map { "\($0) で別のセッションを選ぶか、指示文をコピーして渡す" } ?? "指示文をコピーして渡す")
    }

    // the header, the first page, the status bar, the nav and the code column
    static var header: [(String, String)] {
        [(T.k(.projectSwitcher), "切替"), (T.k(.fileQuickOpen), "開く"), (T.k(.appHelp), "ヘルプ")].compactMap { k, w in k.map { ($0, w) } }
    }
    static var welcome: String {
        T.list([(T.k(.modeTree), "ツリー"), (T.k(.modeScreens), "画面"), (T.k(.modeChanges), "変更"), (T.k(.projectSwitcher), "プロジェクト"),
                (T.k(.fileQuickOpen), "ファイルを開く"), (T.k(.appHelp), "キー一覧")])
    }
    static var noTabs: String {
        let l = T.list([(T.k(.fileQuickOpen), "で開く"), (T.any(["«mode.tree»", "«mode.screens»", "«mode.changes»"]), "でナビ"), (T.k(.appHelp), "キー一覧")])
        return "タブはありません" + (l.isEmpty ? "" : " — " + l)
    }
    static func bind(_ rest: String) -> String? { T.k(.jumpBinding).map { "\($0) → \(rest)" } }
    static var statusPointer: String? { T.fill("  ·  «location.copy» で JSON ポインタ") }
    static var statusShown: String { T.fill("（«spec.toggleView» で JSON）") ?? "" }
    /// 12 14.2 (I12): the band while chat.wheel's cards are up (no key: an empty text)
    static var statusChatWheel: String { T.fill("向きを選んで «chat.wheel» を離すと送る · 動かさずに離すと送らない") ?? "" }
    /// 03 15.10 (I7): the band when the spoken text went to the input (the setting; no key: its first part only)
    static var statusTalkToInput: String { T.fill("入力欄に入れました · «chat.sendFromPage» で送る") ?? "入力欄に入れました" }
    /// 03 15.10 (I7): the help's note under chat.talk's row: its button while moving (its key held makes the moving key
    /// hard to press); "" when chat.talk has no button or no key, or the moving key is none
    static var helpTalkWhileMoving: String {
        guard let b = (keymap.chords[.chatTalk] ?? []).first(where: { if case .button = $0.key { return true }; return false }),
              let t = T.k(.chatTalk), let d = T.fill("«cursor.right:char»") else { return "" }
        return "動きながら話す時は、\(b.label(keymap.preset)) を使う（\(t) を押している間は \(d) が押しにくいため）"
    }
    static var statusRaw: String { "  ·  JSON" + (T.fill("（«spec.toggleView» で表示）") ?? "") }
    static var chainSection: String { T.slots(.first, "–").map { "  \($0) で開く" } ?? "" }
    static var chainPrev: String { T.slots(.first, "–").map { "  ·  \($0) で開く" } ?? "" }
    /// the chain's slot header (Nav): the slot's key, its number without one
    static func slotHead(_ n: Int) -> String { KeyAction.slot(n).flatMap { T.k($0) } ?? "\(n)" }
    /// the chain's "… ほか n" row: "（3 をくり返すと順に開く）", "" when the slot has no key
    static func slotMore(_ n: Int) -> String { KeyAction.slot(n).flatMap { T.fill("（«\($0.rawValue)» をくり返すと順に開く）") } ?? "" }
    static func generated(_ source: String) -> String { "生成ファイル — 元: \(source)" + (T.k(.chainSlot3).map { " (\($0) で開く)" } ?? "") }
    static var navEnterUp: String? { T.fill("   «item.open» で元の行を上に出す") }
    static var navEnterDiff: String? { T.fill("   «item.open» で差分") }
    /// the help's 04 (in fps 01) up and down: the named pair and the letter pair, else the first keys (down, up; in fps up, down
    /// as updown); nil when none
    static var cursorUpDown: String? {
        let ud = [T.duo(.cursorUp, .named, .cursorDown, .named), letterPair(.cursorUp, .cursorDown)].compactMap { $0 }
        return ud.isEmpty ? firstPair(.cursorUp, .cursorDown) : ud.joined(separator: " ")
    }
    /// the board with no part selected (11 5h.5): the help's 04 up and down keys only (← → select a part too, but the
    /// hint does not show them); nil (no hint) when there are none
    static var boardPick: String? { cursorUpDown.map { "\($0) → 部品を選ぶ" } }
    static var navView: String { T.fill("  «diff.toggleView» で切り替え") ?? "" }
    static var navEnterOnce: String? { T.fill("   «item.open» でその 1 回だけ") }

    // the spec page (SpecCanvas, SpecModel, SpecAttrs)
    static func specFold(open: Bool, more n: Int) -> String {
        open ? "▴ 折りたたむ" + T.paren(T.k(.itemFold)) : "▸ ほか \(n) 件" + (T.k(.itemFold).map { " — \($0) で開く" } ?? "")
    }
    static var specTransitionsNote: String { "条件ごとの行き先。" + (T.fill("行き先の画面は «jump.binding» で開く") ?? "") }
    /// the inspector's "  ·  Enter → file:line" ("JSON" without a place); "" without a key
    static func specInspector(_ at: String?) -> String { T.k(.itemOpen).map { "  ·  \($0) → " + (at ?? "JSON") } ?? "" }
    static var specMethodsKeys: String { T.fill("（見出しで «item.fold»）") ?? "" }
    static var specChip: String? { T.fill("«jump.binding» で開く") }
    static var specDrawn: String { T.fill("（«jump.binding» で開く）") ?? "" }
    static var specInclude: String { T.fill("«jump.binding» で開きます。") ?? "" }
    static var specBindingNote: String { T.fill("バインディングは «jump.binding» で VM へ") ?? "" }

    /// the key list's first line in fps (03 15.1), vim (15.11), emacs and wordstar (15.12): the layout, and how to take another; none in classic
    static var presetLine: [String] {
        switch keymap.preset {
        case .classic: return []
        case .fps: return ["キーの配置: fps（keys.json の preset で classic に戻せます）"]
        case .vim, .emacs, .wordstar:
            return ["キーの配置: \(keymap.preset.rawValue)（keys.json の preset で fps・classic に替えられます）"]
                + (keymap.preset.ctrlMayStay ? ["2 つ目のキーは、Ctrl を押したままでも効きます（レビューの判断・終了・エディタで開く を除く）"] : [])
        }
    }
    /// the lines above the key list's rows: the layout's line, then keys.json's problems (notice)
    static func helpHead() -> [String] { presetLine + notice() }

    /// keys.json's problems above the key list (03 3.5.6): "keys.json について", the first five, "ほか n 件"; [] without one
    static func notice() -> [String] {
        let p = keymap.problems
        if p.isEmpty { return [] }
        return ["keys.json について"] + p.prefix(5).map { "・" + $0.text } + (p.count > 5 ? ["ほか \(p.count - 5) 件"] : [])
    }

    /// the two rows of the key list that are marks, not keys (as they were)
    static let markRows: [(keys: String, desc: String)] = [
        ("AI  (AI)", "印: トランスクリプトで見た AI の編集 / AI のコミット（トレーラーに Claude）。印なしは不明"),
        ("● N  ……  (AI)", "フォルダ: 作業ツリーか AI の編集で変わったファイルの数 / 中に AI のコミットで変わったファイルがある"),
    ]

    /// the rows of the key list (`?`): the keys of the groups by two spaces ("—" for a group with no key; with drop, in
    /// the rows whose words are not split by "/" (03, 06, 10, 29), the group left out, "—" when none has a key), the
    /// words, and in brackets the other keys there are. In fps (03 15.2) the rows are in the order of I-fps-design 1,
    /// and a group with no key of its kind shows the action's first key (⌥E, ⇧⌘F, ⌘1–⌘9, ⌘Q), left out of the brackets
    static func helpRows() -> [(keys: String, desc: String)] {
        // own: a layout whose keys are not classic's letters and ⌘ keys (fps 15.2, vim 15.11, emacs and wordstar 15.12)
        let fps = keymap.preset == .fps, own = keymap.preset != .classic
        func row(_ groups: [String?], _ desc: String, alt: [String?] = [], tail: String = "", drop: Bool = false) -> (keys: String, desc: String) {
            let a = alt.compactMap { $0 }
            let have = groups.compactMap { $0 }
            let g = drop ? (have.isEmpty ? ["—"] : have) : groups.map { $0 ?? "—" }
            return (g.joined(separator: "  "), desc + (a.isEmpty ? "" : "（" + a.joined(separator: " ") + tail + "）"))
        }
        let k = T.k
        // a's key of kind; in fps and vim, with none of that kind, its first key (15.2)
        func kk(_ a: KeyAction, _ kind: KeyKind) -> String? { k(a, kind) ?? (own ? k(a, .first) : nil) }
        // a's key of kind in the brackets; nil in fps and vim when the column shows that key already (a has no letter key,
        // so the column has a's first key, and it is this one)
        func ka(_ a: KeyAction, _ kind: KeyKind) -> String? {
            own && keymap.labelOf(a, .char) == nil && keymap.labelOf(a, .first) == keymap.labelOf(a, kind) ? nil : k(a, kind)
        }
        // 09, 10: an action's letter key, else its first key when it has no ⌘ key (the brackets show that one); in fps
        // and vim its first key in any case (ka leaves it out of the brackets)
        // (15.12: in emacs and wordstar the first key always, which is the editor's own)
        func ck(_ a: KeyAction) -> String? {
            keymap.preset.ctrlMoves ? k(a, .first) : k(a, .char) ?? (own || k(a, .cmd) == nil ? k(a, .first) : nil)
        }
        let focus = k(.focusNext, .first) == nil && k(.focusPrev, .first) != nil
            ? row([k(.focusPrev, .first)], "右の列 → コード → ナビ")
            : row([T.any(["«focus.next»", "«focus.prev»"])], "ナビ → コード → 右の列", drop: true)
        // 29: each way's letter key, else its named key; a way with a letter key has its named key in brackets with
        // " も"; one way only reads "K  前の画面"
        let sNext = k(.screenNext, .char), sPrev = k(.screenPrev, .char)
        let screens = nextPrev(sNext ?? k(.screenNext, .named), sPrev ?? k(.screenPrev, .named), sep: "  ").first { $0.0 != nil }
        // 04's (in fps 01's) left and right: the named keys right then left (in fps and vim left then right), then the letter
        // keys in the same order (letterPair: in fps a d; classic's defaults have none); neither there, the first keys
        // in that order, as cursorUpDown (a letter key that is the first key is not shown twice; 15.2)
        let (l1, l2) = own ? ("left", "right") : ("right", "left")
        let sideKeys = [T.any(["«cursor.\(l1):named»", "«cursor.\(l2):named»"]), letterPair(.cursorLeft, .cursorRight)].compactMap { $0 }
        let sides = sideKeys.isEmpty ? [T.any(["«cursor.\(l1)»", "«cursor.\(l2)»"])].compactMap { $0 } : sideKeys
        // 06: the letter and ⌃ keys; in fps and vim with neither, the first key
        let quickNone = own && keymap.labelOf(.fileQuickOpen, .char) == nil && keymap.labelOf(.fileQuickOpen, .ctrl) == nil
        // 07 (in fps 12): the slots' letter keys; in fps and vim with none, their first keys (⌘1–⌘9), and in the brackets
        // only the ⌘ keys of the slots whose first key is another (all nine: ⌘1–⌘9; with the defaults none; 15.2)
        let slotsFirst = own && T.slots(.char, "–") == nil
        let slotsOther = (1...9).filter { keymap.labelOf(KeyAction.slot($0)!, .first) != keymap.labelOf(KeyAction.slot($0)!, .cmd) }
        let slotsAlt = !slotsFirst || slotsOther.count == 9 ? [T.slots(.cmd, "–")] : slotsOther.map { k(KeyAction.slot($0)!, .cmd) }
        let project = row([kk(.projectSwitcher, .char), k(.projectNext, .first), k(.projectPrev, .first)], "プロジェクト一覧 / 次 / 前",
                          alt: [ka(.projectSwitcher, .cmd)])
        // I4: the apps' row under the projects' when app.next or app.prev has a key (fps's defaults; classic's have
        // none, so classic's list is as it was): "⇧⌘S  ⇧⌘W  次・前のアプリ", one way only "次のアプリ"
        let appWays = nextPrev(k(.appNext, .first), k(.appPrev, .first), sep: "  ").first { $0.0 != nil }
        let apps = appWays.map { row([$0.0], $0.1 + "のアプリ") }
        let modes = row([k(.modeTree, .first), k(.modeScreens, .first), k(.modeChanges, .first)], "ツリー / 画面 / 変更")
        let move = row([cursorUpDown, k(.itemOpen, .first), sides.isEmpty ? nil : sides.joined(separator: " "), k(.itemFold, .first)],
                       "移動・開く・開閉")
        // 15.11, 15.12: the page's ends, its screens and its halves, the fold opened and closed, only when page.down, page.up,
        // page.halfDown, page.halfUp, fold.open or fold.close has a key (vim's, emacs's and wordstar's defaults; classic
        // and fps have none, so their lists stay as they were)
        let halves = [k(.pageHalfDown, .first), k(.pageHalfUp, .first)], screensful = [k(.pageDown, .first), k(.pageUp, .first)]
        let byHalf = halves.contains { $0 != nil }, byScreen = screensful.contains { $0 != nil }
        let ends = !byHalf && !byScreen ? nil
            : row([k(.pageTop, .first), k(.pageBottom, .first)] + (byScreen ? screensful : []) + (byHalf ? halves : []),
                  "先頭 / 末尾" + (byScreen ? " / 1 画面下 / 1 画面上" : "") + (byHalf ? " / 半画面下 / 半画面上" : ""))
        let folds = k(.foldOpen, .first) == nil && k(.foldClose, .first) == nil ? nil
            : row([k(.foldOpen, .first), k(.foldClose, .first)], "折りたたみを開く / 閉じる")
        // 11 5m: attention.next's row comes after the moving row, only when it has a key (classic's defaults have none,
        // so its list stays as it was)
        let attention = k(.attentionNext, .first).map { row([$0], "次に見る所へ（構成図は赤の部品、変更の一覧は新しい変更）") }
        let noise = row([k(.noiseToggle, .first)], "折りたたんだ雑音を見せる")
        let quick = row(quickNone ? [k(.fileQuickOpen, .first)] : [k(.fileQuickOpen, .char), k(.fileQuickOpen, .ctrl)], "ファイルを開く",
                        alt: [quickNone && keymap.labelOf(.fileQuickOpen, .first) == keymap.labelOf(.fileQuickOpen, .cmd) ? nil : k(.fileQuickOpen, .cmd)],
                        drop: true)
        let slots = row([T.slots(.char, " – ") ?? (slotsFirst ? T.slots(.first, "–") : nil)], "チェーンの枠（もう一度で枠の次）",
                        alt: slotsAlt)
        let binding = row([k(.jumpBinding, .first)], "バインディングへ", alt: [k(.pointerJump, .first)])
        let history = row([ck(.historyBack), ck(.historyForward)], "戻る / 進む", alt: [ka(.historyBack, .cmd), ka(.historyForward, .cmd)])
        let find = row([ck(.findOpen), ck(.findNext), ck(.findPrev)], "ファイル内検索",
                       alt: [ka(.findOpen, .cmd), ka(.findNext, .cmd), ka(.findPrev, .cmd)], drop: true)
        // 15.12: the find's window searching down or up, only when one has a key (emacs's defaults)
        let findWays = k(.findForward, .first) == nil && k(.findBackward, .first) == nil ? nil
            : row([k(.findForward, .first), k(.findBackward, .first)], "ファイル内を下へ / 上へ探す（窓の中でも。続けて押すと次の一致へ）")
        // 15.12: what gives up what is under way, only when it has a key before Esc (emacs's and wordstar's defaults), and on
        // the page the search just made or the board's selection, only when it has a key (the same two layouts')
        let cancel = keymap.chordOf(.inputCancel, .first)?.key == .named(.escape) ? nil
            : k(.inputCancel, .first).map { row([$0], "途中でやめる: 続けて押すキー・話して送る・よく使う文（Esc も）") }
        let pageCancel = k(.pageCancel, .first).map { row([$0], "検索した直後: 探し始めた場所へ戻る / 構成図: 選択を外す") }
        let findProject = row([kk(.findProject, .char)], "プロジェクト内検索", alt: [ka(.findProject, .cmd)])
        let gotoChange = row([kk(.gotoLine, .char), k(.changeNext, .first), k(.changePrev, .first)], "行へ / 次・前の変更", alt: [ka(.gotoLine, .cmd)])
        let editor = row([kk(.editorOpen, .char)], "エディタで開く", alt: [ka(.editorOpen, .cmd)])
        let copy = row([kk(.locationCopy, .char)], "path:line をコピー", alt: [ka(.locationCopy, .cmd)])
        let specPeek = row([k(.specToggleView, .first), k(.peekOpen, .first)], "spec: 表示 ↔ JSON / 長い行・項目の全文を覗く")
        let diff = row([k(.diffToggleView, .first)], "AI の差分: まとめ ↔ 時系列")
        let board = row([k(.boardToggle, .first), k(.legendOpen, .first)], "構成図を開く・閉じる / 凡例")
        let part = row([k(.itemOpen, .first), k(.jumpTest, .first)], "構成図: 部品の詳細 / 部品の詳細: spec の行・テストへ")
        let boardShow = row([k(.boardChangedOnly, .first), k(.boardRelatedOnly, .first), k(.tagNext, .first), k(.tagPrev, .first),
                             k(.boardScrollStart, .first), k(.boardScrollEnd, .first)],
                            "構成図: 変更箇所のみ表示 / 関連する部品のみ表示 / 次・前のタグ / 横の左端・右端")
        let deselect = row([k(.boardDeselect, .first)], "構成図: 選択を外す（図の何もない所のクリックでも）")
        // 21 (11 5k.5): one bracket for its ⌃-click and board.deselect's key to go back, each left out without a key
        let panelBack = [T.ctrlClick().map { $0 + "も" }, k(.boardDeselect, .first).map { $0 + " で戻る" }].compactMap { $0 }
        let panel = row([k(.pointerPanel, .first)], "構成図: 選択はそのままで、その部品の実装と検証を出す"
                        + T.paren(panelBack.isEmpty ? nil : panelBack.joined(separator: "。")))
        // 11 5n (I11): board.freeLook's row after the right click's, only when it has a key (classic's defaults have
        // none, so its list stays as it was)
        let freeLook = k(.boardFreeLook, .first).map { row([$0], "構成図: 押している間、ポインタの下の部品を右の欄に出す") }
        let review = row([k(.reviewApprove, .first), k(.reviewSendBack, .first), k(.reviewHold, .first)], "レビュー: 承認 / 差し戻し・依頼 / 保留（もう一度で外す）")
        let chatToggle = row([k(.chatToggle, .first)], "チャットの欄を開く・閉じる")
        var chatBox = row([k(.chatSend, .first), k(.chatNewline, .first), k(.chatLeave, .first)], "チャットの入力欄: 送る / 改行 / ページへ戻る")
        // I5: the input's send that goes back to the page and the page's send, when they have keys (classic's defaults
        // have none, so its line is as it was)
        if let l = k(.chatSendLeave, .first) { chatBox.desc += " · \(l) で送ってページへ" }
        if let f = k(.chatSendFromPage, .first) { chatBox.desc += " · \(f) でページから送る" }
        // I5 (I-fps-design 3.3): the sessions' numbers, one row, before the chat's rows, only when one of its keys is
        // there (classic's defaults have none); a part without its key is left out, and the first part there heads it
        let sessionParts: [(String?, String)] = [(T.sessionKeys(KeyAction.sessionSlot), "番号のセッションへ（もう一度ですぐ押すと入力欄へ）"),
                                                 (T.sessionKeys(KeyAction.sessionAssign, short: true), "で今の送り先をその番号に"),
                                                 (k(.sessionPrevious, .first), "直前"), (k(.sessionNextWaiting, .first), "次の回答待ち")]
        let sessionHave = sessionParts.compactMap { p in p.0.map { ($0, p.1) } }
        let sessions = sessionHave.first.map { h in
            // the handoff's line: "（…）· ⌥1〜⌥0 …": after a closing bracket no space before the dot
            row([h.0], sessionHave.dropFirst().reduce(h.1) { d, p in d + (d.hasSuffix("）") ? "· " : " · ") + "\(p.0) \(p.1)" })
        }
        // its note (3.3): the numbers with ⇧ are not read; the left hand's numbers for the sessions talked to most. None
        // in vim, emacs and wordstar, which have no ⇧WASD
        let sessionNote: (keys: String, desc: String)? = [.vim, .emacs, .wordstar].contains(keymap.preset) || T.sessionKeys(KeyAction.sessionSlot) == nil ? nil
            : ("", "⇧WASD で走っている途中は、⇧ を離してから数字を押す。よく話すセッションは、左手の届く 1〜4 に割り当てる")
        // I6 (03 15.8): session.board's row after the sessions' numbers and their note, only when it has a key
        // (classic's defaults have none), in chat.wheel's form
        let sessionBoard = k(.sessionBoard, .first).map { row([$0 + " を押し続ける"], "セッションの一覧") }
        // 15.11: session.list's and chat.focus's rows, only when they have a key (vim's defaults)
        let sessionList = k(.sessionList, .first).map { row([$0], "セッションの一覧（閉じるまで出したまま）") }
        let chatFocus = k(.chatFocus, .first).map { row([$0], "チャットの入力欄へ") }
        // 12 12 (I9): chat.addPlace's row after the chat's two, only when it has a key (classic's defaults have none).
        // I9b: its mouse's buttons after its first key, by one space ("⇧Y マウスのボタン 3"); the probe writes them as
        // they are (no kind of key names a button, as ctrlClick)
        let placeButtons = (keymap.chords[.chatAddPlace] ?? []).dropFirst().compactMap { c -> String? in
            if case .button = c.key { return c.label(keymap.preset) }; return nil
        }
        let chatPlace = k(.chatAddPlace, .first).map { row([([$0] + placeButtons).joined(separator: " ")], "選んでいる場所（ボタンではポインタの下の場所）をチャットの入力欄に足す") }
        // 03 15.7 (I13): session.follow's row after chat.addPlace's, only when it has a key (classic's defaults have none)
        let follow = k(.sessionFollow, .first).map { row([$0], "チャットの送り先のセッションが書き換えるファイルを追って開く（もう一度で止める）") }
        // 12 14 (I12): chat.wheel's row after chat.addPlace's (I9) and session.follow's (I13), only when it has a key
        // (classic's defaults have none)
        let chatWheel = k(.chatWheel, .first).map { row([$0 + " を押し続ける"], "よく使う文を向きで選び、離すと送る") }
        // 03 15.10 (I7): chat.talk's row after the sessions' (its first key and its buttons), and its note, only when it
        // has a key (classic's defaults have none)
        let talkButtons = (keymap.chords[.chatTalk] ?? []).dropFirst().compactMap { c -> String? in
            if case .button = c.key { return c.label(keymap.preset) }; return nil
        }
        let talk = k(.chatTalk, .first).map { row([([$0] + talkButtons).joined(separator: " ") + " を押している間"], "話して、離すと送る" + T.paren(k(.inputCancel, .first).map { $0 + " で取り消す" })) }
        let talkNote: (keys: String, desc: String)? = KeyHints.helpTalkWhileMoving.isEmpty ? nil : ("", KeyHints.helpTalkWhileMoving)
        // I10 (15.9 4): feed.toggle's row after chat.wheel's, only when it has a key (neither preset gives one)
        let feedRow = k(.feedToggle, .first).map { row([$0], "隅の通知を出す・隠す") }
        // 27 (in fps 03): the named pair and the letter keys left then right (a d; classic's defaults have none);
        // neither there, the first keys left then right (as the sides above)
        let acrossKeys = [T.duo(.cursorLeft, .named, .cursorRight, .named) ?? T.any(["«cursor.left:named»", "«cursor.right:named»"]),
                          own ? letterPair(.cursorLeft, .cursorRight) : T.fill("«cursor.left:char» «cursor.right:char»")].compactMap { $0 }
        let across = acrossKeys.isEmpty ? [T.any(["«cursor.left»", "«cursor.right»"])].compactMap { $0 } : acrossKeys
        let line = row([across.isEmpty ? nil : across.joined(separator: " "), k(.lineStart, .first), k(.lineEnd, .first)],
                       "横に 8 桁 / 行頭 / いまの行だけ行末まで")
        let columns = row([k(.columnRail, .first), k(.columnNav, .first), k(.columnBoth, .first)], "右の列 / 左の一覧 / 両方を出す・隠す")
        let screenRow = row([screens?.0], (screens?.1 ?? "次・前") + "の画面",
                            alt: [sNext.flatMap { _ in k(.screenNext, .named) }, sPrev.flatMap { _ in k(.screenPrev, .named) }],
                            tail: " も", drop: true)
        var zoom = row([k(.pointerZoom, .first), k(.boardZoomIn, .first), k(.boardZoomOut, .first), k(.boardZoomReset, .first)], "構成図: 拡大・縮小 / 元の縮尺",
                       alt: [k(.boardZoomFit, .first)], tail: " で全体")
        // 11 5l: board.map's key, only when it has one (classic's defaults have none, so its line stays as it was)
        if let m = k(.boardMap, .first) { zoom.desc += " · \(m) で全体図（もう一度で戻る）" }
        let last = row([k(.appHelp, .first), k(.tabClose, .first), kk(.appQuit, .char)], "キー一覧 / タブを閉じる / 終了",
                       alt: [k(.tabCloseOrWindow, .first), ka(.appQuit, .cmd)])
        // 15.3: the files' and the tabs' steps and the reopen, the first keys (as bound); one row, only when one of
        // them has a key (classic's defaults have none), after the screens' row
        let stepKeys = [T.any(["«file.prev»", "«file.next»"]), T.any(["«tab.prev»", "«tab.next»"]), k(.tabReopen, .first)]
        let steps = stepKeys.contains { $0 != nil } ? row(stepKeys, "前・次のファイル / 左・右のタブ / 閉じたタブを開き直す") : nil
        // 15.12: tab.list's row, only when it has a key (emacs's and wordstar's defaults)
        let tabList = k(.tabList, .first).map { row([$0], "開いているタブの一覧から選ぶ（開いてすぐ決めると直前のタブへ）") }
        let rows: [(keys: String, desc: String)?]
        if fps {
            // 15.2: moving, files, the apps and the projects, the sessions (their numbers, session.board's row when it has
            // a key (I6), chat.talk's row and its note when it has a key (I7), the chat's two rows, chat.addPlace's row when it has a key (I9), session.follow's when it has one
            // (I13), chat.wheel's row when it has a key (I12), feed.toggle's when it has one (I10), then the chain's slots
            // until the sessions' keys come), the left list and the columns, opening and looking, the board, the review, the app
            rows = [move, ends, folds, attention, line, screenRow, steps, tabList, project, apps, sessions, sessionNote, sessionBoard, sessionList, talk, talkNote, chatToggle, chatFocus, chatBox, chatPlace, follow, chatWheel, feedRow, slots, modes, focus, columns,
                    specPeek, editor, noise, diff, quick, binding, history, find, findWays, findProject, gotoChange, copy, board, part, boardShow,
                    deselect, panel, freeLook, zoom, review, cancel, pageCancel, markRows[0], markRows[1], last]
        } else {
            rows = [project, apps, modes, focus, move, ends, folds, attention, noise, quick, slots, binding, history, find, findWays, findProject, gotoChange, editor, copy,
                    specPeek, diff, board, part, boardShow, deselect, panel, freeLook, review, sessions, sessionNote, sessionBoard, sessionList, talk, talkNote, chatToggle, chatFocus, chatBox, chatPlace, follow, chatWheel, feedRow, markRows[0], markRows[1], line,
                    columns, screenRow, steps, tabList, zoom, cancel, pageCancel, last]
        }
        return rows.compactMap { $0 }
    }
}
