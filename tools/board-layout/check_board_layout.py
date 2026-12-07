#!/usr/bin/env python3
"""Checks the viewer's placement of the 構成図 against the reference (layout_ref.py), input by input.

    python3 tools/board-layout/check_board_layout.py --app <the viewer's binary>
    python3 tools/board-layout/check_board_layout.py --app <the viewer's binary> --time     the time budgets only
    python3 tools/board-layout/check_board_layout.py --self          the same check with the reference standing in
                                                                     for the viewer, and proof that it can fail
    python3 tools/board-layout/check_board_layout.py --validity      the designer's checker (check3.py) on the
                                                                     reference's layouts: 0 findings, no exception
    python3 tools/board-layout/check_board_layout.py --from-dump <file> [--expect NAME:STATE[,NAME:STATE...]]
                                                                     inputs and layouts a scenario printed
    python3 tools/board-layout/check_board_layout.py --write-digests      after a deliberate change of the rule
    options: --only NAME[,NAME...]   --widths W[,W...] (default 652,1100,1330,1400)   --jobs N (default 4)

WHAT --app DOES
  0. Nothing is started unless the file at --app contains the name VERIFYLAYOUT_REPEAT (a build without the hook
     would open its window).  Then ONE run with VERIFYROUND=<round_table.txt> and 20 s: the build must answer
     "VROUND ok <count>".  No answer in time: BOARD LAYOUT CANNOT ATTEMPT, exit 2, nothing else is run.
  1. Every fixture (fixtures/boards.json) x state (closed, open) x page width: the reference computes the geometry
     and every size and builds ONE placement input (layout_ref.make_input).  The reference's layout of that input
     must have the sha256 written in digests.txt (so a changed reference or fixture cannot pass unnoticed).
  2. The input is written into a temporary folder this script created, and the viewer is started with
     VERIFYLAYOUT=<that file>, TWICE, in two processes.  The hook opens no window, measures no text, reads nothing
     else and writes nothing.  It prints
         VLAYOUT layout <the layout as JSON, the keys of layout_ref.py>
         VLAYOUT ms <milliseconds of each placement>          (not compared)
         VLAYOUT ok                                           and exits 0
     or  VLAYOUT FAILED <why>                                 and exits 1 (no layout line).
     The two 'VLAYOUT layout' lines must be the same bytes (a placement that depends on the order of a hash table
     differs from run to run).  30 s per run; the first run without an answer stops the whole check.
  3. compare.py compares the layout with the reference's: boxes, line points, band, labels and the checkpoints.
  4. A few inputs written here by hand (an empty label, 'rest' and 'name' left out) are compared the same way.
  5. Inputs that break a precondition (made here from one good input) must be refused: exit 1, VLAYOUT FAILED.
  The child's environment is this one without VERIFYLAYOUT, VERIFYLAYOUT_REPEAT, VERIFYROUND, LEXTEST, VERIFYTEST,
  VERIFYLOCATE, HEADTITLETEST and SWIFT_DETERMINISTIC_HASHING.  The temporary folder is removed at the end.  Nothing is started
  but the viewer's binary; a run that does not end in its time is ended by this script (its own child only).
WHAT --app --time DOES: step 0, then each of the TIMED fixtures is placed five times in one run
  (VERIFYLAYOUT_REPEAT=5); the median is printed and must stay under its budget.  It is run alone, on a quiet
  machine, and its result is reported; it is not part of the ordinary check.
WHAT --from-dump DOES: in the file, every line "VLAYOUT input <json>" must be followed, before the next input, by
  the line "VLAYOUT layout <json>" that input gave.  The reference places each input and compare.py compares;
  equal inputs must have given the same bytes; check3.py must find nothing in the dumped layouts (and, where both
  states of a board are there, nothing that moves); with --expect the boards and states are exactly those named
  (NAME is the input's "name").  A line "VLAYOUT names <json>" (the scenario prints one beside every input: part
  id -> the name its other dump lines show) is accepted and not read here, like every other line of the file.
AS A MODULE: from_dump(path, expect) is --from-dump as a function.  expect is None, the text of --expect, or
  (name, state) pairs; the answer is the list of failures, [] for a dump that passes.  It starts no process and
  writes no file; its summary lines go to out (default: sys.stdout as it was when this file was loaded).  Loading
  this file from its path (importlib) runs nothing: it defines its functions, loads compare.py and layout_ref.py
  from its own folder (which it puts first on sys.path when it is not there yet) and turns the writing of
  bytecode off (sys.dont_write_bytecode, for the whole process).  Python writes the bytecode of this file itself
  while loading it, before its first line runs, unless the caller has turned that off already: the caller sets
  sys.dont_write_bytecode = True before spec.loader.exec_module.  The viewer's own test loads it so, because that
  test may not start another process.
The switches of layout_ref.py (its --help, NOT PART OF THE RULE) must not be in the environment: CANNOT ATTEMPT.
EXIT: 0 everything agrees, 1 something differs, 2 cannot attempt.
Python 3.9 or later, standard library only."""
import hashlib
import importlib.util
import io
import json
import multiprocessing
import os
import shutil
import statistics
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import compare as cmp_mod      # noqa: E402
import layout_ref as ref       # noqa: E402

FIXTURES = os.path.join(HERE, "fixtures", "boards.json")
FIXTURES_CLOSED = os.path.join(HERE, "fixtures", "boards_closed.json")
DIGESTS = os.path.join(HERE, "digests.txt")
ROUND_TABLE = os.path.join(HERE, "round_table.txt")
WIDTHS = (652, 1100, 1330, 1400)
STATES = ("closed", "open")
# the sizes the README of this folder states: boards, boards with a group (section 5g.13 states the first, and
# the number of inputs, boards x states x widths).  --self fails when the fixture files differ from them: change
# the numbers here, in the README and in 5g.13 together.
N_BOARDS, N_WITH_GROUP = 162, 33
# the time budgets (section 5g.11): 16 ms for the two boards near the test screens fanout and sparse (boards of
# medium size); 60 ms for the six fixtures the reference takes longest on (--write-digests prints the times)
TIMED = (("p-fanout", "open", 1100, 16.0), ("p-sparse", "open", 1100, 16.0),
         ("a2-12nets", "open", 1100, 60.0), ("x2-dense-skip-tall", "open", 1100, 60.0),
         ("x2-sixty-55-group", "open", 1100, 60.0), ("syn-big", "open", 1100, 60.0),
         ("x2-twelve-nets", "open", 1100, 60.0), ("a2-60-55group", "open", 1100, 60.0))
