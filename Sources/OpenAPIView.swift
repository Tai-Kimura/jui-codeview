import AppKit

// The OpenAPI (swagger) view: a JSON OpenAPI 3 / Swagger 2 document as a page like the spec view. On top the API's
// title, version and servers, and its tags with their operations; then a section per tag with a row per operation
// (method, path, summary, what goes in and what comes back); then the schemas (folded), a table of fields each.
// An operation's whole text (parameters, request body, responses and their fields) is in the pane below; b on an
// operation goes to the schema it returns, on a field to the schema it names. m switches with the raw JSON.

/// a schema name in a type: the JSON line of its definition on this page (⌘-click goes there)
let specLinkKey = NSAttributedString.Key("juiSpecLink")
/// the schema a link names (beside specLinkKey): its line can hold more than one item when the JSON puts several keys
/// on one line (the Schemas heading, the schema), so the jump looks for the schema by its name (later-d D2)
let specLinkNameKey = NSAttributedString.Key("juiSpecLinkName")

/// JSON files read as OpenAPI and found not to be one (they stay raw JSON)
nonisolated(unsafe) var notOpenAPI = Set<String>()

/// a JSON file that may be an OpenAPI document: named *swagger* / *openapi*, or under a docs/api folder
func isOpenAPICandidate(_ rel: String) -> Bool {
    let low = rel.lowercased()
    guard low.hasSuffix(".json"), !notOpenAPI.contains(rel) else { return false }
    for suf in [".spec.json", ".component.json", ".test.json", ".mock.json"] where low.hasSuffix(suf) { return false }
    let base = (low as NSString).lastPathComponent
    return base.contains("swagger") || base.contains("openapi") || low.hasPrefix("docs/api/") || low.contains("/docs/api/")
}
func isOpenAPIRoot(_ r: JNode) -> Bool { (r["openapi"] != nil || r["swagger"] != nil) && r["paths"]?.k == .obj }

func buildOpenAPIVisual(_ p: Project, rel: String, root: JNode) -> SpecVisual {
    let src = SpecSource(p: p, rel: rel, root: root, texts: [:])
    let v = SpecVisual(rel: rel, isComponent: false)
    v.title = root["info"]?["title"]?.str ?? (rel as NSString).lastPathComponent
    v.app = src.app
    v.detailsBelow = true
    OpenAPIDocBuilder(v, src).build()
    return v
}

final class OpenAPIDocBuilder {
    /// the word before a schema's name in a jump target (.local): what b reads the schema's name back from
    static let schemaWord = "スキーマ "
    let v: SpecVisual
    let b: SpecDocBuilder
    let root: JNode
    var schemaPrefix = "#/components/schemas/"
    var schemasNode: JNode?
    var schemaLine: [String: Int] = [:]          // a schema's name -> its line (b goes there)
    var usedBy: [String: [String]] = [:]         // a schema's name -> the operations that name it

    struct Op { let method: String; let path: String; let node: JNode; let pathNode: JNode }

    init(_ v: SpecVisual, _ src: SpecSource) {
        self.v = v; self.root = src.root
        b = SpecDocBuilder(v, src, nil)
        if root["swagger"] != nil, let d = root["definitions"] { schemaPrefix = "#/definitions/"; schemasNode = d } else { schemasNode = root["components"]?["schemas"] }
        for (k, n) in schemasNode?.members ?? [] { schemaLine[k] = n.line }
    }

    // MARK: references and types

