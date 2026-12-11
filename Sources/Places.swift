import AppKit

// I4 (I-fps-design 3.2, docs/verify/03 15.4): what each project remembers, and switching projects and apps.
//   - <state-dir>/places.json: by project id, the last page and its place, and the last page of each app. Paths are
//     relative to the repository; no file's contents. Read once at start; written (temp file, then rename) when the
//     project changes and at quit. A file that cannot be read, has another format or a newer version is left alone for
//     the run (nothing is read from it, it is not written over, no notice), as prefs.json. In a scenario it is read and
//     written only when --state-dir is on the command line; a scenario does not write it at quit.
//   - project.next / prev and app.next / prev pressed in a row: the heading changes at once, the page loads 0.3 s
//     after the last press, only the last one (VSettle; a scenario steps its clock by hand).

/// one remembered page: its kind, the path in the repository (a review: none), the line, the part, the selection
struct VPlace: Equatable {
    var view: String              // "file", "board", "part", "review"
    var path = ""                 // file, board, part: relative to the repository's top
    var line = 0                  // file: the line (1-based; 0 when none)
    var part: String?             // part: its id
    var sel: String?              // board: the selected part; part: the selected row; review: the selected item
    var change: String?           // review: the change's id

    static let views: Set<String> = ["file", "board", "part", "review"]

    init(view: String, path: String = "", line: Int = 0, part: String? = nil, sel: String? = nil, change: String? = nil) {
        self.view = view; self.path = path; self.line = line; self.part = part; self.sel = sel; self.change = change
    }

    init?(_ pos: PagePos) {
        switch pos.view {
        case .file, .diff: guard VPlace.relOK(pos.rel) else { return nil }; self.init(view: "file", path: pos.rel, line: max(0, pos.line))
        case .board: guard VPlace.relOK(pos.rel) else { return nil }; self.init(view: "board", path: pos.rel, sel: pos.anchor)
        case .part(let id): guard VPlace.relOK(pos.rel) else { return nil }; self.init(view: "part", path: pos.rel, part: id, sel: pos.anchor)
        case .review(let id): self.init(view: "review", sel: pos.anchor, change: id)
        }
    }

    /// a path inside the repository: not empty, not from the root, no "." or ".." part, no NUL or newline
    static func relOK(_ p: String) -> Bool {
        guard !p.isEmpty, !p.hasPrefix("/"), p.count <= 4096, !p.contains("\0"), !p.contains(where: \.isNewline) else { return false }
        return !p.split(separator: "/", omittingEmptySubsequences: false).contains { $0.isEmpty || $0 == "." || $0 == ".." }
    }
    private static func word(_ v: Any?) -> String?? {
        guard let v else { return .some(nil) }
        guard let s = v as? String, !s.isEmpty, s.count <= 1024, !s.contains("\0"), !s.contains(where: \.isNewline) else { return nil }
        return .some(s)
    }

    /// from the file; nil for anything not read as one (dropped without a notice)
    init?(json j: Any?) {
        guard let j = j as? [String: Any], let v = j["view"] as? String, VPlace.views.contains(v),
              let part = VPlace.word(j["part"]), let sel = VPlace.word(j["sel"]), let change = VPlace.word(j["change"]) else { return nil }
        let path = j["path"] as? String ?? ""
        let line = j["line"] == nil ? 0 : (j["line"] as? Int ?? -1)
        guard line >= 0, line <= 10_000_000 else { return nil }
        switch v {
        case "file": guard VPlace.relOK(path), part == nil, change == nil, sel == nil else { return nil }
        case "board": guard VPlace.relOK(path), part == nil, change == nil, line == 0 else { return nil }
        case "part": guard VPlace.relOK(path), part != nil, change == nil, line == 0 else { return nil }
        default: guard path.isEmpty, change != nil, part == nil, line == 0 else { return nil }
        }
        self.init(view: v, path: path, line: line, part: part, sel: sel, change: change)
    }

