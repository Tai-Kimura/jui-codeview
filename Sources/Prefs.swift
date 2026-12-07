import AppKit

// docs/verify/11 3.1: <state-dir>/prefs.json, one set for the whole viewer.
// Read once at start; written (temp file, then rename) when a value changes. A file that cannot be read, has another
// format or a newer version is left alone for the run (the defaults are used). In a scenario the file is read and
// written only when --state-dir is on the command line (the same rule as review.json).

struct VPrefs: Equatable {
    var screenView = "spec"           // "spec" or "board"
    var navHidden = false
    var railHidden = false
    var navWidth: CGFloat?
    var railWidth: CGFloat?
    var boardZoom = 100               // %
    var chatHeight: CGFloat?          // 12 1.1: the chat panel's height (160 to 2000)
    var chatLinksOpenWithoutAsking = false   // 12 4.9: a link in a reply opens without the confirmation
    var chatTalkToInput = false       // 03 15.10 (I7, 4): what was spoken goes to the input, not sent
    var feedCorner = "top-right"      // I10 (03 15.9): the feed's corner (top-right, bottom-right, top-left, bottom-left)
    var feedHidden = false            // I10: the feed closed (× or feed.toggle)
}

final class VPrefsStore {
    let path: String
    let dir: String
    let enabled: Bool
    private(set) var locked = false   // the file is there but not ours to write (unreadable, other format, newer version)
    private(set) var p = VPrefs()
    /// what the start read gave ("missing", "ok", "unreadable", "format", "newer", "off")
    private(set) var readAs = "off"

    init(dir: String, enabled: Bool) {
        self.dir = dir; self.path = dir + "/prefs.json"; self.enabled = enabled
        guard enabled else { return }
        guard let d = FileManager.default.contents(atPath: path) else {
            readAs = FileManager.default.fileExists(atPath: path) ? "unreadable" : "missing"
            locked = readAs == "unreadable"
            return
        }
        guard let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { readAs = "unreadable"; locked = true; return }
        guard j["format"] as? String == "jui-codeview-prefs" else { readAs = "format"; locked = true; return }
        guard let v = j["version"] as? Int, v <= 1 else { readAs = "newer"; locked = true; return }
        readAs = "ok"
        if let s = j["screenView"] as? String, s == "spec" || s == "board" { p.screenView = s }
        if let b = j["navHidden"] as? Bool { p.navHidden = b }
        if let b = j["railHidden"] as? Bool { p.railHidden = b }
        if let w = j["navWidth"] as? Double, w >= 120, w <= 1200 { p.navWidth = CGFloat(w) }
        if let w = j["railWidth"] as? Double, w >= 120, w <= 1200 { p.railWidth = CGFloat(w) }
        if let z = j["boardZoom"] as? Int { p.boardZoom = min(200, max(40, z)) }
        if let h = j["chatHeight"] as? Double, h >= 160, h <= 2000 { p.chatHeight = CGFloat(h) }
        if let b = j["chatLinksOpenWithoutAsking"] as? Bool { p.chatLinksOpenWithoutAsking = b }
        if let b = j["chatTalkToInput"] as? Bool { p.chatTalkToInput = b }
        if let s = j["feedCorner"] as? String, FeedCorner(rawValue: s) != nil { p.feedCorner = s }
        if let b = j["feedHidden"] as? Bool { p.feedHidden = b }
    }

    func update(_ f: (inout VPrefs) -> Void) {
        var n = p
        f(&n)
        guard n != p else { return }
        p = n
        save()
    }

    private func save() {
        guard enabled, !locked else { return }
        var j: [String: Any] = ["format": "jui-codeview-prefs", "version": 1, "screenView": p.screenView,
                                "navHidden": p.navHidden, "railHidden": p.railHidden, "boardZoom": p.boardZoom,
                                "feedCorner": p.feedCorner, "feedHidden": p.feedHidden]
        if let w = p.navWidth { j["navWidth"] = Int(w.rounded()) }
        if let w = p.railWidth { j["railWidth"] = Int(w.rounded()) }
        if let h = p.chatHeight { j["chatHeight"] = Int(h.rounded()) }
        if p.chatLinksOpenWithoutAsking { j["chatLinksOpenWithoutAsking"] = true }
        if p.chatTalkToInput { j["chatTalkToInput"] = true }
        guard var data = try? JSONSerialization.data(withJSONObject: j, options: [.sortedKeys]) else { return }
        data.append(10)
        writeStateFile(data, path, dir: dir)
    }
}

