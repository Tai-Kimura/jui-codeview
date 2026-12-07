import AppKit

// The attributes of a layout node, beside the spec view while a component row is selected: a sketch of how it looks
// (its box, colours, corner radius, text and children, laid out from the layout's attributes on a 390 pt wide screen),
// where it sits on the screen, then its attributes in groups with what makes each one visible (a swatch for a colour,
// margin and padding as nested boxes, the text in its own size, weight and colour). The app's colors.json, the
// screen's strings, a style file and an image are read when a node needs them; nothing runs while the panel sits still.

// MARK: - the app's resources

func parseHexColor(_ s: String) -> NSColor? {
    var h = s.trimmingCharacters(in: .whitespaces)
    guard h.hasPrefix("#") else { return nil }
    h.removeFirst()
    if h.count == 3 || h.count == 4 { h = h.map { "\($0)\($0)" }.joined() }
    guard let v = UInt64(h, radix: 16) else { return nil }
    func c(_ shift: UInt64) -> CGFloat { CGFloat((v >> shift) & 0xFF) / 255 }
    switch h.count {
    case 6: return NSColor(srgbRed: c(16), green: c(8), blue: c(0), alpha: 1)
    case 8: return NSColor(srgbRed: c(16), green: c(8), blue: c(0), alpha: c(24))    // #AARRGGBB, as the layouts write it
    default: return nil
    }
}

/// a file's modification time and size: what a cached read is checked against (nil = no such file)
struct FileStamp: Equatable { let sec: Int; let nsec: Int; let size: Int64 }
func fileStamp(_ path: String) -> FileStamp? {
    var st = stat()
    guard stat(path, &st) == 0 else { return nil }
    return FileStamp(sec: Int(st.st_mtimespec.tv_sec), nsec: Int(st.st_mtimespec.tv_nsec), size: Int64(st.st_size))
}

/// the colours, the screen's strings, styles, images and other layouts of one app of one project. Everything kept is
/// checked against its file once per sketch (batch): an agent's edit shows the next time a node is selected.
final class LayoutRes {
    let top: String
    let app: JApp
    private var colors: [String: (NSColor, String)]?
    private var colorsStamp: FileStamp?
    private var groups: [String: [String: (ja: String?, en: String?)]] = [:]
    private var groupNames: [String]?
    private var stray: [String: (ja: String?, en: String?)?] = [:]
    private var stringsStamp: FileStamp?
    private var styles: [String: (node: JNode?, stamp: FileStamp?)] = [:]
    private var images: [String: (image: NSImage?, rel: String?, stamp: FileStamp?)] = [:]
    private var layouts: [String: (tree: (LNode, String)?, stamp: FileStamp?)] = [:]
    /// strings.json's bytes, held only while one sketch is laid out (a screen and its cells read several groups)
    private var pinned: [UInt8]?
    private var batching = false
    /// top's real path, taken once (as VDiskFiles.topReal; 6k): nil when it cannot be resolved (nothing is inside)
    private let topReal: String?
    init(top: String, app: JApp) { self.top = top; self.app = app; topReal = realpathStr(top) }

    /// 12 2.1 (6j): the real path of top/rel when it is under top's real path (a link out of the project is not
    /// listed or stat'ed; safeRead checks the same before it reads)
    private func inside(_ rel: String) -> String? {
        guard let root = topReal, let real = realpathStr(top + "/" + rel), real.hasPrefix(root + "/") else { return nil }
        return real
    }
    private func stamp(_ rel: String) -> FileStamp? { inside(rel).flatMap { fileStamp($0) } }

    func batch<T>(_ f: () -> T) -> T {
        refresh()
        batching = true
        defer { batching = false; pinned = nil }
        return f()
    }
    /// drop what changed on disk since it was read (a stat per kept file; an image that was missing is looked for again)
    private func refresh() {
        let ss = stamp(app.stringsFile)
        if ss != stringsStamp { groups = [:]; groupNames = nil; stray = [:]; stringsStamp = ss }
        if colors != nil, stamp(app.colorsFile) != colorsStamp { colors = nil }
        layouts = layouts.filter { stamp($0.key) == $0.value.stamp }
        styles = styles.filter { stamp(app.stylesDir + "/" + $0.key + ".json") == $0.value.stamp }
        images = images.filter { e in e.value.rel.map { stamp($0) == e.value.stamp } ?? false }
    }
    private func stringsBytes() -> [UInt8]? {
        if let p = pinned { return p }
        guard case .text(let d, _) = safeRead(root: top, rel: app.stringsFile) else { return nil }
        let b = [UInt8](d)
        if batching { pinned = b }
        return b
    }

    /// another layout of the app by its reference ("common/header", "list/item_cell"): (its tree, its path)
    func layout(_ ref: String) -> (LNode, String)? {
        let clean = ref.hasSuffix(".json") ? ref : ref + ".json"
        let rel = app.layoutsDir + "/" + clean
        if let l = layouts[rel] { return l.tree }
        if layouts.count > 48 { layouts.removeAll() }
        let st = stamp(rel)
        var out: (LNode, String)?
        if st != nil, case .text(let d, _) = safeRead(root: top, rel: rel), let j = JReader.parse(d), let t = layoutTree(j) { out = (t, rel) }
        layouts[rel] = (out, st)
        return out
    }

    func color(_ v: String) -> (NSColor, String)? {
        if v.hasPrefix("#") { return parseHexColor(v).map { ($0, v.uppercased()) } }
        if colors == nil {
            colorsStamp = stamp(app.colorsFile)
            var m: [String: (NSColor, String)] = [:]
            if case .text(let d, _) = safeRead(root: top, rel: app.colorsFile), let j = JReader.parse(d), j.k == .obj {
                for (k, x) in j.members { if let s = x.str, let c = parseHexColor(s) { m[k] = (c, s.uppercased()) } }
            }
            colors = m
        }
        return colors?[v]
    }

    /// the keys of one group of strings.json (a screen's group is its layout's name)
    private func table(_ g: String) -> [String: (ja: String?, en: String?)] {
        if let m = groups[g] { return m }
        if groups.count > 24 { groups.removeAll() }
        var m: [String: (ja: String?, en: String?)] = [:]
        if let b = stringsBytes(), let r = jsonMember(b, key: g, depth: 1), let j = JReader.parse(Data(b[r])), j.k == .obj {
            for (k, x) in j.members { m[k] = langs(x) }
        }
        groups[g] = m
        return m
    }
    /// a strings key: in the layout's own group, as "<group>_<key>" of any group (its own included; the longest group
    /// name that fits), or anywhere in the file
    func text(_ key: String, group g: String) -> (ja: String?, en: String?)? {
        if let t = table(g)[key] { return t }
        if let t = stray[key] { return t }
        var found: (ja: String?, en: String?)?
        if groupNames == nil, let b = stringsBytes() { groupNames = jsonKeys(b, depth: 1).sorted { $0.count > $1.count } }
        for name in groupNames ?? [] where key.count > name.count + 1 && key.hasPrefix(name + "_") {
            if let t = table(name)[String(key.dropFirst(name.count + 1))] { found = t; break }
        }
        if found == nil, let b = stringsBytes(), let r = jsonMember(b, key: key, depth: 2), let j = JReader.parse(Data(b[r])) { found = langs(j) }
        if stray.count > 200 { stray.removeAll() }
        stray[key] = found
        return found
    }
    private func langs(_ x: JNode) -> (ja: String?, en: String?) {
        if let s = x.str { return (s, nil) }
        return (x["ja"]?.str, x["en"]?.str ?? x.vals.first?.str)
    }

    func style(_ name: String) -> JNode? {
        if let s = styles[name] { return s.node }
        let rel = app.stylesDir + "/" + name + ".json"
        let st = stamp(rel)
        var j: JNode?
        if st != nil, case .text(let d, _) = safeRead(root: top, rel: rel) { j = JReader.parse(d) }
        styles[name] = (j, st)
        return j
    }

    /// an image by its srcName, drawn once into a small bitmap (an SVG's own tree is not kept)
    func image(_ name: String) -> NSImage? {
        if let i = images[name] { return i.image }
        if images.count > 40 { images.removeAll() }
        var out: (image: NSImage?, rel: String?, stamp: FileStamp?) = (nil, nil, nil)
        var cands = ["svg", "png", "pdf", "jpg", "jpeg"].map { app.imagesDir + "/" + name + "." + $0 }
        if let a = app.iosAssets {
            let set = a + "/" + name + ".imageset"
            let files = (inside(set).flatMap { try? FileManager.default.contentsOfDirectory(atPath: $0) } ?? []).sorted()
            let pick = files.first { $0.hasSuffix(".pdf") || $0.hasSuffix(".svg") } ?? files.first { $0.hasSuffix("@2x.png") } ?? files.first { $0.hasSuffix(".png") || $0.hasSuffix(".jpg") }
            if let f = pick { cands.append(set + "/" + f) }
        }
        for rel in cands {
            let st = stamp(rel)
            guard st != nil, case .text(let d, _) = safeRead(root: top, rel: rel, limit: 4 << 20, allowBinary: true),
                  let src = NSImage(data: d), src.size.width > 0, src.size.height > 0 else { continue }
            let px: CGFloat = 192
            let k = min(1, px / max(src.size.width, src.size.height))
            let w = max(1, Int(src.size.width * k)), h = max(1, Int(src.size.height * k))
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                             isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { break }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            src.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
            NSGraphicsContext.restoreGraphicsState()
            let img = NSImage(size: NSSize(width: w, height: h))
            img.addRepresentation(rep)
            out = (img, rel, st)
            break
        }
        images[name] = out
        return out.image
    }
}

nonisolated(unsafe) var layoutResCache: [String: LayoutRes] = [:]
func layoutRes(top: String, app: JApp) -> LayoutRes {
    let k = top + "|" + app.dir
    if let r = layoutResCache[k] { return r }
    if layoutResCache.count > 4 { layoutResCache.removeAll() }
    let r = LayoutRes(top: top, app: app)
    layoutResCache[k] = r
    return r
}

