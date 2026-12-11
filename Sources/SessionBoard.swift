import AppKit

// I6 (I-fps-design P2, docs/verify/03 15.8): the session list while session.board is held (fps: Tab held 0.25 s, a pair
// with focus.next; classic has no key).
//   - Up while held. Closed by that press's release (bound to the list it opened: a list closed before, or one opened
//     after, is left alone), Esc, a click on the scrim, the window going away or ⌘ added (both come as HOLD up).
//   - Rows: the numbered sessions by number (an ended or gone one in its place, 終了), then the others by state
//     (回答待ち・許可待ち, 返事あり, 作業中, 待機; viz's order within one). No factory's, no ended one without a number.
//     viz never read (--no-viz too): the numbered ones only, by number and name, the state —.
//   - Made when it opens and again after each read of viz (slotsVizRead) while it is up; nothing while it is closed (no
//     timer, no new query).
//   - Not movable: it is up only while a key is held, as I12's cards (03 15.8).

/// one row of the session list
struct SessionBoardRow: Equatable {
    let sid: String
    let number: Int?
    let name: String
    /// SlotStrip's state for the square's colour (work, wait, reply, idle, gone; gone too when viz was never read)
    let state: String
    /// the state's word (作業中, 回答待ち, 許可待ち, 返事あり, 待機, 終了; — when viz was never read)
    let word: String
    /// the session's project's folder name ("" when not known)
    let project: String
    /// the file it wrote last ("" when not known)
    let file: String
}

extension VText {
    static let boardTitle = "セッション"
    static let boardOffline = "viz につながりません（前に読んだ状態です）"
    /// a state's word (question: the session waits on a question to the person, not on a permission)
    static func boardWord(_ state: String, question: Bool) -> String {
        switch state {
        case "work": return "作業中"
        case "wait": return question ? "回答待ち" : "許可待ち"
        case "reply": return "返事あり"
        case "idle": return "待機"
        default: return "終了"
        }
    }
}

extension MainController {
    func boardSay(_ s: String) { if scenarioRunning { say("BOARD " + s) } }

    // MARK: opening and closing (03 15.8)

    /// session.board's press (HOLD down, or LONG on Tab shared with focus.next): on the page only (the key input holds
    /// there only). While talking only a beep. Else a run of ⇧W ⇧S ends first (what it stopped on opens, as for I12's
    /// cards), a project or app switch waiting loads now (present drops one waiting: I4b), then the list. held false
    /// (session.list, 15.11): no release closes it, only overlay.close, a choice or a click beside it
    func sessionBoardBegin(held: Bool = true) {
        guard overlay == nil, confirm == nil else { return }
        if chatTalkActive { talkState.refused += 1; talkState.beeps += 1; slotBeep(); boardSay("open refused=talking"); return }
        fileStepInterrupt(keep: true)
        switchSettle.flush()
        let o = Overlay(kind: "sessions", title: VText.boardTitle, withInput: false, hintText: held ? KeyHints.sessionBoard : KeyHints.sessionList)
        o.preferredWidth = 900
        o.fitsRows = true
        o.pickOnClick = true
        o.hoverSelects = true
        o.cell = { [weak self] t, r in self?.sessionBoardCell(t, r) ?? NSView() }
        o.onDismiss = { [weak self] in self?.sessionBoardDismissed() }
        sessionBoardNote = nil
        sessionBoardWhy = "close"
        // the first responder now, before present (its closeOverlay moves it by focus, which a click into the right
        // column or the left list does not change)
        sessionBoardFirst = window.firstResponder
        sessionBoardFill(o, keep: chat.target)
        present(o)
        sessionBoardOpened = held ? o : nil
        boardSay("open " + sessionBoardLine())
    }

    /// session.board's end (HOLD up, HOLD cancel): the list its press opened, when that one is still up
    func sessionBoardEnd() {
        guard let o = sessionBoardOpened else { boardSay("release none"); return }
        sessionBoardOpened = nil
        guard overlay === o else { boardSay("release none"); return }
        sessionBoardWhy = "release"
        closeOverlay()
    }

    /// closeOverlay's last call for the list, whatever closed it: the first responder of the opening given back (not
    /// when the focus went to the chat's input: the second press of a number; nor to a view gone or hidden); an
    /// assignment's words go on to the band (slotNote's line, until the next key), when nothing was chosen (I6b)
    func sessionBoardDismissed() {
        if focus != .chat, let r = sessionBoardFirst, let v = r as? NSView, v.window === window, !v.isHiddenOrHasHiddenAncestor {
            window.makeFirstResponder(v)
        }
        sessionBoardFirst = nil
        let n = sessionBoardNote
        sessionBoardNote = nil
        if let n, n.band { vSlotNote = (n.text, n.warn); updateStatus() }
        boardSay("close why=\(sessionBoardWhy) focus=\(sessionBoardFocus())")
    }

