import AppKit

// I7 (03 15.10, 12 18): chat.talk, speak while held. The press fixes the session (the number's, else the chat's
// target) and the project; the words heard are sent there on the release, by G's send (the place attached is the
// release's), or put at the input's end when they are not sent. Esc (talk.cancel) sends nothing. The listener is a
// protocol: the real one (macOS 26: SpeechAnalyzer) or a scenario's script; a scenario never makes the real one.

/// the words heard, made at the press and let go when the one time ends. Its callbacks come on the main thread
protocol TalkListener: AnyObject {
    /// begins hearing: the text so far (partial), the sound's level 0…1, a failure's words
    func start(partial: @escaping (String) -> Void, level: @escaping (Double) -> Void, failed: @escaping (String) -> Void)
    /// stops hearing: the last text (nil: it failed; then the text so far is what was heard)
    func stop(_ done: @escaping (String?) -> Void)
    /// stops with nothing more said back
    func cancel()
    /// the microphone is open (until then the band says マイクを開いています… after 0.2 s)
    var isOpen: Bool { get }
    /// the clock's work while speaking (a script's delays; the real one has none): seconds from the press
    func tick(_ elapsed: TimeInterval)
}

/// 6: what comes before the analyzer is ready is kept, and given from its start when it is ready; after that it goes
/// through. The real listener's sound and a script's words both go through it
final class TalkPending<T> {
    private let lock = NSLock()
    private var kept: [T] = []
    private var sink: ((T) -> Void)?
    func put(_ x: T) {
        lock.lock(); defer { lock.unlock() }
        if let s = sink { s(x) } else { kept.append(x) }
    }
    /// ready: what was kept first, in its order, then what comes
    func ready(_ s: @escaping (T) -> Void) {
        lock.lock(); defer { lock.unlock() }
        guard sink == nil else { return }
        for x in kept { s(x) }
        kept = []
        sink = s
    }
    var isReady: Bool { lock.lock(); defer { lock.unlock() }; return sink != nil }
    func drop() { lock.lock(); kept = []; sink = nil; lock.unlock() }
}

/// 7: the microphone's and speech recognition's permissions, read and asked; a scenario's fake answers in a run
protocol TalkPermissions: AnyObject {
    /// "undetermined", "granted" or "denied"
    func microphone() -> String
    func askMicrophone(_ done: @escaping () -> Void)
    func speech() -> String
    func askSpeech(_ done: @escaping () -> Void)
}

/// a scenario's permissions (12 18, 13): the states, and the answer an ask gets (no window)
final class TalkFakePermissions: TalkPermissions {
    var mic = "granted", speechState = "granted"
    var micAnswer = "granted", speechAnswer = "granted"
    var asked: [String] = []
    func microphone() -> String { mic }
    func askMicrophone(_ done: @escaping () -> Void) { asked.append("microphone"); mic = micAnswer; done() }
    func speech() -> String { speechState }
    func askSpeech(_ done: @escaping () -> Void) { asked.append("speech"); speechState = speechAnswer; done() }
}

/// a scenario's script (12 18): the last text, the text so far, a failure, no last text at all (the 5 s), the level
struct TalkScript {
    var text = ""
    var partial = ""
    var fail = false
    var noFinal = false
    var level = 0.5
    var holdFinal = false               // the last text kept until the scenario's talkFinal (making it, meanwhile)
    var openDelay = 0.0                 // 6: the microphone opens this long after the press
    var readyDelay = 0.0                // 6: the analyzer is ready this long after the press (the words kept till then)
    var noData = false                  // 6: no Japanese data on this Mac
    var oldOS = false                   // 6: before macOS 26
    var dropAt: Double?                 // 改め 3-7: the microphone lost (or the hearing failed) this long after the press
}

