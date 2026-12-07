import AppKit

// The scenario REC (the introduction video's frames, build/reports/video/capture-spec.md 1 and capture-spec-p.md): the
// window's content drawn off screen at a fixed rate while timed steps press keys and buttons through the window's door
// (KeyFake, as the tests do: no system event, the real pointer not moved) or hand any other step to the chat scenario's
// steps (chatStep: pause, poll, target, talkScript, foTick…). Written under --shots: the frames (f000123.png),
// frames.jsonl (each frame's time from the start, and how long it took to draw), events.jsonl (what was pressed, when,
// with the words to show and the pointer's place in the window's points from its top left), outs.jsonl (the key
// input's timer's outs with their times: fps's repeat and the holds begun) and beeps.jsonl (each refusal's beep).
//
// Two clocks (REC.clock):
//   "step" (the default): REC's own clock. The key input's clock (inputClock), the feed's, the talk band's (both read
//     inputClock or feed.clock), the stops of ⇧W ⇧S (stepClock), the follow's wait (followClock), the project switch's
//     (switchSettle), the short delays of what is drawn (uiTimer: the hint, the code's colors), the slots' pulse
//     (mediaNow) and the window's layers (speed 0, timeOffset) all run on it. Between two frames the steps and the key
//     input's deadlines are done at their own times, in order (a step first when both fall on one time); then the
//     frame is drawn at k / fps. A step that waits for real work (a read of viz, git, a file) keeps the clock still
//     until it is done, so every frame is there and its time is the clock's. The app's 5 s timer is stopped: viz is
//     read by the step poll, the changes by aiReread, the follow by foTick.
//   "real": the frames on the real clock (stage M): a frame every 1 / fps seconds, skipped while six PNGs wait.
//
// Config (REC.*): size [w, h] in points (default 1920×972), scale (pixels per point, default 2), fps (default 30),
// clock ("step" or "real"), draw ("layer", the default: the layers as shown, a fade in the middle too; or "cache":
// cacheDisplay as the stills), end (seconds of frames; default the last step's time + 1), prep (steps done before the
// first frame and not filmed: their own times from the prep's start, then prepEnd seconds, default 0.5),
// steps [{ "t": seconds, "do": … }], merge (true: the merge gate is the sandbox's, 05 11.3 (a)).

/// the key codes of an ANSI keyboard for the names a REC step uses (KeyGrid.named's keys too: delete, home, end,
/// pageup, pagedown…)
let recKeyCodes: [String: UInt16] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14,
    "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27,
    "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41,
    "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "`": 50,
].merging(KeyGrid.named.map { ($0.name, $0.code) }) { a, _ in a }
/// PNGs on the encoders' queue (six being made, six waiting) at which a frame waits (step) or is skipped (real)
let recQueued = 12
/// the longest a frame waits for the app's work (seconds of real time; REC's clock still)
let recSettleMax = 3.0

/// a dur move's places: one a frame (fps) over dur, eased in and out, the last at dur on the end; dur 0: the end at once
func recEased(from: NSPoint, to: NSPoint, dur: TimeInterval, fps: Double) -> [(TimeInterval, NSPoint)] {
    guard dur > 0 else { return [(0, to)] }
    let n = max(1, Int((dur * fps).rounded()))
    return (1...n).map { i in
        let f = Double(i) / Double(n), e = f < 0.5 ? 2 * f * f : 1 - pow(-2 * f + 2, 2) / 2
        return (dur * f, NSPoint(x: from.x + (to.x - from.x) * e, y: from.y + (to.y - from.y) * e))
    }
}
/// the modifiers a keyDown and keyUp hold alone (a flagsChanged each)
let recModifier: [String: KeyMods] = ["opt": .opt, "cmd": .cmd, "shift": .shift, "ctrl": .ctrl]
/// the characters ⇧ makes on an ANSI keyboard: the key under it (a step that names "?" presses ⇧ and /)
let recShifted: [String: String] = [
    "!": "1", "@": "2", "#": "3", "$": "4", "%": "5", "^": "6", "&": "7", "*": "8", "(": "9", ")": "0", "_": "-", "+": "=",
    "{": "[", "}": "]", "|": "\\", ":": ";", "\"": "'", "<": ",", ">": ".", "?": "/", "~": "`",
]

