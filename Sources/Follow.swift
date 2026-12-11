import AppKit

// MARK: - I13 (03 15.7): session.follow (fps ⇧O): the files the chat target's session rewrites, opened as it goes
//
// The session is the chat target's at the press, kept by its id. While following, a 2 s timer (only while the window is
// in front) reads what the session's transcripts got since the last read and the follow tab's file's stat; the last
// file rewritten in this project is opened in one tab used again. What the person is reading is not taken away: a
// press, a scroll or a key the table does not take in the code pane is "looking", and another file waits 3 s after
// it (and while the left button is held); the same file is rebuilt in place, the line in sight kept where it was.

/// the band's word of the follow (I13 Q4): one at a time (a newer one replaces it); it goes at the next key press or
/// button press (before the press acts) and with the project changed, not when the page moves (the follow moves it)
nonisolated(unsafe) var vFollowNote: String?
/// the follow's refusals and stops so far (the scenarios' lines; a beep is not seen in the output)
nonisolated(unsafe) var vFollowRefusals = 0

/// I13 3.5: what one event is to the follow
enum FollowEvent: String { case leftDown, rightDown, otherDown, scrollWheel, keyDown }
/// where a press or a wheel landed (the window walks up from the view hit; tabClose: a press that begins the close of
/// the follow's own tab, which stops it with no words when the tab closes; wheelCard: a card chat.wheel shows, whose
/// view lets the hit through to what is under it, and whose click chat.wheel takes with its release: 12 14.5)
enum FollowHit: String { case codeText, codeScroller, specPage, nav, rail, tabStrip, tabClose, header, feedButton, band, divider, chat, titleBar, overlay, wheelCard, other }
enum FollowClass: String { case stop, look, none }

/// I13 3.5 (pure): a press, a wheel or a key the key input did not take is a stop, a look (the 3 s wait), or nothing
/// to the follow (what the key input took comes to perform: followPerform). jump: the press is pointer.jump's (the
/// table's); double: a second click; front: the press only brings the window in front (I13b: AppKit gives it to no
/// view; followFrontPress); codeFirst: the code pane's text is the first responder
func followClass(_ kind: FollowEvent, hit: FollowHit, jump: Bool = false, double: Bool = false, front: Bool = false,
                 codeFirst: Bool = false) -> FollowClass {
    switch kind {
    case .keyDown:
        return codeFirst ? .look : .none
    case .scrollWheel:
        return hit == .codeText || hit == .codeScroller || hit == .specPage ? .look : .none
    case .leftDown, .rightDown, .otherDown:
        if front { return .none }
        switch hit {
        case .codeText: return kind == .leftDown && jump ? .stop : .look
        case .codeScroller: return .look
        case .specPage: return kind == .leftDown && (jump || double) ? .stop : .look
        case .nav, .rail, .tabStrip, .header: return .stop
        case .tabClose, .feedButton, .band, .divider, .chat, .titleBar, .overlay, .wheelCard, .other: return .none
        }
    }
}

/// what the follow makes of the last rewrite read (2.4)
enum FollowVerdict: Equatable {
    case open(String, tracked: Bool)     // in this project: the git row's diff (tracked) or the file itself
    case outside(String)                 // a worktree, a copy, outside the project (the path as the transcript names it)
    case secret(String)                  // a secret-looking name (isSecretPath)
    case ignored(String)                 // not tracked, and git ignores it (check-ignore)
    case refused(String, String)         // not tracked, and safeRead does not give its text: its words
}

/// a file's mtime and size (the follow tab's: a rewrite the transcripts do not count, as Bash's, shows here)
struct FollowStat: Equatable { let sec: Int, nsec: Int, size: Int }

func followStat(_ path: String) -> FollowStat {
    var st = stat()
    guard stat(path, &st) == 0 else { return FollowStat(sec: -1, nsec: -1, size: -1) }
    return FollowStat(sec: Int(st.st_mtimespec.tv_sec), nsec: Int(st.st_mtimespec.tv_nsec), size: Int(st.st_size))
}

/// a path made real (2.4): the file's own; a file gone, its folder's and its name; else as written
func followRealPath(_ p: String) -> String {
    if let r = realPath(p) { return r }
    let ns = p as NSString
    if let d = realPath(ns.deletingLastPathComponent) { return d + "/" + ns.lastPathComponent }
    return p
}