/// the member names at `depth` (1 = the top object's) of JSON bytes
func jsonKeys(_ b: [UInt8], depth want: Int) -> [String] {
    var out: [String] = []
    var i = 0, depth = 0
    let n = b.count
    while i < n {
        let c = b[i]
        if c == 34 {
            var k = i + 1
            while k < n { if b[k] == 92 { k += 2; continue }; if b[k] == 34 { break }; k += 1 }
            let end = min(n, k + 1)
            var m = end
            while m < n, b[m] == 32 || b[m] == 10 || b[m] == 13 || b[m] == 9 { m += 1 }
            if depth == want, m < n, b[m] == 58, end - 1 > i + 1 { out.append(String(decoding: b[(i + 1)..<(end - 1)], as: UTF8.self)) }
            i = end; continue
        }
        if c == 123 || c == 91 { depth += 1 } else if c == 125 || c == 93 { depth -= 1 }
        i += 1
    }
    return out
}

/// the byte range of the value of `key` at `depth` (1 = the top object's members) in JSON bytes, without parsing the rest
func jsonMember(_ b: [UInt8], key: String, depth want: Int) -> Range<Int>? {
    let kb = Array(key.utf8)
    var i = 0, depth = 0
    let n = b.count
    func skipString(_ j: Int) -> Int {     // j at the opening quote; returns the index after the closing one
        var k = j + 1
        while k < n { if b[k] == 92 { k += 2; continue }; if b[k] == 34 { return k + 1 }; k += 1 }
        return n
    }
    func skipValue(_ j: Int) -> Int {       // returns the index after the value
        var k = j
        while k < n, b[k] == 32 || b[k] == 10 || b[k] == 13 || b[k] == 9 { k += 1 }
        guard k < n else { return n }
        if b[k] == 34 { return skipString(k) }
        if b[k] == 123 || b[k] == 91 {
            var d = 0
            while k < n {
                let c = b[k]
                if c == 34 { k = skipString(k); continue }
                if c == 123 || c == 91 { d += 1 } else if c == 125 || c == 93 { d -= 1; if d == 0 { return k + 1 } }
                k += 1
            }
            return n
        }
        while k < n, b[k] != 44, b[k] != 125, b[k] != 93 { k += 1 }
        return k
    }
    while i < n {
        let c = b[i]
        if c == 34 {
            let end = skipString(i)
            // a key: the string is followed by a colon
            var k = end
            while k < n, b[k] == 32 || b[k] == 10 || b[k] == 13 || b[k] == 9 { k += 1 }
            if k < n, b[k] == 58 {
                if depth == want, end - i - 2 == kb.count, Array(b[(i + 1)..<(end - 1)]) == kb {
                    var v = k + 1
                    while v < n, b[v] == 32 || b[v] == 10 || b[v] == 13 || b[v] == 9 { v += 1 }
                    return v..<skipValue(v)
                }
                if depth >= want { i = skipValue(k + 1); continue }
            }
            i = end; continue
        }
        if c == 123 || c == 91 { depth += 1 } else if c == 125 || c == 93 { depth -= 1 }
        i += 1
    }
    return nil
}

// MARK: - a node's attributes: its own over its style's

final class NodeAttrs {
    let n: LNode
    let styleName: String?
    let style: JNode?
    let over: JNode?          // the include that brought this layout in: its attributes come first
    init(_ n: LNode, _ res: LayoutRes?, over: JNode? = nil) {
        self.n = n
        self.over = over
        styleName = n.j?["style"]?.str
        style = styleName.flatMap { res?.style($0) }
    }
    subscript(_ k: String) -> JNode? {
        if let o = over, k != "include" && k != "data" && k != "type", let v = o[k] { return v }
        return n.j?[k] ?? style?[k]
    }
    func s(_ k: String) -> String? { self[k]?.str }
    func fromStyle(_ k: String) -> Bool { n.j?[k] == nil && style?[k] != nil }
    /// every attribute with where it comes from (the node's own first, in its order; then the style's)
    var all: [(String, JNode, Bool)] {
        var out: [(String, JNode, Bool)] = []
        var seen = Set<String>()
        for (k, v) in n.j?.members ?? [] where k != "child" && k != "children" && k != "data" { out.append((k, v, false)); seen.insert(k) }
        for (k, v) in style?.members ?? [] where !seen.contains(k) { out.append((k, v, true)) }
        return out
    }
}

func bindingName(_ v: String) -> String? {
    let t = v.trimmingCharacters(in: .whitespaces)
    guard t.hasPrefix("@{"), t.hasSuffix("}") else { return nil }
    var s = String(t.dropFirst(2).dropLast())
    if s.hasPrefix("!") { s.removeFirst() }
    return s.isEmpty ? nil : s
}

// MARK: - the sketch: a JsonUI layout laid out roughly (sizes, margins, paddings, stacks, gravity, weight)

final class PBox {
    let n: LNode
    let a: NodeAttrs
    weak var parent: PBox?
    var kids: [PBox] = []
    var f = CGRect.zero          // in the screen's coordinates once placed
    var forcedShown = false      // hidden at first (a visibility binding's default), shown because the selection is inside it
    var text: String?
    var placeholder = false      // the text is a binding's name or a hint, not the words shown
    var isName = false           // the text is a binding's name (no value yet): one line, shrunk to fit its box
    var group = ""               // the strings group of the layout file it comes from
    var file: String?            // set on the root of an included layout or a cell: that layout's path
    var listCells = false        // a collection whose kids are its cells, one of each kind
    var data: [String: String] = [:]   // the binding values its layout file sees (a cell its own, an include its mapping)
    var cellRole = 0             // in a collection: 0 a cell, 1 a section header, 2 a footer (those two span the width)
    var cellCols: Int?           // a section's own number of columns
    init(_ n: LNode, _ a: NodeAttrs) { self.n = n; self.a = a }
}

struct Insets { var t: CGFloat = 0, r: CGFloat = 0, b: CGFloat = 0, l: CGFloat = 0; var h: CGFloat { l + r }; var v: CGFloat { t + b } }

enum Dim { case fixed(CGFloat), match, wrap }

final class PreviewLayout {
    static let screenW: CGFloat = 390, screenH: CGFloat = 844
    let res: LayoutRes?
    let group: String
    var data: [String: String] = [:]          // the screen's own binding values
    private var cur: [String: String] = [:]   // the values of the box being measured or drawn (num reads them)
    var forced: Set<ObjectIdentifier> = []
    var boxes: [ObjectIdentifier: PBox] = [:]
    var root: PBox?
    var count = 0
    let forNode: ObjectIdentifier

    init(root r: LNode, rootJSON: JNode?, res: LayoutRes?, group: String, selected: LNode) {
        self.res = res; self.group = group
        forNode = ObjectIdentifier(selected)
        var x: LNode? = selected
        while let y = x { forced.insert(ObjectIdentifier(y)); x = y.parent }
        if let j = rootJSON { data = defaults(j) }
        cur = data
        let go = {
            self.root = self.build(r, parent: nil, group: group, depth: 0, chain: [], scope: self.data)
            if let b = self.root {
                self.measure(b, availW: Self.screenW, availH: Self.screenH)
                self.place(b, at: .zero)
            }
        }
        if let res { res.batch(go) } else { go() }
    }
    static let maxDepth = 4          // includes and cells inside includes and cells
    static let maxCells = 8          // kinds of cell drawn in one collection

    /// the binding defaults of one layout file's data blocks (the first one of a name wins)
    func defaults(_ j: JNode) -> [String: String] {
        var out: [String: String] = [:]
        func walk(_ j: JNode, _ d: Int) {
            guard d < 40 else { return }
            if j.k == .obj, let arr = j["data"]?.arr {
                for e in arr { if let n = e["name"]?.str, let v = e["defaultValue"]?.str, out[n] == nil { out[n] = v } }
            }
            for v in j.vals where v.k == .obj || v.k == .arr { walk(v, d + 1) }
        }
        walk(j, 0)
        return out
    }

    func isGone(_ a: NodeAttrs, _ scope: [String: String]) -> Bool {
        if a["hidden"]?.str == "true" { return true }
        guard let v = a.s("visibility") else { return false }
        if let b = bindingName(v) { let d = scope[b] ?? ""; return d == "gone" || d == "invisible" || d == "hidden" }
        return v == "gone"
    }

    /// `chain`: the layout files above this one (an include or a cell that leads back to one of them is not drawn again)
    /// `scope`: the binding values this layout file sees
    func build(_ n: LNode, parent: PBox?, group: String, depth: Int, chain: [String], over: JNode? = nil, forcedHere: Bool = false,
               scope: [String: String]) -> PBox? {
        count += 1
        if count > 4000 { return nil }
        let isForced = forcedHere || forced.contains(ObjectIdentifier(n))
        // an include: the layout it names stands in its place, the include's own attributes over that layout's root.
        // It sees the including layout's values, its own defaults where those have none, then the include's
        // shared_data and data maps (a "@{x}" there is the including layout's x)
        if n.type == "include", let ref = n.include, depth < Self.maxDepth, let (lroot, rel) = res?.layout(ref), !chain.contains(rel) {
            var s = scope
            if let j = lroot.j { for (k, v) in defaults(j) where s[k] == nil { s[k] = v } }
            for key in ["shared_data", "data"] {
                guard let m = n.j?[key], m.k == .obj else { continue }
                for (k, v) in m.members {
                    guard let str = v.str else { continue }
                    if let bn = bindingName(str) { s[k] = scope[bn] } else { s[k] = str }
                }
            }
            guard let ib = build(lroot, parent: parent, group: Self.base(rel), depth: depth + 1, chain: chain + [rel], over: n.j, forcedHere: isForced, scope: s) else { return nil }
            ib.file = rel
            boxes[ObjectIdentifier(n)] = ib
            return ib
        }
        let a = NodeAttrs(n, res, over: over)
        let b = PBox(n, a)
        b.parent = parent
        b.group = group
        b.data = scope
        if isGone(a, scope) {
            guard isForced else { return nil }
            b.forcedShown = true
        }
        (b.text, b.placeholder, b.isName) = shownText(b)
        boxes[ObjectIdentifier(n)] = b
        for k in n.kids { if let kb = build(k, parent: b, group: group, depth: depth, chain: chain, scope: scope) { b.kids.append(kb) } }
        // a collection: one of each kind of cell, in the sections' order; a cell sees only its own values (its item's)
        if isList(n.type), b.kids.isEmpty, depth < Self.maxDepth {
            for c in cellRefs(n).prefix(Self.maxCells) {
                guard let (croot, rel) = res?.layout(c.ref), !chain.contains(rel) else { continue }
                if let cb = build(croot, parent: b, group: Self.base(rel), depth: depth + 1, chain: chain + [rel], scope: croot.j.map { defaults($0) } ?? [:]) {
                    cb.file = rel; cb.cellRole = c.role; cb.cellCols = c.cols
                    b.kids.append(cb)
                }
            }
            b.listCells = !b.kids.isEmpty
        }
        return b
    }
    static func base(_ rel: String) -> String { ((rel as NSString).lastPathComponent as NSString).deletingPathExtension }
    func isList(_ t: String) -> Bool { t == "Collection" || t == "Table" || t == "List" }
    /// the cell layouts of a collection: its sections' header, cell and footer in order, then cellClasses; each once.
    /// role: 0 a cell, 1 a header, 2 a footer; cols: a section's own columns
    func cellRefs(_ n: LNode) -> [(ref: String, role: Int, cols: Int?)] {
        var out: [(ref: String, role: Int, cols: Int?)] = []
        func add(_ s: String?, _ role: Int, _ cols: Int?) { if let s, !out.contains(where: { $0.ref == s }) { out.append((s, role, cols)) } }
        for sec in n.j?["sections"]?.arr ?? [] {
            let cols = num(sec["columns"]).map { Int(max(1, min(64, $0.rounded(.down)))) }
            for (i, k) in ["header", "cell", "footer"].enumerated() { add(sec[k]?.str ?? sec[k]?["layout"]?.str, i == 0 ? 1 : (i == 1 ? 0 : 2), i == 1 ? cols : nil) }
        }
        for c in n.j?["cellClasses"]?.arr ?? [] { add(c.str ?? c["className"]?.str ?? c["layout"]?.str, 0, nil) }
        add(n.j?["header"]?.str, 1, nil); add(n.j?["cell"]?.str, 0, nil); add(n.j?["footer"]?.str, 2, nil)
        return out
    }