final class RecState {
    let stepped: Bool
    var t0: TimeInterval = 0                       // real: the frames' start (uptime)
    var clock: TimeInterval = 1000                 // step: REC's clock as the app reads it
    var origin: TimeInterval = 1000                // step: the clock at the first frame
    var recording = false                          // the prep's steps are not written
    var frames: FileHandle?
    var events: FileHandle?
    var outs: FileHandle?
    var beepFile: FileHandle?
    var timer: Timer?
    var n = 0
    var beeps = 0, prepBeeps = 0
    var downAt: [String: TimeInterval] = [:]
    var held: KeyMods = []                             // the modifiers held alone (keyDown "opt" …)
    var fps = 30.0                                     // the take's frames a second (a dur move: one move a frame)
    var hover: NSView?                                 // the view the pointer is over (its entered and exited)
    var waits = 0, waitMax = 0.0                       // frames that waited for the app's work, the longest (s)
    var waitOver: [Double] = []                        // frames drawn with the work still going after the limit
    var pointer = NSPoint(x: -1, y: -1)
    /// step: the short delays of what is drawn (uiTimer), due on REC's clock
    var uiTimers: [(due: TimeInterval, timer: Timer, work: () -> Void)] = []
    /// step: the steps still to do (their time on REC's clock); a key held is let go by one put in here
    var queue: [(at: TimeInterval, seq: Int, step: [String: Any])] = []
    var seq = 0
    let encode: OperationQueue = { let q = OperationQueue(); q.maxConcurrentOperationCount = 6; q.qualityOfService = .userInitiated; return q }()
    var skipped = 0
    var failed: String?                            // a step that cannot be done: the scene stops, REC end says it
    var pressed: [Int: NSView] = [:]               // the view each button's press went to (it gets the drags and the release)
    var place = ""                                     // the project and the tab shown at the last frame (a "place" event on a change)
    var later: [[String: Any]] = []                // the events of steps taken ahead (a tracked drag's), written in order
    func flushLater() { for l in later { RecState.line(events, l) }; later = [] }
    init(stepped: Bool) { self.stepped = stepped }
    /// seconds from the first frame (negative in the prep)
    func now() -> TimeInterval { stepped ? clock - origin : ProcessInfo.processInfo.systemUptime - t0 }
    func ms(_ t: TimeInterval) -> Double { (t * 1000).rounded() / 1000 }
    /// the key input's timer's outs (MainController.inputTick): fps's repeat and the holds begun, with their times
    func timerOuts(_ o: [KeyOut]) {
        guard !o.isEmpty, recording else { return }
        RecState.line(outs, ["t": ms(now()), "outs": o.map(\.line)])
    }
    func beep() {
        guard recording else { prepBeeps += 1; return }
        beeps += 1
        RecState.line(beepFile, ["t": ms(now())])
        say("REC beep t=\(String(format: "%.3f", now()))")
    }
    func put(_ at: TimeInterval, _ s: [String: Any]) {
        seq += 1
        let i = queue.firstIndex { $0.at > at + 1e-9 } ?? queue.count
        queue.insert((at, seq, s), at: i)
    }
    static func line(_ h: FileHandle?, _ o: [String: Any]) {
        guard let h, let d = try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys]) else { return }
        h.write(d + Data("\n".utf8))
    }
}

