import AppKit

// MARK: - document model

enum Lang { case swift, kotlin, ts, json, yaml, python, markdown, plain
    static func of(_ path: String) -> Lang {
        switch (path as NSString).pathExtension.lowercased() {
        case "swift": return .swift
        case "kt", "kts", "java", "gradle": return .kotlin
        case "ts", "tsx", "js", "jsx", "mjs", "cjs": return .ts
        case "json": return .json
        case "yaml", "yml": return .yaml
        case "py": return .python
        case "md": return .markdown
        default: return .plain
        }
    }
}

/// line kinds: code, diff add / del / context, hunk header, rule, message,
/// and `old` = a removed line shown inline under a change bar in the file view
enum LK { static let code: UInt8 = 0, add: UInt8 = 3, del: UInt8 = 4, hunk: UInt8 = 5, rule: UInt8 = 6, ctx: UInt8 = 7, msg: UInt8 = 8, old: UInt8 = 10 }

/// diff document flavours
enum DiffKind { case none, net, steps, step, git, change }

/// what a tab shows: a file, a diff, or a verification page (board, part detail, change review)
enum DocView: Equatable { case file, diff, board, part(String), review(String) }

final class CodeDoc {
    let rel: String
    var title: String
    var changeId: String?        // a .change document: the change it shows (04 8.5.3)
    var changeDir: String?       // a linked worktree's uncommitted change: that checkout
    var isDiff: Bool { diffKind != .none }
    var diffKind = DiffKind.none { didSet { if diffKind != .none { view = .diff } } }
    var lang: Lang
    var text = ""
    var lineStarts: [Int32] = []
    var fileLine: [Int32] = []
    var kind: [UInt8] = []
    var generated = false
    var genSource: String?
    var bannerText: String?
    var tag = "手書き"
    var noPath = false                // messageDoc: a message, not a file; its rel is a title (12 2.1, 6)
    var projectId: String?            // the project it was made for (12 2.1, 1: another project's tab attaches nothing)
    var cut: [Int32: Int32] = [:]
    var marks: [Int: UInt8] = [:]
    var aiLines: Set<Int> = []          // file lines changed by an AI (file view)
    var aiDisplay: Set<Int> = []        // display lines changed by an AI (diff view)
    var colored: [Bool] = []
    var special: [Bool] = []          // C-like: starts inside /* */ ; YAML: prose inside a block scalar
    var underlines: [Int: [NSRange]] = [:]
    var hunkLines: [Int] = []
    var hunkTitles: [String] = []
    var hunkKeys: [String] = []         // the key or declaration each hunk sits under ("guideVideo")
    var pretty = false
    var caret = 0
    var scrollPoint = NSPoint.zero
    var lastFileLine = 1
    var maxCols = 80
    var visitedAt = Date()
    var tab = NSObject()                // the tab it is in: kept when a document is put in another's place (CodePane.replace)
    // readability additions
    var wrap = false                    // soft wrap at the pane width (prose files, diffs)
    var hang: [Int: Int] = [:]          // display line -> hanging indent (columns) for its wrapped continuation lines
    var bold: [NSRange] = []            // 新 and the key in hunk headers
    var lineColors: [Int: [(NSRange, NSColor)]] = [:]
    var annot: [Int: String] = [:]      // display line -> right-column note ("08:55 aa59")
    var annotNew: Set<Int> = []
    var annotEdit: [Int: Int] = [:]     // display line -> the AI edit (0-based, time order) that wrote it; drawn as "2 08:55 aa59"
    var hunkEdits: [[Int]] = []         // per hunk: the AI edits behind it
    var editLines: [Int] = []           // per AI edit: its first changed line (the gutter number)
    var editKeys: [String] = []         // per AI edit: the key or declaration it sits under ("guideVideo")
    var fileSpots: [(Int, String)]?     // a file view: (first changed line, key) of each AI edit on it, for the rail
    var gitHunks: [GitHunk] = []
    var openHunks: Set<Int> = []
    var edits: [AIEdit] = []            // the AI edits behind a diff document (listed in the rail)
    var netFallback = false             // later-a-b: the steps buildNetDiffDoc gave in place of the net diff (its page)
    var stepIndex: Int?                 // for a one-step document
    var decls: [Decl]?                  // declarations outline, computed when the rail first needs it
    var visual: SpecVisual?             // a spec shown in the spec view (SpecModel.swift); its text is empty
    // verification pages (docs/verify/03 2.1)
    var view = DocView.file
    var vApp: JApp?, vScreen: String?   // board, part: which screen (the parent's id once loaded)
    var vAliases: Set<String> = []      // board, part: the screen ids this tab was opened with (sub spec ids too)
    var vName: String?                  // part: the part's name (tab title before the model arrives)
    var vChange: VChangeRef?            // board, part: the change the tags come from
    var loadGen = 0
    var reviewProject: String?           // a review page: the project it was built for (04 8.1)
    var reviewChange: VChange?           // a review page: the change its last build started from (04 8.1); a failed tab is built again from it
    var reviewUnsaved: VUnsaved?         // a review page whose rebuild failed: what review.json does not hold, until a page is built (04 8.1)
    var vThen: [(CodeDoc) -> Void] = []   // a verification page's follow-ups, run when its latest load lands
    var isVerify: Bool { switch view { case .board, .part, .review: return true; default: return false } }
    var isReviewTab: Bool { if case .review = view { return true }; return false }
    var pageKey: String {
        switch view {
        case .file: return "file|" + rel
        case .diff: return "diff|" + rel
        case .board: return "board|" + rel
        case .part(let id): return "part|" + rel + "|" + id
        case .review(let id): return "review|" + (reviewProject ?? "") + "|" + id      // 04 8.1: the project's id too
        }
    }

    init(rel: String) { self.rel = rel; self.title = (rel as NSString).lastPathComponent; self.lang = Lang.of(rel) }

    var lineCount: Int { lineStarts.count }

    func lineIndex(forOffset o: Int) -> Int {
        var lo = 0, hi = lineStarts.count - 1
        while lo < hi { let m = (lo + hi + 1) / 2; if Int(lineStarts[m]) <= o { lo = m } else { hi = m - 1 } }
        return max(0, lo)
    }
    func lineRange(_ i: Int) -> NSRange {
        let s = Int(lineStarts[i])
        let e = i + 1 < lineStarts.count ? Int(lineStarts[i + 1]) - 1 : (text as NSString).length
        return NSRange(location: s, length: max(0, e - s))
    }
    func displayLine(forFileLine n: Int) -> Int {
        var best = 0
        for i in 0..<fileLine.count where fileLine[i] != 0 {
            if Int(fileLine[i]) == n { return i }
            if Int(fileLine[i]) > n { return i }
            best = i
        }
        return best
    }
}

final class DocBuilder {
    var text = ""
    var starts: [Int32] = []
    var fileLine: [Int32] = []
    var kind: [UInt8] = []
    var offset = 0
    var cut: [Int32: Int32] = [:]
    var maxCols = 0
    var count: Int { starts.count }
    func add(_ line: Substring, file: Int, kind k: UInt8 = LK.code) {
        var l = line
        if l.hasSuffix("\r") { l = l.dropLast() }
        var s = l.contains("\t") ? l.replacingOccurrences(of: "\t", with: "    ") : String(l)
        if s.utf16.count > 2000 && s.count > 2000 {
            // cut at 2,000 characters, at a word boundary when one is near
            let chars = Array(s)
            var at = 2000
            var k = 2000
            while k > 1950, chars[k - 1] != " " { k -= 1 }
            if k > 1950 { at = k - 1 }
            let removed = chars.count - at
            s = String(chars[0..<at]) + "  … +\(grouped(removed)) 文字"
            cut[Int32(starts.count)] = Int32(removed)
        }
        var w = 0
        for u in s.utf8 where (u & 0xC0) != 0x80 { w += 1 }    // scalars
        if w != s.utf8.count { w = displayWidth(Substring(s)) }
        maxCols = max(maxCols, w)
        starts.append(Int32(offset))
        fileLine.append(Int32(file))
        kind.append(k)
        text += s
        text += "\n"
        offset += s.utf16.count + 1
    }
    func finish(into d: CodeDoc) {
        if text.hasSuffix("\n") { text.removeLast() }
        d.text = text; d.lineStarts = starts.isEmpty ? [0] : starts; d.fileLine = fileLine.isEmpty ? [0] : fileLine
        d.kind = kind.isEmpty ? [LK.msg] : kind; d.cut = cut
        d.colored = Array(repeating: false, count: d.lineStarts.count)
        d.lastFileLine = Int(fileLine.max() ?? 1)
        d.maxCols = maxCols
    }
}

/// hanging indent of a line: its leading spaces plus a list marker ("- ", "* ", "1. ")
func hangCols<S: StringProtocol>(_ s: S) -> Int {
    var n = 0
    var it = s.makeIterator()
    var next = it.next()
    while next == " " { n += 1; next = it.next() }
    if next == "-" || next == "*" || next == "•" { if it.next() == " " { n += 2 } }
    else if let c = next, c.isNumber {
        var k = 1; var c2 = it.next()
        while let x = c2, x.isNumber { k += 1; c2 = it.next() }
        if c2 == ".", it.next() == " " { n += k + 2 }
    }
    return min(n, 48)
}

/// Streaming pretty printer: keeps key order (unlike JSONSerialization).
/// a minified JSON file (few, very long lines) is shown pretty-printed, and its line numbers are those of that text
func showsPretty(_ d: Data) -> Bool {
    let nl = d.reduce(0) { $0 + ($1 == 10 ? 1 : 0) }
    return ((nl <= 3 && d.count > 4096) || (nl > 0 && d.count / max(1, nl + 1) > 1000)) && d.count <= 4 << 20
}

func prettyJSON(_ d: Data) -> String {
    var out = [UInt8](); out.reserveCapacity(d.count * 2)
    var indent = 0, inStr = false, esc = false
    func nl() { out.append(10); for _ in 0..<(indent * 2) { out.append(32) } }
    let b = [UInt8](d)
    var i = 0
    while i < b.count {
        let c = b[i]
        if inStr {
            out.append(c)
            if esc { esc = false } else if c == 92 { esc = true } else if c == 34 { inStr = false }
        } else {
            switch c {
            case 34: inStr = true; out.append(c)
            case 123, 91:
                var j = i + 1; while j < b.count, b[j] == 32 || b[j] == 10 || b[j] == 13 || b[j] == 9 { j += 1 }
                if j < b.count, b[j] == (c == 123 ? 125 : 93) { out.append(c); out.append(b[j]); i = j }
                else { out.append(c); indent += 1; nl() }
            case 125, 93: indent = max(0, indent - 1); nl(); out.append(c)
            case 44: out.append(c); nl()
            case 58: out.append(58); out.append(32)
            case 32, 10, 13, 9: break
            default: out.append(c)
            }
        }
        i += 1
    }
    return String(decoding: out, as: UTF8.self)
}

/// JSON pointer of the value on a pretty-printed line (computed on demand).
func jsonPointer(_ pretty: String, line target: Int) -> String {
    struct F { var isArr: Bool; var name: String; var next: Int }
    var st: [F] = []
    func ptr(_ parts: [String]) -> String {
        "#/" + parts.map { $0.replacingOccurrences(of: "~", with: "~0").replacingOccurrences(of: "/", with: "~1") }.joined(separator: "/")
    }
    for (idx, l) in pretty.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
        let t = l.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("}") || t.hasPrefix("]") {
            let closing = st.popLast()
            if idx == target { return ptr(Array(st.map { $0.name }.dropFirst()) + (closing.map { [$0.name] } ?? [])) }
            continue
        }
        var key = ""
        if let top = st.last {
            if top.isArr { key = String(top.next); st[st.count - 1].next += 1 }
            else if t.hasPrefix("\""), let r = t.range(of: "\": ") ?? t.range(of: "\":") { key = String(t[t.index(after: t.startIndex)..<r.lowerBound]) }
        }
        let path = Array(st.map { $0.name }.dropFirst()) + (st.isEmpty ? [] : [key])
        if idx == target { return st.isEmpty ? "#" : ptr(path) }
        if t.hasSuffix("{") || t.hasSuffix("[") { st.append(F(isArr: t.hasSuffix("["), name: key, next: 0)) }
        if idx > target { break }
    }
    return "#"
}

// MARK: - file document

func buildFileDoc(_ p: Project, rel: String, openHunks: Set<Int> = []) -> CodeDoc {
    let d = CodeDoc(rel: rel); d.projectId = p.id
    d.openHunks = openHunks
    let b = DocBuilder()
    switch safeRead(root: p.top, rel: rel) {
    case .hidden(let why, _):
        d.tag = "隠し"; d.lang = .plain
        b.add(Substring("[隠し] \(d.title)"), file: 0, kind: LK.msg); b.add(Substring(why), file: 0, kind: LK.msg)
        b.finish(into: d); d.special = Array(repeating: false, count: d.lineCount); return d
    case .binary:
        b.add("バイナリ — 表示しません", file: 0, kind: LK.msg); d.lang = .plain; b.finish(into: d); d.special = Array(repeating: false, count: d.lineCount); return d
    case .missing(let why, _):
        b.add(Substring("\(rel) — \(why)"), file: 0, kind: LK.msg); d.lang = .plain; b.finish(into: d); d.special = Array(repeating: false, count: d.lineCount); return d
    case .text(let data, let truncated):
        var src = String(decoding: data, as: UTF8.self)
        d.generated = p.isGenerated(rel)
        d.tag = d.generated ? "生成" : "手書き"
        var banners: [String] = []
        if truncated { banners.append("8 MB を超えるので先頭 8 MB だけ") }
        if d.lang == .json {
            let nlCount = data.reduce(0) { $0 + ($1 == 10 ? 1 : 0) }
            if (nlCount <= 3 && data.count > 4096) || (nlCount > 0 && data.count / max(1, nlCount + 1) > 1000), data.count <= 4 << 20 {
                src = prettyJSON(data); d.pretty = true
                banners.append("整形して表示（元は \(nlCount + 1) 行 \(data.count / 1024) KB）・行番号は整形後")
            }
        }
        if d.generated {
            var source: String?
            for l in src.prefix(1200).split(separator: "\n").prefix(8) {
                if let r = l.range(of: "Source:") { source = l[r.upperBound...].trimmingCharacters(in: .whitespaces) }
            }
            if let (app, s) = p.screen(for: rel) {
                let lay = app.layoutsDir + "/" + s + ".json"
                source = String(app.dir.isEmpty || !lay.hasPrefix(app.dir + "/") ? Substring(lay) : lay.dropFirst(app.dir.count + 1)).replacingOccurrences(of: "docs/screens/", with: "")
            } else if let s = source { source = "layouts/" + s }
            d.genSource = source
            banners.insert(KeyHints.generated(source ?? "?"), at: 0)
        }
        d.bannerText = banners.isEmpty ? nil : banners.joined(separator: "  ·  ")
        // prose files wrap at the pane width with a hanging indent (code never wraps)
        d.wrap = rel.hasSuffix(".md") || rel.hasSuffix(".texts.yaml")
        // git working-tree hunks of this file; Enter in the rail shows the old lines under the bar
        d.gitHunks = p.gitHunks(rel)
        for h in d.gitHunks {
            if h.newCount == 0 { d.marks[max(1, h.newStart)] = 3 } else { for k in h.newStart..<(h.newStart + h.newCount) { d.marks[k] = h.oldCount == 0 ? 1 : 2 } }
        }
        // the old lines go above the lines that replaced them (− before +, as in every diff); a pure deletion
        // sits under line newStart, i.e. above line newStart + 1
        var oldAt: [Int: [String]] = [:]       // file line -> old lines shown above it
        var oldHunk: [Int: Int] = [:]          // file line -> the hunk whose old lines precede it
        var newLines = Set<Int>()              // file lines of the open hunks (their display rows are kept for word marks)
        for (i, h) in d.gitHunks.enumerated() where openHunks.contains(i) && !h.old.isEmpty {
            let at = h.newCount == 0 ? h.newStart + 1 : h.newStart
            oldAt[at, default: []] += h.old
            oldHunk[at] = i
            for k in h.newStart..<(h.newStart + h.newCount) { newLines.insert(k) }
        }
        var dispOf: [Int: Int] = [:]
        var oldDisp: [Int: [Int]] = [:]
        var n = 0
        func addOld(_ at: Int) {
            guard let olds = oldAt[at] else { return }
            for o in olds { if let hi = oldHunk[at] { oldDisp[hi, default: []].append(b.count) }; b.add(Substring(o), file: 0, kind: LK.old) }
        }
        for line in src.split(separator: "\n", omittingEmptySubsequences: false) {
            n += 1
            addOld(n)
            if d.wrap { let h = hangCols(line); if h > 0 { d.hang[b.count] = h } }
            if newLines.contains(n) { dispOf[n] = b.count }
            b.add(line, file: n)
        }
        addOld(n + 1)       // lines deleted at the end of the file
        b.finish(into: d)
        computeSpecial(d)
        // changed words between the old lines shown inline and the lines that replaced them
        let tab = { (s: String) in s.replacingOccurrences(of: "\t", with: "    ") }
        for (i, rows) in oldDisp {
            let h = d.gitHunks[i]
            guard !h.new.isEmpty, rows.count == h.old.count else { continue }
            for pr in pairWords(h.old.map(tab), h.new.map(tab)) {
                let od = rows[pr.d]
                if !pr.rd.isEmpty { d.underlines[od] = pr.rd; d.lineColors[od, default: []] += pr.rd.map { ($0, Pal.fg) } }
                if let nd = dispOf[h.newStart + pr.a], !pr.ra.isEmpty { d.underlines[nd] = pr.ra; d.lineColors[nd, default: []] += pr.ra.map { ($0, Pal.fg) } }
            }
        }
        return d
    }
}