    func words(_ v: String, group: String, data: [String: String]) -> (String, Bool)? {
        if v.isEmpty { return nil }
        if let name = bindingName(v) {
            if let d = data[name], !d.isEmpty { return (d, false) }
            return (name, true)          // the binding's name, drawn faint as a placeholder
        }
        if v.range(of: "^[a-z0-9_.]+$", options: .regularExpression) != nil, let t = res?.text(v, group: group), let s = t.ja ?? t.en { return (s, false) }
        return (v, false)
    }
    /// (the words, drawn faint, a binding's name)
    func shownText(_ b: PBox) -> (String?, Bool, Bool) {
        let a = b.a, g = b.group, d = b.data
        let own = a.s("text").flatMap { words($0, group: g, data: d) }
        if let w = own, !w.1 { return (w.0, false, false) }
        // an empty field shows its hint
        if isField(b.n.type) { for k in ["hint", "placeholder"] { if let t = a.s(k), let w = words(t, group: g, data: d) { return (w.0, true, w.1) } } }
        if let w = own { return (w.0, w.1, w.1) }
        if b.n.type == "Button", let t = a.s("title"), let w = words(t, group: g, data: d) { return (w.0, w.1, w.1) }
        return (nil, false, false)
    }

    // attributes as numbers and sizes
    func num(_ x: JNode?) -> CGFloat? {
        guard let x else { return nil }
        var v: Double?
        if x.k == .num { v = Double(x.s) ?? 0 }
        else if x.k == .str, let b = bindingName(x.s) { v = cur[b].flatMap { Double($0) } }
        else if x.k == .str { v = Double(x.s) }
        guard let v, v.isFinite else { return nil }
        return CGFloat(v)
    }
    func dim(_ x: JNode?) -> Dim {
        guard let x else { return .wrap }
        if let v = num(x) { return .fixed(v) }
        switch x.str ?? "" {
        case "matchParent", "match_parent", "fill", "fillParent": return .match
        default: return .wrap
        }
    }
    func edges(_ a: NodeAttrs, base: [String], t: [String], r: [String], b: [String], l: [String]) -> Insets {
        for k in base {
            guard let v = a[k] else { continue }
            let vals = v.k == .arr ? v.vals.map { num($0) ?? 0 } : [num(v) ?? 0]
            switch vals.count {
            case 1: return Insets(t: vals[0], r: vals[0], b: vals[0], l: vals[0])
            case 2: return Insets(t: vals[0], r: vals[1], b: vals[0], l: vals[1])
            case 4: return Insets(t: vals[0], r: vals[1], b: vals[2], l: vals[3])
            default: break
            }
        }
        func one(_ ks: [String]) -> CGFloat { for k in ks { if let v = num(a[k]) { return v } }; return 0 }
        return Insets(t: one(t), r: one(r), b: one(b), l: one(l))
    }
    func margins(_ a: NodeAttrs) -> Insets {
        edges(a, base: ["margins", "margin"], t: ["topMargin", "marginTop"], r: ["rightMargin", "marginRight", "endMargin", "marginEnd"],
              b: ["bottomMargin", "marginBottom"], l: ["leftMargin", "marginLeft", "startMargin", "marginStart"])
    }
    func paddings(_ a: NodeAttrs) -> Insets {
        edges(a, base: ["paddings", "padding"], t: ["paddingTop", "topPadding"], r: ["paddingRight", "rightPadding", "paddingEnd"],
              b: ["paddingBottom", "bottomPadding"], l: ["paddingLeft", "leftPadding", "paddingStart"])
    }
    func font(_ a: NodeAttrs, type: String) -> NSFont {
        let size = num(a["fontSize"]) ?? (type == "Button" ? 16 : 14)
        let f = (a.s("font") ?? "").lowercased()
        let w: NSFont.Weight = f.contains("semibold") ? .semibold : (f.contains("bold") ? .bold : (f.contains("medium") ? .medium : (f.contains("light") ? .light : .regular)))
        return NSFont.systemFont(ofSize: max(4, min(96, size)), weight: w)
    }

    func isScroll(_ t: String) -> Bool { t == "ScrollView" || t == "Scroll" }
    func isField(_ t: String) -> Bool { ["TextField", "SecureTextField", "TextView", "SearchField", "TextArea"].contains(t) }
    func isText(_ t: String) -> Bool { ["Label", "Text", "IconLabel", "Button"].contains(t) || isField(t) }
    /// a scroll view with no orientation still stacks its children: vertically, or horizontally when it scrolls sideways
    /// (as the SwiftUI and React converters write it)
    func orientation(_ a: NodeAttrs, _ type: String) -> String? {
        if let o = a.s("orientation"), o == "vertical" || o == "horizontal" { return o }
        if isScroll(type) { return a.s("horizontalScroll") == "true" ? "horizontal" : "vertical" }
        return nil
    }

    /// gravity / align flags as (horizontal, vertical): -1 start, 0 centre, 1 end, nil not said
    func gravity(_ a: NodeAttrs) -> (CGFloat?, CGFloat?) {
        var toks: [String] = []
        if let g = a["gravity"] { toks = g.k == .arr ? g.vals.compactMap { $0.str } : (g.str ?? "").components(separatedBy: CharacterSet(charactersIn: "|, ")) }
        var h: CGFloat?, v: CGFloat?
        for t in toks {
            switch t {
            case "center": h = 0; v = 0
            case "centerHorizontal": h = 0
            case "centerVertical": v = 0
            case "left", "start", "leading": h = -1
            case "right", "end", "trailing": h = 1
            case "top": v = -1
            case "bottom": v = 1
            default: break
            }
        }
        return (h, v)
    }
    func selfAlign(_ a: NodeAttrs) -> (CGFloat?, CGFloat?) {
        func on(_ k: String) -> Bool { a[k]?.str == "true" }
        var h: CGFloat?, v: CGFloat?
        if on("centerInParent") { h = 0; v = 0 }
        if on("centerHorizontal") { h = 0 }
        if on("centerVertical") { v = 0 }
        if on("alignLeft") { h = -1 }
        if on("alignRight") { h = 1 }
        if on("alignTop") { v = -1 }
        if on("alignBottom") { v = 1 }
        return (h, v)
    }

    /// the leaf's own content size (inside its paddings)
    func intrinsic(_ b: PBox, maxW: CGFloat) -> CGSize {
        let t = b.n.type
        if isText(t) {
            let s = b.text ?? (isField(t) ? "" : "Aa")
            let f = font(b.a, type: t)
            let lines = num(b.a["lines"]) ?? 0
            let txt = NSAttributedString(string: s.isEmpty ? " " : s, attributes: [.font: f])
            var sz: CGSize
            if lines == 1 || b.isName { let w = txt.size(); sz = CGSize(width: min(ceil(w.width) + 1, maxW), height: ceil(f.ascender - f.descender + f.leading)) }
            else {
                sz = textSize(txt, maxW)
                if lines > 1 { sz.height = min(sz.height, ceil(f.ascender - f.descender + f.leading) * lines) }
            }
            if t == "Button" { sz.width += 24; sz.height = max(sz.height + 16, 36) }
            if isField(t) { sz.width = maxW; sz.height = max(sz.height + 16, t == "TextView" || t == "TextArea" ? 88 : 40) }
            if t == "IconLabel" { sz.width += 24 }
            return sz
        }
        switch t {
        case "Image", "NetworkImage", "CircleImage", "Icon":
            if let src = b.a.s("srcName"), let img = res?.image(src) { let k = min(1, 120 / max(img.size.width, img.size.height)); return CGSize(width: img.size.width * k, height: img.size.height * k) }
            return CGSize(width: 40, height: 40)
        case "Switch", "Toggle": return CGSize(width: 51, height: 31)
        case "CheckBox", "Check", "Radio": return CGSize(width: 22, height: 22)
        case "Slider": return CGSize(width: maxW, height: 28)
        case "Progress", "ProgressBar": return CGSize(width: maxW, height: 4)
        case "Indicator", "ActivityIndicator": return CGSize(width: 24, height: 24)
        case "Collection", "Table", "List", "TabView", "Tab": return CGSize(width: maxW, height: 156)
        case "Web", "WebView", "Map", "MapView", "Video", "Camera": return CGSize(width: maxW, height: 160)
        case "Segment", "SegmentedControl": return CGSize(width: maxW, height: 32)
        case "SelectBox", "DatePicker", "Picker": return CGSize(width: maxW, height: 40)
        case "include": return CGSize(width: maxW, height: 44)
        case "View", "SafeAreaView", "ScrollView", "Scroll", "GradientView", "Blur", "BlurView", "Spacer": return .zero
        default: return CGSize(width: maxW, height: 44)
        }
    }