    var json: [String: Any] {
        var j: [String: Any] = ["view": view]
        if !path.isEmpty { j["path"] = path }
        if view == "file" { j["line"] = line }
        if let part { j["part"] = part }
        if let sel { j["sel"] = sel }
        if let change { j["change"] = change }
        return j
    }
}

/// a project's places: the last page, and the last page of each app (by the app's folder; "." for the top)
struct VProjectPlaces: Equatable {
    var page: VPlace?
    var apps: [String: VPlace] = [:]
}

final class VPlacesStore {
    let path: String
    let dir: String
    let enabled: Bool
    private(set) var locked = false   // the file is there but not ours to write (unreadable, other format, newer version)
    /// what the start read gave ("missing", "ok", "unreadable", "format", "newer", "off")
    private(set) var readAs = "off"
    private(set) var projects: [String: VProjectPlaces] = [:]
    private var saved: [String: VProjectPlaces] = [:]

    static func appKey(_ dir: String) -> String { dir.isEmpty ? "." : dir }

    init(dir: String, enabled: Bool) {
        self.dir = dir; self.path = dir + "/places.json"; self.enabled = enabled
        guard enabled else { return }
        guard let d = FileManager.default.contents(atPath: path) else {
            readAs = FileManager.default.fileExists(atPath: path) ? "unreadable" : "missing"
            locked = readAs == "unreadable"
            return
        }
        guard let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { readAs = "unreadable"; locked = true; return }
        guard j["format"] as? String == "jui-codeview-places" else { readAs = "format"; locked = true; return }
        guard let v = j["version"] as? Int, v <= 1 else { readAs = "newer"; locked = true; return }
        readAs = "ok"
        // a project, a page or an app slot not read as one is dropped (the rest stays)
        for (id, pv) in j["projects"] as? [String: Any] ?? [:] where !id.isEmpty && id.count <= 4096 {
            guard let pj = pv as? [String: Any] else { continue }
            var pp = VProjectPlaces()
            pp.page = VPlace(json: pj["page"])
            for (a, av) in pj["apps"] as? [String: Any] ?? [:] where a == "." || VPlace.relOK(a) {
                if let pl = VPlace(json: av), pl.view != "review" { pp.apps[a] = pl }
            }
            if pp.page != nil || !pp.apps.isEmpty { projects[id] = pp }
        }
        saved = projects
    }

    func page(_ pid: String) -> VPlace? { projects[pid]?.page }
    func app(_ pid: String, _ dir: String) -> VPlace? { projects[pid]?.apps[VPlacesStore.appKey(dir)] }

    /// the page shown in the project (page: also as its last page); in its app's slot when it has one (a review has none)
    func note(_ pid: String, app: String?, _ pl: VPlace, page: Bool = true) {
        var pp = projects[pid] ?? VProjectPlaces()
        if page { pp.page = pl }
        if let app, pl.view != "review" { pp.apps[VPlacesStore.appKey(app)] = pl }
        projects[pid] = pp
    }
    func forgetApp(_ pid: String, _ dir: String) { projects[pid]?.apps[VPlacesStore.appKey(dir)] = nil }
    func forgetPage(_ pid: String) { projects[pid]?.page = nil }

    /// written only when something changed since the last write (or the read)
    func save() {
        guard enabled, !locked, projects != saved else { return }
        var ps: [String: Any] = [:]
        for (id, pp) in projects {
            var o: [String: Any] = [:]
            if let pg = pp.page { o["page"] = pg.json }
            if !pp.apps.isEmpty { o["apps"] = pp.apps.mapValues { $0.json } }
            if !o.isEmpty { ps[id] = o }
        }
        let j: [String: Any] = ["format": "jui-codeview-places", "version": 1, "projects": ps]
        guard var data = try? JSONSerialization.data(withJSONObject: j, options: [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]) else { return }
        data.append(10)
        if writeStateFile(data, path, dir: dir) { saved = projects }
    }
}

/// pressed in a row, only the last press does its work: the work runs once nothing was pressed for `delay` seconds.
/// A scenario replaces the clock (fakeNow): no timer then, and advance(_:) runs the work that came due.
final class VSettle {
    let delay: TimeInterval
    private(set) var pending: (() -> Void)?
    private var due: TimeInterval = 0
    private var timer: Timer?
    /// the scenario's clock (seconds); nil: a real timer
    var fakeNow: TimeInterval?

