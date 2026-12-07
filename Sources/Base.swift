import AppKit
import Darwin

// MARK: - logging / time

func log(_ s: String) {
    FileHandle.standardError.write((s + "\n").data(using: .utf8)!)
}

func say(_ s: String) {   // stdout, read by the measuring script
    FileHandle.standardOutput.write((s + "\n").data(using: .utf8)!)
}

let JST = TimeZone(identifier: "Asia/Tokyo")!

// MARK: - the scenario REC's clock (build/reports/video/capture-spec-p.md 0 2): nil outside it, so these are as before

/// REC's beep counter: every refusal's beep goes through appBeep
nonisolated(unsafe) var recBeepHook: (() -> Void)?
/// REC's stepped clock for the short delays of what is drawn (a hint, the code's colors): (seconds, work) → the work runs
/// when REC's time reaches it, and the returned timer (never scheduled) takes its invalidate as before
nonisolated(unsafe) var recTimerHook: ((TimeInterval, Timer, @escaping () -> Void) -> Void)?
/// REC's stepped clock for a pulse's elapsed time (the window's layers run on it)
nonisolated(unsafe) var recMediaClock: (() -> CFTimeInterval)?

func appBeep() { recBeepHook?(); NSSound.beep() }
/// a one-shot timer of what is drawn, s seconds from now (REC: s seconds of its clock)
func uiTimer(_ s: TimeInterval, _ work: @escaping () -> Void) -> Timer {
    guard let h = recTimerHook else { return Timer.scheduledTimer(withTimeInterval: s, repeats: false) { _ in work() } }
    let t = Timer(timeInterval: s, repeats: false) { _ in }
    h(s, t, work)
    return t
}
func mediaNow() -> CFTimeInterval { recMediaClock?() ?? CACurrentMediaTime() }

func jstDayStart(_ d: Date) -> Date {
    var c = Calendar(identifier: .gregorian); c.timeZone = JST
    return c.startOfDay(for: d)
}

nonisolated(unsafe) var fmtCache: [String: DateFormatter] = [:]
func fmt(_ d: Date, _ f: String) -> String {
    if let df = fmtCache[f] { return df.string(from: d) }
    let df = DateFormatter(); df.timeZone = JST; df.locale = Locale(identifier: "en_US_POSIX"); df.dateFormat = f
    fmtCache[f] = df
    return df.string(from: d)
}

let isoFrac: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
let isoPlain = ISO8601DateFormatter()
func parseISO(_ s: String) -> Date? { isoFrac.date(from: s) ?? isoPlain.date(from: s) }

let groupFmt: NumberFormatter = { let f = NumberFormatter(); f.numberStyle = .decimal; f.groupingSeparator = ","; return f }()
func grouped(_ n: Int) -> String { groupFmt.string(from: NSNumber(value: n)) ?? "\(n)" }

// MARK: - memory

/// give freed malloc pages back after a burst of parsing (they count in phys_footprint otherwise)
func relieve() {
    let a = malloc_zone_pressure_relief(nil, 0)
    let b = malloc_zone_pressure_relief(malloc_default_zone(), 0)
    if ProcessInfo.processInfo.environment["RELIEFLOG"] != nil { log("RELIEF released=\(a / 1024) KB + \(b / 1024) KB fp=\(physFootprintBytes() / 1048576) MB") }
}
func memlog(_ tag: String) {
    guard ProcessInfo.processInfo.environment["DEBUGMEM"] != nil else { return }
    var st = malloc_statistics_t(); malloc_zone_statistics(nil, &st)
    log("MEM \(tag): fp=\(physFootprintBytes() / 1048576) MB inuse=\(st.size_in_use / 1048576) MB alloc=\(st.size_allocated / 1048576) MB")
}

func physFootprintBytes() -> UInt64 {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let kr = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    return kr == KERN_SUCCESS ? info.phys_footprint : 0
}

/// the highest phys_footprint since the process started (the kernel's ledger)
func physFootprintPeakBytes() -> UInt64 {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let kr = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    return kr == KERN_SUCCESS ? UInt64(info.ledger_phys_footprint_peak) : 0
}

// MARK: - palette (UX-SPEC §3)

func hexColor(_ v: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
}

func dyn(_ d: UInt32, _ l: UInt32) -> NSColor {
    let dc = hexColor(d), lc = hexColor(l)
    return NSColor(name: nil) { ap in ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dc : lc }
}