    /// size (paddings in, margins out) of a box and the offsets of its children, from what it may take
    func measure(_ b: PBox, availW: CGFloat, availH: CGFloat?, forceW: CGFloat? = nil, forceH: CGFloat? = nil) {
        let saved = cur; cur = b.data; defer { cur = saved }
        let a = b.a, m = margins(a), p = paddings(a)
        var W: CGFloat?
        switch dim(a["width"]) { case .fixed(let v): W = v; case .match: W = max(0, availW - m.h); case .wrap: W = nil }
        if let fw = forceW { W = fw }
        var H: CGFloat?
        switch dim(a["height"]) { case .fixed(let v): H = v; case .match: H = availH.map { max(0, $0 - m.v) }; case .wrap: H = nil }
        if isScroll(b.n.type), dim(a["height"]).isFixed == false { H = nil }          // a scroll view's content is spread out whole
        if let fh = forceH { H = fh }
        if let mx = num(a["maxWidth"]) { W = W.map { min($0, mx) } }
        let maxW = max(0, (W ?? min(num(a["maxWidth"]) ?? .greatestFiniteMagnitude, availW - m.h)) - p.h)
        let innerH: CGFloat? = H.map { max(0, $0 - p.v) }
        var content = CGSize.zero
        let (gh, gv) = gravity(a)
        if b.kids.isEmpty {
            content = intrinsic(b, maxW: maxW)
        } else if b.listCells {
            content = layoutCells(b, maxW: maxW, innerH: innerH, p: p)
        } else {
            switch orientation(a, b.n.type) {
            case "vertical", "horizontal":
                let vert = orientation(a, b.n.type) == "vertical"
                var used: CGFloat = 0, cross: CGFloat = 0
                var weighted: [(PBox, CGFloat)] = []
                for k in b.kids {
                    let km = margins(k.a)
                    let w = num(k.a["weight"]) ?? 0
                    let mainDim = dim(k.a[vert ? "height" : "width"])
                    let mainKnown = vert ? innerH != nil : W != nil
                    if w > 0, mainKnown, !mainDim.isFixed { weighted.append((k, w)); continue }
                    if vert { measure(k, availW: maxW, availH: innerH) } else { measure(k, availW: max(0, maxW - used), availH: innerH) }
                    used += (vert ? k.f.height + km.v : k.f.width + km.h)
                    cross = max(cross, vert ? k.f.width + km.h : k.f.height + km.v)
                }
                if !weighted.isEmpty {
                    let total = weighted.reduce(0) { $0 + $1.1 }
                    let rest = max(0, (vert ? innerH ?? 0 : maxW) - used)
                    for (k, w) in weighted {
                        let km = margins(k.a)
                        let share = max(0, rest * w / total - (vert ? km.v : km.h))
                        if vert { measure(k, availW: maxW, availH: innerH, forceH: share) } else { measure(k, availW: maxW, availH: innerH, forceW: share) }
                        used += vert ? k.f.height + km.v : k.f.width + km.h
                        cross = max(cross, vert ? k.f.width + km.h : k.f.height + km.v)
                    }
                }
                content = vert ? CGSize(width: cross, height: used) : CGSize(width: used, height: cross)
                let boxW = W.map { $0 - p.h } ?? content.width
                let boxH = innerH ?? content.height
                // place along the main axis (gravity moves the whole run), across by the child's own alignment or gravity
                var pos: CGFloat = vert ? (gv.map { (boxH - used) * ($0 + 1) / 2 } ?? 0) : (gh.map { (boxW - used) * ($0 + 1) / 2 } ?? 0)
                pos = max(0, pos)
                for k in b.kids {
                    let km = margins(k.a)
                    let (sh, sv) = selfAlign(k.a)
                    if vert {
                        let al = sh ?? gh ?? -1
                        let x = km.l + (boxW - k.f.width - km.h) * (al + 1) / 2
                        k.f.origin = CGPoint(x: p.l + max(km.l, x), y: p.t + pos + km.t)
                        pos += k.f.height + km.v
                    } else {
                        let al = sv ?? gv ?? -1
                        let y = km.t + (boxH - k.f.height - km.v) * (al + 1) / 2
                        k.f.origin = CGPoint(x: p.l + pos + km.l, y: p.t + max(km.t, y))
                        pos += k.f.width + km.h
                    }
                }
            default:
                // no orientation: the children overlap, each placed by its own alignment or the parent's gravity
                for k in b.kids {
                    let km = margins(k.a)
                    measure(k, availW: maxW, availH: innerH)
                    content.width = max(content.width, k.f.width + km.h)
                    content.height = max(content.height, k.f.height + km.v)
                }
                let boxW = W.map { $0 - p.h } ?? content.width
                let boxH = innerH ?? content.height
                for k in b.kids {
                    let km = margins(k.a)
                    let (sh, sv) = selfAlign(k.a)
                    let ah = sh ?? gh ?? -1, av = sv ?? gv ?? -1
                    let x = km.l + (boxW - k.f.width - km.h) * (ah + 1) / 2
                    let y = km.t + (boxH - k.f.height - km.v) * (av + 1) / 2
                    k.f.origin = CGPoint(x: p.l + x, y: p.t + y)
                }
            }
        }
        var fw = W ?? min(content.width + p.h, max(0, availW - m.h))
        var fh = H ?? content.height + p.v
        if let mn = num(a["minWidth"]) { fw = max(fw, mn) }
        if let mn = num(a["minHeight"]) { fh = max(fh, mn) }
        if let mx = num(a["maxHeight"]) { fh = min(fh, mx) }
        b.f.size = CGSize(width: max(0, fw), height: max(0, fh))
    }

    /// a collection's cells: in rows of `columns` (1 = a list), or side by side for a horizontal one; returns the content size
    func layoutCells(_ b: PBox, maxW: CGFloat, innerH: CGFloat?, p: Insets) -> CGSize {
        let a = b.a
        let dir = (a.s("layout") ?? a.s("scrollDirection") ?? a.s("orientation") ?? "").lowercased()
        let horizontal = dir == "horizontal"
        let cols = Int(max(1, min(64, (num(a["columns"]) ?? 1).rounded(.down))))
        // lineSpacing: between rows (along the scroll); columnSpacing: between columns; itemSpacing: either, when not said
        let item = num(a["itemSpacing"])
        let gapMain = num(a["lineSpacing"]) ?? item ?? 0
        let gapCross = num(a["columnSpacing"]) ?? item ?? 0
        if horizontal {
            var x: CGFloat = 0, h: CGFloat = 0
            for k in b.kids {
                let km = margins(k.a)
                measure(k, availW: maxW, availH: innerH)
                k.f.origin = CGPoint(x: p.l + x + km.l, y: p.t + km.t)
                x += k.f.width + km.h + gapMain
                h = max(h, k.f.height + km.v)
            }
            return CGSize(width: min(maxW, max(0, x - gapMain)), height: h)
        }
        var y: CGFloat = 0, rowH: CGFloat = 0, col = 0, rowCols = cols
        func closeRow() { if col > 0 { y += rowH + gapMain; col = 0; rowH = 0 } }
        for k in b.kids {
            let km = margins(k.a)
            if k.cellRole != 0 {
                // a section's header or footer: across the whole width, on its own row
                closeRow()
                measure(k, availW: maxW, availH: nil)
                k.f.origin = CGPoint(x: p.l + km.l, y: p.t + y + km.t)
                y += k.f.height + km.v + gapMain
                continue
            }
            let kc = k.cellCols ?? cols
            if kc != rowCols { closeRow(); rowCols = kc }
            let cw = kc > 1 ? max(10, (maxW - gapCross * CGFloat(kc - 1)) / CGFloat(kc)) : maxW
            measure(k, availW: cw, availH: nil)
            k.f.origin = CGPoint(x: p.l + CGFloat(col) * (cw + gapCross) + km.l, y: p.t + y + km.t)
            rowH = max(rowH, k.f.height + km.v)
            col += 1
            if col == kc { col = 0; y += rowH + gapMain; rowH = 0 }
        }
        closeRow()
        return CGSize(width: maxW, height: max(0, y - gapMain))
    }

    func place(_ b: PBox, at o: CGPoint) {
        b.f.origin = CGPoint(x: o.x + b.f.origin.x, y: o.y + b.f.origin.y)
        for k in b.kids { place(k, at: b.f.origin) }
    }

    /// the colour behind a box: the nearest background above it (the screen's white when none)
    func backdrop(_ b: PBox) -> NSColor {
        var x = b.parent
        while let y = x {
            if let v = y.a.s("background"), let c = res?.color(v), c.0.alphaComponent > 0.5 { return c.0 }
            x = y.parent
        }
        return .white
    }

    // MARK: drawing, in the layout's own points (the caller scales the context)