/// one session followed (fixed by its id at the press: 1.2)
final class FollowState {
    let id: String, name: String, projectId: String
    let main: String                     // the session's transcript
    var mainOff: UInt64 = 0
    var agentOff: [String: UInt64] = [:]
    var started = false                  // the start's read done (2.2: offsets from then on)
    var reading = false
    var rel: String?                     // the file the follow tab shows
    var tracked = true
    var stat: FollowStat?                // that file's, when it was opened
    var page: String?                    // the page in front the follow made (or found at the start): docChanged's check
    var next: String?                    // another file rewritten, waiting (the last one only)
    var nextTracked = true
    var dirty = false                    // the shown file rewritten, its rebuild waiting for the button
    var recorded = false                 // back recorded once (10)
    var outsideNoted = false             // 2.4: once while following
    var noted: Set<String> = []          // 2.4: once a file (secret, ignored, refused)
    var ignored: [String: Bool] = [:]    // Q1: check-ignore's answers while following
    var lastLook: TimeInterval = -1e9    // 3.4: the last "looking" (inputClock)
    var lastRelease: TimeInterval = -1e9 // 3.6: the last left button let go, or found held
    var reads = 0, opens = 0, rebuilds = 0
    init(id: String, name: String, projectId: String, main: String) { self.id = id; self.name = name; self.projectId = projectId; self.main = main }
}

/// what a read is given (on the main thread) and what it gives back (made off it)
struct FollowReadIn {
    let main: String, mainOff: UInt64, agentOff: [String: UInt64], start: Bool
    let top: String, rootReal: String, worktrees: [(path: String, prefix: String)], submodules: [String]
    let table: PathTable?
    let ignored: [String: Bool]
    let statRel: String?                 // the follow tab's file at the read's start (its stat is read)
}
struct FollowReadOut {
    var mainOff: UInt64 = 0
    var agentOff: [String: UInt64] = [:]
    var verdict: FollowVerdict?
    var stat: FollowStat?
    var statRel: String?                 // whose stat it is (I13b: the tab may show another file when the read is back)
    var statTracked: Bool?               // I13d: whether git tracks it (the read's table), for a rebuild by the stat
    var ignored: [String: Bool] = [:]
    var edits = 0
}

/// 2.2-2.5: the main transcript from the last read on (the start: its last 256 KB), the session's subagents' and
/// workflow runs' agent-*.jsonl listed every time (one made since the start read from its head, one seen before from
/// where it was left), the rewrites counted as scanTranscripts counts them (aiEditRecord), the last one placed as
/// scanTranscripts places them (aiEditPlace) on the paths made real. The start: the last one in this project that is
/// not secret-looking. Off the main thread
func followReadNew(_ i: FollowReadIn) -> FollowReadOut {
    var o = FollowReadOut()
    var edits: [(time: Date, path: String)] = []
    func take(_ lines: [String]) {
        for l in lines {
            let b = Array(l.utf8)
            if let r = b.withUnsafeBufferPointer({ p in p.baseAddress.flatMap { aiEditRecord($0, 0, p.count) } }) { edits.append((r.time, r.path)) }
        }
    }
    func size(_ p: String) -> UInt64 { ((try? FileManager.default.attributesOfItem(atPath: p))?[.size] as? NSNumber)?.uint64Value ?? 0 }
    if i.start {
        let n = size(i.main), from: UInt64 = n > 262_144 ? n - 262_144 : 0
        if let r = vReadNew(i.main, from: from) { take(from > 0 ? Array(r.lines.dropFirst()) : r.lines); o.mainOff = r.next }
    } else if let r = vReadNew(i.main, from: i.mainOff) {
        take(r.lines); o.mainOff = r.next
    } else { o.mainOff = i.mainOff }
    let fm = FileManager.default
    let sub = (i.main as NSString).deletingPathExtension + "/subagents"
    var files: [String] = []
    for a in ((try? fm.contentsOfDirectory(atPath: sub)) ?? []).sorted() where a.hasPrefix("agent-") && a.hasSuffix(".jsonl") { files.append(sub + "/" + a) }
    for w in ((try? fm.contentsOfDirectory(atPath: sub + "/workflows")) ?? []).sorted() {
        let wd = sub + "/workflows/" + w
        for a in ((try? fm.contentsOfDirectory(atPath: wd)) ?? []).sorted() where a.hasPrefix("agent-") && a.hasSuffix(".jsonl") { files.append(wd + "/" + a) }
    }
    for f in files {
        if i.start { o.agentOff[f] = size(f); continue }
        let off = i.agentOff[f] ?? 0
        if let r = vReadNew(f, from: off) { take(r.lines); o.agentOff[f] = r.next } else { o.agentOff[f] = off }
    }
    o.edits = edits.count
    func verdict(_ fp: String) -> FollowVerdict {
        let (rel, place) = aiEditPlace(followRealPath(fp), root: i.rootReal, worktrees: i.worktrees, table: i.table)
        guard place == .project, let rel, !rel.isEmpty else { return .outside(fp) }
        if isSecretPath(rel) { return .secret(rel) }
        if i.table?.contains(rel) == true { return .open(rel, tracked: true) }
        let ign: Bool
        if let k = i.ignored[rel] ?? o.ignored[rel] { ign = k } else {
            var dir = i.top, r = rel
            for s in i.submodules where rel.hasPrefix(s + "/") { dir = i.top + "/" + s; r = String(rel.dropFirst(s.count + 1)); break }
            ign = gitRead(["check-ignore", "-q", "--", r], in: dir).status == 0
            o.ignored[rel] = ign
        }
        if ign { return .ignored(rel) }
        switch safeRead(root: i.top, rel: rel) {                 // its words chosen by the kind (I13b)
        case .text: return .open(rel, tracked: false)
        case .binary: return .refused(rel, VText.followBinary)
        case .hidden(_, .secretName): return .secret(rel)
        case .hidden(_, .outsideRoot): return .refused(rel, VText.followRootOutside)
        case .hidden(let why, _), .missing(let why, _): return .refused(rel, why)
        }
    }
    // the order read: the time first, then main before the agents and the lines as they come
    let ordered = edits.enumerated().sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }.map { $0.element }
    if i.start {
        for e in ordered.reversed() {
            let (rel, place) = aiEditPlace(followRealPath(e.path), root: i.rootReal, worktrees: i.worktrees, table: i.table)
            if place == .project, let rel, !rel.isEmpty, !isSecretPath(rel) { o.verdict = verdict(e.path); break }
        }
    } else if let e = ordered.last {
        o.verdict = verdict(e.path)
    }
    if let r = i.statRel { o.stat = followStat(i.top + "/" + r); o.statRel = r; o.statTracked = i.table.map { $0.contains(r) } }
    return o
}