enum Pal {
    static let bg = dyn(0x1E1F24, 0xFFFFFF)
    static let fg = dyn(0xDCDDE1, 0x1F2328)
    static let comment = dyn(0x9AA3B0, 0x5D6C79)
    static let keyword = dyn(0xFF7AB2, 0x9B2393)
    static let string = dyn(0xFF8E7A, 0xB4271A)
    static let number = dyn(0xD9C97C, 0x1C00CF)
    static let type = dyn(0x6BD5F5, 0x0B5A87)
    static let decl = dyn(0x7DD8B8, 0x2B6B6F)
    static let binding = dyn(0xC7A6FF, 0x6B2FB3)
    static let lineNo = dyn(0x8B93A1, 0x6A737D)
    static let gen = dyn(0xB4B8C2, 0x57606A)
    static let hidden = dyn(0xE0A458, 0x8A5300)
    static let bgCur = dyn(0x292B31, 0xF2F4F7)
    static let bgGen = dyn(0x24252B, 0xF6F7F9)
    static let bgAdd = dyn(0x1B3326, 0xE3F3E8)
    static let bgDel = dyn(0x3F2228, 0xFBE7E8)
    static let mAdd = dyn(0x3FB950, 0x1A7F37)
    static let mMod = dyn(0x58A6FF, 0x0969DA)
    static let mDel = dyn(0xF85149, 0xCF222E)
    static let mAI = dyn(0xD2A8FF, 0x8250DF)
    static let mAIDim = mAI.withAlphaComponent(0.6)     // a tree folder's (AI): present, but quieter than the counts
    // chrome (not in the token table; derived from bg)
    static let chrome = dyn(0x18191D, 0xF6F7F9)
    static let chromeLine = dyn(0x33353C, 0xD8DCE1)
    static let sel = dyn(0x2F3A4F, 0xDDE8F7)
    /// the card chosen of chat.wheel (12 14.2), under white words
    static let accent = dyn(0x2F6FD6, 0x0969DA)
    static let overlay = dyn(0x25272D, 0xFFFFFF)
    static let overlayBorder = dyn(0x50535D, 0x8C959F)
    /// an agent waiting for the human (its own colour, never the "working" green)
    static let wait = dyn(0xE3B341, 0x9A6700)
    /// neutral chips (コピー, worktree, 差分) and hunk header bands
    static let chip = dyn(0x30333A, 0xE6E9EE)
    static let chipText = dyn(0xC3C7CF, 0x424A53)
    static let band = dyn(0x2A2D35, 0xEAEEF3)
    /// changed words inside a −/+ pair (background only; the text stays in fg)
    static let wordDel = dyn(0x7A2E38, 0xFFC1C0)
    static let wordAdd = dyn(0x2E6B40, 0xABF2BC)
    // verification pages (docs/verify/03 4.1)
    static let vBlue = dyn(0x7FC4E0, 0x1F5F7A)
    static let vOnBlue = dyn(0x15181C, 0xFFFFFF)
    static let vTier = dyn(0x1F3540, 0xE4EEF2)
    static let vTierSoft = dyn(0x1B2A31, 0xEEF4F6)
    static let vOrange = dyn(0xF08A3C, 0xC2560B)
    static let vOrangeText = dyn(0xF5A05A, 0xA8470A)
    static let vOrangeBg = dyn(0x3A2416, 0xFBE9DC)
    static let vGrey = dyn(0x9AA3B0, 0x7E8590)
    static let vHatch = dyn(0x2A2D35, 0xE3E6EA)
    static let vInk2 = dyn(0xC2C7CF, 0x444B55)
    static let vInk3 = dyn(0x9AA3B0, 0x5C6370)
    static let vFadeTop = dyn(0x24252B, 0xF1F2F4)
    static let vFadeLine = dyn(0x50535D, 0xAEB4BD)
    static let vOKSoft = dyn(0x35596A, 0xB9D0DA)
    static let vBtnLine = dyn(0x50535D, 0xC3C8CF)
    // 11 5e: how much a state needs doing (the red and the yellow tiers; the grey and the blue are vGrey and vBlue)
    static let vActNow = dyn(0xF0705F, 0xC43D2B)
    static let vActCheck = dyn(0xE8C25A, 0x9A7400)
    // the parts' kinds (docs/verify/11 4): the band on a box's left and the fill of its upper (implementation) half
    static let vKindScreenBand = dyn(0x8A93A6, 0x6B7385), vKindScreenFill = dyn(0x2F3442, 0xE2E6EF)
    static let vKindVMBand = dyn(0xB39DDB, 0x6D4FC2), vKindVMFill = dyn(0x372E55, 0xE2D7FA)
    static let vKindUseCaseBand = dyn(0xA6C96A, 0x5E7F1E), vKindUseCaseFill = dyn(0x39401F, 0xE2EDC2)
    static let vKindRepoBand = dyn(0x5FBFB0, 0x1F7F72), vKindRepoFill = dyn(0x1C403B, 0xCDEDE6)
    static let vKindAPIBand = dyn(0xE08FB8, 0xA63D74), vKindAPIFill = dyn(0x48293F, 0xF8D6E7)
    static let vKindAppBand = dyn(0xB0A493, 0x746756), vKindAppFill = dyn(0x3F372B, 0xEDE4D5)
    static let scrim = NSColor(name: nil) { ap in
        ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 0, alpha: 0.5) : NSColor(white: 0.1, alpha: 0.32)
    }
}

// MARK: - fonts

enum Fonts {
    static let codeSize: CGFloat = 13
    static let lineH: CGFloat = 20
    static let code: NSFont = {
        let base = NSFont.monospacedSystemFont(ofSize: codeSize, weight: .regular)
        let d = base.fontDescriptor.addingAttributes([.cascadeList: [NSFontDescriptor(name: "HiraginoSans-W3", size: codeSize)]])
        return NSFont(descriptor: d, size: codeSize) ?? base
    }()
    static let codeBold: NSFont = {
        let base = NSFont.monospacedSystemFont(ofSize: codeSize, weight: .semibold)
        let d = base.fontDescriptor.addingAttributes([.cascadeList: [NSFontDescriptor(name: "HiraginoSans-W6", size: codeSize)]])
        return NSFont(descriptor: d, size: codeSize) ?? base
    }()
    static let charW: CGFloat = ("0" as NSString).size(withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: codeSize, weight: .regular)]).width
    static let ui = NSFont.systemFont(ofSize: 12.5)
    static let uiBold = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
    static let uiSmall = NSFont.systemFont(ofSize: 11)
    static let uiSmallBold = NSFont.systemFont(ofSize: 11, weight: .semibold)
    static let uiMono = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
    static let codePara: NSParagraphStyle = {
        let p = NSMutableParagraphStyle()
        p.minimumLineHeight = lineH; p.maximumLineHeight = lineH
        p.lineBreakMode = .byClipping
        return p
    }()
}

