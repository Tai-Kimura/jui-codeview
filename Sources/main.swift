import AppKit

// The space-efficient malloc setting (libmalloc environment variable) cuts this viewer's footprint
// by roughly half (measured: S1 62 -> 35 MB, S5 90 -> 44 MB). Launch Services sets it from Info.plist
// (LSEnvironment); a launch straight from a shell gets it by re-executing once (same PID).
if getenv("MallocSpaceEfficient") == nil {
    setenv("MallocSpaceEfficient", "1", 1)
    let exe = Bundle.main.executablePath ?? CommandLine.arguments[0]
    var argv: [UnsafeMutablePointer<CChar>?] = CommandLine.arguments.map { strdup($0) } + [nil]
    execv(exe, &argv)
}

if let t = ProcessInfo.processInfo.environment["LEXTEST"] {
    let (sp, _) = Lexer.spans(t, lang: .swift, special: false, kind: LK.code)
    for (r, c) in sp { print(r, (t as NSString).substring(with: r), c == Pal.comment ? "COMMENT" : (c == Pal.keyword ? "KW" : "other")) }
    exit(0)
}
// verification records: the shared samples (VERIFYTEST) and the store location (VERIFYLOCATE); no window
if let d = ProcessInfo.processInfo.environment["VERIFYTEST"] { exit(VStore.selfTest(dir: d)) }
if let d = ProcessInfo.processInfo.environment["VERIFYLOCATE"] { exit(VStore.locateCheck(dir: d)) }
// the session's name from a transcript's head (HEADTITLETEST, later-c C1); no window
if let d = ProcessInfo.processInfo.environment["HEADTITLETEST"] { exit(headTitleSelfTest(dir: d)) }
// the placement of the board (VERIFYLAYOUT, VERIFYLAYOUT_REPEAT) and its rounding (VERIFYROUND); no window
if let code = boardLayoutHook(ProcessInfo.processInfo.environment) { exit(code) }
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
if delegate.opts.scenario != nil {
    app.setActivationPolicy(.accessory)   // scenario runs: no Dock icon, never steals focus, window stays off screen
} else {
    app.setActivationPolicy(.regular)
    buildMenu()
}
app.run()