extension VText {
    static let followNoTarget = "先にチャットで送り先を選んでください。"
    static let followOtherProject = "別のプロジェクトのセッションは追えません。"
    static let followCannot = "このセッションは追えません。"
    static let followSessionEnded = "このセッションは終わっています。"
    static func followWorktree(_ folder: String) -> String {
        "このセッションは worktree「\(folder)」で書き換えています。CodeView にそのフォルダのプロジェクトが無いので、追えません。"
    }
    /// I13w (1 節 3): the move to the worktree's project, before the follow starts there
    static func followMoving(_ folder: String) -> String { "worktree「\(folder)」のプロジェクトへ移って追います。" }
    static let followHeadLead = "追っている: "
    static func followHead(_ name: String) -> String { followHeadLead + name }
    static func followNext(_ file: String) -> String { " · 次: \(file)" }
    /// later-c C4: the first line of the git diff the follow opens (who is followed, as the header names it)
    static func followGitHead(_ who: String) -> String { "作業ツリーの git の差分 — 追っている「\(who)」が書き換えたファイル（ほかの編集も含む）" }
    static let followStopped = "追うのを止めました"
    static let followEnded = "セッションが終わったので、追うのを止めました"
    static func followOutside(_ name: String, _ path: String) -> String { "\(name) が \(path) を書き換えました（このプロジェクトの外）" }
    static func followSecret(_ name: String, _ file: String) -> String {
        "\(name) が \(file) を書き換えました（秘密の値がありそうなファイルなので開きません）"
    }
    static func followIgnored(_ name: String, _ file: String) -> String {
        "\(name) が \(file) を書き換えました（git で無視しているファイルなので開きません）"
    }
    /// safeRead's refusal, in its words (Q1)
    static func followRefused(_ name: String, _ file: String, _ why: String) -> String { "\(name) が \(file) を書き換えました（\(why)）" }
    static let followBinary = "バイナリなので開きません"
    static let followRootOutside = "ルートの外を指しているので開きません"
    static let followChipPlain = "追っている間は場所を添えません"
}

extension KeyHints {
    /// 3.1: the stop's words, the key to follow again in D10's form (none in the layout: the words alone)
    static var followStopped: String { KeyText.fill("追うのを止めました · «session.follow» でまた追う") ?? VText.followStopped }
    /// 4: the chip while following
    static var followChip: String { KeyText.fill("追っている間は場所を添えません（«chat.addPlace» で足せます）") ?? VText.followChipPlain }
}

extension MainController {
    /// 3.4: the actions that do not stop the follow, by their names (the layout changes the keys)
    static func followKeeps(_ a: KeyAction) -> Bool {
        a.rawValue.hasPrefix("chat.") || a == .boardFreeLook || a == .sessionBoard || a == .sessionList || a == .appHelp || a == .sessionFollow
            || a == .feedToggle                          // later-a A1: the feed shown or hidden, the page stays
    }

    // MARK: start, stop