func attr(_ s: String, _ c: NSColor = Pal.fg, _ f: NSFont = Fonts.ui) -> NSAttributedString {
    NSAttributedString(string: s, attributes: [.foregroundColor: c, .font: f])
}

extension NSMutableAttributedString {
    @discardableResult func add(_ s: String, _ c: NSColor = Pal.fg, _ f: NSFont = Fonts.ui) -> NSMutableAttributedString {
        append(attr(s, c, f)); return self
    }
}

// MARK: - display width (CJK = 2 columns)

@inline(__always) func isWide(_ u: UInt32) -> Bool {
    (u >= 0x1100 && u <= 0x115F) || (u >= 0x2E80 && u <= 0xA4CF) || (u >= 0xAC00 && u <= 0xD7A3) ||
    (u >= 0xF900 && u <= 0xFAFF) || (u >= 0xFE30 && u <= 0xFE4F) || (u >= 0xFF00 && u <= 0xFF60) ||
    (u >= 0xFFE0 && u <= 0xFFE6) || (u >= 0x1F300 && u <= 0x1FAFF) || (u >= 0x20000 && u <= 0x3FFFD)
}

func displayWidth(_ s: Substring) -> Int {
    var w = 0
    for u in s.unicodeScalars { w += isWide(u.value) ? 2 : 1 }
    return w
}

// MARK: - character advance in the code font (the `$` line layer measures with it)

nonisolated(unsafe) var advCache: [UInt32: CGFloat] = [:]
/// advance of one character in the code font (Japanese falls back to Hiragino through the cascade list)
func adv(_ c: Character) -> CGFloat {
    guard let u = c.unicodeScalars.first?.value else { return Fonts.charW }
    if u < 0x7F { return Fonts.charW }
    // full-width characters take 1 em in a line; measured alone, CoreText trims punctuation such as "（" to half width
    if isWide(u) { return Fonts.codeSize }
    if let w = advCache[u] { return w }
    let w = (String(c) as NSString).size(withAttributes: [.font: Fonts.code]).width
    advCache[u] = w
    return w
}

// MARK: - one truncation rule everywhere: cut in the middle, keep the end (the extension)

let midKey = NSAttributedString.Key("cvMiddle")
/// a run that may be cut at its end or dropped before the name is cut (a screen's displayName)
let tailKey = NSAttributedString.Key("cvTail")

/// Shrinks the run marked with `midKey` (a file or folder name) by cutting characters out of its middle
/// until the whole string fits `width`; the extension and the start of the name stay.
func fitMiddle(_ a0: NSAttributedString, width: CGFloat) -> NSAttributedString {
    if a0.size().width <= width { return a0 }
    var a = a0
    // a droppable tail (a screen's displayName after its id) gives way first: it is cut at its end, and dropped
    // when fewer than about 6 of its characters would show, so the id itself stays whole
    var tr = NSRange(location: NSNotFound, length: 0)
    a.enumerateAttribute(tailKey, in: NSRange(location: 0, length: a.length)) { v, rr, stop in if v != nil { tr = rr; stop.pointee = true } }
    if tr.location != NSNotFound {
        let m = NSMutableAttributedString(attributedString: a)
        let tail = Array((a.string as NSString).substring(with: tr))
        let tattrs = a.attributes(at: tr.location, effectiveRange: nil)
        m.deleteCharacters(in: tr)
        // leading spaces and a trailing separator ("  ·  ") stay with a cut tail and go with a dropped one
        let lead = tail.prefix { $0 == " " }.count
        let trail = min(tail.count - lead, tail.reversed().prefix { $0 == " " || $0 == "·" }.count)
        func withTail(_ k: Int) -> NSAttributedString {
            let x = NSMutableAttributedString(attributedString: m)
            x.insert(NSAttributedString(string: String(tail[0..<(lead + k)]) + "…" + String(tail[(tail.count - trail)...]), attributes: tattrs), at: tr.location)
            return x
        }
        let body = tail.count - lead - trail
        if body > 6, withTail(6).size().width <= width {
            var lo = 6, hi = body - 1
            while lo < hi { let mid = (lo + hi + 1) / 2; if withTail(mid).size().width <= width { lo = mid } else { hi = mid - 1 } }
            return withTail(lo)
        }
        a = m
        if a.size().width <= width { return a }
    }
    var r = NSRange(location: NSNotFound, length: 0)
    a.enumerateAttribute(midKey, in: NSRange(location: 0, length: a.length)) { v, rr, stop in if v != nil { r = rr; stop.pointee = true } }
    guard r.location != NSNotFound else { return a }
    let name = Array((a.string as NSString).substring(with: r))
    let ext = name.lastIndex(of: ".").map { name.count - $0 } ?? 0
    let stem = max(1, name.count - (ext > 0 && ext < 12 ? ext : 0))
    let attrs = a.attributes(at: r.location, effectiveRange: nil)
    func make(_ cut: Int) -> NSAttributedString {
        let keepHead = max(1, (stem - cut) * 3 / 5)
        let tailStart = min(name.count, keepHead + cut)
        let s = String(name[0..<keepHead]) + "…" + String(name[tailStart...])
        let m = NSMutableAttributedString(attributedString: a)
        m.replaceCharacters(in: r, with: NSAttributedString(string: s, attributes: attrs))
        return m
    }
    var lo = 1, hi = max(1, name.count - 2)
    while lo < hi {
        let mid = (lo + hi) / 2
        if make(mid).size().width <= width { hi = mid } else { lo = mid + 1 }
    }
    return make(lo)
}

