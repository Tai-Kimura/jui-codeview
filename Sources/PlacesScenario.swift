import AppKit

// VPLACES (docs/verify/09 V2-40, I4): what each project remembers, and switching projects and apps with the fps keys,
// on three projects given as roots: the repository (two apps), a worktree of it (one app) and the second app's folder.
// V_PLACES_PHASE picks the launch: a (from no places.json), b (the same state folder again, one file gone; I4b: a
// load overtaken, a link at the temp file's name, an untracked file's page, a switch cancelled, the list's pick), read
// (a places.json written by the test: only the read is shown, then one switch there and back), locked (as read, with a
// file opened first: a places.json not ours is not written over though there is a page to keep). The settle clock is
// replaced: the scenario moves it by hand (VSettle.advance), so "0.3 s after the last press" is exact.

extension Scenario {
    func vPlaces(_ done: @escaping () -> Void) {
        let phase = ProcessInfo.processInfo.environment["V_PLACES_PHASE"] ?? "a"
        let fileA = cfg.str("PLACES.fileA"), fileB = cfg.str("PLACES.fileB"), fileC = cfg.str("PLACES.fileC")
        let note = cfg.str("PLACES.note"), untracked = cfg.str("PLACES.untracked")
        c.switchSettle.fakeNow = 0
        say("PLACES read=\(c.places.readAs) keymap=\(keymap.preset) projects=\(c.projects.map { $0.name }.joined(separator: ","))")
        func cmdShift(_ ch: String) { key(ch, mods: [.command, .shift]) }
        func tick(_ s: Double) { c.switchSettle.advance(s) }
        /// one line of what shows: the project, the heading, the page (a tab's path and line, or a message page's
        /// title), the tabs, the current app, the beeps and the projects entered
        func st(_ tag: String) {
            let d = c.code.current
            let tab = d.map { x in c.code.docs.contains { $0 === x } } ?? false
            let page = d.map { tab ? "\($0.rel):\(c.caretFileLine())" : $0.title } ?? "-"
            let sel = c.nav.selected
            say("PLACES \(tag): project=\(c.current?.name ?? "-") head='\(c.header.projectButton.attributedTitle.string)' page=\(page) tab=\(tab ? 1 : 0) tabs=\(c.code.docs.count) app=\(c.appNow()?.name ?? "-") beeps=\(c.placesBeeps) enters=\(c.placesEnters) mode=\(c.mode) navApp=\(sel?.k == .app ? sel?.app?.name ?? "-" : "-")")
        }
        /// later-c C2: the crumb row under the tabs as drawn ("" for none: a message page)
        func crumb(_ tag: String) {
            let b = c.code.crumb
            say("PLACES \(tag): crumb='\(b.lead.isEmpty && b.segs == ["—"] ? "" : (b.lead + b.segs).joined(separator: " › "))'")
        }
        /// after a project switch came due: once the project is entered (n projects entered in all)
        func entered(_ n: Int, _ then: @escaping () -> Void) { vWait({ self.c.placesEnters >= n }, then, limit: 30) }

        switch phase {
        case "a":
            st("a0")
            c.openFile(fileA, fileLine: 40); st("a1")
            c.openFile(fileC, fileLine: 5)
            key("["); st("a2-back")
            // later-c C2: the repository's page has its crumb before the switch (it must not stay on the welcome page)
            vWait({ !self.c.code.crumb.lead.isEmpty || self.c.code.crumb.segs != ["—"] }, { crumb("a2-crumb")
            cmdShift("d"); st("a3-pending")
            tick(0.3)
            entered(2) {
                st("a4-wt"); crumb("a4-crumb")
                self.key("["); st("a5-wt-back")
                self.c.openFile(fileB, fileLine: 12); st("a6-wt-file")
                cmdShift("s"); st("a7-one-app")
                cmdShift("a"); tick(0.3)
                entered(3) {
                    st("a8-repo")
                    // the page's crumb comes with the caret's settle (a timer), not with the switch
                    self.vWait({ !self.c.code.crumb.lead.isEmpty || self.c.code.crumb.segs != ["—"] }, { crumb("a8-crumb")
                    self.key("]"); st("a9-fwd")
                    self.key("["); st("a9-back")
                    // pressed in a row: the heading follows each press, the page loads 0.3 s after the last only
                    cmdShift("d"); st("a10-row1")
                    tick(0.1); cmdShift("d"); st("a10-row2")
                    tick(0.29); st("a10-wait")
                    tick(0.01)
                    entered(4) {
                        st("a11-second")
                        cmdShift("s"); st("a12-app-pending")
                        tick(0.3); st("a13-app-root")
                        cmdShift("w"); tick(0.3); st("a14-app-second")
                        self.c.openFile(note, fileLine: 3); st("a15-note")
                        cmdShift("s"); st("a16-row1"); tick(0.1)
                        cmdShift("s"); st("a16-row2"); tick(0.1)
                        cmdShift("s"); st("a16-row3"); tick(0.29); st("a16-wait")
                        tick(0.01); st("a17-app-root")
                        self.c.setMode(.screens)
                        cmdShift("w"); tick(0.3); st("a18-screens")
                        cmdShift("d"); tick(0.3)
                        entered(5) { st("a19-repo")
                            // later-c C2 (review): the last tab closed shows the 「タブがない」 page, with no crumb
                            self.vWait({ !self.c.code.crumb.lead.isEmpty || self.c.code.crumb.segs != ["—"] }, {
                                for d in self.c.code.docs { self.c.code.close(d) }
                                crumb("a20-notabs"); done()
                            }, limit: 5)
                        }
                    }
                    }, limit: 5)
                }
            }
            }, limit: 5)
        case "b":
            // I4b: a link left at this process's temp file's name, to a file in the test's state folder: the first
            // write removes it and does not write through it
            let tmp = c.places.path + ".tmp.\(getpid())", decoy = c.places.dir + "/decoy.txt"
            FileManager.default.createFile(atPath: decoy, contents: Data("decoy\n".utf8), attributes: [.posixPermissions: 0o600])
            unlink(tmp); symlink(decoy, tmp)
            func link(_ tag: String) {
                let kept = FileManager.default.contents(atPath: decoy) == Data("decoy\n".utf8)
                let type = (try? FileManager.default.attributesOfItem(atPath: c.places.path))?[.type] as? FileAttributeType
                say("PLACES \(tag): decoy=\(kept ? "kept" : "written") places=\(type == .typeRegular ? "file" : type == .typeSymbolicLink ? "link" : "none") tmp=\(FileManager.default.fileExists(atPath: tmp) ? "left" : "gone")")
            }
            st("b0")
            // two presses in a row: the worktree is passed over (never loaded), the second app's project loads
            cmdShift("d"); cmdShift("d"); tick(0.3)
            entered(2) {
                st("b1-second")
                // the worktree's load overtaken by the second app's project (loaded: entered at once); the worktree's
                // load coming back later enters nothing
                let loads = self.c.projectLoads
                cmdShift("a"); tick(0.3)
                cmdShift("d"); tick(0.3)
                self.vWait({ self.c.projectLoads > loads }, {
                    st("b2-overtaken")
                    cmdShift("a"); tick(0.3)
                    entered(4) {
                        st("b3-gone")
                        cmdShift("a"); tick(0.3)
                        entered(5) {
                            st("b4-repo")
                            link("b4-link")
                            // an untracked file's row: a message page, not kept as the project's page
                            let it = NavItem(.untracked, NSAttributedString(string: untracked)); it.rel = untracked
                            self.c.navSelected(it, activate: true); st("b5-untracked")
                            cmdShift("d"); tick(0.3)
                            entered(6) {
                                st("b6-wt")
                                cmdShift("a"); tick(0.3)
                                entered(7) {
                                    st("b7-repo")
                                    // another page opened before the switch is due: the switch is dropped
                                    cmdShift("d"); st("b8-pending")
                                    self.c.openFile(fileC, fileLine: 5); st("b8-opened")
                                    tick(0.3); st("b8-due")
                                    // the current project picked again in the list: the page stays as it is
                                    self.c.code.goTo(fileLine: 9); st("b9-moved")
                                    self.c.openSwitcher()
                                    self.key("\r", code: 36); st("b9-again")
                                    done()
                                }
                            }
                        }
                    }
                }, limit: 30)
            }
        default:
            if phase == "locked" { c.openFile(fileA, fileLine: 3) }
            st("r0")
            cmdShift("d"); tick(0.3)
            entered(2) {
                st("r1")
                cmdShift("a"); tick(0.3)
                entered(3) {
                    st("r2")
                    if phase == "locked" { self.vPlacesStep(st, cmdShift, tick, entered, done) } else { done() }
                }
            }
        }
    }