func computeSpecial(_ d: CodeDoc) {
    let ns = d.text as NSString
    var sp = Array(repeating: false, count: d.lineCount)
    switch d.lang {
    case .swift, .kotlin, .ts:
        var inC = false
        let t = Array(d.text.utf16)
        var line = 0
        var i = 0
        var inStr = false
        while i < t.count {
            let c = t[i]
            if c == 10 { line += 1; if line < sp.count { sp[line] = inC }; inStr = false; i += 1; continue }
            if inC { if c == 42, i + 1 < t.count, t[i + 1] == 47 { inC = false; i += 2; continue } }
            else if inStr { if c == 92 { i += 2; continue }; if c == 34 { inStr = false } }
            else if c == 34 { inStr = true }
            else if c == 47, i + 1 < t.count {
                if t[i + 1] == 47 { while i < t.count, t[i] != 10 { i += 1 }; continue }
                if t[i + 1] == 42 { inC = true; i += 2; continue }
            }
            i += 1
        }
    case .yaml:
        var blockIndent = -1
        for i in 0..<d.lineCount {
            let s = ns.substring(with: d.lineRange(i))
            let ind = s.prefix(while: { $0 == " " }).count
            let trimmed = s.trimmingCharacters(in: .whitespaces)
            if blockIndent >= 0 {
                if trimmed.isEmpty || ind > blockIndent { sp[i] = true; continue }
                blockIndent = -1
            }
            if trimmed.hasSuffix(": |-") || trimmed.hasSuffix(": |") || trimmed.hasSuffix(": >") || trimmed.hasSuffix(": >-") { blockIndent = ind }
        }
    default: break
    }
    d.special = sp
}

// MARK: - diffs

let yamlKeyLine = try! NSRegularExpression(pattern: "^\\s*(?:-\\s+)?[A-Za-z_][\\w.-]*\\s*:(\\s|$)")

/// diff lines of prose YAML: colour only Markdown accents unless the line is a key
func diffSpecial(_ d: CodeDoc) {
    var sp = Array(repeating: false, count: d.lineCount)
    if d.lang == .yaml || d.lang == .markdown {
        let ns = d.text as NSString
        for i in 0..<d.lineCount where d.kind[i] == LK.add || d.kind[i] == LK.del || d.kind[i] == LK.ctx {
            let r = d.lineRange(i)
            guard r.length > 2 else { continue }
            let s = ns.substring(with: NSRange(location: r.location + 2, length: r.length - 2))
            sp[i] = d.lang == .markdown || yamlKeyLine.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) == nil
        }
    }
    d.special = sp
}

/// changed middle of two lines (UTF-16 ranges in a and b), only when the pair is at least half alike
func wordDiff(_ a: String, _ b: String) -> (NSRange, NSRange)? {
    let x = Array(a.utf16), y = Array(b.utf16)
    var p = 0; while p < x.count, p < y.count, x[p] == y[p] { p += 1 }
    var s = 0; while s < x.count - p, s < y.count - p, x[x.count - 1 - s] == y[y.count - 1 - s] { s += 1 }
    if p == x.count && p == y.count { return nil }
    let alike = Double(p + s) / Double(max(1, max(x.count, y.count)))
    if alike < 0.5 { return nil }       // completely different lines: plain −/+ tells more than a full underline
    // widen to word edges for latin text
    func isWord(_ c: UInt16) -> Bool { (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 }
    while p > 0, p < x.count, isWord(x[p - 1]), isWord(x[p]) { p -= 1 }
    return (NSRange(location: p, length: max(0, x.count - p - s)), NSRange(location: p, length: max(0, y.count - p - s)))
}

func patchSides(_ h: AIHunk) -> ([String], [String]) {
    var o: [String] = [], n: [String] = []
    for l in h.lines {
        guard let f = l.first else { o.append(""); n.append(""); continue }
        switch f {
        case " ": let s = String(l.dropFirst()); o.append(s); n.append(s)
        case "-": o.append(String(l.dropFirst()))
        case "+": n.append(String(l.dropFirst()))
        case "\\": break
        default: o.append(l); n.append(l)
        }
    }
    return (o, n)
}

/// the file before the day's first AI edit: the file now, with every transcript patch applied backwards (newest first).
/// nil when a patch no longer matches (the file changed in the same place later).
func reconstructBefore(after: [String], edits: [AIEdit]) -> [String]? {
    var cur = after
    for e in edits.sorted(by: { $0.time > $1.time }) {
        if e.created && e.hunks.isEmpty { cur = []; continue }
        for h in e.hunks.sorted(by: { $0.newStart > $1.newStart }) {
            let (o, n) = patchSides(h)
            let want = max(0, h.newStart - 1)
            func ok(_ i: Int) -> Bool {
                guard i >= 0, i + n.count <= cur.count else { return false }
                for k in 0..<n.count where cur[i + k] != n[k] { return false }
                return true
            }
            var at: Int?
            for dd in 0...400 { if ok(want + dd) { at = want + dd; break }; if dd > 0, ok(want - dd) { at = want - dd; break } }
            guard let a = at else { return nil }
            cur.replaceSubrange(a..<(a + n.count), with: o)
        }
    }
    return cur
}

enum DOp { case eq(Int, Int), del(Int), add(Int)
    var isEq: Bool { if case .eq = self { return true }; return false }
}

/// line diff: common head and tail trimmed, LCS over the middle (capped at 4 M cells)
func lineDiff(_ a: [String], _ b: [String]) -> [DOp]? {
    var p = 0; while p < a.count, p < b.count, a[p] == b[p] { p += 1 }
    var s = 0; while s < a.count - p, s < b.count - p, a[a.count - 1 - s] == b[b.count - 1 - s] { s += 1 }
    let A = Array(a[p..<(a.count - s)]), B = Array(b[p..<(b.count - s)])
    let n = A.count, m = B.count
    if n * m > 4_000_000 { return nil }
    let W = m + 1
    var L = [UInt16](repeating: 0, count: (n + 1) * W)
    if n > 0 && m > 0 {
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                L[i * W + j] = A[i] == B[j] ? L[(i + 1) * W + j + 1] + 1 : max(L[(i + 1) * W + j], L[i * W + j + 1])
            }
        }
    }
    var ops: [DOp] = (0..<p).map { .eq($0, $0) }
    var i = 0, j = 0
    while i < n || j < m {
        if i < n && j < m && A[i] == B[j] { ops.append(.eq(p + i, p + j)); i += 1; j += 1 }
        else if i < n && (j == m || L[(i + 1) * W + j] >= L[i * W + j + 1]) { ops.append(.del(p + i)); i += 1 }
        else { ops.append(.add(p + j)); j += 1 }
    }
    for k in 0..<s { ops.append(.eq(a.count - s + k, b.count - s + k)) }
    return ops
}

func splitLines(_ s: String) -> [String] {
    var ls = s.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    if ls.last == "" { ls.removeLast() }
    return ls
}

func seenRule(_ s: Date) -> String { "── 前回見た所 \(fmt(s, "MM-dd HH:mm")) ──   新 = これより後の変更" }

/// one changed line of a diff: its text, the file line (+ only), its note ("08:55 aa59"), whether it is newer than
/// 前回見た所, and the AI edit that wrote it (-1: none or unknown)
struct DLine { let text: String; var file = 0; var note: String? = nil; var isNew = false; var edit = -1 }

/// adds a −/+ run; each deleted line is paired with its most similar added line (≥ 45 % alike) and the changed words
/// of a pair get a background, with the text kept in fg
func addPairs(_ b: DocBuilder, _ d: CodeDoc, dels: [DLine], adds: [DLine]) {
    let tab = { (s: String) in s.replacingOccurrences(of: "\t", with: "    ") }
    var dm: [Int: [NSRange]] = [:], am: [Int: [NSRange]] = [:]
    for p in pairWords(dels.map { tab($0.text) }, adds.map { tab($0.text) }) { dm[p.d] = p.rd; am[p.a] = p.ra }
    func mark(_ li: Int, _ rs: [NSRange]?) {
        guard let rs, !rs.isEmpty else { return }
        let shifted = rs.map { NSRange(location: $0.location + 2, length: $0.length) }
        d.underlines[li] = shifted
        d.lineColors[li, default: []] += shifted.map { ($0, Pal.fg) }
    }
    func note(_ li: Int, _ x: DLine) {
        guard let n = x.note else { return }
        d.annot[li] = n; d.aiDisplay.insert(li)
        if x.isNew { d.annotNew.insert(li) }
        if x.edit >= 0 { d.annotEdit[li] = x.edit }
    }
    for (k, x) in dels.enumerated() {
        let li = b.count
        d.hang[li] = 2 + hangCols(x.text)
        b.add(Substring("− " + x.text), file: 0, kind: LK.del)
        note(li, x)
        mark(li, dm[k])
    }
    for (k, x) in adds.enumerated() {
        let li = b.count
        d.hang[li] = 2 + hangCols(x.text)
        b.add(Substring("+ " + x.text), file: x.file, kind: LK.add)
        note(li, x)
        mark(li, am[k])
    }
}

/// "1–3" for edits 0, 1, 2; "1, 3" otherwise (1-based, as the rail and the notes number them)
func editNumbers(_ ix: [Int]) -> String {
    let s = Array(Set(ix.filter { $0 >= 0 })).sorted()
    guard let f = s.first, let l = s.last else { return "" }
    if s.count == 1 { return "\(f + 1)" }
    if l - f + 1 == s.count { return "\(f + 1)–\(l + 1)" }
    return s.map { String($0 + 1) }.joined(separator: ", ")
}

/// the first changed line of an edit (its first hunk's first + or − line, numbered in the file after that edit,
/// as the gutter shows it) and the key or declaration that line sits under
func editSpot(_ lang: Lang, _ e: AIEdit, lineAt: (Int) -> String?) -> (Int, String) {
    guard let h = e.hunks.first else { return (1, "") }
    let ls = h.lines.filter { !$0.hasPrefix("\\") }
    guard let c = ls.firstIndex(where: { $0.hasPrefix("+") || $0.hasPrefix("-") }) else { return (h.newStart, "") }
    let key = hunkKey(lang, first: String(ls[c].dropFirst())) { k in
        if k <= c { return String(ls[c - k].dropFirst()) }
        let i = h.newStart - 1 - (k - c)
        return i >= 0 ? lineAt(i) : nil
    }
    return (h.newStart + c, key)
}
func editSpot(_ lang: Lang, _ e: AIEdit, cur: [String]) -> (Int, String) {
    editSpot(lang, e) { $0 < cur.count ? cur[$0] : nil }
}

/// the AI edits' spots in a file view (first changed line, key), computed once per document; the lines above an
/// edit are read straight from the document through a file-line index, nothing else is copied
func fileEditSpots(_ d: CodeDoc, _ es: [AIEdit]) -> [(Int, String)] {
    if let c = d.fileSpots, c.count == es.count { return c }
    var disp = [Int32](repeating: -1, count: d.lastFileLine + 1)
    for i in 0..<d.lineCount where d.fileLine[i] > 0 && d.kind[i] == LK.code { let f = Int(d.fileLine[i]); if f < disp.count, disp[f] < 0 { disp[f] = Int32(i) } }
    let ns = d.text as NSString
    let r = es.map { e in editSpot(d.lang, e) { i in i + 1 < disp.count && disp[i + 1] >= 0 ? ns.substring(with: d.lineRange(Int(disp[i + 1]))) : nil } }
    d.fileSpots = r
    return r
}

/// "@@ 行 79–98   +14 −0  ·  08:51–08:55 aa59 新  ·  guideVideo": 新 in blue, the enclosing key in the decl colour
func hunkHeader(_ b: DocBuilder, _ d: CodeDoc, _ text: String, isNew: Bool, key: String, title: String, edits: [Int] = []) {
    d.hunkLines.append(b.count); d.hunkTitles.append(title); d.hunkKeys.append(key); d.hunkEdits.append(edits)
    let li = b.count
    var t = text
    if isNew { t += " 新" }
    let newAt = t.utf16.count - 1
    var keyR: NSRange?
    if !key.isEmpty { t += "  ·  "; keyR = NSRange(location: t.utf16.count, length: key.utf16.count); t += key }
    let start = b.offset
    b.add(Substring(t), file: 0, kind: LK.hunk)
    if isNew {
        d.bold.append(NSRange(location: start + newAt, length: 1))
        d.lineColors[li, default: []].append((NSRange(location: newAt, length: 1), Pal.mMod))
    }
    if let r = keyR {
        d.lineColors[li, default: []].append((r, Pal.decl))
        d.bold.append(NSRange(location: start + r.location, length: r.length))
    }
}

/// "<session> › <agent task>": the names of the session and agent behind the edits, and the short agent ids the
/// notes and hunk headers use ("aa59"), so the hex on every changed line has its partner on screen
/// vizName: viz's name of a session, when the transcript has none (as the change list: its title, then viz's; later-c)
func whoLine(_ p: Project, _ es: [AIEdit], vizName: (String) -> String? = { _ in nil }) -> (String, String) {
    guard let last = es.last else { return ("", "") }
    var sessions: [String] = [], agents: [String] = []
    for e in es { if !sessions.contains(e.session) { sessions.append(e.session) }; if !agents.contains(e.agent) { agents.append(e.agent) } }
    func cut(_ s: String, _ n: Int) -> String { s.count > n ? String(s.prefix(n - 1)) + "…" : s }
    var s = cut(p.ai?.sessionTitles[last.session] ?? vizName(last.session).flatMap { $0.isEmpty ? nil : $0 } ?? "セッション", 28)
    if sessions.count > 1 { s += " ほか \(sessions.count - 1)" }
    var a = cut(last.agent == "main" ? "本体（セッション自身）" : (p.ai?.agentTitles[last.agent] ?? "エージェント"), 44)
    if agents.count > 1 { a += " ほか \(agents.count - 1)" }
    let ids = agents.reversed().prefix(2).map(shortId).joined(separator: ", ") + (agents.count > 2 ? ", …" : "")
    return ("\(s) › \(a)", " (\(ids))")
}

/// the explanation line of a diff: the who part in fg, the agent ids and the rest dim
func addWhoLine(_ b: DocBuilder, _ d: CodeDoc, who: (String, String), rest: String) {
    let li = b.count
    b.add(Substring(who.0 + who.1 + rest), file: 0, kind: LK.msg)
    d.lineColors[li, default: []].append((NSRange(location: 0, length: who.0.utf16.count), Pal.fg))
}

/// the current file's lines (for the key a hunk sits under), only for files up to 1 MB
func currentLines(_ p: Project, _ rel: String) -> [String] {
    guard case .text(let data, false) = safeRead(root: p.top, rel: rel), data.count <= 1 << 20 else { return [] }
    return splitLines(String(decoding: data, as: UTF8.self))
}

