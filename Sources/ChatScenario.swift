import AppKit

// The chat's scenarios (design 12 8.5, 8.6): VCHATTEXT (nothing is sent) and VCHAT (a fake viz). The config's
// "<scenario>.steps" is a list of {"do": …} run in order; the lines of 8.2 go to stdout through say() only.
// The panel opens with toggleChat() and sends with its button's function; the step key sends a key through the window
// as a press does (12 5, T-KY), with the input's sources kept to the Roman ones and the paste from the config (5.3).

/// a number of a frame for the lines: whole points without ".0"
func chatN(_ x: CGFloat) -> String { x == x.rounded() ? String(Int(x)) : String(format: "%.1f", Double(x)) }
func chatRect(_ r: NSRect) -> String { [r.minX, r.minY, r.width, r.height].map(chatN).joined(separator: ",") }
func chatSha8(_ s: String) -> String { String(VStore.sha256Hex([UInt8](s.utf8)).prefix(8)) }

extension MainController {
    /// 12 8.2: CHATUI open=<0|1> h=<n> split=<x,y,w,h> chat=<x,y,w,h> focus=<nav|code|rail|chat> (the focus kept)
    func chatUILine() -> String {
        "CHATUI open=\(chatOpen ? 1 : 0) h=\(chatN(chat.frame.height)) split=\(chatRect(split.frame)) chat=\(chatRect(chat.frame)) focus=\(focus)"
    }
    func chatCtxLine(_ x: ChatContext) -> String {
        "CHAT ctx kind=\(x.kind) files=\(x.files.count) hidden=\(x.hidden) drop=\(x.drop) summary=\(jsonString(x.summary))"
    }
    func chatTextLine(_ t: String) -> String {
        "CHAT text chars=\(t.unicodeScalars.count) sha=\(chatSha8(t)) json=\(jsonString(t))"
    }
}

extension Scenario {
    /// 12 14.6 (T-WH): the view a scenario's click was handed to, by button (buttonNumber: 0 left, 1 right, 2 the
    /// button 3; I12i): it gets the release
    static var wheelPressed: [Int: NSView] = [:]
    /// the key input's clock in the steps holdKeys and hold (C25, I2f)
    nonisolated(unsafe) static var holdNow = 0.0
    /// the key input's own clock, kept while wheelClock puts the scenario's in its place (I12h)
    static var wheelRealClock: (() -> TimeInterval)?
    /// where wheelButton's last press on a card was (the window's points; I12k): its release, the cards gone, is there
    static var wheelCardPoint: NSPoint?

    /// 12 5.3: the keys made here go through the input's input source: Roman ones only, so that C, Space and the
    /// arrows are not handed to a Japanese input method; ⌘V puts in the config's text (<sc>.paste), no pasteboard is
    /// read (the chat scenarios and REC)
    func chatInputSetup(_ sc: String) {
        c.chat.input.inputContext?.allowedInputSourceLocales = [NSAllRomanInputSourcesLocaleIdentifier]
        c.chat.pasteText = cfg.str(sc + ".paste")
    }

    func chatSteps(_ done: @escaping () -> Void) {
        if name == "VCHAT" { applyTiming("VCHAT") }
        chatInputSetup(name)
        let steps = cfg.value(name + ".steps") as? [[String: Any]] ?? []
        func run(_ i: Int) {
            guard i < steps.count else { chatTestPasteboardRelease(); done(); return }    // J2i: the named pasteboard put away
            chatStep(steps[i]) { self.after(0.05) { run(i + 1) } }
        }
        run(0)
    }

