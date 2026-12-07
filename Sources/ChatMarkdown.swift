import AppKit

/// 12 4.8 (J1): a reply's Markdown made into the bubble's text. Foundation reads it (AttributedString(markdown:), the
/// full syntax, the part read when it cannot read all); its blocks and inline marks become CodeView's fonts and colors.
/// Nothing is fetched: an image is "[画像: alt]", HTML stays as its characters. A table is an NSTextTable (the bubble
/// is a TextKit 1 text view). A reply Foundation cannot read gives nil: the caller shows it plain. Every run carries
/// kindKey (its kind) and a table's runs tableKey, for the scenario's lines (CHAT md …).
enum ChatMarkdown {
    static let kindKey = NSAttributedString.Key("chatMD")
    static let tableKey = NSAttributedString.Key("chatMDTable")
    /// every link's URL (one that cannot be opened too: its 1.6 menu copies it); .link only on those that open
    static let urlKey = NSAttributedString.Key("chatMDURL")

    /// 12 4.9 (J1e): what ends a line or a paragraph in the bubble: LF, U+2028 (line separator), U+2029 (paragraph
    /// separator). chatClean keeps all three; none of them carries a link
    static func isBreak(_ u: Unicode.Scalar) -> Bool { u == "\n" || u == "\u{2028}" || u == "\u{2029}" }
    /// J1f: what ends a paragraph (AppKit's, a table cell's too): LF and U+2029. U+2028 ends a line only: a cell or
    /// the reply before a note that ends with it still needs its LF
    static func isParagraphEnd(_ u: Unicode.Scalar) -> Bool { u == "\n" || u == "\u{2029}" }
    static func endsParagraph(_ s: String) -> Bool { s.unicodeScalars.last.map(isParagraphEnd) ?? false }
    /// a text cut at its breaks (the breaks dropped, empty parts kept out)
    static func breakParts(_ s: String) -> [String] {
        var out: [String] = [], part = ""
        for u in s.unicodeScalars {
            if isBreak(u) { if !part.isEmpty { out.append(part) }; part = "" } else { part.unicodeScalars.append(u) }
        }
        if !part.isEmpty { out.append(part) }
        return out
    }

    /// 12 4.9 (J1 1.5): only http and https open; any other kind is text
    static func openable(_ u: URL) -> Bool {
        guard let sc = u.scheme?.lowercased(), sc == "http" || sc == "https" else { return false }
        return !(u.host ?? "").isEmpty
    }
    /// 12 4.9: the text shown looks like a URL or a host (no space, a dot) and names another host than the link's
    /// (the case and a leading "www." aside). Plain words ("こちら") and a URL written in the text are not compared.
    /// A scheme is read only at the text's head (J1b: "a.example/?r=https://b.example" is a host, not a URL); a text
    /// that looks like a host but gives none ("//github.com") differs.
    static func hostDiffers(shown: String, url: URL) -> Bool {
        let t = chatClean(shown).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.rangeOfCharacter(from: .whitespacesAndNewlines) == nil, t.contains(".") else { return false }
        let schemed = t.range(of: "^[A-Za-z][A-Za-z0-9+.-]*://", options: .regularExpression) != nil
        let read = URL(string: schemed ? t : "https://" + t)
        func bare(_ h: String?) -> String? {
            guard var h = h?.lowercased(), !h.isEmpty else { return nil }
            if h.hasPrefix("www.") { h.removeFirst(4) }
            return h
        }
        guard let a = bare(read?.host) else { return true }
        return a != bare(url.host)
    }

    /// the table's facts for the scenario's line
    final class Table: NSObject {
        let cols: Int, align: [NSTextAlignment]
        var rows = 0
        init(cols: Int, align: [NSTextAlignment]) { self.cols = cols; self.align = align }
    }

    static func heading(_ level: Int) -> NSFont {
        let up: CGFloat = level == 1 ? 4 : level == 2 ? 2 : level == 3 ? 1 : 0
        return NSFont.systemFont(ofSize: Fonts.ui.pointSize + up, weight: .semibold)
    }
    static var codeBg: NSColor { Pal.chip }          // inline code and a table's head row, on the reply bubble (Pal.bgCur)
    static var blockBg: NSColor { Pal.bg }           // a fenced block: the editor's ground
    static var line: NSColor { Pal.chromeLine }      // the table's rules and the thematic break
    static var link: NSColor { Pal.type }