    /// session.follow: follow the chat target's session, or stop following. I13w (1-3): what waits (a follow waiting
    /// for the worktree's project, a number's last file) is dropped first; a follow waiting: only dropped, no words.
    /// I13w-b (1): waiting means it can still start (navGen unchanged, its project the current one or the one switched
    /// to); an old one is dropped and the press goes on as an ordinary press
    func followToggle() {
        let waited = followWant.map { $0.gen == navGen && ($0.project == current?.id || $0.project == pendingProject?.id) } ?? false
        followWant = nil; slotOpenWant = nil
        if following != nil { followStop(.user); return }
        if waited { if scenarioRunning { say("FOLLOW want dropped") }; return }
        guard let p = current else { appBeep(); return }
        // 1.2: the panel's target (this project's), else the one this project remembers
        let open = chatOpen && chat.targetsProject == p.id
        guard let id = open ? chat.target : chat.remembered[p.id] else { followRefuse(VText.followNoTarget); return }
        followBegin(id, snap: open ? (chat.snapshot ?? viz) : viz, moved: false)
    }
    func followRefuse(_ t: String) {
        appBeep(); vFollowRefusals += 1
        followNote(t)
        if scenarioRunning { say("FOLLOW refused text=\(jsonString(t))") }
    }
    /// 1.2's checks on session id (the target when pressed; I13w 1-2: the waiting follow's in the project moved to) and the
    /// start. A worktree's session (I13w 1 節: the longest checkout holding its folder is not O): to that worktree's
    /// project (sessionProject: not this one, its root that checkout), the follow waiting for it to be read; else refused.
    /// moved: in the project moved to (no second move)
    func followBegin(_ id: String, snap: Viz, moved: Bool) {
        guard let p = current else { appBeep(); return }
        let refuse = followRefuse
        guard let s = snap.sessions.first(where: { $0.id == id }), s.status != "ended" else { refuse(VText.followSessionEnded); return }
        let factory = Set(snap.projects.filter { $0.factory }.map { $0.id })
        if factory.contains(s.projectId) || s.cli == VAct.daemonCli { refuse(VText.followCannot); return }
        let rows = chatTargets(viz: snap, projectId: p.id, top: p.top, checkouts: p.checkoutList, remembered: id, rememberedName: nil,
                               rememberedRow: nil, seenAtCopy: nil)
        guard let row = rows.all.first(where: { $0.session.id == id }) else { refuse(VText.followCannot); return }
        if row.group == "B" { refuse(VText.followOtherProject); return }
        if let w = row.mark.split(separator: ",").first(where: { $0.hasPrefix("worktree:") }) {
            let folder = String(w.dropFirst("worktree:".count))
            let cwd = realPath(Viz.expand(s.cwd)) ?? Viz.expand(s.cwd)
            guard !moved, let co = vCheckoutHolding(cwd, p.checkoutList), !co.open, let to = sessionProject(s, remembered: nil),
                  to !== p, (realPath(to.root) ?? to.root) == co.path else { refuse(VText.followWorktree(folder)); return }
            // 改め 1-4 (I7): while speaking the project stays the press's: refused as I7 refuses a switch (its beep), nothing
            // remembered, no words, nothing waiting. A follow that starts here (no move) is not refused
            if talkRefuses("project") { return }
            // 1 節 3: the target remembered there, the band's words, the switch (I5's), the follow waiting for its read
            chat.remembered[to.id] = id
            followNote(VText.followMoving(folder))
            followWant = (id, to.id, navGen, snap)          // I13w-b (2): the read the press used, kept
            if scenarioRunning { say("FOLLOW want project=\(to.name) gen=\(navGen)") }
            settleProject(to)
            return
        }
        guard let path = transcriptPath(sessionId: id, cwd: s.cwd, project: p) else { refuse(VText.followCannot); return }
        let f = FollowState(id: id, name: row.name, projectId: p.id, main: path)
        f.page = code.current?.pageKey
        following = f
        if scenarioRunning { say("FOLLOW start id=\(id) name=\(jsonString(row.name))") }
        updateFollowHeader()
        chatRefresh()                                    // 4: the place is not attached while following
        followArm()
        followRead(start: true)
    }

    /// I13w (1 節 3): the project moved to read (table and AI changes, where slotOpenLast is called): the follow starts
    /// there with 1.2's checks on the waiting one's session, unless the user moved meanwhile (navGen: a number, a page)
    func followWantGo(_ p: Project) {
        guard let w = followWant, w.project == p.id, current === p, p.ai != nil else { return }
        followWant = nil
        guard w.gen == navGen else { if scenarioRunning { say("FOLLOW want moved") }; return }
        // I13w-b (2): the current read (the panel's, when it is this project's); the read the press used only when the
        // session is in it and not in the current one (a session begun after viz's last read); in neither: refused
        let now = chat.targetsProject == p.id ? (chat.snapshot ?? viz) : viz
        let has = { (v: Viz) in v.sessions.contains { $0.id == w.sid } }
        followBegin(w.sid, snap: !has(now) && has(w.snap) ? w.snap : now, moved: true)
    }

