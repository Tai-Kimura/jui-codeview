"""Run one scenario of CodeView.app off screen, wait for READY, then measure.

    python3 tools/measure.py S1            # S1..S5, S5x, KEYS, ALL, WAIT
    python3 tools/measure.py S4 --appearance light --suffix=-light
    python3 tools/measure.py WAIT [--wait-timeout 90]   # waits for an agent waiting on the person (viz), then captures

footprint <pid> after ~10 s steady, idle CPU over 30 s (proc_pid_rusage), optional
"close all tabs" step (SIGUSR1). Every PID started is recorded in build/pids.txt and stopped
with SIGTERM by PID only; the script confirms it is gone.

The targets (viz project id, files, lines) come from scenarios.local.json at the repository
root (git-ignored; copy scenarios.example.json). SCENARIOS=<file> picks another one.
Everything the run writes goes under build/ (git-ignored): shots/, state/, logs/, results.jsonl, pids.txt.
"""
import ctypes, json, os, re, signal, subprocess, sys, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BUILD = os.path.join(ROOT, "build")
BIN = os.environ.get("CODEVIEW_BIN") or os.path.join(BUILD, "CodeView.app/Contents/MacOS/CodeView")   # CODEVIEW_BIN: an A/B build elsewhere
SHOTS = os.environ.get("SHOTS_DIR") or os.path.join(BUILD, "shots")   # SHOTS_DIR: a repeat run that must not overwrite the shots
STATE = os.environ.get("MEASURE_STATE") or os.path.join(BUILD, "state")   # the viewer's state folder (seen.json, review.json), never ~/.local/state
LOGS = os.path.join(BUILD, "logs")
PIDS = os.path.join(BUILD, "pids.txt")
RESULTS = os.path.join(BUILD, "results.jsonl")
CONFIG = os.environ.get("SCENARIOS") or os.path.join(ROOT, "scenarios.local.json")

def load_config():
    if not os.path.exists(CONFIG):
        sys.exit(f"no scenario config: {CONFIG} (copy scenarios.example.json to scenarios.local.json and fill it in)")
    with open(CONFIG) as f: return json.load(f)

libc = ctypes.CDLL("/usr/lib/libSystem.B.dylib")
class RU(ctypes.Structure):
    _fields_ = [("uuid", ctypes.c_uint8 * 16), ("user", ctypes.c_uint64), ("system", ctypes.c_uint64),
                ("pkg_idle_wkups", ctypes.c_uint64), ("interrupt_wkups", ctypes.c_uint64), ("pageins", ctypes.c_uint64),
                ("wired", ctypes.c_uint64), ("resident", ctypes.c_uint64), ("phys_footprint", ctypes.c_uint64),
                ("start_abs", ctypes.c_uint64), ("exit_abs", ctypes.c_uint64), ("pad", ctypes.c_uint64 * 40)]
class TB(ctypes.Structure):
    _fields_ = [("numer", ctypes.c_uint32), ("denom", ctypes.c_uint32)]
tb = TB(); libc.mach_timebase_info(ctypes.byref(tb))

def rusage(pid):
    r = RU()
    return None if libc.proc_pid_rusage(int(pid), 2, ctypes.byref(r)) != 0 else r

def cpu_s(pid):
    r = rusage(pid)
    return None if r is None else (r.user + r.system) * tb.numer / tb.denom / 1e9

def footprint(pid):
    out = subprocess.run(["footprint", str(pid)], capture_output=True, text=True).stdout
    m = re.search(r"Footprint:\s*([\d.]+)\s*(KB|MB|GB)", out)
    if not m: return None, out[:400]
    v = float(m.group(1)) * {"KB": 1 / 1024, "MB": 1, "GB": 1024}[m.group(2)]
    return round(v, 1), out

def peak(raw):
    m = re.search(r"phys_footprint_peak:\s*([\d.]+)\s*(KB|MB|GB)", raw or "")
    return None if not m else round(float(m.group(1)) * {"KB": 1 / 1024, "MB": 1, "GB": 1024}[m.group(2)], 1)

def alive(pid):
    try: os.kill(pid, 0); return True
    except ProcessLookupError: return False

