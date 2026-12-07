import AppKit

// I5 (I-fps-design 3.3, docs/verify/03 15.6): the sessions' numbers, as a FPS's weapons.
//   - <state-dir>/slots.json: {"version": 1, "slots": {"1": {"session", "project", "name", "at"}}}. Written whole (temp
//     file, then rename) at each assignment. A file that cannot be read, or has a newer version, is left alone for the
//     run (nothing read from it, not written over, no notice), as prefs.json; an item whose session is not a UUID is
//     dropped. In a scenario it is read and written only when --state-dir is on the command line.
//   - session.assignN: the chat's target to number N (one number a session). session.slotN: that session's project
//     (through I4's switch: pressed in a row, only the last loads), its target, the panel opened (the focus stays on
//     the page); the same number again within 0.4 s: into the input. session.previous (q) and session.nextWaiting (⇧Q).
//   - 返事あり: busy at the last read of viz and idle now; it goes when the session is chosen, or is the open panel's
//     target with the window in front.

/// one number's session
struct VSlot: Equatable {
    var session: String
    var project: String
    var name: String
    var at: String
}

final class VSlotsStore {
    let path: String
    let dir: String
    let enabled: Bool
    private(set) var locked = false
    /// what the start read gave ("missing", "ok", "unreadable", "newer", "off")
    private(set) var readAs = "off"
    /// by number, 1 … 10
    private(set) var slots: [Int: VSlot] = [:]

    init(dir: String, enabled: Bool) {
        self.dir = dir; self.path = dir + "/slots.json"; self.enabled = enabled
        guard enabled else { return }
        guard let d = FileManager.default.contents(atPath: path) else {
            readAs = FileManager.default.fileExists(atPath: path) ? "unreadable" : "missing"
            locked = readAs == "unreadable"
            return
        }
        guard let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
              let v = j["version"] as? Int, let all = j["slots"] as? [String: Any] else { readAs = "unreadable"; locked = true; return }
        guard v <= 1 else { readAs = "newer"; locked = true; return }
        readAs = "ok"
        var seen: Set<String> = []
        for n in 1...10 {
            guard let x = all[String(n)] as? [String: Any], let sid = x["session"] as? String, vIsUUID(sid), !seen.contains(sid) else { continue }
            seen.insert(sid)
            slots[n] = VSlot(session: sid, project: x["project"] as? String ?? "", name: x["name"] as? String ?? "", at: x["at"] as? String ?? "")
        }
    }

    func number(of sid: String) -> Int? { slots.first { $0.value.session == sid }?.key }

    /// n's session (nil: empty), the session's other number emptied; written at once
    func set(_ n: Int, _ s: VSlot?) {
        if let s { for (k, v) in slots where v.session == s.session && k != n { slots[k] = nil } }
        slots[n] = s
        save()
    }

    private func save() {
        guard enabled, !locked else { return }
        var all: [String: Any] = [:]
        for (n, s) in slots { all[String(n)] = ["session": s.session, "project": s.project, "name": s.name, "at": s.at] }
        guard var data = try? JSONSerialization.data(withJSONObject: ["version": 1, "slots": all], options: [.sortedKeys]) else { return }
        data.append(10)
        writeStateFile(data, path, dir: dir)
    }
}

extension VText {
    static let slotNoTarget = "先にチャットの送り先を選んでください。"
    static func slotReplaced(_ n: Int, _ name: String, _ old: String) -> String { "\(n) 番を \(name) に替えました（前は \(old)）。" }
    static func slotMoved(_ name: String, _ from: Int, _ to: Int) -> String { "\(name) を \(from) 番から \(to) 番に移しました。" }
    /// I5b (5): moved, and the number had another session
    static func slotMovedOver(_ name: String, _ from: Int, _ to: Int, _ old: String) -> String {
        "\(name) を \(from) 番から \(to) 番に移しました（前の \(to) 番は \(old)）。"
    }
    /// I5b: a number that was empty
    static func slotAssigned(_ n: Int, _ name: String) -> String { "\(n) 番に \(name) を割り当てました。" }
    static let slotNoViz = "viz につながりません。"
    /// "3 番は空いています。⌥3 で今の送り先をこの番号に割り当てられます。" (the second sentence only when assignN has a key)
    static func slotEmpty(_ n: Int, assignKey: String?) -> String {
        "\(n) 番は空いています。" + (assignKey.map { "\($0) で今の送り先をこの番号に割り当てられます。" } ?? "")
    }
    static func slotEnded(_ n: Int, _ name: String) -> String { "\(n) 番のセッション（\(name)）は終わっています。" }
    static let slotNoProject = "このセッションのフォルダは CodeView のプロジェクトにありません。送り先だけ替えました。"
    static func slotWaiting(_ n: Int, _ m: Int) -> String { "回答待ち \(n) / \(m)" }
    static func slotReplied(_ n: Int, _ m: Int) -> String { "返事あり \(n) / \(m)" }
    /// the status bar's left end while the chat input has the focus (chat.leave's key; without one, 入力中 alone)
    static var typing: String { KeyText.fill("入力中 · «chat.leave» で戻る") ?? "入力中" }
}