    enum FollowEnd { case user, quiet, ended }
    /// 3: the follow ends; its tab is an ordinary tab again. user: 3.1's words; ended: 3.2's; quiet: none
    func followStop(_ why: FollowEnd) {
        guard following != nil else { return }
        following = nil
        followTimer?.invalidate(); followTimer = nil
        followClock.cancel()
        code.follow = nil
        switch why {
        case .user: followNote(KeyHints.followStopped)
        case .ended: followNote(VText.followEnded)
        case .quiet: break
        }
        if scenarioRunning { say("FOLLOW stop why=\(why)") }
        updateFollowHeader()
        chatRefresh()                                    // 4: the place attached again
    }

    /// 3.2: the follow's tab closed (CodePane.close, drop): no words
    func followTabGone() { followStop(.quiet) }

    /// 3.1: an action that comes to perform: everything but 3.4's stops it. The follow's tab closed stops it with no
    /// words (CodePane.close); project.next and prev by what the switch does (I13b): the project changed, with none
    /// (selectProject); no switch (one project, a switch held back), with 3.1's words (cycleProject)
    func followPerform(_ a: KeyAction) {
        guard following != nil, !Self.followKeeps(a) else { return }
        if (a == .tabClose || a == .tabCloseOrWindow), let d = code.current, d === code.follow { return }
        if a == .projectNext || a == .projectPrev { return }
        if Self.followPicks(a) { followPickFrom = chat.target; return }      // I13c: followPerformed, after it acted
        followStop(.user)
    }
    /// I13c (3.1): the sessions' numbers, q and ⇧Q (I5)
    static func followPicks(_ a: KeyAction) -> Bool { a.sessionSlotNumber != nil || a == .sessionPrevious || a == .sessionNextWaiting }
    /// I13c (3.1): after a number, q or ⇧Q acted: the chat's target changed by it (I13d: from the one before the press)
    /// to another session than the one followed stops the follow with 3.1's words (a project switched to after it, by
    /// settleProject, keeps them); the same session, an empty number, a refusal while talking, q with no number before,
    /// ⇧Q with none waiting, the second press into the input (the target as it was): it goes on
    func followPerformed(_ a: KeyAction) {
        guard Self.followPicks(a) else { return }
        followPicked(from: followPickFrom)
    }
    /// later-a A6: a session chosen (the target before the choice: before) by a number, q, ⇧Q, the list's number, e,
    /// Return or click, a row of the feed: the chat's target changed to another session than the one followed stops
    /// the follow with 3.1's words; the one followed (its tab in front, I13d) or no change: it goes on
    func followPicked(from before: String?) {
        guard let f = following, chat.target != before, chat.target != f.id else { return }
        followStop(.user)
    }
    /// I13d (4): the session followed picked by its number (q, ⇧Q): the tab of the page the follow shows in front as it
    /// was (the follow's tab, or the user's tab it switched to, 5); the last written file is not opened
    func followShowTab() {
        guard let f = following, let pk = f.page, code.current?.pageKey != pk else { return }
        let fd = code.follow.flatMap { d in d.pageKey == pk && code.docs.contains { $0 === d } ? d : nil }
        guard let d = fd ?? code.docs.first(where: { $0.pageKey == pk }) else { return }
        code.show(d)
    }

    /// Q4's band word
    func followNote(_ t: String?) {
        if vFollowNote == t { return }
        vFollowNote = t
        updateStatus()
    }
    /// Q4: a key press or a button press is coming: the word goes before it acts. 15.11: not while a sequence waits: the
    /// status bar shows its keys then, so a word that came meanwhile was not seen yet; it goes at the press after
    func followNoteGone() { if vFollowNote != nil, input.waiting == nil { followNote(nil) } }

    /// 3.2: viz read again: the session gone or ended stops the follow (viz not reached: it goes on, 3.3)
    func followVizRead(_ v: Viz) {
        guard let f = following, v.ok else { return }
        if let s = v.sessions.first(where: { $0.id == f.id }), s.status != "ended" { updateFollowHeader(); return }   // its square's colour
        followStop(.ended)
    }

    /// I13 Q3: the header's words while following
    func updateFollowHeader() {
        let t = NSMutableAttributedString()
        if let f = following {
            let bold = NSFont.systemFont(ofSize: Fonts.ui.pointSize, weight: .semibold)
            // I13c (spec 6): a session with a number (I5): 「追っている: 3 · <name>」, the digit in its heading square's colour
            t.add(VText.followHeadLead, Pal.mAdd, bold)
            if let n = slots.number(of: f.id) {
                t.add(Self.slotDigit(n), SlotStrip.color(slotState(f.id)), bold)
                t.add(" · ", Pal.mAdd, bold)
            }
            t.add(f.name, Pal.mAdd, bold)
            if let n = f.next { t.add(VText.followNext((n as NSString).lastPathComponent), Pal.mAdd, Fonts.ui) }
        }
        if header.follow.attributedStringValue != t { header.follow.attributedStringValue = t; header.needsLayout = true }
    }