    /// a local reference ("#/components/schemas/Item") as the node it names
    func resolve(_ ref: String) -> JNode? {
        guard ref.hasPrefix("#/") else { return nil }
        var n: JNode? = root
        for part in ref.dropFirst(2).split(separator: "/") {
            let k = part.replacingOccurrences(of: "~1", with: "/").replacingOccurrences(of: "~0", with: "~")
            if let x = n, x.k == .arr { n = Int(k).flatMap { x.vals.indices.contains($0) ? x.vals[$0] : nil } } else { n = n?[k] }
        }
        return n
    }
    func refName(_ ref: String) -> String { String(ref.split(separator: "/").last ?? Substring(ref)) }
    /// a parameter, request body or response written as a $ref: what it points to
    func deref(_ n: JNode?) -> JNode? {
        var x = n, k = 0
        while let r = x?["$ref"]?.str, k < 8, let y = resolve(r) { x = y; k += 1 }
        return x
    }
    /// the schema a type names: the first $ref in it, through arrays, maps and compositions
    func refIn(_ s: JNode?) -> String? {
        guard let s, s.k == .obj else { return nil }
        if let r = s["$ref"]?.str { return r }
        if let r = refIn(s["items"]) { return r }
        for k in ["allOf", "oneOf", "anyOf"] { for x in s[k]?.arr ?? [] { if let r = refIn(x) { return r } } }
        return refIn(s["additionalProperties"])
    }
    /// a schema in one line: "Item", "[Item]", "string(uuid)", "string: a | b", "A | B", "{string: Item}"
    func typeText(_ s: JNode?, depth: Int = 0) -> String {
        guard let s, s.k == .obj else { return s?.k == .bool ? "any" : "?" }
        if depth > 4 { return "…" }
        if let r = s["$ref"]?.str { return refName(r) }
        for (k, sep) in [("oneOf", " | "), ("anyOf", " | "), ("allOf", " & ")] {
            if let xs = s[k]?.arr, !xs.isEmpty, s["properties"] == nil { return xs.map { typeText($0, depth: depth + 1) }.joined(separator: sep) }
        }
        var t = s["type"]?.str ?? s["type"]?.arr.compactMap { $0.str }.joined(separator: " | ") ?? ""
        if t.isEmpty { t = s["properties"] != nil ? "object" : (s["items"] != nil ? "array" : "any") }
        if t.hasPrefix("array") { t = "[" + typeText(s["items"], depth: depth + 1) + "]" }
        else if t.hasPrefix("object"), let ap = s["additionalProperties"], ap.k == .obj { t = "{string: " + typeText(ap, depth: depth + 1) + "}" }
        if let f = s["format"]?.str { t += "(\(f))" }
        if let e = s["enum"]?.arr, !e.isEmpty { t += ": " + e.prefix(6).map { $0.str ?? "null" }.joined(separator: " | ") + (e.count > 6 ? " | …" : "") }
        if s["nullable"]?.str == "true" { t += "?" }
        return t
    }
    /// every $ref a type names (through arrays, maps and compositions)
    func refs(_ s: JNode?, depth: Int = 0) -> [String] {
        guard let s, s.k == .obj, depth <= 4 else { return [] }
        if let r = s["$ref"]?.str { return [r] }
        var out = refs(s["items"], depth: depth + 1) + refs(s["additionalProperties"], depth: depth + 1)
        for k in ["allOf", "oneOf", "anyOf"] { for x in s[k]?.arr ?? [] { out += refs(x, depth: depth + 1) } }
        return out
    }
    /// a type in one line, each schema name in it a link to its definition (⌘-click)
    func typeAttr(_ s: JNode?, _ font: NSFont = SF.monoSmall, _ color: NSColor = Pal.type) -> NSMutableAttributedString {
        let txt = typeText(s)
        let a = sa(txt, font, color)
        for r in Set(refs(s)) where r.hasPrefix(schemaPrefix) {
            let nm = refName(r)
            guard let line = schemaLine[nm] else { continue }
            var from = txt.startIndex
            while let f = txt.range(of: nm, range: from..<txt.endIndex) {
                let before = f.lowerBound == txt.startIndex ? " " : txt[txt.index(before: f.lowerBound)]
                let after = f.upperBound == txt.endIndex ? " " : txt[f.upperBound]
                func word(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "_" }
                if !word(before) && !word(after) { a.addAttributes([specLinkKey: line, specLinkNameKey: nm, .foregroundColor: Pal.mMod], range: NSRange(f, in: txt)) }
                from = f.upperBound
            }
        }
        return a
    }
    /// the fields of an object schema (allOf merged), with whether each is required
    func fields(_ s0: JNode?, seen: Set<String> = []) -> [(String, JNode, Bool)] {
        guard var s = s0, s.k == .obj else { return [] }
        var seen = seen
        if let r = s["$ref"]?.str { guard !seen.contains(r), let x = resolve(r) else { return [] }; seen.insert(r); s = x }
        var out: [(String, JNode, Bool)] = []
        for x in s["allOf"]?.arr ?? [] { out += fields(x, seen: seen) }
        let req = Set(s["required"]?.arr.compactMap { $0.str } ?? [])
        for (k, n) in s["properties"]?.members ?? [] { out.append((k, n, req.contains(k))) }
        return out
    }
    /// a request body or response's schema: its JSON media type first (OpenAPI 3), or its own schema (Swagger 2)
    func media(_ n: JNode?) -> (String, JNode?)? {
        guard let n else { return nil }
        if let c = n["content"], c.k == .obj, !c.keys.isEmpty {
            let i = c.keys.firstIndex(of: "application/json") ?? c.keys.firstIndex { $0.contains("json") } ?? 0
            return (c.keys[i], c.vals[i]["schema"])
        }
        return n["schema"].map { ("", $0) }
    }