extension MainController {
    /// the number shown for n (10 is the key 0)
    static func slotDigit(_ n: Int) -> String { n == 10 ? "0" : String(n) }

    func slotSay(_ s: String) { if scenarioRunning { say("SLOTS " + s) } }
    func slotBeep() { slotBeeps += 1; appBeep() }
    func slotNote(_ t: String, warn: Bool) { vSlotNote = (t, warn); updateStatus(); slotSay("note warn=\(warn ? 1 : 0) text=\(jsonString(t))") }

    /// the session's name as the chat shows it (its displayName, cleaned)
    func slotName(_ s: VizSession) -> String { chatClean(s.displayName) }

    // MARK: assigning (session.assignN)

    /// session: the session given a number (I6: the session list's row chosen); nil: the chat's target
    func slotAssign(_ n: Int, session: String? = nil) {
        if chatTalkActive { talkState.refused += 1; talkState.beeps += 1; slotBeep(); slotSay("assign \(n) refused=talking"); return }
        guard let sid = session ?? chat.target, current != nil else { slotBeep(); slotNote(VText.slotNoTarget, warn: true); slotSay("assign \(n) refused=no-target"); return }
        // I5d (1): the session as viz's last read list has it (kept while viz is not reached), not the chat's rows (a
        // gray row is made in the current project): not there, no project; its name as slotEndedName
        let s = viz.session(sid)
        let factory = Set(viz.projects.filter { $0.factory }.map { $0.id })
        if let s, factory.contains(s.projectId) { slotBeep(); slotSay("assign \(n) refused=factory"); return }
        let name = slotEndedName(sid, s: s, remembered: nil)
        let old = slots.slots[n], from = slots.number(of: sid)
        // I5b (6): the project only when viz's project or the folder decided it (3.3 1's 1 and 3), not the current one.
        // I5c (3): moved while viz is not reached (the gray row's session is made here): the project the number had
        var project = sessionProject(s, remembered: nil)?.id ?? ""
        if let from, let had = slots.slots[from], !viz.ok { project = had.project }
        if old?.session == sid { slotSay("assign \(n) same"); return }
        let f = ISO8601DateFormatter()
        slots.set(n, VSlot(session: sid, project: project, name: name, at: f.string(from: Date())))
        if let from, let old { slotNote(VText.slotMovedOver(name, from, n, old.name), warn: false) }
        else if let from { slotNote(VText.slotMoved(name, from, n), warn: false) }
        else if let old { slotNote(VText.slotReplaced(n, name, old.name), warn: false) }
        else { slotNote(VText.slotAssigned(n, name), warn: false) }
        slotSay("assign \(n) session=\(sid.prefix(8)) from=\(from.map(String.init) ?? "-") old=\(old.map { String($0.session.prefix(8)) } ?? "-")")
        if slotNow == from && from != nil { slotNow = n }
        if slotPrev == from && from != nil { slotPrev = n }
        feedBaseline(sid)                                  // I10 (15.9 1): its state now is its base
        feedDrop(n); if let from { feedDrop(from) }        // I10 (15.9 6): the rows of the number given and the one left
        slotsChanged()
    }

    // MARK: choosing (session.slotN, the heading's square, q, ⇧Q)

