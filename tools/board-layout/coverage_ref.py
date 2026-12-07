#!/usr/bin/env python3
"""Which branches of the reference (layout_ref.py) the fixtures reach.

    python3 tools/board-layout/coverage_ref.py [--list] [--widths W[,W...]] [--only NAME[,NAME...]]

Places every fixture, closed and open, at every width through the placement input (layout_ref.layout_input) and
looks at every branch side of the reference: one of the two ways out of a condition (if, while, for, each operand
of and / or, a filter of a comprehension).  A side no fixture took is put into one class:
  switch    the operand itself names a switch or an option (SWITCH below), or the side lies in a function that
            is not part of the rule (NOT_RULE).  A condition that merely stands on the same line as a switch is
            NOT a switch.  (Functions that only read arguments or build and check an input are not looked at:
            OUTSIDE.)
  compiler  the guard Python 3.14 puts around an inlined any() / all()
  pre       only an input outside the preconditions takes it          } written down in coverage_known.txt,
  guard     no input takes it (by reading the code, not proved)       } one line per side
  open      a valid input could take it; no fixture does              }
  off       the operand stands, in the same condition or block, behind a switch or an option that the decided
            rule leaves off (or behind DEBUG): it is never evaluated
  NEW       not written down: the exit code is 1 until a fixture reaches it or a line says what it is
A side is named by: the function, the text of its source line, which line of that text in the function it is
(0 = the first), the column of the operand in the line, which jump at that place it is (0 = the first; a chained
comparison and a filter of a comprehension have several), the operand and the way out.  Two conditions with the
same words in one function are therefore two sides, and a line of coverage_known.txt covers exactly one.
--list prints every side that was not reached with its class.
The 'open' and NEW sides are the answer to "which part of the rule could a port get wrong without a test noticing".
The switches of layout_ref.py must not be in the environment (CANNOT ATTEMPT, exit 2).
Needs Python 3.14 (sys.monitoring with BRANCH_LEFT / BRANCH_RIGHT and code.co_branches).  Standard library only."""
import ast
import dis
import json
import os
import re
import sys
import types

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import layout_ref as ref       # noqa: E402

# not part of the rule: the switches' other sides live in these, or they only read arguments and files
NOT_RULE = {"settle", "baseline", "bez"}
# not looked at: they read arguments and files, build or check an input, or stand in for the viewer's sizes
OUTSIDE = {"main", "<module>", "card_h", "label_w", "make_input", "input_problems", "graph_of_input", "closed_of",
           "sizes_of", "part_h", "canonical", "edge_allowed", "layout_input", "switches_set", "_env", "_num", "_half"}
# an operand that names one of these is the other side of a switch or of an option, or debugging output: the
# environment switches (layout_ref.SWITCHES), the options of Opts, and the names that only carry an option's value
OPTION_NAMES = ("o.late o.band o.settle o.anchor o.limit o.passage o.roots o.group o.baseline is_closed_file "
                "rows_mode").split()
SWITCH = sorted(ref.SWITCHES) + OPTION_NAMES
KNOWN = os.path.join(HERE, "coverage_known.txt")


# what the two ways out of a jump mean
OUTCOME = {"POP_JUMP_IF_FALSE": {"left": "true", "right": "false"}, "POP_JUMP_IF_TRUE": {"left": "false", "right": "true"},
           "POP_JUMP_IF_NONE": {"left": "something", "right": "None"},
           "POP_JUMP_IF_NOT_NONE": {"left": "None", "right": "something"},
           "FOR_ITER": {"left": "entered", "right": "left (the loop ends)"}}


def codes_of(code, owner=None):
    """every code object of the module with the name of the top-level function it belongs to"""
    name = owner or code.co_name
    yield code, name
    for c in code.co_consts:
        if isinstance(c, types.CodeType):
            yield from codes_of(c, name if owner or code.co_name != "<module>" else c.co_name)


