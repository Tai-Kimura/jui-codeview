#!/usr/bin/env python3
"""The chat panel's tests (docs/verify/12-chat.md section 8).

    python3 tools/run-chat.py [case ...]        the fake viz's two self-tests, then every case (or the named ones)
    python3 tools/run-chat.py --stills [--appearance light]

Only a fake viz (tools/fake_viz.py) and throwaway repositories under build/chat/ are used: nothing is sent to a real
viz or session, no pasteboard is read or written, and the viewer starts nothing (12 8.1). The viewer runs with HOME
(and CFFIXED_USER_HOME, which NSHomeDirectory follows) set to the case's own folder, so no file of the person's home
is read or written either. No fixed waits: the viewer's lines are read with a deadline (run-actions.py's Lines), and
the fake's delivery and reply move with its GET count.

Each case prints "CHAT CHECK OK <case>" or "CHAT CHECK FAIL <case>: …"; "CHAT ALL OK" at the end when all passed.
"""
from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import os
import re
import shutil
import signal
import struct
import subprocess
import sys
import time
import urllib.parse
from datetime import datetime, timedelta, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True        # importing run-actions.py leaves no __pycache__ under tools/
_spec = importlib.util.spec_from_file_location("run_actions", HERE / "run-actions.py")
RA = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(RA)

ROOT, APP, FAKE = RA.ROOT, RA.APP, RA.FAKE
BUILD = ROOT / "build" / "chat"
FIX = ROOT / "tools" / "fixtures" / "chat"
CASES_FILES = [ROOT / "tools" / "fixtures" / "actions" / n for n in ("review_send_cases.json", "chat_send_cases.json")]
PROJECT, SID, SID2 = RA.PROJECT, RA.SID, RA.SID2
SID3 = "33333333-3333-4333-8333-333333333333"
SID_WT = "55555555-5555-4555-8555-555555555555"
SID_ENDED = "66666666-6666-4666-8666-666666666666"
SID_NORELAY = "77777777-7777-4777-8777-777777777777"
SID_B = "88888888-8888-4888-8888-888888888888"
SID_FACTORY = "99999999-9999-4999-8999-999999999999"
WAIT = 120          # a run's deadline (s)
SID_X = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
SID_Y = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"
ALARMS: list[str] = []          # lines that make the case red whatever it checks (12 8.1)
ALARM_LINES = ("VERIFY timeout", "CHAT step unknown", "DRIVER TIMEOUT",
               "CHAT no ", "VERIFY no ", "FOLLOW no ")      # a step's button, item, project, part or row was not there, and the step went on

# --- helpers ---

def note_pid(p: subprocess.Popen) -> None:
    """every PID started goes to build/pids.txt, as run-actions.py does"""
    with open(ROOT / "build" / "pids.txt", "a", encoding="utf-8") as f:
        f.write(f"{p.pid}\n")


def sha8(s: str) -> str:
    return hashlib.sha256(s.encode("utf-8")).hexdigest()[:8]


def home_of(c) -> Path:
    """the viewer's HOME for the case: next to its folder, not in it (the scenario's gate is shut when the home is in
    the sandbox, 05 11 3), and never the person's own"""
    return c.dir.parent / (c.name + "-home")


def prepare(name: str, repo: bool = True) -> "RA.Ctx":
    c = RA.Ctx(name, base=BUILD)
    shutil.rmtree(c.dir, ignore_errors=True)
    shutil.rmtree(home_of(c), ignore_errors=True)
    for d in ("vizhome", "transcripts", "state"):
        (c.dir / d).mkdir(parents=True)
    home_of(c).mkdir(parents=True)
    if repo:
        RA.make_repo(c)
    return c


def move_repo(c, to: Path) -> None:
    """the case's repository moved to another folder (a deep one, one with other characters): the project is there"""
    shutil.move(str(c.repo), str(to))
    c.repo = to
    c.open = to
    c.git("worktree", "repair", cwd=to)                 # the worktree wt and the repository find each other again


def start_fake(c, mode: str, snapshot: Path, extra: list[str] | None = None) -> subprocess.Popen:
    """12 8.4: run-actions.py's start_fake with --deliver-after 0 and the chat's options"""
    p = subprocess.Popen([sys.executable, str(FAKE), "--dir", str(c.dir), "--mode", mode, "--snapshot", str(snapshot),
                          "--transcripts", str(c.dir / "transcripts"), "--deliver-after", "0", *(extra or [])],
                         stdout=subprocess.PIPE, env=RA.base_env())
    note_pid(p)
    rd = RA.Lines(p)
    deadline = time.time() + 10
    while True:
        line = rd.next(deadline)
        if line is None or (line == "" and rd.eof):
            break
        m = re.fullmatch(r"FAKE port=(\d+)", line.strip())
        if m:
            c.port = int(m.group(1))
            return p
    RA.stop(p)
    raise RuntimeError("the fake viz did not start")


def run_app(c, scenario: str, args: list[str], state_dir: bool = True, project: bool = True, on_pause=None,
            extra_env: dict | None = None, suffix: str = "", transcripts: bool = True) -> tuple[list[str], bool]:
    """12 8.4: no sleep. PAUSE <name> calls on_pause and SIGUSR2 lets the viewer go on; STATE (a still) goes on at once."""
    home = home_of(c)
    env = {**RA.base_env(), "TZ": "Asia/Tokyo", "JUI_VIZ_HOME": str(c.vizhome), "GIT_CONFIG_GLOBAL": str(c.dir / "gitconfig"),
           "GIT_CONFIG_SYSTEM": "/dev/null", "HOME": str(home), "CFFIXED_USER_HOME": str(home)}
    env.update(extra_env or {})
    env = {k: v for k, v in env.items() if v is not None}          # extra_env's None: the variable left out (T-RC e)
    argv = [str(APP), "--scenario", scenario, "--scenario-config", str(c.dir / "scenario.json"),
            *(["--state-dir", str(c.dir / "state")] if state_dir else []),
            *(["--transcripts-dir", str(c.dir / "transcripts")] if transcripts else []), *(["--project", PROJECT] if project else []), *args, str(c.open)]
    out = open(c.dir / f"stdout{suffix}.txt", "w", encoding="utf-8")
    err = open(c.dir / f"stderr{suffix}.txt", "w", encoding="utf-8")
    p = subprocess.Popen(argv, env=env, stdout=subprocess.PIPE, stderr=err)
    note_pid(p)
    lines: list[str] = []
    rd = RA.Lines(p)
    deadline = time.time() + WAIT
    try:
        while True:
            line = rd.next(deadline)
            if line is None:
                lines.append("DRIVER TIMEOUT: no READY")
                ALARMS.append(f"{c.name}: DRIVER TIMEOUT: no READY")
                break
            if line == "" and rd.eof:
                ALARMS.append(f"{c.name}: the viewer ended before READY")       # 12 8.1: a crash is red
                break
            lines.append(line); out.write(line + "\n"); out.flush()
            if line.startswith(ALARM_LINES):
                ALARMS.append(f"{c.name}: {line}")
            if line.startswith("CHAT ns state=") and ns_tips(line) is not None:
                ALARMS.append(f"{c.name}: the box's tooltips differ: {ns_tips(line)}")      # 12 8.2 (the review of 6d)
            if line.startswith("PAUSE "):
                if on_pause:
                    on_pause(line[6:], lines)
                p.send_signal(signal.SIGUSR2)
            if line.startswith("STATE "):
                p.send_signal(signal.SIGUSR2)
            if line.startswith("READY"):
                break
    finally:
        stopped = RA.stop(p)
        end = time.time() + 2
        while True:
            line = rd.next(end)
            if line is None or (line == "" and rd.eof):
                break
            out.write(line + "\n")
        out.close(); err.close()
    return lines, stopped


def ns_tips(line: str) -> tuple | None:
    """3.3: the band line's two tooltips (the plate's and the text's): None when they are the same"""
    i = line.find(" boxTip=")
    if i < 0:
        return ("no boxTip", line[:80])
    try:
        bt, j = json.JSONDecoder().raw_decode(line, i + len(" boxTip="))
        if not line.startswith(" tip=", j):
            return ("no tip after boxTip", line[:80])
        t = json.loads(line[j + len(" tip="):])
    except ValueError:
        return ("unreadable", line[:80])
    return None if bt == t else (bt, t)


def transcript(c, sid: str = SID, cwd: Path | None = None) -> Path:
    """the session's transcript as fake_viz writes it (transcript_dir_name of its cwd)"""
    d = "".join(ch if ch.isascii() and ch.isalnum() else "-" for ch in str(cwd or c.repo))
    return c.dir / "transcripts" / d / (sid + ".jsonl")


def append_records(path: Path, recs: list[str]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "a", encoding="utf-8") as f:
        f.write("\n".join(recs) + "\n")


def set_status(snap: Path, sid: str, status: str, **kw) -> None:
    j = json.loads(snap.read_text(encoding="utf-8"))
    for s in j["slices"]["sessions"]:
        if s["id"] == sid:
            s["status"] = status
            s.update(kw)
    snap.write_text(json.dumps(j, ensure_ascii=False), encoding="utf-8")


def config(c, scenario: str, steps: list, **kw) -> None:
    body = {"sandbox": str(c.dir), "steps": steps, **kw}
    (c.dir / "scenario.json").write_text(json.dumps({"project": PROJECT, scenario: body}, ensure_ascii=False), encoding="utf-8")


def session(sid=SID, **kw) -> dict:
    s = RA.session(sid)
    s.update(kw)
    return s


def snapshot(c, sessions: list[dict], projects: list[dict] | None = None, agents: list[dict] | None = None) -> Path:
    """the fake viz's snapshot: its projects (A only when none), sessions (cwd A's when none) and agents (I6: the main
    agents' targets, the agents waiting)"""
    for s in sessions:
        s.setdefault("cwd", str(c.repo))
    snap = c.dir / "snapshot.json"
    ps = projects or [{"id": PROJECT, "name": "cv-actions/", "displayRoot": str(c.repo), "jsonui": True, "order": 0}]
    snap.write_text(json.dumps({"rev": 1, "slices": {"projects": ps, "sessions": sessions, "agents": agents or []}}, ensure_ascii=False),
                    encoding="utf-8")
    return snap


def field(line: str, k: str) -> str | None:
    m = re.search(r"(?:^| )" + re.escape(k) + r"=(\S*)", line)
    return m.group(1) if m else None


def json_tail(line: str, k: str = "json"):
    i = line.find(" " + k + "=")
    return json.loads(line[i + len(k) + 2:]) if i >= 0 else None


def find(lines: list[str], prefix: str) -> list[str]:
    return [x for x in lines if x.startswith(prefix)]


def posts(c, path: str = "/api/review/send") -> list[dict]:
    return [r for r in RA.requests(c) if r.get("method") == "POST" and r.get("path") == path]


def rect(s: str) -> list[float]:
    return [float(x) for x in s.split(",")]


def text_of(lines: list[str]) -> str | None:
    t = find(lines, "CHAT text ")
    return json_tail(t[-1]) if t else None


def need(problems: list[str], ok: bool, what: str) -> None:
    if not ok:
        problems.append(what)


def ordered(problems: list[str], lines: list[str], expect: list[str], vals: dict | None = None) -> None:
    problems += [f"missing: {m}" for m in RA.match_in_order(lines, expect, vals or {})]

# --- the cases: VCHATTEXT (8.5) ---

CASES: dict = {}


def case(*names):
    def reg(f):
        CASES[names[0]] = (f, names)
        return f
    return reg


def prefs_reader(c, seen: list):
    """on PAUSE: what prefs.json says about chatHeight now ("-" when the key or the file is not there)"""
    def on_pause(name, so_far):
        f = c.dir / "state" / "prefs.json"
        try:
            v = json.loads(f.read_text(encoding="utf-8")).get("chatHeight", "-")
        except (OSError, ValueError):
            v = "-"
        seen.append(f"{name}={v}")
    return on_pause


# the keys a case sends (12 5, T-KY): the characters and the key code of each named key
KEYS = {"return": ("\r", 36), "kpenter": ("\u0003", 76), "escape": ("\u001b", 53), "space": (" ", 49), "tab": ("\t", 48),
        "up": ("\uf700", 126), "down": ("\uf701", 125), "left": ("\uf702", 123), "right": ("\uf703", 124),
        "home": ("\uf729", 115), "end": ("\uf72b", 119)}


def key(name: str, ch: str | None = None, code: int = 0, mods: list | None = None, rep: bool = False) -> dict:
    """the step key: a character with its key code, or the named key (KEYS) the name says ("ky<n>-[<mods>+]<key>[-…]");
    the line CHAT key <name> follows it"""
    if ch is None:
        ch, code = KEYS[name.split("-")[1].split("+")[-1]]
    s = {"do": "key", "name": name, "ch": ch, "code": code, "mods": mods or []}
    if rep:
        s["repeat"] = True
    return s


@case("T-UI-1", "T-UI-2", "T-UI-3")
def ui_open(problems):
    c = prepare("ui-open")
    config(c, "VCHATTEXT", [{"do": "ui"}, key("C", "C", 8, ["shift"]), {"do": "ui"},
                            {"do": "drag", "by": -1000}, {"do": "ui"}, {"do": "pause", "name": "up"},
                            {"do": "drag", "by": 1000}, {"do": "ui"}, {"do": "pause", "name": "down"},
                            {"do": "dragEnd"}, {"do": "pause", "name": "end"}])
    seen: list[str] = []
    lines, stopped = run_app(c, "VCHATTEXT", ["--no-viz", "--no-actions"], on_pause=prefs_reader(c, seen),
                             extra_env={"SHOT_PROTOCOL": "1"})
    ui = find(lines, "CHATUI ")
    need(problems, stopped, "the viewer did not stop on SIGTERM")
    if len(ui) < 4:
        problems.append(f"CHATUI lines: {len(ui)}"); return c
    closed, opened, up, down = ui[:4]
    sx, sy, sw, sh = rect(field(closed, "split"))
    H = rect(field(closed, "chat"))[1] + 22          # closed: the panel is 0 high at R - 22
    need(problems, field(closed, "open") == "0" and (sx, sy) == (0, 38) and sh == H - 60, f"T-UI-1: {closed} (R={H})")
    h = float(field(opened, "h"))
    ox, oy, ow, oh = rect(field(opened, "split"))
    cx, cy, cw, ch = rect(field(opened, "chat"))
    need(problems, field(opened, "open") == "1" and h == 300 and field(opened, "focus") == "chat", f"T-UI-2: {opened}")
    need(problems, oh == H - 360 and cy == H - 322 and ch == 300, f"T-UI-2 frames: {opened} (H={H})")
    need(problems, abs(float(field(up, "h")) - round(0.6 * H, 1)) < 1.01, f"T-UI-3 up: {up} (0.6R={0.6 * H})")
    need(problems, float(field(down, "h")) == 200, f"T-UI-3 down: {down}")
    need(problems, seen == ["up=-", "down=-", "end=200"], f"T-UI-3 prefs.json only at mouseUp: {seen}")
    return c


@case("T-UI-4")
def ui_again(problems):
    c = prepare("ui-again")
    (c.dir / "state" / "prefs.json").write_text(json.dumps({"format": "jui-codeview-prefs", "version": 1, "chatHeight": 222}) + "\n")
    config(c, "VCHATTEXT", [{"do": "prefs"}, {"do": "open"}, {"do": "ui"}])
    lines, _ = run_app(c, "VCHATTEXT", ["--no-viz", "--no-actions"])
    ordered(problems, lines, ["PREFS readAs=ok chatHeight=222", "CHATUI open=1 h=222 …"])
    c2 = prepare("ui-again-170")
    (c2.dir / "state" / "prefs.json").write_text(json.dumps({"format": "jui-codeview-prefs", "version": 1, "chatHeight": 170}) + "\n")
    config(c2, "VCHATTEXT", [{"do": "prefs"}, {"do": "open"}, {"do": "ui"}])
    l2, _ = run_app(c2, "VCHATTEXT", ["--no-viz", "--no-actions"])
    ordered(problems, l2, ["PREFS readAs=ok chatHeight=170", "CHATUI open=1 h=200 …"])
    return c


@case("T-UI-5")
def ui_broken(problems):
    c = prepare("ui-broken")
    pf = c.dir / "state" / "prefs.json"
    pf.write_bytes(b'{"format": "jui-codeview-prefs", "version": 1, "chatHeight": 2')
    before = pf.read_bytes()
    config(c, "VCHATTEXT", [{"do": "prefs"}, {"do": "open"}, {"do": "ui"}, {"do": "drag", "by": 100}, {"do": "dragEnd"}])
    lines, _ = run_app(c, "VCHATTEXT", ["--no-viz", "--no-actions"])
    ordered(problems, lines, ["PREFS readAs=unreadable chatHeight=-", "CHATUI open=1 h=300 …"])
    need(problems, pf.read_bytes() == before, "T-UI-5: prefs.json changed")
    return c


@case("T-UI-6")
def ui_off(problems):
    c = prepare("ui-off")
    config(c, "VCHATTEXT", [{"do": "prefs"}, {"do": "open"}, {"do": "drag", "by": 100}, {"do": "dragEnd"}])
    lines, _ = run_app(c, "VCHATTEXT", ["--no-viz", "--no-actions"], state_dir=False)
    ordered(problems, lines, ["PREFS readAs=off chatHeight=-"])
    written = [str(p.relative_to(home_of(c))) for p in home_of(c).rglob("*") if p.is_file()]
    need(problems, not written, f"T-UI-6 wrote {written}")
    return c


@case("T-UI-7")
def ui_lists(problems):
    c = prepare("ui-lists")
    steps = [{"do": "lists"}, {"do": "open"}, {"do": "lists"}, {"do": "window", "w": 900, "h": 532}, {"do": "lists"},
             {"do": "listKeep", "w": 1000, "h": 640}, {"do": "close"}, {"do": "lists"}]
    config(c, "VCHATTEXT", steps)
    lines, _ = run_app(c, "VCHATTEXT", ["--no-viz", "--no-actions"])
    ls = find(lines, "CHAT list ")
    need(problems, len(ls) == 4 * 3 + 1 and "kept=1" in ls[9] and field(ls[9], "bottom") == field(ls[9], "limit"),
         f"T-UI-7: {len(ls)} list lines, kept: {ls[9] if len(ls) > 9 else '-'}")
    for x in ls:
        top, bottom, limit = float(field(x, "top")), float(field(x, "bottom")), float(field(x, "limit"))
        need(problems, top >= 52 and bottom <= limit, f"T-UI-7: {x}")
    # closed: the frame as before the panel (h = rows * 24 + 76 at most 12 rows, y = R - 22 - h - 16)
    for x in ls[:3] + ls[-3:]:
        rows, top, R = int(field(x, "rows")), float(field(x, "top")), float(field(x, "root"))
        h = min(rows, 12) * 24 + 76
        if R >= 454:
            need(problems, top == R - 22 - h - 16, f"T-UI-7 closed differs: {x}")
    return c


def rects(line: str) -> dict:
    out = {}
    for k in ("label", "popup", "chip", "boxHead", "box", "input", "notice", "reason", "send", "cannedScroll",
              "image", "images", "imageLine"):         # J2: the image button, the images' row and its one-line form
        v = field(line, k)
        out[k] = None if v in (None, "-") else rect(v)
    return out


@case("T-UI-9")
def ui_layout(problems):
    c = prepare("ui-layout")
    (c.repo / "config").mkdir(exist_ok=True)
    (c.repo / "config" / "credentials.json").write_text("{}\n", encoding="utf-8")
    c.git("add", "-A"); c.git("commit", "-q", "-m", "a secret")
    config(c, "VCHATTEXT", [{"do": "open"}, {"do": "drag", "by": 1000}, {"do": "layout"},
                            {"do": "file", "rel": "config/credentials.json", "from": 1, "to": 1}, {"do": "layout"},
                            {"do": "drag", "by": -100}, {"do": "preview"}, {"do": "layout"}])
    lines, _ = run_app(c, "VCHATTEXT", ["--no-viz", "--no-actions"])
    ls = find(lines, "CHAT layout ")
    if len(ls) != 3:
        problems.append(f"T-UI-9: {len(ls)} layout lines"); return c
    # the first tab at launch has no file line: no notice (2.1, 6); a notice shown is one line at least
    for n, (x, h, notice, box) in enumerate(zip(ls, (200, 200, 300), (False, True, True), (False, False, True))):
        r, line = rects(x), float(field(x, "line"))
        need(problems, float(field(x, "h")) == h, f"T-UI-9 {n} h: {x}")
        shown = {k: v for k, v in r.items() if v is not None and k != "cannedScroll"}
        for k, v in shown.items():
            need(problems, v[1] >= 36 and v[1] + v[3] <= h, f"T-UI-9 {n} {k} outside the panel: {v}")
        ks = [k for k in shown if k != "label"]
        for i, a in enumerate(ks):
            for b in ks[i + 1:]:
                A, B = shown[a], shown[b]
                if A[0] < B[0] + B[2] and B[0] < A[0] + A[2] and A[1] < B[1] + B[3] and B[1] < A[1] + A[3]:
                    problems.append(f"T-UI-9 {n} {a} overlaps {b}: {A} {B}")
        inp = r["input"]
        need(problems, inp is not None and inp[3] >= 28, f"T-UI-9 {n} input: {inp}")
        below = [v[1] for k, v in shown.items() if k in ("notice", "reason", "send", "image")]
        need(problems, inp is not None and below and inp[1] + inp[3] + 4 <= min(below), f"T-UI-9 {n} input bottom: {inp} {below}")
        need(problems, (r["notice"] is not None) == notice and (r["notice"] is None or r["notice"][3] >= line),
             f"T-UI-9 {n} notice: {r['notice']} {json_tail(x)!r}")
        need(problems, (r["box"] is not None) == box, f"T-UI-9 {n} box: {r['box']}")
        need(problems, field(x, "inDoc") == "1" and int(field(x, "canned")) > 0, f"T-UI-9 {n} canned: {x}")
    return c


@case("T-UI-8")
def ui_heads(problems):
    c, lines, _ = chat_run("ui-heads", sessions=[session(SID), session(SID2)],
                           steps=[{"do": "open"}, {"do": "targets"}, {"do": "heads"}, {"do": "target", "id": SID}, {"do": "heads"}])
    hs = [json_tail(x) for x in find(lines, "CHAT head convo ")]
    need(problems, len(hs) == 2 and hs[0] == "やりとり" and re.fullmatch(r"やりとり（.+）", hs[1] or "") is not None, f"T-UI-8: {hs}")
    return c


@case("T-CX-1")
def cx_code(problems):
    c = prepare("cx-code")
    config(c, "VCHATTEXT", [{"do": "open"}, {"do": "file", "rel": "web/src/RegisterViewModel.ts", "from": 5, "to": 11},
                            {"do": "ctx"}, {"do": "build", "canned": 1}])
    lines, _ = run_app(c, "VCHATTEXT", ["--no-viz", "--no-actions"])
    want = (FIX / "code-5-11.txt").read_text(encoding="utf-8").replace("{ROOT}", str(c.repo.resolve()))
    got = text_of(lines)
    need(problems, got == want, f"T-CX-1 text: {got!r}")
    ordered(problems, lines, ["CHAT ctx kind=code files=1 hidden=0 drop=- …"])
    return c


def verify_fixture(c) -> dict:
    out = c.dir / "vf"
    p = subprocess.run([sys.executable, str(ROOT / "tools" / "verify-fixture.py"), str(out), "--case", "all"],
                       capture_output=True, text=True, env=RA.base_env())
    if p.returncode != 0:
        raise RuntimeError("verify-fixture.py: " + p.stderr.strip()[-300:])
    f = dict(x.split("=", 1) for x in p.stdout.splitlines() if "=" in x)
    return f


def board_run(c, steps: list, f: dict | None = None) -> list[str]:
    f = f or verify_fixture(c)
    cfg = json.loads(Path(f["scenario"]).read_text(encoding="utf-8"))
    cfg["VCHATTEXT"] = {"steps": steps}
    (c.dir / "scenario.json").write_text(json.dumps(cfg, ensure_ascii=False), encoding="utf-8")
    c.open = Path(f["repo"])
    c.vals["repo"] = str(Path(f["repo"]).resolve())
    lines, _ = run_app(c, "VCHATTEXT", ["--no-viz", "--no-actions", "--verify-dir", f["verify"], "--results-dir", f["results"]],
                       project=False)
    return lines


@case("T-CX-2", "T-CX-3", "T-CX-4")
def cx_board(problems):
    c = prepare("cx-board", repo=False)
    lines = board_run(c, [{"do": "open"}, {"do": "board"}, {"do": "part", "name": "onSubmit"}, {"do": "ctx"},
                          {"do": "text", "s": "この分岐が増えた理由を教えて"}, {"do": "build", "canned": 0},
                          {"do": "part", "name": "register.json"}, {"do": "ctx"},          # the screen's part (its layout file)
                          {"do": "part", "name": "POST /members"}, {"do": "ctx"},
                          {"do": "partPage", "name": "onSubmit", "row": "3"}, {"do": "ctx"}, {"do": "build", "canned": 0}])
    ctx = find(lines, "CHAT ctx ")
    if len(ctx) < 4:
        problems.append(f"CHAT ctx lines: {len(ctx)}"); return c
    need(problems, field(ctx[0], "kind") == "part" and field(ctx[0], "files") == "3" and field(ctx[0], "hidden") == "0", f"T-CX-2: {ctx[0]}")
    texts = find(lines, "CHAT text ")
    want = (FIX / "part-onSubmit.txt").read_text(encoding="utf-8").replace("{ROOT}", c.vals["repo"])
    need(problems, bool(texts) and json_tail(texts[0]) == want, f"T-CX-2 text: {json_tail(texts[0]) if texts else None!r}")
    need(problems, field(ctx[1], "hidden") == "0" and field(ctx[2], "hidden") == "0" and "register.json" in json_tail(ctx[1], "summary")
         and "POST /members" in json_tail(ctx[2], "summary"), f"T-CX-4: {ctx[1]} / {ctx[2]}")
    row = json_tail(texts[-1]) if len(texts) > 1 else ""
    need(problems, field(ctx[3], "hidden") == "0" and ".spec.json の " in row and "- 部品: onSubmit" in row, f"T-CX-3: {ctx[3]} {row!r}")
    return c


@case("T-CX-5")
def cx_spec_item(problems):
    c = prepare("cx-spec", repo=False)
    lines = board_run(c, [{"do": "open"}, {"do": "specItem", "title": "onSubmit"}, {"do": "ctx"}, {"do": "text", "s": "x"},
                          {"do": "build", "canned": 0}])
    ordered(problems, lines, ["CHAT ctx kind=specItem files=1 hidden=0 drop=- …"])
    t = text_of(lines) or ""
    need(problems, "- ファイル: docs/screens/json/register.spec.json の " in t and "- spec の項目: onSubmit（method）" in t, f"T-CX-5: {t!r}")
    return c


@case("T-CX-6", "T-CX-7")
def cx_drops(problems):
    c = prepare("cx-drops")
    (c.repo / "config").mkdir(exist_ok=True)
    (c.repo / "config" / "credentials.json").write_text("{}\n", encoding="utf-8")      # isSecretPath: "credentials" in the name
    (c.repo / "web" / "src" / "a b.ts").write_text("export {}\n", encoding="utf-8")
    (c.repo / ".env").write_text("A=1\n", encoding="utf-8")
    (c.repo / "web" / "src" / "settings.ts").symlink_to("../../.env")
    c.git("add", "-A"); c.git("commit", "-q", "-m", "more files")
    config(c, "VCHATTEXT", [{"do": "open"}, {"do": "file", "rel": "config/credentials.json", "from": 1, "to": 1}, {"do": "ctx"}, {"do": "heads"},
                            {"do": "text", "s": "x"}, {"do": "build", "canned": 0},
                            {"do": "file", "rel": "web/src/a b.ts", "from": 1, "to": 1}, {"do": "ctx"}, {"do": "heads"},
                            {"do": "file", "rel": "web/src/settings.ts", "from": 1, "to": 1}, {"do": "ctx"}])
    lines, _ = run_app(c, "VCHATTEXT", ["--no-viz", "--no-actions"])
    ordered(problems, lines, ["CHAT ctx kind=code files=0 hidden=0 drop=secret …", "CHAT head canned json=\"よく使う文（選択なし）· 押すとすぐ送る\"",
                              "CHAT ctx kind=code files=0 hidden=0 drop=badname …", "CHAT head canned json=\"よく使う文（選択なし）· 押すとすぐ送る\"",
                              "CHAT ctx kind=code files=0 hidden=0 drop=secret …"])
    need(problems, "- ファイル:" not in (text_of(lines) or "- ファイル:"), "T-CX-6: a file line was attached")
    return c


OPEN_NOTE = "変更の後のファイルがあるチェックアウトが無いので、開いているチェックアウトの場所を添えた（行の番号が合わないことがある）"
BADROOT_NOTE = "リポジトリのフォルダのパスに使えない文字があるので、場所を添えない"
OTHER_NOTE = "別のプロジェクトのタブなので、ファイルの場所を添えない"
CHANGE_OUT_NOTE = "変更のリポジトリの外のファイルなので、ファイルの行を添えない"
NS_HOME = "このプロジェクトのフォルダはホームか、それより上のフォルダなので、新しいセッションのコマンドは出さない"
NS_UNSURE = "フォルダを確かめられない"
NS_HOME_ITEM = "ホームか、それより上のフォルダでは出さない"         # the list's item (6c)
NS_BAD = "viz から届いたコマンドに使えない文字が入っているので、出さない"
NS_OTHER_ROOT = "viz が返したフォルダがこのプロジェクトのフォルダと違うので、コマンドは出さない"
GITCONFIG = ("[user]\n\tname = cv-test\n\temail = cv-test@example.invalid\n[commit]\n\tgpgsign = false\n"
             "[init]\n\tdefaultBranch = main\n[protocol \"file\"]\n\tallow = always\n")


def notices_of(lines: list[str]) -> list[list[str]]:
    return [json.loads(x[x.index(" json=") + 6:]) for x in find(lines, "CHAT notices ")]


def texts_of(lines: list[str]) -> list[str]:
    return [json_tail(x) for x in find(lines, "CHAT text ")]


def gone_branch(c, name: str = "feat/gone") -> None:
    """a branch with a commit of its own that no checkout has (12 2.1 (3))"""
    tmp = c.dir / "tmp-wt"
    c.git("worktree", "add", "-q", "-b", name, str(tmp), "main")
    with open(tmp / "README.md", "a", encoding="utf-8") as f:
        f.write("gone\n")
    c.git("add", "-A", cwd=tmp); c.git("commit", "-q", "-m", "a branch no checkout has", cwd=tmp)
    c.git("worktree", "remove", "--force", str(tmp))


def change_steps(branch: str, rel: str, line: int = 1, **kw) -> list:
    return [{"do": "changeFile", "branch": branch, "rel": rel, "line": line, **kw}, {"do": "ctx"}, {"do": "notices"},
            {"do": "text", "s": "x"}, {"do": "build", "canned": 0}]


@case("T-CX-9")
def cx_checkout_wt(problems):
    # 2.1 (2): the branch at its tip in another worktree: that worktree, no notice
    c = prepare("cx-wt")
    config(c, "VCHATTEXT", [{"do": "open"}] + change_steps("feat/register-409", "web/src/RegisterViewModel.ts", 5))
    lines, _ = run_app(c, "VCHATTEXT", ["--no-viz", "--no-actions"])
    ts = texts_of(lines)
    need(problems, len(ts) == 1 and f"- リポジトリ: {c.wt.resolve()}\n- ファイル: web/src/RegisterViewModel.ts" in ts[0], f"T-CX-9 text {ts!r}")
    need(problems, notices_of(lines) == [[]], f"T-CX-9 notices {notices_of(lines)}")
    return c


@case("T-CX-10")
def cx_checkout_none(problems):
    # 2.1 (3): no checkout has the branch: the open checkout and the notice
    c = prepare("cx-none")
    gone_branch(c)
    config(c, "VCHATTEXT", [{"do": "open"}] + change_steps("feat/gone", "README.md", 1))
    lines, _ = run_app(c, "VCHATTEXT", ["--no-viz", "--no-actions"])
    ts = texts_of(lines)
    need(problems, len(ts) == 1 and f"- リポジトリ: {c.repo.resolve()}\n- ファイル: README.md" in ts[0], f"T-CX-10 text {ts!r}")
    need(problems, notices_of(lines) == [[OPEN_NOTE]], f"T-CX-10 notices {notices_of(lines)}")
    return c


def add_submodule(c, top: Path) -> Path:
    """a submodule s (with web/a.ts) added to the repository at top; its folder in top"""
    (c.dir / "gitconfig").write_text(GITCONFIG, encoding="utf-8")
    src = c.dir / "s-src"
    src.mkdir()
    c.git("init", "-q", "-b", "main", cwd=src)
    (src / "web").mkdir()
    (src / "web" / "a.ts").write_text("export const a = 1;\nexport const b = 2;\nexport const c = 3;\n", encoding="utf-8")
    c.git("add", "-A", cwd=src); c.git("commit", "-q", "-m", "s", cwd=src)
    c.git("submodule", "add", "-q", str(src.resolve()), "s", cwd=top)
    c.git("add", "-A", cwd=top); c.git("commit", "-q", "-m", "the submodule s", cwd=top)
    return top / "s"


def sub_repo(c) -> Path:
    """T-CX-11, T-CX-15: a top repository (README.md) with the submodule s"""
    (c.dir / "gitconfig").write_text(GITCONFIG, encoding="utf-8")
    c.repo.mkdir()
    c.git("init", "-q", "-b", "main")
    (c.repo / "README.md").write_text("# top\n", encoding="utf-8")
    c.git("add", "-A"); c.git("commit", "-q", "-m", "top")
    return add_submodule(c, c.repo)


@case("T-CX-11")
def cx_submodule(problems):
    # 2.1: a submodule's change from (1) (the uncommitted edit of its linked worktree) and (2) (its branch there):
    # rel without the submodule's prefix
    c = prepare("cx-sub", repo=False)
    s, swt = sub_repo(c), c.dir / "s-wt"
    c.git("worktree", "add", "-q", "-b", "feat/s-wt", str(swt), "main", cwd=s)
    (swt / "web" / "a.ts").write_text("export const a = 1;\nexport const b = 22;\nexport const c = 3;\n", encoding="utf-8")
    c.git("add", "-A", cwd=swt); c.git("commit", "-q", "-m", "b", cwd=swt)
    (swt / "web" / "a.ts").write_text("export const a = 1;\nexport const b = 22;\nexport const c = 33;\n", encoding="utf-8")
    config(c, "VCHATTEXT", [{"do": "open"}] + change_steps("feat/s-wt", "s/web/a.ts", 2, repo="s")
           + change_steps("", "s/web/a.ts", 3, repo="s", kind="uncommitted", dirName="s-wt"))
    lines, _ = run_app(c, "VCHATTEXT", ["--no-viz", "--no-actions"])
    ts = texts_of(lines)
    want = f"- リポジトリ: {swt.resolve()}\n- ファイル: web/a.ts の "
    need(problems, len(ts) == 2 and all(want in t for t in ts), f"T-CX-11 text {ts!r}")
    need(problems, notices_of(lines) == [[], []], f"T-CX-11 notices {notices_of(lines)}")
    return c


@case("T-CX-12")
def cx_badroot(problems):
    # 2.1: a space in the repository's folder name: the badroot notice only (no (3) notice), nothing attached
    c = prepare("cx-badroot", repo=False)
    c.repo = c.dir / "my repo"
    c.open = c.repo
    RA.make_repo(c)
    gone_branch(c)
    config(c, "VCHATTEXT", [{"do": "open"}, {"do": "file", "rel": "README.md", "from": 1, "to": 1}, {"do": "ctx"}, {"do": "notices"},
                            {"do": "text", "s": "x"}, {"do": "build", "canned": 0}] + change_steps("feat/gone", "README.md", 1))
    lines, _ = run_app(c, "VCHATTEXT", ["--no-viz", "--no-actions"])
    ctx = find(lines, "CHAT ctx ")
    need(problems, len(ctx) == 2 and all(field(x, "drop") == "badroot" and field(x, "files") == "0" for x in ctx), f"T-CX-12 ctx {ctx}")
    need(problems, notices_of(lines) == [[BADROOT_NOTE], [BADROOT_NOTE]], f"T-CX-12 notices {notices_of(lines)}")
    need(problems, texts_of(lines) == ["x", "x"], f"T-CX-12 text {texts_of(lines)!r}")
    return c


@case("T-CX-13")
def cx_board_change(problems):
    # 2.1: a board opened from a change (d.vChange) goes through (1)→(2)→(3) too: here (2), the branch's worktree
    c = prepare("cx-board-change", repo=False)
    f = verify_fixture(c)
    (c.dir / "gitconfig").write_text(GITCONFIG, encoding="utf-8")
    c.repo = Path(f["repo"])
    wt = c.dir / "wt-board"
    c.git("worktree", "add", "-q", "-b", "feat/board", str(wt), "main")
    with open(wt / "README.md", "a", encoding="utf-8") as fh:
        fh.write("board\n")
    c.git("add", "-A", cwd=wt); c.git("commit", "-q", "-m", "a change for the board", cwd=wt)
    lines = board_run(c, [{"do": "open"}, {"do": "board"}, {"do": "boardChange", "branch": "feat/board"}, {"do": "part", "name": "onSubmit"},
                          {"do": "ctx"}, {"do": "notices"}, {"do": "text", "s": "x"}, {"do": "build", "canned": 0}], f=f)
    ts = texts_of(lines)
    need(problems, len(ts) == 1 and f"- リポジトリ: {wt.resolve()}\n- ファイル: " in ts[0] and "- 部品: onSubmit" in ts[0], f"T-CX-13 text {ts!r}")
    need(problems, notices_of(lines) == [[]], f"T-CX-13 notices {notices_of(lines)}")
    return c


@case("T-CX-14")
def cx_board_change_outside(problems):
    # 2.1 (the review of 5b): a board opened from a submodule's change: the parts' files are the top repository's,
    # outside the change's repository: not attached (no file line under the submodule's checkout), with the notice
    c = prepare("cx-board-sub", repo=False)
    f = verify_fixture(c)
    c.repo = Path(f["repo"])
    s = add_submodule(c, c.repo)
    swt = c.dir / "s-wt"
    c.git("worktree", "add", "-q", "-b", "feat/s-board", str(swt), "main", cwd=s)
    (swt / "web" / "a.ts").write_text("export const a = 2;\n", encoding="utf-8")
    c.git("add", "-A", cwd=swt); c.git("commit", "-q", "-m", "a change of s", cwd=swt)
    lines = board_run(c, [{"do": "open"}, {"do": "board"}, {"do": "boardChange", "branch": "feat/s-board"}, {"do": "part", "name": "onSubmit"},
                          {"do": "ctx"}, {"do": "notices"}, {"do": "text", "s": "x"}, {"do": "build", "canned": 0}], f=f)
    ctx = find(lines, "CHAT ctx ")
    need(problems, len(ctx) == 1 and field(ctx[0], "files") == "0" and field(ctx[0], "drop") == "outside", f"T-CX-14 ctx {ctx}")
    need(problems, notices_of(lines) == [[CHANGE_OUT_NOTE]], f"T-CX-14 notices {notices_of(lines)}")
    ts = texts_of(lines)
    need(problems, len(ts) == 1 and f"- リポジトリ: {swt.resolve()}\n" in ts[0] and "- ファイル:" not in ts[0] and "- 部品: onSubmit" in ts[0],
         f"T-CX-14 text {ts!r}")
    return c


@case("T-CX-15")
def cx_top_change_sub_file(problems):
    # 2.1 (the review of 5b): the top repository's change and a file under s/ (a submodule's): not attached; a file of
    # the top repository is (no prefix taken off)
    c = prepare("cx-top-sub", repo=False)
    sub_repo(c)
    twt = c.dir / "top-wt"
    c.git("worktree", "add", "-q", "-b", "feat/top", str(twt), "main")
    with open(twt / "README.md", "a", encoding="utf-8") as fh:
        fh.write("more\n")
    c.git("add", "-A", cwd=twt); c.git("commit", "-q", "-m", "a change of the top", cwd=twt)
    config(c, "VCHATTEXT", [{"do": "open"}] + change_steps("feat/top", "s/web/a.ts", 2) + change_steps("feat/top", "README.md", 1))
    lines, _ = run_app(c, "VCHATTEXT", ["--no-viz", "--no-actions"])
    ctx = find(lines, "CHAT ctx ")
    need(problems, len(ctx) == 2 and field(ctx[0], "files") == "0" and field(ctx[0], "drop") == "outside" and field(ctx[1], "files") == "1",
         f"T-CX-15 ctx {ctx}")
    need(problems, notices_of(lines) == [[CHANGE_OUT_NOTE], []], f"T-CX-15 notices {notices_of(lines)}")
    ts = texts_of(lines)
    need(problems, len(ts) == 2 and ts[0].endswith(f"- リポジトリ: {twt.resolve()}") and f"- リポジトリ: {twt.resolve()}\n- ファイル: README.md" in ts[1],
         f"T-CX-15 text {ts!r}")
    return c


@case("T-CX-16")
def cx_untracked(problems):
    # 2.1, 5 (the review of 5b): an untracked file's tab is a file path's document: its file line, with no range
    c = prepare("cx-untracked")
    (c.repo / "notes.txt").write_text("not added\n", encoding="utf-8")
    config(c, "VCHATTEXT", [{"do": "open"}, {"do": "untracked", "rel": "notes.txt"}, {"do": "ctx"}, {"do": "notices"},
                            {"do": "text", "s": "x"}, {"do": "build", "canned": 0}])
    lines, _ = run_app(c, "VCHATTEXT", ["--no-viz", "--no-actions"])
    ordered(problems, lines, ["CHAT ctx kind=code files=1 hidden=0 drop=- …"])
    need(problems, notices_of(lines) == [[]], f"T-CX-16 notices {notices_of(lines)}")
    ts = texts_of(lines)
    need(problems, len(ts) == 1 and ts[0].endswith(f"- リポジトリ: {c.repo.resolve()}\n- ファイル: notes.txt"), f"T-CX-16 text {ts!r}")
    # an untracked folder's tab ("drafts/", as git lists it) stays a heading's document: 6, the repository's line only
    c2_ = prepare("cx-untracked-dir")
    (c2_.repo / "drafts").mkdir()
    (c2_.repo / "drafts" / "a.txt").write_text("not added\n", encoding="utf-8")
    config(c2_, "VCHATTEXT", [{"do": "open"}, {"do": "untracked", "rel": "drafts/"}, {"do": "ctx"}, {"do": "notices"},
                              {"do": "text", "s": "x"}, {"do": "build", "canned": 0}])
    l2, _ = run_app(c2_, "VCHATTEXT", ["--no-viz", "--no-actions"])
    ordered(problems, l2, ["CHAT ctx kind=none files=0 hidden=0 drop=- …"])
    need(problems, notices_of(l2) == [[]], f"T-CX-16 folder notices {notices_of(l2)}")
    t2 = texts_of(l2)
    need(problems, t2 == [f"x\n\nCodeView で選んでいる場所:\n- リポジトリ: {c2_.repo.resolve()}"], f"T-CX-16 folder text {t2!r}")
    return c


@case("T-CX-8")
def cx_changed(problems):
    c = prepare("cx-changed")
    config(c, "VCHATTEXT", [{"do": "open"}, {"do": "file", "rel": "web/src/RegisterViewModel.ts", "from": 5, "to": 11},
                            {"do": "text", "s": "見て"}, {"do": "rechoose", "from": 2, "to": 3}, {"do": "send"},
                            {"do": "send"}, {"do": "build", "canned": 0}])
    lines, _ = run_app(c, "VCHATTEXT", ["--no-viz", "--no-actions"])
    ordered(problems, lines, ["CHAT send refused code=context-changed", "CHAT send refused code=no-actions"])
    need(problems, "の 2〜3 行目" in (text_of(lines) or ""), f"T-CX-8: {text_of(lines)!r}")
    return c


@case("T-TX-1", "T-TX-2", "T-TX-3", "T-TX-4", "T-TX-5")
def tx(problems):
    c = prepare("tx")
    # 2.4: the body's cap is 20,000 - the attached block - 2; with no document the block is the repository's line (2.1 6)
    block = "CodeView で選んでいる場所:\n- リポジトリ: " + str(c.repo.resolve())
    cap = 20000 - len(block) - 2
    steps = [{"do": "open"},
             {"do": "text", "s": ""}, {"do": "send"}, {"do": "text", "s": "  \n "}, {"do": "send"},
             {"do": "text", "s": "あ" * cap}, {"do": "send"}, {"do": "text", "s": "あ" * (cap + 1)}, {"do": "send"},
             {"do": "text", "s": "a\u0007b"}, {"do": "send"}, {"do": "text", "s": "a</channel>b"}, {"do": "send"},
             {"do": "text", "s": "List<String> は？"}, {"do": "send"},
             {"do": "text", "s": "一\r\n二\r\n\r\n  \n"}, {"do": "build", "canned": 0},
             {"do": "preview"}]
    config(c, "VCHATTEXT", steps)
    lines, _ = run_app(c, "VCHATTEXT", ["--no-viz", "--no-actions"])
    codes = [field(x, "code") for x in find(lines, "CHAT send refused ")]
    need(problems, codes[:2] == ["empty", "empty"], f"T-TX-1: {codes[:2]}")
    need(problems, codes[2:4] == ["no-actions", "too-long"], f"T-TX-2: {codes[2:4]}")
    need(problems, codes[4:7] == ["control", "tag", "no-actions"], f"T-TX-3: {codes[4:7]}")
    t = text_of(lines)
    need(problems, t == "一\n二\n\n" + block, f"T-TX-4: {t!r}")
    pv = find(lines, "CHAT preview ")
    if pv:
        box = json_tail(pv[-1])
        first = box.split("\n", 1)[0]
        need(problems, re.fullmatch(r"Prompt from the user, sent from CodeView's chat by the user's action \(id: [0-9a-f-]{36}\)\.", first) is not None
             and box == first + "\n\n" + (t or ""), f"T-TX-5: {box!r}")
    else:
        problems.append("T-TX-5: no CHAT preview line")
    return c


@case("T-KY-1", "T-KY-2", "T-KY-3", "T-KY-4", "T-KY-5", "T-KY-6", "T-KY-7", "T-KY-8", "T-KY-9", "T-KY-10")
def ky(problems):
    # 12 5 (the keys of the chat panel), through the window as a press: one run, each key followed by its CHAT key line
    c = prepare("ky")
    shift, cmd = ["shift"], ["cmd"]
    page = [key("ky6-space", " ", 49), key("ky6-tab", "\t", 48)] + [key("ky6-" + n) for n in ("up", "down", "left", "right")] + [
        key("ky6-shift+up", mods=shift), key("ky6-shift+down", mods=shift), key("ky6-home"), key("ky6-end"),
        key("ky6-ctrl+p", "p", 35, ["ctrl"])] + [
        key("ky6-cmd+" + ch, ch, code, cmd) for ch, code in (("w", 13), ("p", 35), ("f", 3), ("g", 5), ("l", 37), ("[", 33),
                                                             ("]", 30), ("1", 18), ("+", 24), ("-", 27), ("0", 29))] + [
        key("ky6-cmd+opt+c", "c", 8, ["cmd", "opt"]), key("ky6-cmd+opt+e", "e", 14, ["cmd", "opt"])]
    ui = [{"do": "ui"}, {"do": "focus"}]
    steps = [{"do": "file", "rel": "web/src/RegisterViewModel.ts", "from": 5, "to": 5}, key("open", "C", 8, shift)] + ui + [
             # 1: Return and the keypad's Enter send (the gate refuses: no-actions); 2: ⇧Return a new line
             {"do": "text", "s": "a"}, key("ky1-return"), key("ky1-kpenter"),
             {"do": "text", "s": "a"}, {"do": "select", "loc": 1, "len": 0}, key("ky2-shift+return", mods=shift),
             # (6k) ⇧Return held: one more new line, nothing sent
             key("ky2-shift+return-rep", mods=shift, rep=True),
             # 3: Return while text is composed is the input method's; 4: a Return held down sends nothing
             {"do": "text", "s": ""}, {"do": "mark", "s": "か"}, key("ky3-return-marked"), {"do": "unmark"}, key("ky3-return"),
             {"do": "text", "s": "a"}, key("ky4-return-repeat", rep=True),
             # 5: ⇧C in the input is a C, the panel stays open
             {"do": "text", "s": ""}, key("ky5-C", "C", 8, shift)] + ui + [
             # 6: the page's keys do nothing to the page and go to the input
             {"do": "text", "s": "ab"}, {"do": "select", "loc": 2, "len": 0}, {"do": "keyState", "tag": "ky6-before"}] + page + [
             {"do": "keyState", "tag": "ky6-after"}] + ui + [
             # 7: the editing keys (no pasteboard: the lines of 5.3 and the config's text)
             {"do": "text", "s": "hello world"}, key("ky7-cmd+a", "a", 0, cmd), key("ky7-cmd+c", "c", 8, cmd),
             key("ky7-cmd+x", "x", 7, cmd), key("ky7-cmd+v", "v", 9, cmd), key("ky7-cmd+z", "z", 6, cmd),
             key("ky7-cmd+shift+z", "z", 6, ["cmd", "shift"]),
             # (keys-b) undone to the text put in, and no further: setText drops the steps before it
             key("ky7-cmd+z-2", "z", 6, cmd), key("ky7-cmd+z-3", "z", 6, cmd), key("ky7-cmd+z-4", "z", 6, cmd),
             # (keys-b) typing, the text put in, typing again: ⌘Z takes back the new typing only (putting the text in breaks the run)
             key("ky7-a", "a", 0), key("ky7-b", "b", 11), {"do": "text", "s": ""}, key("ky7-c", "c", 8),
             key("ky7-cmd+z-5", "z", 6, cmd), key("ky7-cmd+shift+z-2", "z", 6, ["cmd", "shift"]),
             # (6k) ⌘Z and ⇧⌘Z held: one more step back, one more again
             key("ky7-cmd+z-rep", "z", 6, cmd, rep=True), key("ky7-cmd+shift+z-rep", "z", 6, ["cmd", "shift"], rep=True),
             # 8: Esc back to the page (the panel stays open); (keys-b) a click into the input and out to the editor
             # (the first responder watched), then ⇧C closes it. (keys-c) The focus kept is nav when the editor is
             # pressed (CHAT before=nav: its focus=code is the editor's own, not the kept one); in again, it is code when
             # the nav is pressed (CHAT before=code: its focus=nav is the nav's own)
             key("ky8-escape")] + ui + [{"do": "focusTo", "which": "input"}] + ui + [{"do": "before"}, {"do": "focusTo", "which": "editor"}] + ui + [
             {"do": "focusTo", "which": "input"}, {"do": "before"}, {"do": "focusTo", "which": "nav"}] + ui + [
             key("ky8-C", "C", 8, shift)] + ui + [
             # 9: the message box takes copy, toggle and leave only, and eats the rest
             key("ky9-open", "C", 8, shift), {"do": "text", "s": "hello"}, {"do": "preview"}, {"do": "focusTo", "which": "message"},
             {"do": "keyState", "tag": "ky9-before"}, key("ky9-j", "j", 38), key("ky9-space", " ", 49), key("ky9-return"),
             key("ky9-cmd+w", "w", 13, cmd), {"do": "keyState", "tag": "ky9-after"}] + ui + [{"do": "select", "loc": 0, "len": 6},
             key("ky9-shift+right", mods=shift), key("ky9-cmd+c", "c", 8, cmd),
             # 10: an overlay with a field opened and closed while the focus is in the chat: back in the input; (keys-b)
             # the same with a confirmation dialog
             {"do": "focusTo", "which": "input"}, {"do": "overlay"}, {"do": "focus"}, key("ky10-escape")] + ui + [
             {"do": "focusTo", "which": "input"}, {"do": "confirm"}, {"do": "focus"}, key("ky10-escape-confirm")] + ui
    config(c, "VCHATTEXT", steps, paste="貼った文")
    lines, _ = run_app(c, "VCHATTEXT", ["--no-viz", "--no-actions"])
    kl = find(lines, "CHAT key ")
    ks = {x.split(" ")[2]: x for x in kl}
    if len(ks) != len(kl) or "ky10-escape" not in ks:
        problems.append(f"T-KY: CHAT key lines {len(kl)} {list(ks)[-3:]}")
        return c
    def sent(n):
        return field(ks[n], "sent")
    def text(n):
        return json_tail(ks[n], "text")
    # the ui and focus lines, in the order of the steps: open, 5, 6, 8 (Esc), 8 (input), 8 (editor), 8 (nav), 8 (C), 9,
    # 10 (overlay), 10 (dialog); 10's focus lines with the overlay and the dialog up have no ui line (fo[9], fo[11])
    ui_l, fo = find(lines, "CHATUI "), find(lines, "CHAT focus ")
    if len(ui_l) != 11 or len(fo) != 13:
        problems.append(f"T-KY: CHATUI {len(ui_l)} CHAT focus {len(fo)}")
        return c
    def at(i):
        return field(ui_l[i], "open"), field(ui_l[i], "focus"), field(fo[[0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 12][i]], "first")
    need(problems, at(0) == ("1", "chat", "input"), f"T-KY open: {ui_l[0]} {fo[0]}")
    refused = [field(x, "code") for x in find(lines, "CHAT send refused ")]
    need(problems, sent("ky1-return") == "1" and sent("ky1-kpenter") == "1" and text("ky1-kpenter") == "a"
         and refused[:2] == ["no-actions", "no-actions"], f"T-KY-1: {ks['ky1-return']} {ks['ky1-kpenter']} {refused}")
    need(problems, sent("ky2-shift+return") == "0" and text("ky2-shift+return") == "a\n"
         and sent("ky2-shift+return-rep") == "0" and text("ky2-shift+return-rep") == "a\n\n",
         f"T-KY-2: {ks['ky2-shift+return']} {ks['ky2-shift+return-rep']}")
    need(problems, find(lines, "CHAT marked=") == ["CHAT marked=1", "CHAT marked=0"] and sent("ky3-return-marked") == "0"
         and sent("ky3-return") == "1", f"T-KY-3: {find(lines, 'CHAT marked=')} {ks['ky3-return-marked']} {ks['ky3-return']}")
    need(problems, sent("ky4-return-repeat") == "0", f"T-KY-4: {ks['ky4-return-repeat']}")
    need(problems, text("ky5-C") == "C" and sent("ky5-C") == "0" and at(1) == ("1", "chat", "input"), f"T-KY-5: {ks['ky5-C']} {ui_l[1]} {fo[1]}")
    st = {x.split(":", 1)[0]: x.split(":", 1)[1] for x in lines if x.startswith("KEY ky")}
    k6 = [n for n in ks if n.startswith("ky6-")]
    # the pasteboard lines: 6's ⌥⌘C (chat.edit.copy by the lead's rule: cmd+c's modifiers among those pressed; nothing
    # selected), 7's ⌘C and ⌘X, 9's ⌘C
    pb = find(lines, "CHAT pasteboard ")
    need(problems, st.get("KEY ky6-before") is not None and st.get("KEY ky6-before") == st.get("KEY ky6-after")
         and all(sent(n) == "0" for n in k6) and text(k6[-1]) == "ab \t" and at(2) == ("1", "chat", "input")
         and pb[:1] == ["CHAT pasteboard edit ''"], f"T-KY-6: {st} {ks[k6[-1]]} {ui_l[2]} {fo[2]} {pb[:1]}")
    need(problems, pb[1:3] == ["CHAT pasteboard edit 'hello world'"] * 2 and text("ky7-cmd+a") == "hello world" and text("ky7-cmd+x") == ""
         and text("ky7-cmd+v") == "貼った文" and text("ky7-cmd+z") == "" and text("ky7-cmd+shift+z") == "貼った文"
         and [text("ky7-cmd+z-" + n) for n in "234"] == ["", "hello world", "hello world"]
         and [text(n) for n in ("ky7-c", "ky7-cmd+z-5", "ky7-cmd+shift+z-2")] == ["c", "", "c"]
         and [text(n) for n in ("ky7-cmd+z-rep", "ky7-cmd+shift+z-rep")] == ["", "c"],
         f"T-KY-7: {pb} {[text(n) for n in ks if n.startswith('ky7-')]}")
    bf = find(lines, "CHAT before=")
    need(problems, at(3)[0] == "1" and at(3)[1] != "chat" and at(3)[2] != "input" and at(4) == ("1", "chat", "input")
         and bf == ["CHAT before=nav", "CHAT before=code"] and at(5) == ("1", "code", "editor") and at(6) == ("1", "nav", "nav")
         and at(7)[0] == "0", f"T-KY-8: {ui_l[3:8]} {fo[3:8]} {bf}")
    pv = find(lines, "CHAT preview ")
    box = json_tail(pv[-1]) if pv else ""
    # 9: ⇧→ after the selection is eaten too (the copy is of the 6 characters selected)
    need(problems, st.get("KEY ky9-before") is not None and st.get("KEY ky9-before") == st.get("KEY ky9-after")
         and all(sent(n) == "0" and text(n) == "hello" for n in ("ky9-j", "ky9-space", "ky9-return", "ky9-cmd+w", "ky9-shift+right"))
         and at(8) == ("1", "chat", "message") and pb[3:] == [f"CHAT pasteboard edit '{box[:6]}'"], f"T-KY-9: {st} {ui_l[8]} {fo[8]} {pb[3:]} {box[:6]!r}")
    need(problems, fo[9] == "CHAT focus first=other" and at(9) == ("1", "chat", "input") and fo[11] == "CHAT focus first=other"
         and at(10) == ("1", "chat", "input"), f"T-KY-10: {fo[9:]} {ui_l[9:]}")
    return c


@case("T-TX-6")
def tx_canned(problems):
    c = prepare("tx-canned")
    config(c, "VCHATTEXT", [{"do": "cannedTable"}])
    lines, _ = run_app(c, "VCHATTEXT", ["--no-viz", "--no-actions"])
    got = [json_tail(x) for x in find(lines, "CHAT canned ")]
    want = json.loads((FIX / "canned.json").read_text(encoding="utf-8"))
    need(problems, got == [want], f"T-TX-6: {got}")
    bad = ["直して", "書き直して", "テストを足して", "消して", "削除して", "マージして", "push して", "コミットして"]
    need(problems, want.get("tail") == "ファイルは変えずに、答えだけ返して。", f"T-TX-6 tail: {want.get('tail')!r}")
    words = [w for k, v in want.items() if k != "tail" for line in v for w in bad if w in line.replace("直し方", "")]
    need(problems, not words, f"T-TX-6 forbidden: {words}")
    return c


@case("T-NS-1", "T-NS-2")
def ns_refusal(problems):
    c = prepare("ns")
    a = c.dir / "a"; (a / "x").mkdir(parents=True)
    b = c.dir / "b"                                   # not made: its real path cannot be had
    # 3.3, 1: the home, a folder over it (the home under it) and an unsure folder are refused; one under the home is not
    want = [dict(root=a, home=a, why=NS_HOME), dict(root=a / "x", home=a, why="nil"), dict(root=a, home=a / "x", why=NS_HOME),
            dict(root=str(a) + "/", home=a, why=NS_HOME), dict(root=b, home=a, why=NS_UNSURE), dict(root=a, home=b, why=NS_UNSURE),
            # 6c: a link to the home (real paths), / (over every home), the home written with its last /
            dict(root=c.dir / "link-a", home=a, why=NS_HOME), dict(root="/", home=a, why=NS_HOME), dict(root=a, home=str(a) + "/", why=NS_HOME)]
    (c.dir / "link-a").symlink_to(a)
    config(c, "VCHATTEXT", [{"do": "refusal", "root": str(w["root"]), "home": str(w["home"])} for w in want] + [{"do": "open"}, {"do": "nsItem"}])
    lines, _ = run_app(c, "VCHATTEXT", ["--no-viz", "--no-actions"])
    got = {}
    for x in find(lines, "CHAT refusal "):
        m = re.fullmatch(r'CHAT refusal root=(".*") home=(".*") -> (.*)', x)
        if m:
            got[(json.loads(m.group(1)), json.loads(m.group(2)))] = m.group(3)
    for w in want:
        k = (str(w["root"]), str(w["home"]))
        need(problems, got.get(k) == w["why"], f"T-NS-1 root={k[0]} home={k[1]}: {got.get(k)!r}, want {w['why']!r}")
    ordered(problems, lines, ['CHAT nsitem enabled=0 text="＋ 新しいセッション…（--no-actions で起動したので、送らない）"'])
    return c

@case("T-NS-4")
def ns_band(problems):
    # 1.3, 3.3: h=200: the band alone (the sending part hidden), closed: the input as it was with its text; h=300: both
    steps = [{"do": "open"}, {"do": "text", "s": "書きかけの文"}, {"do": "drag", "by": 1000},
             {"do": "newSession"}, {"do": "layout"}, {"do": "buttons"}, {"do": "focus"},
             {"do": "send"}, {"do": "axPress", "which": "canned1"},
             {"do": "nsClose"}, {"do": "layout"}, {"do": "buttons"}, {"do": "focus"}, {"do": "input"},
             {"do": "drag", "by": -100}, {"do": "newSession"}, {"do": "layout"}]
    c, lines, _ = chat_run("ns-band", steps=steps)
    ls = find(lines, "CHAT layout ")
    if len(ls) != 3:
        problems.append(f"T-NS-4: {len(ls)} layout lines {find(lines, 'CHAT newsession')}"); return c
    sending = ("chip", "input", "notice", "reason", "send", "box", "boxHead", "image", "images", "imageLine")
    # h=200, the band out: the band alone, inside the panel (8 above its bottom); its parts inside the band
    x = ls[0]; r = rects(x); band = rect(field(x, "band")) if field(x, "band") not in (None, "-") else None
    need(problems, float(field(x, "h")) == 200 and field(x, "bandOnly") == "1", f"T-NS-4 0: {x}")
    need(problems, band is not None and band[1] >= r["popup"][1] + r["popup"][3] and band[1] + band[3] <= 192, f"T-NS-4 0 band: {band}")
    need(problems, all(r[k] is None for k in sending), f"T-NS-4 0 the sending part shown: {x}")
    for k in ("copy", "close", "cmd"):                  # in the band's own coordinates
        v = field(x, k)
        need(problems, v not in (None, "-") and band is not None and rect(v)[1] + rect(v)[3] <= band[3], f"T-NS-4 0 {k}: {v} {band}")
    whole_lines(problems, "T-NS-4 0", x)
    # the band alone: no send, the canned buttons gray; the focus in the command box. Closed: they may be pressed,
    # the focus back in the input
    bs = find(lines, "CHAT buttons ")
    need(problems, len(bs) == 2 and bs[0].endswith(" canned=0/3") and bs[1].endswith(" canned=3/3"), f"T-NS-4 buttons {bs}")
    fs = find(lines, "CHAT focus ")
    need(problems, fs == ["CHAT focus first=command", "CHAT focus first=input"], f"T-NS-4 focus {fs}")
    # the band alone: the send is refused (band) and VoiceOver's press of a gray button does nothing; nothing is posted
    ordered(problems, lines, ["CHAT send refused code=band", "CHAT axpress which=canned1 done=0"])
    need(problems, not posts(c), f"T-NS-4 posts {len(posts(c))}")
    # closed: the input as before, with its text
    x = ls[1]; r = rects(x)
    need(problems, field(x, "bandOnly") == "0" and field(x, "band") == "-" and r["input"] is not None and r["input"][3] >= 28
         and r["chip"] is not None, f"T-NS-4 1: {x}")
    ins = [json_tail(y) for y in find(lines, "CHAT input ")]
    need(problems, ins == ["書きかけの文"], f"T-NS-4 the input's text: {ins}")
    # h=300: both, nothing over another, the input 28 at least; the help one line, the command box one line at least (23)
    both(problems, "T-NS-4 2", ls[2], notice=False)
    # a busy target (its notice line) at h=300, the default height
    c2, l2, _ = chat_run("ns-band-busy", sessions=[session(SID, status="busy")], steps=[{"do": "open"}, {"do": "newSession"}, {"do": "layout"}])
    l2s = find(l2, "CHAT layout ")
    if len(l2s) != 1:
        problems.append(f"T-NS-4 busy: {len(l2s)} layout lines {find(l2, 'CHAT newsession')}"); return c
    both(problems, "T-NS-4 busy", l2s[0], notice=True)
    # the band alone and cut to the room: a long command (a deep project folder) at h=200 to 212, one at a time (a box
    # of whole lines leaves up to a line free, so one height alone may not show it): 8 above the panel's bottom
    def deep(cc):
        d = cc.dir
        for i in range(4):
            d = d / (f"deep-folder-{i}-" + "x" * 60)
        d.parent.mkdir(parents=True)
        move_repo(cc, d)
    steps = [{"do": "open"}, {"do": "drag", "by": 1000}, {"do": "newSession"}, {"do": "layout"}]
    for _ in range(12):
        steps += [{"do": "drag", "by": -1}, {"do": "layout"}]
    c3, l3, _ = chat_run("ns-band-cut", steps=steps, prep=deep)
    l3s = find(l3, "CHAT layout ")
    hs = [float(field(y, "h")) for y in l3s]
    need(problems, hs == [200.0 + i for i in range(13)], f"T-NS-4 cut: heights {hs} {find(l3, 'CHAT newsession')}")
    for y in l3s:
        hh = float(field(y, "h"))
        band = rect(field(y, "band")) if field(y, "band") not in (None, "-") else None
        need(problems, field(y, "bandOnly") == "1" and band is not None and band[1] + band[3] <= hh - 8, f"T-NS-4 cut {hh:g}: {band}")
        for k in ("copy", "close", "cmd"):              # in the band's own coordinates
            v = field(y, k)
            need(problems, v not in (None, "-") and band is not None and rect(v)[1] + rect(v)[3] <= band[3], f"T-NS-4 cut {hh:g} {k}: {v} {band}")
        whole_lines(problems, f"T-NS-4 cut {hh:g}", y)
    return c


def both(problems, tag: str, x: str, notice: bool):
    """T-NS-4: the band and the sending part at h=300: nothing over another, the input 28 at least, the band's help one
    line and its command box one line at least (10 + monoLine, 23; both in the band's coordinates); with a notice line
    when the target is busy"""
    r = rects(x); band = rect(field(x, "band")) if field(x, "band") not in (None, "-") else None
    need(problems, float(field(x, "h")) == 300 and field(x, "bandOnly") == "0" and band is not None, f"{tag}: {x}")
    shown = {k: v for k, v in r.items() if v is not None and k not in ("label", "cannedScroll")}
    if band is not None:
        shown["band"] = band
    ks = list(shown)
    for i, a in enumerate(ks):
        for b in ks[i + 1:]:
            A, B = shown[a], shown[b]
            if A[0] < B[0] + B[2] and B[0] < A[0] + A[2] and A[1] < B[1] + B[3] and B[1] < A[1] + A[3]:
                problems.append(f"{tag} {a} overlaps {b}: {A} {B}")
    need(problems, r["input"] is not None and r["input"][3] >= 28 and all(v[1] + v[3] <= 300 for v in shown.values()), f"{tag} input: {x}")
    help_, cmd = field(x, "help"), field(x, "cmd")
    line = float(field(x, "line") or 0)
    need(problems, help_ not in (None, "-") and rect(help_)[3] <= line + 2, f"{tag} help: {help_} line {line}")
    need(problems, cmd not in (None, "-") and rect(cmd)[3] >= 10 + float(field(x, "monoLine") or 0) and band is not None and rect(cmd)[1] + rect(cmd)[3] <= band[3], f"{tag} cmd: {cmd}")
    need(problems, (r["notice"] is not None) == notice, f"{tag} notice: {r['notice']}")
    whole_lines(problems, tag, x)


def whole_lines(problems, tag: str, x: str):
    """3.3, 3: the command box is 10 + k lines (k >= 1), 120 at most, and shows k lines: no line cut in the middle"""
    cmd, ml = field(x, "cmd"), float(field(x, "monoLine") or 0)
    if cmd in (None, "-") or ml <= 0:
        problems.append(f"{tag} cmd lines: {cmd} monoLine {ml}"); return
    k = (rect(cmd)[3] - 10) / ml
    need(problems, k >= 1 and abs(k - round(k)) < 0.01 and rect(cmd)[3] <= 120, f"{tag} cmd lines: {rect(cmd)[3]} = 10 + {k:.2f} x {ml}")
    # and the box ends where a line ends: at the scroll position 0 the first line not wholly in the clip starts at its
    # bottom or under it (from the layout); and the clip does not spill into the plate's bottom margin (drawn)
    nxt, clip = field(x, "cmdNext"), float(field(x, "cmdClip") or 0)
    need(problems, nxt == "-" or (nxt is not None and float(nxt) >= clip - 0.5), f"{tag} a next line seen in the box: starts at {nxt}, clip {clip:g}")
    need(problems, field(x, "cmdMarginInk") == "0", f"{tag} ink in the box's margin: {field(x, 'cmdMarginInk')}")
    need(problems, field(x, "cmdKit") == "1", f"{tag} the command box's text is not TextKit 1: cmdKit={field(x, 'cmdKit')}")


@case("T-NS-5")
def ns_measure(problems):
    # 3.3, 3 (the review of 5d): the command box is measured in the width its text has. With scrollers of their own
    # column (legacy), long one-line commands (folders, or one word with no place to break) are put in the band one
    # after another (h=500, both forms): the box is 10 + 13 x the lines its text is laid out in (at most 8), no ink
    cmds = ["cd '/w/" + "".join(f"folder-{i:02d}/" for i in range(n)) + "' && claude" for n in range(1, 31)]
    cmds += ["cd '/" + "x" * n + "'" for n in range(20, 300, 7)]
    steps = [{"do": "open"}, {"do": "drag", "by": -200}, {"do": "legacy"}]
    for cmd in cmds:
        steps += [{"do": "nsSet", "cmd": cmd}, {"do": "layout"}]
    steps += [{"do": "focusTo", "which": "input"}, {"do": "focus"}, {"do": "boxPress"}, {"do": "focus"}]
    c = prepare("ns-measure")
    config(c, "VCHATTEXT", steps)
    lines, _ = run_app(c, "VCHATTEXT", ["--no-viz", "--no-actions"])
    ls = find(lines, "CHAT layout ")
    if len(ls) != len(cmds):
        problems.append(f"T-NS-5: {len(ls)} layout lines for {len(cmds)} commands"); return c
    seen = set()
    for i, (cmd, x) in enumerate(zip(cmds, ls)):
        ml, n = float(field(x, "monoLine") or 0), int(field(x, "cmdLines") or 0)
        kmax = int((120 - 10) // ml) if ml > 0 else 0
        box = field(x, "cmd")
        need(problems, float(field(x, "h")) == 500 and field(x, "bandOnly") == "0" and box not in (None, "-")
             and rect(box)[3] == 10 + ml * min(n, kmax) and n >= 1,
             f"T-NS-5 {i} ({len(cmd)} chars): box {box}, {n} lines of {ml:g} (at most {kmax})")
        whole_lines(problems, f"T-NS-5 {i}", x)
        seen.add(min(n, kmax))
    need(problems, len(seen) >= 6, f"T-NS-5: the commands are laid out in {sorted(seen)} lines only")
    # 3.3 (the review of 5d): the box's 5 above and below its text are the box's: a press there puts the focus in the
    # text; the tooltip is there too
    want = 'CHAT boxpress top=box bottom=box press=box tip=' + json.dumps(cmds[-1], ensure_ascii=False)
    need(problems, find(lines, "CHAT boxpress ") == [want], f"T-NS-5 boxpress {find(lines, 'CHAT boxpress ')}")
    need(problems, find(lines, "CHAT focus ") == ["CHAT focus first=input", "CHAT focus first=command"], f"T-NS-5 focus {find(lines, 'CHAT focus ')}")
    # 3.3 (the review of 6c): the scrollers' setting changed (the scroll put in its other form; the panel is not asked
    # to lay out): the box is as it was until the setting's notice comes; then it is measured again. The command is
    # in 3 lines with scrollers that take no column and in 4 with a column of their own
    cmd = "cd '/" + "x" * 70 + "'"
    cs = prepare("ns-scrollers")
    config(cs, "VCHATTEXT", [{"do": "open"}, {"do": "drag", "by": -200}, {"do": "nsSet", "cmd": cmd}, {"do": "layout"},
                             {"do": "otherScrollers"}, {"do": "layout"}, {"do": "scrollerNote"}, {"do": "layout"}])
    ln, _ = run_app(cs, "VCHATTEXT", ["--no-viz", "--no-actions"])
    ls = find(ln, "CHAT layout ")
    hs = [rect(field(x, "cmd"))[3] if field(x, "cmd") not in (None, "-") else None for x in ls]
    ml = float(field(ls[0], "monoLine") or 0) if ls else 0
    need(problems, len(hs) == 3 and None not in hs and hs[1] == hs[0] and hs[2] != hs[0] and {hs[0], hs[2]} == {10 + 3 * ml, 10 + 4 * ml},
         f"T-NS-5 the scrollers' setting: box heights {hs} ({find(ln, 'CHAT scroller ')})")
    if len(ls) == 3:
        whole_lines(problems, "T-NS-5 scrollers 0", ls[0])
        whole_lines(problems, "T-NS-5 scrollers 2", ls[2])
    return c


@case("T-NS-3")
def ns_home(problems):
    c = prepare("ns-home")
    home = home_of(c)
    # the home is a repository of its own: else, inside a checkout of the viewer, the project opened would be that
    # checkout's top (git's toplevel), not the home
    c.git("init", "-q", "-b", "main", cwd=home)
    snap = snapshot(c, [session(SID, cwd=str(home)), session(SID2, status="busy", cwd=str(home))],
                    [{"id": PROJECT, "name": "home/", "displayRoot": str(home), "jsonui": False, "order": 0}])
    config(c, "VCHAT", [{"do": "open"}, {"do": "targets"}, {"do": "nsItem"}, {"do": "menu"}], timing=TIMING)
    c.open = home
    fake = start_fake(c, "ok", snap)
    try:
        lines, _ = run_app(c, "VCHAT", [])
    finally:
        RA.stop(fake)
    want = f"＋ 新しいセッション…（{NS_HOME_ITEM}）"
    ns = find(lines, "CHAT nsitem ")
    need(problems, ns == ["CHAT nsitem enabled=0 text=" + json.dumps(want, ensure_ascii=False)], f"T-NS-3 nsitem: {ns}")
    items = [(field(x, "kind"), field(x, "enabled"), json_tail(x, "text")) for x in find(lines, "CHAT menu ")]
    new = [x for x in items if x[0] == "new"]
    need(problems, new == [("new", "0", want)], f"T-NS-3 new: {new}")
    sessions = [x for x in items if x[0] in ("session", "none")]
    need(problems, len([x for x in sessions if x[0] == "session"]) == 2 and all(x[1] == "1" for x in sessions), f"T-NS-3 others: {sessions}")
    return c

# --- the cases: VCHAT (8.6) ---

TIMING = {"replyTimeoutSec": 2, "retryDelaySec": 0.2, "pollFastSec": 0.3, "notArrivedSec": 3, "quietSec": 1, "giveUpSec": 60}
DONE = ["done", "failed", "undelivered", "missing", "unconfirmed", "codex", "ended", "give-up"]
ARRIVED = ["arrived", "replying", "done", "failed", "undelivered", "unknown", "missing", "unconfirmed", "codex", "ended"]


def chat_run(name: str, mode: str = "ok", sessions: list | None = None, extra: list[str] | None = None, steps: list | None = None,
             projects: list | None = None, on_pause=None, args: list | None = None, env: dict | None = None, prep=None,
             timing: dict | None = None):
    c = prepare(name)
    if prep:
        prep(c)
    snap = snapshot(c, [dict(s) for s in (sessions or [session()])], projects)
    config(c, "VCHAT", steps or [], timing={**TIMING, **(timing or {})})
    fake = start_fake(c, mode, snap, [x.replace("{DIR}", str(c.dir)) for x in (extra or [])])
    try:
        lines, stopped = run_app(c, "VCHAT", args or [], on_pause=on_pause, extra_env=env)
    finally:
        stopped2 = RA.stop(fake)
    return c, lines, stopped and stopped2


def send_steps(text: str = "この関数を説明して", until=DONE, target=SID) -> list:
    return [{"do": "open"}, {"do": "target", "id": target}, {"do": "text", "s": text}, {"do": "send"}, {"do": "wait", "state": until}]


def entry_states(lines: list[str]) -> list[str]:
    out = []
    for x in find(lines, "CHAT entry "):
        s = field(x, "state")
        if not out or out[-1] != s:
            out.append(s)
    return out


@case("C1", "C17")
def c1(problems):
    c, lines, stopped = chat_run("c1", extra=["--reply", str(FIX / "r1.txt"), "--status-flow", "busy,idle"], steps=send_steps() + [{"do": "bubbles"}])
    ps = posts(c)
    need(problems, len(ps) == 1, f"C1 posts {len(ps)}")
    if ps:
        b = json.loads(ps[0]["body"])
        need(problems, set(b) == {"id", "sessionId", "text", "source"} and b["source"] == "codeview-chat", f"C1 body keys {sorted(b)}")
        want_text = (FIX / "c1-text.txt").read_text(encoding="utf-8").rstrip("\n").replace("{ROOT}", str(c.repo))
        need(problems, b["text"] == want_text, f"C1 text {b['text']!r}")
    st = entry_states(lines)
    need(problems, st == ["posting", "sent", "arrived", "replying", "done"], f"C1 states {st}")
    rp = find(lines, "CHAT reply ")
    want = (FIX / "r1.txt").read_text(encoding="utf-8").rstrip("\n")
    need(problems, bool(rp) and json_tail(rp[-1]) == want and field(rp[-1], "end") == "idle", f"C1 reply {rp[-1:]!r}")
    need(problems, reply_notes(lines) == [[]], f"C1 the reply drawn: {reply_notes(lines)} (no {REPLYING} after the end)")
    # C17: neither the token nor the text in the viewer's own output (the unified log's lines go to stderr)
    err = (c.dir / "stderr.txt").read_text(encoding="utf-8", errors="replace")
    need(problems, "fake-token-" not in err and "この関数を説明して" not in err and "5〜11 行目は" not in err, "C17: a leak in stderr")
    need(problems, not [x for x in lines if x.startswith("CHAT post ") and "この関数" in x], "C17: text in a CHAT post line")
    return c


@case("C2")
def c2(problems):
    c, lines, _ = chat_run("c2", steps=[{"do": "open"}, {"do": "target", "id": SID}, {"do": "file", "rel": "web/src/RegisterViewModel.ts", "from": 5, "to": 11},
                                        {"do": "text", "s": "残る文"}, {"do": "canned", "n": 2}, {"do": "wait", "state": ARRIVED}, {"do": "input"}])
    ps = posts(c)
    t = json.loads(ps[0]["body"])["text"] if ps else ""
    need(problems, t.startswith("この範囲にバグがないか確かめて。見つけたら直し方を提案して。ファイルは変えずに、答えだけ返して。\n\nCodeView で選んでいる場所:"), f"C2 text {t!r}")
    ordered(problems, lines, ['CHAT input json="残る文"'])
    return c


CUT_NOTE = "（長いので 4,000 文字で切った。続きは viz のページで見る）"
TAIL_NOTE = "（記録が一度に 4 MB を超えて増えたので、前の部分は読まずに飛ばした。飛ばした部分は viz のページで見る）"
REPLYING = "（書いている途中）"


def assistant(text: str) -> str:
    return json.dumps({"type": "assistant", "timestamp": "2026-12-04T10:00:00Z", "isSidechain": False,
                       "message": {"role": "assistant", "content": [{"type": "text", "text": text}]}}, ensure_ascii=False)


def reply_notes(lines: list[str]) -> list[list[str]]:
    out = []
    for x in find(lines, "CHAT bubble "):
        if field(x, "mine") == "0":
            out.append(json.loads(x[x.index(" notes=") + 7:]))
    return out


@case("C3")
def c3(problems):
    steps = send_steps() + [{"do": "bubbles"}]
    # (name, the reply's records or file, chars, cut, tail, the notes wanted); the 4 MB samples add their records after
    # the arrival (at a PAUSE), with the session busy until then: one read gets more than 4 MB, whatever the timing
    big = [{"do": "open"}, {"do": "target", "id": SID}, {"do": "text", "s": "この関数を説明して"}, {"do": "send"},
           {"do": "wait", "state": ARRIVED}, {"do": "pause", "name": "big"}, {"do": "wait", "state": DONE}, {"do": "bubbles"}]
    samples = [("c3", None, "4000", "1", "0", [CUT_NOTE]),
               ("c3-two", [assistant("あ" * 3990), assistant("い" * 20)], "4000", "1", "0", [CUT_NOTE]),
               ("c3-4000", [assistant("う" * 4000)], "4000", "0", "0", []),
               ("c3-tail", [assistant("x" * 4_500_000), assistant("後ろの文")], "4", "0", "1", [TAIL_NOTE]),
               ("c3-tail-none", [assistant("x" * 4_500_000)], "0", "0", "1", [TAIL_NOTE])]
    c = None
    for name, recs, chars, cut, tail, notes in samples:
        def prep(cc, recs=recs):
            if recs is not None:
                (cc.dir / "reply.jsonl").write_text("\n".join(recs) + "\n", encoding="utf-8")
        reply = str(FIX / "long-5000.txt") if recs is None else "{DIR}/reply.jsonl"
        if name.startswith("c3-tail"):
            def add_big(pname, so_far, name=name, recs=recs):
                d = BUILD / name
                append_records(transcript(RA.Ctx(name, base=BUILD), SID, d / "repo"), recs)
                set_status(d / "snapshot.json", SID, "idle")
            c, lines, _ = chat_run(name, sessions=[session(SID, status="busy")], steps=big, on_pause=add_big, env={"SHOT_PROTOCOL": "1"})
        else:
            c, lines, _ = chat_run(name, extra=["--reply", reply, "--status-flow", "busy,idle"], steps=steps, prep=prep)
        rp = find(lines, "CHAT reply ")
        need(problems, bool(rp) and (field(rp[-1], "chars"), field(rp[-1], "cut"), field(rp[-1], "tail")) == (chars, cut, tail),
             f"{name} {[x[:120] for x in rp[-1:]]}")
        if name == "c3-tail":
            need(problems, bool(rp) and json_tail(rp[-1]) == "後ろの文", f"{name}: the text after the cut {json_tail(rp[-1]) if rp else None!r}")
        need(problems, reply_notes(lines) == [notes], f"{name} notes {reply_notes(lines)}")
    return c


@case("C4")
def c4(problems):
    c, lines, _ = chat_run("c4", sessions=[session(SID, title="相手\u202eの\u2066名前")],
                           extra=["--reply", str(FIX / "untrusted.txt"), "--status-flow", "busy,idle"],
                           steps=send_steps() + [{"do": "bubbles"}, {"do": "heads"}])
    rp = find(lines, "CHAT reply ")
    j = json_tail(rp[-1]) if rp else None
    # J1 (12 4.9, the designer's 1.5): the https link of the reply is the one link that opens; the other text stays text
    need(problems, j is not None and "\u202e" not in j and "\u202c" not in j and "\x1b" not in j and field(rp[-1], "links") == "1", f"C4 {rp[-1:]}")
    need(problems, j is not None and "[ここを開く](https://example.invalid/x)" in j and "<b>太字</b>" in j, f"C4 plain text {j!r}")
    bl = find(lines, "CHAT bubble ")
    need(problems, [(field(x, "mine"), field(x, "links")) for x in bl] == [("1", "0"), ("0", "1")], f"C4 bubbles {bl}")
    hs = [json_tail(x) for x in find(lines, "CHAT head convo ")]
    need(problems, hs == ["やりとり（相手の名前）"], f"C4 the target's name {hs!r}")
    return c


@case("C5")
def c5(problems):
    c, lines, _ = chat_run("c5", mode="old-viz", steps=send_steps() + [{"do": "input"}])
    ordered(problems, lines, ["CHAT entry id={ID} state=failed code=old-viz", 'CHAT input json="この関数を説明して"'])
    return c


@case("C6")
def c6(problems):
    c, lines, _ = chat_run("c6", mode="s404-route", steps=send_steps())
    ordered(problems, lines, ["CHAT entry id={ID} state=failed code=old-viz"])
    return c


@case("C7")
def c7(problems):
    c, lines, _ = chat_run("c7", mode="drop-once", steps=send_steps(until=["sent", "arrived", "done", "failed", "unknown"]))
    ps = posts(c)
    ids = {json.loads(p["body"])["id"] for p in ps}
    need(problems, len(ps) == 2 and len(ids) == 1, f"C7 posts {len(ps)} ids {len(ids)}")
    ordered(problems, lines, ["CHAT entry id={ID} state=sent code=ok"])
    return c


@case("C8")
def c8(problems):
    c, lines, _ = chat_run("c8", mode="no-arrive", steps=send_steps(until=["missing"]))
    ordered(problems, lines, ["CHAT entry id={ID} state=missing …"])
    return c


@case("C9")
def c9(problems):
    c, lines, _ = chat_run("c9", mode="s404-session", steps=send_steps())
    ordered(problems, lines, ["CHAT entry id={ID} state=failed code=session-ended"])
    return c


@case("C10")
def c10(problems):
    c, lines, _ = chat_run("c10", sessions=[session(cli="codex")], steps=send_steps())
    ordered(problems, lines, ["CHAT entry id={ID} state=codex …"])
    return c


@case("C11")
def c11(problems):
    c, lines, _ = chat_run("c11", extra=["--reply", str(FIX / "r1.txt"), "--then", str(FIX / "next.jsonl"), "--status-flow", "busy,idle"],
                           steps=send_steps())
    rp = find(lines, "CHAT reply ")
    need(problems, bool(rp) and field(rp[-1], "end") == "next-prompt" and "ここは出してはいけない" not in (json_tail(rp[-1]) or ""), f"C11 {rp[-1:]}")
    return c


def s3_file(c) -> str:
    p = c.dir / "s3.json"
    p.write_text((FIX / "s3.json").read_text(encoding="utf-8").replace("{ROOT}", str(c.repo)), encoding="utf-8")
    return str(p)


@case("C18")
def c18(problems):
    # 12 4.6: chatReplyLine's branches, one record each (tools/fixtures/chat/reply-lines.jsonl)
    c = prepare("c18")
    f = FIX / "reply-lines.jsonl"
    config(c, "VCHATTEXT", [{"do": "replyLines", "path": str(f)}])
    lines, _ = run_app(c, "VCHATTEXT", ["--no-viz", "--no-actions"])
    want = [json.loads(x) for x in f.read_text(encoding="utf-8").splitlines() if x.strip()]
    got = {int(field(x, "n")): field(x, "got") for x in find(lines, "CHAT replyline ")}
    need(problems, len(got) == len(want), f"C18 {len(got)} of {len(want)}")
    for i, w in enumerate(want, 1):
        need(problems, got.get(i) == w["want"], f"C18 {i} {w['why']}: {got.get(i)} (want {w['want']})")
    return c


def first_id(lines: list[str]) -> str | None:
    s = find(lines, "CHAT send id=")
    return field(s[0], "id") if s else None


@case("C19")
def c19(problems):
    # 12 4.5, 4.6: how a watch ends, one at a time
    t_short = {**TIMING, "giveUpSec": 4}
    # ended: the reply comes with the first snapshot that says ended; the round that sees it ended still reads it
    c, lines, _ = chat_run("c19-ended", extra=["--reply", str(FIX / "r1.txt"), "--reply-after-gets", "1", "--status-flow", "ended"],
                           steps=send_steps())
    rp = find(lines, "CHAT reply ")
    want = (FIX / "r1.txt").read_text(encoding="utf-8").rstrip("\n")
    need(problems, bool(rp) and field(rp[-1], "end") == "ended" and json_tail(rp[-1]) == want, f"C19 ended {rp[-1:]}")
    ordered(problems, lines, ["CHAT entry id={ID} state=arrived …", "CHAT reply id={ID} …", "CHAT entry id={ID} state=ended …"])
    # give-up
    c = prepare("c19-giveup")
    config(c, "VCHAT", send_steps(), timing=t_short)
    fake = start_fake(c, "ok", snapshot(c, [session()]))
    try:
        lines, _ = run_app(c, "VCHAT", [])
    finally:
        RA.stop(fake)
    ordered(problems, lines, ["CHAT entry id={ID} state=arrived …", "CHAT entry id={ID} state=give-up …"])
    # stopped: a fifth watch stops the oldest, a sixth the next one (not the one already asked to stop); six sessions:
    # a send to the same one would end the watch before it
    six = [SID, SID2, SID3, SID_WT, SID_X, SID_Y]
    steps = [{"do": "open"}]
    for n, sid in enumerate(six):
        steps += [{"do": "target", "id": sid}, {"do": "text", "s": f"{n + 1} 通目"}, {"do": "send"}, {"do": "wait", "state": ARRIVED}]
    c, lines, _ = chat_run("c19-stopped", sessions=[session(x) for x in six], steps=steps + [{"do": "watches"}])
    ids = [field(x, "id") for x in find(lines, "CHAT send id=")]
    need(problems, len(ids) == 6, f"C19 sends {len(ids)}")
    stopped_ids = [i for i in ids if any(x.startswith(f"CHAT entry id={i} state=stopped ") for x in lines)]
    need(problems, stopped_ids == ids[:2], f"C19 stopped {[ids.index(i) + 1 for i in stopped_ids]} (want 1 and 2)")
    need(problems, find(lines, "CHAT watches ") == ["CHAT watches n=4 asked=0"], f"C19 watches {find(lines, 'CHAT watches ')}")
    # the choice itself (ChatWatch.watchToStop): one asked to stop but still in the list and 4 live ones -> the second;
    # 4 live -> the first; 3 live (with or without one asked) -> none
    c = prepare("c19-choice")
    config(c, "VCHATTEXT", [{"do": "watchToStop", "asked": a} for a in ("10000", "0000", "000", "1000", "01000")])
    lines, _ = run_app(c, "VCHATTEXT", ["--no-viz", "--no-actions"])
    need(problems, find(lines, "CHAT watchToStop ") == ["CHAT watchToStop asked=10000 -> 1", "CHAT watchToStop asked=0000 -> 0",
                                                         "CHAT watchToStop asked=000 -> nil", "CHAT watchToStop asked=1000 -> nil",
                                                         "CHAT watchToStop asked=01000 -> 0"],
         f"C19 watchToStop {find(lines, 'CHAT watchToStop ')}")
    # unconfirmed: the transcript made after the send is a link out of the transcripts' folder
    def outside(cc):
        (cc.dir / "outside").mkdir()
        (cc.dir / "transcripts" / re.sub(r"[^A-Za-z0-9]", "-", str(cc.repo))).symlink_to(cc.dir / "outside")
    c, lines, _ = chat_run("c19-unconfirmed", steps=send_steps(), prep=outside)
    ordered(problems, lines, ["CHAT entry id={ID} state=sent …", "CHAT entry id={ID} state=unconfirmed …"])
    need(problems, not find(lines, "CHAT reply ") and not [x for x in lines if "state=arrived" in x], "C19 unconfirmed: read past the link")
    # the waiting note: after the arrival only
    c = prepare("c19-waiting")
    config(c, "VCHAT", send_steps(until=["arrived"]) + [{"do": "waitNote"}, {"do": "bubbles"}], timing=t_short)
    fake = start_fake(c, "ok", snapshot(c, [session(status="waiting", waitingFor="question")]), ["--status-flow", "waiting"])
    try:
        lines, _ = run_app(c, "VCHAT", [])
    finally:
        RA.stop(fake)
    w = [x for x in lines if x.startswith("CHAT waiting ") or (x.startswith("CHAT entry ") and "state=arrived" in x)]
    need(problems, len(w) >= 2 and w[0].startswith("CHAT entry ") and w[1].startswith("CHAT waiting ") and field(w[1], "note") == "question",
         f"C19 waiting {w}")
    need(problems, reply_notes(lines)[:1] == [["相手は回答待ち。答えは viz のページで"]], f"C19 waiting note {reply_notes(lines)}")
    # no text: done, with the note
    c, lines, _ = chat_run("c19-none", extra=["--status-flow", "busy,idle"], steps=send_steps() + [{"do": "bubbles"}])
    rp = find(lines, "CHAT reply ")
    need(problems, bool(rp) and field(rp[-1], "chars") == "0" and field(rp[-1], "end") == "idle", f"C19 none {rp[-1:]}")
    need(problems, reply_notes(lines) == [["（返事の文は無かった）"]], f"C19 none note {reply_notes(lines)}")
    return c


@case("C20")
def c20(problems):
    # undelivered: the text goes back into the input
    c, lines, _ = chat_run("c20", mode="undelivered", steps=send_steps() + [{"do": "input"}])
    ordered(problems, lines, ["CHAT entry id={ID} state=undelivered …", 'CHAT input json="この関数を説明して"'])
    return c


@case("C21")
def c21(problems):
    # the conversation follows the target; the memory's limits (100 a target, 400 in all); nothing new under state/
    c = prepare("c21")
    seen: dict = {}

    def files(name, so_far):
        seen[name] = sorted(str(p.relative_to(c.dir / "state")) for p in (c.dir / "state").rglob("*"))
    steps = [{"do": "open"}, {"do": "target", "id": SID}, {"do": "pause", "name": "before"}, {"do": "text", "s": "この関数を説明して"},
             {"do": "send"}, {"do": "wait", "state": ARRIVED}, {"do": "bubbles"}, {"do": "target", "id": SID2}, {"do": "bubbles"},
             {"do": "heads"}, {"do": "target", "id": SID}, {"do": "bubbles"},
             {"do": "historyFill", "target": SID, "n": 120}, {"do": "history"},
             {"do": "historyFill", "target": SID2, "n": 100}, {"do": "historyFill", "target": SID3, "n": 100},
             {"do": "historyFill", "target": SID_B, "n": 120}, {"do": "history"},
             {"do": "historyFill", "target": SID_WT, "n": 10}, {"do": "history"}]
    config(c, "VCHAT", steps, timing=TIMING)
    fake = start_fake(c, "ok", snapshot(c, [session(SID), session(SID2)]))
    try:
        lines, _ = run_app(c, "VCHAT", [], on_pause=files, extra_env={"SHOT_PROTOCOL": "1"})
    finally:
        RA.stop(fake)
    files("after", lines)
    bs = [(field(x, "target"), field(x, "n")) for x in find(lines, "CHAT bubbles ")]
    need(problems, len(bs) == 3 and bs[0][0] == SID and int(bs[0][1]) >= 1 and bs[1] == (SID2, "0") and bs[2] == bs[0], f"C21 bubbles {bs}")
    hs = [field(x, "all") + " " + field(x, "per") for x in find(lines, "CHAT history ")]
    want = ["100 " + SID[:8] + "=100",
            "400 " + ",".join(f"{k[:8]}={v}" for k, v in sorted({SID: 100, SID2: 100, SID3: 100, SID_B: 100}.items())),
            "400 " + ",".join(f"{k[:8]}={v}" for k, v in sorted({SID: 90, SID2: 100, SID3: 100, SID_B: 100, SID_WT: 10}.items()))]
    need(problems, hs == want, f"C21 history {hs}")
    need(problems, "before" in seen and seen["before"] == seen["after"], f"C21 state/ {seen}")
    return c


@case("C22")
def c22(problems):
    # a target picked while a send posts is not overwritten by the send's result, nor by the list made again
    # the send's answer waits for the gate file, made at the PAUSE after the target was picked again
    def gate(name, so_far):
        (BUILD / "c22" / "gate").write_text("", encoding="utf-8")
    c, lines, _ = chat_run("c22", sessions=[session(SID), session(SID2)], extra=["--answer-gate", "{DIR}/gate"],
                           steps=[{"do": "open"}, {"do": "target", "id": SID}, {"do": "text", "s": "A へ"}, {"do": "send"},
                                  {"do": "target", "id": SID2}, {"do": "targetNow"}, {"do": "pause", "name": "gate"},
                                  {"do": "wait", "state": ["sent", "failed", "unknown", "undelivered"]},
                                  {"do": "targetNow"}, {"do": "targets"}, {"do": "targetNow"}], on_pause=gate, env={"SHOT_PROTOCOL": "1"})
    ps = posts(c)
    need(problems, len(ps) == 1 and json.loads(ps[0]["body"])["sessionId"] == SID, f"C22 posts {len(ps)}")
    ordered(problems, lines, ["CHAT entry id={ID} state=posting …", f"CHAT target now={SID2}", "CHAT entry id={ID} state=sent …",
                              f"CHAT target now={SID2}", f"CHAT target now={SID2}"])
    return c


@case("C23")
def c23(problems):
    # 3.1, 3.2: the remembered target of another project stays as a gray row when it ends, and as a gray row of its
    # own (session-ended, the name of the last entry) when the snapshot no longer has it; the canned buttons go gray
    snap = BUILD / "c23" / "snapshot.json"

    def change(name, so_far):
        j = json.loads(snap.read_text(encoding="utf-8"))
        ss = j["slices"]["sessions"]
        if name == "ended":
            for s in ss:
                if s["id"] == SID_B:
                    s["status"] = "ended"
                if s["id"] == SID:
                    s["status"] = "busy"               # another session's state: the conversation is not drawn again
        if name == "gone":
            j["slices"]["sessions"] = [s for s in ss if s["id"] != SID_B]
        snap.write_text(json.dumps(j, ensure_ascii=False), encoding="utf-8")
    steps = [{"do": "open"}, {"do": "target", "id": SID_B}, {"do": "text", "s": "B へ"}, {"do": "send"},
             {"do": "wait", "state": ["sent"] + ARRIVED}, {"do": "buttons"}, {"do": "bubbles"},
             {"do": "pause", "name": "ended"}, {"do": "targets"}, {"do": "targetNow"}, {"do": "buttons"}, {"do": "bubbles"},
             {"do": "pause", "name": "gone"}, {"do": "targets"}, {"do": "targetNow"}, {"do": "heads"}, {"do": "buttons"}, {"do": "menu"}]
    projects = [{"id": PROJECT, "name": "cv-actions/", "displayRoot": str(BUILD / "c23" / "repo"), "jsonui": True, "order": 0},
                {"id": "cvtest000002", "name": "other/", "displayRoot": "/nonexistent-b", "jsonui": True, "order": 1}]
    c, lines, _ = chat_run("c23", sessions=[session(SID), session(SID_B, projectId="cvtest000002", cwd="/nonexistent-b")],
                           steps=steps, on_pause=change, env={"SHOT_PROTOCOL": "1"}, projects=projects)
    ts = [json.loads(x[x.index(" json=") + 6:]) for x in find(lines, "CHAT targets ")]
    rows = [next((r for r in t if r["id"] == SID_B), None) for t in ts]
    need(problems, len(rows) == 2 and rows[0] is not None and (rows[0]["group"], rows[0]["enabled"]) == ("B", False), f"C23 ended {rows[:1]}")
    need(problems, len(rows) == 2 and rows[1] is not None and (rows[1]["group"], rows[1]["project"], rows[1]["enabled"]) == ("B", "other/", False),
         f"C23 gone {rows[1:]}")
    menu = [(field(x, "kind"), field(x, "enabled"), json_tail(x, "text")) for x in find(lines, "CHAT menu ")]
    at = next((i for i, m in enumerate(menu) if m[0] == "head" and m[2] == "other/"), None)
    need(problems, at is not None and at + 1 < len(menu) and menu[at + 1][:2] == ("session", "0") and "別の作業" in (menu[at + 1][2] or ""),
         f"C23 menu {menu}")
    rs = [field(x, "renders") for x in find(lines, "CHAT bubbles ")]
    need(problems, len(rs) == 2 and rs[0] == rs[1], f"C23 the conversation drawn again by another session's state: {rs}")
    ordered(problems, lines, [f"CHAT target now={SID_B}", f"CHAT target now={SID_B}"])
    hs = [json_tail(x) for x in find(lines, "CHAT head convo ")]
    need(problems, hs == ["やりとり（別の作業）"], f"C23 name {hs!r}")
    bs = [field(x, "canned") for x in find(lines, "CHAT buttons ")]
    need(problems, len(bs) == 3 and bs[0].split("/")[0] == bs[0].split("/")[1] != "0" and all(b.startswith("0/") for b in bs[1:]), f"C23 buttons {bs}")
    return c


@case("C24")
def c24(problems):
    # 12 4.5, 9.2: the watch goes on while the panel is closed; opened again, the conversation shows what it read.
    # The reply comes at a PAUSE taken while the panel is closed (the session busy until then).
    def runner(name):
        d = BUILD / name

        def on(pname, so_far):
            tr = transcript(RA.Ctx(name, base=BUILD), SID, d / "repo")
            if pname == "reply":
                append_records(tr, [assistant("閉じている間の返事")]); set_status(d / "snapshot.json", SID, "idle")
            if pname == "first":
                append_records(tr, [assistant("前半の文")])
            if pname == "more":
                append_records(tr, [assistant("後半の文")])
            if pname == "end":
                set_status(d / "snapshot.json", SID, "idle")
        return on
    head = [{"do": "open"}, {"do": "target", "id": SID}, {"do": "text", "s": "この関数を説明して"}, {"do": "send"}, {"do": "wait", "state": ARRIVED}]
    # 1: the reply ends while closed
    c, lines, _ = chat_run("c24", sessions=[session(SID, status="busy")], on_pause=runner("c24"), env={"SHOT_PROTOCOL": "1"},
                           steps=head + [{"do": "close"}, {"do": "ui"}, {"do": "pause", "name": "reply"}, {"do": "wait", "state": DONE},
                                         {"do": "open"}, {"do": "ui"}, {"do": "bubbles"}, {"do": "lastReply"}])
    ordered(problems, lines, ["CHATUI open=0 …", "CHAT reply id={ID} …", "CHAT entry id={ID} state=done …", "CHATUI open=1 …"])
    sh = [json_tail(x) for x in find(lines, "CHAT shown ")]
    need(problems, len(sh) == 1 and "閉じている間の返事" in sh[0], f"C24 1 shown {sh}")
    need(problems, reply_notes(lines) == [[]], f"C24 1 notes {reply_notes(lines)}")
    # 2: the state word stays (replying) while closed; the text read meanwhile is shown when opened
    c, lines, _ = chat_run("c24-same", sessions=[session(SID, status="busy")], on_pause=runner("c24-same"), env={"SHOT_PROTOCOL": "1"},
                           steps=head + [{"do": "pause", "name": "first"}, {"do": "wait", "state": ["replying"]}, {"do": "close"}, {"do": "ui"},
                                         {"do": "pause", "name": "more"}, {"do": "waitReply", "s": "後半の文"}, {"do": "open"}, {"do": "ui"},
                                         {"do": "lastReply"}, {"do": "bubbles"}, {"do": "pause", "name": "end"}, {"do": "wait", "state": DONE}])
    ui = [i for i, x in enumerate(lines) if x.startswith("CHATUI ")]
    between = [field(x, "state") for x in lines[ui[0]:ui[-1]] if x.startswith("CHAT entry ")] if len(ui) == 2 else None
    need(problems, between is not None and all(s == "replying" for s in between), f"C24 2 states while closed {between}")
    sh = [json_tail(x) for x in find(lines, "CHAT shown ")]
    need(problems, len(sh) == 1 and "前半の文" in sh[0] and "後半の文" in sh[0], f"C24 2 shown {sh}")
    need(problems, reply_notes(lines) == [[REPLYING]], f"C24 2 notes {reply_notes(lines)}")
    return c


@case("C25")
def c25(problems):
    # 12 2.1, 1 and 3.2 (the review of 5b): a file tab of project A stays open, project B is picked with the panel open:
    # B's targets and default, and nothing of A's tab attached (the notice only). I4: B shows its welcome page (no page
    # remembered); A's tab is brought to the front (tabSelect) before looking
    c = prepare("c25")
    b = c.dir / "b-repo"
    b.mkdir()
    c.git("init", "-q", "-b", "main", cwd=b)
    (b / "README.md").write_text("# b\n", encoding="utf-8")
    c.git("add", "-A", cwd=b); c.git("commit", "-q", "-m", "b", cwd=b)
    projects = [{"id": PROJECT, "name": "cv-actions/", "displayRoot": str(c.repo), "jsonui": True, "order": 0},
                {"id": "cvtest000002", "name": "b-repo/", "displayRoot": str(b), "jsonui": False, "order": 1}]
    snap = snapshot(c, [session(SID), session(SID_B, projectId="cvtest000002", cwd=str(b))], projects)
    config(c, "VCHAT", [{"do": "open"}, {"do": "target", "id": SID}, {"do": "file", "rel": "web/src/RegisterViewModel.ts", "from": 5, "to": 11},
                        {"do": "ctx"}, {"do": "project", "id": "cvtest000002"},
                        {"do": "tabSelect", "rel": "web/src/RegisterViewModel.ts", "project": PROJECT}, {"do": "targets"}, {"do": "targetNow"},
                        {"do": "ctx"}, {"do": "notices"}, {"do": "text", "s": "x"}, {"do": "build", "canned": 0}], timing=TIMING)
    fake = start_fake(c, "ok", snap)
    try:
        lines, _ = run_app(c, "VCHAT", [])
    finally:
        RA.stop(fake)
    need(problems, find(lines, "CHAT tab found=") == ["CHAT tab found=1"], f"C25 tab found {find(lines, 'CHAT tab found=')}")
    ctx = find(lines, "CHAT ctx ")
    need(problems, len(ctx) == 2 and field(ctx[0], "kind") == "code" and field(ctx[0], "files") == "1"
         and field(ctx[1], "kind") == "none" and field(ctx[1], "files") == "0", f"C25 ctx {ctx}")
    tg = find(lines, "CHAT targets ")
    rows = json_tail(tg[-1]) if tg else []
    need(problems, [(r["id"], r["group"]) for r in rows] == [(SID_B, "A"), (SID, "B")], f"C25 targets {rows}")
    ordered(problems, lines, [f"CHAT target now={SID_B}"])
    need(problems, notices_of(lines) == [[OTHER_NOTE]], f"C25 notices {notices_of(lines)}")
    ts = texts_of(lines)
    need(problems, len(ts) == 1 and ts[0] == f"x\n\nCodeView で選んでいる場所:\n- リポジトリ: {b.resolve()}", f"C25 text {ts!r}")
    c25_board(problems)
    return c


def c25_board(problems):
    # 12 2.1, 1 (the reviews of 5c and 5d): project A's verification tabs stay open, project B is picked (a copy of A's
    # repository: the same spec and files, other apps). From A's tabs nothing opens under B: Enter on a part of the
    # board, Enter, b and T on a row of the part's page, back ([) to A's board: no tab, a beep each (CHAT foreign).
    # The chat attaches B's repository only. Back in A, back opens A's board again (the page was kept).
    # I4: after a switch the project's remembered page or its welcome page is in front; A's tab is brought to the front
    # (tabSelect: board, part, file or review; its CHAT tab found=1 counted) before looking
    tail = [{"do": "tabs"}, {"do": "foreign"}]
    def ran(name, steps, **kw):
        lines, author = c25_run(name, steps, **kw)
        need(problems, author == "cv-test <cv-test@example.invalid> / cv-test <cv-test@example.invalid>",
             f"C25 {name}: B's commit by {author!r}")      # the case's identity (author / committer)
        return lines
    def found(lines, n, what):
        need(problems, find(lines, "CHAT tab found=") == ["CHAT tab found=1"] * n, f"C25 {what} tab found {find(lines, 'CHAT tab found=')}")
    on_b = [{"do": "project", "id": "cvtest000002"}]
    a_board, a_part = {"do": "tabSelect", "view": "board", "project": PROJECT}, {"do": "tabSelect", "view": "part", "project": PROJECT}
    # the board, Enter on its part
    lines = ran("c25board", [{"do": "open"}, {"do": "board"}, {"do": "part", "name": "onSubmit"}, {"do": "ctx"}, {"do": "tabs"}] + on_b
                + [a_board, {"do": "activate"}, {"do": "jump"}, {"do": "testJump"}] + tail
                + [{"do": "ctx"}, {"do": "notices"}, {"do": "text", "s": "x"}, {"do": "build", "canned": 0}])
    found(lines, 1, "board")
    tabs = find(lines, "CHAT tabs ")
    need(problems, len(tabs) == 2 and tabs[0] == tabs[1] and json_tail(tabs[0], "current") != "-", f"C25 board tabs {tabs}")
    need(problems, find(lines, "CHAT foreign ") == ["CHAT foreign refused=3"], f"C25 board refused {find(lines, 'CHAT foreign ')}")
    need(problems, find(lines, "CHAT jump ") == ["CHAT jump handled=1"], f"C25 board b {find(lines, 'CHAT jump ')}")
    ctx = find(lines, "CHAT ctx ")
    need(problems, len(ctx) == 2 and field(ctx[0], "kind") == "part" and field(ctx[1], "kind") == "none" and field(ctx[1], "files") == "0",
         f"C25 board ctx {ctx}")
    need(problems, notices_of(lines) == [[OTHER_NOTE]], f"C25 board notices {notices_of(lines)}")
    ts = texts_of(lines)
    need(problems, ts == [f"x\n\nCodeView で選んでいる場所:\n- リポジトリ: {(BUILD / 'c25board' / 'b-repo').resolve()}"], f"C25 board text {ts!r}")
    # the same without B: Enter on the part opens its page (one tab more), so the run above shows a refusal
    lines = ran("c25board-same", [{"do": "open"}, {"do": "board"}, {"do": "part", "name": "onSubmit"}, {"do": "tabs"},
                                  {"do": "activate"}, {"do": "back"}] + tail)
    tabs = find(lines, "CHAT tabs ")
    need(problems, len(tabs) == 2 and int(field(tabs[1], "n")) == int(field(tabs[0], "n")) + 1, f"C25 same project tabs {tabs}")
    need(problems, find(lines, "CHAT foreign ") == ["CHAT foreign refused=0"], f"C25 same project refused {find(lines, 'CHAT foreign ')}")
    # a row of A's part page: Enter, b, T under B
    lines = ran("c25row", [{"do": "open"}, {"do": "board"}, {"do": "partPage", "name": "onSubmit", "row": "3"}, {"do": "tabs"}] + on_b
                + [a_part, {"do": "activate"}, {"do": "jump"}, {"do": "testJump"}] + tail)
    found(lines, 1, "row")
    tabs = find(lines, "CHAT tabs ")
    need(problems, len(tabs) == 2 and tabs[0] == tabs[1], f"C25 row tabs {tabs}")
    need(problems, find(lines, "CHAT foreign ") == ["CHAT foreign refused=3"], f"C25 row refused {find(lines, 'CHAT foreign ')}")
    need(problems, find(lines, "CHAT jump ") == ["CHAT jump handled=1"], f"C25 row b {find(lines, 'CHAT jump ')}")
    # 6l: what another project's tab allows on A's board (fps keys): onSubmit chosen and related only on (f) in A; under
    # B, ctrl-click (pointer.panel's key path) and the other button (rightMouseDown) show a part in the right pane; its
    # first row and its band's button open nothing (two refusals, the same tabs); Esc three times: the pane back, the
    # selection off, related only off; shift+m: the whole figure. Nothing else refused. A's board brought to the front
    # under B first (I4); then f twice (related only off, on again) and F (changed only) there: allowed (6l), so the
    # count of refusals stays 0 and the board is as it was (each looked at with its exact line)
    def board(sel, related, panel, map_=0):
        return f"CHAT board sel='{sel}' related={related} panel='{panel}' map={map_}"
    page = {"do": "focusTo", "which": "page"}
    refused = {"do": "foreign"}
    lines = ran("c25panel", [{"do": "board"}, {"do": "part", "name": "onSubmit"}, page, key("pn-f", "f", 3), {"do": "boardNow"}] + on_b
                + [a_board, page, {"do": "boardNow"}, {"do": "tabs"}, refused,
                   key("pn-f2", "f", 3), {"do": "boardNow"}, refused, key("pn-f3", "f", 3), {"do": "boardNow"}, refused,
                   key("pn-F", "F", 3, ["shift"]), {"do": "boardNow"}, refused,
                   {"do": "panelClick", "name": "RegisterUseCase", "how": "ctrl"}, {"do": "boardNow"},
                   {"do": "panelClick", "name": "POST /members", "how": "right"}, {"do": "boardNow"},
                   {"do": "panePress", "which": "row"}, {"do": "panePress", "which": "footer"}, {"do": "tabs"}, {"do": "foreign"},
                   key("pn-escape"), {"do": "boardNow"}, key("pn-escape"), {"do": "boardNow"}, key("pn-escape"), {"do": "boardNow"},
                   key("pn-M", "M", 46, ["shift"]), {"do": "boardNow"}, {"do": "tabs"}, {"do": "foreign"}], fps=True)
    found(lines, 1, "panel")
    need(problems, find(lines, "CHAT board ") == [board("onSubmit", 1, "-"), board("onSubmit", 1, "-"),
                                                   board("onSubmit", 0, "-"), board("onSubmit", 1, "-"), board("onSubmit", 1, "-"),
                                                   board("onSubmit", 1, "RegisterUseCase"), board("onSubmit", 1, "POST /members"),
                                                   board("onSubmit", 1, "-"), board("-", 1, "-"), board("-", 0, "-"), board("-", 0, "-", 1)],
         f"C25 panel board {find(lines, 'CHAT board ')}")
    need(problems, find(lines, "CHAT foreign ") == ["CHAT foreign refused=0"] * 4 + ["CHAT foreign refused=2", "CHAT foreign refused=2"],
         f"C25 panel refused {find(lines, 'CHAT foreign ')}")
    tabs = find(lines, "CHAT tabs ")
    need(problems, len(tabs) == 3 and tabs[0] == tabs[1] == tabs[2] and json_tail(tabs[0], "current").startswith("board|")
         and field(tabs[0], "project") == PROJECT, f"C25 panel tabs {tabs}")
    need(problems, not [x for x in lines if x.startswith(("CHAT no box", "CHAT no pane", "CHAT board none"))],
         f"C25 panel misses {[x for x in lines if x.startswith(('CHAT no box', 'CHAT no pane', 'CHAT board none'))]}")
    # I2f: the actions held on another project's tab (fps keys, the four reserved ones taken as real in the scenario's
    # map). In A, t held lets its two lines through; under B, each press of t and V is refused once (one more refusal,
    # the press's line not let through) and its end (the release, the window going away) does nothing; Tab's (its 0.25 s
    # at the key input's timer) is let through since I6 (session.board's list is allowed there, 03 15.8: it opens and its
    # release closes it). I2g: back in A, t, V and Tab let their two lines through again (a refusal is forgotten
    # at its end); then two presses of chat.talk: the button 4 in A (let through), t in B (refused): the button's
    # release is let through and t's is not (a refusal is the press's, by its key or button, not the action's). I4: each
    # switch to B shows B's welcome page; A's board is brought to the front (tabSelect) first, as in the cases above.
    # I2i: a refusal once a press: ⇧S (file.next) held under B is refused at its press, its fps repeats (the timer's
    # turns) do nothing and refuse nothing; with classic's keys, J (screen.next) the same with the OS's repeats
    def hold(name, at, ch=None, code=0, up=False, shift=False, tick=False, away=None, button=0, repeated=False):
        s = {"do": "hold", "name": name, "at": at}
        if tick:
            s["tick"] = True
        elif away:
            s["away"] = away
        elif button:
            s.update({"button": button, "up": up})
        else:
            s.update({"ch": ch, "code": code, "up": up, "shift": shift, "repeated": repeated})
        return s
    to_a = [{"do": "project", "id": PROJECT}]
    lines = ran("c25hold", [{"do": "board"}, page, {"do": "holdKeys"}, hold("a-t-down", 0, "t", 17), hold("a-t-up", 0.1, "t", 17, up=True)]
                + on_b + [a_board, page, {"do": "foreign"}, hold("t-down", 1, "t", 17), hold("t-up", 1.1, "t", 17, up=True),
                          hold("V-down", 2, "V", 9, shift=True), hold("away", 2.1, away="resign"),
                          hold("tab-down", 3, "\t", 48), hold("tab-long", 3.3, tick=True), {"do": "overlayLine"},
                          hold("tab-up", 3.4, "\t", 48, up=True), {"do": "overlayLine"}, {"do": "foreign"}]
                + to_a + [page, hold("a2-t-down", 4, "t", 17), hold("a2-t-up", 4.1, "t", 17, up=True),
                          hold("a2-V-down", 5, "V", 9, shift=True), hold("a2-V-up", 5.1, "V", 9, up=True, shift=True),
                          hold("a2-tab-down", 6, "\t", 48), hold("a2-tab-long", 6.3, tick=True), hold("a2-tab-up", 6.4, "\t", 48, up=True),
                          # I7: speaking refuses the switch, so the button 4 is let go on A before it; I2g's refusal
                          # by the source is seen on B (the button 4 and t, both refused there)
                          hold("a-m4-down", 7, button=4), hold("a-m4-up", 7.1, button=4, up=True)]
                + on_b + [a_board, page, hold("b-m4-down", 8, button=4), hold("b-t-down", 8.05, "t", 17), hold("b-m4-up", 8.1, button=4, up=True),
                          hold("b-t-up", 8.2, "t", 17, up=True),
                          hold("b-S-down", 9, "S", 1, shift=True), hold("b-S-rep1", 9.2, tick=True), hold("b-S-rep2", 9.25, tick=True),
                          hold("b-S-up", 9.3, "S", 1, up=True, shift=True), {"do": "holdKeys", "preset": "classic"},
                          hold("b-J-down", 10, "J", 38, shift=True), hold("b-J-rep1", 10.5, "J", 38, shift=True, repeated=True),
                          hold("b-J-rep2", 10.55, "J", 38, shift=True, repeated=True), hold("b-J-up", 10.6, "J", 38, up=True, shift=True),
                          {"do": "foreign"}, {"do": "tabs"}], fps=True)
    found(lines, 2, "hold")
    need(problems, find(lines, "CHAT hold ") == [
        "CHAT hold keys preset=fps",
        'CHAT hold a-t-down outs="HOLD down chat.talk" passed=1 refused=0',
        'CHAT hold a-t-up outs="HOLD up chat.talk" passed=2 refused=0',
        'CHAT hold t-down outs="HOLD down chat.talk" passed=2 refused=1',
        'CHAT hold t-up outs="HOLD up chat.talk" passed=2 refused=1',
        'CHAT hold V-down outs="HOLD down chat.wheel" passed=2 refused=2',
        'CHAT hold away outs="HOLD cancel chat.wheel reason=resign" passed=2 refused=2',
        'CHAT hold tab-down outs="" passed=2 refused=2',
        'CHAT hold tab-long outs="LONG session.board" passed=3 refused=2',
        'CHAT hold tab-up outs="HOLD up session.board" passed=4 refused=2',
        'CHAT hold a2-t-down outs="HOLD down chat.talk" passed=5 refused=2',
        'CHAT hold a2-t-up outs="HOLD up chat.talk" passed=6 refused=2',
        'CHAT hold a2-V-down outs="HOLD down chat.wheel" passed=7 refused=2',
        'CHAT hold a2-V-up outs="HOLD up chat.wheel" passed=8 refused=2',
        'CHAT hold a2-tab-down outs="" passed=8 refused=2',
        'CHAT hold a2-tab-long outs="LONG session.board" passed=9 refused=2',
        'CHAT hold a2-tab-up outs="HOLD up session.board" passed=10 refused=2',
        'CHAT hold a-m4-down outs="HOLD down chat.talk" passed=11 refused=2',
        'CHAT hold a-m4-up outs="HOLD up chat.talk" passed=12 refused=2',
        'CHAT hold b-m4-down outs="HOLD down chat.talk" passed=12 refused=3',
        'CHAT hold b-t-down outs="HOLD down chat.talk" passed=12 refused=4',
        'CHAT hold b-m4-up outs="HOLD up chat.talk" passed=12 refused=4',
        'CHAT hold b-t-up outs="HOLD up chat.talk" passed=12 refused=4',
        'CHAT hold b-S-down outs="TAP file.next" passed=12 refused=5',
        'CHAT hold b-S-rep1 outs="REPEAT file.next n=1 at=0.200" passed=12 refused=5',
        'CHAT hold b-S-rep2 outs="REPEAT file.next n=2 at=0.250" passed=12 refused=5',
        'CHAT hold b-S-up outs="" passed=12 refused=5',
        "CHAT hold keys preset=classic",
        'CHAT hold b-J-down outs="TAP screen.next" passed=12 refused=6',
        'CHAT hold b-J-rep1 outs="TAP screen.next" passed=12 refused=6',
        'CHAT hold b-J-rep2 outs="TAP screen.next" passed=12 refused=6',
        'CHAT hold b-J-up outs="" passed=12 refused=6'], f"C25 hold {find(lines, 'CHAT hold ')}")
    need(problems, find(lines, "CHAT foreign ") == ["CHAT foreign refused=0", "CHAT foreign refused=2", "CHAT foreign refused=6"],
         f"C25 hold refused {find(lines, 'CHAT foreign ')}")
    # I6: under B, Tab's LONG opened the session list and its release closed it
    need(problems, find(lines, "CHAT overlay ") == ['CHAT overlay kind=sessions title="セッション"', 'CHAT overlay kind=- title="-"'],
         f"C25 hold sessions {find(lines, 'CHAT overlay ')}")
    tabs = find(lines, "CHAT tabs ")
    need(problems, len(tabs) == 1 and json_tail(tabs[0], "current").startswith("board|") and field(tabs[0], "project") == PROJECT,
         f"C25 hold tabs {tabs}")
    # I11: board.freeLook is allowed on another project's tab (its right pane is the tab's own, as pointer.panel's).
    # A's board under B (brought to the front after the switch, as I4 shows B's page there), board.freeLook on the
    # buttons 4 and 7 (the scenario's map), the pointer over RegisterUseCase: 4 pressed begins it there (its line let
    # through, no refusal); 7 pressed too: its line let through, nothing more; 7 let go ends it (the first release);
    # 4 let go: its line only. Nothing refused
    lines = ran("c25look", [{"do": "board"}, page, {"do": "lookKeys"}] + on_b
                + [a_board, page, {"do": "foreign"}, {"do": "lookMove", "name": "RegisterUseCase"},
                   hold("4-down", 1, button=4), {"do": "look"}, hold("7-down", 1.1, button=7), {"do": "look"},
                   hold("7-up", 1.5, button=7, up=True), {"do": "look"}, hold("4-up", 1.6, button=4, up=True), {"do": "look"},
                   {"do": "foreign"}, {"do": "tabs"}], fps=True)
    need(problems, find(lines, "CHAT hold ") + find(lines, "CHAT look ") == [
        'CHAT hold 4-down outs="HOLD down board.freeLook" passed=1 refused=0',
        'CHAT hold 7-down outs="HOLD down board.freeLook" passed=2 refused=0',
        'CHAT hold 7-up outs="HOLD up board.freeLook" passed=3 refused=0',
        'CHAT hold 4-up outs="HOLD up board.freeLook" passed=4 refused=0',
        "CHAT look keys preset=fps",
        "CHAT look on=1 peek='RegisterUseCase'",
        "CHAT look on=1 peek='RegisterUseCase'",
        "CHAT look on=0 peek='-'",
        "CHAT look on=0 peek='-'"], f"C25 look {find(lines, 'CHAT hold ') + find(lines, 'CHAT look ')}")
    need(problems, find(lines, "CHAT foreign ") == ["CHAT foreign refused=0", "CHAT foreign refused=0"],
         f"C25 look refused {find(lines, 'CHAT foreign ')}")
    need(problems, not [x for x in lines if x.startswith(("CHAT no box", "CHAT no event", "CHAT look none"))],
         f"C25 look misses {[x for x in lines if x.startswith(('CHAT no box', 'CHAT no event', 'CHAT look none'))]}")
    tabs = find(lines, "CHAT tabs ")
    need(problems, len(tabs) == 1 and json_tail(tabs[0], "current").startswith("board|") and field(tabs[0], "project") == PROJECT,
         f"C25 look tabs {tabs}")
    found(lines, 1, "look")
    # back and forward (the review of 6d): each project has its own. A's board is in A's history (its part's page
    # opened from it); under B (A's page brought to the front), [ and ] have nothing (B has no pages); in A (A's
    # remembered page, the one left, in front: I4), [ opens the board and ] the part's page
    on_a = [{"do": "project", "id": PROJECT}]
    lines = ran("c25back", [{"do": "open"}, {"do": "board"}, {"do": "partPage", "name": "onSubmit"}, {"do": "tabs"}, {"do": "pages"}]
                + on_b + [a_part, {"do": "back"}] + tail + [{"do": "pages"}] + on_a + [{"do": "back"}] + tail + [{"do": "pages"}]
                + on_b + [a_board, {"do": "fwd"}] + tail + [{"do": "pages"}] + on_a + [{"do": "fwd"}] + tail + [{"do": "pages"}])
    found(lines, 2, "back")
    tabs = find(lines, "CHAT tabs ")
    cur = [json_tail(x, "current") for x in tabs]
    need(problems, len(tabs) == 5 and tabs[1] == tabs[0] and cur[2].startswith("board|") and tabs[3] == tabs[2] and tabs[4] == tabs[0]
         and len({field(x, "n") for x in tabs}) == 1, f"C25 back tabs {tabs}")
    need(problems, find(lines, "CHAT foreign ") == ["CHAT foreign refused=0"] * 4, f"C25 back refused {find(lines, 'CHAT foreign ')}")
    hs = [(int(field(x, "back") or -1), int(field(x, "fwd") or -1)) for x in find(lines, "CHAT pages ")]
    # the step board opens the spec's file, then g: A's back is the spec's file and the board. The first page
    # (はじめに: a heading's tab, no page to go to) is not recorded
    need(problems, hs == [(2, 0), (0, 0), (1, 1), (0, 0), (2, 0)], f"C25 back history {hs}")
    # A, B and A again (the review of 6d): A's back is A's pages only. a1, a2 in A, b1 in B (B's welcome page in front:
    # nothing recorded, I4), A again (a2, its remembered page, in front: not recorded), a3 in A (a2 goes to A's
    # history): [ in A opens a2
    a1, a2, a3 = (f"ios/Sources/VerifyApp/{n}.swift" for n in ("ApiClient", "EmailNormalizer", "PasswordStrength"))
    b1 = "android/app/src/main/java/com/example/verifyapp/ApiClient.kt"
    lines = ran("c25trip", [{"do": "file", "rel": a1}, {"do": "file", "rel": a2}, {"do": "pages"}] + on_b + [{"do": "file", "rel": b1}, {"do": "pages"}]
                + on_a + [{"do": "file", "rel": a3}, {"do": "pages"}, {"do": "back"}] + tail + [{"do": "pages"}])
    tabs = find(lines, "CHAT tabs ")
    need(problems, len(tabs) == 1 and json_tail(tabs[0], "current") == "file|" + a2 and field(tabs[0], "project") == PROJECT, f"C25 trip tabs {tabs}")
    need(problems, find(lines, "CHAT foreign ") == ["CHAT foreign refused=0"], f"C25 trip refused {find(lines, 'CHAT foreign ')}")
    hs = [(int(field(x, "back") or -1), int(field(x, "fwd") or -1)) for x in find(lines, "CHAT pages ")]
    need(problems, hs == [(1, 0), (0, 0), (2, 0), (1, 1)], f"C25 trip history {hs}")
    # a page recorded while another project's tab is shown (the review of 6d): it is that project's. A opens a2, then
    # a1 (a2 on A's back); B opens a file with A's a1 on screen (brought to the front: I4): B has no page to go back
    # to, and a1 goes on A's back. In A (a1, its remembered page, in front), A's back is a2 and a1: [ passes a1 by (the
    # page on screen as it is: I4c) and opens a2, a1 on the forward. a1's tab brought to the front: ] passes a1 by too
    # and opens nothing (the forward was a1 only)
    lines = ran("c25file", [{"do": "file", "rel": a2}, {"do": "file", "rel": a1}] + on_b
                + [{"do": "tabSelect", "rel": a1, "project": PROJECT}, {"do": "file", "rel": b1}, {"do": "pages"}, {"do": "back"}] + tail
                + on_a + [{"do": "pages"}, {"do": "back"}] + tail + [{"do": "pages"}, {"do": "tabSelect", "rel": a1, "project": PROJECT},
                          {"do": "fwd"}] + tail + [{"do": "pages"}, {"do": "backFill", "n": 205}])
    found(lines, 2, "file")
    # back keeps 200 pages for each project, the oldest go (the review of 6f): A's 0 pages and 205 more
    need(problems, find(lines, "CHAT backfill ") == ['CHAT backfill kept=200 oldest="fill/5.txt"'], f"C25 back limit {find(lines, 'CHAT backfill ')}")
    tabs = find(lines, "CHAT tabs ")
    need(problems, len(tabs) == 3 and json_tail(tabs[0], "current") == "file|" + b1 and field(tabs[0], "project") == "cvtest000002"
         and json_tail(tabs[1], "current") == "file|" + a2 and field(tabs[1], "project") == PROJECT
         and json_tail(tabs[2], "current") == "file|" + a1 and field(tabs[2], "project") == PROJECT, f"C25 file tabs {tabs}")
    hs = [(int(field(x, "back") or -1), int(field(x, "fwd") or -1)) for x in find(lines, "CHAT pages ")]
    need(problems, hs == [(0, 0), (2, 0), (0, 1), (0, 0)], f"C25 file history {hs}")
    need(problems, find(lines, "CHAT foreign ") == ["CHAT foreign refused=0"] * 3, f"C25 file refused {find(lines, 'CHAT foreign ')}")
    # I4c, the side that is not passed by (I4e): back's page and the page on screen differ in the place only, so [
    # opens it. The same file at another line: C25_RVM at line 10, then at line 80 (line 10 on A's back); [ opens line 10
    def carets(lines):
        return [(int(field(x, "line")), json_tail(x, "page")) for x in find(lines, "CHAT caret ")]
    def pages(lines):
        return [(int(field(x, "back") or -1), int(field(x, "fwd") or -1)) for x in find(lines, "CHAT pages ")]
    lines = ran("c25line", [{"do": "file", "rel": C25_RVM, "from": 10}, {"do": "file", "rel": C25_RVM, "from": 80}, {"do": "pages"},
                            {"do": "caret"}, {"do": "back"}, {"do": "pages"}, {"do": "caret"}])
    need(problems, pages(lines) == [(1, 0), (0, 1)], f"C25 line history {pages(lines)}")
    need(problems, carets(lines) == [(80, "file|" + C25_RVM), (10, "file|" + C25_RVM)], f"C25 line caret {carets(lines)}")
    # I4h (03 15.4): a click on a file's row of the tree is the outline's selection change and then its action; both
    # open the file, and only the first records (the page left). a1 opened (はじめに before it: no page), a2's row
    # clicked: one page on back. The caret moved to a2's line 5, [ opens a1 (not a2 at line 1, a second page of the click)
    sa = "docs/screens/json/register.spec.json"
    lines = ran("c25click", [{"do": "file", "rel": a1}, {"do": "pages"}, {"do": "navClick", "rel": a2}, {"do": "pages"}, {"do": "caret"},
                             {"do": "rechoose", "from": 5}, {"do": "caret"}, {"do": "back"}, {"do": "caret"}, {"do": "pages"}])
    need(problems, find(lines, "CHAT nav click=") == [f"CHAT nav click={a2} found=1"], f"C25 click row {find(lines, 'CHAT nav click=')}")
    need(problems, pages(lines) == [(0, 0), (1, 0), (0, 1)], f"C25 click history {pages(lines)}")
    need(problems, carets(lines) == [(1, "file|" + a2), (5, "file|" + a2), (1, "file|" + a1)], f"C25 click caret {carets(lines)}")
    # later-a (I4h's other ways): a file's row double clicked; clicked, then pressed again with ⌘; clicked, then Return
    # (item.open) in the list: each one page on back (a1 left)
    for tag, more in (("dbl", [{"do": "navClick", "rel": a2, "count": 2}]),
                      ("cmd", [{"do": "navClick", "rel": a2}, {"do": "navClick", "rel": a2, "cmd": True}]),
                      ("ret", [{"do": "navClick", "rel": a2}, {"do": "setFocus", "which": "nav"}, {"do": "foPerform", "action": "item.open"}])):
        lines = ran("c25" + tag, [{"do": "file", "rel": a1}] + more + [{"do": "pages"}, {"do": "caret"}])
        need(problems, pages(lines) == [(1, 0)], f"C25 {tag} history {pages(lines)}")
        need(problems, [p for _, p in carets(lines)] == ["file|" + a2], f"C25 {tag} caret {carets(lines)}")
    # later-a A4: a double click on a screen's row (the list of screens) opens its page once and records once (a1 left)
    lines = ran("c25screen2", [{"do": "file", "rel": a1}, {"do": "navClick", "mode": "screens", "rel": sa, "count": 2}, {"do": "pages"},
                               {"do": "caret"}])
    need(problems, find(lines, "CHAT nav click=") == [f"CHAT nav click={sa} found=1"], f"C25 screen row {find(lines, 'CHAT nav click=')}")
    need(problems, pages(lines) == [(1, 0)], f"C25 screen double history {pages(lines)}")
    # later-a-b: the screens' view the board, the spec's file on screen (as T shows it): its screen's row opens the board,
    # and the file's page goes on back; [ opens it again
    lines = ran("c25screenfile", [{"do": "screenView", "view": "board"}, {"do": "file", "rel": sa},
                                  {"do": "navClick", "mode": "screens", "rel": sa}, {"do": "pages"}, {"do": "back"}, {"do": "caret"},
                                  {"do": "screenView", "view": "file"}])
    need(problems, pages(lines) == [(1, 0)], f"C25 screen file history {pages(lines)}")
    need(problems, [p for _, p in carets(lines)] == ["file|" + sa], f"C25 screen file back {carets(lines)}")
    # later-a A5: an AI change's row and a git row, clicked (select and action) and double clicked: each diff built once
    lines = ran("c25diffrow", [{"do": "file", "rel": a1}, {"do": "navRowActs", "kind": "change", "rel": a2, "count": 1},
                               {"do": "navRowActs", "kind": "change", "rel": a2, "count": 2},
                               {"do": "navRowActs", "kind": "git", "rel": a3, "count": 2},
                               # later-a-b: a file whose net falls back to the steps (an edit in a copy): clicked, then double clicked
                               {"do": "navRowActs", "kind": "change", "rel": a1, "place": "copy", "count": 1},
                               {"do": "navRowActs", "kind": "change", "rel": a1, "place": "copy", "count": 2}, {"do": "pages"}])
    need(problems, find(lines, "CHAT diff builds=") == [f"CHAT diff builds=1 page=diff|{a2}", f"CHAT diff builds=0 page=diff|{a2}",
                                                        f"CHAT diff builds=1 page=diff|{a3}", f"CHAT diff builds=1 page=diff|{a1}",
                                                        f"CHAT diff builds=0 page=diff|{a1}"], f"C25 diff rows {find(lines, 'CHAT diff builds=')}")
    # I4h: back opens a spec's file page as it was recorded. The step board opens the spec's file, then g (the board
    # remembered as the screens' view): [ opens the spec's file page, not the board again; ] the board
    lines = ran("c25specback", [{"do": "board"}, {"do": "caret"}, {"do": "pages"}, {"do": "back"}, {"do": "caret"}, {"do": "pages"},
                                {"do": "fwd"}, {"do": "caret"}, {"do": "pages"}])
    need(problems, [p for _, p in carets(lines)] == ["board|" + sa, "file|" + sa, "board|" + sa], f"C25 specback pages {carets(lines)}")
    need(problems, pages(lines) == [(1, 0), (0, 1), (1, 0)], f"C25 specback history {pages(lines)}")
    # the board with another part chosen: onSubmit chosen and its part's page opened (the board with onSubmit on A's
    # back, after the spec's file the step board opened), the board brought to the front and RegisterUseCase chosen; [
    # opens the board with onSubmit chosen
    lines = ran("c25sel", [{"do": "board"}, {"do": "part", "name": "onSubmit"}, {"do": "partPage", "name": "onSubmit"}, a_board,
                           {"do": "part", "name": "RegisterUseCase"}, {"do": "boardNow"}, {"do": "pages"}, {"do": "back"},
                           {"do": "boardNow"}, {"do": "pages"}, {"do": "tabs"}])
    found(lines, 1, "sel")
    need(problems, find(lines, "CHAT board ") == [board("RegisterUseCase", 0, "-"), board("onSubmit", 0, "-")],
         f"C25 sel board {find(lines, 'CHAT board ')}")
    need(problems, pages(lines) == [(2, 0), (1, 1)], f"C25 sel history {pages(lines)}")
    tabs = find(lines, "CHAT tabs ")
    need(problems, len(tabs) == 1 and json_tail(tabs[0], "current").startswith("board|") and field(tabs[0], "project") == PROJECT,
         f"C25 sel tabs {tabs}")
    # a diff in front: a2, a1 and a3 (a1 at line 1 on A's back), then a1's diff with its caret on a1's line 1 (rechoose:
    # the diff's place is the page's on back); [ opens a1's file page (a diff is not its file's page)
    lines = ran("c25diff", [{"do": "file", "rel": a2}, {"do": "file", "rel": a1}, {"do": "file", "rel": a3}, {"do": "aiDiff", "rel": a1},
                            {"do": "rechoose", "from": 1}, {"do": "caret"}, {"do": "pages"}, {"do": "back"}, {"do": "pages"}, {"do": "caret"}])
    need(problems, pages(lines) == [(2, 0), (1, 1)], f"C25 diff history {pages(lines)}")
    need(problems, carets(lines) == [(1, "diff|" + a1), (1, "file|" + a1)], f"C25 diff caret {carets(lines)}")
    # another change (I4f): onSubmit chosen on A's board, the same tab read from the branch c25-board (boardChange: the
    # board with no change on A's back) and onSubmit chosen again, so that the change alone differs; [ opens the board
    # with no change (its change back), onSubmit chosen, and ] the board read from c25-board again. Back's page under
    # the board is the spec's file, which opens the same board with no change (the board view g remembered): passed
    # by, the board shows that only in the counts; forward has nothing under it, so a pass shows in the change too
    def changes(lines):
        return [json_tail(x, "id") for x in find(lines, "CHAT change ")]
    lines = ran("c25chg", [{"do": "board"}, {"do": "part", "name": "onSubmit"}, {"do": "changeNow"},
                           {"do": "boardChange", "branch": "c25-board"}, {"do": "part", "name": "onSubmit"}, {"do": "changeNow"},
                           {"do": "boardNow"}, {"do": "pages"}, {"do": "back"}, {"do": "changeNow"}, {"do": "boardNow"}, {"do": "pages"},
                           {"do": "fwd"}, {"do": "changeNow"}, {"do": "boardNow"}, {"do": "pages"}],
                branch=True)
    need(problems, changes(lines) == ["-", "b||c25-board", "-", "b||c25-board"], f"C25 chg ids {changes(lines)}")
    need(problems, find(lines, "CHAT board ") == [board("onSubmit", 0, "-")] * 3, f"C25 chg board {find(lines, 'CHAT board ')}")
    need(problems, pages(lines) == [(2, 0), (1, 1), (2, 0)], f"C25 chg history {pages(lines)}")
    need(problems, not [x for x in lines if x.startswith("VERIFY timeout")], f"C25 chg timeout {[x for x in lines if x.startswith('VERIFY timeout')]}")
    # another project's tab in front (I4f): a1 and a2 in A (a1 at line 1 on A's back), a1 in B (B's own, at line 1); in
    # A, B's a1 brought to the front: the same path and place, another project's page, so [ opens A's a1 (the page left
    # goes on B's forward: A has 0 and 0)
    lines = ran("c25proj", [{"do": "file", "rel": a1}, {"do": "file", "rel": a2}] + on_b + [{"do": "file", "rel": a1}] + on_a
                + [{"do": "tabSelect", "rel": a1, "project": "cvtest000002"}, {"do": "tabs"}, {"do": "caret"}, {"do": "pages"}, {"do": "back"}]
                + tail + [{"do": "caret"}, {"do": "pages"}])
    found(lines, 1, "proj")
    tabs = find(lines, "CHAT tabs ")
    need(problems, len(tabs) == 2 and [json_tail(x, "current") for x in tabs] == ["file|" + a1] * 2
         and [field(x, "project") for x in tabs] == ["cvtest000002", PROJECT], f"C25 proj tabs {tabs}")
    need(problems, carets(lines) == [(1, "file|" + a1)] * 2, f"C25 proj caret {carets(lines)}")
    need(problems, pages(lines) == [(1, 0), (0, 0)], f"C25 proj history {pages(lines)}")
    need(problems, find(lines, "CHAT foreign ") == ["CHAT foreign refused=0"], f"C25 proj refused {find(lines, 'CHAT foreign ')}")
    # A's spec page on screen under B (the review of 6f): a link's jump stays on the page and records it (A's); Enter
    # opens nothing from another project's tab (refused, nothing recorded)
    # m, g and b too: each refused, the tab stays A's spec page (brought to the front under B: I4)
    a_spec = {"do": "tabSelect", "rel": "docs/screens/json/register.spec.json", "project": PROJECT}
    lines = ran("c25spec", [{"do": "specItem", "title": "onSubmit"}, {"do": "pages"}, {"do": "tabs"}] + on_b + [a_spec, {"do": "specLocal"}, {"do": "pages"},
                {"do": "specEnter"}, {"do": "pages"}, {"do": "call", "fn": "m"}, {"do": "call", "fn": "g"}, {"do": "call", "fn": "b"},
                {"do": "tabs"}, {"do": "foreign"}] + on_a + [{"do": "pages"}])
    found(lines, 1, "spec")
    hs = [(int(field(x, "back") or -1), int(field(x, "fwd") or -1)) for x in find(lines, "CHAT pages ")]
    need(problems, hs == [(0, 0), (0, 0), (0, 0), (1, 0)], f"C25 spec history {hs}")
    need(problems, find(lines, "CHAT foreign ") == ["CHAT foreign refused=4"], f"C25 spec refused {find(lines, 'CHAT foreign ')}")
    tabs = find(lines, "CHAT tabs ")
    need(problems, len(tabs) == 2 and tabs[0] == tabs[1] and field(tabs[0], "project") == PROJECT and json_tail(tabs[0], "current").startswith("file|"),
         f"C25 spec tabs {tabs}")
    # A's spec page under B (6i): its binding and API items give no hint (A's own do), and the attribute panel reads
    # A's strings (A and B hold other values for the same key)
    lines = ran("c25spec-read", [{"do": "specItem", "title": "onSubmit"}, {"do": "specSel", "kind": "binding"}, {"do": "hintWait"},
                                 {"do": "specSel", "kind": "api"}, {"do": "hintWait"}] + on_b
                + [a_spec, {"do": "specSel", "kind": "binding"}, {"do": "hintWait"}, {"do": "status"}, {"do": "specSel", "kind": "api"}, {"do": "hintWait"},
                   {"do": "attrs", "id": "submit_button", "key": C25_KEY}, {"do": "tabs"}], strings=True)
    found(lines, 1, "spec-read")
    hints = find(lines, "CHAT hint ")
    need(problems, len(hints) == 4 and "CHAT hint '-'" not in hints[:2] and hints[2:] == ["CHAT hint '-'"] * 2, f"C25 spec hints {hints}")
    need(problems, find(lines, "CHAT status ") == ["CHAT status 'docs/screens/json/register.spec.json:21  ·  表示（m で JSON）'"],
         f"C25 spec status {find(lines, 'CHAT status ')}")
    need(problems, find(lines, "CHAT attrs ") == ['CHAT attrs "c25_label\\nja  A の文字\\nen  A text"'], f"C25 spec attrs {find(lines, 'CHAT attrs ')}")
    tabs = find(lines, "CHAT tabs ")
    need(problems, len(tabs) == 1 and field(tabs[0], "project") == PROJECT, f"C25 spec read tabs {tabs}")
    # the same file in A and B (the review of 6d): B's own tab, not A's (no notice of another project's tab)
    lines = ran("c25same-file", [{"do": "open"}, {"do": "file", "rel": a1}, {"do": "tabs"}] + on_b + [{"do": "file", "rel": a1}, {"do": "tabs"}, {"do": "ctx"}, {"do": "notices"}])
    tabs = find(lines, "CHAT tabs ")
    need(problems, len(tabs) == 2 and field(tabs[0], "project") == PROJECT and field(tabs[1], "project") == "cvtest000002"
         and json_tail(tabs[1], "current") == "file|" + a1 and field(tabs[1], "n") == field(tabs[0], "n"), f"C25 same file tabs {tabs}")
    need(problems, notices_of(lines) == [[]], f"C25 same file notices {notices_of(lines)}")
    ctx = find(lines, "CHAT ctx ")
    need(problems, len(ctx) == 1 and field(ctx[0], "kind") == "code" and field(ctx[0], "files") == "1", f"C25 same file ctx {ctx}")
    # the same spec page in A and B (openSpecVisual, as for files)
    lines = ran("c25same-spec", [{"do": "specItem", "title": "onSubmit"}, {"do": "tabs"}] + on_b
                + [{"do": "specItem", "title": "onSubmit"}, {"do": "tabs"}, {"do": "notices"}])
    tabs = find(lines, "CHAT tabs ")
    need(problems, len(tabs) == 2 and field(tabs[0], "project") == PROJECT and field(tabs[1], "project") == "cvtest000002"
         and json_tail(tabs[1], "current") == json_tail(tabs[0], "current") and field(tabs[1], "n") == field(tabs[0], "n"),
         f"C25 same spec tabs {tabs}")
    need(problems, notices_of(lines) == [[]], f"C25 same spec notices {notices_of(lines)}")
    # a fold of A's board under B (the review of 6d): Enter folds (it opens nothing), no beep
    lines = ran("c25group", [{"do": "open"}, {"do": "board", "which": "large"}, {"do": "group"}, {"do": "groupOpen"}, {"do": "tabs"}] + on_b
                + [a_board, {"do": "activate"}, {"do": "groupOpen"}] + tail)
    found(lines, 1, "group")
    tabs = find(lines, "CHAT tabs ")
    need(problems, len(tabs) == 2 and tabs[0] == tabs[1], f"C25 group tabs {tabs}")
    need(problems, find(lines, "CHAT foreign ") == ["CHAT foreign refused=0"], f"C25 group refused {find(lines, 'CHAT foreign ')}")
    need(problems, find(lines, "CHAT group ") == ["CHAT group open=0", "CHAT group open=1"], f"C25 group folded {find(lines, 'CHAT group ')}")
    # e under B (the review of 6f): A's file, folder (dir/), board and part's tabs start nothing (refused or a beep);
    # A's and B's own files would start the editor (the plan only: nothing is started). Each of A's tabs is brought to
    # the front under B (I4)
    lines = ran("c25editor", [{"do": "file", "rel": a1}, {"do": "editor"}] + on_b + [{"do": "tabSelect", "rel": a1, "project": PROJECT}, {"do": "editor"}]
                + on_a + [{"do": "untracked", "rel": "drafts/"}] + on_b + [{"do": "tabSelect", "rel": "drafts/"}, {"do": "editor"}]
                + on_a + [{"do": "untracked", "rel": "drafts/c25-note.txt"}] + on_b
                + [{"do": "tabSelect", "rel": "drafts/c25-note.txt", "project": PROJECT}, {"do": "navScreen", "name": "register"}, {"do": "railKinds"}]
                + on_a + [{"do": "board"}] + on_b + [a_board, {"do": "editor"}]
                + on_a + [{"do": "partPage", "name": "onSubmit"}] + on_b + [a_part, {"do": "editor"}, {"do": "file", "rel": b1}, {"do": "editor"}] + tail)
    found(lines, 5, "editor")
    plans = [x.removeprefix("CHAT editor plan=") for x in find(lines, "CHAT editor ")]
    own_b = len(plans) == 6 and plans[5].startswith("run exe=") and field(plans[5], "exe") in ("code", "open") and \
        (json_tail(plans[5], "args") or "").split(" ")[-1].split(":")[0] == "ApiClient.kt"
    need(problems, plans[:5] == ['run exe=xed args="-l 1 ApiClient.swift"', "refused", "beep", "refused", "refused"] and own_b,
         f"C25 editor plans {plans}")
    need(problems, find(lines, "CHAT foreign ") == ["CHAT foreign refused=0"], f"C25 editor refused {find(lines, 'CHAT foreign ')}")
    # 6j (4): A's untracked file's tab (a message with A's id: the first guard of updateRail) shows no chain of B's
    # screen chosen in the nav (a folder's tab has no project: it is no other project's tab)
    need(problems, find(lines, "CHAT nav screen=") == ["CHAT nav screen=register found=1 chain=register"]
         and find(lines, "CHAT rail kinds=") == ["CHAT rail kinds=message"],
         f"C25 editor rail {find(lines, 'CHAT nav screen=')} {find(lines, 'CHAT rail kinds=')}")
    c25_other_tab(problems, ran, on_b, on_a, a1, found)


# 6h: A's RegisterViewModel.swift with a long first line in A's checkout only (B is copied before): a git hunk, an
# uncommitted change to review, and a line w reads whole from A's file
C25_RVM = "ios/Sources/VerifyApp/RegisterViewModel.swift"
C25_LONG = "// " + "long line " * 260
C25_WT_LONG = "// " + "worktree line " * 230
C25_KEY = "c25_label"


def c25_other_tab(problems, ran, on_b, on_a, a1, found):
    # 6h (the review of 6g): on another project's tab only the actions of the list are done (KeyMap.onOtherProjectTab),
    # the rest refused at one place before perform; the rail's rows that open, and the review page's button, refused too
    # 6i (the review of 6h): nothing read from the current project is shown: no hint, no git state or AI mark in the
    # status bar, no AI change, commit or chain in the rail, the nav's selection stays; Enter is refused on the page
    # only (a row of the nav is B's and opens); a diff tab's rows that open are refused
    keys = [{"do": "navSel"}, {"do": "tabSelect", "rel": C25_RVM}, {"do": "navSel"}, {"do": "chain"}, {"do": "railKinds"},
            {"do": "status"}, {"do": "keyState", "tag": "h0"},
            # allowed: w (A's line, whole), Esc, y (the place: a line, no pasteboard), j
            key("h-w", "w", 13), {"do": "overlayLine"}, key("h-escape"), key("h-y", "y", 16), key("h-j", "j", 38),
            {"do": "hintWait"}, {"do": "status"}, {"do": "navSel"}, {"do": "keyState", "tag": "h1"}, {"do": "foreign"},
            # refused: 1 (the chain's slot), v, J, Enter on a git hunk's row of the rail, and that row clicked
            key("h-1", "1", 18), key("h-v", "v", 9), key("h-J", "J", 38, ["shift"]),
            {"do": "railRow", "kind": "ghunk"}, key("h-return"), {"do": "railActivate"},
            {"do": "keyState", "tag": "h2"}, {"do": "foreign"},
            # 6i: Enter on the page refused; A's diff tab: its row of the view clicked, refused
            {"do": "tabSelect", "rel": C25_RVM}, key("h-return"), {"do": "keyState", "tag": "h3"}, {"do": "status"}, {"do": "foreign"},
            # the notice goes when the caret moves
            key("h-j2", "j", 38), {"do": "status"},
            {"do": "tabSelect", "rel": a1, "view": "diff"}, {"do": "railKinds"}, {"do": "railRow", "kind": "diffView"},
            {"do": "railActivate"}, {"do": "status"}, {"do": "tabs"}, {"do": "foreign"},
            # 6j (4): A's a1 in front, B's screen chosen in the nav (its chain previewed): no chain; t: the tree again
            {"do": "tabSelect", "rel": a1, "project": PROJECT}, {"do": "navScreen", "name": "register"}, {"do": "railKinds"},
            key("h-t", "t", 17),
            # 6i: Enter on B's row in the nav opens B's file
            {"do": "navRow", "rel": a1}, key("h-return"), {"do": "tabs"}, {"do": "foreign"}]
    # (keys-c) B has an AI edit of A's file's path (in memory), so that the rail and the status bar of A's tab would show
    # it if they read the current project
    # 6j (3): A has an AI edit of a1 (in memory) when a1's tab is shown; after the switch to B (B's welcome page in
    # front: I4) a1's tab brought to the front, the rail is laid out for B (A's git hunks and outline only) and the
    # status bar has the place only
    # 6j (4): at the end, A's RegisterViewModel.swift (a file of B's register chain) in front, B's screen chosen in the
    # nav: the rail shows no chain
    # 6k (1): then back in A (its remembered page a1 in front: I4) with RegisterViewModel.swift brought to the front: its
    # chain, not "out of the chain"; (2): the status bar right after the first switch, before B is read (no review
    # tab): the place only. I4d: the rail right after the first switch too (railNow), before a1's tab is brought to the
    # front: laid out for B by selectProject (no AI edit of A's). The chain frontChain makes, seen before a page that
    # docChanged makes a chain for: right after A is picked (A's RegisterViewModel.swift, its own page now, in front
    # when picked; the remembered a1 that comes to the front is no screen's file, so docChanged leaves the chain), and
    # A picked again with RegisterViewModel.swift in front (the page stays: no docChanged)
    # 6l: frontChain makes no chain for another project's tab (A's RegisterViewModel.swift in front, B picked: B, a copy
    # of A, has the same file in its register chain; B's remembered page, its a1, comes to the front and makes no chain
    # of its own) nor for a diff (back in A, A's diff tab of it in front, A picked again: the page stays, I4b)
    ends = [{"do": "tabSelect", "rel": C25_RVM}, {"do": "navScreen", "name": "register"}, {"do": "railKinds"}]
    excl = ([{"do": "aiDiff", "rel": C25_RVM}, {"do": "tabSelect", "rel": C25_RVM}] + on_b + [{"do": "chain"}]
            + on_a + [{"do": "tabSelect", "rel": C25_RVM, "view": "diff"}] + on_a + [{"do": "chain"}])
    lines = ran("c25keys", [{"do": "aiDiff", "rel": a1}, {"do": "file", "rel": C25_RVM, "from": 1}, {"do": "aiEditMem", "rel": a1},
                            {"do": "file", "rel": a1}, {"do": "project", "id": "cvtest000002", "statusNow": True, "railNow": True},
                            {"do": "tabSelect", "rel": a1, "project": PROJECT}, {"do": "railKinds"}, {"do": "status"}]
                + [{"do": "aiEditMem", "rel": C25_RVM}] + keys + ends
                + on_a + [{"do": "chain"}, {"do": "tabSelect", "rel": C25_RVM, "project": PROJECT}, {"do": "chain"}, {"do": "railKinds"},
                          {"do": "railTitle"}] + on_a + [{"do": "chain"}]
                + excl, dirty=True)
    need(problems, find(lines, "CHAT statusNow ") == [f"CHAT statusNow '{a1}:1'"], f"C25 keys status now {find(lines, 'CHAT statusNow ')}")
    need(problems, find(lines, "CHAT railNow ") == ["CHAT railNow kinds=header,decl"], f"C25 keys rail now {find(lines, 'CHAT railNow ')}")
    need(problems, find(lines, "CHAT chain ") == ["CHAT chain screen=-"] + ["CHAT chain screen=register"] * 3 + ["CHAT chain screen=-"] * 2,
         f"C25 keys chain {find(lines, 'CHAT chain ')}")
    # back in A (6l: the whole line): the chain's head; the file's git change (A's first line); the chain's heading; the
    # register chain's slots (a run of empty slots is one slot; the tests' slot has its summary row)
    back = find(lines, "CHAT rail kinds=")[5:]
    title = find(lines, "CHAT rail title=")
    need(problems, back == ["CHAT rail kinds=message,header,message,ghunk,header,slot,chainFile,slot,chainFile,slot,chainFile,"
                            "slot,chainFile,slot,message,chainFile,slot,chainFile"]
         and title == ["CHAT rail title='チェーン: register'"], f"C25 keys back in A {back} {title}")
    found(lines, 9, "keys")
    need(problems, find(lines, "CHAT foreign ") == ["CHAT foreign refused=0", "CHAT foreign refused=5", "CHAT foreign refused=6",
                                                     "CHAT foreign refused=7", "CHAT foreign refused=7"], f"C25 keys refused {find(lines, 'CHAT foreign ')}")
    need(problems, find(lines, "CHAT overlay ") == [f'CHAT overlay kind=peek title="行 1 の全体（{len(C25_LONG):,} 文字）"'],
         f"C25 keys w {find(lines, 'CHAT overlay ')}")
    need(problems, find(lines, "VERIFY pasteboard ") == [f"VERIFY pasteboard '{C25_RVM}:1'"], f"C25 keys y {find(lines, 'VERIFY pasteboard ')}")
    need(problems, find(lines, "CHAT rail row=") == ["CHAT rail row=ghunk found=1", "CHAT rail row=diffView found=1"], f"C25 keys rail {find(lines, 'CHAT rail row=')}")
    # the rail: A's git hunks and outline only (no AI change, commit or chain); the diff tab: its own rows. 6j: after
    # the switch, A's a1 brought to the front, laid out for B (its outline only: no AI edit of A's); with B's screen chosen in the nav,
    # A's a1 (not in the chain) and RegisterViewModel.swift (in it) show no chain
    need(problems, find(lines, "CHAT rail kinds=")[:5] == ["CHAT rail kinds=header,decl",
                                                            "CHAT rail kinds=header,message,ghunk,header,decl",
                                                            "CHAT rail kinds=header,diffView,header,message,step,header,hunk",
                                                            "CHAT rail kinds=header,decl", "CHAT rail kinds=header,message,ghunk,header,decl"],
         f"C25 keys rail kinds {find(lines, 'CHAT rail kinds=')}")
    need(problems, find(lines, "CHAT nav screen=") == ["CHAT nav screen=register found=1 chain=register"] * 2,
         f"C25 keys screen {find(lines, 'CHAT nav screen=')}")
    # the nav: B's selection stays when A's tab is shown and its caret moves
    navs = find(lines, "CHAT nav sel=")
    need(problems, len(navs) == 3 and navs[0] == navs[1] == navs[2], f"C25 keys nav {navs}")
    # the status bar: the place only (no tag, git state, AI mark or hint); after a refusal its notice
    note = "  ·  別のプロジェクトのタブでは使えません"
    need(problems, find(lines, "CHAT status ") == [f"CHAT status '{a1}:1'", f"CHAT status '{C25_RVM}:1'", f"CHAT status '{C25_RVM}:2'", f"CHAT status '{C25_RVM}:2{note}'",
                                                    f"CHAT status '{C25_RVM}:3'", f"CHAT status '{a1}  ·  差分 まとめ 1 塊（AI の編集 1 回）    セッション c25{note}'"],
         f"C25 keys status {find(lines, 'CHAT status ')}")
    need(problems, find(lines, "CHAT hint ") == ["CHAT hint '-'"], f"C25 keys hint {find(lines, 'CHAT hint ')}")
    st = {x.split(":", 1)[0]: x.split(":", 1)[1] for x in lines if x.startswith("KEY h")}
    h0, h1, h2, h3 = st.get("KEY h0", ""), st.get("KEY h1", ""), st.get("KEY h2", ""), st.get("KEY h3", "")
    need(problems, " doc=RegisterViewModel.swift:1 " in h0 and h1 == h0.replace(" doc=RegisterViewModel.swift:1 ", " doc=RegisterViewModel.swift:2 ")
         and h2 == h1 and h3 == h2.replace(" focus=rail ", " focus=code "), f"C25 keys pages {st}")
    tabs = find(lines, "CHAT tabs ")
    need(problems, len(tabs) == 2 and field(tabs[0], "project") == PROJECT and json_tail(tabs[0], "current").startswith("diff|")
         and field(tabs[1], "project") == "cvtest000002" and json_tail(tabs[1], "current") == "file|" + a1
         and field(tabs[1], "n") == field(tabs[0], "n"), f"C25 keys tabs {tabs}")
    # the list itself (every action of the table, written by hand), and the review page's button on A's review under
    # B (6i: it is pressed, and refused there with the notice; the page is laid out again for B, gray, with A's record
    # under it); back in A, pressed again: the action begins. The review's tab brought to the front under B (I4)
    # 6j (1): B's own file is in front when going back to A (the review's tab behind; I4: the review, A's remembered
    # page, comes to the front); shown again, it is laid out for A
    a_review = {"do": "tabSelect", "view": "review"}
    lines = ran("c25review", [{"do": "foreignList"}, {"do": "review"}, {"do": "reviewDecideAll"}, {"do": "reviewRecord", "detail": "A の記録"},
                              {"do": "reviewButton"},
                              {"do": "tabs"}] + on_b
                + [a_review, {"do": "reviewButton"}, {"do": "reviewPress"}, {"do": "status"}, {"do": "tabs"}, {"do": "foreign"},
                   {"do": "file", "rel": a1}] + on_a
                + [a_review, {"do": "reviewButton"}, {"do": "reviewPress"}], dirty=True)
    want = ["CHAT foreign " + x for x in (FIX / "foreign-actions.txt").read_text(encoding="utf-8").splitlines() if x and not x.startswith("#")]
    got = [x for x in find(lines, "CHAT foreign ") if not x.startswith("CHAT foreign refused=")]
    need(problems, got == want, f"C25 list {[x for x in got if x not in want][:4]} {[x for x in want if x not in got][:4]} {len(got)}/{len(want)}")
    need(problems, find(lines, "CHAT foreign refused=") == ["CHAT foreign refused=1"], f"C25 review refused {find(lines, 'CHAT foreign refused=')}")
    found(lines, 2, "review")
    need(problems, find(lines, "CHAT review press ") == [f"CHAT review press project={PROJECT} canPress=0 press=1",
                                                         f"CHAT review press project={PROJECT} canPress=1 press=1"], f"C25 review press {find(lines, 'CHAT review press ')}")
    rec = "指示を送れなかった: A の記録"
    need(problems, find(lines, "CHAT review button ") == [f"CHAT review button gray=0 line='{rec}'", f"CHAT review button gray=1 line='{rec}'",
                                                          f"CHAT review button gray=0 line='{rec}'"], f"C25 review button {find(lines, 'CHAT review button ')}")
    sts = find(lines, "CHAT status ")
    need(problems, len(sts) == 1 and sts[0].endswith("  ·  別のプロジェクトのタブでは使えません'"), f"C25 review status {sts}")
    begun = [x for x in lines if x.startswith("ACTION ") and " begin " in x]
    tabs = find(lines, "CHAT tabs ")
    need(problems, len(begun) == 1 and lines.index(begun[0]) > lines.index(sts[0]) if sts and begun else False, f"C25 review begun {begun}")
    need(problems, len(tabs) == 2 and tabs[0] == tabs[1] and json_tail(tabs[0], "current").startswith("review|"), f"C25 review tabs {tabs}")
    # 6k (5), 6l: B's summary has a session's last edit (in memory); back in A, A's uncommitted change is made by that
    # session, whose last edit in A is at another time; its review's header, as laid out, has A's time; under B (the
    # review laid out again there, B's last edit set before, its tab brought to the front: I4) it is still A's, and
    # shown once more the same
    made = "CHAT review made='作成: AI エージェント（01/02 03:04）'"
    lines = ran("c25author", on_b + [{"do": "touchMem", "sid": "c25-author", "at": "2026-02-03 04:05"}] + on_a
                + [{"do": "authorMem", "sid": "c25-author", "at": "2026-01-02 03:04"}, {"do": "review"}, {"do": "reviewMade"}]
                + on_b + [a_review, {"do": "reviewMade"}, a_review, {"do": "reviewMade"}], dirty=True)
    need(problems, find(lines, "CHAT review made=") == [made] * 3, f"C25 author made {find(lines, 'CHAT review made=')}")
    found(lines, 2, "author")
    # w on a change's file (6i): the line is read from the change's tree (a worktree of A with a line of its own)
    lines = ran("c25change", [{"do": "changeFile", "branch": "", "rel": C25_RVM, "line": 1, "kind": "uncommitted", "dirName": "c25-wt"},
                              {"do": "tabs"}, key("cw-w", "w", 13), {"do": "overlayLine"}], worktree=True)
    tabs = find(lines, "CHAT tabs ")
    need(problems, len(tabs) == 1 and json_tail(tabs[0], "current") == "diff|" + C25_RVM, f"C25 change tabs {tabs}")
    need(problems, find(lines, "CHAT overlay ") == [f'CHAT overlay kind=peek title="行 1 の全体（{len(C25_WT_LONG):,} 文字）"'],
         f"C25 change w {find(lines, 'CHAT overlay ')}")


def c25_run(name: str, steps: list, dirty: bool = False, strings: bool = False, worktree: bool = False,
            fps: bool = False, branch: bool = False) -> tuple[list[str], str]:
    """C25: project A (the verification fixture) and B (a copy of A's files in its own repository, committed with the
    case's git identity), a session in each; the steps run in A first. dirty: A's C25_RVM gets C25_LONG as its first
    line after B is copied (6h). strings: the register layout's button text is the strings key C25_KEY, with a value
    of its own in A and in B (6i). worktree: A's repository gets the worktree c25-wt whose C25_RVM has C25_WT_LONG as
    its first line, uncommitted (6i). fps: keys.json with the preset fps and nothing else, given with --keys (6l).
    branch: A's repository gets the branch c25-board in the worktree c25-board, with one commit (README.md, one line, added),
    as T-CX-13 makes its change (I4f)"""
    c = prepare(name, repo=False)
    (c.dir / "gitconfig").write_text(GITCONFIG, encoding="utf-8")       # before the first git (no identity of this machine)
    f = verify_fixture(c)
    c.repo = Path(f["repo"]).resolve()
    res = Path("docs/screens/layouts/Resources/strings.json")
    if strings:
        lay = c.repo / "docs/screens/layouts/register.json"
        lay.write_text(lay.read_text(encoding="utf-8").replace('"text": "登録する"', f'"text": "{C25_KEY}"'), encoding="utf-8")
        (c.repo / res).parent.mkdir(parents=True, exist_ok=True)
        (c.repo / res).write_text(json.dumps({"register": {C25_KEY: {"ja": "A の文字", "en": "A text"}}}, ensure_ascii=False), encoding="utf-8")
    b = c.dir / "b-repo"
    shutil.copytree(c.repo, b, ignore=shutil.ignore_patterns(".git"))
    if strings:
        (b / res).write_text(json.dumps({"register": {C25_KEY: {"ja": "B の文字", "en": "B text"}}}, ensure_ascii=False), encoding="utf-8")
    c.git("init", "-q", "-b", "main", cwd=b)
    c.git("add", "-A", cwd=b); c.git("commit", "-q", "-m", "b", cwd=b)
    author = c.git("log", "-1", "--format=%an <%ae> / %cn <%ce>", cwd=b)
    if dirty:
        f_rvm = c.repo / C25_RVM
        f_rvm.write_text(C25_LONG + "\n" + f_rvm.read_text(encoding="utf-8"), encoding="utf-8")
    if worktree:
        wt = c.dir / "c25-wt"
        c.git("worktree", "add", "-q", "-b", "c25-wt", str(wt), "HEAD", cwd=c.repo)
        f_rvm = wt / C25_RVM
        f_rvm.write_text(C25_WT_LONG + "\n" + f_rvm.read_text(encoding="utf-8"), encoding="utf-8")
    if branch:
        bw = c.dir / "c25-board"
        c.git("worktree", "add", "-q", "-b", "c25-board", str(bw), "HEAD", cwd=c.repo)
        with open(bw / "README.md", "a", encoding="utf-8") as fh:
            fh.write("board\n")
        c.git("add", "-A", cwd=bw); c.git("commit", "-q", "-m", "a change for the board", cwd=bw)
    projects = [{"id": PROJECT, "name": "cv-actions/", "displayRoot": str(c.repo), "jsonui": True, "order": 0},
                {"id": "cvtest000002", "name": "b-repo/", "displayRoot": str(b), "jsonui": True, "order": 1}]
    snap = snapshot(c, [session(SID), session(SID_B, projectId="cvtest000002", cwd=str(b))], projects)
    cfg = json.loads(Path(f["scenario"]).read_text(encoding="utf-8"))
    cfg["project"] = PROJECT
    cfg["VCHAT"] = {"sandbox": str(c.dir), "timing": TIMING, "steps": steps}
    (c.dir / "scenario.json").write_text(json.dumps(cfg, ensure_ascii=False), encoding="utf-8")
    c.open = c.repo
    keys = []
    if fps:
        (c.dir / "keys-fps.json").write_text(json.dumps({"format": "jui-codeview-keys", "version": 1, "preset": "fps"}) + "\n", encoding="utf-8")
        keys = ["--keys", str(c.dir / "keys-fps.json")]
    fake = start_fake(c, "ok", snap)
    try:
        lines, _ = run_app(c, "VCHAT", ["--verify-dir", f["verify"], "--results-dir", f["results"], *keys])
    finally:
        RA.stop(fake)
    return lines, author


# --- 12 12 (I9): chat.addPlace (⇧Y in fps) ---

AP_A = "onSubmit（ios/Sources/VerifyApp/RegisterViewModel.swift:44〜73）"     # the part's first file (iOS) and its lines
AP_B = "PasswordStrength（ios/Sources/VerifyApp/PasswordStrength.swift:3〜12）"
AP_FILE = "web/src/helpers/EmailNormalizer.ts"
AP_CODE = AP_FILE + ":6〜8"
AP_SECRET = "config/credentials.json"
AP_FOREIGN = "別のプロジェクトのタブでは使えません"
AP_SECRET_NOTE = "秘密らしい名前のファイルなので、ファイルの行を添えない"


def ap_key(name: str) -> dict:
    return key(name, "Y", 16, ["shift"])


def ap_run(name: str, steps: list, args: list | None = None, env: dict | None = None, on_pause=None, prep=None,
           keys_json: dict | None = None, files: dict | None = None, edits: list | None = None) -> tuple[list[str], "RA.Ctx", Path]:
    """12 12 (I9): project A (the verification fixture, with a secret-looking file it does not track) and B (a copy of A's
    files in a repository of its own), a session in each, the fake viz; keys.json with the preset fps (⇧Y), or keys_json
    (I9b); files: more files A does not track (rel: text; I9b); edits: (rel, old, new), each old once in A's file,
    replaced in A's working tree after B is copied (uncommitted; I9c)"""
    c = prepare(name, repo=False)
    if prep:
        prep(c)
    (c.dir / "gitconfig").write_text(GITCONFIG, encoding="utf-8")
    f = verify_fixture(c)
    c.repo = Path(f["repo"]).resolve()
    b = c.dir / "b-repo"
    shutil.copytree(c.repo, b, ignore=shutil.ignore_patterns(".git"))
    c.git("init", "-q", "-b", "main", cwd=b)
    c.git("add", "-A", cwd=b); c.git("commit", "-q", "-m", "b", cwd=b)
    (c.repo / "config").mkdir(exist_ok=True)
    (c.repo / AP_SECRET).write_text("{}\n", encoding="utf-8")
    for rel, text in (files or {}).items():
        (c.repo / rel).write_text(text, encoding="utf-8")
    for rel, old, new in edits or []:
        t = (c.repo / rel).read_text(encoding="utf-8")
        if t.count(old) != 1:
            raise RuntimeError(f"ap_run: {old!r} is not in {rel} once")
        (c.repo / rel).write_text(t.replace(old, new), encoding="utf-8")
    keys = c.dir / "keys.json"
    keys.write_text(json.dumps({"format": "jui-codeview-keys", "version": 1, **(keys_json or {"preset": "fps"})}) + "\n", encoding="utf-8")
    projects = [{"id": PROJECT, "name": "cv-actions/", "displayRoot": str(c.repo), "jsonui": True, "order": 0},
                {"id": "cvtest000002", "name": "b-repo/", "displayRoot": str(b), "jsonui": True, "order": 1}]
    snap = snapshot(c, [session(SID), session(SID_B, projectId="cvtest000002", cwd=str(b))], projects)
    cfg = json.loads(Path(f["scenario"]).read_text(encoding="utf-8"))
    cfg["project"] = PROJECT
    cfg["VCHAT"] = {"sandbox": str(c.dir), "timing": TIMING, "steps": steps}
    (c.dir / "scenario.json").write_text(json.dumps(cfg, ensure_ascii=False), encoding="utf-8")
    c.open = c.repo
    fake = start_fake(c, "ok", snap)
    try:
        lines, _ = run_app(c, "VCHAT", ["--keys", str(keys), "--verify-dir", f["verify"], "--results-dir", f["results"], *(args or [])],
                           extra_env=env, on_pause=on_pause)
    finally:
        RA.stop(fake)
    return lines, c, snap


def ap_first_two() -> list:
    """1, 2: A then B chosen on the board, ⇧Y after each (the panel closed at first)"""
    return [{"do": "board"}, {"do": "part", "name": "onSubmit"}, {"do": "place"}, ap_key("ap1"), {"do": "place"}, {"do": "focus"},
            {"do": "part", "name": "PasswordStrength"}, ap_key("ap2"), {"do": "place"}]


# --- I5 (I-fps-design 3.3, 03 15.6): the sessions' numbers, q, ⇧Q, the page's send and the input's send that leaves ---

SL_DIGIT = {"1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28, "9": 25, "0": 29}


def sl_num(name: str, d: str, mods: list | None = None) -> dict:
    return key(name, d, SL_DIGIT[d], mods)


def sl_tick(s: float = 0.3, enters: int | None = None) -> list:
    """the clocks moved on; with enters: until the project is entered (enters in all)"""
    return [{"do": "tick", "s": s}] + ([{"do": "waitEnter", "n": enters}] if enters else [])


def sl_fields(line: str) -> dict:
    return {k: field(line, k) for k in ("now", "prev", "project", "pending", "target", "open", "focus", "typing", "beeps",
                                        "enters", "page", "replied", "squares")}


def sl_run(name: str, steps: list, change=None, args: list | None = None, env: dict | None = None, more: list | None = None,
           prep=None, agents: list | None = None, keys_json: dict | None = None):
    """I5: project A (the case's repository) and B (a repository of its own), the fake viz with A's sessions (idle,
    waiting for an answer, waiting for a permission, one that will end), B's (busy) and one in no project, a factory's;
    keys.json with the preset fps; slots.json written before the start (6: the session in no project). The clocks are
    the scenario's (tick): the switch comes due at 0.3 s, a second press within 0.4 s goes to the input.
    change(name, so_far, snap, ctl) runs at each PAUSE (ctl: the case, the fake viz as a list of one, to stop it by
    its PID and start another one). more: sessions added to the fake's ({WT}: the case's worktree). agents: the fake's
    agents (I6; {B} in a target's file: B's folder). keys_json: keys.json's other than the preset fps (later-a)"""
    c = prepare(name)
    b = c.dir / "b-repo"
    b.mkdir()
    c.git("init", "-q", "-b", "main", cwd=b)
    (b / "README.md").write_text("# b\n", encoding="utf-8")
    (b / "src").mkdir()
    (b / "src" / "b.ts").write_text("export const b = 1\n", encoding="utf-8")
    c.git("add", "-A", cwd=b); c.git("commit", "-q", "-m", "b", cwd=b)
    keys = c.dir / "keys.json"
    keys.write_text(json.dumps({"format": "jui-codeview-keys", "version": 1, **(keys_json or {"preset": "fps"})}) + "\n", encoding="utf-8")
    (c.dir / "state" / "slots.json").write_text(json.dumps({"version": 1, "slots": {
        "6": {"session": SID_Y, "project": "nope", "name": "どこにも無い", "at": "2026-12-06T00:00:00Z"},
        "8": {"session": "not-a-uuid", "project": PROJECT, "name": "x", "at": ""}}}) + "\n", encoding="utf-8")
    projects = [{"id": PROJECT, "name": "cv-actions/", "displayRoot": str(c.repo), "jsonui": True, "order": 0},
                {"id": "cvtest000002", "name": "b-repo/", "displayRoot": str(b), "jsonui": False, "order": 1},
                {"id": "factory0001", "name": "factory/", "displayRoot": "/nonexistent-f", "jsonui": True, "order": 2, "factory": True}]
    snap = snapshot(c, [session(SID), session(SID_B, projectId="cvtest000002", cwd=str(b), status="busy", title="B の作業"),
                        session(SID3, status="waiting", waitingFor="question", title="質問の作業"),
                        session(SID2, status="waiting", title="許可の作業"), session(SID_X, title="終わる作業"),
                        session(SID_Y, projectId="", cwd="/nonexistent-y", title="どこにも無い"),
                        session(SID_FACTORY, projectId="factory0001", cwd="/nonexistent-f", title="工場")]
                    + [{**m, "cwd": m.get("cwd", str(c.repo)).replace("{WT}", str(c.wt))} for m in (more or [])], projects,
                    [{**a, "target": {"file": a["target"]["file"].replace("{B}", str(b))}} if a.get("target") else a for a in (agents or [])])
    if prep:
        prep(c)
    config(c, "VCHAT", steps, timing=TIMING)
    ctl = {"c": c, "fake": [start_fake(c, "ok", snap)]}
    try:
        lines, _ = run_app(c, "VCHAT", ["--keys", str(keys), *(args or [])],
                           on_pause=lambda n, so_far: change and change(n, so_far, snap, ctl),
                           extra_env={"SHOT_PROTOCOL": "1", **(env or {})})
    finally:
        RA.stop(ctl["fake"][0])
    return lines, c


SL_CHANGES = {"b-idle": (SID_B, "idle"), "a-busy": (SID, "busy"), "a-idle": (SID, "idle"), "a-busy2": (SID, "busy"),
              "a-idle2": (SID, "idle"), "x-end": (SID_X, "ended")}


def sl_change(name, so_far, snap, ctl=None):
    sid, st = SL_CHANGES[name]
    set_status(snap, sid, st)


def sl_assign(d: str, target: str) -> list:
    return [{"do": "target", "id": target}, sl_num(f"sl-opt{d}", d, ["opt"])]


@case("T-SL")
def sl(problems):
    """I5 (12 15.5): sl_run's projects and sessions, the steps below"""
    def sl_(tag):
        return {"do": "slots", "tag": tag}
    assign = sl_assign
    q, Q = key("sl-q", "q", 12), key("sl-Q", "Q", 12, ["shift"])
    poll = {"do": "poll"}
    def pause(n):
        return [{"do": "pause", "name": n}, poll]
    steps = [{"do": "clock"}, sl_("s0"), q, sl_num("sl-opt5", "5", ["opt"]), sl_("s1"),
             {"do": "open"}, {"do": "focusTo", "which": "editor"}]
    steps += assign("1", SID) + assign("2", SID_B) + assign("3", SID) + assign("3", SID3) + assign("1", SID) + assign("7", SID_FACTORY)
    steps += [{"do": "target", "id": SID}, sl_("s2"),
              sl_num("sl-2", "2"), sl_("s3")] + sl_tick(enters=2) + [sl_("s4"),
              sl_num("sl-1", "1")] + sl_tick(enters=3) + [sl_("s5"),
              sl_num("sl-2", "2"), sl_num("sl-1", "1"), sl_num("sl-2", "2"), sl_("s6")] + sl_tick(enters=4) + [sl_("s7")]
    # the second press within 0.4 s: into the input; after 0.4 s: chosen again only
    steps += sl_tick(1.0) + [sl_num("sl-2", "2"), sl_("s8")] + sl_tick(0.2) + [sl_num("sl-2", "2"), sl_("s9"), {"do": "status"},
              key("sl-escape", "\u001b", 53)] + sl_tick(0.5) + [sl_num("sl-2", "2"), sl_("s10")]
    steps += [q] + sl_tick(enters=5) + [sl_("s11"), q] + sl_tick(enters=6) + [sl_("s12")]
    steps += [sl_num("sl-5", "5"), sl_num("sl-6", "6"), sl_("s13")]
    steps += [{"do": "talk", "on": True}, sl_num("sl-1", "1"), sl_num("sl-opt1", "1", ["opt"]), q, Q, {"do": "talk", "on": False}, sl_("s14")]
    steps += [Q] + sl_tick(enters=7) + [sl_("s15"), Q, sl_("s16"), q, sl_("s17")]
    steps += [poll] + pause("b-idle") + [sl_("s18"), Q, Q] + sl_tick(enters=8) + [sl_("s19")]
    steps += pause("a-busy") + pause("a-idle") + [sl_("s20"), sl_num("sl-1", "1")] + sl_tick(enters=9) + [sl_("s21")]
    steps += pause("a-busy2") + pause("a-idle2") + [sl_("s22")]
    steps += assign("4", SID_X) + pause("x-end") + [sl_num("sl-4", "4"), sl_("s23")]
    # 3.3 3: the last written file, once the project's AI changes are read; not when the user moved; not untracked
    steps += [{"do": "slotAI", "project": "cvtest000002", "none": True}, sl_num("sl-2", "2")] + sl_tick(enters=10) + [
              {"do": "slotAI", "project": "cvtest000002", "session": SID_B, "rels": ["README.md", "src/b.ts"]}, sl_("s24")]
    steps += [{"do": "slotAI", "project": "cvtest000002", "none": True}, sl_num("sl-1", "1")] + sl_tick(enters=11) + [
              sl_num("sl-2", "2")] + sl_tick(enters=12) + [key("sl-back", "[", 33),
              {"do": "slotAI", "project": "cvtest000002", "session": SID_B, "rels": ["README.md"]}]
    steps += [{"do": "slotAI", "project": "cvtest000002", "none": True}, sl_num("sl-1", "1")] + sl_tick(enters=13) + [
              sl_num("sl-2", "2")] + sl_tick(enters=14) + [{"do": "slotAI", "project": "cvtest000002", "session": SID_B, "rels": ["nope.txt"]}]
    # 8: the page's send (⌘Return) and the input's send that leaves (Return)
    cmd_ret = key("sl-cmd+return", "\r", 36, ["cmd"])
    steps += [sl_num("sl-1", "1")] + sl_tick(enters=15) + [{"do": "target", "id": SID}, {"do": "focusTo", "which": "editor"},
              {"do": "text", "s": ""}, cmd_ret, {"do": "text", "s": "x"}, cmd_ret, {"do": "wait", "state": ARRIVED}, {"do": "focus"},
              {"do": "focusTo", "which": "input"}, {"do": "text", "s": "y"}, key("sl-return", "\r", 36), {"do": "focus"},
              {"do": "wait", "state": ARRIVED}, {"do": "text", "s": ""}, {"do": "focusTo", "which": "input"}, key("sl-return2", "\r", 36),
              {"do": "focus"}, sl_("s25"), {"do": "close"}, cmd_ret, sl_("s26"), {"do": "slotsFile"}]
    lines, c = sl_run("sl", steps, sl_change)
    got = {x.split()[1]: sl_fields(x) for x in lines if re.match(r"SLOTS s\d+ ", x)}
    A, B = "cv-actions/", "b-repo/"
    # I5b (13): the rows as the list draws them (the state word after the name)
    rows = "1 · 会員登録の修正（待機）|終わる作業（待機）|3 · 質問の作業（回答待ち）|許可の作業（許可待ち）|2 · B の作業（作業中）|6 · どこにも無い（待機）"
    want = {
        "s0": dict(now="-", prev="-", project=A, open="0", beeps="0", squares="6:idle"),
        "s1": dict(now="-", beeps="2", squares="6:idle"),
        "s2": dict(now="-", beeps="3", target="11111111", squares="1:idle,2:work,3:wait,6:idle"),
        "s3": dict(now="2", prev="-", project=A, pending=B, target="88888888", focus="code", open="1"),
        "s4": dict(now="2", project=B, pending="-", enters="2", squares="1:idle,2:work*,3:wait,6:idle"),
        "s5": dict(now="1", prev="2", project=A, enters="3", target="11111111"),
        "s6": dict(now="2", prev="1", project=A, pending=B, enters="3"),
        "s7": dict(now="2", prev="1", project=B, pending="-", enters="4"),
        "s8": dict(now="2", focus="code", typing="0"),
        "s9": dict(now="2", focus="chat", typing="1"),
        "s10": dict(now="2", focus="code", typing="0", enters="4"),
        "s11": dict(now="1", prev="2", project=A, enters="5"),
        "s12": dict(now="2", prev="1", project=B, enters="6"),
        "s13": dict(now="6", prev="2", project=B, pending="-", target="bbbbbbbb", beeps="4"),
        "s14": dict(now="6", prev="2", beeps="8"),
        "s15": dict(now="3", prev="6", project=A, target="33333333", enters="7"),
        "s16": dict(now="-", prev="3", project=A, target="22222222"),
        "s17": dict(now="3", prev="-", target="33333333"),
        "s18": dict(replied="88888888", squares="1:idle,2:reply,3:wait*,6:idle"),
        "s19": dict(now="2", prev="-", project=B, target="88888888", replied="-", enters="8"),
        "s20": dict(replied="11111111", squares="1:reply,2:idle*,3:wait,6:idle"),
        "s21": dict(now="1", prev="2", project=A, replied="-", enters="9"),
        "s22": dict(now="1", replied="-", target="11111111"),
        "s23": dict(now="4", prev="1", target="aaaaaaaa", beeps="9", squares="1:idle,2:idle,3:wait,4:gone*,6:idle"),
        "s24": dict(now="2", project=B, page="src/b.ts:1", enters="10"),
        "s25": dict(now="1", project=A, focus="chat", typing="1", enters="15"),
        "s26": dict(open="0", typing="0", focus="code"),
    }
    for tag, w in want.items():
        g = got.get(tag)
        if g is None:
            need(problems, False, f"T-SL {tag}: no line"); continue
        bad = {k: (v, g[k]) for k, v in w.items() if g[k] != v}
        need(problems, not bad, f"T-SL {tag}: {bad}")
    rl = [x for x in find(lines, "SLOTS s2 ")]
    need(problems, bool(rl) and json.loads(rl[0][rl[0].index(" rows=") + 6:]) == rows, f"T-SL s2 rows {rl}")
    notes = [json.loads(x[x.index(" text=") + 6:]) for x in find(lines, "SLOTS note ")]
    # I5b: an empty number's assignment says so too (1, 2, 1 again after the move, 4)
    need(problems, notes == ["先にチャットの送り先を選んでください。", "1 番に 会員登録の修正 を割り当てました。",
                             "2 番に B の作業 を割り当てました。", "会員登録の修正 を 1 番から 3 番に移しました。",
                             "3 番を 質問の作業 に替えました（前は 会員登録の修正）。", "1 番に 会員登録の修正 を割り当てました。",
                             "5 番は空いています。⌥5 で今の送り先をこの番号に割り当てられます。",
                             "このセッションのフォルダは CodeView のプロジェクトにありません。送り先だけ替えました。",
                             "回答待ち 1 / 2", "回答待ち 2 / 2", "回答待ち 2 / 2", "返事あり 1 / 1",
                             "4 番に 終わる作業 を割り当てました。", "4 番のセッション（終わる作業）は終わっています。"], f"T-SL notes {notes}")
    ordered(problems, lines, ["SLOTS previous none", "SLOTS assign 5 refused=no-target", "SLOTS assign 7 refused=factory",
                              "SLOTS press 2 input", "SLOTS press 1 refused=talking", "SLOTS assign 1 refused=talking",
                              "SLOTS previous refused=talking", "SLOTS next refused=talking", "SLOTS seen session=11111111",
                              "SLOTS last open=src/b.ts", "SLOTS last moved", "SLOTS last untracked=nope.txt",
                              "SLOTS sendFromPage refused=empty", "SLOTS sendLeave taken=1", "SLOTS sendLeave taken=0",
                              "SLOTS sendFromPage refused=closed", "SLOTS file read=ok locked=0"])
    st = find(lines, "CHAT status ")
    need(problems, bool(st) and st[0].startswith("CHAT status '入力中 · Esc で戻る"), f"T-SL typing on the status bar {st[:1]}")
    fo = find(lines, "CHAT focus ")
    need(problems, fo == ["CHAT focus first=editor", "CHAT focus first=editor", "CHAT focus first=input"], f"T-SL focus {fo}")
    sends = find(lines, "CHAT send id=")
    need(problems, len(sends) == 2, f"T-SL sends {sends}")
    # slots.json as written: hand-written: the numbers, the sessions, the projects (6 kept as read, 8 dropped)
    j = json.loads((c.dir / "state" / "slots.json").read_text(encoding="utf-8"))
    sj = {n: (v["session"], v["project"], v["name"]) for n, v in j["slots"].items()}
    need(problems, j["version"] == 1 and sj == {"1": (SID, PROJECT, "会員登録の修正"), "2": (SID_B, "cvtest000002", "B の作業"),
                                                "3": (SID3, PROJECT, "質問の作業"), "4": (SID_X, PROJECT, "終わる作業"),
                                                "6": (SID_Y, "nope", "どこにも無い")}, f"T-SL slots.json {sj}")
    need(problems, all(re.fullmatch(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ", v["at"]) for n, v in j["slots"].items() if n != "6"), f"T-SL at {j}")
    return c


def sl2_change(name, so_far, snap, ctl):
    """T-SL2's pauses: statuses (sl_change's), the fake viz stopped by its own PID (viz-stop) and another one started
    on the same snapshot (viz-start), the waiting ones idle (calm)"""
    if name == "viz-stop":
        RA.stop(ctl["fake"][0])
    elif name == "viz-start":
        ctl["fake"][0] = start_fake(ctl["c"], "ok", snap)
    elif name == "add-c":                              # a project viz knows only now (its folder: the case's worktree)
        j = json.loads(snap.read_text(encoding="utf-8"))
        j["slices"]["projects"].append({"id": "cvtest000003", "name": "c-wt/", "displayRoot": str(ctl["c"].wt), "jsonui": False, "order": 3})
        j["slices"]["sessions"].append(session(SID_C, projectId="cvtest000003", cwd=str(ctl["c"].wt), title="C の作業"))
        snap.write_text(json.dumps(j, ensure_ascii=False), encoding="utf-8")
    elif name == "calm":
        for sid in (SID2, SID3):
            set_status(snap, sid, "idle")
    else:
        sl_change(name, so_far, snap)


def sl3_change(name, so_far, snap, ctl):
    """T-SL3's pauses: A's session gone from viz (a-gone), the session in no project ended (y-end), B's ended (b-end),
    and sl2_change's (the fake viz stopped by its PID, another started)"""
    if name == "a-gone":
        j = json.loads(snap.read_text(encoding="utf-8"))
        j["slices"]["sessions"] = [s for s in j["slices"]["sessions"] if s["id"] != SID]
        snap.write_text(json.dumps(j, ensure_ascii=False), encoding="utf-8")
    elif name == "y-end":
        set_status(snap, SID_Y, "ended")
    elif name == "b-end":
        set_status(snap, SID_B, "ended")
    elif name == "b-gone":
        j = json.loads(snap.read_text(encoding="utf-8"))
        j["slices"]["sessions"] = [s for s in j["slices"]["sessions"] if s["id"] != SID_B]
        snap.write_text(json.dumps(j, ensure_ascii=False), encoding="utf-8")
    else:
        sl2_change(name, so_far, snap, ctl)


@case("T-SL3")
def sl3(problems):
    """I5c (the review of I5b): sl_run's projects and sessions, A's README changed (a review page of A's change);
    the steps below, the hand-written lines after"""
    def sl_(tag):
        return {"do": "slots", "tag": tag}
    assign = sl_assign
    poll = {"do": "poll"}
    def pause(n):
        return [{"do": "pause", "name": n}, poll]
    def prep(c):
        with open(c.repo / "README.md", "a", encoding="utf-8") as f:
            f.write("\nchanged\n")
    steps = [{"do": "clock"}, {"do": "open"}, {"do": "focusTo", "which": "editor"}] + assign("1", SID) + assign("2", SID_B)
    # B read once (its AI changes are then the step's), back in A
    steps += [sl_num("sl-2", "2")] + sl_tick(0.4) + [{"do": "waitEnter", "n": 2}, sl_num("sl-1", "1")] + sl_tick(0.4) + [{"do": "waitEnter", "n": 3}]
    # 5: while the switch to B waits, the review page is shown again by its timer (reviewTick): not the user's move,
    # the last file of B still opens
    steps += [{"do": "review"}, {"do": "tabs"}, {"do": "slotAI", "project": "cvtest000002", "none": True}, sl_num("sl-2", "2"), {"do": "reviewReshow"}]
    steps += sl_tick(0.4) + [{"do": "waitEnter", "n": 4}, {"do": "slotAI", "project": "cvtest000002", "session": SID_B, "rels": ["src/b.ts"]}, sl_("v1")]
    steps += [sl_num("sl-1", "1")] + sl_tick(0.4) + [{"do": "waitEnter", "n": 5}] + sl_tick(1.0)
    # 6: A's session gone from viz while B's is A's target: its gray row with its name, in A's group
    steps += [{"do": "target", "id": SID_B}] + pause("a-gone") + [sl_num("sl-1", "1"), sl_("v2")]
    # I5d (2): the list made again (the panel closed and opened, a read of viz): the same name and place
    steps += [{"do": "close"}, {"do": "open"}, {"do": "focusTo", "which": "editor"}, poll, sl_("v2b"), poll, sl_("v2c")]
    # 7: the session in no project ended: told first; the page stays, its gray row in A's list
    steps += sl_tick(1.0) + pause("y-end") + [sl_num("sl-6", "6"), sl_("v3")] + sl_tick(1.0)
    steps += [{"do": "close"}, {"do": "open"}, {"do": "focusTo", "which": "editor"}, poll, sl_("v3b")]
    # 13: B's conversation (its last name "fill"); viz stopped by its PID
    steps += [{"do": "historyFill", "target": SID_B, "n": 1}] + pause("viz-stop")
    # 2: 2 then 6 within 0.3 s: the switch to B dropped with its gray row; 3: ⌥9 moves 6 with the project it had
    steps += [sl_num("sl-2", "2"), sl_num("sl-6", "6"), sl_("v4")]
    # 8 (I5d 4): the panel closed and opened: the list made again from the last read (6's session ended there): its
    # row is "終了している", no longer the gray row's mark; a send stops before posting
    steps += [{"do": "close"}, {"do": "open"}, sl_("v4b"), {"do": "focusTo", "which": "input"}, {"do": "text", "s": "古い一覧の相手"},
              {"do": "send"}, {"do": "text", "s": ""}, {"do": "focusTo", "which": "editor"}]
    steps += [sl_num("sl-opt9", "9", ["opt"])]
    steps += sl_tick(0.4) + [key("sl-next-project", "D", 2, ["cmd", "shift"])] + sl_tick(0.4) + [{"do": "waitEnter", "n": 6}, sl_("v5")]
    # 13: B's number in B: its gray row named by the conversation
    steps += [sl_num("sl-2", "2"), sl_("v6")]
    # 8: B's session ended meanwhile; viz again: the ended row; a send stops before posting
    steps += pause("b-end") + pause("viz-start") + [sl_("v7"), {"do": "focusTo", "which": "input"}, {"do": "text", "s": "終わった相手"},
              {"do": "send"}, {"do": "focusTo", "which": "editor"}]
    # 3 (I5d): B's session gone from viz; from A, 2: the band names it as B's gray row does (the conversation's name)
    steps += pause("b-gone") + [key("sl-prev-project", "A", 0, ["cmd", "shift"])] + sl_tick(0.4) + [{"do": "waitEnter", "n": 7}]
    steps += sl_tick(1.0) + [sl_num("sl-2", "2")] + sl_tick(0.4) + [{"do": "waitEnter", "n": 8}, sl_("v8"), {"do": "slotsFile"}]
    lines, c = sl_run("sl3", steps, sl3_change, prep=prep)
    got = {x.split()[1]: x for x in lines if re.match(r"SLOTS v\d+[a-z]? ", x)}
    A, B = "cv-actions/", "b-repo/"
    def rows(tag):
        x = got.get(tag, "")
        return json.loads(x[x.index(" rows=") + 6:]).split("|") if " rows=" in x else []
    want = {
        "v1": dict(now="2", project=B, page="src/b.ts:1"),
        "v2": dict(now="1", project=A, pending="-", target="11111111"),
        "v3": dict(now="6", prev="1", project=A, pending="-", target="bbbbbbbb"),
        "v4": dict(now="6", project=A, pending="-", target="bbbbbbbb"),
        "v5": dict(project=B, pending="-"),
        "v6": dict(now="2", project=B, target="88888888"),
        "v7": dict(project=B, target="88888888"),
        "v8": dict(now="2", project=B, pending="-", target="88888888"),
    }
    for tag, w in want.items():
        g = got.get(tag)
        if g is None:
            need(problems, False, f"T-SL3 {tag}: no line"); continue
        f = sl_fields(g)
        bad = {k: (v, f[k]) for k, v in w.items() if f[k] != v}
        need(problems, not bad, f"T-SL3 {tag}: {bad}")
    ordered(problems, lines, ["SLOTS last open=src/b.ts"])
    need(problems, not find(lines, "SLOTS last moved"), f"T-SL3 moved {find(lines, 'SLOTS last moved')}")
    for t, w, sid in (("v2b", "v2", "11111111"), ("v2c", "v2", "11111111"), ("v3b", "v3", "bbbbbbbb")):
        need(problems, bool(got.get(t)) and rows(t) == rows(w) and sl_fields(got[t])["target"] == sid,
             f"T-SL3 {t} rows {rows(t)} ({w} {rows(w)})")
    r2 = rows("v2")
    need(problems, "~1 · 会員登録の修正 — 終了している" in r2 and "2 · B の作業（作業中）" in r2
         and r2.index("~1 · 会員登録の修正 — 終了している") < r2.index("2 · B の作業（作業中）"), f"T-SL3 v2 rows {r2}")
    need(problems, "~6 · どこにも無い — 終了している" in rows("v3"), f"T-SL3 v3 rows {rows('v3')}")
    off = find(lines, "SLOTS offline ")
    need(problems, not any(x.startswith("SLOTS offline session=88888888") for x in off[:-1])
         and off and off[-1] == 'SLOTS offline session=88888888 row="fill — viz とつながっていない"', f"T-SL3 offline {off}")
    need(problems, "~2 · fill — viz とつながっていない" in rows("v6"), f"T-SL3 v6 rows {rows('v6')}")
    # viz names it again once reached (its row is viz's)
    need(problems, "~2 · B の作業 — 終了している" in rows("v7"), f"T-SL3 v7 rows {rows('v7')}")
    notes = [json.loads(x[x.index(" text=") + 6:]) for x in find(lines, "SLOTS note ")]
    need(problems, "1 番のセッション（会員登録の修正）は終わっています。" in notes and "6 番のセッション（どこにも無い）は終わっています。" in notes,
         f"T-SL3 notes {notes}")
    need(problems, "~2 · fill — 終了している" in rows("v8"), f"T-SL3 v8 rows {rows('v8')}")
    need(problems, notes and notes[-1] == "2 番のセッション（fill）は終わっています。", f"T-SL3 v8 note {notes[-1:]}")
    need(problems, "~6 · どこにも無い — 終了している" in rows("v4b"), f"T-SL3 v4b rows {rows('v4b')}")
    sends = find(lines, "CHAT send ")
    need(problems, sends == ["CHAT send refused code=cannot"] * 2 and not find(lines, "CHAT entry "), f"T-SL3 send {sends} {find(lines, 'CHAT entry ')}")
    j = json.loads((c.dir / "state" / "slots.json").read_text(encoding="utf-8"))
    sj = {n: (v["session"], v["project"]) for n, v in j["slots"].items()}
    need(problems, sj == {"1": (SID, PROJECT), "2": (SID_B, "cvtest000002"), "9": (SID_Y, "nope")}, f"T-SL3 slots.json {sj}")
    return c


FD_SET = {
    # pause: [(session, status or None, other fields)]; None for the status leaves it as it is
    "b-idle": [(SID_B, "idle", {})], "a-busy": [(SID, "busy", {})], "a-idle": [(SID, "idle", {})],
    "w-busy": [(SID_WT, "busy", {})], "w-idle": [(SID_WT, "idle", {})], "w-wait": [(SID_WT, "waiting", {"waitingFor": "question"})],
    "x-wait": [(SID_X, "waiting", {"waitingFor": "question"})], "x-end": [(SID_X, "ended", {})],
    "a-norelay": [(SID, None, {"relay": False})], "s3-idle": [(SID3, "idle", {"waitingFor": ""})],
    "s3-wait": [(SID3, "waiting", {"waitingFor": "question"})],
    "outage": [(SID, "idle", {}), (SID3, "waiting", {"waitingFor": "question"}), (SID2, "ended", {})],
    "bg-a": [(SID, "busy", {}), (SID3, "idle", {"waitingFor": ""})],
    "bg-b": [(SID, "idle", {}), (SID3, "waiting", {"waitingFor": "question"})],
    "a-end": [(SID, "ended", {})],
}


def fd_change(name, so_far, snap, ctl):
    """T-FD's pauses: FD_SET's statuses and fields; B's agent waiting on a permission (b-agent); B gone from viz
    (b-gone); the fake viz stopped by its own PID (viz-stop) and another one started on the same snapshot (viz-start),
    or one that answers every send with a full queue (viz-full: the one before stopped by its PID first)"""
    if name == "viz-stop":
        RA.stop(ctl["fake"][0])
    elif name in ("viz-start", "viz-full"):            # viz-full: one that answers every send with a full queue
        if name == "viz-full":
            RA.stop(ctl["fake"][0])
        ctl["fake"][0] = start_fake(ctl["c"], "undelivered" if name == "viz-full" else "ok", snap)
    elif name in ("b-agent", "b-gone"):
        j = json.loads(snap.read_text(encoding="utf-8"))
        if name == "b-agent":
            j["slices"]["agents"] = [{"id": "agent-b-1", "sessionId": SID_B, "state": "waiting", "act": "許可待ち", "kind": "sub", "waitingOn": ""}]
        else:
            j["slices"]["sessions"] = [x for x in j["slices"]["sessions"] if x["id"] != SID_B]
            j["slices"]["agents"] = []
        snap.write_text(json.dumps(j, ensure_ascii=False), encoding="utf-8")
    else:
        for sid, st, kw in FD_SET[name]:
            j = json.loads(snap.read_text(encoding="utf-8"))
            for x in j["slices"]["sessions"]:
                if x["id"] == sid:
                    if st:
                        x["status"] = st
                    x.update(kw)
            snap.write_text(json.dumps(j, ensure_ascii=False), encoding="utf-8")


@case("T-FD")
def fd(problems):
    """I10 (03 15.9, 12 17): the feed of corner notifications on the fake viz. sl_run's projects and sessions, one more
    of A with no number (SID_WT), and 7 given to the session waiting on a permission before the start (slots.json).
    1 the work done (not while its chat is in front), 2 waiting (an agent alone too), 3 the errors (ended, gone, no
    prompt, not delivered; a full queue and viz not reached are not counted), 4 what is not shown (no number, the first read, viz not
    reached and reached again, a number given to one waiting), 5 the jumps (a row's click, a number's key, q, ⇧Q, the
    chat's list, a number moved; a refusal while talking keeps it), 6 in the background (the newest 4 when back in
    front), 7 the squares' flashes (the feed closed too). Each FEED line written by hand"""
    def f(tag):
        return {"do": "feed", "tag": tag}
    poll = {"do": "poll"}
    def pause(*ns):
        out = []
        for n in ns:
            out += [{"do": "pause", "name": n}, poll]
        return out
    def prep(c):
        (c.dir / "state" / "slots.json").write_text(json.dumps({"version": 1, "slots": {
            "6": {"session": SID_Y, "project": "nope", "name": "どこにも無い", "at": "2026-12-06T00:00:00Z"},
            "7": {"session": SID2, "project": PROJECT, "name": "許可の作業", "at": "2026-12-06T00:00:00Z"}}}) + "\n", encoding="utf-8")
    tick7 = {"do": "feedTick", "s": 7}
    steps = [{"do": "clock"}, {"do": "feedClock"}, {"do": "open"}, {"do": "focusTo", "which": "editor"}, f("f0")]
    steps += sl_assign("1", SID) + sl_assign("2", SID_B) + sl_assign("3", SID3) + sl_assign("4", SID_X) + [poll, f("f1")]
    # 1: the work done; not while its chat is in front; 4: a session with no number
    steps += pause("b-idle") + [f("f2"), {"do": "target", "id": SID}] + pause("a-busy", "a-idle") + [f("f3")]
    steps += pause("w-busy", "w-idle", "w-wait") + [f("f4")]
    # 2: waiting (a question; an agent alone, on a permission)
    steps += pause("x-wait", "b-agent") + [f("f5"), tick7, f("f6")]
    # 3: ended, gone; a send not delivered (no relay), then the next read: no prompt
    steps += pause("x-end", "b-gone") + [f("f7"), {"do": "pause", "name": "a-norelay"}, {"do": "text", "s": "届くか"}, {"do": "send"},
              {"do": "wait", "state": ["undelivered", "failed"]}, f("f8"), poll, f("f9")]
    # 3: a full queue (undelivered, not the session's reason) is not counted
    steps += pause("viz-full") + [{"do": "target", "id": SID3}, {"do": "text", "s": "満杯"}, {"do": "send"},
              {"do": "wait", "state": ["undelivered", "failed"]}, f("f9b"), {"do": "pause", "name": "viz-stop"},
              {"do": "pause", "name": "viz-start"}, poll, tick7]
    # 4: viz not reached (a send then: not counted), what changed meanwhile, viz reached again: only the work done
    steps += pause("s3-idle", "a-busy") + [{"do": "target", "id": SID3}, {"do": "pause", "name": "viz-stop"}, poll,
              {"do": "text", "s": "届かない"}, {"do": "send"}, {"do": "wait", "state": ["failed"]}, f("f10"),
              {"do": "pause", "name": "outage"}, {"do": "pause", "name": "viz-start"}, poll, f("f11"), tick7]
    # 5: the jumps
    steps += pause("s3-idle", "s3-wait", "a-busy", "a-idle") + [f("f12"), {"do": "feedPress", "n": 3}, f("f13"),
              {"do": "talk", "on": True}, {"do": "feedPress", "n": 1}, {"do": "talk", "on": False}, f("f14")]
    steps += sl_tick(1.0) + [sl_num("fd-1", "1"), f("f15")]
    steps += pause("s3-idle", "s3-wait") + [f("f16"), key("fd-q", "q", 12), f("f17")]
    steps += pause("a-busy", "a-idle") + [f("f18"), key("fd-Q", "Q", 12, ["shift"]), key("fd-Q2", "Q", 12, ["shift"]), f("f19")]
    steps += pause("s3-idle", "s3-wait") + [f("f20"), {"do": "target", "id": SID3}, sl_num("fd-opt5", "5", ["opt"]), f("f21")]
    steps += pause("a-busy", "a-idle") + [f("f22"), {"do": "target", "id": SID}, f("f23"), tick7]
    # 6: in the background: five, then back in front the newest 4
    steps += [{"do": "target", "id": SID3}, {"do": "front", "on": False}] + pause("bg-a", "bg-b", "bg-a", "bg-b", "a-end") + [
              f("f24"), {"do": "front", "on": True}, f("f25"), tick7]
    # 7: the feed closed: the square still flashes; opened again: empty
    steps += [{"do": "feedToggle"}] + pause("s3-idle", "s3-wait") + [f("f26"), {"do": "feedToggle"}, f("f27")]
    # 「まだ通知はありません」 has no number: a click on it, 10 given and chosen (its digit 0) leave it
    steps += [{"do": "feedPressRow", "i": 0}, {"do": "target", "id": SID3}, sl_num("fd-opt0", "0", ["opt"])] + sl_tick(1.0) + [
              sl_num("fd-0", "0"), f("f28")]
    # a number given while viz is not reached (no base for it): its work done still comes when viz is reached again
    steps += pause("w-busy") + [{"do": "pause", "name": "viz-stop"}, poll, {"do": "target", "id": SID_WT}, sl_num("fd-opt8", "8", ["opt"]),
              {"do": "target", "id": SID3}, {"do": "pause", "name": "w-idle"}, {"do": "pause", "name": "viz-start"}, poll, f("f29")]
    # later-a A2: one column hidden, the header pressed and let go where it was: the corner remembered is kept
    steps += [{"do": "feedColumns", "rail": True}, {"do": "feedGrab"}, f("f30"), {"do": "feedColumns", "rail": False}]
    # later-a A3: a still pointer where the feed comes: a row shown under it stops it (7 s on, it is there)
    steps += [tick7, f("f31"), {"do": "feedPointer", "at": "corner"}] + pause("w-busy", "w-idle") + [
              {"do": "feedPaused"}, tick7, f("f32"), {"do": "feedPointer"}]
    # later-a-b: behind (front=0) with the pointer where the feed stands: a row going at its time (the feed made again)
    # does not stop the one left (no hover behind); back in front, the pointer there stops it
    steps += [{"do": "feedHover", "on": False}, tick7, f("f33")] + pause("w-busy", "w-idle") + [{"do": "feedTick", "s": 3}] + pause("s3-idle", "s3-wait") + [
              f("f34"), {"do": "front", "on": False}, {"do": "feedPointer", "at": "corner"}, {"do": "feedTick", "s": 4.1},
              {"do": "feedPaused"}, f("f35"), {"do": "front", "on": True}, {"do": "feedPaused"}, f("f36"), {"do": "feedPointer"},
              {"do": "feedHover", "on": False}]
    more = [session(SID_WT, title="番号の無い作業")]
    lines, c = sl_run("fd", steps, fd_change, more=more, prep=prep)
    got = [x for x in lines if x.startswith("FEED ")]
    want = [l for l in (FIX / "fd-expected.txt").read_text(encoding="utf-8").split("\n") if l.startswith("FEED ")]
    for i, (g, w) in enumerate(zip(got + [""] * len(want), want + [""] * len(got))):
        if g != w:
            need(problems, False, f"T-FD line {i + 1}: expected {w!r} got {g!r}")
            break


@case("T-SL4")
def sl4(problems):
    """I5d (1): in project B, viz stopped; ⇧Q chooses A's session waiting for an answer (no number): its gray row is made
    in B; ⌥7 keeps the project and name viz's last read list has (A, 質問の作業), not the gray row's (B)"""
    poll = {"do": "poll"}
    steps = [{"do": "clock"}, {"do": "open"}, {"do": "focusTo", "which": "editor"}, key("sl-next-project", "D", 2, ["cmd", "shift"])]
    steps += sl_tick(0.4) + [{"do": "waitEnter", "n": 1}, {"do": "pause", "name": "viz-stop"}, poll,
                             key("sl-Q", "Q", 12, ["shift"]), {"do": "slots", "tag": "w1"}, sl_num("sl-opt7", "7", ["opt"]), {"do": "slotsFile"}]
    lines, c = sl_run("sl4", steps, sl2_change)
    got = [x for x in lines if x.startswith("SLOTS w1 ")]
    need(problems, bool(got) and sl_fields(got[0])["project"] == "b-repo/" and sl_fields(got[0])["target"] == "33333333",
         f"T-SL4 w1 {got}")
    off = find(lines, "SLOTS offline ")
    need(problems, off == ['SLOTS offline session=33333333 row="質問の作業 — viz とつながっていない"'], f"T-SL4 offline {off}")
    j = json.loads((c.dir / "state" / "slots.json").read_text(encoding="utf-8"))
    s7 = j["slots"].get("7", {})
    need(problems, (s7.get("session"), s7.get("project"), s7.get("name")) == (SID3, PROJECT, "質問の作業"), f"T-SL4 slots.json 7 {s7}")
    return c


@case("T-SL5")
def sl5(problems):
    """I5d (5): viz stopped, 2 (B's session) pressed in A: its gray row waits for B. Each way the switch is dropped drops
    it: another project picked (selectProject), the time come under the send's preparation (blocked), another page shown
    (cancelSwitch); entering B after: no gray row. Last, viz reached again before B is entered: none either"""
    poll = {"do": "poll"}
    WA, WB = {"do": "waitProject", "name": "cv-actions/"}, {"do": "waitProject", "name": "b-repo/"}
    nxt, prv = key("sl-next-project", "D", 2, ["cmd", "shift"]), key("sl-prev-project", "A", 0, ["cmd", "shift"])
    steps = [{"do": "clock"}, {"do": "open"}, {"do": "focusTo", "which": "editor"}] + sl_assign("2", SID_B)
    steps += [{"do": "pause", "name": "viz-stop"}, poll] + sl_tick(1.0)
    # a: A picked as the project list picks it while the switch to B waits; the switch comes and enters B
    steps += [sl_num("sl-2", "2"), {"do": "project", "id": PROJECT}] + sl_tick(0.4) + [nxt] + sl_tick(0.4) + [WB, {"do": "slots", "tag": "a1"}]
    steps += [prv] + sl_tick(0.4) + [WA] + sl_tick(1.0)
    # b: the time comes while the send / merge is preparing: dropped; B entered after
    steps += [sl_num("sl-2", "2"), {"do": "actionsBusy", "on": True}] + sl_tick(0.4) + [{"do": "actionsBusy", "on": False}, nxt] + sl_tick(0.4) + [WB]
    steps += [{"do": "slots", "tag": "b1"}, prv] + sl_tick(0.4) + sl_tick(1.0)
    # d: another page shown while it waits (cancelSwitch); B entered after
    steps += [sl_num("sl-2", "2"), {"do": "file", "rel": "README.md"}, nxt] + sl_tick(0.4) + [WB]
    steps += [{"do": "slots", "tag": "d1"}, prv] + sl_tick(0.4) + sl_tick(1.0)
    # c: viz reached again before B is entered
    steps += [sl_num("sl-2", "2"), {"do": "pause", "name": "viz-start"}, poll] + sl_tick(0.4) + [WB, {"do": "slots", "tag": "c1"}]
    lines, c = sl_run("sl5", steps, sl2_change)
    for t in ("a1", "b1", "d1", "c1"):
        g = [x for x in lines if x.startswith(f"SLOTS {t} ")]
        need(problems, bool(g) and sl_fields(g[0])["project"] == "b-repo/", f"T-SL5 {t} {g}")
    off = find(lines, "SLOTS offline ")
    need(problems, not off, f"T-SL5 offline {off}")
    return c


SID_D = "dddddddd-dddd-4ddd-8ddd-dddddddddddd"


def sl6_change(name, so_far, snap, ctl):
    """T-SL6's pause (b-swap): B's session ended and B's second one (D, ended till now) idle, in one read"""
    if name == "b-swap":
        set_status(snap, SID_B, "ended")
        set_status(snap, SID_D, "idle")


@case("T-SL6")
def sl6(problems):
    """I12m (12 3.2): the targets made with the panel closed too. sl_run's projects and sessions and a second session of
    B (D) that viz has as ended at first. With the panel closed: (2) the project switched from A (its target picked) to
    B, whose target is then its only session that takes a prompt (not remembered); (1) a read of viz in which that
    session ends and D takes prompts; (3) the project switched from A (the target its session waiting for an answer) to
    B again, then ⇧Q. The target while it is closed (the SLOTS line, ⌥3, ⌥4, ⇧Q's start) and after it opens is the
    project's now (the old form: A's, the ended one, A's)"""
    def sl_(tag):
        return {"do": "slots", "tag": tag}
    more = [session(SID_D, projectId="cvtest000002", cwd="/nonexistent-d", status="ended", title="D の作業")]
    steps = [{"do": "clock"}, {"do": "open"}, {"do": "target", "id": SID}, sl_("t1"), {"do": "close"}, sl_("t2")]
    steps += [{"do": "project", "id": "cvtest000002"}, sl_("t3"), sl_num("sl-opt3", "3", ["opt"]), {"do": "open"}, sl_("t4"), {"do": "close"}]
    steps += [{"do": "pause", "name": "b-swap"}, {"do": "poll"}, sl_("t5"), sl_num("sl-opt4", "4", ["opt"]), {"do": "open"}, sl_("t6")]
    steps += [{"do": "project", "id": PROJECT}, {"do": "target", "id": SID3}, {"do": "close"}, {"do": "project", "id": "cvtest000002"},
              key("sl-Q", "Q", 12, ["shift"])] + sl_tick(0.4) + [{"do": "waitProject", "name": "cv-actions/"}, sl_("t7")]
    lines, c = sl_run("sl6", steps, sl6_change, more=more)
    got = {x.split()[1]: sl_fields(x) for x in lines if re.match(r"SLOTS t\d+ ", x)}
    A, B = "cv-actions/", "b-repo/"
    want = {
        "t1": dict(project=A, open="1", target="11111111"),
        "t2": dict(project=A, open="0", target="11111111"),
        "t3": dict(project=B, open="0", target="88888888"),
        "t4": dict(project=B, open="1", target="88888888"),
        "t5": dict(project=B, open="0", target="dddddddd"),
        "t6": dict(project=B, open="1", target="dddddddd"),
        "t7": dict(project=A, pending="-", open="1", target="33333333"),
    }
    for tag, w in want.items():
        g = got.get(tag)
        if g is None:
            need(problems, False, f"T-SL6 {tag}: no line"); continue
        bad = {k: (v, g[k]) for k, v in w.items() if g[k] != v}
        need(problems, not bad, f"T-SL6 {tag}: {bad}")
    ordered(problems, lines, ["SLOTS assign 3 session=88888888 from=- old=-", "SLOTS assign 4 session=dddddddd from=- old=-",
                              "SLOTS choose - session=33333333 project=cv-actions/ viz=1 state=waiting"])
    notes = [json.loads(x[x.index(" text=") + 6:]) for x in find(lines, "SLOTS note ")]
    need(problems, notes == ["3 番に B の作業 を割り当てました。", "4 番に D の作業 を割り当てました。", "回答待ち 1 / 2"], f"T-SL6 notes {notes}")
    return c


SID_C = "cccccccc-cccc-4ccc-8ccc-cccccccccccc"


@case("T-SL2")
def sl2(problems):
    """I5b (the review of e700de8): sl_run's projects and sessions with a worktree's session of A (5) and one that
    cannot receive (no relay); the steps below, the hand-written lines after"""
    def sl_(tag):
        return {"do": "slots", "tag": tag}
    assign = sl_assign
    q, Q = key("sl-q", "q", 12), key("sl-Q", "Q", 12, ["shift"])
    poll = {"do": "poll"}
    def pause(n):
        return [{"do": "pause", "name": n}, poll]
    more = [session(SID_WT, cwd="{WT}", title="作業木の作業"), session(SID_NORELAY, relay=False, title="受け取れない作業"),
            session(SID_ENDED, projectId="", cwd="/nonexistent-z", title="外の作業")]
    # I13w (2 節 3): the first read's checkouts: the worktree's mark at once, before viz is read again (the list closed)
    steps = [{"do": "waitCheckouts"}, {"do": "targets", "fresh": False}, {"do": "clock"}, {"do": "open"}, {"do": "focusTo", "which": "editor"}]
    # 5: moved over another session: one sentence; a fresh number: its own sentence
    steps += assign("1", SID) + assign("2", SID_B) + assign("4", SID_X) + assign("4", SID) + assign("1", SID_X)
    steps += assign("5", SID_WT) + assign("3", SID_NORELAY)
    # 6: a session in no project: the current project is not remembered (slots.json: project "")
    steps += assign("7", SID_ENDED) + [{"do": "target", "id": SID}, sl_("u0")]
    # 2 (11): 2 then 1 of the current project within 0.3 s: the switch to B dropped at once
    steps += [sl_num("sl-2", "2"), sl_num("sl-1", "1"), sl_("u1")] + sl_tick(0.4) + [sl_("u2")]
    # 3: 2 then 6 (in no project) within 0.3 s: the switch dropped, the page stays
    steps += [sl_num("sl-2", "2"), sl_num("sl-6", "6"), sl_("u3")] + sl_tick(0.4) + [sl_("u4")]
    # 15: a worktree's session (A, its row marked) and one that cannot receive (its gray row)
    steps += [sl_num("sl-5", "5")] + sl_tick(0.4) + [sl_("u5"), sl_num("sl-3", "3")] + sl_tick(0.4) + [sl_("u6")]
    # 4: an ended session of the current project: its gray row at once
    steps += pause("x-end") + [sl_num("sl-1", "1"), sl_("u7")] + sl_tick(0.4)
    # 15: ⇧Q with nothing waiting and no reply: a beep
    steps += pause("calm") + [Q, sl_("u8")]
    # 14: a square's click counts for q, and takes the reply mark away (the reply comes while A's session is the target)
    steps += pause("b-idle") + [sl_("u11"), {"do": "focusTo", "which": "editor"}, {"do": "square", "n": 4}, sl_("u12"),
              {"do": "square", "n": 2}] + sl_tick(0.4) + [{"do": "waitEnter", "n": 2}, sl_("u13"),
              q] + sl_tick(0.4) + [{"do": "waitEnter", "n": 3}, sl_("u13b")]
    # 14 (8): the square's double click: the second click goes to the input, as the key's; the last file still opens
    # (B read once already: its AI changes are put in by the step)
    steps += [{"do": "slotAI", "project": "cvtest000002", "none": True}, {"do": "square", "n": 2}, {"do": "square", "n": 2}, sl_("u9")]
    steps += sl_tick(0.4) + [{"do": "waitEnter", "n": 4}, {"do": "slotAI", "project": "cvtest000002", "session": SID_B, "rels": ["src/b.ts"]}, sl_("u10")]
    # 9: a tab clicked after the press: the last file does not open (moved); 10: z x c do not count as a move
    steps += [{"do": "focusTo", "which": "editor"}, {"do": "slotAI", "project": PROJECT, "none": True}, sl_num("sl-4", "4")] + sl_tick(0.4) + [
              {"do": "waitEnter", "n": 5}, {"do": "tabClick"}, {"do": "slotAI", "project": PROJECT, "session": SID, "rels": ["README.md"]}]
    steps += [{"do": "slotAI", "project": PROJECT, "none": True}, sl_num("sl-2", "2")] + sl_tick(0.4) + [{"do": "waitEnter", "n": 6},
              sl_num("sl-4", "4")] + sl_tick(0.4) + [{"do": "waitEnter", "n": 7}, key("sl-z", "z", 6), key("sl-x", "x", 7), key("sl-c", "c", 8),
              {"do": "slotAI", "project": PROJECT, "session": SID, "rels": ["README.md"]}, sl_("u14")]
    # 1: the history at its cap (100 for the target): Return in the input sends and leaves
    steps += [{"do": "target", "id": SID}, {"do": "historyFill", "target": SID, "n": 100}, {"do": "focusTo", "which": "input"},
              {"do": "text", "s": "上限"}, key("sl-return", "\r", 36), {"do": "focus"}, {"do": "wait", "state": ARRIVED}, sl_("u15")]
    # 15: a project viz has added since the start: the assignment adds it to the list; its number enters it
    steps += pause("add-c") + assign("8", SID_C) + [sl_num("sl-8", "8")] + sl_tick(0.4) + [{"do": "waitEnter", "n": 8}, sl_("u15c")]
    # 7: viz not reached (the fake stopped by its PID): a number of another project: that project, the gray row, the
    # band; a send stops at viz-unreachable; a number whose project is not listed: the page stays, the band, the target
    # changed to it with its gray row;
    # viz again: the row as before
    steps += [{"do": "focusTo", "which": "editor"}] + pause("viz-stop") + [sl_num("sl-2", "2")] + sl_tick(0.4) + [
              {"do": "waitEnter", "n": 9}, sl_("u16"), {"do": "focusTo", "which": "input"}, {"do": "text", "s": "届かない"},
              {"do": "send"}, {"do": "wait", "state": ["failed", "undelivered"]}, {"do": "focusTo", "which": "editor"},
              sl_num("sl-6", "6"), sl_("u17")] + sl_tick(0.4) + pause("viz-start") + [sl_("u18"), {"do": "slotsFile"}]
    # I13w (2 節 2): the last file of A's own working tree: a rewrite in a worktree after it (a path A has too) is not opened
    steps += [{"do": "focusTo", "which": "editor"}, {"do": "slotAI", "project": PROJECT, "none": True}, sl_num("sl-4", "4")] + sl_tick(0.4) + [
              {"do": "waitEnter", "n": 10}, {"do": "slotAI", "project": PROJECT, "session": SID, "rels": ["README.md"],
                                             "worktree": ["web/src/RegisterViewModel.ts"]}, sl_("u19")]
    lines, c = sl_run("sl2", steps, sl2_change, more=more)
    got = {x.split()[1]: x for x in lines if re.match(r"SLOTS u\d+[bc]? ", x)}
    A, B = "cv-actions/", "b-repo/"
    def rows(tag):
        x = got.get(tag, "")
        return json.loads(x[x.index(" rows=") + 6:]) if " rows=" in x else None
    want = {
        "u0": dict(now="-", project=A, target="11111111"),
        "u1": dict(now="1", prev="2", project=A, pending="-", target="aaaaaaaa"),
        "u2": dict(now="1", project=A, pending="-", target="aaaaaaaa"),
        "u3": dict(now="6", prev="2", project=A, pending="-", target="bbbbbbbb"),
        "u4": dict(now="6", project=A, pending="-", target="bbbbbbbb"),
        "u5": dict(now="5", project=A, target="55555555"),
        "u6": dict(now="3", project=A, target="77777777"),
        "u7": dict(now="1", prev="3", project=A, target="aaaaaaaa"),
        "u8": dict(now="1", beeps="2"),
        "u11": dict(now="1", project=A, target="aaaaaaaa", replied="88888888"),
        "u12": dict(now="4", prev="1", project=A, replied="88888888"),
        "u13": dict(now="2", prev="4", project=B, replied="-"),
        "u13b": dict(now="4", prev="2", project=A),
        "u9": dict(now="2", project=A, pending=B, focus="chat", typing="1"),
        "u10": dict(now="2", project=B, page="src/b.ts:1"),
        "u14": dict(now="4", project=A, page="README.md:1"),
        "u15": dict(now="4", focus="code", typing="0"),
        "u15c": dict(now="8", prev="4", project="c-wt/", target="cccccccc"),
        "u16": dict(now="2", project=B, target="88888888"),
        "u17": dict(now="6", project=B, pending="-", target="bbbbbbbb"),
        "u18": dict(project=B, target="bbbbbbbb"),
        "u19": dict(now="4", project=A, page="README.md:1"),
    }
    for tag, w in want.items():
        g = got.get(tag)
        if g is None:
            need(problems, False, f"T-SL2 {tag}: no line"); continue
        f = sl_fields(g)
        bad = {k: (v, f[k]) for k, v in w.items() if f[k] != v}
        need(problems, not bad, f"T-SL2 {tag}: {bad}")
    # 13: the rows as the list draws them; 4, 15: the gray rows ("~"), the worktree's mark; 7: the offline row
    r5 = rows("u5") or ""
    need(problems, "5 · 作業木の作業（待機） · wt" in r5.split("|"), f"T-SL2 u5 worktree row {r5}")
    need(problems, "~3 · 受け取れない作業 — viz から受け取る設定になっていない" in (rows("u6") or "").split("|"), f"T-SL2 u6 {rows('u6')}")
    need(problems, "~1 · 終わる作業 — 終了している" in (rows("u7") or "").split("|"), f"T-SL2 u7 {rows('u7')}")
    need(problems, "~2 · B の作業 — viz とつながっていない" in (rows("u16") or "").split("|"), f"T-SL2 u16 {rows('u16')}")
    need(problems, "~6 · どこにも無い — viz とつながっていない" in (rows("u17") or "").split("|"), f"T-SL2 u17 {rows('u17')}")
    need(problems, {"2 · B の作業（待機）", "6 · どこにも無い（待機）"} <= set((rows("u18") or "").split("|")), f"T-SL2 u18 {rows('u18')}")
    notes = [json.loads(x[x.index(" text=") + 6:]) for x in find(lines, "SLOTS note ")]
    need(problems, notes[:8] == ["1 番に 会員登録の修正 を割り当てました。", "2 番に B の作業 を割り当てました。",
                                 "4 番に 終わる作業 を割り当てました。",
                                 "会員登録の修正 を 1 番から 4 番に移しました（前の 4 番は 終わる作業）。",
                                 "1 番に 終わる作業 を割り当てました。", "5 番に 作業木の作業 を割り当てました。",
                                 "3 番に 受け取れない作業 を割り当てました。", "7 番に 外の作業 を割り当てました。"], f"T-SL2 notes {notes[:8]}")
    need(problems, "このセッションのフォルダは CodeView のプロジェクトにありません。送り先だけ替えました。" in notes
         and "1 番のセッション（終わる作業）は終わっています。" in notes, f"T-SL2 notes {notes}")
    need(problems, notes[-2:] == ["viz につながりません。", "viz につながりません。"], f"T-SL2 notes at the end {notes[-3:]}")
    ordered(problems, lines, ["SLOTS next none", "SLOTS press 2 input", "SLOTS last open=src/b.ts", "SLOTS last moved",
                              "SLOTS last open=README.md", "SLOTS sendLeave taken=1", "SLOTS last open=README.md"])
    # I13w (2 節 3): the worktree's session marked before viz was read again
    t0 = [json_tail(x) for x in find(lines, "CHAT targets json=")][:1]
    m0 = {t["id"]: t["mark"] for t in (t0[0] if t0 else [])}
    need(problems, m0.get(SID_WT) == "worktree:wt", f"T-SL2 the first read's checkouts: {m0}")
    off = [x for x in find(lines, "SLOTS offline ") + find(lines, "CHAT entry ") if "offline" in x or "state=posting" not in x]
    need(problems, any(x.startswith("SLOTS offline session=88888888 ") for x in off)
         and any(re.fullmatch(r"CHAT entry id=\S+ state=failed code=viz-unreachable", x) for x in off), f"T-SL2 offline {off}")
    need(problems, find(lines, "SLOTS added project=") == ["SLOTS added project=c-wt/"], f"T-SL2 a project added {find(lines, 'SLOTS added')}")
    j = json.loads((c.dir / "state" / "slots.json").read_text(encoding="utf-8"))
    sj = {n: (v["session"], v["project"]) for n, v in j["slots"].items()}
    # 6: the session in no project is kept with no project (""), not the project shown at the assignment
    need(problems, sj == {"1": (SID_X, PROJECT), "2": (SID_B, "cvtest000002"), "3": (SID_NORELAY, PROJECT), "4": (SID, PROJECT),
                          "5": (SID_WT, PROJECT), "6": (SID_Y, "nope"), "7": (SID_ENDED, ""), "8": (SID_C, "cvtest000003")}, f"T-SL2 slots.json {sj}")
    return c


# --- I6 (I-fps-design P2, 03 15.8): the session list while Tab is held (12 16, T-SB) ---

SID_AG = "c1c1c1c1-c1c1-4c1c-8c1c-c1c1c1c1c1c1"      # A: idle, an agent of it waits on a question
SID_RP = "c2c2c2c2-c2c2-4c2c-8c2c-c2c2c2c2c2c2"      # A: busy, then idle (a reply)
SID_E1 = "c3c3c3c3-c3c3-4c3c-8c3c-c3c3c3c3c3c3"      # A: ended, no number (not a row)
SID_B2 = "c4c4c4c4-c4c4-4c4c-8c4c-c4c4c4c4c4c4"      # B: its main agent's target an absolute path under B
SID_B3 = "c5c5c5c5-c5c5-4c5c-8c5c-c5c5c5c5c5c5"      # B: an absolute path outside B
SID_B4 = "c6c6c6c6-c6c6-4c6c-8c6c-c6c6c6c6c6c6"      # B: a relative path going up
SID_NP = "c7c7c7c7-c7c7-4c7c-8c7c-c7c7c7c7c7c7"      # I6b: in no project, no number
SB_MORE = [session(SID_AG, title="エージェント待ち"), session(SID_RP, status="busy", title="返事の作業"),
           session(SID_E1, status="ended", title="終わった作業")] + [
    {**session(sid, projectId="cvtest000002", title=t), "cwd": "/nonexistent-b"}
    for sid, t in ((SID_B2, "B の別の作業"), (SID_B3, "B の外の作業"), (SID_B4, "B の上の作業"))]
SB_AGENTS = [{"id": "agent-ag-1", "sessionId": SID_AG, "state": "waiting", "waitingOn": "question", "kind": "sub"},
             {"id": SID_B, "sessionId": SID_B, "state": "busy", "kind": "main", "target": {"file": "src/b.ts"}},
             {"id": SID_B2, "sessionId": SID_B2, "state": "idle", "kind": "main", "target": {"file": "{B}/src/c.ts"}},
             {"id": SID_B3, "sessionId": SID_B3, "state": "idle", "kind": "main", "target": {"file": "/nonexistent-z/out.ts"}},
             {"id": SID_B4, "sessionId": SID_B4, "state": "idle", "kind": "main", "target": {"file": "../up.ts"}},
             {"id": SID, "sessionId": SID, "state": "idle", "kind": "main", "target": {"file": "web/not-shown.ts"}}]
SB_LINE = re.compile(r'^BOARD (\S+) up=1 sel=(-?\d+) w=(\d+) lead=("(?:[^"\\]|\\.)*") note=("(?:[^"\\]|\\.)*") rows=(\[.*\]) focus=(\S+)$')


def sb_ev(name: str, kind: str, ch: str = "\t", code: int = 48, mods: list | None = None) -> dict:
    """a key pressed (down), let go (up) or the modifiers (flags) through the window; BOARD ev <name> after it"""
    return {"do": "sbEv", "name": name, "kind": kind, "ch": ch, "code": code, "mods": mods or []}


def sb_open(name: str) -> list:
    """Tab pressed and held 0.25 s (the key input's timer at its deadline): the list opens"""
    return [sb_ev(name + "-down", "down"), {"do": "sbLong", "name": name + "-long"}]


def sb_tap(name: str, ch: str, code: int, mods: list | None = None) -> list:
    return [sb_ev(name, "down", ch, code, mods), sb_ev(name + "-up", "up", ch, code, mods)]


def sb_dump(tag: str) -> dict:
    return {"do": "sbDump", "tag": tag}


def sb_lines(lines: list[str]) -> dict:
    """the BOARD <tag> lines of sbDump: tag -> (up, sel, lead, note, rows, focus); a list closed: (0, focus)"""
    out = {}
    for x in lines:
        m = SB_LINE.match(x)
        if m:
            out[m.group(1)] = (1, int(m.group(2)), json.loads(m.group(4)), json.loads(m.group(5)), json.loads(m.group(6)), m.group(7))
            continue
        m = re.match(r"^BOARD (\S+) up=0 focus=(\S+)$", x)
        if m:
            out[m.group(1)] = (0, m.group(2))
    return out


def sb_prep(bindings: dict | None = None):
    """slots.json: 1 B's busy session, 2 A's, 4 A's that has ended (ended in the snapshot too), 5 the factory's, 6 the
    one in no project; keys.json with the preset fps (and bindings)"""
    def go(c):
        one = {"at": "2026-12-06T00:00:00Z"}
        (c.dir / "state" / "slots.json").write_text(json.dumps({"version": 1, "slots": {
            "1": {**one, "session": SID_B, "project": "cvtest000002", "name": "B の作業"},
            "2": {**one, "session": SID, "project": PROJECT, "name": "会員登録の修正"},
            "4": {**one, "session": SID_X, "project": PROJECT, "name": "終わる作業"},
            "5": {**one, "session": SID_FACTORY, "project": "factory0001", "name": "工場"},
            "6": {**one, "session": SID_Y, "project": "nope", "name": "どこにも無い"}}}) + "\n", encoding="utf-8")
        body = {"format": "jui-codeview-keys", "version": 1, "preset": "fps"}
        if bindings:
            body["bindings"] = bindings
        (c.dir / "keys.json").write_text(json.dumps(body) + "\n", encoding="utf-8")
        set_status(c.dir / "snapshot.json", SID_X, "ended")
    return go


def sb_change(name, so_far, snap, ctl):
    """T-SB's pauses: A's busy session and the one waiting for a permission idle (sb-change: a reply, a wait ended);
    the fake viz stopped by its own PID and another started (sl2_change's viz-stop, viz-start)"""
    if name == "sb-change":
        set_status(snap, SID_RP, "idle")
        set_status(snap, SID2, "idle")
    else:
        sl2_change(name, so_far, snap, ctl)


@case("T-SB")
def sb(problems):
    """I6 (12 16): sl_run's projects and sessions with SB_MORE, SB_AGENTS and sb_prep's slots.json; A's session SID's
    AI change README.md (in memory). The steps below, each part's hand-written lines after"""
    A, B = "repo", "b-repo"
    poll = {"do": "poll"}
    def pause(n):
        return [{"do": "pause", "name": n}, poll]
    def sl_(tag):
        return {"do": "slots", "tag": tag}
    esc = sb_tap("esc", "\u001b", 53)
    steps = [{"do": "clock"}, poll, {"do": "slotAI", "project": PROJECT, "session": SID, "rels": ["README.md"], "read": False},
             {"do": "open"}, {"do": "target", "id": SID}, {"do": "close"}, {"do": "setFocus", "which": "nav"}, sl_("s0")]
    # 1-3: the rows, their order and columns; the pointer over row 6 chooses it; viz read again: the rows made again,
    # the row chosen kept by its session; let go: closed, nothing changed
    steps += sb_open("t1") + [sb_dump("t1"), {"do": "sbHover", "row": 6}, sb_dump("t1-hover")] + pause("sb-change") + [
        sb_dump("t2"), sb_ev("t2-up", "up"), sb_dump("t2-closed"), sl_("s1")]
    # 4: an empty number keeps it up with its words under the rows; 1 chooses B's session and closes it at once; the
    # switch comes due after it (B entered); Tab let go after it does nothing
    steps += sb_open("t4") + sb_tap("t4-3", "3", 20) + [sb_dump("t4-empty")] + sb_tap("t4-1", "1", 18) + [
        sb_dump("t4-chosen"), sb_ev("t4-up", "up")] + sl_tick(enters=2) + [sl_("s2")]
    # 5: ⌥ numbers: the row chosen given 3 (empty), another row given 3 (replaced), a numbered row given 7 (moved);
    # the rows made again, the row kept by its session; talking: a beep, the words kept; let go: the last words on the band
    steps += sl_tick(1.0) + sb_open("t5") + [{"do": "sbHover", "row": 4}] + sb_tap("t5-o3", "3", 20, ["opt"]) + [sb_dump("t5-a"),
        {"do": "sbHover", "row": 6}] + sb_tap("t5-o3b", "3", 20, ["opt"]) + [sb_dump("t5-b"),
        {"do": "sbHover", "row": 3}] + sb_tap("t5-o7", "7", 26, ["opt"]) + [sb_dump("t5-c"),
        {"do": "talk", "on": True}] + sb_tap("t5-o8", "8", 28, ["opt"]) + [{"do": "talk", "on": False}, sb_dump("t5-talk"),
        sb_ev("t5-up", "up"), {"do": "status"}, sl_("s3")]
    # 6: e on a row with no number (as ⇧Q chooses: no number now); a click on a numbered row (its number); Return on
    # A's row with no number (the switch after it)
    steps += sl_tick(1.0) + sb_open("t6") + [{"do": "sbHover", "row": 9}] + sb_tap("t6-e", "e", 14) + [sb_dump("t6-e"),
        sb_ev("t6-up", "up"), sl_("s4")] + sl_tick(1.0) + sb_open("t6b") + [{"do": "sbClick", "row": 0}, sb_dump("t6-click"),
        sb_ev("t6b-up", "up"), sl_("s5")] + sl_tick(1.0) + sb_open("t6c") + [{"do": "sbHover", "row": 5}] + sb_tap("t6-ret", "\r", 36) + [
        sb_dump("t6-return"), sb_ev("t6c-up", "up")] + sl_tick(enters=3) + [sl_("s6")]
    # 7: let go with nothing chosen: nothing changes; Esc, the scrim, the window going away, ⌘ added: closed
    steps += sl_tick(1.0) + sb_open("t7") + [sb_ev("t7-up", "up"), sl_("s7")] + sb_open("t7b") + esc + [sb_dump("t7-esc"), sb_ev("t7b-up", "up")]
    steps += sb_open("t7c") + [{"do": "sbScrim"}, sb_dump("t7-scrim"), sb_ev("t7c-up", "up")]
    steps += sb_open("t7d") + [{"do": "sbAway", "name": "t7-away", "why": "resign"}, sb_dump("t7-away"), sb_ev("t7d-up", "up")]
    steps += sb_open("t7e") + [sb_ev("t7-cmd", "flags", mods=["cmd"]), sb_dump("t7-cmd"), sb_ev("t7-nocmd", "flags"), sb_ev("t7e-up", "up")]
    # 8: opened from the right column (setFocus), and from it chosen by a click (the first responder only): back there
    steps += [{"do": "setFocus", "which": "rail"}] + sb_open("t8") + [sb_ev("t8-up", "up"), sb_dump("t8-rail"),
              {"do": "setFocus", "which": "nav"}, {"do": "focusTo", "which": "rail"}] + sb_open("t8b") + [
              sb_ev("t8b-up", "up"), sb_dump("t8-click"), {"do": "setFocus", "which": "nav"}]
    # 9: a run of ⇧W ended when it opens (its page opened first); a switch waiting loads before it opens; talking: a beep
    steps += [{"do": "stepManual"}] + sb_tap("t9-z", "z", 6) + [{"do": "file", "rel": WH_STEP_FROM}, {"do": "wheelPage", "name": "t9-from"},
              sb_ev("t9-shift", "flags", mods=["shift"])] + sb_tap("t9-W", "W", 13, ["shift"]) + [sb_ev("t9-noshift", "flags"),
              {"do": "wheelPage", "name": "t9-run"}, {"do": "navSel"}] + sb_open("t9") + [{"do": "wheelPage", "name": "t9-open"}, sb_ev("t9-up", "up")]
    steps += sl_tick(1.0) + sb_tap("t9-1", "1", 18) + sb_open("t9b") + [sl_("s8"), sb_ev("t9b-up", "up")] + sl_tick(enters=4) + [sl_("s9")]
    steps += [{"do": "talk", "on": True}] + sb_open("t9c") + [sb_dump("t9-talk"), sb_ev("t9c-up", "up"), {"do": "talk", "on": False}, sl_("s10")]
    # 10: viz not reached: its last lists, the first line saying so; on another project's tab (A's file under B): opens
    steps += pause("viz-stop") + sb_open("t10") + [sb_dump("t10-offline"), sb_ev("t10-up", "up")] + pause("viz-start")
    steps += [{"do": "file", "rel": "src/b.ts"}, {"do": "project", "id": PROJECT}, {"do": "tabSelect", "rel": "src/b.ts", "project": "cvtest000002"},
              {"do": "foreign"}] + sb_open("t10b") + [sb_dump("t10-foreign"), sb_ev("t10b-up", "up"), {"do": "foreign"}]
    # 11: another list: a number goes to its field (the files' list) or does nothing (the projects' list)
    steps += [{"do": "setFocus", "which": "nav"}, sl_("s11")] + sb_tap("t11-o", "o", 31) + sb_tap("t11-1", "1", 18) + [{"do": "sbOverlay"}] + esc + [
              {"do": "sbOther"}] + sb_tap("t11-2", "2", 19) + [{"do": "sbOverlay"}] + esc + [sl_("s12")]
    # 12: a number chosen (the list closed), the projects' list opened while Tab is still held: its release leaves that list
    steps += sl_tick(1.0) + sb_open("t12") + sb_tap("t12-1", "1", 18) + [{"do": "sbOther"}, sb_ev("t12-up", "up"), {"do": "sbOverlay"}] + esc
    lines, c = sl_run("sb", steps, sb_change, more=SB_MORE, agents=SB_AGENTS, prep=sb_prep())
    got, sl = sb_lines(lines), {x.split()[1]: sl_fields(x) for x in lines if re.match(r"SLOTS s\d+ ", x)}
    # hand-written: the rows as "number|name|state|project's folder|file" (- no number). Not rows: 5 (the factory's)
    # and the ended one with no number. The current project's files from its AI changes (A: SID's README.md), the
    # other project's from viz's main agents' targets (B: relative, absolute under B, outside B, going up)
    n1, n2a, n2b = "1|B の作業|作業中|b-repo|src/b.ts", "2|会員登録の修正|待機|repo|README.md", "2|会員登録の修正|待機|repo|web/not-shown.ts"
    n1b, n4, n6 = "1|B の作業|作業中|b-repo|", "4|終わる作業|終了|repo|", "6|どこにも無い|待機||"
    q, pw, ag = "-|質問の作業|回答待ち|repo|", "-|許可の作業|許可待ち|repo|", "-|エージェント待ち|回答待ち|repo|"
    bs = ["-|B の別の作業|待機|b-repo|src/c.ts", "-|B の外の作業|待機|b-repo|out.ts", "-|B の上の作業|待機|b-repo|up.ts"]
    bs0 = ["-|B の別の作業|待機|b-repo|", "-|B の外の作業|待機|b-repo|", "-|B の上の作業|待機|b-repo|"]
    rows1 = [n1, n2a, n4, n6, q, pw, ag, "-|返事の作業|作業中|repo|"] + bs
    rows2 = [n1, n2a, n4, n6, q, ag, "-|返事の作業|返事あり|repo|", "-|許可の作業|待機|repo|"] + bs
    later = ["3|返事の作業|返事あり|repo|", n6, "7|終わる作業|終了|repo|", q, ag, "-|許可の作業|待機|repo|"]
    want = {
        "t1": (1, 1, "", "", rows1, "nav"), "t1-hover": (1, 6, "", "", rows1, "nav"),
        "t2": (1, 5, "", "", rows2, "nav"), "t2-closed": (0, "nav"),
        "t4-empty": (1, 1, "", "3 番は空いています。⌥3 で今の送り先をこの番号に割り当てられます。", rows2, "nav"), "t4-chosen": (0, "nav"),
        "t5-a": (1, 2, "", "3 番に 質問の作業 を割り当てました。",
                 [n1b, n2b, "3|質問の作業|回答待ち|repo|", n4, n6, ag, "-|返事の作業|返事あり|repo|", "-|許可の作業|待機|repo|"] + bs0, "nav"),
        "t5-b": (1, 2, "", "3 番を 返事の作業 に替えました（前は 質問の作業）。",
                 [n1b, n2b, "3|返事の作業|返事あり|repo|", n4, n6, q, ag, "-|許可の作業|待機|repo|"] + bs0, "nav"),
        "t5-c": (1, 4, "", "終わる作業 を 4 番から 7 番に移しました。", [n1b, n2b] + later + bs0, "nav"),
        "t5-talk": (1, 4, "", "終わる作業 を 4 番から 7 番に移しました。", [n1b, n2b] + later + bs0, "nav"),
        "t6-e": (0, "nav"), "t6-click": (0, "nav"), "t6-return": (0, "nav"),
        "t7-esc": (0, "nav"), "t7-scrim": (0, "nav"), "t7-away": (0, "nav"), "t7-cmd": (0, "nav"),
        "t8-rail": (0, "rail"), "t8-click": (0, "rail"), "t9-talk": (0, "nav"),
        "t10-offline": (1, 0, "viz につながりません（前に読んだ状態です）", "", [n1b, n2b] + later + bs0, "nav"),
        "t10-foreign": (1, 5, "", "", [n1, n2a] + later + bs, "code"),
    }
    for tag, w in want.items():
        need(problems, got.get(tag) == w, f"T-SB {tag}: {got.get(tag)}")
    A_, B_ = "cv-actions/", "b-repo/"
    swant = {
        "s1": dict(now="-", project=A_, target="11111111", replied="c2c2c2c2"),
        "s2": dict(now="1", prev="-", project=B_, pending="-", target="88888888", enters="2", beeps="1"),
        "s3": dict(now="1", project=B_, beeps="2", squares="1:work*,2:idle,3:reply,5:idle,6:idle,7:gone"),
        "s4": dict(now="-", prev="1", project=B_, target="c5c5c5c5"),
        "s5": dict(now="1", prev="-", project=B_, target="88888888"),
        "s6": dict(now="-", prev="1", project=A_, pending="-", target="33333333", enters="3"),
        "s7": dict(now="-", prev="1", project=A_, target="33333333", enters="3"),
        "s8": dict(now="1", project=B_, pending="-", target="88888888"),
        "s9": dict(now="1", project=B_, pending="-", enters="4"),
        "s10": dict(now="1", project=B_, beeps="3"),
    }
    for tag, w in swant.items():
        g = sl.get(tag)
        if g is None:
            need(problems, False, f"T-SB {tag}: no line"); continue
        bad = {k: (v, g[k]) for k, v in w.items() if g[k] != v}
        need(problems, not bad, f"T-SB {tag}: {bad}")
    need(problems, sl.get("s11") is not None and {k: v for k, v in sl["s11"].items() if k != "beeps"} == {k: v for k, v in (sl.get("s12") or {}).items() if k != "beeps"},
         f"T-SB s11 s12: {sl.get('s11')} {sl.get('s12')}")
    # the release bound to the list it opened; why each list closed; the key input's lines
    ordered(problems, lines, [
        'BOARD ev t1-long outs="LONG session.board" up=1', "BOARD close why=release focus=nav", 'BOARD ev t2-up outs="HOLD up session.board" up=0',
        'BOARD ev t4-3 outs="TAP overlay.slot3" up=1', "SLOTS choose 1 session=88888888 …", "BOARD close why=number focus=nav",
        "BOARD release none", 'BOARD ev t5-o3 outs="TAP overlay.assign3" up=1', "SLOTS assign 8 refused=talking",
        "BOARD close why=release focus=nav", "CHAT status 'はじめに  ·  終わる作業 を 4 番から 7 番に移しました。'",
        "SLOTS choose - session=c5c5c5c5 …", "BOARD close why=pick …", "BOARD release none",
        "SLOTS choose 1 session=88888888 …", "BOARD close why=pick …", "SLOTS choose - session=33333333 …", "BOARD close why=pick …",
        "BOARD close why=release focus=nav", "BOARD close why=close focus=nav", "BOARD release none",
        "BOARD close why=close focus=nav", "BOARD release none", 'BOARD ev t7-away outs="HOLD up session.board" up=0',
        'BOARD ev t7-cmd outs="HOLD up session.board" up=0', "BOARD close why=release focus=rail", "BOARD close why=release focus=rail",
        f"CHAT wheel page t9-from page={WH_STEP_FROM} ctx=-", f"CHAT wheel page t9-run page={WH_STEP_FROM} ctx=-",
        'BOARD ev t9-long outs="LONG session.board" up=1',
        "SLOTS choose 1 session=88888888 …", 'BOARD ev t9b-long outs="LONG session.board" up=1',
        "BOARD open refused=talking", 'BOARD ev t9c-long outs="LONG session.board" up=0',
        "CHAT foreign refused=0", 'BOARD ev t10b-long outs="LONG session.board" up=1', "CHAT foreign refused=0",
        'BOARD overlay kind=quick input="1"', 'BOARD ev t11-2 outs="TAP overlay.slot2" up=0', 'BOARD overlay kind=switch input="-"',
        "SLOTS choose 1 session=88888888 …", "BOARD close why=number …", "BOARD other kind=switch", "BOARD release none",
        'BOARD overlay kind=switch input="-"'])
    # 9: the page the run stopped on (the list's row after ⇧W, not opened yet: the step clock held) opened when the list opened
    run_to = [x[len("CHAT nav sel="):] for x in find(lines, "CHAT nav sel=")]
    opened = [field(x, "page") for x in find(lines, "CHAT wheel page t9-open ")]
    need(problems, len(run_to) == 1 and run_to[0] not in ("-", WH_STEP_FROM) and opened == run_to, f"T-SB t9 run {run_to} {opened}")
    need(problems, find(lines, "CHAT tab found=") == ["CHAT tab found=1"], f"T-SB tab {find(lines, 'CHAT tab found=')}")
    need(problems, not find(lines, "BOARD no ") and not find(lines, "CHAT step unknown"), f"T-SB misses {find(lines, 'BOARD no ')}")
    # 11: keys.json with overlay.assign2 taken off: ⌥2 in the list is nothing (not overlay.slot2: nothing chosen, the list up)
    steps = [{"do": "clock"}, poll, {"do": "setFocus", "which": "nav"}, sl_("u0")] + sb_open("u") + [{"do": "sbHover", "row": 4}] + sb_tap(
        "u-o2", "2", 19, ["opt"]) + [sb_dump("u-opt2"), sb_ev("u-up", "up"), sl_("u1")]
    lines, c2 = sl_run("sb2", steps, more=SB_MORE, agents=SB_AGENTS, prep=sb_prep({"overlay.assign2": []}))
    g = sb_lines(lines)
    need(problems, g.get("u-opt2", (0,))[:2] == (1, 4), f"T-SB u-opt2 {g.get('u-opt2')}")
    ordered(problems, lines, ['BOARD ev u-o2 outs="" up=1'])
    need(problems, not find(lines, "SLOTS choose") and not find(lines, "SLOTS assign"), f"T-SB u {find(lines, 'SLOTS ')}")
    u = {x.split()[1]: sl_fields(x) for x in lines if re.match(r"SLOTS u\d ", x)}
    need(problems, u.get("u0") is not None and u.get("u0") == u.get("u1"), f"T-SB u0 u1 {u}")
    # I6b (1): a choice after an assignment closes the list with the choice's words on the band, not the assignment's.
    # ⌥3 on 質問の作業's row, then 4 (A's session that has ended); ⌥7 on 許可の作業's row, then e on a session in no
    # project (a row with no number)
    np_ = {**session(SID_NP, projectId="", title="フォルダの外の作業"), "cwd": "/nonexistent-np"}
    steps = [{"do": "clock"}, poll, {"do": "setFocus", "which": "nav"}] + sb_open("v1") + [{"do": "sbHover", "row": 4}] + sb_tap(
        "v1-o3", "3", 20, ["opt"]) + [sb_dump("v1-a")] + sb_tap("v1-4", "4", 21) + [sb_dump("v1-chosen"), {"do": "status"}, sb_ev("v1-up", "up")]
    steps += sl_tick(1.0) + sb_open("v2") + [{"do": "sbHover", "row": 5}] + sb_tap("v2-o7", "7", 26, ["opt"]) + [sb_dump("v2-a"),
              {"do": "sbHover", "row": 6}] + sb_tap("v2-e", "e", 14) + [sb_dump("v2-chosen"), {"do": "status"}, sb_ev("v2-up", "up")]
    lines, c3 = sl_run("sb3", steps, more=[np_], prep=sb_prep())
    g = sb_lines(lines)
    gone, n6_, ask, perm, out_ = "4|終わる作業|終了|repo|", "6|どこにも無い|待機||", "質問の作業|回答待ち|repo|", "許可の作業|許可待ち|repo|", "-|フォルダの外の作業|待機||"
    want = {"v1-a": (1, 2, "", "3 番に 質問の作業 を割り当てました。", ["1|B の作業|作業中|b-repo|", "2|会員登録の修正|待機|repo|", "3|" + ask, gone, n6_, "-|" + perm, out_], "nav"),
            "v1-chosen": (0, "nav"),
            "v2-a": (1, 5, "", "7 番に 許可の作業 を割り当てました。", ["1|B の作業|作業中|b-repo|", "2|会員登録の修正|待機|repo|", "3|" + ask, gone, n6_, "7|" + perm, out_], "nav"),
            "v2-chosen": (0, "nav")}
    for tag, w in want.items():
        need(problems, g.get(tag) == w, f"T-SB {tag}: {g.get(tag)}")
    need(problems, find(lines, "CHAT status ") == ["CHAT status 'はじめに  ·  4 番のセッション（終わる作業）は終わっています。'",
                                                  "CHAT status 'はじめに  ·  このセッションのフォルダは CodeView のプロジェクトにありません。送り先だけ替えました。'"],
         f"T-SB v status {find(lines, 'CHAT status ')}")
    ordered(problems, lines, ["SLOTS choose 4 session=aaaaaaaa …", "BOARD close why=number focus=nav", "SLOTS choose - session=c7c7c7c7 …",
                              "BOARD close why=pick focus=nav"])
    # I6b (2): Tab held (under 0.25 s) and ⌥A pressed: Tab's short press first (focus.next), then ⌥A in the focus it
    # leaves. From the left list on a review's page: the focus in the page, the card approved. From the page: the focus
    # in the right column, where ⌥A is not the review's (nothing decided)
    tab = lambda n, k: sb_ev(n, k)
    oa = lambda n, k: sb_ev(n, k, "a", 0, ["opt"])
    steps = [{"do": "clock"}, {"do": "review"}, {"do": "reviewCard", "n": 0}, {"do": "setFocus", "which": "nav"}, {"do": "reviewDecided"},
             tab("w1-tab", "down"), oa("w1-oa", "down"), {"do": "reviewDecided"}, oa("w1-oa-up", "up"), tab("w1-tab-up", "up"),
             {"do": "reviewCard", "n": 1}, {"do": "setFocus", "which": "code"}, {"do": "reviewDecided"},
             tab("w2-tab", "down"), oa("w2-oa", "down"), {"do": "reviewDecided"}, oa("w2-oa-up", "up"), tab("w2-tab-up", "up"),
             # later-a (I6b, the busy way): a send being prepared; from the left list, Tab held and ⌥A: Tab's short press
             # first, then ⌥A looked at again in the focus it leaves, still busy: it waits (BUSY), nothing decided. Busy comes after
             # Tab is down (Tab pressed while busy waits itself: no pair)
             {"do": "reviewCard", "n": 1}, {"do": "setFocus", "which": "nav"},
             tab("w3-tab", "down"), {"do": "actionsBusy", "on": True}, oa("w3-oa", "down"), {"do": "reviewDecided"}, oa("w3-oa-up", "up"), tab("w3-tab-up", "up"),
             {"do": "actionsBusy", "on": False}]
    lines, c4, _ = ap_run("sb4", steps, edits=AP_EDITS)
    need(problems, find(lines, "CHAT review decided=") == ["CHAT review decided=0 focus=nav", "CHAT review decided=1 focus=code",
                                                          "CHAT review decided=1 focus=code", "CHAT review decided=1 focus=rail",
                                                          "CHAT review decided=1 focus=code"],
         f"T-SB w decided {find(lines, 'CHAT review decided=')}")
    need(problems, [x for x in find(lines, "BOARD ev w") if " outs=\"\" " not in x] == [
        'BOARD ev w1-oa outs="TAP focus.next; TAP review.approve" up=0', 'BOARD ev w2-oa outs="TAP focus.next" up=0',
        'BOARD ev w3-oa outs="TAP focus.next; BUSY" up=0'],
         f"T-SB w outs {find(lines, 'BOARD ev w')}")
    return c


@case("T-AP")
def ap(problems):
    def cap_from_viz(name, so_far):
        # 7 (the review's 10): the cap counted here from the block the fake viz got with the second send, not by the viewer
        ps = posts(ctx[0])
        t = json.loads(ps[-1]["body"])["text"] if ps else ""
        block = t.partition("\n\n")[2]
        ctx[1] = 20_000 - len(block) - 2
        Path(fill).write_text(str(ctx[1] - 1) + "\n", encoding="utf-8")
    ctx: list = [None, 0]                                  # the case (set by ap_run) and the cap counted
    fill = str(BUILD / "ap" / "near-cap.txt")              # the file nearCap reads (prepare makes build/chat/ap)
    on_editor = {"do": "focusTo", "which": "editor"}
    def code(a, b):
        return [{"do": "file", "rel": AP_FILE, "from": a, "to": b}, on_editor]
    status = {"do": "status"}
    steps = ap_first_two() + [
        # 9: sent with B chosen: the text has A's words, the attached block is B's place (G's own)
        {"do": "target", "id": SID}, {"do": "send"}, {"do": "wait", "state": DONE},
        # (the review's 9) the focus in the left list: the page's place, the focus kept
        {"do": "focusTo", "which": "nav"}, {"do": "setFocus", "which": "nav"}, ap_key("ap9-nav"), {"do": "place"}, {"do": "focus"}, {"do": "text", "s": ""},
        # 3: x typed in the input, then three lines of a file and ⇧Y
        {"do": "focusTo", "which": "input"}, key("ap3-x", "x", 7)] + code(6, 8) + [ap_key("ap3"), {"do": "place"},
        # 4: z typed right after the words, then ⌘Z twice: the z, then the words, each alone
        {"do": "focusTo", "which": "input"}, key("ap4-z", "z", 6), key("ap4-cmd+z", "z", 6, ["cmd"]),
        key("ap4-cmd+z-2", "z", 6, ["cmd"]), {"do": "place"},
        # 8: ⇧Y in the input is a Y
        ap_key("ap8"), {"do": "place"}, key("ap8-cmd+z", "z", 6, ["cmd"])] + code(6, 6) + [
        # (the review's 8) one line: <rel>:<a>
        ap_key("ap8-line"), {"do": "place"},
        # (the review's 7) where it goes: the end of the selection (cd kept), no blank after （
        {"do": "text", "s": "ab（cd"}, {"do": "focusTo", "which": "input"}, {"do": "select", "loc": 3, "len": 2}, on_editor,
        ap_key("ap7-sel"), {"do": "place"},
        {"do": "text", "s": "ab（"}, {"do": "focusTo", "which": "input"}, {"do": "select", "loc": 3, "len": 0}, on_editor,
        ap_key("ap7-paren"), {"do": "place"},
        # 5: a secret-looking file: refused, its notice on the band, the input as it was
        {"do": "file", "rel": AP_SECRET, "from": 1, "to": 1}, on_editor, ap_key("ap5"), {"do": "place"}, status] + code(6, 8) + [
        # 6: A's file tab with project B picked: refused at the gate (the page moved: 5's note gone). Picking B shows B's
        # remembered page or its welcome page (I4), so A's tab is brought to the front first
        {"do": "project", "id": "cvtest000002"}, {"do": "tabSelect", "rel": AP_FILE, "project": PROJECT}, ap_key("ap6"), {"do": "place"}, status,
        {"do": "project", "id": PROJECT}] + code(6, 8) + [
        # 7: a send with this page's block, the runner counts the cap from it; one short of it, the words go over
        {"do": "text", "s": "c"}, {"do": "send"}, {"do": "wait", "state": ARRIVED}, {"do": "pause", "name": "cap"},
        {"do": "nearCap", "file": fill}, ap_key("ap7"), {"do": "place"}, status,
        # (the review's 2) refused, then added without the page moving: the note goes
        {"do": "text", "s": ""}, ap_key("ap2-after"), {"do": "place"},
        # (the review's 4) a <channel in the input does not let it pass the cap
        {"do": "nearCap", "file": fill, "prefix": "<channel "}, ap_key("ap-tag"), {"do": "place"},
        # (the review's 6) the band alone (a new session's band in the lowest panel): refused, the input as it was
        {"do": "text", "s": "band"}, {"do": "drag", "by": 1000}, {"do": "newSession"}, ap_key("ap6-band"), {"do": "place"}]
    lines, c, _ = ap_run("ap", steps, env={"SHOT_PROTOCOL": "1"}, on_pause=cap_from_viz, prep=lambda cc: ctx.__setitem__(0, cc))
    pl = find(lines, "CHAT place ")
    if len(pl) != 16:
        problems.append(f"T-AP: {len(pl)} place lines"); return c
    def note(line):
        i = line.find(" note=")
        return json.JSONDecoder().raw_decode(line, i + len(" note="))[0] if i >= 0 else None
    def at(i, **want):
        got = {k: (json_tail(pl[i], k) if k == "text" else note(pl[i]) if k == "note" else field(pl[i], k)) for k in want}
        need(problems, got == {k: str(v) if k not in ("text", "note") else v for k, v in want.items()}, f"T-AP place {i}: {pl[i][:300]}")
    def looks(i):          # the font and colour of the words just added (the input's own: an empty input has none to give)
        need(problems, pl[i].find(" font=Fonts.ui 12.5 fg=Pal.fg ") >= 0, f"T-AP place {i} look: {pl[i][:300]}")
    fs = find(lines, "CHAT focus ")
    st = find(lines, "CHAT status ")
    # 1: the panel opened, the focus stays on the page (code: the board's canvas)
    at(0, adds=0, open=0, text="")
    at(1, adds=1, refused=0, open=1, focus="code", note="", text=AP_A); looks(1)
    need(problems, fs[:1] == ["CHAT focus first=other"], f"T-AP 1 first responder {fs[:1]}")
    # 2: a blank between
    at(2, adds=2, text=AP_A + " " + AP_B); looks(2)
    # 9: what the fake viz got first
    ps = posts(c)
    need(problems, len(ps) == 2, f"T-AP posts {len(ps)}")
    if ps:
        t = json.loads(ps[0]["body"])["text"]
        body, _, block = t.partition("\n\nCodeView で選んでいる場所:\n")
        need(problems, body == AP_A + " " + AP_B and "- 部品: PasswordStrength（ヘルパークラス）" in block and "- 部品: onSubmit" not in block,
             f"T-AP 9 text {t!r}")
    # (9) the left list: the page's part, the focus kept in nav
    at(3, adds=3, focus="nav", sel=f"{len(AP_B)},0", text=AP_B); looks(3)
    need(problems, fs[1:2] == ["CHAT focus first=nav"], f"T-AP nav first responder {fs[1:2]}")
    # 3: after x typed, a blank and the code's place
    at(4, adds=4, text="x " + AP_CODE); looks(4)
    # 4: the z, then the words, each by one ⌘Z
    kt = [json_tail(x, "text") for x in find(lines, "CHAT key ap4-")]
    need(problems, kt == ["x " + AP_CODE + "z", "x " + AP_CODE, "x"], f"T-AP 4 undo {kt}")
    at(5, adds=4, text="x")
    # 8: ⇧Y in the input types Y
    at(6, adds=4, text="xY")
    # (8) one line
    at(7, adds=5, text="x " + AP_FILE + ":6"); looks(7)
    # (7) the end of the selection, the selection's text kept; after （ no blank
    one = AP_FILE + ":6"
    at(8, adds=6, sel=f"{len('ab（cd ' + one)},0", text="ab（cd " + one)
    at(9, adds=7, sel=f"{len('ab（' + one)},0", text="ab（" + one)
    # 5: the secret file: the drop's notice
    at(10, adds=7, refused=1, note=AP_SECRET_NOTE, text="ab（" + one)
    # 6: another project's tab: refused at the gate, 5's note gone with the page
    at(11, adds=7, refused=1, foreign=1, foreignNote=1, note="", text="ab（" + one)
    need(problems, len(st) == 3 and AP_SECRET_NOTE in st[0] and AP_FOREIGN in st[1], f"T-AP 5, 6 band {st[:2]}")
    need(problems, find(lines, "CHAT tab found=") == ["CHAT tab found=1"], f"T-AP 6 tab {find(lines, 'CHAT tab found=')}")
    # 7: one short of the cap the runner counted: refused with G's too-long words
    k = ctx[1]
    n = k - 1
    over = f"長すぎて送れない（{n + 1 + len(AP_CODE):,} 文字。上限 {k:,} 文字）"
    need(problems, find(lines, "CHAT nearCap ")[:1] == [f"CHAT nearCap chars={n}"], f"T-AP 7 nearCap {find(lines, 'CHAT nearCap ')}")
    at(12, adds=7, refused=2, note=over, text="あ" * n)
    need(problems, len(st) == 3 and over in st[2], f"T-AP 7 band {st[2:]}")
    # (2) added after the refusal: the note goes
    at(13, adds=8, refused=2, note="", text=AP_CODE); looks(13)
    # (4) <channel in the input: still refused by the cap
    at(14, adds=8, refused=3, note=over, text="<channel " + "あ" * (n - len("<channel ")))
    # (6) the band alone: refused, the input as it was
    at(15, adds=8, refused=4, note="チャットの欄が低く、入力欄が隠れているので足せません", text="band")
    return c


@case("T-AP-5")
def ap_drop_words(problems):
    # 12 12.3 (the review's 5): a change no checkout has (the open checkout's notice comes first) whose file is a
    # secret-looking one: the refusal says the drop's reason, not the checkout's "…場所を添えた"
    c = prepare("ap-5")
    tmp = c.dir / "tmp-wt"
    c.git("worktree", "add", "-q", "-b", "feat/gone-secret", str(tmp), "main")
    (tmp / "config").mkdir(exist_ok=True)
    (tmp / AP_SECRET).write_text("{}\n", encoding="utf-8")
    c.git("add", "-A", cwd=tmp); c.git("commit", "-q", "-m", "a secret on a branch no checkout has", cwd=tmp)
    c.git("worktree", "remove", "--force", str(tmp))
    keys = c.dir / "keys.json"
    keys.write_text(json.dumps({"format": "jui-codeview-keys", "version": 1, "preset": "fps"}) + "\n", encoding="utf-8")
    config(c, "VCHATTEXT", [{"do": "open"}, {"do": "changeFile", "branch": "feat/gone-secret", "rel": AP_SECRET, "line": 1}, {"do": "notices"},
                            {"do": "focusTo", "which": "editor"}, ap_key("ap5-change"), {"do": "place"}])
    lines, _ = run_app(c, "VCHATTEXT", ["--no-viz", "--no-actions", "--keys", str(keys)])
    need(problems, notices_of(lines) == [[OPEN_NOTE, AP_SECRET_NOTE]], f"T-AP-5 notices {notices_of(lines)}")
    pl = find(lines, "CHAT place ")
    i = pl[0].find(" note=") if pl else -1
    got = json.JSONDecoder().raw_decode(pl[0], i + len(" note="))[0] if i >= 0 else None
    need(problems, len(pl) == 1 and field(pl[0], "refused") == "1" and got == AP_SECRET_NOTE and json_tail(pl[0], "text") == "",
         f"T-AP-5 place {pl}")
    return c


# 12 12 (I9b): chat.addPlace by a mouse's button: the place under the pointer
AP_PTR = "ポインタの下に足せる場所がありません"
AP_OUTSIDE = "リポジトリの外のファイルなので、ファイルの行を添えない"
AP_LEFT = "ios/Sources/VerifyApp/PasswordStrength.swift"           # a short file (12 lines)
AP_ROW = "ios/Sources/VerifyApp/EmailNormalizer.swift"            # a file row of the left list's tree, not the page's
AP_KEY_SECRET = "deploy-credentials.json"                          # a secret-looking file A does not track, at its top
AP_ITEM = "onEmailChanged（docs/screens/json/register.spec.json:22）"  # the spec's method on line 22
AP_ROW5 = "onSubmit（docs/screens/json/register.spec.json:46）"        # onSubmit's branch 5 (the branches from line 42)


def ptr(name: str, **where) -> dict:
    """the step pointer: a mouse's button pressed and let go at a place (made and handed to the window)"""
    return {"do": "pointer", "name": name, **where}


def place_at(problems, pl: list, label: str, i: int, **want) -> None:
    """the i-th CHAT place line has these fields (text and note: JSON)"""
    if i >= len(pl):
        problems.append(f"{label} place {i}: no line"); return
    def note(line):
        j = line.find(" note=")
        return json.JSONDecoder().raw_decode(line, j + len(" note="))[0] if j >= 0 else None
    got = {k: (json_tail(pl[i], k) if k == "text" else note(pl[i]) if k == "note" else field(pl[i], k)) for k in want}
    need(problems, got == {k: str(v) if k not in ("text", "note") else v for k, v in want.items()}, f"{label} place {i}: {pl[i][:300]}")


@case("T-AP-6")
def ap_pointer(problems):
    """12 12 (I9b): fps's mouse3 adds the place under the pointer at the press, nothing selected, focused or opened; what
    is not a place there is refused with AP_PTR; the checks are ⇧Y's; the tab strip keeps the press (a tab closes)"""
    def cap_from_viz(name, so_far):
        # the cap counted here from the block the fake viz got (A selected on the board), not by the viewer
        ps = posts(ctx[0])
        t = json.loads(ps[-1]["body"])["text"] if ps else ""
        ctx[1] = 20_000 - len(t.partition("\n\n")[2]) - 2
        Path(fill).write_text(str(ctx[1] - 1) + "\n", encoding="utf-8")
    ctx: list = [None, 0]
    fill = str(BUILD / "ap-6" / "near-cap.txt")
    place, status, focus = {"do": "place"}, {"do": "status"}, {"do": "focus"}
    on_editor = {"do": "focusTo", "which": "editor"}
    clear = {"do": "text", "s": ""}
    steps = [
        # 1: A selected, the button over B: B is added, A stays selected, the focus stays on the page (the panel opens)
        {"do": "text", "s": "x"}, {"do": "board"}, {"do": "part", "name": "onSubmit"},
        ptr("b1", part="PasswordStrength"), place, focus,
        # 12: one ⌘Z in the input takes the words added only
        {"do": "focusTo", "which": "input"}, key("b12-cmd+z", "z", 6, ["cmd"]), place,
        # (the answer 1) the focus in the input: the button still adds the place under it, the focus stays there
        ptr("b1-input", part="PasswordStrength"), place, focus, {"do": "focusTo", "which": "page"},
        # 2: the board's blank; 8: the chat panel (its input)
        ptr("b2", blank=True), place, status,
        ptr("b8", chat=True), place,
        # (the answer 3) a row of a part's page: as ⇧Y with that row selected, the selection kept
        {"do": "partPage", "name": "onSubmit", "row": "3"}, clear, ptr("b-row", vrow="5"), place,
        {"do": "partPage", "name": "onSubmit", "row": "5"}, clear, ap_key("b-row-key"), place,
        # a spec page's item (its method onEmailChanged) with onSubmit selected
        {"do": "specItem", "title": "onSubmit"}, clear, ptr("b-item", item="onEmailChanged"), place,
        # 3, 4: the code page with 6〜8 selected: a line outside, a line inside, the line numbers' column (that line)
        clear, {"do": "file", "rel": AP_FILE, "from": 6, "to": 8}, on_editor,
        ptr("b3", line=12), place, ptr("b4", line=7), place, ptr("b4-gutter", line=3, gutter=True), place,
        # (7.7 7) below the last line of a short file
        {"do": "file", "rel": AP_LEFT, "from": 1, "to": 1}, on_editor, ptr("b-below", below=True), place,
        # 5: the left list's file row, then a folder's; 6: a secret-looking file's row (⇧Y's check), an untracked folder
        clear, {"do": "mode", "m": "tree"}, ptr("b5", row=AP_ROW), place, ptr("b5-dir", row="ios"), place,
        ptr("b6", row=AP_KEY_SECRET), place, status, ptr("b6-dir", row="config/"), place,
        # 7: over the tab strip: the tab closes, nothing added or refused
        {"do": "tabs"}, ptr("b7", tab=AP_FILE), {"do": "tabs"}, place,
        # 9: another project's tab in front: refused at the gate, on the page and with the focus in the input
        {"do": "project", "id": "cvtest000002"}, {"do": "tabSelect", "rel": AP_LEFT, "project": PROJECT},
        ptr("b9", line=3), place, {"do": "focusTo", "which": "input"}, ptr("b9-input", line=3), place,
        {"do": "project", "id": PROJECT},
        # (7.7 4) the cap counted with the block a send attaches (A selected), the words from B under the pointer
        {"do": "board"}, {"do": "part", "name": "onSubmit"}, {"do": "text", "s": "c"}, {"do": "target", "id": SID},
        {"do": "send"}, {"do": "wait", "state": ARRIVED}, {"do": "pause", "name": "cap"},
        {"do": "nearCap", "file": fill}, ptr("b-cap", part="PasswordStrength"), place, status]
    lines, c, _ = ap_run("ap-6", steps, env={"SHOT_PROTOCOL": "1"}, on_pause=cap_from_viz, prep=lambda cc: ctx.__setitem__(0, cc),
                         files={AP_KEY_SECRET: "{}\n"})
    pl = find(lines, "CHAT place ")
    pt = find(lines, "CHAT pointer ")
    fs = find(lines, "CHAT focus ")
    st = find(lines, "CHAT status ")
    need(problems, all(field(x, "found") == "1" for x in pt) and len(pt) == 18, f"T-AP-6 pointer {pt}")
    if len(pl) != 20:
        problems.append(f"T-AP-6: {len(pl)} place lines {pl}"); return c
    at = lambda i, **w: place_at(problems, pl, "T-AP-6", i, **w)
    sel = lambda i: pt[i].partition(" sel=")[2] if i < len(pt) else None
    # the key input took each press (one TAP), but over the tab strip (the window passed it on to the strip)
    need(problems, [field(x, "outs") for x in pt] == ["1"] * 14 + ["0"] + ["1"] * 3, f"T-AP-6 outs {[field(x, 'outs') for x in pt]}")
    # 1
    at(0, adds=1, refused=0, open=1, focus="code", note="", text="x " + AP_B)
    need(problems, sel(0).startswith("part:onSubmit ") and fs[:1] == ["CHAT focus first=other"], f"T-AP-6 1 {pt[:1]} {fs[:1]}")
    # 12
    need(problems, find(lines, "CHAT key b12-") == ['CHAT key b12-cmd+z sent=0 text="x"'], f"T-AP-6 12 {find(lines, 'CHAT key b12-')}")
    at(1, adds=1, text="x")
    # the focus in the input
    at(2, adds=2, refused=0, text="x " + AP_B)
    need(problems, sel(1).startswith("part:onSubmit ") and fs[1:2] == ["CHAT focus first=input"], f"T-AP-6 input {pt[1:2]} {fs[1:2]}")
    # 2, 8
    at(3, adds=2, refused=1, note=AP_PTR, text="x " + AP_B)
    need(problems, len(st) == 3 and AP_PTR in st[0], f"T-AP-6 2 band {st[:1]}")
    at(4, adds=2, refused=2, note=AP_PTR, text="x " + AP_B)
    # the part's page: the pointer's words are ⇧Y's for that row; the selection stays
    at(5, adds=3, refused=2, note="", text=AP_ROW5); at(6, adds=4, refused=2, note="", text=AP_ROW5)
    need(problems, sel(4).startswith("row:onSubmit/3 "), f"T-AP-6 row sel {sel(4)}")
    # the spec page's item
    at(7, adds=5, refused=2, note="", text=AP_ITEM)
    need(problems, sel(5).startswith("item:onSubmit "), f"T-AP-6 item sel {sel(5)}")
    # 3, 4, the line numbers' column
    at(8, adds=6, text=AP_FILE + ":12")
    at(9, adds=7, text=AP_FILE + ":12 " + AP_CODE)
    at(10, adds=8, text=AP_FILE + ":12 " + AP_CODE + " " + AP_FILE + ":3")
    need(problems, all((sel(i) or "").startswith("lines:6-8 ") for i in (6, 7, 8)), f"T-AP-6 3, 4 sel {pt[6:9]}")
    # below the last line
    at(11, adds=8, refused=3, note=AP_PTR)
    # 5, 6
    # (the list's row selected stays the page's)
    at(12, adds=9, refused=3, note="", text=AP_ROW)
    need(problems, sel(10) == f'lines:1-1 nav="{AP_LEFT}"', f"T-AP-6 5 sel {sel(10)}")
    at(13, adds=9, refused=4, note=AP_PTR, text=AP_ROW)
    at(14, adds=9, refused=5, note=AP_SECRET_NOTE, text=AP_ROW)
    need(problems, len(st) == 3 and AP_SECRET_NOTE in st[1], f"T-AP-6 6 band {st[1:2]}")
    at(15, adds=9, refused=6, note=AP_PTR, text=AP_ROW)
    # 7: the tab closed, nothing counted
    tabs = [field(x, "n") for x in find(lines, "CHAT tabs ")]
    need(problems, len(tabs) == 2 and tabs[0] is not None and tabs[1] == str(int(tabs[0]) - 1), f"T-AP-6 7 tabs {tabs}")
    at(16, adds=9, refused=6, foreign=0, text=AP_ROW)
    # 9
    at(17, adds=9, refused=6, foreign=1, foreignNote=1, text=AP_ROW)
    at(18, adds=9, refused=6, foreign=2, foreignNote=1, text=AP_ROW)
    # (7.7 4) one short of the cap counted from A's block: B's words go over it
    k = ctx[1]
    n = k - 1
    over = f"長すぎて送れない（{n + 1 + len(AP_B):,} 文字。上限 {k:,} 文字）"
    at(19, adds=9, refused=7, note=over, text="あ" * n)
    need(problems, len(st) == 3 and over in st[2], f"T-AP-6 cap band {st[2:]}")
    return c


@case("T-AP-7", "T-AP-8")
def ap_pointer_keys(problems):
    """12 12 (I9b): classic (no key for chat.addPlace): the button over a part adds nothing and refuses nothing; keys.json
    with chat.addPlace on mouse6 only: the button 6 adds the place under it, ⇧Y and the button 3 do nothing"""
    board = [{"do": "board"}, {"do": "part", "name": "onSubmit"}]
    lines, c, _ = ap_run("ap-7", board + [ptr("c10", part="PasswordStrength"), {"do": "place"}], keys_json={"preset": "classic"})
    pl = find(lines, "CHAT place ")
    place_at(problems, pl, "T-AP-7", 0, adds=0, refused=0, foreign=0, open=0, text="")
    need(problems, len(pl) == 1 and [x.partition(" nav=")[0] for x in find(lines, "CHAT pointer ")] == ["CHAT pointer c10 found=1 outs=0 sel=part:onSubmit"],
         f"T-AP-7 {find(lines, 'CHAT pointer ')}")
    lines, c, _ = ap_run("ap-8", board + [ptr("m6", part="PasswordStrength", button=6), {"do": "place"},
                                          ap_key("m6-y"), {"do": "place"}, ptr("m3", part="PasswordStrength"), {"do": "place"}],
                         keys_json={"preset": "fps", "bindings": {"chat.addPlace": ["mouse6"]}})
    pl = find(lines, "CHAT place ")
    place_at(problems, pl, "T-AP-8", 0, adds=1, refused=0, text=AP_B)
    place_at(problems, pl, "T-AP-8", 1, adds=1, refused=0, text=AP_B)
    place_at(problems, pl, "T-AP-8", 2, adds=1, refused=0, text=AP_B)
    need(problems, len(pl) == 3, f"T-AP-8 {len(pl)} place lines")
    return c


@case("T-AP-9")
def ap_pointer_root(problems):
    """12 12 (I9b; 7.7 5): a file's row of the left list is checked under the project's top; with a page whose block is
    under another root (a change's checkout in another worktree) it is refused with outside's notice"""
    c = prepare("ap-9")
    keys = c.dir / "keys.json"
    keys.write_text(json.dumps({"format": "jui-codeview-keys", "version": 1, "preset": "fps"}) + "\n", encoding="utf-8")
    config(c, "VCHATTEXT", [{"do": "open"}, {"do": "file", "rel": "README.md", "from": 1, "to": 1}, {"do": "mode", "m": "tree"},
                            ptr("o-top", row="README.md"), {"do": "place"},
                            {"do": "changeFile", "branch": "feat/register-409", "rel": "web/src/RegisterViewModel.ts", "line": 5},
                            {"do": "text", "s": ""}, ptr("o-wt", row="README.md"), {"do": "place"}])
    lines, _ = run_app(c, "VCHATTEXT", ["--no-viz", "--no-actions", "--keys", str(keys)])
    pl = find(lines, "CHAT place ")
    need(problems, len(pl) == 2 and all(field(x, "found") == "1" for x in find(lines, "CHAT pointer ")), f"T-AP-9 {pl} {find(lines, 'CHAT pointer ')}")
    place_at(problems, pl, "T-AP-9", 0, adds=1, refused=0, text="README.md")
    place_at(problems, pl, "T-AP-9", 1, adds=1, refused=1, note=AP_OUTSIDE, text="")
    return c


AP_SPEC = "docs/screens/json/register.spec.json"
# I9c: two branch rows of A's spec changed in its working tree (onSubmit's 2nd on line 43, onPasswordChanged's 3rd on
# line 61): the uncommitted change's review page has cards for them
AP_EDITS = [(AP_SPEC, '"weak"}, "then": {"api.createUser": "not-called", "data.strengthTone": "danger"}',
             '"weak"}, "then": {"api.createUser": "not-called", "data.strengthTone": "caution"}'),
            (AP_SPEC, '"data.strengthTone": "ok"}', '"data.strengthTone": "good"}')]


@case("T-AP-10")
def ap_pointer_more(problems):
    """12 12 (I9c): fps. A text being composed in the input: the button does nothing (no beep, not added; the text and
    its composing stay). A review's page: a card selected, the button over another card: refused with AP_PTR. The left
    list's rows: a change's row and git's row add their rel; a screen's row is refused"""
    place, clear = {"do": "place"}, {"do": "text", "s": ""}
    steps = [
        # (2) composing: x, then あ being composed; the button over a part
        {"do": "board"}, {"do": "part", "name": "onSubmit"}, {"do": "open"}, {"do": "focusTo", "which": "input"}, {"do": "text", "s": "x"},
        {"do": "mark", "s": "あ"}, ptr("m1", part="PasswordStrength"), place, {"do": "marked"},
        {"do": "unmark"}, clear, {"do": "focusTo", "which": "page"},
        # (1) the review's page: the first card selected, the button over the second
        {"do": "review"}, {"do": "reviewCard", "n": 0}, ptr("r1", card=1), place,
        # (3) a page of A's own, then the changes' rows (an AI edit in memory; git's row of the changed spec)
        {"do": "file", "rel": AP_LEFT, "from": 1, "to": 1}, {"do": "aiEditMem", "rel": AP_ROW}, {"do": "mode", "m": "changes"},
        ptr("c1", row=AP_ROW, rowKind="change"), place, clear, ptr("g1", row=AP_SPEC, rowKind="gitFile"), place,
        # a screen's row
        {"do": "mode", "m": "screens"}, ptr("s1", rowKind="screen"), place]
    lines, c, _ = ap_run("ap-10", steps, edits=AP_EDITS)
    pl = find(lines, "CHAT place ")
    pt = find(lines, "CHAT pointer ")
    need(problems, [field(x, "found") for x in pt] == ["1"] * 5, f"T-AP-10 pointer {pt}")
    need(problems, [field(x, "outs") for x in pt] == ["0", "1", "1", "1", "1"], f"T-AP-10 outs {[field(x, 'outs') for x in pt]}")
    if len(pl) != 5:
        problems.append(f"T-AP-10: {len(pl)} place lines {pl}"); return c
    at = lambda i, **w: place_at(problems, pl, "T-AP-10", i, **w)
    # composing: nothing added or refused (no beep), the text and its composing as they were
    at(0, adds=0, refused=0, open=1, focus="chat", note="", text="xあ")
    need(problems, find(lines, "CHAT marked=1 range=") == ['CHAT marked=1 range=1,1 text="xあ"'], f"T-AP-10 marked {find(lines, 'CHAT marked=1 range=')}")
    # the review's page: two cards (the two rows changed), the first selected; the button over the second refused
    cards = find(lines, "CHAT review cards ")
    need(problems, len(cards) == 1 and field(cards[0], "n") == "2" and field(cards[0], "sel") == "0"
         and sorted(json_tail(cards[0], "at").split()) == [AP_SPEC + ":43", AP_SPEC + ":61"], f"T-AP-10 cards {cards}")
    at(1, adds=0, refused=1, note=AP_PTR, text="")
    # the changes' row and git's row
    at(2, adds=1, refused=1, note="", text=AP_ROW)
    at(3, adds=2, refused=1, note="", text=AP_SPEC)
    # the screen's row
    at(4, adds=2, refused=2, note=AP_PTR, text=AP_SPEC)
    return c


@case("C26")
def c26(problems):
    # 12 1.3 (the review of 5b): a press counts only when the button is not gray when pressed and when let go; going
    # gray drops it; VoiceOver reads a button, its title and gray, and its press is checked the same way
    def gate(name, so_far):
        (BUILD / "c26" / "gate").write_text("", encoding="utf-8")
    steps = [{"do": "open"}, {"do": "buttons"}, {"do": "ax", "which": "canned1"}, {"do": "axPress", "which": "canned1"},
             {"do": "press", "which": "canned1", "phase": "down"}, {"do": "target", "id": SID}, {"do": "buttons"},
             {"do": "press", "which": "canned1", "phase": "up"}, {"do": "ax", "which": "canned1"},
             {"do": "press", "which": "canned2", "phase": "down"},
             {"do": "press", "which": "canned1", "phase": "down"}, {"do": "press", "which": "canned1", "phase": "up"},
             {"do": "buttons"}, {"do": "axPress", "which": "canned3"}, {"do": "pause", "name": "gate"},
             {"do": "wait", "state": ["sent"] + ARRIVED}, {"do": "buttons"}, {"do": "press", "which": "canned2", "phase": "up"},
             {"do": "buttons"}]
    c, lines, _ = chat_run("c26", sessions=[session(SID), session(SID2)], extra=["--answer-gate", "{DIR}/gate"], steps=steps,
                           on_pause=gate, env={"SHOT_PROTOCOL": "1"})
    first = json.dumps("いまの作業の進み具合を教えて", ensure_ascii=False)
    ordered(problems, lines, ["CHAT buttons send=1 canned=0/3",
                              f"CHAT ax which=canned1 element=1 role=AXButton enabled=0 label={first}",
                              "CHAT axpress which=canned1 done=0",
                              "CHAT buttons send=1 canned=3/3",
                              f"CHAT ax which=canned1 element=1 role=AXButton enabled=1 label={first}",
                              "CHAT send id={ID} …",
                              "CHAT buttons send=0 canned=0/3",
                              "CHAT axpress which=canned3 done=0",
                              "CHAT entry id={ID} state=sent …",
                              "CHAT buttons send=1 canned=3/3"])
    need(problems, len(find(lines, "CHAT send id=")) == 1 and len(posts(c)) == 1, f"C26 sends {len(find(lines, 'CHAT send id='))} posts {len(posts(c))}")
    return c


@case("C12")
def c12(problems):
    steps = [{"do": "open"}, {"do": "target", "id": SID}, {"do": "newSession"}, {"do": "popupNow"}, {"do": "copy"}, {"do": "targets"},
             {"do": "targetNow"}]
    cc = prepare("c12")
    snap = snapshot(cc, [session()])
    config(cc, "VCHAT", steps, timing=TIMING)
    fake = start_fake(cc, "ok", snap, ["--new-session-on-call", s3_file(cc)])
    try:
        lines, _ = run_app(cc, "VCHAT", [])
    finally:
        RA.stop(fake)
    calls = posts(cc, "/api/call-command")
    need(problems, len(calls) == 1, f"C12 calls {len(calls)}")
    if calls:
        b = json.loads(calls[0]["body"])
        need(problems, set(b) == {"name", "projectId", "role"} and re.fullmatch(r"codeview-\d{4}-\d{4}", b["name"] or "") is not None
             and b["projectId"] == PROJECT and b["role"] == "", f"C12 body {b}")
    ordered(problems, lines, ["CHAT newsession state=shown code=ok", "CHAT pasteboard command 'cd '…"])
    tg = find(lines, "CHAT targets ")
    rows = json_tail(tg[-1]) if tg else []
    s3 = [r for r in rows if r["id"] == SID3]
    s1 = [r for r in rows if r["id"] == SID]
    need(problems, bool(s3) and "after-copy" in s3[0]["mark"], f"C12 marks {rows}")
    need(problems, bool(s1) and "after-copy" not in s1[0]["mark"], f"C12 the session seen at the copy is marked: {rows}")
    ordered(problems, lines, [f"CHAT target popup={SID}", f"CHAT target now={SID}"])
    return cc


@case("C13")
def c13(problems):
    cc = prepare("c13")
    snap = snapshot(cc, [session()])
    config(cc, "VCHAT", [{"do": "open"}, {"do": "home"}, {"do": "newSession"}, {"do": "layout"}, {"do": "copy"}], timing=TIMING)
    root_file = cc.dir / "call-root.txt"
    home_seen = []

    def on_pause(name, so_far):
        # 8.6 C13: the home the viewer itself says (not the runner's expanduser: HOME is the case's own here)
        if name == "home":
            for x in reversed(so_far):
                m = re.fullmatch(r"CHAT home '(.*)'", x)
                if m:
                    home_seen.append(m.group(1))
                    root_file.write_text(m.group(1), encoding="utf-8")
                    break
    fake = start_fake(cc, "ok", snap, ["--call-root-file", str(root_file)])
    try:
        lines, _ = run_app(cc, "VCHAT", [], on_pause=on_pause, extra_env={"SHOT_PROTOCOL": "1"})
    finally:
        RA.stop(fake)
    need(problems, bool(home_seen), "C13: no CHAT home line")
    ordered(problems, lines, ["CHAT newsession state=refused code=home", "CHAT newsession text=" + json.dumps(NS_HOME, ensure_ascii=False)])
    calls = posts(cc, "/api/call-command")
    need(problems, len(calls) == 1, f"C13 calls {len(calls)}")
    ls = find(lines, "CHAT layout ")
    need(problems, len(ls) == 1 and field(ls[0], "copy") == "-" and field(ls[0], "cmd") == "-", f"C13 layout {ls}")
    need(problems, not find(lines, "CHAT pasteboard "), "C13: a copy")
    return cc


@case("C14")
def c14(problems):
    # a project viz does not know: the snapshot loses it before the item is picked (the fake reads the file each time)
    cc = prepare("c14a")
    snap = snapshot(cc, [session()])
    config(cc, "VCHAT", [{"do": "open"}, {"do": "pause", "name": "drop"}, {"do": "newSession"}], timing=TIMING)

    def drop(name, so_far):
        j = json.loads(snap.read_text(encoding="utf-8"))
        j["slices"]["projects"] = []
        snap.write_text(json.dumps(j, ensure_ascii=False), encoding="utf-8")
    fake = start_fake(cc, "ok", snap)
    try:
        l1, _ = run_app(cc, "VCHAT", [], on_pause=drop, extra_env={"SHOT_PROTOCOL": "1"})
    finally:
        RA.stop(fake)
    ordered(problems, l1, ["CHAT newsession state=failed code=no-project",
                           'CHAT newsession text="viz がこのプロジェクトを知らない（404）。viz のページで確かめる"'])
    c2_, l2, _ = chat_run("c14b", extra=["--call-fail", "503"], steps=[{"do": "open"}, {"do": "newSession"}])
    ordered(problems, l2, ["CHAT newsession state=failed code=503", 'CHAT newsession text="viz がコマンドを作れなかった（503: no world）"'])
    # viz's other answers (3.3, 2), one at a time; their control characters do not reach the band
    for tag, fail, code, text in [("why", "why", "why", "viz がコマンドを作れなかった（the name is not taken）"),
                                  ("old404", "old-404", "old-viz", "この viz はコマンドを作れない。viz を更新する"),
                                  ("old405", "old-405", "old-viz", "この viz はコマンドを作れない。viz を更新する"),
                                  ("broken", "broken", "200", "viz がコマンドを作れなかった（200: {broken answer）")]:
        _, lx, _ = chat_run("c14" + tag, extra=["--call-fail", fail], steps=[{"do": "open"}, {"do": "newSession"}, {"do": "nsShow"}])
        ordered(problems, lx, [f"CHAT newsession state=failed code={code}", "CHAT newsession text=" + json.dumps(text, ensure_ascii=False),
                               "CHAT ns state=failed band=1 head=" + json.dumps(text, ensure_ascii=False) + " …"])
    # server.json gone before the item is picked: 4.3's words, but picked again (not sent)
    def gone(name, so_far):
        (BUILD / "c14missing" / "vizhome" / "server.json").unlink()
    _, lm, _ = chat_run("c14missing", steps=[{"do": "open"}, {"do": "pause", "name": "gone"}, {"do": "newSession"}],
                        on_pause=gone, env={"SHOT_PROTOCOL": "1"})
    ordered(problems, lm, ["CHAT newsession state=failed code=viz-missing",
                           'CHAT newsession text="viz が動いていない（server.json を読めない）。viz を起動してから、もう一度選ぶ"'])
    return c2_


@case("C27")
def c27(problems):
    # 3.3, 2 (the review of 6): a command with a character out of printable ASCII (a line break here) is not shown,
    # nor copied; one that is shown is shown and copied as it came (C12)
    steps = [{"do": "open"}, {"do": "newSession"}, {"do": "layout"}, {"do": "copy"}, {"do": "nsShow"}]
    c, lines, _ = chat_run("c27", extra=["--call-fail", "newline"], steps=steps)
    bad = "viz から届いたコマンドに使えない文字が入っているので、出さない"
    ordered(problems, lines, ["CHAT newsession state=failed code=bad-command", "CHAT newsession text=" + json.dumps(bad, ensure_ascii=False),
                              "CHAT ns state=failed band=1 head=" + json.dumps(bad, ensure_ascii=False) + ' boxTip="" tip=""'])
    ls = find(lines, "CHAT layout ")
    need(problems, len(ls) == 1 and field(ls[0], "copy") == "-" and field(ls[0], "cmd") == "-", f"C27 layout {ls}")
    need(problems, not find(lines, "CHAT pasteboard "), "C27: a copy")
    need(problems, len(posts(c, "/api/call-command")) == 1, f"C27 calls {len(posts(c, '/api/call-command'))}")
    # 6c: the project's folder has é and U+202E (the command's root is the project's, so it is not other-root), and a
    # command of spaces only (nothing to copy): bad-command both, no box, no copy
    def odd(cc):
        move_repo(cc, cc.dir / "cv-\u00e9\u202e-repo")
    for name, extra, prep in (("c27ascii", [], odd), ("c27empty", ["--call-fail", "empty"], None)):
        cc, ll, _ = chat_run(name, extra=extra, steps=steps, prep=prep)
        ordered(problems, ll, ["CHAT newsession state=failed code=bad-command", "CHAT newsession text=" + json.dumps(bad, ensure_ascii=False)])
        lz = find(ll, "CHAT layout ")
        need(problems, len(lz) == 1 and field(lz[0], "copy") == "-" and field(lz[0], "cmd") == "-", f"C27 {name} layout {lz}")
        need(problems, not find(ll, "CHAT pasteboard "), f"C27 {name}: a copy")
    return c


@case("C28")
def c28(problems):
    # 3.3 (the review of 6): the band belongs to its ask. An answer after 閉じる, after another project is picked, or
    # an answer shown before the panel is closed and opened again: no band
    def gate(name):
        def on(n, so_far):
            (BUILD / name / "gate").write_text("", encoding="utf-8")
        return on
    asked = [{"do": "open"}, {"do": "newSession", "wait": "0"}, {"do": "nsShow"}]
    tail = [{"do": "pause", "name": "gate"}, {"do": "nsWait", "n": 1}, {"do": "nsShow"}, {"do": "layout"}]
    c, l1, _ = chat_run("c28close", extra=["--answer-gate", "{DIR}/gate"], steps=asked + [{"do": "nsClose"}, {"do": "nsShow"}] + tail,
                        on_pause=gate("c28close"), env={"SHOT_PROTOCOL": "1"})
    ordered(problems, l1, ['CHAT ns state=asking band=1 …', 'CHAT ns state=- band=0 …', "CHAT newsession dropped code=ok", 'CHAT ns state=- band=0 …'])
    need(problems, not find(l1, "CHAT newsession state="), f"C28 close: {find(l1, 'CHAT newsession state=')}")
    ls = find(l1, "CHAT layout ")
    need(problems, len(ls) == 1 and field(ls[0], "band") == "-", f"C28 close layout {ls}")
    # another project picked while it is asked for
    def two(cc):
        b = cc.dir / "b-repo"
        b.mkdir()
        cc.git("init", "-q", "-b", "main", cwd=b)
        (b / "README.md").write_text("# b\n", encoding="utf-8")
        cc.git("add", "-A", cwd=b); cc.git("commit", "-q", "-m", "b", cwd=b)
    def projects_of(cc):
        return [{"id": PROJECT, "name": "cv-actions/", "displayRoot": str(cc.repo), "jsonui": True, "order": 0},
                {"id": "cvtest000002", "name": "b-repo/", "displayRoot": str(cc.dir / "b-repo"), "jsonui": False, "order": 1}]
    cc = prepare("c28project")
    two(cc)
    snap = snapshot(cc, [session(SID)], projects_of(cc))
    config(cc, "VCHAT", asked + [{"do": "project", "id": "cvtest000002"}, {"do": "nsShow"}] + tail, timing=TIMING)
    fake = start_fake(cc, "ok", snap, ["--answer-gate", str(cc.dir / "gate")])
    try:
        l2, _ = run_app(cc, "VCHAT", [], on_pause=gate("c28project"), extra_env={"SHOT_PROTOCOL": "1"})
    finally:
        RA.stop(fake)
    ordered(problems, l2, ['CHAT ns state=asking band=1 …', 'CHAT ns state=- band=0 …', "CHAT newsession dropped code=ok", 'CHAT ns state=- band=0 …'])
    need(problems, not find(l2, "CHAT newsession state="), f"C28 project: {find(l2, 'CHAT newsession state=')}")
    # shown, then the panel closed and opened: no band. The heading names the project asked for, cleaned; the box's
    # tooltip is the whole command
    cc = prepare("c28reopen")
    snap = snapshot(cc, [session(SID)], [{"id": PROJECT, "name": "cv-\u202eactions\u0007/", "displayRoot": str(cc.repo), "jsonui": True, "order": 0}])
    config(cc, "VCHAT", [{"do": "open"}, {"do": "newSession"}, {"do": "nsShow"}, {"do": "close"}, {"do": "open"}, {"do": "nsShow"},
                         {"do": "layout"}], timing=TIMING)
    fake = start_fake(cc, "ok", snap)
    try:
        l3, _ = run_app(cc, "VCHAT", [])
    finally:
        RA.stop(fake)
    head = json.dumps("新しいセッションを始めるコマンド（cv-actions/）", ensure_ascii=False)
    ordered(problems, l3, ["CHAT newsession state=shown code=ok", f"CHAT ns state=shown band=1 head={head} boxTip=\"cd '…", 'CHAT ns state=- band=0 …'])
    ls = find(l3, "CHAT layout ")
    need(problems, len(ls) == 1 and field(ls[0], "band") == "-", f"C28 reopen layout {ls}")
    c28_again(problems)
    return c


def c28_again(problems):
    # 6c: asked again while asking: the first answer is dropped, the second shown (viz numbers its commands: " #1",
    # " #2"; the second ask is made once the first has come in, so that the numbers are the asks'). The first answer
    # comes back first (its own gate), while the band still says asking: only the ask's number can drop it
    cc = prepare("c28again")
    snap = snapshot(cc, [session(SID)])
    config(cc, "VCHAT", [{"do": "open"}, {"do": "newSession", "wait": "0"}, {"do": "pause", "name": "first"},
                         {"do": "newSession", "wait": "0"}, {"do": "nsShow"}, {"do": "pause", "name": "gate1"}, {"do": "nsWait", "n": 1},
                         {"do": "nsShow"}, {"do": "pause", "name": "gate2"}, {"do": "nsWait", "n": 2}, {"do": "nsShow"}], timing=TIMING)
    fake = start_fake(cc, "ok", snap, ["--answer-gate", str(cc.dir / "gate"), "--call-fail", "numbered"])
    rd = RA.Lines(fake)
    def on(name, so_far):
        if name == "first":                              # the fake has the first call (it waits at the gate)
            deadline = time.time() + 20
            while True:
                x = rd.next(deadline)
                if x is None or (x == "" and rd.eof):
                    problems.append("C28 again: FAKE call n=1 が来ない"); break
                if x.strip() == "FAKE call n=1":
                    break
        if name in ("gate1", "gate2"):
            (cc.dir / ("gate." + name[-1])).write_text("", encoding="utf-8")
    try:
        la, _ = run_app(cc, "VCHAT", [], on_pause=on, extra_env={"SHOT_PROTOCOL": "1"})
    finally:
        RA.stop(fake)
    ordered(problems, la, ['CHAT ns state=asking band=1 …', "CHAT newsession dropped code=ok", 'CHAT ns state=asking band=1 …',
                           "CHAT newsession state=shown code=ok"])
    need(problems, len(find(la, "CHAT newsession dropped ")) == 1 and find(la, "CHAT newsession state=") == ["CHAT newsession state=shown code=ok"],
         f"C28 again: {find(la, 'CHAT newsession ')}")
    tips = [json_tail(x, "tip") for x in find(la, "CHAT ns state=shown ")]
    need(problems, len(tips) == 1 and tips[0].endswith(" #2"), f"C28 again tip {tips}")
    need(problems, len(posts(cc, "/api/call-command")) == 2, f"C28 again calls {len(posts(cc, '/api/call-command'))}")
    # asked again after a command is shown, the focus in its box, and the second ask fails: the hidden box keeps no
    # command (nor a selection), the focus goes to the input (both forms, h=300)
    cb, lb, _ = chat_run("c28box", extra=["--call-fail", "ok,503"],
                         steps=[{"do": "open"}, {"do": "newSession"}, {"do": "focusTo", "which": "command"}, {"do": "focus"},
                                {"do": "newSession"}, {"do": "nsBox"}, {"do": "focus"}])
    ordered(problems, lb, ["CHAT newsession state=shown code=ok", "CHAT focus first=command", "CHAT newsession state=failed code=503",
                           'CHAT ns box="" sel=0,0', "CHAT focus first=input"])


@case("C29")
def c29(problems):
    # 6c, 1.3: the focus. The band alone without its command (asking, failed): in the window, not in the hidden input.
    # In the editor: it stays there when the band alone comes and ends, and when the band closes
    def gate(n, so_far):
        (BUILD / "c29wait" / "gate").write_text("", encoding="utf-8")
    c, l1, _ = chat_run("c29wait", extra=["--answer-gate", "{DIR}/gate", "--call-fail", "503"], on_pause=gate, env={"SHOT_PROTOCOL": "1"},
                        steps=[{"do": "open"}, {"do": "focusTo", "which": "input"}, {"do": "focus"}, {"do": "drag", "by": 1000},
                               {"do": "newSession", "wait": "0"}, {"do": "layout"}, {"do": "focus"},
                               {"do": "overlay"}, key("c29-escape"), {"do": "focus"}, {"do": "pause", "name": "gate"},
                               {"do": "nsWait", "n": 1}, {"do": "nsShow"}, {"do": "focus"}])
    # (keys-b) an overlay opened and closed in the band alone (asking): the focus back in the window, not in the hidden input
    ordered(problems, l1, ["CHAT focus first=input", "CHAT focus first=window", "CHAT focus first=window", 'CHAT ns state=failed band=1 …',
                           "CHAT focus first=window"])
    need(problems, len(find(l1, "CHAT focus ")) == 4, f"C29 asking focus {find(l1, 'CHAT focus ')}")
    ls = find(l1, "CHAT layout ")
    need(problems, len(ls) == 1 and field(ls[0], "bandOnly") == "1", f"C29 asking: the band alone {ls}")
    c2_, l2, _ = chat_run("c29editor", steps=[{"do": "open"}, {"do": "drag", "by": 1000}, {"do": "focusTo", "which": "editor"},
                                              {"do": "newSession"}, {"do": "layout"}, {"do": "focus"}, {"do": "drag", "by": -100},
                                              {"do": "layout"}, {"do": "focus"}, {"do": "nsClose"}, {"do": "focus"}])
    need(problems, find(l2, "CHAT focus ") == ["CHAT focus first=editor"] * 3, f"C29 editor {find(l2, 'CHAT focus ')}")
    ls = find(l2, "CHAT layout ")
    need(problems, [field(x, "bandOnly") for x in ls] == ["1", "0"], f"C29 editor forms {ls}")
    # 6e: in the box of the band alone: when the band alone ends (the panel taller), the focus stays in the box, seen
    # (keys-b) and an overlay opened and closed there: back in the box
    _, l3, _ = chat_run("c29stay", steps=[{"do": "open"}, {"do": "drag", "by": 1000}, {"do": "newSession"}, {"do": "layout"},
                                          {"do": "focusTo", "which": "command"}, {"do": "focus"},
                                          {"do": "overlay"}, key("c29-escape"), {"do": "focus"}, {"do": "drag", "by": -100},
                                          {"do": "layout"}, {"do": "focus"}])
    need(problems, find(l3, "CHAT focus ") == ["CHAT focus first=command"] * 3, f"C29 stay {find(l3, 'CHAT focus ')}")
    ls = find(l3, "CHAT layout ")
    need(problems, [field(x, "bandOnly") for x in ls] == ["1", "0"], f"C29 stay forms {ls}")
    # 6e: asked again from the box of the band alone: while asking and after the ask failed, the focus is in the window
    # (not in the hidden input) and the hidden box keeps no command. The first answer comes at once (its gate is there)
    def first(cc):
        (cc.dir / "gate.1").write_text("", encoding="utf-8")
    def second(n, so_far):
        (BUILD / "c29again" / "gate.2").write_text("", encoding="utf-8")
    _, l4, _ = chat_run("c29again", extra=["--answer-gate", "{DIR}/gate", "--call-fail", "ok,503"], prep=first, on_pause=second,
                        env={"SHOT_PROTOCOL": "1"},
                        steps=[{"do": "open"}, {"do": "drag", "by": 1000}, {"do": "newSession"}, {"do": "focusTo", "which": "command"},
                               {"do": "focus"}, {"do": "newSession", "wait": "0"}, {"do": "layout"}, {"do": "focus"}, {"do": "nsBox"},
                               {"do": "pause", "name": "gate"}, {"do": "nsWait", "n": 2}, {"do": "nsShow"}, {"do": "focus"}, {"do": "nsBox"}])
    ordered(problems, l4, ["CHAT newsession state=shown code=ok", "CHAT focus first=command", "CHAT focus first=window", 'CHAT ns box="" sel=0,0',
                           "CHAT newsession state=failed code=503", "CHAT ns state=failed band=1 …", "CHAT focus first=window",
                           'CHAT ns box="" sel=0,0'])
    need(problems, len(find(l4, "CHAT focus ")) == 3, f"C29 again focus {find(l4, 'CHAT focus ')}")
    ls = find(l4, "CHAT layout ")
    need(problems, len(ls) == 1 and field(ls[0], "bandOnly") == "1", f"C29 again: the band alone {ls}")
    # 6e: at h=250 the message box is seen without the band (from 220), and the band comes alone (under 280). The ask
    # comes first as the band alone without its command (asking): the focus leaves the message box for the window;
    # the command then puts it in its box (from the window). The move from the message box itself is c29frommessage
    _, l5, _ = chat_run("c29message", steps=[{"do": "open"}, {"do": "drag", "by": 1000}, {"do": "drag", "by": -50}, {"do": "preview"},
                                             {"do": "focusTo", "which": "message"}, {"do": "layout"}, {"do": "focus"},
                                             {"do": "newSession"}, {"do": "layout"}, {"do": "focus"}])
    need(problems, find(l5, "CHAT focus ") == ["CHAT focus first=message", "CHAT focus first=command"], f"C29 message {find(l5, 'CHAT focus ')}")
    ls = find(l5, "CHAT layout ")
    need(problems, [field(x, "h") for x in ls] == ["250", "250"] and [field(x, "bandOnly") for x in ls] == ["0", "1"]
         and field(ls[0], "box") != "-", f"C29 message forms {ls}")
    # the review of 6e: from the message box to the command's box. At h=500 the band (with its command) and the
    # message box are both seen, and the focus is put in the message box; the panel lower (h=200), the band comes
    # alone: the focus goes from the message box into the command's box
    _, l6, _ = chat_run("c29frommessage", steps=[{"do": "open"}, {"do": "drag", "by": -200}, {"do": "preview"}, {"do": "newSession"},
                                                 {"do": "focusTo", "which": "message"}, {"do": "layout"}, {"do": "focus"},
                                                 {"do": "drag", "by": 1000}, {"do": "layout"}, {"do": "focus"}])
    need(problems, find(l6, "CHAT focus ") == ["CHAT focus first=message", "CHAT focus first=command"],
         f"C29 from message {find(l6, 'CHAT focus ')}")
    ls = find(l6, "CHAT layout ")
    need(problems, [field(x, "h") for x in ls] == ["500", "200"] and [field(x, "bandOnly") for x in ls] == ["0", "1"]
         and field(ls[0], "box") != "-" and field(ls[0], "band") != "-", f"C29 from message forms {ls}")
    return c


@case("C30")
def c30(problems):
    # 6c, 3.3 2: viz's root is not the folder of the project asked for: refused (the heading names one folder, the
    # command would cd to another); no box, no copy
    def other(cc):
        (cc.dir / "other").mkdir()
        (cc.dir / "root.txt").write_text(str((cc.dir / "other").resolve()), encoding="utf-8")
    c, lines, _ = chat_run("c30", extra=["--call-root-file", "{DIR}/root.txt"], prep=other,
                           steps=[{"do": "open"}, {"do": "newSession"}, {"do": "nsShow"}, {"do": "layout"}, {"do": "copy"}])
    t = json.dumps(NS_OTHER_ROOT, ensure_ascii=False)
    ordered(problems, lines, ["CHAT newsession state=refused code=other-root", "CHAT newsession text=" + t,
                              f"CHAT ns state=refused band=1 head={t} boxTip=\"\" tip=\"\""])
    ls = find(lines, "CHAT layout ")
    need(problems, len(ls) == 1 and field(ls[0], "copy") == "-" and field(ls[0], "cmd") == "-", f"C30 layout {ls}")
    need(problems, not find(lines, "CHAT pasteboard "), "C30: a copy")
    # 6e: viz's root is compared with viz's root of the project asked for, both made real: a link to the project's
    # folder, or the folder with a / after it, is the same folder (shown)
    def link(cc):
        (cc.dir / "link").symlink_to(cc.repo, target_is_directory=True)
        (cc.dir / "root.txt").write_text(str(cc.dir / "link"), encoding="utf-8")
    def slash(cc):
        (cc.dir / "root.txt").write_text(str(cc.repo) + "/", encoding="utf-8")
    for name, prep in (("c30link", link), ("c30slash", slash)):
        _, ln, _ = chat_run(name, extra=["--call-root-file", "{DIR}/root.txt"], prep=prep, steps=[{"do": "open"}, {"do": "newSession"}])
        need(problems, find(ln, "CHAT newsession state=") == ["CHAT newsession state=shown code=ok"], f"C30 {name}: {find(ln, 'CHAT newsession ')}")
    # 6e: a project whose jui.config.json is in a folder of its repository: viz's root is that folder (not the
    # checkout's top), and the command for it is shown
    cs = prepare("c30sub")
    (cs.repo / "app").mkdir()
    (cs.repo / "app" / "jui.config.json").write_text("{}\n", encoding="utf-8")
    snap = snapshot(cs, [session(SID)], [{"id": PROJECT, "name": "app/", "displayRoot": str(cs.repo / "app"), "jsonui": True, "order": 0}])
    config(cs, "VCHAT", [{"do": "open"}, {"do": "newSession"}, {"do": "nsShow"}], timing=TIMING)
    fake = start_fake(cs, "ok", snap)
    try:
        lsub, _ = run_app(cs, "VCHAT", [])
    finally:
        RA.stop(fake)
    need(problems, find(lsub, "CHAT newsession state=") == ["CHAT newsession state=shown code=ok"], f"C30 sub: {find(lsub, 'CHAT newsession ')}")
    tips = [json_tail(x, "tip") for x in find(lsub, "CHAT ns state=shown ")]
    need(problems, len(tips) == 1 and tips[0].startswith(f"cd '{cs.repo / 'app'}' "), f"C30 sub tip {tips}")
    # 6e: the project's folder cannot be made real when the answer comes (moved while asked): unsure, not another folder
    def gone(n, so_far):
        d = BUILD / "c30gone"
        shutil.move(str(d / "repo"), str(d / "repo-moved"))
        (d / "gate").write_text("", encoding="utf-8")
    cg, lg, _ = chat_run("c30gone", extra=["--call-root-file", "{DIR}/root.txt", "--answer-gate", "{DIR}/gate"], prep=other,
                         on_pause=gone, env={"SHOT_PROTOCOL": "1"},
                         steps=[{"do": "open"}, {"do": "newSession", "wait": "0"}, {"do": "pause", "name": "gate"}, {"do": "nsWait", "n": 1},
                                {"do": "nsShow"}])
    t = json.dumps(NS_UNSURE, ensure_ascii=False)
    ordered(problems, lg, ["CHAT newsession state=refused code=unsure", "CHAT newsession text=" + t])
    # the review of 6e: a folder opened by its path (spelled otherwise than viz's root: a link, a / after it) is looked
    # for in viz by that folder, not by its checkout's top. (a) viz knows the repository and the folder: the folder's
    # project is asked, and its command cds there; (b) viz knows the repository only: the item is gray
    def by_path(name, opened, projects):
        cs = prepare(name)
        (cs.repo / "app").mkdir()
        (cs.repo / "app" / "jui.config.json").write_text("{}\n", encoding="utf-8")
        path = opened(cs)
        snap = snapshot(cs, [session(SID)], projects(cs))
        config(cs, "VCHAT", [{"do": "open"}, {"do": "projectNow"}, {"do": "nsItem"}, {"do": "newSession"}, {"do": "nsShow"}], timing=TIMING)
        cs.open = path
        fake = start_fake(cs, "ok", snap)
        try:
            lines, _ = run_app(cs, "VCHAT", ["--project", path.rstrip("/")], project=False)    # the / is dropped as the folder is read
        finally:
            RA.stop(fake)
        now = [json.loads(x[len("CHAT project now="):]) for x in find(lines, "CHAT project now=")]
        need(problems, len(now) == 1 and now[0].startswith("/") and os.path.realpath(now[0]) == os.path.realpath(cs.repo / "app"),
             f"C30 {name}: the project on screen {now}")
        return cs, lines
    def link(cs):
        (cs.dir / "links").mkdir()
        (cs.dir / "links" / "app").symlink_to(cs.repo / "app", target_is_directory=True)
        return str(cs.dir / "links" / "app")
    def slash(cs):
        return str(cs.repo / "app") + "/"
    top = {"id": PROJECT, "name": "cv-actions/", "jsonui": True, "order": 0}
    ca, la = by_path("c30arg-app", link, lambda cs: [{**top, "displayRoot": str(cs.repo)},
                                                     {"id": "cvtest000003", "name": "app/", "displayRoot": str(cs.repo / "app"), "jsonui": True, "order": 1}])
    ordered(problems, la, ["CHAT newsession state=shown code=ok"])
    tips = [json_tail(x, "tip") for x in find(la, "CHAT ns state=shown ")]
    need(problems, len(tips) == 1 and tips[0].startswith(f"cd '{ca.repo / 'app'}' "), f"C30 arg app tip {tips}")
    _, lb = by_path("c30arg-top", slash, lambda cs: [{**top, "displayRoot": str(cs.repo)}])
    ordered(problems, lb, ["CHAT nsitem enabled=0 text=" + json.dumps("＋ 新しいセッション…（viz がこのフォルダを知らない）", ensure_ascii=False),
                           "CHAT newsession state=refused code=unknown-project"])
    need(problems, not find(lb, "CHAT ns state=shown "), f"C30 arg top: shown {find(lb, 'CHAT ns state=')}")
    return c


@case("C15")
def c15(problems):
    sessions = [session(SID, status="busy"), session(SID_WT, status="idle", cwd="{WT}"), session(SID_ENDED, status="ended"),
                session(SID_NORELAY, relay=False), session(SID_B, projectId="cvtest000002", cwd="/nonexistent-b"),
                session(SID_FACTORY, projectId="factory0001", cwd="/nonexistent-f"),
                session(SID_X, projectId="cvtest-not-listed", cwd="{WT}"), session(SID_Y, projectId="cvtest000002", cwd="{TOP}/web")]
    cc = prepare("c15")
    for s in sessions:
        s["cwd"] = s.get("cwd", str(cc.repo)).replace("{WT}", str(cc.wt)).replace("{TOP}", str(cc.repo))
    projects = [{"id": PROJECT, "name": "cv-actions/", "displayRoot": str(cc.repo), "jsonui": True, "order": 0},
                {"id": "cvtest000002", "name": "other/", "displayRoot": "/nonexistent-b", "jsonui": True, "order": 1},
                {"id": "factory0001", "name": "factory/", "displayRoot": "/nonexistent-f", "jsonui": True, "order": 2, "factory": True}]
    snap = snapshot(cc, [dict(s) for s in sessions], projects)
    config(cc, "VCHAT", [{"do": "waitCheckouts"}, {"do": "open"}, {"do": "targets"}, {"do": "targetNow"},
                         {"do": "text", "s": "送れない"}, {"do": "send"}, {"do": "target", "id": SID_NORELAY}, {"do": "send"},
                         {"do": "target", "id": SID_ENDED}, {"do": "targets"}, {"do": "send"}], timing=TIMING)
    fake = start_fake(cc, "ok", snap)
    try:
        lines, _ = run_app(cc, "VCHAT", [])
    finally:
        RA.stop(fake)
    # the ended session picked (a hook: the list does not show it) is in the list once it is remembered (the second
    # targets line), as the gray row a send is refused with "cannot"; one not in the list would be no-target
    tg = find(lines, "CHAT targets ")
    rows = json_tail(tg[0]) if tg else []
    ids = [r["id"] for r in rows]
    need(problems, ids == [SID_WT, SID_X, SID_Y, SID, SID_NORELAY, SID_B], f"C15 order {ids}")
    need(problems, [r["group"] for r in rows] == ["A", "A", "A", "A", "A", "B"], f"C15 groups {rows}")
    need(problems, len(rows) == 6 and rows[0]["mark"].startswith("worktree:") and rows[1]["mark"].startswith("worktree:")
         and rows[2]["mark"] == "", f"C15 worktree marks {rows[:3]}")
    ordered(problems, lines, ["CHAT target now=-"])
    codes = [field(x, "code") for x in find(lines, "CHAT send refused ")]
    need(problems, codes == ["no-target", "cannot", "cannot"], f"C15 refusals {codes}")
    need(problems, not posts(cc), f"C15: a POST {len(posts(cc))}")
    # one candidate in group A: the default
    cc2 = prepare("c15b")
    snap2 = snapshot(cc2, [session(SID)])
    config(cc2, "VCHAT", [{"do": "open"}, {"do": "targets"}, {"do": "targetNow"}], timing=TIMING)
    fake = start_fake(cc2, "ok", snap2)
    try:
        lines2, _ = run_app(cc2, "VCHAT", [])
    finally:
        RA.stop(fake)
    ordered(problems, lines2, [f"CHAT target now={SID}"])
    # the remembered target leaves the list (its session moved to a factory's project): no-target, no POST, gray canned
    def to_factory(name, so_far):
        set_status(BUILD / "c15c" / "snapshot.json", SID, "idle", projectId="factory0001")
    projects3 = [{"id": PROJECT, "name": "cv-actions/", "displayRoot": str(BUILD / "c15c" / "repo"), "jsonui": True, "order": 0},
                 {"id": "factory0001", "name": "factory/", "displayRoot": "/nonexistent-f", "jsonui": True, "order": 1, "factory": True}]
    cc3, lines3, _ = chat_run("c15c", sessions=[session(SID), session(SID2)], projects=projects3, on_pause=to_factory, env={"SHOT_PROTOCOL": "1"},
                              steps=[{"do": "open"}, {"do": "target", "id": SID}, {"do": "buttons"}, {"do": "pause", "name": "factory"},
                                     {"do": "targets"}, {"do": "targetNow"}, {"do": "buttons"}, {"do": "text", "s": "送れない"}, {"do": "send"}])
    tg3 = find(lines3, "CHAT targets ")
    need(problems, bool(tg3) and SID not in [r["id"] for r in json_tail(tg3[-1])], f"C15 factory rows {tg3[-1:]}")
    bs3 = [field(x, "canned") for x in find(lines3, "CHAT buttons ")]
    need(problems, len(bs3) == 2 and bs3[0] == "3/3" and bs3[1] == "0/3", f"C15 factory buttons {bs3}")
    ordered(problems, lines3, [f"CHAT target now={SID}", "CHAT send refused code=no-target"])
    need(problems, not posts(cc3), f"C15 factory: a POST {len(posts(cc3))}")
    return cc


@case("C16")
def c16(problems):
    c, lines, _ = chat_run("c16", mode="timeout", steps=[{"do": "open"}, {"do": "target", "id": SID}, {"do": "text", "s": "同じ文"},
                                                         {"do": "send"}, {"do": "text", "s": "同じ文"}, {"do": "send"},
                                                         {"do": "wait", "state": ["unknown"]}, {"do": "text", "s": "同じ文"}, {"do": "send"}])
    codes = [field(x, "code") for x in find(lines, "CHAT send refused ")]
    need(problems, codes[:2] == ["posting", "same-pending"], f"C16 {codes}")
    return c


@case("PG-1", "PG-2")
def post_guard(problems):
    """vizPost's two keys, called directly (the review of commit 2): a path not allowed (PG-1) and a shut gate (PG-2)
    fail without sending. The fake was there (the viewer's GET of the snapshot reached it) and saw no POST."""
    for label, name, paths, fail, args in (("PG-1", "pg-path", ["/api/review/other", "/api/snapshot"], "path", []),
                                           ("PG-2", "pg-gate", ["/api/review/send", "/api/call-command"], "gate", ["--no-actions"])):
        c, lines, _ = chat_run(name, steps=[{"do": "guard", "path": p} for p in paths], args=args)
        ordered(problems, lines, [f"CHAT guard path={p} fail={fail} wrote=0 status=0" for p in paths])
        reqs = RA.requests(c)
        need(problems, any(r.get("method") == "GET" and r.get("path") == "/api/snapshot" for r in reqs), f"{label}: the fake saw no GET")
        need(problems, not [r for r in reqs if r.get("method") == "POST"], f"{label}: a POST reached the fake")
    return c

# --- J1: the reply's Markdown (12 4.8), its links (4.9) and its menu (4.10) ---

MD_REPLY = ["--reply", str(FIX / "md-all.txt"), "--status-flow", "busy,idle"]


def md_expected() -> list[str]:
    return [x for x in (FIX / "md-all-expected.txt").read_text(encoding="utf-8").splitlines() if x and not x.startswith("#")]


def dialogs(lines: list[str]) -> list[str]:
    return [x for x in lines if x.startswith("VDIALOG")]


@case("T-MD-1")
def md_forms(problems):
    """every form of 1.3 in one reply, line by line (hand-written), no "⸻" left; the links that open are counted"""
    c, lines, _ = chat_run("md-forms", extra=MD_REPLY, steps=send_steps() + [{"do": "md"}, {"do": "bubbles"}, {"do": "tips"}])
    got = find(lines, "CHAT md ")
    want = md_expected()
    if got != want:
        diff = next((f"line {i + 1}: expected {w!r}, got {g!r}" for i, (w, g) in enumerate(zip(want, got)) if w != g),
                    f"{len(want)} lines expected, {len(got)} got")
        need(problems, False, f"T-MD-1 {diff}")
    rb = [x for x in find(lines, "CHAT bubble ") if field(x, "mine") == "0"]
    need(problems, len(rb) == 1 and field(rb[0], "links") == "6", f"T-MD-1 links {rb}")
    # 1.5: the pointer over a link shows its URL: md-all.txt's 8 links (6 that open, javascript: and file:), and no other text
    tp = find(lines, "CHAT tips ")
    need(problems, tp == ["CHAT tips runs=8 same=8 other=0 loose=0"], f"T-MD-1 tips {tp}")
    return c


@case("T-MD-2")
def md_cache(problems):
    """built once for a reply that does not change (drawn again for another target and back); a 4,000-character build"""
    c, lines, _ = chat_run("md-cache", extra=MD_REPLY, sessions=[session(SID), session(SID2)],
                           steps=send_steps() + [{"do": "bubbles"}, {"do": "mdBuilds"}, {"do": "target", "id": SID2},
                                                 {"do": "target", "id": SID}, {"do": "bubbles"}, {"do": "mdBuilds"}, {"do": "mdTime"}])
    nb = [field(x, "n") for x in find(lines, "CHAT mdbuilds ")]
    need(problems, len(nb) == 2 and nb[0] == nb[1] and nb[0] not in (None, "0", "-1"), f"T-MD-2 builds {nb}")
    renders = [int(field(x, "renders") or 0) for x in find(lines, "CHAT bubbles ")]
    need(problems, len(renders) == 2 and renders[1] > renders[0], f"T-MD-2 drawn again {renders}")
    t = find(lines, "CHAT mdtime ")
    need(problems, len(t) == 1 and field(t[0], "chars") == "4000" and float(field(t[0], "median") or 99) <= 10.0, f"T-MD-2 time {t}")
    print(f"  T-MD-2 {t[0] if t else '-'}", flush=True)
    return c


@case("T-MD-3", "T-MD-4")
def md_partial(problems):
    """3: a reply being written, its fence not closed yet: the part read is a code block, nothing breaks.
    4: text Foundation reads only in part (a table with a missing cell row, an unclosed bold and link): what it read
    is shaped, the rest stays as text, no link is made of it"""
    def runner(name):
        d = BUILD / name

        def on(pname, so_far):
            tr = transcript(RA.Ctx(name, base=BUILD), SID, d / "repo")
            if pname == "first":
                append_records(tr, [assistant("書いている途中の説明\n\n```\nlet a = 1\nlet b")])
            if pname == "end":
                append_records(tr, [assistant("| a | b |\n|---|\n| 1 | 2 | 3 |\n\n**閉じない太字 と [リンク](https://example.com")])
                set_status(d / "snapshot.json", SID, "idle")
        return on
    head = [{"do": "open"}, {"do": "target", "id": SID}, {"do": "text", "s": "この関数を説明して"}, {"do": "send"}, {"do": "wait", "state": ARRIVED}]
    c, lines, _ = chat_run("md-partial", sessions=[session(SID, status="busy")], on_pause=runner("md-partial"), env={"SHOT_PROTOCOL": "1"},
                           steps=head + [{"do": "pause", "name": "first"}, {"do": "wait", "state": ["replying"]}, {"do": "waitReply", "s": "let b"},
                                         {"do": "md"}, {"do": "bubbles"}, {"do": "pause", "name": "end"}, {"do": "wait", "state": DONE},
                                         {"do": "md"}, {"do": "bubbles"}])
    ends = [i for i, x in enumerate(lines) if x.startswith("CHAT md end ")]
    need(problems, len(ends) == 2, f"T-MD-3 md blocks {len(ends)}")
    if len(ends) == 2:
        first = [x for x in lines[:ends[0]] if x.startswith("CHAT md ")]
        need(problems, 'CHAT md para text="書いている途中の説明" font=sys 12.5 regular fg=fg bg=-' in first, f"T-MD-3 the paragraph {first}")
        need(problems, 'CHAT md codeblock text="let a = 1\\nlet b" font=mono 11.5 regular fg=fg bg=- block=bg' in first, f"T-MD-3 the open fence {first}")
        need(problems, lines[ends[0]] == "CHAT md end rule-glyph=0 links=0", f"T-MD-3 end {lines[ends[0]]}")
        second = [x for x in lines[ends[0] + 1:ends[1]] if x.startswith("CHAT md ")]
        texts = "".join(json.loads(x[x.index(" text=") + 6:x.index(" font=")]) for x in second)
        for part in ("a", "b", "1", "2", "閉じない太字", "リンク"):
            need(problems, part in texts, f"T-MD-4 {part!r} not drawn: {texts!r}")
        need(problems, lines[ends[1]] == "CHAT md end rule-glyph=0 links=0", f"T-MD-4 end {lines[ends[1]]}")
    notes = reply_notes(lines)
    need(problems, notes == [[REPLYING], []], f"T-MD-3 notes {notes}")
    return c


@case("T-MD-6")
def md_note_after_link(problems):
    """J1b: a reply being written that ends with a link: the note's line (書いている途中) carries no link, URL, tooltip
    or link kind from it"""
    def on(pname, so_far):
        d = BUILD / "md-note"
        tr = transcript(RA.Ctx("md-note", base=BUILD), SID, d / "repo")
        if pname == "first":
            append_records(tr, [assistant("見て [ここ](https://example.com/z)")])
        if pname == "end":
            set_status(d / "snapshot.json", SID, "idle")
    head = [{"do": "open"}, {"do": "target", "id": SID}, {"do": "text", "s": "この関数を説明して"}, {"do": "send"}, {"do": "wait", "state": ARRIVED}]
    c, lines, _ = chat_run("md-note", sessions=[session(SID, status="busy")], on_pause=on, env={"SHOT_PROTOCOL": "1"},
                           steps=head + [{"do": "pause", "name": "first"}, {"do": "wait", "state": ["replying"]}, {"do": "waitReply", "s": "ここ"},
                                         {"do": "tips"}, {"do": "noteBreak"}, {"do": "bubbles"}, {"do": "pause", "name": "end"}, {"do": "wait", "state": DONE}])
    need(problems, reply_notes(lines)[:1] == [[REPLYING]], f"T-MD-6 notes {reply_notes(lines)}")
    tp = find(lines, "CHAT tips ")
    need(problems, tp == ["CHAT tips runs=1 same=1 other=0 loose=0"], f"T-MD-6 tips {tp}")
    # J1c: the newline itself (tips joins it to the link's run when its values are the same)
    nb = find(lines, "CHAT notebreak ")
    need(problems, nb == ["CHAT notebreak ch=000A link=0 url=0 tip=0 kind=plain after=plain"], f"T-MD-6 the note's newline {nb}")
    # J1d: a link whose text ends with a newline ("ここ&#10;"), in a paragraph and as a table's last cell: that newline
    # (the last one, before the note while it is written, and after the end) carries no link
    # J1e, J1f: U+2028 and U+2029 carry no link either. A paragraph ends with LF or U+2029 (U+2028 ends a line only):
    # a cell or the reply before the note that ends with U+2028 still gets its LF, so the note is never in a cell.
    # Each case: the last break while it is written (the note after it) and after the end (nothing after it)
    def nb(ch, kind="plain", after="plain"):
        return f"CHAT notebreak ch={ch} link=0 url=0 tip=0 kind={kind} after={after}"
    cell = "| a | b |\n|---|---|\n| 1 | [ここ{}](https://example.com/z) |"
    cases = (("md-note-nl", "見て [ここ&#10;](https://example.com/z)", [nb("000A"), nb("000A", after="-")], None),
             ("md-note-cell", cell.format("&#10;"), [nb("000A"), nb("000A", after="-")], None),
             ("md-note-2028", "見て [ここ&#x2028;](https://example.com/z)", [nb("000A"), nb("2028", after="-")], None),
             ("md-note-2029", "見て [ここ&#x2029;](https://example.com/z)", [nb("2029"), nb("2029", after="-")], None),
             ("md-note-cell-2029", cell.format("&#x2029;"), [nb("2029"), nb("2029", after="-")], None),
             ("md-note-cell-2028", cell.format("&#x2028;"), [nb("000A"), nb("000A", after="-")], None),
             ("md-note-cell-2028-mid", "| a | b |\n|---|---|\n| [ここ&#x2028;](https://example.com/z) | c |",
              [nb("000A", "cell"), nb("000A", "cell", "-")], "CHAT md table rows=2 cols=2 cells=4 align=l,l head=bold"))
    for name, text, want, table in cases:
        def on2(pname, so_far, name=name, text=text):
            d = BUILD / name
            tr = transcript(RA.Ctx(name, base=BUILD), SID, d / "repo")
            if pname == "first":
                append_records(tr, [assistant(text)])
            if pname == "end":
                set_status(d / "snapshot.json", SID, "idle")
        _, l2, _ = chat_run(name, sessions=[session(SID, status="busy")], on_pause=on2, env={"SHOT_PROTOCOL": "1"},
                            steps=head + [{"do": "pause", "name": "first"}, {"do": "wait", "state": ["replying"]}, {"do": "waitReply", "s": "ここ"},
                                          {"do": "noteBreak"}, {"do": "md"}, {"do": "bubbles"}, {"do": "pause", "name": "end"}, {"do": "wait", "state": DONE},
                                          {"do": "noteBreak"}])
        need(problems, reply_notes(l2)[:1] == [[REPLYING]], f"T-MD-6 {name} notes {reply_notes(l2)}")
        got = find(l2, "CHAT notebreak ")
        need(problems, got == want, f"T-MD-6 {name} the last break {got}")
        if table:
            tb = find(l2, "CHAT md table ")
            need(problems, tb == [table], f"T-MD-6 {name} the table {tb}")
    return c


LINK_ASK = ('VDIALOG verb=link mode=run title="このリンクを開きますか？" fields=0 lines={lines} warn=- bad=- chars={chars} sha={sha}'
            ' buttons=cancel,primary labels="やめる|開く" focus=primary primary=on executing=false shown=true moved=false status="" frame=…'
            ' check="次回から確かめずに開く":{check}')


def ask(url: str, lines: int = 0, check: str = "off") -> str:
    return LINK_ASK.format(lines=lines, chars=len(url), sha=sha8(url), check=check)


@case("T-LK-1", "T-LK-2", "T-LK-3", "T-LK-4", "T-LK-5")
def md_links(problems):
    """1: a link pressed asks first (the URL whole, 開く first); 2: やめる opens nothing; 3: 開く opens it (the stand-in:
    nothing is opened); 4: with the box checked it is kept and the next link opens at once; 5: the menu's checked item
    taken off asks again"""
    esc, ret, chk = key("lk-escape"), key("lk-return"), key("lk-c", "c", 8)
    steps = send_steps() + [
        {"do": "pressLink", "n": 0}, {"do": "dialog"}, esc, {"do": "dialog"},                       # 1, 2
        {"do": "pressLink", "n": 0}, {"do": "armed"}, ret, {"do": "dialog"}, {"do": "linkPref"},  # 3
        {"do": "pressLink", "n": 1}, {"do": "armed"}, chk, {"do": "dialog"}, ret, {"do": "linkPref"},   # 4
        {"do": "pressLink", "n": 2}, {"do": "dialog"},
        {"do": "linkMenu", "n": 2}, {"do": "menuPick", "title": "リンクを開く前に確かめる"}, {"do": "linkPref"},   # 5
        {"do": "linkMenu", "n": 2}, {"do": "pressLink", "n": 2}, {"do": "dialog"}, esc]
    c, lines, _ = chat_run("md-links", extra=MD_REPLY, steps=steps)
    a, b, n = "https://example.com/docs", "https://example.org/a", "https://example.net/b"
    ordered(problems, lines, [ask(a), "VDIALOG none", f'CHAT open url="{a}"', "VDIALOG none", "PREFS chatLinksOpenWithoutAsking=false",
                              ask(b, check="on"), f'CHAT open url="{b}"', "PREFS chatLinksOpenWithoutAsking=true",
                              f'CHAT open url="{n}"', "VDIALOG none",
                              'CHAT menu items=["リンクを開く","リンクをコピー","-","リンクを開く前に確かめる"]', "PREFS chatLinksOpenWithoutAsking=false",
                              'CHAT menu items=["リンクを開く","リンクをコピー","-","✓リンクを開く前に確かめる"]', ask(n)])
    opened = find(lines, "CHAT open ")
    need(problems, len(opened) == 3, f"T-LK opened {opened}")
    prefs = c.dir / "state" / "prefs.json"
    kept = json.loads(prefs.read_text(encoding="utf-8")) if prefs.exists() else None
    need(problems, kept is not None and "chatLinksOpenWithoutAsking" not in kept, f"T-LK-5 prefs.json {kept}")
    return c


@case("T-LK-6")
def md_link_hosts(problems):
    """the line 表示の文と行き先が違います: a shown text that is a URL or a host naming another host (github.com →
    evil.example, https://a.example/x → b.example); not for plain words (説明), a URL in the text, or www. alone"""
    esc = key("lk-escape")
    steps = send_steps()
    for i in (0, 2, 3, 4, 5):
        steps += [{"do": "pressLink", "n": i}, {"do": "dialog"}, esc]
    c, lines, _ = chat_run("md-hosts", extra=MD_REPLY, steps=steps)
    want = [ask("https://example.com/docs"), ask("https://example.net/b"), ask("https://evil.example/x", lines=1),
            ask("https://b.example/y", lines=1), ask("https://www.example.com/")]
    ordered(problems, lines, want)
    need(problems, len(dialogs(lines)) == 5, f"T-LK-6 dialogs {dialogs(lines)}")
    # J1b: a "://" inside a host-like text is no scheme (github.com/login?return_to=https://…), a host-like text with no
    # host (//github.com) differs; the box's bold is the real host, after the userinfo's "@" (8 + 23 = 31 is the "@");
    # the same host with a "://" later in the text (return_to=https://x.example/) asks without the line
    steps = send_steps()
    for i in (0, 1, 2, 3):
        steps += [{"do": "pressLink", "n": i}, {"do": "dialog"}, {"do": "boxBold"}, esc]
    c2, l2, _ = chat_run("md-hosts-2", extra=["--reply", str(FIX / "md-hosts.txt"), "--status-flow", "busy,idle"], steps=steps)
    ordered(problems, l2, [ask("https://evil.example/login", lines=1), 'CHAT box bold=["evil.example"@8]',
                           ask("https://evil.example/y", lines=1), 'CHAT box bold=["evil.example"@8]',
                           ask("https://evil.example.github.com@evil.example/"), 'CHAT box bold=["evil.example"@32]',
                           ask("https://github.com/login"), 'CHAT box bold=["github.com"@8]'])
    need(problems, len(dialogs(l2)) == 4, f"T-LK-6 dialogs (J1b) {dialogs(l2)}")
    return c


@case("T-LK-8")
def md_link_parts(problems):
    """J1e, J1f: a link whose text has a break inside: both parts are drawn, and either part pressed asks the same (the
    same URL, the line 表示の文と行き先が違います: the whole text decides). md-parts.txt's links, in order: 0 github.com
    1 x (LF); 2 github.com 3 y (U+2028); 4 github.com 5 z (U+2029); 6 x 7 github.com (LF, the other host after the
    part pressed). The menu's リンクを開く on a back part asks the same"""
    esc = key("lk8-escape")
    steps = send_steps() + [{"do": "md"}]
    for n in range(8):
        steps += [{"do": "pressLink", "n": n}, {"do": "dialog"}, esc]
    steps += [{"do": "linkMenu", "n": 3}, {"do": "menuPick", "title": "リンクを開く"}, {"do": "dialog"}, esc]
    c, lines, _ = chat_run("md-parts", extra=["--reply", str(FIX / "md-parts.txt"), "--status-flow", "busy,idle"], steps=steps)
    md = [x.split(" font=")[0] for x in find(lines, "CHAT md link ")]
    want_md = ['CHAT md link text="github.com"', 'CHAT md link text="x"', 'CHAT md link text="github.com"', 'CHAT md link text="y"',
               'CHAT md link text="github.com"', 'CHAT md link text="z"', 'CHAT md link text="x"', 'CHAT md link text="github.com"']
    need(problems, md == want_md, f"T-LK-8 the parts drawn {md}")
    urls = ["https://evil.example"] * 2 + ["https://evil.example/2"] * 2 + ["https://evil.example/3"] * 2 + ["https://evil.example/4"] * 2
    want = [ask(u, lines=1) for u in urls] + [ask("https://evil.example/2", lines=1)]
    got, w = [x.split(" frame=")[0] for x in dialogs(lines)], [x.split(" frame=")[0] for x in want]
    first = next((f"press {i} ({'menu' if i == 8 else 'part ' + str(i)}): expected {a!r}, got {b!r}" for i, (a, b) in enumerate(zip(w, got)) if a != b),
                 f"{len(w)} dialogs expected, {len(got)} got")
    need(problems, got == w, f"T-LK-8 {first}")
    return c


@case("T-LK-7")
def md_link_pref_kept(problems):
    """J1b: 次回から確かめずに開く is written to prefs.json (true) and read on the next launch: the link opens at once"""
    esc, ret, chk = key("lk7-escape"), key("lk7-return"), key("lk7-c", "c", 8)
    c, lines, _ = chat_run("md-pref-1", extra=MD_REPLY, steps=send_steps() + [
        {"do": "linkPref"}, {"do": "pressLink", "n": 0}, {"do": "armed"}, chk, ret, {"do": "linkPref"}])
    a = "https://example.com/docs"
    ordered(problems, lines, ["PREFS chatLinksOpenWithoutAsking=false", f'CHAT open url="{a}"', "PREFS chatLinksOpenWithoutAsking=true"])
    pf = c.dir / "state" / "prefs.json"
    kept = json.loads(pf.read_text(encoding="utf-8")) if pf.exists() else None
    need(problems, kept is not None and kept.get("chatLinksOpenWithoutAsking") is True, f"T-LK-7 prefs.json {kept}")
    if kept is None:
        return c
    raw = pf.read_bytes()

    def put(c2):
        (c2.dir / "state" / "prefs.json").write_bytes(raw)
    c2, l2, _ = chat_run("md-pref-2", extra=MD_REPLY, prep=put, steps=send_steps() + [
        {"do": "linkPref"}, {"do": "pressLink", "n": 1}, {"do": "dialog"}])
    ordered(problems, l2, ["PREFS chatLinksOpenWithoutAsking=true", 'CHAT open url="https://example.org/a"', "VDIALOG none"])
    need(problems, not dialogs(l2)[:-1], f"T-LK-7 asked after the restart {dialogs(l2)}")
    return c


@case("T-MD-5")
def md_refs(problems):
    """J1b: character references (&#x202E; &rlm; &#27; &#x202A; &#x2066;) that the reading makes into direction marks or
    ESC are taken out of the bubble as 4.6 takes them out of the reply; a link's text too"""
    c, lines, _ = chat_run("md-refs", extra=["--reply", str(FIX / "md-refs.txt"), "--status-flow", "busy,idle"],
                           steps=send_steps() + [{"do": "clean"}, {"do": "md"}])
    # J1c: "| a | &rlm; | b |": the cell emptied by the cleaning keeps its place in the grid (2 rows of 3: 6 cells);
    # J1d: the same when it is the table's first cell ("| &rlm; | b | c |") and its last ("| 1 | 2 | &rlm; |")
    tb = find(lines, "CHAT md table ")
    need(problems, tb == ["CHAT md table rows=2 cols=3 cells=6 align=l,l,l head=bold"] * 3, f"T-MD-5 the tables {tb}")
    cl = find(lines, "CHAT clean ")
    need(problems, len(cl) == 1 and field(cl[0], "taken") == "0", f"T-MD-5 {cl}")
    t = json_tail(cl[0], "text") if cl else ""
    need(problems, t is not None and "ab と c と d と e と xy.example と f" in t, f"T-MD-5 text {t!r}")
    return c


@case("T-MN-1", "T-MN-2", "T-MN-3")
def md_menu(problems):
    """1: on a link that opens: リンクを開く, リンクをコピー (to this run's named pasteboard); 2: on one that does not
    (javascript:): リンクをコピー only; 3: text selected: コピー; リンクを開く goes the way a press goes (asks first)"""
    steps = send_steps() + [{"do": "namedPasteboard"}, {"do": "lastReply"},
                            {"do": "linkMenu", "n": 0}, {"do": "menuPick", "title": "リンクをコピー"},
                            {"do": "linkMenu", "n": 6}, {"do": "menuPick", "title": "リンクをコピー"},
                            {"do": "selectReply", "loc": 0, "len": 4}, {"do": "linkMenu", "n": -1}, {"do": "menuPick", "title": "コピー"},
                            {"do": "linkMenu", "n": 0}, {"do": "menuPick", "title": "リンクを開く"}, {"do": "dialog"}, key("mn-escape")]
    c, lines, _ = chat_run("md-menu", extra=MD_REPLY, steps=steps)
    sh = [json_tail(x) for x in find(lines, "CHAT shown ")]
    sel = sh[0][:4] if sh else "?"
    ordered(problems, lines, ['CHAT menu items=["リンクを開く","リンクをコピー","-","✓リンクを開く前に確かめる"]',
                              'CHAT pasteboard link named="https://example.com/docs"',
                              'CHAT menu items=["リンクをコピー","-","✓リンクを開く前に確かめる"]',
                              'CHAT pasteboard link named="javascript:void(0)"',
                              'CHAT menu items=["コピー","-","✓リンクを開く前に確かめる"]',
                              f'CHAT pasteboard selection named={json.dumps(sel, ensure_ascii=False)}',
                              ask("https://example.com/docs")])
    need(problems, not find(lines, "CHAT open "), "T-MN-3 opened without asking")
    # J2i: the named pasteboard put away once, after its last copy
    rel = [k for k, x in enumerate(lines) if x == "CHAT named pasteboard released"]
    last = max([k for k, x in enumerate(lines) if x.startswith("CHAT pasteboard ")], default=-1)
    need(problems, len(rel) == 1 and rel[0] > last >= 0, f"T-MN released {rel} after {last}")
    return c


# --- J2: images in the chat (request J 2.6, T-IM) ---

def png_bytes(w: int, h: int, rgb=(200, 80, 40)) -> bytes:
    """a PNG of one colour, made here (zlib and struct only)"""
    import struct
    import zlib

    def chunk(t: bytes, d: bytes) -> bytes:
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    raw = b"".join(b"\x00" + bytes(rgb) * w for _ in range(h))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw))
            + chunk(b"IEND", b""))


def tiff_bytes(w: int, h: int, rgb=(40, 120, 200)) -> bytes:
    """an uncompressed RGB TIFF (little endian), made here"""
    import struct
    pix = bytes(rgb) * (w * h)
    tags = [(256, 3, 1, w), (257, 3, 1, h), (258, 3, 3, -1), (259, 3, 1, 1), (262, 3, 1, 2), (273, 4, 1, -2),
            (277, 3, 1, 3), (278, 3, 1, h), (279, 4, 1, len(pix)), (284, 3, 1, 1)]
    bps = 8 + 2 + 12 * len(tags) + 4
    out = b"II*\x00" + struct.pack("<I", 8) + struct.pack("<H", len(tags))
    for tag, typ, n, v in tags:
        v = bps if v == -1 else bps + 6 if v == -2 else v
        out += struct.pack("<HHIHH", tag, typ, n, v, 0) if typ == 3 and n == 1 else struct.pack("<HHII", tag, typ, n, v)
    return out + struct.pack("<I", 0) + struct.pack("<HHH", 8, 8, 8) + pix


GIF_1X1 = bytes.fromhex("47494638396101000100800000ffffff00000021f90401000000002c00000000010001000002024401003b")


def jpeg_bytes() -> bytes:
    """J2b 2: an 8 x 8 gray baseline JPEG, written by hand: one block whose coefficients are all 0 (the DC's difference
    0, then the end of block), each Huffman table with one 1-bit code ("0"), so the scan is the bits 00, padded with 1s"""
    def seg(marker: int, body: bytes) -> bytes:
        return bytes([0xFF, marker]) + (len(body) + 2).to_bytes(2, "big") + body
    one = bytes([1] + [0] * 15) + b"\x00"            # 1 code of length 1, for the symbol 0
    return (b"\xff\xd8" + seg(0xE0, b"JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00")
            + seg(0xDB, b"\x00" + b"\x01" * 64)                                     # the quantization: all 1
            + seg(0xC0, bytes([8, 0, 8, 0, 8, 1, 1, 0x11, 0]))                        # 8 bits, 8 x 8, one component
            + seg(0xC4, b"\x00" + one) + seg(0xC4, b"\x10" + one)                    # DC 0 and AC 0
            + seg(0xDA, bytes([1, 1, 0x00, 0, 63, 0])) + b"\x3f" + b"\xff\xd9")


def pdf_bytes() -> bytes:
    """J2b 2: a one-page PDF (20 x 20, blank) with its cross-reference table: a picture NSImage reads, not an image's
    kind (its first bytes are %PDF-)"""
    objs = [b"<</Type/Catalog/Pages 2 0 R>>", b"<</Type/Pages/Kids[3 0 R]/Count 1>>", b"<</Type/Page/Parent 2 0 R/MediaBox[0 0 20 20]>>"]
    out, offs = b"%PDF-1.4\n", []
    for i, o in enumerate(objs, 1):
        offs.append(len(out))
        out += f"{i} 0 obj\n".encode() + o + b"\nendobj\n"
    x = len(out)
    out += f"xref\n0 {len(objs) + 1}\n0000000000 65535 f \n".encode() + b"".join(f"{n:010d} 00000 n \n".encode() for n in offs)
    return out + f"trailer\n<</Size {len(objs) + 1}/Root 1 0 R>>\nstartxref\n{x}\n%%EOF\n".encode()


def size_text(n: int) -> str:
    """viz's attachment_line size (and the viewer's chatSizeText)"""
    return f"{n} B" if n < 1024 else f"{n / 1024:.0f} KB" if n < 1024 * 1024 else f"{n / 1048576:.1f} MB"


IM_FILES = {"a.png": png_bytes(64, 48), "b.gif": GIF_1X1, "c.png": png_bytes(30, 30, (10, 200, 10)),
            "bad.png": b"not a picture\n", "notes.txt": b"notes\n", "paste.png": png_bytes(20, 10, (0, 0, 255)),
            "paste.tiff": tiff_bytes(4, 3), **{f"d{i}.png": png_bytes(8 + i, 8, (30 * i, 0, 0)) for i in range(1, 7)},
            "photo.png": jpeg_bytes(), "doc.png": pdf_bytes(), "e.jpe": jpeg_bytes()}      # J2b 2, 3: the bytes decide
IM_BIG = 21 * 1024 * 1024        # over 20 MB (a sparse file: only its size is looked at)


def im_prep(c) -> None:
    d = c.dir / "img"
    d.mkdir()
    for n, b in IM_FILES.items():
        (d / n).write_bytes(b)
    with open(d / "big.png", "wb") as f:
        f.write(png_bytes(2, 2))
        f.truncate(IM_BIG)
    os.symlink("/dev/zero", d / "zero.png")       # J2b 6: not a regular file (a device; read, it would not end)


def im(name: str, f: str) -> str:
    return str(BUILD / name / "img" / f)


def im_rows(lines: list[str]) -> list[list]:
    return [json_tail(x) for x in find(lines, "CHAT images ")]


def im_row(f: str, pasted: bool = False, media: str | None = None) -> list:
    """the row's line for a file of IM_FILES (written from the file: name, media, size, the tile's two texts); media:
    the bytes' kind when the name's extension is not it (J2b 2)"""
    media = media or {"png": "image/png", "gif": "image/gif"}[f.rsplit(".", 1)[1]]
    n = len(IM_FILES[f])
    return ["", media, n, "貼り付けた画像", size_text(n)] if pasted else [f, media, n, f, size_text(n)]


def kept_ids(c) -> list[str]:
    return [r["kept"] for r in RA.requests(c) if "kept" in r]


IM_REASONS = {"images-many": "画像は 1 回に 10 枚までです", "image-large": "20 MB を超える画像は添えられません",
              "bad": "画像として読めません（bad.png）", "old": "この viz では画像を送れません。jsonui-cli を新しくしてください",
              "posting": "送っている間は画像を足せません", "doc": "画像として読めません（doc.png）",
              "zero": "画像として読めません（zero.png）"}


def reason_line(k: str) -> str:
    return f"CHAT reason json={json.dumps(IM_REASONS[k], ensure_ascii=False)}"


@case("T-IM-1", "T-IM-2", "T-IM-3", "T-IM-4", "T-IM-5", "T-IM-6", "T-IM-7", "T-IM-8", "T-IM-11")
def t_im(problems):
    n = "t-im"
    d = [im(n, f"d{i}.png") for i in range(1, 7)]
    keys = BUILD / (n + "-keys.json")
    keys.write_text(json.dumps({"format": "jui-codeview-keys", "version": 1, "bindings": {"chat.attachImage": ["cmd+i"]}}), encoding="utf-8")
    steps = [{"do": "open"}, {"do": "target", "id": SID},
             {"do": "imagePick"}, key("im-cmd+i", "i", 34, ["cmd"]),                       # the button and the key: no panel
             {"do": "imageFiles", "files": [im(n, "a.png"), im(n, "b.gif")]},              # 1
             {"do": "pasteFrom", "png": im(n, "paste.png")},                               # 2
             {"do": "pasteFrom", "tiff": im(n, "paste.tiff")},                             # 3
             {"do": "pasteFrom", "urls": [im(n, "c.png")], "string": "貼らない文"}, {"do": "input"},      # 4
             {"do": "pasteFrom", "string": "貼る文"}, {"do": "input"},                     # 5
             {"do": "pasteFrom", "urls": [im(n, "notes.txt")], "tiff": im(n, "paste.tiff"), "string": "（ファイル名）"},
             {"do": "input"}, {"do": "images"},                                           # a file copied in Finder (its icon)
             {"do": "imageFiles", "files": d}, {"do": "reason"},                           # 6: 5 + 6
             {"do": "imageFiles", "files": d[:5]},                                         # 10
             {"do": "pasteFrom", "png": im(n, "paste.png")}, {"do": "reason"},             # the 11th
             {"do": "imageRemove", "n": 0},                                                # 7
             {"do": "imageFiles", "files": [im(n, "big.png")]}, {"do": "reason"},          # 6: 21 MB
             {"do": "imageFiles", "files": [im(n, "bad.png")]}, {"do": "reason"},
             {"do": "images"}, {"do": "preview"},
             {"do": "send"}, {"do": "wait", "state": ARRIVED}, {"do": "images"}, {"do": "bubbles"}, {"do": "mineImages"}]
    c, lines, _ = chat_run(n, steps=steps, prep=im_prep, args=["--keys", str(keys)])
    # the button and the key open no panel in a scenario; every refusal in order, each with its bottom line
    need(problems, len(find(lines, "CHAT image panel")) == 2, f"T-IM panel {find(lines, 'CHAT image panel')}")
    ordered(problems, lines, ["CHAT image refused code=images-many", f"CHAT reason json={json.dumps(IM_REASONS['images-many'], ensure_ascii=False)}",
                              "CHAT image refused code=images-many", "CHAT image refused code=image-large",
                              f"CHAT reason json={json.dumps(IM_REASONS['image-large'], ensure_ascii=False)}",
                              "CHAT image refused code=image-unreadable", f"CHAT reason json={json.dumps(IM_REASONS['bad'], ensure_ascii=False)}"])
    need(problems, len(find(lines, "CHAT image refused ")) == 4, f"T-IM refusals {find(lines, 'CHAT image refused ')}")
    rows = im_rows(lines)
    need(problems, [len(r) for r in rows] == [2, 3, 4, 5, 5, 10, 9, 9, 0, 0], f"T-IM rows {[len(r) for r in rows]}")
    if len(rows) == 10:
        a, b, c_, p = im_row("a.png"), im_row("b.gif"), im_row("c.png"), im_row("paste.png", pasted=True)
        need(problems, rows[0] == [a, b], f"T-IM-1 {rows[0]}")
        need(problems, rows[1] == [a, b, p], f"T-IM-2 {rows[1]}")
        t = rows[2][3]           # 3: the tiff, made png (its size is the png's: only that it is not the tiff's)
        need(problems, t[0] == "" and t[1] == "image/png" and t[3] == "貼り付けた画像" and t[2] != len(IM_FILES["paste.tiff"]),
             f"T-IM-3 {t}")
        need(problems, rows[3] == [a, b, p, t, c_] and rows[4] == rows[3], f"T-IM-4 {rows[3]} {rows[4]}")
        ds = [im_row(f"d{i}.png") for i in range(1, 6)]
        need(problems, rows[5] == rows[4] + ds, f"T-IM-6 {rows[5]}")
        need(problems, rows[6] == rows[5][1:] and rows[7] == rows[6], f"T-IM-7 {rows[6]}")
    # 4, 5 and the Finder copy: the text with the image files is not pasted; text alone is; a file not an image with
    # its icon (tiff) pastes the text, no image
    ordered(problems, lines, ['CHAT input json=""', 'CHAT input json="貼る文"', 'CHAT input json="貼る文（ファイル名）"'])
    # the message box: the text, then the images' line
    pv = find(lines, "CHAT preview ")
    want_line = "画像 9 枚: " + "、".join(f"{r[3]}（{r[4]}）" for r in (rows[7] if len(rows) == 10 else []))
    need(problems, bool(pv) and json_tail(pv[-1]).endswith("\n\n" + want_line), f"T-IM preview {pv[-1:]!r} {want_line!r}")
    # 8: one /api/attach for each, in the row's order, then the send names their ids in that order
    at = posts(c, "/api/attach")
    if len(rows) == 10:
        want = [(r[0], r[1], f"{r[2]} bytes") for r in rows[7]]
        got = [(urllib.parse.unquote(x.get("name") or ""), x.get("media"), (x.get("body") or "").split(" sha256")[0]) for x in at]
        need(problems, got == want, f"T-IM-8 attach {got}")
        need(problems, all(x.get("session") == SID and x.get("contentType") == "application/octet-stream" for x in at), "T-IM-8 attach headers")
    ps = posts(c)
    need(problems, len(ps) == 1, f"T-IM-8 posts {len(ps)}")
    if ps:
        b = json.loads(ps[0]["body"])
        need(problems, b.get("attachments") == kept_ids(c) and len(b.get("attachments", [])) == 9, f"T-IM-8 ids {b.get('attachments')}")
        want_text = (FIX / "c1-text.txt").read_text(encoding="utf-8").rstrip("\n").replace("{ROOT}", str(c.repo)).replace("この関数を説明して", "貼る文（ファイル名）")
        need(problems, b.get("text") == want_text, f"T-IM-8 text {b.get('text')!r}")
    need(problems, not posts(c, "/api/attach-remove"), "T-IM-8 an attach-remove")
    need(problems, bool(find(lines, "CHAT send ")) and find(lines, "CHAT send ")[-1].endswith(" images=9"), f"T-IM-8 {find(lines, 'CHAT send ')}")
    # 11: one's own bubble: the images' line (names and sizes, no path) and the thumbnails
    mi = find(lines, "CHAT mine ")
    need(problems, len(mi) == 1 and field(mi[0], "thumbs") == "9" and json_tail(mi[0]) == want_line, f"T-IM-11 {mi}")
    return c


@case("T-IM-8b")
def t_im_empty(problems):
    """an empty body with an image: the place alone is sent (no blank line before it), and viz's line follows it"""
    n = "t-im-empty"
    c, lines, _ = chat_run(n, prep=im_prep, steps=[{"do": "open"}, {"do": "target", "id": SID}, {"do": "imageFiles", "files": [im(n, "a.png")]},
                                                     {"do": "send"}, {"do": "wait", "state": ARRIVED}])
    ps = posts(c)
    want = (FIX / "c1-text.txt").read_text(encoding="utf-8").rstrip("\n").replace("{ROOT}", str(c.repo)).split("\n\n", 1)[1]
    need(problems, len(ps) == 1 and json.loads(ps[0]["body"]).get("text") == want, f"T-IM-8b {ps}")
    need(problems, entry_states(lines)[:2] == ["posting", "sent"], f"T-IM-8b states {entry_states(lines)}")
    # J2c: what the session gets (the fake as L6, J-spec 2.4b 1): the first line, a blank line, the place, then the
    # image's line right under it (no blank line between)
    got = []
    if transcript(c).exists():
        for l in transcript(c).read_text(encoding="utf-8").splitlines():
            m = json.loads(l).get("message", {}).get("content")
            if isinstance(m, str) and "attached: " in m:
                got.append(m.split("\n"))
    a = f"(a.png, image/png, {size_text(len(IM_FILES['a.png']))})"
    need(problems, len(got) == 1 and got[0][1].startswith("Prompt from the user, sent from CodeView's chat") and got[0][2] == ""
         and got[0][3:-2] == want.split("\n") and got[0][-2].startswith("attached: ") and got[0][-2].endswith(a)
         and got[0][-1] == "</channel>", f"T-IM-8b delivered {got}")
    return c


@case("T-IM-9")
def t_im_fail(problems):
    """the second /api/attach refused: the first taken off, nothing sent, the text and both images back"""
    n = "t-im-fail"
    c, lines, _ = chat_run(n, prep=im_prep, extra=["--attach-fail", "2"],
                           steps=[{"do": "open"}, {"do": "target", "id": SID}, {"do": "text", "s": "二枚目で断られる"},
                                  {"do": "imageFiles", "files": [im(n, "a.png"), im(n, "c.png")]},
                                  {"do": "send"}, {"do": "wait", "state": ["failed"]}, {"do": "input"}, {"do": "images"}])
    need(problems, len(posts(c, "/api/attach")) == 2 and not posts(c), f"T-IM-9 posts {len(posts(c, '/api/attach'))} {len(posts(c))}")
    rm = [json.loads(x["body"]) for x in posts(c, "/api/attach-remove")]
    need(problems, rm == [{"id": i, "sessionId": SID} for i in kept_ids(c)] and len(rm) == 1, f"T-IM-9 removed {rm} {kept_ids(c)}")
    ordered(problems, lines, ["CHAT entry id=* state=failed code=attach-409", 'CHAT input json="二枚目で断られる"'])
    rows = im_rows(lines)
    need(problems, bool(rows) and rows[-1] == [im_row("a.png"), im_row("c.png")], f"T-IM-9 images {rows[-1:]}")
    return c


@case("T-IM-10")
def t_im_old(problems):
    """a viz before L6 refuses "attachments": the image taken off, not put back; the text back; the bottom line"""
    n = "t-im-old"
    c, lines, _ = chat_run(n, mode="old-attach", prep=im_prep,
                           steps=[{"do": "open"}, {"do": "target", "id": SID}, {"do": "text", "s": "古い viz"},
                                  {"do": "imageFiles", "files": [im(n, "a.png")]},
                                  {"do": "send"}, {"do": "wait", "state": ["failed"]}, {"do": "input"}, {"do": "images"}, {"do": "reason"}])
    need(problems, len(posts(c, "/api/attach")) == 1 and len(posts(c)) == 1, "T-IM-10 posts")
    rm = [json.loads(x["body"]) for x in posts(c, "/api/attach-remove")]
    need(problems, rm == [{"id": i, "sessionId": SID} for i in kept_ids(c)] and len(rm) == 1, f"T-IM-10 removed {rm}")
    ordered(problems, lines, ["CHAT entry id=* state=failed code=old-viz-attach", 'CHAT input json="古い viz"', "CHAT images n=0 json=[]",
                              f"CHAT reason json={json.dumps(IM_REASONS['old'], ensure_ascii=False)}"])
    return c


@case("T-IM-12", "T-IM-13")
def t_im_canned(problems):
    """12: a canned line goes without the images (they stay); 13: undelivered keeps them on viz and puts them back"""
    n = "t-im-canned"
    c, lines, _ = chat_run(n, prep=im_prep, steps=[{"do": "open"}, {"do": "target", "id": SID}, {"do": "imageFiles", "files": [im(n, "a.png")]},
                                                     {"do": "canned", "n": 1}, {"do": "wait", "state": ARRIVED}, {"do": "images"}])
    ps = posts(c)
    need(problems, not posts(c, "/api/attach") and len(ps) == 1 and "attachments" not in json.loads(ps[0]["body"]), "T-IM-12 posts")
    need(problems, im_rows(lines)[-1:] == [[im_row("a.png")]], f"T-IM-12 images {im_rows(lines)[-1:]}")
    n = "t-im-undelivered"
    c, lines, _ = chat_run(n, mode="undelivered", prep=im_prep,
                           steps=[{"do": "open"}, {"do": "target", "id": SID}, {"do": "text", "s": "届かない"},
                                  {"do": "imageFiles", "files": [im(n, "a.png")]},
                                  {"do": "send"}, {"do": "wait", "state": ["undelivered"]}, {"do": "input"}, {"do": "images"}])
    need(problems, len(posts(c, "/api/attach")) == 1 and len(posts(c)) == 1 and not posts(c, "/api/attach-remove"), "T-IM-13 posts")
    ordered(problems, lines, ['CHAT input json="届かない"'])
    need(problems, im_rows(lines)[-1:] == [[im_row("a.png")]], f"T-IM-13 images {im_rows(lines)[-1:]}")
    return c


@case("T-IM-15")
def t_im_layout(problems):
    """J 2.2: the images' row over the input: 48 high when the input keeps its 28, else one line; nothing over another,
    the image button in the send row (h 200 and 300, the message box open at 300)"""
    n = "t-im-layout"
    steps = [{"do": "open"}, {"do": "target", "id": SID}, {"do": "imageFiles", "files": [im(n, "a.png"), im(n, "c.png")]},
             {"do": "drag", "by": 1000}, {"do": "layout"}, {"do": "drag", "by": -100}, {"do": "layout"}, {"do": "preview"}, {"do": "layout"}]
    c, lines, _ = chat_run(n, prep=im_prep, steps=steps)
    ls = find(lines, "CHAT layout ")
    if len(ls) != 3:
        problems.append(f"T-IM-15: {len(ls)} layout lines"); return c
    for k, (x, h, form) in enumerate(zip(ls, (200, 300, 300), ("line", "row", "row"))):
        r = rects(x)
        need(problems, float(field(x, "h")) == h, f"T-IM-15 {k} h: {x}")
        shown = {q: v for q, v in r.items() if v is not None and q not in ("label", "cannedScroll")}
        for i, a in enumerate(list(shown)):
            for b in list(shown)[i + 1:]:
                A, B = shown[a], shown[b]
                if A[0] < B[0] + B[2] and B[0] < A[0] + A[2] and A[1] < B[1] + B[3] and B[1] < A[1] + A[3]:
                    problems.append(f"T-IM-15 {k} {a} overlaps {b}: {A} {B}")
        need(problems, all(v[1] >= 36 and v[1] + v[3] <= h for v in shown.values()), f"T-IM-15 {k} outside: {x}")
        inp, row, one, btn, send = r["input"], r["images"], r["imageLine"], r["image"], r["send"]
        need(problems, inp is not None and inp[3] >= 28, f"T-IM-15 {k} input: {inp}")
        if form == "row":
            need(problems, row is not None and row[3] == 48 and one is None and inp is not None and row[1] + 48 + 4 == inp[1], f"T-IM-15 {k} row: {row} {inp}")
        else:
            need(problems, row is None and one is not None and inp is not None and one[1] + one[3] + 4 == inp[1], f"T-IM-15 {k} line: {one} {inp}")
        need(problems, btn is not None and send is not None and btn[1] == send[1] and btn[0] + btn[2] + 8 == send[0], f"T-IM-15 {k} button: {btn} {send}")
    need(problems, rects(ls[2])["box"] is not None, f"T-IM-15 the box: {ls[2]}")
    return c


@case("T-IM-16")
def t_im_mixed(problems):
    """J 2.1, 2: an image file and a file not an image copied together: the image alone is added, the text not pasted"""
    n = "t-im-mixed"
    c, lines, _ = chat_run(n, prep=im_prep, steps=[{"do": "open"}, {"do": "target", "id": SID},
                                                   {"do": "pasteFrom", "urls": [im(n, "notes.txt"), im(n, "a.png")], "string": "混ぜた文"},
                                                   {"do": "input"}, {"do": "images"}])
    need(problems, im_rows(lines)[-1:] == [[im_row("a.png")]], f"T-IM-16 images {im_rows(lines)[-1:]}")
    need(problems, find(lines, "CHAT input ") == ['CHAT input json=""'], f"T-IM-16 input {find(lines, 'CHAT input ')}")
    return c


@case("T-IM-17")
def t_im_posting(problems):
    """J2b 1: while a send posts (its /api/attach held at the gate) no image is added, by any of the three ways (the
    button, chat.attachImage, the paste; and the panel's answer): a beep and the bottom line. The send then fails: its
    text and its own image come back"""
    n = "t-im-posting"
    keys = BUILD / (n + "-keys.json")
    keys.write_text(json.dumps({"format": "jui-codeview-keys", "version": 1, "bindings": {"chat.attachImage": ["cmd+i"]}}), encoding="utf-8")
    def gate(name, so_far):
        (BUILD / n / "gate").write_text("", encoding="utf-8")
    steps = [{"do": "open"}, {"do": "target", "id": SID}, {"do": "text", "s": "送る間に足す"},
             {"do": "imageFiles", "files": [im(n, "a.png")]}, {"do": "send"},
             {"do": "imagePick"}, key("im-cmd+i", "i", 34, ["cmd"]), {"do": "imageFiles", "files": [im(n, "c.png")]},
             {"do": "pasteFrom", "png": im(n, "paste.png")}, {"do": "pasteFrom", "urls": [im(n, "c.png")]}, {"do": "reason"},
             {"do": "pause", "name": "gate"}, {"do": "wait", "state": ["failed"]}, {"do": "input"}, {"do": "images"}]
    c, lines, _ = chat_run(n, prep=im_prep, extra=["--answer-gate", "{DIR}/gate", "--attach-fail", "1"], steps=steps,
                           args=["--keys", str(keys)], on_pause=gate, env={"SHOT_PROTOCOL": "1"},
                           timing={"replyTimeoutSec": 20})          # the attach waits for the gate (made at the PAUSE)
    need(problems, [x for x in find(lines, "CHAT image ") if not x.startswith("CHAT image refused code=posting")] == []
         and len(find(lines, "CHAT image refused code=posting")) == 5, f"T-IM-17 refusals {find(lines, 'CHAT image ')}")
    ordered(problems, lines, ["CHAT entry id={ID} state=posting …", "CHAT image refused code=posting", reason_line("posting"),
                              "CHAT entry id={ID} state=failed code=attach-409", 'CHAT input json="送る間に足す"'])
    need(problems, im_rows(lines)[-1:] == [[im_row("a.png")]], f"T-IM-17 images {im_rows(lines)[-1:]}")
    need(problems, len(posts(c, "/api/attach")) == 1 and not posts(c) and not posts(c, "/api/attach-remove"), "T-IM-17 posts")
    return c


@case("T-IM-18")
def t_im_layout_low(problems):
    """J2b 4: the images' row counted in the room of the notices and of the new session's band: at the lowest height
    (200) with two notices and two images, and with the band, a notice and two images at each height from 270 to 330,
    nothing over another"""
    n = "t-im-low"
    def prep(cc):
        im_prep(cc)
        (cc.repo / "config").mkdir(exist_ok=True)
        (cc.repo / "config" / "credentials.json").write_text("{}\n", encoding="utf-8")
        cc.git("add", "-A"); cc.git("commit", "-q", "-m", "a secret")
    two = [im(n, "a.png"), im(n, "c.png")]
    c, lines, _ = chat_run(n, prep=prep, sessions=[session(SID, status="busy")],
                           steps=[{"do": "open"}, {"do": "target", "id": SID}, {"do": "file", "rel": "config/credentials.json"},
                                  {"do": "imageFiles", "files": two}, {"do": "drag", "by": 1000}, {"do": "layout"}])
    ls = find(lines, "CHAT layout ")
    if len(ls) != 1:
        problems.append(f"T-IM-18: {len(ls)} layout lines"); return c
    x = ls[0]; r = rects(x)
    need(problems, float(field(x, "h")) == 200 and json_tail(x).count("\n") == 1, f"T-IM-18 h, two notices: {x}")
    shown = {k: v for k, v in r.items() if v is not None and k not in ("label", "cannedScroll")}
    for i, a in enumerate(list(shown)):
        for b in list(shown)[i + 1:]:
            A, B = shown[a], shown[b]
            if A[0] < B[0] + B[2] and B[0] < A[0] + A[2] and A[1] < B[1] + B[3] and B[1] < A[1] + A[3]:
                problems.append(f"T-IM-18 {a} overlaps {b}: {A} {B}")
    inp = r["input"]
    need(problems, inp is not None and inp[3] >= 28 and r["notice"] is not None and (r["images"] or r["imageLine"]) is not None
         and all(v[1] >= 36 and v[1] + v[3] <= 200 for v in shown.values()), f"T-IM-18 parts: {x}")
    # the band: from 330 down to 270, one at a time (the band and the sending part, or the band alone)
    n = "t-im-low-band"
    steps = [{"do": "open"}, {"do": "target", "id": SID}, {"do": "imageFiles", "files": [im(n, "a.png"), im(n, "c.png")]},
             {"do": "drag", "by": 1000}, {"do": "drag", "by": -130}, {"do": "newSession"}, {"do": "layout"}]
    for _ in range(60):
        steps += [{"do": "drag", "by": 1}, {"do": "layout"}]
    c2, l2, _ = chat_run(n, prep=im_prep, sessions=[session(SID, status="busy")], steps=steps)     # the busy target's notice
    l2s = find(l2, "CHAT layout ")
    hs = [float(field(y, "h")) for y in l2s]
    need(problems, hs == [330.0 - i for i in range(61)], f"T-IM-18 band heights {hs}")
    seen = set()
    for y in l2s:
        h, r2 = float(field(y, "h")), rects(y)
        if field(y, "bandOnly") == "1":
            seen.add("alone")
            need(problems, all(r2[k] is None for k in ("input", "notice", "reason", "send", "image", "images", "imageLine")), f"T-IM-18 band alone {h}: {y}")
            continue
        seen.add("both")
        shown = {k: v for k, v in r2.items() if v is not None and k not in ("label", "cannedScroll")}
        band = field(y, "band")
        if band not in (None, "-"):
            shown["band"] = rect(band)
        ks = list(shown)
        for i, a in enumerate(ks):
            for b in ks[i + 1:]:
                A, B = shown[a], shown[b]
                if A[0] < B[0] + B[2] and B[0] < A[0] + A[2] and A[1] < B[1] + B[3] and B[1] < A[1] + A[3]:
                    problems.append(f"T-IM-18 band {h} {a} overlaps {b}: {A} {B}")
        need(problems, "band" in shown and r2["input"] is not None and r2["input"][3] >= 28 and r2["notice"] is not None
             and (r2["images"] or r2["imageLine"]) is not None and all(v[1] + v[3] <= h for v in shown.values()), f"T-IM-18 band {h}: {y}")
    need(problems, seen == {"alone", "both"}, f"T-IM-18 band forms {seen}")
    return c2


@case("T-IM-19")
def t_im_unknown(problems):
    """J 2.3, 3-4: a send whose result is unknown keeps its images on viz (viz may have taken them): no attach-remove"""
    n = "t-im-unknown"
    c, lines, _ = chat_run(n, mode="unknown", prep=im_prep,
                           steps=[{"do": "open"}, {"do": "target", "id": SID}, {"do": "text", "s": "分からない"},
                                  {"do": "imageFiles", "files": [im(n, "a.png")]}, {"do": "send"}, {"do": "wait", "state": ["unknown"]}])
    need(problems, len(posts(c, "/api/attach")) == 1 and len(posts(c)) == 1 and not posts(c, "/api/attach-remove"),
         f"T-IM-19 posts {len(posts(c, '/api/attach'))} {len(posts(c))} {len(posts(c, '/api/attach-remove'))}")
    ordered(problems, lines, ["CHAT entry id={ID} state=unknown …"])
    return c


@case("T-IM-20")
def t_im_old_viz(problems):
    """J 2.3, 4: a 400 that is not the four keys' line (a viz before 12 section 6: "unknown source") is not
    old-viz-attach: the send fails as old-viz, its image taken off viz and put back into the input with the text"""
    n = "t-im-old-viz"
    c, lines, _ = chat_run(n, mode="old-viz", prep=im_prep,
                           steps=[{"do": "open"}, {"do": "target", "id": SID}, {"do": "text", "s": "とても古い viz"},
                                  {"do": "imageFiles", "files": [im(n, "a.png")]}, {"do": "send"}, {"do": "wait", "state": ["failed"]},
                                  {"do": "input"}, {"do": "images"}, {"do": "reason"}])
    need(problems, len(posts(c, "/api/attach")) == 1 and len(posts(c)) == 1, "T-IM-20 posts")
    rm = [json.loads(x["body"]) for x in posts(c, "/api/attach-remove")]
    need(problems, rm == [{"id": i, "sessionId": SID} for i in kept_ids(c)] and len(rm) == 1, f"T-IM-20 removed {rm}")
    ordered(problems, lines, ["CHAT entry id={ID} state=failed code=old-viz", 'CHAT input json="とても古い viz"'])
    need(problems, im_rows(lines)[-1:] == [[im_row("a.png")]], f"T-IM-20 images {im_rows(lines)[-1:]}")
    need(problems, reason_line("old") not in lines, "T-IM-20 the old viz's bottom line")
    return c


@case("T-IM-21")
def t_im_kinds(problems):
    """J2b 2, 3: the kind is the bytes': a JPEG named photo.png is added as a JPEG and sent as photo.jpg; a PDF named
    doc.png is refused; a .jpe (a JPEG) pasted as a file is added and sent as e.jpg. The row and the bubble keep the
    names; viz (the fake, as viz) keeps both as .jpg"""
    n = "t-im-kinds"
    c, lines, _ = chat_run(n, prep=im_prep,
                           steps=[{"do": "open"}, {"do": "target", "id": SID},
                                  {"do": "imageFiles", "files": [im(n, "photo.png")]},
                                  {"do": "imageFiles", "files": [im(n, "doc.png")]}, {"do": "reason"},
                                  {"do": "pasteFrom", "urls": [im(n, "e.jpe")], "string": "貼らない文"}, {"do": "input"}, {"do": "images"},
                                  {"do": "send"}, {"do": "wait", "state": ARRIVED}, {"do": "mineImages"}])
    j = "image/jpeg"
    p, e = im_row("photo.png", media=j), im_row("e.jpe", media=j)
    need(problems, im_rows(lines) == [[p], [p, e], [p, e], []], f"T-IM-21 rows {im_rows(lines)}")
    ordered(problems, lines, ["CHAT image refused code=image-unreadable", reason_line("doc"), 'CHAT input json=""'])
    at = [(urllib.parse.unquote(x.get("name") or ""), x.get("media")) for x in posts(c, "/api/attach")]
    need(problems, at == [("photo.jpg", j), ("e.jpg", j)], f"T-IM-21 attach {at}")
    kept = [(r["name"], r["media"], r["ext"]) for r in RA.requests(c) if "kept" in r]
    need(problems, kept == [("photo.jpg", j, "jpg"), ("e.jpg", j, "jpg")], f"T-IM-21 kept {kept}")
    mi = find(lines, "CHAT mine ")
    want = "画像 2 枚: " + "、".join(f"{r[3]}（{r[4]}）" for r in (p, e))
    need(problems, len(mi) == 1 and json_tail(mi[0]) == want, f"T-IM-21 bubble {mi}")
    return c


@case("T-IM-22")
def t_im_not_regular(problems):
    """J2b 6: a file that is not a regular one (a link to a device) is not read: 画像として読めません"""
    n = "t-im-device"
    c, lines, _ = chat_run(n, prep=im_prep, steps=[{"do": "open"}, {"do": "target", "id": SID},
                                                   {"do": "imageFiles", "files": [im(n, "zero.png")]}, {"do": "reason"}, {"do": "images"}])
    need(problems, find(lines, "CHAT image refused ") == ["CHAT image refused code=image-unreadable"] and reason_line("zero") in lines
         and im_rows(lines) == [[]], f"T-IM-22 {find(lines, 'CHAT image refused ')} {find(lines, 'CHAT reason ')} {im_rows(lines)}")
    return c


@case("T-IM-23")
def t_im_missing(problems):
    """J2c: viz answers 404 "no such attachment" (it no longer keeps the files): failed with its own words, not an
    old viz; the text and the image back in the input. A 404 of another line (no route: a viz before 12) stays old-viz"""
    n = "t-im-missing"
    c, lines, _ = chat_run(n, mode="attach-gone", prep=im_prep,
                           steps=[{"do": "open"}, {"do": "target", "id": SID}, {"do": "text", "s": "持っていない"},
                                  {"do": "imageFiles", "files": [im(n, "a.png")]}, {"do": "send"}, {"do": "wait", "state": ["failed"]},
                                  {"do": "input"}, {"do": "images"}, {"do": "mineText"}])
    need(problems, len(posts(c, "/api/attach")) == 1 and len(posts(c)) == 1, "T-IM-23 posts")
    rm = [json.loads(x["body"]) for x in posts(c, "/api/attach-remove")]
    need(problems, rm == [{"id": i, "sessionId": SID} for i in kept_ids(c)] and len(rm) == 1, f"T-IM-23 removed {rm}")
    ordered(problems, lines, ["CHAT entry id={ID} state=failed code=attach-missing", 'CHAT input json="持っていない"'])
    need(problems, im_rows(lines)[-1:] == [[im_row("a.png")]], f"T-IM-23 images {im_rows(lines)[-1:]}")
    mt = find(lines, "CHAT mineText ")
    need(problems, len(mt) == 1 and "\nviz が画像を持っていない。もう一度送る。" in json_tail(mt[0]), f"T-IM-23 the bubble {mt}")
    n = "t-im-missing-route"
    c2, l2, _ = chat_run(n, mode="s404-route", prep=im_prep,
                         steps=[{"do": "open"}, {"do": "target", "id": SID}, {"do": "text", "s": "経路が無い"},
                                {"do": "imageFiles", "files": [im(n, "a.png")]}, {"do": "send"}, {"do": "wait", "state": ["failed"]},
                                {"do": "images"}])
    ordered(problems, l2, ["CHAT entry id={ID} state=failed code=old-viz"])
    need(problems, im_rows(l2)[-1:] == [[im_row("a.png")]], f"T-IM-23 route images {im_rows(l2)[-1:]}")
    return c


@case("T-IM-24")
def t_im_copy(problems):
    """J2g: a copy from one's own bubble with images (the menu's コピー, ⌘C as the scenario gives it, and what copy:
    writes as plain text) is its text without U+FFFC, the attachment character each thumbnail is drawn with. J2i: the
    rich types copy: writes are AppKit's (RTF, RTFD); two parts selected at once are joined by LF, as AppKit's own copy:
    joins them (its plain text set beside ours); the named pasteboard is put away at the steps' end"""
    n = "t-im-copy"
    # J2i: two parts of the bubble (UTF-16 offsets: every character here is in the BMP): the body, and the thumbnails'
    # line through the attached line ("00:00": the time's width)
    head, body = "00:00  あなた → 会員登録の修正\n", "この 2 枚を見て"
    imline, seg2 = "画像 2 枚: a.png（157 B）、c.png（96 B）\n", "\ufffc \ufffc \n添えた情報: repo"
    r1, r2 = [len(head), len(body)], [len(head) + len(body) + 1 + len(imline), len(seg2)]
    c, lines, _ = chat_run(n, prep=im_prep,
                           steps=[{"do": "open"}, {"do": "target", "id": SID}, {"do": "text", "s": body},
                                  {"do": "imageFiles", "files": [im(n, "a.png"), im(n, "c.png")]}, {"do": "send"},
                                  {"do": "wait", "state": ARRIVED}, {"do": "namedPasteboard"}, {"do": "mineText"},
                                  {"do": "selectReply", "mine": True, "loc": 0, "len": 100000},
                                  {"do": "linkMenu", "mine": True, "n": -1}, {"do": "menuPick", "title": "コピー"},
                                  {"do": "focusTo", "which": "mine"}, {"do": "select", "loc": 0, "len": 100000},
                                  key("im24-cmd+c", "c", 8, ["cmd"]), {"do": "bubbleWrite"},
                                  {"do": "selectRanges", "mine": True, "ranges": [r1, r2]},
                                  {"do": "linkMenu", "mine": True, "n": -1}, {"do": "menuPick", "title": "コピー"},
                                  {"do": "bubbleWrite"}])
    mt = [json_tail(x) for x in find(lines, "CHAT mineText ")]
    whole = mt[0] if mt else ""
    # the bubble does draw the two thumbnails with U+FFFC (else the case would show nothing)
    need(problems, whole.count("\ufffc") == 2 and "この 2 枚を見て\n画像 2 枚: a.png" in whole, f"T-IM-24 the bubble {mt}")
    need(problems, all(ord(x) < 0x10000 for x in whole) and whole[r1[0]:sum(r1)] == body and whole[r2[0]:sum(r2)] == seg2,
         f"T-IM-24 the two parts {whole[r1[0]:sum(r1)]!r} {whole[r2[0]:sum(r2)]!r}")
    want, two = whole.replace("\ufffc", ""), body + "\n" + seg2.replace("\ufffc", "")
    got = {"menu": [json_tail(x, "named") for x in find(lines, "CHAT pasteboard selection ")],
           "cmd+c": [json_tail(x, "named") for x in find(lines, "CHAT pasteboard edit ")],
           "copy:": [json_tail(x, "plain") for x in find(lines, "CHAT bubblewrite ok=1 ")]}
    for k, v in got.items():
        need(problems, v == ([want] if k == "cmd+c" else [want, two]), f"T-IM-24 {k} {v!r} want {want!r} {two!r}")
    need(problems, find(lines, "CHAT ranges ") == ["CHAT ranges n=2"], f"T-IM-24 ranges {find(lines, 'CHAT ranges ')}")
    # J2i: AppKit's own plain text (super's) is the same but for U+FFFC: one part, and two joined by LF
    ak = [json_tail(x, "plain") for x in find(lines, "CHAT bubbleappkit ok=1 ")]
    need(problems, ak == [whole, body + "\n" + seg2], f"T-IM-24 AppKit's {ak!r}")
    # J2i: the rich types are AppKit's: RTF and RTFD are written, and neither is the plain text
    for x in find(lines, "CHAT bubblewrite "):
        ts = json.loads(x[x.index(" types=") + 7:x.index(" rtf=")])
        need(problems, {"public.rtf", "com.apple.flat-rtfd", "public.utf8-plain-text"} <= set(ts)
             and field(x, "rtf") == '"{\\\\rtf"' and field(x, "rtfd") == '"rtfd"', f"T-IM-24 rich {x[:300]}")
    # J2i: the named pasteboard put away once, after its last use
    rel = [k for k, x in enumerate(lines) if x == "CHAT named pasteboard released"]
    last = max([k for k, x in enumerate(lines) if x.startswith(("CHAT pasteboard ", "CHAT bubblewrite ", "CHAT bubbleappkit "))], default=-1)
    need(problems, len(rel) == 1 and rel[0] > last >= 0, f"T-IM-24 released {rel} after {last}")
    return c


@case("T-IM-14")
def t_im_general(problems):
    """J 2.5: the tests never name the general pasteboard; the viewer reads it in the input's paste only (and writes it
    in chatCopy only)"""
    g = "NSPasteboard" + ".general"
    for p in (ROOT / "Sources" / "ChatScenario.swift", ROOT / "tools" / "run-chat.py"):
        need(problems, g not in p.read_text(encoding="utf-8"), f"T-IM-14 {p.name} names it")
    hits = [f"{p.name}:{i}" for p in sorted((ROOT / "Sources").glob("Chat*.swift"))
            for i, l in enumerate(p.read_text(encoding="utf-8").splitlines(), 1) if g in l]
    need(problems, len(hits) == 2, f"T-IM-14 {hits}")
    return None

# --- stills (8.7) ---

# --- the cases: T-FO (03 15.7 (I13): following the chat target's session, ⇧O) ---

FO_LONG, FO_OTHER, FO_FRESH, FO_LOG = "web/src/follow/Long.ts", "web/src/follow/Other.ts", "web/src/follow/Fresh.ts", "web/src/follow/build.log"
FO_SECRET = "web/.env.local"
FO_NAME = "会員登録の修正"
FO_HEAD = "追っている: " + FO_NAME
FO_STOP_FPS = "追うのを止めました · ⇧O でまた追う"
FO_STOP = "追うのを止めました"
FO_ENDED = "セッションが終わったので、追うのを止めました"
FO_CHIP_FPS = "追っている間は場所を添えません（⇧Y で足せます）"
FO_CHIP = "追っている間は場所を添えません"
FO_B = "cvtest000002"
FO_O = {"do": "key", "ch": "O", "code": 31, "mods": ["shift"]}


def fo_key(name: str, ch: str, code: int, mods: list | None = None) -> dict:
    return {"do": "key", "name": name, "ch": ch, "code": code, "mods": mods or []}


def fo_o(name: str) -> list:
    """⇧O through the window with the focus in the code (in the chat's input it is an O), then the start's read done"""
    return [{"do": "focusTo", "which": "editor"}, {**FO_O, "name": name}, {"do": "foWait"}]


def fo_st(tag: str) -> dict:
    return {"do": "foState", "tag": tag}


def fo_lines(n: int, changed: set, mark: str) -> str:
    return "".join((f"export const v{i} = {i} + {mark};\n" if i in changed else f"export const v{i} = {i};\n") for i in range(1, n + 1))


def fo_edit(c, path, to: Path | None = None, later: float = 0, sid: str = SID, cwd: Path | None = None) -> None:
    """one rewrite as the session's transcript (or a subagent's) records it: the Edit tool's result, which
    scanTranscripts counts as the AI's change; later: its time that many seconds after now; sid, cwd: the session and
    its folder (I13w: a worktree's session's transcript)"""
    ts = (datetime.now(timezone.utc) + timedelta(seconds=later)).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"
    rec = {"type": "user", "sessionId": sid, "timestamp": ts, "cwd": str(cwd or c.repo),
           "message": {"role": "user", "content": [{"type": "tool_result", "tool_use_id": "toolu_fo", "content": "updated"}]},
           "toolUseResult": {"filePath": str(path), "oldString": "a", "newString": "b",
                             "structuredPatch": [{"oldStart": 1, "oldLines": 1, "newStart": 1, "newLines": 1, "lines": ["-a", "+b"]}]}}
    append_records(to or transcript(c, sid, cwd), [json.dumps(rec, ensure_ascii=False)])


class FoRepo:
    """the case's repository with the follow's files: Long.ts (400 lines; every 10th changed in the working tree, so
    its diff is 40 hunks), Other.ts (40 lines), *.log ignored; a link to the repository (link) and, in it, a link to a
    folder outside it (web/src/outlink, as c30link makes one); project B, a copy in a repository of its own"""
    def __init__(self, c):
        self.c = c
        self.long = set(range(10, 401, 10))
        self.other: set = set()
        self.n = 0
        (c.repo / "web" / "src" / "follow").mkdir(parents=True)
        (c.repo / FO_LONG).write_text(fo_lines(400, set(), ""), encoding="utf-8")
        (c.repo / FO_OTHER).write_text(fo_lines(40, set(), ""), encoding="utf-8")
        (c.repo / ".gitignore").write_text("*.log\n", encoding="utf-8")
        c.git("add", "-A"); c.git("commit", "-q", "-m", "follow files")
        self.write_long()
        (c.dir / "outside").mkdir()
        (c.dir / "outside" / "Outside.ts").write_text("export const outside = 1;\n", encoding="utf-8")
        (c.repo / "web" / "src" / "outlink").symlink_to(c.dir / "outside", target_is_directory=True)
        (c.dir / "link").symlink_to(c.repo, target_is_directory=True)
        self.b = c.dir / "b-repo"
        shutil.copytree(c.repo, self.b, ignore=shutil.ignore_patterns(".git", "outlink"))
        c.git("init", "-q", "-b", "main", cwd=self.b)
        c.git("add", "-A", cwd=self.b); c.git("commit", "-q", "-m", "b", cwd=self.b)

    def write_long(self):
        self.n += 1
        (self.c.repo / FO_LONG).write_text(fo_lines(400, self.long, str(1000 + self.n)), encoding="utf-8")

    def write_other(self):
        self.n += 1
        (self.c.repo / FO_OTHER).write_text(fo_lines(40, self.other, str(1000 + self.n)), encoding="utf-8")

    def long_line(self, n: int, on: bool = True, to=None, later: float = 0):
        """Long.ts with line n changed (on) or put back (not on), and the session's record of it (to: a subagent's;
        later: its time after now)"""
        (self.long.add if on else self.long.discard)(n)
        self.write_long(); fo_edit(self.c, self.c.repo / FO_LONG, to, later)

    def other_line(self, n: int, path=None, to=None):
        self.other.add(n)
        self.write_other(); fo_edit(self.c, path or (self.c.repo / FO_OTHER), to)


def fo_projects(c, r: FoRepo) -> list:
    return [{"id": PROJECT, "name": "cv-actions/", "displayRoot": str(c.repo), "jsonui": True, "order": 0},
            {"id": FO_B, "name": "b-repo/", "displayRoot": str(r.b), "jsonui": True, "order": 1}]


def fo_run(name: str, steps: list, pauses, keys: bool = True, sessions=None, projects=None, first=None,
           start: str | None = None) -> tuple[list[str], "RA.Ctx", FoRepo]:
    """T-FO's run: the repository above, the fake viz (sessions: SID and SID2 in project A), keys.json with the preset
    fps (keys) or the classic default; pauses(c, r, name) acts at each PAUSE; first(c, r): the transcript before the
    start; start: the project it starts in (I13w-b; A when None)"""
    c = prepare(name)
    r = FoRepo(c)
    if first:
        first(c, r)
    snap = snapshot(c, sessions(c, r) if sessions else [session(SID), session(SID2)], (projects or fo_projects)(c, r))
    config(c, "VCHAT", steps, timing=TIMING)
    args = []
    if keys:
        k = c.dir / "keys.json"
        k.write_text(json.dumps({"format": "jui-codeview-keys", "version": 1, "preset": "fps"}) + "\n", encoding="utf-8")
        args = ["--keys", str(k)]
    if start:
        args += ["--project", start]
    c.fo_fake = [start_fake(c, "ok", snap)]      # later-a A6: a pause may stop it (by its own Popen)
    try:
        lines, _ = run_app(c, "VCHAT", args, project=start is None, on_pause=lambda n, so_far: pauses(c, r, n.strip(), snap),
                           extra_env={"SHOT_PROTOCOL": "1"})
    finally:
        RA.stop(c.fo_fake[0])
    return lines, c, r


def fo_states(lines: list[str]) -> dict:
    """FOLLOW state lines by their tag: key=value, the quoted values read as JSON"""
    out = {}
    for x in find(lines, "FOLLOW state "):
        s, i, d = x[len("FOLLOW state "):], 0, {}
        while i < len(s):
            j = s.index("=", i)
            k = s[i:j]
            if s[j + 1:j + 2] == '"':
                v, e = json.JSONDecoder().raw_decode(s, j + 1)
            else:
                e = s.find(" ", j + 1)
                e = len(s) if e < 0 else e
                v = s[j + 1:e]
            d[k] = v
            i = e + 1
        out[d.get("tag", "")] = d
    return out


def fo_want(problems: list[str], st: dict, tag: str, **kv) -> None:
    s = st.get(tag)
    if s is None:
        problems.append(f"T-FO {tag}: no state line"); return
    for k, v in kv.items():
        if str(s.get(k)) != str(v):
            problems.append(f"T-FO {tag} {k}={s.get(k)!r}, not {v!r}")


@case("T-FO-1", "T-FO-2", "T-FO-3", "T-FO-4", "T-FO-5", "T-FO-6", "T-FO-8", "T-FO-9", "T-FO-10")
def fo_main(problems):
    tick, adv = {"do": "foTick"}, (lambda s: {"do": "foAdvance", "s": s})
    pause = lambda n: {"do": "pause", "name": n}
    steps = [{"do": "foSetup"}, {"do": "open"}, {"do": "target", "id": SID}, {"do": "foOpen", "rel": "README.md"}, fo_st("m0"),
             # 1: the start: the last file the session rewrote in this project (not the secret-looking one after it)
             *fo_o("fo-start"), fo_st("m1"),
             # 2: the same file rewritten: rebuilt where it is. A line at the top (the selection on the next one), the
             # top of the page, a deleted line at the top, a hunk's header at the top; then a caret on a line the
             # rebuild drops (the caret goes to the kept line's start, the page does not move)
             {"do": "foScrollTo", "line": 200, "off": 0}, {"do": "foCaret", "line": 201, "col": 3, "len": 5}, fo_st("m2"),
             pause("same1"), tick, fo_st("m3"),
             {"do": "foScrollTo", "line": 0}, fo_st("m4"), pause("same2"), tick, fo_st("m5"),
             {"do": "foTopLine", "kind": "del", "line": 300}, fo_st("m6"), pause("same3"), tick, fo_st("m7"),
             {"do": "foTopLine", "kind": "hunk", "line": 350}, fo_st("m8"), pause("same4"), tick, fo_st("m9"),
             {"do": "foScrollTo", "line": 150, "off": 0}, {"do": "foCaret", "line": 203, "col": 2}, fo_st("m10"),
             pause("same5"), tick, fo_st("m11"),
             # 3: another file: at once with no look; after a wheel turn it waits 3 s; with the left button held it
             # waits until 3 s after the release; after a key AppKit had (PageDown) it waits
             pause("other1"), tick, fo_st("m12"),
             {"do": "foWheel", "at": "code"}, pause("other2"), tick, fo_st("m13"), adv(2.9), fo_st("m14"), adv(0.2), fo_st("m15"),
             {"do": "foPress", "at": "code", "hold": True}, {"do": "foPressed", "n": 1}, pause("other3"), tick, adv(5), fo_st("m16"),
             {"do": "foPressed", "n": 0}, {"do": "foRelease"}, adv(2.9), fo_st("m17"), adv(0.2), fo_st("m18"),
             {"do": "focusTo", "which": "editor"}, fo_key("fo-pagedown", "", 121), pause("other4"), tick, fo_st("m19"),
             adv(3.1), fo_st("m20"),
             # 4: a subagent's transcript made after the start, and a workflow run's
             pause("agent1"), tick, fo_st("m21"), pause("agent2"), tick, fo_st("m22"),
             # 5: outside the project (through a link in it to a folder outside), then a worktree's file: one note; a
             # path through a link to the repository opens; a secret-looking file and an ignored one: notes; a file git
             # does not track opens as it is
             pause("out1"), tick, fo_st("m23"), {"do": "foPress", "at": "code"}, fo_st("m24"), pause("out2"), tick, fo_st("m25"),
             adv(3.1), pause("link1"), tick, fo_st("m26"), pause("secret1"), tick, fo_st("m27"),
             pause("fresh1"), tick, fo_st("m28"), pause("log1"), tick, fo_st("m29"),
             # 9: the send carries the repository's line only
             {"do": "text", "s": "これを見て"}, {"do": "build"},
             # 6: what does not stop it: the chat's input and send, chat.addPlace, a press and a wheel on the code, a
             # press on the follow tab's ×, on the band, in the chat
             {"do": "focusTo", "which": "input"}, fo_key("fo-a", "a", 0), fo_key("fo-return", "\r", 36),
             {"do": "focusTo", "which": "editor"}, fo_key("fo-Y", "Y", 16, ["shift"]),
             {"do": "foPress", "at": "code"}, {"do": "foWheel", "at": "code"}, {"do": "foPress", "at": "tabClose"},
             {"do": "foPress", "at": "band"}, {"do": "foPress", "at": "chat"}, fo_st("m30"),
             # 6 with I12: chat.wheel's cards up (⇧V held), a click on a card (chat.wheel takes it), ⇧V let go
             {"do": "wheelAt"}, *wh_press("fo-wh"), {"do": "wheelClick", "name": "fo-wh-card", "on": "card", "card": 1},
             *wh_let_go("fo-wh-up"), fo_st("m30w"),
             # 6: what stops it: w (a page's key), then 10: the tab is an ordinary one (⇧W opens a tab of its own)
             fo_key("fo-w", "w", 13), fo_st("m31"), fo_key("fo-W", "W", 13, ["shift"]), adv(0.2), fo_st("m32"),
             pause("again1"), *fo_o("fo-again1"), fo_st("m33"), {"do": "foPress", "at": "nav"}, fo_st("m34"),
             *fo_o("fo-again2"), {"do": "foPress", "at": "jump"}, fo_st("m35"),
             *fo_o("fo-again3"), {"do": "target", "id": SID2}, fo_st("m36"), {"do": "target", "id": SID},
             # (Long rewritten first: its page has no tab, so the start opens it in a follow tab of its own; a page
             # with a tab is shown there and the mark does not move, I13b)
             pause("again4"), *fo_o("fo-again4"), fo_st("m37a"), fo_key("fo-cmdw", "w", 13, ["cmd"]), fo_st("m37"),
             pause("again2"), *fo_o("fo-again5"), fo_st("m38a"), pause("ended1"), {"do": "foViz"}, fo_st("m38"),
             pause("ended2"), {"do": "foViz"},
             *fo_o("fo-again6"), {"do": "project", "id": FO_B}, fo_st("m39"), {"do": "project", "id": PROJECT},
             *fo_o("fo-again7"), {"do": "foOpen", "rel": "README.md"}, fo_st("m40"),
             # 8: in the back nothing is read; in front again, at once. 7: the chat closed, it goes on
             *fo_o("fo-again8"), fo_st("m41"), {"do": "foFront", "on": 0}, pause("bg1"), tick, fo_st("m42"),
             {"do": "foFront", "on": 1}, fo_st("m43"), {"do": "close"}, fo_st("m44"), pause("bg2"), tick, fo_st("m45"),
             # later-c C4: a git diff opened as the git list opens it keeps the working tree's own first line
             {"do": "foGitOpen", "rel": FO_LONG}, fo_st("m46")]

    def first(c, r):
        fo_edit(c, c.repo / FO_OTHER)
        fo_edit(c, c.repo / FO_LONG)
        fo_edit(c, c.repo / ".env")                      # secret-looking: the start does not open it

    def pauses(c, r, n, snap):
        agent = transcript(c, SID).with_suffix("") / "subagents"
        act = {
            "same1": lambda: r.long_line(5), "same2": lambda: r.long_line(1), "same3": lambda: r.long_line(15),
            "same4": lambda: r.long_line(25), "same5": lambda: r.long_line(200, on=False),
            "other1": lambda: r.other_line(5), "other2": lambda: r.long_line(45), "other3": lambda: r.other_line(15),
            "other4": lambda: r.long_line(55),
            "agent1": lambda: r.other_line(25, to=agent / "agent-a1.jsonl"),
            "agent2": lambda: r.long_line(65, to=agent / "workflows" / "w1" / "agent-b1.jsonl"),
            "out1": lambda: fo_edit(c, c.repo / "web" / "src" / "outlink" / "Outside.ts"),
            "out2": lambda: fo_edit(c, c.wt / "web" / "src" / "RegisterViewModel.ts"),
            "link1": lambda: r.other_line(35, path=c.dir / "link" / FO_OTHER),
            "secret1": lambda: ((c.repo / FO_SECRET).write_text("X=1\n", encoding="utf-8"), fo_edit(c, c.repo / FO_SECRET)),
            "fresh1": lambda: ((c.repo / FO_FRESH).write_text("export const fresh = 1;\n", encoding="utf-8"), fo_edit(c, c.repo / FO_FRESH)),
            "log1": lambda: ((c.repo / FO_LOG).write_text("log\n", encoding="utf-8"), fo_edit(c, c.repo / FO_LOG)),
            "again1": lambda: r.other_line(6), "again2": lambda: r.other_line(7), "again4": lambda: r.long_line(85),
            "ended1": lambda: set_status(snap, SID, "ended"), "ended2": lambda: set_status(snap, SID, "idle"),
            "bg1": lambda: r.long_line(75), "bg2": lambda: r.other_line(8),
        }
        act[n]()

    lines, c, r = fo_run("fo-main", steps, pauses, first=first)
    st = fo_states(lines)
    w = lambda tag, **kv: fo_want(problems, st, tag, **kv)
    d0 = st.get("m0", {})
    back, tabs = int(d0.get("back", "0")), int(d0.get("tabs", "0"))
    L, O, F = "diff|" + FO_LONG, "diff|" + FO_OTHER, "file|" + FO_FRESH
    # 1
    w("m0", on=0, head="", page="file|README.md")
    w("m1", on=1, head=FO_HEAD, note="", front=1, followTab=L, page=L, view="top", back=back + 1, tabs=tabs + 1, opens=1,
      first="作業ツリーの git の差分 — 追っている「会員登録の修正」が書き換えたファイル（ほかの編集も含む）")
    # later-c C4: not the follow's: the working tree's own line
    w("m46", page=L, first="作業ツリー（git、セッションなし）— シェルでの編集もここに出ます")
    need(problems, find(lines, "FOLLOW read n=1 ")[:1] == ["FOLLOW read n=1 start=1 edits=3 verdict=open:" + FO_LONG + ":git stat=0"],
         f"T-FO 1 the start's read {find(lines, 'FOLLOW read n=1 ')}")
    # 2
    w("m2", view="200@0", caret="201:3-201:8")
    w("m3", page=L, view="200@0", caret="201:3-201:8", rebuilds=1, opens=1, back=back + 1, tabs=tabs + 1,
      first="作業ツリーの git の差分 — 追っている「会員登録の修正」が書き換えたファイル（ほかの編集も含む）")   # later-c C4: kept on a rebuild (keep: true)
    need(problems, st.get("m3", {}).get("sha") != st.get("m2", {}).get("sha"), "T-FO 2 m3: not rebuilt")
    w("m4", view="top"); w("m5", view="top", rebuilds=2)
    need(problems, st.get("m5", {}).get("sha") != st.get("m4", {}).get("sha"), "T-FO 2 m5: not rebuilt")
    for a, b, fl in (("m6", "m7", "300"), ("m8", "m9", "347")):
        v = st.get(a, {}).get("view", "")
        need(problems, v.split("@")[0] == fl and v.split("@")[-1] not in ("0", ""), f"T-FO 2 {a}: the kept line {v}, not {fl} below the top")
        w(b, view=v)
    need(problems, find(lines, "FOLLOW topline ") and all(x.split()[2] in ("kind=del", "kind=hunk") for x in find(lines, "FOLLOW topline ")),
         f"T-FO 2 toplines {find(lines, 'FOLLOW topline ')}")
    w("m10", view="150@0", caret="203:2")
    w("m11", view="150@0", caret="150:0", rebuilds=5)
    # 3
    w("m12", page=O, followTab=O, front=1, view="top", head=FO_HEAD, opens=2, back=back + 1, tabs=tabs + 1)
    w("m13", page=O, head=FO_HEAD + " · 次: Long.ts", next=FO_LONG); w("m14", page=O)
    w("m15", page=L, head=FO_HEAD, next="-", opens=3)
    w("m16", page=L, head=FO_HEAD + " · 次: Other.ts"); w("m17", page=L); w("m18", page=O, head=FO_HEAD, opens=4)
    w("m19", page=O, head=FO_HEAD + " · 次: Long.ts"); w("m20", page=L, opens=5)
    need(problems, find(lines, "FOLLOW wheel hit=codeText class=look") and find(lines, "FOLLOW key passed class=look"),
         "T-FO 3: the wheel or PageDown not a look")
    # 4
    w("m21", page=O, opens=6); w("m22", page=L, opens=7)
    # 5
    out = f"{FO_NAME} が {c.repo / 'web/src/outlink/Outside.ts'} を書き換えました（このプロジェクトの外）"
    w("m23", page=L, note=out); w("m24", note=""); w("m25", page=L, note="")
    w("m26", page=O, opens=8)
    w("m27", page=O, note=f"{FO_NAME} が .env.local を書き換えました（秘密の値がありそうなファイルなので開きません）")
    w("m28", page=F, followTab=F, opens=9)
    w("m29", page=F, note=f"{FO_NAME} が build.log を書き換えました（git で無視しているファイルなので開きません）", chip=FO_CHIP_FPS,
      back=back + 1, tabs=tabs + 1)
    verdicts = [field(x, "verdict") for x in find(lines, "FOLLOW read ") if field(x, "start") == "0"]
    need(problems, verdicts[11:17] == ["outside", "outside", "open:" + FO_OTHER + ":git", "secret:" + FO_SECRET, "open:" + FO_FRESH + ":file",
                                       "ignored:" + FO_LOG], f"T-FO 5 verdicts {verdicts[11:17]}")
    # 9
    tx = [json_tail(x) for x in find(lines, "CHAT text ")]
    need(problems, tx[:1] == [f"これを見て\n\nCodeView で選んでいる場所:\n- リポジトリ: {c.repo}"], f"T-FO 9 the send's text {tx[:1]}")
    # 6: not stopped, then stopped
    w("m30", on=1, front=1, followTab=F)
    w("m30w", on=1, front=1, followTab=F, note="")
    need(problems, find(lines, "FOLLOW press kind=leftDown hit=wheelCard class=none"), "T-FO 6: a click on chat.wheel's card")
    need(problems, find(lines, "FOLLOW press kind=leftDown hit=tabClose class=none") and find(lines, "FOLLOW press kind=leftDown hit=band class=none")
         and find(lines, "FOLLOW press kind=leftDown hit=chat class=none"), "T-FO 6: the presses that do nothing")
    w("m31", on=0, note=FO_STOP_FPS, followTab="-", head="")
    need(problems, st.get("m31", {}).get("chip") not in ("", FO_CHIP_FPS), f"T-FO 9: the chip after the stop {st.get('m31', {}).get('chip')!r}")
    # 10
    t31 = int(st.get("m31", {}).get("tabs", "0"))
    w("m32", on=0, tabs=t31 + 1)
    need(problems, st.get("m32", {}).get("page") != F, "T-FO 10: ⇧W used the follow's old tab")
    w("m33", on=1, page=O, followTab=O)
    w("m34", on=0, note=FO_STOP_FPS); w("m35", on=0, note=FO_STOP_FPS); w("m36", on=0, note=FO_STOP_FPS)
    t37 = int(st.get("m37a", {}).get("tabs", "0"))
    w("m37a", on=1, front=1); w("m37", on=0, note="", tabs=t37 - 1)
    w("m38a", on=1); w("m38", on=0, note=FO_ENDED)
    w("m39", on=0, note="", head="")
    w("m40", on=0, note=FO_STOP_FPS, page="file|README.md")
    # 8, 7
    w("m41", on=1, page=O)
    need(problems, "FOLLOW tick back" in lines, "T-FO 8: a read in the back")
    w("m42", on=1, page=O); w("m43", on=1, page=L); w("m44", on=1); w("m45", on=1, page=O)
    stops = [field(x, "why") for x in find(lines, "FOLLOW stop ")]
    # (the last: later-c C4's git diff opened at the end, m46, a page shown by the user's move)
    need(problems, stops == ["user", "user", "user", "user", "quiet", "ended", "quiet", "user", "user"], f"T-FO 6 stops {stops}")


@case("T-FO-7")
def fo_default(problems):
    # 7: the default target (not picked) followed; viz read again with a second session (no default any more): it
    # goes on and opens the next rewrite; the chat closed, it goes on
    steps = [{"do": "foSetup"}, {"do": "open"}, {"do": "targetNow"}, *fo_o("fo-d"), fo_st("d1"),
             {"do": "pause", "name": "two"}, {"do": "foViz"}, {"do": "targetNow"}, fo_st("d2"),
             {"do": "pause", "name": "o1"}, {"do": "foTick"}, fo_st("d3"), {"do": "close"}, fo_st("d4"),
             {"do": "pause", "name": "l1"}, {"do": "foTick"}, fo_st("d5")]

    def first(c, r):
        fo_edit(c, c.repo / FO_LONG)

    def pauses(c, r, n, snap):
        if n == "two":
            j = json.loads(snap.read_text(encoding="utf-8"))
            j["slices"]["sessions"].append({**session(SID2), "cwd": str(c.repo)})
            snap.write_text(json.dumps(j, ensure_ascii=False), encoding="utf-8")
        elif n == "o1":
            r.other_line(3)
        elif n == "l1":
            r.long_line(5)

    lines, c, r = fo_run("fo-default", steps, pauses, first=first, sessions=lambda c, r: [session(SID)])
    st = fo_states(lines)
    w = lambda tag, **kv: fo_want(problems, st, tag, **kv)
    need(problems, find(lines, "CHAT target now=") == [f"CHAT target now={SID}", "CHAT target now=-"], f"T-FO 7 targets {find(lines, 'CHAT target now=')}")
    w("d1", on=1, head=FO_HEAD, page="diff|" + FO_LONG)
    w("d2", on=1, head=FO_HEAD); w("d3", on=1, page="diff|" + FO_OTHER); w("d4", on=1); w("d5", on=1, page="diff|" + FO_LONG)


@case("T-FO-18")
def fo_feed(problems):
    """later-a A1 (03 15.7 3.4): following, feed.toggle as its key gives it (perform) and a press on 「通知」 in the
    heading (the feed closed) with the button's own action: the follow goes on, the page stays"""
    steps = [{"do": "foSetup"}, {"do": "open"}, {"do": "target", "id": SID}, *fo_o("fd-start"), fo_st("g1"),
             {"do": "foPerform", "action": "feed.toggle"}, fo_st("g2"),
             {"do": "foPress", "at": "feedButton"}, {"do": "feedToggle"}, fo_st("g3"),
             # c5 (I13c): a page shown quietly (navQuiet) goes on, as T-FO-6n's number does
             {"do": "foQuietOpen", "rel": "README.md"}, fo_st("g4")]

    def first(c, r):
        fo_edit(c, c.repo / FO_LONG)

    lines, c, r = fo_run("fo-feed", steps, lambda c, r, n, snap: None, first=first, sessions=lambda c, r: [session(SID)])
    st = fo_states(lines)
    for tag in ("g1", "g2", "g3"):
        fo_want(problems, st, tag, on=1, page="diff|" + FO_LONG)
    fo_want(problems, st, "g4", on=1, page="file|README.md")
    need(problems, find(lines, "FOLLOW press ") == ["FOLLOW press kind=leftDown hit=feedButton class=none front=0"],
         f"T-FO 18 press {find(lines, 'FOLLOW press ')}")
    need(problems, not find(lines, "FOLLOW stop "), f"T-FO 18 stopped {find(lines, 'FOLLOW stop ')}")


@case("T-FO-1r", "T-FO-6c", "T-FO-cls")
def fo_refuse(problems):
    # 1: the six refusals, each with its words and a beep (no target, another project's session, Codex, a factory's
    # room, ended, another worktree's), and another project's tab (2.6's refusal)
    steps = [{"do": "foSetup"}, {"do": "foClass", "rows": FO_CLASS_ROWS}, *fo_o("fo-r1"), {"do": "open"}]
    for sid in (SID_B, SID_X, SID_FACTORY, SID_ENDED, SID_WT):
        steps += [{"do": "target", "id": sid}, *fo_o("fo-r-" + sid[:2])]
    steps += [{"do": "target", "id": SID}, {"do": "foOpen", "rel": "README.md"}, {"do": "project", "id": FO_B},
              {"do": "tabSelect", "rel": "README.md", "project": PROJECT}, *fo_o("fo-r-foreign"), fo_st("r1")]

    def sessions(c, r):
        return [session(SID), session(SID_B, projectId=FO_B, cwd=str(r.b)), session(SID_X, cli="codex"),
                session(SID_FACTORY, projectId="factory0001", cwd="/nonexistent-f"), session(SID_ENDED, status="ended"),
                session(SID_WT, cwd=str(c.wt))]

    def projects(c, r):
        return fo_projects(c, r) + [{"id": "factory0001", "name": "factory/", "displayRoot": "/nonexistent-f", "jsonui": True,
                                     "order": 2, "factory": True}]

    lines, c, r = fo_run("fo-refuse", steps, lambda *a: None, sessions=sessions, projects=projects)
    got = [json_tail(x, "text") for x in find(lines, "FOLLOW refused ")]
    need(problems, got == ["先にチャットで送り先を選んでください。", "別のプロジェクトのセッションは追えません。", "このセッションは追えません。",
                           "このセッションは追えません。", "このセッションは終わっています。",
                           "このセッションは worktree「wt」で書き換えています。CodeView にそのフォルダのプロジェクトが無いので、追えません。"],
         f"T-FO 1 refusals {got}")
    fo_want(problems, fo_states(lines), "r1", on=0, refusals=6, foreign=1, note="")
    need(problems, not find(lines, "FOLLOW start "), "T-FO 1: started")
    cls = [x[len("FOLLOW class "):] for x in find(lines, "FOLLOW class ")]
    need(problems, cls == FO_CLASS_WANT, f"T-FO 3.5 the sorting: {[(a, b) for a, b in zip(cls, FO_CLASS_WANT) if a != b][:3]} ({len(cls)} rows)")
    # 6 in classic: session.follow has no key: the stop's words without the key; the chip's without chat.addPlace's
    steps = [{"do": "foSetup"}, {"do": "open"}, {"do": "target", "id": SID}, {"do": "foToggle"}, {"do": "foWait"}, fo_st("c1"),
             {"do": "foToggle"}, fo_st("c2"), {"do": "foToggle"}, {"do": "foWait"}, {"do": "focusTo", "which": "editor"},
             fo_key("fo-c-k", "k", 40), fo_st("c3")]

    def first(c, r):
        fo_edit(c, c.repo / FO_LONG)

    lines, c, r = fo_run("fo-classic", steps, lambda *a: None, keys=False, first=first)
    st = fo_states(lines)
    fo_want(problems, st, "c1", on=1, head=FO_HEAD, chip=FO_CHIP, page="diff|" + FO_LONG)
    fo_want(problems, st, "c2", on=0, note=FO_STOP)
    fo_want(problems, st, "c3", on=0, note=FO_STOP)


FO_BIG, FO_NEW = "web/src/follow/Big.ts", "web/src/follow/New.ts"


def fo_big(mark: int) -> str:
    """Big.ts in the working tree: 30000 lines, 1-12000 changed (one hunk: 12000 deleted lines, then 12000 added; the
    diff is some 24000 lines), 29990 changed with mark"""
    return "".join(f"export const b{i} = {i} + 1;\n" if i <= 12000 else (f"export const b{i} = {i} + {mark};\n" if i == 29990
                   else f"export const b{i} = {i};\n") for i in range(1, 30001))


@case("T-FO-11", "T-FO-12", "T-FO-13", "T-FO-14", "T-FO-15", "T-FO-17")
def fo_fix(problems):
    # I13b, one project (A): 11 a press that only brings the window in front; 14 } with one project; 12 the user's tab
    # of the page the follow opens; 13 a new file git took; 17 two rewrites in one read; 15 the tab moved on while a
    # read was out
    tick, adv = {"do": "foTick"}, (lambda s: {"do": "foAdvance", "s": s})
    pause = lambda n: {"do": "pause", "name": n}
    steps = [{"do": "foSetup"}, {"do": "open"}, {"do": "target", "id": SID}, {"do": "foOpen", "rel": "README.md"},
             *fo_o("fx-start"), fo_st("f1"),
             # 11: in the back, presses on the follow's tab and the header; in front again, one made before it came
             {"do": "foFront", "on": 0}, {"do": "foPress", "at": "tab"}, {"do": "foPress", "at": "header"}, fo_st("f2"),
             {"do": "foFront", "on": 1}, {"do": "foPress", "at": "tab", "before": 1}, fo_st("f3"),
             {"do": "foPress", "at": "header"}, fo_st("f4"),
             # 14: } with one project: no switch
             *fo_o("fx-again1"), fo_st("f5"), fo_key("fx-brace", "}", 30, ["shift"]), adv(0.4), fo_st("f6"),
             # 12: Long's tab is the user's (the follow stopped on it); Other opens in the follow's tab; Long rewritten:
             # its tab, the place kept when rebuilt there; Fresh: in the follow's tab
             pause("u1"), *fo_o("fx-again2"), fo_st("f7"), pause("u2"), tick, fo_st("f8"),
             {"do": "foScrollTo", "line": 200, "off": 0}, fo_st("f9"), pause("u3"), tick, fo_st("f10"),
             pause("u4"), tick, fo_st("f11"),
             # 12: Long again (its tab in front), then ⌘W closes it: the user's tab, so 3.1's words (not 3.2's none)
             pause("u5"), tick, fo_st("f11b"), fo_key("fx-cmdw", "w", 13, ["cmd"]), fo_st("f11c"),
             # 13: a new file, then git add and a rewrite (the tracked list read again)
             *fo_o("fx-again3"), pause("n1"), tick, fo_st("f12"), pause("n2"), {"do": "foTable"}, tick, fo_st("f13"),
             # 17: a subagent's rewrite of Other, then main's of Long, in one read
             pause("two1"), tick, fo_st("f14"),
             # 15: a look; Other waits; a read goes out (held), Other opens, the read comes back
             {"do": "foWheel", "at": "code"}, pause("st1"), tick, fo_st("f15"),
             {"do": "foHold"}, {"do": "foTickHeld"}, adv(3.1), fo_st("f16a"), {"do": "foLetGo"}, fo_st("f16")]

    def first(c, r):
        fo_edit(c, c.repo / FO_LONG)

    def two(c, r):
        r.other_line(11, to=transcript(c, SID).with_suffix("") / "subagents" / "agent-c1.jsonl")
        r.long_line(35, later=1)                       # main's record a second later by its time

    def added(c):
        c.git("add", FO_NEW)
        (c.repo / FO_NEW).write_text("export const fresh = 2;\n", encoding="utf-8")
        fo_edit(c, c.repo / FO_NEW)

    def pauses(c, r, n, snap):
        act = {
            "u1": lambda: r.other_line(5), "u2": lambda: r.long_line(5), "u3": lambda: r.long_line(15), "u5": lambda: r.long_line(25),
            "u4": lambda: ((c.repo / FO_FRESH).write_text("export const fresh = 1;\n", encoding="utf-8"), fo_edit(c, c.repo / FO_FRESH)),
            "n1": lambda: ((c.repo / FO_NEW).write_text("export const fresh = 1;\n", encoding="utf-8"), fo_edit(c, c.repo / FO_NEW)),
            "n2": lambda: added(c), "two1": lambda: two(c, r), "st1": lambda: r.other_line(9),
        }
        act[n]()

    lines, c, r = fo_run("fo-fix", steps, pauses, first=first, sessions=lambda c, r: [session(SID)],
                         projects=lambda c, r: fo_projects(c, r)[:1])
    st = fo_states(lines)
    w = lambda tag, **kv: fo_want(problems, st, tag, **kv)
    L, O, F, N = "diff|" + FO_LONG, "diff|" + FO_OTHER, "file|" + FO_FRESH, FO_NEW
    w("f1", on=1, page=L, followTab=L)
    # 11
    w("f2", on=1, note=""); w("f3", on=1); w("f4", on=0, note=FO_STOP_FPS)
    need(problems, find(lines, "FOLLOW press kind=leftDown hit=tabStrip class=none front=1")
         and find(lines, "FOLLOW press kind=leftDown hit=header class=none front=1")
         and find(lines, "FOLLOW press kind=leftDown hit=header class=stop front=0"), "T-FO 11: the presses that bring the window in front")
    # 14
    w("f5", on=1); w("f6", on=0, note=FO_STOP_FPS)
    # 12
    w("f7", on=1, page=O, followTab=O)
    w("f8", page=L, followTab=O)
    w("f9", view="200@0"); w("f10", page=L, followTab=O, view="200@0")
    need(problems, int(st.get("f10", {}).get("rebuilds", "0")) == int(st.get("f9", {}).get("rebuilds", "0")) + 1, "T-FO 12 f10: not rebuilt")
    w("f11", page=F, followTab=F)
    keys = st.get("f11", {}).get("tabkeys", "").split(",")
    need(problems, L in keys and O not in keys, f"T-FO 12 f11: the tabs {keys}")
    w("f11b", on=1, page=L, followTab=F)
    w("f11c", on=0, note=FO_STOP_FPS, followTab="-")
    stops = [field(x, "why") for x in find(lines, "FOLLOW stop ")]
    need(problems, stops == ["user", "user", "user"], f"T-FO 11, 14, 12 stops {stops}")
    # 13
    w("f12", page="file|" + N, followTab="file|" + N)
    w("f13", page="diff|" + N, followTab="diff|" + N)
    need(problems, int(st.get("f13", {}).get("rebuilds", "0")) == int(st.get("f12", {}).get("rebuilds", "0")) + 1, "T-FO 13 f13: not rebuilt")
    # 17
    w("f14", page=L)
    # 15
    w("f15", page=L, next=FO_OTHER); w("f16a", page=O)
    w("f16", page=O, rebuilds=st.get("f16a", {}).get("rebuilds", "-"))


@case("T-FO-6n", "T-FO-14b")
def fo_numbers(problems):
    # I13c (3.1, spec 6), fps: the sessions' numbers (I5): 1 is the session followed (SID), 2 another of this project
    # (SID2), 3 one of project B (SID_B), 5 empty. The header has the number in its square's colour. I13d (3): with the
    # target gone (as a viz read drops its default), the empty number and q with none before go on; (4) the followed
    # one's number brings the follow's tab in front as it was; 2 stops with 3.1's words; 3 too, and the words stay after
    # B is switched to. T-FO-14b (I13d 1): back in A, followed again, Other rewritten, } and in its 0.3 s wait a read and
    # the clock: nothing opened, the switch done, the follow stopped with no words
    tick, adv = {"do": "foTick"}, (lambda s: {"do": "foAdvance", "s": s})
    steps = [{"do": "foSetup"}, {"do": "open"}, {"do": "focusTo", "which": "editor"},
             {"do": "target", "id": SID}, fo_key("n-opt1", "1", 18, ["opt"]), {"do": "target", "id": SID2}, fo_key("n-opt2", "2", 19, ["opt"]),
             {"do": "target", "id": SID_B}, fo_key("n-opt3", "3", 20, ["opt"]), {"do": "target", "id": SID},
             *fo_o("n-start"), fo_st("n1"),
             {"do": "foTargetGone"}, fo_key("n-5", "5", 23), fo_key("n-q", "q", 12), fo_st("n2"),
             {"do": "foScrollTo", "line": 200, "off": 0}, fo_key("n-1", "1", 18), fo_st("n3"),
             fo_key("n-2", "2", 19), fo_st("n4"),
             {"do": "target", "id": SID}, *fo_o("n-again"), fo_st("n5"),
             fo_key("n-3", "3", 20), fo_st("n6"), adv(0.5), {"do": "waitProject", "name": "b-repo/"}, fo_st("n7"),
             # T-FO-14b
             fo_key("n-brace", "}", 30, ["shift"]), adv(0.5), {"do": "waitProject", "name": "cv-actions/"},
             {"do": "target", "id": SID}, *fo_o("n-again2"), fo_st("n8"),
             {"do": "pause", "name": "o1"}, adv(3.1), fo_key("n-brace2", "}", 30, ["shift"]), tick, adv(0.1), fo_st("n9"),
             adv(0.4), {"do": "waitProject", "name": "b-repo/"}, fo_st("n10")]

    def first(c, r):
        fo_edit(c, c.repo / FO_LONG)

    def sessions(c, r):
        return [session(SID), session(SID2), session(SID_B, projectId=FO_B, cwd=str(r.b))]

    def pauses(c, r, n, snap):
        if n == "o1":
            r.other_line(3)

    lines, c, r = fo_run("fo-numbers", steps, pauses, first=first, sessions=sessions)
    st = fo_states(lines)
    w = lambda tag, **kv: fo_want(problems, st, tag, **kv)
    L = "diff|" + FO_LONG
    head = "追っている: 1 · " + FO_NAME
    w("n1", on=1, head=head, headNum="1:square", page=L,
      first="作業ツリーの git の差分 — 追っている「1 · 会員登録の修正」が書き換えたファイル（ほかの編集も含む）")
    w("n2", on=1, note="")
    w("n3", on=1, head=head, page=L, front=1, followTab=L, view="200@0")
    need(problems, "file|" + FO_LONG not in st.get("n3", {}).get("tabkeys", "").split(","), f"T-FO 6n n3: the last file opened {st.get('n3', {}).get('tabkeys')}")
    w("n4", on=0, note=FO_STOP_FPS, head="")
    w("n5", on=1, head=head)
    w("n6", on=0, note=FO_STOP_FPS)
    w("n7", on=0, note=FO_STOP_FPS, project="b-repo/")
    w("n8", on=1, project="cv-actions/")
    w("n9", on=1, project="cv-actions/", page=L)
    w("n10", on=0, note="", project="b-repo/")
    need(problems, find(lines, "FOLLOW settle held=switch"), "T-FO 14b: no open held while the switch waited")
    stops = [field(x, "why") for x in find(lines, "FOLLOW stop ")]
    need(problems, stops == ["user", "user", "quiet"], f"T-FO 6n, 14b stops {stops}")


@case("T-FO-19")
def fo_picked(problems):
    """later-a A6 (03 15.7 3.1): a session chosen without perform, as a number does. (a) the list of sessions open
    (session.board's hold keeps the follow), its number 3 (project B's session): stopped with 3.1's words, kept after B is
    switched to. (b) viz not reached (the fake viz stopped, read again), a row of the feed of number 2 (another session
    of this project): stopped"""
    adv = lambda s: {"do": "foAdvance", "s": s}
    def sessions(c, r):
        return [session(SID), session(SID2), session(SID_B, projectId=FO_B, cwd=str(r.b))]
    def first(c, r):
        fo_edit(c, c.repo / FO_LONG)
    nums = [{"do": "foSetup"}, {"do": "open"}, {"do": "focusTo", "which": "editor"},
            {"do": "target", "id": SID}, fo_key("p-opt1", "1", 18, ["opt"]), {"do": "target", "id": SID2}, fo_key("p-opt2", "2", 19, ["opt"]),
            {"do": "target", "id": SID_B}, fo_key("p-opt3", "3", 20, ["opt"]), {"do": "target", "id": SID}]
    steps = nums + [*fo_o("p-start"), fo_st("p1"), {"do": "foBoardOpen"}, fo_st("p2"),
                    {"do": "foBoardDigit", "n": 3}, fo_st("p3"), adv(0.5), {"do": "waitProject", "name": "b-repo/"}, fo_st("p4")]
    lines, c, r = fo_run("fo-picked", steps, lambda c, r, n, snap: None, first=first, sessions=sessions)
    st = fo_states(lines)
    w = lambda tag, **kv: fo_want(problems, st, tag, **kv)
    w("p1", on=1); w("p2", on=1); w("p3", on=0, note=FO_STOP_FPS); w("p4", on=0, note=FO_STOP_FPS, project="b-repo/")
    need(problems, [field(x, "why") for x in find(lines, "FOLLOW stop ")] == ["user"], f"T-FO 19a stops {find(lines, 'FOLLOW stop ')}")

    def pauses(c, r, n, snap):
        if n == "viz-stop":
            RA.stop(c.fo_fake[0])
    steps = nums + [*fo_o("q-start"), fo_st("q1"), {"do": "pause", "name": "viz-stop"}, {"do": "foViz"}, fo_st("q2"),
                    {"do": "feedPress", "n": 2}, fo_st("q3")]
    lines, c, r = fo_run("fo-picked-b", steps, pauses, first=first, sessions=sessions)
    st = fo_states(lines)
    w = lambda tag, **kv: fo_want(problems, st, tag, **kv)
    w("q1", on=1); w("q2", on=1); w("q3", on=0, head="")
    need(problems, find(lines, "FEED press ") == ["FEED press n=2 chose=1"], f"T-FO 19b press {find(lines, 'FEED press ')}")
    need(problems, [field(x, "why") for x in find(lines, "FOLLOW stop ")] == ["user"], f"T-FO 19b stops {find(lines, 'FOLLOW stop ')}")


@case("T-FO-13b")
def fo_stat(problems):
    # I13d (2): an untracked file opened (New.ts); git add and a rewrite the transcripts do not count (its stat only),
    # the tracked list read again: rebuilt as git's diff
    steps = [{"do": "foSetup"}, {"do": "open"}, {"do": "target", "id": SID}, *fo_o("s-start"), fo_st("s1"),
             {"do": "pause", "name": "add"}, {"do": "foTable"}, {"do": "foTick"}, fo_st("s2")]

    def first(c, r):
        (c.repo / FO_NEW).write_text("export const fresh = 1;\n", encoding="utf-8")
        fo_edit(c, c.repo / FO_NEW)

    def pauses(c, r, n, snap):
        c.git("add", FO_NEW)
        (c.repo / FO_NEW).write_text("export const fresh = 2;\nexport const more = 3;\n", encoding="utf-8")

    lines, c, r = fo_run("fo-stat", steps, pauses, first=first, sessions=lambda c, r: [session(SID)],
                         projects=lambda c, r: fo_projects(c, r)[:1])
    st = fo_states(lines)
    fo_want(problems, st, "s1", on=1, page="file|" + FO_NEW, followTab="file|" + FO_NEW)
    fo_want(problems, st, "s2", on=1, page="diff|" + FO_NEW, followTab="diff|" + FO_NEW)
    need(problems, int(st.get("s2", {}).get("rebuilds", "0")) == int(st.get("s1", {}).get("rebuilds", "0")) + 1, "T-FO 13b s2: not rebuilt")


# I13w: sessions in worktrees (M's room or a room of their own) and the projects of those worktrees
SID_W, SID_MW = "e1e1e1e1-e1e1-4e1e-8e1e-e1e1e1e1e1e1", "e2e2e2e2-e2e2-4e2e-8e2e-e2e2e2e2e2e2"
SID_MW2, SID_N = "e3e3e3e3-e3e3-4e3e-8e3e-e3e3e3e3e3e3", "e4e4e4e4-e4e4-4e4e-8e4e-e4e4e4e4e4e4"
SID_NEW = "e5e5e5e5-e5e5-4e5e-8e5e-e5e5e5e5e5e5"
FO_W, FO_N = "cvtest000004", "cvtest000005"
FO_MOVE_WT = "worktree「wt」のプロジェクトへ移って追います。"


@case("T-FO-wt")
def fo_wt(problems):
    # I13w (1 節, 2 節 1), fps: M (the case's repository), W (its sibling worktree wt, a project of its own), N (a worktree
    # in M's .claude/worktrees, a project of its own), wt2 (a worktree with no project). 1: W's room's session from M:
    # the band's words, the switch, followed in W, its last file opened once (no number's last file). 2: M's room's
    # session in wt: to W; in wt2: refused with the new words. 3: N's session (M's room): marked, to N. 4: while the move
    # waits, a number of another session: no follow, no words; a second ⇧O and another session picked in the list drop
    # the wait too (1-3, 1-2). 改め 1-1: ⌥2 on M's room's session in wt remembers W; its number while it is followed in W
    # keeps the follow (its project is W). I13w-b: (1) W's first read held: a file opened while the move waits, then ⇧O:
    # an ordinary press (follows); (2) a session only in the panel's fresh read when pressed: followed in W all the same;
    # (3) another run that starts in W and never reads M: ⌥2 and the number of the session followed: W; (4) the squares'
    # tooltips name the project the number moves to
    adv = lambda s: {"do": "foAdvance", "s": s}
    home = [{"do": "project", "id": PROJECT}, {"do": "waitProject", "name": "cv-actions/"}]

    def move(tag, sid, proj):
        return [{"do": "target", "id": sid}, *fo_o(tag), fo_st(tag + "a"), adv(0.4), {"do": "waitProject", "name": proj},
                {"do": "foWaitOn"}, fo_st(tag + "b")]
    steps = [{"do": "foSetup"}, {"do": "waitCheckouts"}, {"do": "targets", "fresh": False}, {"do": "open"},
             {"do": "focusTo", "which": "editor"}, {"do": "target", "id": SID}, fo_key("w-opt1", "1", 18, ["opt"]),
             {"do": "target", "id": SID_MW}, fo_key("w-opt2", "2", 19, ["opt"]), {"do": "slotTips"},
             # I13w-b: the session list's project column (Tab held: its deadline reached on the follow's clock)
             sb_ev("w-tab-down", "down"), adv(0.3), {"do": "sbLong", "name": "w-tab-long"}, sb_dump("w-board"), sb_ev("w-tab-up", "up"),
             # I13w-b (1): the move to W's first read, held; a file opened meanwhile; ⇧O
             {"do": "target", "id": SID_W}, *fo_o("w0"), fo_st("w0a"), {"do": "foLoadHold", "on": 1}, adv(0.4),
             {"do": "waitProject", "name": "wt/"}, {"do": "file", "rel": "README.md"}, *fo_o("w0-again"), {"do": "foWaitOn"},
             fo_st("w0b"), {"do": "foLoadHold", "on": 0}, {"do": "waitCheckouts"}, fo_st("w0c"), *home,
             *move("w1", SID_W, "wt/"), *home, *move("w2", SID_MW, "wt/"), fo_key("w-2", "2", 19), adv(0.4), fo_st("w2c"), *home,
             {"do": "target", "id": SID_MW2}, *fo_o("w3"), fo_st("w3"),
             *move("w4", SID_N, "n1/"), *home,
             # 4: the number 1 (SID, this project) while the move waits
             {"do": "target", "id": SID_W}, *fo_o("w5"), fo_st("w5a"), fo_key("w-1", "1", 18), fo_st("w5b"), adv(0.5), fo_st("w5c"),
             # 1-3: ⇧O again while it waits; 1-2: another session picked in the list while it waits
             {"do": "target", "id": SID_W}, *fo_o("w6"), *fo_o("w6-again"), fo_st("w6a"), adv(0.4),
             {"do": "waitProject", "name": "wt/"}, fo_st("w6b"), *home,
             {"do": "target", "id": SID_W}, *fo_o("w7"), {"do": "target", "id": SID}, fo_st("w7a"), adv(0.4),
             {"do": "waitProject", "name": "wt/"}, fo_st("w7b"), *home,
             # I13w-b (2): a session begun after viz's last read, in the panel's fresh read only
             {"do": "pause", "name": "new-session"}, {"do": "targets"}, *move("w8", SID_NEW, "wt/"), *home,
             # 改め 1-4 (I7): speaking (I7's mark, set by hand): a move refused as I7 refuses a switch; a follow here starts
             # (the target is picked before: while speaking, the list's pick is refused too)
             {"do": "target", "id": SID}, {"do": "talk", "on": True}, *fo_o("w9-here"), {"do": "foWaitOn"}, fo_st("w9c"),
             {"do": "talk", "on": False}, *fo_o("w9-stop"),
             {"do": "target", "id": SID_W}, {"do": "talk", "on": True}, *fo_o("w9"), fo_st("w9a"), adv(0.4), fo_st("w9b"),
             {"do": "talk", "on": False},
             # later-b (I13w 1 節 3): what drops the move waiting. (10) a page shown while it waits (cancelSwitch); (11) a
             # list over the window, closed with Esc (cancelSwitch); (12) its time come with the send / merge preparing
             # (the switch refused)
             {"do": "target", "id": SID_W}, *fo_o("w10"), fo_st("w10a"), {"do": "file", "rel": FO_LONG}, fo_st("w10b"),
             adv(0.4), fo_st("w10c"),
             {"do": "target", "id": SID_W}, *fo_o("w11"), fo_st("w11a"), {"do": "overlay"}, fo_key("w11-esc", "\u001b", 53),
             fo_st("w11b"), adv(0.4), fo_st("w11c"),
             {"do": "target", "id": SID_W}, *fo_o("w12"), fo_st("w12a"), {"do": "actionsBusy", "on": True}, adv(0.4),
             fo_st("w12b"), {"do": "actionsBusy", "on": False}, adv(0.4), fo_st("w12c"),
             # (13) navGen changed while it waits, the page the same (attention.next with nothing to go to: Space): the
             # switch comes, the waiting follow is dropped ("moved"), not begun
             {"do": "target", "id": SID_W}, *fo_o("w13"), fo_st("w13a"), fo_key("w13-space", " ", 49), fo_st("w13s"),
             adv(0.4), {"do": "waitProject", "name": "wt/"}, fo_st("w13b")]

    def pauses(c, r, n, snap):
        if n == "new-session":
            rel = "follow-w/five.ts"
            (c.wt / rel).write_text("export const v = 5;\n", encoding="utf-8")
            fo_edit(c, c.wt / rel, sid=SID_NEW, cwd=c.wt)
            j = json.loads(snap.read_text(encoding="utf-8"))
            j["slices"]["sessions"].append(session(SID_NEW, projectId=FO_W, cwd=str(c.wt), title="後から始めた作業"))
            snap.write_text(json.dumps(j, ensure_ascii=False), encoding="utf-8")

    def first(c, r):
        wt2, n1 = c.dir / "wt2", c.repo / ".claude" / "worktrees" / "n1"
        c.git("worktree", "add", "-q", "-b", "wt-two", str(wt2))
        c.git("worktree", "add", "-q", "-b", "wt-n1", str(n1))
        for d, sid, rel in ((c.wt, SID_W, "follow-w/one.ts"), (c.wt, SID_MW, "follow-w/two.ts"), (wt2, SID_MW2, "follow-w/three.ts"),
                            (n1, SID_N, "follow-n/four.ts")):
            (d / rel).parent.mkdir(parents=True, exist_ok=True)
            (d / rel).write_text(f"export const v = '{rel}';\n", encoding="utf-8")
            fo_edit(c, d / rel, sid=sid, cwd=d)
        fo_edit(c, c.repo / FO_LONG)

    def sessions(c, r):
        n1 = str(c.repo / ".claude" / "worktrees" / "n1")
        return [session(SID), session(SID_W, projectId=FO_W, cwd=str(c.wt), title="作業木の作業"),
                session(SID_MW, cwd=str(c.wt), title="本体の部屋の作業木の作業"),
                session(SID_MW2, cwd=str(c.dir / "wt2"), title="もう一つの作業木の作業"),
                session(SID_N, cwd=n1, title="中の作業木の作業")]

    def projects(c, r):
        return [{"id": PROJECT, "name": "cv-actions/", "displayRoot": str(c.repo), "jsonui": True, "order": 0},
                {"id": FO_W, "name": "wt/", "displayRoot": str(c.wt), "jsonui": False, "order": 1},
                {"id": FO_N, "name": "n1/", "displayRoot": str(c.repo / ".claude" / "worktrees" / "n1"), "jsonui": False, "order": 2}]

    lines, c, r = fo_run("fo-wt", steps, pauses, first=first, sessions=sessions, projects=projects)
    st = fo_states(lines)
    w = lambda tag, **kv: fo_want(problems, st, tag, **kv)
    # 2 節 1: the marks (the longest checkout holding the folder, not O; N's is in M's folder)
    ts = [json_tail(x) for x in find(lines, "CHAT targets json=")]
    marks = {t["id"]: (t["group"], t["mark"]) for t in (ts[0] if ts else [])}
    need(problems, [marks.get(x) for x in (SID, SID_W, SID_MW, SID_MW2, SID_N)]
         == [("A", ""), ("A", "worktree:wt"), ("A", "worktree:wt"), ("A", "worktree:wt2"), ("A", "worktree:n1")], f"T-FO wt marks {marks}")
    # 1
    w("w1a", on=0, project="cv-actions/", want=SID_W[:8] + "@" + FO_W, note=FO_MOVE_WT)
    w("w1b", on=1, project="wt/", want="-", head="追っている: 作業木の作業", page="file|follow-w/one.ts", opens=1)
    i1 = next((i for i, x in enumerate(lines) if x.startswith("FOLLOW state tag=w1b ")), len(lines))
    need(problems, not [x for x in lines[:i1] if x.startswith("SLOTS last ")], "T-FO wt 1: a number's last file asked for")
    # 2
    w("w2a", on=0, want=SID_MW[:8] + "@" + FO_W, note=FO_MOVE_WT)
    w("w2b", on=1, project="wt/", head="追っている: 2 · 本体の部屋の作業木の作業", page="file|follow-w/two.ts", opens=1)
    w("w2c", on=1, project="wt/", page="file|follow-w/two.ts")
    need(problems, any(x.startswith(f"SLOTS choose 2 session={SID_MW[:8]} project=wt/ ") for x in lines), "T-FO wt 2's project: not wt/")
    sj = json.loads((c.dir / "state" / "slots.json").read_text(encoding="utf-8")).get("slots", {})
    need(problems, {k: (v.get("session"), v.get("project")) for k, v in sj.items()} == {"1": (SID, PROJECT), "2": (SID_MW, FO_W)},
         f"T-FO wt slots.json {sj}")
    w("w3", on=0, project="cv-actions/", want="-",
      note="このセッションは worktree「wt2」で書き換えています。CodeView にそのフォルダのプロジェクトが無いので、追えません。")
    # 3
    w("w4a", on=0, want=SID_N[:8] + "@" + FO_N, note="worktree「n1」のプロジェクトへ移って追います。")
    w("w4b", on=1, project="n1/", head="追っている: 中の作業木の作業", page="file|follow-n/four.ts", opens=1)
    # 4, 1-3, 1-2
    w("w5a", want=SID_W[:8] + "@" + FO_W)
    w("w5b", on=0, want="-", project="cv-actions/")
    w("w5c", on=0, want="-", project="cv-actions/", note="")
    w("w6a", on=0, want="-", note="")
    w("w6b", on=0, project="wt/")
    w("w7a", on=0, want="-")
    w("w7b", on=0, project="wt/")
    # I13w-b (1), (2), (4)
    w("w0a", on=0, want=SID_W[:8] + "@" + FO_W)
    w("w0b", on=1, project="wt/", want="-", head="追っている: 作業木の作業", page="file|follow-w/one.ts")
    w("w0c", on=1, project="wt/", want="-")
    w("w8a", on=0, want=SID_NEW[:8] + "@" + FO_W)
    w("w8b", on=1, project="wt/", head="追っている: 後から始めた作業", page="file|follow-w/five.ts", opens=1)
    # 改め 1-4 (I7)
    w("w9a", on=0, project="cv-actions/", want="-", note="")
    w("w9b", on=0, project="cv-actions/", want="-")
    # later-b: the move waiting dropped by a page shown, a list (and its Esc), a refused switch; no move after
    for t in ("w10", "w11", "w12"):
        w(t + "a", on=0, project="cv-actions/", want=SID_W[:8] + "@" + FO_W)
        w(t + "b", on=0, project="cv-actions/", want="-")
        w(t + "c", on=0, project="cv-actions/", want="-")
    w("w13a", on=0, project="cv-actions/", want=SID_W[:8] + "@" + FO_W)
    w("w13b", on=0, project="wt/", want="-")
    i13 = next((i for i, x in enumerate(lines) if x.startswith("FOLLOW state tag=w13a ")), len(lines))
    need(problems, find(lines[i13:], "FOLLOW want moved") == ["FOLLOW want moved"], f"T-FO wt 13 {find(lines[i13:], 'FOLLOW want')}")
    w("w9c", on=1, project="cv-actions/", head="追っている: 1 · 会員登録の修正")
    i9 = [i for i, x in enumerate(lines) if x.startswith(("FOLLOW state tag=w9c ", "TALK refused", "FOLLOW state tag=w9a "))]
    need(problems, [lines[i].split(" tag=")[-1].split(" ")[0] if " tag=" in lines[i] else lines[i] for i in i9]
         == ["w9c", "TALK refused project", "w9a"], f"T-FO wt 1-4: {[lines[i][:40] for i in i9]}")
    board = sb_lines(lines).get("w-board", (0,))
    row2 = [x.split("|") for x in (board[4] if board[0] == 1 else []) if x.startswith("2|")]
    need(problems, [r[3] for r in row2] == ["wt"], f"T-FO wt the list's project column {board}")
    tips = find(lines, "SLOTS tips ")
    need(problems, tips[:1] == ['SLOTS tips 1="会員登録の修正 · cv-actions/" 2="本体の部屋の作業木の作業 · wt/"'], f"T-FO wt tips {tips[:1]}")
    need(problems, len(find(lines, "FOLLOW start ")) == 6, f"T-FO wt starts {find(lines, 'FOLLOW start ')}")
    need(problems, len(find(lines, "FOLLOW refused ")) == 1, f"T-FO wt refusals {find(lines, 'FOLLOW refused ')}")
    need(problems, len(find(lines, "FOLLOW want dropped")) == 1, "T-FO wt 1-3: the second ⇧O")
    # I13w-b (3): started in W, M never read: ⌥2 on M's room's session in wt, followed in W, its number
    steps = [{"do": "foSetup"}, {"do": "waitCheckouts"}, {"do": "open"}, {"do": "focusTo", "which": "editor"},
             {"do": "target", "id": SID_MW}, fo_key("x-opt2", "2", 19, ["opt"]), *fo_o("x1"), {"do": "foWaitOn"}, fo_st("x1"),
             fo_key("x-2", "2", 19), adv(0.4), fo_st("x2")]
    lines, c, r = fo_run("fo-wt-w", steps, lambda *a: None, first=first, sessions=sessions, projects=projects, start=FO_W)
    st = fo_states(lines)
    w = lambda tag, **kv: fo_want(problems, st, tag, **kv)
    w("x1", on=1, project="wt/", head="追っている: 2 · 本体の部屋の作業木の作業")
    w("x2", on=1, project="wt/", head="追っている: 2 · 本体の部屋の作業木の作業")
    need(problems, any(x.startswith(f"SLOTS choose 2 session={SID_MW[:8]} project=wt/ ") for x in lines), "T-FO wt from W: 2's project")
    need(problems, not find(lines, "FOLLOW stop"), f"T-FO wt from W: stopped {find(lines, 'FOLLOW stop')}")
    sj = json.loads((c.dir / "state" / "slots.json").read_text(encoding="utf-8")).get("slots", {})
    need(problems, {k: (v.get("session"), v.get("project")) for k, v in sj.items()} == {"2": (SID_MW, FO_W)},
         f"T-FO wt from W slots.json {sj}")


@case("T-FO-16")
def fo_long(problems):
    # I13b 6: Big (its diff some 24000 lines) followed from the start; added line 11000 at the top, then the top in the
    # run of deleted lines (none numbered in sight); each time Big rewritten at its end and rebuilt
    tick = {"do": "foTick"}
    pause = lambda n: {"do": "pause", "name": n}
    steps = [{"do": "foSetup"}, {"do": "open"}, {"do": "target", "id": SID}, {"do": "foOpen", "rel": "README.md"},
             *fo_o("fl-start"), fo_st("g1"), {"do": "foScrollTo", "line": 11000, "off": 0}, fo_st("g2"),
             pause("big1"), tick, fo_st("g3"),
             {"do": "foTopLine", "kind": "del", "line": 1, "back": 150}, fo_st("g4"), pause("big2"), tick, fo_st("g5")]
    big = [0]

    def big_edit(c):
        big[0] += 1
        (c.repo / FO_BIG).write_text(fo_big(big[0]), encoding="utf-8")
        fo_edit(c, c.repo / FO_BIG)

    def first(c, r):
        (c.repo / FO_BIG).write_text("".join(f"export const b{i} = {i};\n" for i in range(1, 30001)), encoding="utf-8")
        c.git("add", FO_BIG); c.git("commit", "-q", "-m", "big")
        big_edit(c)

    lines, c, r = fo_run("fo-long", steps, lambda c, r, n, snap: big_edit(c), first=first, sessions=lambda c, r: [session(SID)],
                         projects=lambda c, r: fo_projects(c, r)[:1])
    st = fo_states(lines)
    w = lambda tag, **kv: fo_want(problems, st, tag, **kv)
    B = "diff|" + FO_BIG
    # the place kept; what was laid out at the measure and at the put: under 40 screens in the whole page (later-a: a
    # layout from the head lays out some 12000 lines; what is seen and around it, some 200)
    w("g1", on=1, page=B, followTab=B)
    need(problems, st.get("g2", {}).get("view", "").startswith("11000@"), f"T-FO 16 g2: {st.get('g2', {}).get('view')}")
    w("g3", page=B, view=st.get("g2", {}).get("view", "-"))
    v4 = st.get("g4", {}).get("view", "")
    need(problems, v4.startswith("1@") and int(v4.split("@")[-1] or 0) > 1000, f"T-FO 16 g4: {v4} (the top in the deleted run)")
    w("g5", page=B, view=v4)
    rb = find(lines, "FOLLOW rebuild rel=" + FO_BIG + " ")
    need(problems, len(rb) == 2, f"T-FO 16 rebuilds {rb}")
    for x in rb:
        a, b = (int(v) for v in (field(x, "laid") or "-1,-1").split(","))
        seen = int(field(x, "seen") or 0)
        need(problems, 0 <= a <= 40 * seen and 0 <= b <= 40 * seen and seen > 10, f"T-FO 16 laid out from far above: {x}")


# 3.5's function, by hand: the event (a key or a button the key input did not take), the part hit, ⌘ (pointer.jump), a
# double press, the press only brings the window in front (I13b), the code is the first responder; and what it gives
FO_CLASS = [
    ("leftDown", "wheelCard", 0, 0, 0, 0, "none"), ("rightDown", "wheelCard", 0, 0, 0, 0, "none"),
    ("keyDown", "other", 0, 0, 0, 1, "look"), ("keyDown", "other", 0, 0, 0, 0, "none"),
    ("scrollWheel", "codeText", 0, 0, 0, 0, "look"), ("scrollWheel", "codeScroller", 0, 0, 0, 0, "look"),
    ("scrollWheel", "specPage", 0, 0, 0, 0, "look"), ("scrollWheel", "nav", 0, 0, 0, 0, "none"), ("scrollWheel", "chat", 0, 0, 0, 0, "none"),
    ("leftDown", "codeText", 0, 0, 0, 0, "look"), ("leftDown", "codeText", 0, 1, 0, 0, "look"), ("leftDown", "codeText", 1, 0, 0, 0, "stop"),
    ("leftDown", "codeScroller", 0, 0, 0, 0, "look"), ("leftDown", "specPage", 0, 0, 0, 0, "look"),
    ("leftDown", "specPage", 1, 0, 0, 0, "stop"), ("leftDown", "specPage", 0, 1, 0, 0, "stop"),
    ("leftDown", "nav", 0, 0, 0, 0, "stop"), ("leftDown", "rail", 0, 0, 0, 0, "stop"), ("leftDown", "tabStrip", 0, 0, 0, 0, "stop"),
    ("leftDown", "header", 0, 0, 0, 0, "stop"), ("leftDown", "tabClose", 0, 0, 0, 0, "none"), ("leftDown", "band", 0, 0, 0, 0, "none"),
    ("leftDown", "divider", 0, 0, 0, 0, "none"), ("leftDown", "chat", 0, 0, 0, 0, "none"), ("leftDown", "titleBar", 0, 0, 0, 0, "none"),
    ("leftDown", "overlay", 0, 0, 0, 0, "none"), ("leftDown", "other", 0, 0, 0, 0, "none"),
    ("rightDown", "codeText", 0, 0, 0, 0, "look"), ("rightDown", "nav", 0, 0, 0, 0, "stop"),
    ("otherDown", "codeText", 0, 0, 0, 0, "look"), ("otherDown", "nav", 0, 0, 0, 0, "stop"), ("otherDown", "tabStrip", 0, 0, 0, 0, "stop"),
    ("otherDown", "chat", 0, 0, 0, 0, "none"),
    ("leftDown", "tabStrip", 0, 0, 1, 0, "none"), ("leftDown", "header", 0, 0, 1, 0, "none"), ("leftDown", "nav", 0, 0, 1, 0, "none"),
    ("leftDown", "codeText", 1, 0, 1, 0, "none"),
]
FO_CLASS_ROWS = [[a, b, bool(j), bool(d), bool(t), bool(k)] for a, b, j, d, t, k, _ in FO_CLASS]
FO_CLASS_WANT = [f"{a} {b} jump={j} double={d} front={t} code={k} -> {want}" for a, b, j, d, t, k, want in FO_CLASS]


WH_V = ("V", 9)                                         # ⇧V: the key of chat.wheel in fps


def wh_run(name: str, steps: list, args: list | None = None, env: dict | None = None, on_pause=None,
           keys_json: dict | None = None, no_sessions: bool = False, mode: str = "ok",
           gate: bool = False, prep=None, more: list | None = None, more_projects: list | None = None) -> tuple[list[str], "RA.Ctx"]:
    """12 14 (I12): the verification fixture (A) and a copy of its files in a repository of its own (B, for another
    project's tab), a session in each (none: no_sessions), the fake viz; keys.json with the preset fps (⇧V), or keys_json"""
    c = prepare(name, repo=False)
    if prep:                                        # I7: the state folder's files before the start (prefs.json)
        prep(c)
    (c.dir / "gitconfig").write_text(GITCONFIG, encoding="utf-8")
    f = verify_fixture(c)
    c.repo = Path(f["repo"]).resolve()
    b = c.dir / "b-repo"
    shutil.copytree(c.repo, b, ignore=shutil.ignore_patterns(".git"))
    c.git("init", "-q", "-b", "main", cwd=b)
    c.git("add", "-A", cwd=b); c.git("commit", "-q", "-m", "b", cwd=b)
    keys = c.dir / "keys.json"
    keys.write_text(json.dumps(keys_json or {"format": "jui-codeview-keys", "version": 1, "preset": "fps"}) + "\n", encoding="utf-8")
    projects = [{"id": PROJECT, "name": "cv-actions/", "displayRoot": str(c.repo), "jsonui": True, "order": 0},
                {"id": "cvtest000002", "name": "b-repo/", "displayRoot": str(b), "jsonui": True, "order": 1}] + (more_projects or [])
    snap = snapshot(c, [] if no_sessions else [session(SID), session(SID_B, projectId="cvtest000002", cwd=str(b))] + (more or []), projects)
    cfg = json.loads(Path(f["scenario"]).read_text(encoding="utf-8"))
    cfg["project"] = PROJECT
    cfg["VCHAT"] = {"sandbox": str(c.dir), "timing": TIMING, "steps": steps}
    (c.dir / "scenario.json").write_text(json.dumps(cfg, ensure_ascii=False), encoding="utf-8")
    c.open = c.repo
    # I7: the fake's mode; gate: its answers wait for <dir>/gate (made at a pause)
    fake = start_fake(c, mode, snap, ["--answer-gate", str(c.dir / "gate")] if gate else None)
    try:
        lines, _ = run_app(c, "VCHAT", ["--keys", str(keys), "--verify-dir", f["verify"], "--results-dir", f["results"], *(args or [])],
                           extra_env=env, on_pause=(lambda n, so_far: on_pause(c, snap, n, so_far)) if on_pause else None)
    finally:
        RA.stop(fake)
    return lines, c


def wh_ev(name: str, kind: str, mods: list | None = None, ch: str = "V", code: int = 9) -> dict:
    """a press (down), a release (up) or the modifiers (flags) through the window; the line VWHEEL <name> after it"""
    return {"do": "wheelEv", "name": name, "kind": kind, "ch": ch, "code": code, "mods": mods or []}


def wh_press(name: str) -> list:
    """⇧ then V pressed: the cards come"""
    return [wh_ev(name + "-shift", "flags", ["shift"]), wh_ev(name, "down", ["shift"])]


def wh_move(name: str, dx: float = 0, dy: float = 0, card: int | None = None, side: str = "") -> dict:
    """the pointer moved (a mouse event through the window) to dx, dy from where the cards began, or onto card n"""
    s = {"do": "wheelMove", "name": name, "dx": dx, "dy": dy, "side": side}
    if card is not None:
        s["card"] = card
    return s


def wh_let_go(name: str) -> list:
    """V let go, then ⇧"""
    return [wh_ev(name, "up", ["shift"]), wh_ev(name + "-noshift", "flags", [])]


def wh_steps() -> list:
    return [
        {"do": "open"}, {"do": "target", "id": SID}, {"do": "close"}, {"do": "board"}, {"do": "wheelAt"},
        # 12: nothing selected on the board (Esc): G's boardNone, three cards up, right and down; let go unmoved
        wh_ev("wh12-esc", "down", [], "\u001b", 53), wh_ev("wh12-esc-up", "up", [], "\u001b", 53), {"do": "ctx"}, *wh_press("wh12"), {"do": "wheelCards"}, *wh_let_go("wh12-up"),
        # 1: a method chosen, abc in the input; ⇧V: five cards, the band's words, the panel opened, nothing chosen
        {"do": "part", "name": "onSubmit"}, {"do": "text", "s": "abc"}, *wh_press("wh1"), {"do": "wheelCards"},
        {"do": "focus"},
        # 2: 10 pt: none; up 60: 1; right 60 (from the centre): 2; the centre: none; up 60: 1; up 70: still 1, not drawn
        wh_move("wh2-10", 10, 0), wh_move("wh2-up", 0, -60), wh_move("wh2-right", 60, 0), wh_move("wh2-centre", 0, 0),
        wh_move("wh2-up2", 0, -60), wh_move("wh2-up70", 0, -70),
        # 3: let go: sent by G's canned way, the input kept
        *wh_let_go("wh3"), {"do": "wait", "state": ARRIVED}, {"do": "lastMine"},
        # 4: pressed and let go unmoved: nothing sent, no beep
        *wh_press("wh4"), *wh_let_go("wh4-up"),
        # 5: right, then the window resigns: closed unsent; the release after it does nothing
        *wh_press("wh5"), wh_move("wh5-right", 60, 0), {"do": "wheelResign", "name": "wh5-resign"}, *wh_let_go("wh5-up"),
        # 6: up, then Esc: closed unsent, the board's selection kept; V let go after it does nothing
        *wh_press("wh6"), wh_move("wh6-dir", 0, -60), {"do": "ctx"}, wh_ev("wh6-esc", "down", ["shift"], "\u001b", 53),
        {"do": "ctx"}, wh_ev("wh6-esc-up", "up", ["shift"], "\u001b", 53), *wh_let_go("wh6-up"),
        # 7: up, ⇧ let go, then w: closed unsent, w's action (up) done; V let go after it does nothing
        *wh_press("wh7"), wh_move("wh7-dir", 0, -60), wh_ev("wh7-noshift", "flags", []), {"do": "keyState", "tag": "wh7-before"},
        wh_ev("wh7-w", "down", [], "w", 13), {"do": "keyState", "tag": "wh7-after"}, {"do": "ctx"}, wh_ev("wh7-w-up", "up", [], "w", 13),
        wh_ev("wh7-up", "up", [], "v", 9),
        # 8: right (the second card), ⇧ let go first, then v: the second line sent
        {"do": "part", "name": "onSubmit"}, *wh_press("wh8"), wh_move("wh8-dir", 60, 0), wh_ev("wh8-noshift", "flags", []),
        wh_ev("wh8-up", "up", [], "v", 9), {"do": "wait", "state": ARRIVED},
        # 9: the panel closed: chosen and let go: sent, the panel open, the focus on the page
        {"do": "close"}, *wh_press("wh9"), wh_move("wh9-dir", 0, -60), *wh_let_go("wh9-up"), {"do": "focus"},
        {"do": "wait", "state": ARRIVED},
        # 14: the up card's right end (outside the up sector): the up card (the card under the pointer first)
        *wh_press("wh14"), wh_move("wh14-upright", 60, -96), wh_move("wh14-centre", 0, 0), *wh_let_go("wh14-up"),
        # 15: pressed 30 above the window's bottom: the cards pushed up; the down card's right end: the down card; then
        # 30 right and 84 up (in no card): up from the press, right from the centre moved with the cards: the right card
        {"do": "wheelAt", "bottom": 30}, *wh_press("wh15"), {"do": "wheelCards"}, wh_move("wh15-down", card=3, side="right"),
        wh_move("wh15-moved", 30, -84), wh_move("wh15-centre", 0, 0), *wh_let_go("wh15-up"),
        # 22: a card over the panel's send button, clicked: the cards closed unsent, the click taken (not sent)
        {"do": "wheelOver", "which": "send"}, *wh_press("wh22"), {"do": "wheelClick", "name": "wh22-click", "on": "send"},
        *wh_let_go("wh22-up"),
        # 23: a card over the panel's handle, right-clicked there: closed unsent, the click taken
        {"do": "wheelOver", "which": "handle"}, *wh_press("wh23"), {"do": "wheelClick", "name": "wh23-click", "button": "right"},
        *wh_let_go("wh23-up"),
        # 24: the left press on the card taken, then the window goes away before its release: the release taken is
        # forgotten (a lone left release then goes on); the next click goes on whole
        *wh_press("wh24"), {"do": "wheelClick", "name": "wh24-down", "parts": "down"}, {"do": "wheelAway", "name": "wh24-away", "why": "resign"},
        {"do": "wheelClick", "name": "wh24-lone", "parts": "up"}, *wh_let_go("wh24-rel"), {"do": "wheelClick", "name": "wh24-next"},
        # 25: the left press on the card taken, then a right click, then the left release: the right one goes on, the
        # left release is taken
        {"do": "wheelOver", "which": "handle"}, *wh_press("wh25"), {"do": "wheelClick", "name": "wh25-down", "parts": "down"},
        {"do": "wheelClick", "name": "wh25-right", "button": "right"}, {"do": "wheelClick", "name": "wh25-leftup", "parts": "up"},
        *wh_let_go("wh25-rel"),
        # 26: the left press on a card taken, the cards opened again, the right press on a card taken: both releases
        # taken (each button's own)
        *wh_press("wh26"), {"do": "wheelClick", "name": "wh26-left", "parts": "down"}, *wh_let_go("wh26-rel"), *wh_press("wh26b"),
        {"do": "wheelClick", "name": "wh26-right", "button": "right", "parts": "down"},
        {"do": "wheelClick", "name": "wh26-rightup", "button": "right", "parts": "up"}, {"do": "wheelClick", "name": "wh26-leftup", "parts": "up"},
        *wh_let_go("wh26b-rel"),
        # 27: the left press on a card taken, its release never sent; the next left click on the handle goes on whole
        # (the release taken forgotten at that button's next press)
        *wh_press("wh27"), {"do": "wheelClick", "name": "wh27-down", "parts": "down"}, *wh_let_go("wh27-rel"),
        {"do": "wheelClick", "name": "wh27-handle"},
        {"do": "wheelAt"},
        # 16: the panel closed: a click on the chat panel's handle: the cards closed unsent, the panel kept (the click
        # lands on what was shown)
        {"do": "close"}, *wh_press("wh16"), wh_move("wh16-right", 60, 0), {"do": "wheelClick", "name": "wh16-click"}, *wh_let_go("wh16-up"),
        # 17, 18, 19: the panel closed: resign, Esc, w: the cards closed unsent and the panel closed again
        {"do": "close"}, *wh_press("wh17"), wh_move("wh17-right", 60, 0), {"do": "wheelResign", "name": "wh17-resign"}, *wh_let_go("wh17-up"),
        *wh_press("wh18"), wh_ev("wh18-esc", "down", ["shift"], "\u001b", 53), wh_ev("wh18-esc-up", "up", ["shift"], "\u001b", 53),
        *wh_let_go("wh18-up"),
        *wh_press("wh19"), wh_move("wh19-dir", 0, -60), wh_ev("wh19-noshift", "flags", []), wh_ev("wh19-w", "down", [], "w", 13),
        wh_ev("wh19-w-up", "up", [], "w", 13), wh_ev("wh19-up", "up", [], "v", 9), {"do": "part", "name": "onSubmit"},
        # 20: another part selected while the cards are up: closed unsent, the panel closed again
        *wh_press("wh20"), {"do": "part", "name": "PasswordStrength"}, {"do": "wheelLine", "name": "wh20-part"}, *wh_let_go("wh20-up"),
        {"do": "part", "name": "onSubmit"},
        # 21: another page while the cards are up (the part's page): closed unsent, the panel closed again
        *wh_press("wh21"), {"do": "partPage", "name": "onSubmit"}, {"do": "wheelLine", "name": "wh21-page"}, *wh_let_go("wh21-up"),
        {"do": "board"}, {"do": "part", "name": "onSubmit"},
        # 28 (I12g): ⇧W tapped (its page not opened yet: the step clock held), then ⇧V: the run opens its page first,
        # the cards come up on it, and they stay when the clock goes past the run's 0.15 s; let go unmoved
        {"do": "stepManual"}, wh_ev("wh28-z", "down", [], "z", 6), wh_ev("wh28-z-up", "up", [], "z", 6),   # the list: the tree
        {"do": "file", "rel": WH_STEP_FROM}, {"do": "wheelPage", "name": "wh28-a"},
        # the key input on the scenario's clock from W's press to V's (W repeats: a real pause past 0.2 s would step
        # once more), then the session's clock again
        {"do": "wheelClock", "name": "wh28-clock", "at": "0"},
        wh_ev("wh28-W-shift", "flags", ["shift"]), wh_ev("wh28-W", "down", ["shift"], "W", 13), wh_ev("wh28-W-up", "up", ["shift"], "W", 13),
        wh_ev("wh28", "down", ["shift"]), {"do": "wheelPage", "name": "wh28"}, {"do": "stepAdvance", "s": 0.2},
        {"do": "wheelLine", "name": "wh28-later"}, *wh_let_go("wh28-up"), {"do": "wheelClock", "name": "wh28-real", "at": "real"},
        # 29 (I12g): the button 3 on a tab not in front: the strip closes it, the cards close unsent (the panel the
        # press opened kept, as a click off the cards); V let go after it sends nothing
        *wh_press("wh29"), wh_move("wh29-right", 60, 0), {"do": "wheelStrip", "name": "wh29-strip"}, *wh_let_go("wh29-up"),
        {"do": "close"}, {"do": "board"}, {"do": "part", "name": "onSubmit"},
        # 30 (I12h): pressed where a card covers a tab not in front; the button 3 on that card (over the tab): taken
        # with its release, no tab closed, the cards closed unsent (the panel kept); V let go sends nothing
        {"do": "wheelOver", "which": "tab"}, *wh_press("wh30"), {"do": "wheelStrip", "name": "wh30-strip"}, *wh_let_go("wh30-up"),
        {"do": "close"}, {"do": "wheelAt"},
        # 13: A's board in front with project B picked (another project's tab): act's check refuses the press once
        # (I2f), no cards; its release sends nothing. Picking B shows B's remembered page or its welcome page (I4), so
        # A's board tab is brought to the front first
        {"do": "foreign"}, {"do": "project", "id": "cvtest000002"}, {"do": "tabSelect", "view": "board", "project": PROJECT}, *wh_press("wh13"), {"do": "foreign"}, *wh_let_go("wh13-up"),
        {"do": "foreign"}, {"do": "project", "id": PROJECT},
        # 10: the panel open, the fake viz without the session: refused, no cards, a beep, G's words on the band
        {"do": "open"}, {"do": "focusTo", "which": "page"}, {"do": "pause", "name": "notarget"}, {"do": "targets"}, *wh_press("wh10"), {"do": "status"}, *wh_let_go("wh10-up"),
        # 11: the focus in the chat's input: ⇧V types V
        {"do": "focusTo", "which": "input"}, *wh_press("wh11"), *wh_let_go("wh11-up"),
    ]


def wh_no_target(c, snap, name, so_far):
    if name == "notarget":
        d = json.loads(snap.read_text(encoding="utf-8"))
        d["rev"] = d.get("rev", 1) + 1
        d["slices"]["sessions"] = []
        snap.write_text(json.dumps(d, ensure_ascii=False), encoding="utf-8")


WH_STEP_FROM, WH_STEP_TO = "web/src/helpers/PasswordStrength.ts", "web/src/helpers/EmailNormalizer.ts"   # 28: ⇧W from, to
WH_LONG = "web/tests/unit/generated/register.branches.test.ts"   # I12k: a page of code whose lines reach below the middle
WH_HINT = "向きを選んで ⇧V を離すと送る · 動かさずに離すと送らない"
WH_ENDED = "この送り先には送れない（終了している）。送り先を選び直す"
WH_METHOD = ["この部品の分岐を説明して", "spec と実装のずれを探して", "足りないテストのケースを挙げて",
             "テストが効いていない分岐があれば、その理由を調べて", "この部品の変更に問題がないか確かめて"]
WH_NONE = ["この画面の構成を説明して", "未計測の分岐をまとめて", "対処が必要な所を優先順に並べて"]


def wh_want() -> list[str]:
    """the VWHEEL lines in order, written from 12 14 (I12-spec 4)"""
    out = []
    st = {"open": 0, "cards": 0, "sel": "-", "sent": 0, "band": "-", "beep": 0, "panel": 0, "draws": 0, "text": '""'}
    def w(name, **kw):
        st.update(kw)
        out.append(f"VWHEEL {name} open={st['open']} cards={st['cards']} sel={st['sel']} sent={st['sent']} band={st['band']}"
                   f" beep={st['beep']} panel={st['panel']} draws={st['draws']} moves={st['open']} text={st['text']}")
    hint, up = json.dumps(WH_HINT, ensure_ascii=False), dict(open=1, cards=5, sel="-")
    shut = dict(open=0, cards=0, sel="-", band="-")
    # 12: Esc first (nothing selected); three cards, the panel opened by it; let go unmoved: closed again
    w("wh12-esc"); w("wh12-esc-up"); w("wh12-shift")
    w("wh12", open=1, cards=3, band=hint, panel=1)
    w("wh12-up", **shut, panel=0); w("wh12-up-noshift")
    # 1: five cards, the panel opened, the input's abc
    w("wh1-shift", text='"abc"'); w("wh1", **up, band=hint, panel=1)
    # 2: the dead zone, then up, right, the centre, up; a move inside the same card is not drawn
    w("wh2-10"); w("wh2-up", sel=1, draws=1); w("wh2-right", sel=2, draws=2); w("wh2-centre", sel="-", draws=3)
    w("wh2-up2", sel=1, draws=4); w("wh2-up70")
    # 3: sent once, the panel stays open, abc kept
    w("wh3", **shut, sent=1); w("wh3-noshift")
    # 4: unmoved: nothing sent, no beep (the panel was open before: it stays)
    w("wh4-shift"); w("wh4", **up, band=hint); w("wh4-up", **shut); w("wh4-up-noshift")
    # 5: resign: closed unsent; the release after it nothing
    w("wh5-shift"); w("wh5", **up, band=hint); w("wh5-right", sel=2, draws=5); w("wh5-resign", **shut); w("wh5-up"); w("wh5-up-noshift")
    # 6: Esc: closed unsent; the releases after it nothing
    w("wh6-shift"); w("wh6", **up, band=hint); w("wh6-dir", sel=1, draws=6); w("wh6-esc", **shut); w("wh6-esc-up"); w("wh6-up")
    w("wh6-up-noshift")
    # 7: ⇧ let go (still up), then w: closed unsent; the releases after it nothing
    w("wh7-shift"); w("wh7", **up, band=hint); w("wh7-dir", sel=1, draws=7); w("wh7-noshift"); w("wh7-w", **shut); w("wh7-w-up")
    w("wh7-up")
    # 8: the second card; ⇧ let go first, then v: sent
    w("wh8-shift"); w("wh8", **up, band=hint); w("wh8-dir", sel=2, draws=8); w("wh8-noshift"); w("wh8-up", **shut, sent=2)
    # 9: the panel closed first: sent, the panel open
    w("wh9-shift", panel=0); w("wh9", **up, band=hint, panel=1); w("wh9-dir", sel=1, draws=9); w("wh9-up", **shut, sent=3)
    w("wh9-up-noshift")
    # 14: the up card's right end: the up card; back to the centre: none, nothing sent
    w("wh14-shift"); w("wh14", **up, band=hint); w("wh14-upright", sel=1, draws=10); w("wh14-centre", sel="-", draws=11)
    w("wh14-up", **shut); w("wh14-up-noshift")
    # 15: near the bottom: the down card's right end: the down card
    w("wh15-shift"); w("wh15", **up, band=hint); w("wh15-down", sel=3, draws=12); w("wh15-moved", sel=2, draws=13)
    w("wh15-centre", sel="-", draws=14); w("wh15-up", **shut); w("wh15-up-noshift")
    # 22: a click on a card over the send button: closed unsent, the click taken, the panel kept
    w("wh22-shift"); w("wh22", **up, band=hint); w("wh22-click", **shut); w("wh22-up"); w("wh22-up-noshift")
    # 23: a right click on a card: closed unsent, the panel kept
    w("wh23-shift"); w("wh23", **up, band=hint); w("wh23-click", **shut); w("wh23-up"); w("wh23-up-noshift")
    # 24, 25: the releases (CHAT wheel lines); the cards closed at the left press
    w("wh24-shift"); w("wh24", **up, band=hint); w("wh24-down", **shut); w("wh24-away"); w("wh24-lone"); w("wh24-rel")
    w("wh24-rel-noshift"); w("wh24-next")
    w("wh25-shift"); w("wh25", **up, band=hint); w("wh25-down", **shut); w("wh25-right"); w("wh25-leftup"); w("wh25-rel")
    w("wh25-rel-noshift")
    # 26: two presses taken, both releases taken; 27: a press taken, its release never sent, a click on the handle
    w("wh26-shift"); w("wh26", **up, band=hint); w("wh26-left", **shut); w("wh26-rel"); w("wh26-rel-noshift")
    w("wh26b-shift"); w("wh26b", **up, band=hint); w("wh26-right", **shut); w("wh26-rightup"); w("wh26-leftup")
    w("wh26b-rel"); w("wh26b-rel-noshift")
    w("wh27-shift"); w("wh27", **up, band=hint); w("wh27-down", **shut); w("wh27-rel"); w("wh27-rel-noshift"); w("wh27-handle")
    # 16: a click: closed unsent, the panel the press opened kept
    w("wh16-shift", panel=0); w("wh16", **up, band=hint, panel=1); w("wh16-right", sel=2, draws=15); w("wh16-click", **shut)
    w("wh16-up"); w("wh16-up-noshift")
    # 17: resign, 18: Esc, 19: w: closed unsent, the panel the press opened closed again
    w("wh17-shift", panel=0); w("wh17", **up, band=hint, panel=1); w("wh17-right", sel=2, draws=16); w("wh17-resign", **shut, panel=0)
    w("wh17-up"); w("wh17-up-noshift")
    w("wh18-shift"); w("wh18", **up, band=hint, panel=1); w("wh18-esc", **shut, panel=0); w("wh18-esc-up"); w("wh18-up")
    w("wh18-up-noshift")
    w("wh19-shift"); w("wh19", **up, band=hint, panel=1); w("wh19-dir", sel=1, draws=17); w("wh19-noshift")
    w("wh19-w", **shut, panel=0); w("wh19-w-up"); w("wh19-up")
    # 20: another part, 21: another page: closed unsent, the panel closed again
    w("wh20-shift"); w("wh20", **up, band=hint, panel=1); w("wh20-part", **shut, panel=0); w("wh20-up"); w("wh20-up-noshift")
    w("wh21-shift"); w("wh21", **up, band=hint, panel=1); w("wh21-page", **shut, panel=0); w("wh21-up"); w("wh21-up-noshift")
    # 28: ⇧W's run opened first, three cards (the code's) on its page, still up after the run's 0.15 s; let go unmoved
    w("wh28-z"); w("wh28-z-up"); w("wh28-clock"); w("wh28-W-shift"); w("wh28-W"); w("wh28-W-up")
    w("wh28", open=1, cards=3, band=hint, panel=1); w("wh28-later"); w("wh28-up", **shut, panel=0); w("wh28-up-noshift"); w("wh28-real")
    # 29: the strip's press closes the cards unsent, the panel kept; the release after it nothing
    w("wh29-shift"); w("wh29", open=1, cards=3, band=hint, panel=1); w("wh29-right", sel=2, draws=18); w("wh29-strip", **shut)
    w("wh29-up"); w("wh29-up-noshift")
    # 30: the button 3 on a card over the strip: the cards closed unsent, the panel kept; the release after it nothing
    w("wh30-shift", panel=0); w("wh30", **up, band=hint, panel=1); w("wh30-strip", **shut); w("wh30-up"); w("wh30-up-noshift")
    # 13: another project's tab: refused by act's check (CHAT foreign), no cards, nothing sent
    w("wh13-shift", panel=0); w("wh13"); w("wh13-up"); w("wh13-up-noshift")
    # 10: no session to send to: no cards, one beep, G's words on the band until the page moves
    ended = json.dumps(WH_ENDED, ensure_ascii=False)
    w("wh10-shift", panel=1); w("wh10", band=ended, beep=1); w("wh10-up"); w("wh10-up-noshift")
    # 11: in the chat's input: V typed, no cards
    w("wh11-shift"); w("wh11", text='"abcV"'); w("wh11-up"); w("wh11-up-noshift")
    return out


def tk_ev(name: str, kind: str, mods: list | None = None, ch: str = "t", code: int = 17, button: int = 0) -> dict:
    """12 18 (I7): a press (down), a release (up), the modifiers (flags), a button (button, buttonUp) or a key let go with
    no event (lift, liftButton) through the window; the line TALK <name> after it"""
    return {"do": "talkEv", "name": name, "kind": kind, "ch": ch, "code": code, "mods": mods or [], "button": button}


def tk_at(name: str, at: float, tick: bool = True) -> dict:
    """the key input's clock and chat.talk's at the time given (its timer's work done when tick)"""
    return {"do": "talkClock", "name": name, "at": str(at), "tick": tick}


def tk_say(text: str = "", partial: str = "", **kw) -> dict:
    return {"do": "talkScript", "text": text, "partial": partial, **kw}


TK_NAME = "3 · 会員登録の修正"            # SID with the number 3 (⌥3), as the band shows it


def tk_field(line: str, k: str) -> str | None:
    """a field of a TALK line: a JSON string as written (with its quotes), else up to the next space"""
    i = line.find(" " + k + "=")
    if i < 0:
        return None
    rest = line[i + len(k) + 2:]
    if rest.startswith('"'):
        _, end = json.JSONDecoder().raw_decode(rest)
        return rest[:end]
    return rest.split(" ")[0]


def tk_check(problems: list[str], tag: str, lines: list[str], want: list[tuple[str, dict]]) -> None:
    """the TALK <name> lines named in want, each with the fields written there (12 18, written by hand)"""
    got = {l.split(" ")[1]: l for l in lines if l.startswith("TALK ") and len(l.split(" ")) > 2 and "=" in l.split(" ")[2]}
    for name, fields in want:
        l = got.get(name)
        if l is None:
            problems.append(f"{tag} no line TALK {name}"); return
        for k, v in fields.items():
            g = tk_field(l, k)
            if g != v:
                problems.append(f"{tag} {name} {k}: expected {v!r}, got {g!r} ({l[:240]!r})"); return


def tk_main_steps() -> list:
    esc = lambda n, kind: tk_ev(n, kind, [], "\u001b", 53)
    return [
        {"do": "open"}, {"do": "target", "id": SID}, {"do": "close"}, {"do": "board"}, {"do": "part", "name": "onSubmit"},
        tk_at("tk0", 0), tk_ev("tk0-num", "down", ["opt"], "3", 20), tk_ev("tk0-num-up", "up", ["opt"], "3", 20),
        tk_ev("tk0-noopt", "flags", []), {"do": "text", "s": "abc"},
        # 1: pressed on onSubmit, PasswordStrength chosen while speaking, let go after 1 s: sent with the release's place
        tk_say("ボタンの色を確かめて", "ボタンの"), tk_ev("tk1-down", "down"), {"do": "part", "name": "PasswordStrength"},
        tk_at("tk1-1s", 1.0), tk_ev("tk1-up", "up"), {"do": "wait", "state": ARRIVED}, {"do": "lastMine"}, {"do": "targetNow"},
        tk_at("tk1-3s", 3.5), {"do": "talkIdle"},
        # 2 (a): 0.2 s; then 1 s with nothing heard
        tk_at("tk2-0", 10), tk_ev("tk2-down", "down"), tk_at("tk2-02", 10.2), tk_ev("tk2-up", "up"),
        tk_say(""), tk_at("tk2b-0", 20), tk_ev("tk2b-down", "down"), tk_at("tk2b-1", 21), tk_ev("tk2b-up", "up"),
        # 3 (b): the script fails with a text so far: after abc and a newline; one ⌘Z takes it alone
        tk_say("", "途中まで", fail=True), tk_at("tk3-0", 30), tk_ev("tk3-down", "down"), tk_at("tk3-1", 31), tk_ev("tk3-up", "up"),
        {"do": "talkUndo", "name": "tk3-undo"},
        # the last text not made in 5 s: (b) at 5 s from the release
        tk_say("来ない文", "遅い文", noFinal=True), tk_at("tk3b-0", 40), tk_ev("tk3b-down", "down"), tk_at("tk3b-1", 41),
        tk_ev("tk3b-up", "up"), tk_at("tk3b-59", 45.9), tk_at("tk3b-61", 46.1), {"do": "talkUndo", "name": "tk3b-undo"},
        # 5: Esc while speaking, and while making the text: nothing sent, nothing added, no beep
        tk_say("取り消す文", "取り消す"), tk_at("tk5-0", 50), tk_ev("tk5-down", "down"), esc("tk5-esc", "down"), esc("tk5-esc-up", "up"),
        tk_at("tk5-1", 51), tk_ev("tk5-up", "up"),
        tk_say("来ない文", "", noFinal=True), tk_at("tk5b-0", 60), tk_ev("tk5b-down", "down"), tk_at("tk5b-1", 61), tk_ev("tk5b-up", "up"),
        esc("tk5b-esc", "down"), esc("tk5b-esc-up", "up"), tk_at("tk5b-7", 67),
        # 12: while speaking q, a number (5, empty: refused as talking, not as empty), the target step, the project
        # step and ⇧V are refused; the target and project stay
        tk_say("番号の断り"), tk_at("tk12-0", 70), tk_ev("tk12-down", "down"), tk_ev("tk12-q", "down", [], "q", 12),
        tk_ev("tk12-q-up", "up", [], "q", 12), tk_ev("tk12-5", "down", [], "5", 23), tk_ev("tk12-5-up", "up", [], "5", 23),
        {"do": "target", "id": SID_B}, {"do": "talkLine", "name": "tk12-target"},
        {"do": "project", "id": "cvtest000002"}, {"do": "talkLine", "name": "tk12-project"},
        tk_ev("tk12-shift", "flags", ["shift"]), tk_ev("tk12-V", "down", ["shift"], "V", 9), tk_ev("tk12-V-up", "up", ["shift"], "V", 9),
        tk_ev("tk12-noshift", "flags", []), tk_at("tk12-1", 71), tk_ev("tk12-up", "up"), {"do": "wait", "state": ARRIVED},
        # 18: t speaking, the button 4 pressed and let go: refused, t goes on and sends on its release
        tk_say("源の文"), tk_at("tk18-0", 80), tk_ev("tk18-down", "down"), tk_ev("tk18-b4", "button", button=4),
        tk_ev("tk18-b4-up", "buttonUp", button=4), tk_at("tk18-1", 81), tk_ev("tk18-up", "up"), {"do": "wait", "state": ARRIVED},
        # 18: the button 4 speaking, t refused, ⌘ with t held: the button's not cancelled; sent on the button's release
        tk_say("ボタンの文"), tk_at("tk18b-0", 90), tk_ev("tk18b-down", "button", button=4), tk_ev("tk18b-t", "down"),
        tk_ev("tk18b-cmd", "flags", ["cmd"]), tk_ev("tk18b-nocmd", "flags", []), tk_ev("tk18b-t-up", "up"), tk_at("tk18b-1", 91),
        tk_ev("tk18b-up", "buttonUp", button=4), {"do": "wait", "state": ARRIVED},
        # 15: nothing left once the words' 2 s are over
        tk_at("tk15", 95), {"do": "talkIdle"},
    ]


def tk_main_want() -> list[tuple[str, dict]]:
    band = lambda s: json.dumps(s, ensure_ascii=False)
    listen = lambda t, heard="": band(f"聞き取り中 0:0{t}  → {TK_NAME} · 離すと送る  " + (heard + "  " if heard else "") + "Esc で取り消す")
    return [
        ("tk0", dict(run="0", sent="0", panel="0")),
        ("tk1-down", dict(run="1", active="1", sent="0", band=listen(0, "ボタンの"), panel="0", focus="page", text='"abc"')),
        ("tk1-1s", dict(run="1", band=listen(1, "ボタンの"))),
        ("tk1-up", dict(run="0", active="0", sent="1", band=band("送りました → " + TK_NAME), beep="0", panel="1", focus="page", text='"abc"')),
        ("tk1-3s", dict(band="-")),
        ("tk2-02", dict(run="1")),
        ("tk2-up", dict(run="0", sent="1", band=band("押している間だけ聞き取ります。"), beep="1", text='"abc"')),
        ("tk2b-up", dict(run="0", sent="1", band=band("聞き取れませんでした。"), beep="2", text='"abc"')),
        ("tk3-up", dict(run="0", sent="1", band=band("聞き取りに失敗したので、送っていません。入力欄に入れました。"), beep="3",
                        text=band("abc\n途中まで"))),
        ("tk3-undo", dict(text='"abc"')),
        ("tk3b-up", dict(run="2", active="1", band=band(f"文字にしています…  → {TK_NAME} · 離すと送る  遅い文  Esc で取り消す"))),
        ("tk3b-59", dict(run="2")),
        ("tk3b-61", dict(run="0", active="0", sent="1", beep="4", band=band("聞き取りに失敗したので、送っていません。入力欄に入れました。"),
                         text=band("abc\n遅い文"))),
        ("tk3b-undo", dict(text='"abc"')),
        ("tk5-esc", dict(run="0", active="0", sent="1", band=band("取り消しました。"), beep="4", text='"abc"')),
        ("tk5-up", dict(run="0", sent="1", beep="4", text='"abc"')),
        ("tk5b-up", dict(run="2")),
        ("tk5b-esc", dict(run="0", sent="1", band=band("取り消しました。"), beep="4", text='"abc"')),
        ("tk5b-7", dict(run="0", sent="1", beep="4", text='"abc"')),
        ("tk12-q", dict(run="1", refused="1", beep="5")),
        ("tk12-5", dict(run="1", refused="2", beep="6")),
        ("tk12-target", dict(run="1", refused="3", beep="7")),
        ("tk12-project", dict(run="1", refused="4", beep="8")),
        ("tk12-V", dict(run="1", refused="5", beep="9")),
        ("tk12-up", dict(run="0", sent="2", band=band("送りました → " + TK_NAME), beep="9")),
        ("tk18-b4", dict(run="1", beep="10")),
        ("tk18-b4-up", dict(run="1", sent="2")),
        ("tk18-up", dict(run="0", sent="3", band=band("送りました → " + TK_NAME))),
        ("tk18b-down", dict(run="1", sent="3", beep="10")),
        ("tk18b-t", dict(run="1", beep="11")),
        ("tk18b-cmd", dict(run="1")),
        ("tk18b-t-up", dict(run="1")),
        ("tk18b-up", dict(run="0", sent="4", band=band("送りました → " + TK_NAME), beep="11")),
        ("tk15", dict(run="0", band="-")),
    ]


@case("T-TK")
def tk_main(problems):
    """12 18 (I7): 1, 2, 3, 5, 12, 15, 18"""
    lines, c = wh_run("tk", tk_main_steps())
    tk_check(problems, "T-TK", lines, tk_main_want())
    sends = [l for l in lines if l.startswith("CHAT send ")]
    need(problems, len(sends) == 4 and all(field(l, "spoken") == "1" and field(l, "target") == SID for l in sends), f"T-TK sends {sends}")
    mine = find(lines, "CHAT mine ")
    need(problems, len(mine) == 1 and "話した文: ボタンの色を確かめて" in mine[0] and "添えた情報: PasswordStrength" in mine[0], f"T-TK mine {mine}")
    need(problems, find(lines, "TALK idle ") == ["TALK idle engine=nil recognizer=nil timers=0"] * 2, f"T-TK idle {find(lines, 'TALK idle ')}")
    need(problems, len(find(lines, "TALK no-script")) == 0, "T-TK no-script")


@case("T-TK-LK")
def tk_layouts(problems):
    """03 15.12: emacs's Ctrl-G and wordstar's Ctrl-U (input.cancel) give up the words being spoken and chat.wheel's cards,
    as Esc: M and V are held with their ⇧, so the key comes with ⇧ too. Nothing is sent, there or at the release; the
    key is taken (no beep of page.cancel). fps has no such key: Ctrl-G while speaking leaves it speaking, and it is sent.
    keys.json's q for input.cancel gives up on the page (also as Q, with ⇧M held), and is a letter in the chat's input"""
    def run(preset: str, ch: str, code: int, talk: tuple[str, int, list]) -> list[str]:
        t, tcode, tmods = talk
        cancel = lambda n, kind: tk_ev(n, kind, ["ctrl", "shift"], ch.upper(), code)
        steps = [{"do": "open"}, {"do": "target", "id": SID}, {"do": "close"},
                 tk_at("lk0", 0), tk_say("取り消す文", "取り消す"), tk_ev("lk1-shift", "flags", tmods), tk_ev("lk1-down", "down", tmods, t, tcode),
                 tk_at("lk1-1s", 1), cancel("lk1-cancel", "down"), cancel("lk1-cancel-up", "up"), tk_at("lk1-2s", 2),
                 tk_ev("lk1-up", "up", tmods, t, tcode), tk_ev("lk1-noshift", "flags", []), tk_at("lk1-after", 5),
                 *wh_press("lk2"), wh_ev("lk2-cancel", "down", ["ctrl", "shift"], ch.upper(), code),
                 wh_ev("lk2-cancel-up", "up", ["ctrl", "shift"], ch.upper(), code), *wh_let_go("lk2-up")]
        return wh_run("lk-" + preset, steps, keys_json={"format": "jui-codeview-keys", "version": 1, "preset": preset})[0]
    for preset, ch, code in (("emacs", "g", 5), ("wordstar", "u", 32)):
        lines = run(preset, ch, code, ("M", 46, ["shift"]))
        tk_check(problems, f"T-TK-LK {preset}", lines, [
            ("lk1-1s", dict(run="1", sent="0")),
            ("lk1-cancel", dict(run="0", sent="0", beep="0", band=json.dumps("取り消しました。", ensure_ascii=False))),
            ("lk1-after", dict(run="0", sent="0", beep="0"))])
        wheel = {n: next((l for l in lines if l.startswith(f"VWHEEL {n} ")), "") for n in ("lk2", "lk2-cancel", "lk2-up-noshift")}
        got = {n: (field(l, "open"), field(l, "sent"), field(l, "beep")) for n, l in wheel.items()}
        need(problems, got == {"lk2": ("1", "0", "0"), "lk2-cancel": ("0", "0", "0"), "lk2-up-noshift": ("0", "0", "0")}, f"T-TK-LK {preset} cards {got}")
        need(problems, not any(l.startswith("CHAT send ") for l in lines), f"T-TK-LK {preset} sends")
        hint = f"Ctrl-{ch.upper()} で取り消す"
        need(problems, hint in next((l for l in lines if l.startswith("TALK lk1-1s ")), ""), f"T-TK-LK {preset}: the band without {hint}")
    lines = run("fps", "g", 5, ("t", 17, []))
    tk_check(problems, "T-TK-LK fps", lines, [("lk1-cancel", dict(run="1", sent="0")), ("lk1-up", dict(run="0", sent="1"))])
    say = lambda n, at: [tk_at(n + "-0", at), tk_say("取り消す文", "取り消す", holdFinal=True), tk_ev(n + "-down", "button", button=4),
                         tk_at(n + "-1s", at + 1), tk_ev(n + "-up", "buttonUp", button=4)]
    q = lambda n, ch, mods: [tk_ev(n, "down", mods, ch, 12), tk_ev(n + "-up", "up", mods, ch, 12)]
    steps = [{"do": "open"}, {"do": "target", "id": SID}, {"do": "focusTo", "which": "page"}, *say("lk3", 0), *q("lk3-q", "q", []),
             *say("lk4", 10), *q("lk4-q", "Q", ["shift"]), {"do": "focusTo", "which": "input"}, *say("lk5", 20), *q("lk5-q", "q", []),
             tk_ev("lk5-g", "down", ["ctrl"], "g", 5)]
    lines = wh_run("lk-own", steps, keys_json={"format": "jui-codeview-keys", "version": 1, "preset": "emacs",
                                               "bindings": {"input.cancel": ["q", "ctrl+g"]}})[0]
    tk_check(problems, "T-TK-LK q", lines, [
        ("lk3-up", dict(run="2", sent="0")), ("lk3-q", dict(run="0", sent="0", focus="page")),
        ("lk4-up", dict(run="2", sent="0")), ("lk4-q", dict(run="0", sent="0")),
        ("lk5-up", dict(run="2", sent="0", focus="input")), ("lk5-q", dict(run="2", sent="0", focus="input")), ("lk5-g", dict(run="0", sent="0"))])
    # the band names the key that cancels where the focus is
    for n, hint in (("lk3-1s", "q で取り消す"), ("lk5-1s", "Ctrl-G で取り消す")):
        line = next((l for l in lines if l.startswith(f"TALK {n} ")), "")
        need(problems, "  " + hint in line, f"T-TK-LK q: the band at {n} without {hint}: {line[:300]}")


@case("T-RC")
def rc_gate(problems):
    """05 11.3 (a): the scenario REC (the video's frames) sends only, and only when its sandbox holds the fake viz's
    home: a in the case's folder (sent to the fake viz, no merge), b with a sandbox that does not hold it (not sent).
    a also: the first frame before the steps at 0; each event's time, place and button; the views hit; a drag of a
    dur move (one move a frame); the pointer as the app reads it; a held s's repeats; the frames, their size and outs.jsonl (all written by hand).
    c, d: with REC.merge, the merge's confirm can merge in the case's folder (c) and not with a sandbox that holds
    the home (d)"""
    steps = [{"t": 0.0, "do": "move", "x": 400, "y": 120},
             # refused on the start page: v (the AI diff's look, on no diff) beeps and REC counts it; ⌥E (the editor)
             # starts nothing in a scenario, it is said only (03 openInEditor)
             {"t": 0.22, "do": "key", "key": "v"}, {"t": 0.31, "do": "key", "key": "e", "mods": ["opt"]},
             {"t": 0.1, "do": "open"}, {"t": 0.15, "do": "target", "id": SID}, {"t": 0.2, "do": "close"},
             {"t": 0.25, "do": "talkScript", "text": "見出しの文を確かめて", "partial": "見出しの"},
             {"t": 0.4, "do": "keyDown", "key": "t", "label": "T（押し続け）"}, {"t": 1.2, "do": "keyUp", "key": "t", "label": "T（押し続け）"},
             {"t": 1.7, "do": "down", "button": 1}, {"t": 1.75, "do": "move", "x": 420, "y": 140, "dur": 0.3},
             {"t": 2.1, "do": "up", "button": 1}, {"t": 2.15, "do": "pointer"},
             {"t": 2.2, "do": "scroll", "lines": -2}, {"t": 2.3, "do": "key", "key": "w", "mods": ["shift"]},
             {"t": 2.4, "do": "keyDown", "key": "s"}, {"t": 3.6, "do": "keyUp", "key": "s"},
             {"t": 3.7, "do": "move", "x": 440, "y": 160, "dur": 0.2}]
    # (type, label, x, y, button, t): the dur move eased in and out over 3 frames (fps 10): 2(1/3)^2, 1-(2/3)^2/2, 1
    want_events = [("pointer-move", "", 400, 120, None, 0.0),
                   ("key-down", "v", 400, 120, None, 0.22), ("key-up", "v", 400, 120, None, 0.30),
                   ("key-down", "⌥E", 400, 120, None, 0.31), ("key-up", "⌥E", 400, 120, None, 0.39),
                   ("key-down", "T（押し続け）", 400, 120, None, 0.4), ("hold", "T（押し続け）", 400, 120, None, 1.2),
                   ("key-up", "T（押し続け）", 400, 120, None, 1.2),
                   ("button-down", "クリック", 400, 120, 1, 1.7),
                   ("pointer-move", "", 404.44, 124.44, None, 1.85), ("pointer-move", "", 415.56, 135.56, None, 1.95),
                   ("pointer-move", "", 420, 140, None, 2.05),
                   ("button-up", "クリック", 420, 140, 1, 2.1), ("scroll", "ホイール", 420, 140, None, 2.2),
                   ("key-down", "⇧W", 420, 140, None, 2.3), ("key-up", "⇧W", 420, 140, None, 2.38),
                   ("key-down", "s", 420, 140, None, 2.4), ("hold", "s", 420, 140, None, 3.6), ("key-up", "s", 420, 140, None, 3.6),
                   # a dur move with no button held: one a frame, eased (1/2: 2(1/2)^2), as moves of the view under it
                   ("pointer-move", "", 430, 150, None, 3.8), ("pointer-move", "", 440, 160, None, 3.9)]
    want_hits = HITS_RC
    for tag, outside in (("a", False), ("b", True)):
        c = prepare(f"rc-{tag}")
        (c.dir / "shots").mkdir()
        keys = c.dir / "keys.json"                     # t is chat.talk's in fps
        keys.write_text(json.dumps({"format": "jui-codeview-keys", "version": 1, "preset": "fps"}) + "\n", encoding="utf-8")
        snap = snapshot(c, [session()])
        fake = start_fake(c, "ok", snap)
        try:
            body = {"size": [800, 500], "scale": 1, "fps": 10, "end": 4.0, "steps": steps, "prep": [{"t": 0, "do": "key", "key": "v"}]}
            config(c, "REC", steps, **{k: v for k, v in body.items() if k != "steps"},
                   **({"sandbox": str(c.dir / "state")} if outside else {}))
            # the env as video-rec.py gives it: XDG_STATE_HOME under the home, outside the sandbox (the send gate open)
            lines, _ = run_app(c, "REC", ["--keys", str(keys), "--shots", str(c.dir / "shots")],
                               extra_env={"XDG_STATE_HOME": str(home_of(c) / ".local" / "state")})
        finally:
            RA.stop(fake)
        posts = [json.loads(x) for x in (c.vizhome / "requests.jsonl").read_text(encoding="utf-8").splitlines()
                 if x.strip()] if (c.vizhome / "requests.jsonl").exists() else []
        sent = [r for r in posts if r.get("method") == "POST" and r.get("path") == "/api/review/send"]
        gate = find(lines, "REC gate ")
        if outside:
            need(problems, gate == ["REC gate send=0 merge=no reason=outside-sandbox"], f"T-RC b gate {gate}")
            need(problems, find(lines, "TALK unsent ") == ["TALK unsent why=outside-sandbox"], f"T-RC b unsent {find(lines, 'TALK unsent ')}")
            need(problems, not sent, f"T-RC b posts {len(sent)}")
        else:
            need(problems, gate == ["REC gate send=1 merge=no reason=outside-sandbox"], f"T-RC a gate {gate}")
            sends = find(lines, "CHAT send ")
            need(problems, len(sends) == 1 and field(sends[0], "spoken") == "1" and field(sends[0], "target") == SID, f"T-RC a sends {sends}")
            need(problems, len(sent) == 1, f"T-RC a posts {len(sent)}")
        need(problems, any(l.startswith("REC end frames=") for l in lines), f"T-RC {tag} no REC end")
        # the refused v counted (appBeep's hook): one beep at its time in the take, one in the prep; ⌥E said only.
        # b: the talk not sent (outside the sandbox) beeps too, at t's release
        want_beeps = ["REC beep t=0.220"] + (["REC beep t=1.200"] if outside else [])
        need(problems, find(lines, "REC beep ") == want_beeps, f"T-RC {tag} beeps {find(lines, 'REC beep ')}")
        beep_rows = [x for x in (c.dir / "shots" / "beeps.jsonl").read_text(encoding="utf-8").splitlines() if x.strip()]
        need(problems, len(beep_rows) == len(want_beeps), f"T-RC {tag} beeps.jsonl {beep_rows}")
        rec_end = find(lines, "REC end ")
        need(problems, len(rec_end) == 1 and f" beeps={len(want_beeps)} prepBeeps=1 " in rec_end[0], f"T-RC {tag} end {rec_end}")
        need(problems, find(lines, "EDITOR plan ") == ["EDITOR plan beep"], f"T-RC {tag} editor {find(lines, 'EDITOR plan ')}")
        # the size asked, below the window's least (review 10: REC lowers it)
        need(problems, any(l.startswith("REC begin size=800x500 ") for l in lines), f"T-RC {tag} begin {find(lines, 'REC begin ')}")
        # the first frame is the prep's end: drawn before the move at 0 is done
        order = [l for l in lines if l.startswith("REC first frame") or l.startswith("REC hit move")]
        need(problems, order[:1] == ["REC first frame"], f"T-RC {tag} first frame {order[:2]}")
        need(problems, find(lines, "REC pointer ") == ["REC pointer x=420 y=140"], f"T-RC {tag} pointer {find(lines, 'REC pointer ')}")
        hits = [l for l in lines if l.startswith("REC hit ")]
        need(problems, hits == want_hits, f"T-RC {tag} hits {hits}")
        evs = [json.loads(x) for x in (c.dir / "shots" / "events.jsonl").read_text(encoding="utf-8").splitlines() if x.strip()]
        # where the take goes (the project and the tab shown): the start page at the first frame; s held walks the
        # tree (4 rows) and its release opens the last row it stopped on, drawn at the frame after 3.6
        places = [(e["t"], e["label"]) for e in evs if e["type"] == "place"]
        need(problems, places == [(0, "cv-actions/ · はじめに"), (3.7, "cv-actions/ · jui.config.json")], f"T-RC {tag} places {places}")
        evs = [e for e in evs if e["type"] != "place"]
        got = [(e["type"], e["label"], round(e["x"], 2), round(e["y"], 2), e.get("button")) for e in evs]
        need(problems, got == [w[:5] for w in want_events], f"T-RC {tag} events {got}")
        late = [(e["type"], e["t"], w[5]) for e, w in zip(evs, want_events) if abs(e["t"] - w[5]) > 0.15]
        need(problems, not late, f"T-RC {tag} times {late}")
        held = [e.get("held", 0) for e in evs if e["type"] == "hold"]
        need(problems, len(held) == 2 and 0.7 <= held[0] <= 1.1 and 1.1 <= held[1] <= 1.3, f"T-RC {tag} held {held}")
        # s held 1.2 s with fps's repeat (delay 0.2, 20 a second, 40 after 1.0; the release first at 1.2): 24 repeats
        outs = [json.loads(x) for x in (c.dir / "shots" / "outs.jsonl").read_text(encoding="utf-8").splitlines() if x.strip()]
        reps = [o for x in outs for o in x["outs"] if o.startswith("REPEAT ")]
        need(problems, len(reps) == 24 and reps[-1].startswith("REPEAT cursor.down n=24 "), f"T-RC {tag} repeats {len(reps)} {reps[-1:]}")
        frames = [json.loads(x) for x in (c.dir / "shots" / "frames.jsonl").read_text(encoding="utf-8").splitlines() if x.strip()]
        pngs = sorted(p.name for p in (c.dir / "shots").glob("f*.png"))
        need(problems, len(frames) == 40 and pngs == [f"f{f['n']:06d}.png" for f in sorted(frames, key=lambda f: f["n"])],
             f"T-RC {tag} frames {len(frames)} pngs {len(pngs)}")
        head = (c.dir / "shots" / "f000000.png").read_bytes()[:24]
        wh = struct.unpack(">II", head[16:24]) if head[12:16] == b"IHDR" else None
        need(problems, wh == (800, 500), f"T-RC {tag} png size {wh}")
    for tag, wide in (("c", False), ("d", True)):
        c = prepare(f"rc-{tag}")
        (c.dir / "shots").mkdir()
        snap = snapshot(c, [session()])
        fake = start_fake(c, "ok", snap)
        try:
            # d: build/chat holds the case and the home given to the app (home_of): a merge there is refused
            config(c, "REC", [{"t": 0.5, "do": "key", "key": "escape"}], size=[900, 560], scale=1, fps=10, end=1.0, merge=True,
                   prep=[{"t": 0, "do": "mergeConfirm", "branch": "feat/register-409"}], **({"sandbox": str(BUILD)} if wide else {}))
            lines, _ = run_app(c, "REC", ["--shots", str(c.dir / "shots")])
        finally:
            RA.stop(fake)
        gate = find(lines, "REC gate ")
        dialog = find(lines, "ACTION merge dialog ")
        if wide:
            need(problems, len(gate) == 1 and " merge=no " in gate[0], f"T-RC d gate {gate}")
            need(problems, dialog == ["ACTION merge dialog mode=disabled code=outside-sandbox"], f"T-RC d dialog {dialog}")
        else:
            need(problems, len(gate) == 1 and " merge=yes " in gate[0], f"T-RC c gate {gate}")
            need(problems, find(lines, "REC mergeConfirm ") == ['REC mergeConfirm button="マージする" enabled=1'], f"T-RC c button {find(lines, 'REC mergeConfirm ')}")
            need(problems, dialog == ["ACTION merge dialog mode=run warn=-"], f"T-RC c dialog {dialog}")
        need(problems, not any(l.startswith("ACTION merge exec") for l in lines), f"T-RC {tag} merged")
    # e: REC launched without its own state folder, transcripts folder or viz home (the person's would be used) is
    # refused before anything
    # each with XDG_STATE_HOME under its fake home as video-rec.py gives it: the run's own is not passed on (the app
    # reads viz before it refuses; 6.1)
    for form, kw in (("state", {"state_dir": False}), ("transcripts", {"transcripts": False}), ("vizhome", {"extra_env": {"JUI_VIZ_HOME": None}})):
        c = prepare(f"rc-e-{form}")
        kw = {**kw, "extra_env": {**kw.get("extra_env", {}), "XDG_STATE_HOME": str(home_of(c) / ".local" / "state")}}
        (c.dir / "shots").mkdir()
        config(c, "REC", [{"t": 0.1, "do": "key", "key": "escape"}], size=[800, 500], scale=1, fps=10, end=0.5)
        lines, _ = run_app(c, "REC", ["--shots", str(c.dir / "shots")], **kw)
        need(problems, find(lines, "REC refused ") == ["REC refused not-isolated"], f"T-RC e {form} refused {find(lines, 'REC refused ')}")
        need(problems, not find(lines, "REC begin ") and not find(lines, "REC gate "), f"T-RC e {form} began {find(lines, 'REC begin ')}")
        need(problems, not list((c.dir / "shots").iterdir()), f"T-RC e {form} shots {sorted(p.name for p in (c.dir / 'shots').iterdir())}")


# the views T-RC a's pointer meets (by hand, from the page REC shows at 800×500: both places are on the start page's
# text, a text view that tracks its press, so the drag and the release are taken with the press and hit no view again)
HITS_RC = ["REC hit move CodeTextView", "REC hit down CodeTextView", "REC hit scroll CodeTextView",
           "REC hit move CodeTextView", "REC hit move CodeTextView"]


def tk_snap(c, snap, name, so_far):
    """12 18 (T-TK): at a pause, the fake viz's session changed (relayoff, ended) or its answers let go (gate)"""
    if name == "gate":
        (c.dir / "gate").write_text("", encoding="utf-8")
        return
    d = json.loads(snap.read_text(encoding="utf-8"))
    d["rev"] = d.get("rev", 1) + 1
    if name == "gone":                              # I7b: the session no longer in viz (so not in the list)
        d["slices"]["sessions"] = [x for x in d["slices"]["sessions"] if x["id"] != SID]
        snap.write_text(json.dumps(d, ensure_ascii=False), encoding="utf-8")
        return
    for x in d["slices"]["sessions"]:
        if x["id"] == SID:
            x.update({"relayoff": {"relay": False}, "ended": {"relay": True, "status": "ended"}}[name])
    snap.write_text(json.dumps(d, ensure_ascii=False), encoding="utf-8")


def tk_start(text: str = "abc") -> list:
    return [{"do": "open"}, {"do": "target", "id": SID}, {"do": "close"}, {"do": "board"}, {"do": "part", "name": "onSubmit"},
            tk_at("tk0", 0), {"do": "text", "s": text}]


def tk_talk(tag: str, at: float, said: str, partial: str = "", read: bool = False, **kw) -> list:
    """said spoken from at for 1 s (t); read: the press's read of viz waited for"""
    return [tk_say(said, partial, **kw), tk_at(tag + "-0", at), tk_ev(tag + "-down", "down"),
            *([{"do": "talkRead", "name": tag + "-read"}] if read else []), tk_at(tag + "-1", at + 1), tk_ev(tag + "-up", "up")]


TK_B = lambda s: json.dumps(s, ensure_ascii=False)
TK_SID_NAME = "会員登録の修正"


@case("T-TK-c")
def tk_c(problems):
    """12 18 (I7) 4 (c): the session cannot take it as the press's read finds (relay taken off, ended); (b) with
    nothing heard: its words without the input's part"""
    steps = [*tk_start(), {"do": "pause", "name": "relayoff"}, *tk_talk("tk4r", 0, "受け取れない文", read=True),
             {"do": "pause", "name": "ended"}, *tk_talk("tk4e", 10, "終わった先へ", read=True),
             *tk_talk("tk4b", 20, "", fail=True)]
    lines, c = wh_run("tkc", steps, env={"SHOT_PROTOCOL": "1"}, on_pause=tk_snap)
    relay, ended = "viz から受け取る設定になっていない", "終了している"
    tk_check(problems, "T-TK-c", lines, [
        ("tk4r-read", dict(run="1", band=TK_B(f"聞き取り中 0:00  {TK_SID_NAME} には送れません（{relay}）· 離すと入力欄に入れます  Esc で取り消す"))),
        ("tk4r-up", dict(run="0", active="0", sent="0", band=TK_B(f"{TK_SID_NAME} には送れません（{relay}）。入力欄に入れました。"),
                         beep="1", panel="1", focus="page", text=TK_B("abc\n受け取れない文"))),
        ("tk4e-read", dict(run="1", band=TK_B(f"聞き取り中 0:00  {TK_SID_NAME} には送れません（{ended}）· 離すと入力欄に入れます  Esc で取り消す"))),
        ("tk4e-up", dict(run="0", sent="0", band=TK_B(f"{TK_SID_NAME} には送れません（{ended}）。入力欄に入れました。"), beep="2",
                         text=TK_B("abc\n受け取れない文\n終わった先へ"))),
        ("tk4b-up", dict(run="0", sent="0", band=TK_B("聞き取りに失敗したので、送っていません。"), beep="3",
                         text=TK_B("abc\n受け取れない文\n終わった先へ"))),
    ])
    need(problems, not find(lines, "CHAT send "), f"T-TK-c sends {find(lines, 'CHAT send ')}")


@case("T-TK-none")
def tk_none(problems):
    """12 18 (I7) 4 (c): no target"""
    steps = [{"do": "board"}, {"do": "part", "name": "onSubmit"}, *tk_talk("tk4n", 0, "宛先の無い文")]
    lines, c = wh_run("tknone", steps, no_sessions=True)
    tk_check(problems, "T-TK-none", lines, [
        ("tk4n-down", dict(run="1", panel="0", band=TK_B("聞き取り中 0:00  送り先が無いので、離すと入力欄に入れます  Esc で取り消す"))),
        ("tk4n-up", dict(run="0", sent="0", band=TK_B("送り先が無いので、送っていません。入力欄に入れました。"), beep="1", panel="1",
                         focus="page", text=TK_B("宛先の無い文"))),
    ])


@case("T-TK-404")
def tk_404(problems):
    """12 18 (I7) 4: the fake's s404-session after the send: added after the text there, the band once more"""
    steps = [*tk_start(), *tk_talk("tk4f", 0, "届かない文"), {"do": "wait", "state": ["failed"]}, {"do": "talkLine", "name": "tk4f-after"}]
    lines, c = wh_run("tk404", steps, mode="s404-session")
    tk_check(problems, "T-TK-404", lines, [
        ("tk4f-up", dict(run="0", sent="1", band=TK_B("送りました → " + TK_SID_NAME), beep="0", text='"abc"')),
        ("tk4f-after", dict(sent="1", band=TK_B(f"{TK_SID_NAME} に届かなかったので、入力欄に入れました。"), text=TK_B("abc\n届かない文"))),
    ])


@case("T-TK-unknown")
def tk_unknown(problems):
    """12 18 (I7) 4, 9: unknown: nothing added (the watch's); the same text spoken twice: sent twice (no same-pending)"""
    steps = [*tk_start(), *tk_talk("tk9s", 0, "同じ文"), {"do": "wait", "state": ["unknown"]}, *tk_talk("tk9t", 10, "同じ文"),
             {"do": "wait", "state": ["unknown"]}, {"do": "talkLine", "name": "tk9-after"}]
    lines, c = wh_run("tkunknown", steps, mode="unknown")
    tk_check(problems, "T-TK-unknown", lines, [
        ("tk9s-up", dict(sent="1", band=TK_B("送りました → " + TK_SID_NAME))),
        ("tk9t-up", dict(sent="2", band=TK_B("送りました → " + TK_SID_NAME), beep="0")),
        ("tk9-after", dict(sent="2", text='"abc"')),
    ])
    sends = find(lines, "CHAT send ")
    need(problems, len(sends) == 2 and field(sends[0], "sha") == field(sends[1], "sha"), f"T-TK-unknown sends {sends}")


@case("T-TK-wait")
def tk_wait(problems):
    """12 18 (I7) 9: the first send waiting for its result: the second waits (no entry), the third goes to the input;
    the result: the one waiting goes"""
    steps = [*tk_start(), *tk_talk("tk9a", 0, "一つ目"), *tk_talk("tk9b", 10, "二つ目"), *tk_talk("tk9c", 20, "三つ目"),
             {"do": "pause", "name": "gate"}, {"do": "wait", "state": ARRIVED}, {"do": "talkLine", "name": "tk9-sent"},
             {"do": "wait", "state": ARRIVED}]
    lines, c = wh_run("tkwait", steps, env={"SHOT_PROTOCOL": "1"}, on_pause=tk_snap, gate=True)
    tk_check(problems, "T-TK-wait", lines, [
        ("tk9a-up", dict(sent="1", waiting="0", band=TK_B("送りました → " + TK_SID_NAME))),
        ("tk9b-up", dict(sent="1", waiting="1", band=TK_B("前の送信の結果を待って送ります → " + TK_SID_NAME), beep="0", text='"abc"')),
        ("tk9c-up", dict(sent="1", waiting="1", band=TK_B("前の送信の結果を待っているので、送っていません。入力欄に入れました。"), beep="1",
                         text=TK_B("abc\n三つ目"))),
        ("tk9-sent", dict(sent="2", waiting="0")),
    ])
    sends = find(lines, "CHAT send ")
    need(problems, len(sends) == 2, f"T-TK-wait sends {sends}")


@case("T-TK-wait2")
def tk_wait2(problems):
    """12 18 (I7) 9: the one waiting checked again when it goes: its target ended meanwhile: (c), into the input"""
    steps = [*tk_start(), *tk_talk("tk9w", 0, "一つ目"), *tk_talk("tk9x", 10, "待つ文"), {"do": "pause", "name": "ended"},
             {"do": "poll"}, {"do": "pause", "name": "gate"}, {"do": "wait", "state": ARRIVED}, {"do": "talkLine", "name": "tk9x-after"}]
    lines, c = wh_run("tkwait2", steps, env={"SHOT_PROTOCOL": "1"}, on_pause=tk_snap, gate=True)
    tk_check(problems, "T-TK-wait2", lines, [
        ("tk9x-up", dict(sent="1", waiting="1", beep="0")),
        ("tk9x-after", dict(sent="1", waiting="0", band=TK_B(f"{TK_SID_NAME} には送れません（終了している）。入力欄に入れました。"),
                            beep="1", text=TK_B("abc\n待つ文"))),
    ])
    need(problems, len(find(lines, "CHAT send ")) == 1, f"T-TK-wait2 sends {find(lines, 'CHAT send ')}")


@case("T-TK-10")
def tk_10(problems):
    """12 18 (I7) 10: the app menu's setting: what was spoken is added to the input (not sent), the focus left on the
    page, the band with chat.sendFromPage's key; prefs.json's chatTalkToInput (true only) read again on the next start"""
    steps = [*tk_start(), {"do": "talkPref"}, {"do": "talkPref", "toggle": "1"}, *tk_talk("tk10", 0, "入れる文"),
             {"do": "talkPref", "toggle": "1"}, {"do": "talkPref", "toggle": "1"}]
    lines, c = wh_run("tk10", steps)
    item = TK_B("話した文をすぐ送らずに入力欄に入れる")
    need(problems, find(lines, "PREFS chatTalkToInput") == [
        f'PREFS chatTalkToInput=false item={item} state=off key=""', f'PREFS chatTalkToInput=true item={item} state=on key=""',
        f'PREFS chatTalkToInput=false item={item} state=off key=""', f'PREFS chatTalkToInput=true item={item} state=on key=""'],
        f"T-TK-10 prefs {find(lines, 'PREFS chatTalkToInput')}")
    tk_check(problems, "T-TK-10", lines, [
        # 改め 3-9: while speaking with the setting on, the band says where it goes on the release
        ("tk10-down", dict(run="1", band=TK_B(f"聞き取り中 0:00  → {TK_SID_NAME} · 離すと入力欄に入れる  Esc で取り消す"))),
        ("tk10-up", dict(run="0", active="0", sent="0", band=TK_B("入力欄に入れました · ⌘Enter で送る"), beep="0", panel="1", focus="page",
                         text=TK_B("abc\n入れる文"))),
    ])
    need(problems, not find(lines, "CHAT send "), f"T-TK-10 sends {find(lines, 'CHAT send ')}")
    pf = c.dir / "state" / "prefs.json"
    kept = json.loads(pf.read_text(encoding="utf-8")) if pf.exists() else None
    need(problems, kept is not None and kept.get("chatTalkToInput") is True, f"T-TK-10 prefs.json {kept}")
    if kept is None:
        return
    raw = pf.read_bytes()

    def put(c2):
        (c2.dir / "state").mkdir(parents=True, exist_ok=True)
        (c2.dir / "state" / "prefs.json").write_bytes(raw)
    l2, c2 = wh_run("tk10b", [{"do": "talkPref"}, {"do": "talkPref", "toggle": "1"}], prep=put)
    need(problems, find(l2, "PREFS chatTalkToInput") == [f'PREFS chatTalkToInput=true item={item} state=on key=""',
                                                         f'PREFS chatTalkToInput=false item={item} state=off key=""'],
         f"T-TK-10 read again {find(l2, 'PREFS chatTalkToInput')}")
    pf2 = c2.dir / "state" / "prefs.json"
    k2 = json.loads(pf2.read_text(encoding="utf-8")) if pf2.exists() else None
    need(problems, k2 is not None and "chatTalkToInput" not in k2, f"T-TK-10 false not written {k2}")


@case("T-TK-13")
def tk_13(problems):
    """12 18 (I7) 13: the permissions (the fake's): undetermined: the first press held 0.3 s asks and hears nothing,
    then speech recognition's on the next; a short press asks nothing; denied (each); before macOS 26; no Japanese
    data: a beep and its words, and nothing on the release; then a press as always"""
    perm = lambda **kw: {"do": "talkPerm", **kw}
    press = lambda tag, at, *mid: [tk_at(tag + "-0", at), tk_ev(tag + "-down", "down"), *mid, tk_at(tag + "-1", at + 1), tk_ev(tag + "-up", "up")]
    steps = [*tk_start(""), tk_say("聞こえた文"),
             perm(mic="undetermined", speech="undetermined", micAnswer="granted", speechAnswer="granted"),
             *press("tk13a", 0, tk_at("tk13a-02", 0.2), tk_at("tk13a-03", 0.3)), perm(),
             *press("tk13b", 10, tk_at("tk13b-03", 10.3)), perm(),
             perm(mic="undetermined"), tk_at("tk13c-0", 20), tk_ev("tk13c-down", "down"), tk_ev("tk13c-up", "up"), tk_at("tk13c-03", 20.3), perm(),
             perm(mic="denied"), *press("tk13d", 30),
             perm(mic="granted", speech="denied"), *press("tk13e", 40),
             perm(speech="granted"), tk_say("古い OS", oldOS=True), *press("tk13f", 50),
             tk_say("データの無い文", noData=True), *press("tk13g", 60), {"do": "talkMic"},
             *tk_talk("tk13z", 70, "聞こえた文"), {"do": "wait", "state": ARRIVED}, {"do": "talkMic"}]
    lines, c = wh_run("tk13", steps)
    ask = TK_B("許可したら、もう一度押してください。")
    mic = TK_B("マイクを使う許可が無いので、聞き取れません。システム設定の『プライバシーとセキュリティ』→『マイク』でオンにしてください。")
    sp = TK_B("音声認識を使う許可が無いので、聞き取れません。システム設定の『プライバシーとセキュリティ』→『音声認識』でオンにしてください。")
    old = TK_B("この macOS では話して送ることができません（macOS 26 から）。")
    data = TK_B("日本語の聞き取りのデータがこの Mac にありません。")
    tk_check(problems, "T-TK-13", lines, [
        ("tk13a-down", dict(run="0", active="0", band="-", beep="0")),
        ("tk13a-02", dict(run="0", band="-")),
        ("tk13a-03", dict(run="0", active="0", band=ask, beep="0")),
        ("tk13a-up", dict(run="0", sent="0", band=ask, text='""')),
        ("tk13b-down", dict(run="0", band="-")),
        ("tk13b-03", dict(run="0", band=ask, beep="0")),
        ("tk13b-up", dict(run="0", sent="0", text='""')),
        ("tk13c-up", dict(run="0", band="-")),
        ("tk13c-03", dict(run="0", band="-", beep="0")),
        ("tk13d-down", dict(run="0", active="0", band=mic, beep="1")),
        ("tk13d-up", dict(run="0", sent="0", band=mic, beep="1", text='""')),
        ("tk13e-down", dict(run="0", band=sp, beep="2")),
        ("tk13e-up", dict(run="0", sent="0", beep="2")),
        ("tk13f-down", dict(run="0", band=old, beep="3")),
        ("tk13f-up", dict(run="0", sent="0", beep="3")),
        ("tk13g-down", dict(run="0", active="0", band=data, beep="4")),
        ("tk13g-up", dict(run="0", sent="0", band=data, beep="4", text='""')),
        ("tk13z-up", dict(run="0", sent="1", band=TK_B("送りました → " + TK_SID_NAME), beep="4")),
    ])
    need(problems, find(lines, "TALK perm ") == [
        "TALK perm mic=undetermined speech=undetermined asked=",
        "TALK perm mic=granted speech=undetermined asked=microphone",
        "TALK perm mic=granted speech=granted asked=microphone,speech",
        "TALK perm mic=undetermined speech=granted asked=microphone,speech",
        "TALK perm mic=undetermined speech=granted asked=microphone,speech",
        "TALK perm mic=denied speech=granted asked=microphone,speech",
        "TALK perm mic=granted speech=denied asked=microphone,speech",
        "TALK perm mic=granted speech=granted asked=microphone,speech"], f"T-TK-13 perm {find(lines, 'TALK perm ')}")
    sends = find(lines, "CHAT send ")
    need(problems, len(sends) == 1, f"T-TK-13 sends {sends}")
    need(problems, not find(lines, "TALK real-device-in-scenario"), "T-TK-13 a real one asked for")
    # 改め 3-10: no Japanese data: the microphone never opened (the data is checked first)
    need(problems, find(lines, "TALK mic ") == ["TALK mic opens=0", "TALK mic opens=1"], f"T-TK-13 mic {find(lines, 'TALK mic ')}")


@case("T-TK-14")
def tk_14(problems):
    """12 18 (I7) 14: the microphone opening 0.5 s after the press: マイクを開いています… after 0.2 s, then 聞き取り中; the
    analyzer ready after the release: what was spoken from the press is in the last text"""
    steps = [*tk_start(""), tk_say("頭から最後まで", openDelay=0.5, readyDelay=2),
             tk_at("tk14-0", 0), tk_ev("tk14-down", "down"), tk_at("tk14-01", 0.1), tk_at("tk14-03", 0.3), tk_at("tk14-06", 0.6),
             tk_at("tk14-1", 1), tk_ev("tk14-up", "up"), {"do": "wait", "state": ARRIVED}, {"do": "open"}, {"do": "lastMine"}]
    lines, c = wh_run("tk14", steps)
    to = f"→ {TK_SID_NAME} · 離すと送る"
    tk_check(problems, "T-TK-14", lines, [
        ("tk14-down", dict(run="1", band=TK_B(f"{to}  Esc で取り消す"))),
        ("tk14-01", dict(run="1", band=TK_B(f"{to}  Esc で取り消す"))),
        ("tk14-03", dict(run="1", band=TK_B(f"マイクを開いています…  {to}  Esc で取り消す"))),
        ("tk14-06", dict(run="1", band=TK_B(f"聞き取り中 0:00  {to}  Esc で取り消す"))),
        ("tk14-up", dict(run="0", sent="1", band=TK_B("送りました → " + TK_SID_NAME))),
    ])
    mine = find(lines, "CHAT mine ")
    need(problems, len(mine) == 1 and "話した文: 頭から最後まで" in mine[0], f"T-TK-14 mine {mine}")


@case("T-TK-16")
def tk_16(problems):
    """12 18 (I7) 16: no script set: nothing heard, TALK no-script; the real listener and permissions asked for in a
    scenario: TALK real-device-in-scenario, none made"""
    steps = [*tk_start(""), tk_at("tk16-0", 0), tk_ev("tk16-down", "down"), tk_at("tk16-1", 1), tk_ev("tk16-up", "up"),
             {"do": "talkReal"}, {"do": "talkIdle"}]
    lines, c = wh_run("tk16", steps)
    tk_check(problems, "T-TK-16", lines, [
        ("tk16-up", dict(run="0", sent="0", band=TK_B("聞き取れませんでした。"), beep="1", text='""')),
    ])
    need(problems, find(lines, "TALK no-script") == ["TALK no-script"], f"T-TK-16 no-script {find(lines, 'TALK no-script')}")
    need(problems, find(lines, "TALK real") == ["TALK real-device-in-scenario listener", "TALK real-device-in-scenario permissions",
                                                "TALK real listener=nil permissions=nil"], f"T-TK-16 real {find(lines, 'TALK real')}")
    need(problems, find(lines, "TALK idle ") == ["TALK idle engine=nil recognizer=nil timers=1"], f"T-TK-16 idle {find(lines, 'TALK idle ')}")


@case("T-TK-r1")
def tk_r1(problems):
    """12 18 (I7b, 改め 3-1): a list's field composing a text: the button 4 is handed on as I9c (no sound, no words,
    not begun), the text composed kept"""
    steps = [*tk_start(""), tk_say("話さない"), {"do": "talkOverlay", "name": "tkr1-list"}, {"do": "markFront", "s": "へん"},
             tk_at("tkr1-0", 1), tk_ev("tkr1-down", "button", button=4), tk_at("tkr1-1", 2), tk_ev("tkr1-up", "buttonUp", button=4),
             {"do": "markFront", "s": "へんか"}]
    lines, c = wh_run("tkr1", steps)
    tk_check(problems, "T-TK-r1", lines, [
        ("tkr1-down", dict(run="0", active="0", band="-", beep="0")),
        ("tkr1-1", dict(run="0", band="-", beep="0")),
        ("tkr1-up", dict(run="0", band="-", beep="0", sent="0")),
    ])
    need(problems, find(lines, "CHAT frontMarked=") == ["CHAT frontMarked=1 overlay=1"] * 2, f"T-TK-r1 marked {find(lines, 'CHAT frontMarked=')}")
    need(problems, not find(lines, "TALK begin"), f"T-TK-r1 begun {find(lines, 'TALK begin')}")


@case("T-TK-r2")
def tk_r2(problems):
    """12 18 (I7b, 改め 3-2): a list opened while the text is made: its Esc is the list's (closed), the text goes on
    and is sent"""
    steps = [*tk_start(""), tk_say("続く文", holdFinal=True), tk_at("tkr2-0", 0), tk_ev("tkr2-down", "down"), tk_at("tkr2-1", 1),
             tk_ev("tkr2-up", "up"), {"do": "talkOverlay", "name": "tkr2-list"}, tk_ev("tkr2-esc", "down", [], "\u001b", 53),
             tk_ev("tkr2-esc-up", "up", [], "\u001b", 53), {"do": "talkFinal", "name": "tkr2-final"}, {"do": "wait", "state": ARRIVED}]
    lines, c = wh_run("tkr2", steps)
    tk_check(problems, "T-TK-r2", lines, [
        ("tkr2-up", dict(run="2")),
        ("tkr2-list", dict(run="2", sent="0")),
        ("tkr2-esc", dict(run="2", sent="0", beep="0")),
        ("tkr2-final", dict(run="0", sent="1", band=TK_B("送りました → " + TK_SID_NAME), text='""')),
    ])
    need(problems, [l for l in lines if l.startswith("TALK band ") and "取り消しました" in l] == [], "T-TK-r2 cancelled")


@case("T-TK-r3")
def tk_r3(problems):
    """12 18 (I7b, 改め 3-3): another target chosen while one waits: the waiting one goes to the press's target, the
    panel's target and remembered stay the one chosen"""
    steps = [*tk_start(""), *tk_talk("tkr3a", 0, "一つ目"), *tk_talk("tkr3b", 10, "待つ文"), {"do": "target", "id": SID3},
             {"do": "targetNow"}, {"do": "pause", "name": "gate"}, {"do": "wait", "state": ARRIVED}, {"do": "talkLine", "name": "tkr3-sent"},
             {"do": "wait", "state": ARRIVED}, {"do": "targetNow"}]
    lines, c = wh_run("tkr3", steps, env={"SHOT_PROTOCOL": "1"}, on_pause=tk_snap, gate=True, more=[session(SID3, title="三つ目")])
    tk_check(problems, "T-TK-r3", lines, [
        ("tkr3b-up", dict(sent="1", waiting="1")),
        ("tkr3-sent", dict(sent="2", waiting="0")),
    ])
    sends = find(lines, "CHAT send ")
    need(problems, len(sends) == 2 and all(field(x, "target") == SID for x in sends), f"T-TK-r3 sends {sends}")
    need(problems, find(lines, "CHAT target now=") == [f"CHAT target now={SID3}"] * 2, f"T-TK-r3 target {find(lines, 'CHAT target now=')}")


@case("T-TK-r4")
def tk_r4(problems):
    """12 18 (I7b, 改め 3-4): the project switched while one waits: it is checked and sent in the press's project"""
    steps = [*tk_start(""), *tk_talk("tkr4a", 0, "一つ目"), *tk_talk("tkr4b", 10, "待つ文"), {"do": "project", "id": "cvtest000002"},
             {"do": "pause", "name": "gate"}, {"do": "wait", "state": ARRIVED}, {"do": "talkLine", "name": "tkr4-sent"},
             {"do": "wait", "state": ARRIVED}]
    lines, c = wh_run("tkr4", steps, env={"SHOT_PROTOCOL": "1"}, on_pause=tk_snap, gate=True)
    tk_check(problems, "T-TK-r4", lines, [
        ("tkr4b-up", dict(sent="1", waiting="1")),
        ("tkr4-sent", dict(sent="2", waiting="0", text='""')),
    ])
    sends = find(lines, "CHAT send ")
    need(problems, len(sends) == 2 and all(field(x, "target") == SID for x in sends), f"T-TK-r4 sends {sends}")
    need(problems, [l for l in lines if l.startswith("TALK band ") and "送り先が無い" in l] == [], "T-TK-r4 no target")


@case("T-TK-r5")
def tk_r5(problems):
    """12 18 (I7b, 改め 3-5): a target remembered but not in the list (a factory's session): no target at the press
    (into the input); one waiting whose session left the list (another target chosen meanwhile, and the session gone
    from viz: no longer remembered, so no gray row): no target when it goes"""
    fac = [{"id": "factory0001", "name": "factory/", "displayRoot": "/nonexistent-f", "jsonui": True, "order": 2, "factory": True}]
    steps = [{"do": "open"}, {"do": "target", "id": SID_FACTORY}, {"do": "targetNow"}, {"do": "close"}, {"do": "board"},
             {"do": "part", "name": "onSubmit"}, *tk_talk("tkr5f", 0, "工場へ")]
    lines, c = wh_run("tkr5", steps, more=[session(SID_FACTORY, projectId="factory0001", cwd="/nonexistent-f", title="工場")],
                      more_projects=fac)
    tk_check(problems, "T-TK-r5", lines, [
        ("tkr5f-down", dict(run="1", band=TK_B("聞き取り中 0:00  送り先が無いので、離すと入力欄に入れます  Esc で取り消す"))),
        ("tkr5f-up", dict(run="0", sent="0", band=TK_B("送り先が無いので、送っていません。入力欄に入れました。"), beep="1", text=TK_B("工場へ"))),
    ])
    need(problems, find(lines, "CHAT target now=") == [f"CHAT target now={SID_FACTORY}"], f"T-TK-r5 target {find(lines, 'CHAT target now=')}")
    need(problems, not find(lines, "CHAT send "), f"T-TK-r5 sends {find(lines, 'CHAT send ')}")
    steps = [*tk_start(""), *tk_talk("tkr5a", 0, "一つ目"), *tk_talk("tkr5b", 10, "待つ文"), {"do": "target", "id": SID3},
             {"do": "pause", "name": "gone"}, {"do": "poll"}, {"do": "pause", "name": "gate"}, {"do": "wait", "state": ARRIVED},
             {"do": "talkLine", "name": "tkr5-after"}]
    l2, c2 = wh_run("tkr5b", steps, env={"SHOT_PROTOCOL": "1"}, on_pause=tk_snap, gate=True, more=[session(SID3, title="三つ目")])
    tk_check(problems, "T-TK-r5 gone", l2, [
        ("tkr5b-up", dict(sent="1", waiting="1", beep="0")),
        ("tkr5-after", dict(sent="1", waiting="0", band=TK_B("送り先が無いので、送っていません。入力欄に入れました。"), beep="1",
                            text=TK_B("待つ文"))),
    ])
    need(problems, len(find(l2, "CHAT send ")) == 1, f"T-TK-r5 gone sends {find(l2, 'CHAT send ')}")


@case("T-TK-r6")
def tk_r6(problems):
    """12 18 (I7b, 改め 3-6): one read up is not lost: the real release coming after it sends as always; while the run
    loop tracks nothing is read; up twice 0.25 s apart: lost"""
    steps = [*tk_start(""), tk_say("遅れた離し"), tk_at("tkr6-0", 0), tk_ev("tkr6-down", "down"), tk_ev("tkr6-lift", "lift"),
             tk_at("tkr6-05", 0.5), tk_at("tkr6-06", 0.6), tk_ev("tkr6-up", "up"), {"do": "wait", "state": ARRIVED},
             tk_say("ドラッグ中", "ドラッグ中"), tk_at("tkr6t-0", 10), tk_ev("tkr6t-down", "down"), tk_ev("tkr6t-lift", "lift"),
             {"do": "talkTracking", "on": "1", "name": "tkr6t-on"}, tk_at("tkr6t-05", 10.5), tk_at("tkr6t-075", 10.75), tk_at("tkr6t-1", 11),
             {"do": "talkTracking", "on": "0", "name": "tkr6t-off"}, tk_at("tkr6t-11", 11.1), tk_at("tkr6t-135", 11.35),
             tk_ev("tkr6t-up", "up")]
    lines, c = wh_run("tkr6", steps)
    lost = TK_B("離したことが届かなかったので、送っていません。入力欄に入れました。")
    tk_check(problems, "T-TK-r6", lines, [
        ("tkr6-05", dict(run="1", outs='""')),
        ("tkr6-06", dict(run="1")),
        ("tkr6-up", dict(run="0", sent="1", band=TK_B("送りました → " + TK_SID_NAME))),
        ("tkr6t-05", dict(run="1")),
        ("tkr6t-075", dict(run="1")),
        ("tkr6t-1", dict(run="1")),
        ("tkr6t-11", dict(run="1")),
        ("tkr6t-135", dict(run="0", band=lost, text=TK_B("ドラッグ中"), outs=TK_B("HOLD cancel chat.talk reason=lost"))),
        ("tkr6t-up", dict(run="0", sent="1")),
    ])
    need(problems, find(lines, "TALK read up=") == ["TALK read up=1", "TALK read up=1"], f"T-TK-r6 reads {find(lines, 'TALK read up=')}")


@case("T-TK-r7")
def tk_r7(problems):
    """12 18 (I7c, 改め 3-7): the microphone lost while speaking (the script's dropAt): (b) at once, what was heard
    into the input; the release after it does nothing"""
    steps = [*tk_start(""), tk_say("最後まで聞いた文", "途中まで", dropAt=1.5), tk_at("tkr7-0", 0), tk_ev("tkr7-down", "down"),
             tk_at("tkr7-1", 1), tk_at("tkr7-2", 2), tk_at("tkr7-3", 3), tk_ev("tkr7-up", "up")]
    lines, c = wh_run("tkr7", steps)
    tk_check(problems, "T-TK-r7", lines, [
        ("tkr7-1", dict(run="1")),
        ("tkr7-2", dict(run="0", active="0", sent="0", band=TK_B("聞き取りに失敗したので、送っていません。入力欄に入れました。"), beep="1",
                        text=TK_B("途中まで"))),
        ("tkr7-up", dict(run="0", sent="0", beep="1", text=TK_B("途中まで"))),
    ])
    need(problems, not find(lines, "CHAT send "), f"T-TK-r7 sends {find(lines, 'CHAT send ')}")


@case("T-TK-r8")
def tk_r8(problems):
    """12 18 (I7c, 改め 3-8): chat.talk on ⌥ alone (keys.json), the microphone's permission undetermined: ⌥ let go
    before 0.3 s asks nothing (its state reads nothing); held 0.3 s it asks"""
    keys = {"format": "jui-codeview-keys", "version": 1, "preset": "classic", "bindings": {"chat.talk": ["opt"]}}
    steps = [*tk_start(""), tk_say("聞かない"), {"do": "talkPerm", "mic": "undetermined", "micAnswer": "granted"},
             tk_at("tkr8-0", 0), tk_ev("tkr8-opt", "flags", ["opt"]), tk_at("tkr8-025", 0.25), tk_ev("tkr8-noopt", "flags", []),
             tk_at("tkr8-05", 0.5), {"do": "talkPerm"},
             tk_at("tkr8b-0", 10), tk_ev("tkr8b-opt", "flags", ["opt"]), tk_at("tkr8b-025", 10.25), tk_at("tkr8b-05", 10.5),
             tk_ev("tkr8b-noopt", "flags", []), {"do": "talkPerm"}]
    lines, c = wh_run("tkr8", steps, keys_json=keys)
    tk_check(problems, "T-TK-r8", lines, [
        ("tkr8-025", dict(run="0", band="-", outs=TK_B("HOLD down chat.talk"))),
        ("tkr8-05", dict(run="0", band="-")),
        ("tkr8b-05", dict(run="0", band=TK_B("許可したら、もう一度押してください。"))),
    ])
    need(problems, find(lines, "TALK perm ") == ["TALK perm mic=undetermined speech=granted asked=",
                                                 "TALK perm mic=undetermined speech=granted asked=",
                                                 "TALK perm mic=granted speech=granted asked=microphone"], f"T-TK-r8 perm {find(lines, 'TALK perm ')}")


@case("T-TK-band")
def tk_band(problems):
    """later-b: the band with long words: on a spec page with its right pane open, as wide as the page less the pane
    and kept left of it (the pane's buttons at the bottom not covered); on a file's page (no pane), the page's whole
    width as before. Both capped (full=1: narrower than its words)"""
    long = "右の欄の下のボタンにかからないように、長い文を話して帯を幅いっぱいにする。もう少し長くして、上限に届かせる。"
    steps = [*tk_start(""), tk_say(long, long), tk_at("tb-0", 0), tk_ev("tb-down", "down"), tk_at("tb-1", 1),
             {"do": "talkBand", "name": "board"}, tk_ev("tb-up", "up"), {"do": "wait", "state": ARRIVED}, tk_at("tb-4", 4),
             {"do": "file", "rel": "web/src/RegisterViewModel.ts", "from": 5, "to": 5}, {"do": "focusTo", "which": "page"},
             tk_say(long, long), tk_at("tf-0", 5), tk_ev("tf-down", "down"), tk_at("tf-1", 6),
             {"do": "talkBand", "name": "file"}, tk_ev("tf-up", "up")]
    lines, c = wh_run("tkband", steps)
    need(problems, find(lines, "TALK bandbox ") == ["TALK bandbox board on=1 side=1 clear=1 full=1", "TALK bandbox file on=1 side=0 clear=1 full=1"],
         f"T-TK-band {find(lines, 'TALK bandbox ')}")


@case("T-TK-5")
def tk_5(problems):
    """12 18 (I7) 6, 7, 8: going away, a menu, ⌘, a list opened: not sent, into the input, no beep; making its text
    when going away: sent; the release lost (t and the button 4): reason=lost, then a press begins again; 60 s"""
    say = lambda tag, at, partial, **kw: [tk_say("届く文", partial, **kw), tk_at(tag + "-0", at), tk_ev(tag + "-down", "down")]
    steps = [*tk_start(""),
             *say("tk6r", 0, "離れる前"), {"do": "talkAway", "name": "tk6r-away", "why": "resign"}, tk_at("tk6r-1", 1), tk_ev("tk6r-up", "up"),
             {"do": "talkUndo", "name": "tk6r-undo"},
             *say("tk6m", 10, "", holdFinal=True), tk_at("tk6m-1", 11), tk_ev("tk6m-up", "up"),
             {"do": "talkAway", "name": "tk6m-away", "why": "resign"}, {"do": "talkFinal", "name": "tk6m-final"}, {"do": "wait", "state": ARRIVED},
             *say("tk6n", 20, "メニューの前"), {"do": "talkAway", "name": "tk6n-menu", "why": "menu"}, tk_ev("tk6n-up", "up"),
             *say("tk6c", 30, ""), tk_ev("tk6c-cmd", "flags", ["cmd"]), tk_ev("tk6c-nocmd", "flags", []), tk_ev("tk6c-up", "up"),
             *say("tk6o", 40, "窓の前"), {"do": "talkOverlay", "name": "tk6o-list"}, tk_ev("tk6o-up", "up"),
             tk_ev("tk6o-esc", "down", [], "\u001b", 53), tk_ev("tk6o-esc-up", "up", [], "\u001b", 53),
             # 7: t's release lost; then t again begins
             *say("tk7t", 50, "届かない離し"), tk_ev("tk7t-lift", "lift"), tk_at("tk7t-04", 50.4), tk_at("tk7t-06", 50.6), tk_at("tk7t-085", 50.85),
             tk_ev("tk7t-again", "down"), {"do": "talkEv", "name": "tk7t-esc", "kind": "down", "ch": "\u001b", "code": 53, "mods": [], "button": 0},
             tk_ev("tk7t-esc-up", "up", [], "\u001b", 53), tk_ev("tk7t-up", "up"),
             # 7: the button 4's
             tk_say("届く文", "ボタンの離し"), tk_at("tk7b-0", 60), tk_ev("tk7b-down", "button", button=4), tk_ev("tk7b-lift", "liftButton", button=4),
             tk_at("tk7b-06", 60.6), tk_at("tk7b-085", 60.85), tk_ev("tk7b-again", "button", button=4), tk_ev("tk7b-esc", "down", [], "\u001b", 53),
             tk_ev("tk7b-esc-up", "up", [], "\u001b", 53), tk_ev("tk7b-up", "buttonUp", button=4),
             # 8: 60 s
             tk_say("長い話"), tk_at("tk8-0", 100), tk_ev("tk8-down", "down"), tk_at("tk8-50", 150), tk_at("tk8-60", 160),
             tk_ev("tk8-up", "up"), {"do": "wait", "state": ARRIVED}, {"do": "talkLine", "name": "tk8-after"}]
    lines, c = wh_run("tk5", steps)
    away = "CodeView から離れたので、送っていません。"
    tk_check(problems, "T-TK-5", lines, [
        ("tk6r-away", dict(run="0", active="0", sent="0", band=TK_B(away + "入力欄に入れました。"), beep="0", panel="1", focus="page",
                           text=TK_B("離れる前"))),
        ("tk6r-up", dict(run="0", sent="0", beep="0", text=TK_B("離れる前"))),
        ("tk6r-undo", dict(text='""')),
        ("tk6m-up", dict(run="2", active="1")),
        ("tk6m-away", dict(run="2", sent="0")),
        ("tk6m-final", dict(run="0", sent="1", band=TK_B("送りました → " + TK_SID_NAME), text='""')),
        ("tk6n-menu", dict(run="0", band=TK_B("話している途中でメニューが開いたので、送っていません。入力欄に入れました。"), beep="0", text=TK_B("メニューの前"))),
        ("tk6n-up", dict(run="0", sent="1")),
        ("tk6c-cmd", dict(run="0", band=TK_B("話している途中で ⌘ が押されたので、送っていません。"), beep="0", text=TK_B("メニューの前"))),
        ("tk6o-list", dict(run="0", band=TK_B("話している途中で窓が開いたので、送っていません。入力欄に入れました。"), beep="0",
                           text=TK_B("メニューの前\n窓の前"))),
        ("tk7t-04", dict(run="1", outs='""')),
        # 改め 3-6: the first read up is not yet lost; the next, 0.25 s on, is
        ("tk7t-06", dict(run="1", outs='""')),
        ("tk7t-085", dict(run="0", active="0", band=TK_B("離したことが届かなかったので、送っていません。入力欄に入れました。"), beep="0",
                         text=TK_B("メニューの前\n窓の前\n届かない離し"), outs=TK_B("HOLD cancel chat.talk reason=lost"))),
        ("tk7t-again", dict(run="1", active="1")),
        ("tk7t-esc", dict(run="0", band=TK_B("取り消しました。"))),
        ("tk7b-down", dict(run="1")),
        ("tk7b-06", dict(run="1")),
        ("tk7b-085", dict(run="0", band=TK_B("離したことが届かなかったので、送っていません。入力欄に入れました。"),
                         text=TK_B("メニューの前\n窓の前\n届かない離し\nボタンの離し"), outs=TK_B("HOLD cancel chat.talk reason=lost"))),
        ("tk7b-again", dict(run="1")),
        ("tk7b-esc", dict(run="0", band=TK_B("取り消しました。"))),
        ("tk8-50", dict(run="1", band=TK_B(f"あと 10 秒  → {TK_SID_NAME} · 離すと送る  Esc で取り消す"))),
        ("tk8-60", dict(run="0", sent="2", band=TK_B("送りました → " + TK_SID_NAME))),
        ("tk8-up", dict(run="0", sent="2")),
        ("tk8-after", dict(sent="2")),
    ])
    need(problems, len(find(lines, "CHAT send ")) == 2, f"T-TK-5 sends {find(lines, 'CHAT send ')}")


@case("T-TK-11")
def tk_11(problems):
    """12 18 (I7) 11: the button 4 over the chat's input: begun there, the focus kept in the input; a text composed:
    not begun, a beep and the words, the text composed kept (its release taken)"""
    steps = [{"do": "open"}, {"do": "target", "id": SID}, {"do": "board"}, {"do": "part", "name": "onSubmit"}, tk_at("tk0", 0),
             {"do": "focusTo", "which": "input"}, tk_say("入力欄から話す"), tk_ev("tk11-down", "button", button=4), tk_at("tk11-1", 1),
             tk_ev("tk11-up", "buttonUp", button=4), {"do": "wait", "state": ARRIVED},
             {"do": "mark", "s": "へんかん"}, tk_at("tk11m-0", 10), tk_ev("tk11m-down", "button", button=4), tk_at("tk11m-1", 11),
             tk_ev("tk11m-up", "buttonUp", button=4), {"do": "marked"}]
    lines, c = wh_run("tk11", steps)
    tk_check(problems, "T-TK-11", lines, [
        ("tk11-down", dict(run="1", focus="input")),
        ("tk11-up", dict(run="0", sent="1", band=TK_B("送りました → " + TK_SID_NAME), focus="input", text='""')),
        ("tk11m-down", dict(run="0", sent="1", band=TK_B("変換中の文を確定してから話してください。"), beep="1", focus="input")),
        ("tk11m-up", dict(run="0", sent="1", beep="1")),
    ])
    need(problems, find(lines, "CHAT marked=1 ") == ['CHAT marked=1 range=0,4 text="へんかん"'], f"T-TK-11 marked {find(lines, 'CHAT marked=')}")
    need(problems, [l for l in lines if "TALK begin" in l and "input=1" in l] != [], "T-TK-11 begin input=1")


@case("T-TK-12")
def tk_12(problems):
    """12 18 (I7) 12: the number of B's session pressed, t 0.1 s after: the switch goes first; the send goes to that
    session, with B's place"""
    steps = [{"do": "project", "id": "cvtest000002"}, {"do": "open"}, {"do": "target", "id": SID_B}, {"do": "focusTo", "which": "page"},
             tk_ev("tk12n-assign", "down", ["opt"], "2", 19), tk_ev("tk12n-assign-up", "up", ["opt"], "2", 19), tk_ev("tk12n-noopt", "flags", []),
             {"do": "project", "id": PROJECT}, {"do": "close"}, {"do": "clock"},
             tk_ev("tk12n-2", "down", [], "2", 19), tk_ev("tk12n-2-up", "up", [], "2", 19), {"do": "projectNow"},
             {"do": "tick", "s": 0.1}, tk_say("B へ話す"), tk_ev("tk12n-down", "down"), {"do": "projectNow"},
             {"do": "tick", "s": 1.0}, tk_ev("tk12n-up", "up"), {"do": "wait", "state": ARRIVED}, {"do": "projectNow"}]
    lines, c = wh_run("tk12", steps)
    tk_check(problems, "T-TK-12", lines, [
        ("tk12n-down", dict(run="1")),
        ("tk12n-up", dict(run="0", sent="1", band=TK_B("送りました → 2 · 別の作業"))),
    ])
    sends = find(lines, "CHAT send ")
    need(problems, len(sends) == 1 and field(sends[0], "target") == SID_B, f"T-TK-12 sends {sends}")
    need(problems, find(lines, "CHAT project now=")[-2:] == ['CHAT project now="cvtest000002"'] * 2, f"T-TK-12 projects {find(lines, 'CHAT project now=')}")


@case("T-TK-17")
def tk_17(problems):
    """12 18 (I7) 17: classic with chat.talk on t (a pair with mode.tree): a short t is the tree's; held 0.25 s it
    begins (LONG); the 0.3 s counts from the press"""
    keys = {"format": "jui-codeview-keys", "version": 1, "preset": "classic", "bindings": {"chat.talk": ["t"]}}
    steps = [{"do": "open"}, {"do": "target", "id": SID}, {"do": "close"}, {"do": "board"}, {"do": "part", "name": "onSubmit"},
             tk_say("組の文"), tk_at("tk17a-0", 0), tk_ev("tk17a-down", "down"), tk_at("tk17a-02", 0.2), tk_ev("tk17a-up", "up"),
             {"do": "board"}, {"do": "part", "name": "onSubmit"},
             tk_at("tk17b-0", 10), tk_ev("tk17b-down", "down"), tk_at("tk17b-025", 10.25), tk_at("tk17b-028", 10.28), tk_ev("tk17b-up", "up"),
             tk_at("tk17c-0", 20), tk_ev("tk17c-down", "down"), tk_at("tk17c-025", 20.25), tk_at("tk17c-035", 20.35), tk_ev("tk17c-up", "up"),
             {"do": "wait", "state": ARRIVED}]
    lines, c = wh_run("tk17", steps, keys_json=keys)
    tk_check(problems, "T-TK-17", lines, [
        ("tk17a-02", dict(run="0")),
        ("tk17a-up", dict(run="0", sent="0", beep="0")),
        ("tk17b-025", dict(run="1", outs=TK_B("LONG chat.talk"))),
        ("tk17b-up", dict(run="0", sent="0", band=TK_B("押している間だけ聞き取ります。"), beep="1")),
        ("tk17c-025", dict(run="1")),
        ("tk17c-up", dict(run="0", sent="1", band=TK_B("送りました → " + TK_SID_NAME))),
    ])
    need(problems, [l for l in lines if l.startswith("TALK ") and "outs=" in l and "TAP mode.tree" in l] != [], "T-TK-17 tree tap")


@case("T-WH")
def wh(problems):
    lines, c = wh_run("wh", wh_steps(), env={"SHOT_PROTOCOL": "1"}, on_pause=wh_no_target)
    got = [l for l in lines if l.startswith("VWHEEL wh")]
    want = wh_want()
    for i, (g, x) in enumerate(zip(got, want)):
        if g != x:
            problems.append(f"T-WH line {i + 1}: expected {x!r}, got {g!r}"); break
    need(problems, len(got) == len(want), f"T-WH {len(got)} VWHEEL lines, {len(want)} expected")
    # 12 and 1: the cards' words and sides from the centre (left, top, right, bottom; y down), 120 to 260 wide: up and
    # down with their centres 96 above and below, left, right and up-right with their near sides 36 away (up-right's
    # centre 68 above): none meets another
    cards = find(lines, "VWHEEL cards ")
    def sides(line):
        return [(json.loads(m.group(1)), tuple(int(x) for x in m.group(2).split(",")))
                for m in re.finditer(r'("(?:[^"\\]|\\.)*")@(-?\d+,-?\d+,-?\d+,-?\d+)', line)]
    def placed(got, words):
        if [g[0] for g in got] != words:
            return False
        ok = []
        for i, (_, (x0, y0, x1, y1)) in enumerate(got):
            w = x1 - x0
            ok.append(120 <= w <= 260 and y1 - y0 == 28)
            ok.append([abs(x0 + x1) <= 1 and (y0, y1) == (-110, -82),          # up
                       x0 == 36 and (y0, y1) == (-14, 14),                     # right
                       abs(x0 + x1) <= 1 and (y0, y1) == (82, 110),            # down
                       x1 == -36 and (y0, y1) == (-14, 14),                    # left
                       x0 == 36 and (y0, y1) == (-82, -54)][i])                # up-right
        rs = [g[1] for g in got]
        apart = all(a[2] <= b[0] or b[2] <= a[0] or a[3] <= b[1] or b[3] <= a[1] for i, a in enumerate(rs) for b in rs[i + 1:])
        return all(ok) and apart
    need(problems, len(cards) == 3 and placed(sides(cards[0]), WH_NONE) and placed(sides(cards[1]), WH_METHOD), f"T-WH cards {cards}")
    ws = [g[1][2] - g[1][0] for g in sides(cards[1])] if len(cards) == 3 else []
    need(problems, ws[3:4] == [260], f"T-WH widths {ws}")          # the long line cut at 260
    # 15: pressed 30 above the bottom: the set pushed up to 4 inside it (the down card's bottom 26 below the press)
    s15 = sides(cards[2]) if len(cards) == 3 else []
    need(problems, len(s15) == 5 and s15[2][1][1:4:2] == (-2, 26) and all(g[1][3] - g[1][1] == 28 for g in s15), f"T-WH 15 cards {s15}")
    # the clicks: what the window handed on (passed) and what the panel's handle got (downs, ups; the scenario hands
    # it what the window handed on). 16 on the handle, outside the cards: whole; 22 on the card over the send button
    # and 23 right on the card over the handle: none; 24 the left release taken forgotten at inputAway (the lone
    # release goes on), then a whole click; 25 the right click between the left press and release goes on whole, the
    # left release taken; 26 a left and a right press taken: both releases taken; 27 a press taken whose release
    # never came: the next left click on the handle whole
    want_clicks = ["wh22-click passed=0 downs=0 ups=0", "wh23-click passed=0 downs=0 ups=0",                 # in the order run
                   "wh24-down passed=0 downs=0 ups=0", "wh24-lone passed=1 downs=0 ups=0", "wh24-next passed=2 downs=1 ups=1",
                   "wh25-down passed=0 downs=1 ups=1", "wh25-right passed=2 downs=1 ups=1", "wh25-leftup passed=0 downs=1 ups=1",
                   "wh26-left passed=0 downs=1 ups=1", "wh26-right passed=0 downs=1 ups=1", "wh26-rightup passed=0 downs=1 ups=1",
                   "wh26-leftup passed=0 downs=1 ups=1", "wh27-down passed=0 downs=1 ups=1", "wh27-handle passed=2 downs=2 ups=2",
                   "wh16-click passed=2 downs=3 ups=3"]
    got_clicks = [l[len("CHAT wheel "):] for l in find(lines, "CHAT wheel wh")]
    need(problems, got_clicks == want_clicks, f"T-WH clicks {got_clicks}")
    ov = find(lines, "CHAT wheel over ")
    need(problems, len(ov) == 4 and not [o for o in ov if "card=-" in o], f"T-WH over {ov}")
    # 1, 9: the focus stays on the page (the board's canvas)
    need(problems, find(lines, "CHAT focus ") == ["CHAT focus first=other"] * 2, f"T-WH focus {find(lines, 'CHAT focus ')}")
    # 3: G's canned way: the body and the place, one's own bubble with G's head
    ps = posts(c)
    need(problems, len(ps) == 3, f"T-WH posts {len(ps)}")
    for p, k in zip(ps, [0, 1, 0]):                                  # 8 sent the second card's line
        t = json.loads(p["body"])["text"]
        body, _, block = t.partition("\n\nCodeView で選んでいる場所:\n")
        need(problems, body == WH_METHOD[k] + "。ファイルは変えずに、答えだけ返して。" and "RegisterViewModel.swift の 44〜73 行目" in block,
             f"T-WH post {t[:200]!r}")
    mine = find(lines, "CHAT mine ")
    ml = (json_tail(mine[0]) or "").split("\n") if len(mine) == 1 else []     # its head (the time, to whom), then the text
    need(problems, ml[1:2] == ["よく使う文: " + WH_METHOD[0] + "。ファイルは変えずに、答えだけ返して。"], f"T-WH bubble {mine}")
    # 6: Esc kept the board's selection; 7: w moved it up (another part chosen)
    cx = find(lines, "CHAT ctx ")
    need(problems, len(cx) == 4 and "kind=none" in cx[0] and cx[1] == cx[2] and "onSubmit" in cx[2] and "onSubmit" not in cx[3],
         f"T-WH ctx {cx}")
    ks = find(lines, "KEY wh7-")
    need(problems, len(ks) == 2 and field(ks[0], "doc") != field(ks[1], "doc"), f"T-WH 7 w {ks}")
    # 13: one refusal for the press, none for its release
    fr = [field(x, "refused") for x in find(lines, "CHAT foreign ")]
    need(problems, len(fr) == 3 and fr[0] is not None and fr[1:] == [str(int(fr[0]) + 1)] * 2, f"T-WH 13 foreign {fr}")
    need(problems, find(lines, "CHAT tab found=") == ["CHAT tab found=1"], f"T-WH 13 tab {find(lines, 'CHAT tab found=')}")
    # 28: the cards on the page ⇧W's run stopped on (the file before it in the list), opened before them
    pg = find(lines, "CHAT wheel page wh28")
    a = field(pg[0], "page") if pg else None
    b = field(pg[1], "page") if len(pg) > 1 else None
    need(problems, len(pg) == 2 and a == WH_STEP_FROM and b == WH_STEP_TO and field(pg[1], "ctx") == b, f"T-WH 28 page {pg}")
    # 29: the press handed on to the strip (down and up), which closed the tab
    st29 = find(lines, "CHAT wheel strip wh29-strip ")
    t = re.match(r".* passed=(\d+) tabs=(\d+)->(\d+)$", st29[0]) if len(st29) == 1 else None
    need(problems, t is not None and t.group(1) == "2" and int(t.group(3)) == int(t.group(2)) - 1, f"T-WH 29 strip {st29}")
    # 30: the press and its release on the card taken by the window (nothing handed to the strip), no tab closed
    st30 = find(lines, "CHAT wheel strip wh30-strip ")
    t = re.match(r".* passed=(\d+) tabs=(\d+)->(\d+)$", st30[0]) if len(st30) == 1 else None
    need(problems, t is not None and t.group(1) == "0" and t.group(3) == t.group(2), f"T-WH 30 strip {st30}")
    # 10: the band shows G's words
    sl = find(lines, "CHAT status ")
    need(problems, len(sl) == 1 and sl[0].endswith("  ·  " + WH_ENDED + "'"), f"T-WH 10 band {sl}")
    # a key shared with a tap (classic's t, tree mode's, bound to chat.wheel too): the cards from LONG (0.25 s held),
    # the second card sent on the release
    pair = {"format": "jui-codeview-keys", "version": 1, "preset": "classic", "bindings": {"chat.wheel": ["t"]}}
    st = [{"do": "open"}, {"do": "target", "id": SID}, {"do": "close"}, {"do": "board"}, {"do": "part", "name": "onSubmit"},
          {"do": "wheelAt"}, {"do": "wheelClock", "name": "lp-0", "at": "0"}, wh_ev("lp-down", "down", [], "t", 17),
          {"do": "wheelClock", "name": "lp-long", "at": "0.3", "tick": True}, wh_move("lp-right", 60, 0), wh_ev("lp-up", "up", [], "t", 17),
          {"do": "wait", "state": ARRIVED}]
    pl, pc = wh_run("wh-pair", st, keys_json=pair)
    ptext = json.dumps(WH_HINT.replace("⇧V", "t"), ensure_ascii=False)
    pw = ["VWHEEL lp-0 open=0 cards=0 sel=- sent=0 band=- beep=0 panel=0 draws=0 moves=0 text=\"\"",
          "VWHEEL lp-down open=0 cards=0 sel=- sent=0 band=- beep=0 panel=0 draws=0 moves=0 text=\"\"",
          f"VWHEEL lp-long open=1 cards=5 sel=- sent=0 band={ptext} beep=0 panel=1 draws=0 moves=1 text=\"\"",
          f"VWHEEL lp-right open=1 cards=5 sel=2 sent=0 band={ptext} beep=0 panel=1 draws=1 moves=1 text=\"\"",
          "VWHEEL lp-up open=0 cards=0 sel=- sent=1 band=- beep=0 panel=1 draws=1 moves=0 text=\"\""]
    need(problems, [l for l in pl if l.startswith("VWHEEL lp")] == pw, f"T-WH pair {[l for l in pl if l.startswith('VWHEEL lp')]}")
    pp = posts(pc)
    need(problems, len(pp) == 1 and json.loads(pp[0]["body"])["text"].startswith(WH_METHOD[1] + "。"), f"T-WH pair posts {len(pp)}")
    # no session to send to (the viz with none), the panel closed: refused at the press, no cards, a beep, G's words on
    # the band, the panel the press opened closed again; the release nothing
    st = [{"do": "board"}, {"do": "part", "name": "onSubmit"}, {"do": "wheelAt"}, *wh_press("nt"), *wh_let_go("nt-up")]
    nl, _ = wh_run("wh-none", st, no_sessions=True)
    # the pointer at every press placed by the scenario (the real one never read)
    need(problems, not [l for l in lines + pl + nl if l.startswith("VWHEEL no pointer")], "T-WH a press with no pointer placed")
    nb = json.dumps("送り先を選んでいない", ensure_ascii=False)
    nw = [f"VWHEEL {n} open=0 cards=0 sel=- sent=0 band={b} beep={k} panel=0 draws=0 moves=0 text=\"\""
          for n, b, k in [("nt-shift", "-", 0), ("nt", nb, 1), ("nt-up", nb, 1), ("nt-up-noshift", nb, 1)]]
    need(problems, [l for l in nl if l.startswith("VWHEEL nt")] == nw, f"T-WH none {[l for l in nl if l.startswith('VWHEEL nt')]}")
    # I12i: chat.wheel on the mouse's button 4 (fps, keys.json), a method chosen on the board, a file's tab not in front.
    # 31: pressed where a card covers that tab; the button 3 on the card; the button 4 let go first: its release goes
    # to the key input (the next press of it shows the cards again), the button 3's release is taken. 32: the button 3
    # on a card, its release not come; the next press of the button 3 (no cards) forgets it: that press and its release
    # go to the strip, which closes the tab. 33: a drag of the button 4 with the cards up chooses the right card, the
    # board not scrolled; let go: sent. I12k, on a long file's page (code: three cards), the panel closed before each
    # press of the button 4: 34, the button 3 on the right card (over the code's lines): the cards closed unsent, the
    # panel kept, no place added, the press and its release taken; 35, the button 3 off the cards (where the cards
    # began, a line of the code): the cards closed, the panel kept, the press goes on to chat.addPlace (fps's button
    # 3): one place in the input
    btn = {"format": "jui-codeview-keys", "version": 1, "preset": "fps", "bindings": {"chat.wheel": ["mouse4"]}}
    def wb(name, kind, **kw):
        return {"do": "wheelButton", "name": name, "n": 4, "kind": kind} | kw
    def ws(name, parts):
        return {"do": "wheelStrip", "name": name, "parts": parts}
    st = [{"do": "open"}, {"do": "target", "id": SID}, {"do": "close"}, {"do": "file", "rel": WH_STEP_FROM},
          {"do": "board"}, {"do": "part", "name": "onSubmit"}, {"do": "wheelOver", "which": "tab"},
          wb("bt31", "down"), ws("bt31-strip", "down"), wb("bt31-4up", "up"), ws("bt31-3up", "up"), wb("bt31-again", "down"), wb("bt31-again-up", "up"),
          wb("bt32", "down"), ws("bt32-strip", "down"), wb("bt32-4up", "up"), ws("bt32-next", "down"), ws("bt32-next-up", "up"),
          {"do": "wheelAt"}, wb("bt33", "down"), wb("bt33-drag", "drag", dx=60, dy=0), wb("bt33-up", "up"), {"do": "wait", "state": ARRIVED},
          {"do": "close"}, {"do": "file", "rel": WH_LONG, "from": 1}, {"do": "wheelAt"},
          wb("bt34", "down"), wb("bt34-card", "down", n=3, card=2), wb("bt34-card-up", "up", n=3, card=2), wb("bt34-4up", "up"),
          {"do": "close"}, wb("bt35", "down"), wb("bt35-off", "down", n=3), wb("bt35-off-up", "up", n=3), wb("bt35-4up", "up")]
    bl, bc = wh_run("wh-btn", st, keys_json=btn)
    bh = json.dumps(WH_HINT.replace("⇧V", "マウスのボタン 4"), ensure_ascii=False)
    def bw(name, o, sel="-", sent=0, panel=1, draws=0, cards=5, text='""'):
        band = bh if o else "-"
        return (f"VWHEEL {name} open={o} cards={cards if o else 0} sel={sel} sent={sent} band={band} beep=0 panel={panel}"
                f" draws={draws} moves={o} text={text}")
    # draws: the cards' view's draws so far (bt33's drag's one). 35's lines after the press: the input's text is the
    # place's words (not written here), the rest as written; the button 3's release after its press acted is handed on
    placed = "PLACE"
    bwant = [bw("bt31", 1), bw("bt31-strip", 0), bw("bt31-4up", 0), bw("bt31-3up", 0), bw("bt31-again", 1), bw("bt31-again-up", 0),
             bw("bt32", 1), bw("bt32-strip", 0), bw("bt32-4up", 0), bw("bt32-next", 0), bw("bt32-next-up", 0),
             bw("bt33", 1), bw("bt33-drag", 1, sel=2, draws=1), bw("bt33-up", 0, sent=1, draws=1),
             bw("bt34", 1, sent=1, draws=1, cards=3), bw("bt34-card", 0, sent=1, draws=1), bw("bt34-card-up", 0, sent=1, draws=1),
             bw("bt34-4up", 0, sent=1, draws=1), bw("bt35", 1, sent=1, draws=1, cards=3), bw("bt35-off", 0, sent=1, draws=1, text=placed),
             bw("bt35-off-up", 0, sent=1, draws=1, text=placed), bw("bt35-4up", 0, sent=1, draws=1, text=placed)]
    bgot = [l for l in bl if l.startswith("VWHEEL bt")]
    words = [re.search(r" text=(.*)$", l).group(1) for l in bgot if l.split()[1] in ("bt35-off", "bt35-off-up", "bt35-4up")]
    need(problems, len(words) == 3 and len(set(words)) == 1 and words[0] != '""', f"T-WH button 35 text {words}")
    bgot = [re.sub(r" text=.*$", " text=" + placed, l) if l.split()[1] in ("bt35-off", "bt35-off-up", "bt35-4up") else l for l in bgot]
    need(problems, bgot == bwant, f"T-WH button {[l for l in bl if l.startswith('VWHEEL bt')]}")
    bs = [l for l in bl if l.startswith("CHAT wheel strip bt") or l.startswith("CHAT wheel button bt")]
    tabs = lambda l: re.match(r".* tabs=(\d+)->(\d+)$", l).groups()
    def bpass(l):
        return re.search(r" passed=(\d+)", l).group(1)
    want_pass = {"bt31": "0", "bt31-strip": "0", "bt31-4up": "0", "bt31-3up": "0", "bt31-again": "0", "bt31-again-up": "0",
                 "bt32": "0", "bt32-strip": "0", "bt32-4up": "0", "bt32-next": "1", "bt32-next-up": "1",
                 "bt33": "0", "bt33-drag": "0", "bt33-up": "0",
                 "bt34": "0", "bt34-card": "0", "bt34-card-up": "0", "bt34-4up": "0",
                 "bt35": "0", "bt35-off": "0", "bt35-off-up": "1", "bt35-4up": "0"}
    got_pass = {l.split()[3]: bpass(l) for l in bs}
    need(problems, got_pass == want_pass, f"T-WH button passed {bs}")
    # I12k: chat.addPlace's adds: none from the press on the card, one from the press off the cards
    want_places = {"bt34": "0", "bt34-card": "0", "bt34-card-up": "0", "bt34-4up": "0",
                   "bt35": "0", "bt35-off": "1", "bt35-off-up": "1", "bt35-4up": "1"}
    got_places = {l.split()[3]: re.search(r" places=(\d+)", l).group(1) for l in bs if l.split()[3] in want_places}
    need(problems, got_places == want_places, f"T-WH button places {bs}")
    closed = [l.split()[3] for l in bs if l.startswith("CHAT wheel strip") and tabs(l)[0] != tabs(l)[1]]
    need(problems, closed == ["bt32-next-up"], f"T-WH button tabs {bs}")
    need(problems, [l for l in bs if " pointer=" in l and not l.endswith(" pointer=kept")] == [], f"T-WH button pointer {bs}")
    bp = posts(bc)
    need(problems, len(bp) == 1 and json.loads(bp[0]["body"])["text"].startswith(WH_METHOD[1] + "。"), f"T-WH button posts {len(bp)}")
    return c


def stills(light: bool) -> int:
    ALARMS.clear()
    shots = ROOT / "build" / "shots"
    shots.mkdir(parents=True, exist_ok=True)
    args = ["--shots", str(shots)] + (["--appearance", "light"] if light else ["--appearance", "dark"])
    env = {"SHOT_SUFFIX": "-light"} if light else {}
    runs = [
        ("still-convo", "ok", ["--reply", str(FIX / "r1.txt"), "--status-flow", "busy,idle"],
         send_steps() + [{"do": "text", "s": "もう少し詳しく"}, {"do": "send"}, {"do": "wait", "state": ARRIVED}, {"do": "still", "name": "CHAT-1-convo"},
                         {"do": "preview"}, {"do": "still", "name": "CHAT-2-message"}]),
        ("still-new", "ok", [], [{"do": "open"}, {"do": "newSession"}, {"do": "still", "name": "CHAT-3-new-session"}]),
        ("still-old", "old-viz", [], send_steps() + [{"do": "still", "name": "CHAT-5-old-viz"}]),
        ("still-small", "ok", [], [{"do": "open"}, {"do": "file", "rel": "web/src/RegisterViewModel.ts", "from": 5, "to": 11},
                                   {"do": "drag", "by": 1000}, {"do": "still", "name": "CHAT-6-small"}]),
        ("still-band-small", "ok", [],
         [{"do": "open"}, {"do": "text", "s": "書きかけの文"}, {"do": "drag", "by": 1000}, {"do": "newSession"},
          {"do": "still", "name": "CHAT-7-band-small"}]),
        ("still-md", "ok", MD_REPLY,                    # 9, 10 (J1): the reply's Markdown, then a link whose text names another host
         send_steps() + [{"do": "drag", "by": -400}, {"do": "still", "name": "CHAT-9-markdown"}, {"do": "pressLink", "n": 3},
                         {"do": "still", "name": "CHAT-10-link-ask"}, key("st-escape")]),
        # J 2.6: two images in the input, then one's own bubble after the send
        ("still-images", "ok", [],
         [{"do": "open"}, {"do": "target", "id": SID}, {"do": "text", "s": "この 2 枚の画面の違いを見て"},
          {"do": "imageFiles", "files": [im("still-images", "a.png"), im("still-images", "c.png")]},
          {"do": "still", "name": "CHAT-11-images"}, {"do": "send"}, {"do": "wait", "state": ARRIVED},
          {"do": "still", "name": "CHAT-12-images-sent"}]),
    ]
    for name, mode, extra, steps in runs:
        sessions = [session(status="busy")] if name == "still-small" else None     # 6: a notice at the smallest height
        c, lines, _ = chat_run(name, mode=mode, extra=extra, steps=steps, args=args, env=env, sessions=sessions,
                               prep=im_prep if name == "still-images" else None)
        print("\n".join(x for x in lines if x.startswith(("CHAT shot", "SHOT", "CAPTURE"))), flush=True)
    # 12 12.6 (I9): the input after A and B were added (T-AP's 1 and 2)
    lines, _, _ = ap_run("still-place", ap_first_two() + [{"do": "still", "name": "CHAT-8-place"}], args=args, env=env)
    print("\n".join(x for x in lines if x.startswith(("CHAT shot", "SHOT", "CAPTURE"))), flush=True)
    # 12 14 (I12): chat.wheel's five cards, the right one chosen (a method selected, the panel opened by it)
    st = [{"do": "open"}, {"do": "target", "id": SID}, {"do": "close"}, {"do": "board"}, {"do": "part", "name": "onSubmit"},
          {"do": "wheelAt"}, *wh_press("still"), wh_move("still-right", 60, 0), {"do": "still", "name": "CHAT-13-wheel"}, *wh_let_go("still-up")]
    lines, _ = wh_run("still-wheel", st, args=args, env=env)
    print("\n".join(x for x in lines if x.startswith(("CHAT shot", "SHOT", "CAPTURE"))), flush=True)
    # 30, 31, 32 (I7, 12 18): speaking (the clock at 0:04, the bars, the text so far), sent, and not sent ((c): the
    # session's relay taken off, read at the press)
    st = [*tk_start(""), tk_say("ボタンの色を確かめて", "ボタンの色を確かめて", level=0.7), tk_at("st30-0", 0), tk_ev("st30-down", "down"),
          tk_at("st30-4", 4.2), {"do": "still", "name": "CHAT-30-talk-listen"}, tk_at("st30-5", 5), tk_ev("st30-up", "up"),
          {"do": "wait", "state": ARRIVED}, {"do": "still", "name": "CHAT-31-talk-sent"},
          {"do": "pause", "name": "relayoff"}, *tk_talk("st32", 20, "余白を広げて", read=True), {"do": "still", "name": "CHAT-32-talk-unsent"}]
    lines, _ = wh_run("still-talk", st, args=args, env={**env, "SHOT_PROTOCOL": "1"}, on_pause=tk_snap)
    print("\n".join(x for x in lines if x.startswith(("CHAT shot", "SHOT", "CAPTURE"))), flush=True)
    # 14, 15, 16 (I5, 12 15): the heading's squares in their five states with ⇧Q's line on the band, then the input
    # with 入力中 on the status bar
    poll = {"do": "poll"}
    st_steps = [{"do": "clock"}, {"do": "open"}, {"do": "focusTo", "which": "editor"}] + sl_assign("1", SID) + sl_assign("2", SID_B) + sl_assign("3", SID3) + \
        sl_assign("4", SID_X) + [poll, {"do": "pause", "name": "a-busy"}, poll, {"do": "pause", "name": "a-idle"}, poll,
                                 {"do": "pause", "name": "x-end"}, poll, key("st-Q", "Q", 12, ["shift"]),
                                 {"do": "focusTo", "which": "editor"}, {"do": "still", "name": "CHAT-14-slots"},
                                 {"do": "focusTo", "which": "input"}, {"do": "text", "s": "書きかけの文"}, {"do": "still", "name": "CHAT-15-typing"},
                                 # 16 (I5c): the chosen number's session ended: no fill, the full border, the digit readable
                                 {"do": "text", "s": ""}, {"do": "focusTo", "which": "editor"}, sl_num("st-4", "4"),
                                 {"do": "still", "name": "CHAT-16-slots-gone"}]
    lines, _ = sl_run("still-slots", st_steps, sl_change, args=args, env=env)
    print("\n".join(x for x in lines if x.startswith(("CHAT shot", "SHOT", "CAPTURE", "SLOTS note"))), flush=True)
    # 17 (I6, later-a): classic with session.board put on Tab in keys.json, the list held open after viz was read (its
    # rows, states and projects filled)
    cl_steps = [{"do": "clock"}, poll, {"do": "open"}, {"do": "target", "id": SID}, {"do": "close"}, {"do": "setFocus", "which": "nav"}] + \
        sb_open("st-cl") + [sb_dump("st-cl"), {"do": "still", "name": "CHAT-17-board-classic"}, sb_ev("st-cl-up", "up")]
    lines, _ = sl_run("still-board-classic", cl_steps, sl_change, args=args, env=env,
                      keys_json={"preset": "classic", "bindings": {"session.board": ["tab"]}})
    print("\n".join(x for x in lines if x.startswith(("CHAT shot", "SHOT", "CAPTURE", "BOARD st-cl"))), flush=True)
    # 4 is not taken: the list is a menu, another window the capture does not hold (8.7); T-NS-3 checks its line
    if ALARMS:                                         # 12 8.1: a timeout, an unknown step or no READY
        print(f"CHAT STILLS FAIL {ALARMS[:4]}", flush=True)
        return 1
    return 0

# --- main ---

def self_tests() -> int:
    for f in CASES_FILES:
        try:
            st = subprocess.run([sys.executable, str(FAKE), "--self-test", str(f), "--dir", str(BUILD / ("selftest-" + f.stem))],
                                capture_output=True, text=True, timeout=120, env=RA.base_env())
        except subprocess.TimeoutExpired:
            print(f"CHAT CANNOT ATTEMPT: the fake viz self-test of {f.name} did not end within 120 s", flush=True)
            return 2
        if st.returncode != 0:
            print(st.stdout[-2000:], flush=True)
            print(f"CHAT CHECK FAIL selftest {f.name}", flush=True)
            return 1
        print(f"CHAT CHECK OK selftest {f.name}", flush=True)
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("cases", nargs="*")
    ap.add_argument("--stills", action="store_true")
    ap.add_argument("--appearance")
    a = ap.parse_args()
    BUILD.mkdir(parents=True, exist_ok=True)
    r = self_tests()
    if r:
        return r
    if not APP.exists():
        print("CHAT CANNOT ATTEMPT: build/CodeView.app is not built (./build.sh)", flush=True)
        return 2
    if a.stills:
        return stills(a.appearance == "light")
    by_name = {n: k for k, (_, names) in CASES.items() for n in names}
    wanted = list(CASES) if not a.cases else []
    for n in a.cases:
        if n not in by_name:
            print(f"unknown case: {n}", flush=True)
            return 2
        if by_name[n] not in wanted:
            wanted.append(by_name[n])
    failed = 0
    for k in wanted:
        f, names = CASES[k]
        problems: list[str] = []
        ALARMS.clear()
        try:
            f(problems)
        except Exception as e:   # a case that cannot run fails, the others go on
            problems.append(f"error: {type(e).__name__}: {e}")
        problems += ALARMS
        label = ",".join(names)
        if problems:
            failed += 1
            print(f"CHAT CHECK FAIL {label}: {problems[:4]}", flush=True)
        else:
            print(f"CHAT CHECK OK {label}", flush=True)
    if failed:
        print(f"CHAT FAIL {failed}", flush=True)
        return 1
    print("CHAT ALL OK", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
