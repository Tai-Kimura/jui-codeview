import AppKit

// MARK: - the canned lines chosen by a direction (12 14, I12, P12): chat.wheel held

/// The cards' places and the choice by direction (12 14.2, 14.3), apart from the view so that a test reads them
enum ChatWheelLayout {
    /// from the centre to the up and down cards' centres
    static let reach: CGFloat = 96
    /// from the centre to the near side of the left, right and up-right cards (the narrowest at reach, as up and down)
    static let side: CGFloat = 36
    /// the up-right card's centre above the centre
    static let rise: CGFloat = 68
    /// nothing is chosen nearer than this to where the press began
    static let deadZone: CGFloat = 24
    static let cardH: CGFloat = 28
    static let minW: CGFloat = 120, maxW: CGFloat = 260
    /// the directions of the cards in G's order: up, right, down, left, up-right (as the 8 sectors of 45°, counted
    /// anticlockwise from the right: 0 right, 1 up-right, 2 up, 4 left, 6 down)
    static let sectors = [2, 0, 6, 4, 1]

    /// a card's width for its text (Fonts.ui, 10 pt each side), between minW and maxW
    static func width(_ s: String) -> CGFloat {
        let w = ceil(NSAttributedString(string: s, attributes: [.font: Fonts.ui]).size().width) + 20
        return min(max(w, minW), maxW)
    }
    /// the cards' rectangles around c (y down): up and down with their centres reach above and below; left, right
    /// and up-right with their near sides side away (up-right's centre rise above), so that no width makes two meet;
    /// the whole set pushed back inside bounds as one (their places to one another kept)
    static func cards(center c: NSPoint, widths: [CGFloat], in bounds: NSRect) -> [NSRect] {
        place(center: c, widths: widths, in: bounds).rects
    }
    /// the cards as cards(center:widths:in:) places them, and the centre moved with them (the centre of the choice
    /// by direction, 14.3)
    static func place(center c: NSPoint, widths: [CGFloat], in bounds: NSRect) -> (rects: [NSRect], center: NSPoint) {
        var rs: [NSRect] = []
        let h = cardH / 2
        for (i, w) in widths.prefix(sectors.count).enumerated() {
            let r: NSRect
            switch sectors[i] {
            case 2: r = NSRect(x: c.x - w / 2, y: c.y - reach - h, width: w, height: cardH)          // up
            case 6: r = NSRect(x: c.x - w / 2, y: c.y + reach - h, width: w, height: cardH)          // down
            case 0: r = NSRect(x: c.x + side, y: c.y - h, width: w, height: cardH)                   // right
            case 4: r = NSRect(x: c.x - side - w, y: c.y - h, width: w, height: cardH)               // left
            default: r = NSRect(x: c.x + side, y: c.y - rise - h, width: w, height: cardH)           // up-right
            }
            rs.append(NSRect(x: r.minX.rounded(), y: r.minY.rounded(), width: w, height: cardH))
        }
        guard let first = rs.first else { return (rs, c) }
        let all = rs.dropFirst().reduce(first) { $0.union($1) }
        let inner = bounds.insetBy(dx: 4, dy: 4)
        var dx: CGFloat = 0, dy: CGFloat = 0
        if all.minX < inner.minX { dx = inner.minX - all.minX } else if all.maxX > inner.maxX { dx = max(inner.maxX - all.maxX, inner.minX - all.minX) }
        if all.minY < inner.minY { dy = inner.minY - all.minY } else if all.maxY > inner.maxY { dy = max(inner.maxY - all.maxY, inner.minY - all.minY) }
        return (rs.map { $0.offsetBy(dx: dx, dy: dy) }, NSPoint(x: c.x + dx, y: c.y + dy))
    }
    /// the card chosen with the pointer at p (y down; 12 14.3): none within deadZone of start, where the press began;
    /// else the card drawn under p; else the card in p's 45° sector from center (the centre moved with the cards),
    /// none where no card is
    static func pick(_ p: NSPoint, start: NSPoint, center: NSPoint, rects: [NSRect]) -> Int? {
        guard hypot(p.x - start.x, p.y - start.y) >= deadZone else { return nil }
        if let i = rects.firstIndex(where: { $0.contains(p) }) { return i }
        let a = atan2(-(p.y - center.y), p.x - center.x)
        let s = (Int((a / (.pi / 4)).rounded()) % 8 + 8) % 8
        return sectors.prefix(rects.count).firstIndex(of: s)
    }
}