/// a name run that may be cut in the middle
func nameRun(_ s: String, _ c: NSColor, _ f: NSFont) -> NSAttributedString {
    NSAttributedString(string: s, attributes: [.foregroundColor: c, .font: f, midKey: true])
}

/// a small neutral chip (コピー, worktree, 差分)
func chipRun(_ s: String) -> NSAttributedString {
    NSAttributedString(string: "\u{2009}\(s)\u{2009}", attributes: [.foregroundColor: Pal.chipText, .font: Fonts.uiSmall, .backgroundColor: Pal.chip])
}

// MARK: - processes (every git call carries GIT_OPTIONAL_LOCKS=0)

var childEnv: [String: String] = {
    var e = ProcessInfo.processInfo.environment
    e["GIT_OPTIONAL_LOCKS"] = "0"
    e["GIT_TERMINAL_PROMPT"] = "0"
    e["GIT_PAGER"] = "cat"
    e.removeValue(forKey: "MallocSpaceEfficient")
    return e
}()

/// the child environment as C strings, built once (every spawn reuses it)
let childEnvp: [UnsafeMutablePointer<CChar>?] = childEnv.map { strdup("\($0.key)=\($0.value)") } + [nil]

/// 04 3.1: gitRead's environment: childEnv without the git variables the viewer inherited (a hook or an agent's
/// shell can leave them, and git would then read another repository), plus GIT_NO_LAZY_FETCH=1 (a partial clone
/// must not fetch missing blobs into the repository being viewed).
let gitReadEnvp: [UnsafeMutablePointer<CChar>?] = {
    let drop: Set<String> = ["GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR", "GIT_PREFIX", "GIT_NAMESPACE",
                             "GIT_OBJECT_DIRECTORY", "GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_EXTERNAL_DIFF",
                             "GIT_CONFIG_PARAMETERS", "GIT_CONFIG_COUNT"]
    var e = childEnv.filter { k, _ in !drop.contains(k) && !k.hasPrefix("GIT_CONFIG_KEY_") && !k.hasPrefix("GIT_CONFIG_VALUE_") }
    e["GIT_NO_LAZY_FETCH"] = "1"
    return e.map { strdup("\($0.key)=\($0.value)") } + [nil]
}()

/// Runs a tool and returns stdout. `maxLines` stops reading (and terminates the child) after that many lines.
///
/// posix_spawn straight, not Foundation's Process: the git status poll (every 10 s while frontmost, top repo and
/// each submodule, two calls each) was most of the frontmost idle CPU (measured: 0.10 % with it, 0.03 % without),
/// and Process builds the environment, file handles and a termination source on every call. The child gets only
/// stdin / stderr on /dev/null and stdout on the pipe (POSIX_SPAWN_CLOEXEC_DEFAULT: no other descriptor leaks into
/// it, so concurrent spawns never hold each other's pipes open), default signal handling and an empty mask.
func runTool(_ exe: String, _ args: [String], cwd: String?, maxLines: Int? = nil, dropEnv: [String] = []) -> Data {
    var fds: [Int32] = [-1, -1]
    guard pipe(&fds) == 0 else { return Data() }
    var fa: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&fa)
    defer { posix_spawn_file_actions_destroy(&fa) }
    posix_spawn_file_actions_addopen(&fa, 0, "/dev/null", O_RDONLY, 0)
    posix_spawn_file_actions_adddup2(&fa, fds[1], 1)
    posix_spawn_file_actions_addopen(&fa, 2, "/dev/null", O_WRONLY, 0)
    if let cwd { posix_spawn_file_actions_addchdir_np(&fa, cwd) }
    var attr: posix_spawnattr_t?
    posix_spawnattr_init(&attr)
    defer { posix_spawnattr_destroy(&attr) }
    var def = sigset_t(), mask = sigset_t()
    sigemptyset(&def); sigemptyset(&mask)
    for s in [SIGPIPE, SIGUSR1, SIGUSR2, SIGTERM, SIGINT] { sigaddset(&def, s) }
    posix_spawnattr_setsigdefault(&attr, &def)
    posix_spawnattr_setsigmask(&attr, &mask)
    posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK))
    let argv: [UnsafeMutablePointer<CChar>?] = ([exe] + args).map { strdup($0) } + [nil]
    defer { for a in argv { free(a) } }
    var pid: pid_t = 0
    // the usual environment, or a copy without the named variables (built only when asked)
    let ownEnv: [UnsafeMutablePointer<CChar>?]? = dropEnv.isEmpty ? nil
        : childEnv.filter { !dropEnv.contains($0.key) }.map { strdup("\($0.key)=\($0.value)") } + [nil]
    defer { ownEnv?.forEach { free($0) } }
    let rc = (ownEnv ?? childEnvp).withUnsafeBufferPointer { envp in
        argv.withUnsafeBufferPointer { av in posix_spawn(&pid, exe, &fa, &attr, av.baseAddress!, envp.baseAddress!) }
    }
    close(fds[1])
    guard rc == 0 else { close(fds[0]); return Data() }
    var out = Data()
    var buf = [UInt8](repeating: 0, count: 64 << 10)
    var lines = 0
    while true {
        let n = buf.withUnsafeMutableBytes { read(fds[0], $0.baseAddress, $0.count) }
        if n < 0 { if errno == EINTR { continue }; break }
        if n == 0 { break }
        out.append(buf, count: n)
        if let maxLines {
            for i in 0..<n where buf[i] == 10 { lines += 1 }
            if lines >= maxLines { kill(pid, SIGTERM); break }
        }
    }
    close(fds[0])
    var st: Int32 = 0
    while waitpid(pid, &st, 0) < 0 && errno == EINTR {}
    return out
}

