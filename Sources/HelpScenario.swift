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
        // 15.11: in vim, a still of the status bar while Space waits (its longest line: the board's page, at 1440)
        let waiting = { [self] in
            guard keymap.preset == .vim else { done(); return }
            c.window.setContentSize(NSSize(width: 1440, height: 900)); c.layoutRoot()
            specOpen(cfg.str("VERIFY.spec"), line: nil)
            key(" ", code: 49); key("b")                // vOpenBoard's g begins a sequence in vim
            vWait({ self.vLoaded() }) { [self] in
                key(" ", code: 49)
                let l = c.status.label
                // the label draws inside 2 points at each side; the review's page has the most keys after Space
                var inp = KeyInput(keymap)
                _ = KeyFake.key(" ", code: 49).map { inp.handle($0, .page(.code, .review), busy: false, at: 0) }
                let fits = { (a: NSAttributedString) in a.size().width <= l.bounds.width - 4 }
                say("VHELP waiting fits=\(fits(l.attributedStringValue)) review=\(inp.waiting.map { fits(MainController.waitingLine($0)) } ?? false) " + l.stringValue)
                shot("VHELP-waiting") { self.key("\u{1b}", code: 53); done() }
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