/// a scenario's listener: says back what the script holds
final class TalkScriptListener: TalkListener {
    let script: TalkScript
    private var done = false
    private var held: ((String?) -> Void)?
    private let pending = TalkPending<String>()     // the words spoken before the analyzer is ready, kept as the sound is
    private var heard = ""                          // what the analyzer was given
    private(set) var isOpen = false
    private var failed: ((String) -> Void)?
    /// the times a script's microphone opened (改め 3-10: none without the Japanese data)
    static var opens = 0
    init(_ s: TalkScript) { script = s }
    /// holdFinal: the last text now
    func deliver() { let cb = held; held = nil; cb?(script.fail ? nil : heard) }
    func start(partial: @escaping (String) -> Void, level: @escaping (Double) -> Void, failed: @escaping (String) -> Void) {
        if script.noData { failed("no-data"); return }  // 改め 3-10: checked before the microphone opens
        self.failed = failed
        pending.put(script.text)                    // spoken from the press
        tick(0)
        if !script.partial.isEmpty { partial(script.partial) }
        level(script.level)
    }
    func tick(_ elapsed: TimeInterval) {
        if !isOpen && elapsed >= script.openDelay { isOpen = true; TalkScriptListener.opens += 1 }
        if elapsed >= script.readyDelay { ready() }
        if let d = script.dropAt, elapsed >= d, !done, let f = failed { failed = nil; f("failed") }   // 改め 3-7
    }
    private func ready() { pending.ready { [weak self] w in self?.heard += w } }
    func stop(_ cb: @escaping (String?) -> Void) {
        guard !done else { return }
        done = true
        ready()                                     // as the real one waits for its analyzer
        if script.noFinal { return }
        if script.holdFinal { held = cb; return }
        cb(script.fail ? nil : heard)
    }
    func cancel() { done = true; failed = nil; pending.drop() }
}

/// the band's words (12 18; natural Japanese, the target's name as the chat shows it)
enum TalkText {
    static let listening = "聞き取り中"
    static let making = "文字にしています…"
    static let opening = "マイクを開いています…"
    static let oldOS = "この macOS では話して送ることができません（macOS 26 から）。"
    static let noData = "日本語の聞き取りのデータがこの Mac にありません。"
    static let askAgain = "許可したら、もう一度押してください。"
    static let micDenied = "マイクを使う許可が無いので、聞き取れません。システム設定の『プライバシーとセキュリティ』→『マイク』でオンにしてください。"
    static let speechDenied = "音声認識を使う許可が無いので、聞き取れません。システム設定の『プライバシーとセキュリティ』→『音声認識』でオンにしてください。"
    static let noMicrophone = "マイクを開けなかったので、聞き取れません。"
    /// 03 15.12: the key that cancels where the focus is (typing: the chat's input, where a letter is typed)
    static func cancelHint(typing: Bool) -> String { ((typing ? keymap.cancelLabel() : KeyText.k(.inputCancel)) ?? "Esc") + " で取り消す" }
    static let releaseSends = "離すと送る"
    static let releasePuts = "離すと入力欄に入れる"     // 改め 3-9: with the setting on
    static let short = "押している間だけ聞き取ります。"
    static let nothing = "聞き取れませんでした。"
    static let failed = "聞き取りに失敗したので、送っていません。入力欄に入れました。"
    static let noTarget = "送り先が無いので、送っていません。入力欄に入れました。"
    static let noTargetYet = "送り先が無いので、離すと入力欄に入れます"
    static let composing = "変換中の文を確定してから話してください。"
    static let cancelled = "取り消しました。"
    static let away = "CodeView から離れたので、送っていません。入力欄に入れました。"
    static let menu = "話している途中でメニューが開いたので、送っていません。入力欄に入れました。"
    static let cmd = "話している途中で ⌘ が押されたので、送っていません。入力欄に入れました。"
    static let window = "話している途中で窓が開いたので、送っていません。入力欄に入れました。"
    static let lostRelease = "離したことが届かなかったので、送っていません。入力欄に入れました。"
    /// 4: the app menu's item
    static let toInputMenu = "話した文をすぐ送らずに入力欄に入れる"
    static let waitFull = "前の送信の結果を待っているので、送っていません。入力欄に入れました。"
    static let putInInput = "入力欄に入れました"
    static func cannot(_ name: String, _ why: String) -> String { "\(name) には送れません（\(why)）。入力欄に入れました。" }
    static func cannotYet(_ name: String, _ why: String) -> String { "\(name) には送れません（\(why)）· 離すと入力欄に入れます" }
    static func to(_ name: String) -> String { "→ \(name)" }
    /// 12 18 (3, 5): with nothing heard, nothing went to the input: its words are dropped
    static let putIn = "入力欄に入れました。"
    static func unsent(_ words: String, put: Bool) -> String { put || !words.hasSuffix(putIn) ? words : String(words.dropLast(putIn.count)) }
    static func sent(_ name: String) -> String { "送りました → \(name)" }
    static func waiting(_ name: String) -> String { "前の送信の結果を待って送ります → \(name)" }
    static func undelivered(_ name: String) -> String { "\(name) に届かなかったので、入力欄に入れました。" }
    static func left(_ n: Int) -> String { "あと \(n) 秒" }
    static func clock(_ s: Int) -> String { String(format: "%d:%02d", s / 60, s % 60) }
}