    func draw(_ b: PBox, _ ctx: CGContext, alpha: CGFloat = 1, clip: CGRect? = nil) {
        if let c = clip, !b.f.intersects(c) && b.kids.isEmpty { return }
        let saved = cur; cur = b.data; defer { cur = saved }
        let a = b.a
        var al = alpha
        if let o = num(a["alpha"]) ?? num(a["opacity"]) { al *= max(0, min(1, o)) }
        if b.forcedShown { al *= 0.55 }
        ctx.setAlpha(al)
        let r = b.f
        let radius = min(num(a["cornerRadius"]) ?? 0, min(r.width, r.height) / 2)
        let path = NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)
        if let v = a.s("background"), let c = res?.color(v) { c.0.setFill(); path.fill() }
        let t = b.n.type
        switch t {
        case "Image", "NetworkImage", "CircleImage", "Icon":
            let ir = t == "CircleImage" ? r : r
            if let src = a.s("srcName"), let img = res?.image(src) {
                NSGraphicsContext.saveGraphicsState()
                let cp = t == "CircleImage" ? NSBezierPath(ovalIn: ir) : NSBezierPath(roundedRect: ir, xRadius: radius, yRadius: radius)
                cp.addClip()
                let fill = (a.s("contentMode") ?? "").lowercased().contains("fill")
                let k = fill ? max(ir.width / img.size.width, ir.height / img.size.height) : min(ir.width / img.size.width, ir.height / img.size.height)
                let w = img.size.width * k, h = img.size.height * k
                img.draw(in: NSRect(x: ir.midX - w / 2, y: ir.midY - h / 2, width: w, height: h), from: .zero, operation: .sourceOver, fraction: al, respectFlipped: true, hints: nil)
                NSGraphicsContext.restoreGraphicsState()
            } else {
                NSColor(white: 0.5, alpha: 0.28).setFill()
                (t == "CircleImage" ? NSBezierPath(ovalIn: ir) : NSBezierPath(roundedRect: ir, xRadius: radius, yRadius: radius)).fill()
                if ir.width > 24 && ir.height > 20 {
                    // a mountain and a sun: "an image goes here"
                    let s = min(ir.width, ir.height) * 0.36
                    let m = NSBezierPath()
                    m.move(to: NSPoint(x: ir.midX - s, y: ir.midY + s * 0.6)); m.line(to: NSPoint(x: ir.midX - s * 0.25, y: ir.midY - s * 0.3))
                    m.line(to: NSPoint(x: ir.midX + s * 0.2, y: ir.midY + s * 0.2)); m.line(to: NSPoint(x: ir.midX + s * 0.5, y: ir.midY - s * 0.05))
                    m.line(to: NSPoint(x: ir.midX + s, y: ir.midY + s * 0.6)); m.close()
                    NSColor(white: 0.5, alpha: 0.5).setFill(); m.fill()
                    NSBezierPath(ovalIn: NSRect(x: ir.midX + s * 0.35, y: ir.midY - s * 0.75, width: s * 0.4, height: s * 0.4)).fill()
                }
            }
        case "Switch", "Toggle":
            let pr = NSRect(x: r.minX, y: r.midY - 15.5, width: 51, height: 31)
            (a.s("tintColor").flatMap { res?.color($0)?.0 } ?? NSColor(srgbRed: 0.2, green: 0.78, blue: 0.35, alpha: 1)).setFill()
            NSBezierPath(roundedRect: pr, xRadius: 15.5, yRadius: 15.5).fill()
            NSColor.white.setFill(); NSBezierPath(ovalIn: NSRect(x: pr.maxX - 29, y: pr.minY + 2, width: 27, height: 27)).fill()
        case "Collection", "Table", "List":
            // no cell layout found: three rows named after the cells
            let cells = b.n.cells
            var y = r.minY + 6
            var i = 0
            while !b.listCells && y + 44 <= r.maxY - 2 && i < 3 {
                let cr = NSRect(x: r.minX + 6, y: y, width: r.width - 12, height: 44)
                NSColor(white: 0.5, alpha: 0.16).setFill(); NSBezierPath(roundedRect: cr, xRadius: 6, yRadius: 6).fill()
                let name = cells.isEmpty ? "cell" : cells[i % cells.count]
                NSAttributedString(string: name, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor(white: 0.5, alpha: 0.9)]).draw(at: NSPoint(x: cr.minX + 8, y: cr.minY + 14))
                y += 50; i += 1
            }
        case "Progress", "ProgressBar", "Slider":
            NSColor(white: 0.5, alpha: 0.3).setFill(); NSBezierPath(roundedRect: NSRect(x: r.minX, y: r.midY - 2, width: r.width, height: 4), xRadius: 2, yRadius: 2).fill()
            (a.s("tintColor").flatMap { res?.color($0)?.0 } ?? NSColor.systemBlue).setFill()
            NSBezierPath(roundedRect: NSRect(x: r.minX, y: r.midY - 2, width: r.width * 0.4, height: 4), xRadius: 2, yRadius: 2).fill()
        case "View", "SafeAreaView", "ScrollView", "Scroll", "GradientView", "Blur", "BlurView", "Spacer", "Label", "Text", "IconLabel", "Button",
             "TextField", "SecureTextField", "TextView", "SearchField", "TextArea", "Indicator", "ActivityIndicator", "CheckBox", "Check", "Radio",
             "Web", "WebView", "Map", "MapView", "Video", "Camera", "Segment", "SegmentedControl", "SelectBox", "DatePicker", "Picker", "TabView", "Tab":
            break
        default:
            // include, or a component of the app's own (its look is in its own code): a dashed box with its name
            NSColor(white: 0.55, alpha: 0.7).setStroke()
            let d = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4); d.setLineDash([4, 3], count: 2, phase: 0); d.stroke()
            let name = t == "include" ? "include " + (b.n.include ?? "") : t
            NSAttributedString(string: name, attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor(white: 0.55, alpha: 1)]).draw(at: NSPoint(x: r.minX + 8, y: r.midY - 8))
        }
        if let s = b.text, isText(t) {
            let p = paddings(a)
            let f = font(a, type: t)
            var col = a.s("fontColor").flatMap { res?.color($0)?.0 } ?? (t == "Button" ? NSColor.systemBlue : NSColor.black)
            if b.placeholder { col = a.s("hintColor").flatMap { res?.color($0)?.0 } ?? col.withAlphaComponent(0.5) }
            let ps = NSMutableParagraphStyle()
            let ta = (a.s("textAlign") ?? "").lowercased()
            ps.alignment = t == "Button" ? .center : (ta == "center" ? .center : (ta == "right" || ta == "end" ? .right : .left))
            let lines = num(a["lines"]) ?? 0
            ps.lineBreakMode = lines == 1 || b.isName ? .byTruncatingTail : .byWordWrapping
            if let ls = num(a["lineSpacing"]) { ps.lineSpacing = ls }
            var df = f
            if b.isName {
                let room = max(4, r.width - p.h - (isField(t) ? 24 : 0))
                let natural = (s as NSString).size(withAttributes: [.font: f]).width
                if natural > room { df = NSFont(descriptor: f.fontDescriptor, size: max(7, f.pointSize * room / natural)) ?? f }
            }
            var at: [NSAttributedString.Key: Any] = [.font: df, .foregroundColor: col, .paragraphStyle: ps]
            if a["underline"]?.str == "true" { at[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            let str = NSAttributedString(string: s, attributes: at)
            let inner = NSRect(x: r.minX + p.l + (isField(t) ? 12 : 0), y: r.minY + p.t, width: max(4, r.width - p.h - (isField(t) ? 24 : 0)), height: max(4, r.height - p.v))
            let ts = textSize(str, inner.width)
            let y = isField(t) && (t == "TextView" || t == "TextArea") ? inner.minY + 8 : inner.minY + max(0, (inner.height - ts.height) / 2)
            str.draw(with: NSRect(x: inner.minX, y: y, width: inner.width, height: min(ts.height, inner.height) + 1), options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine])
        }
        if let bc = a.s("borderColor"), let c = res?.color(bc) {
            let w = num(a["borderWidth"]) ?? 1
            c.0.setStroke()
            let bp = NSBezierPath(roundedRect: r.insetBy(dx: w / 2, dy: w / 2), xRadius: max(0, radius - w / 2), yRadius: max(0, radius - w / 2))
            bp.lineWidth = w; bp.stroke()
        } else if isField(t) && a.s("background") == nil {
            NSColor(white: 0.5, alpha: 0.5).setStroke()
            let bp = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: max(4, radius), yRadius: max(4, radius)); bp.stroke()
        }
        if a["clipToBounds"]?.str == "true" || b.listCells || (radius > 0 && !b.kids.isEmpty) {
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            for k in b.kids { draw(k, ctx, alpha: al, clip: clip) }
            NSGraphicsContext.restoreGraphicsState()
        } else {
            for k in b.kids { draw(k, ctx, alpha: al, clip: clip) }
        }
        ctx.setAlpha(alpha)
    }
}

extension Dim { var isFixed: Bool { if case .fixed = self { return true }; return false } }

// MARK: - words for attributes

/// (group, Japanese name) of the attributes the panel explains; the rest go to "そのほか"
let attrNames: [String: (Int, String)] = [
    "width": (0, "幅"), "height": (0, "高さ"), "weight": (0, "残りを分ける割合"), "minWidth": (0, "最小の幅"), "maxWidth": (0, "最大の幅"),
    "minHeight": (0, "最小の高さ"), "maxHeight": (0, "最大の高さ"), "aspectRatio": (0, "縦横の比"),
    "background": (1, "背景"), "fontColor": (1, "文字の色"), "borderColor": (1, "枠の色"), "tintColor": (1, "色合い"), "hintColor": (1, "ヒントの色"),
    "highlightBackground": (1, "押した時の背景"), "disabledBackground": (1, "無効の時の背景"), "disabledFontColor": (1, "無効の時の文字の色"),
    "highlightColor": (1, "押した時の色"), "selectedColor": (1, "選んだ時の色"), "color": (1, "色"), "trackColor": (1, "線の色"), "fillColor": (1, "塗りの色"),
    "markerColor": (1, "印の色"), "shadowColor": (1, "影の色"), "caretColor": (1, "カーソルの色"),
    "text": (2, "文言"), "hint": (2, "ヒント"), "placeholder": (2, "ヒント"), "title": (2, "文言"), "fontSize": (2, "文字の大きさ"), "font": (2, "書体"),
    "textAlign": (2, "文字の揃え"), "lines": (2, "行数"), "lineSpacing": (2, "行間"), "lineBreakMode": (2, "あふれた時"), "underline": (2, "下線"),
    "strikethrough": (2, "取り消し線"), "minimumScaleFactor": (2, "縮める下限"), "maxFontScale": (2, "文字の拡大の上限"), "partialAttributes": (2, "一部の文字の飾り"),
    "edgeInset": (2, "文字の内側の余白"),
    "cornerRadius": (3, "角の丸み"), "borderWidth": (3, "枠の太さ"), "alpha": (3, "不透明度"), "opacity": (3, "不透明度"), "clipToBounds": (3, "はみ出しを切る"),
    "shadow": (3, "影"), "srcName": (3, "画像"), "src": (3, "画像"), "url": (3, "画像の URL"), "contentMode": (3, "画像の収め方"), "defaultImage": (3, "読み込み中の画像"),
    "orientation": (4, "並べ方"), "gravity": (4, "中の寄せ方"), "centerHorizontal": (4, "横の中央に置く"), "centerVertical": (4, "縦の中央に置く"),
    "centerInParent": (4, "親の中央に置く"), "alignTop": (4, "上に寄せる"), "alignBottom": (4, "下に寄せる"), "alignLeft": (4, "左に寄せる"), "alignRight": (4, "右に寄せる"),
    "visibility": (5, "表示"), "hidden": (5, "隠す"), "enabled": (5, "押せるか"), "onClick": (5, "押した時"), "onLongPress": (5, "長押しの時"),
    "onTextChange": (5, "入力が変わった時"), "onValueChange": (5, "値が変わった時"), "onAppear": (5, "出た時"), "onDisappear": (5, "消えた時"), "events": (5, "イベント"),
    "accessibilityLabel": (5, "読み上げの名前"),
]
let marginKeys: Set<String> = ["margins", "margin", "topMargin", "marginTop", "rightMargin", "marginRight", "endMargin", "marginEnd", "bottomMargin", "marginBottom",
                               "leftMargin", "marginLeft", "startMargin", "marginStart", "paddings", "padding", "paddingTop", "topPadding", "paddingRight", "rightPadding",
                               "paddingEnd", "paddingBottom", "bottomPadding", "paddingLeft", "leftPadding", "paddingStart"]