/// a state file (prefs.json, places.json) written whole: the folder made the owner's only (0700); a temp file of this
/// process made new (whatever was left at its name, a link included, is removed first, and a link is never followed:
/// O_EXCL | O_NOFOLLOW), the owner's only (0600, set again with fchmod and checked), synced, then renamed over the
/// file. false when any step fails (the temp file is removed; the file is as it was)
@discardableResult func writeStateFile(_ data: Data, _ path: String, dir: String) -> Bool {
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let tmp = path + ".tmp.\(getpid())"
    unlink(tmp)
    let fd = open(tmp, O_CREAT | O_EXCL | O_NOFOLLOW | O_WRONLY, 0o600)
    guard fd >= 0 else { return false }
    var st = stat()
    var ok = fchmod(fd, 0o600) == 0 && fstat(fd, &st) == 0 && st.st_mode & 0o777 == 0o600
    if ok {
        ok = data.withUnsafeBytes { b -> Bool in
            var off = 0
            while off < b.count { let n = Darwin.write(fd, b.baseAddress! + off, b.count - off); if n <= 0 { return false }; off += n }
            return fsync(fd) == 0
        }
    }
    close(fd)
    if !ok || rename(tmp, path) != 0 { unlink(tmp); return false }
    return true
}

// MARK: - 11 1: hiding the side columns

extension MainController {
    var navHidden: Bool { navBox.isHidden }
    var railHidden: Bool { rail.isHidden }

    /// at start: the remembered columns
    func applyPrefColumns() {
        let p = prefs.p
        if p.navHidden { setNav(hidden: true, remember: false) }
        else if let w = p.navWidth { split.setPosition(w, ofDividerAt: 0) }
        if p.railHidden { setRail(hidden: true, remember: false) }
        else if let w = p.railWidth { split.setPosition(split.bounds.width - w - 1, ofDividerAt: 1) }
    }

    func rememberWidths(_ v: inout VPrefs) {
        if !navBox.isHidden, navBox.frame.width > 0 { v.navWidth = navBox.frame.width }
        if !rail.isHidden, rail.frame.width > 0 { v.railWidth = rail.frame.width }
    }

    /// 11 1: the widths of the shown columns as laid out (nil for a hidden one)
    func shownWidths() -> (nav: CGFloat?, rail: CGFloat?) {
        split.layoutSubtreeIfNeeded()
        return (navBox.isHidden ? nil : navBox.frame.width, rail.isHidden ? nil : rail.frame.width)
    }

    /// 11 1: adjustSubviews rescales every column; put each shown column back to its width (the thin divider is 1 pt)
    func placeColumns(navW: CGFloat?, railW: CGFloat?) {
        if !navBox.isHidden, let w = navW { split.setPosition(w, ofDividerAt: 0) }
        if !rail.isHidden, let w = railW { split.setPosition(split.bounds.width - w - 1, ofDividerAt: 1) }
        split.layoutSubtreeIfNeeded()
        split.needsDisplay = true   // with both columns hidden no setPosition runs: the old divider lines go only by a redraw
        window.invalidateCursorRects(for: split)
        layoutNav()
    }

    func setNav(hidden: Bool, remember: Bool = true) {
        guard navBox.isHidden != hidden else { return }
        let keep = shownWidths()   // 11 1: the other column keeps its width
        if hidden {
            if remember { prefs.update { rememberWidths(&$0); $0.navHidden = true } }
            let wasNav = window.firstResponder === nav.outline
            navBox.isHidden = true
            split.adjustSubviews()
            if wasNav || focus == .nav { setFocus(.code) }
        } else {
            navBox.isHidden = false
            split.adjustSubviews()
            if remember { prefs.update { $0.navHidden = false } }
        }
        placeColumns(navW: hidden ? nil : (prefs.p.navWidth ?? 280), railW: keep.rail)
        feedPlace()                                       // I10 (15.9 3): the other column, or the status bar
        updateStatus()
    }

    func setRail(hidden: Bool, remember: Bool = true) {
        guard rail.isHidden != hidden else { return }
        let keep = shownWidths()   // 11 1: the other column keeps its width
        if hidden {
            if remember { prefs.update { rememberWidths(&$0); $0.railHidden = true } }
            let wasRail = window.firstResponder === rail.nav.outline
            rail.isHidden = true
            split.adjustSubviews()
            if wasRail || focus == .rail { setFocus(.code) }
        } else {
            rail.isHidden = false
            split.adjustSubviews()
            if remember { prefs.update { $0.railHidden = false } }
        }
        placeColumns(navW: keep.nav, railW: hidden ? nil : (prefs.p.railWidth ?? 208))
        feedPlace()                                       // I10 (15.9 3)
        updateStatus()
    }

    /// Z: both hidden, or back to how they were before
    func toggleWide() {
        if navHidden && railHidden {
            let (n, r) = wideSaved ?? (false, false)
            wideSaved = nil
            setNav(hidden: n); setRail(hidden: r)
        } else {
            wideSaved = (navHidden, railHidden)
            setNav(hidden: true); setRail(hidden: true)
        }
    }

