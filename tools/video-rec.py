#!/usr/bin/env python3
"""The introduction video's takes (build/reports/video/capture-spec-p.md, the script's 5 and 8): a stage made of the
repository's samples and the fake viz, the scenario REC run on it, its frames put together as one mp4.

    python3 tools/video-rec.py <scene.json> [--scale 2] [--appearance dark] [--keep-png] [--draw layer|cache]
                                            [--clock step|real] [--measure] [--fresh-stage]

The scene file (tools/video-scenes/<id>.json):
  {"name": id, "launch": "A"|"B"|"R"|"R2"|"D", "case": the B launch's case (all, none, failed, unspec3, fanout,
   sparse, home, stale), "appearance", "size", "fps", "end", "prep": [steps not filmed], "prepEnd", "steps": [REC's
   steps, Sources/RecScenario.swift], "merge": true (R10b), "paste",
   "sessions": [the numbers of the snapshot's sessions, default all of the launch's projects'],
   "start": {number: status}, "slots": "all" (1-6 numbered; else 1-4), "reply": "b11"|"d16" (--reply and
   --status-flow busy,idle), "replyAfter" (--reply-after-gets, default 5), "deliverAfter" (--deliver-after), "cleanWorktree": the review sample's worktree whose uncommitted changes are put away for the take (R10b), "edits": [edit sets made before the start], "pauses": {name: [change, …]}}
A change: {"s": number, "status": busy|idle|waiting|ended} (busy adds the session's main agent, the others take it
off; waiting has waitingFor "question" unless "waitingFor" says else) or {"edit": an edit set's name} (its lines
written into the sample's files and the session's transcript now). A step {"do": "pause", "name": n} has the changes
of pauses[n] made before the viewer goes on (then a step {"do": "poll"} reads viz).

Everything is made under build/video/ (the takes' HOME): stage/ (the projects; cases/<case>; state/<id>;
transcripts/<id>; viz/<id>/vizhome, the fake viz's home; snapshot/<id>.json; verify/<id>, results/<id>; keys.json),
.local/state (the viewer's XDG_STATE_HOME, outside the stage) and out/<id>/ (<id>.mp4, sheet.png, frames.jsonl, events.jsonl, outs.jsonl, beeps.jsonl, stats.json, stdout.txt).
The stage's projects are built once (stage/.built; --fresh-stage builds them again); what a take changes in them is
put back after it. The viewer is this worktree's build/CodeView.app, its folders all given (--state-dir,
--transcripts-dir, --verify-dir, --results-dir, --keys, JUI_VIZ_HOME, HOME and CFFIXED_USER_HOME, and XDG_STATE_HOME
under the fake home, build/video/.local/state, outside the stage: 05 11.3 (c)): nothing of the person's is read. A
viewer that refuses the take (REC refused) fails it. What it starts (the fake viz, the viewer) goes to build/pids.txt and is stopped by its own process
(SIGTERM or SIGHUP to this script stops them too). The PNGs are removed once the mp4 is made (unless --keep-png).
--measure draws one frame after the prep (out/<id>-measure/f000000.png, for the pointer's places). Exits 1 when the
take failed: the send gate shut, the merge gate shut (a scene with REC.merge), a TALK unsent, a REC step failed (REC FAIL), no
frames or frames missed, a wait over the limit, or a beep (main's problems). Standard library
only, and ffmpeg.
"""
from __future__ import annotations

import argparse
import datetime
import hashlib
import importlib.util
import json
import re
import shutil
import signal
import statistics
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
BUILD = ROOT / "build"
VIDEO = BUILD / "video"              # the takes' HOME (the screen shows ~/stage/…)
STAGE = VIDEO / "stage"              # the sandbox the send and merge gates look at
OUTS = VIDEO / "out"
APP = BUILD / "CodeView.app" / "Contents" / "MacOS" / "CodeView"
FAKE = HERE / "fake_viz.py"
FIX = HERE / "fixtures"
PIDS = BUILD / "pids.txt"
STAGE_VERSION = "p3"
NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]*")

_spec = importlib.util.spec_from_file_location("run_actions", HERE / "run-actions.py")
RA = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(RA)