let groupTitles = ["大きさ", "色", "文字", "形・画像", "並べ方", "表示・動き", "そのほか"]

func dimWords(_ v: JNode?) -> String {
    guard let v else { return "中身に合わせる（書いていない）" }
    switch v.str ?? "" {
    case "matchParent", "match_parent": return "親いっぱい"
    case "wrapContent", "wrap_content": return "中身に合わせる"
    default: return v.k == .num ? "\(v.s) pt" : (v.str ?? "")
    }
}

// MARK: - the panel

final class SpecAttrPanel: NSView {
    weak var host: SpecHost?
    private enum Op {
        case text(NSAttributedString, CGRect)
        case fill(CGRect, NSColor, CGFloat)
        case stroke(CGRect, NSColor, CGFloat, Bool)
        case swatch(CGRect, NSColor)
        case zoom(CGRect, CGRect, CGFloat, NSColor)      // where on the panel, the part of the screen shown (a box's frame), scale, backdrop
        case thumb(CGRect, PBox, CGFloat, CGFloat, PBox) // where, the screen's root, scale, top of the window (screen y), the selection
        case dots(CGRect, CGFloat?, CGFloat?)            // gravity as a 3 × 3 grid: (horizontal, vertical) -1 / 0 / 1, nil = either
    }
    private var ops: [Op] = []
    private var builtFor: (ObjectIdentifier, CGFloat)?
    private var contentH: CGFloat = 0
    var offset: CGFloat = 0
    override var isFlipped: Bool { true }

    func invalidate() { builtFor = nil; needsDisplay = true }
    /// the panel's texts for the selection, built now (C25: which project's strings it read)
    func builtTexts() -> [String] {
        guard let host, let v = host.v, let s = v.sel, let node = v.items[s].node else { return [] }
        build(v, node)
        builtFor = (ObjectIdentifier(node), bounds.width)
        return ops.compactMap { if case .text(let a, _) = $0 { return a.string } else { return nil } }
    }