    // MARK: operations

    func operations() -> [Op] {
        var out: [Op] = []
        for (p, pn) in root["paths"]?.members ?? [] where pn.k == .obj {
            for (m, on) in pn.members where httpMethods.contains(m.lowercased()) && on.k == .obj { out.append(Op(method: m.uppercased(), path: p, node: on, pathNode: pn)) }
        }
        return out
    }
    func params(_ op: Op) -> [JNode] {
        var out: [JNode] = [], names = Set<String>()
        for x in (op.node["parameters"]?.arr ?? []) + (op.pathNode["parameters"]?.arr ?? []) {
            guard let d = deref(x), let nm = d["name"]?.str, !names.contains(nm + "|" + (d["in"]?.str ?? "")) else { continue }
            names.insert(nm + "|" + (d["in"]?.str ?? "")); out.append(d)
        }
        return out
    }
    /// the request body: OpenAPI 3's requestBody, or Swagger 2's body parameter
    func body(_ op: Op) -> (String, JNode?)? {
        if let rb = deref(op.node["requestBody"]) { return media(rb) }
        if let bp = params(op).first(where: { $0["in"]?.str == "body" }) { return ("", bp["schema"]) }
        return nil
    }
    func responses(_ op: Op) -> [(String, JNode)] {
        (op.node["responses"]?.members ?? []).compactMap { c, r in deref(r).map { (c, $0) } }
    }
    /// the success response that carries something (2xx with a schema, else the first 2xx)
    func success(_ op: Op) -> (String, JNode?)? {
        let rs = responses(op).filter { $0.0.hasPrefix("2") }
        if let (c, r) = rs.first(where: { media($0.1)?.1 != nil }) { return (c, media(r)?.1) }
        return rs.first.map { ($0.0, nil) }
    }

    // MARK: text

    func fieldLines(_ s: JNode?, _ a: NSMutableAttributedString, indent: Int, depth: Int = 0) {
        for (k, n, req) in fields(s) {
            a.append(sa("\n" + String(repeating: "    ", count: indent), SF.monoSmall))
            a.append(sa(k, SF.monoSmall, Pal.decl)); a.append(sa("  ", SF.monoSmall)); a.append(typeAttr(n))
            if req { a.append(sa("  必須", SF.small, Pal.mDel)) }
            if let d = n["description"]?.str ?? deref(n)?["description"]?.str, !d.isEmpty, n["$ref"] == nil { a.append(sa("  — " + oneLine(d, max: 90), SF.small, Pal.comment)) }
            // an object written inline (not a named schema) shows its own fields under it
            let inner = n["type"]?.str == "array" ? n["items"] : n
            if depth < 3, let i = inner, i["$ref"] == nil, i["properties"] != nil || i["allOf"] != nil { fieldLines(i, a, indent: indent + 1, depth: depth + 1) }
        }
    }
    func label(_ t: String, _ a: NSMutableAttributedString) { a.append(sa("\n\n" + t, SF.smallBold, Pal.comment)) }