# the stage's projects and sessions (the script's 5.3 and 5.4: neutral names only)
P_APP, P_ACT, P_REV = "smpl00000001", "smpl00000002", "smpl00000003"
CASES = ["all", "none", "failed", "unspec3", "fanout", "sparse", "home"]
REVIEW_SESSION = "11111111-1111-4111-8111-111111111111"     # review-fixture's author (the instruction's target)
SESSIONS = {  # number: (id, title, project)
    1: ("a1000000-0000-4000-8000-000000000001", "登録画面", P_APP),
    2: ("a1000000-0000-4000-8000-000000000002", "テストの追加", P_APP),
    3: ("a1000000-0000-4000-8000-000000000003", "文言の見直し", P_ACT),
    4: (REVIEW_SESSION, "API の確認", P_REV),
    5: ("a1000000-0000-4000-8000-000000000005", "一覧の並び", P_ACT),
    6: ("a1000000-0000-4000-8000-000000000006", "設定画面", P_APP),
}
ACT = "ファイルを編集中"
REPLIES = {
    "b11": "分岐が増えたのは、次の 2 つのためです。\n\n- メールが空の時は、送らずに画面に文を出す\n- 409 の時は、ログイン画面へ案内する\n\n"
           "どちらも spec の `branchContracts` にあります。\n",
    "d16": "この画面の API のエラーの扱いは次のとおりです。\n\n| 応答 | 画面の動き |\n|---|---|\n| 201 | 次の画面へ |\n"
           "| 409 | ログイン画面へ案内 |\n| そのほか | エラーの文を出す |\n",
}
# the edit sets (the script's 5.5): (session number, project, file, insert or replace, a regex of the line, the lines
# put in after it or the line's new text). Only the samples' own words
INS, REP = "insert", "replace"
EDITS: dict[str, list[tuple]] = {
    "two": [  # 2 テストの追加: none of register's record inputs
        (2, P_APP, "web/tests/unit/generated/home.branches.test.ts", INS, r'^describe\("home\.onRefresh"', ['  // 再読み込みの境界を足す']),
        (2, P_APP, "web/tests/unit/generated/login.branches.test.ts", INS, r'^describe\(', ['  // 入力が空の時を足す']),
        (2, P_APP, "docs/screens/json/home.spec.json", REP, r'"description": "一覧の画面"', '"description": "一覧と検索の画面"'),
        (2, P_APP, "docs/screens/layouts/home.json", REP, r'"id": "home_root"', '"id": "home_root", "padding": 16'),
        (2, P_APP, "docs/screens/json/login.spec.json", REP, r'"description": "ログインの画面"', '"description": "ログインと再設定の画面"'),
    ],
    "six": [  # 6 設定画面
        (6, P_APP, "docs/screens/json/settings.spec.json", REP, r'"description": "通知などの設定を変える画面"', '"description": "通知と表示の設定を変える画面"'),
        (6, P_APP, "web/tests/unit/contracts/SettingsFormatter.contract.test.ts", INS, r'formats_on', ['  it("formats_off", () => {});']),
        (6, P_APP, "docs/screens/json/profile.spec.json", REP, r'"description": "プロフィールを見て直す画面"', '"description": "プロフィールを見て直す画面（写真つき）"'),
        (6, P_APP, "web/tests/unit/generated/settings.branches.test.ts", INS, r'^describe\(', ['  // 保存の失敗を足す']),
    ],
    # 1 登録画面 (D19c: three, one at a time; E21 and A1: one)
    "one-vm": [(1, P_APP, "web/src/viewmodels/RegisterViewModel.ts", INS, r'isSubmitting: boolean;', ['  // 送信中はボタンを押せない'])],
    "one-ios": [(1, P_APP, "ios/Sources/VerifyApp/RegisterViewModel.swift", INS, r'func onSubmit\(\)', ['        // 送信中はボタンを押せない'])],
    "one-test": [(1, P_APP, "web/tests/unit/generated/register.branches.test.ts", INS, r'^describe\("register\.onSubmit"', ['  // 送信中の二度押しを足す'])],
    # 4 API の確認's edits in the review sample's main folder (B12d, after 09:40 of 2026-01-15)
    "rev-ps1": [(4, P_REV, "app/web/src/helpers/PasswordStrength.ts", INS, r'^export', ['// 長さだけで弱いと決めない'])],
    "rev-ps2": [(4, P_REV, "app/web/src/helpers/PasswordStrength.ts", INS, r'長さだけで弱いと決めない', ['// 記号を 1 つ以上で強い'])],
}


def log(msg: str) -> None:
    print(msg, flush=True)


def inside(p: Path, top: Path) -> Path:
    """p made real, refused unless it is strictly under top (made real): the stage and the outputs only"""
    r, t = p.resolve(), top.resolve()
    if r == t or t not in r.parents:
        raise RuntimeError(f"{p} is not under {top}")
    return r


def clear(p: Path, top: Path) -> None:
    inside(p, top)
    shutil.rmtree(p, ignore_errors=True)


def note_pid(pid: int) -> None:
    with open(PIDS, "a", encoding="utf-8") as f:
        f.write(f"{pid}\n")


def gitenv() -> dict:
    return {**RA.base_env(), "GIT_CONFIG_GLOBAL": str(STAGE / "gitconfig"), "GIT_CONFIG_SYSTEM": "/dev/null",
            "GIT_AUTHOR_DATE": RA.DATE, "GIT_COMMITTER_DATE": RA.DATE, "HOME": str(VIDEO),
            "GIT_CEILING_DIRECTORIES": str(STAGE.resolve())}     # a git run in the stage never goes up to a repository above it


