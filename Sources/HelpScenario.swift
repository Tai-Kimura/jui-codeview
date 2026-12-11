import AppKit

// later-c C3 (09 V2-46): the key list (?) at 1440 x 900 and 1920 x 972 points (fps), and at 1440 x 900 with classic's
// keys: one still each, and a line each of the descriptions' column as laid out (not from the text system's layout:
// the rows' paragraph styles, and the keys' widths measured in the font the body gives them)
extension Scenario {
    func vHelp(_ done: @escaping () -> Void) {
        let classic = ProcessInfo.processInfo.environment["VHELP_CLASSIC"] == "1"
        func at(_ w: CGFloat, _ h: CGFloat, _ then: @escaping () -> Void) {
            c.window.setContentSize(NSSize(width: w, height: h))
            c.layoutRoot()
            c.openHelp()
            let tag = (classic ? "classic-" : "") + "\(Int(w))x\(Int(h))"
            say("VHELP \(tag) " + helpColumnLine())
            shot("VHELP-\(tag)") {
                self.c.closeOverlay()
                then()
            }
        }
        // 15.11, 15.12: in vim, emacs and wordstar, a still of the status bar while Space, Ctrl-C or Ctrl-O waits (each
        // one's longest line: the board's page, at 1440)
        let firsts: [KeyPreset: (String, UInt16, KeyMods)] = [.vim: (" ", 49, []), .emacs: ("c", 8, .ctrl), .wordstar: ("o", 31, .ctrl)]
        let waiting = { [self] in
            guard let (ch, code, mods) = firsts[keymap.preset] else { done(); return }
            let first = { [self] in key(ch, code: code, mods: mods.contains(.ctrl) ? .control : []) }
            c.window.setContentSize(NSSize(width: 1440, height: 900)); c.layoutRoot()
            specOpen(cfg.str("VERIFY.spec"), line: nil)
            first(); key("b")                           // vOpenBoard's g begins a sequence in vim, and is none of emacs's
            vWait({ self.vLoaded() }) { [self] in
                first()
                let l = c.status.label, full = c.input.waiting.map { MainController.waitingLine($0) } ?? NSAttributedString()
                let early = c.seqBand.superview != nil || l.attributedStringValue != full || (c.seqTimer?.fireDate.timeIntervalSinceNow ?? 1) < 0.25
                // the label draws inside 2 points at each side; the review's page has the most keys after it
                var inp = KeyInput(keymap)
                _ = KeyFake.key(ch, code: code, mods).map { inp.handle($0, .page(.code, .review), busy: false, at: 0) }
                let fits = { (a: NSAttributedString) in a.size().width <= l.bounds.width - 4 }
                // 15.12: a line the bar has no room for: its keys over it, in how many rows (0: none), each whole in the
                // window; the review's too. Not there before 0.4 s (the bar has the whole line, as far as it goes), then the
                // bar without the keys; gone with the sequence
                let w = c.root.bounds.width, band = c.seqBand
                let whole = { () -> Bool in zip(band.items, band.places(w)).allSatisfy { $1.x + $0.size().width <= w - SeqBand.side } }
                vWait({ self.c.seqTimer == nil }) { [self] in
                    let up = band.superview != nil, n = up ? band.rows(w) : 0, ok = whole()
                    let over = !up || abs(band.frame.maxY - c.status.frame.minY) < 0.5
                    let keys = band.items
                    if up, let r = inp.waiting { band.items = MainController.waitingItems(r) }
                    let review = up ? band.rows(w) : 0, okReview = whole()
                    band.items = keys
                    say("VHELP waiting fits=\(fits(full)) review=\(inp.waiting.map { fits(MainController.waitingLine($0)) } ?? false)"
                        + " band=\(n),\(review) whole=\(ok && okReview && over) early=\(early) " + l.stringValue + (up ? " | " + keys.map(\.string).joined(separator: "   ") : ""))
                    shot("VHELP-waiting") { [self] in
                        key("\u{1b}", code: 53); say("VHELP given up band=\(band.superview != nil)")
                        // the key list in a window lower than its rows: scrolled to its end and back
                        c.window.setContentSize(NSSize(width: 1100, height: 620)); c.layoutRoot(); c.openHelp()
                        guard let o = c.overlay else { done(); return }
                        o.layoutSubtreeIfNeeded()
                        let over = o.bodyOver, inside = o.frame.maxY <= c.root.bounds.height
                        for _ in 0..<60 { key("j") }
                        let end = o.bodyScroll
                        shot("VHELP-low") { [self] in
                            for _ in 0..<60 { key("k") }
                            say("VHELP low over=\(over > 0) inside=\(inside) end=\(end == over) top=\(o.bodyScroll == 0) " + o.hint.stringValue)
                            key("\u{1b}", code: 53)
                            // the window's size changed under the list: as if it were opened there
                            let state = { [self] () -> String in c.overlay.map { "\(Int($0.contentHeight)) \(Int($0.bodyOver)) \($0.hint.stringValue)" } ?? "-" }
                            let size = { [self] (w: CGFloat, h: CGFloat) in c.window.setContentSize(NSSize(width: w, height: h)); c.layoutRoot() }
                            size(1440, 900); c.openHelp(); let wide = state()
                            size(1000, 620); let narrowed = state(); c.closeOverlay(); c.openHelp(); let narrow = state()
                            size(1440, 900); let widened = state(); c.closeOverlay()
                            say("VHELP resized narrow=\(narrowed == narrow) wide=\(widened == wide) other=\(narrow != wide)")
                            done()
                        }
                    }
                }
            }
        }
        if classic { at(1440, 900) { done() } } else { at(1440, 900) { at(1920, 972) { waiting() } } }
    }

    /// rows: the key rows (each "keys<tab>description" line of the body); col: the tab stop of the rows' paragraph
    /// style; keysMax: the widest keys, measured in the font the body sets on them; tab and indent: the rows whose tab
    /// stop and hanging indent are that column; fits: the rows whose keys end before it; width: the body's width
    func helpColumnLine() -> String {
        guard let o = c.overlay, let t = o.bodyText else { return "no list" }
        let s = t.string as NSString
        var rows = 0, tab = 0, indent = 0, fits = 0
        var col: CGFloat = -1, keysMax: CGFloat = 0
        s.enumerateSubstrings(in: NSRange(location: 0, length: s.length), options: [.byParagraphs]) { line, r, _, _ in
            guard let line, let ti = line.firstIndex(of: "\t") else { return }
            rows += 1
            let keys = String(line[..<ti])
            let font = t.attribute(.font, at: r.location, effectiveRange: nil) as? NSFont ?? NSFont.systemFont(ofSize: 1)
            let kw = NSAttributedString(string: keys, attributes: [.font: font]).size().width
            keysMax = max(keysMax, kw)
            guard let ps = t.attribute(.paragraphStyle, at: r.location, effectiveRange: nil) as? NSParagraphStyle,
                  ps.tabStops.count == 1 else { return }
            let stop = ps.tabStops[0].location
            if col < 0 { col = stop }
            if stop == col { tab += 1 }
            if ps.headIndent == col { indent += 1 }
            if kw < col { fits += 1 }
        }
        return "rows=\(rows) col=\(Int(col)) keysMax=\(Int(ceil(keysMax))) tab=\(tab) indent=\(indent) fits=\(fits) width=\(Int(o.frame.width - 32))"
    }
}