BAD_BASE = ("p-pairs", "open", 1100)
HOOK_NAME = b"VERIFYLAYOUT_REPEAT"      # the one name of the hook long enough to stand in the binary as written
DROP_ENV = ("VERIFYLAYOUT", "VERIFYLAYOUT_REPEAT", "VERIFYROUND", "LEXTEST", "VERIFYTEST", "VERIFYLOCATE", "HEADTITLETEST",
            "SWIFT_DETERMINISTIC_HASHING")
PROBE_S, INPUT_S, TIME_S = 20, 30, 120
BREAKS = ("box", "point", "points", "line", "band", "label", "cost", "tracks", "no-ok", "exit", "accept", "round",
          "unstable", "bool", "garbage")


class NoAnswer(Exception):
    """the build did not end in its time, or could not be started"""


def cannot(why):
    sys.stdout.write("BOARD LAYOUT CANNOT ATTEMPT: %s\n" % why)
    return 2


def load_boards(only=None):
    with open(FIXTURES, encoding="utf-8") as f:
        boards = json.load(f)
    if only:
        missing = [n for n in only if n not in {g["name"] for g in boards}]
        if missing:
            raise ValueError("no fixture named %s" % ", ".join(missing))
        boards = [g for g in boards if g["name"] in only]
    return boards


def digest_of(L):
    return hashlib.sha256(ref.canonical(L).encode("utf-8")).hexdigest()


def read_digests():
    d = {}
    if not os.path.isfile(DIGESTS):
        return d
    with open(DIGESTS, encoding="utf-8") as f:
        for line in f:
            if line.startswith("#") or not line.strip():
                continue
            h, name, state, w = line.split()
            d[(name, state, int(w))] = h
    return d


def closed_graph(g):
    """the closed form of a board, as fixtures/boards_closed.json holds it (the group's rows become the box)"""
    c = ref.closed_of(g)
    c["parts"] = [p if p["id"] != "c1_rest" else {"id": "c1_rest", "col": 1, "rows": 0, "verify": "group"}
                  for p in c["parts"]]
    return c


# ---------------------------------------------------------------- the reference's layouts (several processes)
_BOARDS = {}


def _want_init(names):
    _BOARDS.update({g["name"]: g for g in load_boards() if g["name"] in names})


def _want(key):
    name, state, W = key
    t0 = time.process_time()        # the processor's time of this process: other work on the machine does not count
    inp = ref.make_input(_BOARDS[name], W, state)
    L = ref.layout_input(inp)
    return key, inp, L, time.process_time() - t0


def wants(boards, widths, jobs):
    """[(key, input, the reference's layout, seconds)] in the order fixture, state, width"""
    keys = [(g["name"], state, W) for g in boards for state in STATES for W in widths]
    names = {g["name"] for g in boards}
    if jobs <= 1 or len(keys) < 16:
        _want_init(names)
        return [_want(k) for k in keys]
    with multiprocessing.Pool(jobs, _want_init, (names,)) as pool:
        return pool.map(_want, keys, chunksize=8)


# ---------------------------------------------------------------- inputs made here
def bad_inputs(base):
    """inputs that break one precondition each, made from a good one (the open board p-pairs at page 1100)"""
    def mut(fn):
        d = json.loads(json.dumps(base))
        fn(d)
        return d

    def line(a, b, **kw):
        return lambda d: d["edges"].append(dict({"from": a, "to": b}, **kw))

    def part(**kw):
        return lambda d: d["parts"].append(dict({"id": "extra", "col": 2, "rest": False, "h": [106, 70]}, **kw))

    def edit(i, **kw):
        return lambda d: d["parts"][i].update(**kw)
    first = {c: next(p["id"] for p in base["parts"] if p["col"] == c) for c in range(6)}
    second = {c: [p["id"] for p in base["parts"] if p["col"] == c][1] for c in (2, 4)}
    banded = next(i for i, e in enumerate(base["edges"]) if e.get("label"))
    return [
        ("a line from a part to itself", mut(line(first[2], first[2]))),
        ("the same line twice", mut(lambda d: d["edges"].append(dict(d["edges"][0])))),
        ("a line backwards", mut(line(first[3], second[2]))),
        ("a line inside column 4", mut(line(first[4], second[4]))),
        ("a line out of the band", mut(line(first[5], first[4]))),
        ("a line from the screen past column 1", mut(line(first[0], first[2]))),
        ("a line into the screen", mut(line(first[1], first[0]))),
        ("a line from column 1 into the band", mut(line(first[1], first[5]))),
        ("a line from column 2 into the band", mut(line(first[2], first[5]))),
        ("a line from column 3 into the band", mut(line(first[3], first[5]))),
        ("a line from a row into the band", mut(lambda d: (d["parts"].append({"id": "extra", "col": 1, "rest": True}),
                                                           d["edges"].append({"from": "extra", "to": first[5]})))),
        ("a line to a part that does not exist", mut(line(first[1], "nowhere"))),
        ("a line whose end is a number", mut(line(first[1], 7))),
        ("a line that is no object", mut(lambda d: d["edges"].append([first[1], first[2]]))),
        ("two cards in column 0", mut(part(col=0))),
        ("the reserved id", mut(part(id="c1_rest", col=1))),
        ("an id with the reserved prefix", mut(part(id="bus:" + first[1]))),
        ("an id twice", mut(lambda d: d["parts"].append(dict(d["parts"][1])))),
        ("an empty id", mut(part(id=""))),
        ("a part that is no object", mut(lambda d: d["parts"].append("extra"))),
        ("a row outside column 1", mut(part(rest=True))),
        ("rest that is not true or false", mut(part(rest=1))),
        ("a card without a height", mut(lambda d: d["parts"][1].pop("h"))),
        ("a height that is no multiple of 0.5", mut(edit(1, h=[106.3, 70]))),
        ("a height that is true", mut(edit(1, h=[True, 70]))),
        ("a height under 4", mut(edit(1, h=[2, 70]))),
        ("a height beyond 100000", mut(edit(1, h=[1e308, 70]))),
        ("three heights", mut(edit(1, h=[106, 70, 70]))),
        ("a column outside 0-5", mut(part(col=6))),
        ("a column that is not an integer", mut(part(col=2.5))),
        ("a label without its width", mut(lambda d: d["edges"][banded].pop("labelW"))),
        ("a label that is no string", mut(lambda d: d["edges"][banded].update(label=401))),
        ("a label on a line that does not go into the band", mut(lambda d: d["edges"][0].update(label="x", labelW=20))),
        ("another version", mut(lambda d: d.update(v=2))),
        ("the version as true", mut(lambda d: d.update(v=True))),
        ("no group sizes", mut(lambda d: d.pop("group"))),
        ("a group row under 4", mut(lambda d: d["group"].update(rowH=0.5))),
        ("a page that is no integer", mut(lambda d: d.update(page=1100.5))),
        ("page 0", mut(lambda d: d.update(page=0))),
        ("open that is not true or false", mut(lambda d: d.update(open=1))),
        ("a title width under 0", mut(lambda d: d.update(titleW=-1))),
        ("parts that is no list", mut(lambda d: d.update(parts={}))),
        ("no edges", mut(lambda d: d.pop("edges"))),
    ]