def git(args: list[str], cwd: Path) -> str:
    r = subprocess.run(["git", *args], cwd=cwd, env=gitenv(), capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"git {' '.join(args)}: {r.stderr.strip()}")
    return r.stdout


def run_tool(argv: list[str], what: str) -> str:
    r = subprocess.run([sys.executable, *argv], env=gitenv(), capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"{what}: " + (r.stdout + r.stderr)[-500:])
    return r.stdout


def dir_name(path: str) -> str:
    return "".join(c if (c.isascii() and c.isalnum()) else "-" for c in path)


# --- the stage's projects (built once) ---

def roots() -> dict:
    return {P_APP: (STAGE / "sample-app" / "sample-app").resolve(), P_ACT: (STAGE / "sample-actions" / "sample-actions").resolve(),
            P_REV: (STAGE / "sample-review" / "sample-review").resolve()}


def build_stage(force: bool) -> None:
    mark = STAGE / ".built"
    if not force and mark.is_file() and mark.read_text(encoding="utf-8").strip() == STAGE_VERSION:
        return
    clear(STAGE, VIDEO)
    STAGE.mkdir(parents=True)
    (STAGE / "gitconfig").write_text("[user]\n\tname = sample\n\temail = sample@example.invalid\n[commit]\n\tgpgsign = false\n"
                                     "[init]\n\tdefaultBranch = main\n", encoding="utf-8")
    # sample-app with two apps (5.3: app-b as run-verify's places_setup, one commit at a fixed time)
    run_tool([str(HERE / "verify-fixture.py"), str(STAGE / "sample-app"), "--case", "all", "--name", "sample-app"], "verify-fixture all")
    app = STAGE / "sample-app" / "sample-app"
    for rel, text in (("app-b/jui.config.json", '{ "spec_directory": "docs/screens/json" }\n'),
                      ("app-b/docs/screens/json/start.spec.json", (app / "docs/screens/json/login.spec.json").read_text(encoding="utf-8"))):
        p = app / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text, encoding="utf-8")
    git(["add", "-f", "app-b"], app)
    git(["commit", "-q", "-m", "second app"], app)
    for c in CASES + ["stale"]:
        run_tool([str(HERE / "verify-fixture.py"), str(STAGE / "cases" / c), "--case", "all" if c == "stale" else c, "--name", "sample-app"],
                 f"verify-fixture {c}")
    vm = STAGE / "cases" / "stale" / "sample-app" / "web/src/viewmodels/RegisterViewModel.ts"
    vm.write_text(vm.read_text(encoding="utf-8").replace("isSubmitting: boolean;", "isSubmitting: boolean;  // 送信中", 1), encoding="utf-8")
    act = STAGE / "sample-actions" / "sample-actions"
    act.mkdir(parents=True)
    RA.copy_tree(FIX / "actions" / "repo" / "c1", act)
    git(["init", "-q", "-b", "main"], act)
    git(["add", "-A"], act)
    git(["commit", "-q", "-m", "initial"], act)
    run_tool([str(HERE / "review-fixture.py"), "--variant", "fresh", "--out", str(STAGE / "sample-review"), "--repo-name", "sample-review"],
             "review-fixture")
    shorten_review_note(STAGE / "sample-review")
    (STAGE / "keys.json").write_text(json.dumps({"format": "jui-codeview-keys", "version": 1, "preset": "fps"}) + "\n", encoding="utf-8")
    mark.write_text(STAGE_VERSION + "\n", encoding="utf-8")


NOTE = "全角の英数字と記号は、半角に直してから検証する。"


