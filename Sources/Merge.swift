import AppKit

// v2: the parts taken over from the terminal form (MERGE.md, AppKit items 1–13), kept in one file.

// MARK: - word-level diff: token LCS, and each deleted line paired with its most similar added line

/// tokens in UTF-16 offsets: runs of [A-Za-z0-9_], runs of spaces, every other character alone (a CJK character is a word)
func wordTokens(_ x: [UInt16]) -> [(Int, Int)] {
    var v: [(Int, Int)] = []
    v.reserveCapacity(x.count / 2)
    @inline(__always) func cls(_ c: UInt16) -> Int {
        ((c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95) ? 1 : ((c == 32 || c == 9) ? 2 : 0)
    }
    var i = 0
    while i < x.count {
        let k = cls(x[i])
        var e = i + 1
        if k == 0 { if x[i] >= 0xD800 && x[i] < 0xDC00 && e < x.count { e += 1 } }
        else { while e < x.count && cls(x[e]) == k { e += 1 } }
        v.append((i, e))
        i = e
    }
    return v
}

@inline(__always) func isBlank(_ s: ArraySlice<UInt16>) -> Bool { s.allSatisfy { $0 == 32 || $0 == 9 } }

/// Changed ranges of `a` and `b` (UTF-16, token LCS) and how alike the two are (0…1: kept characters of both / all
/// characters of both). nil when the token table would pass 200,000 cells (lines up to about 2,000 characters fit).
func tokenDiff(_ a: String, _ b: String) -> ([NSRange], [NSRange], Double)? {
    let x = Array(a.utf16), y = Array(b.utf16)
    let ta = wordTokens(x), tb = wordTokens(y)
    let n = ta.count, m = tb.count
    if n == 0 || m == 0 || n * m > 200_000 { return nil }
    var ids: [ArraySlice<UInt16>: Int32] = [:]
    func id(_ s: ArraySlice<UInt16>) -> Int32 { if let v = ids[s] { return v }; let v = Int32(ids.count); ids[s] = v; return v }
    let ia = ta.map { id(x[$0.0..<$0.1]) }, ib = tb.map { id(y[$0.0..<$0.1]) }
    let w = m + 1
    var dp = [UInt16](repeating: 0, count: (n + 1) * w)
    for i in stride(from: n - 1, through: 0, by: -1) {
        for j in stride(from: m - 1, through: 0, by: -1) {
            dp[i * w + j] = ia[i] == ib[j] ? dp[(i + 1) * w + j + 1] &+ 1 : max(dp[(i + 1) * w + j], dp[i * w + j + 1])
        }
    }
    var ka = [Bool](repeating: false, count: n), kb = [Bool](repeating: false, count: m)
    var i = 0, j = 0
    while i < n && j < m {
        if ia[i] == ib[j] { ka[i] = true; kb[j] = true; i += 1; j += 1 }
        else if dp[(i + 1) * w + j] >= dp[i * w + j + 1] { i += 1 } else { j += 1 }
    }
    var same = 0
    for k in 0..<n where ka[k] { same += ta[k].1 - ta[k].0 }
    for k in 0..<m where kb[k] { same += tb[k].1 - tb[k].0 }
    let total = x.count + y.count
    let sim = total == 0 ? 1 : Double(same) / Double(total)
    func ranges(_ t: [(Int, Int)], _ keep: [Bool], _ s: [UInt16]) -> [NSRange] {
        var v: [(Int, Int)] = []
        for (k, r) in t.enumerated() {
            if keep[k] {
                // a single space between two changed words stays inside the mark
                if isBlank(s[r.0..<r.1]), k + 1 < t.count, !keep[k + 1], let l = v.last, l.1 == r.0 { v[v.count - 1].1 = r.1 }
                continue
            }
            if let l = v.last, l.1 == r.0 { v[v.count - 1].1 = r.1 } else { v.append(r) }
        }
        return v.filter { !isBlank(s[$0.0..<$0.1]) }.map { NSRange(location: $0.0, length: $0.1 - $0.0) }
    }
    return (ranges(ta, ka, x), ranges(tb, kb, y), sim)
}

/// fallback for very long lines: the changed middle between the common head and tail
func prefixSuffix(_ a: String, _ b: String) -> ([NSRange], [NSRange]) {
    let x = Array(a.utf16), y = Array(b.utf16)
    var p = 0; while p < x.count, p < y.count, x[p] == y[p] { p += 1 }
    var s = 0; while s < x.count - p, s < y.count - p, x[x.count - 1 - s] == y[y.count - 1 - s] { s += 1 }
    func one(_ len: Int) -> [NSRange] { len - p - s > 0 ? [NSRange(location: p, length: len - p - s)] : [] }
    return (one(x.count), one(y.count))
}

/// Each deleted line of a run is paired with the most similar added line after the previous pair (all of them when
/// the run is at most 400 pairs, else the one at the same place); a pair is kept when at least 45 % alike, so a moved
/// paragraph finds its new place and a rewritten line gets no word marks.
func pairWords(_ dels: [String], _ adds: [String]) -> [(d: Int, a: Int, rd: [NSRange], ra: [NSRange])] {
    let k = dels.count, m = adds.count
    guard k > 0, m > 0 else { return [] }
    var out: [(d: Int, a: Int, rd: [NSRange], ra: [NSRange])] = []
    var next = 0
    let lens = adds.map { $0.utf16.count }
    for di in 0..<k {
        let cand: [Int] = k * m <= 400 ? Array(next..<m) : ((di >= next && di < m) ? [di] : [])
        let ld = dels[di].utf16.count
        var best: (Double, Int, [NSRange], [NSRange])?
        for j in cand {
            // the best possible score of this pair cannot reach the bar: skip the table
            if 2 * Double(min(ld, lens[j])) / Double(max(1, ld + lens[j])) < 0.45 { continue }
            let r = tokenDiff(dels[di], adds[j]) ?? { let (a, b) = prefixSuffix(dels[di], adds[j]); return (a, b, 0.5) }()
            if best == nil || r.2 > best!.0 { best = (r.2, j, r.0, r.1) }
        }
        if let b = best, b.0 >= 0.45 { out.append((di, b.1, b.2, b.3)); next = b.1 + 1 }
    }
    return out
}

// MARK: - the key or declaration a line names, and the one a hunk sits under

func indentOf<S: StringProtocol>(_ s: S) -> Int { s.prefix { $0 == " " || $0 == "\t" }.count }

/// "introText" for `introText: |`, "notes" for `"notes": …`, "onLoginTap()" for `func onLoginTap()`, a heading in Markdown
func lineKey(_ lang: Lang, _ s: String) -> String? {
    let t = s.drop { $0 == " " || $0 == "\t" }
    switch lang {
    case .yaml:
        if t.hasPrefix("#") || t.hasPrefix("- ") { return nil }
        guard let c = t.firstIndex(of: ":") else { return nil }
        let k = t[..<c].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        let rest = t[t.index(after: c)...]
        if k.isEmpty || k.contains(" ") || !(rest.isEmpty || rest.hasPrefix(" ")) { return nil }
        return k
    case .json:
        guard t.hasPrefix("\"") else { return nil }
        let r = t.dropFirst()
        guard let e = r.firstIndex(of: "\"") else { return nil }
        return r[r.index(after: e)...].drop(while: { $0 == " " }).hasPrefix(":") ? String(r[..<e]) : nil
    case .markdown:
        guard t.hasPrefix("#") else { return nil }
        let h = t.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
        return h.isEmpty ? nil : h
    case .swift, .kotlin, .ts, .python:
        for kw in ["func ", "fun ", "def ", "function ", "class ", "struct ", "enum ", "extension ", "protocol ", "object ", "interface "] {
            guard let r = t.range(of: kw) else { continue }
            if r.lowerBound > t.startIndex, !t[t.index(before: r.lowerBound)].isWhitespace { continue }
            let name = t[r.upperBound...].prefix { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "." }
            if name.isEmpty { continue }
            return ["func ", "fun ", "def ", "function "].contains(kw) ? name + "()" : String(name)
        }
        return nil
    case .plain: return nil
    }
}

/// The nearest enclosing key of a hunk's first changed line: the line itself (data files), else the closest key line
/// above it with less indent (any declaration above, for code). `above(k)` gives the k-th line above, nil past the top.
func hunkKey(_ lang: Lang, first: String, above: (Int) -> String?) -> String {
    let code = [.swift, .kotlin, .ts, .python, .markdown].contains(lang)
    if !code || lang == .markdown, let k = lineKey(lang, first) { return k }
    let want = first.trimmingCharacters(in: .whitespaces).isEmpty ? Int.max : indentOf(first)
    var k = 1
    while k <= 4000, let t = above(k) {
        k += 1
        if t.trimmingCharacters(in: .whitespaces).isEmpty { continue }
        if code || indentOf(t) < want, let key = lineKey(lang, t) { return key }
    }
    return ""
}

// MARK: - structure breadcrumb (computed when the caret stops; nothing is kept between calls)

/// the UTF-8 bytes of a document's text (no copy for a native string)
func withDocBytes<R>(_ d: CodeDoc, _ body: (UnsafeBufferPointer<UInt8>) -> R) -> R {
    if let r = d.text.utf8.withContiguousStorageIfAvailable(body) { return r }
    let a = Array(d.text.utf8)
    return a.withUnsafeBufferPointer(body)
}

/// JSON: the enclosing objects of `target` as "Type#id" (layouts) or their keys (specs), plus the key on the line itself
func crumbJSON(_ d: CodeDoc, line target: Int) -> [String] {
    struct F { var obj: Bool; var key: String?; var ty: String?; var id: String? }
    return withDocBytes(d) { b -> [String] in
        let n = b.count
        var stack: [F] = []
        var pending: String?
        var snap: [F]?
        var ownKey: String?
        var line = 0
        var skip = !d.kind.isEmpty && d.kind[0] != LK.code
        var i = 0
        func lineEnded() -> Bool {
            if line == target { snap = stack; return stack.isEmpty }
            guard var s = snap, line > target else { return false }
            for k in 0..<min(s.count, stack.count) {
                if s[k].ty == nil { s[k].ty = stack[k].ty }
                if s[k].id == nil { s[k].id = stack[k].id }
            }
            snap = s
            return s.allSatisfy { !$0.obj || $0.ty != nil }
        }
        scan: while i < n {
            let c = b[i]
            if c == 10 {
                if lineEnded() { break scan }
                line += 1
                if line > target + 300 { break }
                if let s = snap, stack.count < s.count || stack.isEmpty { break }
                skip = line < d.kind.count && d.kind[line] != LK.code
                i += 1; continue
            }
            if skip { i += 1; continue }
            if c == 34 {
                let st = i + 1
                var j = st
                while j < n, b[j] != 34, b[j] != 10 { if b[j] == 92 { j += 1 }; j += 1 }
                let s = String(decoding: UnsafeBufferPointer(rebasing: b[st..<min(j, n)]), as: UTF8.self)
                let closed = j < n && b[j] == 34
                var k = closed ? j + 1 : j
                while k < n, b[k] == 32 || b[k] == 9 { k += 1 }
                if closed, k < n, b[k] == 58 {
                    if line == target && ownKey == nil && snap == nil { ownKey = s }
                    pending = s; i = k + 1; continue
                }
                if let pk = pending, !stack.isEmpty, stack[stack.count - 1].obj {
                    if pk == "type" && stack[stack.count - 1].ty == nil { stack[stack.count - 1].ty = s }
                    else if pk == "id" && stack[stack.count - 1].id == nil { stack[stack.count - 1].id = s }
                }
                pending = nil
                i = closed ? j + 1 : j
                continue
            }
            switch c {
            case 123, 91: stack.append(F(obj: c == 123, key: pending)); pending = nil
            case 125, 93: if !stack.isEmpty { stack.removeLast() }; pending = nil
            case 44: pending = nil
            default: break
            }
            i += 1
        }
        if snap == nil && line == target { snap = stack }
        var out: [String] = []
        for f in snap ?? [] {
            if let t = f.ty, let id = f.id { out.append("\(t)#\(id)") }
            else if let t = f.ty { out.append(t) }
            else if let k = f.key, k != "child", k != "children" { out.append(k) }
        }
        if let k = ownKey, out.last != k { out.append("「\(k)」") }
        return out
    }
}

/// what a `{` opens, from the statement before it: a declaration, init, or a UI call such as `Column(` / `VStack(`
func blockLabel(_ lang: Lang, _ stmt: String) -> String? {
    let t = stmt.trimmingCharacters(in: .whitespacesAndNewlines)
    if t.isEmpty { return nil }
    if let k = lineKey(lang, t) { return k }
    if t.hasPrefix("init") || t.contains(" init(") || t.contains(" init<") { return "init()" }
    let last = (t.components(separatedBy: "  ").last ?? t).trimmingCharacters(in: .whitespaces)
    let name = String(last.drop { $0 == "." }.prefix { $0.isLetter || $0.isNumber || $0 == "_" })
    if let f = name.first, f.isASCII, f.isUppercase, name != "Modifier", name != "Text" { return name }
    return nil
}

/// Swift / Kotlin / TS: the enclosing declarations and UI calls of `target` (one pass from the top of the file)
func crumbCode(_ d: CodeDoc, line target: Int) -> [String] {
    let lang = d.lang
    return withDocBytes(d) { b -> [String] in
        let n = b.count
        var stack: [String?] = []
        var stmt: [UInt8] = []
        stmt.reserveCapacity(420)
        var inBlock = false, lineComment = false
        var line = 0, i = 0
        var skip = !d.kind.isEmpty && d.kind[0] != LK.code
        while i < n && line <= target {
            let c = b[i]
            if c == 10 {
                lineComment = false
                if stmt.count < 400 { stmt.append(32); stmt.append(32) }
                line += 1
                skip = line < d.kind.count && d.kind[line] != LK.code
                i += 1; continue
            }
            if skip || lineComment { i += 1; continue }
            if inBlock { if c == 42, i + 1 < n, b[i + 1] == 47 { inBlock = false; i += 2 } else { i += 1 }; continue }
            if c == 47, i + 1 < n, b[i + 1] == 47 { lineComment = true; i += 2; continue }
            if c == 47, i + 1 < n, b[i + 1] == 42 { inBlock = true; i += 2; continue }
            if c == 34 || (c == 39 && lang != .swift) || (c == 96 && lang == .ts) {
                var j = i + 1
                while j < n, b[j] != c, b[j] != 10 { if b[j] == 92 { j += 1 }; j += 1 }
                if stmt.count < 400 { stmt.append(34); stmt.append(34) }
                i = (j < n && b[j] == c) ? j + 1 : j
                continue
            }
            switch c {
            case 123: stack.append(blockLabel(lang, String(decoding: stmt, as: UTF8.self))); stmt.removeAll(keepingCapacity: true)
            case 125: if !stack.isEmpty { stack.removeLast() }; stmt.removeAll(keepingCapacity: true)
            case 59: stmt.removeAll(keepingCapacity: true)
            default: if stmt.count < 400 { stmt.append(c) }
            }
            i += 1
        }
        return stack.compactMap { $0 }
    }
}

/// YAML / Python: the key lines (def / class) above `target` with less indent each, plus the line's own key
func crumbIndent(_ d: CodeDoc, line target: Int) -> [String] {
    let ns = d.text as NSString
    let cur = ns.substring(with: d.lineRange(target))
    var out: [String] = []
    let inBlock = { (i: Int) in i < d.special.count && d.special[i] }
    if !inBlock(target), let k = lineKey(d.lang, cur) { out.append(k) }
    var want = cur.trimmingCharacters(in: .whitespaces).isEmpty ? Int.max : indentOf(cur)
    var k = target - 1, steps = 0
    while k >= 0 && want > 0 && steps < 4000 {
        steps += 1
        let i = k; k -= 1
        guard d.kind[i] == LK.code, !inBlock(i) else { continue }
        let t = ns.substring(with: d.lineRange(i))
        if t.trimmingCharacters(in: .whitespaces).isEmpty { continue }
        let ind = indentOf(t)
        if ind < want, let key = lineKey(d.lang, t) { out.insert(key, at: 0); want = ind }
    }
    return out
}

/// Markdown: the headings above, each of a higher level than the last
func crumbMarkdown(_ d: CodeDoc, line target: Int) -> [String] {
    let ns = d.text as NSString
    var out: [String] = []
    var level = Int.max
    var k = target
    while k >= 0 && level > 1 && target - k < 4000 {
        let t = ns.substring(with: d.lineRange(k)); k -= 1
        guard t.hasPrefix("#") else { continue }
        let lv = t.prefix { $0 == "#" }.count
        if lv < level, let h = lineKey(.markdown, t) { out.insert(h, at: 0); level = lv }
    }
    return out
}

func crumbFor(_ d: CodeDoc, line: Int) -> [String] {
    guard line >= 0, line < d.lineCount, !d.isDiff else { return [] }
    switch d.lang {
    case .json: return crumbJSON(d, line: line)
    case .swift, .kotlin, .ts: return crumbCode(d, line: line)
    case .yaml, .python: return crumbIndent(d, line: line)
    case .markdown: return crumbMarkdown(d, line: line)
    case .plain: return []
    }
}

// MARK: - views

/// the row under the tabs: where the caret is ("… › View#login_form_container › View#sign_in_button › 「onClick」")
final class CrumbBar: NSView {
    var lead: [String] = []          // dim leading segments
    var segs: [String] = ["—"]
    /// a generated or pretty-printed file's banner ("生成ファイル — 元: layouts/login.json (3 で開く)"), right-aligned
    /// in this row, so such a file has one chrome row above the code, not two
    var note: String?
    var noteColor: NSColor = Pal.gen
    override var isFlipped: Bool { true }
    func set(lead: [String], segs: [String]) {
        if lead == self.lead && segs == self.segs { return }
        self.lead = lead; self.segs = segs; needsDisplay = true
    }
    func setNote(_ s: String?, color: NSColor) {
        if s == note && color == noteColor { return }
        note = s; noteColor = color; needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        Pal.bg.setFill(); bounds.fill()
        Pal.chromeLine.setFill(); NSRect(x: 0, y: bounds.height - 0.5, width: bounds.width, height: 0.5).fill()
        var right = bounds.width - 12
        if let n = note {
            let a = attr(n, noteColor, NSFont.systemFont(ofSize: 11.5))
            let sz = a.size()
            let w = min(sz.width, bounds.width * 0.62)
            let r = NSRect(x: bounds.width - 10 - w - 16, y: 2, width: w + 16, height: bounds.height - 4.5)
            Pal.bgGen.setFill(); NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4).fill()
            Pal.chromeLine.setStroke(); let p = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4); p.lineWidth = 0.5; p.stroke()
            a.draw(with: NSRect(x: r.minX + 8, y: (bounds.height - sz.height) / 2, width: w, height: sz.height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            right = r.minX - 12
        }
        if lead.isEmpty && segs == ["—"] { return }      // a message page: no structure to show
        let all = lead.map { ($0, true) } + segs.map { ($0, false) }
        if all.isEmpty { return }                        // the top of a file: nothing encloses the caret
        let font = NSFont.systemFont(ofSize: 12)
        let bold = NSFont.systemFont(ofSize: 12, weight: .semibold)
        func make(_ items: [(String, Bool)]) -> NSAttributedString {
            let m = NSMutableAttributedString()
            for (i, (s, dim)) in items.enumerated() {
                m.add(i == 0 ? "› " : "  ›  ", Pal.comment, font)
                let last = i == items.count - 1
                m.add(s, dim ? Pal.comment : Pal.fg, last ? bold : font)
            }
            return m
        }
        // collapse from the left: the innermost parts stay
        var items = all
        var a = make(items)
        let avail = right - 12
        while a.size().width > avail && items.count > 2 {
            if items[0].0 == "…" { items.remove(at: 1) } else { items[0] = ("…", true) }
            a = make(items)
        }
        a.draw(with: NSRect(x: 12, y: (bounds.height - a.size().height) / 2, width: max(10, avail), height: a.size().height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}

/// `$` on a long line: only the caret line is shown from further right; every other row stays at column 1
final class LineLayer: NSView {
    var text: NSAttributedString?
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        Pal.bgCur.setFill(); bounds.fill()
        ("‹" as NSString).draw(at: NSPoint(x: 4, y: 1), withAttributes: [.font: Fonts.codeBold, .foregroundColor: Pal.comment])
        text?.draw(at: NSPoint(x: 18, y: (Fonts.lineH - 16) / 2 - 0.5))
    }
}

/// the mode tabs in the header, each with its key dimmed ("ツリー t")
final class ModeTabs: NSView {
    var selected = 0 { didSet { if selected != oldValue { needsDisplay = true } } }
    var onPick: ((Int) -> Void)?
    private let items: [(String, KeyAction)] = [("ツリー", .modeTree), ("画面", .modeScreens), ("変更", .modeChanges)]
    private var rects: [NSRect] = []
    override var isFlipped: Bool { true }
    func label(_ i: Int) -> NSAttributedString {
        let m = NSMutableAttributedString()
        m.add(items[i].0, i == selected ? Pal.fg : Pal.comment, i == selected ? Fonts.uiBold : Fonts.ui)
        if let k = KeyText.k(items[i].1) { m.add(" " + k, Pal.lineNo, Fonts.uiMono) }
        return m
    }
    var fittingWidth: CGFloat { (0..<items.count).reduce(0) { $0 + label($1).size().width + 24 } + 4 }
    override func draw(_ dirtyRect: NSRect) {
        rects = []
        var x: CGFloat = 0
        for i in 0..<items.count {
            let l = label(i)
            let w = l.size().width + 24
            let r = NSRect(x: x, y: 2, width: w, height: bounds.height - 4)
            if i == selected { Pal.chip.setFill(); NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).fill() }
            l.draw(at: NSPoint(x: r.minX + 12, y: r.midY - l.size().height / 2))
            rects.append(r)
            x += w + 2
        }
    }
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let i = rects.firstIndex(where: { $0.contains(p) }) { onPick?(i) }
    }
}

/// right-aligned column titles of an overlay list (the switcher's 作業中 / 回答・許可 / 待機)
let overlayColW: CGFloat = 70

final class ColHead: NSView {
    var titles: [String] = []
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        for (i, t) in titles.enumerated() {
            let a = attr(t, Pal.comment, Fonts.uiSmall)
            let right = bounds.width - 10 - CGFloat(titles.count - 1 - i) * overlayColW
            a.draw(at: NSPoint(x: right - a.size().width, y: (bounds.height - a.size().height) / 2))
        }
    }
}
