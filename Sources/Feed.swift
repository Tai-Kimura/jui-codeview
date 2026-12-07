import AppKit

// I10 (03 15.9, I-fps-design P7): the feed of corner notifications. What happened to a numbered session (its work
// done, waiting for the person, ended, not taking prompts, a chat send that did not reach it) as one row each, the
// newest 4, the newest on top, over a corner of the left list or the right column (the status bar's one line when both
// are hidden). Each row fades over 1 s after 6 s (the pointer on the feed stops them all); a click on a row chooses
// its number. Seen in slotsVizRead (after the reply marks, before slotSeen) and in chatEntryChanged; the heading's
// square of the number flashes once for each, the feed closed too.

/// one row: its number (1-10; nil for 「まだ通知はありません」, which has none) and session, the words shown, its
/// square's colour, and its time: the clock's end while it runs (deadline), what is left of its 7 s while stopped (left)
struct FeedRow {
    let id: Int
    let n: Int?
    let sid: String
    let text: String
    let color: NSColor
    var deadline: TimeInterval?
    var left: TimeInterval
}

/// a numbered session as the last read of viz had it (the base the next read is compared with)
struct FeedBase: Equatable { let wait: Bool; let gone: Bool; let takes: Bool }

enum FeedCorner: String, CaseIterable {
    case topRight = "top-right", bottomRight = "bottom-right", topLeft = "top-left", bottomLeft = "bottom-left"
    var right: Bool { self == .topRight || self == .bottomRight }
    var top: Bool { self == .topRight || self == .topLeft }
    static func of(right: Bool, top: Bool) -> FeedCorner {
        right ? (top ? .topRight : .bottomRight) : (top ? .topLeft : .bottomLeft)
    }
}

/// the feed's state (the controller's; the view is built once and added to the root once)
final class Feed {
    let view = FeedView()
    var rows: [FeedRow] = []                  // newest first
    var pending: [FeedRow] = []               // seen while the window was not in front (newest first, 4 at most)
    var pendingFlash: [Int] = []
    var base: [String: FeedBase]?             // nil until the first read that reached viz
    var lost = false                          // a read did not reach viz since the last one that did
    var timer: Timer?
    var paused = false
    var clock: (() -> TimeInterval)?          // a scenario's own clock (no timer then)
    var seq = 0
    var failed: Set<String> = []              // the chat entries already shown as 届かなかった
    var flashes = 0                           // the squares' flashes (a scenario's count)
    var flashUntil: [Int: TimeInterval] = [:]
    var drag: (from: NSPoint, origin: NSPoint)?
    var pointer: (() -> NSPoint?)?
    var dragMoved = false                     // later-a A2: the drag moved the feed (a press and release alone does not)            // a scenario's pointer, in window points (feedPointer)
    static let life: TimeInterval = 7, fade: TimeInterval = 1, cap = 4, flashTime: TimeInterval = 0.6
}

extension VText {
    static let feedDone = "作業が終わった"
    static let feedEnded = "セッションが終了"
    static let feedNoPrompt = "受け取れない"
    static let feedUndelivered = "届かなかった"
    static let feedTitle = "通知"
    static let feedClose = "通知を閉じる"
    static let feedShow = "隅の通知を出す"
    static let feedNone = "まだ通知はありません"
}

extension MainController {
    func feedNow() -> TimeInterval { feed.clock?() ?? ProcessInfo.processInfo.systemUptime }

    // MARK: what happened (03 15.9 1)

    /// slotsVizRead's part, after the reply marks (replied: the sessions that went busy → idle in this read), before
    /// slotSeen. The first read that reaches viz, and the first after one that did not, only take the base (waiting,
    /// ended, not taking prompts); the work done follows the reply marks
    func feedRead(replied: Set<String>) {
        let first = feed.base == nil, rebase = feed.lost
        var now: [String: FeedBase] = [:]
        for n in 1...10 {
            guard let sl = slots.slots[n] else { continue }
            let sid = sl.session
            let s = viz.session(sid)
            let b = feedState(sid)
            now[sid] = b
            if first { continue }
            // done: the reply mark, also for a number given while viz was not reached (no base for it yet)
            if replied.contains(sid), !(chatOpen && chat.target == sid && inFront()) {
                feedEvent(n, sid, s, VText.feedDone, SlotStrip.color("reply"))
            }
            guard let was = feed.base?[sid], !rebase else { continue }   // the other three: from a base only
            if b.wait && !was.wait { feedEvent(n, sid, s, feedWaitWord(sid, s), SlotStrip.color("wait")) }
            if b.gone && !was.gone { feedEvent(n, sid, s, VText.feedEnded, Pal.mDel) }
            else if !b.gone && was.takes && !b.takes { feedEvent(n, sid, s, VText.feedNoPrompt, Pal.mDel) }
        }
        feed.base = now
        feed.lost = false
    }