def shorten_review_note(out: Path) -> None:
    """the feature commit's long note (one sentence said again and again, read as a drawing fault on the card) said once,
    in the stage's copy only: the commit amended with its own author, committer and dates; expect.json's id follows"""
    wt = out / "wt-feat"
    spec = wt / "app/docs/screens/json/register.spec.json"
    text = spec.read_text(encoding="utf-8")
    long = re.search(r'"notes": "((?:' + re.escape(NOTE) + r')+)"', text)
    if not long or long.group(1) == NOTE:
        return
    old = git(["rev-parse", "HEAD"], wt).strip()
    who = git(["log", "-1", "--format=%cn%x00%ce%x00%cI"], wt).strip().split("\0")
    spec.write_text(text.replace(long.group(0), f'"notes": "{NOTE}"', 1), encoding="utf-8")
    env = {**gitenv(), "GIT_COMMITTER_NAME": who[0], "GIT_COMMITTER_EMAIL": who[1], "GIT_COMMITTER_DATE": who[2]}
    env.pop("GIT_AUTHOR_DATE", None)                      # the author's own (kept by --amend)
    subprocess.run(["git", "add", "app/docs/screens/json/register.spec.json"], cwd=wt, env=env, check=True)
    subprocess.run(["git", "commit", "-q", "--amend", "--no-edit"], cwd=wt, env=env, check=True)
    new = git(["rev-parse", "HEAD"], wt).strip()
    ex = out / "expect.json"
    ex.write_text(ex.read_text(encoding="utf-8").replace(old, new), encoding="utf-8")
    # the records name the spec among their inputs: its new sha256 and the inputs' combined hash (verify-fixture's
    # combined_hash), or the review page reads them as old and shows nothing measured
    rel = "app/docs/screens/json/register.spec.json"
    sha = hashlib.sha256(spec.read_bytes()).hexdigest()
    fixed = 0
    for rec in sorted((out / "verify").glob("*/*.json")):
        j = json.loads(rec.read_text(encoding="utf-8"))
        files = j.get("inputs", {}).get("files", [])
        hit = [f for f in files if f["path"] == rel]
        if not hit:
            continue
        for f in hit:
            f["sha256"] = sha
        h = hashlib.sha256()
        for f in sorted(files, key=lambda f: f["path"].encode("utf-8")):
            h.update(f["path"].encode("utf-8") + b"\0" + f["sha256"].encode("ascii") + b"\n")
        j["inputs"]["hash"] = h.hexdigest()
        rec.write_text(json.dumps(j, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        fixed += 1
    if not fixed:
        raise RuntimeError("review note: no record names the spec")
    log(f"review note said once: {old[:7]} -> {new[:7]}, records {fixed}")


# --- one take's part of the stage ---

class Take:
    def __init__(self, scene: dict):
        self.scene = scene
        self.id = scene["name"]
        if not NAME.fullmatch(self.id):
            raise RuntimeError(f"scene name {self.id!r}: letters, digits, . _ - only")
        self.launch = scene.get("launch", "D")
        self.case = scene.get("case", "all")
        if self.launch == "B" and self.case not in CASES + ["stale"]:
            raise RuntimeError(f"no case {self.case}")
        self.touched: dict[Path, set[str]] = {}        # repo: files a take wrote (put back after it)
        self.kept: dict[Path, bytes] = {}             # files a take put away (their bytes, written back after it)
        self.today = datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=9))).strftime("%Y-%m-%d")
        self.review_day = self.launch in ("R", "R2")
        self.edit_clock = datetime.datetime(2026, 1, 15, 0, 45, tzinfo=datetime.timezone.utc)   # R2's edits: after 09:40 JST

    def projects(self) -> list[tuple[str, str, Path, int]]:
        r = roots()
        if self.launch == "B":
            return [(P_APP, "sample-app", (STAGE / "cases" / self.case / "sample-app").resolve(), 1)]
        if self.launch in ("R", "R2"):
            return [(P_REV, "sample-review", r[P_REV], 1)]
        return [(P_APP, "sample-app", r[P_APP], 1), (P_ACT, "sample-actions", r[P_ACT], 2), (P_REV, "sample-review", r[P_REV], 3)]

    def dirs(self) -> None:
        for d in ("state", "transcripts", "viz", "verify", "results"):
            p = STAGE / d / self.id
            clear(p, STAGE)
            p.mkdir(parents=True)
        (STAGE / "snapshot").mkdir(exist_ok=True)
        self.state, self.trans, self.viz = STAGE / "state" / self.id, STAGE / "transcripts" / self.id, STAGE / "viz" / self.id
        self.verify, self.results, self.snap = STAGE / "verify" / self.id, STAGE / "results" / self.id, STAGE / "snapshot" / f"{self.id}.json"
        # the records: the projects' stores in one folder (D: sample-app's and sample-review's keys together)
        srcs = {"B": [STAGE / "cases" / self.case], "R": [STAGE / "sample-review"], "R2": [STAGE / "sample-review"]}.get(
            self.launch, [STAGE / "sample-app", STAGE / "sample-review"])
        for s in srcs:
            for sub, dst in (("verify", self.verify), ("results", self.results)):
                if (s / sub).is_dir():
                    for k in (s / sub).iterdir():
                        (shutil.copytree if k.is_dir() else shutil.copy2)(k, dst / k.name)
            if s == STAGE / "sample-review":
                for k in (s / "transcripts").iterdir():          # its made transcript (4 API の確認's worktree edit)
                    shutil.copytree(k, self.trans / k.name)
                if self.launch in ("R", "R2") and (s / "state").is_dir():
                    for k in (s / "state").iterdir():
                        shutil.copy2(k, self.state / k.name)

    def sessions(self) -> list[int]:
        pids = {p[0] for p in self.projects()}
        want = self.scene.get("sessions")
        return [n for n in SESSIONS if SESSIONS[n][2] in pids and (want is None or n in want)]

    def write_slots(self) -> None:
        nums = self.sessions()
        slots = {str(n): n for n in nums if self.scene.get("slots") == "all" or n <= 4}
        (self.state / "slots.json").write_text(json.dumps({"version": 1, "slots": {
            k: {"session": SESSIONS[n][0], "project": SESSIONS[n][2], "name": SESSIONS[n][1], "at": "2026-01-14T00:00:00Z"}
            for k, n in slots.items()}}, ensure_ascii=False) + "\n", encoding="utf-8")

    def write_snapshot(self) -> None:
        ps = self.projects()
        cwd = {p[0]: p[2] for p in ps}
        projects = [{"id": pid, "name": name, "displayRoot": str(root), "jsonui": pid != P_ACT, "order": o} for pid, name, root, o in ps]
        sessions, agents = [], []
        start = {int(k): v for k, v in self.scene.get("start", {}).items()}
        for i, n in enumerate(self.sessions()):
            sid, title, pid = SESSIONS[n]
            s = {"id": sid, "label": f"s{i + 1}", "title": title, "projectId": pid, "cwd": str(cwd[pid]), "status": "idle",
                 "relay": True, "prompt": True, "launch": "channels"}
            sessions.append(s)
            self.set_status(s, agents, start.get(n, "idle"))
        self.snap.write_text(json.dumps({"rev": 1, "slices": {"projects": projects, "sessions": sessions, "agents": agents}},
                                        ensure_ascii=False), encoding="utf-8")

    @staticmethod
    def set_status(s: dict, agents: list, status: str, waiting_for: str = "question") -> None:
        s["status"] = status
        s.pop("waitingFor", None)
        if status == "waiting":
            s["waitingFor"] = waiting_for
        agents[:] = [a for a in agents if a.get("id") != s["id"]]
        if status == "busy":       # the working count comes from the agents (5.4)
            agents.append({"id": s["id"], "sessionId": s["id"], "state": "busy", "kind": "main", "act": ACT})

    def change(self, changes: list) -> None:
        j = json.loads(self.snap.read_text(encoding="utf-8"))
        agents = j["slices"].setdefault("agents", [])
        for c in changes:
            if "edit" in c:
                self.edit(c["edit"])
                continue
            sid = SESSIONS[int(c["s"])][0]
            for s in j["slices"]["sessions"]:
                if s["id"] == sid:
                    self.set_status(s, agents, c["status"], c.get("waitingFor", "question"))
        j["rev"] = j.get("rev", 1) + 1
        self.snap.write_text(json.dumps(j, ensure_ascii=False), encoding="utf-8")

    def edit(self, name: str) -> None:
        """an edit set: each file changed now, and the session's transcript given the same edit at the same time"""
        r = roots()
        if self.launch == "B":
            r[P_APP] = (STAGE / "cases" / self.case / "sample-app").resolve()
        for n, pid, rel, kind, pat, new in EDITS[name]:
            repo = r[pid]
            path = repo / rel
            lines = path.read_text(encoding="utf-8").split("\n")
            at = next((i for i, x in enumerate(lines) if re.search(pat, x)), None)
            if at is None:
                raise RuntimeError(f"edit {name}: no line {pat} in {rel}")
            if kind == INS:
                lines[at + 1:at + 1] = new
                patch = {"oldStart": at + 2, "oldLines": 0, "newStart": at + 2, "newLines": len(new), "lines": ["+" + x for x in new]}
            else:
                old = lines[at]
                lines[at] = re.sub(pat, new, old, count=1)
                patch = {"oldStart": at + 1, "oldLines": 1, "newStart": at + 1, "newLines": 1, "lines": ["-" + old, "+" + lines[at]]}
            path.write_text("\n".join(lines), encoding="utf-8")
            self.touched.setdefault(repo, set()).add(rel)
            if self.review_day:
                self.edit_clock += datetime.timedelta(minutes=5)
                ts = self.edit_clock
            else:
                ts = datetime.datetime.now(datetime.timezone.utc)
            sid = SESSIONS[n][0]
            rec = {"type": "assistant", "sessionId": sid, "timestamp": ts.strftime("%Y-%m-%dT%H:%M:%S.") + f"{ts.microsecond // 1000:03d}Z",
                   "toolUseResult": {"filePath": str(path), "type": "update", "structuredPatch": [patch]}}
            d = self.trans / dir_name(str(repo))
            d.mkdir(parents=True, exist_ok=True)
            with open(d / f"{sid}.jsonl", "a", encoding="utf-8") as f:
                f.write(json.dumps(rec, ensure_ascii=False, separators=(",", ":")) + "\n")

    def put_back(self) -> None:
        for repo, files in self.touched.items():
            git(["checkout", "--", *sorted(files)], repo)
        self.touched = {}
        for path, data in self.kept.items():            # a worktree's own uncommitted changes, as the stage made them
            path.write_bytes(data)
        self.kept = {}

    def clean_worktree(self, rel: str) -> None:
        """R10b: the review sample's worktree (rel under the stage's sample-review) without its uncommitted changes
        for the take (its merge's worktree-clean check), their bytes kept and written back after it"""
        if not NAME.fullmatch(rel):                    # one plain name under the sample, never a path out of the stage
            raise RuntimeError(f"cleanWorktree {rel!r}: a folder name under the stage's sample-review")
        wt = inside(STAGE / "sample-review" / rel, STAGE / "sample-review")
        changed = [l[3:] for l in git(["status", "--porcelain", "--untracked-files=no"], wt).splitlines() if l[:2].strip()]
        for f in changed:
            self.kept[wt / f] = (wt / f).read_bytes()
        if changed:
            git(["checkout", "--", *changed], wt)