    func chatStep(_ s: [String: Any], _ next: @escaping () -> Void) {
        func str(_ k: String) -> String { (s[k] as? String) ?? ((s[k] as? NSNumber)?.stringValue ?? "") }
        func int(_ k: String, _ d: Int = 0) -> Int { (s[k] as? NSNumber)?.intValue ?? Int(str(k)) ?? d }
        let ch = c.chat
        switch str("do") {
        case "ui": say(c.chatUILine()); next()
        case "open": if !c.chatOpen { c.toggleChat() }; next()
        case "close": if c.chatOpen { c.toggleChat() }; next()
        case "prefs":
            say("PREFS readAs=\(c.prefs.readAs) chatHeight=\(c.prefs.p.chatHeight.map { String(Int($0.rounded())) } ?? "-")"); next()
        case "pause":                                  // the runner looks at the files, then SIGUSR2
            guard handshake else { next(); return }
            pendingShot = next
            say("PAUSE \(str("name"))")
        case "drag": c.chatDrag(rootY: ch.frame.minY + CGFloat(int("by"))); next()      // the hook of T-UI-3
        case "dragEnd": c.chatDragEnd(); next()
        case "window": vResize(CGFloat(int("w", 900)), CGFloat(int("h", 532))); next()
        case "lists": chatLists(); next()
        case "screenView": c.setScreenView(str("view")); next()     // later-a-b: the screens' view (board, file) as g leaves it
        case "file":
            c.openFile(str("rel"), fileLine: int("from", 1))
            chatSelectLines(int("from", 1), int("to", int("from", 1)))
            c.chatRefresh(); next()
        case "rechoose":                               // T-CX-8: the selection changes, the chip is not made again
            ch.holdRefresh = true
            chatSelectLines(int("from", 1), int("to", int("from", 1)))
            ch.holdRefresh = false
            next()
        case "board": vOpenBoard(cfg.str("VERIFY." + ((s["which"] as? String) ?? "spec"))) { next() }     // which: large (C25)
        case "part": vSelect(str("name")); c.chatRefresh(); next()
        case "partPage": vOpenPart(str("name"), row: s["row"] as? String) { self.c.chatRefresh(); next() }
        case "specItem":
            specOpen(cfg.str("VERIFY.spec"), line: nil)
            vWait({ self.c.code.current?.visual != nil }) {
                let name = str("title")
                if let v = self.c.code.current?.visual,
                   let i = v.items.indices.first(where: { v.items[$0].title == name && v.items[$0].kind == "method" }) ?? v.items.indices.first(where: { v.items[$0].title == name }) {
                    self.c.code.spec.select(i)
                } else { say("CHAT no item \(name)") }
                self.c.chatRefresh(); next()
            }
        case "ctx": c.chatRefresh(); say(c.chatCtxLine(ch.shown)); next()
        case "notices":                                // 12 8.2: the context's notices (2.1), in their order
            say("CHAT notices json=[" + ch.shown.notices.map(jsonString).joined(separator: ",") + "]"); next()
        case "changeFile":                             // T-CX-9〜12: a file of a change, opened the way its review page opens it
            let t0 = Date()
            func go() {
                guard let p = c.current, p.changesAt != .distantPast,
                      let chg = p.changes.first(where: { ch in
                          guard ch.repo == str("repo") else { return false }
                          if str("kind") == "uncommitted" { return ch.kind == .uncommitted && (ch.dir as NSString).lastPathComponent == str("dirName") }
                          return ch.kind == .branch && ch.branch == str("branch")
                      }) else {
                    if Date().timeIntervalSince(t0) > 30 { say("VERIFY timeout change \(str("branch"))"); next(); return }
                    after(0.1, go); return
                }
                c.openReview(chg.id)
                vWait({ self.c.reviews[self.c.rkey(p.id, chg.id)] != nil }, {
                    if let r = self.c.reviews[self.c.rkey(p.id, chg.id)] { self.c.openChangeFile(r, str("rel"), line: int("line", 1)) }
                    self.c.chatRefresh(); next()
                }, limit: 30, step: 0.1)
            }
            go()
        case "boardChange":                            // T-CX-13: the board shown, opened again from a change (its d.vChange)
            let t0 = Date()
            func go() {
                guard let (_, _, vp) = vNow, let sc = vp.screen, let p = c.current, p.changesAt != .distantPast,
                      let chg = p.changes.first(where: { $0.kind == .branch && $0.branch == str("branch") }) else {
                    if Date().timeIntervalSince(t0) > 30 { say("VERIFY timeout change \(str("branch"))"); next(); return }
                    after(0.1, go); return
                }
                c.openBoard(app: sc.app, screen: sc.screen, change: chg)
                vWait({ (self.c.code.current?.vChange as? VChange)?.id == chg.id && self.c.code.current?.vThen.isEmpty == true && self.vLoaded() },
                      next, limit: 30, step: 0.1)
            }
            go()
        case "text": ch.input.setText(str("s")); ch.textChanged(); next()
        case "build":                                  // the text the send would carry: a canned line (1, 2, …) or the input's
            let n = int("canned"), t = ChatText.canned(ch.shown.canned)
            let body = n > 0 && t.indices.contains(n - 1) ? ChatText.cannedBody(t[n - 1]) : ch.input.string
            say(c.chatTextLine(chatMessage(body, ch.shown))); next()
        case "send": c.chatSend(); next()
        case "canned": c.chatSendCanned(int("n", 1) - 1); next()
        case "preview":
            if !ch.messageOpen { ch.toggleMessage() }
            say("CHAT preview json=\(jsonString(ch.messageBoxText))"); next()
        case "cannedTable":
            let groups: [(String, ChatCannedKind)] = [("method", .method), ("useCase", .useCase), ("api", .api), ("screen", .screen),
                                                       ("boardNone", .boardNone), ("specItem", .specItem), ("code", .code), ("none", .none)]
            say("CHAT canned json={" + groups.map { k, g in jsonString(k) + ":[" + ChatText.canned(g).map(jsonString).joined(separator: ",") + "]" }.joined(separator: ",")
                + ",\"tail\":" + jsonString(ChatText.cannedTail) + "}")
            next()
        case "input": say("CHAT input json=\(jsonString(ch.input.string))"); next()
        case "heads":                                  // the two columns' heads (1.3)
            say("CHAT head convo json=\(jsonString(ch.convoHead.stringValue))")
            say("CHAT head canned json=\(jsonString(ch.cannedHead.stringValue))"); next()
        case "layout":                                 // 1.3: the input column's frames (the panel's coordinates) and the canned scroll
            ch.layoutSubtreeIfNeeded()
            func f(_ v: NSView) -> String { v.isHidden || v.frame.height == 0 ? "-" : chatRect(v.frame) }
            let inDoc = ch.cannedButtons.allSatisfy { $0.superview === ch.cannedDoc && ch.cannedDoc.bounds.contains($0.frame) }
            say("CHAT layout h=\(chatN(ch.frame.height)) w=\(chatN(ch.frame.width)) label=\(f(ch.targetLabel)) popup=\(f(ch.targetPopup)) chip=\(f(ch.chip))"
                + " boxHead=\(f(ch.messageHead)) box=\(f(ch.messageScroll)) input=\(f(ch.inputScroll)) notice=\(f(ch.noticeField))"
                + " reason=\(f(ch.reasonField)) send=\(f(ch.sendButton)) line=\(chatN(ChatPanel.smallLine))"
                + " canned=\(ch.cannedButtons.count) cannedScroll=\(f(ch.cannedScroll)) inDoc=\(inDoc ? 1 : 0)"
                // help, cmd, copy and close: in the band's own coordinates (the band's frame is the panel's)
                + " band=\(f(ch.nsBand)) bandOnly=\(ch.bandOnly ? 1 : 0) help=\(f(ch.nsHelp)) cmd=\(f(ch.nsBox))"
                + " copy=\(f(ch.nsCopy)) close=\(f(ch.nsClose)) monoLine=\(chatN(ChatPanel.monoLine))"
                + " cmdKit=\(ch.nsText.textLayoutManager == nil ? 1 : 2) cmdMarginInk=\(ch.nsMarginInk) cmdLines=\(ch.nsLines)"
                + " cmdNext=\(ch.nsNextLine.next.map { chatN($0) } ?? "-") cmdClip=\(chatN(ch.nsNextLine.clip))"
                + " image=\(f(ch.imageButton)) images=\(f(ch.imageScroll)) imageLine=\(f(ch.imageLine))"     // J2
                + " json=\(jsonString(ch.noticeField.stringValue))")
            next()
        case "listKeep":                               // 1.1: a list that opens downward stays there when the window is resized
            let o = Overlay(kind: "bind", title: "list", withInput: false, hintText: "")
            o.setItems((0..<12).map { i in OverlayItem(title: NSAttributedString(string: "\(i)")) {} })
            c.present(o)
            o.frame = c.bottomListFrame(o, rows: 12)
            vResize(CGFloat(int("w", 1000)), CGFloat(int("h", 640)))
            say("CHAT list rows=12 top=\(chatN(o.frame.minY)) bottom=\(chatN(o.frame.maxY)) limit=\(chatN(c.split.frame.maxY - 16)) root=\(chatN(c.root.bounds.height)) kept=1")
            c.closeOverlay(); next()
        case "target": c.chatPickTarget(str("id")); next()
        case "newSession":                             // the list's last item, picked in the list (the target stays);
            // on to the next step once viz has answered (wait: "0": at once)
            guard let i = ch.targetPopup.menu?.items.firstIndex(where: { ($0.representedObject as? String) == ChatPanel.newSessionItem }) else {
                say("CHAT no newsession item"); next(); return
            }
            ch.targetPopup.selectItem(at: i)
            ch.targetPicked()
            if str("wait") == "0" { next() } else { vWait({ ch.nsState != "asking" }, next, limit: 60, step: 0.05) }
        case "nsWait":                                 // the answers come back so far (used or dropped) reach n
            let n = int("n", 1)
            vWait({ ch.nsAnswers >= n }, next, limit: 60, step: 0.05)
        case "nsShow":                                 // the band's state
            say("CHAT ns state=\(ch.nsState.isEmpty ? "-" : ch.nsState) band=\(ch.nsBand.isHidden ? 0 : 1) head=\(jsonString(ch.nsHead.stringValue))"
                + " boxTip=\(jsonString(ch.nsBox.toolTip ?? "")) tip=\(jsonString(ch.nsText.toolTip ?? ""))"); next()
        case "nsSet":                                  // T-NS-5: a command put in the band as an answer puts it (no viz): the box's measure
            ch.nsSeq += 1; ch.nsProjectName = "cv-actions/"; ch.nsMessage = ""
            ch.nsState = "shown"; ch.nsCommand = str("cmd"); ch.showBand(); next()
        case "legacy":                                 // T-NS-5: the scrollers of the setting "always" (a column of their own);
            ch.nsScroll.scrollerStyle = .legacy; next()  // the panel is not asked to lay out (the setting's notice does that)
        case "otherScrollers":                         // T-NS-5: the command box's scroll in the form it is not in now (the
            // setting changed: the machine's own setting may be either); the panel is not asked to lay out
            ch.nsScroll.scrollerStyle = ch.nsScroll.scrollerStyle == .legacy ? .overlay : .legacy
            say("CHAT scroller style=\(ch.nsScroll.scrollerStyle == .legacy ? "legacy" : "overlay")"); next()
        case "scrollerNote":                           // T-NS-5: the notice of the scrollers' setting, as AppKit posts it
            NotificationCenter.default.post(name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil); next()
        case "boxPress":                               // 3.3: a press on the box's 5 above and below: what is hit there, then
            // the press: a mouse-down made at the box's top margin, given to the view the window's hit test finds there
            // (the window of a scenario is not shown and hands out no press; as SpecApp's drag does)
            let b = ch.nsBox.frame
            func name(_ v: NSView?) -> String { v === ch.nsBox ? "box" : v === ch.nsText ? "text" : v == nil ? "none" : "other" }
            let hit = { (y: CGFloat) -> String in name(ch.nsBox.hitTest(NSPoint(x: b.minX + 20, y: y))) }    // the band's coordinates
            let wp = ch.nsBox.superview?.convert(NSPoint(x: b.minX + 20, y: b.minY + 2), to: nil) ?? .zero
            let pv = c.window.contentView?.superview?.hitTest(wp)
            say("CHAT boxpress top=\(hit(b.minY + 2)) bottom=\(hit(b.maxY - 2)) press=\(name(pv)) tip=\(jsonString(ch.nsBox.toolTip ?? ""))")
            // only the box is given the press (another view hit there is named in press= and the runner fails it; a
            // text view's mouse-down would wait for the mouse-up)
            if pv === ch.nsBox, let e = NSEvent.mouseEvent(with: .leftMouseDown, location: wp, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: c.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { pv?.mouseDown(with: e) }
            next()
        case "nsBox":                                  // C28: what the command box holds (hidden or not) and its selection
            let r = ch.nsText.selectedRange()
            say("CHAT ns box=\(jsonString(ch.nsText.string)) sel=\(r.location),\(r.length)"); next()
        case "focus":                                  // the first responder (after a layout): the input, the command box, the editor, ...
            ch.layoutSubtreeIfNeeded()
            let r = c.window.firstResponder
            say("CHAT focus first=\(r === ch.input ? "input" : r === ch.nsText ? "command" : r === ch.messageText ? "message" : r === c.code.text ? "editor" : r === c.nav.outline ? "nav" : r === c.window ? "window" : r == nil ? "none" : "other")"); next()
        case "before": say("CHAT before=\(c.chatBefore)"); next()     // (keys-c) the page's focus kept while the chat has it
        case "focusTo":                                // the focus put in the editor, the nav, the input, the command box or the message box (a click's result)
            if str("which") == "page" { c.setFocus(.code); next(); return }     // 6l: the code column (a board: its page)
            let v: NSView? = ["editor": c.code.text, "nav": c.nav.outline, "input": ch.input, "command": ch.nsText,
                              "message": ch.messageText, "rail": c.rail.nav.outline,                 // I6: the right column's list
                              "mine": ch.bubbles.last { $0.mine }?.view.subviews.first][str("which")] ?? nil     // J2g: one's own last bubble
            if let v { c.window.makeFirstResponder(v) } else { say("CHAT no focus \(str("which"))") }
            next()
        case "copy": ch.nsCopyPressed(); next()
        case "key":                                    // T-KY: a key through the window (MainWindow.sendEvent, as a press);
            // the line after it: the sends it made (0 or 1) and the input's text
            let flags: [String: NSEvent.ModifierFlags] = ["cmd": .command, "shift": .shift, "opt": .option, "ctrl": .control]
            let mods = ((s["mods"] as? [String]) ?? []).reduce(into: NSEvent.ModifierFlags()) { $0.insert(flags[$1] ?? []) }
            let before = ch.sends
            key(str("ch"), code: UInt16(int("code")), mods: mods, repeated: (s["repeat"] as? Bool) ?? false)
            // the end of the press's event: an event of the app's own through the queue, so that the application's
            // loop ends the event (the undo group of the input closes there, as after a key pressed)
            if let end = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
                                            windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) { NSApp.postEvent(end, atStart: false) }
            say("CHAT key \(str("name")) sent=\(ch.sends - before) text=\(jsonString(ch.input.string))")
            next()
        // 12 14 (T-WH): chat.wheel. A key pressed or let go, or the modifiers, as KeyFake makes them, through the
        // window (no event posted); the pointer's moves and a click as mouse events made here, through the window's
        // sendEvent (the real pointer not read nor moved); wheelAt puts where the pointer is at the press (the root's
        // centre plus dx, dy, or bottom points above the root's bottom); resign as the window's own call; wheelClock
        // runs the key input on the scenario's clock (at; tick: its timer comes); the line VWHEEL after each
        case "wheelEv":
            let flags: [String: KeyMods] = ["cmd": .cmd, "shift": .shift, "opt": .opt, "ctrl": .ctrl]
            let m = ((s["mods"] as? [String]) ?? []).reduce(into: KeyMods()) { $0.insert(flags[$1] ?? []) }
            let e: NSEvent?
            switch str("kind") {
            case "flags": e = KeyFake.mods(m, window: c.window.windowNumber)
            default: e = KeyFake.key(str("ch"), code: UInt16(int("code")), m, up: str("kind") == "up", window: c.window.windowNumber)
            }
            if let e { c.window.sendEvent(e) }
            wheelLine(str("name")); next()
        case "wheelAt":
            let r = c.root.bounds
            let y = s["bottom"] as? Double != nil ? r.maxY - CGFloat(s["bottom"] as? Double ?? 0) : r.midY + CGFloat(s["dy"] as? Double ?? 0)
            let p = c.root.convert(NSPoint(x: r.midX + CGFloat(s["dx"] as? Double ?? 0), y: y), to: nil)
            c.chatWheelPointerFake = { p }; next()
        case "wheelMove":                              // to dx, dy from where the cards began, or onto card n (1, 2, …):
            // its middle, or 6 points inside its right end (side "right")
            if let w = c.chatWheel {
                var p = NSPoint(x: w.start.x + CGFloat(s["dx"] as? Double ?? 0), y: w.start.y + CGFloat(s["dy"] as? Double ?? 0))
                if let n = s["card"] as? Int, w.rects.indices.contains(n - 1) {
                    let r = w.rects[n - 1]
                    p = NSPoint(x: str("side") == "right" ? r.maxX - 6 : r.midX, y: r.midY)
                }
                if let e = wheelMouse(.mouseMoved, at: c.root.convert(p, to: nil)) { c.window.sendEvent(e) }
            }
            wheelLine(str("name")); next()
        case "wheelClick":                             // a click through the window (button left or right; parts
            // down, up or both) on the chat panel's handle, the send button or card n's middle; then CHAT wheel <name>
            // passed (what the window handed on, clicksPassed's difference) downs ups (the handle's). A scenario's
            // window is not key (the app is not made active), and AppKit drops a click there: what the window hands on
            // goes to the view under the point, as AppKit does in a key window (the press's view gets the release, in a
            // later step too); what the window takes goes nowhere
            var p: NSPoint
            switch str("on") {
            case "send": let b = c.chat.sendButton; p = b.convert(NSPoint(x: b.bounds.midX, y: b.bounds.midY), to: nil)
            case "card":
                let rs = c.chatWheel?.rects ?? [], i = int("card") - 1
                let r = rs.indices.contains(i) ? rs[i] : .zero
                p = c.root.convert(NSPoint(x: r.midX, y: r.midY), to: nil)
            default: let h = c.chat.handle; p = h.convert(NSPoint(x: h.bounds.midX, y: h.bounds.midY), to: nil)
            }
            let right = str("button") == "right"
            let parts: [NSEvent.EventType] = (right ? [.rightMouseDown, .rightMouseUp] : [.leftMouseDown, .leftMouseUp])
                .enumerated().filter { str("parts") == "down" ? $0.offset == 0 : str("parts") == "up" ? $0.offset == 1 : true }.map(\.element)
            let before = c.window.clicksPassed
            for t in parts {
                guard let e = wheelMouse(t, at: p) else { continue }
                let n = c.window.clicksPassed
                c.window.sendEvent(e)
                guard c.window.clicksPassed > n, !c.window.isKeyWindow, let cv = c.window.contentView else { continue }
                switch t {
                case .leftMouseDown: Scenario.wheelPressed[0] = cv.hitTest(cv.superview?.convert(p, from: nil) ?? p); Scenario.wheelPressed[0]?.mouseDown(with: e)
                case .rightMouseDown: Scenario.wheelPressed[1] = cv.hitTest(cv.superview?.convert(p, from: nil) ?? p); Scenario.wheelPressed[1]?.rightMouseDown(with: e)
                case .leftMouseUp: Scenario.wheelPressed.removeValue(forKey: 0)?.mouseUp(with: e)
                default: Scenario.wheelPressed.removeValue(forKey: 1)?.rightMouseUp(with: e)
                }
            }
            say("CHAT wheel \(str("name")) passed=\(c.window.clicksPassed - before) downs=\(c.chat.handle.downs) ups=\(c.chat.handle.ups)")
            wheelLine(str("name")); next()
        case "stepManual": c.stepClock.manual = true; next()   // I12g: a run of ⇧W ⇧S opens only when stepAdvance says
        case "stepAdvance": c.stepClock.advance(s["s"] as? Double ?? 0); next()
        case "wheelPage":                              // I12g: CHAT wheel page <name> page=<the page's file> ctx=<the cards' files>
            say("CHAT wheel page \(str("name")) page=\(c.code.current?.rel ?? "-") ctx=\(c.chatWheel.map { $0.ctx.files.map(\.rel).joined(separator: ",") } ?? "-")"); next()
        case "wheelStrip":                             // I12g: the button 3 pressed and let go through the window over the
            // middle of tab n (0, 1, …; the strip's own press: it closes the tab); what the window hands on goes to the
            // view under the point, as wheelClick (the press's view gets the release, in a later step too; I12i: parts
            // down, up or both); then CHAT wheel strip <name> passed tabs (before->after)
            let strip = c.code.tabStrip, fr = strip.frames(), tabs0 = c.code.docs.count
            let i = s["tab"] as? Int ?? (c.code.docs.firstIndex { $0 !== c.code.current } ?? -1)     // none given: the first not in front
            let r = fr.indices.contains(i) ? fr[i].tab : .zero
            let p = strip.convert(NSPoint(x: r.midX, y: r.midY), to: nil)
            let before = c.window.clicksPassed
            for up in [false, true] where str("parts") == "" || str("parts") == (up ? "up" : "down") {
                guard let e = KeyFake.button(3, up: up, at: p) else { continue }
                let n = c.window.clicksPassed
                c.window.sendEvent(e)
                guard c.window.clicksPassed > n, !c.window.isKeyWindow, let cv = c.window.contentView else { continue }
                if up { Scenario.wheelPressed.removeValue(forKey: 2)?.otherMouseUp(with: e) }
                else { Scenario.wheelPressed[2] = cv.hitTest(cv.superview?.convert(p, from: nil) ?? p); Scenario.wheelPressed[2]?.otherMouseDown(with: e) }
            }
            say("CHAT wheel strip \(str("name")) passed=\(c.window.clicksPassed - before) tabs=\(tabs0)->\(c.code.docs.count)")
            wheelLine(str("name")); next()
        case "wheelButton":                            // I12i: the mouse's button n pressed (kind down) or let go (up) where
            // the pointer was put (wheelAt, wheelOver), or moved held (drag) to dx, dy from where the cards began, or on
            // card n's middle (card, the cards up; I12k), through the window (a button bound to chat.wheel, or another);
            // then CHAT wheel button <name> passed (the presses and releases the window handed on) places (chat.addPlace's
            // adds so far; I12k) pointer (kept: the board's canvas did not follow the pointer, as V2-42's; I12j)
            let kind = str("kind"), cv = c.code.spec.canvas, o = cv.pointer
            var p = c.chatWheelPointerFake?() ?? .zero
            if kind == "drag", let w = c.chatWheel {
                p = c.root.convert(NSPoint(x: w.start.x + CGFloat(s["dx"] as? Double ?? 0), y: w.start.y + CGFloat(s["dy"] as? Double ?? 0)), to: nil)
            }
            if let n = s["card"] as? Int {
                Scenario.wheelCardPoint = c.chatWheel.flatMap { $0.rects.indices.contains(n - 1) ? $0.rects[n - 1] : nil }
                    .map { c.root.convert(NSPoint(x: $0.midX, y: $0.midY), to: nil) } ?? Scenario.wheelCardPoint
                p = Scenario.wheelCardPoint ?? p                  // a release after the cards went: where its press was
            }
            let before = c.window.clicksPassed
            if let e = KeyFake.button(int("n"), up: kind == "up", drag: kind == "drag", at: p) { c.window.sendEvent(e) }
            say("CHAT wheel button \(str("name")) passed=\(c.window.clicksPassed - before) places=\(c.chatPlaces) pointer=\(cv.pointer == o ? "kept" : "moved")")
            wheelLine(str("name")); next()
        case "wheelAway": c.inputAway(str("why")); wheelLine(str("name")); next()   // the window going away (the reason)
        case "wheelOver":                              // the pointer put (as wheelAt) where a card of the press will
            // cover the middle of the send button (which send), the panel's handle (which handle) or the first tab not in
            // front (which tab, I12h): the first card that does, as ChatWheelLayout places it in the root; CHAT wheel
            // over card=<n>, or card=- when none can
            let bc: NSPoint
            if str("which") == "tab" {
                let strip = c.code.tabStrip, fr = strip.frames(), i = c.code.docs.firstIndex { $0 !== c.code.current } ?? -1
                let r = fr.indices.contains(i) ? fr[i].tab : .zero
                bc = c.root.convert(NSPoint(x: r.midX, y: r.midY), from: strip)
            } else {
                let b: NSView = str("which") == "handle" ? c.chat.handle : c.chat.sendButton
                bc = c.root.convert(NSPoint(x: b.bounds.midX, y: b.bounds.midY), from: b)
            }
            let widths = ChatText.canned(c.chat.shown.canned).map(ChatWheelLayout.width)
            let far = ChatWheelLayout.cards(center: .zero, widths: widths, in: NSRect(x: -1e5, y: -1e5, width: 2e5, height: 2e5))
            var found: Int?
            for (i, r) in far.enumerated() {
                let st = NSPoint(x: (bc.x - r.midX).rounded(), y: (bc.y - r.midY).rounded())
                if ChatWheelLayout.cards(center: st, widths: widths, in: c.root.bounds)[i].contains(bc) {
                    let p = c.root.convert(st, to: nil)
                    c.chatWheelPointerFake = { p }; found = i; break
                }
            }
            say("CHAT wheel over card=\(found.map { String($0 + 1) } ?? "-")"); next()
        case "wheelLine": wheelLine(str("name")); next()
        // I7 (12 18, T-TK): chat.talk's script (the text, the text so far, a failure, no last text, the level), a press,
        // a release or the modifiers through the window (a key, or the button n: KeyFake's, not posted), a key or a
        // button let go with no event (lift), the key input's clock and chat.talk's timer at a time, its line
        case "talkScript":
            c.talkState.script = TalkScript(text: str("text"), partial: str("partial"), fail: (s["fail"] as? Bool) ?? false,
                                            noFinal: (s["noFinal"] as? Bool) ?? false, level: (s["level"] as? Double) ?? 0.5,
                                            holdFinal: (s["holdFinal"] as? Bool) ?? false, openDelay: (s["openDelay"] as? Double) ?? 0,
                                            readyDelay: (s["readyDelay"] as? Double) ?? 0, noData: (s["noData"] as? Bool) ?? false,
                                            oldOS: (s["oldOS"] as? Bool) ?? false, dropAt: s["dropAt"] as? Double)
            c.talkState.scriptSet = (s["none"] as? Bool) != true
            next()
        case "talkFinal": (c.talkState.run?.listener as? TalkScriptListener)?.deliver(); talkLine(str("name")); next()
        case "talkAway": c.lastOuts = []; c.inputAway(str("why")); talkLine(str("name")); next()     // resign, deactivate, sleep, menu
        case "talkOverlay": c.openQuick(); talkLine(str("name")); next()       // a list opened (the quick open's)
        case "talkEv":
            c.lastOuts = []
            let flags: [String: KeyMods] = ["cmd": .cmd, "shift": .shift, "opt": .opt, "ctrl": .ctrl]
            let m = ((s["mods"] as? [String]) ?? []).reduce(into: KeyMods()) { $0.insert(flags[$1] ?? []) }
            var e: NSEvent?
            switch str("kind") {
            case "flags": e = KeyFake.mods(m, window: c.window.windowNumber)
            case "button", "buttonUp": e = KeyFake.button(int("button"), m, up: str("kind") == "buttonUp")
            case "lift": KeyFake.lift(UInt16(int("code")))
            case "liftButton": KeyFake.liftButton(int("button"))
            default: e = KeyFake.key(str("ch"), code: UInt16(int("code")), m, up: str("kind") == "up", window: c.window.windowNumber)
            }
            if let e { c.window.sendEvent(e) }
            talkLine(str("name")); next()
        case "talkClock":
            Scenario.holdNow = Double(str("at")) ?? 0
            c.inputClock = { Scenario.holdNow }
            c.lastOuts = []
            if (s["tick"] as? Bool) == true { c.inputTick(); c.talkTick() }
            talkLine(str("name")); next()
        case "talkLine": talkLine(str("name")); next()
        case "talkRead":                               // the press's read of viz came (12 18)
            vWait({ [self] in c.talkState.snap != nil || c.talkState.run == nil }, { [self] in talkLine(str("name")); next() }, limit: 5, step: 0.1)
        case "talkIdle": say(c.talkIdleLine()); next()
        case "talkMic": say("TALK mic opens=\(TalkScriptListener.opens)"); next()      // 改め 3-10
        case "talkBand":                               // later-b: the band against the spec page's right pane
            c.code.layoutSubtreeIfNeeded(); c.talkLayoutBand()
            let b = c.talkState.band, side = c.code.specOn.map { $0.sideW } ?? 0
            let room = c.code.bounds.width - side
            say("TALK bandbox \(str("name")) on=\(b.superview == nil ? 0 : 1) side=\(side > 0 ? 1 : 0) clear=\(b.frame.maxX <= room ? 1 : 0) full=\(b.frame.width < b.fitWidth ? 1 : 0)")
            next()
        case "talkTracking": c.talkState.tracking = str("on") == "1"; talkLine(str("name")); next()   // 改め 3-6
        case "markFront":                              // 改め 3-1: text being composed in the field in front (a list's)
            if let tv = c.window.firstResponder as? NSTextView {
                tv.setMarkedText(str("s"), selectedRange: NSRange(location: (str("s") as NSString).length, length: 0),
                                 replacementRange: NSRange(location: NSNotFound, length: 0))
            }
            say("CHAT frontMarked=\((c.window.firstResponder as? NSTextView)?.hasMarkedText() == true ? 1 : 0) overlay=\(c.overlay == nil ? 0 : 1)"); next()
        case "talkPerm":                               // 12 18 (13): the fake permissions' states and the answers an ask gets
            let f = c.talkState.fake ?? TalkFakePermissions()
            if let v = s["mic"] as? String { f.mic = v }
            if let v = s["speech"] as? String { f.speechState = v }
            if let v = s["micAnswer"] as? String { f.micAnswer = v }
            if let v = s["speechAnswer"] as? String { f.speechAnswer = v }
            c.talkState.fake = f
            c.talkState.perms = f
            say("TALK perm mic=\(f.mic) speech=\(f.speechState) asked=\(f.asked.joined(separator: ","))"); next()
        case "talkReal":                               // 12 18 (16): the real ones asked for in a scenario: none made
            let l = c.talkRealListener()
            let p = c.talkRealPermissions()
            say("TALK real listener=\(l == nil ? "nil" : "made") permissions=\(p == nil ? "nil" : "made")")
            next()
        case "talkUndo": ch.input.undoManager?.undo(); talkLine(str("name")); next()     // one ⌘Z in the input  // the VWHEEL line after a step of its own (part, partPage)
        case "wheelClock":                             // the key input's clock: the scenario's, at the time given; "real":
            // the session's again (I12h)
            if Scenario.wheelRealClock == nil { Scenario.wheelRealClock = c.inputClock }
            if str("at") == "real", let r = Scenario.wheelRealClock { c.inputClock = r; wheelLine(str("name")); next(); return }
            Scenario.holdNow = Double(str("at")) ?? 0
            c.inputClock = { Scenario.holdNow }
            if (s["tick"] as? Bool) == true { c.inputTick() }
            wheelLine(str("name")); next()
        case "wheelResign": c.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification)); wheelLine(str("name")); next()
        case "wheelCards":                             // the cards' texts and sides (left, top, right, bottom) from where the press began (y down)
            let w = c.chatWheel, v = c.chatWheelView
            let (x, y) = (w?.start.x ?? 0, w?.start.y ?? 0)
            let at = v.rects.map { r in "\(Int(r.minX - x)),\(Int(r.minY - y)),\(Int(r.maxX - x)),\(Int(r.maxY - y))" }
            say("VWHEEL cards " + zip(v.lines, at).map { "\(jsonString($0))@\($1)" }.joined(separator: " ")); next()
        case "keyState": state(str("tag")); next()     // T-KY: the page's KEY line (Scenario.state)
        case "mark":                                   // T-KY-3: text being composed in the input, as an input method puts it
            ch.input.setMarkedText(str("s"), selectedRange: NSRange(location: (str("s") as NSString).length, length: 0),
                                   replacementRange: NSRange(location: NSNotFound, length: 0))
            say("CHAT marked=\(ch.input.markedRange().length > 0 ? 1 : 0)"); next()
        case "unmark": ch.input.unmarkText(); say("CHAT marked=\(ch.input.markedRange().length > 0 ? 1 : 0)"); next()
        case "marked":                                 // I9c: the text being composed now (kept or not), the input's text
            let m = ch.input.markedRange()
            say("CHAT marked=\(m.length > 0 ? 1 : 0) range=\(m.length > 0 ? m.location : -1),\(m.length) text=\(jsonString(ch.input.string))"); next()
        case "overlay": c.openQuick(); next()          // T-KY-10: an overlay with a field opened while the focus is in the chat (the hook)
        case "confirm":                                // T-KY-10 (keys-b): a confirmation dialog with its cancel only (nothing to send
            // or copy); its Esc closes it as a dialog's cancel does (closeConfirm)
            let v = VConfirm(VConfirm.Model(verb: "chat", mode: "run", warn: [], bad: "", title: "確かめ", fields: [], lines: [],
                                            boxLabel: "", box: NSAttributedString(), footnote: "", primary: nil, copy: nil,
                                            cancel: "キャンセル", hint: "", canPick: false))
            let mc = c
            v.onCancel = { [weak mc] in mc?.closeConfirm() }
            c.presentConfirm(v); next()
        case "select":                                 // T-KY-9: a part of the first responder's text selected (a drag's result)
            if let t = c.window.firstResponder as? NSTextView {
                t.setSelectedRange(NSRange(location: int("loc"), length: min(int("len"), (t.string as NSString).length - int("loc"))))
            }
            next()
        case "nsClose": ch.nsClose.onPress?(); next()          // the band's 閉じる
        case "projectNow":                             // C30: the project on screen (a folder opened by its path: its path)
            say("CHAT project now=\(jsonString(c.current?.id ?? "-"))"); next()
        case "nsItem":                                 // the list's new-session item, as it is in the list
            ch.renderTargets()
            if let it = ch.targetPopup.menu?.items.first(where: { ($0.representedObject as? String) == ChatPanel.newSessionItem }) {
                say("CHAT nsitem enabled=\(it.isEnabled ? 1 : 0) text=\(jsonString(it.title))")
            } else { say("CHAT no newsession item") }
            next()
        case "menu":                                   // every item of the target list, one line each (12 8.7: a menu is not in a still)
            for (i, it) in (ch.targetPopup.menu?.items ?? []).enumerated() where !it.isSeparatorItem {
                let id = it.representedObject as? String
                let kind = id == ChatPanel.newSessionItem ? "new" : id != nil ? "session" : it.title == ChatText.targetNone ? "none" : "head"
                say("CHAT menu i=\(i) kind=\(kind) enabled=\(it.isEnabled ? 1 : 0) text=\(jsonString(it.title))")
            }
            next()
        case "refusal":                                // T-NS-1: the pure check, its two arguments named in the line
            say("CHAT refusal root=\(jsonString(str("root"))) home=\(jsonString(str("home"))) -> \(chatNewSessionRefusal(root: str("root"), home: str("home")) ?? "nil")"); next()
        case "home":                                   // C13: the home the viewer has; the runner answers with it
            say("CHAT home '\(NSHomeDirectory())'")
            guard handshake else { next(); return }
            pendingShot = next
            say("PAUSE home")
        case "targetNow": say("CHAT target now=\(ch.target ?? "-")"); next()
        case "popupNow":                               // the item the list shows as picked (C12: the target stays)
            say("CHAT target popup=\((ch.targetPopup.selectedItem?.representedObject as? String) ?? "-")"); next()
        case "buttons":                                // 1.3: the send button and the canned buttons that may be pressed
            say("CHAT buttons send=\(ch.sendButton.enabled ? 1 : 0) canned=\(ch.cannedButtons.filter { $0.enabled }.count)/\(ch.cannedButtons.count)"); next()
        case "targets":                                // a fresh snapshot first (12 3.2); fresh: false: as they are (I13w)
            func say_() {
                let rows = ch.targets.all.map { r in
                    "{\"id\":" + jsonString(r.session.id) + ",\"group\":" + jsonString(r.group) + ",\"project\":" + jsonString(r.project)
                        + ",\"enabled\":" + (r.enabled ? "true" : "false") + ",\"mark\":" + jsonString(r.mark) + "}"
                }
                say("CHAT targets json=[" + rows.joined(separator: ",") + "]")
                next()
            }
            if (s["fresh"] as? Bool) == false { say_() } else { c.chatFetchTargets { say_() } }
        case "bubbles":                                // 12 8.2: the conversation drawn: its bubbles, their notes and links
            ch.layoutSubtreeIfNeeded()
            say("CHAT bubbles target=\(ch.target ?? "-") n=\(ch.bubbles.count) renders=\(ch.convoRenders)")
            // the notes are read from the text drawn (its lines), not from the entry
            let known = [ChatText.replying, ChatText.replyCut, ChatText.replyTail, ChatText.replyNext, ChatText.replyNone,
                         ChatText.waiting(true), ChatText.waiting(false)]
            for b in ch.bubbles {
                let a = (b.view.subviews.first as? ChatBubbleText)?.attributedString() ?? NSAttributedString()
                var links = 0
                a.enumerateAttribute(.link, in: NSRange(location: 0, length: a.length)) { v, _, _ in if v != nil { links += 1 } }
                let notes = b.mine ? [] : a.string.components(separatedBy: CharacterSet(charactersIn: "\n\u{2028}\u{2029}")).filter { known.contains($0) }   // J1e: any break
                say("CHAT bubble id=\(b.id) mine=\(b.mine ? 1 : 0) links=\(links) notes=[" + notes.map(jsonString).joined(separator: ",") + "]")
            }
            next()
        case "lastMine":                               // 12 14 (T-WH): the text drawn in the last bubble of one's own
            let b = ch.bubbles.last { $0.mine }
            say("CHAT mine json=\(jsonString((b?.view.subviews.first as? ChatBubbleText)?.string ?? ""))"); next()
        case "md":                                     // 12 4.8 (J1): the last reply bubble's text, run by run (8.2)
            let b = ch.bubbles.last { !$0.mine }
            if let tv = b?.view.subviews.first as? ChatBubbleText { for l in chatMDLines(tv) { say(l) } } else { say("CHAT md none") }
            next()
        case "pressLink":                              // 12 4.9: the n-th link of the last reply bubble pressed (as AppKit's click)
            if let tv = ch.bubbles.last(where: { !$0.mine })?.view.subviews.first as? ChatBubbleText, let (u, at) = chatLinks(tv).dropFirst(int("n")).first {
                tv.clicked(onLink: u, at: at)              // the override AppKit calls on a click (J1b)
            } else { say("CHAT no link \(int("n"))") }
            next()
        case "linkMenu":                               // 12 4.10: the menu at the n-th link (n < 0: at the first character)
            // of the last reply bubble, or (mine: true. J2g) of one's own last bubble
            let mine = (s["mine"] as? Bool) ?? false
            guard let tv = ch.bubbles.last(where: { $0.mine == mine })?.view.subviews.first as? ChatBubbleText else { say("CHAT no bubble"); next(); return }
            let at = int("n") >= 0 ? (chatLinks(tv, all: true).dropFirst(int("n")).first?.1 ?? -1) : 0
            let m = ch.linkMenu(tv, at: at)
            chatMenuShown = m
            say("CHAT menu items=[" + m.items.map { jsonString($0.isSeparatorItem ? "-" : ($0.state == .on ? "✓" : "") + $0.title) }.joined(separator: ",") + "]")
            next()
        case "menuPick":                               // an item of the menu shown last, chosen
            if let it = chatMenuShown?.items.first(where: { $0.title == str("title") }), let a = it.representedObject as? ChatMenuAction { a.fire(nil) }
            else { say("CHAT no item \(str("title"))") }
            next()
        case "selectReply":                            // a part of the last reply bubble's text selected (a drag's result)
            let mine = (s["mine"] as? Bool) ?? false     // J2g: mine: true, of one's own last bubble
            if let tv = ch.bubbles.last(where: { $0.mine == mine })?.view.subviews.first as? ChatBubbleText {
                let n = (tv.string as NSString).length
                tv.setSelectedRange(NSRange(location: min(int("loc"), n), length: min(int("len"), max(0, n - int("loc")))))
            }
            next()
        case "selectRanges":                           // J2i: two or more parts of the last reply bubble's text (mine: true, of one's
            // own last bubble) selected at once (a ⌘drag's result); ranges: [[loc, len], …]
            let mine = (s["mine"] as? Bool) ?? false
            if let tv = ch.bubbles.last(where: { $0.mine == mine })?.view.subviews.first as? ChatBubbleText {
                let rs = (s["ranges"] as? [[Int]] ?? []).map { NSValue(range: NSRange(location: $0[0], length: $0[1])) }
                tv.setSelectedRanges(rs, affinity: .downstream, stillSelecting: false)
                say("CHAT ranges n=\(tv.selectedRanges.count)")
            } else { say("CHAT ranges none") }
            next()
        case "namedPasteboard":                        // 12 4.10: copies go to a pasteboard of this run's own (never the general one)
            chatTestPasteboardRelease()                // J2i: one at a time, put away at the steps' end
            chatTestPasteboard = NSPasteboard(name: NSPasteboard.Name("codeview-test-" + UUID().uuidString))
            next()
        case "dialog":                                 // the confirmation dialog shown (05 14.4's line)
            say(c.confirm?.dump() ?? "VDIALOG none"); next()
        case "mdTime":                                 // 12 4.8: one build of a 4,000-character reply (the last reply repeated), 21 times
            let base = ch.historyOrder.last?.reply ?? ""
            var t = base
            while !base.isEmpty, t.count < 4000 { t += "\n\n" + base }
            t = String(t.prefix(4000))
            var ms: [Double] = []
            for _ in 0..<21 {
                let t0 = DispatchTime.now().uptimeNanoseconds
                _ = ChatMarkdown.render(t)
                ms.append(Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6)
            }
            ms.sort()
            say(String(format: "CHAT mdtime chars=%d median=%.2f max=%.2f", t.count, ms[10], ms[20])); next()
        case "boxBold":                                // 12 4.9 (J1b): the bold part of the link dialog's box (the host), and where
            if let b = c.confirm?.model.box {
                var parts: [String] = []
                b.enumerateAttribute(.font, in: NSRange(location: 0, length: b.length)) { f, r, _ in
                    if (f as? NSFont) == Fonts.codeBold { parts.append("\(jsonString((b.string as NSString).substring(with: r)))@\(r.location)") }
                }
                say("CHAT box bold=[" + parts.joined(separator: ",") + "]")
            } else { say("CHAT box none") }
            next()
        case "clean":                                  // 12 4.6, 4.8 (J1b): the last reply bubble's text has nothing chatClean takes out
            let b = ch.bubbles.last { !$0.mine }
            if let tv = b?.view.subviews.first as? ChatBubbleText {
                let s = tv.string
                let gone = s.unicodeScalars.count - chatClean(s).unicodeScalars.count
                say("CHAT clean taken=\(gone) text=\(jsonString(s))")
            } else { say("CHAT clean none") }
            next()
        case "noteBreak":                              // J1c, J1e: the last break (LF, U+2028, U+2029) of the last reply bubble (before
                                                       // its note, when there is one), its own attributes
            let b = ch.bubbles.last { !$0.mine }
            if let tv = b?.view.subviews.first as? ChatBubbleText, let st = tv.textStorage {
                let ns = st.string as NSString
                var at = ns.length - 1
                while at >= 0, !(Unicode.Scalar(ns.character(at: at)).map(ChatMarkdown.isBreak) ?? false) { at -= 1 }
                if at >= 0 {
                    let a = st.attributes(at: at, effectiveRange: nil)
                    let has: (NSAttributedString.Key) -> Int = { a[$0] == nil ? 0 : 1 }
                    // J1f: after= what follows it: plain text (the note), a text block (a cell or a code box), or nothing
                    let after = at + 1 < ns.length ? (((st.attribute(.paragraphStyle, at: at + 1, effectiveRange: nil) as? NSParagraphStyle)?.textBlocks.isEmpty ?? true) ? "plain" : "block") : "-"
                    say("CHAT notebreak ch=\(String(format: "%04X", ns.character(at: at))) link=\(has(.link)) url=\(has(ChatMarkdown.urlKey)) tip=\(has(.toolTip)) kind=\(a[ChatMarkdown.kindKey] as? String ?? "-") after=\(after)")
                } else { say("CHAT notebreak none") }
            } else { say("CHAT notebreak none") }
            next()
        case "tips":                                   // 12 4.9 (1.5): every link's text shows its URL under the pointer
            let b = ch.bubbles.last { !$0.mine }
            if let tv = b?.view.subviews.first as? ChatBubbleText, let st = tv.textStorage {
                var n = 0, same = 0, other = 0
                st.enumerateAttribute(ChatMarkdown.urlKey, in: NSRange(location: 0, length: st.length)) { v, r, _ in
                    guard let u = v as? URL else { return }
                    n += 1
                    st.enumerateAttribute(.toolTip, in: r) { t, _, stop in
                        if (t as? String) == u.absoluteString { same += 1 } else { other += 1 }; stop.pointee = true
                    }
                }
                st.enumerateAttribute(.toolTip, in: NSRange(location: 0, length: st.length)) { t, r, _ in
                    if t != nil, st.attribute(ChatMarkdown.urlKey, at: r.location, effectiveRange: nil) == nil { other += 1 }
                }
                var loose = 0                          // J1b: link kinds left on text with no URL (the note's newline)
                st.enumerateAttribute(ChatMarkdown.kindKey, in: NSRange(location: 0, length: st.length)) { k, r, _ in
                    guard let k = k as? String, ["link", "nolink", "url"].contains(k) else { return }
                    for i in r.location..<(r.location + r.length) where st.attribute(ChatMarkdown.urlKey, at: i, effectiveRange: nil) == nil { loose += 1 }
                }
                say("CHAT tips runs=\(n) same=\(same) other=\(other) loose=\(loose)")
            } else { say("CHAT tips none") }
            next()
        case "mdBuilds":                               // 12 4.8: how many times the last entry's reply was built
            say("CHAT mdbuilds n=\(ch.historyOrder.last?.mdBuilds ?? -1)"); next()
        case "armed":                                  // the dialog's Enter guard (05 7.2) passed: a press now is taken
            let mc = c
            vWait({ mc.confirm.map { Date().timeIntervalSince($0.armedAt) >= VAct.enterGuardSec } ?? true }, next, limit: 20, step: 0.05)
        case "talkPref":                               // 12 18 (I7, 4): the app menu's item (toggle: chosen, as the menu does), as shown
            let it = talkToInputItem()
            if str("toggle") == "1", let d = it.target as? AppDelegate, let a = it.action { _ = d.perform(a, with: it) }
            _ = (it.target as? AppDelegate)?.validateMenuItem(it)
            say("PREFS chatTalkToInput=\(c.prefs.p.chatTalkToInput) item=\(jsonString(it.title)) state=\(it.state == .on ? "on" : "off") key=\(jsonString(it.keyEquivalent))")
            next()
        case "linkPref":                               // 12 4.9: prefs.json's chatLinksOpenWithoutAsking, as read and as kept
            say("PREFS chatLinksOpenWithoutAsking=\(c.prefs.p.chatLinksOpenWithoutAsking)"); next()
        case "lastReply":                              // the text drawn in the last reply bubble
            let b = ch.bubbles.last { !$0.mine }
            say("CHAT shown json=\(jsonString((b?.view.subviews.first as? ChatBubbleText)?.string ?? ""))"); next()
        case "waitReply":                              // C24: the last entry's reply holds the text (read while closed too)
            vWait({ ch.historyOrder.last?.reply.contains(str("s")) == true }, next, limit: 60, step: 0.1)
        case "watchToStop":                            // C19: the pure choice, the watches' stopAsked given as 1 and 0 in their order
            let asked = str("asked").map { $0 == "1" }
            say("CHAT watchToStop asked=\(str("asked")) -> \(ChatWatch.watchToStop(asked).map(String.init) ?? "nil")"); next()
        case "watches":                                // C19: the watches kept, and those asked to stop
            say("CHAT watches n=\(ch.watches.count) asked=\(ch.watches.filter { $0.1.stopAsked }.count)"); next()
        case "press":                                  // C26: a button pressed or let go over it (no event is made)
            if let b = chatButton(str("which")) { if str("phase") == "down" { b.pointerDown() } else { b.pointerUp(inside: true) } }
            else { say("CHAT no button \(str("which"))") }
            next()
        case "ax":                                     // C26: what VoiceOver reads of a button
            if let b = chatButton(str("which")) {
                say("CHAT ax which=\(str("which")) element=\(b.isAccessibilityElement() ? 1 : 0) role=\(b.accessibilityRole()?.rawValue ?? "-")"
                    + " enabled=\(b.isAccessibilityEnabled() ? 1 : 0) label=\(jsonString(b.accessibilityLabel() ?? ""))")
            } else { say("CHAT no button \(str("which"))") }
            next()
        case "axPress":                                // C26: VoiceOver's press
            if let b = chatButton(str("which")) { say("CHAT axpress which=\(str("which")) done=\(b.accessibilityPerformPress() ? 1 : 0)") }
            else { say("CHAT no button \(str("which"))") }
            next()
        case "project":                                // C25: another project, picked as the project list picks it
            guard let q = c.projects.first(where: { $0.id == str("id") }) else { say("CHAT no project \(str("id"))"); next(); return }
            // 6k: statusNow, the status bar right after selectProject returns (a project not read yet: before it is read),
            // said before the next step even when the completion runs at once (a project read already); railNow (I4d),
            // the rail's kinds at that moment, as railKinds says them
            var back = false, done = false
            c.selectProject(q) { if back { next() } else { done = true } }
            if !str("statusNow").isEmpty { say("CHAT statusNow '\(c.status.label.stringValue)'") }
            if !str("railNow").isEmpty { say("CHAT railNow kinds=\(railKinds())") }
            back = true
            if done { next() }
        case "activate":                               // C25: Enter on a verification page, called as the key calls it
            c.verifyActivate(); c.chatRefresh(); next()
        case "jump":                                   // C25: b on a verification page, as the key calls it (false: the
            let h = c.verifyJump(); c.chatRefresh()       // key goes on to the spec's jump)
            say("CHAT jump handled=\(h ? 1 : 0)"); next()
        case "testJump":                               // C25: T on a verification page, as the key calls it
            c.verifyTestJump(); c.chatRefresh(); next()
        case "back":                                   // C25: [ (back), as the key calls it; on once a board or a part's page on
            c.goBack(); c.chatRefresh(); vWait({ self.c.vPage == nil || self.vLoaded() }, next)   // screen is loaded (others: at once)
        case "fwd":                                    // C25: ] (forward), as the key calls it; the same
            c.goFwd(); c.chatRefresh(); vWait({ self.c.vPage == nil || self.vLoaded() }, next)
        case "pages":                                  // C25: the current project's pages to go back and forward to
            let pid = c.current?.id ?? ""
            say("CHAT pages back=\(c.backBy[pid]?.count ?? 0) fwd=\(c.fwdBy[pid]?.count ?? 0)"); next()
        case "group": vSelectGroup(); c.chatRefresh(); next()      // C25: a group of the board selected
        case "groupOpen":                              // C25: whether the board's group is open (not folded)
            if let (_, v, _) = vNow, let i = v.items.indices.first(where: { v.items[$0].kind == "vgroup" }) {
                say("CHAT group open=\(v.folded.contains(v.items[i].toggles) ? 0 : 1)")
            } else { say("CHAT group open=-") }
            next()
        case "call":                                   // C25: m, g or b, as the key calls it
            switch str("fn") {
            case "m": c.toggleSpecView()
            case "g": c.toggleBoard()
            case "b": c.bindingJump()
            default: say("CHAT no fn \(str("fn"))")
            }
            c.chatRefresh(); next()
        case "backFill":                               // C25: n pages put on the current project's back as a page opens
            let n = int("n")                           // (recordPage); the pages kept and the oldest
            let pid = c.current?.id
            for i in 0..<n { c.recordPage(PagePos(rel: "fill/\(i).txt", view: .file, line: 1, anchor: nil, projectId: pid)) }
            let kept = c.backBy[pid ?? ""] ?? []
            say("CHAT backfill kept=\(kept.count) oldest=\(jsonString(kept.first?.rel ?? "-"))"); next()
        case "editor":                                 // C25: what e would do (editorPlan only: no editor is started); the
            let plan: String                           // program and the paths by their last names
            switch c.editorPlan() {
            case .refused: plan = "refused"
            case .beep: plan = "beep"
            case .none: plan = "none"
            case .run(let exe, let args):
                plan = "run exe=\((exe as NSString).lastPathComponent) args=\(jsonString(args.map { $0.hasPrefix("/") ? ($0 as NSString).lastPathComponent : $0 }.joined(separator: " ")))"
            }
            say("CHAT editor plan=\(plan)"); next()
        case "specEnter":                              // C25: Enter on the spec page's selected item, as the key calls it
            c.code.spec.activate(); c.chatRefresh(); next()
        case "specLocal":                              // C25: to another item of the spec page (a link's jump), as a press calls it
            if let v = c.code.current?.visual, let it = v.items.first(where: { $0.line != v.selectedLine && $0.kind != "fold" }) {
                c.specGoLocal(it.line)
            } else { say("CHAT no local item") }
            c.chatRefresh(); next()
        case "foreign":                                // C25: the opens of another project's page refused so far (beeps)
            say("CHAT foreign refused=\(vForeignRefused)"); next()
        case "holdKeys":                               // C25 (I2f): the four reserved actions held taken as real with
            // their planned fps keys (KeyMap.apply's live, the scenario's map only: a keys.json cannot bind a reserved
            // one), and the key input on the scenario's clock (the step hold's at). preset "classic" (I2i): classic's
            // defaults instead (the OS repeats there), on the same clock
            let live: Set<KeyAction> = [.chatTalk, .sessionBoard, .boardFreeLook, .chatWheel]
            let planned: [String: Any] = ["chat.talk": ["t", "T", "mouse4"], "session.board": ["tab"], "board.freeLook": ["opt"], "chat.wheel": ["V"]]
            keymap = str("preset") == "classic" ? KeyMap.apply([:], .classic) : KeyMap.apply(planned, .fps, live: live)
            Scenario.holdNow = 0
            c.inputClock = { Scenario.holdNow }
            c.input = KeyInput(keymap); c.armInput()
            say("CHAT hold keys preset=\(keymap.preset.rawValue)"); next()
        case "hold":                                   // C25 (I2f): at the scenario's time at, a key pressed or let go
            // through the window (KeyFake: its own key state; repeated: the OS's repeat of a key down, I2i), a mouse's
            // button (button: its number; KeyFake.button, made and handed to the window, not posted; I2g), the key input's
            // timer (tick) or the window going away (away: the reason); the line: the key input's lines, the hold lines
            // act let through so far, the refusals
            Scenario.holdNow = Double(str("at")) ?? 0
            c.lastOuts = []
            if !str("away").isEmpty { c.inputAway(str("away")) }
            else if (s["tick"] as? Bool) == true { c.inputTick() }
            else if int("button") > 0 {
                if let e = KeyFake.button(int("button"), up: (s["up"] as? Bool) ?? false) { c.window.sendEvent(e) }
            }
            else if let e = KeyFake.key(str("ch"), code: UInt16(int("code")), (s["shift"] as? Bool) == true ? .shift : [],
                                        up: (s["up"] as? Bool) ?? false, repeated: (s["repeated"] as? Bool) ?? false,
                                        window: c.window.windowNumber) {
                c.window.sendEvent(e)
            }
            say("CHAT hold \(str("name")) outs=\(jsonString(c.lastOuts.map(\.line).joined(separator: "; "))) passed=\(c.holdsPassed) refused=\(vForeignRefused)")
            next()
        case "lookKeys":                               // C25 (I11): board.freeLook on the mouse's buttons 4 and 7 (the
            // scenario's map only), and the key input on the scenario's clock (the step hold's at)
            keymap = KeyMap.apply(["board.freeLook": ["mouse4", "mouse7"]], .fps)
            Scenario.holdNow = 0
            c.inputClock = { Scenario.holdNow }
            c.input = KeyInput(keymap); c.armInput()
            say("CHAT look keys preset=\(keymap.preset.rawValue)"); next()
        case "lookMove":                               // C25 (I11): the pointer over a part's box of the board shown (its
            // canvas's mouseMoved, as VFREE moves it; nothing posted to the system)
            let cv = c.code.spec.canvas
            if let q = vPartPoint(str("name")),
               let e = NSEvent.mouseEvent(with: .mouseMoved, location: cv.convert(q, to: nil), modifierFlags: [],
                                          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: c.window.windowNumber,
                                          context: nil, eventNumber: 0, clickCount: 0, pressure: 0) {
                cv.mouseMoved(with: e)
            } else { say("CHAT no box \(str("name"))") }
            next()
        case "look":                                   // C25 (I11): whether board.freeLook is on for the board shown, and
            // the part under the pointer in its right pane (its name)
            if let (_, _, vp) = c.vPage, vp.isBoard {
                let on = vp.freeLook && c.freeLookPage === vp
                say("CHAT look on=\(on ? 1 : 0) peek='\(vp.peekPart.flatMap { vp.part($0)?.name } ?? "-")'")
            } else { say("CHAT look none") }
            next()
        case "tabs":                                   // C25: the tabs open, and the shown one's page
            say("CHAT tabs n=\(c.code.docs.count) project=\(c.code.current?.projectId ?? "-") current=\(jsonString(c.code.current?.pageKey ?? "-"))"); next()
        case "foreignList":                            // C25 (6h): what another project's tab allows, every action of the table
            // item.open by the focus (6i): one line each for the code column, the nav and the rail
            for d in KeyMap.table {
                let ctxs: [(String, KeyContext)] = d.action == .itemOpen ? [("code", .page(.code, .file)), ("nav", .page(.nav, .file)), ("rail", .page(.rail, .file))] : [("", .page(.code, .file))]
                for (n, x) in ctxs {
                    say("CHAT foreign \(d.action.rawValue)\(n.isEmpty ? "" : " " + n) \(KeyMap.allowedOnOtherProjectTab(d.action, x) ? "allow" : "refuse")")
                }
            }
            next()
        case "tabSelect":                              // C25 (6h): a tab open shown again (docChanged), the focus in the code
            let proj = str("project"), rel = str("rel")                    // (6j: view "review" the review's tab; project:
            let d = c.code.docs.first { d in                                // chosen among that project's tabs only. I4:
                guard proj.isEmpty || d.projectId == proj else { return false }   // view "board" a board's tab, "part" a
                switch str("view") {                                        // part's page; rel, when given, its spec)
                case "review": return d.isReviewTab
                case "board": return d.view == .board && (rel.isEmpty || d.rel == rel)
                case "part": if case .part = d.view { return rel.isEmpty || d.rel == rel } else { return false }
                case "diff": return d.view == .diff && d.rel == rel
                default: return d.view == .file && d.rel == rel
                }
            }
            if let d { c.code.show(d) }
            say("CHAT tab found=\(d == nil ? 0 : 1)")       // 6k: a tab missed shows at once
            c.setFocus(.code); next()
        case "navScreen":                              // C25 (6j): the screens in the nav, and a screen's row chosen as a click
            c.setMode(.screens)                           // does (navSelected: its chain previewed, nothing opened)
            func rows(_ xs: [NavItem]) -> [NavItem] { xs.flatMap { [$0] + ($0.k == .screen ? [] : rows($0.kids())) } }
            let it = rows(c.nav.roots).first { $0.k == .screen && $0.screen == str("name") }
            if let it { c.nav.select(it); c.navSelected(it, activate: false) }
            say("CHAT nav screen=\(str("name")) found=\(it == nil ? 0 : 1) chain=\(c.chain?.screen ?? "-")"); next()
        case "chain":                                  // C25 (6h): the chain the rail shows
            say("CHAT chain screen=\(c.chain?.screen ?? "-")"); next()
        case "overlayLine":                            // C25 (6h): the overlay up (w's peek)
            say("CHAT overlay kind=\(c.overlay?.kind ?? "-") title=\(jsonString(c.overlay?.titleText ?? "-"))"); next()
        case "railRow":                                // C25 (6h): the first rail row of a kind selected, the focus in the rail
            let kinds: [String: NavItem.K] = ["ghunk": .ghunk, "chainFile": .chainFile, "aiEdit": .aiEdit, "diffView": .diffView, "step": .step]
            let it = c.rail.nav.roots.first { $0.k == kinds[str("kind")] }
            if let it { c.rail.nav.select(it) }
            c.setFocus(.rail)
            say("CHAT rail row=\(str("kind")) found=\(it == nil ? 0 : 1)"); next()
        case "railActivate":                           // C25 (6h): the selected rail row activated, as a click does
            if let it = c.rail.nav.selected { c.railActivated(it) }
            next()
        case "railTitle":                              // C25 (6k): the rail's title as set (a chain's, or the words without one)
            say("CHAT rail title='\(c.rail.rawTitle)'"); next()
        case "authorMem":                              // C25 (6k): the current project's uncommitted change made by session
            let t0 = Date()                               // sid, whose last edit is at (in memory only: the author found
            func go() {                                   // for it, and the session's summary)
                guard let p = c.current, p.changesAt != .distantPast, let chg = p.changes.first(where: { $0.kind == .uncommitted }) else {
                    if Date().timeIntervalSince(t0) > 30 { say("VERIFY timeout change uncommitted"); next(); return }
                    after(0.1, go); return
                }
                p.changeAuthors[chg.id] = (tip: chg.tip, author: VAuthor(sessionId: str("sid"), via: .files, isAI: true))
                chatTouchSet(p, str("sid"), str("at")); next()
            }
            go()
        case "touchMem":                               // C25 (6k): a session's last edit in the current project (in memory),
            let t0 = Date()                               // once its changes are listed (its AI summary read: not replaced)
            func go() {
                guard let p = c.current, p.changesAt != .distantPast else {
                    if Date().timeIntervalSince(t0) > 30 { say("VERIFY timeout changes"); next(); return }
                    after(0.1, go); return
                }
                chatTouchSet(p, str("sid"), str("at")); next()
            }
            go()
        case "reviewMade":                             // C25 (6l): the header's "作成: …" line as laid out on the page shown
            let t = c.code.current?.visual?.prims.first { $0.k == .text && ($0.a?.string.hasPrefix("作成: ") ?? false) }?.a?.string
            say("CHAT review made='\(t ?? "-")'"); next()
        case "boardNow":                               // C25 (6l): the board shown: the selection, related only, the part in
            if let (d, v, vp) = c.vPage, vp.isBoard {     // the right pane, the whole figure
                let panel = vp.panelShown().flatMap { vp.itemPart[$0].flatMap { vp.part($0)?.name } } ?? "-"
                say("CHAT board sel='\(vSelName(d, v, vp))' related=\(vp.relatedOf != nil ? 1 : 0) panel='\(panel)' map=\(c.boardMap != nil ? 1 : 0)")
            } else { say("CHAT board none") }
            next()
        case "panelClick":                             // C25 (6l): a part's box clicked with the other button (how: right) or
            if let q = vPartPoint(str("name")) {          // with ctrl (how: ctrl, the key path of pointer.panel)
                if str("how") == "ctrl" { vClick(q, mods: .control) } else { vRightClick(q) }
            } else { say("CHAT no box \(str("name"))") }
            next()
        case "panePress":                              // C25 (6l): the right pane's first row (which: row) or its band's button
            let ps = c.code.spec.partSide                 // (which: footer) clicked; a row under the band is not pressed (6m)
            let f = str("which") == "footer" ? ps.footerFrame
                : ps.clickFrames.first.flatMap { $0.maxY <= (ps.footerFrame?.minY ?? ps.bounds.height) ? $0 : nil }
            if let f { vPaneClick(NSPoint(x: f.midX, y: f.midY)) } else { say("CHAT no pane \(str("which"))") }
            next()
        case "railKinds":                              // C25 (6i): the kinds of the rail's rows in order (a run of one kind: once)
            say("CHAT rail kinds=\(railKinds())"); next()
        case "navSel":                                 // C25 (6i): the nav's selected row
            say("CHAT nav sel=\(c.nav.selected?.rel ?? "-")"); next()
        case "navClick":                               // C25 (I4h): a click on the tree's row of a path, as the outline does
            // it (as V2-39's click: the window of a scenario hands the press to no view): the row selected (its
            // selection's change: onSelect), then its action (single: onActivate). CHAT nav click=<rel> found=<0|1>
            // later-a A4: mode (tree, screens, changes; tree when not given), count 2: a double click (its action twice)
            c.setMode(str("mode") == "screens" ? .screens : (str("mode") == "changes" ? .changes : .tree))
            // later-a: cmd: a press with ⌘ on the row already chosen: AppKit takes the choice away (no onSelect: the
            // outline's selection is none) and the row's action comes all the same
            if s["cmd"] as? Bool ?? false, let r = c.nav.outline.selectedRowIndexes.first, let it = c.nav.outline.item(atRow: r) as? NavItem,
               it.rel == str("rel") {
                c.nav.outline.deselectAll(nil); c.nav.onActivate?(it); c.chatRefresh()
                say("CHAT nav click=\(str("rel")) found=1 cmd=1"); next(); return
            }
            _ = c.selectRel(str("rel"), expand: true)
            if let f = c.nav.roots.first { c.nav.select(f, scrollTo: false) }   // another row first (no onSelect): the click changes it
            let r = (0..<c.nav.outline.numberOfRows).first { (c.nav.outline.item(atRow: $0) as? NavItem)?.rel == str("rel") }
            if let r, let it = c.nav.outline.item(atRow: r) as? NavItem {
                c.nav.outline.selectRowIndexes(IndexSet(integer: r), byExtendingSelection: false)
                for _ in 0..<max(1, int("count", 1)) { c.nav.onActivate?(it) }
            }
            c.chatRefresh()
            say("CHAT nav click=\(str("rel")) found=\(r == nil ? 0 : 1)"); next()
        case "navRow":                                 // C25 (6i): a row of the nav chosen by its path, the focus in the nav
            let it = c.selectRel(str("rel"), expand: true, center: true)
            c.setFocus(.nav)
            say("CHAT nav row=\(str("rel")) found=\(it == nil ? 0 : 1)"); next()
        case "setFocus":                               // 12 12.6 (I9): the app's focus set (nav, code, rail), no row chosen
            let f: [String: Focus] = ["nav": .nav, "code": .code, "rail": .rail]
            if let x = f[str("which")] { c.setFocus(x) } else { say("CHAT no focus \(str("which"))") }
            next()
        case "status":                                 // C25 (6i): the status bar's text as shown
            say("CHAT status '\(c.status.label.stringValue)'"); next()
        case "caret":                                  // C25 (I4e): the page shown and the file's line the caret is on
            say("CHAT caret line=\(c.caretFileLine()) page=\(jsonString(c.code.current?.pageKey ?? "-"))"); next()
        case "changeNow":                              // C25 (I4f): the change the page shown is read from, once its load landed
            vWait({ self.c.code.current?.vThen.isEmpty != false && (self.c.vPage == nil || self.vLoaded()) }, {
                say("CHAT change id=\(jsonString(self.c.code.current?.vChange?.id ?? "-"))"); next()
            }, limit: 30, step: 0.1)
        case "navRowActs":                             // later-a A5: a row of the changes (kind change: an AI change of
            // the file, made here as aiDiff's; git: the working tree's) selected, then its action count times (2: a
            // double click). CHAT diff builds=<the rows' builds since the step began>
            let rel = str("rel"), b0 = c.diffBuilds
            let it = NavItem(str("kind") == "git" ? .gitFile : .change, NSAttributedString(string: rel))
            it.rel = rel
            if let p = c.current, str("kind") != "git" {
                it.edits = [AIEdit(time: Date(), session: "c25", agent: "main", rawPath: (p.top as NSString).appendingPathComponent(rel),
                                   rel: rel, place: str("place") == "copy" ? .copy : .project, hunks: [], created: true, createdLines: 1)]
            }   // later-a-b: place copy: an edit made in a copy (the net falls back to the steps)
            c.navSelected(it, activate: false)
            for _ in 0..<max(1, int("count", 1)) { c.navSelected(it, activate: true) }
            say("CHAT diff builds=\(c.diffBuilds - b0) page=\(c.code.current?.pageKey ?? "-")"); next()
        case "aiDiff":                                 // C25 (6i): an AI diff tab of the current project's file (its one edit
            let rel = str("rel")                          // made here: the file created)
            if let p = c.current, case .text(let data, false) = safeRead(root: p.top, rel: rel) {
                let n = splitLines(String(decoding: data, as: UTF8.self)).count
                c.openDiff(rel, edits: [AIEdit(time: Date(), session: "c25", agent: "main", rawPath: (p.top as NSString).appendingPathComponent(rel),
                                               rel: rel, place: .project, hunks: [], created: true, createdLines: n)])
            } else { say("CHAT no file \(rel)") }
            c.chatRefresh(); next()
        case "aiEditMem":                              // C25 (keys-c): an AI edit of the current project's file, in memory only
            let rel = str("rel")                          // (no tab: what that project's rail and status bar would show)
            if let p = c.current {
                if p.ai == nil { p.ai = AIChanges(day: Date(), edits: [], fellBack: false, filesScanned: 0, transcriptDir: "") }
                p.ai?.edits.append(AIEdit(time: Date(), session: "c25b", agent: "main", rawPath: (p.top as NSString).appendingPathComponent(rel),
                                          rel: rel, place: .project, hunks: [], created: false, createdLines: 0))
                p.aiFiles.insert(rel)
            }
            next()
        case "specSel":                                // C25 (6i): the first item of the spec page shown whose target is a
            let kind = str("kind")                        // binding or an API (the page is not opened again)
            if let v = c.code.current?.visual, let i = v.items.indices.first(where: { i in
                switch v.items[i].target { case .binding?: return kind == "binding"; case .api?: return kind == "api"; default: return false }
            }) { c.code.spec.select(i) } else { say("CHAT no item \(kind)") }
            c.chatRefresh(); next()
        case "hintWait":                               // C25 (6i): the hint, when one comes within 1.5 s (on another
            let t0 = Date()                               // project's tab none must come)
            func poll() {
                if c.bindingHint != nil || Date().timeIntervalSince(t0) > 1.5 { say("CHAT hint '\(c.bindingHint ?? "-")'"); next(); return }
                after(0.05, poll)
            }
            poll()
        case "attrs":                                  // C25 (6i): a structure row chosen by its node's id; the attribute
            specSelectNode(str("id"))                     // panel's texts that start with a strings key
            let side = c.code.spec.side
            vWait({ !side.isHidden && side.bounds.width > 0 }, {
                let ts = side.builtTexts().filter { $0.hasPrefix(str("key")) }
                say("CHAT attrs " + jsonString(ts.joined(separator: " | "))); next()
            })
        case "review":                                 // C25 (6h): the review page of the project's uncommitted change
            let t0 = Date()
            func go() {
                guard let p = c.current, p.changesAt != .distantPast, let chg = p.changes.first(where: { $0.kind == .uncommitted }) else {
                    if Date().timeIntervalSince(t0) > 30 { say("VERIFY timeout change uncommitted"); next(); return }
                    after(0.1, go); return
                }
                c.openReview(chg.id)
                vWait({ self.c.reviews[self.c.rkey(p.id, chg.id)] != nil }, { self.c.chatRefresh(); next() }, limit: 30, step: 0.1)
            }
            go()
        case "reviewCard":                             // I9c: the n-th card of the review's page selected (as a click), then
            reviewSelectCard(int("n")); c.chatRefresh()  // the cards: their count, which is selected, each one's spec line
            if let r = c.reviewOn, let v = c.code.current?.visual {
                let cards = v.items.indices.filter { v.items[$0].kind == "card" }
                let locs = cards.map { i in r.items.first { $0.key == v.items[i].key }?.specLoc.map { "\($0.rel):\($0.line)" } ?? "-" }
                say("CHAT review cards n=\(cards.count) sel=\(v.sel.flatMap { cards.firstIndex(of: $0) }.map(String.init) ?? "-") at=\(jsonString(locs.joined(separator: " ")))")
            } else { say("CHAT review cards none") }
            next()
        case "reviewDecided":                          // T-SB (I6b): the shown review's decisions (their count) and the focus
            say("CHAT review decided=\(c.reviewOn.map { String($0.decisions.count) } ?? "-") focus=\(c.sessionBoardFocus())"); next()
        case "reviewPress":                            // C25 (6h, 6i): the review page's button pressed (its item's press,
            if let r = c.reviewOn, let v = c.code.current?.visual,   // as a click calls it)
               let a = v.items.firstIndex(where: { $0.kind == "action" }) {
                say("CHAT review press project=\(r.projectId) canPress=\(c.reviewCanPress(r, c.reviewPrimary(r)) ? 1 : 0) press=\(v.items[a].press == nil ? 0 : 1)")
                v.items[a].press?()
            } else { say("CHAT review press none") }
            next()
        case "reviewButton":                           // C25 (6i): the review page's button as laid out (gray: its outline)
            if let v = c.code.current?.visual, let a = v.items.firstIndex(where: { $0.kind == "action" }) {   // and the line under it
                let br = v.items[a].rect
                let gray = v.prims.contains { $0.item == a && $0.k == .stroke }
                let line = v.prims.first { $0.k == .text && $0.item == -1 && abs($0.r.minY - (br.maxY + 6)) < 0.5 }?.a?.string ?? "-"
                say("CHAT review button gray=\(gray ? 1 : 0) line='\(line)'")
            } else { say("CHAT review button none") }
            next()
        case "reviewDecideAll":                        // C25 (6i): every item of the shown review decided to fix (in memory),
            if let r = c.reviewOn {                       // the page laid out again: its button has a verb
                for it in r.items { r.decisions[it.key] = VDecisionEntry(d: .fix, at: Date()) }
                c.reviewRelayout(r)
            }
            next()
        case "reviewRecord":                           // C25 (6i): a record of the shown review's change, kept in memory
            if let r = c.reviewOn {                       // (what the line under the button reads)
                c.actions.records[r.projectId + "\n" + r.change.id, default: []].append(VActionRecord(
                    verb: "fix", id: "c25-record", attempt: 1, at: "2026-01-01T00:00:00Z", sessionId: "", textSha256: "", chars: 0, items: [],
                    state: "undelivered", code: "c25", detail: str("detail"), httpStatus: 0, tip: "", target: "", commit: "", arrivedAt: ""))
                c.reviewRelayout(r)
            }
            next()
        case "untracked":                              // T-CX-16: an untracked file's tab, as the tree opens it
            c.openUntracked(str("rel")); c.chatRefresh(); next()
        case "replyLines":                             // 12 8.6 C18: chatReplyLine over a fixture's records, one line each
            let lines = (try? String(contentsOfFile: str("path"), encoding: .utf8))?.split(separator: "\n") ?? []
            for (i, l) in lines.enumerated() {
                guard let j = try? JSONSerialization.jsonObject(with: Data(l.utf8)) as? [String: Any], let r = j["record"],
                      let d = try? JSONSerialization.data(withJSONObject: r, options: [.sortedKeys]) else { say("CHAT replyline n=\(i + 1) got=bad"); continue }
                let got: String
                switch chatReplyLine(String(decoding: d, as: UTF8.self)) {
                case .text: got = "text"
                case .next: got = "next"
                case .skip: got = "skip"
                }
                say("CHAT replyline n=\(i + 1) got=\(got)")
            }
            next()
        case "historyFill":                            // 12 4.6: entries put straight into the memory (C21)
            for i in 0..<int("n") {
                let e = ChatEntry(id: "fill-\(str("target").prefix(4))-\(i)", target: str("target"), targetName: "fill", body: "x",
                                  canned: false, summary: "", sha: "")
                e.state = "done"
                ch.remember(e)
            }
            next()
        case "history":
            let per = ch.history.filter { !$0.value.isEmpty }.sorted { $0.key < $1.key }.map { "\($0.key.prefix(8))=\($0.value.count)" }
            say("CHAT history all=\(ch.historyOrder.count) per=\(per.joined(separator: ",")) oldest=\(ch.historyOrder.first?.id ?? "-")")
            next()
        case "waitNote": vWait({ ch.historyOrder.last?.waiting != nil }, next, limit: 30, step: 0.1)    // C19: the waiting note
        case "waitCheckouts": vWait({ !(self.c.current?.checkouts.isEmpty ?? true) }, next, limit: 60, step: 0.1)
        case "wait":                                   // the last entry's state is one of the list
            let want = Set(s["state"] as? [String] ?? [])
            vWait({ want.contains(ch.historyOrder.last?.state ?? "") }, next, limit: 120, step: 0.1)
        case "still": shot(str("name"), next)
        // J2 (T-IM): the images. The files the panel would give, a press of the image button (no panel opens in a
        // scenario), a paste from a named pasteboard of a random name (never the general one; released after), ×
        case "imageFiles": c.chatAddImageFiles((s["files"] as? [String] ?? []).map { URL(fileURLWithPath: $0) }); next()
        case "imagePick": ch.imageButton.pointerDown(); ch.imageButton.pointerUp(inside: true); next()
        case "pasteFrom":
            let pb = NSPasteboard(name: NSPasteboard.Name("local.jui.codeview.chat." + UUID().uuidString))
            let urls = (s["urls"] as? [String] ?? []).map { URL(fileURLWithPath: $0) }
            var items = urls.map { u -> NSPasteboardItem in let i = NSPasteboardItem(); i.setString(u.absoluteString, forType: .fileURL); return i }
            if items.isEmpty { items = [NSPasteboardItem()] }
            for (k, t) in [("png", NSPasteboard.PasteboardType.png), ("tiff", .tiff), ("jpeg", NSPasteboard.PasteboardType("public.jpeg"))] {
                if let p = s[k] as? String, let d = FileManager.default.contents(atPath: p) { items[0].setData(d, forType: t) }
            }
            if let t = s["string"] as? String { items[0].setString(t, forType: .string) }
            pb.clearContents(); pb.writeObjects(items)
            c.chatPaste(from: pb)
            pb.releaseGlobally()
            next()
        case "imageRemove":
            let n = int("n")
            if ch.imageTiles.indices.contains(n) { ch.imageTiles[n].removeLabel.onClick?() } else { say("CHAT no image \(n)") }
            next()
        case "images": say(c.chatImagesLine()); next()
        case "reason": say("CHAT reason json=\(jsonString(ch.reasonField.stringValue))"); next()      // the bottom line
        case "mineText":                               // J2c: the last own bubble's text drawn (its state line too)
            let b = ch.bubbles.last { $0.mine }
            say("CHAT mineText json=\(jsonString((b?.view.subviews.first as? ChatBubbleText)?.string ?? ""))"); next()
        case "bubbleWrite":                            // J2g: what ⌘C (copy:) writes of one's own last bubble's selection, written to
            // this run's named pasteboard as copy: writes it (writeSelection with the types it writes); its plain text
            if let tv = ch.bubbles.last(where: { $0.mine })?.view.subviews.first as? ChatBubbleText, let pb = chatTestPasteboard {
                pb.clearContents()
                let ok = tv.writeSelection(to: pb, types: tv.writablePasteboardTypes)
                // J2i: the types written, and the heads of RTF and RTFD (AppKit's own, not the plain text)
                func head(_ t: NSPasteboard.PasteboardType, _ n: Int) -> String { pb.data(forType: t).map { String(decoding: $0.prefix(n), as: UTF8.self) } ?? "-" }
                let types = (pb.types ?? []).map { jsonString($0.rawValue) }.joined(separator: ",")
                let rtf = head(.rtf, 5), rtfd = head(.rtfd, 4), plain = pb.string(forType: .string) ?? "-"
                pb.clearContents()                         // J2i: what super (AppKit's copy:) writes as plain text, beside it
                let aok = tv.appKitPlain(to: pb)
                say("CHAT bubbleappkit ok=\(aok ? 1 : 0) plain=\(jsonString(pb.string(forType: .string) ?? "-"))")
                say("CHAT bubblewrite ok=\(ok ? 1 : 0) types=[\(types)] rtf=\(jsonString(rtf)) rtfd=\(jsonString(rtfd)) plain=\(jsonString(plain))")
            } else { say("CHAT bubblewrite none") }
            next()
        case "mineImages":                             // one's own bubbles: the images' line drawn, and the thumbnails
            for b in ch.bubbles where b.mine {
                let a = (b.view.subviews.first as? ChatBubbleText)?.attributedString() ?? NSAttributedString()
                var k = 0
                a.enumerateAttribute(.attachment, in: NSRange(location: 0, length: a.length)) { v, _, _ in if v != nil { k += 1 } }
                let line = a.string.components(separatedBy: "\n").first { $0.hasPrefix("画像 ") } ?? "-"
                say("CHAT mine id=\(b.id) thumbs=\(k) json=\(jsonString(line))")
            }
            next()
        case "place":                                  // 12 12 (I9): chat.addPlace's adds and refusals, the beeps of another
            // project's tab, the panel, the page's focus, the band's note and the input
            say("CHAT place adds=\(c.chatPlaces) refused=\(c.chatPlaceRefusals) foreign=\(vForeignRefused) open=\(c.chatOpen ? 1 : 0)"
                + " focus=\(c.focus) note=\(jsonString(vChatPlaceNote ?? "")) foreignNote=\(vForeignNote ? 1 : 0) \(placeLook())"
                + " sel=\(ch.input.selectedRange().location),\(ch.input.selectedRange().length) text=\(jsonString(ch.input.string))")
            next()
        case "mode":                                   // 12 12 (I9b): the left list's mode (tree, screens, changes), as z x c
            switch str("m") {
            case "tree": c.setMode(.tree)
            case "changes": c.setMode(.changes)
            default: c.setMode(.screens)
            }
            next()
        case "pointer":                                // 12 12 (I9b): a mouse's button (button: its number, else 3) pressed
            // and let go at a place in the window: KeyFake.button with that place, made and handed to the window, not
            // posted (the real pointer does not move). The place: a part of the board (part: its name), a blank of the
            // board (blank), a line of the code page (line: its file line; gutter: in the line numbers' column), below
            // the code's last line (below), a row of the left list's tree (row: its rel; its folders opened, nothing
            // selected; rowKind: the row's kind, I9c), an item of the spec page (item: its title), a row of a part's page
            // (vrow: its title), a card of a review's page (card: which, I9c), a tab of the strip (tab: its rel), the
            // chat's input (chat). The line: whether the place was found, and what is
            // selected after it (the board's part, the code's lines, the list's row)
            // outs: what the key input decided at the press (0: the window did not hand it to the key input). An event
            // made here has no window, so AppKit does not hand it on to the view under it: a press the window passed on
            // over the tab strip is given to the strip as AppKit would (wheelDown, wheelUp: the strip's own hooks)
            let n = int("button", 3)
            if let at = pointerPlace(s), pointerReaches(s, at) {
                let strip = c.code.tabStrip
                c.lastOuts = []
                if let e = KeyFake.button(n, at: at) { c.window.sendEvent(e) }
                let outs = c.lastOuts.count
                if outs == 0, s["tab"] != nil { strip.wheelDown(at: strip.convert(at, from: nil), button: n) }
                c.lastOuts = []
                if let e = KeyFake.button(n, up: true, at: at) { c.window.sendEvent(e) }
                if outs == 0, c.lastOuts.isEmpty, s["tab"] != nil { strip.wheelUp(at: strip.convert(at, from: nil), button: n) }
                say("CHAT pointer \(str("name")) found=1 outs=\(outs) sel=\(selNow())")
            } else {
                // not found: what the hit test reaches there instead (the view's class), and the left list's mode
                let at = pointerPlace(s)
                let hit = at.flatMap { p in c.window.contentView.flatMap { cv in cv.superview.flatMap { cv.hitTest($0.convert(p, from: nil)) } } }
                say("CHAT pointer \(str("name")) found=0 at=\(at.map { "\(Int($0.x)),\(Int($0.y))" } ?? "-") hit=\(hit.map { String(describing: type(of: $0)) } ?? "-") mode=\(c.mode)")
            }
            next()
        case "nearCap":                                // 12 12.6 (I9): the input filled to the count the runner wrote in
            // the file "file" (worked out from what the fake viz got; the viewer does not count it): "prefix", then あ
            let n = (try? String(contentsOfFile: str("file"), encoding: .utf8)).flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? 0
            let pre = str("prefix")
            ch.input.setText(pre + String(repeating: "あ", count: max(0, n - pre.unicodeScalars.count))); ch.textChanged()
            say("CHAT nearCap chars=\(ch.input.string.unicodeScalars.count)"); next()
        case "guard":                                  // vizPost's two keys, called directly: the gate and the paths
            let path = str("path")
            DispatchQueue.global(qos: .userInitiated).async {
                var line = "CHAT guard path=\(path) server=missing"
                if case .ok(let sv) = Viz.readServer() {
                    let r = vizPost(sv, path: path, body: Data("{}".utf8))
                    line = "CHAT guard path=\(path) fail=\(r.fail.rawValue) wrote=\(r.wrote ? 1 : 0) status=\(r.status)"
                }
                DispatchQueue.main.async { say(line); next() }
            }
        // I5 (03 15.6): the sessions' numbers
        case "clock":                                  // the input's clock (I2's inputClock: the numbers' second press) and
            chatSlotT = 0; c.inputClock = { chatSlotT }; c.switchSettle.fakeNow = 0; next()     // the switch's, at 0 (moved by tick)
        case "tick":                                   // both clocks move on by s seconds (a switch coming due loads)
            let t = (s["s"] as? NSNumber)?.doubleValue ?? 0
            chatSlotT += t; c.switchSettle.advance(t); next()
        case "slots": say(c.slotsLine(str("tag"))); next()
        case "talk": c.chatTalkActive = (s["on"] as? Bool) ?? true; next()        // I7's mark, set by hand
        case "poll":                                   // one read of viz as the poll does it (the reply marks, the squares)
            DispatchQueue.global(qos: .userInitiated).async {
                let v = Viz(); v.fetch()
                DispatchQueue.main.async { self.c.vizRead(v); next() }
            }
        case "square": c.header.slots.onPress?(int("n")); next()                 // a click on the heading's square n
        case "reviewReshow":                           // I5c (5): the shown review page marked stale and shown again by its
            // timer (reviewTick); on when the build has landed
            if let r = c.reviewOn {
                let rk = c.rkey(r.projectId, r.change.id)
                c.markReviewStale(rk); c.reviewTick(force: true)
                vWait({ !self.c.reviewBusy.contains(rk) && !self.c.reviewStale.contains(rk) }, next, limit: 30, step: 0.1)
            } else { say("CHAT review none"); next() }
        case "waitProject":                            // I5d (5): the project named is the current one and loaded
            vWait({ self.c.current?.name == str("name") && self.c.pendingProject == nil && self.c.current?.table != nil }, next, limit: 30)
        case "actionsBusy":                            // I5d (5): the send / merge preparing (a switch's time comes blocked)
            c.actions.busy = (s["on"] as? Bool) ?? true; next()
        case "tabClick":                               // I5b (9): the shown tab clicked in the tab strip (its onSelect)
            c.code.tabStrip.onSelect?(c.code.docs.firstIndex { $0 === c.code.current } ?? 0); next()
        case "waitEnter": let n = int("n"); vWait({ self.c.placesEnters >= n }, next, limit: 30)
        case "slotAI":                                 // the project's AI changes read (in memory): edits of a session, then
            // what comes after the read (slotOpenLast); none: the changes not read yet (ai nil)
            if let p = c.projects.first(where: { $0.id == str("project") }) {
                if (s["none"] as? Bool) == true { p.ai = nil } else {
                    var ai = AIChanges(day: Date(), edits: [], fellBack: false, filesScanned: 0, transcriptDir: "")
                    let rels = (s["rels"] as? [String]) ?? []
                    for (i, rel) in rels.enumerated() {
                        ai.edits.append(AIEdit(time: Date(timeIntervalSinceNow: Double(i)), session: str("session"), agent: "main",
                                               rawPath: (p.top as NSString).appendingPathComponent(rel), rel: rel, place: .project,
                                               hunks: [], created: false, createdLines: 0))
                    }
                    // I13w (2 節 2): rewrites in a worktree of the project after them (worktree: their rels, the same paths)
                    let wt = p.top + "-worktree"
                    for (i, rel) in ((s["worktree"] as? [String]) ?? []).enumerated() {
                        ai.edits.append(AIEdit(time: Date(timeIntervalSinceNow: Double(rels.count + i)), session: str("session"), agent: "main",
                                               rawPath: (wt as NSString).appendingPathComponent(rel), rel: rel, place: .worktree(wt),
                                               hunks: [], created: false, createdLines: 0))
                    }
                    p.ai = ai
                    if (s["read"] as? Bool) ?? true { c.slotOpenLast(p) }
                }
            }
            next()
        case "slotTips":                               // I13w-b (4): the heading's squares' tooltips
            say("SLOTS tips " + c.header.slots.items.map { "\($0.n)=\(jsonString($0.tip))" }.joined(separator: " ")); next()
        case "slotsFile": say("SLOTS file read=\(c.slots.readAs) locked=\(c.slots.locked ? 1 : 0)"); next()
        // I6 (03 15.8, 12 16): the session list. sbEv: a key pressed or let go, or the modifiers, as KeyFake makes them,
        // handed to the window (nothing posted), on the numbers' clock (clock, tick); sbLong: that clock moved to the
        // key input's deadline and its timer's turn (Tab held 0.25 s); sbAway: the window going away (the reason). The
        // line after each: BOARD ev <name> outs=<what the key input decided> up=<the list up>
        case "sbEv", "sbLong", "sbAway":
            c.lastOuts = []
            switch str("do") {
            case "sbLong":
                if let d = c.input.deadline { chatSlotT = max(chatSlotT, d) }
                c.inputTick()
            case "sbAway": c.inputAway(str("why"))
            default:
                let flags: [String: KeyMods] = ["cmd": .cmd, "shift": .shift, "opt": .opt, "ctrl": .ctrl]
                let m = ((s["mods"] as? [String]) ?? []).reduce(into: KeyMods()) { $0.insert(flags[$1] ?? []) }
                let e = str("kind") == "flags" ? KeyFake.mods(m, window: c.window.windowNumber)
                    : KeyFake.key(str("ch"), code: UInt16(int("code")), m, up: str("kind") == "up", window: c.window.windowNumber)
                if let e { c.window.sendEvent(e) } else { say("BOARD ev \(str("name")) no event") }
            }
            say("BOARD ev \(str("name")) outs=\(jsonString(c.lastOuts.map(\.line).joined(separator: "; "))) up=\(c.overlay?.kind == "sessions" ? 1 : 0)")
            next()
        case "sbDump":                                 // the list's line (sessionBoardLine) and the first responder
            say("BOARD \(str("tag")) " + c.sessionBoardLine() + " focus=\(c.sessionBoardFocus())"); next()
        case "sbClick":                                // a click on row n of the list (the table's one click: chosen, picked)
            if let o = c.overlay, o.kind == "sessions" { o.clicked(row: int("row")) } else { say("BOARD no list") }
            next()
        case "sbHover":                                // the pointer over row n: a mouseMoved at the row's middle handed to
            // the list's tracking (its owner's mouseMoved; the real pointer not read nor moved)
            if let o = c.overlay, o.kind == "sessions", int("row") < o.table.numberOfRows {
                let r = o.table.rect(ofRow: int("row"))
                let p = o.table.convert(NSPoint(x: r.midX, y: r.midY), to: nil)
                if let e = NSEvent.mouseEvent(with: .mouseMoved, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: c.window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) {
                    o.mouseMoved(with: e)
                }
            } else { say("BOARD no list") }
            next()
        case "sbScrim": c.scrim.onClick?(); next()     // a click on the scrim (its press's call)
        case "sbOverlay":                              // the list up and its input field's text (another list's keys)
            let t = c.overlay?.input.map { $0.currentEditor()?.string ?? $0.stringValue } ?? "-"
            say("BOARD overlay kind=\(c.overlay?.kind ?? "-") input=\(jsonString(t))"); next()
        case "sbOther":                                // another list over the page: the project list (p)
            c.openSwitcher(); say("BOARD other kind=\(c.overlay?.kind ?? "-")"); next()
        // I10 (03 15.9, 12 17): the feed of corner notifications
        case "feed": say(c.feedLine(str("tag"))); next()
        case "feedClock": feedT = 0; c.feed.clock = { feedT }; next()       // the feed's own clock, at 0 (moved by feedTick)
        case "feedTick": feedT += (s["s"] as? NSNumber)?.doubleValue ?? 0; c.feedTick(); next()
        case "feedHover": c.feedHover((s["on"] as? Bool) ?? true); next()   // the pointer on the feed and off it
        case "feedPress": c.feedPressed(int("n")); next()                   // a click on a row of number n
        case "feedPressRow":                           // a click on the i-th row as drawn (its own onPress)
            let rv = c.feed.view.rowViews, i = int("i")
            if rv.indices.contains(i) { rv[i].onPress?() }
            say("FEED pressRow i=\(i) n=\(rv.indices.contains(i) ? rv[i].n.map(String.init) ?? "none" : "-")"); next()
        case "feedToggle": c.feedToggle(); next()
        case "feedColumns":                            // later-a: the left list and the right column hidden or shown
            if let n = s["nav"] as? Bool { c.setNav(hidden: n) }
            if let r = s["rail"] as? Bool { c.setRail(hidden: r) }
            next()
        case "feedGrab":                               // later-a A2: the header pressed and let go where it was
            let v = c.feed.view
            let at = NSPoint(x: v.frame.minX + 20, y: v.frame.minY + 10)
            c.feedDragBegan(at); c.feedDragged(at); c.feedDragEnded(); next()
        case "feedPointer":                            // later-a A3: the scenario's pointer (window points): at the middle
            // of where a feed of one row stands in the corner now (at: corner), or none
            if str("at") == "corner", let col = c.feedColumn() {
                let f = c.feedFrame(right: col.right, top: col.top, height: FeedView.head + FeedView.rowH + 4)
                let p = c.root.convert(NSPoint(x: f.midX, y: f.minY + FeedView.head + FeedView.rowH / 2), to: nil)
                c.feed.pointer = { p }
            } else { c.feed.pointer = nil }
            next()
        case "feedPaused": say("FEED paused=\(c.feed.paused ? 1 : 0)"); next()
        case "front":                                  // the window in front or not (inFront); back in front: what waited
            c.front = (s["on"] as? Bool) ?? true
            if c.front == true { c.feedBecameFront() }
            next()
        default: if !followStep(s, next) { say("CHAT step unknown \(str("do"))"); next() }       // I13: T-FO's steps
        }
    }

    /// 12 12 (I9b): the place of the step pointer, in the window's points (nil: not found)
    func pointerPlace(_ s: [String: Any]) -> NSPoint? {
        let cv = c.code.spec.canvas
        // an item of the canvas (r: its rect on the page): scrolled up to the canvas's top first when the hit test does
        // not reach it there (below what is shown, or under the chat panel); a scroll only, nothing selected
        func onCanvas(_ r: NSRect) -> NSPoint? {
            guard let v = cv.v else { return nil }
            if !pointerReaches(["part": true], cv.convert(NSPoint(x: r.midX - v.offsetX, y: r.midY - v.offsetY), to: nil)) {
                v.offsetY = min(cv.maxOffset, max(0, r.minY - 10)); cv.needsDisplay = true
            }
            return cv.convert(NSPoint(x: r.midX - v.offsetX, y: r.midY - v.offsetY), to: nil)
        }
        if let name = s["part"] as? String {
            guard let (_, v, vp) = vNow, vp.isBoard, let p = vp.screen?.parts.first(where: { $0.name == name }), let i = vp.partItem[p.id],
                  v.items[i].rect != .zero else { return nil }
            return onCanvas(v.items[i].rect)
        }
        if s["blank"] as? Bool == true {
            // the first point of a grid over the board's canvas that the right click's rule hits nothing at (no part,
            // no test mark, no button, not a space kept for the selection)
            guard let (_, v, vp) = vNow, vp.isBoard else { return nil }
            for y in stride(from: cv.visibleRect.maxY - 6, through: cv.visibleRect.minY + 6, by: -12) {
                for x in stride(from: cv.visibleRect.minX + 6, through: cv.visibleRect.maxX - 6, by: 12) {
                    let q = NSPoint(x: x, y: y), pq = NSPoint(x: q.x + v.offsetX, y: q.y + v.offsetY)
                    if pointerReaches(["blank": true], cv.convert(q, to: nil)),
                       cv.hit(q) == nil, cv.markAt(q) == nil, !cv.zoomRects.contains(where: { $0.0.contains(q) }),
                       !vp.toggleRect.contains(pq), !vp.relatedRect.contains(pq), !cv.keepsSelection(q, pq, v, vp) {
                        return cv.convert(q, to: nil)
                    }
                }
            }
            return nil
        }
        if let title = s["item"] as? String {
            // the method of that title first, as the step specItem picks it
            guard let v = c.code.current?.visual, v.verify == nil else { return nil }
            let shown = v.items.indices.filter { v.items[$0].title == title && v.items[$0].rect != .zero }
            guard let i = shown.first(where: { v.items[$0].kind == "method" }) ?? shown.first else { return nil }
            let r = v.items[i].rect
            return cv.convert(NSPoint(x: r.midX - v.offsetX, y: r.midY - v.offsetY), to: nil)
        }
        if let title = s["vrow"] as? String {
            // a row of the part's page (its title, as the step partPage's row)
            guard let (_, v, vp) = vNow, case .part(let id) = vp.kind, let p = vp.part(id),
                  let r = (p.rows + p.elsewhere).first(where: { $0.title == title }),
                  let i = v.items.indices.first(where: { vp.itemRow[$0] == r.key && v.items[$0].rect != .zero }) else { return nil }
            return onCanvas(v.items[i].rect)
        }
        let t = c.code.text
        if let line = s["line"] as? Int ?? (s["below"] as? Bool == true ? -1 : nil) {
            // TextKit 2's fragments (the text view's layoutManager is never asked: it would turn it to TextKit 1)
            guard let d = c.code.current else { return nil }
            let y: CGFloat
            if line < 0 {
                var last: NSTextLayoutFragment?
                t.tlm.enumerateTextLayoutFragments(from: t.tlm.documentRange.endLocation, options: [.reverse, .ensuresLayout]) { last = $0; return false }
                guard let last else { return nil }
                y = last.layoutFragmentFrame.maxY + Fonts.lineH * 1.5         // below the last line
            } else {
                guard let l = d.fileLine.firstIndex(of: Int32(line)) else { return nil }
                let start = Int(d.lineStarts[l])
                t.scrollRangeToVisible(NSRange(location: start, length: 0))
                guard let tr = t.textRange(NSRange(location: start, length: 0)), let f = t.tlm.textLayoutFragment(for: tr.location) else { return nil }
                y = f.layoutFragmentFrame.midY
            }
            let o = t.textContainerOrigin
            let pt = t.convert(NSPoint(x: o.x + 20, y: o.y + y), to: nil)
            if s["gutter"] as? Bool == true {
                let g = c.code.gutter
                return NSPoint(x: g.convert(NSPoint(x: g.bounds.midX, y: 0), to: nil).x, y: pt.y)
            }
            return pt
        }
        if s["row"] != nil || s["rowKind"] != nil {
            // a row of the left list: its rel (row) and kind (rowKind: change, gitFile, screen, …), either or both. The
            // tree's folders on the way to it, and the changes' sessions, agents and groups, the screens' apps and the
            // folds, are opened (nothing selected)
            let o = c.nav.outline
            let rel = s["row"] as? String, kind = s["rowKind"] as? String
            func fits(_ it: NavItem) -> Bool { (rel == nil || it.rel == rel) && (kind == nil || "\(it.k)" == kind) }
            func find(_ items: [NavItem]) -> NavItem? {
                if let it = items.first(where: fits) { return it }
                for it in items {
                    let open: Bool
                    switch it.k {
                    case .dir: open = rel.map { r in it.rel.map { r.hasPrefix($0 + "/") } == true } ?? false
                    case .fold, .session, .agent, .group, .app: open = true
                    default: open = false
                    }
                    guard open else { continue }
                    o.expandItem(it)
                    if let f = find(it.kids()) { return f }
                }
                return nil
            }
            guard let it = find(c.nav.roots) else { return nil }
            let row = o.row(forItem: it)
            guard row >= 0 else { return nil }
            o.scrollRowToVisible(row)
            let r = o.rect(ofRow: row)
            return o.convert(NSPoint(x: r.midX, y: r.midY), to: nil)
        }
        if let rel = s["tab"] as? String {
            let strip = c.code.tabStrip
            guard let i = c.code.docs.firstIndex(where: { $0.rel == rel }) else { return nil }
            let fr = strip.frames()
            guard i < fr.count else { return nil }
            return strip.convert(NSPoint(x: fr[i].tab.midX, y: fr[i].tab.midY), to: nil)
        }
        if let n = s["card"] as? Int {
            // the n-th card of the review's page (I9c)
            guard let v = cv.v else { return nil }
            let cards = v.items.indices.filter { v.items[$0].kind == "card" && v.items[$0].rect != .zero }
            guard n < cards.count else { return nil }
            return onCanvas(v.items[cards[n]].rect)
        }
        if s["chat"] as? Bool == true {
            let input = c.chat.input
            return input.convert(NSPoint(x: input.bounds.midX, y: input.bounds.midY), to: nil)
        }
        return nil
    }

    /// 12 12 (I9b): whether the window's hit test at the place reaches the view the step names (a place another view
    /// covers, as the chat panel over the board, is not found)
    func pointerReaches(_ s: [String: Any], _ at: NSPoint) -> Bool {
        guard let cv = c.window.contentView, let sv = cv.superview, let v = cv.hitTest(sv.convert(at, from: nil)) else { return false }
        let want: [NSView]
        if s["part"] != nil || s["blank"] != nil || s["item"] != nil || s["vrow"] != nil || s["card"] != nil { want = [c.code.spec.canvas] }
        else if s["gutter"] as? Bool == true {
            // the line numbers' column takes no hit itself (Gutter.hitTest): the code pane under it
            return v === c.code && !c.code.gutter.isHidden && c.code.gutter.frame.contains(c.code.convert(at, from: nil))
        }
        else if s["line"] != nil || s["below"] != nil { want = [c.code.scroll] }
        else if s["row"] != nil || s["rowKind"] != nil { want = [c.nav.outline] }
        else if s["tab"] != nil { want = [c.code.tabStrip] }
        else { want = [c.chat] }
        return want.contains { v.isDescendant(of: $0) }
    }

    /// 12 12 (I9b): what is selected now: the board's or the part page's selection (verifySelection), else the code
    /// page's lines (⇧Y's count), and the left list's row
    func selNow() -> String {
        var what = "-"
        if c.vPage != nil {
            switch c.verifySelection() {
            case .part(let p), .caller(let p), .head(let p): what = "part:" + p.name
            case .row(let p, let r): what = "row:" + p.name + "/" + r.title
            case .code(let rel, let l): what = "code:\(rel):\(l)"
            case .group: what = "group"
            case .fold: what = "fold"
            case .none: what = "none"
            }
        } else if let d = c.code.current, d.visual == nil, !d.fileLine.isEmpty {
            let (a, b) = c.chatSelectedLines(d)
            what = "lines:\(a)-\(b)"
        } else if let v = c.code.current?.visual, let i = v.sel {
            what = "item:" + v.items[i].title
        }
        return what + " nav=" + jsonString(c.nav.selected?.rel ?? "-")
    }

    /// 12 14 (T-WH): a mouse event at p (the window's points), made and not posted
    func wheelMouse(_ type: NSEvent.EventType, at p: NSPoint) -> NSEvent? {
        NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: 0, windowNumber: c.window.windowNumber,
                           context: nil, eventNumber: 0, clickCount: type == .mouseMoved ? 0 : 1, pressure: type == .mouseMoved ? 0 : 1)
    }
    /// 12 14 (T-WH): VWHEEL <name> open cards sel sent band beep panel draws moves text: the cards up (1) or not, their
    /// number, the card chosen (1, 2, …), the entries sent so far, the band's note, the beeps, the chat panel open, the
    /// cards drawn again for a change of the card chosen, the window's acceptsMouseMovedEvents, the input's text
    /// I7 (T-TK): chat.talk's state after a step
    func talkLine(_ name: String) {
        let t = c.talkState, r = t.run, ch = c.chat
        let band = t.band.superview == nil ? "-" : jsonString(t.band.text)
        let focus = c.window.firstResponder === ch.input ? "input" : "page"
        say("TALK \(name) run=\(r == nil ? 0 : r!.listening ? 1 : 2) active=\(c.chatTalkActive ? 1 : 0) waiting=\(t.waiting == nil ? 0 : 1)"
            + " sent=\(ch.historyOrder.count) band=\(band) beep=\(t.beeps) refused=\(t.refused) panel=\(c.chatOpen ? 1 : 0) focus=\(focus)"
            + " text=\(jsonString(ch.input.string)) outs=\(jsonString(c.lastOuts.map(\.line).joined(separator: "; ")))")
    }

    func wheelLine(_ name: String) {
        let w = c.chatWheel, ch = c.chat
        let band = c.chatWheelNote.flatMap { $0.isEmpty ? nil : $0 }
        say("VWHEEL \(name) open=\(w == nil ? 0 : 1) cards=\(w?.lines.count ?? 0) sel=\(w?.sel.map { String($0 + 1) } ?? "-") sent=\(ch.historyOrder.count)"
            + " band=\(band.map(jsonString) ?? "-") beep=\(c.chatWheelBeeps) panel=\(c.chatOpen ? 1 : 0) draws=\(c.chatWheelView.draws)"
            + " moves=\(c.window.acceptsMouseMovedEvents ? 1 : 0) text=\(jsonString(ch.input.string))")
    }

    /// "send" or "canned<n>" (1, 2, …)
    func chatButton(_ which: String) -> ChatButton? {
        if which == "send" { return c.chat.sendButton }
        guard which.hasPrefix("canned"), let n = Int(which.dropFirst(6)), c.chat.cannedButtons.indices.contains(n - 1) else { return nil }
        return c.chat.cannedButtons[n - 1]
    }

    /// C25 (6i): the kinds of the rail's rows in order, a run of one kind once ("header,decl")
    func railKinds() -> String {
        var ks: [String] = []
        for it in c.rail.nav.roots where ks.last != "\(it.k)" { ks.append("\(it.k)") }
        return ks.joined(separator: ",")
    }

    /// 12 12.6: the font and colour over the range the last add put in: "font=Fonts.ui 12.5 fg=Pal.fg" when they are
    /// the input's own; else the first odd run's font name and size (a fallback run, all non-ASCII at Fonts.ui's size,
    /// is not odd), "-" when a run has no font, and the colour's value when it is not Pal.fg ("-" when there is none)
    func placeLook() -> String {
        // the font: Fonts.ui over the range, but for runs AppKit's font fixing gave a fallback (characters Fonts.ui does not
        // have, as （): such a run is all non-ASCII, at Fonts.ui's size. "-" when a run has none, else the odd font's name
        let r = c.chatPlaceLast, s = c.chat.input.textStorage
        guard let s, r.length > 0, NSMaxRange(r) <= s.length else { return "font=- fg=-" }
        var fs: String?, cs: String?
        s.enumerateAttribute(.font, in: r) { v, run, _ in
            guard fs == nil else { return }
            guard let f = v as? NSFont else { fs = "-"; return }
            if f == Fonts.ui { return }
            let ascii = (s.string as NSString).substring(with: run).unicodeScalars.contains { $0.isASCII }
            if ascii || f.pointSize != Fonts.ui.pointSize { fs = "\(f.fontName) \(f.pointSize)" }
        }
        s.enumerateAttribute(.foregroundColor, in: r) { v, _, _ in
            guard cs == nil else { return }
            guard let col = v as? NSColor else { cs = "-"; return }
            if col != Pal.fg { cs = col.description }
        }
        return "font=\(fs ?? "Fonts.ui \(Fonts.ui.pointSize)") fg=\(cs ?? "Pal.fg")"
    }

    /// select the display lines of the file lines a…b in the open file
    func chatSelectLines(_ a: Int, _ b: Int) {
        guard let d = c.code.current, !d.fileLine.isEmpty else { return }
        let idx = d.fileLine.indices.filter { Int(d.fileLine[$0]) >= a && Int(d.fileLine[$0]) <= b }
        guard let f = idx.first, let l = idx.last else { return }
        let r0 = d.lineRange(f), r1 = d.lineRange(l)
        c.code.text.setSelectedRange(NSRange(location: r0.location, length: NSMaxRange(r1) - r0.location))
    }

    /// T-UI-7: a list of 1, 6 and 12 rows put where the three lists that open downward go (bottomListFrame)
    func chatLists() {
        for n in [1, 6, 12] {
            let o = Overlay(kind: "bind", title: "list", withInput: false, hintText: "")
            o.setItems((0..<n).map { i in OverlayItem(title: NSAttributedString(string: "\(i)")) {} })
            c.present(o)
            o.frame = c.bottomListFrame(o, rows: n)
            say("CHAT list rows=\(n) top=\(chatN(o.frame.minY)) bottom=\(chatN(o.frame.maxY)) limit=\(chatN(c.split.frame.maxY - 16)) root=\(chatN(c.root.bounds.height))")
            c.closeOverlay()
        }
    }
}

