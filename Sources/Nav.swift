import AppKit

// MARK: - outline items (one class for tree / screens / changes / rail)

final class NavItem: NSObject {
    enum K { case dir, file, fold, untracked, app, screen, header, session, agent, change, group, outside, hunk, slot, chainFile, message, gitFile, rule, ghunk, aiEdit, decl, diffView, step, jump, review }
    let k: K
    var title: NSAttributedString
    var rel: String?
    var line: Int?
    var children: [NavItem]?
    var loader: (() -> [NavItem])?
    var app: JApp?
    var screen: String?
    var edits: [AIEdit] = []
    var height: CGFloat = 22
    var dimmed = false
    var faded = false          // older than 前回見た所
    var badge: NSAttributedString?
    var badgeFallbacks: [NSAttributedString] = []      // shorter badges, tried in order when the title would get under 60 pt
    var changeId: String?      // a change row of 「レビュー待ちの変更」 (04 6.1)
    /// an AI change's row (.change): the rel of the agent's row above it ("agent:<session>:<agent>", changeRows), so that
    /// two agents' rows of one file are told apart when the list is made again (FileRun's key; 03 15.3, I3e)
    var agentRel: String?
    /// a mark kept apart from the badge at the far right of the row (a tree folder's (AI)); `trailSlot` > 0 reserves its
    /// width on every row of the list, so the badges stay in one column whether a row has the mark or not
    var trail: NSAttributedString?
    var trailSlot: CGFloat = 0
    init(_ k: K, _ title: NSAttributedString) { self.k = k; self.title = title }
    var expandable: Bool { loader != nil || !(children?.isEmpty ?? true) }
    func kids() -> [NavItem] {
        if children == nil, let l = loader { children = l(); loader = nil }
        return children ?? []
    }
}

let truncPara: NSParagraphStyle = { let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingTail; return p }()
let wrapPara: NSParagraphStyle = { let p = NSMutableParagraphStyle(); p.lineBreakMode = .byWordWrapping; return p }()

/// a row title; parts marked `mid` are file or folder names that are cut in the middle (never at the end)
func line(_ parts: [(String, NSColor, NSFont)], mid: Int? = nil) -> NSAttributedString {
    let m = NSMutableAttributedString()
    for (i, (s, c, f)) in parts.enumerated() { m.append(i == mid ? nameRun(s, c, f) : attr(s, c, f)) }
    m.addAttribute(.paragraphStyle, value: truncPara, range: NSRange(location: 0, length: m.length))
    return m
}