# --- the fake viz and the viewer ---

def start_fake(t: Take) -> subprocess.Popen:
    argv = [sys.executable, str(FAKE), "--dir", str(t.viz), "--mode", "ok", "--snapshot", str(t.snap),
            "--transcripts", str(t.trans), "--deliver-after", "0"]
    if t.scene.get("reply"):
        rp = t.viz / "reply.md"
        rp.write_text(REPLIES[t.scene["reply"]], encoding="utf-8")
        # busy for the first replyAfter reads after the delivery (the viewer's own checks read too), then the reply
        argv += ["--reply", str(rp), "--status-flow", "busy,idle", "--reply-after-gets", str(t.scene.get("replyAfter", 5))]
    if t.scene.get("deliverAfter") is not None:       # seconds (real) before a sent message shows in its transcript
        argv += ["--deliver-after", str(t.scene["deliverAfter"])]
    p = subprocess.Popen(argv, stdout=subprocess.PIPE, env=RA.base_env())
    try:                                               # stopped while it starts (a signal, an error): it is not left running
        note_pid(p.pid)
        rd = RA.Lines(p)
        deadline = time.time() + 10
        while True:
            line = rd.next(deadline)
            if line is None or (line == "" and rd.eof):
                break
            if line.strip().startswith("FAKE port="):
                return p
        raise RuntimeError("the fake viz did not start")      # stopped below, as any other way out (6.2)
    except BaseException:
        signal.pthread_sigmask(signal.SIG_BLOCK, {signal.SIGTERM, signal.SIGHUP})
        try:
            RA.stop(p)
        finally:
            signal.pthread_sigmask(signal.SIG_UNBLOCK, {signal.SIGTERM, signal.SIGHUP})
        raise


