#!/usr/bin/env python3
"""I13a: how soon the viewer shows a session's rewrites, and what the rewrites cost while it runs
(build/reports/req/I13a-spec.md; the viewer's code is not changed).

    python3 tools/i13a-measure.py latency --front [--still] [--run N]   12 samples, the viewer taken as in front
    python3 tools/i13a-measure.py latency --back [--run N]              4 samples, the viewer behind (the default)
    python3 tools/i13a-measure.py cpu [--rounds 3] [--window 60] [--forms 1,2,3]   the forms in turn, as run-review measures

Form 4 (I13, build/reports/req/I13-spec.md 8): form 1 while following the session (session.follow started by the
scenario's foToggle after the chat is open, the viewer taken as in front by foFront), no rewrite: the follow's 2 s reads
of a transcript that does not grow.

What is looked at (no line is added to the viewer): the scenario steps status (the status bar's text: "git 変更なし" →
"git M" for the file of the tab in front; the nav is drawn again in the same main-thread block that sets it) and menu
(the chat's target list: "<name>（作業中）" and the like). The runner holds each PAUSE for the sampling interval, so the
steps pause → status → menu sample the screen about every 0.6 s; the time is the runner's when a line comes in.

How a session is imitated: one session of a fake viz (tools/fake_viz.py) whose cwd is the throwaway repository; its
status is changed by replacing the snapshot file (the fake reads it on every GET). A rewrite writes the file in place
(one line added at its end, nothing staged or committed) and appends an Edit record to the session's transcript.

Only throwaway repositories under build/i13a/ are used, the viewer's HOME is the case's own folder, nothing is sent
to a real viz or session, no pasteboard is read or written, and the viewer is never brought to the front
(--assume-frontmost only makes it take itself as in front). Every PID started goes to build/pids.txt and is stopped
by its Popen handle only. Results are appended to build/i13a/results.jsonl, one JSON object a run.
"""
from __future__ import annotations

import argparse
import importlib.util
import json
import os
import random
import re
import shutil
import signal
import statistics
import subprocess
import sys
import threading
import time
import uuid
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True


def _load(name: str, file: str):
    spec = importlib.util.spec_from_file_location(name, HERE / file)
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


RC = _load("run_chat", "run-chat.py")          # prepare's pieces, start_fake, session, note_pid, home_of, key
RA = RC.RA
ME = _load("measure", "measure.py")            # cpu_s and footprint, as run-review's measured pairs take them
ROOT, APP = RA.ROOT, RA.APP
BASE = ROOT / "build" / "i13a"
RESULTS = BASE / "results.jsonl"
PROJECT, SID = RC.PROJECT, RC.SID
NCPU = os.cpu_count() or 1
FILES = [f"web/src/measure/m{i:02}.ts" for i in range(1, 25)]
TAB_ELSE = FILES[-1]                            # form 2: the tab in front is another file
WORDS = {"busy": "作業中", "idle": "待機"}


def base_lines(rel: str) -> list[str]:
    n = Path(rel).stem
    return [f"// {n}: a small file the measuring session rewrites", f"export const {n}Name = \"{n}\";",
            f"export function {n}Size(xs: number[]): number {{", "  return xs.length;", "}"]


def prepare(name: str):
    c = RA.Ctx(name, base=BASE)
    shutil.rmtree(c.dir, ignore_errors=True)
    shutil.rmtree(RC.home_of(c), ignore_errors=True)
    for d in ("vizhome", "transcripts", "state", "shots"):
        (c.dir / d).mkdir(parents=True)
    RC.home_of(c).mkdir(parents=True)
    RA.make_repo(c)
    for rel in FILES:
        p = c.repo / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text("\n".join(base_lines(rel)) + "\n", encoding="utf-8")
    c.git("add", "-A"); c.git("commit", "-q", "-m", "measure files")
    c.added = {}                                 # rel -> lines added so far
    c.snap = c.dir / "snapshot.json"
    return c


def transcript_path(c) -> Path:
    name = "".join(ch if ch.isascii() and ch.isalnum() else "-" for ch in str(c.repo))   # fake_viz.transcript_dir_name
    return c.dir / "transcripts" / name / f"{SID}.jsonl"


