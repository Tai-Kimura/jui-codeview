import AppKit

// MARK: - I3 (I-fps-design 3.1; 03 15.3): ⇧W ⇧S step through the left list's files and open the one the list stops on
// in one tab used again, ⇧A ⇧D move between the tabs, ⌘⇧T opens the closed tabs again

/// a one-shot delay that a scenario drives by hand (VFILES moves its clock on instead of waiting); not the key input's
/// clock (I2's inputClock): VFILES's scenes with ⇧S held or tapped move both on
final class StepClock {
    /// a scenario's: nothing runs by itself, advance(_:) moves the clock on
    var manual = false
    private(set) var now: TimeInterval = 0
    private var due: (at: TimeInterval, run: () -> Void)?
    private var timer: Timer?
    var pending: Bool { timer != nil || due != nil }
    /// run once s seconds from now (what was waiting is dropped)
    func after(_ s: TimeInterval, _ run: @escaping () -> Void) {
        cancel()
        if manual { due = (now + s, run); return }
        timer = Timer.scheduledTimer(withTimeInterval: s, repeats: false) { [weak self] _ in self?.timer = nil; run() }
    }
    func cancel() { timer?.invalidate(); timer = nil; due = nil }
    /// manual: the clock moves on by s; what is due by then runs
    func advance(_ s: TimeInterval) {
        now += s
        if let d = due, d.at <= now + 1e-9 { due = nil; d.run() }
    }
}

/// a run of ⇧W ⇧S, and of ↑↓ in the left list (I3b): the row the list stopped on, opened once the keys stop (its tab
/// is CodePane.reuse while the run lasts)
final class FileRun {
    /// what the stop does, by the key that moved the list last (I3b): ⇧W ⇧S's screen opens it; ↑↓ open the rows that
    /// open when selected (an untracked file or folder: its message) and only set the rail's chain for a screen
    enum Target { case file(String), gitFile(String), change(String, [AIEdit]), screen(JApp, String), untracked(String), chain(JApp, String) }
    var target: Target?
    /// the row the list is on (selected again when the page that opened moved the list elsewhere)
    var row: NavItem? { didSet { key = row.map { ($0.k, $0.rel, $0.app, $0.screen, FileRun.agent(of: $0)) } } }
    /// the row's kind and path (a screen's: its app and name; an AI change's: the agent's row above it too, as two agents
    /// that wrote one file have a row each of that kind and path; I3e), to find it again when the list was made again
    /// (rebuildNav: the row is not in it any more)
    private(set) var key: (k: NavItem.K, rel: String?, app: JApp?, screen: String?, agent: String?)?
    /// the agent a row's key has: an AI change's (its agent's row's rel), no other kind's
    static func agent(of it: NavItem) -> String? { it.k == .change ? it.agentRel : nil }
    /// the first open of the run (the page shown then is recorded on back, once)
    var opened = false
    /// the stop came while ⇧W or ⇧S was held (I2i): nothing opened, the release of the step key opens at once. A move
    /// (fileStep) waits its own stop again
    var due = false
}

/// a closed tab, for ⌘⇧T: its page and place only (no content); the project it was made for is its page's
/// (PagePos.projectId)
struct ClosedTab {
    let pos: PagePos
    let diff: DiffKind
    let step: Int?
    let changeId: String?
}

/// the beeps of ⇧W ⇧S ⇧A ⇧D ⌘⇧T (VFILES prints the count: a beep is not seen in the output)
nonisolated(unsafe) var vStepBeeps = 0
/// the opens of the runs (fileStepSettle opening a page), for VFILES's scenes of a key held (I2i)
nonisolated(unsafe) var vStepOpens = 0
/// the stops of ↑↓ on a screen's row that set the rail's chain (fileStepSettle; not opens), for VFILES's L scenes (I3b)
nonisolated(unsafe) var vStepChains = 0

extension MainController {
    static let fileStepSettleSec: TimeInterval = 0.15
    static let closedTabLimit = 10
    /// the moves in the left list that go on with a run (I3b; its half pages, 15.11, and its pages, 15.12)
    static let listMoves: Set<KeyAction> = [.cursorUp, .cursorDown, .pageHalfUp, .pageHalfDown, .pageUp, .pageDown]
    /// the actions whose presses make a run and whose holds and releases it waits for (I2i; those in the list, I3b)
    static let stepActions: Set<KeyAction> = listMoves.union([.fileNext, .filePrev])