    // MARK: reading

    /// 2.1: the 2 s timer, while following and in front (a scenario's reads are its own steps)
    func followArm() {
        followTimer?.invalidate(); followTimer = nil
        guard following != nil, !followManual, inFront() else { return }
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.followTick() }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .default)          // not while a drag or a menu tracks (Q 3.6)
        followTimer = t
    }
    /// the timer's turn (a scenario's foTick calls it too); done: after the read, or at once when there is none
    func followTick(done: (() -> Void)? = nil) {
        guard following != nil else { followTimer?.invalidate(); followTimer = nil; done?(); return }
        guard inFront() else {
            followTimer?.invalidate(); followTimer = nil
            if scenarioRunning { say("FOLLOW tick back") }
            done?(); return
        }
        followRead(done: done)
    }
    /// 2.1: in front again (the app active and the window key, both): one read at once, and the timer. I13b: the time
    /// it came in front is kept (a press made before it brought it in front: followFrontPress)
    func followFront(done: (() -> Void)? = nil) {
        if inFront() { frontSince = ProcessInfo.processInfo.systemUptime }
        guard following != nil, inFront() else { done?(); return }
        followArm()
        followRead(done: done)
    }
    /// 2.1: to the back: the timer stops (no read until it comes back)
    func followBack() { followTimer?.invalidate(); followTimer = nil }

    /// one read (off the main thread); done: after what it found was acted on
    func followRead(start: Bool = false, done: (() -> Void)? = nil) {
        guard let f = following, !f.reading, let p = current, p.id == f.projectId else { done?(); return }
        f.reading = true
        var wts: [(path: String, prefix: String)] = []
        for (repo, cos) in p.checkouts {
            for c in cos where !vIsOpenCheckout(c, top: p.top, repo: repo) { wts.append((realPath(c.path) ?? c.path, repo.isEmpty ? "" : repo + "/")) }
        }
        wts.sort { $0.path.count > $1.path.count }
        let input = FollowReadIn(main: f.main, mainOff: f.mainOff, agentOff: f.agentOff, start: start, top: p.top,
                                 rootReal: realPath(p.top) ?? p.top, worktrees: wts, submodules: p.submodules, table: p.table,
                                 ignored: f.ignored, statRel: f.rel)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let out = followReadNew(input)
            DispatchQueue.main.async {
                let apply = { f.reading = false; self?.followApply(f, out, start: start); done?() }
                // a scenario holds what a read found until its step (T-FO-15: the tab moved on while it was read)
                if let self, self.followHold { self.followHeld = apply } else { apply() }
            }
        }
    }

    /// what a read found: the band's words (2.4), the file to open or the shown one to rebuild (5)
    func followApply(_ f: FollowState, _ r: FollowReadOut, start: Bool) {
        guard following === f, current?.id == f.projectId else { return }
        f.mainOff = r.mainOff; f.agentOff = r.agentOff
        f.ignored.merge(r.ignored) { a, _ in a }
        f.reads += 1; f.started = true
        var target: (String, Bool)?
        if let v = r.verdict {
            func once(_ rel: String, _ t: String) { if !start && f.noted.insert(rel).inserted { followNote(t) } }
            let file = { (rel: String) in (rel as NSString).lastPathComponent }
            switch v {
            case .open(let rel, let tracked): target = (rel, tracked)
            case .outside(let path): if !start && !f.outsideNoted { f.outsideNoted = true; followNote(VText.followOutside(f.name, path)) }
            case .secret(let rel): once(rel, VText.followSecret(f.name, file(rel)))
            case .ignored(let rel): once(rel, VText.followIgnored(f.name, file(rel)))
            case .refused(let rel, let why): once(rel, VText.followRefused(f.name, file(rel), why))
            }
        }
        if scenarioRunning {
            let v: String
            switch r.verdict {
            case .open(let rel, let t)?: v = "open:\(rel):\(t ? "git" : "file")"
            case .outside?: v = "outside"
            case .secret(let rel)?: v = "secret:\(rel)"
            case .ignored(let rel)?: v = "ignored:\(rel)"
            case .refused(let rel, _)?: v = "refused:\(rel)"
            case nil: v = "-"
            }
            say("FOLLOW read n=\(f.reads) start=\(start ? 1 : 0) edits=\(r.edits) verdict=\(v) stat=\(r.stat.map { $0 != f.stat ? 1 : 0 } ?? 0)")
        }
        if let (rel, tracked) = target {
            // 2.5: the newest is the shown file; rebuilt as this read found it (I13b: a file git took since it was
            // opened is the git row's diff now)
            if rel == f.rel { f.next = nil; f.dirty = true; f.tracked = tracked }
            else { f.next = rel; f.nextTracked = tracked }
        } else if let s = r.stat, let sr = r.statRel, sr == f.rel, s != f.stat {
            f.dirty = true                  // 2.3: a rewrite the transcripts do not count (the stat of the file shown now)
            if let t = r.statTracked { f.tracked = t }      // I13d: as a record's (a file git took since: its diff)
        }
        followSettle()
    }

    // MARK: looking, and the wait (3.4-3.6, 5.3, 5.4)

    /// a "look" (3.4): another file waits 3 s from now
    func followLooked() {
        guard let f = following else { return }
        f.lastLook = inputClock()
        if f.next != nil || f.dirty { followSettle() }
    }
    /// 3.6: the left button let go after a press that was looking (AppKit's tracking loop returned): 3 s from now
    func followReleased() {
        guard let f = following else { return }
        let now = inputClock()
        f.lastLook = now; f.lastRelease = now
        if f.next != nil || f.dirty { followSettle() }
    }

    /// 5.3, 5.4: what waits is done when it may be (another file: 3 s after the last look and the button up; the same
    /// file: the button up, 3 s after it was let go), else waited for again. One rebuild at most
    func followSettle() {
        guard let f = following else { return }
        followClock.cancel()
        // I13d: a project switch waiting (}, a number's settleProject): nothing opened or rebuilt (a page shown would
        // drop the switch, placesShown). When it is done the follow has stopped, switched or not
        if pendingProject != nil || switchSettle.pending != nil {
            if scenarioRunning { say("FOLLOW settle held=switch") }
            updateFollowHeader(); return
        }
        let now = inputClock()
        let held = pressedMouse() & 1 != 0
        if held { f.lastLook = now; f.lastRelease = now }               // 3.6: held: looking, and 3 s after it is let go
        if let n = f.next, now - f.lastLook >= 3 - 1e-9, now - f.lastRelease >= 3 - 1e-9 {
            followOpen(f, rel: n, tracked: f.nextTracked, keep: false)
            f.next = nil; f.dirty = false
        } else if f.next == nil, f.dirty, now - f.lastRelease >= 3 - 1e-9, let rel = f.rel {
            followOpen(f, rel: rel, tracked: f.tracked, keep: true)
            f.dirty = false
        }
        if f.next != nil || f.dirty {
            let due = max(f.next != nil ? f.lastLook + 3 : now, f.lastRelease + 3)
            followClock.after(max(0.05, due - now)) { [weak self] in self?.followSettle() }
        }
        updateFollowHeader()
    }

    /// 5.1-5.3: the file opened in the follow's tab: the git row's diff (tracked) or the file itself (Q1). keep: the
    /// same page rebuilt, the place in sight kept (followView, followRestore). Back is recorded once (the first open)
    func followOpen(_ f: FollowState, rel: String, tracked: Bool, keep: Bool) {
        guard let p = current else { return }
        // I13b: kept when the page in front is the follow's (its page key: the tab may be the user's, 5)
        let view = keep && code.current != nil && code.current?.pageKey == f.page ? code.followView() : nil
        let laidBefore = scenarioRunning && view != nil ? code.laidCount() : 0
        if !f.recorded { f.recorded = true; recordPage() }
        // later-c C4: the diff's first line names the session followed (as the header: its number, then its name)
        let who = slotPrefix(f.id) + f.name
        let doc = tracked ? buildGitDiffDoc(p, rel: rel, head: VText.followGitHead(who)) : buildFileDoc(p, rel: rel)
        doc.projectId = p.id
        followShowing = true
        code.followArmed = true
        code.show(doc)
        code.followArmed = false
        if let v = view { code.followRestore(v) }
        followShowing = false
        f.rel = rel; f.tracked = tracked
        f.stat = followStat(p.top + "/" + rel)
        f.page = code.current?.pageKey
        if keep { f.rebuilds += 1 } else { f.opens += 1 }
        if scenarioRunning {
            // I13b 6: the lines laid out in the page, before (as followView left it) and after the rebuild, and the lines
            // seen: TextKit 2 lays out what is seen and a little around it, not from the head (later-a: the whole page)
            let laid = view != nil ? " laid=\(laidBefore),\(code.laidCount()) seen=\(code.text.lineFrames(in: code.scroll.contentView.bounds).count)" : ""
            say("FOLLOW \(keep ? "rebuild" : "open") rel=\(rel) \(tracked ? "git" : "file")" + laid)
        }
    }

    /// Q 3.5's safety net: the page in front changed by anything but the follow's own opens (a list's window, a chat
    /// bubble's link, the right column's rows, the back button…): stopped as 3.1 stops it
    func followPageChanged() {
        // I13c: a page shown not by the user (navQuiet: what a number opens, slotOpenLast, as the follow does) goes on
        guard let f = following, !followShowing, navQuiet == 0 else { return }
        if code.current?.pageKey != f.page { followStop(.user) }
    }

    // MARK: the window's events (3.5)

    /// where an event landed: up from the view hit to a part the follow knows
    func followHit(_ e: NSEvent) -> FollowHit {
        // a card of chat.wheel's (3.4: chat.wheel's own; the window's door comes before chatWheelPress takes it)
        if let w = chatWheel, w.rects.contains(where: { $0.contains(root.convert(e.locationInWindow, from: nil)) }) { return .wheelCard }
        guard let cv = window.contentView else { return .other }
        guard let hit = cv.hitTest(e.locationInWindow) else { return .titleBar }
        var w: NSView? = hit
        while let x = w {
            if x === code.tabStrip {
                let p = x.convert(e.locationInWindow, from: nil)
                let button = e.type == .leftMouseDown ? 1 : (e.type == .otherMouseDown ? KeyMap.button(e) : 2)
                if let i = code.tabStrip.closeTarget(at: p, button: button), let fd = code.follow,
                   code.docs.indices.contains(i), code.docs[i] === fd { return .tabClose }
                return .tabStrip
            }
            if x is NSScroller, x.superview === code.scroll { return .codeScroller }
            if x === code.text || x === code.scroll { return .codeText }
            if x === code.spec.canvas { return .specPage }
            if x is SpecDivider { return .divider }
            if x === code.spec { return .rail }          // the spec page's panes: their rows open pages
            if x === code { return .codeText }           // the line numbers, the crumb row
            if x === navBox { return .nav }
            if x === rail { return .rail }
            if x === header.feedButton { return .feedButton }   // later-a A1: shows the feed only, the page stays
            if x === header { return .header }
            if x === status { return .band }
            if x === chat { return .chat }
            if x === split { return .divider }
            if x === scrim || x === overlay || x === confirm { return .overlay }
            w = x.superview
        }
        return .other
    }

    /// I13b: a left press that brings the window in front: it comes while the window is not in front, or it was made
    /// before the window came in front (the press that made the app active: its activation may be handled first).
    /// Where it lands is not asked (acceptsFirstMouse does not say the press acts: the header's words, a label, take
    /// it and do nothing); a press that does act stops the follow on its own way (perform, the page changed)
    func followFrontPress(_ e: NSEvent) -> Bool {
        e.type == .leftMouseDown && (!inFront() || e.timestamp <= frontSince)
    }

    /// a button's press (left, right, other not taken by the key input): stop or look. True: a left press that is
    /// looking (the window marks its release when AppKit's tracking ends)
    @discardableResult func followPress(_ e: NSEvent) -> Bool {
        guard following != nil else { return false }
        let kind: FollowEvent = e.type == .leftMouseDown ? .leftDown : (e.type == .rightMouseDown ? .rightDown : .otherDown)
        let hit = followHit(e)
        let front = followFrontPress(e)
        let k = followClass(kind, hit: hit, jump: kind == .leftDown && keymap.pointer(.pointerJump, e), double: e.clickCount >= 2,
                            front: front)
        if scenarioRunning { say("FOLLOW press kind=\(kind.rawValue) hit=\(hit.rawValue) class=\(k.rawValue) front=\(front ? 1 : 0)") }
        switch k {
        case .stop: followStop(.user); return false
        case .look: followLooked(); return kind == .leftDown
        case .none: return false
        }
    }
    func followScroll(_ e: NSEvent) {
        guard following != nil else { return }
        let hit = followHit(e)
        let k = followClass(.scrollWheel, hit: hit)
        if scenarioRunning { say("FOLLOW wheel hit=\(hit.rawValue) class=\(k.rawValue)") }
        if k == .look { followLooked() }
    }
    /// a key press the key input did not take, handed on to AppKit
    func followKeyPassed() {
        guard following != nil else { return }
        let k = followClass(.keyDown, hit: .other, codeFirst: window.firstResponder === code.text)
        if scenarioRunning { say("FOLLOW key passed class=\(k.rawValue)") }
        if k == .look { followLooked() }
    }
}

// MARK: I13w: the checkout a folder is in

extension Project {
    /// the checkouts' real paths, each with whether it is its repository's open checkout O (04 1.3)
    var checkoutList: [(path: String, open: Bool)] {
        checkouts.flatMap { repo, cos in cos.map { (path: $0.path, open: vIsOpenCheckout($0, top: top, repo: repo)) } }
    }
}

/// I13w (1 節 1, 2 節 1): the checkout holding a real path: the longest of those holding it (not the first)
func vCheckoutHolding(_ path: String, _ list: [(path: String, open: Bool)]) -> (path: String, open: Bool)? {
    list.filter { vUnder(path, $0.path) }.max { $0.path.count < $1.path.count }
}