/// C25 (6k): a session's last edit in a project's summary of the sessions, in memory ("yyyy-MM-dd HH:mm", local time)
func chatTouchSet(_ p: Project, _ sid: String, _ at: String) {
    let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm"
    if p.ai == nil { p.ai = AIChanges(day: Date(), edits: [], fellBack: false, filesScanned: 0, transcriptDir: "") }
    var t = p.ai?.touch[sid] ?? VSessionTouch()
    t.last = f.date(from: at) ?? .distantPast
    p.ai?.touch[sid] = t
}

/// I5: the scenario's clock of the numbers (seconds)
nonisolated(unsafe) var chatSlotT: TimeInterval = 0
nonisolated(unsafe) var feedT: TimeInterval = 0        // I10: the feed's clock in a scenario

extension MainController {
    /// I5: SLOTS <tag> now= prev= project= pending= target= open= focus= typing= beeps= enters= page= replied= squares= rows=
    func slotsLine(_ tag: String) -> String {
        let sq = header.slots.items.map { "\($0.n):\($0.state)\($0.chosen ? "*" : "")" }.joined(separator: ",")
        // I5b (13): the rows as the list draws them (renderTargets' items of a session; "~" before one that cannot be picked)
        let rows = (chat.targetPopup.menu?.items ?? []).compactMap { it -> String? in
            guard let id = it.representedObject as? String, id != ChatPanel.newSessionItem else { return nil }
            return (it.isEnabled ? "" : "~") + it.title.trimmingCharacters(in: .whitespaces)
        }.joined(separator: "|")
        let rep = slotReplied.map { String($0.prefix(8)) }.sorted().joined(separator: ",")
        let page = code.current.map { d in code.docs.contains { $0 === d } ? "\(d.rel):\(caretFileLine())" : d.title } ?? "-"
        return "SLOTS \(tag) now=\(slotNow.map(String.init) ?? "-") prev=\(slotPrev.map(String.init) ?? "-") project=\(current?.name ?? "-")"
            + " pending=\(pendingProject?.name ?? "-") target=\(chat.target.map { String($0.prefix(8)) } ?? "-") open=\(chatOpen ? 1 : 0)"
            + " focus=\(focus) typing=\(chatTyping ? 1 : 0) beeps=\(slotBeeps) enters=\(placesEnters) page=\(page) replied=\(rep.isEmpty ? "-" : rep)"
            + " squares=\(sq.isEmpty ? "-" : sq) rows=\(jsonString(rows))"
    }
}