    /// session.slotN (and a click on the heading's square N, a row of I10's feed). True only when a session was chosen
    /// (not an empty number, a refusal while talking, nor the second press into the input)
    @discardableResult func slotPress(_ n: Int) -> Bool {
        if chatTalkActive { talkState.refused += 1; talkState.beeps += 1; slotBeep(); slotSay("press \(n) refused=talking"); return false }
        let t = inputClock()                               // I2's clock of the input (a scenario puts its own in)
        guard let sl = slots.slots[n] else {
            slotLastPress = (n, t)                         // I5c (1): an empty number is another number between two presses
            slotBeep()
            slotNote(VText.slotEmpty(n, assignKey: KeyAction.sessionAssign(n).flatMap { keymap.labelOf($0, .first) }), warn: true)
            slotSay("press \(n) empty"); return false
        }
        let again = slotLastPress.map { $0.n == n && t - $0.t <= 0.4 + 1e-9 } ?? false
        slotLastPress = (n, t)
        if again && slotNow == n {
            // 3.3: the second press within 0.4 s: into the input, the caret at its end
            if chatOpen { setFocus(.chat) } else { toggleChat() }
            chat.input.setSelectedRange(NSRange(location: (chat.input.string as NSString).length, length: 0))
            slotSay("press \(n) input"); return false
        }
        if slotNow != n { slotPrev = slotNow; slotNow = n }
        slotChoose(sl.session, number: n, remembered: sl)
        return true
    }

    /// session.previous: the number before, and back again
    func slotPrevious() {
        if chatTalkActive { talkState.refused += 1; talkState.beeps += 1; slotBeep(); slotSay("previous refused=talking"); return }
        guard let b = slotPrev, let sl = slots.slots[b] else { slotBeep(); slotSay("previous none"); return }
        (slotNow, slotPrev) = (b, slotNow)
        slotLastPress = nil
        slotChoose(sl.session, number: b, remembered: sl)
    }

    /// ⇧Q's order: the sessions waiting for the person (a question or a permission), then those with a reply; in each,
    /// the numbered ones by number, then the others in the snapshot's order. No factory's, none ended
    func slotWaitOrder() -> (waiting: [String], replied: [String]) {
        let v = viz
        let factory = Set(v.projects.filter { $0.factory }.map { $0.id })
        let live = v.sessions.filter { vIsUUID($0.id) && $0.status != "ended" && !factory.contains($0.projectId) }
        let waitingIds = Set(live.filter { s in s.status == "waiting" || v.agents.contains { $0.sessionId == s.id && $0.state == "waiting" } }.map { $0.id })
        func ordered(_ ids: Set<String>) -> [String] {
            let numbered = (1...10).compactMap { n in slots.slots[n].flatMap { ids.contains($0.session) ? $0.session : nil } }
            return numbered + live.map { $0.id }.filter { ids.contains($0) && !numbered.contains($0) }
        }
        return (ordered(waitingIds), ordered(slotReplied.intersection(live.map { $0.id }).subtracting(waitingIds)))
    }

    /// session.nextWaiting
    func slotNextWaiting() {
        if chatTalkActive { talkState.refused += 1; talkState.beeps += 1; slotBeep(); slotSay("next refused=talking"); return }
        let o = slotWaitOrder()
        let all = o.waiting + o.replied
        guard !all.isEmpty else { slotBeep(); slotSay("next none"); return }
        let i = chat.target.flatMap { t in all.firstIndex(of: t) }.map { ($0 + 1) % all.count } ?? 0
        let sid = all[i]
        let n = slots.number(of: sid)
        if let n { if slotNow != n { slotPrev = slotNow; slotNow = n } } else { if slotNow != nil { slotPrev = slotNow }; slotNow = nil }
        slotLastPress = nil
        slotChoose(sid, number: n, remembered: n.flatMap { slots.slots[$0] })
        let (k, m, waiting) = i < o.waiting.count ? (i + 1, o.waiting.count, true) : (i - o.waiting.count + 1, o.replied.count, false)
        slotNote(waiting ? VText.slotWaiting(k, m) : VText.slotReplied(k, m), warn: false)
    }