    /// where the first responder is (the scenario's line)
    func sessionBoardFocus() -> String {
        let r = window.firstResponder
        if r === rail.nav.outline { return "rail" }
        if r === nav.outline { return "nav" }
        if r === code.text || r === code.spec.canvas || r === code.focusView { return "code" }
        if let v = r as? NSView, v.isDescendant(of: chat) { return "chat" }
        return "other"
    }

    // MARK: the keys in the list (03 15.8)

    /// overlay.slotN: session.slotN's press. Chosen (true), the list closes at once: the switch it starts comes due in
    /// 0.3 s and looks for a list up then (switchBlocked). The second press into the input closes it too (the focus is
    /// there). An empty number keeps it up, slotPress's words on the note line (talking does not come here: the list
    /// does not open then)
    func sessionBoardDigit(_ n: Int, why: String = "number") {
        let before = chat.target
        defer { followPicked(from: before) }               // later-a A6: as the number key (perform's followPerformed)
        if slotPress(n) || slots.slots[n] != nil { sessionBoardChosen(why); return }
        if let t = vSlotNote { sessionBoardNote = (t.text, t.warn, false); sessionBoardShowNote() }
    }

    /// overlay.assignN: the row chosen given number N, as session.assignN gives the chat's target (its words and
    /// refusals); the list stays up and is made again, the row kept by its session. Its words stay on the note line
    /// (the next key does not take them) and go on to the band when the list closes
    func sessionBoardAssign(_ n: Int) {
        guard let o = overlay, o.kind == "sessions" else { return }
        let r = o.table.selectedRow
        guard r >= 0, r < sessionBoardRows.count else { slotBeep(); boardSay("assign \(n) none"); return }
        slotAssign(n, session: sessionBoardRows[r].sid)
        if let t = vSlotNote { sessionBoardNote = (t.text, t.warn, true) }
        sessionBoardRefresh()
    }

    /// overlay.pick (e, Return) and a click: the row's session, then the list closed (as a number). A numbered one as
    /// its number; another as ⇧Q chooses one (no number now)
    func sessionBoardPick(_ row: SessionBoardRow) {
        if let n = row.number { sessionBoardDigit(n, why: "pick"); return }
        let before = chat.target
        defer { followPicked(from: before) }               // later-a A6
        if chatTalkActive { talkState.refused += 1; talkState.beeps += 1; slotBeep(); slotSay("pick refused=talking"); return }
        if slotNow != nil { slotPrev = slotNow }
        slotNow = nil
        slotLastPress = nil
        slotChoose(row.sid, number: nil, remembered: nil)
        sessionBoardChosen("pick")
    }

    /// I6b: a choice closes the list (a number, its second press, e, Return, a click). What the choice said stays on
    /// the band (an ended session, viz not reached, no project): an assignment's words go on to it only when the list
    /// closes with nothing chosen (sessionBoardDismissed)
    func sessionBoardChosen(_ why: String) {
        guard overlay?.kind == "sessions" else { return }
        sessionBoardWhy = why
        sessionBoardNote?.band = false
        closeOverlay()
    }

    // MARK: the rows (03 15.8)

    /// the list made again while it is up (after a read of viz, an assignment), the row chosen kept by its session
    func sessionBoardRefresh() {
        guard let o = overlay, o.kind == "sessions" else { return }
        let r = o.table.selectedRow
        sessionBoardFill(o, keep: r >= 0 && r < sessionBoardRows.count ? sessionBoardRows[r].sid : nil)
        o.frame = overlayFrame(o)
        boardSay("made " + sessionBoardLine())
    }

    func sessionBoardShowNote() {
        guard let o = overlay, o.kind == "sessions" else { return }
        o.setNote(sessionBoardNote?.text, warn: sessionBoardNote?.warn ?? false)
        o.frame = overlayFrame(o)
    }

    func sessionBoardFill(_ o: Overlay, keep: String?) {
        let rows = sessionBoardRowsNow()
        sessionBoardRows = rows
        // viz not reached now, read before: its last lists, said on the first line (never read: no line, the state —)
        o.setLead(viz.ok || viz.fetchedAt == nil ? nil : VText.boardOffline)
        o.setNote(sessionBoardNote?.text, warn: sessionBoardNote?.warn ?? false)
        o.setItems(rows.map { r in OverlayItem(title: NSAttributedString(string: r.name), height: 26) { [weak self] in self?.sessionBoardPick(r) } })
        if let k = keep, let i = rows.firstIndex(where: { $0.sid == k }) { o.select(i) }
    }