def extra_inputs(base):
    """inputs inside the preconditions that no fixture gives: (what, input)"""
    def mut(fn):
        d = json.loads(json.dumps(base))
        fn(d)
        return d

    def empty_label(d):
        e = next(e for e in d["edges"] if e.get("label"))
        e["label"] = ""
        e.pop("labelW")
        d["edges"][0]["label"] = ""

    def no_rest(d):
        for p in d["parts"]:
            if p.get("rest") is False:
                p.pop("rest")
    return [("an empty label is no label", mut(empty_label)),
            ("'rest' left out is false", mut(no_rest)),
            ("'name' left out", mut(lambda d: d.pop("name")))]


# ---------------------------------------------------------------- the build
def has_hook(path):
    """the file contains the name VERIFYLAYOUT_REPEAT (read in pieces; nothing is run)"""
    tail = b""
    with open(path, "rb") as f:
        while True:
            chunk = f.read(1 << 20)
            if not chunk:
                return False
            if HOOK_NAME in tail + chunk:
                return True
            tail = chunk[-len(HOOK_NAME):]


class Hook:
    """the thing that is asked: the viewer's binary, or this script standing in for it"""

    def __init__(self, argv):
        self.argv = argv

    def run(self, env_extra, timeout):
        env = {k: v for k, v in os.environ.items() if k not in DROP_ENV}
        env.update(env_extra)
        try:
            p = subprocess.run(self.argv, env=env, stdin=subprocess.DEVNULL, capture_output=True, timeout=timeout)
        except subprocess.TimeoutExpired:
            raise NoAnswer("no answer in %d s" % timeout)
        except OSError as ex:
            raise NoAnswer("cannot be started (%s)" % type(ex).__name__)
        return p.returncode, p.stdout.decode("utf-8", errors="replace").splitlines()

    def layout(self, path, repeat=None, timeout=INPUT_S):
        """(layout or None, milliseconds, the layout line, what went wrong or None)"""
        extra = {"VERIFYLAYOUT": path}
        if repeat:
            extra["VERIFYLAYOUT_REPEAT"] = str(repeat)
        code, lines = self.run(extra, timeout)
        lay = [l for l in lines if l.startswith("VLAYOUT layout ")]
        ms = [l for l in lines if l.startswith("VLAYOUT ms ")]
        vl = [l for l in lines if l.startswith("VLAYOUT ")]
        failed = [l for l in vl if l.startswith("VLAYOUT FAILED")]
        if failed:
            return None, [], "", "%s (exit %s)" % (failed[0], code)
        if code != 0 or not vl or vl[-1] != "VLAYOUT ok":
            return None, [], "", "exit %s, last line %r" % (code, vl[-1][:120] if vl else "(no VLAYOUT line)")
        if len(lay) != 1:
            return None, [], "", "%d 'VLAYOUT layout' lines" % len(lay)
        try:
            L = json.loads(lay[0][len("VLAYOUT layout "):])
            t = [float(x) for x in ms[0].split()[2:]] if ms else []
        except ValueError as ex:
            return None, [], "", "unreadable answer: %s" % ex
        return L, t, lay[0], None

    def refuses(self, path):
        code, lines = self.run({"VERIFYLAYOUT": path}, INPUT_S)
        if code == 1 and any(l.startswith("VLAYOUT FAILED") for l in lines) \
                and not any(l.startswith("VLAYOUT layout ") for l in lines):
            return None
        return "exit %s, %s" % (code, [l[:120] for l in lines if l.startswith("VLAYOUT")][:2])

    def round_table(self, timeout):
        code, lines = self.run({"VERIFYROUND": ROUND_TABLE}, timeout)
        n = sum(1 for l in open(ROUND_TABLE, encoding="utf-8") if l.strip() and not l.startswith("#"))
        if code == 0 and ("VROUND ok %d" % n) in lines:
            return None
        return "exit %s, %s (want 'VROUND ok %d')" % (code, [l[:120] for l in lines if l.startswith("VROUND")][:1], n)