func git(_ args: [String], in dir: String, maxLines: Int? = nil, dropEnv: [String] = []) -> Data {
    runTool("/usr/bin/git", ["-c", "core.quotepath=false", "-c", "core.fsmonitor=false", "--no-optional-locks"] + args, cwd: dir, maxLines: maxLines, dropEnv: dropEnv)
}

/// dropEnv: variables the child must not see (locate's git: GIT_DIR and the like; 01 1.2)
func gitString(_ args: [String], in dir: String, dropEnv: [String] = []) -> String {
    String(decoding: git(args, in: dir, dropEnv: dropEnv), as: UTF8.self)
}

/// A read-only git run that keeps the exit code (04 §3.1). status: exit code, -1 could not start,
/// -2 stopped at the time limit, -3 stopped at the output limit (out holds maxBytes).
struct GitOut {
    let status: Int32
    let out: Data
    var ok: Bool { status == 0 }
    var text: String { String(decoding: out, as: UTF8.self) }
}

/// Same prefix, environment and spawn settings as git(); stderr is dropped. stdin (at most 8,192 bytes) is written
/// whole right after the start and closed. Never call it on the main thread.
func gitRead(_ args: [String], in dir: String, stdin: Data? = nil, maxBytes: Int = 8 << 20, timeout: Double = 5) -> GitOut {
    if let forced = vForcedGitFailure(args, stdin) { return forced }
    if let stdin, stdin.count > 8192 { return GitOut(status: -1, out: Data()) }
    var outFds: [Int32] = [-1, -1]
    guard pipe(&outFds) == 0 else { return GitOut(status: -1, out: Data()) }
    var inFds: [Int32] = [-1, -1]
    if stdin != nil, pipe(&inFds) != 0 { close(outFds[0]); close(outFds[1]); return GitOut(status: -1, out: Data()) }
    var fa: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&fa)
    defer { posix_spawn_file_actions_destroy(&fa) }
    if stdin != nil { posix_spawn_file_actions_adddup2(&fa, inFds[0], 0) }
    else { posix_spawn_file_actions_addopen(&fa, 0, "/dev/null", O_RDONLY, 0) }
    posix_spawn_file_actions_adddup2(&fa, outFds[1], 1)
    posix_spawn_file_actions_addopen(&fa, 2, "/dev/null", O_WRONLY, 0)
    posix_spawn_file_actions_addchdir_np(&fa, dir)
    var attr: posix_spawnattr_t?
    posix_spawnattr_init(&attr)
    defer { posix_spawnattr_destroy(&attr) }
    var def = sigset_t(), mask = sigset_t()
    sigemptyset(&def); sigemptyset(&mask)
    for s in [SIGPIPE, SIGUSR1, SIGUSR2, SIGTERM, SIGINT] { sigaddset(&def, s) }
    posix_spawnattr_setsigdefault(&attr, &def)
    posix_spawnattr_setsigmask(&attr, &mask)
    posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK))
    let exe = "/usr/bin/git"
    let full = [exe, "-c", "core.quotepath=false", "-c", "core.fsmonitor=false", "--no-optional-locks"] + args
    let argv: [UnsafeMutablePointer<CChar>?] = full.map { strdup($0) } + [nil]
    defer { for a in argv { free(a) } }
    var pid: pid_t = 0
    let rc = gitReadEnvp.withUnsafeBufferPointer { envp in
        argv.withUnsafeBufferPointer { av in posix_spawn(&pid, exe, &fa, &attr, av.baseAddress!, envp.baseAddress!) }
    }
    close(outFds[1])
    if stdin != nil { close(inFds[0]) }
    guard rc == 0 else {
        close(outFds[0]); if stdin != nil { close(inFds[1]) }
        return GitOut(status: -1, out: Data())
    }
    if let stdin {
        _ = fcntl(inFds[1], F_SETNOSIGPIPE, 1)       // a child that already exited: EPIPE here, never SIGPIPE in the viewer
        stdin.withUnsafeBytes { b in
            var off = 0
            while off < b.count {
                let n = write(inFds[1], b.baseAddress! + off, b.count - off)
                if n < 0 { if errno == EINTR { continue }; break }      // EPIPE: the child has finished
                off += n
            }
        }
        close(inFds[1])
    }
    let deadline = Date().addingTimeInterval(timeout)
    var out = Data()
    var buf = [UInt8](repeating: 0, count: 64 << 10)
    var stopped: Int32 = 0
    while true {
        let left = Int(deadline.timeIntervalSinceNow * 1000)
        if left <= 0 { stopped = -2; break }
        var pfd = pollfd(fd: outFds[0], events: Int16(POLLIN), revents: 0)
        let pr = poll(&pfd, 1, Int32(min(left, Int(Int32.max))))
        if pr < 0 { if errno == EINTR { continue }; break }
        if pr == 0 { stopped = -2; break }
        let n = buf.withUnsafeMutableBytes { read(outFds[0], $0.baseAddress, $0.count) }
        if n < 0 { if errno == EINTR { continue }; break }
        if n == 0 { break }
        if out.count + n > maxBytes {
            out.append(buf, count: maxBytes - out.count)
            stopped = -3; break
        }
        out.append(buf, count: n)
    }
    close(outFds[0])
    var st: Int32 = 0
    if stopped != 0 {
        kill(pid, SIGTERM)
        var gone = false
        for _ in 0..<20 {
            if waitpid(pid, &st, WNOHANG) == pid { gone = true; break }
            usleep(10_000)
        }
        if !gone { kill(pid, SIGKILL); while waitpid(pid, &st, 0) < 0 && errno == EINTR {} }
        return GitOut(status: stopped, out: out)
    }
    while waitpid(pid, &st, 0) < 0 && errno == EINTR {}
    let code: Int32 = (st & 0x7f) == 0 ? (st >> 8) & 0xff : 128 + (st & 0x7f)
    return GitOut(status: code, out: out)
}