    /// 3.3 1: the session's project: viz's project of the session (added to the list when CodeView has not got it),
    /// the one remembered at the assignment, the one whose folder holds the session's folder. add: false (I13w-b 4, the
    /// tooltips made at each read): viz's project not in the list is made but not added
    func slotProjectFor(_ s: VizSession?, remembered: VSlot?, add: Bool = true) -> Project? {
        if let s, !s.projectId.isEmpty {
            if let p = projects.first(where: { $0.id == s.projectId }) { return p }
            if let vp = viz.projects.first(where: { $0.id == s.projectId }), !vp.factory {
                // made where start() makes the projects from viz's snapshot
                let p = Project(id: vp.id, name: vp.name, displayRoot: vp.displayRoot, root: vp.root, jsonui: vp.jsonui)
                guard add else { return p }
                projects.append(p)
                slotSay("added project=\(p.name)")
                return p
            }
        }
        if let r = remembered, let p = projects.first(where: { $0.id == r.project }) { return p }
        if let s, !s.cwd.isEmpty, s.cwd != "?" {
            let cwd = realPath(Viz.expand(s.cwd)) ?? Viz.expand(s.cwd)
            return projects.first { vUnder(cwd, realPath($0.root) ?? $0.root) }
        }
        return nil
    }

    /// I13w (改め 1-1): the session's project for the numbers, the follow and the squares' tooltips: slotProjectFor's P;
    /// then the checkout holding the session's folder, the longest of P's checkouts: not P's open one O, and a project
    /// whose root is that checkout (real paths): that project, else P. P not read yet: the current project's checkouts,
    /// with P's O as seen from P (I13w-b 3: the longest of them holding P's root; none: P). add: slotProjectFor's
    func sessionProject(_ s: VizSession?, remembered: VSlot?, add: Bool = true) -> Project? {
        let p0 = slotProjectFor(s, remembered: remembered, add: add)
        guard let s, let p = p0, !s.cwd.isEmpty, s.cwd != "?" else { return p0 }
        let cwd = realPath(Viz.expand(s.cwd)) ?? Viz.expand(s.cwd)
        var list = p.checkoutList
        if list.isEmpty, let cur = current, cur !== p {
            let lent = cur.checkoutList
            guard let o = vCheckoutHolding(realPath(p.root) ?? p.root, lent) else { return p }
            list = lent.map { (path: $0.path, open: $0.path == o.path) }
        }
        guard let co = vCheckoutHolding(cwd, list), !co.open else { return p }
        return projects.first { (realPath($0.root) ?? $0.root) == co.path } ?? p
    }

    /// 3.3 1-5: chosen by a number (number), q, ⇧Q or a square: the project (through I4's switch), the target, the panel
    /// opened with the focus kept; the reply mark goes; the last written file asked for
    func slotChoose(_ sid: String, number: Int?, remembered: VSlot?) {
        if talkRefuses("choose") { return }         // I7: the target stays the press's while speaking
        navGen += 1
        slotReplied.remove(sid)
        if let n = number ?? slots.number(of: sid) { feedDrop(n) }      // I10 (15.9 6): chosen, its rows go
        let s = viz.ok ? viz.session(sid) : nil
        // I5d (3): the order B's gray row is named in (viz not reached: its last read list's name)
        let name = slotEndedName(sid, s: s ?? viz.session(sid), remembered: remembered)
        let to = sessionProject(s, remembered: remembered)
        let ended = viz.ok && (s == nil || s?.status == "ended")
        slotSay("choose \(number.map(String.init) ?? "-") session=\(sid.prefix(8)) project=\(to?.name ?? "-") viz=\(viz.ok ? 1 : 0) state=\(s?.status ?? "-")")
        if !chatOpen { toggleChat(focusInput: false) }
        // I5c (7): an ended or gone session is told before the project is looked at; in no project, the page stays and
        // its gray row is in the current list
        if ended, to == nil || to === current {
            cancelSwitch()
            slotTargetsEnded(sid)
            slotOpenWant = nil
            if let n = number { slotBeep(); slotNote(VText.slotEnded(n, slotEndedName(sid, s: s, remembered: remembered)), warn: true) }
            if to === current { slotOpenLast(to!) }
            slotsChanged(); return
        }
        guard let to else {
            // the folder is in no project (or, viz not reached, no project remembered): the page stays (a switch waiting
            // is dropped, I5b 3; its gray row with it, I5c 2), the target only
            cancelSwitch(); slotOfflineWant = nil
            if let p = current { chat.remembered[p.id] = sid; if viz.ok { chatPickTarget(sid) } else { slotTargetsOffline(sid, name: name) } }
            slotNote(viz.ok ? VText.slotNoProject : VText.slotNoViz, warn: true)
            slotsChanged(); return
        }
        chat.remembered[to.id] = sid
        if to === current {
            // I5b (4, 7): an ended or gone session, and viz not reached: its gray row in the list at once
            if !viz.ok { slotTargetsOffline(sid, name: name) } else { chatPickTarget(sid) }
        } else {
            chat.target = sid
            chat.renderTargets(); chat.renderConvo(); chat.show()
        }
        if !viz.ok { slotNote(VText.slotNoViz, warn: true) }
        if ended, let n = number { slotBeep(); slotNote(VText.slotEnded(n, name), warn: true) }
        if viz.ok, !ended, following?.id != sid { slotOpenWant = (sid, to.id, navGen) } else { slotOpenWant = nil }   // I13d (4)
        if to === current {
            slotOfflineWant = nil
            cancelSwitch()                                  // I5b (2, 11): a project or app switch waiting is dropped
            slotOpenLast(to)
            if following?.id == sid { followShowTab() }     // I13d (4): the session followed: its tab in front
        } else {
            settleProject(to)
            slotOfflineWant = viz.ok ? nil : (sid, to.id, name)
        }
        slotsChanged()
    }