def probe(hook, timeout=PROBE_S):
    """the first run of a build: (why it cannot be attempted or None, a failure or None)"""
    try:
        err = hook.round_table(timeout)
    except NoAnswer as ex:
        return "the build does not answer VERIFYROUND (%s): it has no placement hook" % ex, None
    if err and "['VROUND" not in err:
        return "the build does not answer VERIFYROUND (%s): it has no placement hook" % err, None
    return None, ("round table: %s" % err if err else None)


def ask_twice(hook, tmp, tag, inp, want):
    """one input, two processes: [] or the failures"""
    path = os.path.join(tmp, "in-%s.json" % tag)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(inp, f, ensure_ascii=False)
    try:
        got, _, raw, err = hook.layout(path)
        if err:
            return [err]
        diff = cmp_mod.compare(want, got)
        out = ["%d differences; first: %s" % (len(diff), "; ".join(diff[:3]))] if diff else []
        _, _, raw2, err2 = hook.layout(path)
        if err2:
            out.append("second run: %s" % err2)
        elif raw2 != raw:
            out.append("placed twice in two processes, the two 'VLAYOUT layout' lines are not the same bytes")
        return out
    finally:
        try:
            os.remove(path)
        except OSError:
            pass


def check(hook, boards, widths, tmp, jobs=4, out=sys.stdout, quiet=False):
    """the whole check against one hook; returns the failures.  Raises NoAnswer at the first run without an answer."""
    fails = []
    digests = read_digests()
    W_ = wants(boards, widths, jobs)
    for key, inp, want, _ in W_:
        if key not in digests:
            fails.append("%s %s %d: no line in digests.txt" % key)
        elif digests[key] != digest_of(want):
            fails.append("%s %s %d: the reference's layout is not the one of digests.txt" % key)
    stop = []

    def one(i):
        if stop:
            return i, None
        key, inp, want, _ = W_[i]
        try:
            return i, ask_twice(hook, tmp, str(i), inp, want)
        except NoAnswer as ex:
            stop.append("%s %s %d: %s" % (key + (ex,)))
            return i, None
    with ThreadPoolExecutor(max(1, jobs)) as ex:
        for i, f in ex.map(one, range(len(W_))):
            for line in f or []:
                fails.append("%s %s %d: %s" % (W_[i][0] + (line,)))
    if stop:
        raise NoAnswer(stop[0])
    if not quiet:
        out.write("layouts: %d inputs (%d fixtures x %d states x widths %s), each placed twice\n"
                  % (len(W_), len(boards), len(STATES), ",".join(str(w) for w in widths)))
    # ---- inputs written here
    G = {g["name"]: g for g in load_boards()}
    base = ref.make_input(G[BAD_BASE[0]], BAD_BASE[2], BAD_BASE[1])
    extras = extra_inputs(base)
    for n, (what, inp) in enumerate(extras):
        bad = ref.input_problems(inp)
        if bad:
            fails.append("input '%s': the reference refuses it: %s" % (what, bad[0]))
            continue
        for line in ask_twice(hook, tmp, "x%d" % n, inp, ref.layout_input(inp)):
            fails.append("input '%s': %s" % (what, line))
    # ---- inputs outside the preconditions
    bads = bad_inputs(base)
    path = os.path.join(tmp, "bad.json")
    for what, inp in bads:
        if not ref.input_problems(inp):
            fails.append("bad input '%s': the reference accepts it" % what)
        with open(path, "w", encoding="utf-8") as f:
            json.dump(inp, f, ensure_ascii=False)
        err = hook.refuses(path)
        if err:
            fails.append("bad input '%s' was not refused: %s" % (what, err))
    texts = (("a file that is not JSON", "{ not json"), ("a JSON list", "[1, 2]"),
             ("a number that is not finite", json.dumps(base).replace('"titleW": 264.0', '"titleW": NaN', 1)))
    for what, text in texts:
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)
        err = hook.refuses(path)
        if err:
            fails.append("%s was not refused: %s" % (what, err))
    err = hook.refuses(os.path.join(tmp, "no-such-file.json"))
    if err:
        fails.append("a missing file was not refused: %s" % err)
    if not quiet:
        out.write("inputs written here: %d compared, %d refused\n" % (len(extras), len(bads) + len(texts) + 1))
    return fails


def timing(hook, tmp, out=sys.stdout):
    fails = []
    G = {g["name"]: g for g in load_boards()}
    for name, state, W, budget in TIMED:
        path = os.path.join(tmp, "timed.json")
        with open(path, "w", encoding="utf-8") as f:
            json.dump(ref.make_input(G[name], W, state), f, ensure_ascii=False)
        _, t, _, err = hook.layout(path, repeat=5, timeout=TIME_S)
        if err or len(t) != 5:
            fails.append("time %s: %s" % (name, err or "%d times printed, want 5" % len(t)))
            continue
        med = statistics.median(t)
        out.write("time %s %s %d: median %.1f ms of %s (budget %.0f)\n" % (name, state, W, med, t, budget))
        if med > budget:
            fails.append("time %s: median %.1f ms is over %.0f" % (name, med, budget))
    return fails


def report(fails, what, n=None):
    for f in fails[:40]:
        sys.stdout.write("  FAIL %s\n" % f)
    if len(fails) > 40:
        sys.stdout.write("  ... and %d more\n" % (len(fails) - 40))
    sys.stdout.write("BOARD LAYOUT %s %s\n" % (what, ("OK" + (" %d" % n if n is not None else "")) if not fails
                                               else "FAIL %d" % len(fails)))
    return 0 if not fails else 1