/// one time of speaking, from the press to its end (sent, waiting, put in the input, cancelled)
final class TalkRun {
    let source: KeyInput.Source         // the press that began it: only its release or cancel ends it
    let target: String?                 // the session fixed at the press
    let projectId: String
    let name: String                    // with the number's prefix ("3 · 名前"), as the band shows it
    let t0: TimeInterval                // the press (the key input's clock)
    let inInput: Bool                   // begun by a button in the chat's input: the focus stays there
    var listening = true                // false: let go, making its text
    var heard = ""                      // the text so far
    var listener: TalkListener?
    var finalBy: TimeInterval?          // the text not made by then (5 s): what was heard goes to the input (b)
    var cannot: String?                 // the press's read of viz: the session cannot take it (G's words)
    var lastRead: TimeInterval          // the last read of the source's real state (every 0.5 s while listening)
    var upOnce = false                  // 改め 3-6: the last read found it up (lost only when the next, 0.25 s on, does too)
    init(source: KeyInput.Source, target: String?, projectId: String, name: String, t0: TimeInterval, inInput: Bool) {
        self.source = source; self.target = target; self.projectId = projectId; self.name = name; self.t0 = t0
        self.inInput = inInput; lastRead = t0
    }
}

/// a spoken text to send: the release's place attached, the press's target, project and row
struct TalkSend {
    let body: String
    let ctx: ChatContext
    let target: String?
    let projectId: String
    let name: String
    let row: ChatTargetRow?
    var before: String? = nil           // 改め 3-3: chat.remembered when it began waiting (the result keeps a target chosen since)
    var waited = false
}

/// I7's state on the controller (one object, so the controller keeps one line for it)
final class TalkState {
    var run: TalkRun?
    var waiting: TalkSend?              // one at most, no ChatEntry until it goes (3)
    var note: String?                   // the band's words after the end, for 2 s
    var noteUntil: TimeInterval = 0
    var beeps = 0
    var refused = 0                     // presses refused while speaking (a scenario reads it)
    var script: TalkScript?             // a scenario's
    var scriptSet = false
    var timer: Timer?
    var snap: Viz?                      // the press's read of viz
    var perms: TalkPermissions?         // 7: made at the first press (a scenario's fake in a run)
    var fake: TalkFakePermissions?      // a scenario's, set by its steps
    var tracking = false                // a scenario's stand-in for the run loop's eventTracking mode (改め 3-6)
    var ask: (src: KeyInput.Source, t0: TimeInterval)?   // 7: a press waiting 0.3 s to ask a permission (refused)
    let band = TalkBandView()
}

/// the band over the page's bottom (12 18; 03 15.10): no click taken, nothing to move or close
final class TalkBandView: NSView {
    private let label = NSTextField(labelWithString: "")
    var level = 0.0 { didSet { needsDisplay = true } }
    var bars = false
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        // the clock's digits of one width: the band's width and edges do not move each second while silent (as Slots')
        label.font = NSFont.monospacedDigitSystemFont(ofSize: Fonts.ui.pointSize, weight: .regular)
        label.textColor = Pal.fg
        label.lineBreakMode = .byTruncatingHead
        addSubview(label)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }     // clicks go to the page under it
    var text: String { get { label.stringValue } set { label.stringValue = newValue; needsLayout = true } }
    /// the width its words need (the symbol, the bars when shown, the words, the ends)
    var fitWidth: CGFloat { (bars ? 64 : 34) + ceil(label.attributedStringValue.size().width) + 16 }
    override func layout() {
        super.layout()
        let x: CGFloat = bars ? 64 : 34
        label.frame = NSRect(x: x, y: (bounds.height - 18) / 2, width: bounds.width - x - 12, height: 18)
    }
    override func draw(_ dirty: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let p = NSBezierPath(roundedRect: r, xRadius: 8, yRadius: 8)
        Pal.bgCur.setFill(); p.fill()
        Pal.chromeLine.setStroke(); p.lineWidth = 1; p.stroke()
        // the microphone's symbol (no eye-like shape)
        if let img = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .regular)) {
            let sz = img.size
            let box = NSRect(x: 12, y: (bounds.height - sz.height) / 2, width: sz.width, height: sz.height).integral
            let tinted = NSImage(size: sz, flipped: false) { b in img.draw(in: b); Pal.fg.set(); b.fill(using: .sourceAtop); return true }
            tinted.draw(in: box)
        }
        guard bars else { return }
        // the sound's level: five bars
        for i in 0..<5 {
            let on = level * 5 > Double(i)
            let h = CGFloat(4 + i * 2)
            (on ? Pal.accent : Pal.comment).setFill()
            NSBezierPath(rect: NSRect(x: 34 + CGFloat(i) * 5, y: (bounds.height - h) / 2, width: 3, height: h)).fill()
        }
    }
    override func viewDidChangeEffectiveAppearance() { needsDisplay = true; label.textColor = Pal.fg }
}