    /// I5c (6): an ended or gone session's name: viz's, else the conversation's last, else slots.json's
    func slotEndedName(_ sid: String, s: VizSession?, remembered: VSlot?) -> String {
        s.map(slotName) ?? chat.history[sid]?.last?.targetName ?? remembered?.name ?? slots.slots.values.first { $0.session == sid }?.name ?? ""
    }

    /// I4b, I5c (6, 7), I5d (2): an ended or gone session chosen by a number: its gray row ("終了している") in the
    /// current project's list, named as slotEndedName; chatTargets places and names it so in every making of the list
    func slotTargetsEnded(_ sid: String) {
        guard let p = current else { return }
        chat.remembered[p.id] = sid
        chat.endedHere[p.id] = sid
        chatTargetsRebuild(viz)
    }

    /// I5b (7): viz not reached: the number's session as the target's row, gray ("viz とつながっていない", daemon-offline's
    /// word, not to be picked), named by the history's last name or slots.json's; the other rows as the list had them.
    /// A send goes on to the post and stops at viz-unreachable (no new refusal). The next read that reaches viz makes
    /// the list again (the live row)
    func slotTargetsOffline(_ sid: String, name: String) {
        guard let p = current else { return }
        let base = chat.snapshot ?? viz.copied()
        let v = Viz()
        v.projects = base.projects; v.agents = base.agents.filter { $0.sessionId != sid }
        let shown = chat.history[sid]?.last?.targetName ?? name
        v.sessions = base.sessions.filter { $0.id != sid }
            + [VizSession(id: sid, projectId: p.id, status: "idle", title: shown, label: "", cli: VAct.daemonCli, prompt: false)]
        chat.remembered[p.id] = sid
        chatTargetsRebuild(v)
        chat.offlineTarget = sid
        slotSay("offline session=\(sid.prefix(8)) row=\(jsonString(chat.targetRow?.line ?? "-"))")
    }

    /// 3.3 3: the file the session wrote last today, once the project's AI changes are read, when the user did not
    /// move since the press (navGen); a file not in the list: a scenario line only
    func slotOpenLast(_ p: Project) {
        if let o = slotOfflineWant, o.project == p.id, current === p {      // I5b (7): the gray row in the project moved to
            slotOfflineWant = nil                                          // (I5c 2: not when viz is reached again)
            if !viz.ok { slotTargetsOffline(o.sid, name: o.name) }
        }
        guard let w = slotOpenWant, w.project == p.id, current === p, p.ai != nil else { return }
        slotOpenWant = nil
        guard w.gen == navGen else { slotSay("last moved"); return }
        // I13w (2 節 2): this project's own working tree's rewrites only (a worktree's of the same rel is another file)
        guard let e = p.ai?.edits.filter({ $0.session == w.sid && $0.rel != nil && $0.place == .project }).max(by: { $0.time < $1.time }),
              let rel = e.rel else {
            slotSay("last none"); return
        }
        guard p.table?.contains(rel) == true else { slotSay("last untracked=\(rel)"); return }
        navQuiet += 1; openFile(rel, fileLine: 1); navQuiet -= 1
        slotSay("last open=\(rel)")
    }