    override func scrollWheel(with e: NSEvent) {
        let dy = e.hasPreciseScrollingDeltas ? e.scrollingDeltaY : e.scrollingDeltaY * 16
        let n = min(max(0, contentH - bounds.height), max(0, offset - dy))
        if abs(n - offset) > 0.25 { offset = n; needsDisplay = true }
    }
    override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(host?.canvas) }

    override init(frame: NSRect) { super.init(frame: frame); clipsToBounds = true }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirty0: NSRect) {
        // since macOS 14 a view is not clipped to its bounds and the dirty rect can reach past them: paint only our own
        let dirty = dirty0.intersection(bounds)
        Pal.chrome.setFill(); dirty.fill()
        Pal.chromeLine.setFill(); NSRect(x: 0, y: 0, width: 0.5, height: bounds.height).fill()
        guard let host, let v = host.v, let s = v.sel, let node = v.items[s].node else { return }
        if builtFor == nil || builtFor!.0 != ObjectIdentifier(node) || abs(builtFor!.1 - bounds.width) > 0.5 {
            if builtFor?.0 != ObjectIdentifier(node) { offset = 0 }
            build(v, node)
            builtFor = (ObjectIdentifier(node), bounds.width)
        }
        offset = min(offset, max(0, contentH - bounds.height))
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.saveGState()
        ctx.translateBy(x: 0, y: -offset)
        let vis = dirty.offsetBy(dx: 0, dy: offset)
        for op in ops {
            switch op {
            case .text(let a, let r):
                if r.intersects(vis) { a.draw(with: r, options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine]) }
            case .fill(let r, let c, let rad):
                if r.intersects(vis) { c.setFill(); NSBezierPath(roundedRect: r, xRadius: rad, yRadius: rad).fill() }
            case .stroke(let r, let c, let rad, let dashed):
                if r.intersects(vis) {
                    c.setStroke(); let b = NSBezierPath(roundedRect: r, xRadius: rad, yRadius: rad); b.lineWidth = 1
                    if dashed { b.setLineDash([3, 2.5], count: 2, phase: 0) }
                    b.stroke()
                }
            case .dots(let r, let h, let vv):
                guard r.intersects(vis) else { continue }
                Pal.chromeLine.setStroke(); NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3).stroke()
                let step = r.width / 3
                for (ri, row) in ([-1, 0, 1] as [CGFloat]).enumerated() {
                    for (ci, col) in ([-1, 0, 1] as [CGFloat]).enumerated() {
                        let on = !(h == nil && vv == nil) && (h == nil || h == col) && (vv == nil || vv == row)
                        let d: CGFloat = on ? 6 : 3
                        (on ? Pal.mMod : Pal.comment.withAlphaComponent(0.6)).setFill()
                        NSBezierPath(ovalIn: NSRect(x: r.minX + step * (CGFloat(ci) + 0.5) - d / 2, y: r.minY + step * (CGFloat(ri) + 0.5) - d / 2, width: d, height: d)).fill()
                    }
                }
            case .swatch(let r, let c):
                guard r.intersects(vis) else { continue }
                // a checkerboard under it, so a see-through colour reads as see-through
                NSGraphicsContext.saveGraphicsState()
                NSBezierPath(roundedRect: r, xRadius: 3, yRadius: 3).addClip()
                NSColor.white.setFill(); r.fill()
                NSColor(white: 0.78, alpha: 1).setFill()
                let q: CGFloat = 4
                var yy = r.minY, row = 0
                while yy < r.maxY { var xx = r.minX + (row % 2 == 0 ? 0 : q); while xx < r.maxX { NSRect(x: xx, y: yy, width: q, height: q).fill(); xx += 2 * q }; yy += q; row += 1 }
                c.setFill(); r.fill()
                NSGraphicsContext.restoreGraphicsState()
                Pal.overlayBorder.setStroke(); let b = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3); b.lineWidth = 1; b.stroke()
            case .zoom(let r, let focus, let k, let back):
                guard r.intersects(vis), let pl = v.preview else { continue }
                NSGraphicsContext.saveGraphicsState()
                NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4).addClip()
                back.setFill(); r.fill()
                ctx.saveGState()
                ctx.translateBy(x: r.minX, y: r.minY)
                ctx.scaleBy(x: k, y: k)
                ctx.translateBy(x: -focus.minX, y: -focus.minY)
                if let root = pl.root { pl.draw(root, ctx, clip: focus) }
                ctx.restoreGState()
                NSGraphicsContext.restoreGraphicsState()
                Pal.mMod.withAlphaComponent(0.55).setStroke()
                let o = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4); o.setLineDash([3, 2.5], count: 2, phase: 0); o.stroke()
            case .thumb(let r, let root, let k, let top, let sel):
                guard r.intersects(vis), let pl = v.preview else { continue }
                NSGraphicsContext.saveGraphicsState()
                NSBezierPath(roundedRect: r, xRadius: 5, yRadius: 5).addClip()
                NSColor.white.setFill(); r.fill()
                ctx.saveGState()
                ctx.translateBy(x: r.minX, y: r.minY)
                ctx.scaleBy(x: k, y: k)
                ctx.translateBy(x: 0, y: -top)
                pl.draw(root, ctx, clip: CGRect(x: 0, y: top, width: PreviewLayout.screenW, height: r.height / k))
                ctx.restoreGState()
                // the selection: an accent frame, the rest dimmed a little
                let sr = NSRect(x: r.minX + sel.f.minX * k, y: r.minY + (sel.f.minY - top) * k, width: max(2, sel.f.width * k), height: max(2, sel.f.height * k))
                NSColor.black.withAlphaComponent(0.28).setFill()
                let dim = NSBezierPath(rect: r); dim.append(NSBezierPath(rect: sr)); dim.windingRule = .evenOdd; dim.fill()
                Pal.mMod.setStroke(); let sb = NSBezierPath(rect: sr.insetBy(dx: 0.75, dy: 0.75)); sb.lineWidth = 1.5; sb.stroke()
                NSGraphicsContext.restoreGraphicsState()
                Pal.overlayBorder.setStroke(); NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5).stroke()
            }
        }
        ctx.restoreGState()
        if contentH > bounds.height + 1 {
            let frac = bounds.height / contentH
            let h = max(24, bounds.height * frac)
            let y = (bounds.height - h) * (offset / max(1, contentH - bounds.height))
            Pal.comment.withAlphaComponent(0.35).setFill()
            NSBezierPath(roundedRect: NSRect(x: bounds.width - 6, y: y + 2, width: 3.5, height: h - 4), xRadius: 1.75, yRadius: 1.75).fill()
        }
    }

    // MARK: building the panel's content for one node

    private func build(_ v: SpecVisual, _ node: LNode) {
        ops = []
        let W = bounds.width
        let x0: CGFloat = 14, cw = W - 28
        var y: CGFloat = 12
        // the document's project (12 2.1, 6i; as peekLine): another project's spec page reads its own strings, colours,
        // styles, images and includes, not the current project's at the same path (layoutResCache is keyed by top)
        let mc = host?.pane?.controller
        let d = mc?.code.docs.first { $0.visual === v }
        let p = d.flatMap { d in mc?.projects.first { $0.id == d.projectId } } ?? mc?.current
        let res = (v.app.flatMap { app in p.map { layoutRes(top: $0.top, app: app) } })
        let group = ((v.layoutRel ?? "") as NSString).lastPathComponent.replacingOccurrences(of: ".json", with: "")
        if v.preview == nil || v.preview!.forNode != ObjectIdentifier(node), let root = v.layoutRoot {
            let t0 = Date()
            v.preview = PreviewLayout(root: root, rootJSON: root.j, res: res, group: group, selected: node)
            if host?.pane?.controller?.opts.scenario != nil { say("ATTR laid out \(v.preview?.boxes.count ?? 0) boxes in \(Int(Date().timeIntervalSince(t0) * 1000)) ms") }
        }
        let pl = v.preview
        let a = NodeAttrs(node, res)
        let box = pl?.boxes[ObjectIdentifier(node)]

        func text(_ s: NSAttributedString, _ x: CGFloat, _ w: CGFloat) -> CGFloat {
            let ts = textSize(s, w)
            ops.append(.text(s, CGRect(x: x, y: y, width: w, height: ts.height + 1)))
            return ts.height
        }
        func section(_ title: String, note: String = "") {
            y += 14
            let t = sa(title, SF.smallBold, Pal.comment)
            if !note.isEmpty { t.put("   " + note, SF.small, Pal.lineNo) }
            y += text(t, x0, cw) + 6
        }

        // the header: type, id, file and line; the style it takes
        let head = sa(node.type, SF.monoSmall, Pal.type); head.put("  ")
        if let inc = node.include { head.put(inc, SF.monoBold, Pal.decl); if !node.id.isEmpty { head.put("   id " + node.id, SF.monoSmall, Pal.comment) } }
        else { head.put(node.id.isEmpty ? "（id なし）" : node.id, SF.monoBold, Pal.decl) }
        y += text(head, x0, cw) + 2
        let sub = sa(((v.layoutRel ?? "") as NSString).lastPathComponent + " 行 \(node.line)", SF.small, Pal.lineNo)
        if let st = a.styleName { sub.put("   ·   style ", SF.small, Pal.comment); sub.put(st, SF.monoSmall, a.style != nil ? Pal.binding : Pal.mDel); if a.style == nil { sub.put("（見つかりません）", SF.small, Pal.mDel) } }
        if !node.kids.isEmpty { sub.put("   ·   中に \(node.kids.count) つ", SF.small, Pal.comment) }
        if node.type == "include" {
            if let f = box?.file { sub.put("\n中身は " + (f as NSString).lastPathComponent + " を描いています" + KeyHints.specDrawn, SF.small, Pal.comment) }
            else { sub.put("\n" + (node.include ?? "") + " が見つからないので中身は描けません", SF.small, Pal.mDel) }
        }
        if let box, box.listCells {
            let names = box.kids.compactMap { $0.file.map { PreviewLayout.base($0) } }
            sub.put("\nセル \(names.count) 種類を 1 つずつ並べた例（実際の数はデータ次第）: " + names.joined(separator: "・"), SF.small, Pal.comment)
        }
        if let pf = a.s("platform") { sub.put("   ·   " + (["swift": "iOS のみ", "ios": "iOS のみ", "kotlin": "Android のみ", "android": "Android のみ", "web": "Web のみ"][pf.lowercased()] ?? pf), SF.small, Pal.wait) }
        y += text(sub, x0, cw)

        // the sketch: the node itself (its colours, text and children) and where it sits on the screen
        if let pl, let box, let root = pl.root, box.f.width > 0 || box.f.height > 0 {
            section("見た目", note: "概略 — 幅 \(Int(PreviewLayout.screenW)) の画面で並べた形（実機の描画ではありません）")
            let thumbW: CGFloat = min(96, max(64, cw * 0.22))
            let zw = cw - thumbW - 12
            let maxZH: CGFloat = 300
            // a collection taller than its cells: shown down to its last cell (the rest is empty until data fills it)
            var focus = box.f
            let cellsEnd = box.listCells ? (box.kids.map { $0.f.maxY }.max() ?? box.f.maxY) + 12 : box.f.maxY
            let cropped = cellsEnd < box.f.maxY - 1
            if cropped { focus.size.height = max(24, cellsEnd - box.f.minY) }
            let bw = max(focus.width, 1), bh = max(focus.height, 1)
            var k = min(zw / bw, maxZH / bh, 2.5)
            if bw * k < zw * 0.5 && bh * k >= maxZH { k = min(2.5, zw * 0.5 / bw) }      // a tall box: narrow is worse than cut at the bottom
            let zr = CGRect(x: x0, y: y, width: max(24, bw * k), height: min(maxZH, max(12, bh * k)))
            ops.append(.zoom(zr, focus, k, .white))
            // the screen: its first 844 pt, or the part around the selection
            let tk = thumbW / PreviewLayout.screenW
            let fullH = root.f.height
            let winH = min(fullH, PreviewLayout.screenH)
            var top: CGFloat = 0
            if box.f.maxY > winH { top = min(fullH - winH, max(0, box.f.height > winH * 0.8 ? box.f.minY - 24 : box.f.midY - winH / 2)) }
            let tr = CGRect(x: x0 + cw - thumbW, y: y, width: thumbW, height: winH * tk)
            ops.append(.thumb(tr, root, tk, top, box))
            let cap = sa("\(Int(box.f.width.rounded())) × \(Int(box.f.height.rounded())) pt", SF.monoSmall, Pal.comment)
            if bh * k > maxZH { cap.put("  · 下に続く", SF.small, Pal.lineNo) }
            if cropped { cap.put("  · セルの並ぶ所まで", SF.small, Pal.lineNo) }
            if box.forcedShown { cap.put("  · はじめは隠れています（薄く描いています）", SF.small, Pal.wait) }
            let below = max(zr.maxY, tr.maxY) + 6
            y = zr.maxY + 6
            y += text(cap, x0, zw)
            // under the small screen, inside its width (the sketch beside it can be taller)
            let cp = NSMutableParagraphStyle(); cp.alignment = .center
            let where0 = NSAttributedString(string: top > 0 ? "画面の中の位置\n（\(Int(top)) pt 下）" : "画面の中の位置",
                                            attributes: [.font: SF.small, .foregroundColor: Pal.lineNo, .paragraphStyle: cp])
            let wh = textSize(where0, thumbW).height
            ops.append(.text(where0, CGRect(x: tr.minX, y: tr.maxY + 4, width: thumbW, height: wh + 1)))
            y = max(y, below, tr.maxY + 4 + wh + 4)
        } else if node.type == "include" {
            section("見た目")
            y += text(sa("別のレイアウト（\(node.include ?? "")）をそのまま入れます。" + KeyHints.specInclude, SF.small, Pal.comment), x0, cw)
        }

        // groups of attributes
        var groups: [[(String, JNode, Bool)]] = Array(repeating: [], count: groupTitles.count)
        var hasBox = false
        for (k, val, st) in a.all {
            if k == "type" || k == "id" || k == "style" || k == "include" { continue }
            if marginKeys.contains(k) { hasBox = true; continue }
            if let (g, _) = attrNames[k] { groups[g].append((k, val, st)) }
            else if k.lowercased().hasSuffix("color") || k.lowercased().hasSuffix("background") { groups[1].append((k, val, st)) }
            else { groups[6].append((k, val, st)) }
        }

        let labW: CGFloat = min(132, cw * 0.36)
        func row(_ k: String, _ val: NSAttributedString, fromStyle: Bool, swatch: NSColor? = nil, label: String? = nil, grid: (CGFloat?, CGFloat?)? = nil) {
            let name = label ?? attrNames[k]?.1 ?? k
            let left = sa(name, SF.small, Pal.comment, sPara(1, mode: .byTruncatingTail))
            left.put("\n" + k, SF.monoSmall, Pal.lineNo)
            if fromStyle { left.put("\nstyle から", SF.small, Pal.binding) }
            let lh = textSize(left, labW - 8).height
            var vx = x0 + labW
            if let sw = swatch { ops.append(.swatch(CGRect(x: vx, y: y + 1, width: 28, height: 16), sw)); vx += 36 }
            if let g = grid { ops.append(.dots(CGRect(x: vx, y: y, width: 30, height: 30), g.0, g.1)); vx += 40 }
            let vw = max(40, cw - (vx - x0))
            let vh = textSize(val, vw).height
            ops.append(.text(left, CGRect(x: x0, y: y + 1, width: labW - 8, height: lh + 1)))
            ops.append(.text(val, CGRect(x: vx, y: y, width: vw, height: vh + 1)))
            y += max(lh, vh, grid != nil ? 30 : 0) + 8
        }
        func valueText(_ k: String, _ v: JNode) -> NSAttributedString {
            if let s = v.str, let b = bindingName(s) {
                let o = sa(b, SF.mono, Pal.binding)
                if let d = (box?.data ?? pl?.data)?[b] { o.put("   はじめは " + (d.isEmpty ? "空" : "“\(oneLine(d, max: 40))”"), SF.small, Pal.comment) }
                return o
            }
            if v.k == .str { return sa(v.s, SF.mono, Pal.fg) }
            return sa(compactJSON(v), SF.monoSmall, Pal.fg)
        }

        // 大きさ: margin and padding as nested boxes, the size in words inside
        if hasBox || !groups[0].isEmpty || box != nil {
            section(groupTitles[0])
            if let pl {
                let m = pl.margins(a), pd = pl.paddings(a)
                let bh: CGFloat = 128
                let outer = CGRect(x: x0, y: y, width: cw, height: bh)
                let mid = outer.insetBy(dx: 30, dy: 22)
                let inner = mid.insetBy(dx: 30, dy: 22)
                ops.append(.stroke(outer, Pal.comment.withAlphaComponent(0.6), 4, true))
                ops.append(.fill(mid, Pal.wait.withAlphaComponent(0.10), 3))
                ops.append(.stroke(mid, Pal.wait.withAlphaComponent(0.7), 3, false))
                ops.append(.fill(inner, Pal.mMod.withAlphaComponent(0.14), 2))
                ops.append(.stroke(inner, Pal.mMod.withAlphaComponent(0.7), 2, false))
                ops.append(.text(sa("外の余白 margin", SF.small, Pal.comment), CGRect(x: outer.minX + 6, y: outer.minY + 3, width: 120, height: 15)))
                ops.append(.text(sa("内の余白 padding", SF.small, Pal.wait), CGRect(x: mid.minX + 6, y: mid.minY + 3, width: 130, height: 15)))
                func n(_ v: CGFloat) -> String { v == 0 ? "–" : (v == v.rounded() ? "\(Int(v))" : String(format: "%.1f", v)) }
                func put(_ s: String, _ c: NSColor, _ cx: CGFloat, _ cy: CGFloat) {
                    let t = sa(s, SF.monoSmall, c); let w = textSize(t, 60).width + 2
                    ops.append(.text(t, CGRect(x: cx - w / 2, y: cy - 7, width: w, height: 15)))
                }
                put(n(m.t), Pal.fg, outer.midX, outer.minY + 11 + 4); put(n(m.b), Pal.fg, outer.midX, outer.maxY - 11)
                put(n(m.l), Pal.fg, outer.minX + 15, outer.midY); put(n(m.r), Pal.fg, outer.maxX - 15, outer.midY)
                put(n(pd.t), Pal.fg, mid.midX, mid.minY + 11 + 4); put(n(pd.b), Pal.fg, mid.midX, mid.maxY - 11)
                put(n(pd.l), Pal.fg, mid.minX + 15, mid.midY); put(n(pd.r), Pal.fg, mid.maxX - 15, mid.midY)
                let size = sa("幅 " + dimWords(a["width"]), SF.small, Pal.fg)
                size.put("\n高さ " + dimWords(a["height"]), SF.small, Pal.fg)
                if let box { size.put("\n→ \(Int(box.f.width.rounded())) × \(Int(box.f.height.rounded())) pt", SF.monoSmall, Pal.comment) }
                let ps = NSMutableParagraphStyle(); ps.alignment = .center
                size.addAttribute(.paragraphStyle, value: ps, range: NSRange(location: 0, length: size.length))
                let sh = textSize(size, inner.width - 6).height
                ops.append(.text(size, CGRect(x: inner.minX + 3, y: inner.midY - sh / 2, width: inner.width - 6, height: sh + 1)))
                y += bh + 8
            }
            for (k, val, st) in groups[0] where k != "width" && k != "height" { row(k, valueText(k, val), fromStyle: st) }
        }

        // 色: a swatch, the name and its hex
        if !groups[1].isEmpty {
            section(groupTitles[1])
            for (k, val, st) in groups[1] {
                if let s = val.str, bindingName(s) == nil, let c = res?.color(s) {
                    let t = sa(s, SF.mono, Pal.fg); if !s.hasPrefix("#") { t.put("   " + c.1, SF.monoSmall, Pal.comment) }
                    row(k, t, fromStyle: st, swatch: c.0)
                } else if let s = val.str, bindingName(s) == nil {
                    row(k, sa(s + "（colors.json にありません）", SF.mono, Pal.mDel), fromStyle: st)
                } else { row(k, valueText(k, val), fromStyle: st) }
            }
        }

        // 文字: the words in their own size, weight and colour on the colour behind them
        if !groups[2].isEmpty || (box?.text != nil) {
            section(groupTitles[2])
            if let box, let s = box.text, let pl {
                let f = pl.font(a, type: node.type)
                var col = a.s("fontColor").flatMap { res?.color($0)?.0 } ?? NSColor.black
                if box.placeholder { col = col.withAlphaComponent(0.5) }
                let ps = NSMutableParagraphStyle()
                let ta = (a.s("textAlign") ?? "").lowercased()
                ps.alignment = ta == "center" ? .center : (ta == "right" ? .right : .left)
                var at: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: col, .paragraphStyle: ps]
                if a["underline"]?.str == "true" { at[.underlineStyle] = NSUnderlineStyle.single.rawValue }
                let sample = NSAttributedString(string: oneLine(s, max: 200), attributes: at)
                let sh = min(textSize(sample, cw - 24).height, 160)
                let bg = a.s("background").flatMap { res?.color($0)?.0 } ?? pl.backdrop(box)
                let r = CGRect(x: x0, y: y, width: cw, height: sh + 20)
                ops.append(.fill(r, bg, 6))
                ops.append(.stroke(r, Pal.chromeLine, 6, false))
                ops.append(.text(sample, CGRect(x: x0 + 12, y: y + 10, width: cw - 24, height: sh + 1)))
                y += r.height + 8
            }
            for (k, val, st) in groups[2] {
                if (k == "text" || k == "hint" || k == "placeholder" || k == "title"), let s = val.str, bindingName(s) == nil,
                   s.range(of: "^[a-z0-9_.]+$", options: .regularExpression) != nil, let t = res?.text(s, group: group) {
                    let o = sa(s, SF.mono, Pal.decl)
                    if let ja = t.ja { o.put("\nja  " + ja, SF.small, Pal.fg) }
                    if let en = t.en, en != t.ja { o.put("\nen  " + en, SF.small, Pal.comment) }
                    row(k, o, fromStyle: st)
                } else if k == "fontSize", let n = val.str {
                    row(k, sa(n + " pt", SF.mono, Pal.fg), fromStyle: st)
                } else if k == "lines", val.s == "0" {
                    row(k, sa("0（何行でも折り返す）", SF.mono, Pal.fg), fromStyle: st)
                } else if k == "textAlign", let s = val.str {
                    row(k, sa(s + "（" + (["center": "中央", "left": "左", "right": "右", "start": "先頭", "end": "末尾"][s.lowercased()] ?? s) + "）", SF.mono, Pal.fg), fromStyle: st)
                } else { row(k, valueText(k, val), fromStyle: st) }
            }
        }

        // 形・画像
        if !groups[3].isEmpty {
            section(groupTitles[3])
            for (k, val, st) in groups[3] {
                if k == "alpha" || k == "opacity", let n = Double(val.s) {
                    let t = sa(val.s + "  ", SF.mono, Pal.fg)
                    let bars = n.isFinite ? Int(max(0, min(10, (n * 10).rounded()))) : 0
                    t.put(String(repeating: "■", count: max(0, min(10, bars))), SF.monoSmall, Pal.mMod); t.put(String(repeating: "□", count: max(0, 10 - bars)), SF.monoSmall, Pal.comment)
                    row(k, t, fromStyle: st)
                } else if k == "srcName", let s = val.str, bindingName(s) == nil {
                    row(k, sa(s + (res?.image(s) != nil ? "" : "（画像のファイルが見つかりません）"), SF.mono, res?.image(s) != nil ? Pal.fg : Pal.comment), fromStyle: st)
                } else { row(k, valueText(k, val), fromStyle: st) }
            }
        }

        // 並べ方: the orientation in words, the gravity as a 3 × 3 grid
        if !groups[4].isEmpty {
            section(groupTitles[4])
            for (k, val, st) in groups[4] {
                if k == "orientation", let s = val.str {
                    row(k, sa(s == "vertical" ? "↓ 縦に並べる" : (s == "horizontal" ? "→ 横に並べる" : s), SF.body, Pal.fg), fromStyle: st)
                } else if k == "gravity", let pl {
                    let (h, vv) = pl.gravity(a)
                    func w(_ x: CGFloat?, _ a: String, _ b: String, _ c: String) -> String? { x.map { $0 < 0 ? a : ($0 > 0 ? c : b) } }
                    let said = [w(vv, "上", "縦は中央", "下"), w(h, "左", "横は中央", "右")].compactMap { $0 }
                    let t = sa(val.str ?? compactJSON(val), SF.mono, Pal.fg)
                    t.put("\n" + (h == 0 && vv == 0 ? "中身を真ん中に" : said.joined(separator: "・") + "に寄せる"), SF.small, Pal.comment)
                    row(k, t, fromStyle: st, grid: (h, vv))
                } else { row(k, valueText(k, val), fromStyle: st) }
            }
        }

        // 表示・動き
        if !groups[5].isEmpty {
            section(groupTitles[5], note: KeyHints.specBindingNote)
            for (k, val, st) in groups[5] { row(k, valueText(k, val), fromStyle: st) }
        }

        // そのほか: key = value as written
        if !groups[6].isEmpty {
            section(groupTitles[6])
            for (k, val, st) in groups[6] {
                if k == "responsive", val.k == .obj {
                    let o = NSMutableAttributedString()
                    for (cond, set) in val.members {
                        if o.length > 0 { o.append(sa("\n", SF.small)) }
                        o.append(sa(cond.replacingOccurrences(of: "minWidth:", with: "幅 ") + (cond.hasPrefix("minWidth:") ? " 以上" : "") + ":  ", SF.small, Pal.comment))
                        o.append(sa(compactJSON(set), SF.monoSmall, Pal.fg))
                    }
                    row(k, o, fromStyle: st, label: "画面の幅ごと")
                } else { row(k, valueText(k, val), fromStyle: st) }
            }
        }
        contentH = y + 16
    }
}

