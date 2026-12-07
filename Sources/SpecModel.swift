import AppKit

// The spec view: a screen spec (*.spec.json) or a component spec (*.component.json) read as a document, in the
// sections and order of the HTML doc, with an overview figure at its top (the flow from the user's actions to the
// API, and the transitions to other screens). One key (m) switches it with the raw JSON. Native drawing only
// (SpecCanvas.swift).
//
// Every item on the page carries the JSON line it came from, so the switch keeps the place both ways, and Enter goes
// to that line of the raw JSON. An item that names a VM method, a handler, a variable, a layout node, a file or a
// screen also carries that target, which `b` (the binding jump) opens.

func isSpecFile(_ rel: String) -> Bool { rel.hasSuffix(".spec.json") || rel.hasSuffix(".component.json") || isOpenAPICandidate(rel) }

// MARK: - JSON with line numbers (key order kept; JSONSerialization loses both)

final class JNode {
    enum K: UInt8 { case obj, arr, str, num, bool, null }
    let k: K
    /// 1-based line where the value starts; a member is placed at its key's line
    var line: Int
    var s = ""
    var keys: [String] = []
    var vals: [JNode] = []
    init(_ k: K, _ line: Int) { self.k = k; self.line = line }
    subscript(_ key: String) -> JNode? {
        guard k == .obj else { return nil }
        for (i, kk) in keys.enumerated() where kk == key { return vals[i] }
        return nil
    }
    var arr: [JNode] { k == .arr ? vals : [] }
    var str: String? { k == .str || k == .num || k == .bool ? s : nil }
    var present: Bool {
        switch k { case .obj, .arr: return !vals.isEmpty; case .null: return false; case .str: return !s.isEmpty; default: return true }
    }
    var members: [(String, JNode)] { Array(zip(keys, vals)) }
    /// something to show at some depth ({"clientSide": [], "serverSide": []} has nothing)
    var hasContent: Bool {
        switch k { case .obj, .arr: return vals.contains { $0.hasContent }; case .null: return false; case .str: return !s.isEmpty; default: return true }
    }
}

struct JReader {
    let b: [UInt8]
    var i = 0
    var line = 1
    init(_ d: Data) { b = [UInt8](d) }

    static func parse(_ d: Data) -> JNode? { var r = JReader(d); return r.value() }

    mutating func ws() {
        while i < b.count {
            let c = b[i]
            if c == 10 { line += 1 } else if c != 32 && c != 9 && c != 13 { return }
            i += 1
        }
    }

    mutating func value() -> JNode? {
        ws()
        guard i < b.count else { return nil }
        let ln = line
        switch b[i] {
        case 123:
            i += 1
            let n = JNode(.obj, ln)
            ws()
            if i < b.count, b[i] == 125 { i += 1; return n }
            while i < b.count {
                ws()
                let kl = line
                guard i < b.count, b[i] == 34, let key = string() else { return n }
                ws()
                guard i < b.count, b[i] == 58 else { return n }
                i += 1
                guard let v = value() else { return n }
                v.line = kl
                n.keys.append(key); n.vals.append(v)
                ws()
                if i < b.count, b[i] == 44 { i += 1; continue }
                if i < b.count, b[i] == 125 { i += 1 }
                return n
            }
            return n
        case 91:
            i += 1
            let n = JNode(.arr, ln)
            ws()
            if i < b.count, b[i] == 93 { i += 1; return n }
            while i < b.count {
                guard let v = value() else { return n }
                n.vals.append(v)
                ws()
                if i < b.count, b[i] == 44 { i += 1; continue }
                if i < b.count, b[i] == 93 { i += 1 }
                return n
            }
            return n
        case 34:
            guard let s = string() else { return nil }
            let n = JNode(.str, ln); n.s = s; return n
        default:
            let st = i
            while i < b.count, !(b[i] == 44 || b[i] == 125 || b[i] == 93 || b[i] == 32 || b[i] == 10 || b[i] == 13 || b[i] == 9) { i += 1 }
            let t = String(decoding: b[st..<i], as: UTF8.self)
            if t.isEmpty { i += 1; return nil }
            let n = JNode(t == "null" ? .null : (t == "true" || t == "false" ? .bool : .num), ln)
            n.s = t
            return n
        }
    }

    /// at a quote: the decoded string (escapes, \u with surrogate pairs)
    mutating func string() -> String? {
        i += 1
        var out = [UInt8]()
        func hex4() -> UInt32? {
            guard i + 4 < b.count else { return nil }
            var v: UInt32 = 0
            for k in 1...4 {
                let c = b[i + k]
                let d: UInt32
                switch c { case 48...57: d = UInt32(c - 48); case 65...70: d = UInt32(c - 55); case 97...102: d = UInt32(c - 87); default: return nil }
                v = v << 4 | d
            }
            return v
        }
        while i < b.count {
            let c = b[i]
            if c == 34 { i += 1; return String(decoding: out, as: UTF8.self) }
            if c == 92, i + 1 < b.count {
                let e = b[i + 1]
                switch e {
                case 110: out.append(10); i += 2
                case 116: out.append(9); i += 2
                case 114: i += 2
                case 98, 102: i += 2
                case 117:
                    guard var u = hex4() else { i += 2; continue }
                    i += 6
                    if u >= 0xD800 && u < 0xDC00, i + 1 < b.count, b[i] == 92, b[i + 1] == 117, let lo = hex4(), lo >= 0xDC00 && lo < 0xE000 {
                        u = 0x10000 + ((u - 0xD800) << 10) + (lo - 0xDC00); i += 6
                    }
                    if let sc = Unicode.Scalar(u) { out.append(contentsOf: Array(String(Character(sc)).utf8)) }
                default: out.append(e); i += 2
                }
                continue
            }
            if c == 10 { line += 1 }
            out.append(c); i += 1
        }
        return nil
    }
}

// MARK: - text styles of the spec view (dynamic colours: light and dark resolve at draw time)

enum SF {
    static let title = NSFont.systemFont(ofSize: 20, weight: .semibold)
    static let sub = NSFont.systemFont(ofSize: 14)
    static let h2 = NSFont.systemFont(ofSize: 16, weight: .semibold)
    static let h3 = NSFont.systemFont(ofSize: 13.5, weight: .semibold)
    static let h4 = NSFont.systemFont(ofSize: 13, weight: .semibold)
    static let body = NSFont.systemFont(ofSize: 13)
    static let bodyBold = NSFont.systemFont(ofSize: 13, weight: .semibold)
    static let small = NSFont.systemFont(ofSize: 11.5)
    static let smallBold = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
    static let mono = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    static let monoBold = NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold)
    static let monoBoldS = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .semibold)
    static let monoSmall = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
    static let chip = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
}

func sPara(_ spacing: CGFloat = 2.5, head: CGFloat = 0, first: CGFloat = 0, after: CGFloat = 0, tabs: [CGFloat] = [], mode: NSLineBreakMode = .byWordWrapping) -> NSParagraphStyle {
    let p = NSMutableParagraphStyle()
    p.lineSpacing = spacing; p.headIndent = head; p.firstLineHeadIndent = first; p.paragraphSpacing = after
    p.lineBreakMode = mode
    if !tabs.isEmpty { p.tabStops = tabs.map { NSTextTab(textAlignment: .left, location: $0) } }
    return p
}
let sBodyPara = sPara()
let sTightPara = sPara(1.5)

func sa(_ s: String, _ f: NSFont = SF.body, _ c: NSColor = Pal.fg, _ p: NSParagraphStyle = sBodyPara) -> NSMutableAttributedString {
    NSMutableAttributedString(string: s, attributes: [.font: f, .foregroundColor: c, .paragraphStyle: p])
}
extension NSMutableAttributedString {
    @discardableResult func put(_ s: String, _ f: NSFont = SF.body, _ c: NSColor = Pal.fg) -> NSMutableAttributedString {
        let p = length > 0 ? (attribute(.paragraphStyle, at: length - 1, effectiveRange: nil) as? NSParagraphStyle ?? sBodyPara) : sBodyPara
        append(NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: c, .paragraphStyle: p])); return self
    }
}

/// inline Markdown: **bold** and `code`
func mdInline(_ s: String, _ m: NSMutableAttributedString, font: NSFont, color: NSColor, para: NSParagraphStyle) {
    let bold = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
    let code = NSFont.monospacedSystemFont(ofSize: font.pointSize - 1, weight: .regular)
    var cur = ""
    var isBold = false, isCode = false
    func flush() {
        guard !cur.isEmpty else { return }
        m.append(NSAttributedString(string: cur, attributes: [.font: isCode ? code : (isBold ? bold : font), .foregroundColor: isCode ? Pal.string : color, .paragraphStyle: para]))
        cur = ""
    }
    var it = Array(s)
    if it.count > 4000 { it = Array(it.prefix(4000)) + Array("…") }
    var i = 0
    while i < it.count {
        let ch = it[i]
        if ch == "`" { flush(); isCode.toggle(); i += 1; continue }
        if !isCode, ch == "*", i + 1 < it.count, it[i + 1] == "*" { flush(); isBold.toggle(); i += 2; continue }
        cur.append(ch); i += 1
    }
    flush()
}

/// minimal Markdown of the spec's prose (texts.yaml or an inline string): headings, bullets, numbered lists, tables
/// (one line per row when short, else "▸ first cell" and "header: value" lines), **bold**, `code`
func mdAttr(_ s: String, font: NSFont = SF.body, color: NSColor = Pal.fg) -> NSAttributedString {
    let m = NSMutableAttributedString()
    let lines = s.replacingOccurrences(of: "\t", with: "    ").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    var i = 0
    var pendingGap = false
    func nl() { if m.length > 0 { m.append(NSAttributedString(string: "\n", attributes: [.font: font, .paragraphStyle: sBodyPara])) } }
    func para(_ text: String, head: CGFloat = 0, first: CGFloat = 0, f: NSFont = font, c: NSColor = color, tabs: [CGFloat] = []) {
        nl()
        let p = sPara(2.5, head: head, first: first, after: 0, tabs: tabs)
        if pendingGap, m.length > 0 {
            // a blank line in the source: a little space instead of an empty line
            let gp = NSMutableParagraphStyle(); gp.setParagraphStyle(p); gp.paragraphSpacingBefore = 5
            mdInline(text, m, font: f, color: c, para: gp)
        } else { mdInline(text, m, font: f, color: c, para: p) }
        pendingGap = false
    }
    func cells(_ row: String) -> [String] {
        var t = row.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") { t.removeLast() }
        return t.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }
    while i < lines.count {
        let raw = lines[i]
        let t = raw.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { pendingGap = true; i += 1; continue }
        if t.hasPrefix("|") {
            var rows: [[String]] = []
            while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("|") {
                let c = cells(lines[i])
                if !c.allSatisfy({ x in !x.isEmpty && x.allSatisfy { "-: ".contains($0) } }) { rows.append(c) }
                i += 1
            }
            guard let head = rows.first else { continue }
            let body = rows.dropFirst()
            let short = body.allSatisfy { $0.joined(separator: " │ ").count <= 64 } && head.joined(separator: " │ ").count <= 64
            if short {
                para(head.joined(separator: "  │  "), f: NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask))
                for r in body { para(r.joined(separator: "  │  ")) }
            } else {
                for r in body {
                    para("▸ " + (r.first ?? ""), head: 14, f: NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask))
                    for k in 1..<max(1, r.count) where k < r.count && !r[k].isEmpty {
                        para((k < head.count ? head[k] : "列 \(k + 1)") + ": " + r[k], head: 28, first: 14)
                    }
                }
            }
            continue
        }
        if t.hasPrefix("#") {
            let h = t.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
            if m.length > 0 { pendingGap = true }
            para(h, f: NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask))
            i += 1; continue
        }
        let lead = CGFloat(raw.prefix(while: { $0 == " " }).count / 2) * 14
        if t.hasPrefix("- ") || t.hasPrefix("* ") || t.hasPrefix("• ") {
            para("•\t" + t.dropFirst(2), head: lead + 14, first: lead, tabs: [lead + 14])
        } else if let dot = t.firstIndex(of: "."), !t[..<dot].isEmpty, t[..<dot].allSatisfy({ $0.isNumber }), t[t.index(after: dot)...].hasPrefix(" ") {
            let num = String(t[...dot])
            para(num + "\t" + t[t.index(after: dot)...].trimmingCharacters(in: .whitespaces), head: lead + 20, first: lead, tabs: [lead + 20])
        } else if t.hasPrefix("> ") {
            para(String(t.dropFirst(2)), head: lead + 10, first: lead + 10, c: Pal.comment)
        } else {
            para(t, head: lead, first: lead)
        }
        i += 1
    }
    return m
}