/// One net diff per file: from before the day's first AI edit to after its last; each changed line carries the time and agent.
/// Falls back to the time-ordered steps when the file changed in the same place afterwards.
func buildNetDiffDoc(_ p: Project, rel: String, edits: [AIEdit], seen: Date?, vizName: @escaping (String) -> String? = { _ in nil }) -> CodeDoc {
    // no AI edit to sum up: the file's git diff (the force unwraps of the first and last edit below need one)
    guard !edits.isEmpty else { return buildGitDiffDoc(p, rel: rel) }
    let es = edits.sorted { $0.time < $1.time }
    guard es.allSatisfy({ $0.place == .project }), case .text(let data, false) = safeRead(root: p.top, rel: rel), data.count <= 1 << 20 else {
        let d = buildStepsDoc(p, rel: rel, edits: es, seen: seen, note: es.allSatisfy({ $0.place == .project }) ? nil : "コピー・worktree の編集なので、まとめずに時系列で出します", vizName: vizName)
        d.netFallback = true; return d
    }
    let after = splitLines(String(decoding: data, as: UTF8.self))
    guard let before = reconstructBefore(after: after, edits: es), let ops = lineDiff(before, after) else {
        let d = buildStepsDoc(p, rel: rel, edits: es, seen: seen, note: "その後ファイルが同じ所で変わったので、まとめずに時系列で出します", vizName: vizName)
        d.netFallback = true; return d
    }
    let d = CodeDoc(rel: rel); d.projectId = p.id
    d.diffKind = .net; d.wrap = true; d.edits = es
    d.tag = p.isGenerated(rel) ? "生成" : "手書き"
    // who wrote each line: '+' text -> the latest edit that added it, '−' text -> the earliest edit that removed it
    // (edits are numbered in time order, 0-based here, "1 / 2 / 3" on screen)
    var addOwner: [String: Int] = [:], delOwner: [String: Int] = [:]
    for (i, e) in es.enumerated() { for h in e.hunks { for l in h.lines { if l.hasPrefix("+") { addOwner[String(l.dropFirst())] = i } } } }
    for (i, e) in es.enumerated().reversed() { for h in e.hunks { for l in h.lines { if l.hasPrefix("-") { delOwner[String(l.dropFirst())] = i } } } }
    func dl(_ text: String, file: Int = 0, _ i: Int?) -> DLine {
        guard let i else { return DLine(text: text, file: file, note: "AI") }
        let e = es[i]
        return DLine(text: text, file: file, note: "\(fmt(e.time, "HH:mm")) \(shortId(e.agent))", isNew: seen.map { e.time >= $0 } ?? false, edit: i)
    }
    for e in es { let (l, k) = editSpot(d.lang, e, cur: after); d.editLines.append(l); d.editKeys.append(k) }
    let b = DocBuilder()
    let sumP = es.reduce(0) { $0 + $1.plus }, sumM = es.reduce(0) { $0 + $1.minus }
    let netP = ops.filter { if case .add = $0 { return true }; return false }.count, netM = ops.filter { if case .del = $0 { return true }; return false }.count
    let t0 = fmt(es.first!.time, "HH:mm"), t1 = fmt(es.last!.time, "HH:mm")
    addWhoLine(b, d, who: whoLine(p, es, vizName: vizName), rest: "  ·  \(es.count) 回の編集 \(t0 == t1 ? t0 : t0 + "–" + t1) → まとめ +\(netP) −\(netM)（合計 +\(sumP) −\(sumM)）")
    if let s = seen { b.add(Substring(seenRule(s)), file: 0, kind: LK.rule) }
    // hunks with 3 context lines
    var ranges: [(Int, Int)] = []
    for (k, op) in ops.enumerated() where !op.isEq {
        let lo = max(0, k - 3), hi = min(ops.count, k + 4)
        if let last = ranges.last, lo <= last.1 { ranges[ranges.count - 1].1 = max(last.1, hi) } else { ranges.append((lo, hi)) }
    }
    // after-file position of each op (for the key a hunk sits under)
    var afterPos = [Int](repeating: 0, count: ops.count + 1)
    for (k, op) in ops.enumerated() { if case .del = op { afterPos[k + 1] = afterPos[k] } else { afterPos[k + 1] = afterPos[k] + 1 } }
    for (lo, hi) in ranges {
        var plus = 0, minus = 0
        var ownerIx: [Int] = []
        var firstNew = Int.max, lastNew = 0
        var firstChanged: Int?
        for k in lo..<hi {
            switch ops[k] {
            case .add(let j): plus += 1; if let e = addOwner[after[j]] { ownerIx.append(e) }; firstNew = min(firstNew, j + 1); lastNew = max(lastNew, j + 1); if firstChanged == nil { firstChanged = k }
            case .del(let i): minus += 1; if let e = delOwner[before[i]] { ownerIx.append(e) }; if firstChanged == nil { firstChanged = k }
            case .eq(_, let j): firstNew = min(firstNew, j + 1); lastNew = max(lastNew, j + 1)
            }
        }
        let owners = ownerIx.map { es[$0] }
        let isNew = seen.map { s in owners.contains { $0.time >= s } } ?? false
        let times = owners.map { $0.time }
        let who = owners.isEmpty ? "" : "  ·  編集 \(editNumbers(ownerIx))  \(fmt(times.min()!, "HH:mm"))\(times.min()! == times.max()! ? "" : "–" + fmt(times.max()!, "HH:mm")) \(Array(Set(owners.map { shortId($0.agent) })).sorted().joined(separator: ","))"
        var key = ""
        if let c = firstChanged {
            let first: String
            switch ops[c] { case .add(let j): first = after[j]; case .del(let i): first = before[i]; case .eq(_, let j): first = after[j] }
            let pos = afterPos[c]
            key = hunkKey(d.lang, first: first) { k in pos - k >= 0 ? after[pos - k] : nil }
        }
        let title = "行 \(firstNew)–\(lastNew)  +\(plus) −\(minus)" + (key.isEmpty ? "" : "  \(key)")
        hunkHeader(b, d, "@@ 行 \(firstNew)–\(lastNew)   +\(plus) −\(minus)\(who)", isNew: isNew, key: key, title: title, edits: Array(Set(ownerIx)).sorted())
        var k = lo
        while k < hi {
            if case .eq(_, let j) = ops[k] {
                let li = b.count
                d.hang[li] = 2 + hangCols(after[j])
                b.add(Substring("  " + after[j]), file: j + 1, kind: LK.ctx); k += 1; continue
            }
            var dels: [DLine] = [], adds: [DLine] = []
            while k < hi, case .del(let i) = ops[k] { dels.append(dl(before[i], delOwner[before[i]])); k += 1 }
            while k < hi, case .add(let j) = ops[k] { adds.append(dl(after[j], file: j + 1, addOwner[after[j]])); k += 1 }
            addPairs(b, d, dels: dels, adds: adds)
        }
    }
    if ranges.isEmpty { b.add("この日の AI の編集は、差し引きで変化なし", file: 0, kind: LK.msg) }
    b.finish(into: d)
    diffSpecial(d)
    return d
}

/// The day's transcript hunks in time order (the spec's form), or one of them (`only`).
func buildStepsDoc(_ p: Project, rel: String, edits: [AIEdit], seen: Date?, note: String? = nil, only: Int? = nil,
                   vizName: @escaping (String) -> String? = { _ in nil }) -> CodeDoc {
    let d = CodeDoc(rel: rel); d.projectId = p.id
    d.diffKind = only == nil ? .steps : .step
    d.wrap = true
    d.stepIndex = only
    let all = edits.sorted { $0.time < $1.time }
    d.edits = all
    d.tag = p.isGenerated(rel) ? "生成" : "手書き"
    let b = DocBuilder()
    if let note { b.add(Substring(note), file: 0, kind: LK.msg) }
    if let f = all.first, let l = all.last {
        let t0 = fmt(f.time, "HH:mm"), t1 = fmt(l.time, "HH:mm")
        addWhoLine(b, d, who: whoLine(p, all, vizName: vizName), rest: "  ·  \(all.count) 回の編集 \(t0 == t1 ? t0 : t0 + "–" + t1) → 時系列")
    }
    if let o = only, o < all.count { b.add(Substring("AI の編集 \(o + 1) / \(all.count) 回目だけ（右の列の「まとめ」で全体へ）"), file: 0, kind: LK.msg) }
    // (index, edit): the edits shown, numbered in time order over the whole day ("編集 2")
    let es: [(Int, AIEdit)] = only.map { o in o < all.count ? [(o, all[o])] : [] } ?? Array(all.enumerated())
    let cur = d.lang == .plain ? [] : currentLines(p, rel)
    for e in all { let (l, k) = editSpot(d.lang, e, cur: cur); d.editLines.append(l); d.editKeys.append(k) }
    var ruleDone = false
    for (ei, e) in es {
        if let s = seen, !ruleDone, e.time >= s { b.add(Substring(seenRule(s)), file: 0, kind: LK.rule); ruleDone = true }
        let isNew = seen.map { e.time >= $0 } ?? false
        let n = "\(fmt(e.time, "HH:mm")) \(shortId(e.agent))"
        if e.created && e.hunks.isEmpty {
            hunkHeader(b, d, "@@ 新規ファイル +\(e.createdLines)  ·  編集 \(ei + 1)  \(n)", isNew: isNew, key: "", title: "\(n) 新規", edits: [ei])
            continue
        }
        for h in e.hunks {
            let plus = h.lines.filter { $0.hasPrefix("+") }.count, minus = h.lines.filter { $0.hasPrefix("-") }.count
            let ls = h.lines.filter { !$0.hasPrefix("\\") }
            var key = ""
            if let c = ls.firstIndex(where: { $0.hasPrefix("+") || $0.hasPrefix("-") }) {
                key = hunkKey(d.lang, first: String(ls[c].dropFirst())) { k in
                    if k <= c { return String(ls[c - k].dropFirst()) }
                    let i = h.newStart - 1 - (k - c)
                    return i >= 0 && i < cur.count ? cur[i] : nil
                }
            }
            hunkHeader(b, d, "@@ 行 \(h.newStart)   +\(plus) −\(minus)  ·  編集 \(ei + 1)  \(n)", isNew: isNew, key: key, title: "\(ei + 1)  \(n) +\(plus) −\(minus) 行 \(h.newStart)" + (key.isEmpty ? "" : "  \(key)"), edits: [ei])
            var nl = h.newStart
            var i = 0
            while i < ls.count {
                var j = i; while j < ls.count, ls[j].hasPrefix("-") { j += 1 }
                var k = j; while k < ls.count, ls[k].hasPrefix("+") { k += 1 }
                if j > i || k > j {
                    let dels = ls[i..<j].map { DLine(text: String($0.dropFirst()), note: n, isNew: isNew, edit: ei) }
                    var adds: [DLine] = []
                    for l in ls[j..<k] { adds.append(DLine(text: String(l.dropFirst()), file: nl, note: n, isNew: isNew, edit: ei)); nl += 1 }
                    addPairs(b, d, dels: dels, adds: adds)
                    i = k
                } else {
                    let c = String(ls[i].dropFirst())
                    d.hang[b.count] = 2 + hangCols(c)
                    b.add(Substring("  " + c), file: nl, kind: LK.ctx); nl += 1; i += 1
                }
            }
        }
    }
    if let s = seen, !ruleDone, only == nil { b.add(Substring(seenRule(s)), file: 0, kind: LK.rule) }
    b.finish(into: d)
    diffSpecial(d)
    return d
}

/// head: the first line (later-c C4: the follow's names the session; else the working tree's own, no session)
func buildGitDiffDoc(_ p: Project, rel: String, head: String? = nil) -> CodeDoc {
    let d = CodeDoc(rel: rel); d.projectId = p.id
    d.diffKind = .git; d.wrap = true
    let (dir, r) = p.repoFor(rel)
    let out = String(decoding: git(["diff", "-U3", "HEAD", "--", r], in: dir), as: UTF8.self)
    let b = DocBuilder()
    b.add(Substring(head ?? "作業ツリー（git、セッションなし）— シェルでの編集もここに出ます"), file: 0, kind: LK.msg)
    // the file is read only when there is a hunk to name and the language has keys (as before V3)
    appendUnifiedDiff(out, b, d, current: { d.lang == .plain ? [] : currentLines(p, rel) })
    if d.hunkLines.isEmpty { b.add("差分はありません", file: 0, kind: LK.msg) }
    b.finish(into: d)
    diffSpecial(d)
    return d
}

/// The hunks of a unified diff (`git diff` output) into a diff document (cut out of buildGitDiffDoc; 04 8.5.3).
func appendUnifiedDiff(_ out: String, _ b: DocBuilder, _ d: CodeDoc, current: () -> [String]) {
    let re = try! NSRegularExpression(pattern: "^@@ -\\d+(?:,\\d+)? \\+(\\d+)")
    // hunks first, so each header can name the key it sits under
    var hunks: [(Int, [Substring])] = []
    for l in out.split(separator: "\n", omittingEmptySubsequences: false) {
        if l.hasPrefix("diff ") || l.hasPrefix("index ") || l.hasPrefix("--- ") || l.hasPrefix("+++ ") { continue }
        if l.hasPrefix("@@") {
            let s = String(l)
            let nl = re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)).flatMap { Int((s as NSString).substring(with: $0.range(at: 1))) } ?? 0
            hunks.append((nl, []))
        } else if !hunks.isEmpty, l.hasPrefix("+") || l.hasPrefix("-") || l.hasPrefix(" ") { hunks[hunks.count - 1].1.append(l) }
    }
    let cur = hunks.isEmpty || d.lang == .plain ? [] : current()
    for (start, ls) in hunks {
        var key = ""
        if let c = ls.firstIndex(where: { $0.hasPrefix("+") || $0.hasPrefix("-") }) {
            key = hunkKey(d.lang, first: String(ls[c].dropFirst())) { k in
                if k <= c { return String(ls[c - k].dropFirst()) }
                let i = start - 1 - (k - c)
                return i >= 0 && i < cur.count ? cur[i] : nil
            }
        }
        hunkHeader(b, d, "@@ 行 \(start)", isNew: false, key: key, title: "行 \(start)" + (key.isEmpty ? "" : "  \(key)"))
        var nl = start
        var dels: [DLine] = [], adds: [DLine] = []
        func flush() { if !dels.isEmpty || !adds.isEmpty { addPairs(b, d, dels: dels, adds: adds); dels = []; adds = [] } }
        for l in ls {
            if l.hasPrefix("+") { adds.append(DLine(text: String(l.dropFirst()), file: nl)); nl += 1 }
            else if l.hasPrefix("-") { if !adds.isEmpty { flush() }; dels.append(DLine(text: String(l.dropFirst()))) }
            else { flush(); d.hang[b.count] = 2 + hangCols(l.dropFirst()); b.add(Substring("  " + l.dropFirst()), file: nl, kind: LK.ctx); nl += 1 }
        }
        flush()
    }
}

/// 04 8.5.3: a file as the change's after tree has it, against the change's before.
func buildChangeFileDoc(_ p: Project, _ r: VReview, _ rel: String) -> CodeDoc {
    let d = CodeDoc(rel: rel); d.projectId = p.id
    d.diffKind = .change; d.wrap = true
    d.changeId = r.change.id
    let ch = r.change
    d.changeDir = vEditDir(ch, top: p.top)
    let b = DocBuilder()
    if isSecretPath(rel) {
        b.add(Substring(VReviewText.hiddenName((rel as NSString).lastPathComponent)), file: 0, kind: LK.msg)
        b.add(Substring(VReviewText.hiddenWhy), file: 0, kind: LK.msg)
        b.finish(into: d); diffSpecial(d); return d
    }
    switch ch.kind {
    case .branch: b.add(Substring(VReviewText.cfBranch(ch.branch ?? "", String(ch.tip.prefix(7)), ch.base?.name ?? "", String(ch.before.prefix(7)))), file: 0, kind: LK.msg)
    case .unpushed: b.add(Substring(VReviewText.cfUnpushed(ch.branch ?? "", String(ch.tip.prefix(7)), ch.base?.name ?? "", String(ch.before.prefix(7)))), file: 0, kind: LK.msg)
    case .uncommitted: b.add(Substring(VReviewText.cfUncommitted(ch.checkout?.shownKey ?? ".", String(ch.before.prefix(7)))), file: 0, kind: LK.msg)
    }
    let after = r.after.read(rel, limit: 8 << 20)
    func context(_ data: Data) {
        var n = 1
        for l in String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false) { b.add(Substring("  " + l), file: n, kind: LK.ctx); n += 1 }
    }
    if rel.hasSuffix(".spec.json"), let a = after, showsPretty(a) {
        b.add(Substring(VReviewText.cfPretty), file: 0, kind: LK.msg)
        context(Data(prettyJSON(a).utf8))
        b.finish(into: d); diffSpecial(d); return d
    }
    let lead = ch.repo.isEmpty ? "" : ch.repo + "/"
    let path = rel.hasPrefix(lead) ? String(rel.dropFirst(lead.count)) : rel
    let fixed = ["--no-ext-diff", "--no-textconv", "--no-color", "--src-prefix=a/", "--dst-prefix=b/"]        // G21: the form is fixed (3.2)
    let args = ch.kind == .uncommitted ? ["diff", "--no-renames"] + fixed + ["-U1000000", ch.before, "--", path] : ["diff", "--no-renames"] + fixed + ["-U1000000", ch.before, ch.tip, "--", path]
    let g = gitRead(args, in: ch.dir, maxBytes: 16 << 20, timeout: 10)
    if g.status == -3 { b.add(Substring(VReviewText.cfTooBig), file: 0, kind: LK.msg); b.finish(into: d); diffSpecial(d); return d }
    let out = g.text
    if out.split(separator: "\n").contains(where: { $0.hasPrefix("Binary files ") }) { b.add("バイナリ — 表示しません", file: 0, kind: LK.msg); b.finish(into: d); diffSpecial(d); return d }
    if out.isEmpty {
        guard let a = after else { b.add(Substring(VReviewText.cfNoFile(rel)), file: 0, kind: LK.msg); b.finish(into: d); diffSpecial(d); return d }
        b.add(Substring(VReviewText.cfUnchanged), file: 0, kind: LK.msg)
        context(a)
    } else {
        let cur = after.map { String(decoding: $0, as: UTF8.self).components(separatedBy: "\n") } ?? []
        appendUnifiedDiff(out, b, d, current: { d.lang == .plain ? [] : cur })
    }
    b.finish(into: d)
    diffSpecial(d)
    return d
}

func messageDoc(_ title: String, _ lines: [String]) -> CodeDoc {
    let d = CodeDoc(rel: title); d.lang = .plain; d.tag = ""; d.noPath = true
    let b = DocBuilder()
    for l in lines { b.add(Substring(l), file: 0, kind: LK.msg) }
    b.finish(into: d); d.special = Array(repeating: false, count: d.lineCount)
    return d
}

// MARK: - declarations outline (rail, for files that belong to no screen)

struct Decl { let line: Int; let label: String; let depth: Int }

enum Outline {
    static let cDecl = try! NSRegularExpression(pattern: "^(\\s*)(?:(?:@[\\w.]+(?:\\([^)]*\\))?|[a-z]+)\\s+)*?(class|struct|enum|protocol|extension|interface|object|func|fun|function|actor|typealias|init)\\b[\\s(<]*([A-Za-z_][\\w.]*)?")
    static let py = try! NSRegularExpression(pattern: "^(\\s*)(?:async\\s+)?(def|class)\\s+(\\w+)")
    static let md = try! NSRegularExpression(pattern: "^(#{1,4})\\s+(.+)")
    static let yaml = try! NSRegularExpression(pattern: "^( {0,2})([A-Za-z_\"'][^:#]*?):(\\s|$)")