    func opDetail(_ op: Op) -> NSAttributedString {
        let o = op.node
        // the method and path are the pane's own heading
        let a = NSMutableAttributedString()
        if let s = o["summary"]?.str { a.append(sa(s, SF.bodyBold, Pal.fg)) }
        if let d = o["description"]?.str, !d.isEmpty { a.append(sa("\n")); a.append(mdAttr(d)) }
        var meta: [String] = []
        if let id = o["operationId"]?.str { meta.append("operationId " + id) }
        let tags = o["tags"]?.arr.compactMap { $0.str } ?? []
        if !tags.isEmpty { meta.append("tags " + tags.joined(separator: ", ")) }
        if o["deprecated"]?.str == "true" { meta.append("deprecated") }
        if let sec = o["security"]?.arr { meta.append(sec.isEmpty ? "認証なし" : "認証 " + sec.flatMap { $0.keys }.joined(separator: ", ")) }
        if !meta.isEmpty { a.append(sa((a.length > 0 ? "\n" : "") + meta.joined(separator: "  ·  "), SF.small, Pal.comment)) }
        let ps = params(op).filter { $0["in"]?.str != "body" }
        if !ps.isEmpty {
            label("パラメータ", a)
            for x in ps {
                a.append(sa("\n" + (x["name"]?.str ?? "?"), SF.monoSmall, Pal.decl))
                a.append(sa("  " + (x["in"]?.str ?? "") + "  ", SF.monoSmall, Pal.type)); a.append(typeAttr(x["schema"] ?? x))
                if x["required"]?.str == "true" { a.append(sa("  必須", SF.small, Pal.mDel)) }
                if let d = x["description"]?.str, !d.isEmpty { a.append(sa("  — " + oneLine(d, max: 90), SF.small, Pal.comment)) }
            }
        }
        if let (mt, s) = body(op) {
            label("リクエスト" + (mt.isEmpty ? "" : "  " + mt), a)
            a.append(sa("\n", SF.monoSmall)); a.append(typeAttr(s))
            fieldLines(s, a, indent: 1)
        }
        let rs = responses(op)
        if !rs.isEmpty {
            label("レスポンス", a)
            for (c, r) in rs {
                let s = media(r)?.1
                a.append(sa("\n" + c, SF.monoBold, c.hasPrefix("2") ? Pal.mAdd : (c.hasPrefix("4") || c.hasPrefix("5") ? Pal.mDel : Pal.fg)))
                if let d = r["description"]?.str { a.append(sa("  " + oneLine(d, max: 100), SF.small, Pal.fg)) }
                if s != nil { a.append(sa("  → ", SF.monoSmall, Pal.type)); a.append(typeAttr(s)) }
                if c.hasPrefix("2") { fieldLines(s, a, indent: 1) }
            }
        }
        return a
    }

    /// the row's last column: what goes in (path and query parameters, the body) and what comes back
    func ioCell(_ op: Op) -> NSAttributedString {
        let a = NSMutableAttributedString()
        let ins = params(op).filter { ["path", "query"].contains($0["in"]?.str ?? "") }.compactMap { $0["name"]?.str }
        let inTxt = ins.joined(separator: ", ")
        if !inTxt.isEmpty { a.append(sa("← " + inTxt, SF.monoSmall, Pal.fg)) }
        if let (_, s) = body(op) {
            a.append(sa(a.length == 0 ? "← body " : " · body ", SF.monoSmall, Pal.fg)); a.append(typeAttr(s, SF.monoSmall, Pal.fg))
        }
        if let (c, s) = success(op) {
            if a.length > 0 { a.append(sa("\n")) }
            a.append(sa("→ " + c, SF.monoSmall, Pal.type))
            if let s { a.append(sa(" ", SF.monoSmall)); a.append(typeAttr(s)) }
        }
        let errs = responses(op).map { $0.0 }.filter { !$0.hasPrefix("2") }
        if !errs.isEmpty { a.append(sa((a.length > 0 ? "   " : "") + errs.joined(separator: " "), SF.small, Pal.comment)) }
        return a
    }