    /// a read that did not reach viz: the next one that does takes the base again
    func feedVizLost() { if feed.base != nil { feed.lost = true } }

    func feedState(_ sid: String) -> FeedBase {
        guard let s = viz.session(sid), s.status != "ended" else { return FeedBase(wait: false, gone: true, takes: false) }
        return FeedBase(wait: slotState(sid) == "wait", gone: false, takes: s.takesPrompt)
    }

    /// 回答待ち or 許可待ち, as the heading says them: the session's waitingFor, else its waiting agent's waitingOn
    func feedWaitWord(_ sid: String, _ s: VizSession?) -> String {
        let q = s?.status == "waiting" ? s?.waitingFor == "question"
            : viz.agents.first { $0.sessionId == sid && $0.state == "waiting" }?.waitingOn == "question"
        return q ? "回答待ち" : "許可待ち"
    }

    /// a number given (or moved) takes its session's state now as its base: one waiting already is not shown
    func feedBaseline(_ sid: String) {
        guard viz.ok, feed.base != nil else { return }
        feed.base?[sid] = feedState(sid)
    }

    /// 12 4 (chatEntryChanged): a send to a numbered session that failed or was not delivered for the session's reason
    static let feedSendCodes: Set<String> = ["session-ended", "no-relay", "old-plugin", "launch", "daemon-offline"]
    func feedSendFailed(_ e: ChatEntry) {
        guard e.state == "failed" || e.state == "undelivered" else { return }
        guard Self.feedSendCodes.contains(e.code) || (e.state == "undelivered" && e.code == "undelivered") else { return }
        guard !feed.failed.contains(e.id), let n = slots.number(of: e.target) else { return }
        feed.failed.insert(e.id)
        feedEvent(n, e.target, viz.ok ? viz.session(e.target) : nil, VText.feedUndelivered, Pal.mDel)
    }

    /// one thing that happened: a row (unless the feed is closed) and the square's flash; while the window is not in
    /// front both wait for it to come back (the newest 4)
    func feedEvent(_ n: Int, _ sid: String, _ s: VizSession?, _ word: String, _ color: NSColor) {
        let name = s.map(slotName) ?? slotEndedName(sid, s: nil, remembered: slots.slots[n])
        feed.seq += 1
        let row = FeedRow(id: feed.seq, n: n, sid: sid, text: "\(Self.slotDigit(n)) · \(name) \(word)", color: color,
                          deadline: nil, left: Feed.life)
        let front = inFront()
        if scenarioRunning { say("FEED event n=\(n) word=\(word) front=\(front ? 1 : 0) closed=\(prefs.p.feedHidden ? 1 : 0)") }
        if !front {
            if !prefs.p.feedHidden { feed.pending.insert(row, at: 0); if feed.pending.count > Feed.cap { feed.pending.removeLast() } }
            feed.pendingFlash.append(n)
            return
        }
        if !prefs.p.feedHidden { feedAdd([row]) }
        feedFlash([n])
    }

    /// I10's scenario entry (V2-44: no viz): a row as an event makes it
    func feedInject(_ n: Int, name: String, word: String, color: NSColor) {
        feed.seq += 1
        let row = FeedRow(id: feed.seq, n: n, sid: slots.slots[n]?.session ?? "", text: "\(Self.slotDigit(n)) · \(name) \(word)",
                          color: color, deadline: nil, left: Feed.life)
        if !prefs.p.feedHidden { feedAdd([row]) }
        feedFlash([n])
    }