/// a JSON value on one line, as written ({maxWidth: 480, centerHorizontal: true})
func compactJSON(_ n: JNode, depth: Int = 0) -> String {
    switch n.k {
    case .str: return n.s
    case .num, .bool: return n.s
    case .null: return "null"
    case .arr: return depth > 2 ? "[…]" : "[" + n.vals.prefix(8).map { compactJSON($0, depth: depth + 1) }.joined(separator: ", ") + (n.vals.count > 8 ? ", …" : "") + "]"
    case .obj: return depth > 2 ? "{…}" : "{" + n.members.prefix(10).map { "\($0.0): \(compactJSON($0.1, depth: depth + 1))" }.joined(separator: ", ") + (n.keys.count > 10 ? ", …" : "") + "}"
    }
}

// MARK: - a border to drag (the attributes' left edge, the details' top edge)

final class SpecDivider: NSView {
    let vertical: Bool
    var onDrag: ((CGFloat) -> Void)?      // the mouse in the host's coordinates (x for vertical, y otherwise)
    var onEnd: (() -> Void)?
    init(vertical: Bool) { self.vertical = vertical; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: vertical ? .resizeLeftRight : .resizeUpDown) }
    /// a border can be dragged in a window that is not in front, as the side panes' can
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// the drag is tracked here until the button comes up (as a split view's divider does): the events go nowhere else
    override func mouseDown(with e: NSEvent) {
        guard let w = window, let s = superview else { return }
        (vertical ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).push()
        defer { NSCursor.pop(); onEnd?() }
        while let ev = w.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let p = s.convert(ev.locationInWindow, from: nil)
            onDrag?(vertical ? p.x : p.y)
            s.layoutSubtreeIfNeeded()
            if ev.type == .leftMouseUp { break }
        }
    }
    override func draw(_ dirty: NSRect) {}
}
