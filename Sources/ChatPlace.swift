import AppKit

// MARK: - 12 12 (I9, P5): the place selected, put into the chat's input as words (chat.addPlace)

/// 12 12: the band's note after a refused chat.addPlace (the notice of the reason the context dropped the place, the
/// nothing-to-add words or the too-long refusal); it goes when the page next moves, as vForeignNote does, and when
/// chat.addPlace is pressed again
nonisolated(unsafe) var vChatPlaceNote: String?

extension ChatText {
    static let noPlace = "足せる場所がありません"

    /// 12 12.3: the refusal's words when nothing is left: the notice of the reason the context dropped it (drop), else
    /// noPlace. Not the first notice: one about the checkout ("…場所を添えた") may come first and adds nothing here
    static func placeRefusal(_ x: ChatContext) -> String {
        let why: [String: [String]] = ["badroot": [badRootNote], "secret": [secretNote], "badname": [badNameNote],
                                       "outside": [outsideNote, changeOutsideNote]]
        return x.notices.first { (why[x.drop] ?? []).contains($0) } ?? noPlace
    }

    /// 12 12.2: the words put in for x: "<name>（<rel>:<a>〜<b>）", "<name>（<rel>）", "<rel>:<a>", "<rel>", or the name
    /// alone when no file line passed the checks; nil when nothing is left (no file, no name). The name is the part's,
    /// else the spec item's; one hidden by the checks (hiddenName) is left out. The first file line only.
    static func place(_ x: ChatContext) -> String? {
        guard x.root != nil else { return nil }
        let name = [x.partName, x.itemTitle].compactMap { $0 }.first { $0 != hiddenName }
        let file = x.files.first.map { f -> String in
            f.a == 0 ? f.rel : f.b > f.a ? "\(f.rel):\(f.a)〜\(f.b)" : "\(f.rel):\(f.a)"
        }
        switch (name, file) {
        case let (n?, f?): return "\(n)（\(f)）"
        case let (n?, nil): return n
        case let (nil, f?): return f
        default: return nil
        }
    }
}

extension MainController {
    /// 12 12 (chat.addPlace): the place selected on this page, as chatContext() makes it (its checks), put into the chat's
    /// input at its insertion point; one undo step of the input. The panel is opened when it is closed; the focus stays
    /// where it is. A refusal beeps, says why on the band and leaves the input as it was. I9b: pressed by a mouse's
    /// button (at: where it was pressed, the window's points), the place under the pointer there in place of the
    /// selection (chatPointed), through the same checks; nothing under it to add: refused with chatPlaceNoPointer
    func chatAddPlace(at: NSPoint? = nil) {
        if vChatPlaceNote != nil { vChatPlaceNote = nil; updateStatus() }     // an earlier refusal's note goes
        // 12 12.3: the band alone (a new session's band in a low panel) hides the input: nothing put where it is not seen
        if chatOpen && chat.bandOnly { chatPlaceRefused(VText.chatPlaceHidden); return }
        var pt: ChatPoint?
        if let at {
            guard let p = chatPointed(at) else { chatPlaceRefused(VText.chatPlaceNoPointer); return }
            pt = p
        }
        let x = chatContext(pt, forPlace: true)
        guard let words = ChatText.place(x) else { chatPlaceRefused(ChatText.placeRefusal(x)); return }
        // I9b: the block a send attaches is the page's (its selection's), not the one under the pointer
        let block = pt == nil ? x : chatContext()
        let t = chat.input
        let ns = t.string as NSString
        let at = NSMaxRange(t.selectedRange())
        // a blank before it unless it starts a line or follows a blank or "（"
        let prev = at > 0 ? ns.substring(with: NSRange(location: at - 1, length: 1)) : ""
        let lead = prev.isEmpty || prev == "（" || prev.rangeOfCharacter(from: .whitespacesAndNewlines) != nil ? "" : " "
        let add = lead + words
        let body = ns.replacingCharacters(in: NSRange(location: at, length: 0), with: add)
        // 12 2.4: G's too-long, counted as the send counts it (the attached block's share taken off the cap); its own
        // function, so a tag or a control character already in the input does not pass it (chatTextRefusal returns those first)
        if let r = chatTooLong(body: body, ctx: block) {
            chatPlaceRefused(ChatText.refusal("too-long", chars: r.chars, cap: r.cap)); return
        }
        if !chatOpen { toggleChat(focusInput: false) }
        // one step of the input's undo: not run together with the typing before it, nor with what comes after
        let range = NSRange(location: at, length: 0)
        t.breakUndoCoalescing()
        guard t.shouldChangeText(in: range, replacementString: add) else { appBeep(); return }
        // with the input's typing attributes: an empty input has no characters to take the font and colour from
        t.textStorage?.replaceCharacters(in: range, with: NSAttributedString(string: add, attributes: t.typingAttributes))
        t.didChangeText()
        t.setSelectedRange(NSRange(location: at + (add as NSString).length, length: 0))
        t.breakUndoCoalescing()
        chatPlaceLast = NSRange(location: at, length: (add as NSString).length)
        chatPlaces += 1
    }

