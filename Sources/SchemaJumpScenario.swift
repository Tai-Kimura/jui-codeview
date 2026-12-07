import AppKit

// MARK: - 09 V6-41 (later-d D2): the jump to a schema on an OpenAPI page (VSCHEMA). The fixture's docs/api/openapi.json
// opens; its POST /members names CreateUserRequest. Three ways lead to the schema: ⌘-click on the name in the page's
// table, ⌘-click on it in the pane (the operation selected), and b on the operation. After each, the selected item (its
// kind, title and line), whether it is drawn, and the Schemas section's fold; [ goes back before the next. The clicks
// are made here and handed to the views (mouseDown); nothing is posted to the system and the real pointer never moves.
// Then b on the register spec's POST /members box: the operation's row, and the selection still there 2 seconds later.
// One still after the page's ⌘-click (VSCHEMA-page). The runner calls it twice: on the file as the fixture writes it
// (the schemas start on the Schemas line) and on the same JSON with one key per line.

extension Scenario {
    func vSchemaJump(_ done: @escaping () -> Void) {
        let rel = "docs/api/openapi.json", name = "CreateUserRequest"
        vResize(1200, 760)
        specOpen(rel, line: nil)
        /// the selected item, whether it is drawn, the Schemas section folded or open
        func line(_ step: String) {
            guard let v = c.code.current?.visual else { say("VSCHEMA \(step) no page"); return }
            let sel = v.sel.map { v.items[$0] }
            let schemas = v.items.firstIndex { $0.kind == "section" && $0.title == "Schemas" }
            let fold = schemas.map { v.items[$0].toggles >= 0 ? (v.folded.contains(v.items[$0].toggles) ? "folded" : "open") : "-" } ?? "-"
            say("VSCHEMA \(step) sel=\(sel.map { "\($0.kind):\($0.title)" } ?? "-") line=\(sel?.line ?? 0) shown=\(sel.map { $0.rect != .zero ? 1 : 0 } ?? 0) schemas=\(fold)")
        }
        guard let v = c.code.current?.visual, let op = v.items.firstIndex(where: { $0.title == "POST /members" }) else {
            say("VSCHEMA no POST /members"); done(); return
        }
        say("VSCHEMA start rel=\(c.code.current?.rel ?? "-") schemaLine=\(v.items.first { $0.kind == "schema" && $0.title == name }?.line ?? 0)")
        line("0-open")
        // 1. ⌘-click on the name in the page's table
        let page = cmdClickLink(name, inPane: false)
        line("1-page clicked=\(page ? 1 : 0)")
        shot("VSCHEMA-page") { [self] in
            c.goBack(); line("1-back")
            // 2. the operation selected; ⌘-click on the name in the pane
            c.code.spec.select(op, frac: nil)
            let pane = cmdClickLink(name, inPane: true)
            line("2-pane clicked=\(pane ? 1 : 0)")
            c.goBack(); line("2-back")
            // 3. b on the operation
            c.code.spec.select(op, frac: nil)
            c.specJump(op)
            line("3-b")
            // 4. the register spec's POST /members box (Flow): b lands on the operation's row, not the tag's row of the
            // same JSON line, and the selection stays there 2 seconds with nothing pressed
            specLastSel.removeAll()         // as at a fresh start (B12c): no remembered item on the OpenAPI page's line
            specOpen("docs/screens/json/register.spec.json", line: nil)
            guard let sv = c.code.current?.visual, let box = sv.items.firstIndex(where: {
                if case .api(let m, let p)? = $0.target { return m == "POST" && p == "/members" } else { return false } }) else {
                say("VSCHEMA 4 no POST /members box"); done(); return
            }
            c.code.spec.select(box, frac: nil)
            c.specJump(box)
            line("4-b")
            after(2.0) { [self] in line("4-after-2s"); done() }
        }
    }
}
