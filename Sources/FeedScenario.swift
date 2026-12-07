import AppKit

// VFEED (docs/verify/09 V2-44, I10): the parts of the feed of corner notifications that need no viz (--no-viz: no
// read of viz, so the rows are put in through feedInject, the scenario's own entry). Its place (the default corner, a
// drag to each corner and the snap, a column hidden, both hidden: the status bar's line), ×, 「通知」 and feed.toggle,
// Esc, a click on it, its clock (6 s, the fade, the pointer on it and off it), the fifth row; the still with 4 rows.
// prefs.json (--state-dir) is read by the runner after the run.

extension Scenario {
    func vFeed(_ done: @escaping () -> Void) {
        var t: TimeInterval = 0
        c.feed.clock = { t }
        if c.chatOpen { c.toggleChat() }
        func at() -> String {
            let v = c.feed.view
            guard !v.isHidden else { return "-" }
            for right in [true, false] where right ? !c.railHidden : !c.navHidden {
                for top in [true, false] where c.feedFrame(right: right, top: top, height: v.frame.height) == v.frame {
                    return "\(right ? "rail" : "nav")-\(top ? "top" : "bottom")"
                }
            }
            return "other"
        }
        func line(_ tag: String) { say("VFEED \(c.feedLine(tag).dropFirst(5)) at=\(at())") }
        func add(_ n: Int, _ name: String, _ word: String, _ color: NSColor) { c.feedInject(n, name: name, word: word, color: color) }
        func tick(_ s: TimeInterval) { t += s; c.feedTick() }
        /// the header dragged by hand to a point near the corner (the column's corner, then 40 and 30 points in)
        func drag(_ right: Bool, _ top: Bool, _ tag: String) {
            let v = c.feed.view
            let start = NSPoint(x: v.frame.minX + 20, y: v.frame.minY + 10)
            let g = c.feedFrame(right: right, top: top, height: v.frame.height)
            let to = NSPoint(x: g.minX + 20 + (right ? -40 : 40), y: g.minY + 10 + (top ? 30 : -30))
            c.feedDragBegan(start); c.feedDragged(NSPoint(x: (start.x + to.x) / 2, y: (start.y + to.y) / 2))
            c.feedDragged(to)
            say("VFEED \(tag) dragging at=\(at())")
            c.feedDragEnded()
            line(tag)
        }
        line("empty")
        add(1, "会員登録の修正", VText.feedDone, SlotStrip.color("reply"))
        add(2, "別の作業", "回答待ち", SlotStrip.color("wait"))
        add(3, "画面の作業", VText.feedUndelivered, Pal.mDel)
        line("three")
        // 4 places: a drag to each, let go near it: the nearest corner
        drag(false, false, "to-nav-bottom")
        drag(false, true, "to-nav-top")
        drag(true, false, "to-rail-bottom")
        drag(true, true, "to-rail-top")
        // the chosen column hidden: the other one, the same end; the corner remembered stays
        c.setRail(hidden: true); line("rail-hidden")
        c.setRail(hidden: false); line("rail-shown")
        drag(false, false, "to-nav-bottom2")
        c.setNav(hidden: true); line("nav-hidden")
        // both hidden: the status bar's line (the newest)
        c.setRail(hidden: true); line("both-hidden")
        c.setNav(hidden: false); c.setRail(hidden: false); line("both-shown")
        // the chat panel open: the bottom corner over it
        c.toggleChat(focusInput: false)
        let chatTop = c.chat.frame.minY, feedBottom = c.feed.view.frame.maxY
        say("VFEED chat-open above=\(feedBottom <= chatTop ? 1 : 0) at=\(at())")
        c.toggleChat()
        drag(true, true, "back-rail-top")
        // a click on it is the feed's; button 3's place: nothing under the pointer there
        let v = c.feed.view
        let mid = v.convert(NSPoint(x: v.bounds.midX, y: FeedView.head + 2), to: nil)
        let hit = c.window.contentView.flatMap { cv in cv.superview.flatMap { cv.hitTest($0.convert(mid, from: nil)) } }
        say("VFEED click hit=\(hit.map { $0.isDescendant(of: v) ? "feed" : "other" } ?? "-") place=\(c.chatPointed(mid) == nil ? "none" : "some")")
        // under the curtain and the list: a list opened, the window laid out again (the feed placed again)
        c.openHelp(); c.layoutRoot()
        let ix = { (x: NSView) in self.c.root.subviews.firstIndex(of: x) ?? -1 }
        say("VFEED overlay under-scrim=\(ix(v) < ix(c.scrim) ? 1 : 0) under-list=\(c.overlay.map { ix(v) < ix($0) } == true ? 1 : 0)")
        c.closeOverlay()
        // Esc does not close it
        c.setFocus(.code); key("\u{1b}", code: 53); line("escape")
        // ×, 「通知」, feed.toggle (closed: nothing kept; opened: empty)
        v.close.onClick?(); line("x")
        add(4, "閉じている間", "回答待ち", SlotStrip.color("wait")); line("closed-event")
        c.header.feedButton.onClick?(); line("button")
        add(1, "会員登録の修正", VText.feedDone, SlotStrip.color("reply"))
        _ = c.perform(.feedToggle); line("toggle-off")
        _ = c.perform(.feedToggle); line("toggle-on")
        // the clock: 6 s full, then 1 s fading; the pointer on it stops all, off it each goes on from what it had left
        add(1, "会員登録の修正", VText.feedDone, SlotStrip.color("reply"))
        tick(3); add(2, "別の作業", "許可待ち", SlotStrip.color("wait"))
        tick(3); line("t6")
        tick(0.5); line("t6.5")
        c.feedHover(true); tick(5); line("hover-5s")
        c.feedHover(false); line("hover-off")
        tick(0.25); line("t+0.25")
        tick(0.25); line("t+0.5")
        tick(2.5); line("t+3")
        tick(0.5); line("t+3.5")
        // five: the oldest goes
        add(1, "会員登録の修正", VText.feedDone, SlotStrip.color("reply"))
        add(2, "別の作業", "回答待ち", SlotStrip.color("wait"))
        add(3, "画面の作業", VText.feedUndelivered, Pal.mDel)
        add(4, "とても長い名前の作業でこの列の幅には入らないので後ろが切られるはずの作業", VText.feedNoPrompt, Pal.mDel)
        line("four")
        shot("VFEED-rows") {
            add(5, "五つ目の作業", VText.feedEnded, Pal.mDel)
            line("five")
            // remembered: the corner top-left, the feed closed (the runner reads prefs.json)
            drag(false, true, "end-nav-top")
            v.close.onClick?(); line("end")
            let c = self.c
            // I10b (1): the stop let go when the feed moves, shrinks or hides under a still pointer (no mouseExited
            // comes then). The pointer is the scenario's own (feed.pointer), in window points
            func hov(_ tag: String) { say("VFEED \(tag) paused=\(c.feed.paused ? 1 : 0) hidden=\(v.isHidden ? 1 : 0)") }
            func on(_ y: CGFloat) -> NSPoint { v.convert(NSPoint(x: v.bounds.midX, y: y), to: nil) }
            c.feedSetHidden(false)
            add(1, "会員登録の修正", VText.feedDone, SlotStrip.color("reply"))
            add(2, "別の作業", "回答待ち", SlotStrip.color("wait"))
            let low = on(FeedView.head + FeedView.rowH * 1.5)            // the lower row
            c.feed.pointer = { low }; c.feedHover(true); hov("hover-lower")
            c.feedDrop(1); hov("hover-shrunk")                          // that row gone: the feed shorter, the pointer below it
            let one = on(FeedView.head + FeedView.rowH * 0.5)
            c.feed.pointer = { one }; c.feedHover(true); hov("hover-one")
            c.feedDrop(2); hov("hover-gone")                            // the last row gone: the feed hidden
            add(1, "会員登録の修正", VText.feedDone, SlotStrip.color("reply"))
            let head = on(FeedView.head / 2)
            c.feed.pointer = { head }; c.feedHover(true); hov("hover-head")
            // the header dragged to the right column's bottom (the pointer left where it was)
            let g = c.feedFrame(right: true, top: false, height: v.frame.height)
            let from = NSPoint(x: v.frame.minX + 20, y: v.frame.minY + 10)
            c.feedDragBegan(from); c.feedDragged(NSPoint(x: g.minX + 20, y: g.minY + 10)); c.feedDragEnded()
            hov("hover-dragged")
            let mid = on(FeedView.head + FeedView.rowH * 0.5)
            c.feed.pointer = { mid }; c.feedHover(true); hov("hover-cols")
            c.setRail(hidden: true); c.setNav(hidden: true); hov("hover-both-hidden")
            c.setNav(hidden: false); c.setRail(hidden: false)
            // I10b (3): the header's middle, on 「通知」: the handle takes the press (the label takes no clicks)
            let tp = v.convert(NSPoint(x: v.title.frame.midX, y: v.title.frame.midY), to: nil)
            let th = c.window.contentView.flatMap { cv in cv.superview.flatMap { cv.hitTest($0.convert(tp, from: nil)) } }
            say("VFEED head-hit=\(th === v.handle ? "handle" : th.map { String(describing: type(of: $0)) } ?? "-")")
            c.feed.pointer = nil
            drag(false, true, "end2-nav-top")
            v.close.onClick?(); line("end2")
            done()
        }
    }
}