# ---------------------------------------------------------------- the stand-in (for --self)
def stand_in(kind):
    """answers as the viewer's hook does, with the reference; 'kind' breaks one thing on purpose"""
    if kind == "silent":                    # a build without the hook that ends at once
        return 0
    if kind == "hang":                      # a build without the hook: it stays (this script ends it)
        time.sleep(600)
        return 0
    if os.environ.get("VERIFYROUND"):
        import round_check
        rows = round_check.read_table(os.environ["VERIFYROUND"])
        fn = round_check.py_round
        if kind == "round":                 # the formula a port must not use (left alone where it would overflow)
            fn = (lambda v, n: v if abs(v) >= round_check.LIMIT / 100.0 else round_check.naive(v, n))
        bad = sum(1 for v, n, r in rows if round_check.bits(fn(v, n)) != round_check.bits(r))
        sys.stdout.write("VROUND ok %d\n" % len(rows) if not bad else "VROUND FAILED %d/%d\n" % (bad, len(rows)))
        return 0 if not bad else 1
    path = os.environ.get("VERIFYLAYOUT")
    try:
        with open(path, encoding="utf-8") as f:
            inp = json.load(f, parse_constant=_no_constant)
    except (OSError, ValueError, TypeError) as ex:
        sys.stdout.write("VLAYOUT FAILED cannot read the input: %s\n" % type(ex).__name__)
        return 1
    bad = ref.input_problems(inp)
    if bad and kind == "accept":
        inp = None
    elif bad:
        sys.stdout.write("VLAYOUT FAILED precondition: %s\n" % bad[0])
        return 1
    if inp is None:
        L = {"name": "", "boxes": [], "edges": [], "band": None, "labels": []}
    else:
        L = ref.layout_input(inp)
    if kind == "box" and L["boxes"]:
        L["boxes"][-1]["y"] += 0.5
    elif kind == "point" and L["edges"]:
        L["edges"][-1]["points"][0][0] += 0.02
    elif kind == "points" and L["edges"]:
        p = L["edges"][0]["points"]
        L["edges"][0]["points"] = p[:1] + [p[0]] + p[1:]
    elif kind == "line" and L["edges"]:
        L["edges"].pop()
    elif kind == "band" and L["band"]:
        L["band"]["h"] += 1
    elif kind == "label" and L["labels"]:
        L["labels"][0]["w"] += 1
    elif kind == "cost":
        L["check"]["cost"] = (L["check"]["cost"] or 0) + 0.1
    elif kind == "tracks" and L["check"]["tracks"]:
        L["check"]["tracks"][1] += 1
    elif kind == "bool":
        L["check"]["second_pass"] = bool(L["check"]["second_pass"])
    elif kind == "garbage":
        L = {"name": L["name"], "boxes": "none", "edges": [7], "band": 3, "labels": None, "check": []}
    elif kind == "unstable":
        L["notes"] = "%s %d" % (L.get("notes", ""), os.getpid())       # another text in every process
    sys.stdout.write("VLAYOUT layout %s\n" % json.dumps(L, ensure_ascii=False))
    n = int(os.environ.get("VERIFYLAYOUT_REPEAT", "1"))
    sys.stdout.write("VLAYOUT ms %s\n" % " ".join("70.0" if kind == "slow" else "0.0" for _ in range(n)))
    if kind != "no-ok":
        sys.stdout.write("VLAYOUT ok\n")
    return 1 if kind == "exit" else 0


def _no_constant(name):
    raise ValueError("%s is not JSON" % name)


def self_check(boards, widths, tmp, jobs):
    me = [sys.executable, "-B", os.path.abspath(__file__), "--stand-in"]
    fails = []
    # the committed closed forms are the closed forms
    with open(FIXTURES_CLOSED, encoding="utf-8") as f:
        closed = {g["name"]: g for g in json.load(f)}
    every = load_boards()
    for g in every:
        has = any(ref.is_rest(p) for p in g["parts"])
        if has != (g["name"] in closed):
            fails.append("boards_closed.json: %s" % g["name"])
        elif has and closed[g["name"]] != closed_graph(g):
            fails.append("boards_closed.json: %s is not the closed form of the board" % g["name"])
        if g["name"].startswith("real"):
            fails.append("a fixture named %s" % g["name"])
    if (len(every), len(closed)) != (N_BOARDS, N_WITH_GROUP):
        fails.append("fixtures: %d boards, %d with a group; this script and the README say %d and %d"
                     % (len(every), len(closed), N_BOARDS, N_WITH_GROUP))
    if set(read_digests()) != {(g["name"], s, W) for g in every for s in STATES for W in WIDTHS}:
        fails.append("digests.txt does not have exactly one line per fixture, state and width (--write-digests)")
    # every input meets the preconditions; the graph mode and the input mode give one layout
    for g in boards:
        for state in STATES:
            inp = ref.make_input(g, widths[0], state)
            bad = ref.input_problems(inp)
            if bad:
                fails.append("%s: %s" % (g["name"], bad[0]))
                continue
            o = ref.Opts()
            o.W, o.state = inp["page"], state
            if ref.canonical(ref.layout_one(g, o)[0]) != ref.canonical(ref.layout_input(inp)):
                fails.append("%s %s: the graph and its placement input give two layouts" % (g["name"], state))
    sys.stdout.write("fixtures: %d boards, %d with a group; inputs meet the preconditions\n" % (len(every), len(closed)))
    # the name of the hook is looked for without starting anything
    plain = os.path.join(tmp, "no-hook")
    with open(plain, "wb") as f:
        f.write(b"\0" * (1 << 20) + b"VERIFYLAYOUT_REPEA" + b"\0" * 77)
    with open(plain + "2", "wb") as f:
        f.write(b"x" * ((1 << 20) - 7) + HOOK_NAME + b"\0" * 5)        # the name across two pieces of the read
    if has_hook(plain) or not has_hook(plain + "2") or not has_hook(os.path.abspath(__file__)):
        fails.append("has_hook: wrong answer on the three test files")
    # a build without the hook is not attempted: one that ends at once, one that stays
    for kind in ("silent", "hang"):
        t0 = time.time()
        why, _ = probe(Hook(me + [kind]), timeout=2)
        sys.stdout.write("a stand-in without the hook ('%s'): %s (%.1f s)\n" % (kind, "not attempted" if why else "ATTEMPTED", time.time() - t0))
        if not why:
            fails.append("a stand-in without the hook ('%s') was attempted" % kind)
    # the honest stand-in must pass
    why, err = probe(Hook(me + ["ok"]))
    if why or err:
        fails.append("the honest stand-in: %s" % (why or err))
    fails += check(Hook(me + ["ok"]), boards, widths, tmp, jobs)
    fails += timing(Hook(me + ["ok"]), tmp)
    # each broken stand-in must fail
    small = [g for g in every if g["name"] in ("p-pairs", "p-size-labels", "p-half-heights")]
    for kind in BREAKS:
        why, err = probe(Hook(me + [kind]))
        f = ([why or err] if (why or err) else []) + check(Hook(me + [kind]), small, (1100,), tmp, 1, out=io.StringIO(), quiet=True)
        sys.stdout.write("a stand-in broken in '%s': %d failures reported\n" % (kind, len(f)))
        if not f:
            fails.append("a stand-in broken in '%s' passed" % kind)
    f = timing(Hook(me + ["slow"]), tmp, out=io.StringIO())
    sys.stdout.write("a stand-in that is slow: %d failures reported\n" % len(f))
    if not f:
        fails.append("a slow stand-in passed --time")
    # a dump: the right one passes, each wrong one fails
    fails += self_dump(every, tmp)
    return fails


