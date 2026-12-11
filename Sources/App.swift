import AppKit

// MARK: - options

struct Options {
    var roots: [String] = []
    var project: String?
    var scenario: String?
    var shotDir = ""
    var stateDir = Viz.expand("~/.local/state/jui-codeview")
    var day: Date?
    var seen: Date?
    var appearance: String?
    var assumeFrontmost = false
    var noViz = false
    var scenarioConfig = ScenarioConfig()
    var waitTimeout = 60
    var verifyDir: String?
    var resultsDir: String?
    var transcriptsDir: String?      // --transcripts-dir: where transcripts are read (tests)
    var stateDirGiven = false        // --state-dir was given (review.json then lives there; 04 9.2)
    var noActions = false            // --no-actions: no sending, no merging (05)
    var keysPath: String?            // --keys FILE: the key settings (03 3.5.6; else <state-dir>/keys.json, not in a scenario)
    static func parse() -> Options {
        var o = Options()
        var a = Array(CommandLine.arguments.dropFirst())
        while !a.isEmpty {
            let k = a.removeFirst()
            func v() -> String { a.isEmpty ? "" : a.removeFirst() }
            switch k {
            case "--roots": o.roots = v().split(separator: ",").map { Viz.expand(String($0)) }
            case "--project": o.project = v()
            case "--scenario": o.scenario = v()
            case "--shots": o.shotDir = v()
            case "--state-dir": o.stateDir = v(); o.stateDirGiven = true
            case "--keys": o.keysPath = Viz.expand(v())
            case "--transcripts-dir": o.transcriptsDir = Viz.expand(v())
            case "--no-actions": o.noActions = true
            case "--verify-dir": o.verifyDir = Viz.expand(v())
            case "--results-dir": o.resultsDir = Viz.expand(v())
            case "--day": o.day = ISO8601DateFormatter().date(from: v() + "T00:00:00+09:00")
            case "--seen": o.seen = ISO8601DateFormatter().date(from: v())
            case "--appearance": o.appearance = v()
            case "--assume-frontmost": o.assumeFrontmost = true
            case "--no-viz": o.noViz = true
            case "--scenario-config": o.scenarioConfig = ScenarioConfig(path: Viz.expand(v()))
            case "--wait-timeout": o.waitTimeout = Int(v()) ?? 60
            default: if !k.hasPrefix("-") { o.roots.append(Viz.expand(k)) }
            }
        }
        // the scenario config also names the project and the "seen" time; flags given on the command line win
        let sc = o.scenarioConfig
        if o.project == nil, !sc.str("project").isEmpty { o.project = sc.str("project") }
        if o.seen == nil, !sc.str("seen").isEmpty { o.seen = ISO8601DateFormatter().date(from: sc.str("seen")) }
        if o.day == nil, !sc.str("day").isEmpty { o.day = ISO8601DateFormatter().date(from: sc.str("day") + "T00:00:00+09:00") }
        return o
    }
}

enum Mode: Int { case tree = 0, screens = 1, changes = 2 }
enum Focus { case nav, code, rail, chat }      // chat: the chat panel's input (12 5.1)
/// what e (open in the editor) does (MainController.editorPlan): refused (another project's tab, 12 2.1), a beep,
/// nothing, or the editor started with these arguments
enum EditorPlan: Equatable { case refused, beep, none, run(String, [String]) }
/// 11 5m: one attention.next: the place it went to (n of total), whether it went round to the first, or a beep
struct AttnResult { var n = 0, total = 0, wrap = false, beep = false }

// MARK: - window: one window, bare keys routed to the controller

/// whether the window's first responder is a field with a text being composed (an input method's marked text; 12 5.2
/// 4-1, 03 15.5): the one place that asks it (the window's entry, the chat's input and the scenarios)
func composing(_ w: NSWindow) -> Bool { (w.firstResponder as? NSTextView)?.hasMarkedText() == true }

/// 03 15.5: the window's one door to the key input: key presses and releases and the mouse's buttons go to it first
/// (taken: not handed on); the modifiers' changes are shown to it and handed on (the board's ⌘ reads them too).
/// I2c: a text being composed in a field (an input method's marked text) keeps its key presses (not the releases;
/// I2d) and (I9c) the mouse's buttons' presses (nothing acts, no beep; handed on); a button's press acts only while
/// CodeView is in front, the wheel's press over the tab strip is the strip's; a button's release goes to the key input
/// first (a press begun off the strip ends there), then on. I11c: while the key input holds a button's press, AppKit
/// never saw it, so the moves with the button held reach no view: they go to the board's canvas (dragsToBoard). I12i:
/// while chat.wheel's cards are up, otherMouseDragged chooses a card (chatWheelMoved) and does not go to the board
final class MainWindow: NSWindow {
    weak var controller: MainController?
    /// the mouse's presses and releases (left, right, the other buttons) handed on to AppKit (a scenario reads it: 12 14.6)
    private(set) var clicksPassed = 0
    override func sendEvent(_ e: NSEvent) {
        // 03 15.3: a mouse press ends a run of ⇧W ⇧S or of ↑↓ in the list (what the list stopped on and did not open
        // yet stays unopened), before the key input acts on it, and before a click on a row opens it (I3b); a button's
        // press that steps the list goes on with the run, as the keys do (I2j, I3b)
        if e.type == .leftMouseDown || e.type == .rightMouseDown || e.type == .otherMouseDown && controller?.buttonSteps(e) != true {
            controller?.fileStepInterrupt(keep: false)
        }
        let lookPress = followDoor(e)
        // 03 15.11: a mouse's press gives a waiting sequence up, then acts as ever (after followDoor, which keeps the
        // follow's word that came while it waited)
        if e.type == .leftMouseDown || e.type == .rightMouseDown || e.type == .otherMouseDown { controller?.endSequence("mouse") }
        // 15.12: a click after a search: find.forward opens the window again (the other buttons count in handleInput)
        if e.type == .leftMouseDown || e.type == .rightMouseDown { controller?.pressNo += 1 }
        if let c = controller {
            switch e.type {
            case .keyDown, .keyUp:
                // a press while a text is being composed is the field's; a release always goes to the key input,
                // which takes only the releases of its own presses (a hold begun before ends; I2d)
                if e.type == .keyDown, composing(self) { break }
                if c.handleInput(e) { return }
                if e.type == .keyDown { c.followKeyPassed() }       // I13 3.4: not the table's (AppKit's own keys)
            case .otherMouseDown:
                // the strip's own press (a tab closed) is no press of the key input: with the cards up it closes them
                // unsent, as a click does; off the cards it goes on to the strip, on a card it is taken with its
                // release, so no tab hidden under the card closes (12 14.5, I12h). A release taken is that button's own
                // (I12i: another button held, chat.wheel's or board.freeLook's, is let go as before). I9c: off the
                // strip, a text being composed keeps the press from the key input too (handed on)
                c.chatWheelEatUp.remove(MainController.eatKey(e))            // its next press
                if c.inFront(), c.stripTakes(e) { if c.chatWheelStripPress(e) { return } }
                // I7 (改め 3-1): with no list or dialog up only; with one up, as I9c (handed on, no sound, no words)
                else if c.inFront(), composing(self), c.overlay == nil, c.confirm == nil, keymap.talks(e) { c.talkComposing(e); return }
                else if c.inFront(), !composing(self), c.handleInput(e) { return }
                c.followPress(e)                                    // I13 3.5: not taken by the key input
            case .otherMouseUp:
                if c.chatWheelEatUp.remove(MainController.eatKey(e)) != nil { return }
                if c.handleInput(e) { return }
            // 12 14 (I12i): with chat.wheel's cards up a button's drag chooses a card (a button held for chat.wheel moves
            // the pointer so), not the board's; else the board follows it (I11c)
            case .otherMouseDragged:
                if c.chatWheel != nil { c.chatWheelMoved(to: e.locationInWindow) } else if c.dragsToBoard(e) { return }
            case .flagsChanged: c.handleInput(e)
            // 12 14: chat.wheel's cards follow the pointer; a click closes them unsent (and goes on, but on a card:
            // taken with its release)
            case .mouseMoved, .leftMouseDragged, .rightMouseDragged: if c.chatWheel != nil { c.chatWheelMoved(to: e.locationInWindow) }
            case .leftMouseDown, .rightMouseDown:
                c.chatWheelEatUp.remove(MainController.eatKey(e))            // its next press
                if c.chatWheelPress(e) { return }
            case .leftMouseUp, .rightMouseUp: if c.chatWheelEatUp.remove(MainController.eatKey(e)) != nil { return }
            default: break
            }
        }
        if [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp].contains(e.type) { clicksPassed += 1 }
        super.sendEvent(e)
        // I13 3.6: AppKit's tracking of a press (a selection's drag, a scroller's knob) ends at the release
        if lookPress { controller?.followReleased() }
    }
    /// 03 15.7 (I13): the follow's part of the door, before the key input and AppKit have the event: the follow's band
    /// word goes at a key press or a button press, before it acts (Q4); a left or right press and a wheel are sorted
    /// (3.5; a key and the other buttons after the key input had them). True: a left press that is looking (its
    /// release is marked when AppKit's part returns). A scenario hands its made presses here (T-FO)
    func followDoor(_ e: NSEvent) -> Bool {
        guard let c = controller else { return false }
        switch e.type {
        case .keyDown: c.followNoteGone()
        case .leftMouseDown, .rightMouseDown: c.followNoteGone(); return c.followPress(e)
        case .otherMouseDown: c.followNoteGone()
        case .scrollWheel: c.followScroll(e)
        default: break
        }
        return false
    }
}

final class Flipped: Plate {}

/// 03 15.12: the keys that go on with a waiting sequence, over the status bar, when its line has no room for them
/// (MainController.seqBandUpdate): each key with its words whole, row after row. Clicks go to what is under it
final class SeqBand: NSView {
    var items: [NSAttributedString] = [] { didSet { needsDisplay = true } }
    static let rowH: CGFloat = 20, gap: CGFloat = 18, side: CGFloat = 12
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    /// each item's place at a width
    func places(_ width: CGFloat) -> [NSPoint] {
        var x = Self.side, y: CGFloat = 6
        return items.map { i in
            let w = ceil(i.size().width)
            if x > Self.side, x + w > width - Self.side { x = Self.side; y += Self.rowH }
            defer { x += w + Self.gap }
            return NSPoint(x: x, y: y)
        }
    }
    func rows(_ width: CGFloat) -> Int { Set(places(width).map(\.y)).count }
    func height(_ width: CGFloat) -> CGFloat { CGFloat(rows(width)) * Self.rowH + 12 }
    override func draw(_ dirty: NSRect) {
        Pal.bgCur.setFill(); bounds.fill()
        Pal.chromeLine.setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
        for (i, p) in zip(items, places(bounds.width)) { i.draw(at: NSPoint(x: p.x, y: p.y + (Self.rowH - i.size().height) / 2)) }
    }
    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }
}

/// 11 1.1: a button in the top row that hides or shows a side column (the symbol in Pal.fg while the column is shown,
/// in Pal.comment while it is hidden; the ground turns Pal.bgCur under the pointer)
final class SideButton: NSView {
    let symbol: String
    var shown = true { didSet { if shown != oldValue { needsDisplay = true } } }
    var onClick: (() -> Void)?
    private var hover = false { didSet { needsDisplay = true } }
    private var tracking: NSTrackingArea?
    init(symbol: String) { self.symbol = symbol; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(t); tracking = t
    }
    override func mouseEntered(with event: NSEvent) { hover = true }
    override func mouseExited(with event: NSEvent) { hover = false }
    override func mouseDown(with event: NSEvent) { onClick?() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
    override func draw(_ dirty: NSRect) {
        if hover { Pal.bgCur.setFill(); NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill() }
        guard let img = NSImage(systemSymbolName: symbol, accessibilityDescription: toolTip)?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .regular)) else { return }
        let sz = img.size
        let r = NSRect(x: (bounds.width - sz.width) / 2, y: (bounds.height - sz.height) / 2, width: sz.width, height: sz.height).integral
        let tint = shown ? Pal.fg : Pal.comment
        let tinted = NSImage(size: sz, flipped: false) { box in
            img.draw(in: box); tint.set(); box.fill(using: .sourceAtop); return true
        }
        tinted.draw(in: r)
    }
}

final class Header: Plate {
    let navButton = SideButton(symbol: "sidebar.left"), railButton = SideButton(symbol: "sidebar.right")
    let projectButton = NSButton(title: "", target: nil, action: nil)
    let modes = ModeTabs()
    let work = NSTextField(labelWithString: "")
    let slots = SlotStrip()                      // I5 (I-fps-design 3.3): the sessions' numbers, left of work
    /// 03 15.7 (I13): 「追っている: <name>」 while following, right of the work's words and left of the keys
    let follow = NSTextField(labelWithString: "")
    /// I10 (15.9 4): 「通知」 after the numbers while the feed is closed; a click shows it again
    let feedButton = ClickLabel(labelWithString: VText.feedTitle)
    let keys = NSTextField(labelWithString: "")
    override var isFlipped: Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame)
        color = Pal.chrome; lineBottom = Pal.chromeLine
        projectButton.isBordered = false
        projectButton.alignment = .left
        work.alignment = .left
        work.lineBreakMode = .byTruncatingTail
        follow.alignment = .left
        follow.lineBreakMode = .byTruncatingTail
        keys.alignment = .right
        let k = NSMutableAttributedString()
        for (i, (key, what)) in KeyHints.header.enumerated() {
            if i > 0 { k.add("  ·  ", Pal.lineNo, Fonts.uiSmall) }
            k.add(key + " ", Pal.comment, Fonts.uiMono); k.add(what, Pal.lineNo, Fonts.uiSmall)
        }
        keys.attributedStringValue = k
        feedButton.font = Fonts.uiSmall; feedButton.textColor = Pal.comment; feedButton.toolTip = VText.feedShow
        feedButton.isHidden = true
        addSubview(projectButton); addSubview(modes); addSubview(slots); addSubview(feedButton); addSubview(work); addSubview(follow); addSubview(keys)
        addSubview(navButton); addSubview(railButton)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        navButton.frame = NSRect(x: 8, y: 8, width: 26, height: 22)
        railButton.frame = NSRect(x: bounds.width - 8 - 26, y: 8, width: 26, height: 22)
        projectButton.frame = NSRect(x: navButton.frame.maxX + 6, y: 7, width: 330 - 32, height: 24)
        modes.frame = NSRect(x: 350, y: 5, width: modes.fittingWidth, height: 28)
        let kw = keys.attributedStringValue.size().width + 8
        keys.frame = NSRect(x: railButton.frame.minX - kw - 8, y: 11, width: kw, height: 18)
        let sw = slots.fittingWidth
        slots.frame = NSRect(x: modes.frame.maxX + 28, y: 10, width: sw, height: SlotStrip.side)
        var wx = modes.frame.maxX + 28 + (sw > 0 ? sw + 12 : 0)
        if !feedButton.isHidden {                // I10: the numbers, 「通知」, then the work's words
            let fw = ceil(feedButton.intrinsicContentSize.width)
            feedButton.frame = NSRect(x: wx, y: 11, width: fw, height: 16)
            wx += fw + 12
        }
        let room = max(100, keys.frame.minX - wx - 12)
        if follow.attributedStringValue.length == 0 {
            work.frame = NSRect(x: wx, y: 10, width: room, height: 18)
            follow.frame = .zero
        } else {
            // I13: the work's words as wide as they are, then the follow's (each cut at its end when the row is short)
            let fw = min(ceil(follow.attributedStringValue.size().width) + 8, floor(room * 0.6))
            let ww = min(ceil(work.attributedStringValue.size().width) + 4, max(0, room - fw - 16))
            work.frame = NSRect(x: wx, y: 10, width: ww, height: 18)
            follow.frame = NSRect(x: work.frame.maxX + 16, y: 10, width: fw, height: 18)
        }
    }
}

final class StatusBar: Plate {
    let label = NSTextField(labelWithString: "")
    let right = NSTextField(labelWithString: "")
    /// 11 1: the hidden columns' markers, left of the viz mark; a click shows that column
    let navMark = ClickLabel(labelWithString: ""), railMark = ClickLabel(labelWithString: "")
    /// 12 1.4: 「チャット C」 (KeyHints.chatMark, the key from the table) next to the viz mark; a click opens or closes the chat panel (as chat.toggle)
    let chatMark = ClickLabel(labelWithString: "")
    var onNav: (() -> Void)? { didSet { navMark.onClick = onNav } }
    var onRail: (() -> Void)? { didSet { railMark.onClick = onRail } }
    var onChat: (() -> Void)? { didSet { chatMark.onClick = onChat } }
    /// I10 (15.9 3): the feed's newest row while both columns are hidden, left of the columns' markers; a click chooses
    /// its number
    let feedMark = ClickLabel(labelWithString: "")
    var feedN: Int?
    var onFeed: ((Int) -> Void)?
    override init(frame: NSRect) {
        super.init(frame: frame); color = Pal.chrome; lineTop = Pal.chromeLine
        label.lineBreakMode = .byTruncatingMiddle; right.alignment = .right
        chatMark.font = Fonts.ui; chatMark.textColor = Pal.comment; chatMark.stringValue = KeyHints.chatMark
        addSubview(label); addSubview(right); addSubview(chatMark); addSubview(navMark); addSubview(railMark)
        feedMark.isHidden = true; feedMark.lineBreakMode = .byTruncatingTail
        feedMark.onClick = { [weak self] in if let s = self, let n = s.feedN { s.onFeed?(n) } }
        addSubview(feedMark)
    }
    /// set only when it changes (the 5 s updateStatus does not touch it)
    func setFeed(_ a: NSAttributedString?, n: Int?) {
        feedN = n
        let t = a ?? NSAttributedString()
        guard feedMark.attributedStringValue != t || feedMark.isHidden != (a == nil) else { return }
        feedMark.attributedStringValue = t; feedMark.isHidden = a == nil
        needsLayout = true
    }
    required init?(coder: NSCoder) { fatalError() }
    func setMarks(nav: NSAttributedString?, rail: NSAttributedString?) {
        let n = nav ?? NSAttributedString(), r = rail ?? NSAttributedString()
        guard navMark.attributedStringValue != n || railMark.attributedStringValue != r else { return }
        navMark.attributedStringValue = n; railMark.attributedStringValue = r
        navMark.isHidden = nav == nil; railMark.isHidden = rail == nil
        needsLayout = true
    }
    override func layout() {
        super.layout()
        let rw = min(360, max(160, right.attributedStringValue.size().width + 8))
        right.frame = NSRect(x: bounds.width - rw - 10, y: 3, width: rw, height: 16)
        var x = bounds.width - rw - 10
        let cw = ceil(chatMark.intrinsicContentSize.width)
        x -= cw + 12
        chatMark.frame = NSRect(x: x, y: 3, width: cw, height: 16)
        for m in [railMark, navMark] where !m.isHidden {
            let w = ceil(m.attributedStringValue.size().width) + 6
            x -= w + 12
            m.frame = NSRect(x: x, y: 4, width: w, height: 15)
        }
        if !feedMark.isHidden {
            let w = min(360, ceil(feedMark.attributedStringValue.size().width) + 6)
            x -= w + 12
            feedMark.frame = NSRect(x: x, y: 4, width: w, height: 15)
        }
        label.frame = NSRect(x: 10, y: 3, width: max(40, x - 30), height: 16)
    }
}