    static func of(_ d: CodeDoc, limit: Int = 300) -> [Decl] {
        let ns = d.text as NSString
        var out: [Decl] = []
        var unit = 0
        for i in 0..<d.lineCount where d.fileLine[i] > 0 && (d.kind[i] == LK.code) {
            if out.count >= limit { break }
            let s = ns.substring(with: d.lineRange(i))
            let r = NSRange(location: 0, length: (s as NSString).length)
            let fl = Int(d.fileLine[i])
            switch d.lang {
            case .swift, .kotlin, .ts:
                if i < d.special.count && d.special[i] { continue }
                guard s.contains("class") || s.contains("struct") || s.contains("enum") || s.contains("protocol") || s.contains("extension") || s.contains("interface") || s.contains("object") || s.contains("fun") || s.contains("actor") || s.contains("typealias") || s.contains("init"),
                      let m = cDecl.firstMatch(in: s, range: r) else { continue }
                let ind = m.range(at: 1).length
                let kw = (s as NSString).substring(with: m.range(at: 2))
                let name = m.range(at: 3).location == NSNotFound ? "" : (s as NSString).substring(with: m.range(at: 3))
                if kw == "init" && !s.trimmingCharacters(in: .whitespaces).hasPrefix("init") && !s.contains(" init(") { continue }
                out.append(Decl(line: fl, label: name.isEmpty ? kw : "\(kw) \(name)", depth: min(3, ind / 4)))
            case .python:
                guard let m = py.firstMatch(in: s, range: r) else { continue }
                out.append(Decl(line: fl, label: "\((s as NSString).substring(with: m.range(at: 2))) \((s as NSString).substring(with: m.range(at: 3)))", depth: min(3, m.range(at: 1).length / 4)))
            case .markdown:
                guard let m = md.firstMatch(in: s, range: r) else { continue }
                out.append(Decl(line: fl, label: (s as NSString).substring(with: m.range(at: 2)), depth: m.range(at: 1).length - 1))
            case .json:
                let lead = s.prefix(while: { $0 == " " }).count
                if unit == 0 && lead > 0 { unit = lead }
                guard lead == unit, unit > 0 else { continue }
                let t = s.dropFirst(lead)
                guard t.hasPrefix("\""), let q = t.dropFirst().firstIndex(of: "\""), t[t.index(after: q)...].hasPrefix(":") else { continue }
                out.append(Decl(line: fl, label: String(t[t.index(after: t.startIndex)..<q]), depth: 0))
            case .yaml:
                if i < d.special.count && d.special[i] { continue }
                guard let m = yaml.firstMatch(in: s, range: r) else { continue }
                out.append(Decl(line: fl, label: (s as NSString).substring(with: m.range(at: 2)), depth: m.range(at: 1).length / 2))
            case .plain: break
            }
        }
        return out
    }
}

// MARK: - lexer (visible range only)

enum Lexer {
    static let kwSwift = "func|let|var|class|struct|enum|protocol|extension|import|return|if|else|for|while|switch|case|default|guard|in|is|as|try|catch|throw|throws|rethrows|async|await|private|public|internal|fileprivate|open|override|static|final|lazy|weak|unowned|init|deinit|self|Self|super|true|false|nil|some|any|where|do|break|continue|typealias|mutating|nonmutating|inout|repeat|defer|associatedtype|subscript|operator|convenience|required|actor|nonisolated|isolated|package|consuming|borrowing"
    static let kwKotlin = "fun|val|var|class|interface|object|companion|data|sealed|enum|import|package|return|if|else|for|while|when|in|is|as|try|catch|throw|private|public|internal|protected|open|override|abstract|final|lateinit|init|this|super|true|false|null|where|do|break|continue|typealias|const|suspend|inline|reified|crossinline|noinline|vararg|by|get|set|annotation|inner|value|out|operator|infix|tailrec|external|expect|actual"
    static let kwTS = "function|const|let|var|class|interface|type|enum|import|export|from|default|return|if|else|for|while|switch|case|in|of|instanceof|typeof|new|delete|try|catch|finally|throw|async|await|yield|this|super|true|false|null|undefined|void|extends|implements|public|private|protected|readonly|static|abstract|as|keyof|declare|namespace|module|break|continue|do"
    static func cRe(_ kw: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern:
            "(//.*)|(/\\*.*?(?:\\*/|$))|(\"(?:[^\"\\\\]++|\\\\.)*+\"?)|('(?:[^'\\\\]++|\\\\.)*+'?)|(`[^`]*`?)|\\b(0[xX][0-9a-fA-F_]+|\\d[\\d_]*(?:\\.\\d+)?(?:[eE][+-]?\\d+)?[fFLuUdD]?)\\b|\\b(\(kw))\\b|(@[A-Za-z_][\\w.]*)|\\b([A-Z][A-Za-z0-9_]*)\\b")
    }
    static let swiftRe = cRe(kwSwift), kotlinRe = cRe(kwKotlin), tsRe = cRe(kwTS)
    static let declC = try! NSRegularExpression(pattern: "\\b(?:func|fun|class|struct|enum|protocol|interface|object|typealias|let|var|val|const|function|extension)\\s+([A-Za-z_][A-Za-z0-9_]*)")
    // strings may be unterminated (a line cut at 2,000 characters keeps its string colour)
    static let json = try! NSRegularExpression(pattern: "(\"(?:[^\"\\\\]++|\\\\.)*+\"?)(\\s*:)?|(-?\\b\\d+(?:\\.\\d+)?(?:[eE][+-]?\\d+)?\\b)|\\b(true|false|null)\\b")
    static let yamlKey = try! NSRegularExpression(pattern: "^(\\s*(?:-\\s+)?)([^\\s#:\"'][^#:]*?|\"[^\"]*\"|'[^']*')(:)(?=\\s|$)")
    static let yamlRest = try! NSRegularExpression(pattern: "((?:^|\\s)#.*)|(\"(?:[^\"\\\\]++|\\\\.)*+\"|'[^']*')|\\b(true|false|null|yes|no)\\b|(\\b\\d+(?:\\.\\d+)?\\b)|([|>]-?\\s*$)")
    static let py = try! NSRegularExpression(pattern:
        "(#.*)|(\"(?:[^\"\\\\]++|\\\\.)*+\"?|'(?:[^'\\\\]++|\\\\.)*+'?)|\\b(\\d[\\d_]*(?:\\.\\d+)?)\\b|\\b(def|class|import|from|return|if|elif|else|for|while|in|not|and|or|None|True|False|with|as|try|except|finally|raise|lambda|yield|pass|break|continue|self|async|await|global|nonlocal|is|del|assert)\\b|(@[\\w.]+)|\\b([A-Z]\\w*)\\b")
    static let declPy = try! NSRegularExpression(pattern: "\\b(?:def|class)\\s+(\\w+)")
    static let md = try! NSRegularExpression(pattern: "^(\\s*#{1,6}\\s.*)|(`[^`]*`)|(\\*\\*[^*]+\\*\\*)|([│|▸])")
    static let binding = try! NSRegularExpression(pattern: "@\\{!?([A-Za-z_]\\w*)\\}")

    /// returns (range in line, colour) spans; underline ranges for bindings
    static func spans(_ s: String, lang: Lang, special: Bool, kind: UInt8) -> ([(NSRange, NSColor)], [NSRange]) {
        var out: [(NSRange, NSColor)] = []
        var und: [NSRange] = []
        let ns = s as NSString
        let full = NSRange(location: 0, length: ns.length)
        switch kind {
        case LK.hunk:
            out.append((full, Pal.fg))
            if s.hasPrefix("@@") { out.append((NSRange(location: 0, length: 2), Pal.comment)) }
            return (out, [])
        case LK.rule: return ([(full, Pal.mMod)], [])
        case LK.msg: return ([(full, s.hasPrefix("[隠し]") ? Pal.hidden : Pal.comment)], [])
        default: break
        }
        var start = 0
        if kind == LK.add || kind == LK.del || kind == LK.ctx {
            out.append((NSRange(location: 0, length: min(1, ns.length)), kind == LK.add ? Pal.mAdd : (kind == LK.del ? Pal.mDel : Pal.comment)))
            start = min(2, ns.length)
        }
        let r = NSRange(location: start, length: ns.length - start)
        switch lang {
        case .swift, .kotlin, .ts:
            var from = r
            if special {
                let end = ns.range(of: "*/", range: r)
                let stop = end.location == NSNotFound ? ns.length : end.location + 2
                out.append((NSRange(location: start, length: stop - start), Pal.comment))
                from = NSRange(location: stop, length: ns.length - stop)
            }
            let cLike = lang == .swift ? swiftRe : (lang == .kotlin ? kotlinRe : tsRe)
            for m in cLike.matches(in: s, range: from) {
                let cols: [NSColor] = [Pal.comment, Pal.comment, Pal.string, Pal.string, Pal.string, Pal.number, Pal.keyword, Pal.keyword, Pal.type]
                for g in 1...9 where m.range(at: g).location != NSNotFound { out.append((m.range(at: g), cols[g - 1])); break }
            }
            let comments = out.filter { $0.1 === Pal.comment }.map { $0.0 }
            for m in declC.matches(in: s, range: from) where !comments.contains(where: { NSLocationInRange(m.range.location, $0) }) { out.append((m.range(at: 1), Pal.decl)) }
        case .json:
            for m in json.matches(in: s, range: r) {
                if m.range(at: 1).location != NSNotFound { out.append((m.range(at: 1), m.range(at: 2).location != NSNotFound ? Pal.decl : Pal.string)) }
                else if m.range(at: 3).location != NSNotFound { out.append((m.range(at: 3), Pal.number)) }
                else if m.range(at: 4).location != NSNotFound { out.append((m.range(at: 4), Pal.keyword)) }
            }
        case .yaml, .markdown:
            if special || lang == .markdown {
                // prose inside a block scalar (or Markdown): only Markdown accents
                for m in md.matches(in: s, range: r) {
                    if m.range(at: 1).location != NSNotFound { out.append((m.range(at: 1), Pal.decl)) }
                    else if m.range(at: 2).location != NSNotFound { out.append((m.range(at: 2), Pal.string)) }
                    else if m.range(at: 3).location != NSNotFound { out.append((m.range(at: 3), Pal.keyword)) }
                }
            } else {
                var after = r.location
                if let m = yamlKey.firstMatch(in: s, range: r) { out.append((m.range(at: 2), Pal.decl)); after = m.range.location + m.range.length }
                let rr = NSRange(location: after, length: ns.length - after)
                for m in yamlRest.matches(in: s, range: rr) {
                    let cols: [NSColor] = [Pal.comment, Pal.string, Pal.keyword, Pal.number, Pal.keyword]
                    for g in 1...5 where m.range(at: g).location != NSNotFound { out.append((m.range(at: g), cols[g - 1])); break }
                }
            }
        case .python:
            for m in py.matches(in: s, range: r) {
                let cols: [NSColor] = [Pal.comment, Pal.string, Pal.number, Pal.keyword, Pal.keyword, Pal.type]
                for g in 1...6 where m.range(at: g).location != NSNotFound { out.append((m.range(at: g), cols[g - 1])); break }
            }
            for m in declPy.matches(in: s, range: r) { out.append((m.range(at: 1), Pal.decl)) }
        case .plain: break
        }
        if s.contains("@{") {
            for m in binding.matches(in: s, range: r) { out.append((m.range, Pal.binding)); und.append(m.range) }
        }
        if s.hasSuffix(" 文字"), let rr = s.range(of: "  … +", options: .backwards) {
            let nr = NSRange(rr.lowerBound..., in: s); out.append((nr, Pal.comment))
        }
        return (out, und)
    }
}

// MARK: - text view (TUNED settings are mandatory)

/// the background a row is drawn on (the same rule as CodeTextView.drawBackground)
func rowBackground(_ doc: CodeDoc, _ line: Int, caretLine: Int) -> NSColor {
    let k = line < doc.kind.count ? doc.kind[line] : LK.code
    if line == caretLine && !doc.isDiff && k != LK.old { return Pal.bgCur }
    switch k {
    case LK.add: return Pal.bgAdd
    case LK.del, LK.old: return Pal.bgDel
    case LK.rule: return Pal.bgGen
    case LK.hunk: return Pal.band
    default: return Pal.bg
    }
}

/// right-hand note column of a diff ("2 08:55 aa59 新" per changed line: edit number, time, agent)
let annotW: CGFloat = 122

final class CodeTextView: NSTextView {
    weak var pane: CodePane?
    var doc: CodeDoc?
    var bindingUnderlines: [Int: [NSRange]] = [:]   // display line -> ranges in line
    var findRanges: [NSRange] = []

    static func make() -> CodeTextView {
        let tv = CodeTextView(usingTextLayoutManager: true)
        tv.isEditable = false
        tv.isSelectable = true
        tv.isRichText = false
        tv.importsGraphics = false
        tv.usesRuler = false
        tv.usesFontPanel = false
        tv.enabledTextCheckingTypes = 0
        tv.isAutomaticDataDetectionEnabled = false
        tv.isAutomaticLinkDetectionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.isGrammarCheckingEnabled = false
        tv.isAutomaticTextCompletionEnabled = false
        tv.allowsUndo = false
        if #available(macOS 15.0, *) { tv.writingToolsBehavior = .none }
        tv.drawsBackground = true
        tv.backgroundColor = Pal.bg
        tv.textColor = Pal.fg
        tv.font = Fonts.code
        tv.insertionPointColor = Pal.fg
        tv.selectedTextAttributes = [.backgroundColor: Pal.sel]
        tv.textContainerInset = NSSize(width: 8, height: 6)
        tv.isHorizontallyResizable = false    // width comes from the longest line (set per document)
        tv.isVerticallyResizable = true
        tv.autoresizingMask = []
        tv.maxSize = NSSize(width: 1e7, height: 1e8)
        tv.textContainer?.widthTracksTextView = false
        tv.textContainer?.size = NSSize(width: 1e7, height: 1e8)
        tv.textContainer?.lineFragmentPadding = 0
        return tv
    }

    var tlm: NSTextLayoutManager { textLayoutManager! }
    var tcs: NSTextContentStorage { tlm.textContentManager as! NSTextContentStorage }

    func textRange(_ r: NSRange) -> NSTextRange? {
        let st = tcs.documentRange.location
        guard let a = tcs.location(st, offsetBy: r.location), let b = tcs.location(a, offsetBy: r.length) else { return nil }
        return NSTextRange(location: a, end: b)
    }

    /// (display line, y in view coords, height, max x) for layout fragments intersecting rect
    func lineFrames(in rect: NSRect) -> [(Int, CGFloat, CGFloat, CGFloat)] {
        guard let doc else { return [] }
        var out: [(Int, CGFloat, CGFloat, CGFloat)] = []
        let origin = textContainerOrigin
        let y0 = rect.minY - origin.y
        let st = tcs.documentRange.location
        let startLoc = tlm.textLayoutFragment(for: CGPoint(x: 0, y: max(0, y0)))?.rangeInElement.location ?? st
        tlm.enumerateTextLayoutFragments(from: startLoc, options: [.ensuresLayout]) { f in
            let fr = f.layoutFragmentFrame
            if fr.minY + origin.y > rect.maxY { return false }
            let off = self.tcs.offset(from: st, to: f.rangeInElement.location)
            // the text's own width (not the fragment's), for the "runs past the edge" marks
            let w = f.textLineFragments.map { $0.typographicBounds.maxX }.max() ?? 0
            out.append((doc.lineIndex(forOffset: off), fr.minY + origin.y, fr.height, fr.minX + origin.x + w))
            return true
        }
        return out
    }