    /// one block of the reply as Foundation gives it
    private struct Block {
        var level = 0, quote = 0, code = false, rule = false
        var items: [(ordered: Bool, ordinal: Int, id: Int)] = []     // outermost first
        var table: (id: Int, align: [NSTextAlignment])?
        var cell: (row: Int, col: Int, head: Bool)?

        init(_ pi: PresentationIntent?) {
            let comps = pi?.components ?? []                       // innermost first
            var row = 0, head = false, col: Int?
            for (k, c) in comps.enumerated() {
                switch c.kind {
                case .header(let l): level = l
                case .blockQuote: quote += 1
                case .codeBlock: code = true
                case .thematicBreak: rule = true
                case .listItem(let n):
                    var ordered = false
                    if k + 1 < comps.count, case .orderedList = comps[k + 1].kind { ordered = true }
                    items.insert((ordered, n, c.identity), at: 0)
                case .tableCell(let n): col = n
                case .tableHeaderRow: head = true
                case .tableRow(let r): row = r
                case .table(let cols):
                    table = (c.identity, cols.map { $0.alignment == .center ? .center : $0.alignment == .right ? .right : .left })
                default: break
                }
            }
            if let col, table != nil { cell = (head ? 0 : row, col, head) }
        }
    }

    static func render(_ text: String) -> NSAttributedString? {
        let opts = AttributedString.MarkdownParsingOptions(allowsExtendedAttributes: false, interpretedSyntax: .full,
                                                           failurePolicy: .returnPartiallyParsedIfPossible)
        guard let md = try? AttributedString(markdown: text, options: opts) else { return nil }
        let out = NSMutableAttributedString()
        var prev: PresentationIntent??                     // nil: no block yet
        var lastAttrs: [NSAttributedString.Key: Any] = [:]
        var item: Int?                                     // the innermost list item the last run was in
        var codeBlock: NSTextBlock?                        // one block object per fence: its lines draw as one box
        var table: (id: Int, t: NSTextTable, info: Table, at: (row: Int, col: Int), start: Int)?

        func endParagraph() {
            var a = lastAttrs; a[.backgroundColor] = nil; a[.strikethroughStyle] = nil; a[.link] = nil; a[urlKey] = nil; a[.toolTip] = nil
            if let k = a[kindKey] as? String, ["link", "nolink", "url"].contains(k) { a[kindKey] = "plain" }   // J1b: no link's kind past it
            out.append(NSAttributedString(string: "\n", attributes: a))
        }
        func cellStyle(_ tb: NSTextTable, _ align: NSTextAlignment, _ row: Int, _ col: Int) -> NSMutableParagraphStyle {
            let b = NSTextTableBlock(table: tb, startingRow: row, rowSpan: 1, startingColumn: col, columnSpan: 1)
            b.setValue(100 / CGFloat(max(1, tb.numberOfColumns)), type: .percentageValueType, for: .width)   // equal columns
            b.setWidth(1, type: .absoluteValueType, for: .border)
            b.setBorderColor(line)
            b.setWidth(4, type: .absoluteValueType, for: .padding)
            if row == 0 { b.backgroundColor = codeBg }
            let ps = NSMutableParagraphStyle(); ps.textBlocks = [b]; ps.alignment = align
            return ps
        }
        /// one empty cell: its own paragraph, so the table's grid keeps it
        func emptyCell(_ tt: (id: Int, t: NSTextTable, info: Table, at: (row: Int, col: Int), start: Int), _ r: Int, _ c: Int) {
            out.append(NSAttributedString(string: "\n", attributes: [.paragraphStyle: cellStyle(tt.t, tt.info.align[c], r, c),
                                                                     .font: r == 0 ? Fonts.uiBold : Fonts.ui, kindKey: r == 0 ? "headcell" : "cell"]))
        }
        /// the cells Foundation gives no run (an empty cell has no text), up to (row, col) exclusive
        func fill(to row: Int, _ col: Int) {
            guard var tt = table else { return }
            var (r, c) = tt.at
            while r < row || (r == row && c + 1 < col) {
                c += 1
                if c >= tt.info.cols { r += 1; c = -1; continue }
                emptyCell(tt, r, c)
            }
            tt.at = (r, c); table = tt
        }
        /// the cell at table.at ends: its paragraph, or an empty one when its text was all taken out (J1b's cleaning:
        /// "| a | &rlm; | b |")
        var cellHasText = false
        func endCell() {
            guard let tt = table, tt.at.col >= 0 else { return }
            if cellHasText { if !endsParagraph(out.string) { endParagraph() } } else { emptyCell(tt, tt.at.row, tt.at.col) }
            cellHasText = false
        }
        func closeTable() {
            guard let tt = table else { return }
            endCell()                                          // the last cell ends, then the empty cells after it
            fill(to: tt.at.row, tt.info.cols)
            tt.info.rows = tt.at.row + 1
            out.addAttribute(tableKey, value: tt.info, range: NSRange(location: tt.start, length: out.length - tt.start))
            table = nil
        }

        for run in md.runs {
            var s = ""; s.unicodeScalars.append(contentsOf: md[run.range].unicodeScalars)   // (03 3.5.8 keeps the word to Keys.swift)
            s = chatClean(s)                          // J1b: "&#x202E;" "&rlm;" "&#27;" come back from the reading; 4.6's cleaning again
            let pi = run.presentationIntent
            let b = Block(pi)
            let newBlock = prev.map { $0 != pi } ?? true
            var closed = false
            if let tt = table, b.table?.id != tt.id { closeTable(); closed = true }     // its paragraphs all ended
            if newBlock, prev != nil, !closed, !(table != nil && b.cell != nil) { endParagraph() }
            if !b.code { codeBlock = nil }

            var kind = "para", font = Fonts.ui, fg = Pal.fg
            var bg: NSColor?
            var ps = NSMutableParagraphStyle()
            ps.paragraphSpacing = 6
            var indent: CGFloat = 0
            if b.quote > 0 { indent = CGFloat(b.quote) * 12; fg = Pal.comment; kind = "quote" }
            if b.level > 0 { font = heading(b.level); kind = "head\(b.level)"; ps.paragraphSpacingBefore = 6 }

            if let ti = b.table, let ce = b.cell {
                if table == nil {
                    let t = NSTextTable(); t.numberOfColumns = ti.align.count
                    t.setContentWidth(99.5, type: .percentageValueType); t.collapsesBorders = true; t.hidesEmptyCells = false
                    // 99.5: the last column's right border drawn inside the bubble's text, not on its edge
                    t.layoutAlgorithm = .fixedLayoutAlgorithm         // every row the same columns, fitted to the bubble
                    table = (ti.id, t, Table(cols: ti.align.count, align: ti.align), (0, -1), out.length)
                }
                if newBlock {
                    // the cell before ends first, then the empty cells between (each its own paragraph)
                    if out.length > table!.start || table!.at.col >= 0 { endCell() }
                    fill(to: ce.row, ce.col)
                    table!.at = (ce.row, ce.col)
                }
                ps = cellStyle(table!.t, ti.align[min(ce.col, ti.align.count - 1)], ce.row, ce.col)
                kind = ce.head ? "headcell" : "cell"
                if ce.head { font = Fonts.uiBold }
            }
            if b.code {
                kind = "codeblock"; font = Fonts.uiMono
                if s.hasSuffix("\n") { s.removeLast() }
                if codeBlock == nil || newBlock {
                    let cb = NSTextBlock(); cb.backgroundColor = blockBg
                    cb.setValue(100, type: .percentageValueType, for: .width)
                    cb.setWidth(8, type: .absoluteValueType, for: .padding, edge: .minX)
                    cb.setWidth(8, type: .absoluteValueType, for: .padding, edge: .maxX)
                    cb.setWidth(4, type: .absoluteValueType, for: .padding, edge: .minY)
                    cb.setWidth(4, type: .absoluteValueType, for: .padding, edge: .maxY)
                    codeBlock = cb
                }
                ps.textBlocks = [codeBlock!]
                ps.lineBreakMode = .byCharWrapping
            }
            if b.rule {                                    // a thin line, never Foundation's "⸻"
                kind = "rule"; s = " "; font = NSFont.systemFont(ofSize: 4)
                let rb = NSTextBlock()
                rb.setValue(100, type: .percentageValueType, for: .width)
                rb.setWidth(1, type: .absoluteValueType, for: .border, edge: .maxY); rb.setBorderColor(line, for: .maxY)
                rb.setWidth(0, type: .absoluteValueType, for: .border, edge: .minY)
                rb.setWidth(0, type: .absoluteValueType, for: .border, edge: .minX)
                rb.setWidth(0, type: .absoluteValueType, for: .border, edge: .maxX)
                rb.setWidth(4, type: .absoluteValueType, for: .margin, edge: .minY)
                ps.textBlocks = [rb]
            }
            if let it = b.items.last {
                let at = indent + CGFloat(b.items.count - 1) * 16
                ps.firstLineHeadIndent = at; ps.headIndent = at + 16
                ps.tabStops = [NSTextTab(textAlignment: .left, location: at + 16)]; ps.defaultTabInterval = 16
                if kind == "para" { kind = "item" }
                if newBlock && item != it.id {
                    out.append(NSAttributedString(string: it.ordered ? "\(it.ordinal).\t" : "•\t",
                                                  attributes: [.font: Fonts.ui, .foregroundColor: fg, .paragraphStyle: ps, kindKey: "mark"]))
                }
                item = it.id
            } else {
                item = nil
                if b.cell == nil { ps.firstLineHeadIndent = indent; ps.headIndent = indent }
            }

            var attrs: [NSAttributedString.Key: Any] = [.paragraphStyle: ps]
            let inl = run.inlinePresentationIntent ?? []
            let plain = ["para", "item", "cell", "headcell", "quote"].contains(kind)
            if inl.contains(.stronglyEmphasized) {
                font = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask); if plain { kind = "bold" }
            }
            if inl.contains(.emphasized) {
                font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask); if plain { kind = kind == "bold" ? "bolditalic" : "italic" }
                attrs[.obliqueness] = 0.18                 // a font with no italic (Japanese) still slants
            }
            if inl.contains(.strikethrough) { attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue; kind = "strike" }
            if inl.contains(.code) { font = Fonts.uiMono; bg = codeBg; kind = "code" }
            if inl.contains(.inlineHTML) || inl.contains(.blockHTML) { kind = "html" }
            let textFg = fg                                // the color of a newline inside a link's text (J1d)
            if run.imageURL != nil {                       // never loaded; an empty alt comes as U+FFFC
                s = ChatText.mdImage(s.replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespaces))
                fg = Pal.comment; kind = "image"
            }
            else if let u = run.link {
                attrs[urlKey] = u; attrs[.toolTip] = u.absoluteString   // 1.5: the pointer over it shows where it goes
                if openable(u) { fg = link; kind = "link"; attrs[.link] = u } else { kind = "nolink" }   // 1.5: text only
            }
            attrs[.font] = font; attrs[.foregroundColor] = fg; attrs[kindKey] = kind
            if let bg { attrs[.backgroundColor] = bg }
            if attrs[urlKey] != nil, s.unicodeScalars.contains(where: isBreak) {
                // J1d, J1e: a break (LF, U+2028, U+2029) never carries the link ("[ここ&#10;](…)"): the note after it, or a
                // cell's end, is no link
                var nl = attrs; nl[.link] = nil; nl[urlKey] = nil; nl[.toolTip] = nil; nl[kindKey] = "plain"; nl[.foregroundColor] = textFg
                var part = ""
                for u in s.unicodeScalars {
                    if isBreak(u) {
                        if !part.isEmpty { out.append(NSAttributedString(string: part, attributes: attrs)) }
                        part = ""
                        out.append(NSAttributedString(string: String(u), attributes: nl))
                    } else { part.unicodeScalars.append(u) }
                }
                if !part.isEmpty { out.append(NSAttributedString(string: part, attributes: attrs)) }
            } else {
                out.append(NSAttributedString(string: s, attributes: attrs))
            }
            if b.cell != nil, !s.isEmpty { cellHasText = true }
            lastAttrs = attrs
            prev = .some(pi)
        }
        closeTable()
        linkBareURLs(out)
        return out
    }

    /// 12 4.9: a URL written in the text (not in code, a link, an image or HTML) opens as a link does
    static func linkBareURLs(_ out: NSMutableAttributedString) {
        guard let det = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return }
        let skip: Set<String> = ["code", "codeblock", "link", "nolink", "image", "html", "rule"]
        for m in det.matches(in: out.string, range: NSRange(location: 0, length: out.length)) {
            guard let u = m.url, openable(u) else { continue }
            let src = (out.string as NSString).substring(with: m.range).lowercased()
            guard src.hasPrefix("http://") || src.hasPrefix("https://") else { continue }   // only what is written as one
            var ok = true
            out.enumerateAttribute(kindKey, in: m.range) { v, _, stop in
                if let k = v as? String, skip.contains(k) { ok = false; stop.pointee = true }
            }
            guard ok else { continue }
            out.addAttributes([.link: u, urlKey: u, .toolTip: u.absoluteString, .foregroundColor: link, kindKey: "url"], range: m.range)
        }
    }
}