    init(delay: TimeInterval) { self.delay = delay }

    func press(_ work: @escaping () -> Void) {
        pending = work
        timer?.invalidate(); timer = nil
        if let t = fakeNow { due = t + delay; return }
        timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in self?.fire() }
    }
    func cancel() { pending = nil; timer?.invalidate(); timer = nil }
    /// the work waiting runs now (I6: before a list goes up, whose present drops it; I7: at a press)
    func flush() { if pending != nil { fire() } }
    /// the scenario's clock moves on by s seconds; the work runs when it came due
    func advance(_ s: TimeInterval) {
        guard let t = fakeNow else { return }
        fakeNow = t + s
        if pending != nil, t + s >= due - 1e-9 { fire() }
    }
    private func fire() { let w = pending; cancel(); w?() }
}

// MARK: - the current app, entering a project, switching projects and apps

extension MainController {
    /// the apps of the project in folder name order (I-fps-design 3.2: not the screen list's order, which moves)
    func appsInOrder(_ p: Project) -> [JApp] { p.apps.sorted { $0.dir < $1.dir } }

    /// the app a document belongs to: its board's or part's app, else the app whose folder holds the file
    func appOf(_ d: CodeDoc, _ p: Project) -> JApp? {
        if let a = d.vApp, p.apps.contains(where: { $0 === a }) { return a }
        return d.rel.isEmpty ? nil : p.app(for: d.rel)
    }

    /// a document of the project shown as a tab (not a message page, not another project's tab)
    func ownsDoc(_ d: CodeDoc?, _ p: Project) -> Bool {
        guard let d, d.projectId == p.id else { return false }
        return code.docs.contains { $0 === d }
    }

    /// the current app (3.2): the one chosen by app.next / prev while it loads; the open page's app; the app of an app
    /// folder's project as entered; the rail's chain's app; the first in folder name order. nil when there is none
    func appNow() -> JApp? {
        guard let p = current, !p.apps.isEmpty else { return nil }
        if let a = pendingApp { return a }
        if ownsDoc(code.current, p), let d = code.current, let a = appOf(d, p) { return a }
        if let a = appHeld, p.apps.contains(where: { $0 === a }) { return a }
        if let c = chain, p.apps.contains(where: { $0 === c.app }) { return c.app }
        return appsInOrder(p).first
    }

    /// a project opened in one app's folder (viz takes a session started there as a project of its own): that app
    func appFolder(_ p: Project) -> JApp? {
        let r = realpathStr(p.root) ?? p.root
        guard r != p.top, r.hasPrefix(p.top + "/") else { return nil }
        let rel = String(r.dropFirst(p.top.count + 1))
        return p.apps.first { $0.dir == rel }
    }

    /// a document's place; the one on screen from the view itself (its caret, its selection), another from what it kept.
    /// A file's page only when the path is one of the project's files (git ls-files): an untracked file's row and the
    /// other message pages are not kept (I4b)
    func placeOf(_ d: CodeDoc, _ p: Project) -> VPlace? {
        var pl: VPlace?
        if d === code.current { pl = currentPos().flatMap { VPlace($0) } } else {
            switch d.view {
            case .file, .diff:
                let line = d.visual?.selectedLine ?? (d.fileLine.isEmpty ? 0 : Int(d.fileLine[min(d.lineIndex(forOffset: d.caret), d.fileLine.count - 1)]))
                pl = VPlace(PagePos(rel: d.rel, view: .file, line: line, anchor: nil))
            case .board: pl = VPlace(PagePos(rel: d.rel, view: .board, line: 0, anchor: selectedPartId(d)))
            case .part(let id): pl = VPlace(PagePos(rel: d.rel, view: .part(id), line: 0, anchor: selectedRowKey(d)))
            case .review(let id): pl = VPlace(PagePos(rel: "", view: .review(id), line: 0, anchor: reviewAnchor(d)))
            }
        }
        // a spec page with nothing selected has no line: it opens again as it opened
        if pl?.view == "file", let v = d.visual, v.sel == nil { pl?.line = 0 }
        if let f = pl, f.view == "file", p.table?.contains(f.path) != true { return nil }
        return pl
    }