/// what chat.wheel holds while it is up (12 14)
struct ChatWheel {
    var start: NSPoint                 // where the press began, in the root's points (y down)
    var lines: [String]                // G's canned lines of the place selected when it began
    var ctx: ChatContext               // that place (another selection ends it)
    var sel: Int?
    var opened: Bool                   // the panel was opened by it (closed again when nothing is sent)
    var place: KeyPlace?               // the key or the button held (its own presses are not another key)
    var rects: [NSRect]                // the cards as drawn (root's points)
    var center: NSPoint                // start moved with the cards when they were pushed inside the window
}

/// The cards: square cards with G's canned buttons' colours, the chosen one in Pal.accent with white words. No
/// ring, no circle and nothing drawn at the centre (the requester's rule). It takes no clicks
final class ChatWheelView: NSView {
    var lines: [String] = []
    var rects: [NSRect] = []
    private(set) var sel: Int?
    /// times drawn again for a change of the card chosen (a scenario reads it)
    private(set) var draws = 0
    /// the card chosen; drawn again only when it changes (12 14.3)
    func choose(_ s: Int?) { guard s != sel else { return }; sel = s; draws += 1; needsDisplay = true }
    /// new cards, none chosen (not a change of the card chosen)
    func show(_ lines: [String], _ rects: [NSRect]) { self.lines = lines; self.rects = rects; sel = nil; needsDisplay = true }
    override var isFlipped: Bool { true }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override func draw(_ dirty: NSRect) {
        // the card chosen last, over the others
        let order = rects.indices.filter { $0 != sel && $0 < lines.count } + (sel.map { [$0] } ?? [])
        for i in order where i < rects.count {
            let r = rects[i]
            let on = i == sel
            let p = NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1), xRadius: 6, yRadius: 6)
            (on ? Pal.accent : Pal.bgCur).setFill(); p.fill()
            // a 1 pt line apart from the board under it (the chosen one in its colour alone)
            if !on { Pal.chromeLine.setStroke(); p.lineWidth = 1; p.stroke() }
            let ps = NSMutableParagraphStyle(); ps.lineBreakMode = .byTruncatingTail
            let a = NSAttributedString(string: lines[i], attributes: [.font: Fonts.ui, .foregroundColor: on ? NSColor.white : Pal.fg, .paragraphStyle: ps])
            let h = ceil(a.size().height)
            a.draw(with: NSRect(x: r.minX + 10, y: r.minY + (r.height - h) / 2, width: r.width - 20, height: h),
                   options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
    }
    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }
}

extension MainController {
    /// 12 14.1: chat.wheel's press (HOLD down). Not in a field, a list, a window or an overlay (the key input holds
    /// only on the page). The panel opened without the focus when closed (as chat.addPlace); then G's refusals
    /// before a send: one of them, no cards, a beep and its words on the band (the panel closed again)
    func chatWheelBegin() {
        guard chatWheel == nil else { return }
        // 03 15.3: like any other action, the press ends a run of ⇧W ⇧S first, opening what the list stopped on, so
        // the cards come up on that page (I12g)
        fileStepInterrupt(keep: true)
        let opened = !chatOpen
        if opened { toggleChat(focusInput: false) } else { chatRefresh() }
        let shown = chat.shown
        let lines = ChatText.canned(shown.canned)
        let longest = lines.max { $0.unicodeScalars.count < $1.unicodeScalars.count } ?? ""
        var why: String?
        if let r = chatTextRefusal(body: ChatText.cannedBody(longest), ctx: shown, id: chat.nextId, sessionId: nil) {
            why = ChatText.refusal(r.code, chars: r.chars, cap: r.cap, bytes: r.bytes)
        } else if let b = chatSendBlock() {
            why = ChatText.refusal(b.code, target: b.target)
        }
        if let why {
            if opened { toggleChat() }
            chatWheelBeep()
            chatWheelNote = why
            updateStatus()
            return
        }
        let p0 = root.convert(chatWheelPointer() ?? code.convert(NSPoint(x: code.bounds.midX, y: code.bounds.midY), to: nil), from: nil)
        let start = NSPoint(x: p0.x.rounded(), y: p0.y.rounded())
        let placed = ChatWheelLayout.place(center: start, widths: lines.map(ChatWheelLayout.width), in: root.bounds)
        chatWheel = ChatWheel(start: start, lines: lines, ctx: shown, sel: nil, opened: opened,
                              place: lastInputEvent.flatMap { KeyMap.freshPress($0) }, rects: placed.rects, center: placed.center)
        let v = chatWheelView
        v.frame = root.bounds
        v.show(lines, placed.rects)
        root.addSubview(v)                              // on top of the rest
        chatWheelMoves = window.acceptsMouseMovedEvents
        window.acceptsMouseMovedEvents = true
        chatWheelNote = KeyHints.statusChatWheel
        updateStatus()
    }