/// 12 4.8: a bubble's text: a TextKit 1 text view (an NSTextTable needs TextKit 1), not editable, selectable (a link is
/// pressed and the text may be selected and copied with the user's ⌘C; 4.9). Its height is measured again only when the
/// width or the text changes.
final class ChatBubbleText: NSTextView {
    private var measured: (w: CGFloat, h: CGFloat)?
    var builds = 0                                    // how many times its text was set (the scenario's builds=)

    init() {
        let storage = NSTextStorage(), lm = NSLayoutManager(), tc = NSTextContainer(size: NSSize(width: 100, height: 1e7))
        storage.addLayoutManager(lm); lm.addTextContainer(tc)
        tc.lineFragmentPadding = 0; tc.widthTracksTextView = true
        super.init(frame: .zero, textContainer: tc)
        isEditable = false; isSelectable = true; isRichText = true
        drawsBackground = false; textContainerInset = .zero
        isAutomaticLinkDetectionEnabled = false; isAutomaticDataDetectionEnabled = false
        linkTextAttributes = [.foregroundColor: ChatMarkdown.link, .cursor: NSCursor.pointingHand]
    }
    override init(frame: NSRect, textContainer: NSTextContainer?) { super.init(frame: frame, textContainer: textContainer) }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ a: NSAttributedString) {
        guard textStorage?.isEqual(to: a) != true else { return }
        textStorage?.setAttributedString(a); measured = nil; builds += 1
    }
    /// the height of the text at width w (TextKit 1's used rect: the tables' and blocks' heights are in it)
    func height(at w: CGFloat) -> CGFloat {
        if let m = measured, m.w == w { return m.h }
        guard let lm = layoutManager, let tc = textContainer else { return 0 }
        tc.containerSize = NSSize(width: w, height: 1e7)
        lm.ensureLayout(for: tc)
        let h = ceil(lm.usedRect(for: tc).height)
        measured = (w, h)
        return h
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        linkTextAttributes = [.foregroundColor: ChatMarkdown.link, .cursor: NSCursor.pointingHand]
    }
    /// 12 4.9 (J1b): what a pressed link goes to (the chat's chatLinkPressed). A press always ends here: AppKit's own
    /// opening (when no delegate takes it) never runs
    var onLink: ((URL, Int) -> Void)?
    override func clicked(onLink link: Any, at charIndex: Int) {
        if let u = link as? URL { onLink?(u, charIndex) }
    }
    /// 12 4.9 (J1b): a force click or Look Up (three fingers, ⌃⌘D) shows no preview: AppKit's link preview would load
    /// the page without the dialog
    override func quickLook(with event: NSEvent) {}
    override func quickLookPreviewItems(_ sender: Any?) {}
    /// 12 13.5 (J2g): ⌘C (NSTextView's copy:) writes its plain text as chatBubbleCopyText gives it (no image's attachment
    /// character); the rich types (RTF, RTFD) are AppKit's own
    override func writeSelection(to pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard type == .string || type == Self.legacyPlain else { return super.writeSelection(to: pboard, type: type) }
        return pboard.setString(chatBubbleCopyText(self), forType: type)
    }
    /// the plain text type copy: asks the text view to write (the old name; .string is bridged from it)
    static let legacyPlain = NSPasteboard.PasteboardType("NSStringPboardType")
    /// 12 13.5 (J2i): the plain text AppKit's own copy: writes (super's, its U+FFFC kept), for a scenario to set beside
    /// chatBubbleCopyText's
    func appKitPlain(to pboard: NSPasteboard) -> Bool { super.writeSelection(to: pboard, type: Self.legacyPlain) }
}