def run(scenario, extra=(), suffix="", settle=10, cpu_window=30, close_tabs=False, frontmost=False):
    cfg = load_config()
    os.makedirs(SHOTS, exist_ok=True); os.makedirs(STATE, exist_ok=True); os.makedirs(LOGS, exist_ok=True)
    # docs/verify/11 3.1: every measured run starts from the default prefs, and 03 15.4 from no places.json (WAIT
    # switches projects: the next run would open that project's last page); only in a state folder under build/
    for n in ("prefs.json", "places.json"):
        q = os.path.join(STATE, n)
        if os.path.realpath(STATE).startswith(os.path.realpath(BUILD) + os.sep) and os.path.isfile(q):
            os.remove(q)
    args = [BIN, "--scenario", scenario, "--scenario-config", CONFIG, "--shots", SHOTS, "--state-dir", STATE]
    if cfg.get("project"): args += ["--project", cfg["project"]]
    if cfg.get("seen"): args += ["--seen", cfg["seen"]]
    args += list(extra)
    if frontmost: args.append("--assume-frontmost")
    if os.environ.get("NOSHOT"): args[args.index("--shots") + 1] = ""
    env = dict(os.environ, SHOT_SUFFIX=suffix, SHOT_PROTOCOL="1", SHOT_SETTLE=str(settle))
    p = subprocess.Popen(args, stdout=subprocess.PIPE, stderr=open(os.path.join(LOGS, f"{scenario}{suffix}.err"), "w"), env=env, text=True)
    with open(PIDS, "a") as f: f.write(f"{p.pid} {scenario}{suffix} {time.strftime('%H:%M:%S')}\n")
    res = {"scenario": scenario + suffix, "pid": p.pid, "lines": [], "shots": {}}
    t0 = time.time()
    try:
        while True:
            ln = p.stdout.readline()
            if not ln:
                res["error"] = "exited early"; break
            ln = ln.rstrip("\n"); res["lines"].append(ln); print(scenario, ln, flush=True)
            if ln.startswith("STATE "):
                # the scene is ready: let it settle, measure from outside, hand the value to the app, which stamps and captures
                time.sleep(settle)
                fp, _ = footprint(p.pid)
                with open(os.path.join(STATE, "mem.txt"), "w") as f: f.write(str(int(round(fp))) if fp is not None else "?")
                res["shots"][ln.split(" ", 1)[1]] = fp
                os.kill(p.pid, signal.SIGUSR2)
            if ln.startswith("READY"): break
            if time.time() - t0 > 600: res["error"] = "timeout"; break
        if "error" not in res:
            res["ready_s"] = round(time.time() - t0, 1)
            time.sleep(settle)
            res["footprint_mb"], raw = footprint(p.pid)
            full = subprocess.run(["footprint", "-v", str(p.pid)], capture_output=True, text=True).stdout
            res["peak_mb"] = peak(full)
            res["rusage_footprint_mb"] = round(rusage(p.pid).phys_footprint / 1048576, 1)
            c0 = cpu_s(p.pid); w0 = time.time()
            time.sleep(cpu_window)
            c1 = cpu_s(p.pid); w1 = time.time()
            res["idle_cpu_pct"] = round((c1 - c0) / (w1 - w0) * 100, 3)
            res["cpu_window_s"] = round(w1 - w0, 1)
            res["footprint_after_idle_mb"], _ = footprint(p.pid)
            if os.environ.get("VMMAP"):
                open(os.path.join(LOGS, f"vmmap-{scenario}{suffix}.txt"), "w").write(subprocess.run(["vmmap", "--summary", str(p.pid)], capture_output=True, text=True).stdout)
                open(os.path.join(LOGS, f"footprint-{scenario}{suffix}.txt"), "w").write(subprocess.run(["footprint", "-v", str(p.pid)], capture_output=True, text=True).stdout)
            if close_tabs:
                import select
                os.kill(p.pid, signal.SIGUSR1)
                r, _, _ = select.select([p.stdout], [], [], 20)
                ln = p.stdout.readline().rstrip("\n") if r else "NO-CLOSED-LINE"; res["lines"].append(ln)
                time.sleep(settle)
                res["footprint_tabs_closed_mb"], _ = footprint(p.pid)
    finally:
        if alive(p.pid):
            os.kill(p.pid, signal.SIGTERM)
        try: p.wait(timeout=10)
        except subprocess.TimeoutExpired:
            os.kill(p.pid, signal.SIGKILL); p.wait(timeout=5)
        res["gone"] = not alive(p.pid)
    with open(RESULTS, "a") as f: f.write(json.dumps(res, ensure_ascii=False) + "\n")
    print(json.dumps({k: v for k, v in res.items() if k != "lines"}, ensure_ascii=False), flush=True)
    return res

if __name__ == "__main__":
    sc = sys.argv[1]
    # WAIT captures a state that ends when the person answers: a short settle and a short CPU window
    kw = {"settle": 3, "cpu_window": 5} if sc == "WAIT" else {}
    extra = []
    suffix = ""
    for a in sys.argv[2:]:
        if a == "--close-tabs": kw["close_tabs"] = True
        elif a == "--frontmost": kw["frontmost"] = True
        elif a.startswith("--settle="): kw["settle"] = int(a.split("=")[1])
        elif a.startswith("--cpu="): kw["cpu_window"] = int(a.split("=")[1])
        elif a.startswith("--suffix="): suffix = a.split("=", 1)[1]
        else: extra.append(a)
    run(sc, extra, suffix=suffix, **kw)