def model_ids(inp):
    """the same input with ids of the form the viewer's model gives its parts (screen, vm:..., uc:..., repo:...,
    api:GET:/..., app:...), and the 'VLAYOUT names' object for it.  The text of an id decides nothing."""
    form = ("screen", "vm:on%d", "uc:Case%d", "repo:Store%d", "api:GET:/items/%d", "app:Shared%d")
    ids, k = {}, [0] * 6
    for p in inp["parts"]:
        f = form[p["col"]]
        ids[p["id"]] = f % k[p["col"]] if "%d" in f else f
        k[p["col"]] += 1
    d = json.loads(json.dumps(inp))
    for p in d["parts"]:
        p["id"] = ids[p["id"]]
    for e in d["edges"]:
        e["from"], e["to"] = ids[e["from"]], ids[e["to"]]
    return d, {v: v.split(":")[-1] for v in ids.values()}


def self_dump(every, tmp):
    G = {g["name"]: g for g in every}
    fails = []
    pairs = [("p-size-group", s, 1100) for s in STATES] + [("p-pairs", "closed", 652)]
    recs = []
    for name, state, W in pairs:
        inp, names = model_ids(ref.make_input(G[name], W, state))
        if ref.input_problems(inp):
            fails.append("--from-dump: the input with the model's ids is refused: %s" % ref.input_problems(inp)[0])
            return fails
        recs.append((json.dumps(inp, ensure_ascii=False), json.dumps(names, ensure_ascii=False),
                     json.dumps(ref.layout_input(inp), ensure_ascii=False)))

    def write(lines):
        path = os.path.join(tmp, "dump.txt")
        with open(path, "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
        return path
    # the dump as the scenario prints it: per board the input, the names, the layout, among other lines
    good = []
    for a, names, b in recs:
        good += ["some other line", "VLAYOUT input " + a, "VLAYOUT names " + names, "VLAYOUT layout " + b]
    expect = "p-size-group:closed,p-size-group:open,p-pairs:closed"
    if from_dump(write(good), expect, out=io.StringIO()):
        fails.append("--from-dump: the right dump did not pass")
    # the 'VLAYOUT names' lines are not read: without them, and with one that is no JSON, the dump passes as well
    if from_dump(write([l for l in good if not l.startswith("VLAYOUT names ")]), expect, out=io.StringIO()):
        fails.append("--from-dump: the right dump without its 'VLAYOUT names' lines did not pass")
    if from_dump(write(good[:2] + ["VLAYOUT names {not read"] + good[3:]), expect, out=io.StringIO()):
        fails.append("--from-dump: a 'VLAYOUT names' line was read")
    # as a module, loaded from its path, with the expected pairs as pairs: the same answer, and no process started
    started = []
    keep = subprocess.Popen, multiprocessing.Pool
    try:
        subprocess.Popen = multiprocessing.Pool = lambda *a, **kw: started.append(a)
        spec = importlib.util.spec_from_file_location("board_layout_check_loaded", os.path.abspath(__file__))
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        want = [("p-size-group", "closed"), ("p-size-group", "open"), ("p-pairs", "closed")]
        f_good = mod.from_dump(write(good), want, out=None)
        f_less = mod.from_dump(write(good), want[:2], out=None)
        f_none = mod.from_dump(os.path.join(tmp, "no-such-dump.txt"), want, out=None)
        f_word = mod.from_dump(write(good), [("p-size-group", "shut")], out=None)
    finally:
        subprocess.Popen, multiprocessing.Pool = keep
    sys.stdout.write("loaded as a module: from_dump on the right dump %d failures; one board too many %d; no file %d; "
                     "a state that is no state %d; processes started %d\n"
                     % (len(f_good), len(f_less), len(f_none), len(f_word), len(started)))
    if f_good or not f_less or not f_none or not f_word or started:
        fails.append("--from-dump as a module: %s" % ((f_good or ["a wrong dump or a wrong --expect passed"])[0] if not started
                                                      else "a process was started"))
    moved = json.loads(recs[0][2])
    moved["boxes"][0]["y"] += 3
    twice = json.loads(recs[2][2])
    twice["notes"] = "another text"
    other = ref.make_input(G["p-fanout"], 1100, "open")
    wrong = {
        "an input without its layout": good[:-1],
        "an input with its names and no layout": good[:3] + good[4:],
        "a layout without its input": [good[3]] + good,
        "a board that was not expected": good + ["VLAYOUT input " + json.dumps(other),
                                                 "VLAYOUT layout " + json.dumps(ref.layout_input(other))],
        "an expected board that is missing": good[:8],
        "a layout that differs": good[:3] + ["VLAYOUT layout " + json.dumps(moved)] + good[4:],
        "one input, two layouts": good + [good[9], "VLAYOUT layout " + json.dumps(twice, ensure_ascii=False)],
        "nothing": ["no line of the placement"],
    }
    for what, lines in wrong.items():
        f = from_dump(write(lines), expect, out=io.StringIO())
        sys.stdout.write("a dump with %s: %d failures reported\n" % (what, len(f)))
        if not f:
            fails.append("--from-dump: a dump with %s passed" % what)
    return fails


# ---------------------------------------------------------------- check3 on layouts
def check3_on(graphs_open, lay, out, label):
    """the designer's checker on layouts of one page width: lay = {"closed": [...], "open": [...]} (either may be
    missing), graphs_open = the whole boards by name.  Returns the failures: every finding is one."""
    import check3
    fails = []
    for state in STATES:
        layouts = lay.get(state) or []
        if not layouts:
            continue
        graphs = [graphs_open[L["name"]] if state == "open" else closed_graph(graphs_open[L["name"]]) for L in layouts]
        check3.FULL.clear()
        if state == "closed":
            check3.FULL.update(graphs_open)
        res, T, _ = check3.run(graphs, layouts, out=io.StringIO())
        found = {r["name"]: {k: v for k, v in r["validity"].items() if v} for r in res if sum(r["validity"].values())}
        out.write("%s %-6s: %d layouts, validity %d\n" % (label, state, len(res), sum(sum(v.values()) for v in found.values())))
        for k, v in found.items():
            out.write("     %s %s\n" % (k, v))
            fails.append("%s %s %s: %s" % (label, k, state, v))
    both = {L["name"] for L in lay.get("open") or []}
    c = [L for L in lay.get("closed") or [] if L["name"] in both]
    if c:
        t = check3.toggle(c, lay["open"], out=io.StringIO())
        out.write("%s toggle: %d boards in both states; cards of columns 0-4 that move %d; lines in both states %d, "
                  "entering their callee at another level %d; band cards whose x changes %d; bands not moving as "
                  "one block %d\n" % (label, len(c), t["moved_cols_0_4"], t["lines_in_both_states"], t["entry_level_changed"],
                                      t["band_x_moved"], len(t["boards_band_not_one_block"])))
        if t["moved_cols_0_4"] or t["entry_level_changed"] or t["band_x_moved"] or t["boards_band_not_one_block"]:
            fails.append("%s toggle: %s %s %s" % (label, t["entry_level_examples"][:2], t["band_x_examples"][:2],
                                                  t["boards_band_not_one_block"][:2]))
    return fails


def validity(boards, widths, jobs):
    fails = []
    W_ = wants(boards, widths, jobs)
    G = {g["name"]: g for g in boards}
    for W in widths:
        lay = {s: [L for key, _, L, _ in W_ if key[1] == s and key[2] == W] for s in STATES}
        fails += check3_on(G, lay, sys.stdout, "W %d" % W)
    return fails, len(W_)


def expect_pairs(expect):
    """what --expect names, as (a set of (name, state), the problems): expect is the text
    NAME:STATE[,NAME:STATE...] or a list of (name, state) pairs (or of NAME:STATE texts); STATE is closed or open"""
    want, bad = set(), []
    if not isinstance(expect, (str, list, tuple, set, frozenset)):
        return want, ["expect: %r is neither a text nor a list of pairs" % (expect,)]
    for x in (expect.split(",") if isinstance(expect, str) else list(expect)):
        if isinstance(x, str):
            if not x:
                continue
            name, _, state = x.rpartition(":")
        elif isinstance(x, (list, tuple)) and len(x) == 2:
            name, state = x
        else:
            name, state = None, None
        if not isinstance(name, str) or not name or state not in STATES:
            bad.append("expect: %r is not NAME:closed or NAME:open" % (x,))
        else:
            want.add((name, state))
    return want, bad


def from_dump(path, expect=None, out=sys.stdout):
    """--from-dump as a function (the docstring of this file says what it checks).  path: a scenario's output;
    expect: None, the text of --expect or (name, state) pairs; out: where the summary lines go (by default the
    sys.stdout of the moment this file was loaded; None: nowhere).
    Returns the failures, [] when the dump passes.  It starts no process and writes no file, and it does not
    raise for a file it cannot read: that is a failure too."""
    if out is None:
        out = io.StringIO()
    if ref.switches_set():
        return ["%s is set in the environment; the decided rule has no switch of layout_ref.py set (unset it)"
                % ", ".join(ref.switches_set())]
    fails, n, pending = [], 0, None
    seen, pairs, graphs, lay = {}, set(), {}, {}
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            lines = f.read().split("\n")
    except OSError as ex:
        return ["the dump cannot be read (%s)" % type(ex).__name__]
    for line in lines:
        if line.startswith("VLAYOUT names "):
            continue        # part id -> the name the scenario's other lines show: for the reader of those lines
        if line.startswith("VLAYOUT input "):
            if pending is not None:
                fails.append("an input without its layout")
            pending = line[len("VLAYOUT input "):]
        elif line.startswith("VLAYOUT layout "):
            if pending is None:
                fails.append("a layout without its input")
                continue
            text, pending = pending, None
            raw = line[len("VLAYOUT layout "):]
            n += 1
            try:
                inp = json.loads(text)
                got = json.loads(raw)
                want = ref.layout_input(inp)
            except ValueError as ex:
                fails.append("pair %d: %s" % (n, str(ex)[:200]))
                continue
            what = "%s page %s %s" % (inp.get("name"), inp.get("page"), "open" if inp["open"] else "closed")
            key = json.dumps(inp, sort_keys=True)
            if seen.setdefault(key, raw) != raw:
                fails.append("%s: the same input gave two layouts" % what)
            diff = cmp_mod.compare(want, got)
            if diff:
                fails.append("%s: %d differences; first: %s" % (what, len(diff), "; ".join(diff[:3])))
                continue
            state = "open" if inp["open"] else "closed"
            pairs.add((inp.get("name"), state))
            # an input carries the whole board in both states (the closed view is drawn from the same parts)
            lay.setdefault(inp["page"], {"closed": {}, "open": {}})[state][inp.get("name")] = got
            graphs.setdefault(inp["page"], {})[inp.get("name")] = ref.graph_of_input(inp)
    if pending is not None:
        fails.append("an input without its layout (the last one)")
    out.write("dumped layouts: %d (%s)\n" % (n, ", ".join("%s:%s" % p for p in sorted(pairs, key=str)) or "none"))
    if n == 0:
        fails.append("no 'VLAYOUT input' / 'VLAYOUT layout' pair in the file")
    if expect is not None:
        want_pairs, bad = expect_pairs(expect)
        fails += bad
        for p in sorted(want_pairs - pairs):
            fails.append("expected and not dumped (or dumped wrong): %s:%s" % p)
        for p in sorted(pairs - want_pairs, key=str):
            fails.append("dumped and not expected: %s:%s" % p)
    # the designer's checker on what was dumped (the layouts that agree with the reference), page by page
    for page in sorted(lay):
        sel = {s: list(lay[page][s].values()) for s in STATES}
        fails += check3_on(graphs[page], sel, out, "page %d" % page)
    return fails


def write_digests(boards, widths, jobs):
    before = read_digests()
    lines = ["# sha256 of the reference's layout (layout_ref.canonical) per fixture, state and page width",
             "# written by: python3 tools/board-layout/check_board_layout.py --write-digests",
             "# A line changes only when the rule or a fixture changes on purpose: say which in the commit."]
    now = {}
    W_ = wants(boards, widths, jobs)
    for key, _, L, _ in W_:
        now[key] = digest_of(L)
        lines.append("%s %s %s %d" % ((now[key],) + key))
    with open(DIGESTS, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    changed = sorted(k for k in now if k in before and before[k] != now[k])
    sys.stdout.write("%d digests written: %d new, %d gone, %d CHANGED\n" % (
        len(now), len(set(now) - set(before)), len(set(before) - set(now)), len(changed)))
    for k in changed[:20]:
        sys.stdout.write("   changed: %s %s %d\n" % k)
    # the eight boards the reference takes longest on (each with its slowest state and width): TIMED follows these
    worst = {}
    for k, _, _, t in W_:
        if k[0] not in worst or t > worst[k[0]][1]:
            worst[k[0]] = (k, t)
    slow = sorted(worst.values(), key=lambda r: -r[1])[:8]
    sys.stdout.write("slowest boards in the reference: %s\n" % ", ".join("%s %s %d %.2f s" % (k + (t,)) for k, t in slow))
    return 0


def main(argv):
    if len(argv) >= 1 and argv[0] == "--stand-in":
        return stand_in(argv[1] if len(argv) > 1 else "ok")
    mode, app, dump, only, widths, timed, expect, jobs = None, None, None, None, WIDTHS, False, None, 4
    i = 0
    try:
        while i < len(argv):
            a = argv[i]
            if a in ("--self", "--validity", "--write-digests"):
                mode = a
            elif a == "--app" and i + 1 < len(argv):
                mode, app = a, argv[i + 1]
                i += 1
            elif a == "--from-dump" and i + 1 < len(argv):
                mode, dump = a, argv[i + 1]
                i += 1
            elif a == "--expect" and i + 1 < len(argv):
                expect = argv[i + 1]
                i += 1
            elif a == "--only" and i + 1 < len(argv):
                only = argv[i + 1].split(",")
                i += 1
            elif a == "--widths" and i + 1 < len(argv):
                widths = tuple(int(w) for w in argv[i + 1].split(","))
                i += 1
            elif a == "--jobs" and i + 1 < len(argv):
                jobs = max(1, int(argv[i + 1]))
                i += 1
            elif a == "--time":
                timed = True
            else:
                mode = None
                break
            i += 1
    except ValueError:
        mode = None
    if mode is None or (timed and mode != "--app") or (expect is not None and mode != "--from-dump"):
        sys.stdout.write(__doc__ + "\n")
        return 2
    if ref.switches_set():
        return cannot("%s is set in the environment; the decided rule has no switch of layout_ref.py set (unset it)"
                      % ", ".join(ref.switches_set()))
    try:
        boards = load_boards(only)
    except (OSError, ValueError) as ex:
        return cannot(str(ex))
    if mode == "--write-digests":
        if only or widths != WIDTHS:
            return cannot("--write-digests writes every line: no --only, no --widths")
        return write_digests(boards, widths, jobs)
    if mode == "--validity":
        fails, n = validity(boards, widths, jobs)
        return report(fails, "VALIDITY", n)
    if mode == "--from-dump":
        if not os.path.isfile(dump):
            return cannot("no file %s" % dump)
        return report(from_dump(dump, expect), "DUMP")
    if mode == "--app":
        if not os.path.isfile(app) or not os.access(app, os.X_OK):
            return cannot("no build at %s" % app)
        if not has_hook(app):
            return cannot("the build at %s has no placement hook (the name %s is not in the file); it was not started"
                          % (app, HOOK_NAME.decode()))
    tmp = tempfile.mkdtemp(prefix="board-layout-")
    try:
        if mode == "--self":
            return report(self_check(boards, widths, tmp, jobs), "SELF")
        hook = Hook([app])
        why, err = probe(hook)
        if why:
            return cannot(why)
        if timed:
            return report(([err] if err else []) + timing(hook, tmp), "TIME")
        try:
            fails = ([err] if err else []) + check(hook, boards, widths, tmp, jobs)
        except NoAnswer as ex:
            return report(["stopped at the first run without an answer: %s" % ex], "CHECK")
        return report(fails, "CHECK", len(boards) * len(STATES) * len(widths))
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