def set_status(c, status: str) -> float:
    """the session's status in the fake's snapshot, replaced whole (a GET reads the old or the new file)"""
    s = RC.session(SID, status=status)
    s["cwd"] = str(c.repo)
    body = {"rev": 1, "slices": {"projects": [{"id": PROJECT, "name": "cv-actions/", "displayRoot": str(c.repo), "jsonui": True,
                                                "order": 0}], "sessions": [s], "agents": []}}
    tmp = c.snap.with_suffix(".tmp")
    tmp.write_text(json.dumps(body, ensure_ascii=False), encoding="utf-8")
    os.replace(tmp, c.snap)
    return time.time()


def rewrite(c, rel: str) -> float:
    """one edit as a session makes it: a line added at the end, written in place; its Edit record in the transcript"""
    k = c.added.get(rel, 0) + 1
    c.added[rel] = k
    lines = base_lines(rel) + [f"export const step{j} = {j};" for j in range(1, k + 1)]
    path = c.repo / rel
    with open(path, "w", encoding="utf-8") as f:           # in place (the same file, not a rename)
        f.write("\n".join(lines) + "\n")
    t = time.time()
    ts = datetime.fromtimestamp(t, timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"
    prev, new = lines[-2], lines[-1]
    tid = "toolu_" + uuid.uuid4().hex[:24]
    rec_a = {"type": "assistant", "sessionId": SID, "timestamp": ts, "cwd": str(c.repo),
             "message": {"role": "assistant", "content": [{"type": "tool_use", "id": tid, "name": "Edit",
                                                           "input": {"file_path": str(path), "old_string": prev, "new_string": prev + "\n" + new}}]}}
    rec_u = {"type": "user", "sessionId": SID, "timestamp": ts, "cwd": str(c.repo),
             "message": {"role": "user", "content": [{"type": "tool_result", "tool_use_id": tid, "content": "updated"}]},
             "toolUseResult": {"filePath": str(path), "oldString": prev, "newString": prev + "\n" + new,
                               "structuredPatch": [{"oldStart": len(lines) - 1, "oldLines": 1, "newStart": len(lines) - 1,
                                                    "newLines": 2, "lines": [" " + prev, "+" + new]}]}}
    tp = transcript_path(c)
    tp.parent.mkdir(parents=True, exist_ok=True)
    with open(tp, "a", encoding="utf-8") as f:
        f.write(json.dumps(rec_a, ensure_ascii=False) + "\n" + json.dumps(rec_u, ensure_ascii=False) + "\n")
    return t


def config(c, steps: list) -> None:
    RC.config(c, "VCHAT", steps, timing=RC.TIMING)


def head_steps(tab: str | None) -> list:
    """the changes mode (c through the key table, with the focus in the nav), checked once by its git row; the chat open"""
    s = [{"do": "setFocus", "which": "nav"}, RC.key("mode", "c", 8), {"do": "navRow", "rel": "session:git"}, {"do": "open"}]
    if tab:
        s.append({"do": "file", "rel": tab, "from": 1})
    return s


def launch(c, front: bool):
    home = RC.home_of(c)
    env = {**RA.base_env(), "TZ": "Asia/Tokyo", "JUI_VIZ_HOME": str(c.vizhome), "GIT_CONFIG_GLOBAL": str(c.dir / "gitconfig"),
           "GIT_CONFIG_SYSTEM": "/dev/null", "HOME": str(home), "CFFIXED_USER_HOME": str(home), "SHOT_PROTOCOL": "1",
           "SHOT_SETTLE": "0", "PYTHONDONTWRITEBYTECODE": "1"}
    argv = [str(APP), "--scenario", "VCHAT", "--scenario-config", str(c.dir / "scenario.json"), "--state-dir", str(c.dir / "state"),
            "--transcripts-dir", str(c.dir / "transcripts"), "--project", PROJECT, "--shots", str(c.dir / "shots"),
            *(["--assume-frontmost"] if front else []), str(c.open)]
    p = subprocess.Popen(argv, env=env, stdout=subprocess.PIPE, stderr=open(c.dir / "stderr.txt", "w"))
    RC.note_pid(p)
    return p


def loads() -> list[float]:
    return [round(x, 2) for x in os.getloadavg()]


def write_result(r: dict) -> None:
    BASE.mkdir(parents=True, exist_ok=True)
    with open(RESULTS, "a", encoding="utf-8") as f:
        f.write(json.dumps(r, ensure_ascii=False) + "\n")


def build_id() -> str:
    head = subprocess.run(["git", "rev-parse", "--short", "HEAD"], cwd=ROOT, capture_output=True, text=True).stdout.strip()
    st = APP.stat()
    return f"{head} (binary {time.strftime('%Y-%m-%d %H:%M:%S', time.localtime(st.st_mtime))})"


# --- latency -------------------------------------------------------------------------------------------------------

def latency(front: bool, still: bool, run: int) -> int:
    n = 12 if front else 4
    hold = 30.0 if front else 75.0                # a sample's longest wait for "git M" after its rewrite
    gap = 0.5                                     # the sampling interval held at each PAUSE
    cycles = int(hold / 0.6) + 6
    toggle_gap = (15, 25) if front else (75, 90)
    name = f"lat-{'front' if front else 'back'}-{run}"
    c = prepare(name)
    steps = head_steps(None)
    for k in range(n):
        rel = FILES[k]
        steps.append({"do": "file", "rel": rel, "from": 1})
        if still and k == 0:
            steps.append({"do": "still", "name": "i13a-tab-before"})
        steps.append({"do": "pause", "name": f"w{k}"})
        for j in range(cycles):
            steps += [{"do": "pause", "name": f"c{k}-{j}"}, {"do": "status"}, {"do": "menu"}]
        if still and k == 0:
            steps.append({"do": "still", "name": "i13a-tab-after"})
    config(c, steps)
    set_status(c, "idle")
    fake = RC.start_fake(c, "ok", c.snap)
    p = launch(c, front)
    rd = RA.Lines(p)
    out = open(c.dir / "stdout.txt", "w", encoding="utf-8")
    writes: dict[int, float] = {}
    seen: dict[int, float] = {}                   # sample -> first "git M" line time
    last_clean: dict[int, float] = {}             # sample -> the last "git 変更なし" line before it
    toggles: list[tuple[float, str]] = []
    states: list[tuple[float, str]] = []
    last_menu = 0.0
    status = "idle"
    next_toggle = time.time() + random.uniform(*toggle_gap)
    released = time.time()
    k_now = -1
    lines_n = 0
    problems: list[str] = []
    t_start = time.time()
    load0 = loads()
    deadline = time.time() + 60 + n * (hold + 20)
    try:
        while True:
            line = rd.next(deadline)
            if line is None:
                problems.append("timeout"); break
            if line == "" and rd.eof:
                problems.append("the viewer ended before READY"); break
            now = time.time()
            lines_n += 1
            out.write(f"{now - t_start:9.3f} {line}\n")
            if line.startswith(RC.ALARM_LINES) or line.startswith("BLANK "):
                problems.append(line[:160])
            if line.startswith("CHAT nav row=session:git") and "found=1" not in line:
                problems.append("not in the changes mode: " + line)
            m = re.match(r"CHAT status '(.*)'$", line)
            if m and 0 <= k_now < n and k_now in writes:
                text = m.group(1)
                if FILES[k_now] in text:
                    if "git M" in text and k_now not in seen:
                        seen[k_now] = now
                    elif "git 変更なし" in text and k_now not in seen:
                        last_clean[k_now] = now
            m = re.match(r"CHAT menu i=\d+ kind=session .*text=\"(.*)\"$", line)
            if m:
                last_menu = now
                w = re.search(r"（([^）]*)）", m.group(1))
                if w and (not states or states[-1][1] != w.group(1)):
                    states.append((now, w.group(1)))
            if line.startswith("STATE "):
                p.send_signal(signal.SIGUSR2)
            if line.startswith("PAUSE "):
                pn = line[6:]
                if now >= next_toggle:
                    status = "busy" if status == "idle" else "idle"
                    toggles.append((set_status(c, status), WORDS[status]))
                    next_toggle = now + random.uniform(*toggle_gap)
                if pn.startswith("w"):
                    k_now = int(pn[1:])
                    time.sleep(random.uniform(0, 5))
                    writes[k_now] = rewrite(c, FILES[k_now])
                    released = time.time()
                else:
                    kk = int(pn[1:].split("-")[0])
                    done = kk in seen or (kk in writes and now - writes[kk] > hold)
                    if not done:
                        time.sleep(max(0.0, released + gap - time.time()))
                    released = time.time()
                p.send_signal(signal.SIGUSR2)
            if line.startswith("READY"):
                break
    finally:
        stopped = RA.stop(p)
        stopped_fake = RA.stop(fake)
        end = time.time() + 2
        while True:
            line = rd.next(end)
            if line is None or (line == "" and rd.eof):
                break
            out.write(f"{time.time() - t_start:9.3f} {line}\n")
        out.close()
    file_lat = []
    for k in range(n):
        if k not in writes:
            continue
        if k in seen:
            file_lat.append({"sample": k, "rel": FILES[k], "s": round(seen[k] - writes[k], 2),
                             "lower": round(max(0.0, last_clean.get(k, writes[k]) - writes[k]), 2)})
        else:
            file_lat.append({"sample": k, "rel": FILES[k], "s": None, "over": hold})
    state_lat = []
    for i, (t, word) in enumerate(toggles):
        # seen before the next change (a line up to 1 s after it may still be this change's: the menu line follows the fetch)
        t_next = toggles[i + 1][0] + 1 if i + 1 < len(toggles) else 1e18
        hit = next((ts for ts, w in states if t <= ts < t_next and w == word), None)
        if hit is None and last_menu - t < (16 if front else 61):
            continue                              # the run ended before one reading of viz could show it: not a sample
        state_lat.append({"to": word, "s": round(hit - t, 2) if hit else None})
    load1 = loads()
    res = {"kind": "latency", "front": front, "run": run, "build": build_id(), "ncpu": NCPU, "load_before": load0, "load_after": load1,
           "file": file_lat, "state": state_lat, "stopped": stopped and stopped_fake, "problems": problems, "lines": lines_n,
           "stills": sorted(x.name for x in (c.dir / "shots").glob("*.png")), "at": time.strftime("%Y-%m-%d %H:%M:%S")}
    write_result(res)
    def summary(xs):
        v = [x["s"] for x in xs if x["s"] is not None]
        miss = sum(1 for x in xs if x["s"] is None)
        if not v:
            return f"none seen ({miss} not seen)"
        return f"n={len(v)} min={min(v)} median={round(statistics.median(v), 2)} max={max(v)} not seen={miss}"
    print(f"I13A latency {'front' if front else 'back'} run {run}: file {summary(file_lat)}")
    print(f"I13A latency {'front' if front else 'back'} run {run}: state {summary(state_lat)}")
    print(f"I13A load before {load0} after {load1} (cpus {NCPU}); stopped={stopped and stopped_fake} problems={problems}")
    return 0 if not problems and stopped and stopped_fake else 1


# --- CPU and footprint ---------------------------------------------------------------------------------------------

def quiet_transcript(c) -> None:
    """form 4: the session's transcript there, with no edit in it (the follow finds nothing to open)"""
    ts = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"
    rec = {"type": "user", "sessionId": SID, "timestamp": ts, "cwd": str(c.repo),
           "message": {"role": "user", "content": "measure the follow while nothing is rewritten"}}
    tp = transcript_path(c)
    tp.parent.mkdir(parents=True, exist_ok=True)
    tp.write_text(json.dumps(rec, ensure_ascii=False) + "\n", encoding="utf-8")


def cpu_once(form: int, rnd: int, window: int, settle: int = 10) -> dict:
    """form 1: no rewrite (the tab on another file); 2: m01 rewritten every 2 s, the tab on another file; 3: the same,
    the tab on m01; 4: form 1 while following the session (I13). Fresh state each time; the session busy in all."""
    c = prepare(f"cpu-{form}-{rnd}")
    tab = FILES[0] if form == 3 else TAB_ELSE
    steps = head_steps(tab)
    if form == 4:
        quiet_transcript(c)
        steps += [{"do": "foFront", "on": 1}, {"do": "foToggle"}, {"do": "foWait"}, {"do": "foState", "tag": "cpu"}]
    config(c, steps)
    set_status(c, "busy")
    fake = RC.start_fake(c, "ok", c.snap)
    p = launch(c, True)
    rd = RA.Lines(p)
    lines: list[str] = []
    res = {"kind": "cpu", "form": form, "round": rnd, "window_s": window, "settle_s": settle, "build": build_id(), "ncpu": NCPU,
           "at": time.strftime("%Y-%m-%d %H:%M:%S")}
    stop_rw = threading.Event()
    rw_count = [0]

    def rewriter():
        while not stop_rw.wait(2.0):
            rewrite(c, FILES[0]); rw_count[0] += 1

    drain_stop = threading.Event()

    def drain():
        while not drain_stop.is_set():
            line = rd.next(time.time() + 0.5)
            if line == "" and rd.eof:
                return
            if line:
                lines.append(line)

    th = None
    dr = None
    try:
        deadline = time.time() + 120
        while True:
            line = rd.next(deadline)
            if line is None:
                res["error"] = "timeout"; break
            if line == "" and rd.eof:
                res["error"] = "the viewer ended before READY"; break
            lines.append(line)
            if line.startswith(RC.ALARM_LINES) or line.startswith("BLANK "):
                res.setdefault("problems", []).append(line[:160])
            if line.startswith("CHAT nav row=session:git") and "found=1" not in line:
                res.setdefault("problems", []).append("not in the changes mode: " + line)
            if line.startswith(("PAUSE ", "STATE ")):
                p.send_signal(signal.SIGUSR2)
            if line.startswith("READY"):
                break
        if form == 4 and "error" not in res:
            st = [x for x in lines if x.startswith("FOLLOW state tag=cpu ")]
            if not st or " on=1 " not in st[-1]:
                res.setdefault("problems", []).append("not following: " + (st[-1][:160] if st else "no FOLLOW state"))
        if "error" not in res:
            dr = threading.Thread(target=drain, daemon=True); dr.start()
            if form in (2, 3):
                th = threading.Thread(target=rewriter, daemon=True); th.start()
            time.sleep(settle)
            res["footprint_mb"], _ = ME.footprint(p.pid)
            res["load_before"] = loads()
            c0, w0 = ME.cpu_s(p.pid), time.time()
            n0 = rw_count[0]
            time.sleep(window)
            c1, w1 = ME.cpu_s(p.pid), time.time()
            res["load_after"] = loads()
            res["rewrites_in_window"] = rw_count[0] - n0
            res["cpu_pct"] = round((c1 - c0) / (w1 - w0) * 100, 3) if c0 is not None and c1 is not None else None
            res["cpu_window_s"] = round(w1 - w0, 1)
            res["footprint_after_mb"], _ = ME.footprint(p.pid)
            res["busy_load"] = max(res["load_before"][0], res["load_after"][0]) > NCPU / 2
            if form == 4:
                res["follow_lines_in_run"] = sum(1 for x in lines if x.startswith("FOLLOW "))
    finally:
        stop_rw.set()
        if th:
            th.join(5)
        stopped = RA.stop(p)
        drain_stop.set()
        if dr:
            dr.join(3)
        stopped_fake = RA.stop(fake)
    res["stopped"] = stopped and stopped_fake
    (c.dir / "stdout.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")
    write_result(res)
    print(f"I13A cpu form {form} round {rnd}: cpu={res.get('cpu_pct')}% footprint={res.get('footprint_mb')}→{res.get('footprint_after_mb')} MB "
          f"rewrites={res.get('rewrites_in_window')} load {res.get('load_before')}→{res.get('load_after')} busy={res.get('busy_load')} "
          f"stopped={res['stopped']} {res.get('error') or ''} {res.get('problems') or ''}", flush=True)
    return res


def cpu(rounds: int, window: int, forms: tuple[int, ...] = (1, 2, 3)) -> int:
    rows = []
    for rnd in range(1, rounds + 1):
        for form in forms:
            rows.append(cpu_once(form, rnd, window))
    bad = [r for r in rows if r.get("error") or r.get("problems") or not r.get("stopped")]
    for form in forms:
        v = [r["cpu_pct"] for r in rows if r["form"] == form and r.get("cpu_pct") is not None]
        q = [r["cpu_pct"] for r in rows if r["form"] == form and r.get("cpu_pct") is not None and not r.get("busy_load")]
        f = [r["footprint_after_mb"] for r in rows if r["form"] == form and r.get("footprint_after_mb") is not None]
        print(f"I13A cpu form {form}: median {round(statistics.median(v), 3) if v else None}% of {v}; "
              f"quiet only {round(statistics.median(q), 3) if q else None}%; footprint after median {statistics.median(f) if f else None} MB")
    return 1 if bad else 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("what", choices=["latency", "cpu"])
    ap.add_argument("--front", action="store_true")
    ap.add_argument("--back", action="store_true")
    ap.add_argument("--still", action="store_true")
    ap.add_argument("--run", type=int, default=1)
    ap.add_argument("--rounds", type=int, default=3)
    ap.add_argument("--window", type=int, default=60)
    ap.add_argument("--forms", default="1,2,3")
    a = ap.parse_args()
    if not APP.exists():
        print("I13A CANNOT ATTEMPT: build/CodeView.app is not built (./build.sh)")
        return 2
    if a.what == "latency":
        if a.front == a.back:
            print("latency needs --front or --back")
            return 2
        return latency(a.front, a.still, a.run)
    forms = tuple(int(x) for x in a.forms.split(",") if x.strip())
    if not forms or any(f not in (1, 2, 3, 4) for f in forms):
        print("--forms takes 1 2 3 4, comma separated")
        return 2
    return cpu(a.rounds, a.window, forms)


if __name__ == "__main__":
    sys.exit(main())