    /// 03 15.3 (I2i), locked's end: ⇧S pressed 0.2 s after ⇧⌘D, the switch 0.1 s later, as the designer's order. The
    /// run ends with the project it stepped in: held, the stop (0.15 s after the press) and the release come in the
    /// project switched to (s1); tapped, the stop does (s2). Neither opens anything there nor adds to its back (back+=
    /// from before the switch; run: a run left; pending: its stop). The stop's clock is moved by hand (StepClock's manual
    /// mode) with the switch's, and the key input is on the scenario's clock (KeyFake: no real key is read)
    private func vPlacesStep(_ st: @escaping (String) -> Void, _ cmdShift: @escaping (String) -> Void, _ tick: @escaping (Double) -> Void,
                             _ entered: @escaping (Int, @escaping () -> Void) -> Void, _ done: @escaping () -> Void) {
        let clock = c.stepClock, session = c.inputClock
        var now = 0.0
        clock.manual = true
        c.inputClock = { now }
        func S(up: Bool, at t: Double) {
            now = t
            if let e = KeyFake.key("S", code: 1, .shift, up: up, window: c.window.windowNumber) { c.window.sendEvent(e) }
        }
        func s(up: Bool, at t: Double) {
            now = t
            if let e = KeyFake.key("s", code: 1, up: up, window: c.window.windowNumber) { c.window.sendEvent(e) }
        }
        /// both clocks on from t0 to t1, a hundredth at a time (the key input's turns at their deadlines)
        func both(from t0: Double, to t1: Double) {
            now = t0
            while now < t1 - 1e-9 {
                let n = min(t1, now + 0.01)
                while let d = c.input.deadline, d <= n + 1e-9 { clock.advance(max(0, d - now)); now = max(now, d); c.inputTick() }
                clock.advance(n - now); now = n
            }
        }
        func backOf(_ i: Int) -> Int { c.backBy[c.projects[i].id]?.count ?? 0 }
        func run(_ tag: String) { say("PLACES \(tag) run=\(c.fileRun == nil ? 0 : 1) pending=\(clock.pending ? 1 : 0)") }
        func step(_ tag: String, _ from: Int) {
            let n = c.backBy[c.current?.id ?? ""]?.count ?? 0
            say("PLACES \(tag) step: back+=\(n - from) run=\(c.fileRun == nil ? 0 : 1) pending=\(clock.pending ? 1 : 0)")
        }
        let wtBack = backOf(1)
        cmdShift("d"); tick(0.2)
        S(up: false, at: 0); run("s1-press")                 // held, in the repository's list: a run, its stop waiting
        tick(0.1); clock.advance(0.1)                        // the switch
        entered(4) { [self] in
            clock.advance(0.05)                              // the stop, 0.15 s after the press
            S(up: true, at: 0.18)                            // let go before its repeat
            st("s1"); step("s1", wtBack)
            let repoBack = backOf(0)
            cmdShift("a"); tick(0.2)
            S(up: false, at: 1); S(up: true, at: 1.03)       // tapped, in the worktree's list
            run("s2-press")
            tick(0.1); clock.advance(0.1)
            entered(5) {
                clock.advance(0.05)
                st("s2"); step("s2", repoBack)
                // s3 (I2j): to the worktree, then ⇧S held there across the switch back, and on 1 s after it (fps's
                // repeat would go on): the switch forgets the press; its repeat and its release do nothing, with no
                // sound (keys: since the press, the opens, the step's beeps and the refusals)
                cmdShift("d"); tick(0.3)
                entered(6) {
                    let back3 = backOf(0), keys = (opens: vStepOpens, beeps: vStepBeeps, refused: vForeignRefused)
                    cmdShift("a"); tick(0.2)
                    S(up: false, at: 2); run("s3-press")
                    tick(0.1); clock.advance(0.1)
                    entered(7) {
                        both(from: 2.1, to: 3.1)
                        S(up: true, at: 3.1)
                        st("s3"); step("s3", back3)
                        say("PLACES s3 keys: opens+=\(vStepOpens - keys.opens) beeps+=\(vStepBeeps - keys.beeps) refused+=\(vForeignRefused - keys.refused)")
                        // s4 (I11b): file.next and board.freeLook on the button 6 (a pair on the board; in memory). The
                        // repository's board in front, ⇧⌘D, the button pressed 0.2 s after it (the pair waits), the
                        // switch 0.1 s later forgets the press whole (begun before the switch, it does nothing after
                        // it: I2j's rule), let go in the worktree before 0.25 s: no tap there, no run, nothing opens
                        let saved = keymap
                        func use(_ m: KeyMap) { keymap = m; self.c.input = KeyInput(m); self.c.armInput() }
                        func B6(up: Bool, at t: Double) {
                            now = t
                            if let e = KeyFake.button(6, up: up) { self.c.window.sendEvent(e) }
                        }
                        self.vOpenBoard(self.cfg.str("VERIFY.spec")) {
                            self.c.setFocus(.code)
                            use(KeyMap.apply(["file.next": ["mouse6"], "board.freeLook": ["mouse6"]], .fps))
                            let back4 = backOf(1), keys4 = (opens: vStepOpens, beeps: vStepBeeps)
                            say("PLACES s4 page=\(self.vNow?.2.isBoard == true ? "board" : "other")")
                            cmdShift("d"); tick(0.2)
                            B6(up: false, at: 4)
                            say("PLACES s4-press pairs=\(self.c.input.held.filter { $0.tap == .fileNext }.count) run=\(self.c.fileRun == nil ? 0 : 1)")
                            tick(0.1); clock.advance(0.1)                // the switch
                            entered(8) {
                                // forgotten, the press is still the key input's (its drags go to a board: dragsToBoard)
                                func probe(_ tag: String) {
                                    say("PLACES \(tag) pairs=\(self.c.input.held.filter { $0.tap == .fileNext }.count) button=\(self.c.input.holdsButton ? 1 : 0)")
                                }
                                probe("s4-switched")
                                B6(up: true, at: 4.15)                   // let go before 0.25 s (no LONG)
                                probe("s4-release"); run("s4-release")
                                clock.advance(0.3)
                                st("s4"); step("s4", back4)
                                say("PLACES s4 keys: opens+=\(vStepOpens - keys4.opens) beeps+=\(vStepBeeps - keys4.beeps)")
                                use(saved)
                                // s5 and s6 start as s3 ended: s4 leaves the worktree in front, the screens list and the
                                // board as the repository's page; back to the repository (its board opens again), its file
                                // at line 3 (its tab) and the tree list. Their times go on after s4's (4.15 s)
                                cmdShift("a"); tick(0.3)
                                entered(9) {
                                    self.c.openFile(self.cfg.str("PLACES.fileA"), fileLine: 3)
                                    self.c.setMode(.tree)
                                    // s5 (I3b): the same with s (cursor.down) held in the worktree's list, the focus there: a run of the
                                    // list; the switch forgets the press as it does ⇧S's (whatever has the focus), so its repeat
                                    // and its release do nothing in the repository (moved: its list's row; the page's caret is in st)
                                    cmdShift("d"); tick(0.3)
                                    entered(10) {
                                        let back5 = backOf(0), opens5 = vStepOpens
                                        self.c.setFocus(.nav)
                                        cmdShift("a"); tick(0.2)
                                        s(up: false, at: 5); run("s5-press")
                                        tick(0.1); clock.advance(0.1)
                                        entered(11) {
                                            let row = self.c.nav.selected?.rel
                                            both(from: 5.1, to: 6.1)
                                            s(up: true, at: 6.1)
                                            st("s5"); step("s5", back5)
                                            say("PLACES s5 keys: opens+=\(vStepOpens - opens5) moved=\(self.c.nav.selected?.rel == row ? 0 : 1)")
                                            // s6 (I3c): the same with the focus in the code page (s moves the caret there, no run):
                                            // the switch forgets the press of ↑↓ wherever the focus is, so its repeat and its release
                                            // do nothing in the repository: the page's caret stays (st's page), the list does not move
                                            cmdShift("d"); tick(0.3)
                                            entered(12) {
                                                let back6 = backOf(0), opens6 = vStepOpens
                                                self.c.setFocus(.code)
                                                cmdShift("a"); tick(0.2)
                                                s(up: false, at: 7); run("s6-press")
                                                tick(0.1); clock.advance(0.1)
                                                entered(13) {
                                                    let row = self.c.nav.selected?.rel
                                                    both(from: 7.1, to: 8.1)
                                                    s(up: true, at: 8.1)
                                                    st("s6"); step("s6", back6)
                                                    say("PLACES s6 keys: opens+=\(vStepOpens - opens6) moved=\(self.c.nav.selected?.rel == row ? 0 : 1)")
                                                    clock.manual = false
                                                    self.c.inputClock = session
                                                    done()
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