/// a label that runs a closure on click (the status bar's column markers)
final class ClickLabel: NSTextField {
    var onClick: (() -> Void)?
    override func mouseDown(with event: NSEvent) { onClick?() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}

// MARK: - overlay (switcher, quick open, find, help, binding chooser) — drawn inside the window over a scrim

struct OverlayItem { let title: NSAttributedString; var height: CGFloat = 24; var cols: [NSAttributedString?] = []; let action: () -> Void }

final class Scrim: Plate {
    var onClick: (() -> Void)?
    override func mouseDown(with event: NSEvent) { onClick?() }
}

final class Overlay: Plate, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    let titleText: String
    let input: NSTextField?
    let table = NSTableView()
    let scroll = OverlayScroll()
    let hint = NSTextField(labelWithString: "")
    var items: [OverlayItem] = []
    var filter: ((String) -> [OverlayItem])?
    var onSubmitText: ((String) -> Void)?
    var bodyText: NSAttributedString? { didSet { body.attributedStringValue = bodyText ?? NSAttributedString(); body.isHidden = bodyText == nil; needsLayout = true } }
    let kind: String
    let titleLabel = NSTextField(labelWithString: "")
    let body = NSTextField(wrappingLabelWithString: "")
    let colHead = ColHead()
    var colTitles: [String] = [] { didSet { colHead.titles = colTitles; colHead.needsDisplay = true; needsLayout = true } }
    /// the switcher sizes itself to its content, so the count columns sit near the names
    var preferredWidth: CGFloat?
    /// 12 1.1: the rows of a list that opens downward (bottomListFrame); layoutRoot puts it there again
    var bottomRows: Int?
    /// a view shown in place of the list and the body (the legend)
    var content: NSView? { didSet { oldValue?.removeFromSuperview(); if let c = content { addSubview(c) }; needsLayout = true } }
    /// called last by closeOverlay (05 6.3: the session list hands the confirmation dialog back)
    var onDismiss: (() -> Void)?
    var contentHeight: CGFloat = 0
    /// 03 15.12: the key list's text (its rows, contentHeight) in a window lower than it: what is over, and how far it is
    /// scrolled (↑↓ by 40 pt, the wheel)
    private let bodyClip = Flipped()
    var bodyOver: CGFloat { kind == "help" && contentHeight > 0 ? max(0, contentHeight - (bounds.height - 70)) : 0 }
    var bodyScroll: CGFloat = 0 { didSet { if bodyScroll != oldValue { needsLayout = true } } }
    func scrollBody(by d: CGFloat) { bodyScroll = max(0, min(bodyOver, bodyScroll + d)) }
    override func scrollWheel(with e: NSEvent) {
        if bodyOver > 0 { scrollBody(by: -e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 1 : 15)) } else { super.scrollWheel(with: e) }
    }
    /// I6 (03 15.8): the list's own row view (the session list's columns); nil: LineCell
    var cell: ((NSTableView, Int) -> NSView)?
    /// I6: a line over the list and one under it (the session list's 「viz につながりません…」 and its note line); each
    /// hidden while empty, so the other lists are laid out as before
    let lead = NSTextField(labelWithString: "")
    let note = NSTextField(labelWithString: "")
    /// I6: as high as its rows (the session list), within the window
    var fitsRows = false
    private var hoverArea: NSTrackingArea?
    /// I6: the row under the pointer is selected: a tracking area on the table (the window's acceptsMouseMovedEvents is
    /// not touched: I12's cards keep and give it back)
    var hoverSelects = false {
        didSet {
            if let a = hoverArea { table.removeTrackingArea(a); hoverArea = nil }
            guard hoverSelects else { return }
            let a = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
            table.addTrackingArea(a)
            hoverArea = a
        }
    }
    /// I6: one click picks (the session list is up only while a key is held; the other lists pick on a double click)
    var pickOnClick = false {
        didSet { table.action = pickOnClick ? #selector(clickPicked) : nil; table.doubleAction = pickOnClick ? nil : #selector(pickClicked) }
    }

    init(kind: String, title: String, withInput: Bool, placeholder: String = "", hintText: String) {
        self.kind = kind
        titleText = title
        input = withInput ? NSTextField(string: "") : nil
        super.init(frame: .zero)
        color = Pal.overlay
        layer?.cornerRadius = 10
        layer?.borderWidth = 1
        titleLabel.stringValue = title
        titleLabel.font = Fonts.uiBold
        titleLabel.textColor = Pal.fg
        addSubview(titleLabel)
        body.isHidden = true
        body.isSelectable = true
        bodyClip.color = .clear; bodyClip.layer?.masksToBounds = true
        bodyClip.addSubview(body)
        addSubview(bodyClip)
        if let input {
            input.placeholderString = placeholder
            input.font = Fonts.code
            input.focusRingType = .none
            input.delegate = self
            input.bezelStyle = .roundedBezel
            addSubview(input)
        }
        let col = NSTableColumn(identifier: .init("c")); col.resizingMask = .autoresizingMask
        table.addTableColumn(col)
        table.headerView = nil
        table.intercellSpacing = .zero
        table.backgroundColor = Pal.overlay
        table.dataSource = self; table.delegate = self
        table.style = .plain
        table.target = self; table.doubleAction = #selector(pickClicked)
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        addSubview(scroll)
        hint.stringValue = hintText
        hint.font = Fonts.uiSmall
        hint.textColor = Pal.comment
        addSubview(hint)
        addSubview(colHead)
        for l in [lead, note] {
            l.font = Fonts.uiSmall
            l.textColor = Pal.comment
            l.lineBreakMode = .byTruncatingTail
            l.isHidden = true
            addSubview(l)
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    /// I6: the line over the list (nil or empty: none)
    func setLead(_ t: String?) {
        lead.stringValue = t ?? ""; lead.isHidden = (t ?? "").isEmpty; needsLayout = true
    }
    /// I6: the note line under the list (nil or empty: none), in the warning's colour when warn
    func setNote(_ t: String?, warn: Bool) {
        note.stringValue = t ?? ""; note.textColor = warn ? Pal.vOrangeText : Pal.comment; note.isHidden = (t ?? "").isEmpty
        needsLayout = true
    }
    /// I6: the height of the rows and of what is around them (fitsRows)
    var rowsHeight: CGFloat {
        38 + (lead.isHidden ? 0 : 22) + max(26, items.reduce(0) { $0 + $1.height }) + (note.isHidden ? 0 : 20) + 32
    }

    override func updateLayer() { super.updateLayer(); layer?.borderColor = Pal.overlayBorder.cgColor }
    override func layout() {
        super.layout()
        titleLabel.frame = NSRect(x: 16, y: 10, width: bounds.width - 32, height: 20)
        bodyClip.frame = NSRect(x: 16, y: 40, width: bounds.width - 32, height: bounds.height - 70)
        bodyClip.isHidden = body.isHidden                         // a list's rows are under it
        body.frame = NSRect(x: 0, y: -min(bodyScroll, bodyOver), width: bounds.width - 32, height: bounds.height - 70 + bodyOver)
        var y: CGFloat = 38
        if let input { input.frame = NSRect(x: 14, y: y, width: bounds.width - 28, height: 26); y += 34 }
        if !lead.isHidden { lead.frame = NSRect(x: 16, y: y, width: bounds.width - 32, height: 16); y += 22 }
        let noteH: CGFloat = note.isHidden ? 0 : 20
        scroll.frame = NSRect(x: 6, y: y, width: bounds.width - 12, height: bounds.height - y - 28 - noteH)
        note.frame = NSRect(x: 16, y: bounds.height - 22 - noteH, width: bounds.width - 32, height: 16)
        scroll.isHidden = bodyText != nil || content != nil
        content?.frame = NSRect(x: 16, y: 40, width: bounds.width - 32, height: bounds.height - 70)
        table.tableColumns.first?.width = scroll.contentSize.width
        colHead.frame = NSRect(x: scroll.frame.minX, y: 12, width: scroll.contentSize.width, height: 18)
        hint.frame = NSRect(x: 16, y: bounds.height - 22, width: bounds.width - 32, height: 16)
    }
    func setItems(_ i: [OverlayItem]) {
        items = i; table.reloadData()
        if !items.isEmpty { table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false); table.scrollRowToVisible(0) }
    }
    func numberOfRows(in tableView: NSTableView) -> Int { items.count }
    func tableView(_ t: NSTableView, heightOfRow row: Int) -> CGFloat { items[row].height }
    func tableView(_ t: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        if let make = cell { return make(t, row) }
        let v = (t.makeView(withIdentifier: .init("ov"), owner: nil) as? LineCell) ?? { let c = LineCell(); c.identifier = .init("ov"); return c }()
        v.text = items[row].title
        v.badge = nil
        v.cols = items[row].cols
        return v
    }
    func controlTextDidChange(_ n: Notification) { if let f = filter, let input { setItems(f(input.stringValue)) } }
    func move(_ d: Int) {
        if let l = content as? LegendView { l.scroll(by: CGFloat(d) * 40); return }
        if bodyOver > 0 { scrollBody(by: CGFloat(d) * 40); return }
        guard !items.isEmpty else { return }
        let r = max(0, min(items.count - 1, table.selectedRow + d))
        table.selectRowIndexes(IndexSet(integer: r), byExtendingSelection: false); table.scrollRowToVisible(r)
    }
    func select(_ r: Int) { guard r < items.count else { return }; table.selectRowIndexes(IndexSet(integer: r), byExtendingSelection: false); table.scrollRowToVisible(r) }
    @objc func pickClicked() { pick() }
    @objc func clickPicked() { clicked(row: table.clickedRow) }
    /// I6: a click on row r (pickOnClick): chosen, then picked; on no row nothing
    func clicked(row r: Int) {
        guard r >= 0, r < items.count else { return }
        select(r)
        pick()
    }
    override func mouseMoved(with e: NSEvent) {
        guard hoverSelects else { super.mouseMoved(with: e); return }
        hover(at: e.locationInWindow)
    }
    /// I6: the row at a point of the window, selected when it is another (not scrolled: it is in sight)
    func hover(at p: NSPoint) {
        let r = table.row(at: table.convert(p, from: nil))
        if r >= 0, r < items.count, r != table.selectedRow { table.selectRowIndexes(IndexSet(integer: r), byExtendingSelection: false) }
    }
    func pick() {
        if let s = onSubmitText, let input { s(input.stringValue); return }
        guard table.selectedRow >= 0, table.selectedRow < items.count else { return }
        items[table.selectedRow].action()
    }
}

// MARK: - controller

final class MainController: NSObject, NSWindowDelegate, NSSplitViewDelegate {
    let opts: Options
    let window: MainWindow
    let root = Flipped()
    let header = Header()
    let split = NSSplitView()
    let navBox = Flipped()
    let navTitle = NSTextField(labelWithString: "")
    let navCrumb = NSTextField(labelWithString: "")
    let nav = NavOutline()
    let code = CodePane()
    let rail = Rail()
    let status = StatusBar()
    let scrim = Scrim()
    let chat = ChatPanel()                       // 12: the chat panel docked at the bottom (closed at start)
    let feed = Feed()                            // I10 (03 15.9): the feed of corner notifications
    var chatOpen = false
    var chatPlaces = 0, chatPlaceRefusals = 0      // 12 12 (I9): chat.addPlace's adds and refusals (the scenario's lines)
    var chatPlaceLast = NSRange(location: 0, length: 0)   // 12 12.6: the range the last add put in (the scenario's font and colour)
    var chatBefore: Focus = .code                // 12 5.1: the page's focus when the chat panel took it
    var chatFocusWatch: NSKeyValueObservation?   // 12 5.1: the window's first responder
    var chatHeight: CGFloat = 300                // 12 1.1: the remembered height (prefs.json chatHeight)
    var overlay: Overlay? { didSet { if oldValue == nil && overlay != nil { talkWindowOpened() } } }       // I7 (5)
    var confirm: VConfirm? { didSet { if oldValue == nil && confirm != nil { talkWindowOpened() } } }  // the send / merge confirmation (05 7)
    lazy var actions = VActions(self)
    let viz = Viz()
    var projects: [Project] = []
    var current: Project?
    var mode: Mode = .tree
    var focus: Focus = .nav
    var showNoise = false
    var diffBuilds = 0                         // later-a A5: diffs built from the list's rows (the scenario's count)
    var backBy: [String: [PagePos]] = [:]      // 03 2.5: back and forward, a pair for each project (its own pages)
    /// I4 (03 15.4): places.json (read once here; in a scenario only with --state-dir)
    lazy var places = VPlacesStore(dir: opts.stateDir, enabled: opts.scenario == nil || opts.stateDirGiven)
    /// I4: project.next / prev and app.next / prev pressed in a row load only the last (0.3 s after it)
    let switchSettle = VSettle(delay: 0.3)
    /// I4: the project and the app chosen by those keys, shown in the heading while they wait to load
    var pendingProject: Project?
    var pendingApp: JApp?
    /// I4: the app taken as current with no page of it open (an app folder's project as entered, the app last switched to)
    var appHeld: JApp?
    /// I4: the document last kept as the shown page (its place goes to its app's slot when another is shown)
    weak var placesDoc: CodeDoc?
    /// I4b: the welcome page last shown (a remembered review opens over it once its change is listed)
    weak var welcomeDoc: CodeDoc?
    /// I4: projects entered and the beeps of switching (the scenario's lines; V2-40)
    var placesEnters = 0
    var placesBeeps = 0
    /// I4b: the page shown when a switch was pressed (another page shown before it loads cancels it)
    weak var switchFromDoc: CodeDoc?
    /// I4b: the project whose remembered review waits for its change list (entered before the list came)
    var placesWaitReview: String?
    /// I4b: projects whose load came back (the scenario waits for a load it overtook)
    var projectLoads = 0
    // the change review (04 8.1): the built reviews by change id, the ones being built, the ones whose change left the list
    var reviews: [String: VReview] = [:]
    var reviewBusy: Set<String> = []
    var reviewRestale: Set<String> = []          // marked stale while its build ran: built once more after it lands
    var reviewStale: Set<String> = []
    var reviewGen: [String: Int] = [:]
    lazy var reviewStore: VReviewStore = {
        let st = VReviewStore(dir: opts.stateDir, writable: opts.scenario == nil || opts.stateDirGiven)
        st.onForeignWrite = { [weak self] in self?.reviewReloadDecisions() }
        return st
    }()
    var fwdBy: [String: [PagePos]] = [:]
    /// 03 15.3 (I3): a run of ⇧W ⇧S, its 0.15 s stop, and the closed tabs ⌘⇧T opens again (newest last)
    var fileRun: FileRun?
    let stepClock = StepClock()
    var closedTabs: [ClosedTab] = []
    var chain: Chain?
    var chainCache: [String: Chain] = [:]
    /// 11 3.1: prefs.json (read once here; in a scenario only with --state-dir)
    lazy var prefs = VPrefsStore(dir: opts.stateDir, enabled: opts.scenario == nil || opts.stateDirGiven)
    // I5 (I-fps-design 3.3, 03 15.6): the sessions' numbers. slots.json as prefs.json; the number chosen now and the one
    // before (q), the last press of a number (the second within 0.4 s goes to the input), the moves of the user (navGen:
    // the last written file opens only when it did not move), the sessions with a reply not seen yet (memory only)
    lazy var slots = VSlotsStore(dir: opts.stateDir, enabled: opts.scenario == nil || opts.stateDirGiven)
    var slotNow: Int?
    var slotPrev: Int?
    var slotLastPress: (n: Int, t: TimeInterval)?
    var navGen = 0
    /// I5b (9): above 0 while a page is shown that is not the user's move (docChanged does not move navGen)
    var navQuiet = 0
    /// I5c (5): f's pages are not the user's move (a timer's, a build's or a load's)
    func navQuietly(_ f: () -> Void) { navQuiet += 1; f(); navQuiet -= 1 }
    /// I5b (7): viz not reached, a number chosen in another project: its gray row once that project is entered
    var slotOfflineWant: (sid: String, project: String, name: String)?
    var slotOpenWant: (sid: String, project: String, gen: Int)?
    var followWant: (sid: String, project: String, gen: Int, snap: Viz)?   // I13w: a follow waiting for the worktree's project
    var slotReplied: Set<String> = []
    var slotBusyBefore: Set<String>?
    /// I7 sets it while talking: the numbers cannot change then (a beep)
    var chatTalkActive = false
    /// I7 (03 15.10): chat.talk's one time, its band and what waits (ChatTalk.swift)
    let talkState = TalkState()
    var slotBeeps = 0
    /// the band's line of the numbers (a notice, or ⇧Q's n / m); it goes at the next key
    var vSlotNote: (text: String, warn: Bool)?
    private var seqPage: String?               // 03 15.11: the page in front at the last key with no sequence waiting
    /// I5: the chat input has the focus (入力中 on the status bar, the input's frame coloured)
    var chatTyping = false
    /// I6 (03 15.8): the session list session.board's press opened (its release closes this one only), the first
    /// responder when it opened (given back when it closes), its rows, the words of its note line (band: an
    /// assignment's, shown on the band again when the list closes), why it closes
    weak var sessionBoardOpened: Overlay?
    weak var sessionBoardFirst: NSResponder?
    var sessionBoardRows: [SessionBoardRow] = []
    var sessionBoardNote: (text: String, warn: Bool, band: Bool)?
    var sessionBoardWhy = ""
    /// 11 1: the columns before Z hid both
    var wideSaved: (Bool, Bool)?
    var seenMap: [String: String] = [:]
    var findTerm = ""
    /// 03 15.12: the presses so far (keys but their repeats, a sequence as one, buttons, clicks), and the press and the page
    /// of the last search that found something: page.cancel right after it goes back to where it began; on: it was one of
    /// find.forward and find.backward, and the next press of one of them goes on from it
    var pressNo = 0
    var searched: (press: Int, page: String?, from: SearchStart, on: Bool)?
    let seqBand = SeqBand(frame: .zero)          // 03 15.12: a waiting sequence's keys the status bar has no room for
    var seqTimer: Timer?
    /// where a search began: the caret, the scroll and the line at the top; or the figure's selection, scroll (at its
    /// scale), folds and the part its arrows take back (11 5h.5). page.cancel goes back there; and the document it is in
    struct SearchStart {
        weak var doc: CodeDoc?
        weak var figure: SpecVisual?
        let range: NSRange, scroll: NSPoint, top: (line: Int, off: CGFloat)?
        let item: Int?, offset: NSPoint, scale: Int, folded: Set<Int>, lastPick: String?
        init(_ code: CodePane) {
            doc = code.current; figure = code.specOn?.v
            range = code.text.selectedRange(); scroll = code.scroll.contentView.bounds.origin
            top = figure == nil ? code.topLine() : nil
            item = figure?.sel; offset = NSPoint(x: figure?.offsetX ?? 0, y: figure?.offsetY ?? 0); scale = VZoom.pct
            folded = figure?.folded ?? []; lastPick = figure?.verify?.lastPick
        }
        /// itself, or nil when that page is not in front, or was built again (its items and its lines are others)
        func still(_ code: CodePane) -> SearchStart? {
            guard let doc, doc === code.current, figure === code.specOn?.v else { return nil }
            return figure != nil || NSMaxRange(range) <= (code.text.string as NSString).length ? self : nil
        }
    }
    /// the page in front, by its tab's key and its project (nil: none)
    var frontPage: String? { code.current.map { $0.pageKey + "|" + ($0.projectId ?? "") } }
    var timers: [Timer] = []
    var lastVizPoll = Date.distantPast
    var reliefTimer: Timer?
    /// a shot carries the footprint measured from outside 10 s after the scene settled
    var memOverride: String?
    var bindingHint: String?
    /// the verification pages' hover text (03 5.7) and the band's other notices; a new one ends attention.next's line
    var hoverHint: String? { didSet { if hoverHint != nil { attnLine = nil } } }
    /// 11 5m: attention.next's line on the band, for the page it went to (its pageKey). It goes when the user moves: the
    /// caret or the selection, another tab, the mouse on a board, the next band notice. That page's own build and
    /// selecting again (attnHold > 0) keep it
    var attnLine: (key: String, text: String)?
    var attnHold = 0
    /// attention.next's line when the page it went to is shown; none on another project's tab (12 2.1, 6i: as the
    /// binding hint)
    var attnText: String? {
        guard let d = code.current, !otherProjectTab(d) else { return nil }
        return attnLine.flatMap { $0.key == d.pageKey ? $0.text : nil }
    }
    /// 11 5m: what the last attention.next did (the scenario VATTN prints it)
    var attnLast = AttnResult()
    /// 11 5l: the whole figure (board.map): the tab it was made on, the scale, place and selection before it; one for the
    /// app, as the scale is
    var boardMap: (doc: ObjectIdentifier, pct: Int, offX: CGFloat, offY: CGFloat, pick: String?)?
    /// 11 5n (I11): the page board.freeLook is held on (its VerifyPage.freeLook): the end finds it there, also after
    /// another page or tab came
    weak var freeLookPage: VerifyPage?
    /// 11 5n (I11b): board.freeLook's ⌥ alone waiting (its press's time) and where the pointer was over the canvas then
    /// (nil: not known; the wait's first move sets it, I11c), and how far a move goes from there before it begins
    /// board.freeLook (a hand's tremble while ⌥E or ⌥R is typed does not)
    var freeLookFrom: (since: TimeInterval, at: NSPoint?)?
    static let freeLookSlop: CGFloat = 4
    var hintTimer: Timer?
    var hintGen = 0
    var hintCache: [String: [Hit]] = [:]

    /// a burst of work (doc load, nav rebuild, overlay) leaves freed pages dirty; hand them back once things settle
    func scheduleRelief() {
        reliefTimer?.invalidate()
        reliefTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { _ in relieve() }
    }

    init(_ o: Options) {
        opts = o
        window = MainWindow(contentRect: NSRect(x: 0, y: 0, width: 1440, height: 900), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        super.init()
        window.controller = self
        window.title = "コード閲覧"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.level = .normal
        window.minSize = NSSize(width: 900, height: 560)
        window.backgroundColor = Pal.bg
        window.colorSpace = .sRGB
        window.depthLimit = .twentyfourBitRGB
        scenarioRunning = o.scenario != nil
        actionGate = VGate.make(o)
        vFlowStored = { [weak self] dir in self?.actions.flowStored(dir) }
        vFlowNote = { actionNote($0) }
        build()
        actions.onChange = { [weak self] pid, key, reload in self?.reviewActionChanged(pid, key, reload) }
    }

    // MARK: layout
    func build() {
        root.color = Pal.bg
        navBox.color = Pal.chrome
        window.contentView = root
        root.addSubview(header); root.addSubview(split); root.addSubview(status)
        root.addSubview(chat, positioned: .above, relativeTo: split)
        // I10 (15.9 3): above the split and the chat panel, under the curtain, the lists and I12's cards: added once
        // here, then only shown and hidden (added again it would come over them)
        root.addSubview(feed.view, positioned: .above, relativeTo: chat)
        feed.view.isHidden = true
        feed.view.handle.rootPoint = { [weak self] e in self?.root.convert(e.locationInWindow, from: nil) ?? .zero }
        feed.view.handle.onBegin = { [weak self] p in self?.feedDragBegan(p) }
        feed.view.handle.onDrag = { [weak self] p in self?.feedDragged(p) }
        feed.view.handle.onEnd = { [weak self] in self?.feedDragEnded() }
        feed.view.onHover = { [weak self] on in self?.feedHover(on) }
        feed.view.onTracking = { [weak self] in self?.feedHoverCheck() }
        feed.view.onPress = { [weak self] n in self?.feedPressed(n) }
        feed.view.close.onClick = { [weak self] in self?.feedSetHidden(true) }
        chat.c = self
        chat.input.onPaste = { [weak self] pb in self?.chatPaste(from: pb) }      // J2 2.5: the input's paste
        chat.isHidden = true
        chat.handle.rootY = { [weak self] e in self?.root.convert(e.locationInWindow, from: nil).y ?? 0 }
        chat.handle.onDrag = { [weak self] y in self?.chatDrag(rootY: y) }
        chat.handle.onEnd = { [weak self] in self?.chatDragEnd() }
        chatHeight = prefs.p.chatHeight ?? 300
        split.isVertical = true
        split.dividerStyle = .thin
        split.delegate = self
        navTitle.font = Fonts.uiBold; navTitle.textColor = Pal.comment; navTitle.lineBreakMode = .byTruncatingTail
        navCrumb.font = Fonts.uiSmall; navCrumb.textColor = Pal.comment; navCrumb.lineBreakMode = .byTruncatingHead
        navBox.addSubview(navTitle); navBox.addSubview(navCrumb); navBox.addSubview(nav.scroll)
        split.addArrangedSubview(navBox); split.addArrangedSubview(code); split.addArrangedSubview(rail)
        split.setHoldingPriority(.init(260), forSubviewAt: 0)
        split.setHoldingPriority(.init(200), forSubviewAt: 1)
        split.setHoldingPriority(.init(255), forSubviewAt: 2)
        code.controller = self
        rail.controller = self
        header.projectButton.target = self; header.projectButton.action = #selector(openSwitcherAction)
        header.slots.onPress = { [weak self] n in self?.slotPress(n) }       // I5: as its number's key
        header.modes.onPick = { [weak self] i in self?.setMode(Mode(rawValue: i) ?? .tree) }
        nav.onSelect = { [weak self] it in self?.navSelected(it, activate: false) }
        // I5 (3.3 3): a click that opens is a move of the user
        nav.onActivate = { [weak self] it in self?.navGen += 1; self?.navSelected(it, activate: true) }
        rail.nav.onActivate = { [weak self] it in self?.navGen += 1; self?.railActivated(it) }
        rail.nav.onSelect = { [weak self] it in if it.k == .hunk || it.k == .decl { self?.railActivated(it) } }
        scrim.color = Pal.scrim
        scrim.onClick = { [weak self] in if let cf = self?.confirm { cf.cancelFromOutside() } else { self?.closeOverlay() } }
        nav.scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(navScrolled), name: NSView.boundsDidChangeNotification, object: nav.scroll.contentView)
        layoutRoot()
        split.setPosition(280, ofDividerAt: 0)
        split.setPosition(1440 - 208 - 1, ofDividerAt: 1)      // 208 pt: "チェーン account_import_preview" fits whole
        VZoom.pct = prefs.p.boardZoom
        applyPrefColumns()
        NotificationCenter.default.addObserver(self, selector: #selector(appWillTerminate), name: NSApplication.willTerminateNotification, object: nil)
        // 03 15.5: where the releases may not come (the window's resign is windowDidResignKey)
        NotificationCenter.default.addObserver(self, selector: #selector(appResignedActive), name: NSApplication.didResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appBecameActive), name: NSApplication.didBecomeActiveNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(macWillSleep), name: NSWorkspace.willSleepNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(menuBegan), name: NSMenu.didBeginTrackingNotification, object: nil)
        header.navButton.onClick = { [weak self] in
            guard let self, self.overlay == nil, self.confirm == nil else { return }    // like the keys (11 1.1)
            self.setNav(hidden: !self.navHidden)
        }
        header.railButton.onClick = { [weak self] in
            guard let self, self.overlay == nil, self.confirm == nil else { return }
            self.setRail(hidden: !self.railHidden)
        }
        status.onNav = { [weak self] in self?.setNav(hidden: false) }
        status.onRail = { [weak self] in self?.setRail(hidden: false) }
        status.onChat = { [weak self] in guard let self, self.overlay == nil, self.confirm == nil else { return }; self.toggleChat() }
        status.onFeed = { [weak self] n in self?.feedPressed(n) }                       // I10 (15.9 3): both columns hidden
        header.feedButton.onClick = { [weak self] in                                     // I10 (15.9 4): the feed closed
            guard let self, self.overlay == nil, self.confirm == nil else { return }     // as navButton
            self.feedSetHidden(false)
        }
        chatWatchFocus()
        code.load0()
    }

    func layoutRoot() {
        let b = window.contentView!.bounds
        root.frame = b
        header.frame = NSRect(x: 0, y: 0, width: b.width, height: 38)
        status.frame = NSRect(x: 0, y: b.height - 22, width: b.width, height: 22)
        let ch = chatOpen ? chatShownHeight(b.height) : 0          // 12 1.1: closed, the frames are as before
        split.frame = NSRect(x: 0, y: 38, width: b.width, height: b.height - 60 - ch)
        chat.frame = NSRect(x: 0, y: b.height - 22 - ch, width: b.width, height: ch)
        layoutNav()
        scrim.frame = root.bounds
        if let o = overlay, o.kind == "help" { fitHelp(o) }
        else if let o = overlay { o.frame = o.bottomRows.map { bottomListFrame(o, rows: $0) } ?? overlayFrame(o) }
        if let cf = confirm { cf.frame = confirmFrame(cf) }
        feedPlace()                                                   // I10 (15.9 3)
        seqBandUpdate()                                               // 15.12
    }
    func windowDidResize(_ n: Notification) { layoutRoot() }
    func layoutNav() {
        navTitle.frame = NSRect(x: 10, y: 6, width: navBox.bounds.width - 16, height: 18)
        navCrumb.frame = NSRect(x: 10, y: 27, width: navBox.bounds.width - 16, height: 16)
        nav.scroll.frame = NSRect(x: 0, y: 46, width: navBox.bounds.width, height: navBox.bounds.height - 46)
        nav.fit()
    }
    func splitViewDidResizeSubviews(_ n: Notification) {
        layoutNav()
        feedPlace()                                                   // I10 (15.9 3): the columns' widths
        rail.needsLayout = true
    }
    func splitView(_ s: NSSplitView, constrainMinCoordinate p: CGFloat, ofSubviewAt i: Int) -> CGFloat { i == 0 ? 220 : p }
    func splitView(_ s: NSSplitView, constrainMaxCoordinate p: CGFloat, ofSubviewAt i: Int) -> CGFloat { i == 0 ? 400 : p }
    func splitView(_ s: NSSplitView, canCollapseSubview v: NSView) -> Bool { v === rail || v === navBox }
    // 11 1: a hidden column's divider is neither drawn nor grabbed
    func splitView(_ s: NSSplitView, shouldHideDividerAt i: Int) -> Bool { i == 0 ? navBox.isHidden : rail.isHidden }
    func splitView(_ s: NSSplitView, effectiveRect r: NSRect, forDrawnRect d: NSRect, ofDividerAt i: Int) -> NSRect {
        (i == 0 ? navBox.isHidden : rail.isHidden) ? .zero : r
    }

    // MARK: projects
    func start(completion: @escaping () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            if !self.opts.noViz { self.viz.fetch() }
            DispatchQueue.main.async {
                if self.viz.ok {
                    self.projects = self.viz.projects.map { Project(id: $0.id, name: $0.name, displayRoot: $0.displayRoot, root: $0.root, jsonui: $0.jsonui) }
                }
                for r in self.opts.roots where !self.projects.contains(where: { $0.root == r }) {
                    let jsonui = FileManager.default.fileExists(atPath: r + "/jui.config.json")
                    self.projects.append(Project(id: r, name: (r as NSString).lastPathComponent + "/", displayRoot: r, root: r, jsonui: jsonui))
                }
                self.loadSeen()
                self.slotsVizRead()                        // I5: the heading's numbers from the first read
                let want = self.opts.project
                let p = self.projects.first { $0.id == want || $0.name == want || $0.name == (want ?? "") + "/" || $0.root == want } ?? self.projects.first
                if let p { self.selectProject(p, completion: completion) } else {
                    self.code.show(messageDoc("—", ["プロジェクトがありません。viz を起動するか、ルートを引数で渡してください。"]))
                    completion()
                }
                self.startTimers()
            }
        }
    }

    func selectProject(_ p: Project, completion: (() -> Void)? = nil) {
        if current !== p, talkRefuses("project") { completion?(); return }   // I7: the project stays the press's while speaking
        // 03 15.3 (I2i): a run of ⇧W ⇧S ends with the project it stepped in, what it did not open yet unopened (by
        // whichever way the switch comes: the timer's, the list's, a scenario's)
        fileStepInterrupt(keep: false)
        if slotOfflineWant?.project != p.id { slotOfflineWant = nil }    // I5c (2): another project picked meanwhile
        if followWant?.project != p.id { followWant = nil }              // I13w (1 節 3): another switch meanwhile
        // I2j: the presses of ⇧W ⇧S (their buttons) held across it are forgotten: their repeat stops, and their
        // repeats and releases do nothing in the project switched to (the other presses held go on). I3b: ↑↓'s too,
        // wherever the focus is
        input.forget(MainController.stepActions); armInput()
        // 15.11: a sequence waiting goes on here (]p, then ] pressed before the 0.3 s came: its p moves on from p)
        closeOverlay()
        // I4: a switch waiting to load is overtaken; the project left keeps its page, and places.json is written.
        // The current project chosen again (the list) keeps its page as it is: it is not entered again (I4b)
        switchSettle.cancel(); pendingProject = nil; pendingApp = nil; placesWaitReview = nil
        let again = current === p
        if let from = current, from !== p { placesKeepShown(); places.save() }
        // 03 15.7 (I13) 3.2, Q4: no words with another project; a follow stopped before (I13c: a number's, its words) keeps them
        if !again, following != nil { followStop(.quiet); followNoteGone() }
        vForeignNote = false                              // 12 2.1 (6i): the page moved
        boardMap = nil                          // 11 5l: forgotten with the project, not ended
        vChatPlaceNote = nil                                             // 12 12 (I9): the page moved
        current = p
        chain = frontChain()                              // 12 2.1 (6k): the tab in front's chain, by docChanged's rule (a
                                                          // project not read yet has no table: afterProjectLoad makes it)
        hintGen += 1; bindingHint = nil                            // the last project's hint is not shown for this one
        appHeld = nil
        for r in reviews.values { reviewRelayout(r, bars: false) }  // 12 2.1 (6i, 6j): each review tab's button drawn for
                                                          // the project now current (one behind the tab in front too)
        updateRail(); updateStatus()                      // 12 2.1 (6j, 6k): the rail and the status bar of the tab in front,
                                                          // for the project now current, once
        updateHeader()
        chat.nsReset(focus: chatOpen)                     // 12 3.3: the band was for the project before
        chatTargetsRebuild(viz)                           // 12 3.2: this project's targets (I12m: closed too, from the last read)
        if chatOpen { chatRefresh(); chatFetchTargets() }  // the places and a read of its own only while it is open
        navTitle.stringValue = "読み込み中…"
        nav.reload([])
        if p.table != nil { afterProjectLoad(p, enter: !again, completion); return }
        DispatchQueue.global(qos: .userInitiated).async {
            p.load()
            DispatchQueue.main.async {
                relieve()
                // I4b: a load overtaken by another project's selection shows nothing (that project shows itself)
                self.projectLoads += 1
                if self.current === p { self.afterProjectLoad(p, enter: !again, completion) } else { completion?() }
                let sessions = self.viz.sessions          // 04 5.2 (b): the viz sessions, copied on the main thread
                // 04 4.9 U1: no other listing starts until this one is applied (on the main thread)
                p.changesBusy = true
                DispatchQueue.global(qos: .utility).async {
                    while Scenario.loadHeld { usleep(10_000) }   // I13w-b: a scenario's hold of this read (T-FO-wt)
                    // checkouts, the transcripts, related files; the list as before; then the changes
                    let checkouts = p.loadCheckouts()            // set on the main thread below (the chat reads them there)
                    p.loadAI(forcedDay: self.opts.day, sessions: sessions, checkouts: checkouts)
                    if ProcessInfo.processInfo.environment["SKIP_REL"] == nil { p.countRelated() }
                    relieve()
                    DispatchQueue.main.async {
                        p.checkouts = checkouts
                        // I13w (2 節 3): the first read's checkouts: the targets' worktree marks at once (the last read of viz)
                        if self.current === p && self.viz.ok { self.chatTargetsRebuild(self.viz) }
                        if self.current === p { self.rebuildNav(keepExpansion: true) } ; self.aiReady?(); self.aiReady = nil
                        self.slotOpenLast(p)                        // I5 (3.3 3): the session's last written file
                        self.followWantGo(p)                        // I13w (1 節 3): the follow waiting for this project
                        // 4.9 U1: the listing's input is copied here, on the main thread (the status timer writes it)
                        let input = p.changesInput(sessions: sessions, now: Project.changesNow(self.opts.day))
                        DispatchQueue.global(qos: .utility).async {
                            let r = computeChanges(input)
                            relieve()
                            DispatchQueue.main.async {
                                p.apply(r, slowTaken: true, at: Date())
                                p.changesBusy = false
                                if self.current === p { self.rebuildNav(keepExpansion: true) }
                                self.placesChangesListed(p)                 // I4b: a remembered review, now listed
                            }
                        }
                    }
                }
            }
        }
    }
    var aiReady: (() -> Void)?

    /// an untracked file's tab: a message, but the document of a file path (12 2.1, 5: its file line is attached);
    /// an untracked folder's ("dir/") stays a heading's document (12 2.1, 6: no path, nothing attached, no notice)
    func openUntracked(_ rel: String) {
        let d = messageDoc(rel, ["\(rel) — 未追跡（git ls-files に無いので読みません）"])
        if !rel.hasSuffix("/") { d.noPath = false; d.projectId = current?.id }
        code.show(d)
    }

    func afterProjectLoad(_ p: Project, enter: Bool, _ completion: (() -> Void)?) {
        rebuildNav(keepExpansion: false)
        updateHeader(); updateStatus()
        if chain == nil, let c = frontChain() {           // 12 2.1 (6k): a project read only now has its table now
            chain = c; updateRail()
        }
        // I4: the project's last page (its tab when open), else the welcome page unless this project's page is shown;
        // chosen again, the page stays (the welcome page only when nothing is open, as before I4)
        navQuiet += 1                                     // I5b (9): the switch's page is not the user's move
        if enter { placesEnter(p) } else if code.current == nil || code.docs.isEmpty { showWelcome() }
        navQuiet -= 1
        slotOpenLast(p)                                   // I5: the AI changes read already (a project read before)
        followWantGo(p)                                   // I13w (1 節 3): the follow waiting for this project
        completion?()
    }

    /// the welcome page (not a tab): the project's name, its files, the keys
    func showWelcome() {
        var lines = ["\(current?.name ?? "")  —  \(grouped(current?.table?.count ?? 0)) ファイル（git ls-files）"]
        if let p = current, Project.untrackedRoot(p.root, top: p.top, table: p.table) {     // 02 9: a leftover folder opened as the project
            lines.append("このフォルダには .git がありません。表示しているのは上のリポジトリ（\(p.top)）の内容です。worktree を削除した後に残ったフォルダかもしれません。")
        }
        let w = messageDoc("はじめに", lines + ["", KeyHints.welcome])
        welcomeDoc = w
        code.showTransient(w)
        updateRail()
    }

    // MARK: header / status
    func updateHeader() {
        // I4: a project chosen by project.next / prev shows at once, before it loads; the current app after the mark when
        // the project has two apps or more (I4b)
        guard let p = pendingProject ?? current else { return }
        let t = NSMutableAttributedString()
        t.add(p.name, Pal.fg, NSFont.systemFont(ofSize: 14, weight: .semibold))
        t.add(" ▾", Pal.comment, Fonts.ui)
        if p === current, p.apps.count > 1, let a = appNow() { t.add("  " + a.name, Pal.fg, Fonts.ui) }   // I4b: one app: no name
        if p.jsonui { t.add("  J", Pal.fg, NSFont.systemFont(ofSize: 13, weight: .heavy)) }
        t.addAttribute(.paragraphStyle, value: truncPara, range: NSRange(location: 0, length: t.length))
        // the polling timers call this every 15 s: only what changed is set (each set redraws)
        if header.projectButton.attributedTitle != t { header.projectButton.attributedTitle = t }
        header.modes.selected = mode.rawValue
        let w = workSummary(p.id, font: Fonts.ui)
        if header.work.attributedStringValue != w { header.work.attributedStringValue = w; header.needsLayout = true }
        if window.title != "コード閲覧 — \(p.name)" { window.title = "コード閲覧 — \(p.name)" }
    }

    /// "● 2 作業中 · ⚠ 1 回答待ち · 10 待機" (the acts of each agent are in the switcher); a question to the person is
    /// 回答待ち, a permission prompt 許可待ち, as viz says them
    func workSummary(_ pid: String, font: NSFont) -> NSAttributedString {
        let wt = NSMutableAttributedString()
        guard viz.ok else { wt.add("viz なし", Pal.comment, font); return wt }
        let w = viz.working(pid), q = viz.waiting(pid), idle = viz.idleSessions(pid)
        let bold = NSFont.systemFont(ofSize: font.pointSize, weight: .semibold)
        wt.add("● \(w.count) 作業中", w.isEmpty ? Pal.comment : Pal.mAdd, w.isEmpty ? font : bold)
        let asks = q.filter { $0.waitingOn == "question" }.count, perms = q.count - asks
        if asks > 0 { wt.add("  ·  ", Pal.comment, font); wt.add("⚠ \(asks) 回答待ち", Pal.wait, bold) }
        if perms > 0 { wt.add("  ·  ", Pal.comment, font); wt.add("⚠ \(perms) 許可待ち", Pal.wait, bold) }
        wt.add("  ·  \(idle) 待機", Pal.comment, font)
        return wt
    }

    func caretFileLine() -> Int {
        if let v = code.current?.visual { return v.selectedLine }
        guard let d = code.current, !d.fileLine.isEmpty else { return 0 }
        return Int(d.fileLine[min(code.text.caretLine, d.fileLine.count - 1)])
    }

    /// I5 (3.3 3): the actions that load a page (open, back, the tabs, the files, the projects and apps, the lists'
    /// picks); a number's own press counts in slotChoose, a click that opens in navSelected and railActivated
    static let navActions: Set<KeyAction> = [.itemOpen, .historyBack, .historyForward, .tabNext, .tabPrev, .tabReopen,
        .tabClose, .tabCloseOrWindow, .fileNext, .filePrev, .projectNext, .projectPrev, .appNext, .appPrev, .chainSlot1,
        .chainSlot2, .chainSlot3, .chainSlot4, .chainSlot5, .chainSlot6, .chainSlot7, .chainSlot8, .chainSlot9,
        .jumpBinding, .jumpTest, .attentionNext, .overlayPick, .boardToggle, .screenNext, .screenPrev]   // I5b (10): not z x c

    func updateStatus() {
        let s = NSMutableAttributedString()
        if chatTyping { s.add(VText.typing + "    ", Pal.mMod, Fonts.uiBold) }      // I5 (1): the left end
        // 03 15.11: while a sequence waits, its keys so far and the keys that go on, in place of the page's line
        if let w = input.waiting {
            seqBandUpdate()                                           // 15.12: its keys over the bar: not here too
            s.append(seqBand.superview != nil ? Self.waitingHead(w) : Self.waitingLine(w))
        } else if let d = code.current, d.isVerify {
            s.append(verifyStatus(d))
        } else if let d = code.current, let p = current {
            let fl = caretFileLine()
            s.add("\(d.rel)\(fl > 0 ? ":\(fl)" : "")", Pal.fg, Fonts.uiMono)
            if let (a, b, n) = code.layerCols {
                s.add("  列 \(grouped(a))–\(grouped(b)) / \(grouped(n))", Pal.fg, Fonts.uiMono)
            } else if code.scrolledColumn != nil {
                let lr = d.lineRange(code.text.caretLine)
                let col = code.text.selectedRange().location - lr.location + 1
                s.add("  列 \(grouped(col))", Pal.fg, Fonts.uiMono)
            }
            // another project's tab (12 2.1, 6i): no tag, git state or AI mark, which the current project's table,
            // status and transcripts would give (its own project's are not kept up while it is not the current one)
            let own = !otherProjectTab(d)
            // 手書き only for files the viewer can place; a third-party dump or a config file gets no tag
            let tracked = own && (p.table?.contains(d.rel) ?? false)
            let tag = !own || (!tracked && d.tag != "隠し") ? "" : (d.tag == "手書き" && !p.handKnown(d.rel) ? "" : d.tag)
            if !tag.isEmpty {
                s.add("  ·  ", Pal.comment, Fonts.ui)
                s.add(tag, tag == "生成" ? Pal.gen : (tag == "隠し" ? Pal.hidden : Pal.decl), Fonts.uiBold)
            }
            // a change's file (04 8.5.3) shows no git state: the main checkout's state does not apply to it
            if own, d.diffKind != .change, let st = p.status[d.rel] { s.add("  ·  git \(st)", Pal.mMod, Fonts.ui) }
            else if own && d.diffKind != .change && tracked && !d.isDiff && d.tag != "隠し" { s.add("  ·  git 変更なし", Pal.comment, Fonts.ui) }
            if own && (p.aiFiles.contains(d.rel) || (d.isDiff && d.diffKind != .change)) { s.add("  ·  ", Pal.comment, Fonts.ui); s.add("AI", Pal.mAI, Fonts.uiBold) }
            else if own && p.aiCommitFiles.contains(d.rel) { s.add("  ·  ", Pal.comment, Fonts.ui); s.add("(AI) コミット", Pal.mAI, Fonts.ui) }
            switch d.diffKind {
            case .net: s.add("  ·  差分 まとめ \(d.hunkLines.count) 塊（AI の編集 \(d.edits.count) 回）", Pal.comment, Fonts.ui)
            case .steps, .step: s.add("  ·  差分 時系列 \(d.hunkLines.count) 塊", Pal.comment, Fonts.ui)
            case .git: s.add("  ·  git 差分 \(d.hunkLines.count) 塊", Pal.comment, Fonts.ui)
            case .change: s.add("  ·  変更の差分 \(d.hunkLines.count) 塊", Pal.comment, Fonts.ui)
            case .none: break
            }
            if d.pretty, let t = KeyHints.statusPointer { s.add(t, Pal.comment, Fonts.ui) }
            if d.visual != nil { s.add("  ·  ", Pal.comment, Fonts.ui); s.add("表示", Pal.mMod, Fonts.uiBold); s.add(KeyHints.statusShown, Pal.comment, Fonts.ui) }
            else if isSpecFile(d.rel) && !d.isDiff { s.add(KeyHints.statusRaw, Pal.comment, Fonts.ui) }
            if d.visual != nil, code.spec.inspector.hint != bindingHint { code.spec.inspector.hint = bindingHint; code.spec.inspector.needsDisplay = true }
            // 11 5m: attention.next's line, until the user moves
            if let h = hoverHint ?? attnText ?? bindingHint { s.add("  ·  ", Pal.comment, Fonts.ui); s.add(h, Pal.binding, Fonts.uiMono) }
            // the hex ids of the session and agent behind a diff (the nav shows their names)
            if d.isDiff, let e = d.edits.last {
                s.add("    セッション \(e.session.prefix(8))", Pal.lineNo, Fonts.uiSmall)
                if e.agent != "main" { s.add(" · エージェント \(e.agent.prefix(8))", Pal.lineNo, Fonts.uiSmall) }
            }
        }
        if input.waiting != nil { putStatus(s); return }
        seqBandUpdate()
        if vForeignNote { s.add("  ·  " + VText.foreignRefused, Pal.wait, Fonts.ui) }      // 12 2.1 (6i)
        if let n = vChatPlaceNote { s.add("  ·  " + n, Pal.wait, Fonts.ui) }                // 12 12 (I9)
        if let n = vFollowNote { s.add("  ·  " + n, Pal.wait, Fonts.ui) }                   // 03 15.7 (I13)
        if let n = vSlotNote { s.add("  ·  " + n.text, n.warn ? Pal.wait : Pal.binding, Fonts.ui) }   // I5
        if let n = chatWheelNote, !n.isEmpty { s.add("  ·  " + n, chatWheel == nil ? Pal.wait : Pal.comment, Fonts.ui) }   // 12 14
        putStatus(s)
    }
    /// the line of a waiting sequence; how to give it up comes before the keys, which a narrow window cuts at the end
    static func waitingLine(_ w: KeyInput.Waiting) -> NSAttributedString {
        let s = waitingHead(w)
        for n in waitingItems(w) { s.add("   ", Pal.comment, Fonts.ui); s.append(n) }
        return s
    }
    static func waitingHead(_ w: KeyInput.Waiting) -> NSMutableAttributedString {
        let s = NSMutableAttributedString()
        s.add(KeyHints.waiting(w).keys, Pal.mMod, Fonts.uiBold); s.add("  \(KeyText.k(.inputCancel) ?? "Esc") でやめる", Pal.comment, Fonts.ui)
        return s
    }
    /// each key that goes on with a waiting sequence and its words
    static func waitingItems(_ w: KeyInput.Waiting) -> [NSAttributedString] {
        KeyHints.waiting(w).next.map { n in
            let s = NSMutableAttributedString()
            s.add(n.key, Pal.binding, Fonts.uiMono); s.add(" " + n.word, Pal.fg, Fonts.ui)
            return s
        }
    }
    /// 03 15.12: the keys of a sequence waiting that the status bar's line has no room for, all of them over the bar in as
    /// many rows as they take; not at once (0.4 s), so that a sequence typed through shows nothing. None waiting: gone
    func seqBandUpdate() {
        guard let w = input.waiting, Self.waitingLine(w).size().width > status.label.bounds.width - 4 else {
            seqTimer?.invalidate(); seqTimer = nil
            if seqBand.superview != nil { seqBand.removeFromSuperview() }
            return
        }
        if seqBand.superview != nil { seqBandShow(); return }
        if seqTimer == nil { seqTimer = uiTimer(0.4) { [weak self] in self?.seqTimer = nil; self?.seqBandShow(); self?.updateStatus() } }
    }
    func seqBandShow() {
        guard let w = input.waiting else { return }
        seqBand.items = Self.waitingItems(w)
        let b = root.bounds, h = seqBand.height(b.width)
        seqBand.frame = NSRect(x: 0, y: b.height - status.frame.height - h, width: b.width, height: h)
        if seqBand.superview == nil { root.addSubview(seqBand) }
    }
    /// the status bar with its left line s
    private func putStatus(_ s: NSAttributedString) {
        let labelChanged = status.label.attributedStringValue != s
        if labelChanged { status.label.attributedStringValue = s }
        let cm = columnsMarker()
        status.setMarks(nav: cm.nav, rail: cm.rail)
        header.navButton.shown = !navHidden; header.railButton.shown = !railHidden
        header.navButton.toolTip = navHidden ? VText.sideNavShow : VText.sideNavHide
        header.railButton.toolTip = railHidden ? VText.sideRailShow : VText.sideRailHide
        let r = NSMutableAttributedString()
        r.add(viz.ok ? "viz ✓" : "viz なし", viz.ok ? Pal.mAdd : Pal.comment, Fonts.ui)
        r.add("    ", Pal.comment, Fonts.ui)
        if rec == nil { r.add(memOverride ?? "mem \(Int((Double(physFootprintBytes()) / 1048576).rounded())) MB", Pal.fg, Fonts.uiMono) }   // REC: not in the video
        // the 5 s tick: nothing is set (and nothing redrawn) when the text is the same
        if status.right.attributedStringValue != r { status.right.attributedStringValue = r; status.needsLayout = true }
        else if labelChanged { status.needsLayout = true }
    }

    /// caret moved: status, rail highlight and (after a pause) where the binding under the caret goes
    func caretChanged() {
        vForeignNote = false                                          // 12 2.1 (6i): the page moved
        vChatPlaceNote = nil                                             // 12 12 (I9): the page moved
        if chatWheel == nil { chatWheelNote = nil }                   // 12 14.1: a refusal's words go with it
        reviewSelectionChanged()                                      // 04 8.4
        if bindingHint != nil { bindingHint = nil }
        hoverHint = nil
        if attnHold == 0 { attnLine = nil }       // 11 5m: not while attention.next's page builds or selects again
        updateStatus()
        hintTimer?.invalidate()
        hintTimer = uiTimer(0.15) { [weak self] in self?.resolveHint(); self?.code.updateCrumb() }
        chatRefresh()                                                 // 12 2.1: only while the panel is open
    }
    func bindingUnderCaret() -> String? {
        if code.specOn != nil { return specBinding() }
        guard let d = code.current, !d.isDiff else { return nil }
        let l = code.text.caretLine
        let lr = d.lineRange(l)
        let s = (d.text as NSString).substring(with: lr)
        guard s.contains("@{") else { return nil }
        let col = code.text.selectedRange().location - lr.location
        let ms = Lexer.binding.matches(in: s, range: NSRange(location: 0, length: (s as NSString).length))
        guard let m = ms.first(where: { col >= $0.range.location && col <= $0.range.location + $0.range.length }) else { return nil }
        return (s as NSString).substring(with: m.range(at: 1))
    }
    func resolveHint() {
        // 12 2.1 (6i): another project's tab: no hint read from the current project; a search begun before is dropped
        if let d = code.current, otherProjectTab(d) { hintGen += 1; bindingHint = nil; updateStatus(); return }
        if let h = verifyHint() { hintGen += 1; bindingHint = h.isEmpty ? nil : h; updateStatus(); return }
        if code.specOn != nil, let (m, path) = specApi(), let p = current {
            // an endpoint: its line in the OpenAPI file (the index is kept per file and checked against its stamp)
            hintGen += 1
            let gen = hintGen, app = specApp
            DispatchQueue.global(qos: .userInitiated).async {
                let hits = p.apiHits(m, path, app: app)
                DispatchQueue.main.async { [weak self] in
                    guard let self, gen == self.hintGen else { return }
                    if let f = hits.first { self.bindingHint = KeyHints.bind("\((f.rel as NSString).lastPathComponent):\(f.line)" + (hits.count > 1 ? " ほか \(hits.count - 1)" : "")) }
                    else { self.bindingHint = KeyHints.bind("API の定義が見つかりません") }
                    self.updateStatus()
                }
            }
            return
        }
        if code.specOn != nil, let h = specStaticHint() { hintGen += 1; bindingHint = h.isEmpty ? nil : h; updateStatus(); return }
        guard let name = bindingUnderCaret(), let p = current, let d = code.current else { return }
        let ch = p.screen(for: d.rel).map { chainFor($0.0, $0.1) } ?? chain
        let key = (current?.id ?? "") + "|" + (ch.map { $0.app.dir + "|" + $0.screen } ?? "") + "|" + name   // per project, like chainCache
        hintGen += 1
        let gen = hintGen
        let show: ([Hit]) -> Void = { [weak self] hits in
            guard let self, gen == self.hintGen else { return }
            if let f = hits.first { self.bindingHint = KeyHints.bind("\((f.rel as NSString).lastPathComponent):\(f.line)" + (hits.count > 1 ? " ほか \(hits.count - 1)" : "")) }
            else { self.bindingHint = KeyHints.bind("見つかりません") }
            self.updateStatus()
        }
        if let c = hintCache[key] { show(c); return }
        let tg = p.tableGen                                         // 03 2.8: a hint read across a list change is not kept
        DispatchQueue.global(qos: .userInitiated).async {
            let hits = p.bindingHits(name, chain: ch)
            DispatchQueue.main.async {
                if p.tableGen == tg { self.hintCache[key] = hits; if self.hintCache.count > 64 { self.hintCache.removeAll() } }
                show(hits)
            }
        }
    }

    // MARK: nav
    func rebuildNav(keepExpansion: Bool) {
        guard let p = current else { return }
        let expanded = keepExpansion ? expandedRels() : []
        layoutNav()
        let sel = nav.selected?.rel
        switch mode {
        case .tree:
            navTitle.stringValue = "ツリー — \(grouped(p.table?.count ?? 0)) 件  ·  変更 \(p.status.count + p.untracked.count)"
            nav.reload(TreeBuilder(p, showNoise: showNoise).roots())
        case .screens:
            navTitle.stringValue = "画面 — アプリごと"
            nav.reload(screensRoots(p))
            for it in nav.roots.prefix(2) { nav.outline.expandItem(it) }   // the first two apps (see appOrder) start open
        case .changes:
            navTitle.stringValue = "変更 — AI（トランスクリプト）と git"
            nav.reload(changesRoots(p, viz: viz, seen: seenDate(p), review: vListInfo()))
            // every file row is open by default: sessions, their agents, the git groups
            for s in nav.roots where s.k == .session {
                nav.outline.expandItem(s)
                // submodule working trees stay closed (one can hold a hundred files); the main tree and the commits open
                for a in s.kids() where a.k == .agent || a.rel == "git:wt:" || a.rel == "git:commits" {
                    nav.outline.expandItem(a)
                    if a.rel == "git:commits" { for x in a.kids() where x.rel == "git:commits:hand" { nav.outline.expandItem(x) } }
                    // app · screen groups open: their 仕様 / 文章 rows show
                    for g in a.kids() where g.k == .group && (g.rel ?? "").hasPrefix("scr:") { nav.outline.expandItem(g) }
                }
            }
        }
        if keepExpansion { restoreExpansion(expanded) }
        if let sel, selectRel(sel, expand: false) == nil, mode == .changes { selectReviewRow(sel) }
        updateHeader()
        updateCrumb()
        scheduleRelief()
    }

    func expandedRels() -> [String] {
        var out: [String] = []
        for r in 0..<nav.outline.numberOfRows { if let it = nav.outline.item(atRow: r) as? NavItem, nav.outline.isItemExpanded(it), let rel = it.rel { out.append(rel) } }
        return out
    }
    func restoreExpansion(_ rels: [String]) {
        for rel in rels { for r in 0..<nav.outline.numberOfRows { if let it = nav.outline.item(atRow: r) as? NavItem, it.rel == rel { nav.outline.expandItem(it); break } } }
    }

    /// expand the tree down to `rel` and select it (centred when `center`)
    /// 04 6.4: a change row inside an open group (「ほか N 件」, 「14 日より前のブランチ N 件」) is selected again; closed
    /// groups stay closed.
    func selectReviewRow(_ sel: String) {
        for g in nav.roots where (g.rel == "review:old" || g.rel == "review:more") && nav.outline.isItemExpanded(g) {
            if let it = g.kids().first(where: { $0.rel == sel }) { nav.select(it); return }
        }
    }

    @discardableResult func selectRel(_ rel: String, expand: Bool = true, center: Bool = false) -> NavItem? {
        var items = nav.roots
        var found: NavItem?
        while true {
            guard let it = items.first(where: { i in guard let r = i.rel else { return false }; return r == rel || (i.k == .dir && rel.hasPrefix(r + "/")) }) else { break }
            if it.rel == rel { found = it; break }
            if !expand && !nav.outline.isItemExpanded(it) { break }
            nav.outline.expandItem(it)
            items = it.kids()
        }
        if let f = found { if center { nav.center(f) } else { nav.select(f) } }
        return found
    }

    /// "where am I": the open file is selected and centred in the nav on every tab switch or jump
    func revealInNav(_ d: CodeDoc) {
        if case .review = d.view { revealReviewInNav(d); return }
        guard !otherProjectTab(d) else { updateCrumb(); return }      // 12 2.1 (6i): no row of the current project chosen
        guard let p = current, !d.rel.isEmpty else { return }
        switch mode {
        case .tree:
            selectRel(d.rel, expand: true, center: true)
        case .screens:
            guard let (app, s) = p.screen(for: d.rel), let appItem = nav.roots.first(where: { $0.app === app }) else { return }
            nav.outline.expandItem(appItem)
            if let it = appItem.kids().first(where: { $0.screen == s }) { nav.center(it) }
        case .changes:
            guard d.isDiff else { return }
            // the row chosen is the one whose page this is (navRowShown: d is the current page; its git row for the git
            // diff, an AI change's row under any agent for the AI diff): it stays, centred as the tree's and the
            // screens' rows are (03 15.3, I3f, I3g)
            if let sel = nav.selected, navRowShown(sel) { nav.center(sel); break }
            // else the first row that shows it (a git diff: the file's git row, under the AI changes' rows of the same
            // path); none: the first row of that path, as before (I3h)
            let rows = (0..<nav.outline.numberOfRows).compactMap { nav.outline.item(atRow: $0) as? NavItem }
            if let it = rows.first(where: { navRowShown($0) })
                ?? rows.first(where: { ($0.k == .change || $0.k == .gitFile) && $0.rel == d.rel }) { nav.center(it); return }
        }
        updateCrumb()
    }

    @objc func navScrolled() { updateCrumb() }

    /// the pinned path of the first visible row ("mobile › …-android › app › src"), middle parts dropped first
    func updateCrumb() {
        // the selected row's ancestors when it is in view, else those of the first visible row
        var segs = nav.topAncestors()
        if let sel = nav.selected {
            let r = nav.outline.row(forItem: sel)
            if r >= 0, nav.scroll.contentView.bounds.intersects(nav.outline.rect(ofRow: r)) { segs = nav.ancestors(of: sel) }
        }
        if mode == .tree, let p = current { segs.insert(p.name.hasSuffix("/") ? String(p.name.dropLast()) : p.name, at: 0) }
        // Screens: the app row stays pinned in full ("mobile 93 · 関連あり 83")
        let avail = navCrumb.bounds.width - 4
        func make(_ ss: [String]) -> NSAttributedString {
            let m = NSMutableAttributedString()
            for (i, s) in ss.enumerated() {
                if i > 0 { m.add(" › ", Pal.comment, Fonts.uiSmall) }
                let last = i == ss.count - 1
                m.append(last ? nameRun(s, Pal.fg, NSFont.systemFont(ofSize: 11, weight: .semibold)) : attr(s, Pal.comment, Fonts.uiSmall))
            }
            return m
        }
        // drop the middle segments first ("app › … › view"), then cut the last name in its middle
        var a = make(segs)
        while a.size().width > avail && segs.count > 2 && !(segs.count == 3 && segs[1] == "…") {
            if segs[1] == "…" { segs.remove(at: 2) } else { segs[1] = "…" }
            a = make(segs)
        }
        navCrumb.attributedStringValue = segs.isEmpty ? attr("", Pal.comment, Fonts.uiSmall) : fitMiddle(a, width: avail)
    }

    /// I4h (03 15.4): the current project's page of the file (not a diff) is the page on screen. A click on a row is
    /// the outline's selection change (onSelect) and then its action (onActivate): the first opens the page, the
    /// second finds it on screen, and opening it again records nothing (one click, one page on back)
    func filePageShown(_ rel: String) -> Bool {
        guard let d = code.current, !d.isDiff, d.view == .file, d.rel == rel else { return false }
        return (d.projectId ?? current?.id) == current?.id
    }

    /// later-a A4: the page openMaybeScreen would open for the screen (its board under the board view, else the spec's
    /// file) is the page on screen (later-a-b: the other one is another page, recorded when left)
    func screenPageShown(_ rel: String) -> Bool {
        guard let d = code.current, !d.isDiff, d.rel == rel, (d.projectId ?? current?.id) == current?.id else { return false }
        if prefs.p.screenView == "board", let p = current, let (app, s) = p.screen(for: rel), app.specPath(s) == rel { return d.view == .board }
        return d.view == .file
    }
    /// later-a A4: the change's review page is the page on screen
    func reviewPageShown(_ id: String) -> Bool {
        guard let d = code.current, case .review(let x) = d.view, x == id else { return false }
        return d.reviewProject == current?.id
    }

    /// later-a A5: the current project's diff of this kind (git's, or the AI changes' net) is the page on screen.
    /// later-a-b: the net's page is also the steps buildNetDiffDoc gave in its place (netFallback); steps the user
    /// chose are not (the row goes back to the net)
    func diffPageShown(_ rel: String, _ kind: DiffKind) -> Bool {
        guard let d = code.current, d.rel == rel, d.diffKind == kind || (kind == .net && d.diffKind == .steps && d.netFallback) else { return false }
        return (d.projectId ?? current?.id) == current?.id
    }

    func navSelected(_ it: NavItem, activate: Bool) {
        guard let p = current else { return }
        switch it.k {
        case .file:
            if let r = it.rel { openFile(r, record: !(activate && filePageShown(r))) }
        case .gitFile:
            if let r = it.rel, !diffPageShown(r, .git) { diffBuilds += 1; code.show(buildGitDiffDoc(p, rel: r)) }   // later-a A5
        case .change:
            if let r = it.rel, !diffPageShown(r, .net) { diffBuilds += 1; openDiff(r, edits: it.edits) }   // later-a A5
        case .review:
            // 04 6.4: selecting alone does not build; Enter, a click or a double click opens and moves the focus
            if activate, let id = it.changeId { openReview(id, record: !reviewPageShown(id)); setFocus(.code) }   // later-a A4
        case .screen:
            if let app = it.app, let s = it.screen {
                chain = chainFor(app, s)
                updateRail()
                if activate { openMaybeScreen(app.specPath(s), record: !screenPageShown(app.specPath(s))) }   // later-a A4
            }
        case .fold:
            if activate { toggleNoise() }
        case .jump:
            // "Enter で git へ": the git group, open and in the middle of the list
            if activate, let g = nav.roots.first(where: { $0.rel == it.rel }) { nav.outline.expandItem(g); nav.center(g) }
        case .untracked:
            openUntracked(it.rel ?? "")
        default:
            if activate, it.expandable { if nav.outline.isItemExpanded(it) { nav.outline.collapseItem(it) } else { nav.outline.expandItem(it) } }
        }
    }

    func railActivated(_ it: NavItem) {
        // 12 2.1 (6h): a row that opens (a chain's file, a slot, a git hunk built again, an AI change's diff) opens
        // nothing from another project's tab; a row that moves in the tab (a hunk of the diff, a declaration) does.
        // Every kind is named (6i): a kind added is decided here when it is compiled
        let opens: Bool
        switch it.k {
        case .chainFile, .slot, .ghunk, .aiEdit, .diffView, .step: opens = true
        case .hunk, .decl: opens = false
        case .dir, .file, .fold, .untracked, .app, .screen, .header, .session, .agent, .change, .group, .outside, .message,
             .gitFile, .rule, .jump, .review: return              // the nav's rows and the rail's messages: nothing here
        }
        if opens, let d = code.current, otherProjectTab(d) { refuseForeign(); return }
        switch it.k {
        case .chainFile: if let r = it.rel { openMaybeScreen(r) }
        case .hunk: if let l = it.line { code.goTo(displayLine: l) }
        case .slot: if let i = it.line { slot(i + 1) }
        case .decl: if let l = it.line { code.goTo(fileLine: l) }
        case .ghunk: if let i = it.line { toggleHunk(i) }
        case .aiEdit: if let r = it.rel { openDiff(r) }
        case .diffView: if let r = it.rel { openDiff(r, kind: it.line == 1 ? .steps : .net) }
        case .step: if let r = it.rel, let i = it.line { openDiff(r, kind: .step, step: i) }
        case .dir, .file, .fold, .untracked, .app, .screen, .header, .session, .agent, .change, .group, .outside, .message,
             .gitFile, .rule, .jump, .review: break
        }
    }

    // MARK: attention.next (11 5m)

    /// With the focus in the left list showing 変更: the next new change; else on a board: the next red part
    /// (verifyNextRed); else a beep
    func attentionNext() {
        let inCode = window.firstResponder === code.text || window.firstResponder === code.spec.canvas
        let inRail = window.firstResponder === rail.nav.outline
        if !inCode && !inRail && !navBox.isHidden && mode == .changes { attentionNextChange(); return }
        if verifyNextRed() { return }
        attentionDone(nil)
    }

    /// 11 5m 1: a row the list shows as new: an AI edit's file row the list does not draw faded (isNewer), a change of
    /// 「レビュー待ちの変更」 by REVIEW row's new= (not uncommitted, its tip at or after 前回見た所); with no 前回見た所,
    /// every such row. The other rows (the working tree's, the day's commits') carry no time: never new
    func attentionIsNew(_ it: NavItem, _ p: Project, _ seen: Date?) -> Bool {
        switch it.k {
        case .change: return !it.faded
        case .review:
            guard let s = seen else { return true }
            guard let id = it.changeId, let ch = p.changes.first(where: { $0.id == id }) else { return false }
            return ch.kind != .uncommitted && ch.tipTime >= s
        default: return false
        }
    }

    /// 11 5m 1: the first new row below the selection (round to the first when there is none below), its folded parents
    /// opened; opened as item.open opens it (the same history), the focus kept in the list
    func attentionNextChange() {
        guard let p = current else { attentionDone(nil); return }
        let seen = seenDate(p)
        // every row in the list's order, open or folded, with its parents (a group that makes its rows when opened holds
        // none that can be new)
        var all: [(it: NavItem, parents: [NavItem])] = []
        func walk(_ items: [NavItem], _ parents: [NavItem]) {
            for it in items {
                all.append((it, parents))
                if let ks = it.children { walk(ks, parents + [it]) }
            }
        }
        walk(nav.roots, [])
        let fresh = all.indices.filter { attentionIsNew(all[$0].it, p, seen) }
        guard !fresh.isEmpty else { attentionDone(nil); return }
        let cur = nav.selected.flatMap { s in all.firstIndex { $0.it === s } } ?? -1
        let after = fresh.firstIndex { $0 > cur }
        let k = after ?? 0
        let (it, parents) = all[fresh[k]]
        for a in parents { nav.outline.expandItem(a) }
        nav.select(it)
        if it.k == .review, let id = it.changeId { openReview(id) } else { navSelected(it, activate: true) }
        if nav.selected !== it { nav.select(it) }       // the open's "where am I" can pick another row of the same file
        setFocus(.nav)
        attentionDone(VText.attnChanges, n: k + 1, total: fresh.count, wrap: after == nil)
    }

    /// 11 5m: the band's line for a jump (n of total, and when it went round to the first), for the page shown now
    /// (attnLine); nil: nowhere to go, a beep
    func attentionDone(_ text: ((Int, Int) -> String)?, n: Int = 0, total: Int = 0, wrap: Bool = false) {
        attnLast = AttnResult(n: n, total: total, wrap: wrap, beep: text == nil)
        guard let text else { appBeep(); return }
        hoverHint = nil
        attnLine = code.current.map { ($0.pageKey, text(n, total) + (wrap ? " · " + VText.attnWrapped : "")) }
        updateStatus()
    }

    /// 11 5m: the mouse moved on a verification page: attention.next's line goes
    func attnPointerMoved() {
        if attnLine != nil { attnLine = nil; updateStatus() }
    }

    func chainFor(_ app: JApp, _ s: String) -> Chain {
        let key = (current?.id ?? "") + "|" + app.dir + "|" + s      // 03 rail: per project (two checkouts share app.dir)
        if let c = chainCache[key] { return c }
        let c = current!.chain(app: app, screen: s)
        chainCache[key] = c
        if chainCache.count > 6 { chainCache.removeValue(forKey: chainCache.keys.first { $0 != key }!) }
        return c
    }

    /// rail: for a diff its steps; for a file its changes, then the screen's chain or an outline of declarations
    /// row 1: the screen id only (cut in the middle when long); its displayName goes to the row under it
    func chainTitle(_ c: Chain) -> String { "チェーン: \(c.screen)" }
    /// under the chain title, the same two rows for every chain: the screen's displayName ("ログイン画面", cut at its
    /// end when long), then "mobile · 関連 31 · md 25" (one 11 pt row of both is 185 pt, wider than the 208 pt rail's rows)
    func chainHead(_ c: Chain) -> NavItem {
        let t = NSMutableAttributedString()
        if let dn = c.app.displayNames[c.screen] { t.add(dn + "\n", Pal.fg, Fonts.uiSmall) }
        t.add(c.app.name, Pal.comment, Fonts.uiSmall)
        t.add("  ·  関連 \(c.relatedCount) · md \(c.mdRefs)", Pal.comment, Fonts.uiSmall)
        t.addAttribute(.paragraphStyle, value: truncPara, range: NSRange(location: 0, length: t.length))
        let it = NavItem(.message, t)
        it.height = c.app.displayNames[c.screen] == nil ? 18 : 33
        return it
    }

    func updateRail() {
        if let d = code.current, d.isVerify { verifyRail(d); return }
        guard let d = code.current, let p = current, !d.rel.isEmpty, !(d.tag.isEmpty && d.lang == .plain && !d.isDiff) else {
            // 12 2.1 (6j): another project's tab (an untracked file's: a messageDoc with its projectId)
            // shows no chain of the current project
            if let c = chain, code.current.map(otherProjectTab) != true {
                rail.show(title: chainTitle(c), items: [chainHead(c)] + chainItems(c, current: nil, rows: rail.fileRows(reserved: 9 * 20 + 74)))
            }
            else { rail.show(title: "—", items: [NavItem(.message, line([("ファイルを開くと、ここに画面のチェーンか宣言の一覧が出ます", Pal.comment, Fonts.uiSmall)]))]) }
            return
        }
        // 12 2.1 (6i): another project's tab: only what the document has (its git hunks, its outline; a diff's own
        // rows without the date last seen); no AI change, commit or chain of the current project
        let own = !otherProjectTab(d)
        if d.isDiff {
            // the tab already says Δ; a data file's last extension goes so the stem fits ("account_import_preview.texts")
            let ext = (d.title as NSString).pathExtension.lowercased()
            rail.show(title: ["yaml", "yml", "json"].contains(ext) ? (d.title as NSString).deletingPathExtension : d.title, items: diffRailItems(d, seen: own ? seenDate(p) : nil))
            if let i = rail.nav.roots.firstIndex(where: { ($0.k == .diffView && ($0.line == 0) == (d.diffKind == .net)) || ($0.k == .step && $0.line == d.stepIndex) }) { rail.nav.select(rail.nav.roots[i]) }
            return
        }
        let aiEdits = own ? p.ai?.edits.filter { $0.rel == d.rel && $0.place == .project } ?? [] : []
        let ownChain = own ? p.screen(for: d.rel).map { chainFor($0.0, $0.1) } : nil
        if own, let c = chain, mode == .screens, c !== ownChain, c.slot(of: d.rel) == nil {
            // a screen picked in the list while another file is open: preview that screen's chain only
            rail.show(title: chainTitle(c), items: [chainHead(c)] + chainItems(c, current: nil, rows: rail.fileRows(reserved: 9 * 20 + 74)))
            return
        }
        var items = fileChangeItems(d, aiEdits: aiEdits, seen: own ? seenDate(p) : nil, commits: own ? p.commits(touching: d.rel) : [])
        if own, let c = chain, c.slot(of: d.rel) != nil || ownChain != nil {
            let reserved = Int(items.reduce(0) { $0 + $1.height }) + 9 * 20 + 58
            if !items.isEmpty { items.append(sectionRow("チェーン", KeyHints.chainSection)) }
            items.insert(chainHead(c), at: 0)
            items += chainItems(c, current: d.rel, rows: rail.fileRows(reserved: reserved))
            rail.show(title: chainTitle(c), items: items, select: d.rel)
        } else {
            // the stale chain is one dim row; 1–9 still open its files
            if own, let c = chain {
                let it = NavItem(.message, line([("直前 ", Pal.comment, Fonts.uiSmall), (c.screen, Pal.comment, Fonts.uiBold), (KeyHints.chainPrev, Pal.comment, Fonts.uiSmall)], mid: 1))
                it.height = 20
                items.insert(it, at: 0)
            }
            if d.decls == nil { d.decls = Outline.of(d) }
            items += outlineItems(d.decls ?? [], header: "アウトライン")
            rail.show(title: "このファイルはチェーン外", items: items)
        }
    }

    // MARK: open
    /// a spec opens in the spec view (unless it was last read as raw JSON); `raw`: the file as it is
    func openFile(_ rel: String, fileLine: Int? = nil, record: Bool = true, raw: Bool = false) {
        guard let p = current else { return }
        if record { recordPage() }
        if !raw, isSpecFile(rel), !specPreferRaw.contains(specRawKey(p.id, rel)), openSpecVisual(p, rel, fileLine: fileLine) { return }
        let doc: CodeDoc
        // I4: a tab of this project's file (another project's tab of the same path is another file)
        if let existing = code.docs.first(where: { $0.rel == rel && !$0.isDiff && $0.visual == nil && $0.projectId == p.id }) { doc = existing } else {
            doc = buildFileDoc(p, rel: rel)
            doc.projectId = p.id
            if let ai = p.ai {
                let es = ai.edits.filter { $0.rel == rel && $0.place == .project }
                if !es.isEmpty { doc.aiLines = matchAILines(doc, es) }
            }
        }
        if let (app, s) = p.screen(for: rel) { chain = chainFor(app, s) }
        if let fl = fileLine { code.show(doc, displayLine: doc.displayLine(forFileLine: fl)) } else { code.show(doc) }
        updateStatus()
    }

    /// AI-written lines of the day in the file as it is now: each '+' line of a transcript patch is matched by its text,
    /// nearest to where the patch put it (the file may have moved since)
    func matchAILines(_ d: CodeDoc, _ es: [AIEdit]) -> Set<Int> {
        var byText: [String: [Int]] = [:]
        let ns = d.text as NSString
        for i in 0..<d.lineCount where d.fileLine[i] > 0 && d.kind[i] == LK.code {
            let s = ns.substring(with: d.lineRange(i))
            if s.trimmingCharacters(in: .whitespaces).count >= 3 { byText[s, default: []].append(Int(d.fileLine[i])) }
        }
        var out = Set<Int>()
        for e in es {
            for h in e.hunks {
                var n = h.newStart
                for l in h.lines {
                    if l.hasPrefix("+") {
                        let s = String(l.dropFirst()).replacingOccurrences(of: "\t", with: "    ")
                        if let c = byText[s], let best = c.min(by: { abs($0 - n) < abs($1 - n) }) { out.insert(best) }
                        n += 1
                    } else if !l.hasPrefix("-") { n += 1 }
                }
            }
        }
        return out
    }

    func openDiff(_ rel: String, edits: [AIEdit] = [], kind: DiffKind = .net, step: Int? = nil) {
        guard let p = current else { return }
        let all = p.ai?.edits.filter { $0.rel == rel } ?? []
        let es = all.isEmpty ? edits : all
        let d: CodeDoc
        let v = viz
        let vizName: (String) -> String? = { v.session($0)?.title }     // later-c (review): a name as the change list's
        switch kind {
        case .steps: d = buildStepsDoc(p, rel: rel, edits: es, seen: seenDate(p), vizName: vizName)
        case .step: d = buildStepsDoc(p, rel: rel, edits: es, seen: seenDate(p), only: step ?? 0, vizName: vizName)
        default: d = buildNetDiffDoc(p, rel: rel, edits: es, seen: seenDate(p), vizName: vizName)
        }
        code.show(d, displayLine: 0)
        updateStatus()
    }

    /// Enter on a working-tree hunk in the rail: the old lines appear under the change bar (again: hidden)
    func toggleHunk(_ i: Int) {
        guard let d = code.current, !d.isDiff, let p = current, i < d.gitHunks.count else { return }
        var oh = d.openHunks
        if oh.contains(i) { oh.remove(i) } else { oh.insert(i) }
        let nd = buildFileDoc(p, rel: d.rel, openHunks: oh)
        nd.aiLines = d.aiLines
        code.show(nd, displayLine: nd.displayLine(forFileLine: d.gitHunks[i].line))
    }

    /// 12 2.1 (6k): the chain docChanged makes for the tab in front, for selectProject and afterProjectLoad: none for
    /// another project's tab, a diff or a review's tab, nor for a file of no screen (nor before the project is read)
    func frontChain() -> Chain? {
        guard let d = code.current, !otherProjectTab(d), !d.isDiff, !d.isReviewTab, let p = current,
              let (app, s) = p.screen(for: d.rel) else { return nil }
        return chainFor(app, s)
    }

    func docChanged() {
        // I5b (9): a page shown is the user's move (a tab clicked, a ⌘click's jump, a link in the page, …), except what
        // slotOpenLast opens and what a project switch shows again (navQuiet)
        if navQuiet == 0 { navGen += 1 }
        followPageChanged()                                               // 03 15.7 (I13): the safety net of 3.5
        chatWheelEnd(send: false)                                                     // 12 14.5: another page or tab
        chatWheelNote = nil
        vForeignNote = false                                              // 12 2.1 (6i): the page moved
        vChatPlaceNote = nil                                             // 12 12 (I9): the page moved
        if let a = attnLine, a.key != code.current?.pageKey { attnLine = nil }      // 11 5m: another tab
        if let f = freeLookPage, f !== vPage?.2 { verifyFreeLookStop(back: false) }  // 11 5n: another page or tab
        code.spec.canvas.pointer = nil                // 11 5n (I11b): known again when it moves on the canvas
        updateStatus()
        if let d = code.current, otherProjectTab(d) { chain = nil }        // 12 2.1 (6h): no chain of the current project
        else if let d = code.current, !d.isDiff, let p = current, let (app, s) = p.screen(for: d.rel) { chain = chainFor(app, s) }
        updateRail()
        if let d = code.current { revealInNav(d) }
        verifyTick()
        reviewForget()                                                // 04 8.1: reviews whose tab is closed go
        reviewShownStale()                                            // 04 10.1: a tab shown again after its change moved
        placesShown()                                                 // I4: the project's last page, its app's, the heading
        chatRefresh()                                                 // 12 2.1: only while the panel is open
    }

    /// 11 5j: a tab's × and the wheel button on a tab close a tab here (x and ⌘W call code.close, which ends in the
    /// same tabClosed); not while the send / merge dialog, its preparation or a list is up (the keys wait there too, 05 7.1)
    func closeTab(_ d: CodeDoc) {
        if confirm != nil || overlay != nil || actions.busy { appBeep(); return }
        rememberClosed(d)                                             // 03 15.3: ⌘⇧T opens it again
        code.close(d)
    }
    /// after any tab closes (the end of CodePane.close): the reviews whose tab is gone go now (04 8.1), and the freed
    /// pages are handed back once things settle
    func tabClosed() {
        reviewForget()
        scheduleRelief()
    }

    // MARK: modes / noise
    var navWidthBeforeChanges: CGFloat?
    func setMode(_ m: Mode) {
        if mode == .changes && m != .changes { markSeen() }
        if m == .changes && mode != .changes, navBox.frame.width < 320 {
            navWidthBeforeChanges = navBox.frame.width
            split.setPosition(320, ofDividerAt: 0)
        } else if m != .changes && mode == .changes, let w = navWidthBeforeChanges {
            navWidthBeforeChanges = nil
            split.setPosition(w, ofDividerAt: 0)
        }
        let entering = m == .changes && mode != .changes
        mode = m
        header.modes.selected = m.rawValue
        if entering, let p = current, Date().timeIntervalSince(p.changesAt) >= 10 { refreshChangesAsync(p) }   // 04 4.9 U2
        if entering, let p = current { rescanTranscripts(p) }
        rebuildNav(keepExpansion: false)
        updateRail()
        if let d = code.current { revealInNav(d) }
    }
    func toggleNoise() { showNoise.toggle(); rebuildNav(keepExpansion: true) }

    // MARK: seen.json (the viewer's only write; scenario runs never write)
    func loadSeen() {
        if let d = FileManager.default.contents(atPath: opts.stateDir + "/seen.json"), let j = try? JSONSerialization.jsonObject(with: d) as? [String: String] { seenMap = j }
    }
    func seenDate(_ p: Project) -> Date? { opts.seen ?? seenMap[p.id].flatMap { ISO8601DateFormatter().date(from: $0) } }
    func markSeen() {
        guard opts.scenario == nil, let p = current else { return }
        seenMap[p.id] = ISO8601DateFormatter().string(from: Date())
        try? FileManager.default.createDirectory(atPath: opts.stateDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let path = opts.stateDir + "/seen.json"
        if let d = try? JSONSerialization.data(withJSONObject: seenMap) {
            FileManager.default.createFile(atPath: path, contents: d, attributes: [.posixPermissions: 0o600])
        }
    }

    // MARK: overlays
    /// 12 1.1: the lists that open downward (the binding chooser, the spec's and the review's place lists) end above
    /// the chat panel and start under the top row; what does not fit scrolls in the list. Closed, this is the frame
    /// they had (R >= 454).
    /// The overlay remembers its rows, so a resized window puts it here again (layoutRoot).
    func bottomListFrame(_ o: Overlay, rows: Int) -> NSRect {
        o.bottomRows = rows
        let f = overlayFrame(o)
        let h = min(CGFloat(min(rows, 12)) * 24 + 76, split.frame.maxY - 16 - 52)
        return NSRect(x: f.minX, y: max(52, split.frame.maxY - h - 16), width: f.width, height: h)
    }
    func overlayFrame(_ o: Overlay) -> NSRect {
        let b = root.bounds
        let w: CGFloat = min(o.preferredWidth ?? 820, b.width - 80)
        let h: CGFloat = o.fitsRows ? min(b.height - 120, o.rowsHeight) : o.kind == "legend" ? min(b.height - 80, o.contentHeight + 84) : (o.kind == "help" ? (o.contentHeight > 0 ? min(b.height - 52, o.contentHeight + 84) : 640) : (o.kind == "peek" ? 420 : min(560, b.height - 120)))
        return NSRect(x: (b.width - w) / 2, y: 52, width: w, height: h)
    }
    func present(_ o: Overlay) {
        endSequence("window")
        closeOverlay()
        cancelSwitch()                                                // I4b: a list over the window: no switch comes after it
        overlay = o
        o.frame = overlayFrame(o)
        scrim.frame = root.bounds
        root.addSubview(scrim)
        root.addSubview(o)
        if let i = o.input { window.makeFirstResponder(i) }
        scheduleRelief()
    }
    func closeOverlay() {
        let d = overlay?.onDismiss
        if overlay != nil { scheduleRelief() }
        overlay?.removeFromSuperview(); overlay = nil
        scrim.removeFromSuperview()
        if focus == .chat { setFocus(.chat) } else { window.makeFirstResponder(focus == .code ? code.focusView : nav.outline) }   // 12 5.1
        d?()
    }

    // the send / merge confirmation dialog (05 7.1)
    func confirmFrame(_ v: VConfirm) -> NSRect {
        let b = root.bounds
        let w = min(760, b.width - 80)
        v.rootHeight = b.height
        let h = min(v.neededHeight(width: w), b.height - 82)
        return NSRect(x: (b.width - w) / 2, y: 52, width: w, height: h)
    }
    func presentConfirm(_ v: VConfirm) {
        endSequence("window")
        closeOverlay()
        cancelSwitch()                                                // I4b
        confirm?.removeFromSuperview()
        confirm = v
        scrim.frame = root.bounds
        root.addSubview(scrim); root.addSubview(v)
        v.isHidden = false
        v.frame = confirmFrame(v)
        v.onResize = { [weak self, weak v] in guard let self, let v, self.confirm === v else { return }; v.frame = self.confirmFrame(v) }
        window.makeFirstResponder(v)
        scheduleRelief()
    }
    /// 05 7.1: from begin until the dialog shows, the scrim takes the clicks (keys wait in handleInput)
    func holdForAction() {
        scrim.frame = root.bounds
        if scrim.superview == nil { root.addSubview(scrim) }
    }
    func releaseHold() {
        if confirm == nil && overlay == nil { scrim.removeFromSuperview() }
    }
    func closeConfirm() {
        guard let v = confirm else { releaseHold(); return }
        v.removeFromSuperview(); confirm = nil
        scrim.removeFromSuperview()
        if focus == .chat { setFocus(.chat) } else { window.makeFirstResponder(focus == .code ? code.focusView : nav.outline) }   // 12 5.1
        scheduleRelief()
    }

    @objc func openSwitcherAction() { openSwitcher() }
    func openSwitcher() {
        let o = Overlay(kind: "switch", title: "プロジェクト（viz と同じ並び）", withInput: false, hintText: KeyHints.switcher)
        var items: [OverlayItem] = []
        var firstLineW: CGFloat = 0
        for p in projects {
            let cur = p === current
            let w = viz.working(p.id), q = viz.waiting(p.id)
            let t = NSMutableAttributedString()
            t.add(cur ? "▶ " : "   ", Pal.mMod, Fonts.uiBold)
            t.add(p.name, Pal.fg, cur ? Fonts.uiBold : Fonts.ui)
            if p.jsonui { t.add("  J", Pal.fg, NSFont.systemFont(ofSize: 12.5, weight: .heavy)) }
            t.add("   \(p.displayRoot)", Pal.comment, Fonts.uiSmall)
            // 作業中 / 回答・許可（待ち） / 待機 as right-aligned columns, blank when 0
            let idle = viz.idleSessions(p.id)
            let cols: [NSAttributedString?] = [
                w.isEmpty ? nil : attr("● \(w.count)", Pal.mAdd, Fonts.uiBold),
                q.isEmpty ? nil : attr("⚠ \(q.count)", Pal.wait, Fonts.uiBold),
                idle == 0 ? nil : attr("\(idle)", Pal.comment, Fonts.ui)]
            firstLineW = max(firstLineW, t.size().width)
            var h: CGFloat = 26
            let shown = q + w
            for a in shown.prefix(3) {
                // whose act it is: the session's name, dim and cut to about 20 characters ("ホーム改修 · 考え中")
                t.add("\n        ", Pal.comment, Fonts.uiSmall)
                if a.state == "waiting" { t.add("⚠ ", Pal.wait, Fonts.uiSmall) }
                var who = viz.session(a.sessionId).map { $0.title.isEmpty ? $0.label : $0.title } ?? ""
                if who.count > 20 { who = String(who.prefix(19)) + "…" }
                if !who.isEmpty { t.add(who + "  ·  ", Pal.comment, Fonts.uiSmall) }
                t.add(String(a.act.prefix(90)), Pal.fg, Fonts.uiSmall)
                if let f = a.target { t.add("  " + f, Pal.comment, Fonts.uiSmall) }
            }
            if shown.count > 3 { t.add("\n        … ほか \(shown.count - 3)", Pal.comment, Fonts.uiSmall) }
            t.addAttribute(.paragraphStyle, value: truncPara, range: NSRange(location: 0, length: t.length))
            h += CGFloat(min(shown.count, 3) + (shown.count > 3 ? 1 : 0)) * 16
            items.append(OverlayItem(title: t, height: h, cols: cols) { [weak self] in self?.selectProject(p) })
        }
        if !viz.ok { items.append(OverlayItem(title: attr("viz なし — 引数のルートだけ", Pal.comment)) {}) }
        o.colTitles = ["作業中", "回答・許可", "待機"]
        // as wide as the longest project line plus the three count columns (act lines are cut at their end)
        o.preferredWidth = max(600, min(820, firstLineW + 3 * overlayColW + 64))
        o.setItems(items)
        if let i = projects.firstIndex(where: { $0 === current }) { o.select(i) }
        present(o)
        o.frame.size.height = min(o.frame.height, items.reduce(0) { $0 + $1.height } + 84)
    }

    /// project.next / prev (and the project list's }, {): the heading at once, the project 0.3 s after the last press
    /// (I4, 03 15.4: pressed in a row, only the last one loads)
    func cycleProject(_ d: Int) {
        followWant = nil                                  // I13w (1 節 3): another switch drops a follow waiting
        guard !projects.isEmpty, let i = projects.firstIndex(where: { $0 === (pendingProject ?? current) }) else { return }
        settleProject(projects[(i + d + projects.count) % projects.count])
    }

    /// I4's switch (and I5's numbers): the heading at once, the project 0.3 s after the last press; only the last loads
    func settleProject(_ to: Project) {
        if talkRefuses("project") { return }        // I7: the project stays the press's while speaking
        pendingApp = nil
        pendingProject = to
        switchFromDoc = code.current
        updateHeader()
        switchSettle.press { [weak self] in
            guard let self else { return }
            self.pendingProject = nil
            // I4b: not under a list, the send / merge dialog or its preparation. 03 15.7 (I13b): no switch stops the
            // follow with 3.1's words (a switch, with none: selectProject)
            if self.switchBlocked || to === self.current {
                self.slotOfflineWant = nil; self.followWant = nil; self.updateHeader(); self.followStop(.user)   // I13w: no move
            } else { self.selectProject(to) }
        }
    }

    func openQuick() {
        guard let p = current, let t = p.table else { return }
        let o = Overlay(kind: "quick", title: "ファイルを開く", withInput: true, placeholder: "あいまい検索（追跡ファイル \(grouped(t.count)) 件）", hintText: KeyHints.quick)
        o.filter = { [weak self] q in
            guard self != nil else { return [] }
            let ql = Array(q.lowercased().utf8)
            if ql.isEmpty { return [] }
            var scored: [(Int, Int)] = []
            t.forEach(in: 0..<t.count) { i, ptr, n in
                var base = n; while base > 0 && ptr[base - 1] != 47 { base -= 1 }
                func sub(_ from: Int) -> (Bool, Int, Int) {
                    var qi = 0, bonus = 0, last = -2, first = -1
                    for k in from..<n where qi < ql.count {
                        var ch = ptr[k]; if ch >= 65 && ch <= 90 { ch += 32 }
                        if ch == ql[qi] { if first < 0 { first = k }; bonus += (k == last + 1 ? 3 : 1); last = k; qi += 1 }
                    }
                    return (qi == ql.count, bonus, first)
                }
                let (inBase, bb, bf) = sub(base)
                var score: Int
                if inBase { score = 10_000 + bb * 40 + (bf == base ? 400 : 0) - (n - base) * 6 }
                else { let (inPath, pb, _) = sub(0); guard inPath else { return true }; score = pb * 20 - n }
                if p.isGenerated(String(decoding: UnsafeBufferPointer(start: ptr, count: n), as: UTF8.self), checkBanner: false) { score -= 600 }
                scored.append((score, i))
                return true
            }
            scored.sort { $0.0 > $1.0 }
            return scored.prefix(60).map { (_, i) in
                let path = t.path(i)
                let gen = p.isGenerated(path, checkBanner: false)
                let tt = line([((path as NSString).lastPathComponent, gen ? Pal.gen : Pal.fg, Fonts.ui), (gen ? "  生成" : "", Pal.gen, Fonts.uiSmall), ("   " + (path as NSString).deletingLastPathComponent, Pal.comment, Fonts.uiSmall)], mid: 0)
                return OverlayItem(title: tt) { [weak self] in self?.closeOverlay(); self?.openMaybeScreen(path) }
            }
        }
        present(o)
    }

    /// the in-page find's window; up (15.12, find.backward): Enter searches up from the caret
    func openFind(up: Bool = false) {
        let o = Overlay(kind: "find", title: "ファイル内を探す" + (up ? "（上へ）" : ""), withInput: true, placeholder: "語（大小を区別しない）", hintText: KeyHints.find)
        o.input?.stringValue = findTerm
        o.onSubmitText = { [weak self] s in self?.findTerm = s; self?.closeOverlay(); if up { self?.search(-1) } else { self?.search(1, fromStart: true) } }
        present(o)
        o.frame = NSRect(x: o.frame.minX, y: o.frame.minY, width: o.frame.width, height: 110)
    }
    /// 03 15.12 (find.forward, find.backward; Emacs' Ctrl-S, Ctrl-R): pressed right after a search of theirs, in the page it
    /// moved in, the next match down (1) or up (-1); else the find's window
    func searchOn(_ d: Int) {
        if justSearched?.on == true { search(d, on: true) } else { openFind(up: d < 0) }
    }
    /// the last search when it moved at the press before this one (or at this one), in the page in front
    private var justSearched: (press: Int, page: String?, from: SearchStart, on: Bool)? {
        searched.flatMap { $0.press >= pressNo - 1 && $0.page == frontPage ? $0 : nil }
    }
    /// the same in the find's window (overlay.findNext, overlay.findPrev): what is typed there is searched for at once. From
    /// a match shown (a range selected) on to the next one, not to it again
    func searchFrom(_ o: Overlay, _ d: Int) {
        guard let t = o.input?.stringValue, !t.isEmpty else { appBeep(); return }
        findTerm = t
        closeOverlay()
        search(d, fromStart: d > 0 && code.text.selectedRange().length == 0, on: true)
    }
    /// a search of the page (the window's Enter, find.next and find.prev, find.forward and find.backward), and where it
    /// began, for page.cancel: the first one's place while they follow one another. on: find.forward and find.backward go on
    /// from it without the window
    func search(_ d: Int, fromStart: Bool = false, on: Bool = false) {
        let here = justSearched?.from.still(code) ?? SearchStart(code)
        searched = findNext(d, fromStart: fromStart) ? (pressNo, frontPage, here, on) : nil
    }
    /// 03 15.12 (page.cancel; Emacs' Ctrl-G): right after a search, back to the place it began at, when the page is still the
    /// one it was made in (not built again: its items and lines are others); else, with the focus on the board, what
    /// board.deselect does; else a beep
    func pageCancel(onBoard: Bool) {
        if let s = justSearched?.from.still(code) {
            searched = nil
            if let f = code.specOn, let v = f.v {
                if v.folded != s.folded { v.folded = s.folded; v.layout(width: f.canvas.bounds.width) }      // a match in a fold opened them
                if let i = s.item { f.select(i) } else { _ = verifyDeselect(); v.verify?.lastPick = s.lastPick }
                f.needsLayout = true; f.layoutSubtreeIfNeeded()       // the pane under the page, as high as that item's again
                // another scale since (a pinch, the wheel): the offsets were the other's, and the selection is in sight
                if s.scale == VZoom.pct { f.canvas.setOffset(s.offset.y); f.canvas.setOffsetX(s.offset.x) }
            } else {
                code.text.setSelectedRange(s.range)
                code.putLine(s.top?.line, off: s.top?.off ?? 0, at: s.scroll)
            }
        } else if !onBoard || !boardBack() { appBeep() }
    }
    /// 11 5h.4, 5i (E18), 5k: one layer a press: the right pane's part, else the selection, else the related-only filter;
    /// false with none of them
    func boardBack() -> Bool { verifyEndPanel() || verifyDeselect() || verifyRelatedOff() }
    /// the next match down (1) or up (-1), round at the end; false: none (a beep), or nothing to look for
    @discardableResult func findNext(_ dir: Int, fromStart: Bool = false) -> Bool {
        if let s = code.specOn {
            if findTerm.isEmpty { return false }
            if s.find(findTerm, fromStart ? 1 : dir) { return true }
            appBeep(); return false
        }
        guard !findTerm.isEmpty, let d = code.current else { return false }
        let ns = d.text as NSString
        let cur = code.text.selectedRange()
        var r: NSRange
        if dir > 0 {
            let from = fromStart ? cur.location : cur.location + max(1, cur.length)
            r = ns.range(of: findTerm, options: .caseInsensitive, range: NSRange(location: min(from, ns.length), length: ns.length - min(from, ns.length)))
            if r.location == NSNotFound { r = ns.range(of: findTerm, options: .caseInsensitive) }
        } else {
            r = ns.range(of: findTerm, options: [.caseInsensitive, .backwards], range: NSRange(location: 0, length: cur.location))
            if r.location == NSNotFound { r = ns.range(of: findTerm, options: [.caseInsensitive, .backwards]) }
        }
        guard r.location != NSNotFound else { appBeep(); return false }
        code.goTo(displayLine: d.lineIndex(forOffset: r.location), select: false)
        code.text.setSelectedRange(r)
        return true
    }

    /// 03 15.12 (tab.list; Emacs' Ctrl-X b): the open tabs, the one shown last first and the one in front at the end, so that
    /// Enter at once goes to the tab before; what is typed leaves those with it in their name, then those with it in
    /// their path, then those with its letters in order in their name
    func openTabs() {
        guard !code.docs.isEmpty else { stepBeep(); return }
        let front = code.current
        let tabs = code.docs.filter { $0 !== front }.sorted { $0.visitedAt > $1.visitedAt } + code.docs.filter { $0 === front }
        let o = Overlay(kind: "tabs", title: "開いているタブ", withInput: true, placeholder: "名前で絞り込む（\(tabs.count) 枚）", hintText: KeyHints.quick)
        func rank(_ d: CodeDoc, _ q: String) -> Int? {
            let name = d.title.lowercased()
            if q.isEmpty || name.contains(q) { return 0 }
            if d.rel.lowercased().contains(q) { return 1 }
            var left = Substring(q)
            for ch in name where ch == left.first { left.removeFirst() }
            return left.isEmpty ? 2 : nil
        }
        let rows = { [weak self] (q: String) -> [OverlayItem] in
            guard let self else { return [] }
            let q = q.lowercased().trimmingCharacters(in: .whitespaces)
            let hits = tabs.compactMap { d in rank(d, q).map { ($0, d) } }
            return (0...2).flatMap { n in hits.filter { $0.0 == n }.map(\.1) }.map { d in
                let owner = self.otherProjectTab(d) ? self.projects.first { $0.id == d.projectId }?.name ?? "" : ""
                let dir = (d.rel as NSString).deletingLastPathComponent
                let t = line([(d.title, d.generated ? Pal.gen : Pal.fg, Fonts.ui), (d === front ? "  いまのタブ" : "", Pal.comment, Fonts.uiSmall),
                              (owner.isEmpty ? "" : "   " + owner, Pal.gen, Fonts.uiSmall), (dir.isEmpty ? "" : "   " + dir, Pal.comment, Fonts.uiSmall)], mid: 0)
                // the tab, or its page and project: its document may have been built again while the list was up
                return OverlayItem(title: t) { [weak self] in
                    guard let self else { return }
                    self.closeOverlay()
                    if let i = self.code.docs.firstIndex(where: { $0.tab === d.tab || $0.pageKey == d.pageKey && $0.projectId == d.projectId }) { self.code.select(i) }
                    else { self.stepBeep() }
                }
            }
        }
        o.filter = rows
        o.setItems(rows(""))
        present(o)
    }

    func openProjectFind() {
        guard let p = current else { return }
        let o = Overlay(kind: "pfind", title: "プロジェクト内を探す（git grep -F、200 件まで）", withInput: true, placeholder: "語", hintText: KeyHints.pfind)
        o.onSubmitText = { [weak self, weak o] q in
            guard let o else { return }
            o.onSubmitText = nil
            let hits = p.grepProject(q)
            o.setItems(hits.map { h in
                OverlayItem(title: line([("\((h.rel as NSString).lastPathComponent):\(h.line)", Pal.fg, Fonts.uiMono), ("  " + h.text, Pal.comment, Fonts.uiSmall)], mid: 0)) { [weak self] in
                    self?.closeOverlay(); self?.openMaybeScreen(h.rel, fileLine: h.line)
                }
            })
            self?.window.makeFirstResponder(o.table)
        }
        present(o)
    }

    func openGoto() {
        let o = Overlay(kind: "goto", title: "行へ", withInput: true, placeholder: "行番号", hintText: KeyHints.goto)
        o.onSubmitText = { [weak self] s in self?.closeOverlay(); if let n = Int(s.trimmingCharacters(in: .whitespaces)) { self?.code.goTo(fileLine: n) } }
        present(o)
        o.frame = NSRect(x: o.frame.minX, y: o.frame.minY, width: o.frame.width, height: 110)
    }

    func openHelp() {
        let o = Overlay(kind: "help", title: "キー（両方の形で同じ）", withInput: false, hintText: KeyHints.closeOnly)
        o.preferredWidth = helpWidth
        fitHelp(o)
        present(o)
    }
    /// 15.12: the key list's text, its height and its frame in the window as it is now (opened, the window's size, the last
    /// input). Higher than the window, it scrolls (↑↓, the wheel), and its hint says so
    func fitHelp(_ o: Overlay) {
        let t = helpText()
        o.bodyText = t
        // the label draws inside 2 points at each side
        o.contentHeight = ceil(t.boundingRect(with: NSSize(width: helpBodyWidth - 4, height: 4000), options: [.usesLineFragmentOrigin]).height)
        o.frame = overlayFrame(o)
        o.bodyScroll = min(o.bodyScroll, o.bodyOver)
        o.needsLayout = true
        let h = o.bodyOver > 0 ? KeyHints.helpScroll : KeyHints.closeOnly
        if o.hint.stringValue != h { o.hint.stringValue = h }
    }
    /// 15.12: the key list's width: emacs's and wordstar's keys are long, and so is their column
    var helpWidth: CGFloat { keymap.preset.ctrlMoves ? 1080 : 820 }

    /// the help's body: the layout's line in fps and vim (15.1), keys.json's problems (03 3.5.6), the rows, and under them,
    /// after a blank line, the last input (15.5)
    /// later-c C3: the rows' keys, then a tab to one column for every description; a description that wraps goes on
    /// under its own start (a hanging indent at the same column), never under the keys. The column is the widest keys'
    /// width (as drawn, in their font) and a gap
    func helpText() -> NSAttributedString {
        let rows = KeyHints.helpRows()
        let col = helpColumn(rows, width: helpBodyWidth)
        let ps = NSMutableParagraphStyle()
        ps.tabStops = [NSTextTab(textAlignment: .left, location: col)]
        ps.defaultTabInterval = col
        ps.headIndent = col
        // a sequence in a description stays on one line ("Ctrl-C w": its space and the hyphen after Ctrl do not break)
        let seqs = Set(keymap.seqs.values.joined().map { $0.label(keymap.preset) }).filter { $0.contains(" ") }
        let whole = { (v: String) in
            seqs.reduce(v) { $0.replacingOccurrences(of: $1, with: $1.replacingOccurrences(of: " ", with: "\u{a0}")) }.replacingOccurrences(of: "Ctrl-", with: "Ctrl\u{2011}")
        }
        let t = NSMutableAttributedString()
        for l in KeyHints.presetLine { t.add(l + "\n", Pal.comment, Fonts.ui) }
        let notice = KeyHints.notice()
        for l in notice { t.add(l + "\n", Pal.vOrangeText, Fonts.ui) }
        if !KeyHints.helpHead().isEmpty { t.add("\n", Pal.fg, Fonts.ui) }
        for (k, v) in rows {
            let at = t.length
            t.add(k + "\t", Pal.binding, Fonts.uiMono); t.add(whole(v) + "\n", Pal.fg, Fonts.ui)
            t.addAttribute(.paragraphStyle, value: ps, range: NSRange(location: at, length: t.length - at))
        }
        t.add("\n" + VText.lastInput(lastInput?.label, lastInput?.action?.rawValue), Pal.comment, Fonts.ui)
        return t
    }

    /// the descriptions' column in the key list: the widest keys as drawn in their font, and 16 pt; at most 45% of
    /// the body's width (many mouse buttons bound: the descriptions keep their column, a longer keys' row tabs on)
    func helpColumn(_ rows: [(keys: String, desc: String)], width: CGFloat) -> CGFloat {
        min(ceil(rows.map { NSAttributedString(string: $0.keys, attributes: [.font: Fonts.uiMono]).size().width }.max() ?? 0) + 16,
            floor(width * 0.45))
    }

    /// the help's body width, as overlayFrame will give it (its text is made before it is placed)
    var helpBodyWidth: CGFloat { min(helpWidth, root.bounds.width - 80) - 32 }

    func peekLine() {
        if code.specOn != nil { peekSpecItem(); return }
        guard let d = code.current, let p = current else { return }
        let l = code.text.caretLine
        let fl = Int(d.fileLine[l])
        var full = (d.text as NSString).substring(with: d.lineRange(l))
        let dp = projects.first { $0.id == d.projectId } ?? p                // the document's project (12 2.1, 6h)
        // a change's file (04 8.5.3; 12 2.1, 6i): the change's tree, a submodule's file under its own head (as
        // editorPlan); when the line has to be read and cannot be, a beep
        var root = dp.top, rel = d.rel
        if d.diffKind == .change {
            let repo = dp.submodules.filter { d.rel.hasPrefix($0 + "/") }.max { $0.count < $1.count }
            root = d.changeDir ?? ""; rel = repo.map { String(d.rel.dropFirst($0.count + 1)) } ?? d.rel
        }
        if d.cut[Int32(l)] != nil, fl > 0 {
            guard !root.isEmpty, case .text(let data, _) = safeRead(root: root, rel: rel) else {
                if d.diffKind == .change { appBeep(); return }
                return peekShow(fl, full)
            }
            let lines = String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
            if fl - 1 < lines.count { full = String(lines[fl - 1]) }
        }
        peekShow(fl, full)
    }
    func peekShow(_ fl: Int, _ full: String) {
        let o = Overlay(kind: "peek", title: "行 \(fl) の全体（\(grouped(full.count)) 文字）", withInput: false, hintText: KeyHints.closeOnly)
        let ps = NSMutableParagraphStyle(); ps.lineBreakMode = .byWordWrapping     // latin words stay whole
        o.bodyText = NSAttributedString(string: String(full.prefix(6000)), attributes: [.font: Fonts.code, .foregroundColor: Pal.fg, .paragraphStyle: ps])
        present(o)
        let need = o.bodyText!.boundingRect(with: NSSize(width: o.frame.width - 32, height: 10000), options: [.usesLineFragmentOrigin]).height + 80
        o.frame.size.height = min(root.bounds.height - 80, max(160, need))
    }

    // MARK: chain slots and binding jump
    func slot(_ n: Int) {
        guard let c = chain, n >= 1, n <= 9 else { return }
        let files = c.slots[n - 1].filter { $0.exists }
        guard !files.isEmpty else { appBeep(); return }
        if let cur = code.current?.rel, let i = files.firstIndex(where: { $0.path == cur }) { openMaybeScreen(files[(i + 1) % files.count].path) }
        else { openMaybeScreen(files[0].path) }
    }

    func bindingJump() {
        if let d = code.current, otherProjectTab(d) { refuseForeign(); return }       // 12 2.1: another project's tab
        if verifyJump() { return }
        if code.specOn != nil { specJump(); return }
        guard let d = code.current, let p = current else { return }
        let l = code.text.caretLine
        let lr = d.lineRange(l)
        let s = (d.text as NSString).substring(with: lr)
        let col = code.text.selectedRange().location - lr.location
        let ms = Lexer.binding.matches(in: s, range: NSRange(location: 0, length: (s as NSString).length))
        guard let m = ms.first(where: { col >= $0.range.location && col <= $0.range.location + $0.range.length }) ?? (ms.count == 1 ? ms[0] : nil) else { appBeep(); return }
        let name = (s as NSString).substring(with: m.range(at: 1))
        let ch = p.screen(for: d.rel).map { chainFor($0.0, $0.1) } ?? chain
        let hits = p.bindingHits(name, chain: ch)
        guard let first = hits.first else { appBeep(); return }
        openFile(first.rel, fileLine: first.line)
        if hits.count > 1 {
            let o = Overlay(kind: "bind", title: "@{\(name)} の行き先 — \(hits.count) 件", withInput: false, hintText: KeyHints.bindList)
            o.setItems(hits.map { h in
                let plat = h.rel.hasSuffix(".swift") ? "iOS" : (h.rel.hasSuffix(".kt") ? "Android" : "")
                return OverlayItem(title: line([(plat.padding(toLength: 9, withPad: " ", startingAt: 0), Pal.comment, Fonts.uiMono), ("\((h.rel as NSString).lastPathComponent):\(h.line)", Pal.fg, Fonts.uiMono), ("   " + h.text, Pal.decl, Fonts.uiMono)], mid: 1)) { [weak self] in
                    self?.closeOverlay(); self?.openFile(h.rel, fileLine: h.line)
                }
            })
            present(o)
            // the chooser sits at the bottom of the window so the line it jumped to stays visible
            o.frame = bottomListFrame(o, rows: hits.count)
        }
    }

    /// 03 2.5: the current project's back and forward; the page left goes on its own project's other side. A page whose
    /// screen is gone is taken off (a beep; the page on screen is not put on the other side). I4c: a page that is the
    /// one on screen as it is (shownAlready) is taken off first, so [ and ] open the one after it
    func goBack() {
        let pid = current?.id ?? ""
        while let pos = backBy[pid]?.last, shownAlready(pos) { backBy[pid]?.removeLast() }
        guard let pos = backBy[pid]?.last else { return }
        let cur = currentPos()
        switch openPage(pos) {
        case .refused: return                           // a guard (another project's page): it stays
        case .gone: backBy[pid]?.removeLast()
        case .opened: backBy[pid]?.removeLast(); if let cur { fwdBy[cur.projectId ?? pid, default: []].append(cur) }
        }
    }
    func goFwd() {
        let pid = current?.id ?? ""
        while let pos = fwdBy[pid]?.last, shownAlready(pos) { fwdBy[pid]?.removeLast() }
        guard let pos = fwdBy[pid]?.last else { return }
        let cur = currentPos()
        switch openPage(pos) {
        case .refused: return
        case .gone: fwdBy[pid]?.removeLast()
        case .opened: fwdBy[pid]?.removeLast(); if let cur { pushBack(cur, cur.projectId ?? pid) }
        }
    }
    /// 03 2.5: a page on a project's back; each project keeps its last backLimit pages (the oldest go)
    static let backLimit = 200
    func pushBack(_ pos: PagePos, _ key: String) {
        backBy[key, default: []].append(pos)
        if let n = backBy[key]?.count, n > MainController.backLimit { backBy[key]?.removeFirst(n - MainController.backLimit) }
    }

    func nextChange(_ dir: Int) {
        guard let d = code.current else { return }
        let l = code.text.caretLine
        if d.isDiff {
            let hs = dir > 0 ? d.hunkLines.first { $0 > l } : d.hunkLines.last { $0 < l }
            if let h = hs { code.goTo(displayLine: h) }
            return
        }
        let marked = Array(Set(d.marks.keys).union(d.aiLines)).sorted()
        let fl = Int(d.fileLine[l])
        if let t = dir > 0 ? marked.first(where: { $0 > fl }) : marked.last(where: { $0 < fl }) { code.goTo(fileLine: t) } else { appBeep() }
    }

    /// e: the editor started as editorPlan says (a refusal and a beep start nothing)
    func openInEditor() {
        // a scenario (REC presses any key a scene names) never starts the editor: the plan is said only, as vCopy
        if opts.scenario != nil { say("EDITOR plan \(editorPlan())"); return }
        switch editorPlan() {
        case .refused: refuseForeign()
        case .beep: appBeep()
        case .none: break
        case .run(let exe, let args): _ = runTool(exe, args, cwd: nil)
        }
    }
    /// what e would do; nothing is started here (the scenario's editor step calls this only)
    func editorPlan() -> EditorPlan {
        // 12 2.1: from another project's tab (a verification tab of its apps, or a page made for it) nothing opens
        if let d = code.current, otherProjectTab(d) { return .refused }
        if code.current?.noPath == true { return .beep }         // a heading, a message or a folder's tab: no file to open
        var at: (rel: String, line: Int)?
        var fromReview: String??          // a review page's location: .some(dir) when it can open, .some(nil) to beep
        if let loc = verifyLocation() { at = loc }
        else if let loc = reviewLocation() { at = loc; fromReview = .some(reviewOn.flatMap { vEditDir($0.change, top: current?.top ?? "") }) }
        else if code.current?.isVerify == true { return .beep }
        guard let d = code.current, let p = current, at != nil || !d.rel.isEmpty else { return .none }
        // a change's file (04 8.5.3): opened from the checkout whose files are the after tree; else a beep
        var abs = p.top + "/" + (at?.rel ?? d.rel)
        let changeDir: String?? = fromReview ?? (at == nil && d.diffKind == .change ? .some(d.changeDir) : nil)
        if case .some(let dirOpt) = changeDir {
            guard let dir = dirOpt else { return .beep }
            let r = at?.rel ?? d.rel
            let repo = p.submodules.filter { r.hasPrefix($0 + "/") }.max { $0.count < $1.count }
            abs = dir + "/" + (repo.map { String(r.dropFirst($0.count + 1)) } ?? r)
        }
        let fl = at?.line ?? max(1, caretFileLine())
        let rel = at?.rel ?? d.rel
        // 04 8.5.3: a spec written on one line has no line of the page's (pretty-printed) form: open it without a line
        var withLine = true
        if fromReview != nil, rel.hasSuffix(".spec.json"), let data = FileManager.default.contents(atPath: abs) {
            let lines = data.reduce(0) { $0 + ($1 == 10 ? 1 : 0) } + (data.last == 10 ? 0 : 1)
            if lines <= 1 || fl > lines { withLine = false }
        }
        if rel.hasSuffix(".swift") || rel.hasSuffix(".m") || rel.hasSuffix(".h") { return .run("/usr/bin/xed", withLine ? ["-l", "\(fl)", abs] : [abs]) }
        for dir in (childEnv["PATH"] ?? "").split(separator: ":") where FileManager.default.isExecutableFile(atPath: "\(dir)/code") {
            return .run("\(dir)/code", withLine ? ["-g", "\(abs):\(fl)"] : [abs])
        }
        return .run("/usr/bin/open", ["-t", abs])
    }

    func copyLocation() {
        if let (rel, line) = verifyLocation() ?? reviewLocation() { vCopy("\(rel):\(line)"); return }
        if code.current?.isVerify == true { appBeep(); return }
        if let v = code.current?.visual { vCopy("\(v.rel):\(v.selectedLine)"); return }
        guard let d = code.current else { return }
        let l = code.text.caretLine
        var s = "\(d.rel):\(d.fileLine[l])"
        if d.pretty { s = d.rel + jsonPointer(d.text, line: l) }
        vCopy(s)      // in a scenario this prints the text and leaves the clipboard alone
    }

    /// `v`: まとめ (the day's net diff) ↔ 時系列 (each edit in time order)
    func toggleDiffView() {
        guard let d = code.current, d.isDiff, d.diffKind != .git, d.diffKind != .change else { appBeep(); return }
        openDiff(d.rel, edits: d.edits, kind: d.diffKind == .net ? .steps : .net)
    }

    func moveCaret(_ dl: Int) {
        if let s = code.specOn { s.move(dl); return }
        guard let d = code.current else { return }
        let l = max(0, min(d.lineCount - 1, code.text.caretLine + dl))
        code.text.setSelectedRange(NSRange(location: Int(d.lineStarts[l]), length: 0))
        code.text.scrollRangeToVisible(NSRange(location: Int(d.lineStarts[l]), length: 0))
    }

    func setFocus(_ f: Focus) {
        // 15.11: the input types the next key. Any other move of the focus while a sequence waits is a page's that came up
        // (a key or the mouse ended it already): KeyInput looks at the place again at the next key
        if f == .chat { endSequence("focus") }
        if f == .chat && focus != .chat { chatBefore = focus }     // 12 5.1: the page's focus, to go back to
        focus = f
        defer { chatTypingCheck() }                       // I5 (1): 入力中
        switch f {
        case .nav: if navBox.isHidden { focus = .code; window.makeFirstResponder(code.focusView) } else { window.makeFirstResponder(nav.outline) }
        case .code: window.makeFirstResponder(code.focusView)
        case .rail: if rail.isHidden { setFocus(.nav) } else { window.makeFirstResponder(rail.nav.outline) }
        case .chat:
            // 12 5.1 (keys-b): by the panel's form; the band alone hides the input, so the box's text when the box is
            // out, else no view (the window). Laid out first (keys-c, as nsReset), so that a panel opened again right
            // after it closed is not chosen by its old bandOnly and nsBox.isHidden
            chat.layoutSubtreeIfNeeded()
            if !chatOpen { setFocus(.code) }
            else if chat.bandOnly { window.makeFirstResponder(chat.nsBox.isHidden ? nil : chat.nsText) }
            else { window.makeFirstResponder(chat.input) }
        }
    }

    // MARK: keys (03 3.5, 15.5: the context, then the key input (KeyInput), then perform)
    /// the key input's clock: the time since the Mac started (a scenario puts its own in)
    var inputClock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var input = KeyInput(keymap)
    /// the one timer of the key input: at its deadline (a pair's or ⌥'s wait, fps's next repeat)
    private(set) var inputTimer: Timer?
    /// what the last event, timer, going away or pointer move (11 5n) decided (a scenario reads it)
    var lastOuts: [KeyOut] = []
    var rec: RecState?                              // the scenario REC's (the video's frames): the timer's outs go to it
    /// the event the key input is handling (12 14: chat.wheel's press tells its own key by it)
    private(set) var lastInputEvent: NSEvent?
    /// 12 14 (I12): chat.wheel's cards while up, their view, acceptsMouseMovedEvents before them, the band's words
    /// (the hint while up, a refusal until the page moves), its beeps (a scenario reads them) and a scenario's pointer
    var chatWheel: ChatWheel?
    let chatWheelView = ChatWheelView()
    var chatWheelMoves = false
    var chatWheelNote: String?
    var chatWheelBeeps = 0
    var chatWheelPointerFake: (() -> NSPoint?)?
    /// a click on a card closed them: the release of that button (left, right, or the button 3 over the tab strip;
    /// eatKey) is taken too (12 14.5), each button on its own (I12i: not by the event's kind, so another
    /// button's release goes on); forgotten at that button's next press and when the window goes away (inputAway), as a
    /// release may never come
    var chatWheelEatUp: Set<Int> = []
    /// the button chatWheelEatUp knows a press or release by: left 0, right 1 (by the event's kind, as before), the
    /// other buttons by their number (KeyMap.button: 3 the button 3, 4 the button 4, …; I12i)
    static func eatKey(_ e: NSEvent) -> Int {
        switch e.type {
        case .leftMouseDown, .leftMouseUp: return 0
        case .rightMouseDown, .rightMouseUp: return 1
        default: return KeyMap.button(e)
        }
    }
    /// the context each of lastOuts was done in (I2d: a scenario reads the timer's)
    private(set) var lastCtxs: [KeyContext] = []
    /// the help's last line (15.5): the last key or button pressed and its action on the page (the canvas's when the
    /// canvas did it)
    var lastInput: (label: String, action: KeyAction?)?
    /// whether CodeView is in front (its window the key one and the app active), when a mouse's button acts (I 3.5);
    /// nil: asked of the window and the app. A scenario sets it
    var front: Bool?
    func inFront() -> Bool { front ?? (window.isKeyWindow && NSApp.isActive) }
    /// 03 15.7 (I13): the session followed; the 2 s reads' timer (in front only); a scenario's reads are its steps
    /// (followManual); the 3 s wait (a scenario moves it by hand); whether the follow is showing a page itself
    /// (docChanged's check); the mouse's buttons held (3.6; a scenario sets them)
    var following: FollowState?
    var followTimer: Timer?
    var followManual = false
    let followClock = StepClock()
    var followShowing = false
    var pressedMouse: () -> Int = { KeyMap.buttonsHeld() }
    /// I13b: when the window last came in front (the uptime, as an event's timestamp is: followFrontPress); a
    /// scenario's hold of what a read found (followHold) and the read held
    var frontSince: TimeInterval = -1e9
    var followHold = false
    var followHeld: (() -> Void)?
    var followPickFrom: String?                     // I13d: the chat's target before a number, q or ⇧Q (followPerformed)
    /// 12 12 (I9b): while a tap of a mouse's button is acted on, where that button was pressed (the window's points;
    /// KeyStep.points), else nil: chat.addPlace takes the place under it
    var pointerPress: NSPoint?

    /// one event of the window (keyDown, keyUp, the mouse's buttons, flagsChanged), or the canvas's key (canvas: its
    /// page keys, 3.5.2). True: taken (not handed on). A press nothing took: as before, taken while the dialog is up or
    /// in a list without an input field
    @discardableResult
    func handleInput(_ e: NSEvent, canvas: Bool = false) -> Bool {
        input.map = keymap
        var inDialog = !canvas && confirm != nil
        var ctx: KeyContext = canvas ? .canvas : inputContext()
        // a send / merge is being prepared and neither its dialog nor its list is up: presses wait (05 7.1; the list
        // of targets (showPicker) takes its keys)
        var busy = !canvas && confirm == nil && actions.busy && overlay == nil
        let helpBefore = overlay?.kind == "help"
        var seen = canvas || confirm != nil || !(overlay == nil || helpBefore) ? nil : KeyInput.noted(e, keymap, pageContext())
        // 12 5.2 4-1: composing text in the chat's input: the key is the input method's (its Return confirms; no send)
        if e.type == .keyDown, case .chat(box: false) = ctx, composing(window) { return false }
        // 15.12: a search goes on only at the next press (a sequence, all its keys, is one)
        if !canvas, input.waiting == nil, KeyMap.freshPress(e) != nil { pressNo += 1 }
        // 12 14.5: another press while chat.wheel's cards are up closes them unsent; Esc goes no further
        if !canvas, chatWheelPress(e) { armInput(); return true }
        // I7 (03 15.10): Esc while speaking or making its text: talk.cancel, before any other Esc
        if talkCancelPress(e) { armInput(); return true }
        lastInputEvent = e
        defer { lastInputEvent = nil }
        let waited = input.waiting != nil
        // 15.11: the review or the board another than the one the sequence began on (a project's, 0.3 s after ]p)
        let page = frontPage
        if waited, page != seqPage, KeyMap.ownKeys(ctx) { input.pageChanged() }
        defer { if !waited { seqPage = page } }
        var own: Bool?
        func run(_ s: KeyStep, _ ctx: KeyContext) {
            for (i, o) in s.outs.enumerated() {
                pointerPress = s.points[i]                 // I9b: a button's tap: where that button was pressed
                let r = act(o, ctx, osRepeat: s.repeated, waited: waited)
                pointerPress = nil
                if case .tap(let a) = o, a == s.own { own = r }
            }
        }
        var s = input.handle(e, ctx, busy: busy, at: inputClock())
        if !waited, input.waiting != nil { vSlotNote = nil }                // as at any key (act); drawn below
        if s.again {
            // I6b (03 15.5): the press ended a pair's wait (Tab held under pairTime): its short press (focus.next) is done
            // first, and the press is looked at again in the context it leaves, as when the short press came alone
            lastOuts = s.outs
            lastCtxs = s.outs.map { _ in ctx }
            run(s, ctx)
            let first = (outs: s.outs, ctxs: lastCtxs)
            inDialog = !canvas && confirm != nil
            ctx = canvas ? .canvas : inputContext()
            busy = !canvas && confirm == nil && actions.busy && overlay == nil
            seen = canvas || confirm != nil || !(overlay == nil || helpBefore) ? nil : KeyInput.noted(e, keymap, pageContext())
            s = input.handle(e, ctx, busy: busy, at: inputClock())
            lastOuts = first.outs + s.outs
            lastCtxs = first.ctxs + s.outs.map { _ in ctx }
        } else {
            lastOuts = s.outs
            lastCtxs = s.outs.map { _ in ctx }
        }
        // 11 5n (I11b): where the pointer was when board.freeLook's ⌥ alone began to wait (a move begins it from
        // MainController.freeLookSlop away; nil: the wait's first move is the place, I11c)
        if let h = input.held.last(where: { !$0.started && $0.tap == nil && $0.action == .boardFreeLook }), freeLookFrom?.since != h.since {
            freeLookFrom = (h.since, code.spec.canvas.pointer)
        }
        run(s, ctx)
        // 03 15.3: the release of ⇧W ⇧S held (their press repeated, or the stop came while held) opens what the list
        // stopped on; a tap's release does not (it opens when the keys stop 0.15 s)
        if let t = s.released { fileStepReleased(t) }
        // the canvas's PageUp and PageDown: the window noted the key with the page's action, the canvas did its own
        if canvas, let a = s.own, s.outs.contains(.tap(a)) { lastInput?.action = a }
        // 03 15.11: a sequence's keys as one input: those so far, or all of them with what they did; and the status bar
        if let q = s.seq { lastInput = (q, s.own) }
        if waited || input.waiting != nil { updateStatus() }
        // the press that opened the help is not its last input (I2 9); under the help each press is written at once
        if let seen, s.seq == nil, helpBefore || overlay?.kind != "help" {
            lastInput = seen
            if helpBefore, let o = overlay, o.kind == "help" { fitHelp(o) }
        }
        armInput()
        if s.taken || inDialog && e.type == .keyDown { return true }
        if let own { return own }
        // 12 5.2 4-4, 4-5: in the chat panel the input takes the rest; a box eats it
        if case .chat(let box) = ctx, e.type == .keyDown { return box }
        // 15.12: emacs's and wordstar's Ctrl and ⌥ keys with no action: not AppKit's, which would move the text
        // (a figure's own page keys, where keys.json gives them one, are the canvas's)
        if case .page = ctx, s.outs.isEmpty, keymap.keepsCtrl(e),
           !(window.firstResponder === code.spec.canvas && keymap.resolve(e, .canvas) != nil) {
            if KeyMap.freshPress(e) != nil { appBeep() }
            return true
        }
        return !canvas && e.type == .keyDown ? (overlay.map { $0.input == nil } ?? false) : false
    }
    /// what the key input decided, done: a tap and a repeat's tick as the action (the canvas's, the dialog's, the
    /// list's, the chat panel's or the page's; another project's tab refuses what its list does not hold), BUSY as the
    /// beep. An action held begins (HOLD down, LONG) past the same check of another project's tab; a refused press's
    /// end (HOLD up, HOLD cancel: the same key, button or modifiers) does nothing (I2f, I2g). osRepeat: the tap is the
    /// OS's repeat (KeyStep.repeated). waited: a sequence was waiting before this key (15.11)
    private func act(_ o: KeyOut, _ ctx: KeyContext, osRepeat: Bool = false, waited: Bool = false) -> Bool {
        switch o {
        case .tap(let a), .tick(let a, _, _):
            // I5: the numbers' line goes at the next key; one that came while a sequence waited was not seen yet
            if vSlotNote != nil, !waited { vSlotNote = nil; updateStatus() }
            if Self.navActions.contains(a) { navGen += 1 }                   // I5 (3.3 3): the user moved
            if ctx == .canvas { followLooked(); return code.spec.canvas.page(a) }     // I13 3.5: looking at the spec page
            if let cf = confirm { cf.perform(a); return true }
            if let ov = overlay { return performOverlay(a, ov) }
            if case .chat(let box) = ctx { return performChat(a, box: box) }
            if refusedOnForeignTab(a, ctx) {
                // once a press (I2i): its repeats (fps's own tick, the OS's) do nothing, with no beep and no band
                if case .tap = o, !osRepeat { refuseForeign() }
                return true
            }
            return perform(a)
        case .holdDown(let a, let src), .long(let a, let src):
            if refusedOnForeignTab(a, ctx) { refusedHolds.insert(src); refuseForeign(); return true }
            performHold(o); return true
        case .holdUp(_, let src), .holdCancel(_, _, let src):
            if refusedHolds.remove(src) == nil { performHold(o) } else { talkAskForget(src) }   // I7 改め 3-8
            return true
        case .busy: appBeep(); return true
        // 03 15.11: the status bar is written again by handleInput, or by what ended the sequence (endSequence)
        // Another page came in front while it waited (one that finished loading): the key is not done, with a beep
        case .seqCancel("moved"): appBeep(); return true
        case .seqWait, .seqCancel: return true
        case .seqUnknown: appBeep(); return true
        }
    }
    /// 03 15.11: a waiting sequence given up by something that is no key: the mouse, the chat's input focused, a window
    /// (why, for a scenario's line)
    func endSequence(_ why: String) {
        let outs = input.endSequence(why)
        if outs.isEmpty { return }
        if scenarioRunning { say("SEQ ended why=\(why)") }
        updateStatus()
    }
    /// 12 2.1 (6h, 6i): another project's tab in front: only the actions of the list (KeyMap.onOtherProjectTab), and
    /// item.open by where the key lands
    private func refusedOnForeignTab(_ a: KeyAction, _ ctx: KeyContext) -> Bool {
        guard let d = code.current, otherProjectTab(d) else { return false }
        return !KeyMap.allowedOnOtherProjectTab(a, ctx)
    }
    /// the presses of an action held refused on another project's tab and not ended yet, by the key, button or
    /// modifiers that hold them (I2g: not by action, as t and the button 4 may both hold chat.talk, one let through and
    /// one refused): their end does nothing, and it takes them away (a source holds one press at a time)
    private var refusedHolds: Set<KeyInput.Source> = []
    /// the lines of the actions held that act let through (a scenario reads it: CHAT hold … passed=)
    private(set) var holdsPassed = 0
    /// an action held, past another project's tab's check (I 3.6): board.freeLook (I11) begins and ends here; chat.talk
    /// is reserved, so nothing yet: I7 puts its here. I6: session.board's list. 12 14 (I12): chat.wheel's cards (it leaves
    /// another project's tab to act's check, as board.freeLook does): a press shows them (LONG when its key is a tap's
    /// too), a release sends the card chosen, a cancel sends nothing
    private func performHold(_ o: KeyOut) {
        holdsPassed += 1
        switch o {
        // 11 5n (I11): board.freeLook, while held (on a pair's key it begins as LONG; I11b); it ends let go or cancelled
        // (resign, deactivate, sleep, menu, otherKey). A wait not yet begun cancelled while another key or button of it
        // holds it begun (⌥R with the button down) does not end it (I11d). The other actions held are reserved
        case .holdDown(.boardFreeLook, _), .long(.boardFreeLook, _): verifyFreeLookBegin()
        case .holdUp(.boardFreeLook, _): verifyFreeLookStop(back: true)
        case .holdCancel(.boardFreeLook, _, _):
            if !input.held.contains(where: { $0.started && $0.action == .boardFreeLook }) { verifyFreeLookStop(back: true) }
        // 03 15.10 (I7): chat.talk; the 0.3 s counts from the press (a LONG's too)
        // a press not begun (refused, one already speaking) is put in refusedHolds: its end does nothing
        case .holdDown(.chatTalk, let src):                              // a modifier alone waited modifiersTime
            var w = 0.0
            if case .modifiers = src { w = KeyInput.modifiersTime }
            if !talkBegin(at: inputClock() - w, src) { refusedHolds.insert(src) }
        case .long(.chatTalk, let src): if !talkBegin(at: inputClock() - KeyInput.pairTime, src) { refusedHolds.insert(src) }
        case .holdUp(.chatTalk, let src): talkRelease(src)
        case .holdCancel(.chatTalk, let r, let src): talkCancelled(r, src)
        case .holdDown(.chatWheel, _), .long(.chatWheel, _):           // LONG: on a key shared with a tap
            if talkRefuses("wheel") { break }
            chatWheelBegin()
        // I6 (03 15.8): session.board, while held (fps's Tab: LONG, a pair with focus.next); its end, let go or
        // cancelled (resign, deactivate, ⌘ added: HOLD up), closes the list this press opened and no other
        case .holdDown(.sessionBoard, _), .long(.sessionBoard, _): sessionBoardBegin()
        case .holdUp(.sessionBoard, _), .holdCancel(.sessionBoard, _, _): sessionBoardEnd()
        case .holdUp(.chatWheel, _): chatWheelEnd(send: true)
        case .holdCancel(.chatWheel, _, _): chatWheelEnd(send: false)
        default: break
        }
    }
    /// 11 5n (I11): the pointer moved over the board: board.freeLook's ⌥ alone waiting begins now (KeyInput.pointerMoved;
    /// another action's waits for its time, I11b), in the window's context and with the busy of the key input's timer,
    /// which sees its waits there too (inputTick; I2c)
    func inputPointerMoved() {
        input.map = keymap
        let ctx = inputContext()
        let busy = confirm == nil && actions.busy && overlay == nil
        lastOuts = input.pointerMoved(at: inputClock(), ctx, only: .boardFreeLook, busy: busy)
        lastCtxs = lastOuts.map { _ in ctx }
        for o in lastOuts { _ = act(o, ctx) }
        armInput()
    }
    /// the key input's timer, set again after each event to its deadline (none: no timer)
    func armInput() {
        inputTimer?.invalidate(); inputTimer = nil
        guard let d = input.deadline else { return }
        let t = Timer(timeInterval: max(0, d - inputClock()), repeats: false) { [weak self] _ in self?.inputTick() }
        RunLoop.main.add(t, forMode: .common)
        inputTimer = t
    }
    /// the timer came: the waits that ended begin (in the window's context), fps's repeat gives its next one if its
    /// context is still the press's (the canvas while the canvas is in front) and nothing is being prepared (busy, the
    /// canvas's too; I2c)
    func inputTick() {
        input.map = keymap
        let onCanvas = input.rep?.ctx == .canvas && window.firstResponder === code.spec.canvas && overlay == nil && confirm == nil
        let ctx = inputContext(), repCtx: KeyContext = onCanvas ? .canvas : ctx
        let busy = confirm == nil && actions.busy && overlay == nil
        lastOuts = input.advance(to: inputClock(), ctx, rep: repCtx, busy: busy)
        // the repeat's in its context, what the waits began in the window's (I2d)
        lastCtxs = lastOuts.map { o in if case .tick = o { return repCtx }; return ctx }
        for (o, x) in zip(lastOuts, lastCtxs) { _ = act(o, x) }
        rec?.timerOuts(lastOuts)
        armInput()
    }
    /// the releases may not come (I 3.6): the window is no longer key (resign), the app no longer in front
    /// (deactivate), the Mac goes to sleep (sleep), a menu opens (menu: it takes the releases while the window stays
    /// key; I2c)
    func inputAway(_ reason: String) {
        chatWheelEatUp = []                               // 12 14.5: a release taken may never come
        lastOuts = input.away(reason)
        let ctx = inputContext()
        lastCtxs = lastOuts.map { _ in ctx }
        for o in lastOuts { _ = act(o, ctx) }
        if lastOuts.contains(where: { if case .seqCancel = $0 { return true }; return false }) { updateStatus() }     // 15.11
        armInput()
    }
    /// I7 (03 15.10, 5): the press that began chat.talk is no longer down and its release did not come: the key input
    /// lets it go (HOLD cancel … reason=lost), so that its next press begins again
    func inputLost(_ src: KeyInput.Source) {
        lastOuts = input.lost(src)
        let ctx = inputContext()
        lastCtxs = lastOuts.map { _ in ctx }
        for o in lastOuts { _ = act(o, ctx) }
        armInput()
    }
    func windowDidResignKey(_ n: Notification) {
        code.spec.canvas.pointer = nil          // 11 5n: known again when the pointer moves on the canvas
        inputAway("resign")
        followBack()                            // 03 15.7 (I13) 2.1
    }
    @objc func appResignedActive(_ n: Notification) { inputAway("deactivate"); followBack() }
    /// 03 15.7 (I13) 2.1: the app active again: with the window key too, the follow reads at once. I10 (15.9 7): what
    /// the feed kept while it was not in front comes out
    @objc func appBecameActive(_ n: Notification) { followFront(); feedBecameFront() }
    @objc func macWillSleep(_ n: Notification) { inputAway("sleep") }
    @objc func menuBegan(_ n: Notification) {
        code.spec.canvas.pointer = nil          // 11 5n (I11b): no moves come while the menu is open
        inputAway("menu")
    }
    /// 11 5n (I11c): a move with a mouse's button held while the key input holds a button's press (an action held or
    /// a pair on it, a tap not let go yet, a press forgotten (I11b) or taken for nothing (I11e): KeyInput.holdsButton.
    /// AppKit did not see the press, so no view takes the drag): on a board, at a point in the canvas's visible part
    /// (its moves' tracking: I11d), the canvas follows it as its otherMouseDragged (board.freeLook's pointer); off it
    /// nothing (the pane keeps its last part). True: done here
    func dragsToBoard(_ e: NSEvent) -> Bool {
        let cv = code.spec.canvas
        guard input.holdsButton,
              let (_, _, vp) = vPage, vp.isBoard,
              cv.visibleRect.contains(cv.convert(e.locationInWindow, from: nil)) else { return false }
        cv.otherMouseDragged(with: e)
        return true
    }
    /// a button's press the key input takes and acts on as file.next or file.prev (I2j), or as cursor.up or cursor.down
    /// while they step the left list (I3b: listStepping): the window does not end a run for it
    func buttonSteps(_ e: NSEvent) -> Bool {
        guard inFront(), !composing(window), !stripTakes(e) else { return false }     // I9c: as the window's door
        switch KeyInput.buttonTap(e, keymap, inputContext()) {
        case .fileNext?, .filePrev?: return true
        case let a? where MainController.listMoves.contains(a): return listStepping()
        default: return false
        }
    }
    /// the wheel's press (mouse3) over the tab strip is the strip's own (it closes a tab; 11 5j), not the key input's
    func stripTakes(_ e: NSEvent) -> Bool {
        guard KeyMap.button(e) == 3, let cv = window.contentView, let sv = cv.superview,
              let v = cv.hitTest(sv.convert(e.locationInWindow, from: nil)) else { return false }
        return v.isDescendant(of: code.tabStrip)
    }

    func keyContext() -> KeyContext {
        if let o = overlay { return .overlay(typing: o.input != nil && window.firstResponder !== o.table) }
        // 12 5.2 4: after the overlay, before the page: the first responder in the chat panel (its input or a box)
        if let v = window.firstResponder as? NSView, v.isDescendant(of: chat) { return .chat(box: v !== chat.input) }
        return pageContext()
    }
    /// the page's context, also under a window (the help's last line asks it)
    func pageContext() -> KeyContext {
        let inCode = window.firstResponder === code.text || window.firstResponder === code.spec.canvas
        let inRail = window.firstResponder === rail.nav.outline
        return .page(inCode ? .code : (inRail ? .rail : .nav), KeyPage(code.current?.view))
    }
    /// the key input's context: the dialog's while it is up, else keyContext
    func inputContext() -> KeyContext {
        if let cf = confirm { return .dialog(executing: cf.executing) }
        return keyContext()
    }
    func performOverlay(_ a: KeyAction, _ o: Overlay) -> Bool {
        // I6 (03 15.8): the numbers and their assignments act in the session list only; in another list they do nothing,
        // as a key that list does not hold (taken in a list without an input field)
        if let n = a.overlaySlotNumber { if o.kind == "sessions" { sessionBoardDigit(n) }; return o.input == nil }
        if let n = a.overlayAssignNumber { if o.kind == "sessions" { sessionBoardAssign(n) }; return o.input == nil }
        switch a {
        case .overlayClose: closeOverlay()
        case .overlayUp: o.move(-1)
        case .overlayDown: o.move(1)
        case .overlayPick: o.pick()
        case .overlayNextProject: if o.kind == "vsession" || o.kind == "sessions" { return true }; closeOverlay(); cycleProject(1)
        case .overlayPrevProject: if o.kind == "vsession" || o.kind == "sessions" { return true }; closeOverlay(); cycleProject(-1)
        case .overlayCloseLegend: if o.kind == "legend" { closeOverlay(); return true }; return o.input == nil
        // 03 15.12: in the in-page find a search for what is typed; in another list the next row or the one before
        case .overlayFindNext, .overlayFindPrev:
            let d = a == .overlayFindNext ? 1 : -1
            if o.kind == "find" { searchFrom(o, d) } else { o.move(d) }
        default: return o.input == nil
        }
        return true
    }
    /// the chat panel's keys (12 5.2 4): the input's, or a box's (chat.edit.copy, chat.toggle and chat.leave)
    func performChat(_ a: KeyAction, box: Bool) -> Bool {
        switch a {
        case .appQuit: return false                        // 4-3: on to the menu, which quits
        case .chatSend: chatSend()                         // 4-2: a key held down sends once (KeyInput drops its repeat)
        case .chatSendLeave: chatSendAndLeave()            // I5: sent and taken: back to the page
        case .chatNewline: chat.input.insertNewline(nil)
        case .chatLeave: chatLeave()
        case .chatToggle: toggleChat()
        case .chatEditCut, .chatEditCopy, .chatEditPaste, .chatEditSelectAll, .chatEditUndo, .chatEditRedo: chatEdit(a)
        case .chatAddPlace:                                // I9b: a mouse's button only (KeyMap.hit); the focus stays here
            if let d = code.current, otherProjectTab(d) { refuseForeign() } else { chatAddPlace(at: pointerPress) }
        case .chatAttachImage: chatAttachImage()          // J2: the image button's (the input only: its scope is chat)
        default: return box                                // not looked up here
        }
        return true
    }
    /// what each action of a page does (03 3.5.2); whether it can be used here is decided here
    func perform(_ a: KeyAction) -> Bool {
        // 03 15.3: any other action ends a run of ⇧W ⇧S, and of ↑↓ in the left list (I3b: they go on with it); what the
        // list stopped on opens first, so the action acts on it
        let listMove = MainController.listMoves.contains(a) && listStepping()
        if a != .fileNext && a != .filePrev && !listMove { fileStepInterrupt(keep: true) }
        followPerform(a)                                    // 03 15.7 (I13) 3.1: all but 3.4's stop the follow
        defer { followPerformed(a) }                        // I13c: a number, q, ⇧Q that changed the chat's target
        let inCode = window.firstResponder === code.text || window.firstResponder === code.spec.canvas
        let inRail = window.firstResponder === rail.nav.outline
        let outline = inRail ? rail.nav : nav
        switch a {
        case .projectSwitcher: openSwitcher()
        case .fileQuickOpen: openQuick()
        case .findOpen: openFind()
        case .findProject: openProjectFind()
        case .findNext: search(1)
        case .findPrev: search(-1)
        case .findForward: searchOn(1)       // 03 15.12
        case .findBackward: searchOn(-1)
        case .gotoLine: if code.current?.isVerify == true { appBeep() } else { openGoto() }
        case .historyBack: goBack()
        case .historyForward: goFwd()
        case .tabCloseOrWindow: if let d = code.current { closeTab(d) } else { window.performClose(nil) }
        case .tabClose: if let d = code.current { closeTab(d) }
        case .fileNext: fileStep(1)          // 03 15.3
        case .filePrev: fileStep(-1)
        case .tabNext: tabStep(1)
        case .tabPrev: tabStep(-1)
        case .tabReopen: reopenTab()
        case .tabList: openTabs()            // 03 15.12
        case .appQuit: NSApp.terminate(nil)
        // I5 (03 15.6): the sessions' numbers, q, ⇧Q; the page's send of the chat's words
        case .sessionSlot1, .sessionSlot2, .sessionSlot3, .sessionSlot4, .sessionSlot5, .sessionSlot6, .sessionSlot7,
             .sessionSlot8, .sessionSlot9, .sessionSlot10: slotPress(a.sessionSlotNumber!)
        case .feedToggle: feedToggle()                                // I10 (15.9 4)
        case .sessionAssign1, .sessionAssign2, .sessionAssign3, .sessionAssign4, .sessionAssign5, .sessionAssign6,
             .sessionAssign7, .sessionAssign8, .sessionAssign9, .sessionAssign10: slotAssign(a.sessionAssignNumber!)
        case .sessionPrevious: slotPrevious()
        case .sessionList: sessionBoardBegin(held: false)             // 03 15.11
        case .sessionNextWaiting: slotNextWaiting()
        case .chatSendFromPage: chatSendFromPage()
        case .editorOpen: openInEditor()
        case .locationCopy: copyLocation()
        case .chainSlot1, .chainSlot2, .chainSlot3, .chainSlot4, .chainSlot5, .chainSlot6, .chainSlot7, .chainSlot8, .chainSlot9:
            slot(a.slotNumber!)
        case .boardZoomIn: return boardZoom(.zoomIn)
        case .boardZoomOut: return boardZoom(.zoomOut)
        case .boardZoomReset: return boardZoom(.reset)
        case .boardZoomFit: return boardZoom(.fit)
        case .boardMap: if !boardMapToggle() { appBeep() }
        case .focusNext, .focusPrev:
            let order: [Focus] = [.nav, .code, .rail]
            let cur = inCode ? 1 : (inRail ? 2 : 0)
            setFocus(order[(cur + (a == .focusPrev ? 2 : 1)) % 3])
        case .screenNext: moveScreen(1)      // 11 2
        case .screenPrev: moveScreen(-1)
        case .cursorUp: if inCode { moveCaret(-1) } else if listMove { listStep(-1) } else { outline.move(-1) }
        case .cursorDown: if inCode { moveCaret(1) } else if listMove { listStep(1) } else { outline.move(1) }
        case .cursorLeft: if inCode { code.scrollBy(cols: -8) } else { outline.expandSelected(false) }
        case .cursorRight: if inCode { code.scrollBy(cols: 8) } else { outline.expandSelected(true) }
        case .itemOpen: if inCode, let s = code.specOn { s.activate(); return true }; if !inCode, let it = outline.selected { if inRail { railActivated(it) } else { if !navRowShown(it) { navSelected(it, activate: true) }; if it.k == .file || it.k == .change || it.k == .review { setFocus(.code) } } }
        case .itemFold: if inCode, let s = code.specOn { s.toggleFold(); return true }; if !inCode { outline.expandSelected(!(outline.selected.map { outline.outline.isItemExpanded($0) } ?? false)) }
        case .foldOpen, .foldClose:          // 03 15.11
            if inCode { code.specOn?.setFold(open: a == .foldOpen) } else { outline.foldSelected(open: a == .foldOpen) }
        case .pageHalfDown, .pageHalfUp, .pageDown, .pageUp:      // 03 15.11, 15.12
            let d = a == .pageHalfDown || a == .pageDown ? 1 : -1, whole = a == .pageDown || a == .pageUp
            let rows = d * (whole ? outline.pageRows : outline.halfRows)
            if inCode { code.turnPage(d, whole: whole) } else if listMove { listStep(rows) } else { outline.move(rows) }
        case .attentionNext: attentionNext()
        case .pageBottom: code.pageScroll(toEnd: true)
        case .pageTop: code.pageScroll(toEnd: false)
        case .projectNext: cycleProject(1)
        case .projectPrev: cycleProject(-1)
        case .appNext: cycleApp(1)
        case .appPrev: cycleApp(-1)
        case .modeTree: setMode(.tree)
        case .modeScreens: setMode(.screens)
        case .modeChanges: setMode(.changes)
        case .noiseToggle: toggleNoise()
        case .jumpBinding: bindingJump()
        case .jumpTest: verifyTestJump()
        case .changeNext: nextChange(1)
        case .changePrev: nextChange(-1)
        case .specToggleView: toggleSpecView()
        case .diffToggleView: toggleDiffView()
        case .peekOpen: peekLine()
        case .appHelp: openHelp()
        case .columnRail: setRail(hidden: !railHidden)
        case .columnNav: setNav(hidden: !navHidden)
        case .columnBoth: toggleWide()
        case .lineStart: code.scrollToLineStart(); updateStatus()
        case .lineEnd: code.scrollToLineEnd(); updateStatus()
        case .boardToggle: toggleBoard()
        case .legendOpen: openLegend()
        case .boardChangedOnly: if !verifyToggleChangedOnly() { appBeep() }
        case .boardRelatedOnly: if !verifyToggleRelatedOnly() { appBeep() }
        case .tagNext: if !verifyNextChange(1) { appBeep() }
        case .tagPrev: if !verifyNextChange(-1) { appBeep() }
        case .boardScrollStart: if !verifyScrollX(toEnd: false) { appBeep() }
        case .boardScrollEnd: if !verifyScrollX(toEnd: true) { appBeep() }
        case .boardDeselect: if !boardBack() { appBeep() }
        case .pageCancel: pageCancel(onBoard: inCode && code.current?.view == .board)      // 03 15.12
        case .reviewApprove: reviewKey(.approve)
        case .reviewSendBack: reviewKey(.fix)
        case .reviewHold: reviewKey(.hold)
        case .chatToggle: toggleChat()                     // 12 5.1
        case .chatFocus: chatFocusInput()
        case .chatAddPlace: chatAddPlace(at: pointerPress) // 12 12 (I9; I9b: a button's, at where it was pressed)
        case .sessionFollow: followToggle()                // 03 15.7 (I13)
        default: return false        // dialog.*, overlay.*, canvas.* and the chat panel's do not come here
        }
        return true
    }

    // MARK: timers (polling is slow unless the window is frontmost)
    var frontmost: Bool { opts.assumeFrontmost || (NSApp.isActive && window.isKeyWindow) }

    /// the poll's read of viz, on the main thread (the scenario's poll is this too): into the shared one, the heading,
    /// the chat's targets from the new Viz (12 3.2; I12m: open or closed, once a read), the numbers' squares
    func vizRead(_ v: Viz) {
        viz.take(v); updateHeader()
        if v.ok { chatTargetsRebuild(v) }
        slotsVizRead()
        followVizRead(v)                                // 03 15.7 (I13) 3.2: the session ended
    }

    func startTimers() {
        func add(_ s: TimeInterval, _ b: @escaping () -> Void) {
            let t = Timer(timeInterval: s, repeats: true) { _ in b() }
            t.tolerance = s * 0.2
            RunLoop.main.add(t, forMode: .common)
            timers.append(t)
        }
        add(5) { [weak self] in
            guard let self else { return }
            self.updateStatus()
            let gap: TimeInterval = self.frontmost ? 15 : 60
            if !self.opts.noViz, Date().timeIntervalSince(self.lastVizPoll) >= gap - 1 {
                self.lastVizPoll = Date()
                DispatchQueue.global(qos: .utility).async {
                    // 12 3.2: a Viz of its own, put into the shared one on the main thread (the chat keeps the new one)
                    let v = Viz(); v.fetch(); relieve()
                    DispatchQueue.main.async { self.vizRead(v) }
                }
            }
            guard self.frontmost, let p = self.current, p.table != nil else { return }
            let m = Project.mtime(p.top + "/.git/index")
            if m != p.indexMTime {
                p.indexMTime = m
                DispatchQueue.global(qos: .utility).async {
                    let t = p.readTable()
                    DispatchQueue.main.async { self.applyTable(p, t) }
                }
            } else if Int(Date().timeIntervalSince1970) % 10 < 5 { self.refreshStatusAsync(p); self.verifyTick(); self.reviewTick() }
        }
        lastVizPoll = Date()
    }

    /// 03 2.8: the project's tracked file list read again (the 5-second timer when .git/index moved; scenarios). A list
    /// that differs drops the project's remembered chains and binding hints (exists = tracked) and moves its table
    /// generation (a hint read before it is not kept). When the open tab is neither a diff nor a review, the chain shown
    /// is built again (the one in the rail when it is this project's, else the open file's screen's) and, when there is
    /// one, the rail drawn again with its selected chain file row and scroll put back, without opening it. The same list
    /// (an index rewritten with the same files) keeps them. Main thread
    func applyTable(_ p: Project, _ t: PathTable) {
        let changed = p.table?.buf != t.buf
        p.table = t
        if changed {
            p.tableGen += 1; hintGen += 1
            chainCache = chainCache.filter { !$0.key.hasPrefix(p.id + "|") }
            hintCache = hintCache.filter { !$0.key.hasPrefix(p.id + "|") }
            if p === current, let d = code.current, !d.isDiff, !d.isReviewTab {
                if let c = chain, p.apps.contains(where: { $0 === c.app }) { chain = chainFor(c.app, c.screen) }
                else if let (app, s) = p.screen(for: d.rel) { chain = chainFor(app, s) }
                if chain != nil {
                    let sel = rail.nav.selected?.rel, at = rail.nav.scroll.contentView.bounds.origin
                    updateRail()
                    if let r = sel, let it = rail.nav.roots.first(where: { $0.rel == r && $0.k == .chainFile }) {
                        rail.nav.select(it, scrollTo: false)
                        rail.nav.scroll.contentView.scroll(to: at); rail.nav.scroll.reflectScrolledClipView(rail.nav.scroll.contentView)
                    }
                }
            }
        }
        refreshStatusAsync(p)
    }

    func refreshStatusAsync(_ p: Project) {
        let before = p.status.count + p.untracked.count
        let snapshot = p.status
        DispatchQueue.global(qos: .utility).async {
            let q = Project(id: p.id, name: p.name, displayRoot: p.displayRoot, root: p.root, jsonui: p.jsonui)
            q.top = p.top; q.submodules = p.submodules
            q.refreshStatus()
            DispatchQueue.main.async {
                p.status = q.status; p.untracked = q.untracked; p.numstat = q.numstat
                if snapshot != q.status || before != q.status.count + q.untracked.count { self.rebuildNav(keepExpansion: true) }
                self.updateStatus()
            }
        }
    }

    func windowDidBecomeKey(_ n: Notification) {
        if let p = current, p.table != nil { refreshStatusAsync(p) }; verifyTick(); reviewTick()
        followFront()                                                     // 03 15.7 (I13) 2.1
        feedBecameFront()                                             // I10 (15.9 7)
    }
    func windowWillClose(_ n: Notification) { cancelSwitch(); if mode == .changes { markSeen() } }
    /// 05 10.6: the red close button does not close the window while a merge runs
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if confirm?.executing == true { appBeep(); return false }
        return true
    }

    // MARK: capture (in-app, content view only, 2x)
    func capture(_ name: String, stamp: String? = nil) {
        if ProcessInfo.processInfo.environment["GEOM"] != nil {
            let r = nav.outline.selectedRow
            log("GEOM navBox=\(navBox.frame) scroll=\(nav.scroll.frame) content=\(nav.scroll.contentSize) style=\(nav.scroll.scrollerStyle.rawValue) outline=\(nav.outline.frame) col=\(nav.outline.tableColumns.first?.width ?? -1) row=\(r >= 0 ? nav.outline.rect(ofRow: r) : .zero) rowView=\(r >= 0 ? (nav.outline.rowView(atRow: r, makeIfNecessary: false)?.frame ?? .zero) : .zero)")
        }
        guard !opts.shotDir.isEmpty else { return }
        autoreleasepool {
            memOverride = stamp
            updateStatus()
            status.layoutSubtreeIfNeeded()
            code.colorVisible()
            code.text.tlm.textViewportLayoutController.layoutViewport()
            let v = window.contentView!
            v.layoutSubtreeIfNeeded()
            v.displayIfNeeded()
            let b = v.bounds
            func grab() -> NSBitmapImageRep {
                let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(b.width * 2), pixelsHigh: Int(b.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                rep.size = b.size
                v.cacheDisplay(in: b, to: rep)
                return rep
            }
            var rep = grab()
            if isBlank(rep) {
                say("BLANK \(name) — showing window briefly")
                window.orderFrontRegardless()
                v.displayIfNeeded()
                rep = grab()
                window.orderOut(nil)
            }
            let path = opts.shotDir + "/" + name + ".png"
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            say("SHOT \(path) shown=\(stamp ?? "live") live=\(Int(Double(physFootprintBytes()) / 1048576)) MB")
            memOverride = nil
        }
        relieve()
        updateStatus()
    }
    func isBlank(_ r: NSBitmapImageRep) -> Bool {
        var seen = Set<Int>()
        for y in stride(from: 0, to: r.pixelsHigh, by: 37) { for x in stride(from: 0, to: r.pixelsWide, by: 41) {
            if let c = r.colorAt(x: x, y: y) { seen.insert(Int(c.redComponent * 31) << 10 | Int(c.greenComponent * 31) << 5 | Int(c.blueComponent * 31)) }
        } }
        return seen.count < 4
    }
}

extension CodePane {
    func load0() { showTransient(messageDoc("", ["読み込み中…"])) }
}

// MARK: - app delegate

final class AppDelegate: NSObject, NSApplicationDelegate {
    var c: MainController!
    var sig: [DispatchSourceSignal] = []
    var scenario: Scenario?
    let opts = Options.parse()
    func applicationDidFinishLaunching(_ n: Notification) {
        _ = keymap   // read the key table now: a default that does not read is said on every launch (03 3.5.2)
        VStore.configure(opts)
        keymap = KeyMap.load(opts)   // keys.json, once (03 3.5.6); before MainController, whose header takes the keys
        if let a = opts.appearance { NSApp.appearance = NSAppearance(named: a == "light" ? .aqua : .darkAqua) }
        if let t = opts.transcriptsDir { transcriptsRoot = t }      // 04 5.2 (a)
        c = MainController(opts)
        for s in [SIGTERM, SIGINT] {
            signal(s, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: s, queue: .main)
            src.setEventHandler { NSApp.terminate(nil) }
            src.resume(); sig.append(src)
        }
        if let sc = opts.scenario {
            scenario = Scenario(c, sc)
            scenario?.run()
        } else {
            c.window.center()
            c.window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            c.start { self.c.setFocus(.nav) }
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
    /// 03 15.10 (I7, 4): the app menu's「話した文をすぐ送らずに入力欄に入れる」
    @objc func talkToInputToggle(_ sender: Any?) { c?.prefs.update { $0.chatTalkToInput.toggle() } }
    @objc func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(talkToInputToggle(_:)) { item.state = c?.prefs.p.chatTalkToInput == true ? .on : .off }
        return true
    }
    /// 12 8.2 (J2i): a scenario's named pasteboard is put away when the app ends before its steps do
    func applicationWillTerminate(_ n: Notification) { chatTestPasteboardRelease() }
    /// 05 10.6: not while git merge runs (its check and undo would not happen)
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if c?.actions.merging == true { appBeep(); return .terminateCancel }
        return .terminateNow
    }
}

/// 03 15.10 (I7, 4): the app menu's item (a scenario reads the same item without the menu bar)
func talkToInputItem() -> NSMenuItem {
    let it = NSMenuItem(title: TalkText.toInputMenu, action: #selector(AppDelegate.talkToInputToggle(_:)), keyEquivalent: "")
    it.target = NSApp.delegate
    return it
}

func buildMenu() {
    let main = NSMenu()
    let appItem = NSMenuItem(); main.addItem(appItem)
    let m = NSMenu()
    // 03 15.10 (I7, 4): a setting of the mouse and the menu only (no key, not in the table); its check is set when the
    // menu opens (AppDelegate.validateMenuItem)
    m.addItem(talkToInputItem())
    m.addItem(.separator())
    m.addItem(withTitle: "コード閲覧を終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appItem.submenu = m
    NSApp.mainMenu = main
}