    // widths and places (I4) at quit: not in a scenario (a run leaves no prefs.json unless it changed a remembered
    // value, and no places.json unless it switched projects)
    @objc func appWillTerminate(_ n: Notification) { if opts.scenario == nil { prefs.update { rememberWidths(&$0) }; placesAtQuit() } }

    /// the status bar's marker for the hidden columns (attributed; empty when both show)
    func columnsMarker() -> (nav: NSAttributedString?, rail: NSAttributedString?) {
        (navHidden ? attr(VText.colsNav + (railHidden ? "  ·" : ""), Pal.comment, Fonts.uiSmall) : nil, railHidden ? attr(VText.colsRail, Pal.comment, Fonts.uiSmall) : nil)
    }
}

// MARK: - 11 2 and 3: moving between screens, and the screens' default view

extension MainController {
    /// the screens as the "screens" list orders them (apps by appOrder, then each app's specs; folded apps count too)
    func screenOrder() -> [(JApp, String)] {
        guard let p = current else { return [] }
        return p.apps.sorted(by: { appOrder(p, $0) < appOrder(p, $1) }).flatMap { a in a.specs.map { (a, $0) } }
    }

    /// the screen the open document belongs to (spec, board, part, or a file of the current chain), else the
    /// screen row selected in the list
    func currentScreen() -> (JApp, String)? {
        if let d = code.current {
            if let a = d.vApp, let s = d.vScreen { return (a, s) }
            if let p = current, !d.rel.isEmpty, let x = p.screen(for: d.rel) { return x }
            if let c = chain, !d.rel.isEmpty, c.slots.contains(where: { $0.contains { $0.path == d.rel } }) { return (c.app, c.screen) }
        }
        if mode == .screens, let it = nav.selected, it.k == .screen, let a = it.app, let s = it.screen { return (a, s) }
        return nil
    }

    /// J / K (Shift+↓ / Shift+↑): the next or previous screen, in its default view; a beep at either end
    func moveScreen(_ d: Int) {
        let all = screenOrder()
        guard !all.isEmpty else { appBeep(); return }
        // later-d D3: with the board as the screens' view, a sub spec's board is its parent's (03 2.6 6), so the step
        // passes over sub specs (else ⇧J from the parent lands on the parent again and stays there)
        let board = prefs.p.screenView == "board"
        func skip(_ i: Int) -> Bool { board && isSubSpec(all[i].0, all[i].1) }
        var i: Int
        if let (a, s) = currentScreen(), let k = all.firstIndex(where: { $0.0 === a && $0.1 == s }) {
            i = k + d
        } else { i = d > 0 ? 0 : all.count - 1 }
        while i >= 0 && i < all.count && skip(i) { i += d }
        guard i >= 0 && i < all.count else { appBeep(); return }
        let (app, s) = all[i]
        openScreen(app, s)
        selectScreenRow(app, s)
    }

    /// a spec whose type is screen_sub_spec (02 4.1 3: it belongs to a parent screen)
    func isSubSpec(_ app: JApp, _ s: String) -> Bool {
        guard let p = current, case .text(let data, _) = safeRead(root: p.top, rel: app.specPath(s)),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return j["type"] as? String == "screen_sub_spec"
    }

    /// the screen list's row of a screen selected (the screens list shown), its app opened
    func selectScreenRow(_ app: JApp, _ s: String) {
        guard mode == .screens && !navHidden, let appItem = nav.roots.first(where: { $0.app === app }) else { return }
        nav.outline.expandItem(appItem)
        if let it = appItem.kids().first(where: { $0.screen == s }) { nav.select(it); nav.center(it) }
    }

    /// a screen in its default view (3): the board when screenView is "board", else its spec
    func openScreen(_ app: JApp, _ s: String, record: Bool = true) {
        chain = chainFor(app, s)
        updateRail()
        if prefs.p.screenView == "board" { openBoard(app: app, screen: s, change: changeForSpec(app.specPath(s)), record: record) }
        else { openFile(app.specPath(s), record: record) }
    }

    /// 3: opening a file that may be a screen's spec (the list's screen row, the rail's spec row, slot 1, o, search,
    /// back and forward). Not for T and the frame's Enter, which go to a line of the spec on purpose.
    func openMaybeScreen(_ rel: String, fileLine: Int? = nil, record: Bool = true) {
        if prefs.p.screenView == "board", let p = current, let (app, s) = p.screen(for: rel), app.specPath(s) == rel {
            openScreen(app, s, record: record)
            return
        }
        openFile(rel, fileLine: fileLine, record: record)
    }

    func setScreenView(_ v: String) { prefs.update { $0.screenView = v } }
}