def cpu_seconds(pid: int) -> float | None:
    r = subprocess.run(["ps", "-o", "time=", "-p", str(pid)], capture_output=True, text=True)
    t = r.stdout.strip()
    if not t:
        return None
    secs = 0.0
    for x in t.replace("-", ":").split(":"):
        secs = secs * 60 + float(x)
    return secs


def pct(xs: list[float], q: float) -> float:
    if not xs:
        return 0.0
    s = sorted(xs)
    return s[min(len(s) - 1, int(round(q * (len(s) - 1))))]


def make_sheet(mp4: Path, sheet: Path) -> None:
    """one frame a second, five to a row, 1920 px wide (the designer's look at a take)"""
    r = subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(mp4), "-vf", "fps=1,scale=380:-2,tile=5x8:padding=5:color=white",
                        "-frames:v", "1", str(sheet)], capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError("ffmpeg sheet: " + r.stderr[-400:])


ENC = ["-c:v", "libx264", "-crf", "14", "-preset", "medium", "-pix_fmt", "yuv420p",
       "-color_primaries", "bt709", "-color_trc", "iec61966-2-1", "-colorspace", "bt709", "-movflags", "+faststart"]


def make_movie(out: Path, name: str, fps: float, end: float, stepped: bool) -> Path:
    """step clock: the frames are one each 1/fps, in order (f%06d.png); real clock: each frame lasts until the next
    one by frames.jsonl (a missed tick holds the frame before)"""
    mp4 = out / f"{name}.mp4"
    if stepped:
        argv = ["ffmpeg", "-y", "-loglevel", "error", "-framerate", f"{fps:g}", "-i", str(out / "f%06d.png"), *ENC, str(mp4)]
    else:
        fr = sorted((json.loads(x) for x in (out / "frames.jsonl").read_text(encoding="utf-8").splitlines() if x.strip()), key=lambda f: f["t"])
        lst = out / "frames.txt"
        with open(lst, "w", encoding="utf-8") as f:
            for i, x in enumerate(fr):
                d = (fr[i + 1]["t"] if i + 1 < len(fr) else end) - x["t"]
                f.write(f"file 'f{x['n']:06d}.png'\nduration {max(d, 0.001):.4f}\n")
            if fr:
                f.write(f"file 'f{fr[-1]['n']:06d}.png'\n")
        argv = ["ffmpeg", "-y", "-loglevel", "error", "-f", "concat", "-safe", "0", "-i", str(lst), "-fps_mode", "cfr", "-r", f"{fps:g}", *ENC, str(mp4)]
    r = subprocess.run(argv, capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError("ffmpeg: " + r.stderr[-400:])
    return mp4


def on_signal(signum, _frame):
    raise SystemExit(128 + signum)        # finally stops what was started


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("scene")
    ap.add_argument("--scale", type=float, default=2)
    ap.add_argument("--appearance")
    ap.add_argument("--keep-png", action="store_true")
    ap.add_argument("--draw", choices=["layer", "cache"], default="layer", help="layer: the layers as shown (a fade too); cache: cacheDisplay as the stills")
    ap.add_argument("--clock", choices=["step", "real"], default="step", help="step: REC's own clock, a frame each 1/fps of it; real: the real clock")
    ap.add_argument("--measure", action="store_true", help="one frame after the prep, kept as a PNG (the pointer's places)")
    ap.add_argument("--fresh-stage", action="store_true")
    a = ap.parse_args()
    signal.signal(signal.SIGTERM, on_signal)
    signal.signal(signal.SIGHUP, on_signal)
    inside(VIDEO, BUILD)
    scene = json.loads(Path(a.scene).read_text(encoding="utf-8"))
    t = Take(scene)
    fps = float(scene.get("fps", 30))
    look = a.appearance or scene.get("appearance", "dark")
    stepped = a.clock == "step"
    w0 = time.time()
    build_stage(a.fresh_stage)
    extra = ("" if a.scale == 2 else f"-{a.scale:g}x") + ("" if a.draw == "layer" else "-cache") + ("" if stepped else "-real") + ("-measure" if a.measure else "")
    out = OUTS / f"{t.id}{extra}"
    if inside(out, VIDEO).parent != OUTS.resolve():
        raise RuntimeError(f"{out} is not right under {OUTS}")
    clear(out, VIDEO)
    out.mkdir(parents=True)
    steps = [] if a.measure else scene.get("steps", [])
    end = (1 / fps) if a.measure else float(scene.get("end", (max((s["t"] for s in steps), default=0)) + 1))
    t.dirs()
    t.write_slots()
    t.write_snapshot()
    base = {"R": STAGE / "sample-review", "R2": STAGE / "sample-review", "B": STAGE / "cases" / t.case}.get(t.launch, STAGE / "sample-app")
    cfg = json.loads((base / "scenarios.json").read_text(encoding="utf-8")) if (base / "scenarios.json").is_file() else {}
    proj = t.projects()
    cfg["project"] = str(proj[0][2])
    rec = {"sandbox": str(STAGE.resolve()), "size": scene.get("size", [1920, 972]), "scale": a.scale, "fps": fps, "end": end,
           "draw": a.draw, "clock": a.clock, "steps": steps, "prep": scene.get("prep", [])}
    for k in ("prepEnd", "merge", "paste"):
        if k in scene:
            rec[k] = scene[k]
    cfg["REC"] = rec
    conf = out / "scenario.json"
    conf.write_text(json.dumps(cfg, ensure_ascii=False), encoding="utf-8")
    # the state folders under the fake home, outside the stage: a default viz home under the sandbox shuts the send
    # gate (05 11.3 (c)), and nothing of the app's goes to the person's own
    xdg = VIDEO / ".local" / "state"
    xdg.mkdir(parents=True, exist_ok=True)
    env = {**gitenv(), "TZ": "Asia/Tokyo", "JUI_VIZ_HOME": str(t.viz / "vizhome"), "HOME": str(VIDEO.resolve()),
           "CFFIXED_USER_HOME": str(VIDEO.resolve()), "XDG_STATE_HOME": str(xdg.resolve()), "SHOT_PROTOCOL": "1"}
    day = "2026-01-15" if t.launch in ("R", "R2") else t.today
    argv = [str(APP), "--scenario", "REC", "--scenario-config", str(conf), "--state-dir", str(t.state), "--keys", str(STAGE / "keys.json"),
            "--transcripts-dir", str(t.trans), "--verify-dir", str(t.verify), "--results-dir", str(t.results),
            "--project", proj[0][0], "--day", day, "--seen", "2026-01-14T00:00:00+09:00", "--appearance", look, "--assume-frontmost",
            "--shots", str(out), str(proj[0][2])]
    lines: list[str] = []
    cpu = t_ready = None
    fake = p = None
    try:
        for name in scene.get("edits", []):
            t.edit(name)
        if scene.get("cleanWorktree"):
            t.clean_worktree(scene["cleanWorktree"])
        fake = start_fake(t)
        with open(out / "stdout.txt", "w", encoding="utf-8") as stdout, open(out / "stderr.txt", "w") as stderr:
            p = subprocess.Popen(argv, env=env, stdout=subprocess.PIPE, stderr=stderr)
            note_pid(p.pid)
            rd = RA.Lines(p)
            deadline = time.time() + end * 3 + 240
            while True:
                line = rd.next(deadline)
                if line is None or (line == "" and rd.eof):
                    lines.append("NO READY")
                    break
                lines.append(line); stdout.write(line + "\n"); stdout.flush()
                if line.startswith("PAUSE "):
                    t.change(scene.get("pauses", {}).get(line[6:].strip(), []))
                    p.send_signal(signal.SIGUSR2)
                elif line.startswith("STATE "):
                    p.send_signal(signal.SIGUSR2)
                elif line.startswith("READY"):
                    t_ready = time.time()
                    cpu = cpu_seconds(p.pid)
                    break
    finally:
        # the clean-up is not cut short by a second signal (what was started is stopped, the samples put back)
        signal.pthread_sigmask(signal.SIG_BLOCK, {signal.SIGTERM, signal.SIGHUP})
        try:
            if p is not None:
                RA.stop(p)
            if fake is not None:
                RA.stop(fake)
            t.put_back()
        finally:
            signal.pthread_sigmask(signal.SIG_UNBLOCK, {signal.SIGTERM, signal.SIGHUP})
    refused = [x for x in lines if x.startswith("REC refused")]
    if refused:
        log(f"VIDEO REC FAIL {t.id}: {refused[0]}")
        return 1
    if not t_ready:
        log(f"VIDEO REC FAIL {t.id}: {lines[-1] if lines else 'no output'}")
        return 1
    if a.measure:
        log(f"VIDEO MEASURE {t.id}: {out / 'f000000.png'}")
        return 0
    fr = sorted((json.loads(x) for x in (out / "frames.jsonl").read_text(encoding="utf-8").splitlines() if x.strip()), key=lambda f: f["t"])
    gaps = [(fr[i + 1]["t"] - fr[i]["t"]) * 1000 for i in range(len(fr) - 1)]
    want = int(round(end * fps))
    gate = next((x for x in lines if x.startswith("REC gate")), "")
    begin = next((x for x in lines if x.startswith("REC begin")), "")
    rec_end = next((x for x in lines if x.startswith("REC end")), "")
    beeps = [x for x in lines if x.startswith("REC beep")]
    png_bytes = sum(f.stat().st_size for f in out.glob("f*.png"))
    mp4 = make_movie(out, t.id, fps, end, stepped)
    make_sheet(mp4, out / "sheet.png")
    if not a.keep_png:
        for f in out.glob("f*.png"):
            f.unlink()
    problems = []
    if "send=1" not in gate:
        problems.append("send gate shut: " + gate)
    if scene.get("merge") and "merge=yes" not in gate:
        problems.append("merge gate shut: " + gate)
    if any(x.startswith("TALK unsent") for x in lines):
        problems.append("TALK unsent")
    if "failed=" in rec_end or any(x.startswith("REC FAIL") for x in lines):
        problems.append(next((x for x in lines if x.startswith("REC FAIL")), rec_end))
    if len(fr) != want:
        problems.append(f"frames {len(fr)} of {want}")
    if any(x.startswith("REC wait over") for x in lines):
        problems.append("drawn with the app's work going on: " + " ".join(x.split("REC wait over ")[1] for x in lines if x.startswith("REC wait over")))
    if beeps:
        problems.append(f"beeps {len(beeps)}: " + " ".join(x.split("t=")[1] for x in beeps))
    stats = {
        "scene": t.id, "launch": t.launch, "case": t.case if t.launch == "B" else None, "scale": a.scale, "appearance": look, "seconds": end,
        "frames": len(fr), "frames_wanted": want, "missed": max(0, want - len(fr)), "beeps": len(beeps),
        "beep_times": [float(x.split("t=")[1]) for x in beeps],
        "skipped_encoder_busy": int(rec_end.split("skipped=")[1].split()[0]) if "skipped=" in rec_end else None,
        # frames that waited (REC's clock still) for the app's work, the longest wait, and those drawn past the limit
        "waits": int(rec_end.split("waits=")[1].split()[0]) if "waits=" in rec_end else None,
        "wait_max_s": float(rec_end.split("waitMax=")[1].split()[0]) if "waitMax=" in rec_end else None,
        "wait_over": [float(x.split("t=")[1]) for x in lines if x.startswith("REC wait over")],
        "gap_ms": {"mean": round(statistics.mean(gaps), 1) if gaps else 0, "p95": round(pct(gaps, 0.95), 1), "max": round(max(gaps), 1) if gaps else 0},
        "draw_ms": {"mean": round(statistics.mean([f["draw"] for f in fr]), 1) if fr else 0, "p95": round(pct([f["draw"] for f in fr], 0.95), 1),
                    "max": round(max((f["draw"] for f in fr), default=0), 1)},
        "cpu_seconds": cpu, "png_mb": round(png_bytes / 1048576, 1), "mp4_mb": round(mp4.stat().st_size / 1048576, 2),
        "wall_seconds": round(time.time() - w0, 1), "gate": gate, "begin": begin, "end": rec_end, "problems": problems,
    }
    (out / "stats.json").write_text(json.dumps(stats, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    log(("VIDEO REC FAIL " if problems else "VIDEO REC ") + json.dumps(stats, ensure_ascii=False))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