    var caretLine: Int {
        guard let doc else { return 0 }
        return doc.lineIndex(forOffset: selectedRange().location)
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let doc else { return }
        let cl = caretLine
        for (line, y, h, _) in lineFrames(in: rect) {
            let k = doc.kind[line]
            var c: NSColor?
            switch k {
            case LK.add: c = Pal.bgAdd
            case LK.del, LK.old: c = Pal.bgDel
            case LK.rule: c = Pal.bgGen
            case LK.hunk: c = Pal.band
            default: break
            }
            if line == cl && !doc.isDiff && k != LK.old { c = Pal.bgCur }
            if let c { c.setFill(); NSRect(x: rect.minX, y: y, width: rect.width, height: h).fill() }
            // changed words of a −/+ pair: a background behind the words (the text itself stays in fg)
            if let ws = doc.underlines[line], !ws.isEmpty {
                let col = (k == LK.del || k == LK.old) ? Pal.wordDel : Pal.wordAdd
                let ls = Int(doc.lineStarts[line]), len = doc.lineRange(line).length
                for r in ws where r.location + r.length <= len {
                    guard let tr = textRange(NSRange(location: ls + r.location, length: r.length)) else { continue }
                    tlm.enumerateTextSegments(in: tr, type: .standard, options: []) { _, seg, _, _ in
                        col.setFill()
                        NSRect(x: seg.minX + self.textContainerOrigin.x, y: seg.minY + self.textContainerOrigin.y + 1, width: seg.width, height: min(seg.height, Fonts.lineH) - 2).fill()
                        return true
                    }
                }
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let doc else { return }
        let frames = lineFrames(in: dirtyRect)
        let caret = selectedRange().location
        let cl = caretLine
        for (line, _, _, _) in frames {
            // underlines: bindings (can be jumped to)
            var rs: [(NSRange, NSColor)] = []
            if let b = bindingUnderlines[line] { rs += b.map { ($0, Pal.binding) } }
            let ls = Int(doc.lineStarts[line])
            for (r, col) in rs {
                guard let tr = textRange(NSRange(location: ls + r.location, length: r.length)) else { continue }
                tlm.enumerateTextSegments(in: tr, type: .standard, options: []) { _, seg, _, _ in
                    col.setFill()
                    NSRect(x: seg.minX + self.textContainerOrigin.x, y: seg.minY + self.textContainerOrigin.y + 16.5, width: seg.width, height: 1.5).fill()
                    return true
                }
            }
            // the binding under the caret gets a box as strong as its underline
            if line == cl, let bs = bindingUnderlines[line], let r = bs.first(where: { caret >= ls + $0.location && caret <= ls + $0.location + $0.length }),
               let tr = textRange(NSRange(location: ls + r.location, length: r.length)) {
                tlm.enumerateTextSegments(in: tr, type: .standard, options: []) { _, seg, _, _ in
                    let box = NSRect(x: seg.minX + self.textContainerOrigin.x - 2, y: seg.minY + self.textContainerOrigin.y + 1, width: seg.width + 4, height: Fonts.lineH - 2)
                    Pal.binding.withAlphaComponent(0.16).setFill(); NSBezierPath(roundedRect: box, xRadius: 3, yRadius: 3).fill()
                    Pal.binding.setStroke(); let p = NSBezierPath(roundedRect: box.insetBy(dx: 0.75, dy: 0.75), xRadius: 3, yRadius: 3); p.lineWidth = 1.5; p.stroke()
                    return false
                }
            }
        }
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if keymap.pointer(.pointerJump, event) { pane?.controller?.bindingJump() }
        pane?.caretMoved()
    }
}

// MARK: - gutter

/// line numbers + change bars; a plain view beside the scroll view (no NSRulerView: it overlaps the clip view on this OS)
final class Gutter: NSView {
    weak var code: CodeTextView?
    var digits = 4
    var ruleThickness: CGFloat = 40
    override var isFlipped: Bool { true }
    func update() {
        let n = code?.doc?.lastFileLine ?? 1
        digits = String(max(1, n)).count + 1
        ruleThickness = CGFloat(digits) * Fonts.charW + 16
        needsDisplay = true
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.saveGraphicsState()
        defer { NSGraphicsContext.current?.restoreGraphicsState() }
        NSBezierPath(rect: bounds).addClip()      // never draw over the tab strip or the crumb row
        Pal.bg.setFill(); bounds.fill()
        guard let tv = code, let doc = tv.doc else { return }
        let vis = tv.visibleRect
        let cl = tv.caretLine
        let numAttrs: [NSAttributedString.Key: Any] = [.font: Fonts.code, .foregroundColor: Pal.lineNo]
        let curAttrs: [NSAttributedString.Key: Any] = [.font: Fonts.codeBold, .foregroundColor: Pal.fg]
        let w = ruleThickness
        for (line, y, h, _) in tv.lineFrames(in: vis) {
            let yy = convert(NSPoint(x: 0, y: y), from: tv).y
            if yy + h < 0 || yy > bounds.height { continue }
            let k = doc.kind[line]
            let fl = Int(doc.fileLine[line])
            let top = yy + (Fonts.lineH - 16) / 2      // the first visual line of a (possibly wrapped) fragment
            if line == cl && !doc.isDiff && k != LK.old { Pal.bgCur.setFill(); NSRect(x: 0, y: yy, width: w, height: h).fill() }
            if k == LK.add { Pal.bgAdd.setFill(); NSRect(x: 0, y: yy, width: w, height: h).fill() }
            if k == LK.del || k == LK.old { Pal.bgDel.setFill(); NSRect(x: 0, y: yy, width: w, height: h).fill() }
            if fl > 0 {
                let s = String(fl) as NSString
                let a = line == cl ? curAttrs : numAttrs
                let sz = s.size(withAttributes: a)
                s.draw(at: NSPoint(x: w - 9 - sz.width, y: top), withAttributes: a)
            } else if k == LK.old {
                let s = "−" as NSString
                s.draw(at: NSPoint(x: w - 9 - s.size(withAttributes: numAttrs).width, y: top), withAttributes: [.font: Fonts.code, .foregroundColor: Pal.mDel])
            }
            var bar: NSColor?
            if k == LK.add { bar = Pal.mAdd } else if k == LK.del || k == LK.old { bar = Pal.mDel }
            if fl > 0, let m = doc.marks[fl], !doc.isDiff {
                if m == 3 {
                    Pal.mDel.setFill()
                    let p = NSBezierPath(); p.move(to: NSPoint(x: w - 7, y: yy + Fonts.lineH - 4)); p.line(to: NSPoint(x: w - 1, y: yy + Fonts.lineH - 4)); p.line(to: NSPoint(x: w - 4, y: yy + Fonts.lineH + 1)); p.close(); p.fill()
                } else { bar = m == 1 ? Pal.mAdd : Pal.mMod }
            }
            if let bar { bar.setFill(); NSRect(x: w - 4, y: yy, width: 3, height: h).fill() }
            if (fl > 0 && doc.aiLines.contains(fl) && !doc.isDiff) || doc.aiDisplay.contains(line) {
                ("•" as NSString).draw(at: NSPoint(x: 3, y: top - 1), withAttributes: [.font: Fonts.codeBold, .foregroundColor: Pal.mAI])
            }
        }
        Pal.chromeLine.setFill(); NSRect(x: w - 0.5, y: dirtyRect.minY, width: 0.5, height: dirtyRect.height).fill()
    }
}

// MARK: - note column of a diff: time and agent of each changed line ("08:55 aa59 新")

final class NoteColumn: NSView {
    weak var code: CodeTextView?
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        guard let tv = code, let doc = tv.doc, !doc.annot.isEmpty else { return }
        // a repeat is dim but still about 3:1 on the add / delete tints (dark 0.66, light 0.8 — measured in the review)
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let digits = String(max(1, doc.edits.count)).count
        let numFont = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .bold)
        for (line, y, h, _) in tv.lineFrames(in: tv.visibleRect) {
            guard let note = doc.annot[line] else { continue }
            let yy = convert(NSPoint(x: 0, y: y), from: tv).y
            Pal.chromeLine.setFill(); NSRect(x: 0, y: yy, width: 0.5, height: h).fill()
            let isNew = doc.annotNew.contains(line)
            let edit = doc.annotEdit[line]
            // a note from the same edit as the line above is dim, so each edit's run of lines reads as one block;
            // the edit number decides (two edits in the same minute by the same agent carry the same time)
            let repeats = doc.annot[line - 1] != nil && (edit != nil ? doc.annotEdit[line - 1] == edit : doc.annot[line - 1] == note)
            let alpha: CGFloat = repeats ? (dark ? 0.66 : 0.8) : 1
            let col = (isNew ? Pal.mMod : Pal.comment).withAlphaComponent(alpha)
            var x: CGFloat = 8
            if let e = edit {
                let num = String(e + 1)
                let pad = String(repeating: " ", count: max(0, digits - num.count))
                let s = (pad + num) as NSString
                s.draw(at: NSPoint(x: x, y: yy + 3), withAttributes: [.font: repeats ? Fonts.uiMono : numFont, .foregroundColor: col])
                x += s.size(withAttributes: [.font: numFont]).width + 6
            }
            let a: [NSAttributedString.Key: Any] = [.font: Fonts.uiMono, .foregroundColor: col]
            (note as NSString).draw(at: NSPoint(x: x, y: yy + 3), withAttributes: a)
            if isNew {
                let w = (note as NSString).size(withAttributes: a).width
                ("新" as NSString).draw(at: NSPoint(x: x + w + 4, y: yy + 2), withAttributes: [.font: Fonts.uiBold, .foregroundColor: Pal.mMod.withAlphaComponent(alpha)])
            }
        }
    }
}

// MARK: - edge marks: › for lines running past the right edge, ‹ for lines with text scrolled off to the left

final class EdgeMarks: NSView {
    weak var code: CodeTextView?
    var left = false
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        guard let tv = code, let doc = tv.doc, !doc.wrap else { return }
        let vis = tv.visibleRect
        if left && vis.minX < 1 { return }
        let fade = NSGradient(starting: Pal.bg, ending: Pal.bg.withAlphaComponent(0))
        let a: [NSAttributedString.Key: Any] = [.font: Fonts.codeBold, .foregroundColor: Pal.comment]
        let cl = tv.caretLine
        // the right mark gets a cell of its own: a solid rect in the row's colour that starts after the last whole
        // character, so "›" never sits on half a glyph ("classifi›")
        let originX = tv.textContainerOrigin.x
        let cell = Fonts.charW
        let edgeInText = vis.maxX - bounds.width           // text-view x of this view's left side
        for (line, y, h, maxX) in tv.lineFrames(in: vis) {
            let yy = convert(NSPoint(x: 0, y: y), from: tv).y
            if left {
                // a line whose text starts left of the view (every non-empty line once scrolled right)
                guard doc.lineRange(line).length > 0 else { continue }
                fade?.draw(in: NSRect(x: 0, y: yy, width: 22, height: h), angle: 0)
                ("‹" as NSString).draw(at: NSPoint(x: 3, y: yy + 1), withAttributes: a)
            } else if maxX > vis.maxX + 1 {
                let limit = vis.maxX - cell - 4                 // keep one cell (plus a gap) for the mark
                var bx = originX + floor((limit - originX) / cell) * cell
                // the start of the glyph that crosses the limit (Japanese is not on the ASCII cell grid)
                if let f = tv.tlm.textLayoutFragment(for: CGPoint(x: 0, y: y - tv.textContainerOrigin.y + 1)), let lf = f.textLineFragments.first {
                    let base = originX + f.layoutFragmentFrame.minX + lf.typographicBounds.minX
                    let p = CGPoint(x: limit - base, y: lf.typographicBounds.midY)
                    let i = lf.characterIndex(for: p)
                    var loc = lf.locationForCharacter(at: i).x
                    if loc > limit - base, i > 0 { loc = lf.locationForCharacter(at: i - 1).x }
                    if loc > 0 && loc <= limit - base { bx = base + loc }
                }
                let x0 = max(0, bx - edgeInText)
                rowBackground(doc, line, caretLine: cl).setFill()
                NSRect(x: x0, y: yy, width: bounds.width - x0, height: Fonts.lineH).fill()
                let ms = ("›" as NSString).size(withAttributes: a)
                ("›" as NSString).draw(at: NSPoint(x: x0 + (bounds.width - x0 - ms.width) / 2, y: yy + 1), withAttributes: a)
            }
        }
    }
}

// MARK: - tab strip (tabs shrink before they overflow, then the strip scrolls sideways; the shown tab is scrolled into view)

struct TabInfo { let title: String; let gen: Bool; let active: Bool; let diff: Bool; let view: DocView; let key: String }

final class TabStrip: NSView {
    /// a new set of tabs (another count or other titles) drops the pointer's tab and any press: an index kept from
    /// before could name another tab now (a tab can close or change its title while a button is down: a review's
    /// build, a board moved, a part's name arriving); then the scroll goes back in range, and the active tab stays
    /// whole when it was whole before (11 5j.14)
    var tabs: [TabInfo] = [] {
        willSet { keepShown = activeWhole(); xBefore = activeX(); activeBefore = activeKey() }
        didSet {
            if tabs.map(\.title) != oldValue.map(\.title) { hover = nil; overX = false; pressed = nil; wheel = nil }
            settle(keepShown)
            // another tab shown (a close, a choice): its × is new to the pointer wherever it is (after a close at the
            // right end the next tab's × lands where the closed one was)
            heldCheck(xBefore, anew: activeKey() != activeBefore)
        }
    }

    // 11 5j.10-5j.16: the strip scrolls sideways when the tabs at their least width do not fit. A hidden end gets a
    // button 28 pt wide (18 solid, 10 fading into the tabs) with ‹ or › 9 pt in from the outer edge at the ×'s height.
    // A wheel's line moves 40 pt (16 would take seven notches for one tab)
    static let endW: CGFloat = 28, endSolid: CGFloat = 18, endMark: CGFloat = 9, lineStep: CGFloat = 40
    /// how far the strip is scrolled: 0 puts the first tab at the left margin, maxOffset() the last tab at the right
    /// one. Written only by setOffset (the wheel, ‹ ›, reveal, settle) and kept in range; never taken from a draw
    private(set) var offset: CGFloat = 0
    /// the end button the pointer was last seen on (-1 left, 1 right, 0 none); only the pointer sets it (its colour)
    private var hotEnd = 0
    /// -1 / 1 right after ‹ / › scrolled the strip to that end and the button went away under the pointer: the next
    /// press there is dropped once (11 5j.13). Any press, the pointer moving or leaving, and any other scroll clear it
    private var goneEnd = 0
    private var keepShown = false
    /// 11 5j.2: where the pointer was last seen in the strip, and that point while the active tab's × came under it
    /// with the pointer still: after the tabs changed (a close, a tab chosen, a title), the width changed, reveal (the
    /// shown page changed) or ‹ ›. Never after the wheel or the trackpad: the user moved the strip and sees what came
    /// under the pointer (5j.11). A held × is neither drawn nor pressed (a press there only chooses its tab) until the
    /// pointer moves, leaves the strip, presses anywhere but the held point, or the window stops being the key window.
    /// A second click where the first chose a half-hidden tab must not close it
    private var lastPoint: NSPoint?
    private var heldAt: NSPoint?
    private var xBefore: NSRect?
    private var activeBefore: String?
    /// settle runs setOffset after the tabs or the width already changed: its caller checks the × against before that
    private var settling = false