    /// rows in, the newest on top; the fifth drops the oldest. Their 7 s start now (stopped while the pointer is on it).
    /// A real row takes the place of 「まだ通知はありません」 (the row with no number)
    func feedAdd(_ new: [FeedRow]) {
        let now = feedNow()
        if new.contains(where: { $0.n != nil }) { feed.rows.removeAll { $0.n == nil } }
        for var r in new.reversed() {
            if !feed.paused { r.deadline = now + r.left }
            feed.rows.insert(r, at: 0)
        }
        if feed.rows.count > Feed.cap { feed.rows.removeLast(feed.rows.count - Feed.cap) }
        feedRender()
        feedSchedule()
    }

    /// 7: the window back in front (the app made active, the window made key: App.swift's appBecameActive, I13's one
    /// observer, and windowDidBecomeKey call it): what waited comes out, its 6 s from now
    func feedBecameFront() {
        feedHoverCheck()                               // later-a-b: the pointer's place when it came in front decides
        guard inFront(), !feed.pending.isEmpty || !feed.pendingFlash.isEmpty else { return }
        let rows = feed.pending, fl = feed.pendingFlash
        feed.pending = []; feed.pendingFlash = []
        if scenarioRunning { say("FEED front rows=\(rows.count) flashes=\(fl.count)") }
        if !rows.isEmpty && !prefs.p.feedHidden { feedAdd(rows) }
        feedFlash(fl)
    }

    // MARK: the squares' flash (8)