    /// docChanged: the page it hid keeps its place in its app's slot, and the shown one, when it is a tab of the current
    /// project (its projectId, set when the page is made: 12 2.1), is the project's last page and its app's
    func placesShown() {
        // I4b: a page shown other than the one the switch was pressed on (not the switch's own: it runs after the
        // wait ended) cancels the switch; not one that came by itself (navQuiet: the project switched to a moment before
        // has loaded and shows its last page, 15.11: ]p ]p)
        if switchSettle.pending != nil, code.current !== switchFromDoc {
            if navQuiet > 0 { switchFromDoc = code.current } else { cancelSwitch() }
        }
        if code.current !== welcomeDoc { placesWaitReview = nil }   // I4b: a remembered review waits on the welcome page only
        guard let p = current else { return }
        let d = code.current
        if let old = placesDoc, old !== d, old.projectId == p.id, let pl = placeOf(old, p) {
            places.note(p.id, app: appOf(old, p)?.dir, pl, page: false)
        }
        if let d, ownsDoc(d, p), let pl = placeOf(d, p) {
            places.note(p.id, app: appOf(d, p)?.dir, pl)
            placesDoc = d
        }
        if pendingApp == nil { updateHeader() }
    }

    /// the page on screen, as it is now, kept for the project (leaving it, quitting)
    func placesKeepShown() {
        guard let p = current, ownsDoc(code.current, p), let d = code.current, let pl = placeOf(d, p) else { return }
        places.note(p.id, app: appOf(d, p)?.dir, pl)
    }

    /// quitting (not in a scenario: appWillTerminate): the page on screen kept, places.json written
    func placesAtQuit() {
        placesKeepShown()
        places.save()
    }

    enum PlaceOpen { case opened, gone, notListed }

    /// a remembered place opened in the project (the tab it is in, when there is one); gone: its file or screen is
    /// not there any more; notListed: a review whose change is not in the list (yet)
    func openPlace(_ pl: VPlace, _ p: Project, record: Bool) -> PlaceOpen {
        func exists(_ rel: String) -> Bool {
            var isDir: ObjCBool = false
            return VPlace.relOK(rel) && FileManager.default.fileExists(atPath: p.top + "/" + rel, isDirectory: &isDir) && !isDir.boolValue
        }
        switch pl.view {
        case "file":
            guard exists(pl.path), p.table?.contains(pl.path) == true else { return .gone }   // I4b: not an untracked file
            openFile(pl.path, fileLine: pl.line > 0 ? pl.line : nil, record: record)
        case "board", "part":
            guard exists(pl.path), let (app, s) = p.screen(for: pl.path) else { return .gone }
            if pl.view == "board" { openBoard(app: app, screen: s, selectPart: pl.sel, change: changeForSpec(pl.path), record: record) }
            else { openPart(app: app, screen: s, part: pl.part ?? "", row: pl.sel, change: changeForSpec(pl.path), record: record) }
        default:
            guard let id = pl.change, reviewDoc(id, project: p.id) != nil || p.changes.contains(where: { $0.id == id }) else { return .notListed }
            openReview(id, item: pl.sel, record: record)
        }
        return .opened
    }

    /// afterProjectLoad: the project's last page (its tab when open); a file gone: a beep and the welcome page; none:
    /// the page on screen when it is this project's, else the welcome page
    func placesEnter(_ p: Project) {
        guard p.table != nil else { return }                     // I4b: not before the project is loaded
        placesEnters += 1
        appHeld = appFolder(p)
        if let pl = places.page(p.id) {
            switch openPlace(pl, p, record: false) {
            case .opened: placesSay("enter", p, "page=\(pl.view)"); return
            case .gone:
                // the page is forgotten (it cannot open); its app's slot stays until that app is switched to
                placesBeep(); places.forgetPage(p.id); placesSay("enter", p, "gone=\(pl.path)"); showWelcome(); updateHeader(); return
            case .notListed: placesWaitReview = p.id; placesSay("enter", p, "notListed=\(pl.view)")
            }
        } else { placesSay("enter", p, "page=none") }
        if !ownsDoc(code.current, p) { showWelcome() }
        updateHeader()
    }