final class LineCell: NSView {
    var text: NSAttributedString? { didSet { needsDisplay = true } }
    var badge: NSAttributedString? { didSet { needsDisplay = true } }
    var badgeFallbacks: [NSAttributedString] = []
    var trail: NSAttributedString? { didSet { needsDisplay = true } }
    var trailSlot: CGFloat = 0 { didSet { needsDisplay = true } }
    var faded = false { didSet { needsDisplay = true } }
    /// right-aligned columns on the first line (the switcher's 作業中 / 回答・許可 / 待機); nil = blank
    var cols: [NSAttributedString?] = [] { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        guard let t = text else { return }
        let ctx = NSGraphicsContext.current?.cgContext
        if faded { ctx?.saveGState(); ctx?.setAlpha(0.5) }
        defer { if faded { ctx?.restoreGState() } }
        var right: CGFloat = 6
        if !cols.isEmpty {
            // a switcher row: the title starts at the top, and each count sits on the baseline of the project's name;
            // a hairline under the row helps the eye follow it across to its counts
            let top: CGFloat = 5
            var asc: CGFloat = 0
            let first = (t.string as NSString).range(of: "\n").location
            t.enumerateAttribute(.font, in: NSRange(location: 0, length: first == NSNotFound ? t.length : first)) { v, _, _ in
                if let f = v as? NSFont { asc = max(asc, f.ascender) }
            }
            for (i, c) in cols.enumerated() {
                guard let c else { continue }
                let x = bounds.width - 10 - CGFloat(cols.count - 1 - i) * overlayColW - c.size().width
                let ca = (c.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.ascender ?? asc
                c.draw(at: NSPoint(x: x, y: top + asc - ca))
            }
            Pal.chromeLine.setFill(); NSRect(x: 8, y: bounds.height - 0.5, width: bounds.width - 16, height: 0.5).fill()
            right += CGFloat(cols.count) * overlayColW
            t.draw(with: NSRect(x: 2, y: top, width: max(20, bounds.width - right - 4), height: bounds.height - top), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            return
        }
        // the trailing mark sits at the far right, the badge in its own column left of the mark's slot with a gap;
        // when the row is too narrow the name is cut first, then the mark goes (the badge column moves to the edge)
        // 04 6.2: when the title would get narrower than 60 pt, the badge's shorter forms come first
        var badge = self.badge
        for alt in badgeFallbacks {
            let w = (badge?.size().width ?? 0)
            guard bounds.width - right - (w > 0 ? w + 8 : 0) - 4 < 60 else { break }
            badge = alt.length > 0 ? alt : nil
        }
        let bs = badge?.size() ?? .zero
        let gap: CGFloat = 16, minName: CGFloat = 56
        var slot = trailSlot > 0 ? trailSlot + gap : 0
        if slot > 0, bounds.width - 8 - slot - (bs.width > 0 ? bs.width + 8 : 0) - 10 < minName { slot = 0 }
        if slot > 0, let tr = trail {
            let ts = tr.size()
            tr.draw(at: NSPoint(x: bounds.width - ts.width - 8, y: (bounds.height - ts.height) / 2))
        }
        right += slot
        if let b = badge {   // right-aligned column: never truncated
            b.draw(at: NSPoint(x: bounds.width - slot - bs.width - 8, y: (bounds.height - bs.height) / 2))
            right += bs.width + 8
        }
        let avail = max(20, bounds.width - right - 4)
        let ft = fitMiddle(t, width: avail)
        let h = ft.boundingRect(with: NSSize(width: avail, height: 200), options: [.usesLineFragmentOrigin]).height
        ft.draw(with: NSRect(x: 2, y: max(0, (bounds.height - h) / 2), width: avail, height: bounds.height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}

final class KeyOutline: NSOutlineView {}

final class NavOutline: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate {
    let outline = KeyOutline()
    let scroll = OverlayScroll()
    var roots: [NavItem] = []
    var onSelect: ((NavItem) -> Void)?
    var onActivate: ((NavItem) -> Void)?
    var suppress = false

    override init() {
        super.init()
        let col = NSTableColumn(identifier: .init("c"))
        col.resizingMask = .autoresizingMask
        outline.addTableColumn(col)
        outline.outlineTableColumn = col
        outline.headerView = nil
        outline.rowHeight = 22
        outline.indentationPerLevel = 12
        outline.intercellSpacing = NSSize(width: 0, height: 0)
        outline.backgroundColor = Pal.chrome
        outline.style = .plain
        outline.focusRingType = .none
        outline.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        outline.autoresizesOutlineColumn = false
        outline.dataSource = self
        outline.delegate = self
        outline.target = self
        outline.doubleAction = #selector(dbl)
        outline.action = #selector(single)
        scroll.documentView = outline
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay          // no reserved scroller strip: the selection reaches the divider
        scroll.drawsBackground = true
        scroll.backgroundColor = Pal.chrome
        scroll.borderType = .noBorder
    }

    /// the one column always spans the whole visible width
    func fit() {
        let w = scroll.contentSize.width
        outline.tableColumns.first?.width = w
        outline.frame.size.width = w
    }

    func reload(_ r: [NavItem]) { roots = r; outline.reloadData() }

    func outlineView(_ o: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        guard let it = item as? NavItem else { return roots.count }
        return it.kids().count
    }
    func outlineView(_ o: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        guard let it = item as? NavItem else { return roots[index] }
        return it.kids()[index]
    }
    func outlineView(_ o: NSOutlineView, isItemExpandable item: Any) -> Bool { (item as? NavItem)?.expandable ?? false }
    func outlineView(_ o: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat { (item as? NavItem)?.height ?? 22 }
    func outlineView(_ o: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        let v = (o.makeView(withIdentifier: .init("cell"), owner: nil) as? LineCell) ?? { let c = LineCell(); c.identifier = .init("cell"); return c }()
        v.text = (item as? NavItem)?.title
        v.badge = (item as? NavItem)?.badge
        v.badgeFallbacks = (item as? NavItem)?.badgeFallbacks ?? []
        v.trail = (item as? NavItem)?.trail
        v.trailSlot = (item as? NavItem)?.trailSlot ?? 0
        v.faded = (item as? NavItem)?.faded ?? false
        return v
    }
    func outlineView(_ o: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        guard let it = item as? NavItem else { return true }
        return it.k != .rule
    }
    func outlineViewSelectionDidChange(_ n: Notification) {
        guard !suppress, let it = outline.item(atRow: outline.selectedRow) as? NavItem else { return }
        onSelect?(it)
    }
    @objc func dbl() { if let it = outline.item(atRow: outline.clickedRow) as? NavItem { onActivate?(it) } }
    @objc func single() {
        guard let it = outline.item(atRow: outline.clickedRow) as? NavItem else { return }
        if it.expandable && it.k != .screen {
            if outline.isItemExpanded(it) { outline.collapseItem(it) } else { outline.expandItem(it) }
        } else { onActivate?(it) }
    }

    var selected: NavItem? { outline.item(atRow: outline.selectedRow) as? NavItem }

    func select(_ it: NavItem, scrollTo: Bool = true) {
        let r = outline.row(forItem: it)
        guard r >= 0 else { return }
        suppress = true
        outline.selectRowIndexes(IndexSet(integer: r), byExtendingSelection: false)
        suppress = false
        if scrollTo { outline.scrollRowToVisible(r) }
    }
    /// select and put the row in the middle of the list ("where am I")
    func center(_ it: NavItem) {
        let r = outline.row(forItem: it)
        guard r >= 0 else { return }
        select(it, scrollTo: false)
        let rect = outline.rect(ofRow: r)
        let clip = scroll.contentView
        let maxY = max(0, outline.frame.height - clip.bounds.height)
        var y = min(maxY, max(0, rect.midY - clip.bounds.height / 2))
        let top = outline.row(at: NSPoint(x: 4, y: y + 1))
        if top >= 0 { y = outline.rect(ofRow: top).minY }      // start on a whole row
        clip.scroll(to: NSPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(clip)
    }
    func move(_ d: Int) {
        let n = outline.numberOfRows
        guard n > 0 else { return }
        var r = max(0, min(n - 1, (outline.selectedRow < 0 ? -1 : outline.selectedRow) + d))
        if let it = outline.item(atRow: r) as? NavItem, it.k == .rule { r = max(0, min(n - 1, r + (d > 0 ? 1 : -1))) }
        outline.selectRowIndexes(IndexSet(integer: r), byExtendingSelection: false)
        outline.scrollRowToVisible(r)
    }
    /// I3b (03 15.3): move as move does, without onSelect (a run of the list decides what the row does, at its stop);
    /// the row moved to, nil when the selection stayed (at either end)
    func step(_ d: Int) -> NavItem? {
        let before = outline.selectedRow
        suppress = true
        move(d)
        suppress = false
        let r = outline.selectedRow
        return r != before ? outline.item(atRow: r) as? NavItem : nil
    }
    func expandSelected(_ open: Bool) {
        guard let it = selected else { return }
        if open { if it.expandable { outline.expandItem(it) } } else {
            if outline.isItemExpanded(it) { outline.collapseItem(it) }
            else if let p = outline.parent(forItem: it) as? NavItem { select(p) }
        }
    }
    /// 03 15.11: half of the rows shown (page.halfDown, page.halfUp)
    var halfRows: Int { max(1, outline.rows(in: outline.visibleRect).length / 2) }
    /// 03 15.12: the rows shown but for two (page.down, page.up)
    var pageRows: Int { max(1, outline.rows(in: outline.visibleRect).length - 2) }
    /// 03 15.11: fold.open opens the row chosen; fold.close closes it, or, when it is not open, the one it is in (chosen
    /// then), as vim's zc
    func foldSelected(open: Bool) {
        guard let it = selected else { return }
        if open { if it.expandable { outline.expandItem(it) }; return }
        if outline.isItemExpanded(it) { outline.collapseItem(it) }
        else if let p = outline.parent(forItem: it) as? NavItem { select(p); outline.collapseItem(p) }
    }
    /// plain names of the ancestors of the first visible row (for the pinned path row)
    func topAncestors() -> [String] {
        let y = scroll.contentView.bounds.minY
        let r = outline.row(at: NSPoint(x: 4, y: y + 2))
        guard r >= 0, let it = outline.item(atRow: r) as? NavItem else { return [] }
        return ancestors(of: it)
    }
    /// plain names of an item's ancestors (the pinned path follows the selection when it is in view)
    func ancestors(of item: NavItem) -> [String] {
        var it = item
        var names: [String] = []
        while let p = outline.parent(forItem: it) as? NavItem {
            names.insert(p.crumbName, at: 0)
            it = p
        }
        return names
    }
}

extension NavItem {
    /// the name shown on the row (a compact folder keeps its "a/b/c" form)
    var crumbName: String {
        if k == .app { return title.string.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ") }
        let first = title.string.components(separatedBy: "\n").first ?? title.string
        let s = (first.components(separatedBy: "  ").first ?? first).trimmingCharacters(in: CharacterSet(charactersIn: "●○ "))
        return s.count > 30 ? String(s.prefix(29)) + "…" : s
    }
}

// MARK: - tree (git ls-files, compact folders, noise folded)

let noiseDirs: Set<String> = ["sjui_tools", "kjui_tools", "rjui_tools", "GeneratedTests", "node_modules", "Pods"]
let mediaExts: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "pdf", "svg", "ttf", "otf", "woff", "woff2", "mp4", "mov", "mp3", "wav", "m4a", "ico", "heic", "icns", "zip", "jar", "riv", "lottie", "aac", "caf"]

func isNoiseDir(_ path: String, _ name: String) -> Bool {
    if noiseDirs.contains(name) { return true }
    if path.hasSuffix("androidTest/assets/tests") || path.hasSuffix("docs/html") { return true }
    if name.hasSuffix(".xcassets") || name.hasPrefix("drawable") || name.hasPrefix("mipmap") { return true }
    return false
}
func isNoiseFile(_ name: String) -> Bool {
    if name == "generation-manifest.json" || name == "package-lock.json" || name == "strings.xml" || name.hasSuffix(".strings") { return true }
    return mediaExts.contains((name as NSString).pathExtension.lowercased())
}

final class TreeBuilder {
    let p: Project
    let showNoise: Bool
    let changed: [String]
    init(_ p: Project, showNoise: Bool) {
        self.p = p; self.showNoise = showNoise
        changed = Array(p.status.keys) + p.untracked + Array(p.aiFiles.subtracting(p.status.keys))
    }

    func roots() -> [NavItem] { children(prefix: "") }
    static let aiTrailWidth = ceil(attr("(AI)", Pal.mAIDim, Fonts.uiSmall).size().width)

    func changedCount(_ dir: String) -> Int { let pre = dir + "/"; return changed.filter { $0.hasPrefix(pre) }.count }

    func children(prefix: String) -> [NavItem] {
        guard let t = p.table else { return [] }
        let r = t.prefixRange(prefix)
        var dirs: [(String, Range<Int>)] = []
        var files: [String] = []
        var i = r.lowerBound
        let plen = prefix.utf8.count
        while i < r.upperBound {
            var next = i + 1
            t.withBytes(i) { ptr, n in
                let rest = ptr + plen
                if let sl = memchr(rest, 47, n - plen) {
                    let k = UnsafeRawPointer(sl) - UnsafeRawPointer(rest)
                    let name = String(decoding: UnsafeBufferPointer(start: rest, count: k), as: UTF8.self)
                    let sub = t.prefixRange(prefix + name + "/")
                    dirs.append((name, sub))
                    next = max(i + 1, sub.upperBound)
                } else {
                    files.append(String(decoding: UnsafeBufferPointer(start: ptr, count: n), as: UTF8.self))
                }
            }
            i = next
        }
        var items: [NavItem] = []
        var noise: [NavItem] = []
        var noiseNames: [String] = []
        var noiseCount = 0
        for (name0, range) in dirs {
            var name = name0, rng = range, full = prefix + name0
            while true {
                guard let sub = singleSubdir(full + "/", rng) else { break }
                name += "/" + sub; full += "/" + sub; rng = t.prefixRange(full + "/")
            }
            let it = NavItem(.dir, NSAttributedString())
            it.rel = full
            let cc = changedCount(full)
            let noisy = isNoiseDir(full, (full as NSString).lastPathComponent)
            it.title = line([(name, noisy ? Pal.gen : Pal.fg, Fonts.ui), ("  \(grouped(rng.count))", Pal.comment, Fonts.uiSmall)], mid: 0)
            // ● N = files changed in the working tree or by an AI edit (transcript) under the folder; (AI), apart at the far
            // right and dim, = the folder holds files of the day's AI commits (no count: the files carry the mark)
            if cc > 0 { it.badge = attr("● \(cc)", Pal.mMod, Fonts.uiSmall) }
            if !p.aiCommitDirs.isEmpty {
                it.trailSlot = TreeBuilder.aiTrailWidth
                if p.aiCommitDirs.contains(full) { it.trail = attr("(AI)", Pal.mAIDim, Fonts.uiSmall) }
            }
            let pre = full + "/"
            it.loader = { self.children(prefix: pre) }
            if noisy { noise.append(it); noiseNames.append(name); noiseCount += rng.count } else { items.append(it) }
        }
        for u in p.untracked {
            guard u.hasPrefix(prefix) else { continue }
            let rest = u.dropFirst(prefix.count)
            let trimmed = rest.hasSuffix("/") ? rest.dropLast() : rest
            if trimmed.contains("/") || trimmed.isEmpty { continue }
            let it = NavItem(.untracked, line([(String(rest), Pal.fg, Fonts.ui), ("  未追跡", Pal.comment, Fonts.uiSmall)], mid: 0))
            it.badge = attr("?", Pal.mAdd, Fonts.uiBold)
            it.rel = u
            items.append(it)
        }
        var fileItems: [NavItem] = []
        for f in files {
            let name = (f as NSString).lastPathComponent
            let it = NavItem(.file, NSAttributedString())
            it.rel = f
            if isSecretPath(f) {
                it.title = line([("[隠し] ", Pal.hidden, Fonts.uiBold), (name, Pal.hidden, Fonts.ui)], mid: 1)
                fileItems.append(it); continue
            }
            let ext = (name as NSString).pathExtension
            let codeLike = ["swift", "kt", "ts", "tsx", "js", "py", "java"].contains(ext)
            let gen = p.isGenerated(f, checkBanner: codeLike)
            var parts: [(String, NSColor, NSFont)] = [(name, gen ? Pal.gen : Pal.fg, Fonts.ui)]
            if gen { parts.append(("  生成", Pal.gen, Fonts.uiSmall)) }
            let b = NSMutableAttributedString()
            if let m = p.aiMark(f) { b.append(aiMarkRun(m)); b.add(" ", Pal.mAI, Fonts.uiSmall) }
            if let st = p.status[f] { b.add(String(st), st == "A" ? Pal.mAdd : (st == "D" ? Pal.mDel : Pal.mMod), Fonts.uiBold) }
            if b.length > 0 { it.badge = b }
            it.title = line(parts, mid: 0)
            it.dimmed = gen
            if isNoiseFile(name) { noise.append(it); noiseNames.append(name); noiseCount += 1 } else { fileItems.append(it) }
        }
        items += fileItems
        if !noise.isEmpty {
            let names = Array(Set(noiseNames.map { ($0 as NSString).lastPathComponent })).sorted().prefix(3).joined(separator: ", ")
            let fold = NavItem(.fold, line([(showNoise ? "▾ " : "▸ ", Pal.gen, Fonts.ui), ("折りたたみ \(grouped(noiseCount)) 件", Pal.gen, Fonts.ui), ("  (\(names)\(noiseNames.count > 3 ? ", …" : ""))", Pal.comment, Fonts.uiSmall)]))
            fold.rel = prefix
            items.append(fold)
            if showNoise { items += noise }
        }
        return items
    }

    func singleSubdir(_ pre: String, _ rng: Range<Int>) -> String? {
        guard let t = p.table, !rng.isEmpty else { return nil }
        let plen = pre.utf8.count
        func comp(_ i: Int) -> String? {
            t.withBytes(i) { ptr, n in
                let rest = ptr + plen
                guard let sl = memchr(rest, 47, n - plen) else { return nil }
                return String(decoding: UnsafeBufferPointer(start: rest, count: UnsafeRawPointer(sl) - UnsafeRawPointer(rest)), as: UTF8.self)
            }
        }
        guard let a = comp(rng.lowerBound), let b = comp(rng.upperBound - 1), a == b else { return nil }
        if p.untracked.contains(where: { $0.hasPrefix(pre) && !$0.hasPrefix(pre + a + "/") }) { return nil }
        if isNoiseDir(pre + a, a) { return nil }
        return a
    }
}

// MARK: - screens view

/// apps with screens the AI touched on the shown day first, then the larger apps, then by folder name
func appOrder(_ p: Project, _ a: JApp) -> (Int, Int, String) {
    (-a.specs.filter { p.aiScreens.contains(a.dir + "|" + $0) }.count, -a.specs.count, a.dir)
}

func screensRoots(_ p: Project) -> [NavItem] {
    var out: [NavItem] = []
    for app in p.apps.sorted(by: { appOrder(p, $0) < appOrder(p, $1) }) {
        let rel = app.withRelated.map { "  ·  関連あり \($0)" } ?? ""
        let it = NavItem(.app, line([(app.name, Pal.fg, Fonts.uiBold), ("  \(app.specs.count)", Pal.fg, Fonts.ui), (rel, Pal.comment, Fonts.uiSmall)]))
        let aiN = app.specs.filter { p.aiScreens.contains(app.dir + "|" + $0) }.count
        let acN = app.specs.filter { p.aiCommitScreens.contains(app.dir + "|" + $0) }.count
        if aiN + acN > 0 {
            let b = NSMutableAttributedString()
            if aiN > 0 { b.add("AI \(aiN)", Pal.mAI, Fonts.uiSmall) }
            if acN > 0 { b.add(aiN > 0 ? "  (AI) \(acN)" : "(AI) \(acN)", Pal.mAI, Fonts.uiSmall) }
            it.badge = b
        }
        it.app = app
        it.rel = app.dir
        it.loader = {
            app.specs.map { s in
                var parts: [(String, NSColor, NSFont)] = [(s, Pal.fg, Fonts.ui)]
                if let dn = app.displayNames[s] { parts.append(("  " + dn, Pal.comment, Fonts.uiSmall)) }
                // the id has priority: the displayName is cut at its end first, or dropped (fitMiddle)
                let t = NSMutableAttributedString(attributedString: line(parts, mid: 0))
                if parts.count > 1 { t.addAttribute(tailKey, value: true, range: NSRange(location: (s as NSString).length, length: t.length - (s as NSString).length)) }
                let x = NavItem(.screen, t)
                x.app = app; x.screen = s; x.rel = app.specPath(s)
                let b = NSMutableAttributedString()
                if p.aiScreens.contains(app.dir + "|" + s) { b.append(aiMarkRun(.edit)) }
                else if p.aiCommitScreens.contains(app.dir + "|" + s) { b.append(aiMarkRun(.commit)) }
                if let st = p.status[app.specPath(s)] { b.add(b.length > 0 ? " \(st)" : String(st), Pal.mMod, Fonts.uiBold) }
                if b.length > 0 { x.badge = b }
                return x
            }
        }
        out.append(it)
    }
    if out.isEmpty { out.append(NavItem(.message, line([("JsonUI の画面はありません（jui.config.json なし）", Pal.comment, Fonts.ui)]))) }
    return out
}

// MARK: - changes view (transcripts grouped by session / agent; mechanical files folded)

/// AI = an edit seen in a transcript (bold), (AI) = a file the day's AI commits changed (plain); the legend is in the
/// git group of the Changes list, the right column of such a file and the key list
func aiMarkRun(_ m: AIMark) -> NSAttributedString {
    m == .edit ? attr("AI", Pal.mAI, Fonts.uiBold) : attr("(AI)", Pal.mAI, Fonts.uiSmall)
}

func topFolder(_ rel: String) -> String { String(rel.split(separator: "/").first ?? "") }

/// "web · account_import_preview.texts.yaml": the top folder first, then the name (cut in the middle when long)
func fileRowTitle(_ rel: String, _ color: NSColor, extra: [NSAttributedString] = []) -> NSAttributedString {
    let m = NSMutableAttributedString()
    let top = topFolder(rel)
    if top != rel { m.add(top + " · ", Pal.comment, Fonts.uiSmall) }
    m.append(nameRun((rel as NSString).lastPathComponent, color, Fonts.ui))
    for e in extra { m.add("  ", Pal.comment, Fonts.uiSmall); m.append(e) }
    m.addAttribute(.paragraphStyle, value: truncPara, range: NSRange(location: 0, length: m.length))
    return m
}

func plusMinus(_ plus: Int, _ minus: Int, isNew: Bool) -> NSAttributedString {
    let bd = NSMutableAttributedString()
    bd.add("+\(plus)", Pal.mAdd, Fonts.uiSmall); bd.add(" −\(minus)", Pal.mDel, Fonts.uiSmall)
    if isNew { bd.add(" 新", Pal.mMod, Fonts.uiBold) }
    return bd
}

func ruleRow(_ seen: Date) -> NavItem {
    let r = NavItem(.rule, line([("── 前回見た所 \(fmt(seen, "HH:mm")) ──  下はそれより前", Pal.mMod, Fonts.uiSmall)]))
    r.height = 18
    return r
}

func changesRoots(_ p: Project, viz: Viz, seen: Date?, review: VListInfo = VListInfo()) -> [NavItem] {
    var out: [NavItem] = []
    out += reviewRoots(p, viz: viz, seen: seen, info: review)       // 04 6.1: the review section comes first
    guard let ai = p.ai else { return out + [NavItem(.message, line([("読み込み中…", Pal.comment, Fonts.ui)]))] }
    let dayS = fmt(ai.day, "MM-dd")
    // the summary above the fold: the day and 前回見た所, why another day is shown, what changed, the commits
    let h1 = NSMutableAttributedString()
    h1.add("\(dayS) の変更", Pal.fg, Fonts.uiBold)
    if let s = seen {
        h1.add("  ·  前回見た所 ", Pal.comment, Fonts.ui)
        h1.add(fmt(s, jstDayStart(s) == ai.day ? "HH:mm" : "MM-dd HH:mm"), Pal.mMod, Fonts.uiBold)
    }
    let r1 = NavItem(.header, h1); r1.height = 22; out.append(r1)
    if ai.fellBack {
        let r2 = NavItem(.header, line([("\(fmt(Date(), "MM-dd")) はファイル編集なし → \(dayS) を表示", Pal.wait, Fonts.ui)]))
        r2.height = 19; out.append(r2)
    }
    let aiFiles = Set(ai.edits.compactMap { $0.rel }).count
    let h3 = NSMutableAttributedString()
    h3.add("AI 編集 ", Pal.comment, Fonts.ui); h3.add("\(aiFiles)", Pal.mAI, Fonts.uiBold); h3.add(" ファイル  ·  作業ツリー ", Pal.comment, Fonts.ui)
    h3.add(grouped(p.status.count), Pal.mMod, Fonts.uiBold)
    let r3 = NavItem(.header, h3); r3.height = 19; out.append(r3)
    if let c = p.commits {
        // one rule, said on the row: the files the day's commits changed (project and submodules, each file once),
        // without the generated ones (生成・html・i18n, the group of that name under git); (AI) = commits whose trailer
        // names Claude, shown only when there are some (no trailer = unknown, not "by a person")
        let n = c.count + c.sub.reduce(0) { $0 + $1.n }
        let hand = c.files.filter { p.mechanicalKind($0) == nil }.count + c.sub.reduce(0) { $0 + $1.hand }
        let acN = p.aiCommitCount
        let t = NSMutableAttributedString()
        t.add("コミット ", Pal.comment, Fonts.ui); t.add("\(n)", Pal.fg, Fonts.uiBold)
        if acN > 0 { t.add("  ·  ", Pal.comment, Fonts.ui); t.add("(AI) \(acN)", Pal.mAI, Fonts.ui) }
        t.add("  ·  ファイル ", Pal.comment, Fonts.ui); t.add(grouped(hand), Pal.fg, Fonts.uiBold); t.add("（生成物を除く）", Pal.comment, Fonts.uiSmall)
        let j = NavItem(.jump, t)
        j.rel = "session:git"; j.height = 21
        out.append(j)
    }
    var bySession: [String: [AIEdit]] = [:]
    for e in ai.edits { bySession[e.session, default: []].append(e) }
    func rank(_ es: [AIEdit]) -> Int {
        es.map { e -> Int in switch e.place { case .project: return 0; case .worktree: return 1; case .copy: return 2; case .outside: return 3 } }.min() ?? 3
    }
    let sessions = bySession.keys.sorted { a, b in
        let ia = rank(bySession[a]!), ib = rank(bySession[b]!)
        if ia != ib { return ia < ib }
        return bySession[a]!.map { $0.time }.max()! > bySession[b]!.map { $0.time }.max()!
    }
    func isNewer(_ t: Date) -> Bool { seen.map { t >= $0 } ?? true }
    for sid in sessions {
        let es = bySession[sid]!
        let agents = Set(es.map { $0.agent })
        let files = Set(es.compactMap { $0.rel })
        let vs = viz.session(sid)
        // the dot: green = working, ○ = idle, grey = ended (or no longer known to viz)
        let state = vs?.status ?? "ended"
        let (dot, dotC, word): (String, NSColor, String) = state == "ended" ? ("● ", Pal.comment, "終了") : (state == "idle" ? ("○ ", Pal.comment, "待機") : ("● ", Pal.mAdd, "作業中"))
        var name = ai.sessionTitles[sid] ?? vs?.title ?? ""
        if name.isEmpty { name = "セッション" }
        if name.count > 40 { name = String(name.prefix(39)) + "…" }
        // two lines: the session's name, then what it did (its hex id is in the status bar when a file of it is open)
        let st = NSMutableAttributedString()
        st.add(dot, dotC, Fonts.ui)
        st.append(nameRun(name, Pal.fg, Fonts.uiBold))
        st.add("\n    \(agents.count) エージェント · \(files.count) 件 · \(word)", Pal.comment, Fonts.uiSmall)
        st.addAttribute(.paragraphStyle, value: truncPara, range: NSRange(location: 0, length: st.length))
        let s = NavItem(.session, st)
        s.height = 38
        s.rel = "session:" + sid
        s.faded = !es.contains { isNewer($0.time) }
        let agentOrder = agents.sorted { a, b in es.filter { $0.agent == a }.map { $0.time }.max()! > es.filter { $0.agent == b }.map { $0.time }.max()! }
        var kidsOut: [NavItem] = []
        var ruled = false
        for (n, ag) in agentOrder.enumerated() {
            let ae = es.filter { $0.agent == ag }
            let tMin = ae.map { $0.time }.min()!, tMax = ae.map { $0.time }.max()!
            let newer = isNewer(tMax)
            if let sn = seen, !ruled, !newer, n > 0 { kidsOut.append(ruleRow(sn)); ruled = true }
            let t0 = fmt(tMin, "HH:mm"), t1 = fmt(tMax, "HH:mm")
            let wt = ae.contains { if case .worktree = $0.place { return true }; return false }
            let cp = ae.contains { $0.place == .copy }
            var desc = ag == "main" ? "本体（セッション自身）" : (ai.agentTitles[ag] ?? "エージェント")
            if desc.count > 60 { desc = String(desc.prefix(59)) + "…" }
            // two lines: the task it was given (the whole width: the hex id moved to the status bar), then when and where
            let at = NSMutableAttributedString()
            at.append(nameRun(desc, Pal.fg, Fonts.ui))
            at.add("\n\(t0 == t1 ? t0 : t0 + "–" + t1)", Pal.comment, Fonts.uiSmall)
            if wt { at.add("  ", Pal.comment, Fonts.uiSmall); at.append(chipRun("worktree")) }
            if cp { at.add("  ", Pal.comment, Fonts.uiSmall); at.append(chipRun("コピー")) }
            at.addAttribute(.paragraphStyle, value: truncPara, range: NSRange(location: 0, length: at.length))
            let a = NavItem(.agent, at)
            a.height = 36
            a.rel = "agent:" + sid + ":" + ag
            a.faded = !newer
            a.children = changeRows(p, ae, agentRel: a.rel!, seen: seen)
            kidsOut.append(a)
        }
        s.children = kidsOut
        out.append(s)
    }
    if sessions.isEmpty { out.append(NavItem(.message, line([("この日のトランスクリプトに、ファイルを書き換えた記録はありません", Pal.comment, Fonts.ui)]))) }
    // git, no session
    let g = NavItem(.session, line([("git", Pal.fg, Fonts.uiBold), ("  セッションなし（シェルでの編集もここ）", Pal.comment, Fonts.uiSmall)]))
    g.height = 24
    g.rel = "session:git"
    var gk: [NavItem] = []
    let all = Array(p.status.keys).sorted()
    for repo in [""] + p.submodules {
        let files = all.filter { r in repo.isEmpty ? !p.submodules.contains(where: { r.hasPrefix($0 + "/") }) : r.hasPrefix(repo + "/") }
        let un = p.untracked.filter { r in repo.isEmpty ? !p.submodules.contains(where: { r.hasPrefix($0 + "/") }) : r.hasPrefix(repo + "/") }
        if files.isEmpty && !repo.isEmpty { continue }      // rows with no change are not shown
        let w = NavItem(.group, line([(repo.isEmpty ? "作業ツリー \(files.count) 件" : "\(repo)（サブモジュール） 作業ツリー \(files.count) 件", Pal.fg, Fonts.ui), (un.isEmpty ? "" : "  · 未追跡 \(un.count)", Pal.comment, Fonts.uiSmall)], mid: 0))
        w.rel = "git:wt:" + repo
        w.children = files.map { r in
            let (a, d) = p.numstat[r] ?? (0, 0)
            let it = NavItem(.gitFile, fileRowTitle(r, Pal.fg))
            let bd = NSMutableAttributedString(); bd.add("+\(a) −\(d) ", Pal.comment, Fonts.uiSmall); bd.add(String(p.status[r]!), Pal.mMod, Fonts.uiBold)
            it.badge = bd
            it.rel = r; return it
        }
        gk.append(w)
    }
    if let c = p.commits {
        let mech = c.files.filter { p.mechanicalKind($0) != nil }
        let hand = c.files.filter { p.mechanicalKind($0) == nil }
        let topAI = p.dayCommits.filter { $0.ai && $0.repo.isEmpty }.count
        let ci = NavItem(.group, line([("コミット \(c.count) 件", Pal.fg, Fonts.ui), (topAI > 0 ? "  (AI) \(topAI)" : "", Pal.mAI, Fonts.ui), ("  (\(dayS)、マージ除く)", Pal.comment, Fonts.uiSmall)]))
        ci.rel = "git:commits"
        var ck: [NavItem] = []
        if p.aiCommitCount > 0 {
            // the legend, once, where the (AI) marks start
            let lg = NavItem(.message, line([("(AI)", Pal.mAI, Fonts.uiSmall), (" = トレーラーに Claude  ·  印なし = 不明", Pal.comment, Fonts.uiSmall)], mid: 1))
            lg.height = 18
            ck.append(lg)
        }
        func mark(_ r: String) -> NSAttributedString? { p.aiCommitFiles.contains(r) ? aiMarkRun(.commit) : nil }
        let m = NavItem(.group, line([("▸ 生成物（生成・html・i18n） \(mech.count) 件", Pal.gen, Fonts.ui)]))
        m.loader = { mech.map { r in let x = NavItem(.file, fileRowTitle(r, Pal.gen)); x.rel = r; x.badge = mark(r); return x } }
        ck.append(m)
        var byTop: [String: [String]] = [:]
        for f in hand { byTop[topFolder(f), default: []].append(f) }
        let hi = NavItem(.group, line([("生成物以外 \(hand.count) 件（フォルダごと）", Pal.fg, Fonts.ui)]))
        hi.rel = "git:commits:hand"
        hi.children = byTop.sorted { $0.value.count > $1.value.count }.map { (top, fs) in
            let x = NavItem(.group, line([(top, Pal.fg, Fonts.ui)], mid: 0))
            x.badge = attr("\(fs.count)", Pal.comment, Fonts.uiSmall)
            x.loader = { fs.map { r in let y = NavItem(.file, line([(String(r.dropFirst(top.count + 1)), Pal.fg, Fonts.uiSmall)], mid: 0)); y.rel = r; y.badge = mark(r); return y } }
            return x
        }
        ck.append(hi)
        ci.children = ck
        gk.append(ci)
        for sm in c.sub {
            let sAI = p.dayCommits.filter { $0.ai && $0.repo == sm.name }.count
            // two lines: whose commits, then the files they changed
            let t = NSMutableAttributedString()
            t.append(nameRun(sm.name, Pal.fg, Fonts.ui))
            t.add("（サブモジュール） コミット \(sm.n) 件", Pal.comment, Fonts.ui)
            if sAI > 0 { t.add("  (AI) \(sAI)", Pal.mAI, Fonts.ui) }
            t.add("\n\(sm.files) ファイル · 生成物以外 \(sm.hand)", Pal.comment, Fonts.uiSmall)
            t.addAttribute(.paragraphStyle, value: truncPara, range: NSRange(location: 0, length: t.length))
            let r = NavItem(.group, t)
            r.height = 36
            gk.append(r)
        }
    }
    g.children = gk
    out.append(g)
    return out
}

/// one agent's files, grouped by app · screen: "web · account_import_preview +234 −11 新" with 仕様 / 文章 rows under it;
/// a screen with one file is one row ("web · home  文章"); files outside every screen keep their own row
func changeRows(_ p: Project, _ ae: [AIEdit], agentRel: String, seen: Date?) -> [NavItem] {
    func isNewer(_ t: Date) -> Bool { seen.map { t >= $0 } ?? true }
    var byFile: [String: [AIEdit]] = [:]
    for e in ae { if let r = e.rel { byFile[r, default: []].append(e) } }
    struct G { var key: String; var app: String; var screen: String?; var files: [(String, [AIEdit])]; var latest: Date }
    var groups: [String: G] = [:]
    var mech: [NavItem] = []
    for (rel, fe) in byFile {
        if let mk = p.mechanicalKind(rel) {
            let f = NavItem(.change, fileRowTitle(rel, Pal.gen, extra: [attr(mk, Pal.gen, Fonts.uiSmall)]))
            f.badge = plusMinus(fe.reduce(0) { $0 + $1.plus }, fe.reduce(0) { $0 + $1.minus }, isNew: seen.map { s in fe.contains { $0.time >= s } } ?? false)
            f.rel = rel; f.edits = fe; f.faded = !fe.contains { isNewer($0.time) }; f.agentRel = agentRel
            mech.append(f); continue
        }
        let latest = fe.map { $0.time }.max()!
        if let (app, sc) = p.screen(for: rel) {
            let k = app.dir + "|" + sc
            var g = groups[k] ?? G(key: k, app: app.name, screen: sc, files: [], latest: latest)
            g.files.append((rel, fe)); g.latest = max(g.latest, latest)
            groups[k] = g
        } else {
            groups[rel] = G(key: rel, app: topFolder(rel), screen: nil, files: [(rel, fe)], latest: latest)
        }
    }
    func chips(_ fe: [AIEdit]) -> [NSAttributedString] {
        if case .worktree = fe[0].place { return [chipRun("worktree")] }
        return fe[0].place == .copy ? [chipRun("コピー")] : []
    }
    func badge(_ fe: [AIEdit]) -> NSAttributedString {
        plusMinus(fe.reduce(0) { $0 + $1.plus }, fe.reduce(0) { $0 + $1.minus }, isNew: seen.map { s in fe.contains { $0.time >= s } } ?? false)
    }
    // kind order inside a screen: 仕様, 文章, レイアウト, then the rest
    let kindOrder = ["仕様": 0, "文章": 1, "レイアウト": 2, "VM": 3, "テスト": 4]
    var kids: [NavItem] = []
    for g in groups.values.sorted(by: { $0.latest > $1.latest }) {
        let all = g.files.flatMap { $0.1 }
        guard let sc = g.screen else {
            let (rel, fe) = g.files[0]
            let f = NavItem(.change, fileRowTitle(rel, Pal.fg, extra: chips(fe)))
            f.badge = badge(fe); f.rel = rel; f.edits = fe; f.faded = !fe.contains { isNewer($0.time) }; f.agentRel = agentRel
            kids.append(f); continue
        }
        let files = g.files.sorted { (kindOrder[p.kindLabel($0.0)] ?? 9, $0.0) < (kindOrder[p.kindLabel($1.0)] ?? 9, $1.0) }
        let head = NSMutableAttributedString()
        head.add(g.app + " · ", Pal.comment, Fonts.uiSmall)
        head.append(nameRun(sc, Pal.fg, Fonts.uiBold))
        if files.count == 1 {
            let (rel, fe) = files[0]
            head.add("  " + p.kindLabel(rel), Pal.decl, Fonts.uiSmall)
            for c in chips(fe) { head.add("  ", Pal.comment, Fonts.uiSmall); head.append(c) }
            head.addAttribute(.paragraphStyle, value: truncPara, range: NSRange(location: 0, length: head.length))
            let f = NavItem(.change, head)
            f.badge = badge(fe); f.rel = rel; f.edits = fe; f.faded = !fe.contains { isNewer($0.time) }; f.agentRel = agentRel
            kids.append(f); continue
        }
        for c in chips(all) { head.add("  ", Pal.comment, Fonts.uiSmall); head.append(c) }
        head.addAttribute(.paragraphStyle, value: truncPara, range: NSRange(location: 0, length: head.length))
        let grp = NavItem(.group, head)
        grp.badge = badge(all)
        grp.rel = "scr:" + agentRel + ":" + g.key
        grp.faded = !all.contains { isNewer($0.time) }
        grp.children = files.map { (rel, fe) in
            let f = NavItem(.change, line([(p.kindLabel(rel), Pal.decl, Fonts.ui)], mid: 0))
            f.badge = badge(fe); f.rel = rel; f.edits = fe; f.faded = !fe.contains { isNewer($0.time) }; f.agentRel = agentRel
            return f
        }
        kids.append(grp)
    }
    if !mech.isEmpty {
        let m = NavItem(.group, line([("▸ 生成・html・i18n \(mech.count) 件", Pal.gen, Fonts.ui)])); m.children = mech; m.rel = agentRel + ":mech"; kids.append(m)
    }
    let outside = Set(ae.filter { $0.rel == nil }.map { $0.rawPath }).count
    if outside > 0 { kids.append(NavItem(.outside, line([("プロジェクト外 \(outside) 件", Pal.comment, Fonts.ui), ("  開きません", Pal.comment, Fonts.uiSmall)]))) }
    return kids
}

// MARK: - rail (chain, file changes, outline; or the steps of a diff)

func sectionRow(_ s: String, _ count: String = "") -> NavItem {
    let it = NavItem(.header, line([(s, Pal.comment, Fonts.uiBold), (count, Pal.comment, Fonts.uiSmall)]))
    it.height = 24
    return it
}

/// the chain of one screen; names lose the screen prefix ("ViewModelContractTests.swift"), tests and the rest get a
/// neutral platform prefix, and each slot gets as many rows as fit (`rows`) with "… ほか N" for the rest
func chainItems(_ c: Chain, current: String?, rows: Int) -> [NavItem] {
    let pc = pascal(c.screen)
    let snake = (c.screen as NSString).lastPathComponent
    func shortName(_ p: String) -> String {
        let base = (p as NSString).lastPathComponent
        if base.hasPrefix(pc), base.count > pc.count + 3, let ch = base.dropFirst(pc.count).first, ch.isUppercase { return String(base.dropFirst(pc.count)) }
        if base.hasPrefix(snake + "_"), base.count > snake.count + 4 { return String(base.dropFirst(snake.count + 1)) }
        return base
    }
    func plat(_ p: String) -> String {
        switch (p as NSString).pathExtension { case "swift": return "iOS"; case "kt": return "And"; case "ts", "tsx", "js": return "web"; case "json": return "UI"; case "py": return "py"; default: return "" }
    }
    // order inside the tests slot: code tests (iOS, Android) before the UI test files
    var slots = c.slots
    slots[7].sort { (plat($0.path) == "UI" ? 1 : 0, plat($0.path) == "And" ? 1 : 0) < (plat($1.path) == "UI" ? 1 : 0, plat($1.path) == "And" ? 1 : 0) }
    // budget: slots 1–7 show up to 4 rows each, the tests and the rest share what is left
    var budget = Array(repeating: 0, count: 9)
    var used = 0
    for i in 0..<7 { budget[i] = min(slots[i].count, slots[i].count > 4 ? 3 : 4); used += budget[i] + (slots[i].count > budget[i] ? 1 : 0) }
    let left = max(6, rows - used - 1)      // one row goes to the tests summary
    let n7 = slots[7].count, n8 = slots[8].count
    if n7 + n8 <= left { budget[7] = n7; budget[8] = n8 } else {
        let a = max(3, min(n7, (left - 2) * max(1, n7) / max(1, n7 + n8)))
        budget[7] = min(n7, a); budget[8] = min(n8, max(2, left - 2 - budget[7]))
    }
    var items: [NavItem] = []
    for (i, s) in slots.enumerated() {
        let h = NavItem(.slot, line([(KeyHints.slotHead(i + 1), Pal.fg, Fonts.uiBold), ("  \(Chain.slotNames[i])", Pal.comment, Fonts.uiSmall), (s.isEmpty ? "  —" : (s.count > 1 ? "  \(s.count)" : ""), Pal.comment, Fonts.uiSmall)]))
        h.line = i
        h.height = 20
        items.append(h)
        if i == 7 && !s.isEmpty {
            let t = NavItem(.message, line([("   " + c.testSummary, Pal.comment, Fonts.uiSmall)]))
            t.height = 17
            items.append(t)
        }
        for f in s.prefix(budget[i]) {
            let isCur = f.path == current
            let m = NSMutableAttributedString()
            m.add(isCur ? "▶ " : "   ", Pal.mMod, Fonts.uiSmall)
            if i >= 7 { let pf = plat(f.path); if !pf.isEmpty { m.add(pf + " ", Pal.comment, Fonts.uiMono) } }
            m.append(nameRun(shortName(f.path), !f.exists ? Pal.mDel : (f.generated ? Pal.gen : (isCur ? Pal.fg : Pal.fg)), isCur ? Fonts.uiBold : Fonts.uiSmall))
            if !f.exists { m.add("  なし", Pal.mDel, Fonts.uiSmall) }
            if f.generated { m.add("  生成", Pal.gen, Fonts.uiSmall) }
            if f.note == "大小文字違い" { m.add("  大小文字違い", Pal.comment, Fonts.uiSmall) }
            m.addAttribute(.paragraphStyle, value: truncPara, range: NSRange(location: 0, length: m.length))
            let it = NavItem(.chainFile, m)
            it.rel = f.path; it.height = 19
            items.append(it)
        }
        if s.count > budget[i] {
            let more = NavItem(.slot, line([("   … ほか \(s.count - budget[i])", Pal.comment, Fonts.uiSmall), (KeyHints.slotMore(i + 1), Pal.comment, Fonts.uiSmall)]))
            more.line = i; more.height = 18
            items.append(more)
        }
    }
    return items
}

/// working-tree hunks of the open file (Enter shows the old lines under the bar) and the day's AI edits on it
func fileChangeItems(_ d: CodeDoc, aiEdits: [AIEdit], seen: Date?, commits: [DayCommit] = []) -> [NavItem] {
    var items: [NavItem] = []
    if !d.gitHunks.isEmpty {
        items.append(sectionRow("作業ツリーの変更", "  \(d.gitHunks.count) 塊"))
        if let t = KeyHints.navEnterUp {
            items.append(NavItem(.message, line([(t, Pal.comment, Fonts.uiSmall)])))
            items.last!.height = 17
        }
        for (i, h) in d.gitHunks.enumerated() {
            let what = h.oldCount == 0 ? "追加 \(h.newCount) 行" : (h.newCount == 0 ? "削除 \(h.oldCount) 行" : "変更 \(h.newCount) 行")
            let open = d.openHunks.contains(i)
            let t = NSMutableAttributedString()
            t.add("\(open ? "▾" : "▸") 行 \(h.line)  ", Pal.fg, Fonts.uiSmall)
            t.add(what, Pal.mMod, Fonts.uiSmall)
            if let o = h.old.first { t.add("\n− " + o.trimmingCharacters(in: .whitespaces), Pal.mDel, Fonts.uiMono) }
            t.addAttribute(.paragraphStyle, value: truncPara, range: NSRange(location: 0, length: t.length))
            let it = NavItem(.ghunk, t)
            it.line = i; it.height = h.old.isEmpty ? 20 : 36
            items.append(it)
        }
    }
    if !aiEdits.isEmpty {
        items.append(sectionRow("AI の編集 \(fmt(aiEdits[0].time, "MM-dd"))", "  \(aiEdits.count) 回"))
        if let t = KeyHints.navEnterDiff {
            items.append(NavItem(.message, line([(t, Pal.comment, Fonts.uiSmall)])))
            items.last!.height = 17
        }
        let numFont = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .bold)
        let sorted = aiEdits.sorted(by: { $0.time < $1.time })
        let spots = fileEditSpots(d, sorted)
        for (i, e) in sorted.enumerated() {
            // numbered and placed as in the diff's rail: "1  08:51  +6 −0  行 82 新", then "· aa59 guideVideo"
            let isNew = seen.map { e.time >= $0 } ?? false
            let t = NSMutableAttributedString()
            t.add("   \(i + 1)  ", isNew ? Pal.mMod : Pal.fg, numFont)
            t.add("\(fmt(e.time, "HH:mm"))", isNew ? Pal.mMod : Pal.fg, Fonts.uiMono)
            t.add("  +\(e.plus)", Pal.mAdd, Fonts.uiSmall); t.add(" −\(e.minus)", Pal.mDel, Fonts.uiSmall)
            t.add("  行 \(spots[i].0)", Pal.comment, Fonts.uiSmall)
            if isNew { t.add(" 新", Pal.mMod, Fonts.uiBold) }
            t.add("\n          · \(shortId(e.agent))", Pal.comment, Fonts.uiMono)
            if !spots[i].1.isEmpty { t.add("  " + spots[i].1, Pal.comment, Fonts.uiSmall) }
            t.addAttribute(.paragraphStyle, value: truncPara, range: NSRange(location: 0, length: t.length))
            let it = NavItem(.aiEdit, t)
            it.rel = d.rel; it.height = 36
            items.append(it)
        }
    }
    items += commitItems(commits)
    return items
}

/// the shown day's commits that changed the open file, newest first; (AI) = the commit's trailer names Claude
func commitItems(_ cs: [DayCommit]) -> [NavItem] {
    guard !cs.isEmpty else { return [] }
    var items: [NavItem] = [sectionRow("コミット \(fmt(cs[0].time, "MM-dd"))", "  \(cs.count) 件")]
    if cs.contains(where: { $0.ai }) {
        let lg = NavItem(.message, line([("   (AI)", Pal.mAI, Fonts.uiSmall), (" = トレーラーに Claude\n   印なし = 不明（人とは限らない）", Pal.comment, Fonts.uiSmall)]))
        lg.height = 32
        items.append(lg)
    }
    for c in cs.prefix(5) {
        let t = NSMutableAttributedString()
        t.add("   ", Pal.comment, Fonts.uiSmall)
        if c.ai { t.append(aiMarkRun(.commit)); t.add(" ", Pal.comment, Fonts.uiSmall) }
        t.add(fmt(c.time, "HH:mm"), Pal.fg, Fonts.uiMono)
        t.add("  " + c.hash, Pal.comment, Fonts.uiMono)
        t.add("\n      " + c.subject, Pal.fg, Fonts.uiSmall)
        t.addAttribute(.paragraphStyle, value: truncPara, range: NSRange(location: 0, length: t.length))
        let it = NavItem(.message, t)
        it.height = 36
        items.append(it)
    }
    if cs.count > 5 { items.append(NavItem(.message, line([("   … ほか \(cs.count - 5) 件", Pal.comment, Fonts.uiSmall)]))) }
    return items
}

func outlineItems(_ decls: [Decl], header: String) -> [NavItem] {
    var items: [NavItem] = [sectionRow(header, "  \(decls.count)")]
    for dcl in decls {
        let pad = String(repeating: "  ", count: dcl.depth)
        let it = NavItem(.decl, line([("   " + pad, Pal.comment, Fonts.uiSmall), (dcl.label, dcl.depth == 0 ? Pal.fg : Pal.comment, Fonts.uiSmall)], mid: 1))
        it.badge = attr("\(dcl.line)", Pal.lineNo, Fonts.uiMono)
        it.line = dcl.line; it.height = 19
        items.append(it)
    }
    if decls.isEmpty { items.append(NavItem(.message, line([("   宣言は見つかりません", Pal.comment, Fonts.uiSmall)]))) }
    return items
}

/// for a diff: how to view it (net / time order), the AI edits one by one, and the hunks on screen
func diffRailItems(_ d: CodeDoc, seen: Date?) -> [NavItem] {
    var items: [NavItem] = []
    if !d.edits.isEmpty {
        items.append(sectionRow("見せ方", KeyHints.navView))
        for (k, s) in [(DiffKind.net, "まとめ（その日の前 → 後）"), (.steps, "時系列（1 回ずつ順に）")] {
            let it = NavItem(.diffView, line([(d.diffKind == k ? "▶ " : "   ", Pal.mMod, Fonts.uiSmall), (s, d.diffKind == k ? Pal.fg : Pal.comment, d.diffKind == k ? Fonts.uiBold : Fonts.uiSmall)]))
            it.line = k == .net ? 0 : 1; it.rel = d.rel; it.height = 20
            items.append(it)
        }
        items.append(sectionRow("AI の編集", "  \(d.edits.count) 回"))
        if let t = KeyHints.navEnterOnce {
            items.append(NavItem(.message, line([(t, Pal.comment, Fonts.uiSmall)])))
            items.last!.height = 17
        }
        // two lines per edit, numbered as the notes in the diff are: "1  08:51  +6 −0  行 82 新", then "· aa59 guideVideo";
        // 行 is the edit's first changed line, the number the gutter shows
        let numFont = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .bold)
        for (i, e) in d.edits.enumerated() {
            let isNew = seen.map { e.time >= $0 } ?? false
            let t = NSMutableAttributedString()
            t.add(d.stepIndex == i ? "▶ " : "   ", Pal.mMod, Fonts.uiSmall)
            t.add("\(i + 1)  ", isNew ? Pal.mMod : Pal.fg, numFont)
            t.add("\(fmt(e.time, "HH:mm"))", isNew ? Pal.mMod : Pal.fg, Fonts.uiMono)
            t.add("  +\(e.plus)", Pal.mAdd, Fonts.uiSmall); t.add(" −\(e.minus)", Pal.mDel, Fonts.uiSmall)
            if i < d.editLines.count { t.add("  行 \(d.editLines[i])", Pal.comment, Fonts.uiSmall) }
            if isNew { t.add(" 新", Pal.mMod, Fonts.uiBold) }
            t.add("\n        · \(shortId(e.agent))", Pal.comment, Fonts.uiMono)
            if i < d.editKeys.count, !d.editKeys[i].isEmpty { t.add("  " + d.editKeys[i], Pal.comment, Fonts.uiSmall) }
            t.addAttribute(.paragraphStyle, value: truncPara, range: NSRange(location: 0, length: t.length))
            let it = NavItem(.step, t)
            it.line = i; it.rel = d.rel; it.height = 36
            items.append(it)
        }
    }
    // the hunks on screen: in まとめ (one row per net hunk) and wherever hunks and edits are not one-to-one;
    // in 時系列 with one hunk per edit they would only repeat the rows above
    let oneToOne: Bool = {
        switch d.diffKind {
        case .steps: return d.hunkEdits.count == d.edits.count && d.hunkEdits.enumerated().allSatisfy { $0.element == [$0.offset] }
        case .step: return d.hunkLines.count <= 1
        default: return false
        }
    }()
    if !oneToOne {
        items.append(sectionRow("この差分の塊", "  \(d.hunkLines.count)"))
        for (l, t) in zip(d.hunkLines, d.hunkTitles) {
            let it = NavItem(.hunk, line([("   " + t, Pal.fg, Fonts.uiSmall)]))
            it.line = l; it.height = 19
            items.append(it)
        }
    }
    return items
}

final class Rail: Plate {
    let titleLabel = NSTextField(labelWithString: "")
    let nav = NavOutline()
    weak var controller: MainController?
    override init(frame: NSRect) {
        super.init(frame: frame)
        color = Pal.chrome; lineLeft = Pal.chromeLine
        titleLabel.font = Fonts.uiBold
        titleLabel.textColor = Pal.comment
        titleLabel.lineBreakMode = .byTruncatingMiddle
        addSubview(titleLabel)
        addSubview(nav.scroll)
        nav.outline.indentationPerLevel = 8
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        titleLabel.frame = NSRect(x: 8, y: 6, width: bounds.width - 12, height: 18)
        nav.scroll.frame = NSRect(x: 1, y: 28, width: bounds.width - 1, height: bounds.height - 28)
        nav.fit()
        fitTitle()
    }
    /// file rows that fit below the fixed rows
    func fileRows(reserved: Int) -> Int { max(10, Int((bounds.height - 28 - CGFloat(reserved)) / 19)) }

    /// "チェーン" small and dim, then the id (or a diff's file name) in 12 pt semibold, cut in the middle when it
    /// still does not fit: "チェーン account_import_preview" fits the 208 pt rail whole
    private(set) var rawTitle = ""
    func fitTitle() {
        let name = NSFont.systemFont(ofSize: 12, weight: .semibold)
        let m = NSMutableAttributedString()
        if rawTitle.hasPrefix("チェーン: ") {
            m.add("チェーン\u{2002}", Pal.comment, Fonts.uiSmall)
            m.append(nameRun(String(rawTitle.dropFirst("チェーン: ".count)), Pal.fg, name))
        } else if rawTitle == "このファイルはチェーン外" || rawTitle == "—" {
            m.add(rawTitle, Pal.comment, Fonts.uiBold)
        } else {
            m.append(nameRun(rawTitle, Pal.fg, name))
        }
        let a = fitMiddle(m, width: max(40, titleLabel.bounds.width - 6))
        if titleLabel.attributedStringValue != a { titleLabel.attributedStringValue = a }
    }

    func show(title: String, items: [NavItem], select: String? = nil) {
        rawTitle = title
        fitTitle()
        nav.reload(items)
        if let s = select, let cur = items.first(where: { $0.rel == s && $0.k == .chainFile }) { nav.select(cur) }
    }
}