/// one line of prose for a box or a chip (Markdown marks dropped)
func oneLine(_ s: String, max n: Int = 160) -> String {
    var t = s.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
    while t.contains("  ") { t = t.replacingOccurrences(of: "  ", with: " ") }
    t = t.trimmingCharacters(in: .whitespaces)
    return t.count > n ? String(t.prefix(n - 1)) + "…" : t
}

/// a word of the spec named in a text (identifier boundaries: "load" is not in "loading")
func mentions(_ text: String, _ name: String) -> Bool {
    guard name.utf16.count >= 4 else { return false }
    let ns = text as NSString
    var from = 0
    func w(_ c: unichar) -> Bool { (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 }
    while from < ns.length {
        let r = ns.range(of: name, options: .literal, range: NSRange(location: from, length: ns.length - from))
        if r.location == NSNotFound { return false }
        let before = r.location > 0 ? w(ns.character(at: r.location - 1)) : false
        let after = r.location + r.length < ns.length ? w(ns.character(at: r.location + r.length)) : false
        if !before && !after { return true }
        from = r.location + r.length
    }
    return false
}

/// an API path named in a text, as a whole path ("/api/items/{id}" is not in "/api/items/{id}/like");
/// "DELETE /api/x" names that one endpoint, a bare "/api/x" every method on the path
func specHasPath(_ text: String, _ p: String) -> Bool {
    var r = text.startIndex..<text.endIndex
    while let f = text.range(of: p, range: r) {
        let next = f.upperBound < text.endIndex ? text[f.upperBound] : " "
        if !(next == "/" || next == "_" || next == "{" || (next.isASCII && (next.isLetter || next.isNumber))) { return true }
        r = f.upperBound..<text.endIndex
    }
    return false
}

// MARK: - items, targets, drawing primitives

enum SpecTarget {
    case binding(String)          // a VM method, handler or variable: the layout binding jump (b)
    case symbol(String)           // a UseCase / Repository: its declaration in Swift / Kotlin
    case file(String, Int)        // a file at a line (0 = keep its own place); a screen's spec opens in the spec view
    case api(String, String)      // an endpoint (method, path): its operation in the project's OpenAPI (swagger) file
    case local(String, Int)       // an item of this page (what it is, its JSON line): a schema, a tag
}

/// one selectable thing on the page
final class SItem {
    let line: Int                 // the spec's JSON line: Enter and m go there
    let kind: String              // its chip ("method", "var", "API", "screen", …)
    var title: String
    var section: String
    var detail: NSAttributedString?
    var target: SpecTarget?
    var enter: (String, Int)?     // Enter opens this file:line instead (a layout node: its own raw JSON)
    var node: LNode?              // a component row's layout node: its attributes beside the page
    var rect = NSRect.zero        // set by the layout; .zero = not on the page (folded)
    var toggles = -1              // the fold group a heading or a "ほか N 件" row opens and closes
    var boxed = false             // a box of the overview figure (outlined when selected; its text in the pane below)
    var col = -1                  // the overview's flow column (-1 = not in the flow)
    var next: [Int] = []          // the overview's edges out
    var prev: [Int] = []          // the overview's edges in
    // the change review's page (04 12)
    var key = ""                  // a card's item key
    var press: (() -> Void)?      // clicking or Enter runs this
    var parent = -1               // a card's button: the card it belongs to
    var mouseOnly = false         // j / k do not stop here
    init(line: Int, kind: String, title: String, section: String) { self.line = line; self.kind = kind; self.title = title; self.section = section }
    var searchText: String { title + " " + (detail?.string ?? "") }
}

struct SPrim {
    enum K { case text, fill, stroke, chip, edge, rule, mark, pbox }   // mark and pbox: the verification pages
    var k: K
    var r: NSRect
    var a: NSAttributedString?
    var c: NSColor = Pal.fg
    var radius: CGFloat = 0
    var dashed = false
    var item = -1
    var pts: [NSPoint] = []
    var lw: CGFloat = 1
    var ea = -1, eb = -1
    var sub: UInt8 = 0     // per kind: mark = VMark, pbox = VBoxStyle, chip 1 = filled tag, edge 2 = a polyline of the board (11 5g.8; pts = every point, y with top added)
    var v: CGFloat = 0     // pbox: the upper tier's height
    var tag: Int32 = -1    // mark: index into VerifyPage.markRows (-1: no row)
    var tint: Int8 = -1    // pbox: the part's kind (VTint; -1: none)
    var tier: Int8 = -1    // pbox: the part's heaviest tier (VTier; -1: none)
    var z: CGFloat = 1     // drawn at this scale around its own origin (the board's zoom, 11 5a)
}

func chipColor(_ k: String) -> NSColor {
    switch k {
    case "method", "func", "async": return Pal.decl
    case "event", "handler": return Pal.wait
    case "var", "state", "prop": return Pal.type
    case "bind", "md", "texts", "slot": return Pal.binding
    case "GET": return Pal.mAdd
    case "POST", "API": return Pal.mMod
    case "PUT", "PATCH": return Pal.wait
    case "DELETE": return Pal.mDel
    case "screen", "開ける": return Pal.mMod
    case "usecase": return Pal.keyword
    case "repo": return Pal.number
    case "required", "必須": return Pal.mDel
    default: return Pal.comment
    }
}

// MARK: - the source: one spec, its texts.yaml, its app

final class SpecSource {
    let p: Project
    let rel: String
    let root: JNode
    let texts: [String: String]
    let app: JApp?
    let isComponent: Bool
    init(p: Project, rel: String, root: JNode, texts: [String: String]) {
        self.p = p; self.rel = rel; self.root = root; self.texts = texts
        app = p.app(for: rel)
        isComponent = rel.hasSuffix(".component.json") || root["type"]?.str == "component_spec"
    }

    /// prose of a value: a string, or {"md": key} from texts.yaml (true = from texts.yaml)
    func prose(_ n: JNode?) -> (String, Bool)? {
        guard let n, n.present else { return nil }
        if let s = n.str { return (s, false) }
        if let key = n["md"]?.str { return (texts[key] ?? "（texts.yaml に \(key) がありません）", true) }
        if n.k == .arr { let parts = n.vals.compactMap { prose($0)?.0 }; return parts.isEmpty ? nil : (parts.map { "- " + $0 }.joined(separator: "\n"), false) }
        return (compact(n), false)
    }
    func plain(_ n: JNode?) -> String { prose(n)?.0 ?? "" }

    /// a value as one short line of JSON-ish text ({id_token: string, …})
    func compact(_ n: JNode, depth: Int = 0) -> String {
        switch n.k {
        case .str: return n.s
        case .num, .bool: return n.s
        case .null: return "null"
        case .arr: return depth > 2 ? "[…]" : "[" + n.vals.prefix(6).map { compact($0, depth: depth + 1) }.joined(separator: ", ") + (n.vals.count > 6 ? ", …" : "") + "]"
        case .obj:
            if let key = n["md"]?.str, n.keys.count == 1 { return oneLine(texts[key] ?? key, max: 120) }
            return depth > 2 ? "{…}" : "{" + n.members.prefix(8).map { "\($0.0): \(compact($0.1, depth: depth + 1))" }.joined(separator: ", ") + (n.keys.count > 8 ? ", …" : "") + "}"
        }
    }

    /// the spec's line for a layout node: its structure.collection(s) entry when the ids match, else metadata.layoutFile
    func nodeLine(_ x: LNode) -> Int {
        let st = root["structure"]
        if x.type == "Collection", !x.id.isEmpty {
            for c in [st?["collection"]].compactMap({ $0 }) + (st?["collections"]?.arr ?? []) where c["id"]?.str == x.id { return c.line }
        }
        return root["metadata"]?["layoutFile"]?.line ?? st?.line ?? 1
    }

    /// a tracked path for a path written in the spec (repo-relative, or relative to the app folder)
    func tracked(_ path: String) -> String? {
        guard let t = p.table else { return nil }
        if t.contains(path) { return path }
        if let a = app, !a.dir.isEmpty, t.contains(a.dir + "/" + path) { return a.dir + "/" + path }
        return nil
    }
    /// a layout reference ("login", "bar_detail/bar_info_cell") as its tracked layout file
    func layoutRel(_ ref: String) -> String? {
        guard let a = app else { return nil }
        let clean = ref.hasSuffix(".json") ? ref : ref + ".json"
        return tracked(a.layoutsDir + "/" + clean)
    }
    /// a tracked file whose name ends with `name`: in the app's component specs, then under the app's folders, then
    /// anywhere in the repo (component specs are named by file name)
    func findByName(_ name: String) -> String? {
        guard let t = p.table else { return nil }
        var pres: [String] = []
        if let a = app {
            if let c = a.componentSpecDir { pres.append(c + "/") }
            pres += a.roots.map { $0.isEmpty ? "" : $0 + "/" }
        }
        if !pres.contains("") { pres.append("") }
        for pre in pres {
            var hit: String?
            t.forEach(in: t.prefixRange(pre)) { _, ptr, n in
                let s = String(decoding: UnsafeBufferPointer(start: ptr, count: n), as: UTF8.self)
                if s.hasSuffix("/" + name) { hit = s; return false }
                return true
            }
            if let h = hit { return h }
        }
        return nil
    }

    /// a destination written in prose ("Home（push）", "ProfileEditView") as a screen spec of the project
    func screenSpec(_ dest: String) -> (rel: String, id: String, app: JApp)? {
        let ident = String(dest.trimmingCharacters(in: .whitespaces).prefix { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") })
        guard ident.count >= 3 else { return nil }
        var cands = [ident]
        for suf in ["View", "Screen", "Sheet", "Page"] where ident.hasSuffix(suf) && ident.count > suf.count + 2 { cands.append(String(ident.dropLast(suf.count))) }
        let apps = (app.map { [$0] } ?? []) + p.apps.filter { $0 !== app }
        for a in apps {
            for c in cands {
                if a.specs.contains(c) { return (a.specPath(c), c, a) }
                if let s = a.specs.first(where: { pascal($0) == c || pascal($0).lowercased() == c.lowercased() }) { return (a.specPath(s), s, a) }
            }
        }
        return nil
    }
}

// MARK: - layout file: the component tree the spec's layoutFile names (the HTML doc imports it the same way)

final class LNode {
    let type: String
    let id: String
    let line: Int
    var binds: [(String, String)] = []      // (attribute, value) of the @{…} attributes; events first
    var kids: [LNode] = []
    var cells: [String] = []                // a Collection's cell layouts
    var include: String?
    var orientation: String?
    var j: JNode?                           // the node's own JSON object (the attributes beside the spec view)
    weak var parent: LNode?
    init(type: String, id: String, line: Int) { self.type = type; self.id = id; self.line = line }
    func find(id: String) -> LNode? {
        if self.id == id { return self }
        for k in kids { if let x = k.find(id: id) { return x } }
        return nil
    }
    var firstBinding: String? {
        for (_, v) in binds { if let m = Lexer.binding.firstMatch(in: v, range: NSRange(location: 0, length: (v as NSString).length)) { return (v as NSString).substring(with: m.range(at: 1)) } }
        return nil
    }
}

func layoutTree(_ n: JNode) -> LNode? {
    if let inc = n["include"]?.str {
        let x = LNode(type: "include", id: n["id"]?.str ?? "", line: n.line); x.include = inc; x.j = n; return x
    }
    guard let type = n["type"]?.str else { return nil }
    let x = LNode(type: type, id: n["id"]?.str ?? "", line: n.line)
    x.j = n
    x.orientation = n["orientation"]?.str
    var ev: [(String, String)] = [], dt: [(String, String)] = []
    for (k, v) in n.members {
        guard let s = v.str, s.contains("@{") else { continue }
        let isEvent = k.hasPrefix("on") && k.count > 2 && k[k.index(k.startIndex, offsetBy: 2)].isUppercase
        if isEvent { ev.append((k, s)) } else { dt.append((k, s)) }
    }
    x.binds = ev + dt
    for c in n["cellClasses"]?.arr ?? [] { if let s = c.str { x.cells.append(s) } }
    for sec in n["sections"]?.arr ?? [] { for k in ["cell", "header", "footer"] { if let s = sec[k]?.str, !x.cells.contains(s) { x.cells.append(s) } } }
    let ch = n["child"] ?? n["children"]
    let list = ch?.k == .obj ? [ch!] : (ch?.arr ?? [])
    for c in list { if let k = layoutTree(c) { k.parent = x; x.kids.append(k) } }
    return x
}

/// a binding value as the doc prints it: "@{onSignInTap}" → "onSignInTap"
func bindShown(_ v: String) -> String {
    let t = v.trimmingCharacters(in: .whitespaces)
    if t.hasPrefix("@{"), t.hasSuffix("}"), t.components(separatedBy: "@{").count == 2 { return String(t.dropFirst(2).dropLast()) }
    return t
}

// MARK: - the visual document of one spec

final class SpecVisual {
    let rel: String
    let isComponent: Bool
    var title = ""
    var items: [SItem] = []
    var prims: [SPrim] = []
    var height: CGFloat = 0
    var laidWidth: CGFloat = 0
    var layoutStale = false                // the state changed after the last layout(width:) at this width (relayoutIfNeeded)
    var sel: Int?
    var offsetY: CGFloat = 0
    var folded: Set<Int> = []
    var nextGroup = 0
    var blocks: [(DB, Int)] = []           // block, the section group it belongs to (-1: none)
    var fig = FigModel()                   // the overview at the top
    var lit: Set<Int> = []                 // the flow items on the selected item's path
    var layoutRoot: LNode?                 // the layout the structure rows come from (the attributes beside the page)
    var layoutRel: String?
    var app: JApp?
    var preview: PreviewLayout?            // laid out when a node is first shown, for the selection it was laid out for
    var detailsBelow = false               // every row's text in the pane below (an OpenAPI page), not only the figure's
    var pane: VPane?                       // the change review: the pane below always shows this (04 8.4)
    var verify: VerifyPage?                // a verification page (board, part detail); nil: the spec and OpenAPI pages
    var offsetX: CGFloat = 0               // horizontal scroll (the board only)
    var width: CGFloat = 0                 // the content's width, set by layout(width:) (the board: its own width)
    var crumbLead: [String] = []           // the dim head of the breadcrumb
    /// a row of an OpenAPI page with more to say than the page shows (not the title, a heading or plain prose)
    func paneShows(_ i: Int) -> Bool {
        detailsBelow && (items[i].detail?.length ?? 0) > 0 && !["api", "text", "texts", "section", "group", "fold"].contains(items[i].kind)
    }

    init(rel: String, isComponent: Bool) { self.rel = rel; self.isComponent = isComponent }

    @discardableResult func add(_ line: Int, _ kind: String, _ title: String, _ section: String, detail: NSAttributedString? = nil, target: SpecTarget? = nil) -> Int {
        let it = SItem(line: line, kind: kind, title: title, section: section)
        it.detail = detail; it.target = target
        items.append(it)
        return items.count - 1
    }
    func group(folded f: Bool = false) -> Int { nextGroup += 1; if f { folded.insert(nextGroup) }; return nextGroup }

    var selectedLine: Int { sel.map { items[$0].line } ?? 1 }

    /// a line whose own item is folded away (and no item on the page has that line): open the folds that hide it.
    /// True when something opened (the page has to be laid out again).
    func reveal(line l: Int) -> Bool {
        guard !items.contains(where: { $0.rect != .zero && $0.line == l }),
              let i = items.firstIndex(where: { $0.line == l && $0.kind != "fold" }) else { return false }
        return reveal(item: i)
    }
    /// an item folded away: open the folds that hide it (its section, a table's rest). True when something opened
    func reveal(item i: Int) -> Bool {
        var gs = Set<Int>()
        for (b, g) in blocks {
            switch b {
            case .heading(let it, _, _, _), .prose(let it, _, _, _): if it == i, g >= 0 { gs.insert(g) }
            case .title(let it, _, _, _): if it == i, g >= 0 { gs.insert(g) }
            case .table(let t):
                if let ri = t.rows.firstIndex(where: { $0.item == i }) {
                    if g >= 0 { gs.insert(g) }
                    if ri >= t.shown, t.group >= 0 { gs.insert(t.group) }
                }
            default: break
            }
        }
        let opened = gs.intersection(folded)
        folded.subtract(gs)
        return !opened.isEmpty
    }

    /// the item for a raw JSON line: the last one placed at or before it (on the page, not folded away)
    /// an OpenAPI schema's own item (its heading, kind "schema") on line l, by the schema's name (the title is the name,
    /// or the name and its type for a schema without fields): the line alone can also be the Schemas heading's
    func schemaItem(_ name: String, line l: Int) -> Int? {
        items.firstIndex { $0.kind == "schema" && $0.line == l && ($0.title == name || $0.title.hasPrefix(name + " ")) }
    }
    func item(forLine l: Int) -> Int? {
        var best: Int?
        var bestLine = 0
        for (i, it) in items.enumerated() where it.rect != .zero && it.line <= l && it.line >= bestLine {
            if it.line > bestLine || best == nil { best = i; bestLine = it.line }
        }
        if best == nil { best = items.indices.first { items[$0].rect != .zero } }
        return best
    }

    /// the flow path through an item: everything upstream and downstream of it
    func computeLit() {
        if let vp = verify { vp.computeScope(self); return }
        lit = []
        guard let s = sel, items[s].col >= 0 else { return }
        var q = [s]; lit.insert(s)
        while let x = q.popLast() { for y in items[x].next where !lit.contains(y) { lit.insert(y); q.append(y) } }
        q = [s]
        var up: Set<Int> = [s]
        while let x = q.popLast() { for y in items[x].prev where !up.contains(y) { up.insert(y); q.append(y) } }
        lit.formUnion(up)
    }
}

// MARK: - building: read the spec, its texts.yaml and its layout, then the page

func buildSpecVisual(_ p: Project, rel: String) -> SpecVisual? {
    guard case .text(var data, _) = safeRead(root: p.top, rel: rel) else { return nil }
    // a minified spec is shown pretty-printed in raw (buildFileDoc), so its lines are those of the pretty text
    let nl = data.reduce(0) { $0 + ($1 == 10 ? 1 : 0) }
    if (nl <= 3 && data.count > 4096) || (nl > 0 && data.count / max(1, nl + 1) > 1000), data.count <= 4 << 20 { data = Data(prettyJSON(data).utf8) }
    guard let root = JReader.parse(data), root.k == .obj else { return nil }
    if isOpenAPICandidate(rel) {
        guard isOpenAPIRoot(root) else { notOpenAPI.insert(rel); return nil }
        let v = buildOpenAPIVisual(p, rel: rel, root: root)
        relieve()
        return v
    }
    guard root["metadata"] != nil || root["type"] != nil else { return nil }
    var texts: [String: String] = [:]
    let tp = rel.replacingOccurrences(of: ".spec.json", with: ".texts.yaml").replacingOccurrences(of: ".component.json", with: ".texts.yaml")
    if tp != rel, case .text(let td, _) = safeRead(root: p.top, rel: tp) { texts = parseTextsYAML(String(decoding: td, as: UTF8.self)) }
    let src = SpecSource(p: p, rel: rel, root: root, texts: texts)
    let v = SpecVisual(rel: rel, isComponent: src.isComponent)
    let md = root["metadata"]
    v.title = md?["displayName"]?.str ?? md?["name"]?.str ?? (rel as NSString).lastPathComponent
    // the layout's component tree (screens without their own structure.components, as the HTML doc imports it)
    var tree: (LNode, String)?
    if !src.isComponent, let ref = md?["layoutFile"]?.str, let lr = src.layoutRel(ref), case .text(let ld, _) = safeRead(root: p.top, rel: lr),
       let lj = JReader.parse(ld), let t = layoutTree(lj) { tree = (t, lr) }
    v.layoutRoot = tree?.0; v.layoutRel = tree?.1; v.app = src.app
    SpecDocBuilder(v, src, tree).build()
    relieve()
    return v
}

/// the spec's sections in the HTML doc's order, with its English names (keys the doc does not know come last)
let screenSectionOrder: [(String, String)] = [
    ("metadata", "Overview"), ("subSpecs", "Sub Specifications"), ("structure", "Screen Structure"), ("dataFlow", "Data Flow"),
    ("stateManagement", "State Management"), ("userActions", "User Actions"), ("validation", "Validation"),
    ("branchContracts", "Branch Contracts"), ("transitions", "Transitions"), ("relatedFiles", "Related Files"), ("notes", "Notes"),
    ("error_handling", "Error Handling"), ("task_cancellation", "Task Cancellation"), ("unitContracts", "Unit Contracts")]
let componentSectionOrder: [(String, String)] = [
    ("metadata", "Overview"), ("props", "Props"), ("slots", "Slots"), ("structure", "Structure"), ("stateManagement", "State Management"),
    ("usage", "Usage"), ("notes", "Notes")]

// MARK: - the document: blocks

enum DCell {
    case text(NSAttributedString)
    case chips([(String, NSColor)])
    case marks(DMarks)             // the verification pages' marks (VerifyPart.swift)
}
struct DRow { var item: Int; var cells: [DCell]; var indent: Int = 0 }
final class DTable {
    var head: [String]
    var rows: [DRow] = []
    var group = -1                 // rows past `shown` are hidden while this group is folded
    var shown = Int.max
    var foldItem = -1
    var fixed: [CGFloat?] = []     // the verification tables: fixed column widths (nil = shares the rest)
    var weights: [CGFloat] = []    // how the rest is shared (1 when absent)
    init(_ head: [String]) { self.head = head }
}
/// 04 8.4: what the pane below shows on a change review's page.
struct VPane {
    let title: String
    let stamp: () -> String
    let build: (_ width: CGFloat) -> (prims: [SPrim], height: CGFloat, note: String, right: String)
}

enum DB {
    case title(Int, NSAttributedString, [(String, NSColor)], NSAttributedString?)
    case heading(Int, Int, String, String)                  // item, level, text, JSON key
    case prose(Int, NSAttributedString, Bool, CGFloat)      // item, text, from texts.yaml, indent
    case table(DTable)
    case figure                                             // the overview (SpecVisual.fig)
    case gap(CGFloat)
    case board                                              // a verification board (VerifyBoard.swift)
    case partHead                                           // a part detail's head (VerifyPart.swift)
    case custom((SpecVisual, CGFloat, CGFloat, CGFloat) -> CGFloat)   // page, x0, width, y -> the next y (the change review)
}

final class SpecDocBuilder {
    let v: SpecVisual
    let s: SpecSource
    let tree: (LNode, String)?
    var section = ""
    var sg = -1
    init(_ v: SpecVisual, _ s: SpecSource, _ tree: (LNode, String)?) { self.v = v; self.s = s; self.tree = tree }

    func block(_ b: DB) { v.blocks.append((b, sg)) }
    func h2(_ text: String, key: String, node: JNode, folded: Bool = false, count: Int? = nil) {
        section = text
        let it = v.add(node.line, "section", text, text)
        sg = -1
        let g = v.group(folded: folded)
        v.items[it].toggles = g
        v.blocks.append((.heading(it, 2, text + (count.map { "  \($0)" } ?? ""), key), -1))
        sg = g
    }
    func h3(_ text: String, node: JNode?, key: String = "", kind: String = "group") {
        let it = v.add(node?.line ?? 1, kind, text, section)
        block(.heading(it, 3, text, key))
    }
    func h4(_ text: String, node: JNode, kind: String, target: SpecTarget? = nil, detail: NSAttributedString? = nil) {
        let it = v.add(node.line, kind, text, section, detail: detail, target: target)
        block(.heading(it, 4, text, ""))
    }
    func prose(_ n: JNode?, indent: CGFloat = 0, label: String? = nil) {
        guard let n, let (t, fromTexts) = s.prose(n) else { return }
        let a = NSMutableAttributedString()
        if let label { a.append(sa(label + "  ", SF.smallBold, Pal.comment)) }
        a.append(mdAttr(t))
        let it = v.add(n.line, fromTexts ? "texts" : "text", oneLine(t, max: 60), section, detail: a)
        block(.prose(it, a, fromTexts, indent))
    }
    /// a long table folds after 10 rows ("ほか N 件")
    func table(_ t: DTable, foldAfter: Int = 12, folded: Bool = true) {
        if t.rows.count > foldAfter {
            t.group = v.group(folded: folded)
            t.shown = foldAfter - 2
            let fi = v.add(v.items[t.rows[t.shown].item].line, "fold", "ほか \(t.rows.count - t.shown) 件", section)
            v.items[fi].toggles = t.group
            t.foldItem = fi
        }
        block(.table(t))
    }

    func txt(_ s: String, _ f: NSFont = SF.body, _ c: NSColor = Pal.fg) -> DCell { .text(sa(s, f, c)) }
    func md(_ n: JNode?) -> DCell {
        guard let (t, fromTexts) = s.prose(n) else { return .text(sa("—", SF.body, Pal.comment)) }
        let a = NSMutableAttributedString(attributedString: mdAttr(t))
        if fromTexts { a.insert(sa("md ", SF.chip, Pal.binding), at: 0) }
        return .text(a)
    }
    func rowDetail(_ parts: [(String, JNode?)]) -> NSAttributedString {
        let a = NSMutableAttributedString()
        for (label, n) in parts {
            guard let (t, _) = s.prose(n) else { continue }
            if a.length > 0 { a.append(sa("\n")) }
            if !label.isEmpty { a.append(sa(label + "\n", SF.smallBold, Pal.comment)) }
            a.append(mdAttr(t))
        }
        return a
    }

    func params(_ n: JNode?) -> String {
        guard let n else { return "" }
        if let s = n.str { return s }
        return n.arr.map { ($0["name"]?.str ?? "?") + ": " + ($0["type"]?.str ?? "?") }.joined(separator: ", ")
    }
    func signature(_ m: JNode, async defAsync: Bool) -> NSAttributedString {
        if let s = m.str { return sa(s + "()", SF.monoBold, Pal.decl) }
        let a = sa((m["name"]?.str ?? "?"), SF.monoBold, Pal.decl)
        a.put("(" + params(m["params"]) + ")", SF.mono, Pal.fg)
        if let r = m["returnType"]?.str, !r.isEmpty { a.put(" → ", SF.mono, Pal.comment); a.put(r, SF.mono, Pal.type) }
        return a
    }
    func platformChips(_ m: JNode) -> [(String, NSColor)] {
        guard let pl = m["platforms"] else { return [] }
        if pl.arr.isEmpty { return [("none", Pal.mDel)] }
        return pl.arr.compactMap { $0.str }.map { ($0, Pal.comment) }
    }

    func build() {
        let r = s.root
        let md = r["metadata"]
        // title
        let ti = v.add(md?.line ?? 1, s.isComponent ? "component" : "screen", v.title, "Overview", detail: s.prose(md?["description"]).map { mdAttr($0.0) })
        let t = sa(md?["name"]?.str ?? "", SF.title, Pal.fg)
        if let dn = md?["displayName"]?.str, dn != md?["name"]?.str { t.put("   " + dn, SF.sub, Pal.comment) }
        var chips: [(String, NSColor)] = [(s.isComponent ? "component" : "screen", Pal.mMod)]
        if let c = md?["category"]?.str { chips.append((c, Pal.comment)) }
        for pl in md?["platforms"]?.arr ?? [] { if let x = pl.str { chips.append((x, Pal.comment)) } }
        var meta: [String] = []
        if let l = md?["layoutFile"]?.str { meta.append("layout: \(l)") }
        if let g = md?["group"]?.str { meta.append("group: \(g)") }
        if let c = md?["createdAt"]?.str { meta.append("作成 \(c)") }
        if let u = md?["updatedAt"]?.str { meta.append("更新 \(u)") }
        if let n = md?["name"]?.str, s.isComponent { meta.insert("name: \(n)", at: 0) }
        v.blocks.append((.title(ti, t, chips, meta.isEmpty ? nil : sa(meta.joined(separator: "   ·   "), SF.small, Pal.comment)), -1))
        section = "Overview"
        if let d = md?["description"] { prose(d) }
        let figAt = v.blocks.count
        let order = s.isComponent ? componentSectionOrder : screenSectionOrder
        let known = Set(order.map { $0.0 } + ["type", "version"])
        for (key, name) in order where key != "metadata" {
            guard let n = r[key], n.hasContent else { continue }
            if s.isComponent { component(key, name, n) } else { screen(key, name, n) }
        }
        // anything the HTML doc does not name is still on the page
        for (key, n) in r.members where !known.contains(key) && n.hasContent {
            h2(key, key: key, node: n)
            generic(n, depth: 0)
        }
        block(.gap(40))
        // the overview goes under the description; its items are made last, so a JSON line shared with a row of
        // the document (an action, a method) selects the row when the raw JSON switches back
        SpecFigBuilder(v, s).build()
        if !v.fig.cols.isEmpty || !v.fig.conds.isEmpty || !v.fig.usedIn.isEmpty { v.blocks.insert((.figure, -1), at: figAt) }
    }

    // MARK: screen sections
    func screen(_ key: String, _ name: String, _ n: JNode) {
        switch key {
        case "structure": structure(n, name)
        case "dataFlow": dataFlow(n, name)
        case "stateManagement": state(n, name)
        case "userActions":
            h2(name, key: key, node: n, count: n.arr.count)
            let t = DTable(["Action", "Processing", "Destination"])
            for a in n.arr {
                let dest = a["destination"]?.str ?? ""
                let scr = s.screenSpec(dest)
                let it = v.add(a.line, "action", oneLine(a["action"]?.str ?? "", max: 60), section, detail: rowDetail([("", a["action"]), ("processing", a["processing"]), ("notes", a["notes"])]),
                               target: scr.map { .file($0.rel, 0) })
                let d = sa(dest.isEmpty ? "—" : dest, SF.body, scr != nil ? Pal.mMod : Pal.fg)
                t.rows.append(DRow(item: it, cells: [txt(a["action"]?.str ?? "", SF.bodyBold), md(a["processing"]), .text(d)]))
            }
            table(t, foldAfter: 16)
        case "validation":
            h2(name, key: key, node: n)
            if let cs = n["clientSide"], !cs.arr.isEmpty {
                h3("Client-side", node: cs)
                let t = DTable(["Field", "Rule"])
                for x in cs.arr {
                    let it = v.add(x.line, "rule", x["field"]?.str ?? "", section, detail: rowDetail([("", x["rule"]), ("notes", x["notes"])]))
                    t.rows.append(DRow(item: it, cells: [txt(x["field"]?.str ?? "", SF.monoBold, Pal.decl), md(x["rule"])]))
                }
                table(t)
            }
            if let ss = n["serverSide"], !ss.arr.isEmpty {
                h3("Server-side", node: ss)
                let t = DTable(["Error condition", "Handling"])
                for x in ss.arr {
                    let it = v.add(x.line, "error", oneLine(x["condition"]?.str ?? "", max: 60), section, detail: rowDetail([("", x["handling"]), ("notes", x["notes"])]))
                    t.rows.append(DRow(item: it, cells: [md(x["condition"]), md(x["handling"])]))
                }
                table(t)
            }
            if let nt = n["notes"] { prose(nt, label: "Notes") }
        case "branchContracts":
            let ms = n["methods"]?.members ?? []
            h2(name, key: key, node: n, folded: true, count: ms.count)
            let summary = sa("\(ms.count) 個のメソッド・\(ms.reduce(0) { $0 + ($1.1["branches"]?.arr.count ?? 0) }) 本の分岐" + KeyHints.specMethodsKeys, SF.small, Pal.comment)
            let si = v.add(n.line, "text", "summary", section)
            block(.prose(si, summary, false, 0))
            if let c = n["conditions"], c.present {
                h3("Named Conditions", node: c)
                let t = DTable(["Name", "Meaning"])
                for (cn, cv) in c.members {
                    let it = v.add(cv.line, "condition", cn, section)
                    t.rows.append(DRow(item: it, cells: [txt(cn, SF.monoBold, Pal.decl), md(cv["meaning"])]))
                }
                table(t)
            }
            for (mn, mv) in ms {
                h4(mn, node: mv, kind: "method", target: .binding(mn))
                let t = DTable(["#", "When", "Then"])
                for (i, b) in (mv["branches"]?.arr ?? []).enumerated() {
                    let it = v.add(b.line, "branch", "\(mn) #\(i + 1)", section)
                    if let note = b["note"] {
                        t.rows.append(DRow(item: it, cells: [txt("\(i + 1)", SF.mono, Pal.comment), .text(sa("note: " + s.plain(note), SF.body, Pal.comment)), txt("")]))
                    } else {
                        t.rows.append(DRow(item: it, cells: [txt("\(i + 1)", SF.mono, Pal.comment), pairs(b["when"]), pairs(b["then"])]))
                    }
                }
                table(t, foldAfter: 8)
            }
            if let ur = n["unreachedOps"], ur.present {
                h3("Unreached ops", node: ur)
                let t = DTable(["Op", "Reason"])
                for (on, ov) in ur.members {
                    let it = v.add(ov.line, "op", on, section)
                    t.rows.append(DRow(item: it, cells: [txt(on, SF.mono, Pal.decl), md(ov["reason"])]))
                }
                table(t)
            }
        case "transitions":
            h2(name, key: key, node: n, count: n.arr.count)
            let t = DTable(["Condition", "Destination"])
            for x in n.arr {
                let dest = x["destination"]?.str ?? ""
                let scr = s.screenSpec(dest)
                let it = v.add(x.line, "transition", oneLine(x["condition"]?.str ?? "", max: 60), section, detail: rowDetail([("", x["condition"]), ("notes", x["notes"])]), target: scr.map { .file($0.rel, 0) })
                let d = NSMutableAttributedString()
                if scr != nil { d.append(sa("→ ", SF.body, Pal.mMod)) }
                d.append(sa(dest, SF.body, scr != nil ? Pal.mMod : Pal.fg))
                if let note = x["notes"], let (nt, _) = s.prose(note) { d.append(sa("\n" + oneLine(nt, max: 200), SF.small, Pal.comment)) }
                t.rows.append(DRow(item: it, cells: [md(x["condition"]), .text(d)]))
            }
            table(t, foldAfter: 16)
        case "relatedFiles":
            h2(name, key: key, node: n, folded: true, count: n.arr.count)
            var groups: [(String, [JNode])] = []
            for f in n.arr {
                let ty = f["type"]?.str ?? "-"
                if let i = groups.firstIndex(where: { $0.0 == ty }) { groups[i].1.append(f) } else { groups.append((ty, [f])) }
            }
            let t = DTable(["Type", "File", "Notes"])
            for (ty, fs) in groups {
                for f in fs {
                    let path = f["path"]?.str ?? ""
                    let tr = s.tracked(path)
                    let it = v.add(f.line, "file", (path as NSString).lastPathComponent, section, target: tr.map { .file($0, 0) })
                    let pa = sa((path as NSString).lastPathComponent, SF.mono, tr != nil ? Pal.fg : Pal.comment)
                    pa.put("\n" + (path as NSString).deletingLastPathComponent, SF.monoSmall, Pal.comment)
                    t.rows.append(DRow(item: it, cells: [.chips([(ty, Pal.comment)]), .text(pa), md(f["notes"] ?? f["description"])]))
                }
            }
            table(t, foldAfter: 40)
        case "notes":
            h2(name, key: key, node: n, count: n.k == .arr ? n.arr.count : nil)
            if n.k == .arr { for x in n.arr { prose(x, indent: 0) } } else { prose(n) }
        case "unitContracts":
            h2(name, key: key, node: n, folded: true, count: n.arr.reduce(0) { $0 + ($1["cases"]?.arr.count ?? 0) })
            for u in n.arr {
                h4(u["target"]?.str ?? "unit", node: u, kind: "target", target: (u["target"]?.str).map { .symbol($0) })
                let t = DTable(["Case", "Intent"])
                for c in u["cases"]?.arr ?? [] {
                    let it = v.add(c.line, "case", c["name"]?.str ?? "", section, detail: rowDetail([("", c["intent"])]))
                    let nm = sa(c["name"]?.str ?? "", SF.mono, Pal.decl)
                    t.rows.append(DRow(item: it, cells: [.text(nm), md(c["intent"])]))
                }
                table(t, foldAfter: 10)
            }
        default:
            h2(name, key: key, node: n)
            generic(n, depth: 0)
        }
    }

    func pairs(_ n: JNode?) -> DCell {
        guard let n, n.k == .obj else { return .text(sa(n.map { s.compact($0) } ?? "—", SF.monoSmall, Pal.fg)) }
        let a = NSMutableAttributedString()
        for (i, (k, val)) in n.members.enumerated() {
            if i > 0 { a.append(sa("\n", SF.monoSmall)) }
            a.append(sa(k, SF.monoSmall, Pal.decl)); a.append(sa(" = ", SF.monoSmall, Pal.comment)); a.append(sa(s.compact(val), SF.monoSmall, Pal.fg))
        }
        return .text(a)
    }

    func structure(_ n: JNode, _ name: String) {
        h2(name, key: "structure", node: n)
        let comps = n["components"]?.arr ?? []
        if !comps.isEmpty {
            h3("UI Components", node: n["components"])
            let t = DTable(["Component", "Bindings", "Notes"])
            func walk(_ c: JNode, _ d: Int) {
                let ty = c["type"]?.str ?? "?", id = c["id"]?.str ?? ""
                let it = v.add(c.line, "component", id.isEmpty ? ty : id, section, detail: rowDetail([("", c["description"]), ("notes", c["notes"])]))
                if !id.isEmpty, let x = tree?.0.find(id: id) { v.items[it].node = x }
                let a = sa(ty + "  ", SF.monoSmall, Pal.type); a.put(id, SF.mono, Pal.decl)
                var b = ""
                if let bd = c["binding"], bd.k == .obj { b = bd.members.map { "\($0.0) → \(s.compact($0.1))" }.joined(separator: "\n") }
                if let bp = c["boundToProp"]?.str { b = "prop ← " + bp }
                t.rows.append(DRow(item: it, cells: [.text(a), .text(sa(b, SF.monoSmall, Pal.binding)), md(c["description"] ?? c["notes"])], indent: d))
                for k in c["children"]?.arr ?? [] { walk(k, d + 1) }
            }
            for c in comps { walk(c, 0) }
            table(t, foldAfter: 18)
        } else if let (root, lrel) = tree {
            h3("UI Components  —  " + (lrel as NSString).lastPathComponent + " から", node: s.root["metadata"]?["layoutFile"] ?? n)
            let t = DTable(["Component", "Bindings"])
            func walk(_ x: LNode, _ d: Int) {
                let it = v.add(s.nodeLine(x), "component", x.id.isEmpty ? x.type : x.id, section,
                               target: x.firstBinding.map { .binding($0) } ?? x.include.flatMap { s.layoutRel($0) }.map { .file($0, 0) })
                v.items[it].enter = (lrel, x.line)
                v.items[it].node = x
                let a = sa(x.type + "  ", SF.monoSmall, Pal.type)
                a.put(x.include.map { "include " + $0 } ?? x.id, SF.mono, x.id.isEmpty && x.include == nil ? Pal.comment : Pal.decl)
                if let o = x.orientation { a.put("  " + o, SF.monoSmall, Pal.comment) }
                var bl: [String] = x.binds.map { k, val in (k.hasPrefix("on") ? "\(k) → " : "\(k) ↔ ") + bindShown(val) }
                if !x.cells.isEmpty { bl.append("cells: " + x.cells.joined(separator: ", ")) }
                t.rows.append(DRow(item: it, cells: [.text(a), .text(sa(bl.joined(separator: "\n"), SF.monoSmall, Pal.binding))], indent: d))
                for k in x.kids { walk(k, d + 1) }
            }
            walk(root, 0)
            table(t, foldAfter: 18)
        }
        if let cc = n["customComponents"], !cc.arr.isEmpty {
            h3("Custom Components", node: cc)
            let t = DTable(["Component", "Spec", "Description"])
            for c in cc.arr {
                let f = c["specFile"]?.str ?? ""
                let rel = f.isEmpty ? nil : (s.tracked(f) ?? s.findByName((f as NSString).lastPathComponent))
                let it = v.add(c.line, "component", c["name"]?.str ?? "", section, target: rel.map { .file($0, 0) })
                t.rows.append(DRow(item: it, cells: [txt(c["name"]?.str ?? "", SF.monoBold, Pal.decl), txt(f, SF.monoSmall, rel != nil ? Pal.mMod : Pal.comment), md(c["description"])]))
            }
            table(t)
        }
        if let l = n["layout"], l.present, let rootId = l["root"]?.str {
            h3("Layout Structure", node: l)
            let t = DTable(["Node"])
            func walk(_ x: JNode, _ d: Int) {
                let id = x.str ?? x["id"]?.str ?? "?"
                let it = v.add(x.line, "node", id, section)
                t.rows.append(DRow(item: it, cells: [txt(id, SF.mono, Pal.decl)], indent: d))
                for k in x["children"]?.arr ?? [] { walk(k, d + 1) }
            }
            let it = v.add(l.line, "node", rootId, section)
            t.rows.append(DRow(item: it, cells: [txt(rootId, SF.monoBold, Pal.decl)]))
            for k in l["children"]?.arr ?? [] { walk(k, 1) }
            table(t, foldAfter: 18)
        }
        var cols: [JNode] = []
        if let c = n["collection"], c.k == .obj { cols.append(c) }
        cols += (n["collections"]?.arr ?? []).filter { $0.k == .obj }
        for c in cols {
            h3("Collection  " + (c["id"]?.str ?? ""), node: c, kind: "collection")
            if let d = c["description"] { prose(d) }
            let t = DTable(["Part", "Layout", "Description"])
            for k in ["header", "cell", "footer"] {
                guard let x = c[k], x.present else { continue }
                let ref = x.str ?? x["layoutFile"]?.str ?? x["layout"]?.str ?? s.compact(x)
                let lr = s.layoutRel(ref)
                let it = v.add(x.line, "cell", k + " " + ref, section, target: lr.map { .file($0, 0) })
                t.rows.append(DRow(item: it, cells: [.chips([(k, Pal.binding)]), txt(ref, SF.mono, lr != nil ? Pal.mMod : Pal.fg), md(x["description"])]))
            }
            for ref in c["cellClasses"]?.arr ?? [] {
                guard let rs = ref.str else { continue }
                let lr = s.layoutRel(rs)
                let it = v.add(ref.line, "cell", rs, section, target: lr.map { .file($0, 0) })
                t.rows.append(DRow(item: it, cells: [.chips([("cellClass", Pal.binding)]), txt(rs, SF.mono, lr != nil ? Pal.mMod : Pal.fg), txt("")]))
            }
            for (i, sec) in (c["sections"]?.arr ?? []).enumerated() {
                let ref = sec["cell"]?.str ?? ""
                let lr = s.layoutRel(ref)
                let it = v.add(sec.line, "section", "section \(sec["index"]?.str ?? String(i))", section, detail: rowDetail([("", sec["description"]), ("notes", sec["notes"])]), target: lr.map { .file($0, 0) })
                let a = sa(ref, SF.mono, lr != nil ? Pal.mMod : Pal.fg)
                if let h = sec["header"]?.str { a.put("\nheader " + h, SF.monoSmall, Pal.comment) }
                if let cn = sec["columns"]?.str { a.put("\ncolumns " + cn, SF.monoSmall, Pal.comment) }
                t.rows.append(DRow(item: it, cells: [.chips([("section \(sec["index"]?.str ?? String(i))", Pal.comment)]), .text(a), md(sec["description"])]))
            }
            if !t.rows.isEmpty { table(t) }
            if let nt = c["notes"] { prose(nt, label: "Notes") }
        }
        if let tv = n["tabView"], tv.k == .obj {
            h3("TabView  " + (tv["id"]?.str ?? ""), node: tv, kind: "tabView")
            let t = DTable(["Tab", "Title", "Layout", "View"])
            for (i, tab) in (tv["tabs"]?.arr ?? []).enumerated() {
                let lf = tab["layoutFile"]?.str ?? ""
                let lr = lf.isEmpty ? nil : s.layoutRel(lf)
                let it = v.add(tab.line, "tab", tab["title"]?.str ?? "tab \(i + 1)", section, target: lr.map { .file($0, 0) })
                t.rows.append(DRow(item: it, cells: [txt("\(i + 1)", SF.mono, Pal.comment), txt(tab["title"]?.str ?? "", SF.bodyBold), txt(lf, SF.mono, lr != nil ? Pal.mMod : Pal.fg), txt(tab["view"]?.str ?? "", SF.mono, Pal.fg)]))
            }
            table(t)
        }
        if let em = n["embeds"], !em.arr.isEmpty {
            h3("Embeds", node: em)
            let t = DTable(["Region", "Screen", "Navigation"])
            for e in em.arr {
                let scr = s.screenSpec(e["screen"]?.str ?? "")
                let it = v.add(e.line, "embed", e["screen"]?.str ?? "", section, target: scr.map { .file($0.rel, 0) })
                t.rows.append(DRow(item: it, cells: [txt(e["regionId"]?.str ?? "", SF.mono, Pal.decl), txt(e["screen"]?.str ?? "", SF.mono, scr != nil ? Pal.mMod : Pal.fg), txt(e["navigationMode"]?.str ?? "—")]))
            }
            table(t)
        }
        if let nt = n["notes"] { prose(nt, label: "Notes") }
        for (k, x) in n.members where !["components", "customComponents", "layout", "collection", "collections", "tabView", "embeds", "notes"].contains(k) && x.present {
            h3(k, node: x); generic(x, depth: 0)
        }
    }

    func dataFlow(_ n: JNode, _ name: String) {
        h2(name, key: "dataFlow", node: n)
        if let vm = n["viewModel"], vm.present {
            h3("ViewModel", node: vm)
            if let d = vm["description"] { prose(d) }
            if let ms = vm["methods"], !ms.arr.isEmpty {
                let t = DTable(["Method", "Tags", "Description"])
                for m in ms.arr {
                    let nm = m.str ?? m["name"]?.str ?? "?"
                    let it = v.add(m.line, "method", nm, section, detail: rowDetail([("", m["description"])]), target: .binding(nm))
                    var ch = platformChips(m)
                    if m["isAsync"]?.str == "true" { ch.insert(("async", Pal.decl), at: 0) }
                    t.rows.append(DRow(item: it, cells: [.text(signature(m, async: false)), .chips(ch), md(m["description"])]))
                }
                table(t, foldAfter: 16)
            }
            if let vs = vm["vars"], !vs.arr.isEmpty {
                let t = DTable(["Var", "Type", "Description"])
                for x in vs.arr {
                    let nm = x["name"]?.str ?? "?"
                    let it = v.add(x.line, "var", nm, section, detail: rowDetail([("", x["description"])]), target: .binding(nm))
                    t.rows.append(DRow(item: it, cells: [txt(nm, SF.monoBold, Pal.decl), txt(x["type"]?.str ?? "", SF.mono, Pal.type), md(x["description"])]))
                }
                table(t)
            }
        }
        if let rs = n["repositories"], !rs.arr.isEmpty {
            h3("Repositories", node: rs)
            for r in rs.arr { owner(r, kind: "repo") }
        }
        if let us = n["useCases"], !us.arr.isEmpty {
            h3("UseCases", node: us)
            for u in us.arr { owner(u, kind: "usecase") }
        }
        if let es = n["apiEndpoints"], !es.arr.isEmpty {
            h3("API Endpoints", node: es)
            let t = DTable(["Method", "Path", "Notes"])
            for e in es.arr {
                let m = (e["method"]?.str ?? "GET").uppercased(), path = e["path"]?.str ?? ""
                let it = v.add(e.line, "API", m + " " + path, section, detail: rowDetail([("", e["notes"] ?? e["description"])]), target: .api(m, path))
                let d = NSMutableAttributedString()
                if let (nt, _) = s.prose(e["notes"] ?? e["description"]) { d.append(mdAttr(nt)) }
                for k in ["request", "requestParams", "response"] {
                    guard let x = e[k], x.present else { continue }
                    if d.length > 0 { d.append(sa("\n")) }
                    d.append(sa(k + "  ", SF.smallBold, Pal.comment)); d.append(sa(s.compact(x), SF.monoSmall, Pal.fg))
                }
                t.rows.append(DRow(item: it, cells: [.chips([(m, chipColor(m))]), txt(path, SF.mono, Pal.fg), .text(d)]))
            }
            table(t)
        }
        if let nt = n["notes"] { prose(nt, label: "Notes") }
    }

    /// a repository or a use case: its name, description, dependencies and methods
    func owner(_ r: JNode, kind: String) {
        let nm = r["name"]?.str ?? "?"
        h4(nm, node: r, kind: kind, target: .symbol(nm))
        if let d = r["description"] { prose(d, indent: 0) }
        let deps = (r["repositories"]?.arr ?? []).compactMap { $0.str }
        if !deps.isEmpty {
            let it = v.add(r["repositories"]!.line, "deps", "depends on", section)
            block(.prose(it, sa("依存  " + deps.joined(separator: ", "), SF.small, Pal.comment), false, 0))
        }
        let t = DTable(["Method", "Tags", "Description"])
        for m in r["methods"]?.arr ?? [] {
            let mn = m.str ?? m["name"]?.str ?? "?"
            let it = v.add(m.line, "method", nm + "." + mn, section, detail: rowDetail([("", m["description"])]), target: .symbol(nm))
            var ch: [(String, NSColor)] = []
            if let ep = m["endpoint"]?.str { let mm = String(ep.prefix { $0 != " " }); ch.append((ep, chipColor(mm))) }
            for ep in m["endpoints"]?.arr ?? [] { if let e = ep.str { ch.append((e, chipColor(String(e.prefix { $0 != " " })))) } }
            for c in m["calls"]?.arr ?? [] { if let x = c.str { ch.append((x, Pal.number)) } }
            t.rows.append(DRow(item: it, cells: [.text(signature(m, async: true)), .chips(ch), md(m["description"])]))
        }
        if !t.rows.isEmpty { table(t) }
    }

    func state(_ n: JNode, _ name: String) {
        h2(name, key: "stateManagement", node: n)
        for st in n["states"]?.arr ?? [] {
            h4(st["name"]?.str ?? "State", node: st, kind: "state")
            let t = DTable(["Value", "Description", "Visible"])
            for x in st["values"]?.arr ?? [] {
                let it = v.add(x.line, "value", x["value"]?.str ?? "", section)
                t.rows.append(DRow(item: it, cells: [txt(x["value"]?.str ?? "", SF.mono, Pal.decl), md(x["description"]), txt((x["visibleElements"]?.arr ?? []).compactMap { $0.str }.joined(separator: ", "), SF.monoSmall, Pal.comment)]))
            }
            table(t)
        }
        if let vs = n["uiVariables"], !vs.arr.isEmpty {
            h3("UI Data Variables  \(vs.arr.count)", node: vs)
            let t = DTable(["Variable", "Type", "Default", "Description"])
            for x in vs.arr {
                let nm = x["name"]?.str ?? "?"
                let it = v.add(x.line, "var", nm, section, detail: rowDetail([("", x["description"]), ("notes", x["notes"])]), target: .binding(nm))
                let def = (x["defaultValue"] ?? x["default"]).map { s.compact($0) } ?? "—"
                t.rows.append(DRow(item: it, cells: [txt(nm, SF.monoBold, Pal.decl), txt(x["type"]?.str ?? "", SF.mono, Pal.type), txt(def.isEmpty ? "\"\"" : def, SF.monoSmall, Pal.string), md(x["description"])]))
            }
            table(t, foldAfter: 14)
        }
        if let hs = n["eventHandlers"], !hs.arr.isEmpty {
            h3("Event Handlers  \(hs.arr.count)", node: hs)
            let t = DTable(["Handler", "Description"])
            for x in hs.arr {
                let nm = x["name"]?.str ?? "?"
                let it = v.add(x.line, "event", nm, section, detail: rowDetail([("", x["description"]), ("notes", x["notes"])]), target: .binding(nm))
                t.rows.append(DRow(item: it, cells: [txt(nm, SF.monoBold, Pal.wait), md(x["description"])]))
            }
            table(t, foldAfter: 14)
        }
        for key in ["displayLogic", "cellDisplayLogic"] {
            guard let dl = n[key], !dl.arr.isEmpty else { continue }
            h3(key == "displayLogic" ? "Display Logic" : "Cell Display Logic", node: dl)
            let t = DTable(["Condition", "Effects"])
            for r in dl.arr {
                let it = v.add(r.line, "logic", r["condition"]?.str ?? "", section, detail: rowDetail([("notes", r["notes"])]))
                let e = NSMutableAttributedString()
                for (i, ef) in (r["effects"]?.arr ?? []).enumerated() {
                    if i > 0 { e.append(sa("\n", SF.monoSmall)) }
                    e.append(sa(ef["element"]?.str ?? "?", SF.monoSmall, Pal.decl)); e.append(sa(": " + (ef["state"]?.str ?? ""), SF.monoSmall, Pal.fg))
                }
                if let (nt, _) = s.prose(r["notes"]) { e.append(sa("\n" + oneLine(nt, max: 240), SF.small, Pal.comment)) }
                t.rows.append(DRow(item: it, cells: [txt(r["condition"]?.str ?? "", SF.mono, Pal.fg), .text(e)]))
            }
            table(t, foldAfter: 12)
        }
        if let nt = n["notes"] { prose(nt, label: "Notes") }
        for (k, x) in n.members where !["states", "uiVariables", "eventHandlers", "displayLogic", "cellDisplayLogic", "notes"].contains(k) && x.present {
            h3(k, node: x); generic(x, depth: 0)
        }
    }

    // MARK: component sections
    func component(_ key: String, _ name: String, _ n: JNode) {
        switch key {
        case "props", "slots":
            let list = n["items"]?.arr ?? []
            h2(name, key: key, node: n, count: list.count)
            let t = key == "props" ? DTable(["Name", "Type", "Required", "Default", "Description"]) : DTable(["Name", "Required", "Description"])
            for x in list {
                let nm = x["name"]?.str ?? "?"
                let req = (x["required"]?.str ?? (key == "props" ? "true" : "false")) == "true"
                let it = v.add(x.line, key == "props" ? "prop" : "slot", nm, section, detail: rowDetail([("", x["description"]), ("notes", x["notes"])]))
                let rq: DCell = .chips([(req ? "required" : "optional", req ? Pal.mDel : Pal.mAdd)])
                if key == "props" {
                    let def = x["default"].map { s.compact($0) } ?? "—"
                    t.rows.append(DRow(item: it, cells: [txt(nm, SF.monoBold, Pal.decl), txt(x["type"]?.str ?? "", SF.mono, Pal.type), rq, txt(def, SF.monoSmall, Pal.string), md(x["description"])]))
                } else {
                    t.rows.append(DRow(item: it, cells: [txt(nm, SF.monoBold, Pal.decl), rq, md(x["description"])]))
                }
            }
            table(t, foldAfter: 16)
            if let nt = n["notes"] { prose(nt, label: "Notes") }
        case "structure":
            h2(name, key: key, node: n)
            if let l = n["layout"], l.present, let rootId = l["root"]?.str {
                h3("Layout Structure", node: l)
                let t = DTable(["Node"])
                func walk(_ x: JNode, _ d: Int) {
                    let id = x.str ?? x["id"]?.str ?? "?"
                    let it = v.add(x.line, "node", id, section)
                    t.rows.append(DRow(item: it, cells: [txt(id, SF.mono, Pal.decl)], indent: d))
                    for k in x["children"]?.arr ?? [] { walk(k, d + 1) }
                }
                let it = v.add(l.line, "node", rootId, section)
                t.rows.append(DRow(item: it, cells: [txt(rootId, SF.monoBold, Pal.decl)]))
                for k in l["children"]?.arr ?? [] { walk(k, 1) }
                table(t, foldAfter: 18)
            }
            if let cs = n["components"], !cs.arr.isEmpty {
                h3("Components", node: cs)
                let t = DTable(["Component", "Bound to", "Description"])
                for c in cs.arr {
                    let ty = c["type"]?.str ?? "?", id = c["id"]?.str ?? ""
                    let it = v.add(c.line, "component", id.isEmpty ? ty : id, section, detail: rowDetail([("", c["description"]), ("notes", c["notes"])]))
                    let a = sa(ty + "  ", SF.monoSmall, Pal.type); a.put(id, SF.mono, Pal.decl)
                    t.rows.append(DRow(item: it, cells: [.text(a), txt(c["boundToProp"]?.str ?? "—", SF.monoSmall, Pal.binding), md(c["description"])]))
                }
                table(t, foldAfter: 16)
            }
            if let nt = n["notes"] { prose(nt, label: "Notes") }
        case "stateManagement":
            h2(name, key: key, node: n)
            if let ist = n["internalStates"], !ist.arr.isEmpty {
                h3("Internal States", node: ist)
                let t = DTable(["Name", "Type", "Initial", "Description"])
                for x in ist.arr {
                    let it = v.add(x.line, "state", x["name"]?.str ?? "", section, detail: rowDetail([("", x["description"])]))
                    t.rows.append(DRow(item: it, cells: [txt(x["name"]?.str ?? "", SF.monoBold, Pal.decl), txt(x["type"]?.str ?? "", SF.mono, Pal.type), txt(x["initialValue"].map { s.compact($0) } ?? "—", SF.monoSmall, Pal.string), md(x["description"])]))
                }
                table(t)
            }
            if let ev = n["exposedEvents"], !ev.arr.isEmpty {
                h3("Exposed Events", node: ev)
                let t = DTable(["Event", "Parameters", "Description"])
                for x in ev.arr {
                    let nm = x["name"]?.str ?? ""
                    let it = v.add(x.line, "event", nm, section, detail: rowDetail([("", x["description"])]))
                    let ps = (x["parameters"]?.arr ?? []).map { p in p.str ?? ((p["name"]?.str ?? "?") + ": " + (p["type"]?.str ?? "?")) }.joined(separator: ", ")
                    t.rows.append(DRow(item: it, cells: [txt(nm, SF.monoBold, Pal.wait), txt(ps.isEmpty ? "—" : ps, SF.mono, Pal.type), md(x["description"])]))
                }
                table(t)
            }
            if let nt = n["notes"] { prose(nt, label: "Notes") }
        case "usage":
            h2(name, key: key, node: n)
            if let ex = n["example"]?.str {
                let it = v.add(n["example"]!.line, "example", "example", section)
                block(.prose(it, sa(ex.count > 1200 ? String(ex.prefix(1200)) + " …" : ex, SF.monoSmall, Pal.fg), false, 0))
            }
            if let us = n["usedInScreens"], !us.arr.isEmpty {
                h3("Used In Screens", node: us)
                let t = DTable(["Screen"])
                for x in us.arr {
                    let nm = x.str ?? ""
                    let scr = s.screenSpec(nm) ?? s.screenSpec(nm.replacingOccurrences(of: ".json", with: ""))
                    let it = v.add(x.line, "screen", nm, section, target: scr.map { .file($0.rel, 0) })
                    t.rows.append(DRow(item: it, cells: [txt(nm, SF.mono, scr != nil ? Pal.mMod : Pal.fg)]))
                }
                table(t)
            }
            if let nt = n["notes"] { prose(nt, label: "Notes") }
        case "notes":
            h2(name, key: key, node: n, count: n.k == .arr ? n.arr.count : nil)
            if n.k == .arr { for x in n.arr { prose(x) } } else { prose(n) }
        default:
            h2(name, key: key, node: n); generic(n, depth: 0)
        }
    }

    /// a value the doc has no form for: key / value rows (nested objects indented)
    func generic(_ n: JNode, depth: Int) {
        let t = DTable(["Key", "Value"])
        func walk(_ k: String, _ x: JNode, _ d: Int) {
            let it = v.add(x.line, "value", k, section)
            if (x.k == .obj && x["md"] == nil) || (x.k == .arr && x.vals.contains { $0.k == .obj }), d < 4 {
                t.rows.append(DRow(item: it, cells: [txt(k, SF.mono, Pal.decl), txt(x.k == .arr ? "\(x.vals.count) 件" : "", SF.small, Pal.comment)], indent: d))
                if x.k == .obj { for (kk, vv) in x.members { walk(kk, vv, d + 1) } } else { for (i, vv) in x.vals.enumerated() { walk("[\(i)]", vv, d + 1) } }
            } else {
                t.rows.append(DRow(item: it, cells: [txt(k, SF.mono, Pal.decl), md(x)], indent: d))
            }
        }
        if n.k == .obj { for (k, x) in n.members { walk(k, x, depth) } }
        else if n.k == .arr { for (i, x) in n.vals.enumerated() { walk("[\(i)]", x, depth) } }
        else { let it = v.add(n.line, "value", "value", section); t.rows.append(DRow(item: it, cells: [txt(""), md(n)])) }
        table(t, foldAfter: 16)
    }
}

// MARK: - the overview: content

struct FBox {
    var item: Int
    var title: NSAttributedString
    var sub: NSAttributedString?
    var chips: [(String, NSColor)] = []
    var lines = 2
}
struct FCol { var title: String; var boxes: [FBox] = [] }

final class FigModel {
    var cols: [FCol] = []                     // the flow (screens) or the interface (components)
    var edges: [(Int, Int, Bool)] = []        // item → item, inferred (dashed)
    var flowTitle = "Flow"
    var flowNote = ""
    var self_: Int = -1                       // the screen itself (transitions) or the component (used in)
    var trans: [(Int, Int)] = []              // transition item → destination item
    var dests: [FBox] = []
    var conds: [FBox] = []
    var usedIn: [FBox] = []
}

/// break opportunities for a name in a narrow box: after "/" in a path, at the humps of a camelCase name
/// (a zero-width space; the full name is the item's title, shown in the pane below)
func breakable(_ s: String) -> String {
    var out = ""
    var prev: Character = " "
    for ch in s {
        if ch.isUppercase && prev.isLowercase { out.append("\u{200B}") }
        out.append(ch)
        if ch == "/" { out.append("\u{200B}") }
        prev = ch
    }
    return out
}

final class SpecFigBuilder {
    let v: SpecVisual
    let s: SpecSource
    let f: FigModel
    init(_ v: SpecVisual, _ s: SpecSource) { self.v = v; self.s = s; f = v.fig }

    /// `ident`: a name or a path, broken at its humps or after "/" (never inside a word); cut with … past `lines`
    func box(_ item: Int, _ title: String, font: NSFont = SF.body, color: NSColor = Pal.fg, sub: String? = nil, chips: [(String, NSColor)] = [], lines: Int = 2, ident: Bool = false) -> FBox {
        v.items[item].boxed = true
        return FBox(item: item, title: sa(ident ? breakable(title) : title, font, color, sTightPara), sub: sub.map { sa($0, SF.small, Pal.comment, sTightPara) }, chips: chips, lines: lines)
    }
    func detail(_ parts: [(String, JNode?)]) -> NSAttributedString {
        let a = NSMutableAttributedString()
        for (label, n) in parts {
            guard let (t, _) = s.prose(n) else { continue }
            if a.length > 0 { a.append(sa("\n")) }
            if !label.isEmpty { a.append(sa(label + "\n", SF.smallBold, Pal.comment)) }
            a.append(mdAttr(t))
        }
        return a
    }
    func edge(_ a: Int, _ b: Int, inferred: Bool) {
        guard a != b, !f.edges.contains(where: { $0.0 == a && $0.1 == b }) else { return }
        f.edges.append((a, b, inferred))
        v.items[a].next.append(b); v.items[b].prev.append(a)
    }

    func build() { if s.isComponent { component() } else { screen() } }

    // MARK: screen: flow and transitions
    func screen() {
        let r = s.root
        let df = r["dataFlow"], sm = r["stateManagement"]
        var colA = FCol(title: "User Actions"), colV = FCol(title: "ViewModel"), colU = FCol(title: "UseCase"), colR = FCol(title: "Repository"), colE = FCol(title: "API")
        var actText: [(Int, String)] = []
        for a in r["userActions"]?.arr ?? [] {
            let dest = a["destination"]?.str ?? ""
            let scr = s.screenSpec(dest)
            let it = v.add(a.line, "action", oneLine(a["action"]?.str ?? "", max: 80), "User Actions", detail: detail([("", a["action"]), ("processing", a["processing"]), ("destination", a["destination"]), ("notes", a["notes"])]), target: scr.map { .file($0.rel, 0) })
            v.items[it].col = 0
            let showDest = !dest.isEmpty && !dest.hasPrefix("(") && !dest.hasPrefix("（")
            colA.boxes.append(box(it, oneLine(a["action"]?.str ?? "", max: 80), font: SF.body, sub: showDest ? "→ " + oneLine(dest, max: 50) : nil))
            actText.append((it, (a["action"]?.str ?? "") + " " + s.plain(a["processing"]) + " " + s.plain(a["notes"])))
        }
        // VM: methods and the view's event handlers, one box per name
        var vmByName: [String: Int] = [:]
        var vmText: [(Int, String)] = []
        for m in df?["viewModel"]?["methods"]?.arr ?? [] {
            let nm = m.str ?? m["name"]?.str ?? "?"
            guard vmByName[nm] == nil else { continue }
            let it = v.add(m.line, "method", nm, "ViewModel", detail: detail([("", m["description"])]), target: .binding(nm))
            v.items[it].col = 1; vmByName[nm] = it
            let pls = (m["platforms"]?.arr ?? []).compactMap { $0.str }.map { $0 == "android" ? "Android" : ($0 == "ios" ? "iOS" : $0) }
            let sub = pls.isEmpty || pls.count >= 2 ? nil : pls.joined(separator: " · ") + " のみ"
            colV.boxes.append(box(it, nm, font: SF.monoBoldS, color: Pal.decl, sub: sub, lines: 2, ident: true))
            vmText.append((it, s.plain(m["description"])))
        }
        for h in sm?["eventHandlers"]?.arr ?? [] {
            let nm = h["name"]?.str ?? "?"
            guard vmByName[nm] == nil else { continue }
            let it = v.add(h.line, "event", nm, "ViewModel", detail: detail([("", h["description"]), ("notes", h["notes"])]), target: .binding(nm))
            v.items[it].col = 1; vmByName[nm] = it
            colV.boxes.append(box(it, nm, font: SF.monoBoldS, color: Pal.wait, sub: "event（View のハンドラ）", lines: 2, ident: true))
            vmText.append((it, s.plain(h["description"]) + " " + s.plain(h["notes"])))
        }
        var ucByName: [String: Int] = [:], repoByName: [String: Int] = [:]
        var ucCalls: [(Int, [String])] = []
        for u in df?["useCases"]?.arr ?? [] {
            let nm = u["name"]?.str ?? "?"
            let ms = u["methods"]?.arr ?? []
            let it = v.add(u.line, "usecase", nm, "UseCase", detail: detail([("", u["description"])]), target: .symbol(nm))
            v.items[it].col = 2; ucByName[nm] = it
            colU.boxes.append(box(it, nm, font: SF.monoBold, color: Pal.fg, sub: ms.isEmpty ? nil : "\(ms.count) メソッド", lines: 1))
            var deps = (u["repositories"]?.arr ?? []).compactMap { $0.str }
            for m in ms { for c in m["calls"]?.arr ?? [] { if let x = c.str, let rn = x.split(separator: ".").first { deps.append(String(rn)) } } }
            ucCalls.append((it, deps))
        }
        var repoEP: [(Int, [String])] = []
        var methodOwner: [String: Int] = [:]      // a UseCase / Repository method name -> its box
        for u in df?["useCases"]?.arr ?? [] { for m in u["methods"]?.arr ?? [] { if let mn = m.str ?? m["name"]?.str, let ui = ucByName[u["name"]?.str ?? ""], mn.count >= 6 { methodOwner[mn] = ui } } }
        for rp in df?["repositories"]?.arr ?? [] {
            let nm = rp["name"]?.str ?? "?"
            let ms = rp["methods"]?.arr ?? []
            let it = v.add(rp.line, "repo", nm, "Repository", detail: detail([("", rp["description"])]), target: .symbol(nm))
            v.items[it].col = 3; repoByName[nm] = it
            colR.boxes.append(box(it, nm, font: SF.monoBold, color: Pal.fg, sub: ms.isEmpty ? nil : "\(ms.count) メソッド", lines: 1))
            var eps: [String] = []
            for m in ms {
                if let e = m["endpoint"]?.str { eps.append(e) }
                for e in m["endpoints"]?.arr ?? [] { if let x = e.str { eps.append(x) } }
            }
            repoEP.append((it, eps))
            for m in ms { if let mn = m.str ?? m["name"]?.str, mn.count >= 6, methodOwner[mn] == nil { methodOwner[mn] = it } }
        }
        var epByKey: [String: Int] = [:]
        func epKey(_ m: String, _ p: String) -> String { m.uppercased() + " " + p }
        for e in df?["apiEndpoints"]?.arr ?? [] {
            let m = (e["method"]?.str ?? "GET").uppercased(), p = e["path"]?.str ?? ""
            let d = NSMutableAttributedString(attributedString: sa(m + " " + p + "\n", SF.mono, Pal.fg))
            d.append(detail([("", e["notes"] ?? e["description"])]))
            let it = v.add(e.line, "API", m + " " + p, "API", detail: d, target: .api(m, p))
            v.items[it].col = 4; epByKey[epKey(m, p)] = it
            var b = box(it, p, font: SF.mono, lines: 2, ident: true)
            let t = sa(m + " ", SF.monoBold, chipColor(m), sTightPara); t.append(b.title); b.title = t
            colE.boxes.append(b)
        }
        // edges: declared (solid) where the spec links them, inferred (dashed) where a text names the next one
        func paths(_ text: String) -> [Int] {
            let named = epByKey.filter { specHasPath(text, $0.key) }.map { $0.value }
            if !named.isEmpty { return named }
            return epByKey.filter { k, _ in let p = String(k.split(separator: " ", maxSplits: 1).last ?? ""); return p.count >= 6 && specHasPath(text, p) }.map { $0.value }
        }
        for (a, text) in actText {
            for (nm, vi) in vmByName where mentions(text, nm) { edge(a, vi, inferred: true) }
            if v.items[a].next.isEmpty {
                // an action that names no VM member: the use case, repository or method its text names
                for (nm, ui) in ucByName where mentions(text, nm) { edge(a, ui, inferred: true) }
                for (nm, ri) in repoByName where mentions(text, nm) { edge(a, ri, inferred: true) }
                for (mn, oi) in methodOwner where mentions(text, mn) { edge(a, oi, inferred: true) }
            }
        }
        for (vi, text) in vmText {
            for (nm, ui) in ucByName where mentions(text, nm) { edge(vi, ui, inferred: true) }
            for (nm, ri) in repoByName where mentions(text, nm) { edge(vi, ri, inferred: true) }
            for (mn, oi) in methodOwner where mentions(text, mn) { edge(vi, oi, inferred: true) }
            // no use case or repository named: an API path in the text
            if v.items[vi].next.isEmpty { for ei in paths(text) { edge(vi, ei, inferred: true) } }
        }
        for (ui, deps) in ucCalls { for d in deps { if let ri = repoByName[d] { edge(ui, ri, inferred: false) } } }
        for (ri, eps) in repoEP {
            for e in eps {
                let parts = e.split(separator: " ", maxSplits: 1).map(String.init)
                guard parts.count == 2 else { continue }
                if let ei = epByKey[epKey(parts[0], parts[1])] { edge(ri, ei, inferred: false) }
                else {
                    let it = v.add(v.items[ri].line, "API", parts[0].uppercased() + " " + parts[1], "API", detail: sa("apiEndpoints に無いエンドポイント（repository の endpoint から）", SF.small, Pal.comment),
                                   target: .api(parts[0].uppercased(), parts[1]))
                    v.items[it].col = 4; epByKey[epKey(parts[0], parts[1])] = it
                    var b = box(it, parts[1], font: SF.mono, color: Pal.comment, lines: 2, ident: true)
                    let t = sa(parts[0].uppercased() + " ", SF.monoBold, chipColor(parts[0].uppercased()), sTightPara); t.append(b.title); b.title = t
                    colE.boxes.append(b)
                    edge(ri, it, inferred: false)
                }
            }
        }
        f.cols = [colA, colV, colU, colR, colE].filter { !$0.boxes.isEmpty }
        let inferred = f.edges.filter { $0.2 }.count
        f.flowNote = "実線 = spec が結ぶもの（calls・repositories・endpoint）・点線 = 説明文からの推定 \(inferred) 本"

        // transitions: this screen → condition → destination
        let trs = r["transitions"]?.arr ?? []
        if !trs.isEmpty {
            f.self_ = v.add(r["transitions"]!.line, "screen", s.root["metadata"]?["name"]?.str ?? v.title, "Transitions")
            v.items[f.self_].boxed = true
            var destIx: [String: Int] = [:]
            for x in trs {
                let dest = x["destination"]?.str ?? ""
                let scr = s.screenSpec(dest)
                let cond = oneLine(x["condition"]?.str ?? "", max: 140)
                let ci = v.add(x.line, "transition", cond, "Transitions", detail: detail([("", x["condition"]), ("destination", x["destination"]), ("notes", x["notes"])]), target: scr.map { .file($0.rel, 0) })
                f.conds.append(box(ci, cond, font: SF.body, lines: 2))
                let key = scr?.rel ?? oneLine(dest, max: 60)
                let di: Int
                if let d = destIx[key] { di = d } else {
                    let label = scr.map { pascal($0.id) } ?? oneLine(dest, max: 60)
                    di = v.add(x.line, scr != nil ? "screen" : "destination", label, "Transitions", detail: sa(dest, SF.body), target: scr.map { .file($0.rel, 0) })
                    destIx[key] = di
                    var sub: String?
                    if let sc = scr { sub = sc.app.displayNames[sc.id] ?? sc.id }
                    else if dest.count > 60 { sub = nil }
                    f.dests.append(box(di, label, font: scr != nil ? SF.monoBold : SF.body, color: scr != nil ? Pal.mMod : Pal.fg, sub: sub, chips: scr != nil ? (KeyHints.specChip.map { [($0, Pal.mMod)] } ?? []) : [], lines: 2))
                }
                f.trans.append((ci, di))
            }
        }
    }

    // MARK: component: props → component (slots and internal states inside) → events; the screens it is used in
    func component() {
        let r = s.root
        var colP = FCol(title: "Props"), colC = FCol(title: "Component"), colE = FCol(title: "Exposed Events")
        for x in r["props"]?["items"]?.arr ?? [] {
            let nm = x["name"]?.str ?? "?"
            let req = (x["required"]?.str ?? "true") == "true"
            let it = v.add(x.line, "prop", nm, "Props", detail: detail([("", x["description"]), ("notes", x["notes"])]))
            v.items[it].col = 0
            colP.boxes.append(box(it, nm, font: SF.monoBold, color: Pal.decl, sub: x["type"]?.str, chips: req ? [("required", Pal.mDel)] : [], lines: 1))
        }
        let md = r["metadata"]
        let ci = v.add(md?.line ?? 1, "component", md?["name"]?.str ?? v.title, "Component", detail: s.prose(md?["description"]).map { mdAttr($0.0) })
        v.items[ci].col = 1
        var slots: [String] = []
        for x in r["slots"]?["items"]?.arr ?? [] { slots.append(x["name"]?.str ?? "?") }
        colC.boxes.append(box(ci, md?["name"]?.str ?? v.title, font: SF.h3, color: Pal.fg, sub: (md?["displayName"]?.str ?? "") + (slots.isEmpty ? "" : "\nslot: " + slots.joined(separator: ", ")), lines: 1))
        for x in r["slots"]?["items"]?.arr ?? [] {
            let it = v.add(x.line, "slot", x["name"]?.str ?? "?", "Component", detail: detail([("", x["description"])]))
            v.items[it].col = 1
            colC.boxes.append(box(it, "slot  " + (x["name"]?.str ?? "?"), font: SF.mono, color: Pal.binding, lines: 1))
        }
        for x in r["stateManagement"]?["exposedEvents"]?.arr ?? [] {
            let nm = x["name"]?.str ?? "?"
            let it = v.add(x.line, "event", nm, "Exposed Events", detail: detail([("", x["description"])]), target: .binding(nm))
            v.items[it].col = 2
            colE.boxes.append(box(it, nm, font: SF.monoBold, color: Pal.wait, lines: 1))
            edge(ci, it, inferred: false)
        }
        for b in colP.boxes { edge(b.item, ci, inferred: false) }
        // internal states sit under the component box
        for x in r["stateManagement"]?["internalStates"]?.arr ?? [] {
            let it = v.add(x.line, "state", x["name"]?.str ?? "?", "Component", detail: detail([("", x["description"])]))
            v.items[it].col = 1
            colC.boxes.append(box(it, x["name"]?.str ?? "?", font: SF.mono, color: Pal.type, sub: "内部状態 · " + (x["type"]?.str ?? ""), lines: 1))
        }
        f.cols = [colP, colC, colE].filter { !$0.boxes.isEmpty }
        f.flowTitle = "Interface"
        f.flowNote = "props が入り、イベントが出る。slot と内部状態はコンポーネントの中"
        if let us = r["usage"]?["usedInScreens"], !us.arr.isEmpty {
            f.self_ = v.add(us.line, "component", md?["name"]?.str ?? v.title, "Used In")
            v.items[f.self_].boxed = true
            for x in us.arr {
                let nm = x.str ?? ""
                let scr = s.screenSpec(nm) ?? s.screenSpec(nm.replacingOccurrences(of: ".json", with: ""))
                let it = v.add(x.line, "screen", nm, "Used In", target: scr.map { .file($0.rel, 0) })
                f.usedIn.append(box(it, scr.map { pascal($0.id) } ?? nm, font: SF.monoBold, color: scr != nil ? Pal.mMod : Pal.fg, sub: scr.flatMap { $0.app.displayNames[$0.id] }, chips: scr != nil ? (KeyHints.specChip.map { [($0, Pal.mMod)] } ?? []) : [], lines: 1))
            }
        }
    }
}