    func placesBeep() { placesBeeps += 1; appBeep() }

    /// I4b: the project's change list came (after it was entered, at start): its remembered review opens when the
    /// project is still the current one and the welcome page is still shown (once)
    func placesChangesListed(_ p: Project) {
        guard placesWaitReview == p.id, current === p, let w = welcomeDoc, code.current === w,
              let pl = places.page(p.id), pl.view == "review" else { return }
        placesWaitReview = nil
        navQuiet += 1                                     // I5b (9): the switch's page again, not the user's move
        let opened = openPlace(pl, p, record: false) == .opened
        navQuiet -= 1
        if opened { placesSay("listed", p, "page=review") }
    }

    /// I4b: a list, the send / merge dialog or its preparation is up: a switch coming due does nothing
    var switchBlocked: Bool { overlay != nil || confirm != nil || actions.busy }

    /// I4b: the switch waiting to load is dropped (another page shown, a list or the dialog up, the window closed);
    /// the heading shows the current project and app again
    func cancelSwitch() {
        guard switchSettle.pending != nil || pendingProject != nil || pendingApp != nil else { return }
        switchSettle.cancel(); pendingProject = nil; pendingApp = nil
        slotOfflineWant = nil                                           // I5c (2): its gray row goes with the switch
        followWant = nil                                                // I13w (1 節 3): the follow waiting for it too
        updateHeader()
    }

    /// app.next / prev: the apps of the project in folder name order, round at the ends; a beep with one app (or none),
    /// before the project is loaded, while a project switch waits. The heading at once; 0.3 s after the last press the
    /// app's last page (its tab when open), else its first screen in the default view; a gone page: a beep and the first
    /// screen. With the screens list shown, the app's row opened and selected
    func cycleApp(_ d: Int) {
        guard pendingProject == nil, let p = current, p.table != nil else { placesBeep(); return }
        let apps = appsInOrder(p)
        guard apps.count > 1 else { placesBeep(); return }
        let now = appNow()
        let i = now.flatMap { a in apps.firstIndex { $0 === a } } ?? 0
        let to = apps[(i + d + apps.count) % apps.count]
        pendingApp = to
        switchFromDoc = code.current
        updateHeader()
        switchSettle.press { [weak self] in
            guard let self else { return }
            if self.switchBlocked { self.pendingApp = nil; self.updateHeader() } else { self.enterApp(to) }   // I4b
        }
    }

    func enterApp(_ app: JApp) {
        pendingApp = nil
        guard let p = current, p.apps.contains(where: { $0 === app }) else { updateHeader(); return }
        appHeld = app
        var opened = false
        if let pl = places.app(p.id, app.dir) {
            switch openPlace(pl, p, record: true) {
            case .opened: opened = true; placesSay("app", p, "app=\(VPlacesStore.appKey(app.dir)) page=\(pl.view)")
            case .gone, .notListed: placesBeep(); places.forgetApp(p.id, app.dir); placesSay("app", p, "app=\(VPlacesStore.appKey(app.dir)) gone=\(pl.path)")
            }
        }
        if !opened, let s = app.specs.first {
            if places.app(p.id, app.dir) == nil { placesSay("app", p, "app=\(VPlacesStore.appKey(app.dir)) page=first") }
            openScreen(app, s)
        }
        if mode == .screens && !navHidden, let row = nav.roots.first(where: { $0.app === app }) {
            nav.outline.expandItem(row); nav.select(row); nav.center(row)
        }
        updateHeader()
    }

    /// the scenario's lines (PLACES <what> project=<name> …)
    func placesSay(_ what: String, _ p: Project, _ rest: String) {
        if opts.scenario != nil { say("PLACES \(what) project=\(p.name) \(rest)") }
    }
}