/// The failure as one line (04 §3.1 step 7): short for the list, long for a page.
/// 03 8.3: what failed, for "git からの読み取りに失敗しました（…）": the git word and how ("ls-tree、時間切れ").
func gitFailWhat(_ g: GitOut, _ args: [String]) -> String {
    var w = ""
    var i = 0
    while i < args.count { if args[i] == "-c" { i += 2; continue }; w = args[i]; break }
    switch g.status {
    case -2: return "\(w)、時間切れ"
    case -3: return "\(w)、出力が大きすぎる"
    case -1: return "\(w)、起動できない"
    default: return "\(w)、終了コード \(g.status)"
    }
}

/// Scenarios only (VMODEL.gitfail): git calls that fail on purpose, by their git word and, when `has` is not empty, a
/// text their arguments or input must contain; status -2 is a time-out. Empty unless a scenario sets it.
struct VGitFailRule { let verb: String; let has: String; let status: Int32 }
nonisolated(unsafe) var vGitFailRules: [VGitFailRule] = []
let vGitFailLock = NSLock()
/// Scenarios only: gitRead's calls are counted while vGitCounting is on (a tick that asks git shows here)
nonisolated(unsafe) var vGitCounting = false
nonisolated(unsafe) var vGitCalls = 0
nonisolated(unsafe) var vGitCallsBy: [String: Int] = [:]     // the same, by the first word and its first option
/// a rule's outcome: "timeout" (-2), "big" (-3: more output than allowed), "nostart" (-1) or an exit code
func vGitFailStatus(_ s: String) -> Int32 {
    switch s { case "timeout": return -2; case "big": return -3; case "nostart": return -1; default: return Int32(s) ?? 1 }
}
/// V_GITFAIL="<git word>|<text>|timeout, big, nostart or <exit code>[;…]" (scenarios only): rules that hold from the start
func vGitFailFromEnv() {
    guard let e = ProcessInfo.processInfo.environment["V_GITFAIL"], !e.isEmpty else { return }
    var rules: [VGitFailRule] = []
    for x in e.split(separator: ";") {
        let f = x.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard f.count == 3 else { continue }
        rules.append(VGitFailRule(verb: f[0], has: f[1], status: vGitFailStatus(f[2])))
    }
    vGitFailLock.lock(); vGitFailRules = rules; vGitFailLock.unlock()
}
func vForcedGitFailure(_ args: [String], _ stdin: Data?) -> GitOut? {
    vGitFailLock.lock(); let rules = vGitFailRules; if vGitCounting { vGitCalls += 1; vGitCallsBy[args.contains("--git-common-dir") ? "rev-parse --git-common-dir" : args.prefix(2).joined(separator: " "), default: 0] += 1 }; vGitFailLock.unlock()
    guard !rules.isEmpty else { return nil }
    var w = ""
    var i = 0
    while i < args.count { if args[i] == "-c" { i += 2; continue }; w = args[i]; break }
    for r in rules where r.verb == w {
        if r.has.isEmpty || args.contains(where: { $0.contains(r.has) })
            || (stdin.map { String(decoding: $0, as: UTF8.self).contains(r.has) } ?? false) {
            return GitOut(status: r.status, out: Data())
        }
    }
    return nil
}

func gitFailText(_ g: GitOut, _ args: [String], long: Bool = false) -> String {
    var w = ""
    var i = 0
    while i < args.count { if args[i] == "-c" { i += 2; continue }; w = args[i]; break }
    switch g.status {
    case -2: return long ? "git が時間内に終わらなかった（\(w)）" : "時間切れ（\(w)）"
    case -3: return long ? "git の出力が大きすぎる（\(w)）" : "出力が大きすぎる（\(w)）"
    case -1: return long ? "git を起動できない（\(w)）" : "起動できない（\(w)）"
    default: return long ? "git が失敗した（\(w)、終了コード \(g.status)）" : "失敗（\(w)、終了コード \(g.status)）"
    }
}

// MARK: - runProc (verify views, 05 section 3.3): exit status and stderr, the child in its own process group

struct ProcResult {
    var status: Int32 = -1         // exit status; -1 = not started or refused; 128 + n = ended by signal n
    var out = Data()
    var err = Data()
    var timedOut = false
    var truncated = false          // out or err passed maxBytes (the rest was read and dropped)
    var ms = 0
    var ok: Bool { status == 0 && !timedOut && !truncated }
    var outText: String { String(decoding: out, as: UTF8.self) }
    var errText: String { String(decoding: err, as: UTF8.self) }
}