    func stepBeep() { vStepBeeps += 1; appBeep() }

    /// the rows ⇧W ⇧S stop on in the list shown, in its order: the tree's file rows in view (not inside a closed
    /// folder), the changes list's AI change and git rows (not the change review's rows: building one is heavy)
    func fileStepRows() -> [(row: Int, item: NavItem)] {
        var out: [(Int, NavItem)] = []
        for r in 0..<nav.outline.numberOfRows {
            guard let it = nav.outline.item(atRow: r) as? NavItem, it.rel != nil else { continue }
            switch (mode, it.k) {
            case (.tree, .file), (.changes, .change), (.changes, .gitFile), (.changes, .file): out.append((r, it))
            default: break
            }
        }
        return out
    }

    /// the run's row: the one it stopped on, or, when the list was made again since (rebuildNav: that row is gone),
    /// the row of the same key in the list now (kind and path; an AI change's agent too: I3e)
    func runRow(_ run: FileRun) -> NavItem? {
        guard let r = run.row else { return nil }
        if nav.outline.row(forItem: r) >= 0 { return r }
        guard let k = run.key else { return nil }
        for i in 0..<nav.outline.numberOfRows {
            if let it = nav.outline.item(atRow: i) as? NavItem, it.k == k.k, it.rel == k.rel, it.app === k.app, it.screen == k.screen,
               FileRun.agent(of: it) == k.agent {
                run.row = it
                return it
            }
        }
        return nil
    }

    /// the list made again in the middle of a run (rebuildNav: the row it stopped on is gone), before a step of ⇧W ⇧S
    /// or ↑↓: the row is found again (runRow) and the step goes on from it. A row with no path is not looked for (its
    /// kind alone finds another row of that kind, as another agent's header): the run ends unopened, and the step goes
    /// on from the list's selection as a new run (03 15.3; I3b, ⇧W ⇧S's I3c)
    func rejoinRun() {
        guard let run = fileRun, let r = run.row, nav.outline.row(forItem: r) < 0 else { return }
        if r.rel == nil { fileStepInterrupt(keep: false) } else if let again = runRow(run) { nav.select(again) }
    }

    /// ⇧S (d 1) / ⇧W (d -1): the list's selection moves to the next or previous file and is scrolled into view; the
    /// focus stays where it is. The file opens once the keys stop for 0.15 s (fileStepSettle). A beep at either end
    /// (no wrap: the list is long). The page shown goes on back once, at the run's first open
    func fileStep(_ d: Int) {
        guard current != nil else { stepBeep(); return }
        rejoinRun()
        var target: FileRun.Target?
        var row: NavItem?
        if mode == .screens {
            let all = screenOrder()
            var at: Int?
            if let it = nav.selected, it.k == .screen, let a = it.app, let s = it.screen { at = all.firstIndex { $0.0 === a && $0.1 == s } }
            else if let (a, s) = currentScreen() { at = all.firstIndex { $0.0 === a && $0.1 == s } }
            let i = at.map { $0 + d } ?? (d > 0 ? 0 : all.count - 1)
            guard i >= 0 && i < all.count else { stepBeep(); return }
            let (app, s) = all[i]
            target = .screen(app, s)
            if let appItem = nav.roots.first(where: { $0.app === app }) {
                nav.outline.expandItem(appItem)
                row = appItem.kids().first { $0.screen == s }
            }
        } else {
            let rows = fileStepRows()
            let sel = nav.outline.selectedRow
            let hit = d > 0 ? rows.first { $0.row > sel } : (sel < 0 ? rows.last : rows.last { $0.row < sel })
            guard let h = hit, let rel = h.item.rel else { stepBeep(); return }
            row = h.item
            switch h.item.k {
            case .gitFile: target = .gitFile(rel)
            case .change: target = .change(rel, h.item.edits)
            default: target = .file(rel)
            }
        }
        if fileRun == nil { fileRun = FileRun() }
        fileRun?.target = target
        fileRun?.row = row
        fileRun?.due = false
        if let row { nav.select(row) }
        updateCrumb()
        stepClock.after(MainController.fileStepSettleSec) { [weak self] in self?.fileStepStop() }
    }