    /// 11 5j.10: tabs scrolled out of the strip are cut at its edges. The SDK's default is false, and they would draw
    /// over the column to the left (as the canvas did, 11 5f.5)
    override init(frame: NSRect) { super.init(frame: frame); clipsToBounds = true }
    required init?(coder: NSCoder) { fatalError() }
    private var keyWatch: NSObjectProtocol?
    deinit { if let w = keyWatch { NotificationCenter.default.removeObserver(w) } }
    /// 11 5j.2: the pointer is not followed while the window is not the key window (tracking is activeInKeyWindow), so
    /// where it was last seen is forgotten when the window stops being key
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let w = keyWatch { NotificationCenter.default.removeObserver(w); keyWatch = nil }
        guard let win = window else { return }
        keyWatch = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: win, queue: .main) { [weak self] _ in
            self?.pointerForgotten()
        }
    }
    /// the window stopped being key: the pointer's point and a held × are forgotten (the scenario calls this directly)
    func pointerForgotten() {
        lastPoint = nil
        if heldAt != nil { heldAt = nil; needsDisplay = true }
    }
    var onSelect: ((Int) -> Void)?
    var onClose: ((Int) -> Void)?
    /// the tab under the pointer (its × is drawn) and whether the pointer is on that ×
    private(set) var hover: Int?
    private var overX = false
    /// the tab whose × the left button went down on; the tab the wheel button went down on
    private var pressed: Int?
    private var wheel: Int?
    private var tracking: NSTrackingArea?
    override var isFlipped: Bool { true }
    static let minW: CGFloat = 110, maxW: CGFloat = 260
    /// 11 5j: room kept right of every title for the × (drawn or not); the × is 8 pt, its click square 20 pt, both
    /// centred 13 pt in from the tab's right and top
    static let xRoom: CGFloat = 14, xSize: CGFloat = 8, xHit: CGFloat = 20, xInset: CGFloat = 13
    func label(_ t: TabInfo, title: String? = nil, plat: String = "") -> NSAttributedString {
        let m = NSMutableAttributedString()
        if t.diff { m.add("Δ ", t.active ? Pal.mMod : Pal.comment, Fonts.uiBold) }
        if t.gen { m.add("⚙ ", t.active ? Pal.gen : Pal.comment, Fonts.uiSmall) }
        if !plat.isEmpty { m.add(plat + " ", Pal.lineNo, NSFont.systemFont(ofSize: 10, weight: .semibold)) }
        m.append(nameRun(title ?? t.title, t.active ? Pal.fg : Pal.comment, t.active ? Fonts.uiBold : Fonts.ui))
        return m
    }
    /// the platform a code extension stands for, shown in place of the extension a shrunk tab drops
    /// (the same tags the rail uses: "iOS LoginV…Model" vs "And LoginV…Model")
    static func platformTag(_ name: String) -> String {
        switch (name as NSString).pathExtension.lowercased() {
        case "swift": return "iOS"
        case "kt", "kts", "java": return "And"
        case "ts", "tsx", "js", "jsx": return "web"
        case "py": return "py"
        default: return ""
        }
    }

    /// a new width: back in range; the active tab stays whole when it was whole before, or when the strip had no
    /// width yet (its first layout)
    override func setFrameSize(_ s: NSSize) {
        guard s.width != frame.width else { super.setFrameSize(s); return }
        let keep = frame.width <= 0 || activeWhole(), before = activeX()
        super.setFrameSize(s)
        settle(keep)
        heldCheck(before)
    }
    /// the active tab as its page (CodeDoc.pageKey, handoff 29, 11 5j.2): another key is another tab, even in the same place
    /// with the same width (a close puts the tab to its right at the same index); the same key is the same tab, whether
    /// it was renamed (a part's name) or slid when a tab to its left closed
    private func activeKey() -> String? { tabs.first(where: { $0.active })?.key }
    /// the screen's scale changed (the window moved to another display): the grid changed, so the offset goes back on it
    /// as after a new width (handoff 33, 11 5j.10)
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let keep = activeWhole(), before = activeX()
        settle(keep)
        heldCheck(before)
    }
    /// the active tab's × square (nil without an active tab)
    private func activeX() -> NSRect? {
        guard let a = tabs.firstIndex(where: { $0.active }) else { return nil }
        let fr = frames()
        return a < fr.count ? fr[a].close : nil
    }
    /// after the strip moved under a still pointer: when the active × moved (or is another tab's, anew) and now takes
    /// the pointer's point, hold it
    private func heldCheck(_ before: NSRect?, anew: Bool = false) {
        guard let p = lastPoint, let x = activeX(), x.contains(p) else { return }
        if !anew, let b = before, abs(b.minX - x.minX) < 0.5, abs(b.minY - x.minY) < 0.5 { return }   // it did not move
        heldAt = p; needsDisplay = true
    }
    /// the active tab's × is held (not drawn, not pressed) while the pointer has not moved since it came under it
    private func held(_ i: Int) -> Bool {
        guard let p = heldAt, i < tabs.count, tabs[i].active else { return false }
        let fr = frames()
        return i < fr.count && fr[i].close.contains(p)
    }
    /// after the tabs or the width changed: in range again (no room left at the right end after a close); the active
    /// tab shown again when it was whole (a part tab's title grows when its name arrives in loadVerify)
    private func settle(_ keep: Bool) { settling = true; setOffset(offset); if keep { reveal() }; settling = false }

    /// every tab's width (natural, at least minW when they do not fit, the active tab never shrunk); no offset
    private func widths() -> [CGFloat] {
        let natural = tabs.map { t -> CGFloat in min(TabStrip.maxW, label(t).size().width + 24 + TabStrip.xRoom) }
        let avail = bounds.width - 12
        let gaps = CGFloat(max(0, tabs.count - 1)) * 2
        guard natural.reduce(0, +) + gaps > avail, tabs.count > 1 else { return natural }
        let ai = tabs.firstIndex { $0.active }
        let activeW = ai.map { natural[$0] } ?? 0
        let each = max(TabStrip.minW, (avail - activeW - gaps) / CGFloat(tabs.count - (ai == nil ? 0 : 1)))
        return tabs.indices.map { $0 == ai ? activeW : min(natural[$0], each) }
    }
    /// how far the strip can scroll: the tabs with both 6 pt margins past the width (0 when they fit), on the pixel grid
    func maxOffset() -> CGFloat { TabStrip.gridEnd(rawMaxOffset(), scale: window?.backingScaleFactor ?? 1) }
    /// the same before the grid: where the last tab's right margin is exactly at the width (may be under 0)
    func rawMaxOffset() -> CGFloat {
        let w = widths()
        guard !w.isEmpty else { return 0 }
        return 12 + w.reduce(0, +) + CGFloat(w.count - 1) * 2 - bounds.width
    }
    /// the end raised onto the pixel grid (handoff 23, 11 5j.10): an offset on the grid can always reach it, so the last tab ends
    /// at the margin or up to a pixel inside it and › goes away there; under 0.5 pt is no scroll at all
    static func gridEnd(_ m: CGFloat, scale: CGFloat) -> CGFloat { m < 0.5 ? 0 : (m * scale).rounded(.up) / scale }
    /// the ‹ › buttons, only on a side where tabs are hidden; from y 4 like the tabs, so (0,0) takes nothing
    func ends() -> (left: NSRect?, right: NSRect?) {
        let w = TabStrip.endW, h = bounds.height - 4
        return (offset > 0 ? NSRect(x: 0, y: 4, width: w, height: h) : nil,
                offset < maxOffset() ? NSRect(x: bounds.width - w, y: 4, width: w, height: h) : nil)
    }
    /// the x range no button covers (the 6 pt margins where there is no button); a tab inside it is whole
    func room() -> (lo: CGFloat, hi: CGFloat) {
        let e = ends()
        return (e.left != nil ? TabStrip.endW : 6, bounds.width - (e.right != nil ? TabStrip.endW : 6))
    }
    func whole(_ i: Int) -> Bool {
        let fr = frames(), r = room()
        return i < fr.count && fr[i].tab.minX >= r.lo - 0.5 && fr[i].tab.maxX <= r.hi + 0.5
    }
    func activeWhole() -> Bool { tabs.firstIndex(where: { $0.active }).map(whole) ?? false }
    /// -1 on the left button, 1 on the right one, 0 elsewhere: a button takes a point before the tab under it
    func endAt(_ p: NSPoint) -> Int {
        let e = ends()
        if let l = e.left, l.contains(p) { return -1 }
        if let r = e.right, r.contains(p) { return 1 }
        return 0
    }
    /// the button drawn with the pointer on it: -1, 1 or 0 (draw and the scenario use it)
    func hotShown() -> Int {
        let e = ends()
        return hotEnd < 0 && e.left != nil ? -1 : hotEnd > 0 && e.right != nil ? 1 : 0
    }
    /// a × whose click square reaches under an end button is neither drawn nor pressed: the button takes clicks
    /// there, and only a drawn × closes (11 5j.13). draw, mouseDown, mouseUp and mouseDragged use it
    private func xFree(_ box: NSRect, _ e: (left: NSRect?, right: NSRect?)) -> Bool {
        !(e.left.map { $0.intersects(box) } ?? false) && !(e.right.map { $0.intersects(box) } ?? false)
    }
    /// every press (left or wheel button) uses up goneEnd: true when it was set and p is where that button was, so
    /// a quick second press after ‹ › reached the end lands on nothing the user did not aim at (11 5j.13)
    private func pressOnGoneEnd(_ p: NSPoint) -> Bool {
        let g = goneEnd; goneEnd = 0
        guard g != 0, p.y >= 4 else { return false }
        return g < 0 ? p.x < TabStrip.endW : p.x >= bounds.width - TabStrip.endW
    }

    /// every tab's rect and its × square in the strip's coordinates, scrolled by offset (draw, the clicks, the pointer,
    /// the wheel button and the scenario use it; nothing is kept from a draw, which a scenario never runs)
    func frames() -> [(tab: NSRect, close: NSRect)] {
        var x = 6 - offset
        var out: [(tab: NSRect, close: NSRect)] = []
        for w in widths() {
            let r = NSRect(x: x, y: 4, width: w, height: bounds.height - 4)
            let h = TabStrip.xHit
            out.append((r, NSRect(x: r.maxX - TabStrip.xInset - h / 2, y: r.minY + TabStrip.xInset - h / 2, width: h, height: h)))
            x += w + 2
        }
        return out
    }

    /// the one writer of offset: in range, within 0.5 pt of an end snapped to it (a trackpad's fractions never leave a
    /// sliver and a button for it). Tabs moved under a still pointer get no × until it moves (5j.2, 5j.11); any move
    /// clears goneEnd (step sets it again after its own move)
    func setOffset(_ o: CGFloat) {
        let m = maxOffset(), r = rawMaxOffset()
        var n = min(m, max(0, o))
        // within 0.5 pt of the end measured from the end itself (r), not from the grid's end (m): stopped short of r by
        // less than that, › would stay with a sliver and cover the last tab's × (handoff 31, 11 5j.10)
        if n < 0.5 { n = 0 } else if n > r - 0.5 { n = m }
        let scale = window?.backingScaleFactor ?? 1           // 11 5j (handoffs 18, 23): on the pixel grid, so the lines stay sharp
        n = min(m, (n * scale).rounded() / scale)            // m is on the grid: the rounding never passes it
        guard n != offset else { return }
        offset = n
        set(nil, false); pressed = nil; wheel = nil; goneEnd = 0
        needsDisplay = true
    }
    /// the shown page changed (CodePane.show), or the tabs or the width changed while the active tab was whole
    func reveal() { if let a = tabs.firstIndex(where: { $0.active }) { reveal(a) } }
    /// the least scroll that shows tab i whole: none when it already is (whole(): the same 0.5 pt as settle and the
    /// scenario, so a refresh never nudges the strip by a fraction); inside the buttons on a side where tabs stay
    /// hidden, at the margin at an end; when the tab is wider than the room its right end (the ×) wins
    func reveal(_ i: Int) {
        let fr = frames()
        guard i < fr.count, !whole(i) else { return }
        let r = fr[i].tab
        var o = min(offset, offset + r.minX - TabStrip.endW)
        o = max(o, offset + r.maxX - (bounds.width - TabStrip.endW))
        let before = activeX()
        setOffset(o)
        if !settling { heldCheck(before) }    // settle's caller checks against the × before the tabs or the width changed
    }
    /// ‹ (-1) and › (1): the nearest tab not whole on that side comes to the button's inner edge; when less than half of
    /// it is hidden, the one beyond it does (a press always moves about one tab). A press that reaches that end takes
    /// its button away under the pointer: the next press there is dropped once (goneEnd, 5j.13)
    func step(_ side: Int) {
        let fr = frames(), r = room()
        if side > 0 {
            guard offset < maxOffset(), var i = fr.firstIndex(where: { $0.tab.maxX > r.hi + 0.5 }) else { return }
            if fr[i].tab.maxX - r.hi < fr[i].tab.width / 2, i + 1 < fr.count { i += 1 }
            let before = activeX()
            setOffset(offset + fr[i].tab.maxX - (bounds.width - TabStrip.endW))
            if offset >= maxOffset() { goneEnd = 1 }
            heldCheck(before)
        } else {
            guard offset > 0, var i = fr.lastIndex(where: { $0.tab.minX < r.lo - 0.5 }) else { return }
            if r.lo - fr[i].tab.minX < fr[i].tab.width / 2, i > 0 { i -= 1 }
            let before = activeX()
            setOffset(offset - (TabStrip.endW - fr[i].tab.minX))
            if offset <= 0 { goneEnd = -1 }
            heldCheck(before)
        }
    }
    /// the wheel and the trackpad: the larger delta, points as a trackpad gives them, lines × 40; the way that shows
    /// what is below or right on other pages shows the tabs to the right. The scenario calls this directly too.
    func scroll(dx: CGFloat, dy: CGFloat, precise: Bool) {
        let d = abs(dx) > abs(dy) ? dx : dy, before = offset
        setOffset(offset - d * (precise ? 1 : TabStrip.lineStep))
        // the user moved the strip: a held × is let go (it comes back drawn if it scrolls back under the pointer, 16)
        if offset != before, heldAt != nil { heldAt = nil; needsDisplay = true }
    }
    /// never super: nothing behind the strip scrolls or zooms (with ⌘ too); no modifier is read (request F, D2)
    override func scrollWheel(with e: NSEvent) { scroll(dx: e.scrollingDeltaX, dy: e.scrollingDeltaY, precise: e.hasPreciseScrollingDeltas) }

    /// the tabs whose × is drawn: the active tab always, another tab while the pointer is on it
    func closeShown() -> [Int] { tabs.indices.filter { (tabs[$0].active || $0 == hover) && !held($0) } }
    /// 03 15.7 (I13) 3.5: the tab whose close a press at p begins (the left button on a drawn ×, the wheel button on a
    /// tab); nil when it begins none. Read only: the press itself is the strip's, as before
    func closeTarget(at p: NSPoint, button: Int) -> Int? {
        guard endAt(p) == 0 else { return nil }
        let fr = frames()
        guard let i = fr.firstIndex(where: { $0.tab.contains(p) }) else { return nil }
        if button == 3 { return i }
        return button == 1 && closeShown().contains(i) && xFree(fr[i].close, ends()) && fr[i].close.contains(p) ? i : nil
    }

    override func draw(_ dirtyRect: NSRect) {
        Pal.chrome.setFill(); bounds.fill()
        let fr = frames(), shown = Set(closeShown()), e = ends()
        for (i, t) in tabs.enumerated() {
            let r = fr[i].tab, w = r.width
            if t.active {
                Pal.bg.setFill(); NSBezierPath(roundedRect: r, xRadius: 5, yRadius: 5).fill()
                NSRect(x: r.minX, y: r.maxY - 5, width: r.width, height: 5).fill()
                Pal.mMod.setFill(); NSRect(x: r.minX + 6, y: r.minY, width: r.width - 12, height: 2).fill()
            } else if i > 0 && !tabs[i - 1].active {
                Pal.chromeLine.setFill(); NSRect(x: r.minX - 1, y: r.minY + 7, width: 1, height: r.height - 14).fill()
            }
            let textW = w - 22 - TabStrip.xRoom
            // a shrunk tab drops its extension first, then is cut in the middle; a code file keeps its platform
            // as a dim tag in front, so LoginViewModel.swift and LoginViewModel.kt stay apart
            var full = label(t)
            if full.size().width > textW, t.view == .file || t.view == .diff { full = label(t, title: (t.title as NSString).deletingPathExtension, plat: TabStrip.platformTag(t.title)) }
            let l = fitMiddle(full, width: textW)
            l.draw(with: NSRect(x: r.minX + 11, y: r.minY + 5, width: textW, height: 18), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            if shown.contains(i), xFree(fr[i].close, e) { drawX(fr[i].close, hot: i == hover && overX) }
        }
        let hot = hotShown()
        if let l = e.left { drawEnd(l, side: -1, hot: hot < 0) }
        if let r = e.right { drawEnd(r, side: 1, hot: hot > 0) }
        Pal.chromeLine.setFill(); NSRect(x: 0, y: bounds.height - 0.5, width: bounds.width, height: 0.5).fill()
    }
    /// a hidden end: the strip's ground over the outer 18 pt, then 10 pt fading into the tabs (made here, so it takes
    /// this draw's appearance, as EdgeMarks does), above the bottom line; ‹ or › in two strokes like the ×
    private func drawEnd(_ b: NSRect, side: Int, hot: Bool) {
        let h = bounds.height - 0.5, solid = TabStrip.endSolid, fadeW = TabStrip.endW - solid
        let fade = NSGradient(starting: Pal.chrome, ending: Pal.chrome.withAlphaComponent(0))
        Pal.chrome.setFill()
        if side < 0 {
            NSRect(x: b.minX, y: 0, width: solid, height: h).fill()
            fade?.draw(in: NSRect(x: b.minX + solid, y: 0, width: fadeW, height: h), angle: 0)
        } else {
            NSRect(x: b.maxX - solid, y: 0, width: solid, height: h).fill()
            fade?.draw(in: NSRect(x: b.minX, y: 0, width: fadeW, height: h), angle: 180)
        }
        let c = NSPoint(x: side < 0 ? b.minX + TabStrip.endMark : b.maxX - TabStrip.endMark, y: b.minY + TabStrip.xInset)
        if hot { Pal.chip.setFill(); NSBezierPath(roundedRect: NSRect(x: c.x - 8, y: c.y - 8, width: 16, height: 16), xRadius: 4, yRadius: 4).fill() }
        let s = CGFloat(side), p = NSBezierPath()
        p.lineWidth = 1.5; p.lineCapStyle = .round; p.lineJoinStyle = .round
        p.move(to: NSPoint(x: c.x - 2 * s, y: c.y - 4)); p.line(to: NSPoint(x: c.x + 2 * s, y: c.y)); p.line(to: NSPoint(x: c.x - 2 * s, y: c.y + 4))
        (hot ? Pal.fg : Pal.comment).setStroke(); p.stroke()
    }
    private func drawX(_ box: NSRect, hot: Bool) {
        let c = NSPoint(x: box.midX, y: box.midY), m = TabStrip.xSize / 2
        if hot { Pal.chip.setFill(); NSBezierPath(roundedRect: NSRect(x: c.x - 8, y: c.y - 8, width: 16, height: 16), xRadius: 4, yRadius: 4).fill() }
        let p = NSBezierPath()
        p.lineWidth = 1.5; p.lineCapStyle = .round
        p.move(to: NSPoint(x: c.x - m, y: c.y - m)); p.line(to: NSPoint(x: c.x + m, y: c.y + m))
        p.move(to: NSPoint(x: c.x + m, y: c.y - m)); p.line(to: NSPoint(x: c.x - m, y: c.y + m))
        (hot ? Pal.fg : Pal.comment).setStroke(); p.stroke()
    }

    // the pointer: the × of a tab that is not active shows while the pointer is on that tab
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(t); tracking = t
    }
    override func mouseMoved(with e: NSEvent) { point(convert(e.locationInWindow, from: nil)) }
    override func mouseEntered(with e: NSEvent) { point(convert(e.locationInWindow, from: nil)) }
    override func mouseExited(with e: NSEvent) {
        if pressed == nil { set(nil, false) }
        goneEnd = 0
        if hotEnd != 0 { hotEnd = 0; needsDisplay = true }
        lastPoint = nil
        if heldAt != nil { heldAt = nil; needsDisplay = true }
    }
    override func mouseDragged(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        if lastPoint != p { goneEnd = 0; if heldAt != nil { heldAt = nil; needsDisplay = true } }  // moved (5j.2, 5j.13), pressed or not
        lastPoint = p
        guard let i = pressed else { return }
        let fr = frames()
        set(i, i < fr.count && fr[i].close.contains(p) && xFree(fr[i].close, ends()))
    }
    private func point(_ p: NSPoint) {
        if lastPoint != p {                              // the pointer moved: goneEnd goes (5j.13), a held × shows again (5j.2);
            goneEnd = 0                                  // the same point (a release where it was pressed) keeps both
            if heldAt != nil { heldAt = nil; needsDisplay = true }
        }
        lastPoint = p
        if pressed != nil { return }
        let e = endAt(p)                                 // the buttons first
        if e != hotEnd { hotEnd = e; needsDisplay = true }
        if e != 0 { set(nil, false); return }
        let fr = frames()
        let i = fr.firstIndex { $0.tab.contains(p) }
        set(i, i.map { fr[$0].close.contains(p) } ?? false)
    }
    private func set(_ i: Int?, _ x: Bool) { if i != hover || x != overX { hover = i; overX = x; needsDisplay = true } }

    // the left button: down and up on the same × closes that tab and does not select it; down elsewhere on a tab
    // selects it (as before). Only a drawn × takes clicks (closeShown: the active tab's, the pointer's tab's). Right
    // after a close the pointer's tab is forgotten (tabs' didSet), so a tab that slid under a still pointer has no ×
    // until the pointer moves; a press there selects that tab, it does not close it unseen.
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let gone = pressOnGoneEnd(p)                     // every press uses it up
        let fr0 = frames(), i0 = fr0.firstIndex { $0.tab.contains(p) }
        let wasHeld = i0.map(held) ?? false              // read before the press clears it (5j.2)
        lastPoint = p
        if heldAt != nil, heldAt != p { heldAt = nil; needsDisplay = true }   // a press elsewhere ends it; one more press at the held point keeps it
        let e = endAt(p)
        if e != 0 { step(e); return }
        if gone { return }
        let fr = frames()
        guard let i = fr.firstIndex(where: { $0.tab.contains(p) }) else { return }
        if !wasHeld, closeShown().contains(i), xFree(fr[i].close, ends()), fr[i].close.contains(p) { pressed = i; set(i, true); return }
        onSelect?(i)
    }
    override func mouseUp(with event: NSEvent) {
        guard let i = pressed else {                     // nothing pressed (handoff 30, 11 5j.2): let go away from the last point seen,
            let p = convert(event.locationInWindow, from: nil)
            if p != lastPoint { point(p) }               // the pointer is there; at that point nothing moved (5j.13 keeps its state)
            return
        }
        pressed = nil
        let p = convert(event.locationInWindow, from: nil), fr = frames()
        if i < fr.count, fr[i].close.contains(p), xFree(fr[i].close, ends()) { onClose?(i) } else { point(p) }
    }

    // the wheel button (3, keys.json's mouse3; KeyMap.button): down and up on the same tab closes it, shown or not; other
    // buttons go on up the chain
    override func otherMouseDown(with e: NSEvent) { if !wheelDown(at: convert(e.locationInWindow, from: nil), button: KeyMap.button(e)) { super.otherMouseDown(with: e) } }
    override func otherMouseUp(with e: NSEvent) { if !wheelUp(at: convert(e.locationInWindow, from: nil), button: KeyMap.button(e)) { super.otherMouseUp(with: e) } }
    /// the scenario calls these two with a point in the strip
    @discardableResult func wheelDown(at p: NSPoint, button: Int) -> Bool {
        guard button == 3 else { return false }
        let gone = pressOnGoneEnd(p)
        if heldAt != nil, heldAt != p { heldAt = nil; needsDisplay = true }   // a press elsewhere ends a held × (5j.2)
        wheel = endAt(p) != 0 || gone ? nil : frames().firstIndex { $0.tab.contains(p) }
        return true
    }
    @discardableResult func wheelUp(at p: NSPoint, button: Int) -> Bool {
        guard button == 3 else { return false }
        guard let i = wheel else { return true }
        wheel = nil
        let fr = frames()
        if i < fr.count, endAt(p) == 0, fr[i].tab.contains(p) { onClose?(i) }
        return true
    }
}