/// Starts the child, reads its stdout and stderr apart and in full, returns its exit status. Past timeout the child's
/// process group gets SIGTERM, then SIGKILL 5 s later (0.3 s after the group leader ended, when a pipe is still held
/// open). The environment is childEnv with extra on top; stdin is /dev/null.
/// The git variables a git child must not inherit (04 3.1, 05 3.4): with them git reads another repository.
let gitInheritedDrop: Set<String> = ["GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR", "GIT_PREFIX", "GIT_NAMESPACE",
                                     "GIT_OBJECT_DIRECTORY", "GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_EXTERNAL_DIFF",
                                     "GIT_CONFIG_PARAMETERS", "GIT_CONFIG_COUNT"]

/// dropGit: start from childEnv without gitInheritedDrop and GIT_CONFIG_KEY_n / GIT_CONFIG_VALUE_n (05 3.4)
func runProc(_ exe: String, _ args: [String], cwd: String?, env extra: [String: String] = [:], dropGit: Bool = false,
             timeout: TimeInterval = 20, maxBytes: Int = 8 << 20) -> ProcResult {
    var r = ProcResult()
    let t0 = Date()
    var po: [Int32] = [-1, -1], pe: [Int32] = [-1, -1]
    guard pipe(&po) == 0 else { return r }
    guard pipe(&pe) == 0 else { close(po[0]); close(po[1]); return r }
    var fa: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&fa)
    defer { posix_spawn_file_actions_destroy(&fa) }
    posix_spawn_file_actions_addopen(&fa, 0, "/dev/null", O_RDONLY, 0)
    posix_spawn_file_actions_adddup2(&fa, po[1], 1)
    posix_spawn_file_actions_adddup2(&fa, pe[1], 2)
    if let cwd { posix_spawn_file_actions_addchdir_np(&fa, cwd) }
    var attr: posix_spawnattr_t?
    posix_spawnattr_init(&attr)
    defer { posix_spawnattr_destroy(&attr) }
    var def = sigset_t(), mask = sigset_t()
    sigemptyset(&def); sigemptyset(&mask)
    for s in [SIGPIPE, SIGUSR1, SIGUSR2, SIGTERM, SIGINT] { sigaddset(&def, s) }
    posix_spawnattr_setsigdefault(&attr, &def)
    posix_spawnattr_setsigmask(&attr, &mask)
    posix_spawnattr_setpgroup(&attr, 0)                            // the child leads a new process group
    posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETPGROUP))
    let argv: [UnsafeMutablePointer<CChar>?] = ([exe] + args).map { strdup($0) } + [nil]
    defer { for a in argv { free(a) } }
    var own: [UnsafeMutablePointer<CChar>?] = []
    if !extra.isEmpty || dropGit {
        var e = dropGit ? childEnv.filter { k, _ in !gitInheritedDrop.contains(k) && !k.hasPrefix("GIT_CONFIG_KEY_")
                                                    && !k.hasPrefix("GIT_CONFIG_VALUE_") } : childEnv
        for (k, v) in extra { e[k] = v }
        own = e.map { strdup("\($0.key)=\($0.value)") } + [nil]
    }
    defer { for p in own { free(p) } }
    var pid: pid_t = 0
    let rc = (own.isEmpty ? childEnvp : own).withUnsafeBufferPointer { envp in
        argv.withUnsafeBufferPointer { av in posix_spawn(&pid, exe, &fa, &attr, av.baseAddress!, envp.baseAddress!) }
    }
    close(po[1]); close(pe[1])
    guard rc == 0 else { close(po[0]); close(pe[0]); r.err = Data("spawn failed (\(rc))".utf8); return r }
    let fds = [po[0], pe[0]]
    for fd in fds { _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK) }
    var open = [true, true]
    var buf = [UInt8](repeating: 0, count: 64 << 10)
    var st: Int32 = 0
    var reapedAt: Date?, termAt: Date?
    var killed = false
    while open[0] || open[1] || reapedAt == nil {             // while a pipe is open or the child is not reaped
        var p = [pollfd(fd: open[0] ? fds[0] : -1, events: Int16(POLLIN), revents: 0),
                 pollfd(fd: open[1] ? fds[1] : -1, events: Int16(POLLIN), revents: 0)]
        let n = poll(&p, 2, 200)
        if n < 0 && errno != EINTR {                          // cannot watch it any more: stop the group, then reap
            if !killed && reapedAt == nil { kill(-pid, SIGKILL); killed = true }   // a reaped leader's group is never signalled
            break
        }
        if n > 0 {
            for i in 0..<2 where open[i] && p[i].revents != 0 {
                while true {
                    let k = buf.withUnsafeMutableBytes { read(fds[i], $0.baseAddress, $0.count) }
                    if k > 0 {
                        let room = maxBytes - (i == 0 ? r.out.count : r.err.count)
                        if k > room { r.truncated = true }
                        if room > 0 { if i == 0 { r.out.append(buf, count: min(k, room)) } else { r.err.append(buf, count: min(k, room)) } }
                        continue
                    }
                    if k < 0 && errno == EINTR { continue }
                    if k == 0 || errno != EAGAIN { open[i] = false }
                    break
                }
            }
        }
        let now = Date()
        // After a time-out the leader stays unreaped (a zombie keeps its pid, and so the group's id, from being used
        // again) until the group got SIGKILL: a grandchild that ignores SIGTERM and holds no pipe is stopped too.
        if reapedAt == nil, !r.timedOut || killed, waitpid(pid, &st, WNOHANG) == pid { reapedAt = now }
        if let t = reapedAt {
            if !(open[0] || open[1]) { break }
            if now.timeIntervalSince(t) > 0.3 { break }               // the child ended; a grandchild holding a pipe is not waited for
            continue
        }
        if termAt == nil, now.timeIntervalSince(t0) >= timeout { r.timedOut = true; kill(-pid, SIGTERM); termAt = now }
        else if let t = termAt, !killed, now.timeIntervalSince(t) >= 5 { kill(-pid, SIGKILL); killed = true }
    }
    close(fds[0]); close(fds[1])
    if reapedAt == nil { while waitpid(pid, &st, 0) < 0 && errno == EINTR {} }
    let sig = st & 0x7f
    r.status = sig == 0 ? (st >> 8) & 0xff : 128 + sig
    r.ms = Int(Date().timeIntervalSince(t0) * 1000)
    return r
}