extension Scenario {
    func recRun(_ done: @escaping () -> Void) {
        // REC is for the introduction video's frames only, run by tools/video-rec.py on its stage (T-RC: in build/chat): a launch without
        // its own state folder, transcripts folder and viz home (the requester's would be read and written) is refused
        let env = ProcessInfo.processInfo.environment
        guard c.opts.stateDirGiven, c.opts.transcriptsDir != nil, let vh = env["JUI_VIZ_HOME"], vh.hasPrefix("/") else {
            say("REC refused not-isolated"); done(); return
        }
        // 05 11.3 (a): REC sends only (to the stage's fake viz); with REC.merge it merges too, in the sandbox only
        say("REC gate send=\(actionGate.send ? 1 : 0) merge=\(actionGate.mergeRoot == nil ? "no" : "yes") reason=\(actionGate.reason)")
        let dir = c.opts.shotDir
        guard !dir.isEmpty else { say("REC no --shots"); done(); return }
        let size = (cfg.value("REC.size") as? [NSNumber]).map { NSSize(width: $0[0].doubleValue, height: $0[1].doubleValue) } ?? NSSize(width: 1920, height: 972)
        let scale = (cfg.value("REC.scale") as? NSNumber)?.doubleValue ?? 2
        let fps = (cfg.value("REC.fps") as? NSNumber)?.doubleValue ?? 30
        let layerPath = cfg.str("REC.draw", "layer") != "cache"
        let stepped = cfg.str("REC.clock", "step") != "real"
        let steps = cfg.value("REC.steps") as? [[String: Any]] ?? []
        let prep = cfg.value("REC.prep") as? [[String: Any]] ?? []
        let tOf = { (s: [String: Any]) in (s["t"] as? NSNumber)?.doubleValue ?? 0 }
        let end = (cfg.value("REC.end") as? NSNumber)?.doubleValue ?? ((steps.map(tOf).max() ?? 0) + 1)
        let prepEnd = (prep.map(tOf).max() ?? 0) + ((cfg.value("REC.prepEnd") as? NSNumber)?.doubleValue ?? (prep.isEmpty ? 0 : 0.5))
        chatInputSetup(name)                          // 12 5.3: Roman input only, ⌘V puts in REC.paste (as chatSteps)
        c.window.contentMinSize = NSSize(width: min(size.width, c.window.contentMinSize.width), height: min(size.height, c.window.contentMinSize.height))
        c.window.setContentSize(size)
        c.window.contentView?.layoutSubtreeIfNeeded()
        let r = RecState(stepped: stepped)
        r.fps = fps
        c.rec = r
        c.updateStatus()                               // the status bar without mem (capture-spec-p.md 0 3)
        recBeepHook = { [weak r] in r?.beep() }
        func open(_ name: String) -> FileHandle? {
            let p = dir + "/" + name
            FileManager.default.createFile(atPath: p, contents: nil)
            return FileHandle(forWritingAtPath: p)
        }
        r.frames = open("frames.jsonl"); r.events = open("events.jsonl"); r.outs = open("outs.jsonl"); r.beepFile = open("beeps.jsonl")
        let got = c.window.contentView?.bounds.size ?? .zero      // the size the window took (its minimum may differ)
        say("REC begin size=\(Int(got.width))x\(Int(got.height)) scale=\(scale) fps=\(fps) end=\(end) steps=\(steps.count) prep=\(prep.count) clock=\(stepped ? "step" : "real") draw=\(layerPath ? "layer" : "cache")")
        let draw = { (t: TimeInterval) in self.recFrame(r, t: t, scale: scale, dir: dir, layerPath: layerPath) }
        // the new size laid out and drawn before anything (a frame at once would show the size before)
        c.window.contentView?.layoutSubtreeIfNeeded()
        c.window.contentView?.displayIfNeeded()
        func finish() {
            DispatchQueue.global().async {
                r.encode.waitUntilAllOperationsAreFinished()
                DispatchQueue.main.async {
                    try? r.frames?.close(); try? r.events?.close(); try? r.outs?.close(); try? r.beepFile?.close()
                    say("REC end frames=\(r.n) skipped=\(r.skipped) beeps=\(r.beeps) prepBeeps=\(r.prepBeeps) waits=\(r.waits) waitMax=\(String(format: "%.3f", r.waitMax)) waitOver=\(r.waitOver.count) at=\(String(format: "%.3f", r.now()))\(r.failed.map { " failed=" + jsonString($0) } ?? "")")
                    recBeepHook = nil; recTimerHook = nil; recMediaClock = nil; self.c.chatWheelPointerFake = nil
                    self.c.rec = nil
                    done()
                }
            }
        }
        if stepped {
          after(0.3) {                                 // real time, before REC's clock starts: the resize settles
            self.recStepSetup(r)
            // the prep: its steps on the clock, no frame (the clock still moves frame by frame, as the ticks need)
            for s in prep { r.put(r.clock + tOf(s), s) }
            self.recPhase(r, length: prepEnd, fps: fps, draw: nil) {
                r.queue = []
                r.origin = r.clock
                r.recording = true
                say("REC film")                        // the prep's lines above, the take's below
                for s in steps { r.put(r.origin + tOf(s), s) }
                var first = true                       // T-RC: the first frame is drawn before the steps at 0
                let drawFirst = { (t: TimeInterval) in
                    draw(t)
                    if first { first = false; say("REC first frame") }
                    // the editing's list of where the take goes: the frame at which the project or the tab shown changed
                    let place = "\(self.c.current?.name ?? "-") · \(self.c.code.current?.title ?? "-")"
                    if place != r.place, r.recording {
                        r.place = place
                        RecState.line(r.events, ["t": r.ms(t), "type": "place", "label": place, "x": r.pointer.x, "y": r.pointer.y])
                    }
                }
                self.recPhase(r, length: end, fps: fps, draw: drawFirst) { finish() }
            }
          }
        } else {
            func runPrep(_ i: Int, _ t0: TimeInterval, _ then: @escaping () -> Void) {
                guard i < prep.count else { then(); return }
                let s = prep[i]
                after(max(0, tOf(s) - (ProcessInfo.processInfo.systemUptime - t0))) { self.recStep(r, s) { runPrep(i + 1, t0, then) } }
            }
            runPrep(0, ProcessInfo.processInfo.systemUptime) {
                self.after(prep.isEmpty ? 0 : 0.5) {
                    r.recording = true
                    say("REC film")
                    r.t0 = ProcessInfo.processInfo.systemUptime
                    draw(0)
                    let t = Timer(timeInterval: 1 / fps, repeats: true) { _ in draw(r.now()) }
                    RunLoop.main.add(t, forMode: .common)
                    r.timer = t
                    func run(_ i: Int) {
                        guard i < steps.count, r.failed == nil else {
                            self.after(max(0, end - r.now())) { r.timer?.invalidate(); r.timer = nil; finish() }
                            return
                        }
                        let s = steps[i]
                        self.after(max(0, tOf(s) - r.now())) { self.recStep(r, s) { run(i + 1) } }
                    }
                    run(0)
                }
            }
        }
    }

    // MARK: the stepped clock

    /// every clock the scenes' paths read is put on REC's (capture-spec-p.md 0 2; 09 V6-39 時計, the list in the stage P report)
    func recStepSetup(_ r: RecState) {
        c.inputClock = { [weak r] in r?.clock ?? 0 }
        c.feed.clock = { [weak r] in r?.clock ?? 0 }
        c.followManual = true
        c.followClock.manual = true
        c.stepClock.manual = true
        c.switchSettle.fakeNow = 0
        c.pressedMouse = { [weak r] in r?.pressed[1] != nil ? 1 : 0 }    // the buttons REC holds, not the real ones
        // the place the cards of ⇧V open around: REC's pointer (in the window's points from its bottom left)
        c.chatWheelPointerFake = { [weak self, weak r] in
            guard let r, r.pointer.x >= 0, let h = self?.c.window.contentView?.bounds.height else { return nil }
            return NSPoint(x: r.pointer.x, y: h - r.pointer.y)
        }
        for t in c.timers { t.invalidate() }
        c.timers = []
        recTimerHook = { [weak r] s, t, work in r?.uiTimers.append(((r?.clock ?? 0) + s, t, work)) }
        recMediaClock = { [weak r] in r?.clock ?? 0 }
        if let l = c.window.contentView?.layer { l.speed = 0; l.timeOffset = r.clock }
    }