// MARK: - code pane (tabs + one chrome row: breadcrumb and banner + one reused text view)

final class CodePane: NSView {
    weak var controller: MainController?
    let tabStrip = TabStrip()
    let scroll = OverlayScroll()
    let text = CodeTextView.make()
    let gutter: Gutter
    let edge = EdgeMarks()
    let leftEdge = EdgeMarks()
    let notes = NoteColumn()
    let crumb = CrumbBar()
    let lineLayer = LineLayer()
    let spec = SpecHost()
    /// the spec view, when the current document is shown in it
    var specOn: SpecHost? { current?.visual != nil ? spec : nil }
    var focusView: NSView { specOn != nil ? spec.canvas : text }
    /// `$`: the display line shown from further right, and its columns (first, last, all) for the status bar
    var layerLine: Int?
    var layerCols: (Int, Int, Int)?
    var docs: [CodeDoc] = []
    var current: CodeDoc?
    /// 03 15.3 (I3): the tab a run of ⇧W ⇧S opens its files in (the 8-tab limit does not close it), and whether the
    /// page being shown goes in it (only while fileStepSettle opens one)
    var reuse: CodeDoc?
    var reuseArmed = false
    /// 03 15.7 (I13): the tab session.follow opens the session's files in (another mark than reuse's; the 8-tab limit
    /// does not close it), and whether the page being shown goes in it (only while the follow opens one)
    var follow: CodeDoc?
    var followArmed = false
    var colorTimer: Timer?
    private var paraCache: [Int: NSParagraphStyle] = [:]

