import AppKit

// VSLOTS (docs/verify/09 V2-41, I5): the parts of the sessions' numbers that need no viz: the ⌥ numbers' texts,
// slots.json written, read again, read with items not ours, and not written over when it cannot be read, and the
// clock of the second press (0.4 s). The sessions are put in the chat's snapshot and in viz's last read list in memory
// (viz is not read: --no-viz; viz.ok stays false),
// the input's clock (I2's inputClock) is the scenario's. V_SLOTS_PHASE picks the launch: a (from no slots.json), b (the same state
// folder again), read (a slots.json with items not ours: only the read shown), locked (a slots.json not ours: read as the line says, an assignment not written).

extension Scenario {
    func vSlots(_ done: @escaping () -> Void) {
        let phase = ProcessInfo.processInfo.environment["V_SLOTS_PHASE"] ?? "a"
        var t: TimeInterval = 0
        c.inputClock = { t }
        let pid = c.current?.id ?? ""
        let v = Viz()
        v.projects = [VizProject(id: "factory0001", name: "factory/", displayRoot: "/nonexistent-f", root: "/nonexistent-f", jsonui: true,
                                 order: 1, factory: true)]
        func s(_ id: String, _ p: String, _ title: String) -> VizSession { VizSession(id: id, projectId: p, status: "idle", title: title, label: title) }
        let s1 = "11111111-1111-4111-8111-111111111111", s2 = "22222222-2222-4222-8222-222222222222"
        let sf = "99999999-9999-4999-8999-999999999999"
        v.sessions = [s(s1, pid, "会員登録の修正"), s(s2, pid, "別の作業"), s(sf, "factory0001", "工場")]
        c.chat.snapshot = v
        // I5d (1): also viz's last read list (viz.ok stays false): the assignment takes the project and the name there
        c.viz.projects = v.projects; c.viz.sessions = v.sessions
        let digits: [Int: UInt16] = [1: 18, 2: 19, 3: 20, 4: 21, 5: 23, 6: 22, 7: 26, 8: 28, 9: 25, 10: 29]
        func opt(_ n: Int, _ to: String?) { c.chat.target = to; key(MainController.slotDigit(n), code: digits[n]!, mods: [.option]) }
        func press(_ n: Int) { key(MainController.slotDigit(n), code: digits[n]!) }
        func st(_ tag: String) {
            let all = c.slots.slots.keys.sorted().map { "\($0):\(c.slots.slots[$0]!.session.prefix(8))" }.joined(separator: ",")
            say("SLOTS \(tag): read=\(c.slots.readAs) locked=\(c.slots.locked ? 1 : 0) slots=\(all.isEmpty ? "-" : all) now=\(c.slotNow.map(String.init) ?? "-") prev=\(c.slotPrev.map(String.init) ?? "-") beeps=\(c.slotBeeps) status='\(c.vSlotNote?.0 ?? "")'")
        }
        say("SLOTS keymap=\(keymap.preset)")
        st("start")
        switch phase {
        case "a":
            opt(1, nil); st("no-target")
            opt(1, s1); st("first")
            opt(1, s2); st("replaced")
            opt(3, s1); st("fresh")
            opt(10, s1); st("moved")
            opt(10, s1); st("same")
            opt(2, sf); st("factory")
            press(5); st("empty")
            // the second press: within 0.4 s (0.4 itself counts) into the input, later chosen again
            press(1); st("t0")
            t = 0.2; press(1); st("t0.2"); c.setFocus(.code)
            t = 0.7; press(1); st("t0.7")
            t = 1.1; press(1); st("t1.1"); c.setFocus(.code)
            t = 1.6; press(1); st("t1.6")
            t = 2.0; press(10); st("t2.0-other")
            t = 2.1; press(1); st("t2.1-back")
            // held down: the OS's repeat of a number does nothing (none of the numbers repeats; I2's input drops it)
            t = 2.2; key("1", code: digits[1]!, repeated: true); key("1", code: digits[1]!, repeated: true); st("t2.2-held")
            // I5c (1): 1, the empty 5, 1 again within 0.4 s: the empty number is another number between, so 1 chooses again
            t = 3.0; press(1); t = 3.1; press(5); t = 3.2; press(1); st("t3.2-after-empty")
        case "b":
            press(10); st("b-press")
        case "read":
            break
        default:
            opt(4, s1); st("locked-assign")
        }
        done()
    }
}