def main(argv):
    if not hasattr(types.CodeType, "co_branches"):
        sys.stdout.write("CANNOT ATTEMPT: needs Python 3.14 (this is %s)\n" % sys.version.split()[0])
        return 2
    if ref.switches_set():
        sys.stdout.write("CANNOT ATTEMPT: %s is set in the environment; the decided rule has no switch set\n"
                         % ", ".join(ref.switches_set()))
        return 2
    show_list = "--list" in argv
    widths = (652, 1100, 1330, 1400)
    only = None
    for i, a in enumerate(argv):
        if a == "--widths":
            widths = tuple(int(w) for w in argv[i + 1].split(","))
        if a == "--only":
            only = argv[i + 1].split(",")
    with open(os.path.join(HERE, "fixtures", "boards.json"), encoding="utf-8") as f:
        boards = [g for g in json.load(f) if not only or g["name"] in only]
    with open(ref.__file__, encoding="utf-8") as f:
        src = f.read()
    module = compile(src, ref.__file__, "exec")
    by_key = {}
    for c, owner in codes_of(module):
        by_key[(c.co_name, c.co_firstlineno)] = owner
    live = {}

    def walk(obj, seen):
        for v in vars(obj).values():
            f = getattr(v, "__func__", v)
            if isinstance(f, types.FunctionType) and f.__code__.co_filename == ref.__file__:
                stack = [f.__code__]
                while stack:
                    c = stack.pop()
                    if c in seen:
                        continue
                    seen.add(c)
                    live[c] = by_key.get((c.co_name, c.co_firstlineno), c.co_name)
                    stack += [k for k in c.co_consts if isinstance(k, types.CodeType)]
            elif isinstance(v, type) and v.__module__ == ref.__name__:
                walk(v, seen)
    walk(ref, set())

    mon = sys.monitoring
    tool = mon.COVERAGE_ID
    mon.use_tool_id(tool, "board-layout-coverage")
    hits = set()

    def hit(code, src_off, dst_off):
        hits.add((code, src_off, dst_off))
        return mon.DISABLE
    mon.register_callback(tool, mon.events.BRANCH_LEFT, hit)
    mon.register_callback(tool, mon.events.BRANCH_RIGHT, hit)
    for c in live:
        mon.set_local_events(tool, c, mon.events.BRANCH_LEFT | mon.events.BRANCH_RIGHT)
    n = 0
    for g in boards:
        for state in ("closed", "open"):
            for W in widths:
                ref.layout_input(ref.make_input(g, W, state))
                n += 1
    for c in live:
        mon.set_local_events(tool, c, 0)
    mon.free_tool_id(tool)

    lines = src.splitlines()
    funcs = [(n.lineno, n.end_lineno, n.name) for n in ast.walk(ast.parse(src)) if isinstance(n, ast.FunctionDef)]

    def chain(ln):
        return [nm for a, b, nm in sorted(funcs) if a <= ln <= b]

    def place(ln):
        """(innermost function, text of the line, which line of that text in the function)"""
        inner = max([(a, b, nm) for a, b, nm in funcs if a <= ln <= b] or [(1, len(lines), "<module>")])
        text = " ".join(lines[ln - 1].split())
        occ = sum(1 for k in range(inner[0], ln) if " ".join(lines[k - 1].split()) == text)
        return inner[2], text, occ
    known = {}
    if os.path.isfile(KNOWN):
        with open(KNOWN, encoding="utf-8") as f:
            for line in f:
                if line.startswith("#") or not line.strip():
                    continue
                cls, fn, outcome, occ, col, nth, operand, text = line.rstrip("\n").split("\t")
                known[(fn, text, int(occ), int(col), int(nth), operand, outcome)] = cls
    used = set()
    count = {"reached": 0, "switch": 0, "compiler": 0, "pre": 0, "guard": 0, "open": 0, "off": 0, "NEW": 0}
    listed = []
    for c, owner in live.items():
        ins = {i.offset: i for i in dis.get_instructions(c)}
        at = {}                  # (line, column, end column) -> the jumps there, in the order of the code
        for s, l, r in sorted(c.co_branches()):
            po = ins[s].positions if s in ins else None
            at.setdefault((po.lineno, po.col_offset, po.end_col_offset) if po else None, []).append(s)
        for s, l, r in c.co_branches():
            for side, dst in (("left", l), ("right", r)):
                i = ins.get(s)
                po = i.positions if i else None
                ln = po.lineno if po else 0
                nth = at[(po.lineno, po.col_offset, po.end_col_offset) if po else None].index(s)
                fns = chain(ln) or [owner]
                if set(fns) & OUTSIDE:
                    continue
                if (c, s, dst) in hits:
                    count["reached"] += 1
                    continue
                fn, text, occ = place(ln) if ln else (owner, "", 0)
                operand, col = text, 0
                if po and po.lineno == po.end_lineno and po.col_offset is not None:
                    operand = " ".join(lines[ln - 1][po.col_offset:po.end_col_offset].split())
                    col = po.col_offset - (len(lines[ln - 1]) - len(lines[ln - 1].lstrip()))
                outcome = OUTCOME.get(i.opname if i else "", {}).get(side, side)
                key = (fn, text, occ, col, nth, operand, outcome)
                if set(fns) & NOT_RULE or any(re.search(r"(?<![A-Za-z_.])" + re.escape(w) + r"(?![A-Za-z_])", operand) for w in SWITCH):
                    cls = "switch"
                elif operand in ("any", "all"):
                    cls = "compiler"
                else:
                    cls = known.get(key, "NEW")
                    used.add(key)
                listed.append((ln, cls, key))
    out = sys.stdout
    out.write("%d placements (%d fixtures x 2 states x widths %s)\n" % (n, len(boards), ",".join(str(w) for w in widths)))
    seen = set()
    for ln, cls, key in sorted(listed):
        if key in seen:
            continue                 # one side seen through two code objects
        seen.add(key)
        count[cls] += 1
        fn, text, occ, col, nth, operand, outcome = key
        if show_list or cls in ("open", "NEW"):
            out.write("  %-8s line %d %s: never %s: %s\n" % (cls, ln, fn, outcome, operand))
        if "--known-lines" in argv and cls not in ("switch", "compiler"):
            out.write("KNOWN\t%d\t%s\t%s\t%s\t%d\t%d\t%d\t%s\t%s\n" % (ln, cls, fn, outcome, occ, col, nth, operand, text))
    stale = [k for k in known if k not in used]
    for k in stale:
        out.write("  coverage_known.txt names a side that is reached now, or that is gone (take the line out): %s | %s\n" % (k[0], k[5]))
    out.write("branch sides of the rule: %d reached; not reached: %d switches, %d behind a switch that is off, %d compiler "
              "guards, %d outside the preconditions, %d guards, %d open, %d new\n" % (
                  count["reached"], count["switch"], count["off"], count["compiler"], count["pre"], count["guard"],
                  count["open"], count["NEW"]))
    whole = not only and widths == (652, 1100, 1330, 1400)
    ok = not count["NEW"] and not (stale and whole) if whole else True
    out.write("COVERAGE %s\n" % ("OK" if ok else "FAIL"))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