    /// the rows from viz's last read lists (kept while it is not reached), slots.json's numbers, the current project's
    /// AI changes and the main agents' targets
    func sessionBoardRowsNow() -> [SessionBoardRow] {
        let v = viz
        let read = v.fetchedAt != nil
        let factory = Set(v.projects.filter { $0.factory }.map { $0.id })
        let cur = current
        // the current project's AI changes: each session's last written file, in one pass
        var last: [String: (time: Date, rel: String)] = [:]
        for e in cur?.ai?.edits ?? [] {
            guard let rel = e.rel else { continue }
            if let had = last[e.session], had.time > e.time { continue }
            last[e.session] = (e.time, rel)
        }
        func row(_ sid: String, _ n: Int?, _ s: VizSession?, _ sl: VSlot?) -> SessionBoardRow {
            let name = Self.boardText(slotEndedName(sid, s: s, remembered: sl))
            // never read: the number and the name, the state —, the square as the heading's then (slotState's gone)
            guard read else { return SessionBoardRow(sid: sid, number: n, name: name, state: "gone", word: "—", project: "", file: "") }
            let pid = s.flatMap { $0.projectId.isEmpty ? nil : $0.projectId } ?? sl?.project ?? ""
            let root = v.projects.first { $0.id == pid }?.root ?? projects.first { $0.id == pid }?.root ?? ""
            // I13w-b: the project column: the project its number moves to (sessionProject, nothing added to the list)
            let proot = sessionProject(s, remembered: sl, add: false)?.root ?? root
            let state = sessionBoardState(sid, s)
            // 回答待ち or 許可待ち as the heading tells them: the session's waitingFor, else its waiting agent's waitingOn
            let wf = s?.waitingFor ?? ""
            let question = !wf.isEmpty ? wf == "question" : v.agents.contains { $0.sessionId == sid && $0.state == "waiting" && $0.waitingOn == "question" }
            var file = ""
            if let c = cur, !pid.isEmpty, pid == c.id { file = last[sid]?.rel ?? "" }
            else if let t = v.agents.first(where: { $0.id == sid })?.target { file = Self.sessionBoardFile(t, root: root) }
            return SessionBoardRow(sid: sid, number: n, name: name, state: state, word: VText.boardWord(state, question: question),
                                   project: proot.isEmpty ? "" : Self.boardText((proot as NSString).lastPathComponent), file: Self.boardText(file))
        }
        var out: [SessionBoardRow] = []
        var numbered: Set<String> = []
        for n in 1...10 {
            guard let sl = slots.slots[n] else { continue }
            let s = v.session(sl.session)
            if let s, factory.contains(s.projectId) { continue }
            numbered.insert(sl.session)
            out.append(row(sl.session, n, s, sl))
        }
        guard read else { return out }
        let rank = ["wait": 0, "reply": 1, "work": 2, "idle": 3]
        let rest = v.sessions.enumerated().compactMap { i, s -> (Int, Int, SessionBoardRow)? in
            guard vIsUUID(s.id), s.status != "ended", !factory.contains(s.projectId), !numbered.contains(s.id) else { return nil }
            numbered.insert(s.id)                          // a session listed twice is one row
            let r = row(s.id, nil, s, nil)
            return (rank[r.state] ?? 4, i, r)
        }
        return out + rest.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map { $0.2 }
    }

    /// slotState's rules on viz's last read lists (sessions, agents, slotReplied), not only while it is reached (slotState
    /// gives gone for all then): work, wait, reply, idle, gone; while viz is reached, slotState's answer. A session whose
    /// agent waits waits too
    func sessionBoardState(_ sid: String, _ s: VizSession?) -> String {
        guard let s, s.status != "ended" else { return "gone" }
        if s.status == "waiting" || viz.agents.contains(where: { $0.sessionId == sid && $0.state == "waiting" }) { return "wait" }
        if s.status == "busy" { return "work" }
        if slotReplied.contains(sid) { return "reply" }
        return "idle"
    }