/// 12 13.5 (J2g): what a copy from a bubble takes: the selected ranges (joined by LF, as AppKit's own copy joins them),
/// without U+FFFC, the attachment character an image of one's own bubble is drawn with (pasted in the input, it would be
/// sent). The menu's コピー, ⌘C's plain text and a scenario's ⌘C take it; the input's paste is as it was
func chatBubbleCopyText(_ tv: NSTextView) -> String {
    let ns = tv.string as NSString
    let s = tv.selectedRanges.map { ns.substring(with: $0.rangeValue) }.joined(separator: "\n")
    return String(String.UnicodeScalarView(s.unicodeScalars.filter { $0.value != 0xFFFC }))
}

/// a menu item's action as a closure (the bubble's menu, 12 4.10)
final class ChatMenuAction: NSObject {
    let run: () -> Void
    init(_ run: @escaping () -> Void) { self.run = run }
    @objc func fire(_ sender: Any?) { run() }
}

extension ChatPanel {
    /// 12 4.9: a link pressed in a bubble (ChatBubbleText's clicked(onLink:at:): only http and https carry .link)
    func bubbleLinkPressed(_ tv: NSTextView, _ u: URL, at charIndex: Int) {
        c?.chatLinkPressed(u, shown: Self.linkText(tv, at: charIndex))
    }
    /// 12 4.10: the bubble's menu (a right click or a ⌃click)
    func textView(_ view: NSTextView, menu: NSMenu, for event: NSEvent, at charIndex: Int) -> NSMenu? {
        linkMenu(view, at: charIndex)
    }
    /// the text the link at i shows: its run of urlKey, and the runs of the same URL past the breaks between them
    /// (J1e: "[github.com&#10;x](…)" is one link whichever part is pressed; the breaks stay in the text)
    static func linkText(_ tv: NSTextView, at i: Int) -> String {
        guard let st = tv.textStorage, i >= 0, i < st.length else { return "" }
        let all = NSRange(location: 0, length: st.length), ns = st.string as NSString
        var r = NSRange()
        guard let u = st.attribute(ChatMarkdown.urlKey, at: i, longestEffectiveRange: &r, in: all) as? URL else { return "" }
        func url(_ k: Int) -> URL? { k >= 0 && k < st.length ? st.attribute(ChatMarkdown.urlKey, at: k, effectiveRange: nil) as? URL : nil }
        func brk(_ k: Int) -> Bool { k >= 0 && k < ns.length && url(k) == nil && Unicode.Scalar(ns.character(at: k)).map(ChatMarkdown.isBreak) == true }
        var lo = r.location, hi = NSMaxRange(r)
        while true {                                   // forward: breaks, then the same URL
            var k = hi
            while brk(k) { k += 1 }
            guard k > hi, url(k) == u else { break }
            var rr = NSRange(); _ = st.attribute(ChatMarkdown.urlKey, at: k, longestEffectiveRange: &rr, in: all); hi = NSMaxRange(rr)
        }
        while true {                                   // back
            var k = lo - 1
            while brk(k) { k -= 1 }
            guard k < lo - 1, url(k) == u else { break }
            var rr = NSRange(); _ = st.attribute(ChatMarkdown.urlKey, at: k, longestEffectiveRange: &rr, in: all); lo = rr.location
        }
        return chatClean(ns.substring(with: NSRange(location: lo, length: hi - lo)))
    }
    /// 12 4.10: リンクを開く (a link that opens), リンクをコピー (any link), コピー (text selected), then the checked
    /// リンクを開く前に確かめる
    func linkMenu(_ tv: NSTextView, at i: Int) -> NSMenu {
        let m = NSMenu(); m.autoenablesItems = false
        func item(_ title: String, _ run: @escaping () -> Void) -> NSMenuItem {
            let a = ChatMenuAction(run)
            let it = NSMenuItem(title: title, action: #selector(ChatMenuAction.fire(_:)), keyEquivalent: "")
            it.target = a; it.representedObject = a
            m.addItem(it); return it
        }
        let st = tv.textStorage
        let u = (st != nil && i >= 0 && i < st!.length) ? st!.attribute(ChatMarkdown.urlKey, at: i, effectiveRange: nil) as? URL : nil
        if let u {
            if ChatMarkdown.openable(u) {
                let shown = Self.linkText(tv, at: i)
                _ = item(ChatText.menuOpenLink) { [weak self] in self?.c?.chatLinkPressed(u, shown: shown) }
            }
            _ = item(ChatText.menuCopyLink) { chatCopy("link", u.absoluteString) }
        }
        let sel = tv.selectedRange()
        if sel.length > 0 {
            let s = chatBubbleCopyText(tv)              // J2g: without the images' attachment characters
            _ = item(ChatText.menuCopy) { chatCopy("selection", s) }
        }
        if !m.items.isEmpty { m.addItem(.separator()) }
        let ask = item(ChatText.menuAskFirst) { [weak self] in
            self?.c?.prefs.update { $0.chatLinksOpenWithoutAsking.toggle() }
        }
        ask.state = (c?.prefs.p.chatLinksOpenWithoutAsking ?? false) ? .off : .on
        return m
    }
}

extension MainController {
    /// 12 4.9: what opens a link (the default browser); a scenario puts its own in (nothing is opened there)
    static var chatOpenURL: (URL) -> Void = { u in
        if scenarioRunning { say("CHAT open url=\(jsonString(u.absoluteString))"); return }   // a scenario opens nothing
        _ = NSWorkspace.shared.open(u)
    }