    func feedFlash(_ ns: [Int]) {
        guard !ns.isEmpty else { return }
        let until = feedNow() + Feed.flashTime
        for n in ns { feed.flashes += 1; feed.flashUntil[n] = until; header.slots.flash(n) }
        if feed.clock == nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + Feed.flashTime + 0.02) { [weak self] in self?.feedFlashEnd() }
        }
    }
    func feedFlashEnd() {
        let now = feedNow()
        for (n, t) in feed.flashUntil where t <= now + 1e-9 { feed.flashUntil[n] = nil; header.slots.unflash(n) }
    }

    // MARK: going (6)

    /// a number chosen (slotChoose, the chat's target list) or given to another session: its rows go
    func feedDrop(_ n: Int) {
        let before = feed.rows.count + feed.pending.count
        feed.rows.removeAll { $0.n == n }
        feed.pending.removeAll { $0.n == n }
        if feed.rows.count + feed.pending.count != before { feedRender(); feedSchedule() }
    }
    /// a click on a row: its number pressed; its rows go only when that chose the session
    func feedPressed(_ n: Int) {
        guard overlay == nil, confirm == nil else { return }
        let before = chat.target
        defer { followPicked(from: before) }               // later-a A6: as the number key (status.onFeed comes here too)
        let chose = slotPress(n)
        if scenarioRunning { say("FEED press n=\(n) chose=\(chose ? 1 : 0)") }
        if chose { feedDrop(n) }
    }

    // MARK: time (5)

    func feedAlpha(_ r: FeedRow, _ now: TimeInterval) -> CGFloat {
        CGFloat(min(1, max(0, (r.deadline.map { $0 - now } ?? r.left) / Feed.fade)))
    }

    /// the one timer: the soonest row's start of fading or its end; none while no row runs (a scenario's clock: none)
    func feedSchedule() {
        feed.timer?.invalidate(); feed.timer = nil
        guard feed.clock == nil, !feed.paused else { return }
        let now = feedNow()
        let next = feed.rows.compactMap { r in r.deadline.map { $0 - now > Feed.fade ? $0 - Feed.fade : $0 } }.min()
        guard let next else { return }
        let t = Timer(timeInterval: max(0.01, next - now), repeats: false) { [weak self] _ in self?.feedTick() }
        RunLoop.main.add(t, forMode: .common)
        feed.timer = t
    }

    /// the rows come due: the ended ones go, the others fade as the clock says
    func feedTick() {
        let now = feedNow()
        let before = feed.rows.count
        feed.rows.removeAll { r in r.deadline.map { $0 <= now + 1e-9 } ?? false }
        if feed.rows.count != before { feedRender() } else { feedAlphas() }
        feedFlashEnd()
        feedSchedule()
    }

    /// the pointer on the feed stops every row; off it, each goes on from what it had left
    func feedHover(_ on: Bool) {
        guard on != feed.paused, !on || !feed.view.isHidden else { return }
        let now = feedNow()
        feed.paused = on
        for i in feed.rows.indices {
            if on { if let d = feed.rows[i].deadline { feed.rows[i].left = max(0, d - now); feed.rows[i].deadline = nil } }
            else { feed.rows[i].deadline = now + feed.rows[i].left }
        }
        if scenarioRunning { say("FEED hover \(on ? "on" : "off")") }
        feedAlphas()
        feedSchedule()
    }

    // MARK: the view and its place (3)

    func feedRender() {
        let rows = feed.rows
        feed.view.setRows(rows.map { ($0.id, $0.text, $0.color, $0.n) })
        feedAlphas()
        feedPlace()
    }

    /// each row's opacity: from the clock in a scenario and while stopped; a running fade is left to Core Animation
    func feedAlphas() {
        let now = feedNow()
        for (r, v) in zip(feed.rows, feed.view.rowViews) where v.rowId == r.id {
            let a = feedAlpha(r, now)
            if feed.clock != nil || feed.paused || r.deadline == nil {
                v.layer?.removeAllAnimations(); v.fading = false; v.alphaValue = a
            } else if let d = r.deadline, d - now <= Feed.fade + 1e-6 {
                guard !v.fading else { continue }
                v.fading = true
                v.alphaValue = a
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = max(0.01, d - now); ctx.timingFunction = CAMediaTimingFunction(name: .linear)
                    v.animator().alphaValue = 0
                }
            } else { v.layer?.removeAllAnimations(); v.fading = false; v.alphaValue = 1 }
        }
    }

    var feedCorner: FeedCorner { FeedCorner(rawValue: prefs.p.feedCorner) ?? .topRight }

    /// the column the feed is over (the chosen one, else the other one; nil: both hidden)
    func feedColumn() -> (right: Bool, top: Bool)? {
        let c = feedCorner
        if navHidden && railHidden { return nil }
        let right = c.right ? !railHidden : navHidden
        return (right, c.top)
    }

    func feedFrame(right: Bool, top: Bool, height h: CGFloat) -> NSRect {
        let col: NSView = right ? rail : navBox
        let r = root.convert(col.bounds, from: col)
        let y = top ? r.minY + 6 : r.maxY - h - 6
        return NSRect(x: r.minX + 6, y: y, width: max(60, r.width - 12), height: h)
    }

    /// where the pointer is (window points): a scenario's own (feed.pointer); nil in a scenario that sets none (the
    /// real pointer is not read there)
    func feedPointer() -> NSPoint? {
        if let f = feed.pointer { return f() }
        return scenarioRunning ? nil : window.mouseLocationOutsideOfEventStream
    }
    /// the feed moved, shrank or hid under a still pointer: no mouseExited comes, so its stop is let go here
    /// later-a A3: both ways: the feed shown, grown or come under a still pointer stops too (no mouseEntered comes
    /// then either); hidden, always let go; not while it is dragged. later-a-b: it stops only with the window in front
    /// (behind, the pointer's place is no hover: another app's window may be over it, and no mouseExited comes); out
    /// of it, let go always. Looked at again when the window comes in front (feedBecameFront)
    func feedHoverCheck() {
        guard feed.drag == nil else { return }
        let v = feed.view
        if v.isHidden || v.superview == nil { feedHover(false); return }
        guard let p = feedPointer() else { return }
        let inside = v.convert(v.bounds, to: nil).contains(p)
        if inside && !inFront() { return }
        feedHover(inside)
    }

    /// 3: placed again at each layout, a column shown or hidden, a split's move and the chat's height
    func feedPlace() {
        defer { feedHoverCheck() }
        let v = feed.view
        header.feedButton.isHidden = !prefs.p.feedHidden
        header.needsLayout = true
        let newest = prefs.p.feedHidden ? nil : feed.rows.first
        guard let col = feedColumn() else {
            v.isHidden = true
            status.setFeed(newest.map { r in
                let s = NSMutableAttributedString()
                s.add("■ ", r.color, Fonts.uiSmall); s.add(r.text, Pal.fg, Fonts.uiSmall)
                return s
            }, n: newest?.n)
            return
        }
        status.setFeed(nil, n: nil)
        v.isHidden = newest == nil
        guard !v.isHidden, feed.drag == nil else { return }
        v.frame = feedFrame(right: col.right, top: col.top, height: v.fittingHeight)
    }

    // MARK: moving and closing (4)

    func feedDragBegan(_ p: NSPoint) { feed.drag = (p, feed.view.frame.origin); feed.dragMoved = false }
    func feedDragged(_ p: NSPoint) {
        guard let d = feed.drag else { return }
        let o = NSPoint(x: d.origin.x + p.x - d.from.x, y: d.origin.y + p.y - d.from.y)
        if o != feed.view.frame.origin { feed.dragMoved = true }     // later-a A2: moved for real
        feed.view.setFrameOrigin(o)
    }
    /// let go: the nearest corner of the columns shown, written to prefs.json
    func feedDragEnded() {
        guard feed.drag != nil else { return }
        feed.drag = nil
        // later-a A2: pressed and let go where it was: nothing is written (with a column hidden, the nearest corner of
        // the one shown would replace the corner remembered)
        guard feed.dragMoved else { if scenarioRunning { say("FEED corner kept \(feedCorner.rawValue)") }; feedPlace(); return }
        let f = feed.view.frame
        var best: (FeedCorner, CGFloat)?
        for right in [true, false] where right ? !railHidden : !navHidden {
            for top in [true, false] {
                let g = feedFrame(right: right, top: top, height: f.height)
                let d = hypot(g.midX - f.midX, g.midY - f.midY)
                if best == nil || d < best!.1 { best = (.of(right: right, top: top), d) }
            }
        }
        if let b = best { prefs.update { $0.feedCorner = b.0.rawValue } }
        if scenarioRunning { say("FEED corner \(feedCorner.rawValue)") }
        feedPlace()
    }

    /// ×, 「通知」 and feed.toggle. Closed, nothing is kept; opened, the header and 「まだ通知はありません」 (a row of its own
    /// with no number: a click on it does nothing; it fades as the others, and the feed hides with it). The squares flash while it is closed too
    func feedSetHidden(_ h: Bool) {
        guard prefs.p.feedHidden != h else { return }
        prefs.update { $0.feedHidden = h }
        feed.rows = []; feed.pending = []
        if h { feed.paused = false; feed.drag = nil; feedRender(); feedSchedule() }
        else {
            feed.seq += 1
            feedAdd([FeedRow(id: feed.seq, n: nil, sid: "", text: VText.feedNone, color: .clear, deadline: nil, left: Feed.life)])
        }
        if scenarioRunning { say("FEED \(h ? "closed" : "opened")") }
    }
    func feedToggle() { feedSetHidden(!prefs.p.feedHidden) }

    // MARK: scenario

    /// one line: the rows (their words and opacity), where the feed is, the status bar's line, the squares flashing
    func feedLine(_ tag: String) -> String {
        let now = feedNow()
        let rows = feed.rows.map { "\($0.text)@\(String(format: "%.2f", Double(feedAlpha($0, now))))" }
        let place: String
        if prefs.p.feedHidden { place = "closed" }
        else if let c = feedColumn() { place = feed.view.isHidden ? "none" : "\(c.right ? "rail" : "nav")-\(c.top ? "top" : "bottom")" }
        else { place = status.feedMark.isHidden ? "none" : "status" }
        // flashing: the squares with their pulse on the layer now (a square made again carries it on)
        let sq = header.slots.squares.filter { $0.flashing && $0.pulsing }.compactMap { $0.item?.n }.map(String.init).joined(separator: ",")
        return "FEED \(tag) rows=\(jsonString(rows.joined(separator: " | "))) place=\(place) corner=\(feedCorner.rawValue)"
            + " status=\(jsonString(status.feedMark.isHidden ? "" : status.feedMark.stringValue)) flash=\(sq.isEmpty ? "-" : sq)"
            + " flashes=\(feed.flashes) pending=\(feed.pending.count) button=\(header.feedButton.isHidden ? 0 : 1)"
    }
}