    override init(frame: NSRect) {
        gutter = Gutter()
        super.init(frame: frame)
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay      // a legacy scroller appearing later would narrow the pane under wrapped text
        scroll.drawsBackground = true
        scroll.backgroundColor = Pal.bg
        scroll.borderType = .noBorder
        scroll.documentView = text
        gutter.code = text
        edge.code = text
        leftEdge.code = text; leftEdge.left = true
        notes.code = text
        text.pane = self
        // the strip and the crumb row go last so nothing can draw over them
        addSubview(gutter); addSubview(scroll); addSubview(edge); addSubview(leftEdge); addSubview(notes); addSubview(lineLayer)
        spec.pane = self; spec.isHidden = true; addSubview(spec)
        addSubview(crumb); addSubview(tabStrip)
        lineLayer.isHidden = true
        tabStrip.onSelect = { [weak self] i in self?.select(i) }
        tabStrip.onClose = { [weak self] i in guard let self, i < self.docs.count else { return }; self.controller?.closeTab(self.docs[i]) }
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        NotificationCenter.default.addObserver(self, selector: #selector(selChanged), name: NSTextView.didChangeSelectionNotification, object: text)
        gutter.update()
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let w = bounds.width
        tabStrip.frame = NSRect(x: 0, y: 0, width: w, height: 30)
        // one chrome row under the tabs: the breadcrumb, with a generated / pretty-printed file's banner at its right
        crumb.frame = NSRect(x: 0, y: 30, width: w, height: 20)
        let top: CGFloat = 50
        let gw = gutter.ruleThickness
        gutter.frame = NSRect(x: 0, y: top, width: gw, height: bounds.height - top)
        scroll.frame = NSRect(x: gw, y: top, width: w - gw, height: bounds.height - top)
        edge.frame = NSRect(x: gw + scroll.contentView.frame.width - 34, y: top, width: 34, height: scroll.contentView.frame.height)
        leftEdge.frame = NSRect(x: gw, y: top, width: 24, height: scroll.contentView.frame.height)
        notes.frame = NSRect(x: gw + scroll.contentView.frame.width - annotW, y: top, width: annotW, height: scroll.contentView.frame.height)
        notes.isHidden = (current?.annot.isEmpty ?? true) || specOn != nil
        spec.frame = NSRect(x: 0, y: top, width: w, height: bounds.height - top)
        if let d = current, d.wrap { fitWrapWidth(d) }
        positionLineLayer()
    }

    func fitWrapWidth(_ d: CodeDoc) {
        let cw = scroll.contentSize.width
        let want = max(200, cw - 16)
        if abs((text.textContainer?.size.width ?? 0) - want) > 0.5 || abs(text.frame.width - cw) > 0.5 {
            text.textContainer?.size = NSSize(width: want, height: 1e8)
            text.setFrameSize(NSSize(width: cw, height: max(text.frame.height, scroll.contentSize.height)))
        }
    }

    @objc func scrolled() {
        positionLineLayer()
        gutter.needsDisplay = true
        edge.needsDisplay = true
        leftEdge.needsDisplay = true
        notes.needsDisplay = true
        colorTimer?.invalidate()
        colorTimer = uiTimer(0.03) { [weak self] in self?.colorVisible() }
    }
    @objc func selChanged() { caretMoved() }

    var loading = false
    func caretMoved() {
        if loading { return }
        if let l = layerLine, l != text.caretLine { hideLineLayer() }
        current?.caret = text.selectedRange().location
        text.needsDisplay = true
        gutter.needsDisplay = true
        edge.needsDisplay = true          // the cut mark's cell takes the caret row's colour
        controller?.caretChanged()
    }

    func refreshTabs() {
        tabStrip.tabs = docs.map { TabInfo(title: $0.title, gen: $0.generated, active: $0 === current, diff: $0.isDiff, view: $0.view, key: $0.pageKey) }
        tabStrip.needsDisplay = true
    }

    /// open (or switch to) a document; at most 8 tabs, LRU closes (never the tab of a run of ⇧W ⇧S, reuse, nor the
    /// follow's, follow). While reuseArmed (followArmed), a page that has no tab takes the place of reuse's (follow's;
    /// the first gets a new tab). A page that has its tab already is shown there; neither mark moves to it (I13b)
    func show(_ doc: CodeDoc, displayLine: Int? = nil) {
        let switched = current?.pageKey != doc.pageKey   // 11 5j.14: only another tab scrolls the strip; the same tab's page rebuilt does not (close and replace clear current first)
        if let cur = current { cur.scrollPoint = scroll.contentView.bounds.origin; cur.caret = text.selectedRange().location }
        if let i = docs.firstIndex(where: { $0.pageKey == doc.pageKey }) {
            if docs[i] !== doc { forgetMap(docs[i]); if docs[i] === reuse { reuse = doc }; if docs[i] === follow { follow = doc }; docs[i] = doc }
        } else if reuseArmed, let r = reuse, let i = docs.firstIndex(where: { $0 === r }) {
            forgetMap(r); docs[i] = doc; reuse = doc
        } else if followArmed, let r = follow, let i = docs.firstIndex(where: { $0 === r }) {
            forgetMap(r); docs[i] = doc; follow = doc
        } else {
            docs.append(doc)
            if reuseArmed { reuse = doc }
            if followArmed { follow = doc }
            if docs.count > 8, let lru = docs.filter({ $0 !== doc && $0 !== reuse && $0 !== follow }).min(by: { $0.visitedAt < $1.visitedAt }) { forgetMap(lru); docs.removeAll { $0 === lru } }
        }
        doc.visitedAt = Date()
        load(doc)
        if let l = displayLine { goTo(displayLine: l) }
        else { scroll.contentView.scroll(to: doc.scrollPoint); scroll.reflectScrolledClipView(scroll.contentView); text.setSelectedRange(NSRange(location: min(doc.caret, (doc.text as NSString).length), length: 0)) }
        refreshTabs()
        // 11 5j.14: the newly shown tab scrolled into view (opened, clicked, [ ], after a close, replace); the same page
        // shown again (a review rebuilt by its timer, a click on the shown tab) leaves the strip where the user put it
        if switched { tabStrip.reveal() }
        colorVisible()
        controller?.docChanged()
        controller?.scheduleRelief()
    }

    /// a message page that is not a tab (welcome, "nothing open")
    func showTransient(_ doc: CodeDoc) {
        if let cur = current { cur.scrollPoint = scroll.contentView.bounds.origin; cur.caret = text.selectedRange().location }
        load(doc); refreshTabs(); controller?.updateStatus()
        updateCrumb()               // later-c C2: a message page has no crumb (welcome, no tabs, 読み込み中…)
    }

    func select(_ i: Int) { guard i < docs.count else { return }; show(docs[i]) }

    /// remove a tab that is not shown (closing a board)
    func drop(_ doc: CodeDoc) {
        forgetMap(doc); docs.removeAll { $0 === doc }; if reuse === doc { reuse = nil }
        if follow === doc { follow = nil; controller?.followTabGone() }          // I13 3.2: no words on the band
        refreshTabs()
    }

    /// 11 5l: every way a document leaves docs (close, drop, replace, the 8 tabs' LRU, a page's new document) comes
    /// here first: the whole figure made on it is forgotten, not ended, and the band no longer says it
    func forgetMap(_ d: CodeDoc) {
        guard let c = controller, let m = c.boardMap, m.doc == ObjectIdentifier(d) else { return }
        c.boardMap = nil
        c.updateStatus()
    }

    /// put `new` where `old` was (a board opened from a sub spec gets its parent's rel)
    func replace(_ old: CodeDoc, with new: CodeDoc) {
        guard let i = docs.firstIndex(where: { $0 === old }) else { return }
        forgetMap(old)
        docs[i] = new
        new.visitedAt = old.visitedAt       // built again, not shown again (the list of tabs, the tab a close goes to)
        new.tab = old.tab
        if reuse === old { reuse = new }
        if follow === old { follow = new }
        if current === old { current = nil; show(new) } else { refreshTabs() }
    }

    func close(_ doc: CodeDoc) {
        forgetMap(doc)
        docs.removeAll { $0 === doc }
        if reuse === doc { reuse = nil }
        if follow === doc { follow = nil; controller?.followTabGone() }          // I13 3.2: no words on the band
        if current === doc {
            current = nil
            if let next = docs.max(by: { $0.visitedAt < $1.visitedAt }) { show(next) }
            else { showTransient(messageDoc("", [KeyHints.noTabs])) }
        }
        refreshTabs()
        // 04 8.1, 11 5j: the closed tab's review goes now, the last tab's too (showTransient does not reach docChanged);
        // freed pages go back once things settle
        controller?.tabClosed()
    }

    /// wrapped lines: hanging indent; a line with a note stops before the note column (the others use the full width)
    func para(hang: Int, noted: Bool = false) -> NSParagraphStyle {
        let key = hang + (noted ? 10_000 : 0)
        if let p = paraCache[key] { return p }
        let p = NSMutableParagraphStyle()
        p.minimumLineHeight = Fonts.lineH; p.maximumLineHeight = Fonts.lineH
        p.lineBreakMode = .byWordWrapping
        p.headIndent = CGFloat(hang) * Fonts.charW
        if noted { p.tailIndent = -annotW }
        paraCache[key] = p
        return p
    }

    private func load(_ doc: CodeDoc) {
        let tlm = text.tlm
        loading = true
        defer { loading = false }
        hideLineLayer()
        tlm.removeRenderingAttribute(.foregroundColor, for: tlm.documentRange)
        current = doc
        text.doc = doc
        text.bindingUnderlines = [:]
        doc.colored = Array(repeating: false, count: doc.lineCount)
        let a = NSMutableAttributedString(string: doc.text, attributes: [.font: Fonts.code, .paragraphStyle: doc.wrap ? para(hang: 0) : Fonts.codePara, .foregroundColor: Pal.fg])
        if doc.wrap {
            for (line, h) in doc.hang where (h > 0 || doc.annot[line] != nil) && line < doc.lineCount {
                a.addAttribute(.paragraphStyle, value: para(hang: h, noted: doc.annot[line] != nil), range: doc.lineRange(line))
            }
        }
        for r in doc.bold where r.location + r.length <= a.length { a.addAttribute(.font, value: Fonts.codeBold, range: r) }
        let cw = scroll.contentSize.width
        if doc.wrap {
            // prose and diffs wrap at the pane width (a narrower container leaves room for the note column)
            text.textContainer?.size = NSSize(width: max(200, cw - 16), height: 1e8)
            text.setFrameSize(NSSize(width: cw, height: max(text.frame.height, scroll.contentSize.height)))
        } else {
            // no wrap: the container is as wide as the longest line, so TextKit 2 never lays out the whole file to learn the width
            let w = max(cw, CGFloat(doc.maxCols + 6) * Fonts.charW + 24)
            text.textContainer?.size = NSSize(width: w, height: 1e8)
            text.setFrameSize(NSSize(width: w, height: max(text.frame.height, scroll.contentSize.height)))
        }
        text.textStorage?.setAttributedString(a)
        text.setSelectedRange(NSRange(location: 0, length: 0))
        crumb.setNote(doc.bannerText, color: doc.tag == "隠し" ? Pal.hidden : Pal.gen)
        gutter.update()
        needsLayout = true
        layoutSubtreeIfNeeded()
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
        // a spec in the spec view: the canvas takes the text's place (the focus is read before anything is hidden:
        // hiding the view that has it hands it to the window)
        let vis = doc.visual
        let hadFocus = window.map { $0.firstResponder === text || $0.firstResponder === spec.canvas } ?? false
        spec.isHidden = vis == nil
        for x in [gutter, scroll, edge, leftEdge] as [NSView] { x.isHidden = vis != nil }
        if vis != nil { notes.isHidden = true }
        if let vis { spec.show(vis) } else if spec.v != nil { spec.v = nil; spec.canvas.v = nil; spec.inspector.v = nil }
        // the keys follow the view that is shown
        if hadFocus { window?.makeFirstResponder(vis != nil ? spec.canvas : text) }
    }

    func colorVisible() {
        guard let doc = current else { return }
        let vis = text.visibleRect
        // the lines come from the laid-out fragments: TextKit 2 only estimates the y of lines it has not laid out,
        // so y / 20 pt can point past the end of the file
        let frames = text.lineFrames(in: vis)
        guard let lo = frames.map({ $0.0 }).min(), let hi = frames.map({ $0.0 }).max() else { return }
        let lines = Set(max(0, lo - 40)...min(doc.lineCount - 1, hi + 40))
        let ns = doc.text as NSString
        let tlm = text.tlm
        for i in lines.sorted() where i < doc.lineCount && !doc.colored[i] {
            doc.colored[i] = true
            let lr = doc.lineRange(i)
            if lr.length == 0 { continue }
            let s = ns.substring(with: lr)
            var (sp, und) = Lexer.spans(s, lang: doc.lang, special: i < doc.special.count ? doc.special[i] : false, kind: doc.kind[i])
            if let extra = doc.lineColors[i] { sp += extra }
            for (r, c) in sp {
                guard r.location != NSNotFound, r.length > 0, r.location + r.length <= lr.length, let tr = text.textRange(NSRange(location: lr.location + r.location, length: r.length)) else { continue }
                tlm.addRenderingAttribute(.foregroundColor, value: c, for: tr)
            }
            if !und.isEmpty { text.bindingUnderlines[i] = und }
        }
        text.needsDisplay = true
        leftEdge.needsDisplay = true
        notes.needsDisplay = true
    }

    func goTo(displayLine l: Int, select: Bool = true, frac: CGFloat = 0.3) {
        guard let doc = current, specOn == nil else { return }
        let line = max(0, min(l, doc.lineCount - 1))
        let r = doc.lineRange(line)
        if select { text.setSelectedRange(NSRange(location: r.location, length: 0)) }
        text.scrollRangeToVisible(NSRange(location: r.location, length: 0))
        if let tr = text.textRange(NSRange(location: r.location, length: 0)), let f = text.tlm.textLayoutFragment(for: tr.location) {
            let y = f.layoutFragmentFrame.minY + text.textContainerOrigin.y
            let h = scroll.contentView.bounds.height
            let maxY = max(0, text.frame.height - h)
            scroll.contentView.scroll(to: NSPoint(x: 0, y: min(maxY, max(0, y - h * frac))))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        colorVisible()
        caretMoved()
    }

    func goTo(fileLine n: Int) {
        if let s = specOn { s.select(line: n); return }
        guard let doc = current else { return }; goTo(displayLine: doc.displayLine(forFileLine: n))
    }

    // MARK: I13 5.3: the place kept across the follow's rebuild of the same page (TextKit 2's fragments only)

    /// where the reader is: at the top (the scroll at 0), else the first line with a file line from the top line seen
    /// down (headings, hunk headers and deleted lines have none) and its height from the top of what is seen; the
    /// caret and the selection by their file lines (nil when an end is on a line without one)
    struct FollowView { let top: Bool; let fileLine: Int; let off: CGFloat; let y: CGFloat; let x: CGFloat; let sel: (Int, Int, Int, Int)? }

    /// I13b 6: nothing here lays the text out from the head (on a long file that is every line above): a line is laid
    /// out where it is (lineTopAt: scrollRangeToVisible, as goTo does) or from a line in sight down to it (linesDown).
    /// The heights above stay TextKit 2's estimate, the one the scroll is in

    /// a display line's location in the text
    func lineLoc(_ l: Int) -> NSTextLocation? {
        guard let d = current, l >= 0, l < d.lineCount else { return nil }
        return text.tcs.location(text.tcs.documentRange.location, offsetBy: Int(d.lineStarts[l]))
    }
    /// a display line's top in the text view's coordinates, as its fragment is now
    func fragTop(_ l: Int) -> CGFloat? {
        guard let loc = lineLoc(l), let f = text.tlm.textLayoutFragment(for: loc) else { return nil }
        return f.layoutFragmentFrame.minY + text.textContainerOrigin.y
    }
    /// a display line's top, laid out where it is: scrolled into sight first (the scroll moves: the caller puts it)
    func lineTopAt(_ l: Int) -> CGFloat? {
        guard let d = current, l >= 0, l < d.lineCount else { return nil }
        text.scrollRangeToVisible(NSRange(location: Int(d.lineStarts[l]), length: 0))
        return fragTop(l)
    }
    /// the tops of display lines a (in sight) and b (below it), measured together: laid out from a down to b
    func linesDown(from a: Int, to b: Int) -> (CGFloat, CGFloat)? {
        guard a <= b, let loc = lineLoc(a), let d = current else { return nil }
        let st = text.tcs.documentRange.location, o = text.textContainerOrigin.y
        var ya: CGFloat?, yb: CGFloat?
        text.tlm.enumerateTextLayoutFragments(from: loc, options: [.ensuresLayout]) { f in
            let l = d.lineIndex(forOffset: self.text.tcs.offset(from: st, to: f.rangeInElement.location))
            if l == a { ya = f.layoutFragmentFrame.minY + o }
            if l >= b { if l == b { yb = f.layoutFragmentFrame.minY + o }; return false }
            return true
        }
        guard let ya, let yb else { return nil }
        return (ya, yb)
    }
    /// a scenario's reading (T-FO-16): the lines laid out in the whole page (later-a: counted from the head, so that a
    /// layout from the head shows even when the top line seen moves past what it laid out)
    func laidCount() -> Int {
        var n = 0
        text.tlm.enumerateTextLayoutFragments(from: text.tcs.documentRange.location, options: []) { f in
            if f.state == .layoutAvailable { n += 1 }
            return true
        }
        return n
    }

    func followView() -> FollowView? {
        guard let d = current, specOn == nil, !d.fileLine.isEmpty else { return nil }
        let vis = scroll.contentView.bounds
        let r = text.selectedRange()
        func at(_ o: Int) -> (Int, Int)? {
            let l = d.lineIndex(forOffset: o)
            guard l < d.fileLine.count, d.fileLine[l] > 0 else { return nil }
            return (Int(d.fileLine[l]), o - Int(d.lineStarts[l]))
        }
        var sel: (Int, Int, Int, Int)?
        if let a = at(r.location), let b = at(NSMaxRange(r)) { sel = (a.0, a.1, b.0, b.1) }
        if vis.minY <= 0 { return FollowView(top: true, fileLine: 0, off: 0, y: 0, x: vis.minX, sel: sel) }
        let frames = text.lineFrames(in: vis)
        for (l, y, h, _) in frames where y + h > vis.minY && l < d.fileLine.count && d.fileLine[l] > 0 {
            return FollowView(top: false, fileLine: Int(d.fileLine[l]), off: y - vis.minY, y: vis.minY, x: vis.minX, sel: sel)
        }
        // nothing numbered in sight: the next numbered line below it, its height from the top line seen measured with
        // that line's in one layout (laid out from it down; the top line seen kept where the scroll had it, I13b)
        if let t = frames.first, let from = frames.last.map({ $0.0 + 1 }), from < d.fileLine.count,
           let l = (from..<d.fileLine.count).first(where: { d.fileLine[$0] > 0 }), let m = linesDown(from: t.0, to: l) {
            return FollowView(top: false, fileLine: Int(d.fileLine[l]), off: m.1 - m.0 + t.1 - vis.minY, y: vis.minY, x: vis.minX, sel: sel)
        }
        return FollowView(top: false, fileLine: 0, off: 0, y: vis.minY, x: vis.minX, sel: sel)     // none below: the same scroll
    }

    /// the page rebuilt: the caret and the selection put back by their file lines (else none, the caret at the start of
    /// the kept line), then the scroll alone: the kept line (its number, else the first larger one, else the last line)
    /// at the same height; the top stays the top. goTo's 30 % and its caret are not used
    func followRestore(_ v: FollowView) {
        guard let d = current, specOn == nil, d.lineCount > 0 else { return }
        func line(_ n: Int) -> Int? { d.fileLine.firstIndex { Int($0) >= n } }
        func exact(_ n: Int, _ col: Int) -> Int? {
            guard let l = d.fileLine.firstIndex(where: { Int($0) == n }) else { return nil }
            return Int(d.lineStarts[l]) + min(col, d.lineRange(l).length)
        }
        let anchor = v.fileLine > 0 ? (line(v.fileLine) ?? d.lineCount - 1) : (v.top ? (d.fileLine.firstIndex { $0 > 0 } ?? 0) : nil)
        var range: NSRange?
        if let s = v.sel, let a = exact(s.0, s.1), let b = exact(s.2, s.3), b >= a { range = NSRange(location: a, length: b - a) }
        let caretLine = anchor ?? d.lineIndex(forOffset: 0)
        text.setSelectedRange(range ?? NSRange(location: Int(d.lineStarts[min(caretLine, d.lineCount - 1)]), length: 0))
        putLine(v.top || v.fileLine <= 0 ? nil : anchor, off: v.off, at: NSPoint(x: v.x, y: v.top ? 0 : v.y))
    }
    /// display line l put with its top off below the top of what is shown; l nil: the scroll p (its x in both).
    /// The scroll put, the viewport laid out there; TextKit 2 may move the scroll as it lays out a viewport far from the
    /// last one (its estimate of where it is), so the place is measured again and put once more when it moved. The line
    /// laid out where it is (lineTopAt), not from the head (I13b 6)
    func putLine(_ l: Int?, off: CGFloat, at p: NSPoint) {
        func put() {
            let y = l.flatMap { lineTopAt($0) }.map { $0 - off } ?? p.y
            let maxY = max(0, text.frame.height - scroll.contentView.bounds.height)      // after the layout it asked
            let maxX = max(0, text.frame.width - scroll.contentView.bounds.width)
            let to = NSPoint(x: min(max(0, p.x), maxX), y: min(maxY, max(0, y)))
            scroll.contentView.scroll(to: to)
            scroll.reflectScrolledClipView(scroll.contentView)
            text.tlm.textViewportLayoutController.layoutViewport()
        }
        put()
        if let l, let t = fragTop(l), abs(t - off - scroll.contentView.bounds.minY) > 0.5 { put() }
        colorVisible()
    }
    /// the display line at the top of what is shown, and its top below it (negative: partly above), for putLine
    func topLine() -> (line: Int, off: CGFloat)? {
        let vis = scroll.contentView.bounds
        return text.lineFrames(in: vis).first { $0.1 + $0.2 > vis.minY }.map { ($0.0, $0.1 - vis.minY) }
    }

    /// first visible column (1-based) when scrolled sideways, else nil
    var scrolledColumn: Int? {
        let x = scroll.contentView.bounds.origin.x
        return x > 1 ? Int(x / Fonts.charW) + 1 : nil
    }

    func scrollBy(cols: Int) {
        if let s = specOn { s.horizontal(cols > 0); return }
        hideLineLayer()
        var o = scroll.contentView.bounds.origin
        o.x = max(0, o.x + CGFloat(cols) * Fonts.charW)
        scroll.contentView.scroll(to: o); scroll.reflectScrolledClipView(scroll.contentView)
    }
    func scrollToLineStart() {
        hideLineLayer()
        guard let doc = current else { return }
        let r = doc.lineRange(text.caretLine)
        text.setSelectedRange(NSRange(location: r.location, length: 0))
        text.scrollRangeToVisible(NSRange(location: r.location, length: 0))
    }
    /// `$`: only the caret line is shown from further right, up to its end (the "… +N 文字" marker of a cut line);
    /// every other row stays at column 1. Wrapped documents have nothing to the right.
    func scrollToLineEnd() {
        guard let doc = current, !doc.wrap else { return }
        let l = text.caretLine
        let lr = doc.lineRange(l)
        let s = (doc.text as NSString).substring(with: lr)
        let chars = Array(s)
        let full = scroll.contentView.frame.width - 16
        var total: CGFloat = 0
        for c in chars { total += adv(c); if total > full { break } }
        guard total > full else { hideLineLayer(); return }       // the line fits: nothing to show
        let avail = scroll.contentView.frame.width - 18 - 14
        var w: CGFloat = 0, a = chars.count
        while a > 0 { let cw = adv(chars[a - 1]); if w + cw > avail { break }; w += cw; a -= 1 }
        // colours of the whole line (lexer + extra), then the tail from `a`
        let (sp, _) = Lexer.spans(s, lang: doc.lang, special: l < doc.special.count ? doc.special[l] : false, kind: doc.kind[l])
        let m = NSMutableAttributedString(string: s, attributes: [.font: Fonts.code, .foregroundColor: Pal.fg])
        for (r, c) in sp + (doc.lineColors[l] ?? []) where r.location != NSNotFound && r.length > 0 && NSMaxRange(r) <= m.length {
            m.addAttribute(.foregroundColor, value: c, range: r)
        }
        let a16 = String(chars[0..<a]).utf16.count
        lineLayer.text = m.attributedSubstring(from: NSRange(location: a16, length: m.length - a16))
        // columns: a cut line counts its removed characters too
        var real = chars.count, all = chars.count
        if let removed = doc.cut[Int32(l)] {
            let marker = "  … +\(grouped(Int(removed))) 文字"
            real = chars.count - marker.count
            all = real + Int(removed)
        }
        layerCols = (a + 1, max(a + 1, real), all)
        layerLine = l
        lineLayer.needsDisplay = true
        positionLineLayer()
    }

    func hideLineLayer() {
        guard layerLine != nil else { return }
        layerLine = nil; layerCols = nil
        lineLayer.isHidden = true
        controller?.updateStatus()
    }

    func positionLineLayer() {
        guard let l = layerLine else { lineLayer.isHidden = true; return }
        guard let f = text.lineFrames(in: text.visibleRect).first(where: { $0.0 == l }) else { lineLayer.isHidden = true; return }
        let y = convert(NSPoint(x: 0, y: f.1), from: text).y
        lineLayer.frame = NSRect(x: gutter.ruleThickness, y: y, width: scroll.contentView.frame.width, height: Fonts.lineH)
        lineLayer.isHidden = false
    }

    /// the breadcrumb under the tabs: for a file, where the caret is; for a diff, the path and the key of the hunk
    func updateCrumb() {
        if let d = current, d.isVerify, let s = specOn {
            let lead = d.visual?.crumbLead ?? [], segs = s.crumb
            // 11 5h.5: a board with nothing selected: the lead's last word is the strong part ("会員登録 › 構成図")
            if segs.isEmpty, let last = lead.last { crumb.set(lead: Array(lead.dropLast()), segs: [last]) } else { crumb.set(lead: lead, segs: segs) }
            return
        }
        guard let d = current, !d.rel.isEmpty, !(d.tag.isEmpty && d.lang == .plain && !d.isDiff) else { crumb.set(lead: [], segs: ["—"]); return }
        if let s = specOn { crumb.set(lead: [], segs: s.crumb); return }
        let l = text.caretLine
        if d.isDiff {
            // a diff: the path is already in the tab and the status bar; the crumb says which view and where in it
            // ("まとめ › guideVideo", "時系列 2/3 › guideVideo"); above the first hunk, the first hunk's key
            let i = d.hunkLines.lastIndex(where: { $0 <= l }) ?? (d.hunkLines.isEmpty ? nil : 0)
            var view: String
            switch d.diffKind {
            case .net: view = "まとめ" + (d.hunkLines.count > 1 ? " \((i ?? 0) + 1)/\(d.hunkLines.count)" : "")
            case .steps:
                let e = i.flatMap { $0 < d.hunkEdits.count ? d.hunkEdits[$0].first : nil }
                view = "時系列" + (e.map { " \($0 + 1)/\(d.edits.count)" } ?? "")
            case .step: view = "時系列 \((d.stepIndex ?? 0) + 1)/\(d.edits.count) だけ"
            case .change: view = "変更の差分" + (d.hunkLines.count > 1 ? " \((i ?? 0) + 1)/\(d.hunkLines.count)" : "")
            default: view = "git 差分" + (d.hunkLines.count > 1 ? " \((i ?? 0) + 1)/\(d.hunkLines.count)" : "")
            }
            var segs = [view]
            if let i, i < d.hunkKeys.count, !d.hunkKeys[i].isEmpty { segs.append(d.hunkKeys[i]) }
            crumb.set(lead: [], segs: segs)
            return
        }
        crumb.set(lead: [], segs: crumbFor(d, line: l))
    }

    func pageScroll(toEnd: Bool) {
        if let s = specOn { s.edge(toEnd); return }
        guard let doc = current else { return }
        goTo(displayLine: toEnd ? doc.lineCount - 1 : 0)
    }

    /// 03 15.11 (page.halfDown, page.halfUp): the text half of what is shown down (1) or up (-1), as vim's Ctrl-D and
    /// Ctrl-U; 15.12 (page.down, page.up; whole): what is shown but for two rows, as Emacs' Ctrl-V. The caret goes to the
    /// line now at its height in the window (a line wrapped takes several rows, so it is not counted in lines); a caret out
    /// of sight (the wheel) counts as at the edge it is past. At an end, where the text moves less, it goes on by the rest,
    /// to the first or last line
    func turnPage(_ d: Int, whole: Bool) {
        if let s = specOn { s.canvas.turnPage(d, whole: whole); return }
        guard let doc = current else { return }
        hideLineLayer()
        text.tlm.textViewportLayoutController.layoutViewport()       // a scrollRangeToVisible not laid out yet moves first
        let clip = scroll.contentView, from = clip.bounds.minY
        let shown = clip.bounds.height / Fonts.lineH
        let by = CGFloat(max(1, whole ? Int(shown) - 2 : Int(shown / 2)) * d) * Fonts.lineH
        // the lines in sight; the empty line after the last newline, which is in the fragment of the line above it, too
        func lines() -> [(Int, CGFloat)] {
            let l = text.lineFrames(in: clip.bounds), out = l.map { ($0.0, $0.1) }, end = doc.lineCount - 1
            guard let f = l.last, f.0 == end - 1, doc.lineRange(end).length == 0, f.1 + f.2 - Fonts.lineH <= clip.bounds.maxY else { return out }
            return out + [(end, f.1 + f.2 - Fonts.lineH)]
        }
        // the heights in the window the caret may have: of the first and the last line whose first row is whole in it (the
        // top, when a line of many rows goes on over it)
        let caret = text.caretLine, before = lines(), edge = max(0, clip.bounds.height - Fonts.lineH)
        let rows = before.map { $0.1 - from }.filter { $0 >= 0 && $0 <= edge }, hi = rows.last ?? edge
        let lo = rows.first.map { $0 > Fonts.lineH ? 0 : $0 } ?? 0
        let at = before.first { $0.0 == caret }.map { min(hi, max(lo, $0.1 - from)) } ?? (caret < (before.first?.0 ?? 0) ? lo : hi)
        let to = min(max(0, text.frame.height - clip.bounds.height), max(0, from + by))
        clip.scroll(to: NSPoint(x: 0, y: to))
        scroll.reflectScrolledClipView(clip)
        text.tlm.textViewportLayoutController.layoutViewport()
        let y = clip.bounds.minY + at + by - (to - from) + 1, after = lines()
        var l = (after.last { $0.1 <= y } ?? after.first)?.0 ?? caret
        // a line over the top of which no whole row is left in sight: the one under it
        if after.count > 1, l == after[0].0, after[0].1 < clip.bounds.minY, after[1].1 - clip.bounds.minY <= Fonts.lineH { l = after[1].0 }
        if l == caret, to == from { l = max(0, min(doc.lineCount - 1, caret + d)) }      // at an end, in a line of many rows
        text.setSelectedRange(NSRange(location: Int(doc.lineStarts[l]), length: 0))
    }

    /// step page by page to the end (every page gets laid out and drawn), then back to the top
    func scrollThrough(done: @escaping () -> Void) {
        let clip = scroll.contentView
        var stuck = 0
        Timer.scheduledTimer(withTimeInterval: 0.004, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            let maxY = max(0, self.text.frame.height - clip.bounds.height)
            let y = min(clip.bounds.origin.y + clip.bounds.height, maxY)
            clip.scroll(to: NSPoint(x: 0, y: y)); self.scroll.reflectScrolledClipView(clip)
            self.text.tlm.textViewportLayoutController.layoutViewport()
            if y >= maxY - 0.5 { stuck += 1 } else { stuck = 0 }
            if stuck >= 4 { t.invalidate(); done() }
        }
    }
}