    /// REC's clock moves on to v: the hand-driven clocks with it, the layers' time
    func recClockTo(_ r: RecState, _ v: TimeInterval) {
        let dt = v - r.clock
        guard dt > 0 else { return }
        r.clock = v
        c.stepClock.advance(dt); c.followClock.advance(dt); c.switchSettle.advance(dt)
        if let l = c.window.contentView?.layer { l.timeOffset = v }
        if !c.timers.isEmpty { for t in c.timers { t.invalidate() }; c.timers = [] }   // a start after REC's own: stopped
    }

    /// length seconds of frames from the clock now: before each frame, what falls due by its time is done in order
    func recPhase(_ r: RecState, length: TimeInterval, fps: Double, draw: ((TimeInterval) -> Void)?, _ done: @escaping () -> Void) {
        let origin = r.clock
        let count = Int((length * fps).rounded())
        func frame(_ k: Int) {
            guard k < count else {
                recRunUntil(r, origin + length) { self.recClockTo(r, origin + length); done() }
                return
            }
            let t = origin + Double(k) / fps
            // a frame shows what was done before its time: the steps due at t are done after it is drawn (they show
            // from the next frame; the first frame is the prep's end)
            recRunUntil(r, t, before: true) {
                self.recClockTo(r, t)
                self.recFrameTicks()
                guard let draw else { DispatchQueue.main.async { frame(k + 1) }; return }
                func go() {
                    if r.encode.operationCount >= recQueued { self.after(0.005, go); return }      // the clock waits, no frame is lost
                    draw(t - r.origin)
                    DispatchQueue.main.async { frame(k + 1) }
                }
                self.recSettle(r, t) { go() }
            }
        }
        frame(0)
    }

    /// the steps, the key input's deadlines and the short delays due by t, each at its own time (a step first)
    func recRunUntil(_ r: RecState, _ t: TimeInterval, before: Bool = false, _ then: @escaping () -> Void) {
        if r.failed != nil { r.queue = [] }               // a step that could not be done: nothing after it is done
        let ts = r.queue.first?.at ?? .infinity
        let di = c.input.deadline ?? .infinity
        let du = r.uiTimers.map(\.due).min() ?? .infinity
        let m = min(ts, di, du)
        guard before ? m < t - 1e-6 : m <= t + 1e-9 else { then(); return }
        recClockTo(r, m)
        if ts <= di + 1e-6 && ts <= du + 1e-6 {          // a tie (sums of 0.05 drift by 1e-15): the step first
            let s = r.queue.removeFirst().step
            recStep(r, s) { DispatchQueue.main.async { self.recRunUntil(r, t, before: before, then) } }
        } else if di <= du {
            c.inputTick()
            if let d = c.input.deadline, d <= di + 1e-9 {       // a deadline that does not move: the input waits for nothing
                say("REC input deadline stuck at \(String(format: "%.3f", d - r.origin))"); then(); return
            }
            DispatchQueue.main.async { self.recRunUntil(r, t, before: before, then) }
        } else {
            let due = r.uiTimers.filter { $0.due <= m + 1e-9 }
            r.uiTimers.removeAll { $0.due <= m + 1e-9 }
            for u in due where u.timer.isValid { u.timer.invalidate(); u.work() }
            DispatchQueue.main.async { self.recRunUntil(r, t, before: before, then) }
        }
    }

    /// the app's work a frame would show half done: a project being entered (its tree, its AI's edits), a page or a
    /// review being built, a file being loaded. nil: none
    func recUnsettled() -> String? {
        if c.navTitle.stringValue == "読み込み中…" { return "project" }
        guard let p = c.current, p.table != nil else { return "project" }
        if p.ai == nil || c.aiReady != nil { return "ai" }
        if !c.reviewBusy.isEmpty { return "review" }
        if let (_, _, vp) = c.vPage, case .loading = vp.kind { return "page" }
        if c.code.loading { return "file" }
        if c.confirm != nil, c.actions.op?.dialog.status != nil { return "action" }   // the confirm's checks (確かめている…)
        return nil
    }

    /// before a frame: what the steps queued on the main thread done, then real time with REC's clock kept still
    /// while the app's work goes on (at most recSettleMax s; past it the frame is drawn and its time kept)
    func recSettle(_ r: RecState, _ t: TimeInterval, _ then: @escaping () -> Void) {
        let s0 = ProcessInfo.processInfo.systemUptime
        var hops = 0, saw = false
        func look() {
            if hops < 2 { hops += 1; DispatchQueue.main.async(execute: look); return }
            let why = recUnsettled()
            let waited = ProcessInfo.processInfo.systemUptime - s0
            if let why {
                saw = true
                if waited < recSettleMax { after(0.01, look); return }
                r.waitOver.append(t - r.origin)
                say("REC wait over \(why) t=\(String(format: "%.3f", t - r.origin))")
            }
            if saw { r.waits += 1; r.waitMax = max(r.waitMax, waited) }
            then()
        }
        look()
    }

    /// each frame: the band's words (talkTick reads inputClock), the feed's rows and fades (feedTick reads feed.clock)
    func recFrameTicks() {
        c.talkTick()
        c.feedTick()
    }

    /// a step that cannot be done: the scene stops (no step after it), REC end says failed=
    func recFail(_ r: RecState, _ why: String) {
        say("REC FAIL \(why)")
        if r.failed == nil { r.failed = why }
    }

    // MARK: frames