/// the menu chatStep's linkMenu showed last (menuPick chooses from it)
var chatMenuShown: NSMenu?

/// 12 4.9: a bubble's links in order: (URL, its first character); all: also those that do not open (urlKey only)
func chatLinks(_ tv: NSTextView, all: Bool = false) -> [(URL, Int)] {
    guard let st = tv.textStorage else { return [] }
    var out: [(URL, Int)] = []
    var end = -1                                      // where the last link's run ended: a run right after it, same URL, is it
    st.enumerateAttribute(all ? ChatMarkdown.urlKey : .link, in: NSRange(location: 0, length: st.length)) { v, r, _ in
        guard let u = v as? URL else { return }
        if !(out.last?.0 == u && r.location == end) { out.append((u, r.location)) }
        end = r.location + r.length
    }
    return out
}

/// 12 4.8, 8.2: a bubble's text as lines: one per stretch of the same kind, color, background, link, block and indent
/// (the font is the stretch's first: the system's stand-in fonts for Japanese split the runs, not the stretch), its
/// paragraph's end left out; then the tables, and the links and Foundation's "⸻" counted (it never stays)
func chatMDLines(_ tv: NSTextView) -> [String] {
    guard let st = tv.textStorage else { return [] }
    let pal: [(NSColor, String)] = [(Pal.fg, "fg"), (Pal.comment, "comment"), (Pal.type, "type"), (Pal.chip, "chip"), (Pal.bg, "bg"),
                                    (Pal.chromeLine, "chromeLine"), (Pal.wait, "wait")]
    func name(_ c: Any?) -> String {
        guard let c = c as? NSColor else { return "-" }
        return pal.first { $0.0 === c }?.1 ?? "other"
    }
    func font(_ f: Any?, _ slant: Bool) -> String {
        guard let f = f as? NSFont else { return "-" }
        let t = NSFontManager.shared.traits(of: f)
        return "\(f.isFixedPitch ? "mono" : "sys") \(chatN(f.pointSize)) \(t.contains(.boldFontMask) ? "bold" : "regular")"
            + (t.contains(.italicFontMask) || slant ? " italic" : "")
    }
    func align(_ a: NSTextAlignment) -> String { a == .center ? "c" : a == .right ? "r" : a == .justified ? "j" : "l" }
    var stretches: [(key: String, font: String, text: String)] = []
    var tables: [ChatMarkdown.Table] = []
    var headPlain = Set<ObjectIdentifier>()           // a table with a head cell not drawn bold
    st.enumerateAttributes(in: NSRange(location: 0, length: st.length)) { a, r, _ in
        let ps = a[.paragraphStyle] as? NSParagraphStyle
        if let t = a[ChatMarkdown.tableKey] as? ChatMarkdown.Table {
            if !tables.contains(where: { $0 === t }) { tables.append(t) }
            if (ps?.textBlocks.last as? NSTextTableBlock)?.startingRow == 0, let f = a[.font] as? NSFont,
               !NSFontManager.shared.traits(of: f).contains(.boldFontMask) { headPlain.insert(ObjectIdentifier(t)) }
        }
        guard let kind = a[ChatMarkdown.kindKey] as? String else { return }
        var k = "CHAT md \(kind)"
        var tail = " fg=\(name(a[.foregroundColor])) bg=\(name(a[.backgroundColor]))"
        if let b = ps?.textBlocks.last {
            if let tb = b as? NSTextTableBlock {
                tail += " cell=\(tb.startingRow),\(tb.startingColumn) align=\(align(ps!.alignment)) border=\(name(tb.borderColor(for: .minX)))"
                    + " pad=\(chatN(tb.width(for: .padding, edge: .minX)))"
            } else if kind == "rule" {
                tail += " line=\(name(b.borderColor(for: .maxY))) width=\(chatN(b.width(for: .border, edge: .maxY)))"
            } else {
                tail += " block=\(name(b.backgroundColor))"
            }
        }
        if let ps, ps.headIndent > 0 { tail += " indent=\(chatN(ps.firstLineHeadIndent)),\(chatN(ps.headIndent))" }
        if a[.strikethroughStyle] != nil { tail += " strike=1" }
        if let u = a[.link] as? URL { tail += " link=\(jsonString(u.absoluteString))" }
        else if let u = a[ChatMarkdown.urlKey] as? URL { tail += " url=\(jsonString(u.absoluteString)) link=-" }
        k += tail
        let text = (st.string as NSString).substring(with: r)
        if let last = stretches.last, last.key == k { stretches[stretches.count - 1].text += text }
        else { stretches.append((k, font(a[.font], ((a[.obliqueness] as? NSNumber)?.doubleValue ?? 0) > 0), text)) }
    }
    var out: [String] = []
    for s in stretches {
        var t = s.text
        while let l = t.unicodeScalars.last, ChatMarkdown.isParagraphEnd(l) { t.unicodeScalars.removeLast() }   // LF and U+2029 (J1f)
        if t.isEmpty { continue }                      // a paragraph's end alone (an empty cell)
        let parts = s.key.split(separator: " ", maxSplits: 3).map(String.init)   // "CHAT" "md" kind rest
        out.append("\(parts[0]) \(parts[1]) \(parts[2]) text=\(jsonString(t)) font=\(s.font) \(parts.count > 3 ? parts[3] : "")")
    }
    // J1c: each table's cells, one per paragraph with its table block (an empty cell is its own empty paragraph)
    var cells: [ObjectIdentifier: Set<String>] = [:]
    let ns = st.string as NSString
    ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: [.byParagraphs, .substringNotRequired]) { _, _, er, _ in
        guard er.location < st.length, let t = st.attribute(ChatMarkdown.tableKey, at: er.location, effectiveRange: nil) as? ChatMarkdown.Table,
              let tb = (st.attribute(.paragraphStyle, at: er.location, effectiveRange: nil) as? NSParagraphStyle)?.textBlocks.last as? NSTextTableBlock
        else { return }
        cells[ObjectIdentifier(t), default: []].insert("\(tb.startingRow),\(tb.startingColumn)")
    }
    for t in tables {
        out.append("CHAT md table rows=\(t.rows) cols=\(t.cols) cells=\(cells[ObjectIdentifier(t)]?.count ?? 0) align=\(t.align.map(align).joined(separator: ",")) head=\(headPlain.contains(ObjectIdentifier(t)) ? "plain" : "bold")")
    }
    out.append("CHAT md end rule-glyph=\(st.string.components(separatedBy: "⸻").count - 1) links=\(chatLinks(tv).count)")
    return out
}