    /// I3b (03 15.3): cursor.up and cursor.down make a run only with the focus in the left list and the current
    /// project's page in front (another project's tab: the row opens at once, as before; the next ↑↓ are a run)
    func listStepping() -> Bool {
        guard window.firstResponder === nav.outline else { return false }
        return !(code.current.map(otherProjectTab) ?? false)
    }

    /// I3b: what the stop of ↑↓ on a row does, as the row selected alone did before (navSelected's activate false):
    /// a file, a git row, an AI change and an untracked file or folder (its message) open; a screen sets the rail's
    /// chain only; the other rows do nothing (nil: the run's tab keeps what it showed, the run goes on). Every kind is
    /// named: a kind added is decided here when it is compiled
    func listTarget(_ it: NavItem) -> FileRun.Target? {
        switch it.k {
        case .file: return it.rel.map { .file($0) }
        case .gitFile: return it.rel.map { .gitFile($0) }
        case .change: return it.rel.map { .change($0, it.edits) }
        case .untracked: return .untracked(it.rel ?? "")
        case .screen:
            guard let app = it.app, let s = it.screen else { return nil }
            return .chain(app, s)
        case .dir, .fold, .app, .header, .session, .agent, .group, .outside, .hunk, .slot, .chainFile, .message, .rule,
             .ghunk, .aiEdit, .decl, .diffView, .step, .jump, .review: return nil
        }
    }

    /// I3b (03 15.3): ↑ (d -1) / ↓ (d 1) in the left list (15.11, 15.12: more rows at once, half or all of those shown): the
    /// selection moves, every row as before (a folder, a screen, a review, the fold and the jump too; at either end it
    /// stays, with no beep, and nothing changes), in a run as ⇧W ⇧S's: nothing opens while the keys go on, the row
    /// stopped on does what it did when selected (listTarget) at the stop or the release, in the run's tab. The list made again in the middle of the run: as
    /// ⇧W ⇧S's (rejoinRun)
    func listStep(_ d: Int) {
        rejoinRun()
        guard let it = nav.step(d) else { return }
        if fileRun == nil { fileRun = FileRun() }
        fileRun?.target = listTarget(it)
        fileRun?.row = it
        fileRun?.due = false
        updateCrumb()
        stepClock.after(MainController.fileStepSettleSec) { [weak self] in self?.fileStepStop() }
    }

    /// the keys stopped 0.15 s (03 15.3; I2i): while a step key is held (⇧W ⇧S, ↑↓ in the list; its key down, its
    /// button not let go) or a sequence of keys waits (15.11: ]f ]f, j then gt), nothing opens, the run only notes that
    /// it is due, and the stop waits again (a release that does not come, as the key input's away, opens it then); else
    /// what the list stopped on opens
    func fileStepStop() {
        guard let run = fileRun, run.target != nil else { stepClock.cancel(); return }
        if input.waiting != nil || input.holding(MainController.stepActions) {
            run.due = true
            stepClock.after(MainController.fileStepSettleSec) { [weak self] in self?.fileStepStop() }
            return
        }
        fileStepSettle()
    }

    /// the release of a step key (⇧W ⇧S, ↑↓; KeyStep.released; I2i, I3b): a press held (it repeated) or one the stop
    /// came for while held (due) opens at once, unless another step key is still held (then it is due, for that one's
    /// release); a tap waits for the stop
    func fileStepReleased(_ t: KeyInput.Tap) {
        guard MainController.stepActions.contains(t.action), let run = fileRun, run.target != nil, t.repeated || run.due else { return }
        if input.waiting != nil || input.holding(MainController.stepActions) { run.due = true; return }
        fileStepSettle()
    }