extension MainController {
    func talkSay(_ s: String) { if scenarioRunning { say("TALK " + s) } }
    func talkBeep() { talkState.beeps += 1; appBeep() }

    /// its name on the band: the number's prefix and the name as the chat shows it
    func talkName(_ sid: String?) -> String {
        guard let sid else { return "" }
        let v = chat.snapshot ?? viz
        let n = v.session(sid).map(slotName) ?? chat.history[sid]?.last?.targetName
            ?? slots.slots.values.first { $0.session == sid }?.name ?? ""
        return slotPrefix(sid) + n
    }

    /// I7: refused while speaking (the target and the project stay the press's): a beep, counted
    func talkRefuses(_ what: String) -> Bool {
        guard chatTalkActive else { return false }
        talkState.refused += 1
        talkBeep()
        talkSay("refused \(what)")
        return true
    }

    // MARK: the press

    /// chat.talk's press (HOLD down, or LONG on a key shared with a tap: t in classic) from src; t0: when it was
    /// pressed. False: not begun (its release and cancel are to do nothing: refusedHolds)
    func talkBegin(at t0: TimeInterval, _ src: KeyInput.Source) -> Bool {
        if talkState.run != nil { talkBeep(); talkSay("refused again"); return false }     // one at a time, by its source
        if confirm != nil || overlay != nil { return false }                                // I2: taken, no beep
        if !talkCanListen(at: t0, src) { return false }                                     // 6, 7: refused, its release nothing
        fileStepInterrupt(keep: true)                    // 03 15.3: as any other action
        switchSettle.flush()                             // a switch waiting goes first (as I6)
        // the target the panel shows (I12m: made with it closed too, at each read of viz and each switch)
        let sid = chat.targetRow == nil ? nil : chat.target     // 改め 3-5: not in the list: no target
        let r = TalkRun(source: src, target: sid, projectId: current?.id ?? "", name: talkName(sid), t0: t0,
                        inInput: window.firstResponder === chat.input)
        talkState.run = r
        talkState.note = nil
        chatTalkActive = true
        talkSay("begin target=\(sid.map { String($0.prefix(8)) } ?? "-") name=\(jsonString(r.name)) input=\(r.inInput ? 1 : 0)")
        let l = talkMakeListener()
        r.listener = l
        if l == nil { talkFinish(r); talkBeep(); talkShowEnd(TalkText.oldOS); return true }
        l?.start(partial: { [weak self, weak r] t in
            guard let self, let r, self.talkState.run === r else { return }
            r.heard = t; self.talkShowBand()
        }, level: { [weak self, weak r] v in
            guard let self, let r, self.talkState.run === r else { return }
            self.talkState.band.level = v
        }, failed: { [weak self, weak r] why in
            guard let self, let r, self.talkState.run === r else { return }
            switch why {                                // 6: nothing to hear with: nothing happens on its release
            case "no-data": self.talkEnd(.cannotListen(TalkText.noData))
            case "no-microphone": self.talkEnd(.cannotListen(TalkText.noMicrophone))
            default: self.talkEnd(.failed)
            }
        })
        talkFetch(r)
        talkArm()
        talkShowBand()
        return true
    }

    /// the listener: a scenario's script (none set: nothing heard, TALK no-script); never the real one in a scenario.
    /// nil: this macOS has none (before 26)
    func talkMakeListener() -> TalkListener? {
        if scenarioRunning {
            guard talkState.scriptSet, let s = talkState.script else { talkSay("no-script"); return TalkScriptListener(TalkScript()) }
            return TalkScriptListener(s)
        }
        return talkRealListener()
    }

    /// 6: the real listener; in a scenario it is never made (TALK real-device-in-scenario, no microphone)
    func talkRealListener() -> TalkListener? {
        if scenarioRunning { talkSay("real-device-in-scenario listener"); return nil }
        if #available(macOS 26, *) { return TalkRealListener() }
        return nil
    }

    /// 7: the permissions: a scenario's fake (both given unless its steps say), else the system's
    func talkPermissions() -> TalkPermissions {
        if let p = talkState.perms { return p }
        let p: TalkPermissions
        if scenarioRunning {
            let f = talkState.fake ?? TalkFakePermissions()
            talkState.fake = f
            p = f
        } else { p = talkRealPermissions() ?? TalkFakePermissions() }
        talkState.perms = p
        return p
    }
    /// 7: the system's permissions; in a scenario they are never made (TALK real-device-in-scenario)
    func talkRealPermissions() -> TalkPermissions? {
        if scenarioRunning { talkSay("real-device-in-scenario permissions"); return nil }
        return TalkRealPermissions()
    }