// MARK: - read-only file access (UX-SPEC §5)

let secretExact: Set<String> = ["GoogleService-Info.plist", "google-services.json", "local.properties", ".npmrc", ".netrc"]
let secretExts = [".pem", ".p8", ".p12", ".jks", ".keystore"]

func isSecretPath(_ rel: String) -> Bool {
    let name = (rel as NSString).lastPathComponent
    if name.hasPrefix(".env") { return true }
    if secretExact.contains(name) { return true }
    let low = name.lowercased()
    if secretExts.contains(where: { low.hasSuffix($0) }) { return true }
    if low.contains("credentials") || low.hasPrefix("service-account") { return true }
    let comps = rel.split(separator: "/")
    if comps.contains(".ssh") || comps.contains(".aws") { return true }
    if rel.contains(".config/gh/") { return true }
    return false
}

enum ReadResult {
    case text(Data, truncated: Bool)
    case hidden(String, ReadWhy)
    case binary
    case missing(String, ReadWhy)
}
/// which of safeRead's refusals it is (its words are for the page; I13b: the follow chooses its own words by this)
enum ReadWhy { case secretName, outsideRoot, noRoot, noFile, notRegular, cannotOpen }

func realpathStr(_ p: String) -> String? {
    guard let r = realpath(p, nil) else { return nil }
    defer { free(r) }
    return String(cString: r)
}

func safeRead(root: String, rel: String, limit: Int = 8 << 20, allowBinary: Bool = false) -> ReadResult {
    if isSecretPath(rel) { return .hidden("読みません（秘密らしい名前）", .secretName) }
    guard let rootReal = realpathStr(root) else { return .missing("ルートがありません", .noRoot) }
    guard let real = realpathStr(root + "/" + rel) else { return .missing("ファイルがありません", .noFile) }
    if !(real.hasPrefix(rootReal + "/")) { return .hidden("読みません（ルートの外を指しています）", .outsideRoot) }
    if isSecretPath(String(real.dropFirst(rootReal.count + 1))) { return .hidden("読みません（秘密らしい名前）", .secretName) }
    var st = stat()
    guard stat(real, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { return .missing("通常のファイルではありません", .notRegular) }
    guard let fh = FileHandle(forReadingAtPath: real) else { return .missing("開けません", .cannotOpen) }
    defer { try? fh.close() }
    let size = Int(st.st_size)
    let d = (try? fh.read(upToCount: min(size, limit))) ?? Data()
    let head = d.prefix(8192)
    if !allowBinary && head.contains(0) { return .binary }
    return .text(d, truncated: size > limit)
}

/// First few KB only (for the @generated banner check).
func readHead(_ abs: String, _ n: Int = 1024) -> Data? {
    guard let fh = FileHandle(forReadingAtPath: abs) else { return nil }
    defer { try? fh.close() }
    return try? fh.read(upToCount: n)
}

func pascal(_ screen: String) -> String {
    let base = (screen as NSString).lastPathComponent
    return base.split(whereSeparator: { $0 == "_" || $0 == "-" }).map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
}

func shortId(_ s: String) -> String { String(s.prefix(4)) }

// MARK: - plates: solid fills as layer colours (no backing store, unlike draw(_:))

class Plate: NSView {
    var color: NSColor = Pal.bg { didSet { needsDisplay = true } }
    var lineTop: NSColor?
    var lineBottom: NSColor?
    var lineLeft: NSColor?
    private var lines: [String: CALayer] = [:]
    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    convenience init() { self.init(frame: .zero) }
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; layerContentsRedrawPolicy = .onSetNeedsDisplay }
    required init?(coder: NSCoder) { fatalError() }
    override func updateLayer() {
        layer?.backgroundColor = color.cgColor
        for (k, c) in [("t", lineTop), ("b", lineBottom), ("l", lineLeft)] {
            guard let c else { continue }
            let l = lines[k] ?? { let x = CALayer(); layer?.addSublayer(x); lines[k] = x; return x }()
            l.backgroundColor = c.cgColor
        }
        positionLines()
    }
    override func layout() { super.layout(); positionLines() }
    private func positionLines() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let b = bounds
        lines["t"]?.frame = CGRect(x: 0, y: 0, width: b.width, height: 0.5)
        lines["b"]?.frame = CGRect(x: 0, y: b.height - 0.5, width: b.width, height: 0.5)
        lines["l"]?.frame = CGRect(x: 0, y: 0, width: 0.5, height: b.height)
        CATransaction.commit()
    }
    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }
}

/// Always overlay scrollers: a legacy scroller (system setting) would take 15–17 pt from every list and from the
/// code pane, cut the selection short of the divider and narrow wrapped text after it was wrapped.
final class OverlayScroll: NSScrollView {
    override var scrollerStyle: NSScroller.Style { get { .overlay } set {} }
}
