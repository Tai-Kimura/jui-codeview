import AppKit

// MARK: - the files found by name (11 3), for the model tests (scenario VMODEL only)

extension VStore {
    /// VGENFILE per platform (the generated test) and VUNITFILES per target and platform (the unit tests), from a
    /// new build on `files`. Off the main thread (uses queue.sync); `files` is made on the main thread.
    static func probeFiles(_ p: Project, app: JApp, screen: String, targets: [String], files: VFiles) -> [String] {
        queue.sync {
            let b = VBuild(p: p, app: app, files: files, change: nil)
            guard b.decideScreen(screen) else { return [] }
            b.loadRecords()
            var out: [String] = []
            for q in vPlatforms {
                guard let x = b.plats[q] else { continue }
                out.append("VGENFILE \(q) state=\(x.gen.state) rel=\(x.gen.rel ?? "-") candidates=\(x.gen.candidates.joined(separator: ","))")
            }
            for t in targets {
                for q in vPlatforms {
                    let rels = b.unitFiles(target: t, platform: q, recorded: b.recordedRels(b.plats[q]?.run, role: "unit-test"))
                    out.append("VUNITFILES \(t) \(q) files=\(rels.joined(separator: ","))")
                }
            }
            return out
        }
    }
}

extension Scenario {
    /// VMODEL.files=1: the files found by name, with VMODEL.units' targets, on VMODEL.tree: "" (the disk), "commit"
    /// (the top repository's HEAD as a commit tree) or "work:<folder>" (a linked worktree's files, as a review reads them)
    func vProbeFiles(_ app: JApp, _ name: String, _ next: @escaping () -> Void) {
        guard cfg.int("VMODEL.files", 0) == 1, let disk = VDiskFiles(p) else { next(); return }
        let p = self.p, targets = cfg.list("VMODEL.units"), tree = cfg.str("VMODEL.tree")
        let files: VFiles
        if tree == "commit" {
            let sha = String(decoding: git(["rev-parse", "HEAD"], in: p.top), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            files = VTree(top: p.top, repo: "", source: .commit(dir: p.top, sha: sha), disk: disk, submodules: p.submodules, cache: VTreeCache())
        } else if tree.hasPrefix("work:") {
            files = VTree(top: p.top, repo: "", source: .workdir(String(tree.dropFirst(5))), disk: disk, submodules: p.submodules, cache: VTreeCache())
        } else { files = disk }
        say("VPROBE tree=\(tree.hasPrefix("work:") ? "work" : (tree.isEmpty ? "disk" : tree))")
        DispatchQueue.global().async {
            let t0 = Date()
            let lines = VStore.probeFiles(p, app: app, screen: name, targets: targets, files: files)
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            DispatchQueue.main.async { for l in lines { say(l) }; say("VPROBETIME \(name) ms=\(ms)"); next() }
        }
    }

    /// VMODEL.refresh between rounds, as the app's timer does when .git/index changes: "all" reads the index time, the
    /// tracked table and the status at once; "split" reads the index time before round 2 and the table and the status
    /// before round 3 (the time is newer than the table between the two, as while ls-files runs); "status" reads only
    /// the status (the untracked files), as when the window comes to the front
    func vRefreshList(_ n: Int, _ next: @escaping () -> Void) {
        let mode = cfg.str("VMODEL.refresh")
        func table() { p.table = p.readTable(); p.refreshStatus() }
        switch mode {
        case "all": p.indexMTime = Project.mtime(p.top + "/.git/index"); table()
        case "split": if n == 1 { p.indexMTime = Project.mtime(p.top + "/.git/index") } else { table() }
        case "status": p.refreshStatus()                         // the untracked files only (the table is not read)
        default: break
        }
        next()
    }

    /// VMODEL.mem=1: the footprint now and its peak so far, the malloc bytes in use, and what the scenario and the
    /// store hold, at each stage of a screen (where a peak is made: building, the dump's lines, the probe, the check)
    func vMem(_ tag: String, kept: Int) {
        guard cfg.int("VMODEL.mem", 0) == 1 else { return }
        var st = malloc_statistics_t(); malloc_zone_statistics(nil, &st)
        let mb = { (b: UInt64) in String(format: "%.1f", Double(b) / 1_048_576) }
        say("VMEM \(tag) fp=\(mb(physFootprintBytes())) peak=\(mb(physFootprintPeakBytes())) inuse=\(mb(UInt64(st.size_in_use))) kept=\(kept) models=\(VStore.models.count)")
    }

    /// VMODEL.change=commit: the screens are built from a change whose tree is HEAD's commit (the branch from HEAD's
    /// parent to HEAD, its tags read as a change's are), a new tree cache per build; VMODEL.retry: the first wait of
    /// 02 8.4.1, in seconds
    func vModelChange() -> VChangeRef? {
        if cfg.int("VMODEL.retry", 0) > 0 { VStore.retryBase = Double(cfg.int("VMODEL.retry", 30)) }
        return vHeadChange(cfg.str("VMODEL.change"))
    }

    /// "commit": HEAD's parent to HEAD in the top repository; "sub:<folder>": the same in that submodule (the files
    /// outside it from the disk); "work:<path>": the uncommitted edits of the checkout at path; "work:.": the same for the
    /// open checkout (Project.top as it is); "subwork:<folder>": the uncommitted edits of that submodule's checkout in the
    /// open checkout
    func vHeadChange(_ what: String) -> VChangeRef? {
        func rev(_ r: String, _ d: String) -> String {
            String(decoding: git(["rev-parse", "--verify", "-q", r], in: d), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var repo = "", dir = p.top
        if what.hasPrefix("work:") || what.hasPrefix("subwork:") {
            let zero = String(repeating: "0", count: 40)
            var r = "", d = ""
            if what.hasPrefix("subwork:") {
                r = String(what.dropFirst(8))
                if r.isEmpty { return nil }
                d = p.top + "/" + r
            } else {
                d = String(what.dropFirst(5))
                if d == "." { d = p.top }                // the open checkout: Project.top as it is
            }
            return VChange(id: "w|\(r)|probe", kind: .uncommitted, repo: r, dir: d, branch: nil, target: "", checkout: nil, base: nil,
                           before: zero, tip: zero, ahead: 0, subject: "", tipTime: Date(), fileCount: 0, untracked: 0, plus: 0, minus: 0, old: false)
        }
        if what.hasPrefix("sub:") { repo = String(what.dropFirst(4)); dir = p.top + "/" + repo }
        else if what != "commit" { return nil }
        let tip = rev("HEAD", dir), parent = rev("HEAD~1", dir)
        return VChange(id: "b|\(repo)|probe", kind: .branch, repo: repo, dir: dir, branch: "probe", target: "", checkout: nil, base: nil,
                       before: parent.count == 40 ? parent : tip, tip: tip, ahead: 1, subject: "", tipTime: Date(), fileCount: 0,
                       untracked: 0, plus: 0, minus: 0, old: false)
    }

    /// VMODEL.gitcalls=1: the git calls one isStale makes (a commit's stamps are not asked again), counted once the
    /// list of changes is not being read (30 s at most, then "VMODEL timeout list" and no question)
    func vStaleCounted(_ old: VScreen, _ name: String, _ next: @escaping () -> Void) {
        let t0 = Date()                                   // real time, not VStore.now()
        func go() {
            if p.changesBusy {
                if Date().timeIntervalSince(t0) > 30 { say("VMODEL timeout list"); next(); return }
                after(0.1, go); return
            }
            vGitFailLock.lock(); vGitCounting = true; vGitCalls = 0; vGitCallsBy = [:]; vGitFailLock.unlock()
            VStore.isStale(old) { stale in
                vGitFailLock.lock(); let n = vGitCalls; let by = vGitCallsBy; vGitCounting = false; vGitFailLock.unlock()
                say("VSTALE screen=\(name) stale=\(stale ? 1 : 0)")
                let tail = n >= 1 ? " by=" + by.keys.sorted().map { "\($0)=\(by[$0]!)" }.joined(separator: " ") : ""
                say("VGITCALLS screen=\(name) n=\(n) failed=\(old.gitFailure == nil ? 0 : 1)\(tail)")
                next()
            }
        }
        go()
    }

    /// VMODEL.recheck=1: only 04 7.1 1 (the re-check before a review page is built) on the change, and the gitRead calls
    /// it makes, counted once the list of changes is not being read (30 s at most, then "VMODEL timeout list"); then,
    /// not counted: whether the change's folder is still a listed checkout (04 4.2 2), and whether the project notice of
    /// 02 9 would be shown for that folder and for the app's spec folder (Project.untrackedRoot)
    func vRecheckLine(_ app: JApp, _ change: VChangeRef?, _ next: @escaping () -> Void) {
        guard cfg.int("VMODEL.recheck", 0) == 1, let ch = change as? VChange else { next(); return }
        let t0 = Date()                                   // real time, not VStore.now()
        func go() {
            if p.changesBusy {
                if Date().timeIntervalSince(t0) > 30 { say("VMODEL timeout list"); next(); return }
                after(0.1, go); return
            }
            let proj = self.p
            let notice = Project.untrackedRoot(ch.dir, top: proj.top, table: proj.table) ? 1 : 0
            let specNotice = Project.untrackedRoot(proj.top + "/" + app.specDir, top: proj.top, table: proj.table) ? 1 : 0
            let input = VReviewInput(change: ch, disk: VDiskFiles(proj), ai: nil, sessions: [], author: nil, now: Date())
            vGitFailLock.lock(); vGitCounting = true; vGitCalls = 0; vGitCallsBy = [:]; vGitFailLock.unlock()
            DispatchQueue.global(qos: .userInitiated).async {
                let r = VReviewBuilder(proj, input).recheck()
                vGitFailLock.lock(); let n = vGitCalls; vGitCounting = false; vGitFailLock.unlock()
                let what: String
                switch r {
                case nil: what = "continue"
                case .some(.gone): what = "gone"
                case .some(.failed): what = "failed"
                case .some(.noCommit): what = "nocommit"
                case .some(.ready): what = "ready"
                }
                let dir = realpathStr(ch.dir) ?? ch.dir
                let listed = vListCheckouts(proj.top).contains { $0.path == dir } ? 1 : 0     // G1, after the count
                DispatchQueue.main.async {
                    say("VRECHECK result=\(what) calls=\(n) listed=\(listed) notice=\(notice) specnotice=\(specNotice)"); next()
                }
            }
        }
        go()
    }

    /// VMODEL.subfail=1: a failure in a submodule's tree cache shows in the top cache's totals and texts
    func vSubFailLine() {
        guard cfg.int("VMODEL.subfail", 0) == 1 else { return }
        let top = VTreeCache(), sub = VTreeCache()
        top.subTrees["s|" + String(repeating: "1", count: 40)] = sub
        sub.fail(GitOut(status: -2, out: Data()), ["ls-tree", "-r", "-z"])
        say("VSUBFAIL total=\(top.totalFailures) own=\(top.failureCount) what='\(top.anyFailure ?? "-")' long='\(top.anyFailureLong ?? "-")'")
    }

    /// VMODEL.gitfail ["<round>|<git word>|<text>|timeout or <exit code>"]: the git calls that fail in that round
    func vGitFailRound(_ n: Int) {
        var rules: [VGitFailRule] = []
        for e in cfg.list("VMODEL.gitfail") {
            let f = e.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard f.count == 4, Int(f[0]) == n else { continue }
            rules.append(VGitFailRule(verb: f[1], has: f[2], status: vGitFailStatus(f[3])))
        }
        vGitFailLock.lock(); vGitFailRules = rules; vGitFailLock.unlock()
        if !cfg.list("VMODEL.gitfail").isEmpty { say("VGITFAIL round=\(n) rules=\(rules.map { $0.verb }.joined(separator: ","))") }
    }

    /// 02 8.4.1: whether the model was built while git failed, whether the store kept it, the builds in a row and the
    /// wait, the record store's place, the tags, and the first notice
    func vIncompleteLine(_ s: VScreen?, _ name: String, _ app: JApp, _ change: VChangeRef?) {
        guard cfg.int("VMODEL.retrycheck", 0) == 1, let k = VStore.cacheKey(p, app: app, screen: name, change: change) else { return }
        let e = VStore.retries[k]
        let kept = s != nil && VStore.models[k] === s
        let wait = e.map { Int(($0.at - VStore.now()).rounded()) } ?? 0
        let tags = s.map { m in m.parts.filter { $0.tag != nil }.count + m.parts.reduce(0) { $0 + $1.rows.filter { $0.tag != nil }.count } } ?? 0
        say("VINCOMPLETE screen=\(name) model=\(s == nil ? 0 : 1) failed=\(s?.gitFailure != nil || (s == nil && e != nil) ? 1 : 0) kept=\(kept ? 1 : 0) n=\(e?.n ?? 0) wait=\(wait) records=\(s.map { $0.storeFound ? 1 : 0 } ?? 0) tags=\(tags)")
        if let s { for (warn, text) in vNotices(s).prefix(1) { say("VNOTICE \(warn ? "warn" : "info") '\(text)'") } }
        else if let e { say("VNOTICE warn '\(VText.boardGitFailed(e.text))'") }
    }

    /// 02 8.4.1: the model is checked before its wait and again once the wait has passed (the clock moved, not waited,
    /// and put back after); with no model, whether the failed page may be read again (verifyTick's question)
    func vRetryCheck(_ old: VScreen?, _ name: String, _ app: JApp, _ change: VChangeRef?, _ next: @escaping () -> Void) {
        let k = VStore.cacheKey(p, app: app, screen: name, change: change) ?? ""
        func skip() -> Double { VStore.retries[k].map { max(0, $0.at - VStore.now()) + 1 } ?? 0 }
        guard let old else {
            say("VRETRYDUE screen=\(name) when=before due=\(VStore.retryDue(k) ? 1 : 0)")
            let d = skip(); VStore.clockSkew += d
            say("VRETRYDUE screen=\(name) when=after due=\(VStore.retryDue(k) ? 1 : 0)")
            VStore.clockSkew -= d
            next(); return
        }
        VStore.isStale(old) { before in
            say("VSTALE screen=\(name) when=before stale=\(before ? 1 : 0)")
            if before { next(); return }
            let d = skip(); VStore.clockSkew += d
            VStore.isStale(old) { after in
                VStore.clockSkew -= d
                say("VSTALE screen=\(name) when=after stale=\(after ? 1 : 0)"); next()
            }
        }
    }

    /// VMODEL.race=<round> (02 8.4.1 A): the old model is asked twice whether it is stale around a build of the same key,
    /// and each "stale" loads it; one build only, the key's count up by one. The order is VMODEL.racefirst's (below)
    func vRaceCheck(_ old: VScreen, _ name: String, _ app: JApp, _ change: VChangeRef?, _ next: @escaping (VScreen?) -> Void) {
        let k = VStore.cacheKey(p, app: app, screen: name, change: change) ?? ""
        let d = VStore.retries[k].map { max(0, $0.at - VStore.now()) + 1 } ?? 0
        VStore.clockSkew += d
        let n0 = VStore.retries[k]?.n ?? 0
        var answers = 0
        var result: VScreen?
        var tOwn: Double?                                 // when the scenario's own load answered: the wait is measured from here
        func finish() {
            answers += 1
            guard answers == 3 else { return }
            let builds = (VStore.gens[k] ?? 0) - g0          // every load that built moved the key's generation
            say("VRACE screen=\(name) builds=\(builds) n=\(n0)->\(VStore.retries[k]?.n ?? 0) wait=\(VStore.retries[k].map { Int(($0.at - (tOwn ?? VStore.now())).rounded()) } ?? 0)")
            VStore.clockSkew -= d
            next(result)
        }
        let g0 = VStore.gens[k] ?? 0
        func ask() {
            for _ in 0..<2 {
                VStore.isStale(old) { stale in
                    if stale { VStore.load(self.p, app: app, screen: name, change: change) { _ in finish() } } else { finish() }
                }
            }
        }
        // racefirst=load (as in the app: a tick during a build queues behind it): the answers come after the failed
        // result, so they see its new wait (kept on the key). racefirst=stale: the two questions go on the queue first,
        // so their answers come before the result and join the build under way (no forget in isStale's git branch).
        // Each "stale" loads, as verifyTick does.
        if cfg.str("VMODEL.racefirst") == "load" {
            VStore.load(p, app: app, screen: name, change: change) { s in result = s; tOwn = VStore.now(); finish() }
            ask()
        } else {
            ask()
            VStore.load(p, app: app, screen: name, change: change) { s in result = s; tOwn = VStore.now(); finish() }
        }
    }

    /// VMODEL.waits=1: the waits in a row (30, 60, … 600) and the 16 keys kept at most, on keys of their own; mono=1
    /// when the wait's clock is CLOCK_MONOTONIC_RAW (now() less clockSkew is within 5 seconds of it)
    func vWaitsLine() {
        guard cfg.int("VMODEL.waits", 0) == 1 else { return }
        let base = VStore.retryBase; VStore.retryBase = 30
        var w: [Int] = []
        for n in 1...7 { w.append(Int(VStore.retryWait(n))) }
        for i in 0..<20 { VStore.noteRetry("waits-\(i)", "x", asked: VStore.now()) }
        let kept = VStore.retryOrder.filter { $0.hasPrefix("waits-") }
        let own = VStore.now() - VStore.clockSkew
        let raw = Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1_000_000_000
        let mono = abs(own - raw) < 5 ? 1 : 0
        say("VWAITS waits=\(w.map(String.init).joined(separator: ",")) keys=\(kept.count) first=\(kept.first ?? "-") last=\(kept.last ?? "-") mono=\(mono)")
        for k in kept { VStore.clearRetry(k) }
        VStore.retryBase = base
    }

    /// VMODEL.recount=1 (02 8.4.1 3): one key's failed builds, the record store's place timing out each time: the
    /// count starts again only when a build is asked for 600 seconds or more after the last wait ended
    func vRecount(_ app: JApp, _ name: String, _ done: @escaping () -> Void) {
        guard cfg.int("VMODEL.recount", 0) == 1, let k = VStore.cacheKey(p, app: app, screen: name, change: nil) else { done(); return }
        let base0 = VStore.retryBase; VStore.retryBase = 30
        let skew0 = VStore.clockSkew
        vGitFailLock.lock(); vGitFailRules = [VGitFailRule(verb: "rev-parse", has: "--git-common-dir", status: -2)]; vGitFailLock.unlock()
        VStore.clearRetry(k)
        /// moves the clock to `past` seconds after the key's wait ends (none: as it is); `later`: moved on by that many
        /// seconds once the build is asked for, before its result comes
        func step(_ tag: String, past: Double?, later: Double, _ next: @escaping () -> Void) {
            if let past, let at = VStore.retries[k]?.at { VStore.clockSkew += at - VStore.now() + past }
            // built each time: no model in the store, the record store's place asked again
            VStore.models.removeValue(forKey: k); VStore.modelOrder.removeAll { $0 == k }
            VStore.queue.sync { VStore.locatedCache.removeAll() }
            VStore.load(p, app: app, screen: name, change: nil) { _ in
                say("VRECOUNT screen=\(name) step=\(tag) n=\(VStore.retries[k]?.n ?? 0)")
                next()
            }
            VStore.clockSkew += later
        }
        step("first", past: nil, later: 0) {
            step("soon", past: 1, later: 0) {
                step("late", past: 601, later: 0) {
                    step("slow", past: 1, later: 700) {
                        // near: asked 570 s after the last wait ended: the count goes on (it is measured from the wait's
                        // end; from when the failure was noted it would be 630 s, and the count would start again)
                        step("near", past: 570, later: 0) {
                            vGitFailLock.lock(); vGitFailRules = []; vGitFailLock.unlock()
                            VStore.clearRetry(k); VStore.clockSkew = skew0; VStore.retryBase = base0
                            done()
                        }
                    }
                }
            }
        }
    }

    // MARK: 02 8.4.1 on the page (VGITFAIL, frontmost): the failed pages, their waits and verifyTick

    /// waits until what was asked of the store is done: the questions and builds on its queue so far, the answers they
    /// sent to the main thread, and every build those answers started (a page shows the build's model once it is done)
    func vSettle(_ then: @escaping () -> Void) {
        VStore.queue.async {
            DispatchQueue.main.async {
                self.vWait({ VStore.waiting.isEmpty }, { self.after(0.1, then) }, limit: 60)
            }
        }
    }

    /// VCHAIN (03 2.8, 09 V2-35): two checkouts of one repository as projects (A = --project, B = the other), the same
    /// app folder and screen. A line per step: the chain chainFor gives (chain=), the chain variable (shown=) and the
    /// chainFile rows drawn in the rail (rail=). A binding hint is remembered on A's layout (hints=, A's keys). After
    /// STATE VCHAIN-add (a related file added to A and staged) with the rail's second chain row selected, applyTable
    /// gets A's list read again (no 5-second wait): railSel= is the rail's selected row after it. The same list once
    /// more must keep A's remembered chain (kept=1). Then another screen picked in the list (not opened) and STATE
    /// VCHAIN-preview (one more file added and staged): the rail keeps that screen's chain (preview).
    func vChain(_ done: @escaping () -> Void) {
        let a = p
        guard let b = c.projects.first(where: { $0 !== a }) else { say("VCHAIN no second project"); done(); return }
        func name(_ path: String?) -> String { path.map { ($0 as NSString).lastPathComponent } ?? "-" }
        /// the chain's files in slot order, each by its last path component and 1 or 0 (exists: tracked)
        func files(_ ch: Chain?) -> String {
            guard let ch else { return "-" }
            return ch.slots.flatMap { $0 }.map { name($0.path) + ":" + ($0.exists ? "1" : "0") }.joined(separator: ",")
        }
        func railRows() -> [NavItem] { c.rail.nav.roots.filter { $0.k == .chainFile } }
        func hints() -> Int { c.hintCache.keys.filter { $0.hasPrefix(a.id + "|") }.count }
        func app() -> JApp? { c.current?.apps.first(where: { $0.dir == cfg.app }) }
        func open(_ next: @escaping () -> Void) {
            guard let app = app() else { say("VCHAIN no app"); done(); return }
            c.openFile(app.specPath(cfg.screen))
            after(0.3, next)
        }
        func line(_ tag: String, screen: String? = nil, more: String = "") {
            guard let pr = c.current, let app = app() else { say("VCHAIN \(tag) no app"); return }
            say("VCHAIN \(tag) project=\(pr === a ? "a" : "b") chain=\(files(c.chainFor(app, screen ?? cfg.screen))) shown=\(files(c.chain)) rail=\(railRows().map { name($0.rel) }.joined(separator: ","))" + more)
        }
        /// a binding hint on the layout's @{onSubmit} (S3's line), then the spec opened again
        func hint(_ next: @escaping () -> Void) {
            guard let lay = c.chain?.slots[2].first?.path else { say("VCHAIN hint no layout"); done(); return }
            c.openFile(lay)
            after(0.3) {
                self.c.code.goTo(fileLine: self.cfg.int("S3.layoutLine"))
                if let d = self.c.code.current {
                    let lr = d.lineRange(self.c.code.text.caretLine)
                    let r = ((d.text as NSString).substring(with: lr) as NSString).range(of: self.cfg.str("S3.binding"))
                    if r.location != NSNotFound { self.c.code.text.setSelectedRange(NSRange(location: lr.location + r.location + 2, length: 0)) }
                }
                self.c.resolveHint()
                self.vWait({ hints() > 0 }) { say("VCHAIN hint hints=\(hints())"); open(next) }
            }
        }
        /// the other screen's row in the list (screens mode), selected as an arrow key in the list does (not opened)
        func preview(_ screen: String) -> Bool {
            c.setMode(.screens)
            for r in c.nav.roots {
                let row = r.screen == screen ? r : (r.app?.dir == cfg.app ? r.kids().first(where: { $0.screen == screen }) : nil)
                if let row { c.nav.select(row); c.navSelected(row, activate: false); return true }
            }
            return false
        }
        func row(_ it: NavItem?) -> String { it.map { "\($0.k):\($0.line ?? -1)" } ?? "-" }
        /// a diff tab (A's layout edited by STATE VCHAIN-edit, its git diff), a hunk row selected in its rail; STATE VCHAIN-diff adds
        /// and stages a file, applyTable: the rail is not drawn again (the same row stays selected)
        func diff() {
            guard let ap = app(), let lay = c.chainFor(ap, cfg.screen).slots[2].first?.path else { say("VCHAIN diff no file"); done(); return }
            shot("VCHAIN-edit") {
                self.c.refreshStatusAsync(a)
                self.vWait({ a.status[lay] != nil }) {
                    self.c.code.show(buildGitDiffDoc(a, rel: lay))      // as the git list opens a changed file
                    self.after(0.3) {
                        if let h = self.c.rail.nav.roots.first(where: { $0.k == .hunk }) { self.c.rail.nav.select(h) }
                        let picked = row(self.c.rail.nav.selected)
                        self.shot("VCHAIN-diff") {
                            self.c.applyTable(a, a.readTable())
                            say("VCHAIN diff picked=\(picked) railSel=\(row(self.c.rail.nav.selected))")
                            // openDiff with no AI edit on the file: its git diff, not a stop (09 V2-35)
                            self.c.openDiff(lay, edits: [])
                            say("VCHAIN empty-edits kind=\(self.c.code.current?.diffKind == .git ? "git" : "other") rel=\(name(self.c.code.current?.rel))")
                            done()
                        }
                    }
                }
            }
        }
        open {
            line("a")
            self.c.selectProject(b) {
                open {
                    line("b")
                    self.c.selectProject(a) {
                        open {
                            line("a-again")
                            hint {
                                let rows = railRows()
                                if rows.count > 1 { self.c.rail.nav.select(rows[1]) }
                                self.shot("VCHAIN-add") {
                                    self.c.applyTable(a, a.readTable())
                                    line("a-added", more: " railSel=\(name(self.c.rail.nav.selected?.rel)) hints=\(hints())")
                                    let k = a.id + "|" + self.cfg.app + "|" + self.cfg.screen
                                    let held = self.c.chainCache[k]
                                    self.c.applyTable(a, a.readTable())
                                    say("VCHAIN same kept=\(held != nil && self.c.chainCache[k] === held ? 1 : 0)")
                                    let other = self.cfg.str("VCHAIN.preview")
                                    guard preview(other) else { say("VCHAIN preview no row \(other)"); done(); return }
                                    self.shot("VCHAIN-preview") {
                                        self.c.applyTable(a, a.readTable())
                                        line("preview", screen: other)
                                        diff()
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    func vGitFailPage(_ done: @escaping () -> Void) {
        vBegin()
        VStore.retryBase = 30
        vScenarioChange = vHeadChange("commit")
        let spec = cfg.str("VERIFY.spec")
        let specOid = String(decoding: git(["rev-parse", "HEAD:" + spec], in: p.top), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        func rules(_ r: [VGitFailRule]) { vGitFailLock.lock(); vGitFailRules = r; vGitFailLock.unlock() }
        func key(_ d: CodeDoc) -> String { d.vApp.flatMap { a in d.vScreen.flatMap { VStore.cacheKey(p, app: a, screen: $0, change: d.vChange) } } ?? "" }
        func page(_ tag: String) {
            guard let (d, v, vp) = vNow else { say("VGF \(tag) none"); return }
            var kind = "board"
            if case .failed(let m) = vp.kind { kind = "failed text='\(m)'" } else if case .part = vp.kind { kind = "part" } else if case .loading = vp.kind { kind = "loading" }
            let n = VStore.retries[key(d)]
            let notice = vp.screen.flatMap { vNotices($0).first.map { "'\($0.1)'" } } ?? "-"
            say("VGF \(tag) page=\(kind) retryKey=\(vp.retryKey == nil ? 0 : 1) n=\(n?.n ?? 0) notice=\(notice) items=\(v.items.count > 0 ? 1 : 0)")
        }
        /// verifyTick with the clock as it is (before) or moved past the key's wait (after); the builds it started
        func tick(_ tag: String, past: Bool, _ next: @escaping () -> Void) {
            guard let (d, _, _) = vNow else { next(); return }
            let k = key(d), g0 = VStore.gens[k] ?? 0
            let skew = past ? (VStore.retries[k].map { max(0, $0.at - VStore.now()) + 1 } ?? 0) : 0
            VStore.clockSkew += skew
            c.verifyTick()
            self.vSettle {
                self.vWait({ self.vLoaded() }) {
                    VStore.clockSkew -= skew
                    say("VGF tick \(tag) builds=\((VStore.gens[k] ?? 0) - g0)")
                    page(tag); next()
                }
            }
        }
        /// the store's models, keys and the record store's place forgotten (the next load builds and asks git again)
        func forgetAll() {
            VStore.models.removeAll(); VStore.modelOrder.removeAll(); VStore.queue.sync { VStore.locatedCache.removeAll() }
            for k in VStore.retryOrder { VStore.clearRetry(k) }
        }
        let failSpec = [VGitFailRule(verb: "cat-file", has: specOid, status: -2)]
        let failPlace = [VGitFailRule(verb: "rev-parse", has: "--git-common-dir", status: -2)]
        // 1: the board cannot be made (the spec's blob): git's words and a key; no reading before the wait, once after
        rules(failSpec)
        vOpenBoard(spec) {
            page("board-nil")
            tick("board-nil-before", past: false) {
                rules([])
                tick("board-nil-after", past: true) {
                    // 2: an incomplete board (the record store's place cannot be had): no reading before its wait
                    rules(failPlace)
                    forgetAll()
                    guard let (d, _, _) = self.vNow else { done(); return }
                    self.c.loadVerify(d)
                    self.vSettle { self.vWait({ self.vLoaded() }) {
                        page("board-incomplete")
                        tick("board-incomplete-before", past: false) { tick("board-incomplete-after", past: true) {
                            // 3: a build is asked for first, then the tick: the build (git answers now) puts a whole
                            // model on the tab before the tick's answer comes; that answer ("stale": a whole model is
                            // in the store) is for the old model, so it does not read again
                            rules([])
                            forgetAll()
                            guard let (d, _, _) = self.vNow else { done(); return }
                            let l0 = d.loadGen
                            self.c.loadVerify(d)
                            self.c.verifyTick()
                            self.vSettle { self.vWait({ self.vLoaded() }) {
                                say("VGF same loads=\(d.loadGen - l0)")
                                page("board-whole")
                                // 4: the part page: made, then made again while the spec cannot be read
                                let name = self.cfg.str("VERIFY.method")
                                self.vOpenPart(name) {
                                    page("part")
                                    rules(failSpec)
                                    forgetAll()
                                    guard let (pd, _, _) = self.vNow else { done(); return }
                                    self.c.loadVerify(pd)
                                    self.vSettle { self.vWait({ self.vLoaded() }) {
                                        page("part-nil")
                                        // 5: a part gone from a model made while the record store's place could not
                                        // be had
                                        rules([])
                                        forgetAll()
                                        self.c.loadVerify(pd)
                                        self.vSettle { self.vWait({ self.vLoaded() }) {
                                            rules(failPlace)
                                            forgetAll()
                                            self.vGonePart(pd) { gone in
                                                say("VGF gone part=\(gone ?? "-")")
                                                page("part-gone")
                                                rules([])
                                                done()
                                            }
                                        } }
                                    } }
                                }
                            } }
                        } }
                    } }
                }
            }
        }
    }

    /// opens the part page of a part that is in the whole model and not in this one (made while the rules hold)
    func vGonePart(_ d: CodeDoc, _ then: @escaping (String?) -> Void) {
        guard let (_, _, vp) = vNow, let whole = vp.screen, let app = d.vApp, let screen = d.vScreen else { then(nil); return }
        let change = d.vChange
        VStore.load(p, app: app, screen: screen, change: change) { part in
            guard let part, let gone = whole.parts.first(where: { w in !part.parts.contains { $0.id == w.id } }) else { then(nil); return }
            VStore.models.removeAll(); VStore.modelOrder.removeAll(); VStore.queue.sync { VStore.locatedCache.removeAll() }
            self.c.openPart(app: app, screen: screen, part: gone.id, name: gone.name, change: change)
            self.vSettle { self.vWait({ self.vLoaded() }) { then(gone.name) } }
        }
    }

    // MARK: 03 2.6 the "part is missing" page (VGONE, frontmost): which model verifyTick asks about, when the page is
    // read again, and that the part detail comes back

    func vGoneBack(_ done: @escaping () -> Void) {
        vBegin()
        let spec = cfg.str("VERIFY.spec")
        var pd: CodeDoc!                 // the part detail's tab
        var k = ""                       // its key in the store
        func gf() -> VScreen? { pd.visual?.verify?.goneFrom }
        /// the page on screen, in one line
        func line(_ tag: String, _ more: String = "") {
            guard let (_, _, vp) = vNow else { say("VGONE \(tag) none"); return }
            let g = vp.goneFrom == nil ? 0 : 1
            switch vp.kind {
            case .failed(let m): say("VGONE \(tag) page=failed text='\(m)' retryKey=\(vp.retryKey == nil ? 0 : 1) goneFrom=\(g)\(more)")
            case .part: say("VGONE \(tag) page=part goneFrom=\(g)\(more)")
            case .board: say("VGONE \(tag) page=board goneFrom=\(g)\(more)")
            case .loading: say("VGONE \(tag) page=loading goneFrom=\(g)\(more)")
            }
        }
        func failed() -> Bool { if let (_, _, vp) = vNow, case .failed = vp.kind { return true }; return false }
        func part() -> Bool { vNow?.2.isPart == true }
        /// verifyTick, everything it started, then the page's state (10 seconds at most)
        func tick(_ cond: @escaping () -> Bool, _ next: @escaping () -> Void) {
            c.verifyTick()
            vSettle { self.vWait(cond, next, limit: 10) }
        }
        /// one verifyTick with nothing changed: the loads it started and how far the key's generation moved. The first
        /// vSettle lets every answer asked for so far reach the main thread before the counting starts
        func counted(_ tag: String, _ next: @escaping () -> Void) {
            vSettle {
                let l0 = pd.loadGen, g0 = VStore.gens[k] ?? 0
                self.c.verifyTick()
                self.vSettle {
                    say("VGONE \(tag) loads=\(pd.loadGen - l0) gens=\((VStore.gens[k] ?? 0) - g0)")
                    next()
                }
            }
        }
        /// the store lets go of the key's model (the page keeps its own)
        func dropKept() { VStore.models.removeValue(forKey: k); VStore.modelOrder.removeAll { $0 == k } }

        // 9: the spec can be read again: the page with no model is read again and the part detail is back
        func s9() { shot("VGONE-fix") { tick(part) { line("fixed"); done() } } }
        // 8: the spec cannot be read: no model, neither retryKey nor goneFrom
        func s8() { shot("VGONE-break") { tick(failed) { line("broken"); s9() } } }
        // 7: the spec is as it was: the part is back on the next verifyTick
        func s7() { shot("VGONE-restore") { tick(part) { line("back"); s8() } } }
        // 6: a build is asked for first, then verifyTick: its answer ("stale") comes after the new page and is dropped.
        //    The spec's file tab is in front while the file is edited, so that no verifyTick rebuilds before this turn
        func s6() {
            let m1 = gf()
            guard let file = c.code.docs.first(where: { $0.view == .file && $0.rel == spec }) else { say("VGONE late none"); s7(); return }
            c.code.show(file)
            shot("VGONE-late") {
                dropKept()
                let l0 = pd.loadGen
                self.c.loadVerify(pd)
                self.c.code.show(pd); self.c.verifyTick()
                self.vSettle {
                    let now = gf()
                    say("VGONE late loads=\(pd.loadGen - l0) renewed=\(now != nil && now !== m1 ? 1 : 0)")
                    s7()
                }
            }
        }
        // 5: the store keeps another instance of the key (no file changed): the page takes it once, on two verifyTicks
        func s5() {
            vSettle {
                dropKept()
                VStore.load(self.p, app: pd.vApp!, screen: pd.vScreen!, change: pd.vChange) { fresh in
                    let l0 = pd.loadGen, g0 = VStore.gens[k] ?? 0
                    self.c.verifyTick(); self.c.verifyTick()
                    self.vSettle {
                        say("VGONE store taken=\(fresh != nil && gf() === fresh ? 1 : 0) loads=\(pd.loadGen - l0) gens=\((VStore.gens[k] ?? 0) - g0)")
                        s6()
                    }
                }
            }
        }
        // 3, 4: an input changes while the part stays missing: built again once, then nothing
        func s3() {
            let m1 = gf()                // before the shot: the app's own verifyTick may build again before the signal
            shot("VGONE-other") {
                tick({ let now = gf(); return now != nil && now !== m1 }) {
                    let now = gf()
                    line("other", " renewed=\(now != nil && now !== m1 ? 1 : 0)")
                    counted("same2") { s5() }
                }
            }
        }
        // 1, 2: every run record goes stale: the part is gone; a verifyTick with nothing changed does nothing
        func s1() { shot("VGONE-remove") { tick(failed) { line("gone"); counted("same") { s3() } } } }

        vOpenBoard(spec) {
            self.vOpenPart(self.cfg.str("VERIFY.noTests")) {
                guard let (d, _, _) = self.vNow, self.c.partIdOf(d) != nil, let app = d.vApp, let screen = d.vScreen else {
                    say("VGONE open none"); done(); return
                }
                pd = d
                k = VStore.cacheKey(self.p, app: app, screen: screen, change: d.vChange) ?? ""
                line("open")
                s1()
            }
        }
    }
}