    // MARK: viz's reads, the heading's squares

    /// each read of viz (the poll): busy then, idle now → 返事あり; the open panel's target with the window in front
    /// loses it; the squares drawn again
    func slotsVizRead() {
        defer { sessionBoardRefresh() }                 // I6: the session list, while it is up, made again
        guard viz.ok else { feedVizLost(); slotsChanged(); return }
        let busy = Set(viz.sessions.filter { $0.status == "busy" }.map { $0.id })
        var replied: Set<String> = []
        if let before = slotBusyBefore {
            for s in viz.sessions where s.status == "idle" && before.contains(s.id) { slotReplied.insert(s.id); replied.insert(s.id) }
        }
        slotBusyBefore = busy
        feedRead(replied: replied)                         // I10 (15.9 1): after the reply marks, before slotSeen
        slotSeen()
        slotsChanged()
    }

    /// 5: the reply is seen (the panel open, the session its target, the window in front)
    func slotSeen() {
        if chatOpen, let t = chat.target, window.isKeyWindow || scenarioRunning, slotReplied.contains(t) {
            slotReplied.remove(t); slotSay("seen session=\(t.prefix(8))")
        }
    }

    /// a square's state: work, wait, reply, idle, gone
    func slotState(_ sid: String) -> String {
        guard viz.ok, let s = viz.session(sid), s.status != "ended" else { return "gone" }
        if s.status == "waiting" || viz.agents.contains(where: { $0.sessionId == sid && $0.state == "waiting" }) { return "wait" }
        if s.status == "busy" { return "work" }
        if slotReplied.contains(sid) { return "reply" }
        return "idle"
    }

    func slotsChanged() {
        let items = (1...10).compactMap { n -> SlotStrip.Item? in
            guard let sl = slots.slots[n] else { return nil }
            let s = viz.ok ? viz.session(sl.session) : nil
            // I13w-b (4): the project its number moves to (sessionProject), nothing added to the list (each read calls this)
            let pname = sessionProject(s, remembered: sl, add: false)?.name ?? ""
            return SlotStrip.Item(n: n, state: slotState(sl.session), chosen: slotNow == n,
                                  tip: (s.map(slotName) ?? sl.name) + (pname.isEmpty ? "" : " · " + pname))
        }
        if header.slots.items != items { header.slots.items = items; header.needsLayout = true }
        chat.renderTargets()
    }

    /// the line the target list shows before a numbered session ("3 · ")
    func slotPrefix(_ sid: String) -> String { slots.number(of: sid).map { Self.slotDigit($0) + " · " } ?? "" }

    // MARK: the chat's sends from the page and back to it (8)

    /// chat.sendFromPage: the input's words sent as chat.send does; the focus stays. A beep with no words or the panel shut
    func chatSendFromPage() {
        guard chatOpen else { appBeep(); slotSay("sendFromPage refused=closed"); return }
        guard !chat.input.string.isEmpty else { appBeep(); slotSay("sendFromPage refused=empty"); return }
        chatSend()
    }

    /// chat.sendLeave: sent as chat.send does; when the send took it (posting), the focus goes back to the page
    func chatSendAndLeave() {
        // I5b (1): taken when chatTrySend made an entry (a new id posting), not by the count of the history (at its caps
        // the count stays)
        let before = chat.historyOrder.last
        chatSend()
        let taken = chat.historyOrder.last.map { $0 !== before && $0.state == "posting" } ?? false
        slotSay("sendLeave taken=\(taken ? 1 : 0)")
        if taken { chatLeave() }
    }

    /// 1: the input has the focus: 入力中 on the status bar, the input's frame coloured
    func chatTypingCheck() {
        let t = chatOpen && window.firstResponder === chat.input
        guard t != chatTyping else { return }
        chatTyping = t
        chat.setTyping(t)
        updateStatus()
    }
}