    /// 12 14.3: the pointer moved (the window's mouseMoved and drags): the card under it, else in its direction,
    /// drawn again only when the card chosen changes
    func chatWheelMoved(to windowPoint: NSPoint) {
        guard var w = chatWheel else { return }
        let p = root.convert(windowPoint, from: nil)
        let s = ChatWheelLayout.pick(p, start: w.start, center: w.center, rects: w.rects)
        guard s != w.sel else { return }
        w.sel = s
        chatWheel = w
        chatWheelView.choose(s)
    }

    /// 12 14.4, 14.5: the end. send: the release (HOLD up): the card chosen goes by G's canned button's way; nothing
    /// chosen, nothing sent and no beep. Else (a cancel, Esc, another key, a click, the page moved) nothing is sent.
    /// Nothing sent: the panel it opened is closed again, but for a click (keepPanel: the click lands on what was
    /// shown). The input's text is not touched
    func chatWheelEnd(send: Bool, keepPanel: Bool = false) {
        guard let w = chatWheel else { return }
        chatWheel = nil                                 // first: what follows may move the page (chatRefresh)
        chatWheelView.removeFromSuperview()
        window.acceptsMouseMovedEvents = chatWheelMoves
        chatWheelNote = nil
        if send, let i = w.sel, w.lines.indices.contains(i) {
            chatTrySend(body: ChatText.cannedBody(w.lines[i]), canned: i)
        } else if w.opened && chatOpen && !keepPanel {
            toggleChat()
        }
        updateStatus()
    }

    /// 12 14.5: a fresh press while the cards are up (not the held key's own): the cards close unsent first. Esc (or
    /// another key of input.cancel: 03 15.12) is not handed on (true: taken); any other key's press goes on to its action. A click, and a mouse's other button
    /// (I12k), keeps the panel the press opened: on a card drawn it is taken (true; its release too, chatWheelEatUp),
    /// so that nothing under the card (the panel's send or canned buttons, the place a button adds) gets it; elsewhere
    /// a click goes on to the view under the pointer after this, a button to its own action
    func chatWheelPress(_ e: NSEvent) -> Bool {
        guard let w = chatWheel else { return false }
        if e.type == .leftMouseDown || e.type == .rightMouseDown { return chatWheelClick(e, w) }
        guard let p = KeyMap.freshPress(e), p != w.place else { return false }
        if e.type == .otherMouseDown { return chatWheelClick(e, w) }
        chatWheelEnd(send: false)
        return keymap.givesUp(e)
    }

    /// 12 14.5 (I12g, I12h): the button 3 the tab strip takes, with the cards up: they close unsent as a click does
    func chatWheelStripPress(_ e: NSEvent) -> Bool {
        guard let w = chatWheel else { return false }
        return chatWheelClick(e, w)
    }

    /// a mouse's press with the cards up: they close unsent, the panel kept; on a card drawn it is taken (true; its
    /// release too, chatWheelEatUp), off the cards it goes on
    private func chatWheelClick(_ e: NSEvent, _ w: ChatWheel) -> Bool {
        let onCard = w.rects.contains { $0.contains(root.convert(e.locationInWindow, from: nil)) }
        chatWheelEnd(send: false, keepPanel: true)
        if onCard { chatWheelEatUp.insert(MainController.eatKey(e)) }
        return onCard
    }

    /// 12 14.5: the place selected, the page or the tab changed while the cards are up: they close unsent
    func chatWheelCheck() {
        guard let w = chatWheel else { return }
        if !chatSameContext(shown: w.ctx, now: chatContext()) { chatWheelEnd(send: false) }
    }

    /// where the pointer is, in the window's points, when it is over the window's content (a scenario puts its own;
    /// a scenario that put none gets nil and a line that turns its test red: the real pointer is not read)
    func chatWheelPointer() -> NSPoint? {
        if let f = chatWheelPointerFake { return f() }
        if scenarioRunning { say("VWHEEL no pointer placed"); return nil }
        let p = window.mouseLocationOutsideOfEventStream
        guard let cv = window.contentView, cv.bounds.contains(cv.convert(p, from: nil)) else { return nil }
        return p
    }
    func chatWheelBeep() { chatWheelBeeps += 1; appBeep() }
}