    /// opens the row the list stopped on, in the run's tab (the first open of a run makes it). One place for both ways
    /// in: the stop (fileStepStop), the release of the step key (fileStepReleased; 03 15.3). A screen's row stopped on
    /// by ↑↓ sets the rail's chain only (I3b): no open, nothing on back (a file opened after it is the run's first open)
    func fileStepSettle() {
        stepClock.cancel()
        guard let run = fileRun, let t = run.target, let p = current else { return }
        run.target = nil
        run.due = false
        if case .chain(let app, let s) = t {
            vStepChains += 1
            chain = chainFor(app, s)
            updateRail()
            return
        }
        vStepOpens += 1
        // back: once a run, the page shown before its first open (a run that opens nothing leaves back and forward)
        if !run.opened {
            run.opened = true
            recordPage()
        }
        code.reuseArmed = true
        switch t {
        case .file(let rel): openFile(rel, record: false)
        case .gitFile(let rel): code.show(buildGitDiffDoc(p, rel: rel))
        case .change(let rel, let edits): openDiff(rel, edits: edits)
        case .screen(let app, let s): openScreen(app, s, record: false)
        case .untracked(let rel): openUntracked(rel)
        case .chain: break
        }
        code.reuseArmed = false
        // the page shown selects its own row (revealInNav); the list stays on the row the keys stopped on
        if let r = runRow(run), nav.selected !== r { nav.select(r) }
    }

    /// another action (a key; keep: true opens what the list stopped on first, so the key acts on it) or a mouse
    /// press (keep: false: what was not opened yet is not) ends the run: its tab is an ordinary tab again
    func fileStepInterrupt(keep: Bool) {
        guard let run = fileRun else { return }
        if keep && run.target != nil { fileStepSettle() }
        stepClock.cancel()
        fileRun = nil
        code.reuse = nil
    }

    /// the page a list's row opens (of the rows a run stops on) is the one shown: e and Return on it neither open it
    /// again nor put it on back (after a run they find it opened: fileStepInterrupt). Another project's tab of the same
    /// path is not it: the row opens the current project's page (12 2.1)
    func navRowShown(_ it: NavItem) -> Bool {
        guard let d = code.current, !otherProjectTab(d) else { return false }
        switch it.k {
        case .file: return d.view == .file && !d.isDiff && d.rel == it.rel
        case .gitFile: return d.isDiff && d.diffKind == .git && d.rel == it.rel
        case .change: return d.isDiff && (d.diffKind == .net || d.diffKind == .steps) && d.rel == it.rel
        case .screen:
            guard let app = it.app, let s = it.screen else { return false }
            return d.rel == app.specPath(s) && ((d.view == .file && !d.isDiff) || d.view == .board)
        default: return false
        }
    }

    /// ⇧D (d 1) / ⇧A (d -1): the tab to the right or left; at either end round to the other end. The tab shown is
    /// scrolled into view in the strip (CodePane.show). A beep with no other tab to go to
    func tabStep(_ d: Int) {
        let n = code.docs.count
        guard n > 0 else { stepBeep(); return }
        let i = code.current.flatMap { c in code.docs.firstIndex { $0 === c } }
        let j = i.map { (($0 + d) % n + n) % n } ?? (d > 0 ? 0 : n - 1)
        if code.docs[j] === code.current { stepBeep(); return }
        code.select(j)
    }

    /// a tab of an untracked file: a message, not the file (git ls-files does not have it, so it is not read): no page
    /// to go back to or to open again. Its document keeps its path for the chat (openUntracked: noPath is false); an
    /// untracked folder's is noPath
    func untrackedTab(_ d: CodeDoc) -> Bool {
        guard d.view == .file, !d.isDiff, d.visual == nil else { return false }
        let p = projects.first { $0.id == d.projectId } ?? current
        return p?.untracked.contains(d.rel) ?? false
    }

    /// the page and place of a tab, shown or not (the shown one's caret is the text view's), with its project, as
    /// currentPos: nil for a heading's or a folder's tab (noPath) and an untracked file's message
    func closedPos(_ d: CodeDoc) -> PagePos? {
        guard !d.noPath, !untrackedTab(d) else { return nil }
        let pid = d.projectId ?? current?.id
        switch d.view {
        case .file, .diff:
            guard !d.rel.isEmpty else { return nil }
            if let v = d.visual { return PagePos(rel: d.rel, view: .file, line: v.selectedLine, anchor: nil, projectId: pid) }
            let caret = d === code.current ? code.text.selectedRange().location : d.caret
            let l = d.lineCount == 0 ? 0 : d.lineIndex(forOffset: caret)
            if d.isDiff { return PagePos(rel: d.rel, view: .diff, line: l, anchor: nil, projectId: pid) }      // a diff: its display line
            return PagePos(rel: d.rel, view: .file, line: d.fileLine.isEmpty ? 1 : Int(d.fileLine[min(l, d.fileLine.count - 1)]), anchor: nil,
                           projectId: pid)
        case .board: return PagePos(rel: d.rel, view: .board, line: 0, anchor: selectedPartId(d), change: d.vChange, projectId: pid)
        case .part(let id): return PagePos(rel: d.rel, view: .part(id), line: 0, anchor: selectedRowKey(d), change: d.vChange, projectId: pid)
        case .review(let id): return PagePos(rel: "", view: .review(id), line: 0, anchor: reviewAnchor(d), projectId: pid)
        }
    }