    /// a main agent's target as the session's project's root shows it. viz writes it (jsonui-cli viz robots._rel) relative
    /// to the root of the session's project when the file is under it, else the absolute path with the home as ~. So: a
    /// relative one as it is (one going up: its name); an absolute one or one under ~, relative to the root when under
    /// it, else its name
    static func sessionBoardFile(_ t: String, root: String) -> String {
        let name = (t as NSString).lastPathComponent
        if t.hasPrefix("/") || t.hasPrefix("~") {
            guard !root.isEmpty else { return name }
            let abs = Viz.expand(t)
            for (a, r) in [(abs, root), (realPath(abs) ?? abs, realPath(root) ?? root)] where a != r && vUnder(a, r) {
                return String(a.dropFirst(r.hasSuffix("/") ? r.count : r.count + 1))
            }
            return name
        }
        if t.isEmpty || t.split(separator: "/").contains("..") { return name }
        return t
    }

    /// a name or a path on one line: the characters chatClean leaves, with a tab or a line break as a space
    static func boardText(_ s: String) -> String {
        chatClean(s).replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\t", with: " ")
    }

    func sessionBoardCell(_ t: NSTableView, _ r: Int) -> NSView {
        let v = (t.makeView(withIdentifier: .init("sb"), owner: nil) as? SessionBoardCell) ?? { let c = SessionBoardCell(); c.identifier = .init("sb"); return c }()
        if r < sessionBoardRows.count { v.show(sessionBoardRows[r], chosen: sessionBoardRows[r].number.map { $0 == slotNow } ?? false) }
        return v
    }

    /// the scenario's line: up, the row chosen, the width, the first line, the note line, the rows ("n|name|word|project|file")
    func sessionBoardLine() -> String {
        guard let o = overlay, o.kind == "sessions" else { return "up=0" }
        let rows = sessionBoardRows.map { r in [r.number.map(Self.slotDigit) ?? "-", r.name, r.word, r.project, r.file].joined(separator: "|") }
        let j = (try? JSONSerialization.data(withJSONObject: rows, options: [.withoutEscapingSlashes])).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        return "up=1 sel=\(o.table.selectedRow) w=\(Int(o.frame.width)) lead=\(jsonString(o.lead.isHidden ? "" : o.lead.stringValue))"
            + " note=\(jsonString(o.note.isHidden ? "" : o.note.stringValue)) rows=\(j)"
    }
}

/// a row of the session list: the number's square (as the heading's, SlotSquare), the name (cut at its end), the
/// state's word, the project's folder, the last written file (cut in its middle)
final class SessionBoardCell: NSView {
    let square = SlotSquare(frame: NSRect(x: 8, y: 4, width: SlotStrip.side, height: SlotStrip.side))
    let name = NSTextField(labelWithString: ""), word = NSTextField(labelWithString: ""),
        project = NSTextField(labelWithString: ""), file = NSTextField(labelWithString: "")
    override var isFlipped: Bool { true }
    init() {
        super.init(frame: .zero)
        addSubview(square)
        for l in [name, word, project, file] {
            l.font = Fonts.ui
            l.maximumNumberOfLines = 1
            l.lineBreakMode = .byTruncatingTail
            addSubview(l)
        }
        file.lineBreakMode = .byTruncatingMiddle
        name.textColor = Pal.fg; project.textColor = Pal.comment; file.textColor = Pal.fg
    }
    required init?(coder: NSCoder) { fatalError() }
    /// the square's click is the row's (the table chooses and picks), not the heading's
    override func hitTest(_ p: NSPoint) -> NSView? { super.hitTest(p) == nil ? nil : self }

    func show(_ r: SessionBoardRow, chosen: Bool) {
        square.isHidden = r.number == nil
        if let n = r.number { square.item = SlotStrip.Item(n: n, state: r.state, chosen: chosen, tip: ""); square.needsDisplay = true }
        name.stringValue = r.name
        word.stringValue = r.word
        word.textColor = ["work", "wait", "reply"].contains(r.state) ? SlotStrip.color(r.state) : Pal.comment
        project.stringValue = r.project
        file.stringValue = r.file
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let w = bounds.width, h: CGFloat = 17, y = (bounds.height - 17) / 2
        let x0: CGFloat = 34, wordW: CGFloat = 72
        let projW = min(160, max(80, (w - x0) * 0.18))
        let nameW = max(80, (w - x0 - wordW - projW) * 0.42)
        name.frame = NSRect(x: x0, y: y, width: nameW, height: h)
        word.frame = NSRect(x: x0 + nameW + 8, y: y, width: wordW - 8, height: h)
        project.frame = NSRect(x: x0 + nameW + wordW, y: y, width: projW - 8, height: h)
        file.frame = NSRect(x: x0 + nameW + wordW + projW, y: y, width: max(40, w - (x0 + nameW + wordW + projW) - 10), height: h)
    }
}