/// the feed: a header (dragged to move it, × to close it), then the rows. Clicks on it stop here
final class FeedView: Plate {
    let title = FeedTitle(labelWithString: VText.feedTitle)
    let close = ClickLabel(labelWithString: "×")
    let handle = FeedHandle()
    private(set) var rowViews: [FeedRowView] = []
    var onHover: ((Bool) -> Void)?
    var onTracking: (() -> Void)?             // the tracking area made again (moved, resized): the stop looked at again
    var onPress: ((Int) -> Void)?
    private var area: NSTrackingArea?
    static let head: CGFloat = 20, rowH: CGFloat = 22
    var fittingHeight: CGFloat { Self.head + CGFloat(rowViews.count) * Self.rowH + 4 }

    override init(frame: NSRect) {
        super.init(frame: frame)
        color = Pal.chrome
        layer?.cornerRadius = 6; layer?.borderWidth = 1
        title.font = Fonts.uiSmallBold; title.textColor = Pal.comment
        close.font = Fonts.ui; close.textColor = Pal.comment; close.alignment = .center
        close.toolTip = VText.feedClose
        addSubview(handle); addSubview(title); addSubview(close)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func updateLayer() { super.updateLayer(); layer?.borderColor = Pal.chromeLine.cgColor }

    func setRows(_ rows: [(id: Int, text: String, color: NSColor, n: Int?)]) {
        guard rows.map(\.id) != rowViews.map(\.rowId) else { return }
        let keep = Dictionary(uniqueKeysWithValues: rowViews.map { ($0.rowId, $0) })
        rowViews.filter { v in !rows.contains { $0.id == v.rowId } }.forEach { $0.removeFromSuperview() }
        rowViews = rows.map { r in
            if let v = keep[r.id] { return v }
            let v = FeedRowView(id: r.id, n: r.n, text: r.text, color: r.color)
            v.onPress = { [weak self] in if let n = r.n { self?.onPress?(n) } }   // the row with no number: nothing
            addSubview(v)
            return v
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let w = bounds.width
        close.frame = NSRect(x: w - 22, y: 2, width: 18, height: 16)
        title.frame = NSRect(x: 8, y: 3, width: max(10, w - 40), height: 14)
        handle.frame = NSRect(x: 0, y: 0, width: w - 24, height: Self.head)
        for (i, v) in rowViews.enumerated() { v.frame = NSRect(x: 0, y: Self.head + CGFloat(i) * Self.rowH, width: w, height: Self.rowH) }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = area { removeTrackingArea(a) }
        let a = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(a); area = a
        onTracking?()
    }
    override func mouseEntered(with e: NSEvent) { onHover?(true) }
    override func mouseExited(with e: NSEvent) { onHover?(false) }
    // a click on the feed is the feed's (it does not reach what is under it)
    override func mouseDown(with e: NSEvent) {}
    override func rightMouseDown(with e: NSEvent) {}
    override func otherMouseDown(with e: NSEvent) {}
}

/// 「通知」 over the header: no clicks (they go to the handle under it)
final class FeedTitle: NSTextField {
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
}

/// the feed's header: dragging it moves the feed (in the root's points, as ChatHandle)
final class FeedHandle: NSView {
    var rootPoint: ((NSEvent) -> NSPoint)?
    var onBegin: ((NSPoint) -> Void)?
    var onDrag: ((NSPoint) -> Void)?
    var onEnd: (() -> Void)?
    override var isFlipped: Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with e: NSEvent) { if let p = rootPoint?(e) { onBegin?(p) } }
    override func mouseDragged(with e: NSEvent) { if let p = rootPoint?(e) { onDrag?(p) } }
    override func mouseUp(with e: NSEvent) { onEnd?() }
}

/// a row: the number's square in its colour, then "<n> · <名前> <語>" cut at its end
final class FeedRowView: NSView {
    let rowId: Int
    let n: Int?
    let color: NSColor
    let label = NSTextField(labelWithString: "")
    var fading = false
    var onPress: (() -> Void)?
    override var isFlipped: Bool { true }
    init(id: Int, n: Int?, text: String, color: NSColor) {
        rowId = id; self.n = n; self.color = color
        super.init(frame: .zero)
        wantsLayer = true
        label.font = Fonts.uiSmall; label.textColor = Pal.fg; label.lineBreakMode = .byTruncatingTail
        label.stringValue = text
        addSubview(label)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        label.frame = NSRect(x: 26, y: (bounds.height - 16) / 2, width: max(10, bounds.width - 32), height: 16)
    }
    override func draw(_ r: NSRect) {
        let sq = NSRect(x: 8, y: (bounds.height - 12) / 2, width: 12, height: 12)
        color.setFill()
        NSBezierPath(roundedRect: sq, xRadius: 2.5, yRadius: 2.5).fill()
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func mouseDown(with e: NSEvent) { onPress?() }
}