    /// one frame at t (seconds from the first frame): drawn here (the main thread, as AppKit draws), made a PNG on the
    /// encoders' queue. Real clock: with recQueued PNGs on the queue (six being made, six waiting), this tick is skipped
    /// (counted; the movie holds the frame before). Step clock: the clock waits while that many are queued
    func recFrame(_ r: RecState, t: TimeInterval, scale: Double, dir: String, layerPath: Bool) {
        if !r.stepped && r.encode.operationCount >= recQueued { r.skipped += 1; return }
        let s0 = ProcessInfo.processInfo.systemUptime
        let v = c.window.contentView!
        v.layoutSubtreeIfNeeded()
        c.code.colorVisible()
        c.code.text.tlm.textViewportLayoutController.layoutViewport()
        v.displayIfNeeded()
        let b = v.bounds
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(b.width * scale), pixelsHigh: Int(b.height * scale), bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return }
        rep.size = b.size
        if layerPath, let l = v.layer, let g = NSGraphicsContext(bitmapImageRep: rep) {
            // the layers as on screen now (their presentation: an opacity in the middle of its animation); the rep's
            // context already turns points into its pixels
            let cg = g.cgContext
            cg.translateBy(x: 0, y: b.height); cg.scaleBy(x: 1, y: -1)     // the layers' contents are drawn top down
            (l.presentation() ?? l).render(in: cg)
        } else {
            v.cacheDisplay(in: b, to: rep)
        }
        let ms = (ProcessInfo.processInfo.systemUptime - s0) * 1000
        let n = r.n
        r.n += 1
        let path = dir + String(format: "/f%06d.png", n)
        r.encode.addOperation {
            let e0 = ProcessInfo.processInfo.systemUptime
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            let ems = (ProcessInfo.processInfo.systemUptime - e0) * 1000
            DispatchQueue.main.async {
                RecState.line(r.frames, ["n": n, "t": r.ms(t), "draw": (ms * 10).rounded() / 10, "png": (ems * 10).rounded() / 10])
            }
        }
    }

    // MARK: steps

    /// the words shown for a key: the label the app gives the chord in fps (03 3.5.3), e.g. ⇧W, ⇧⌘S, Tab
    static func recLabel(_ key: String, _ mods: [String]) -> String {
        let chord = (mods + [key]).joined(separator: "+")
        return Chord.parse(chord)?.label(.fps) ?? chord
    }

    func recStep(_ r: RecState, _ s: [String: Any], _ next: @escaping () -> Void) {
        func str(_ k: String) -> String { (s[k] as? String) ?? ((s[k] as? NSNumber)?.stringValue ?? "") }
        func num(_ k: String) -> Double { (s[k] as? NSNumber)?.doubleValue ?? Double(str(k)) ?? 0 }
        func event(_ type: String, _ label: String, _ more: [String: Any] = [:]) {     // its own time (a release's: after the hold)
            guard r.recording else { return }
            RecState.line(r.events, ["t": r.ms(r.now()), "type": type, "label": label, "x": r.pointer.x, "y": r.pointer.y].merging(more) { $1 })
        }
        let modNames = (s["mods"] as? [String]) ?? []
        var mods = KeyMods()                           // var: a sign ⇧ makes adds ⇧
        for m in modNames {
            switch m { case "shift": mods.insert(.shift); case "cmd": mods.insert(.cmd); case "opt": mods.insert(.opt); case "ctrl": mods.insert(.ctrl); default: break }
        }
        let w = c.window
        // a place in the window's points from its top left, as the events and the editing read it
        func at(_ x: Double, _ y: Double) -> NSPoint { NSPoint(x: x, y: (w.contentView?.bounds.height ?? 0) - y) }
        func mouse(_ type: NSEvent.EventType, _ p: NSPoint, count: Int = 1) {
            if let e = KeyFake.mouse(type, at: p, mods.union(r.held), window: w.windowNumber, count: count) { w.sendEvent(e) }
        }
        /// a move as the real pointer's reaches the app: the window of a scenario is not key and hands mouseMoved to no
        /// view, so the view under the point gets it (its responders after it, as AppKit's), with exited and entered
        /// when that view changes; the held modifiers in its flags (⌥'s look reads them)
        func moveTo(_ p: NSPoint) {
            let v = hit(p)
            hitSay("move", v)
            guard let e = KeyFake.mouse(.mouseMoved, at: p, mods.union(r.held), window: w.windowNumber) else { return }
            if v !== r.hover {
                func ee(_ t: NSEvent.EventType) -> NSEvent? { KeyFake.enterExit(t, at: p, mods.union(r.held), window: w.windowNumber) }
                if let o = r.hover, let x = ee(.mouseExited) { o.mouseExited(with: x) }
                if let v, let x = ee(.mouseEntered) { v.mouseEntered(with: x) }
                r.hover = v
            }
            // the window's own part of a move (MainWindow.sendEvent): with chat.wheel's cards up it chooses a card
            if c.chatWheel != nil { c.chatWheelMoved(to: p) }
            if let v { v.mouseMoved(with: e) } else { w.sendEvent(e) }
        }
        // a scenario's window is neither shown nor key, and it hands a press to no view (ChatScenario's wheelClick):
        // the press goes to the view under the point, which gets the drags and the release (as AppKit does). A view
        // that tracks the press in a loop of its own (a control, a text view, a list) reads the drags and the release
        // from the queue: they are posted first (the steps after the press up to its release), then it is pressed
        func hit(_ p: NSPoint) -> NSView? { w.contentView?.superview?.hitTest(p) }
        func hitSay(_ what: String, _ v: NSView?) { say("REC hit \(what) \(v.map { String(describing: type(of: $0)) } ?? "nothing")") }
        func press(_ b: Int, _ p: NSPoint, release given: [(type: NSEvent.EventType, p: NSPoint)]?, ahead: Bool = false) {
            let downT: NSEvent.EventType = b == 2 ? .rightMouseDown : .leftMouseDown
            guard let e = KeyFake.mouse(downT, at: p, mods, window: w.windowNumber) else { return }
            let n = w.clicksPassed
            w.sendEvent(e)                             // what the window itself takes (a button 3 and more, its own)
            guard w.clicksPassed > n, !w.isKeyWindow, let v = hit(p) else { hitSay("down", nil); return }
            hitSay("down", v)
            let tracks = v is NSControl || v is NSTextView
            // the steps after it up to the release are taken off the queue only for a view that tracks
            if tracks, let rel = given ?? (ahead ? takeUntilRelease(b) : nil) {
                for x in rel { if let ev = KeyFake.mouse(x.type, at: x.p, mods, window: w.windowNumber) { NSApp.postEvent(ev, atStart: false) } }
                if b == 2 { v.rightMouseDown(with: e) } else { v.mouseDown(with: e) }
                return
            }
            r.pressed[b] = v
            if b == 2 { v.rightMouseDown(with: e) } else { v.mouseDown(with: e) }
        }
        func dragTo(_ p: NSPoint) {
            guard let v = r.pressed[1], let e = KeyFake.mouse(.leftMouseDragged, at: p, mods, window: w.windowNumber) else { return }
            if c.chatWheel != nil { c.chatWheelMoved(to: p) }     // MainWindow.sendEvent's part, as a move's
            hitSay("drag", v); v.mouseDragged(with: e)
        }
        func release(_ b: Int, _ p: NSPoint) {
            guard let v = r.pressed.removeValue(forKey: b), let e = KeyFake.mouse(b == 2 ? .rightMouseUp : .leftMouseUp, at: p, mods, window: w.windowNumber) else { return }
            hitSay("up", v)
            if b == 2 { v.rightMouseUp(with: e) } else { v.mouseUp(with: e) }
        }
        /// the steps after a press up to its release (step clock: taken off the queue, their events written at their
        /// times), for a view that tracks; nil when the release is not among them
        func takeUntilRelease(_ b: Int) -> [(type: NSEvent.EventType, p: NSPoint)]? {
            guard r.stepped else { return nil }
            var out: [(type: NSEvent.EventType, p: NSPoint)] = [], lines: [[String: Any]] = [], last = 0
            var pt = r.pointer
            for (i, q) in r.queue.enumerated() {
                let d = (q.step["do"] as? String) ?? ""
                if d == "move" {
                    let to = NSPoint(x: (q.step["x"] as? NSNumber)?.doubleValue ?? pt.x, y: (q.step["y"] as? NSNumber)?.doubleValue ?? pt.y)
                    let dur = (q.step["dur"] as? NSNumber)?.doubleValue ?? 0
                    for (dt, p) in recEased(from: pt, to: to, dur: dur, fps: r.fps) {   // a dur move: a drag a frame
                        out.append((.leftMouseDragged, at(p.x, p.y)))
                        lines.append(["t": r.ms(q.at + dt - r.origin), "type": "pointer-move", "label": "", "x": p.x, "y": p.y])
                    }
                    pt = to
                } else if d == "up", Int((q.step["button"] as? NSNumber)?.doubleValue ?? 1) == b {
                    if q.step["x"] != nil { pt = NSPoint(x: (q.step["x"] as? NSNumber)?.doubleValue ?? 0, y: (q.step["y"] as? NSNumber)?.doubleValue ?? 0) }
                    out.append((b == 2 ? .rightMouseUp : .leftMouseUp, at(pt.x, pt.y)))
                    let label = (q.step["label"] as? String) ?? (b == 2 ? "右クリック" : "クリック")
                    lines.append(["t": r.ms(q.at - r.origin), "type": "button-up", "label": label, "x": pt.x, "y": pt.y, "button": b])
                    last = i + 1
                    break
                } else { return nil }                  // another step in the middle: no taking ahead
            }
            guard last > 0 else { return nil }
            r.queue.removeFirst(last)
            r.pointer = pt
            if r.recording { r.later.append(contentsOf: lines) }
            return out
        }
        switch str("do") {
        case "key", "keyDown", "keyUp":
            // a named key (KeyGrid.named's characters), a letter or a sign; a sign ⇧ makes ("?") presses ⇧ and its key
            let given = str("key"), k = given.count == 1 ? given : given.lowercased()
            let base = recShifted[k] ?? (k.count == 1 ? k.lowercased() : k)
            // a modifier alone ("opt", "cmd", "shift", "ctrl"), held: keyDown and keyUp send its flagsChanged (⌥ held)
            if let m = recModifier[base], str("do") != "key" {
                let label = str("label").isEmpty ? Self.recLabel(base, []) : str("label")
                c.lastOuts = []
                let down = str("do") == "keyDown"
                if down { r.held.insert(m) } else { r.held.remove(m) }
                if let e = KeyFake.mods(r.held, window: w.windowNumber) { w.sendEvent(e) }
                if down { r.downAt[label] = r.now(); event("key-down", label) } else {
                    let held = r.now() - (r.downAt.removeValue(forKey: label) ?? r.now())
                    if held >= 0.25 { event("hold", label, ["held": r.ms(held)]) }
                    event("key-up", label)
                }
                next(); return
            }
            guard let code = recKeyCodes[base] else { recFail(r, "no key \(given)"); next(); return }
            // ⇧ from the scene: named in mods, or a sign ⇧ makes ("?"), or a capital letter
            let shifted = modNames.contains("shift") || recShifted[k] != nil || (k.count == 1 && k != k.lowercased())
            if shifted { mods.insert(.shift) }
            let ch = str("char").isEmpty
                ? (KeyGrid.named.first { $0.name == base }?.chars ?? (recShifted[k] != nil ? k : (shifted ? base.uppercased() : base)))
                : str("char")
            let label = str("label").isEmpty ? Self.recLabel(recShifted[k] != nil ? k : base, recShifted[k] != nil ? modNames.filter { $0 != "shift" } : modNames + (shifted && !modNames.contains("shift") ? ["shift"] : [])) : str("label")
            func down() {
                r.downAt[label] = r.now()
                c.lastOuts = []
                if let e = KeyFake.key(ch, code: code, mods, up: false, window: w.windowNumber) { w.sendEvent(e) }
                event("key-down", label)
            }
            func up() {
                c.lastOuts = []
                if let e = KeyFake.key(ch, code: code, mods, up: true, window: w.windowNumber) { w.sendEvent(e) }
                let held = r.now() - (r.downAt.removeValue(forKey: label) ?? r.now())
                if held >= 0.25 { event("hold", label, ["held": r.ms(held)]) }
                event("key-up", label)
            }
            let hold = max(0.02, (s["hold"] as? NSNumber)?.doubleValue ?? 0.08)
            switch str("do") {
            case "keyDown": down(); next()
            case "keyUp": up(); next()
            case "key" where r.stepped:                // key: pressed; let go hold seconds later on REC's clock
                down()
                var u = s; u["do"] = "keyUp"; u["label"] = label
                r.put(r.clock + hold, u)
                next()
            default:                                   // key: pressed, let go after hold seconds (default 0.08)
                down()
                after(hold) { up(); next() }
            }
        case "text":                                   // typed into what has the focus (no key events: an input's text)
            (w.firstResponder as? NSTextView)?.insertText(str("text"), replacementRange: NSRange(location: NSNotFound, length: 0))
            event("text", str("text")); next()
        case "move":
            // dur: the pointer goes there frame by frame (a move per frame on REC's clock, a drag while button 1 is
            // held); without it, at once
            let dur = num("dur")
            if dur > 0 && r.stepped {
                let from = r.pointer.x < 0 ? NSPoint(x: num("x"), y: num("y")) : r.pointer
                for (dt, p) in recEased(from: from, to: NSPoint(x: num("x"), y: num("y")), dur: dur, fps: r.fps) {
                    r.put(r.clock + dt, ["do": "move", "x": p.x, "y": p.y])
                }
                next(); return
            }
            r.pointer = NSPoint(x: num("x"), y: num("y"))
            let p = at(num("x"), num("y"))
            if r.pressed[1] != nil { dragTo(p) } else { moveTo(p) }
            event("pointer-move", ""); next()
        case "down", "up":                             // button 1 (left), 2 (right), 3 and more through KeyFake.button
            let b = max(1, Int(num("button")))
            if s["x"] != nil { r.pointer = NSPoint(x: num("x"), y: num("y")) }
            let p = at(r.pointer.x, r.pointer.y), isUp = str("do") == "up"
            if isUp { r.downAt.removeValue(forKey: "button\(b)") } else { r.downAt["button\(b)"] = r.now() }
            let label = str("label").isEmpty ? (b == 1 ? "クリック" : b == 2 ? "右クリック" : "ボタン \(b)") : str("label")
            event(isUp ? "button-up" : "button-down", label, ["button": b])
            switch (b, isUp) {
            case (1...2, false): press(b, p, release: nil, ahead: true); r.flushLater()
            case (1...2, true): release(b, p)
            default: hitSay(isUp ? "up" : "down", hit(p)); if let e = KeyFake.button(b, mods, up: isUp, at: p) { w.sendEvent(e) }
            }
            next()
        case "click":                                  // button 1 (or 2) down and up at x, y
            let b = max(1, min(2, Int(num("button"))))
            if s["x"] != nil { r.pointer = NSPoint(x: num("x"), y: num("y")) }
            let p = at(r.pointer.x, r.pointer.y)
            let label = str("label").isEmpty ? (b == 2 ? "右クリック" : "クリック") : str("label")
            event("button-down", label, ["button": b]); event("button-up", label, ["button": b])
            press(b, p, release: [(b == 2 ? .rightMouseUp : .leftMouseUp, p)])
            release(b, p)                              // a view that does not track: its release now
            next()
        case "scroll":
            // the window's point, not the screen's: an event made from a CGEvent has no window, so its locationInWindow
            // is the CGEvent's place (y from the top of the first screen) as it is (FollowScenario's foWheel)
            let p = at(r.pointer.x, r.pointer.y)
            hitSay("scroll", hit(p))
            if let cg = scenarioWheel(.line, Int32(num("lines")), 0, command: modNames.contains("cmd")), let top = NSScreen.screens.first?.frame.maxY {
                cg.location = CGPoint(x: p.x, y: top - p.y)
                // to the view under the point, as the press is (the window's own routing of a wheel event that has no
                // window can miss it: ⌘ wheel on the board did not zoom)
                if let e = NSEvent(cgEvent: cg) { if let v = hit(p) { v.scrollWheel(with: e) } else { w.sendEvent(e) } }
            }
            let label = str("label").isEmpty ? (modNames.contains("cmd") ? "⌘ホイール" : "ホイール") : str("label")
            event("scroll", label, ["lines": num("lines")]); next()
        case "pointer":                                // T-RC: where the app reads the pointer (⇧V's cards open there), y down
            if let q = c.chatWheelPointer(), let h = w.contentView?.bounds.height {
                say("REC pointer x=\(Int(q.x.rounded())) y=\(Int((h - q.y).rounded()))")
            } else { say("REC pointer none") }
            next()
        case "mergeConfirm":
            // T-RC c, d: the review page of branch's change opened, every item approved by the page's own decision,
            // its button pressed: the merge's confirm as a person gets it (ACTION merge dialog mode= in the log; the
            // gate decides what it allows). Real time with REC's clock still
            guard let p = c.current else { say("REC mergeConfirm no project"); next(); return }
            let branch = str("branch"), t0 = ProcessInfo.processInfo.systemUptime
            func find() {
                if let ch = p.changes.first(where: { $0.branch == branch && $0.kind == .branch }) { c.openReview(ch.id, record: false); page(ch.id); return }
                if ProcessInfo.processInfo.systemUptime - t0 > 30 { say("REC mergeConfirm no change branch=\(branch)"); next(); return }
                if !p.changesBusy { c.refreshChangesAsync(p) }
                after(0.2, find)
            }
            func page(_ id: String) {
                guard ProcessInfo.processInfo.systemUptime - t0 < 30 else { say("REC mergeConfirm page out of time"); next(); return }
                guard let rv = c.reviewOn, rv.change.id == id else { after(0.2) { page(id) }; return }
                if let i = rv.items.firstIndex(where: { rv.decisions[$0.key]?.d != .approve }) {
                    c.reviewDecideAt(i, .approve); after(0.1) { page(id) }; return
                }
                guard c.reviewPrimary(rv) != .checking else { after(0.2) { page(id) }; return }
                let prim = c.reviewPrimary(rv)
                say("REC mergeConfirm button=\"\(prim.label)\" enabled=\(prim.verb != nil ? 1 : 0)")
                guard prim.verb == .merge else { next(); return }
                c.reviewAction(rv)
                shown()
            }
            // the confirm up and its checks done (its "確かめている…" gone): till then the keys are the action's (busy)
            func shown() {
                if c.confirm != nil, c.actions.op?.dialog.status == nil { next(); return }
                if ProcessInfo.processInfo.systemUptime - t0 > 30 { say("REC mergeConfirm no dialog"); next(); return }
                after(0.1, shown)
            }
            find()
        case "mark":                                   // a line in events.jsonl only (the editing's cue)
            event("mark", str("label")); next()
        case "realWait":                               // real seconds with REC's clock kept still (work that takes time)
            after(num("s")) { next() }
        case "settle":                                 // real time, the clock kept still, until the project's work is done
            let limit = ProcessInfo.processInfo.systemUptime + ((s["max"] as? NSNumber)?.doubleValue ?? 10)
            func done() -> Bool {
                guard let p = c.current else { return true }
                return p.table != nil && !p.changesBusy && c.aiReady == nil
            }
            func look() {
                if done() || ProcessInfo.processInfo.systemUptime > limit {
                    if !done() { say("REC settle out of time") }
                    after(0.05) { next() }          // what the work's end put on the main queue is drawn
                    return
                }
                after(0.02, look)
            }
            look()
        case "aiReread":                               // 5.1 2: the changes and the AI's edits read again now (as after 60 s)
            guard let p = c.current else { say("REC aiReread no project"); next(); return }
            let a = p.changesAt
            p.changesSlowAt = .distantPast
            c.refreshChangesAsync(p)
            let limit = ProcessInfo.processInfo.systemUptime + 15
            func look() {
                if (p.changesAt > a && !p.changesBusy) || ProcessInfo.processInfo.systemUptime > limit {
                    if p.changesAt <= a { say("REC aiReread out of time") }
                    // the AI's edits are read with the project only: read again here as the project's load does
                    // (App's load: loadAI, then the left list made again), for every project loaded (a session's edit
                    // in a project not in front is read too: q opens it with its AI mark)
                    let cc = self.c, sessions = cc.viz.sessions, day = cc.opts.day
                    let loaded = cc.projects.filter { $0.ai != nil }.map { ($0, $0.checkouts) }
                    DispatchQueue.global(qos: .utility).async {
                        for (q, co) in loaded { q.loadAI(forcedDay: day, sessions: sessions, checkouts: co) }
                        DispatchQueue.main.async {
                            if let cur = cc.current, loaded.contains(where: { $0.0 === cur }) { cc.rebuildNav(keepExpansion: true) }
                            say("REC aiReread " + loaded.map { "\($0.0.name)=\($0.0.ai?.edits.count ?? -1)" }.joined(separator: " "))
                            self.after(0.05) { next() }
                        }
                    }
                    return
                }
                after(0.02, look)
            }
            look()
        default:
            chatStep(s, next)
        }
    }
}