    /// 12 12 (I9b): what is under the pointer at pw (the window's points) that chat.addPlace takes, nothing selected,
    /// focused or opened: a part or an item of the canvas (SpecCanvas.pointed), the lines of a file or a diff page (the
    /// selection's when the line is in it, else that line; a line of no file line, as a removed line or a heading, is
    /// nothing, and so is the space below the last line; the line number's column is its line), a file's row of the left
    /// list (the tree's, git's, the changes', an untracked file's). Anything else (the chat panel, the tab strip, the
    /// rail, a review's page (I9c), a folder's or a screen's row, an untracked folder's, a heading's tab): nil
    func chatPointed(_ pw: NSPoint) -> ChatPoint? {
        guard let cv = window.contentView, let sv = cv.superview, let v = cv.hitTest(sv.convert(pw, from: nil)) else { return nil }
        if v.isDescendant(of: chat) || v.isDescendant(of: code.tabStrip) || v.isDescendant(of: feed.view) { return nil }   // I10: the feed's
        if v.isDescendant(of: code.spec.canvas) {
            // I9c: a review's page is drawn on the canvas too, but what it adds is its selected card's (reviewLocation),
            // not one a button points at: nothing
            if code.current?.isReviewTab == true { return nil }
            return code.spec.canvas.pointed(pw)
        }
        // the line numbers' column takes no hit itself (Gutter.hitTest): the code pane under it, in the column's frame
        let inGutter = v === code && !code.gutter.isHidden && code.gutter.frame.contains(code.convert(pw, from: nil))
        if v.isDescendant(of: code.scroll) || inGutter {
            guard let d = code.current, d.visual == nil, !d.noPath, !d.rel.isEmpty, !d.fileLine.isEmpty else { return nil }
            switch d.view { case .file, .diff: break; default: return nil }
            // the layout fragment (TextKit 2, as lineFrames: the text view's layoutManager is never asked, which would
            // turn it to TextKit 1) at the point's height, x left out (the line numbers' column is its line); below the
            // last line there is none
            let t = code.text
            let y = t.convert(pw, from: nil).y - t.textContainerOrigin.y
            guard y >= 0, let f = t.tlm.textLayoutFragment(for: CGPoint(x: 0, y: y)),
                  y >= f.layoutFragmentFrame.minY, y < f.layoutFragmentFrame.maxY else { return nil }
            let l = d.lineIndex(forOffset: t.tcs.offset(from: t.tcs.documentRange.location, to: f.rangeInElement.location))
            guard l < d.fileLine.count, d.fileLine[l] > 0 else { return nil }
            // in the selection: the file line is in the range chatSelectedLines counts (⇧Y's lines)
            let n = Int(d.fileLine[l])
            let (a, b) = chatSelectedLines(d)
            return a > 0 && a <= n && n <= b ? .lines(a, b) : .lines(n, n)
        }
        if v.isDescendant(of: nav.outline) {
            let o = nav.outline
            let row = o.row(at: o.convert(pw, from: nil))
            guard row >= 0, let it = o.item(atRow: row) as? NavItem, let rel = it.rel, !rel.hasSuffix("/") else { return nil }
            switch it.k { case .file, .gitFile, .change, .untracked: return .file(rel); default: return nil }
        }
        return nil
    }

    func chatPlaceRefused(_ note: String) {
        chatPlaceRefusals += 1
        appBeep()
        vChatPlaceNote = note
        updateStatus()
    }
}