    func schemaTarget(_ ref: String?) -> SpecTarget? {
        guard let r = ref, r.hasPrefix(schemaPrefix) else { return nil }
        let nm = refName(r)
        return schemaLine[nm].map { .local(OpenAPIDocBuilder.schemaWord + nm, $0) }
    }

    // MARK: the page

    func build() {
        let info = root["info"]
        let ops = operations()
        // which schemas each operation names (directly), for "使う API" under a schema
        for op in ops {
            var refs = Set<String>()
            for x in params(op) { if let r = refIn(x["schema"]) { refs.insert(r) } }
            if let r = refIn(body(op)?.1) { refs.insert(r) }
            for (_, r) in responses(op) { if let x = refIn(media(r)?.1) { refs.insert(x) } }
            for r in refs where r.hasPrefix(schemaPrefix) { usedBy[refName(r), default: []].append(op.method + " " + op.path) }
        }
        // title
        let ver = root["openapi"]?.str.map { "OpenAPI " + $0 } ?? root["swagger"]?.str.map { "Swagger " + $0 } ?? "OpenAPI"
        let ti = v.add(info?.line ?? 1, "api", v.title, "Overview", detail: (info?["description"]?.str).map { mdAttr($0) })
        let t = sa(v.title, SF.title, Pal.fg)
        var chips: [(String, NSColor)] = [(ver, Pal.mMod)]
        if let x = info?["version"]?.str { chips.append(("v" + x, Pal.comment)) }
        var meta = ["パス \(root["paths"]?.keys.count ?? 0)", "操作 \(ops.count)", "スキーマ \(schemaLine.count)"]
        let servers = (root["servers"]?.arr ?? []).compactMap { $0["url"]?.str } + [root["host"]?.str.map { $0 + (root["basePath"]?.str ?? "") }].compactMap { $0 }
        if !servers.isEmpty { meta.append("サーバー " + servers.joined(separator: ", ")) }
        v.blocks.append((.title(ti, t, chips, sa(meta.joined(separator: "   ·   "), SF.small, Pal.comment)), -1))
        b.section = "Overview"
        if let d = info?["description"] { b.prose(d) }

        // tags in the document's order, then tags only operations name, then operations without one
        var tagNodes: [String: JNode] = [:]
        var order: [String] = []
        for tn in root["tags"]?.arr ?? [] { if let nm = tn["name"]?.str, tagNodes[nm] == nil { tagNodes[nm] = tn; order.append(nm) } }
        var byTag: [String: [Op]] = [:]
        for op in ops {
            let tags = op.node["tags"]?.arr.compactMap { $0.str } ?? []
            for tg in tags.isEmpty ? ["(タグなし)"] : tags {
                if byTag[tg] == nil, !order.contains(tg) { order.append(tg) }
                byTag[tg, default: []].append(op)
            }
        }
        order = order.filter { byTag[$0] != nil }
        // the tags at a glance: how many operations of each method
        if !order.isEmpty {
            b.h3("Tags", node: root["tags"] ?? root["paths"], key: "tags")
            let tt = DTable(["Tag", "操作", "Description"])
            for tg in order {
                let os = byTag[tg] ?? []
                let tn = tagNodes[tg]
                let line = tn?["name"]?.line ?? os.first?.pathNode.line ?? 1
                let it = v.add(line, "tag", tg, "Overview", detail: (tn?["description"]?.str).map { mdAttr($0) },
                               target: .local("タグ " + tg, tn?.line ?? os.first?.pathNode.line ?? 1))
                var counts: [(String, NSColor)] = [("\(os.count)", Pal.fg)]
                for m in ["GET", "POST", "PUT", "PATCH", "DELETE"] { let n = os.filter { $0.method == m }.count; if n > 0 { counts.append(("\(m) \(n)", chipColor(m))) } }
                tt.rows.append(DRow(item: it, cells: [b.txt(tg, SF.monoBold, Pal.decl), .chips(counts), b.md(tn?["description"])]))
            }
            b.table(tt, foldAfter: 40)
        }

        for tg in order {
            let os = byTag[tg] ?? []
            let tn = tagNodes[tg]
            b.h2(tg, key: "paths", node: tn ?? os[0].pathNode, count: os.count)
            if let d = tn?["description"] { b.prose(d) }
            let t = DTable(["Method", "Path", "Summary", "入出力"])
            for op in os {
                let dep = op.node["deprecated"]?.str == "true"
                let target = schemaTarget(refIn(success(op)?.1)) ?? schemaTarget(refIn(body(op)?.1))
                let it = v.add(op.node.line, op.method, op.method + " " + op.path, tg, detail: opDetail(op), target: target)
                var ch: [(String, NSColor)] = [(op.method, chipColor(op.method))]
                if dep { ch.append(("deprecated", Pal.comment)) }
                let path = sa(op.path, SF.mono, dep ? Pal.comment : Pal.fg)
                let sum = NSMutableAttributedString(attributedString: sa(op.node["summary"]?.str ?? "", SF.body, Pal.fg))
                if let id = op.node["operationId"]?.str { sum.append(sa((sum.length > 0 ? "\n" : "") + id, SF.monoSmall, Pal.comment)) }
                t.rows.append(DRow(item: it, cells: [.chips(ch), .text(path), .text(sum), .text(ioCell(op))]))
            }
            b.table(t, foldAfter: 100_000)
        }

        // the schemas, folded: a table of fields each (b on a field: the schema it names)
        if let sn = schemasNode, !sn.keys.isEmpty {
            b.h2("Schemas", key: schemaPrefix.dropFirst(2).replacingOccurrences(of: "/", with: "."), node: sn, folded: true, count: sn.keys.count)
            for (name, s) in sn.members {
                let fs = fields(s)
                let d = typeAttr(s)
                if let x = s["description"]?.str, !x.isEmpty { d.append(sa("\n")); d.append(mdAttr(x)) }
                if !fs.isEmpty { label("フィールド", d); fieldLines(s, d, indent: 0) }
                if let us = usedBy[name], !us.isEmpty {
                    label("使う API（直接）", d)
                    for u in us.prefix(20) { d.append(sa("\n" + u, SF.monoSmall, Pal.fg)) }
                    if us.count > 20 { d.append(sa("\nほか \(us.count - 20) 件", SF.small, Pal.comment)) }
                }
                let title = fs.isEmpty && s["properties"] == nil ? name + "   " + typeText(s) : name
                b.h4(title, node: s, kind: "schema", detail: d)
                if let x = s["description"]?.str, !x.isEmpty { b.prose(s["description"], indent: 0) }
                guard !fs.isEmpty else { continue }
                let t = DTable(["Field", "Type", "必須", "Description"])
                for (k, n, req) in fs {
                    let fd = typeAttr(n)
                    if req { fd.put("  必須", SF.small, Pal.mDel) }
                    if let x = n["description"]?.str, !x.isEmpty { fd.append(sa("\n")); fd.append(mdAttr(x)) }
                    if let e = n["enum"]?.arr, e.count > 6 { fd.append(sa("\n" + e.map { $0.str ?? "null" }.joined(separator: " | "), SF.monoSmall, Pal.fg)) }
                    let it = v.add(n.line, "field", name + "." + k, "Schemas", detail: fd, target: schemaTarget(refIn(n)))
                    t.rows.append(DRow(item: it, cells: [b.txt(k, SF.mono, Pal.decl), .text(typeAttr(n)),
                                                         req ? .chips([("必須", Pal.mDel)]) : b.txt(""), b.txt(oneLine(n["description"]?.str ?? "", max: 160), SF.body, Pal.fg)]))
                }
                b.table(t, foldAfter: 16)
            }
        }
        b.block(.gap(40))
    }
}