    /// 12 4.9: a link pressed, from the bubble or its menu: http and https only; asked first unless the user chose not to
    func chatLinkPressed(_ u: URL, shown: String) {
        guard ChatMarkdown.openable(u) else { return }
        if prefs.p.chatLinksOpenWithoutAsking { Self.chatOpenURL(u); return }
        let box = NSMutableAttributedString(string: u.absoluteString, attributes: [.font: Fonts.code, .foregroundColor: Pal.fg])
        // J1b: the host where URLComponents finds it (not where its letters first come: "https://a.example@b.example/")
        if let cs = URLComponents(string: u.absoluteString), cs.string == u.absoluteString, let r = cs.rangeOfHost, !r.isEmpty {
            box.addAttribute(.font, value: Fonts.codeBold, range: NSRange(r, in: u.absoluteString))
        }
        // J1e: the link's whole text decides, each part between its breaks compared ("github.com" of "github.com⏎x")
        let differs = ChatMarkdown.breakParts(shown).contains { ChatMarkdown.hostDiffers(shown: $0, url: u) }
        let lines = differs ? [VConfirm.Line(tone: .warn, text: ChatText.linkDiffers)] : []
        let v = VConfirm(VConfirm.Model(verb: "link", mode: "run", warn: [], bad: "", title: ChatText.linkAsk, fields: [],
                                        lines: lines, boxLabel: ChatText.linkTo, box: box, footnote: "", primary: ChatText.linkOpen,
                                        copy: nil, cancel: ChatText.linkCancel, hint: KeyHints.dialogLink, canPick: false,
                                        check: ChatText.linkNoAsk, focusPrimary: true))
        v.onPrimary = { [weak self, weak v] in
            guard let self, let v else { return }
            if v.checked { self.prefs.update { $0.chatLinksOpenWithoutAsking = true } }
            self.closeConfirm()
            Self.chatOpenURL(u)
        }
        v.onCancel = { [weak self] in self?.closeConfirm() }
        presentConfirm(v)
    }
}