    /// 6, 7: before a press begins: this macOS, the permissions. False: not begun (a beep and words, or an ask after
    /// 0.3 s held: the first long press asks, and that time hears nothing)
    func talkCanListen(at t0: TimeInterval, _ src: KeyInput.Source) -> Bool {
        let old = scenarioRunning ? (talkState.scriptSet && talkState.script?.oldOS == true) : !talkHasAnalyzer()
        if old { talkBeep(); talkShowEnd(TalkText.oldOS); talkSay("refused os"); return false }
        let p = talkPermissions()
        let mic = p.microphone(), sp = p.speech()
        if mic == "denied" { talkBeep(); talkShowEnd(TalkText.micDenied); talkSay("refused microphone"); return false }
        if mic == "granted" && sp == "denied" { talkBeep(); talkShowEnd(TalkText.speechDenied); talkSay("refused speech"); return false }
        if mic == "granted" && sp == "granted" { return true }
        talkState.ask = (src, t0)                       // undetermined: asked if held 0.3 s
        talkArm()
        talkSay("ask-wait")
        return false
    }
    /// 改め 3-8: the release or cancel of the press waiting to ask (from act, where refusedHolds lets it go): no ask
    func talkAskForget(_ src: KeyInput.Source) {
        guard talkState.ask?.src == src else { return }
        talkState.ask = nil
        talkSay("ask-short")
    }
    func talkHasAnalyzer() -> Bool {
        if #available(macOS 26, *) { return true }
        return false
    }

    /// 7: the press held 0.3 s: the microphone's permission asked (then speech recognition's, on a later press); this
    /// time hears nothing. A window of the OS taking the focus is not going away (nothing was heard)
    func talkAskTick(_ now: TimeInterval) {
        guard let a = talkState.ask else { return }
        if KeyInput.stillDown(a.src) == false { talkState.ask = nil; talkSay("ask-short"); return }   // let go before
        guard now - a.t0 >= 0.3 else { return }
        talkState.ask = nil
        let p = talkPermissions()
        let what = p.microphone() == "undetermined" ? "microphone" : "speech"
        talkShowEnd(TalkText.askAgain)
        talkSay("ask \(what)")
        let done: () -> Void = { [weak self] in self?.talkSay("asked \(what)") }
        if what == "microphone" { p.askMicrophone(done) } else { p.askSpeech(done) }
    }