    /// a tab the user closes (x, ⌘W, the ×, the wheel button) is kept for ⌘⇧T: the last 10, newest last. The tabs the
    /// 8-tab limit closes, and the ones the program closes, are not; nor a page that is no tab (showTransient's: the
    /// welcome, a review not found), nor an untracked file's message
    func rememberClosed(_ d: CodeDoc) {
        guard code.docs.contains(where: { $0 === d }), let pos = closedPos(d) else { return }
        closedTabs.append(ClosedTab(pos: pos, diff: d.diffKind, step: d.stepIndex, changeId: d.changeId))
        if closedTabs.count > MainController.closedTabLimit { closedTabs.removeFirst(closedTabs.count - MainController.closedTabLimit) }
    }

    /// the project a closed tab opens in now, nil when it cannot open now: of the current project, a change's file
    /// needs its review, a board or a part its screen, a review its change; of another project (still there), only a
    /// file and a git diff are built (the others need that project loaded)
    func closedOpens(_ t: ClosedTab, _ cur: Project) -> Project? {
        if let pid = t.pos.projectId, pid != cur.id {
            guard let o = projects.first(where: { $0.id == pid }) else { return nil }
            switch (t.pos.view, t.diff) {
            case (.file, _), (.diff, .git): return o
            default: return nil
            }
        }
        switch t.pos.view {
        case .file: return cur
        case .diff: return t.diff != .change || t.changeId.flatMap({ reviews[rkey(cur.id, $0)] }) != nil ? cur : nil
        case .board, .part: return cur.screen(for: t.pos.rel) != nil ? cur : nil
        case .review(let id): return cur.changes.contains(where: { $0.id == id }) ? cur : nil
        }
    }

    /// ⌘⇧T: the newest closed tab that can open now opens again, at its place, and only it leaves the list (the newer
    /// ones that cannot stay, for when they can: their project's turn); the page shown before is recorded once it has
    /// opened (recordPage: on its own project's back). A tab made for another project opens from that project's files,
    /// as a tab of that project (its documents carry its id: otherProjectTab), never from the current project's same
    /// path. A beep when none can open now (the list stays as it is)
    func reopenTab() {
        guard let cur = current, let i = closedTabs.lastIndex(where: { closedOpens($0, cur) != nil }),
              let p = closedOpens(closedTabs[i], cur) else { stepBeep(); return }
        let t = closedTabs.remove(at: i)
        let before = currentPos()
        let rel = t.pos.rel
        if p !== cur {
            let d = t.pos.view == .file ? buildFileDoc(p, rel: rel) : buildGitDiffDoc(p, rel: rel)
            code.show(d, displayLine: t.pos.view == .file ? d.displayLine(forFileLine: t.pos.line) : min(t.pos.line, max(0, d.lineCount - 1)))
        } else {
            switch t.pos.view {
            case .file: openFile(rel, fileLine: t.pos.line, record: false)
            case .diff:
                switch t.diff {
                case .git: code.show(buildGitDiffDoc(p, rel: rel))
                case .change: if let r = t.changeId.flatMap({ reviews[rkey(p.id, $0)] }) { code.show(buildChangeFileDoc(p, r, rel)) }
                case .steps, .step: openDiff(rel, kind: t.diff, step: t.step)
                default: openDiff(rel)
                }
                if let d = code.current, d.rel == rel, d.isDiff, t.pos.line < d.lineCount { code.goTo(displayLine: t.pos.line) }
            default: _ = openPage(t.pos)      // the current project's, and closedOpens has its screen or its change: it opens
            }
        }
        if let before { recordPage(before) }
    }
}