/// the heading's numbers (6): a small square each, its digit inside, coloured by the session's state; the chosen one
/// filled. A click does what its number's key does; the pointer on it shows the name and the project
final class SlotStrip: NSView {
    struct Item: Equatable { let n: Int; let state: String; let chosen: Bool; let tip: String }
    var items: [Item] = [] { didSet { if items != oldValue { rebuild() } } }
    var onPress: ((Int) -> Void)?
    /// I10 (15.9 8): the numbers flashing now, kept here and not in Item: a rebuild by the same read keeps them
    private(set) var flashing: Set<Int> = []
    private var pulseAt: [Int: CFTimeInterval] = [:]      // when each pulse began (a rebuild goes on from what is left)
    func flash(_ n: Int) {
        flashing.insert(n); pulseAt[n] = mediaNow()
        squares.first { $0.item?.n == n }?.pulse(done: 0)
    }
    func unflash(_ n: Int) {
        guard flashing.remove(n) != nil else { return }
        pulseAt[n] = nil
        squares.first { $0.item?.n == n }?.stopPulse()
    }
    var squares: [SlotSquare] { subviews.compactMap { $0 as? SlotSquare } }
    static let side: CGFloat = 18, gap: CGFloat = 4
    override var isFlipped: Bool { true }
    var fittingWidth: CGFloat { items.isEmpty ? 0 : CGFloat(items.count) * (Self.side + Self.gap) - Self.gap }

    static func color(_ state: String) -> NSColor {
        switch state {
        case "work": return Pal.mAdd
        case "wait": return Pal.wait
        case "reply": return Pal.mMod
        case "gone": return Pal.comment.withAlphaComponent(0.45)
        default: return Pal.comment
        }
    }

    private func rebuild() {
        subviews.forEach { $0.removeFromSuperview() }
        for (i, it) in items.enumerated() {
            let b = SlotSquare(frame: NSRect(x: CGFloat(i) * (Self.side + Self.gap), y: 0, width: Self.side, height: Self.side))
            b.item = it
            if flashing.contains(it.n) { b.pulse(done: mediaNow() - (pulseAt[it.n] ?? mediaNow())) }
            b.toolTip = it.tip
            b.onPress = { [weak self] in self?.onPress?(it.n) }
            addSubview(b)
        }
    }
}

final class SlotSquare: NSView {
    var item: SlotStrip.Item?
    var onPress: (() -> Void)?
    /// I10 (15.9 8): flashing once: one pulse of its opacity (the chosen one too), and a light fill under the digit of
    /// one not chosen. The pulse stays on the layer (at its end, opacity 1) until unflash, so a look at it is the same
    /// whenever it is made
    var flashing = false { didSet { if flashing != oldValue { needsDisplay = true } } }
    override var isFlipped: Bool { true }
    static let pulseTime: CFTimeInterval = 0.6
    /// done: the seconds of the pulse already gone (a square made again goes on from there)
    func pulse(done: CFTimeInterval) {
        flashing = true
        wantsLayer = true
        let f = min(1, max(0, done / Self.pulseTime))
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = 0.25 + 0.75 * f; a.toValue = 1; a.duration = max(0.01, Self.pulseTime - done)
        a.isRemovedOnCompletion = false; a.fillMode = .forwards
        layer?.add(a, forKey: "flash")
    }
    func stopPulse() { flashing = false; layer?.removeAnimation(forKey: "flash") }
    var pulsing: Bool { layer?.animation(forKey: "flash") != nil }
    override func draw(_ r: NSRect) {
        guard let it = item else { return }
        let c = SlotStrip.color(it.state)
        let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: 3, yRadius: 3)
        if flashing && !it.chosen { c.withAlphaComponent(0.35).setFill(); p.fill() }
        // I5c (4): the chosen one that is gone: no fill (the faint fill under Pal.bg is unreadable), a full border
        let goneChosen = it.chosen && it.state == "gone"
        if goneChosen { Pal.comment.setStroke(); p.lineWidth = 2; p.stroke() }
        else if it.chosen { c.setFill(); p.fill() } else { c.setStroke(); p.lineWidth = 1.5; p.stroke() }
        let s = MainController.slotDigit(it.n) as NSString
        let a: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold),
                                                 .foregroundColor: it.state == "gone" ? Pal.comment : (it.chosen ? Pal.bg : c)]   // I5b (12)
        let sz = s.size(withAttributes: a)
        s.draw(at: NSPoint(x: (bounds.width - sz.width) / 2, y: (bounds.height - sz.height) / 2), withAttributes: a)
    }
    override func mouseDown(with event: NSEvent) { onPress?() }
}