    /// 12 18: one read of viz at the press (closed, the chat's copy is old): only whether the target can take it
    func talkFetch(_ r: TalkRun) {
        guard !opts.noViz else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self, weak r] in
            let v = Viz(); v.fetch()
            DispatchQueue.main.async {
                guard let self, let r, v.ok, self.talkState.run === r || self.talkState.run == nil else { return }
                self.talkState.snap = v
                r.cannot = self.talkCannot(r.target, v)
                if self.talkState.run === r { self.talkShowBand() }
                self.talkSay("read cannot=\(r.cannot.map(jsonString) ?? "-")")
            }
        }
    }

    /// the session cannot take a prompt (G's reason, 6.1's words), nil: it can
    func talkCannot(_ sid: String?, _ v: Viz) -> String? {
        guard let sid else { return nil }
        guard let s = v.session(sid) else { return ChatText.reason("session-ended") }
        if s.takesPrompt || (sid == chat.offlineTarget && s.cannotCode == "daemon-offline") { return nil }
        return ChatText.reason(s.cannotCode ?? "session-ended")
    }

    // MARK: the release, the end

    /// chat.talk's release (HOLD up) of the press that began it: shorter than 0.3 s from the press, nothing (a); else
    /// its text is made
    func talkRelease(_ src: KeyInput.Source) {
        guard let r = talkState.run, r.source == src, r.listening else { return }
        if inputClock() - r.t0 < 0.3 { talkEnd(.short); return }
        talkStopListening(r)
    }

    func talkStopListening(_ r: TalkRun) {
        r.listening = false
        r.finalBy = inputClock() + 5
        talkSay("making")
        talkShowBand()
        r.listener?.stop { [weak self, weak r] t in
            guard let self, let r, self.talkState.run === r else { return }
            if let t { self.talkHeard(t) } else { self.talkEnd(.failed) }
        }
    }

    enum TalkEnd { case short, nothing, failed, cancelled, away(String), cannotListen(String) }

    /// the text made: sent (or waiting), or into the input with its words
    func talkHeard(_ text: String) {
        guard let r = talkState.run else { return }
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if body.isEmpty { talkEnd(.nothing); return }
        let read = talkState.snap                       // the press's read: whether the target can take it
        talkFinish(r)
        let s = TalkSend(body: body, ctx: chatContext(), target: r.target, projectId: r.projectId, name: r.name,
                         row: r.target.flatMap { t in chat.targets.all.first { $0.session.id == t } })
        if prefs.p.chatTalkToInput {                    // 4: the setting (the app menu's item, prefs.json)
            talkPutInInput(body)
            talkShowEnd(KeyHints.statusTalkToInput)
            talkSay("to-input")
            return
        }
        if talkState.waiting != nil { talkUnsent(s, TalkText.waitFull, "wait-full"); return }
        if let (words, code) = talkCheck(s, read) { talkUnsent(s, words, code); return }
        if chat.posting {                               // 3: one waits, with no entry; sent after the result
            var w = s
            w.waited = true
            w.before = chat.remembered[s.projectId]
            talkState.waiting = w
            talkShowEnd(TalkText.waiting(s.name))
            talkSay("waiting")
            return
        }
        talkPost(s)
    }

    /// the one time ends without a send: its words on the band, what was heard into the input when it says so
    func talkEnd(_ how: TalkEnd) {
        guard let r = talkState.run else { return }
        talkFinish(r)
        let put = !r.heard.isEmpty
        switch how {
        case .short: talkBeep(); talkShowEnd(TalkText.short)
        case .nothing: talkBeep(); talkShowEnd(TalkText.nothing)
        case .cancelled: talkShowEnd(TalkText.cancelled)                                  // 5: no beep
        case .failed:
            talkBeep()
            talkPutInInput(r.heard)
            talkShowEnd(TalkText.unsent(TalkText.failed, put: put))
        case .away(let words):                                                              // 5: no beep
            talkPutInInput(r.heard)
            talkShowEnd(TalkText.unsent(words, put: put))
        case .cannotListen(let words): talkBeep(); talkShowEnd(words)                      // 6: no data, no microphone
        }
        talkSay("end \(how)")
    }

    /// what one time made is let go: the listener, the timers; chatTalkActive down
    func talkFinish(_ r: TalkRun) {
        r.listener?.cancel(); r.listener = nil
        talkState.run = nil
        talkState.snap = nil
        chatTalkActive = false
        talkArm()
    }

    // MARK: sending (G's send with the press's target and project; not chatTrySend)

    /// G's refusals, with the press's target and project (12 18): nil: it may go. The words (c) or (b); empty is (a)
    func talkCheck(_ s: TalkSend, _ read: Viz? = nil) -> (String, String)? {
        guard let sid = s.target else { return (TalkText.noTarget, "no-target") }
        if !actionGate.send { return (TalkText.cannot(s.name, ChatText.refusal(actionGate.reason)), actionGate.reason) }
        if chat.bandOnly { return (TalkText.cannot(s.name, ChatText.refusal("band")), "band") }
        // 改め 3-4: the press's project (a waiting one goes there though the project shown changed); gone: no target
        guard projects.contains(where: { $0.id == s.projectId }) else { return (TalkText.noTarget, "no-target") }
        // 改め 3-5: a target remembered but not in the list (a factory's) is none, as G's chatSendBlock (the list is
        // the current project's: another's keeps the row it had)
        let row = current?.id == s.projectId ? chat.targets.all.first { $0.session.id == sid } : s.row
        guard row != nil else { return (TalkText.noTarget, "no-target") }
        if let why = talkCannot(sid, read ?? chat.snapshot ?? viz) { return (TalkText.cannot(s.name, why), "cannot") }
        if let x = chatTextRefusal(body: s.body, ctx: s.ctx, id: chat.nextId, sessionId: nil) {
            return (TalkText.failed, x.code)
        }
        return nil
    }

    /// not sent: a beep, the text into the input, the words (2 s)
    func talkUnsent(_ s: TalkSend, _ words: String, _ code: String) {
        talkBeep()
        talkPutInInput(s.body)
        talkShowEnd(words)
        talkSay("unsent why=\(code)")
    }

    /// chatTalkSend (12 18): the post itself, as G's (12 4.1), with the press's target and project: the panel opened
    /// without the focus when closed, its target shown the press's; the entry with the spoken mark; chatPosted
    func talkPost(_ s: TalkSend) {
        guard let sid = s.target, let p = projects.first(where: { $0.id == s.projectId }) else { return }
        if !chatOpen { toggleChat(focusInput: false) }
        // 改め 3-3: the panel's target and remembered set to the press's only when sent at the release; a waiting one
        // leaves a target chosen meanwhile as it is, and its result is given remembered as it was when it began waiting
        if !s.waited, chat.target != sid { chat.remembered[p.id] = sid; chatTargetsRebuild(chat.snapshot ?? viz) }
        let text = chatMessage(s.body, s.ctx)
        let sha = chatSendSha(text, [])
        let id = chat.nextId
        let before = s.waited ? s.before : chat.remembered[p.id]
        let bare = (chat.snapshot ?? viz).session(sid).map(slotName) ?? chat.history[sid]?.last?.targetName ?? s.name
        let e = ChatEntry(id: id, target: sid, targetName: bare, body: chatNormalize(s.body), canned: false, summary: s.ctx.summary, sha: sha)
        e.spoken = true
        chat.remember(e)
        let n = text.unicodeScalars.count
        if scenarioRunning {
            say("CHAT send id=\(id) target=\(sid) chars=\(n) sha=\(String(sha.prefix(8))) spoken=1")
            say("CHAT entry id=\(id) state=posting code=-")
        }
        chat.renderConvo(); chat.showReason(); chat.showMessage()
        talkShowEnd(TalkText.sent(s.name))
        let row = s.row
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let o = vPost(route: .chat, verb: "chat", id: id, sessionId: sid, text: text, chars: n, project: p, images: [])
            DispatchQueue.main.async { self?.chatPosted(e, o, free: false, project: p.id, before: before, row: row) }
        }
    }

    /// chatPosted's end (12 18): a spoken entry failed or undelivered goes to the input's end (with text there too) and
    /// the band says so (unknown: the watch's, as G's); then the one waiting goes, checked again
    func talkPosted(_ e: ChatEntry, _ o: VPostOutcome) {
        if e.spoken && (o.state == "failed" || o.state == "undelivered") {
            talkPutInInput(e.body)
            talkShowEnd(TalkText.undelivered(slotPrefix(e.target) + e.targetName))
            talkSay("undelivered state=\(o.state) code=\(o.code)")
        }
        if let w = talkState.waiting, !chat.posting {
            talkState.waiting = nil
            if let (words, code) = talkCheck(w) { talkUnsent(w, words, code); return }
            talkPost(w)
        }
    }

    /// 12 18: at the input's end, after a newline when text is there; one ⌘Z takes it away alone (the input's undo,
    /// not setText). The panel opened without the focus when closed. Past G's cap it goes in too
    func talkPutInInput(_ text: String) {
        guard !text.isEmpty else { return }
        if !chatOpen { toggleChat(focusInput: false) }
        let t = chat.input
        let had = t.string as NSString
        let add = had.length == 0 ? text : "\n" + text
        let range = NSRange(location: had.length, length: 0)
        t.breakUndoCoalescing()
        guard t.shouldChangeText(in: range, replacementString: add) else { return }
        t.textStorage?.replaceCharacters(in: range, with: NSAttributedString(string: add, attributes: t.typingAttributes))
        t.didChangeText()
        t.breakUndoCoalescing()
        talkSay("input added=\(jsonString(text))")
    }

    /// a chat.talk button pressed while the input composes (03 15.10, I9c's exception): not begun, a beep and the
    /// words; its release is taken too
    func talkComposing(_ e: NSEvent) {
        chatWheelEatUp.insert(MainController.eatKey(e))
        talkBeep()
        talkShowEnd(TalkText.composing)
    }

    // MARK: the band and the timers

    /// the band while speaking: the clock or the making, the bars, the target, the text so far, Esc
    func talkShowBand() {
        guard let r = talkState.run else { talkLayoutBand(); return }
        let s = Int(max(0, inputClock() - r.t0))
        var parts: [String] = []
        if r.listening, r.listener?.isOpen == false {
            if inputClock() - r.t0 > 0.2 { parts.append(TalkText.opening) }         // 6: only when it takes longer
        } else if r.listening {
            parts.append(s >= 50 ? TalkText.left(max(0, 60 - s)) : "\(TalkText.listening) \(TalkText.clock(s))")
        } else { parts.append(TalkText.making) }
        if r.target == nil { parts.append(TalkText.noTargetYet) }
        else { parts.append(r.cannot.map { TalkText.cannotYet(r.name, $0) } ?? (TalkText.to(r.name) + " · " + (prefs.p.chatTalkToInput ? TalkText.releasePuts : TalkText.releaseSends))) }
        if !r.heard.isEmpty { parts.append(r.heard) }
        parts.append(TalkText.cancelHint(typing: talkTyping))
        talkState.band.bars = r.listening && r.listener?.isOpen != false
        talkState.band.text = parts.joined(separator: "  ")
        talkLayoutBand()
    }
    /// the words after the end, for 2 s
    func talkShowEnd(_ words: String) {
        talkState.note = words
        talkState.noteUntil = inputClock() + 2
        talkState.band.bars = false
        talkState.band.text = words
        talkSay("band text=\(jsonString(words))")
        talkLayoutBand()
        talkArm()
    }
    /// on the page's bottom, in the middle; away when nothing is said
    func talkLayoutBand() {
        let b = talkState.band
        guard talkState.run != nil || talkState.note != nil else { b.removeFromSuperview(); return }
        if b.superview !== code { code.addSubview(b) }
        // later-b: with the spec page's right pane open, the band keeps left of it (its buttons at the bottom not
        // covered): the width and the middle are the page's less the pane's; closed, the whole page's as before
        let room = code.bounds.width - (code.specOn.map { $0.sideW } ?? 0)
        let w = min(max(320, b.fitWidth), 720, max(320, room - 80))     // as wide as its words
        b.frame = NSRect(x: max(0, (room - w) / 2), y: code.isFlipped ? code.bounds.height - 56 : 20, width: w, height: 36).integral
        b.needsDisplay = true
    }
    /// one timer while something is on (speaking, or the words for 2 s); none while idle
    func talkArm() {
        let on = talkState.run != nil || talkState.note != nil || talkState.ask != nil
        if on && talkState.timer == nil {
            let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.talkTick() }
            RunLoop.main.add(t, forMode: .common)
            talkState.timer = t
        } else if !on, let t = talkState.timer {
            t.invalidate(); talkState.timer = nil
        }
    }
    /// the clock's work (inputClock): 60 s, the release not come (0.5 s), the text not made in 5 s, the words' 2 s
    func talkTick() {
        let now = inputClock()
        talkAskTick(now)
        if let r = talkState.run {
            r.listener?.tick(now - r.t0)
            if r.listening && now - r.t0 >= 60 { talkStopListening(r); return }      // its own state ends there
            if !r.listening, let by = r.finalBy, now >= by { talkEnd(.failed); return }
            // 改め 3-6: up twice, 0.25 s apart, is lost (a release still on its way ends it as always); not read while
            // the run loop tracks (a selection's drag)
            if r.listening && now - r.lastRead >= (r.upOnce ? 0.25 : 0.5) && !talkTracking() {
                r.lastRead = now
                let up = KeyInput.stillDown(r.source) == false
                if up && r.upOnce { inputLost(r.source); return }
                r.upOnce = up
                talkSay("read up=\(up ? 1 : 0)")
            }
            if r.listening { talkShowBand() }
        } else if talkState.note != nil, now >= talkState.noteUntil {
            talkState.note = nil
            talkLayoutBand()
        }
        talkArm()
    }

    /// the run loop tracking events (a drag; a scenario's step says so in its place)
    func talkTracking() -> Bool {
        if scenarioRunning { return talkState.tracking }
        return RunLoop.current.currentMode == .eventTracking
    }

    /// Esc, or another key of input.cancel (03 15.10, 15.12: before the key input) while speaking or making its text: nothing sent,
    /// nothing put in the input
    func talkCancelPress(_ e: NSEvent) -> Bool {
        // 改め 3-2: a list or a dialog up takes its Esc (its text goes on being made, and ends as always)
        guard talkState.run != nil, overlay == nil, confirm == nil, KeyMap.freshPress(e) != nil else { return false }
        guard keymap.givesUp(e, typing: talkTyping) else { return false }
        talkEnd(.cancelled)
        return true
    }
    /// the focus in the chat's input: a letter is typed there, not input.cancel's (03 15.12)
    var talkTyping: Bool { if case .chat(box: false) = inputContext() { return true }; return false }

    /// the press that began it ended without its release (I 3.6): away from CodeView, a menu, ⌘, the release lost.
    /// Making its text already: it goes on
    func talkCancelled(_ reason: String, _ src: KeyInput.Source) {
        guard let r = talkState.run, r.source == src, r.listening else { return }
        switch reason {
        case "menu": talkEnd(.away(TalkText.menu))
        case "otherKey": talkEnd(.away(TalkText.cmd))
        case "lost": talkEnd(.away(TalkText.lostRelease))
        default: talkEnd(.away(TalkText.away))
        }
    }

    /// a dialog or a list opened while speaking: as going away
    func talkWindowOpened() {
        guard let r = talkState.run, r.listening else { return }
        talkEnd(.away(TalkText.window))
    }

    /// the line a scenario reads: nothing left once a time ended (12 18, 15)
    func talkIdleLine() -> String {
        "TALK idle engine=\(talkState.run?.listener == nil ? "nil" : "on") recognizer=\(talkState.run == nil ? "nil" : "on") timers=\(talkState.timer == nil ? 0 : 1)"
    }
}
