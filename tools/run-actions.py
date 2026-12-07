#!/usr/bin/env python3
"""The send and merge tests of the verify actions (docs/verify/05-viewer-actions.md section 14).

    python3 tools/run-actions.py [case ...]           all cases (not e2e-*) or the named ones
    python3 tools/run-actions.py --keep <case>        only the repository and the config (nothing is started)
    python3 tools/run-actions.py --stills [--appearance light]

Only a fake viz (tools/fake_viz.py) and throwaway repositories under build/actions/ are used: nothing is sent to a
real viz or session, and no real repository is written. Each case writes one line to build/actions/results.jsonl.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import select
import signal
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / "build" / "actions"
APP = ROOT / "build" / "CodeView.app" / "Contents" / "MacOS" / "CodeView"
FIX = ROOT / "tools" / "fixtures" / "actions"
FAKE = ROOT / "tools" / "fake_viz.py"
SID = "11111111-1111-4111-8111-111111111111"
SID2 = "22222222-2222-4222-8222-222222222222"
DATE = "2026-01-15T00:00:00+0000"
PROJECT = "cvtest000001"
KEY = "chg-test-0001"
SAFE_ABS = re.compile(r"^(/[A-Za-z0-9._@+-]+)+$")


KEEP = False   # --keep: build each case's repository and config, run nothing

# --- helpers ---

def base_env() -> dict:
    """os.environ without any git variable (05 14.1): with GIT_DIR and the like from a hook or a shell, git would act
    on another repository than the throwaway one, and GIT_CONFIG_PARAMETERS / GIT_TEMPLATE_DIR could add hooks."""
    return {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}


class Lines:
    """Reads a child's stdout by lines with a deadline (select on the raw fd): a child that stops printing cannot hold
    the driver (readline alone blocks until a line comes)."""
    def __init__(self, p: subprocess.Popen):
        self.fd = p.stdout.fileno()
        self.buf = b""
        self.eof = False

    def next(self, deadline: float) -> str | None:
        """The next line, "" at the end of the output, None when the deadline passed first."""
        while b"\n" not in self.buf:
            if self.eof:
                if self.buf:
                    line, self.buf = self.buf, b""
                    return line.decode("utf-8", "replace")
                return ""
            left = deadline - time.time()
            if left <= 0:
                return None
            r, _, _ = select.select([self.fd], [], [], min(left, 1.0))
            if r:
                chunk = os.read(self.fd, 65536)
                if chunk:
                    self.buf += chunk
                else:
                    self.eof = True
        line, self.buf = self.buf.split(b"\n", 1)
        return line.decode("utf-8", "replace")


class Ctx:
    def __init__(self, name: str, base: Path | None = None):
        self.name = name
        self.dir = (base or BUILD) / name   # base: another runner's folder (run-chat.py: build/chat)
        self.repo = self.dir / "repo"
        self.wt = self.dir / "wt"
        self.vizhome = self.dir / "vizhome"
        self.open = self.repo            # the folder the viewer opens (merge-open-worktree / merge-bare: a worktree)
        self.env = {**base_env(), "GIT_CONFIG_GLOBAL": str(self.dir / "gitconfig"), "GIT_CONFIG_SYSTEM": "/dev/null",
                    "GIT_AUTHOR_DATE": DATE, "GIT_COMMITTER_DATE": DATE}
        self.port = 0
        self.vals: dict = {}

    def git(self, *args, cwd: Path | None = None, check=True) -> str:
        r = subprocess.run(["git", *args], cwd=cwd or self.repo, env=self.env, capture_output=True, text=True)
        if check and r.returncode != 0:
            raise RuntimeError(f"git {' '.join(args)}: {r.stderr.strip()}")
        return r.stdout.strip()

    def tip(self, ref: str) -> str:
        return self.git("rev-parse", ref)


def copy_tree(src: Path, dst: Path) -> None:
    for p in src.rglob("*"):
        if p.is_file():
            t = dst / p.relative_to(src)
            t.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(p, t)


def make_repo(c: Ctx) -> None:
    """14.2: c1 on main, feat/register-409 in the worktree wt with c2 and c3."""
    (c.dir / "gitconfig").write_text("[user]\n\tname = cv-test\n\temail = cv-test@example.invalid\n[commit]\n\tgpgsign = false\n"
                                     "[init]\n\tdefaultBranch = main\n", encoding="utf-8")
    c.repo.mkdir(parents=True)
    copy_tree(FIX / "repo" / "c1", c.repo)
    c.git("init", "-q", "-b", "main", str(c.repo), cwd=c.dir)
    c.git("add", "-A"); c.git("commit", "-q", "-m", "initial")
    c.git("branch", "feat/register-409")
    c.git("worktree", "add", "-q", "../wt", "feat/register-409")
    copy_tree(FIX / "repo" / "c2", c.wt)
    c.git("add", "-A", cwd=c.wt); c.git("commit", "-q", "-m", "register: email format", cwd=c.wt)
    copy_tree(FIX / "repo" / "c3", c.wt)
    c.git("add", "-A", cwd=c.wt); c.git("commit", "-q", "-m", "register: normalizer", cwd=c.wt)


def append(p: Path, line: str) -> None:
    with open(p, "a", encoding="utf-8") as f:
        f.write(line + "\n")


def commit_main(c: Ctx, edit, msg: str, cwd: Path | None = None) -> None:
    cwd = cwd or c.repo
    edit(cwd)
    c.git("add", "-A", cwd=cwd); c.git("commit", "-q", "-m", msg, cwd=cwd)


def readme_line3(text: str):
    def edit(cwd: Path):
        p = cwd / "README.md"
        lines = p.read_text(encoding="utf-8").split("\n")
        lines[2] = text
        p.write_text("\n".join(lines), encoding="utf-8")
    return edit


def transcript_dir_name(root: str) -> str:
    return re.sub(r"[^A-Za-z0-9]", "-", root)


# --- the instruction the viewer must send (5.3, 5.6) ---

def fill(template: str, c: Ctx) -> str:
    return (template.replace("{TIP12}", c.vals["shaB"][:12]).replace("{MB12}", c.vals["mb"][:12])
            .replace("{W}", str(c.wt)))


def item_long(n: int) -> list:
    code = [{"path": "web/src/util/EmailNormalizer.ts", "line": i, "platform": "web"} for i in range(1, 31)]
    return [{"key": f"it-{i}", "category": "unverified", "rule": "N1", "anchor": "part:app|register:helper:EmailNormalizer",
             "screen": "register", "code": code} for i in range(1, n + 1)]


ITEMS2 = [
    {"key": "it-1", "category": "excluded", "rule": "E4", "anchor": "excl:app|register:onSubmit:createUser:500",
     "screen": "register", "spec": {"path": "docs/screens/json/register.spec.json", "line": 212}},
    {"key": "it-2", "category": "unverified", "rule": "N1", "anchor": "part:app|register:helper:EmailNormalizer",
     "screen": "register", "code": [{"path": "web/src/util/EmailNormalizer.ts", "line": 9, "platform": "web"},
                                    {"path": "web/src/util/EmailNormalizer.ts", "line": 14, "platform": "web"}]},
]


# --- the cases ---

def session(sid=SID, **kw) -> dict:
    s = {"id": sid, "label": "s1" if sid == SID else "s2", "title": "会員登録の修正" if sid == SID else "別の作業",
         "projectId": PROJECT, "status": "idle", "relay": True, "prompt": True, "launch": "channels"}
    s.update(kw)
    return s


SEND = {
    # name: (mode, sessions, cfg changes, expected lines, posts, extra)
    "send-ok": dict(),
    "send-queued": dict(mode="ok-queued", sessions=[session(status="busy")],
                        expect=["ACTION fix target session={SID} by=author status=busy take=yes",
                                "ACTION fix dialog mode=send warn=busy", "ACTION fix arrival state=arrived after=*s"]),
    "send-waiting": dict(sessions=[session(status="waiting", waitingFor="permission prompt")],
                         expect=["ACTION fix dialog mode=send warn=waiting-permission"]),
    "send-question": dict(sessions=[session(status="waiting", waitingFor="question")],
                          expect=["ACTION fix dialog mode=send warn=waiting-question"]),
    "send-ended": dict(sessions=[session(status="ended"), session(SID2)], cfg={"pick": 0},
                       expect=["VPICK rows=1 eligible=1", "ACTION fix target session={SID2} by=picked status=idle take=yes",
                               "ACTION fix dialog mode=send warn=not-author,author-ended", "VDIALOG … shown=true …"],
                       body_sid=SID2),
    "send-none": dict(sessions=[session(status="ended")], keys=["left", "enter", "esc"], posts=0,
                      expect=["ACTION fix dialog mode=copy-only code=no-target warn=author-ended",
                              "VDIALOG verb=fix mode=copy-only … buttons=copy,cancel … primary=none …",
                              "ACTION fix copy chars={N} sha={S8}", "VSTATUS -"]),
    "send-norelay": dict(sessions=[session(relay=False)], posts=0, closes=True,
                         expect=["ACTION fix dialog mode=copy-only code=no-target warn=author-cannot", "VSTATUS -"]),
    "send-sub": dict(cfg={"viaAgent": True}, expect=["ACTION fix target session={SID} by=author …",
                                                     "ACTION fix dialog mode=send warn=via-parent"]),
    "send-pick-keys": dict(sessions=[session(status="ended"), session(SID2)], cfg={"pickKeys": ["down", "up", "enter"]},
                           expect=["VPICK rows=1 eligible=1", "ACTION fix target session={SID2} by=picked status=idle take=yes",
                                   "VDIALOG … shown=true …"], body_sid=SID2),
    "send-candidate": dict(sessions=[session(status="ended"), session(SID2)], cfg={"pick": 0, "authors2": True},
                           expect=["VPICK rows=1 eligible=1", "ACTION fix target session={SID2} by=picked …",
                                   "ACTION fix dialog mode=send warn=candidate,author-ended", "VDIALOG … shown=true …"],
                           body_sid=SID2),
    "send-rotate": dict(mode="rotate", posts=2, same_id=True,
                        expect=["ACTION fix post try=1 status=401 …", "ACTION fix token reread changed=true",
                                "ACTION fix post try=2 status=200 fail=none state=sent …", "ACTION fix result state=sent code=ok"]),
    "send-token-bad": dict(mode="token-bad", expect=["ACTION fix post try=1 status=401 …", "ACTION fix token reread changed=false",
                                                     "ACTION fix result state=failed code=token",
                                                     'VDIALOG … status="viz のトークンが合わない。viz を起動し直した直後なら、少し待ってからもう一度送る" …']),
    "send-404-session": dict(mode="s404-session", expect=["ACTION fix result state=failed code=session-ended"]),
    "send-404-route": dict(mode="s404-route", expect=["ACTION fix result state=failed code=no-endpoint",
                                                     'VDIALOG … status="…viz fake 0…" frame=*']),
    "send-409": dict(mode="s409", expect=["ACTION fix post try=1 status=409 …", "ACTION fix result state=failed code=rejected-409",
                                          "VDIALOG … buttons=copy,cancel … primary=none …"]),
    "send-429": dict(mode="s429", expect=["ACTION fix result state=failed code=queue-full",
                                          'VDIALOG … labels="指示文をコピー|閉じる|もう一度送る" … primary=on …',
                                          "VSTATUS 指示を送れなかった: 相手が、前に送られた指示をまだ受け取っていない。少し待ってからもう一度送る"]),
    "send-413": dict(mode="s413", expect=["ACTION fix result state=failed code=too-long"]),
    "send-503": dict(mode="s503", expect=["ACTION fix result state=failed code=not-ready"]),
    "send-500": dict(mode="s500", expect=["ACTION fix result state=unknown code=unknown-outcome", "ACTION fix arrival state=missing …"]),
    "send-undelivered": dict(mode="undelivered", expect=["ACTION fix post try=1 status=200 fail=none state=undelivered …",
                                                         "ACTION fix result state=undelivered code=queue-full"]),
    "send-unknown": dict(mode="unknown", expect=["ACTION fix result state=unknown code=unknown-outcome",
                                                 "VDIALOG … buttons=copy,cancel … primary=none …", "ACTION fix arrival state=missing after=*s"]),
    "send-garbage": dict(mode="garbage", expect=["ACTION fix post try=1 status=200 fail=none state=- …",
                                                 "ACTION fix result state=unknown code=unknown-outcome"]),
    "send-timeout": dict(mode="timeout", posts=2, same_id=True,
                         expect=["ACTION fix post try=1 status=0 fail=timeout state=- ms=*", "ACTION fix post try=2 status=0 fail=timeout …",
                                 "ACTION fix result state=unknown code=unknown-outcome", "ACTION fix arrival state=missing after=*s",
                                 "VSTATUS 指示が届いていない（*:* に送信）。もう一度送るか、指示文をコピーして渡す"]),
    "send-timeout-delivered": dict(mode="timeout-delivered", posts=2, same_id=True, one_record=True,
                                   expect=["ACTION fix post try=1 status=0 fail=timeout state=- ms=*",
                                           "ACTION fix post try=2 status=0 fail=timeout …", "ACTION fix result state=unknown …",
                                           "ACTION fix arrival state=arrived …"]),
    "send-drop": dict(mode="drop-once", posts=2, same_id=True, one_record=True,
                      expect=["ACTION fix post try=1 status=0 fail=closed …", "ACTION fix post try=2 status=200 fail=none state=sent …",
                              "ACTION fix arrival state=arrived …"]),
    "send-refused": dict(mode="refuse", posts=0, closes=True,
                         expect=["ACTION fix viz server=ok …", "ACTION fix dialog mode=copy-only code=viz-unreachable …"]),
    "send-noviz": dict(mode=None, posts=None, closes=True,
                       expect=["ACTION fix viz server=missing port=-", "ACTION fix dialog mode=copy-only code=viz-missing …"]),
    "send-malformed": dict(mode="malformed", posts=None, closes=True,
                           expect=["ACTION fix viz server=malformed port=-", "ACTION fix dialog mode=copy-only code=viz-missing …"]),
    "send-dup": dict(keys=["right", "enter", "enter", "enter"], confirms=1),
    "send-early-enter": dict(cfg={"noGuardWait": True}, keys=["cmd-enter", "esc"], posts=0, confirms=0,
                             expect=["ACTION fix cancel"]),
    "send-cancel": dict(keys=["esc"], posts=0, expect=["ACTION fix cancel"]),
    "send-enter-default": dict(keys=["enter"], posts=0, expect=["ACTION fix cancel"]),
    # 03 15.1 (I1c): Return held on cancel is dropped (the window stays, no cancel); Tab and → held move the focus
    # (dialog.next repeats); then Esc
    "send-held": dict(keys=["enter-held", "dump", "tab-held", "dump", "right-held", "dump", "esc"], posts=0,
                      expect=["VKEYS-DIALOG VDIALOG … focus=cancel primary=on executing=false shown=true …",
                              "VKEYS-DIALOG VDIALOG … focus=primary primary=on executing=false shown=true …",
                              "VKEYS-DIALOG VDIALOG … focus=copy primary=on executing=false shown=true …",
                              "ACTION fix cancel"]),
    "send-again": dict(cfg={"repeat": 2, "keys2": ["right", "enter"]}, posts=2, records=2,
                       expect=["ACTION fix confirm id=* attempt=1", "ACTION fix dialog mode=resend warn=resend",
                               "ACTION fix confirm id=* attempt=2"]),
    "send-unknown-again": dict(mode="unknown", cfg={"repeat": 2, "keys2": ["right", "enter", "esc"], "notArrivedSec": 600},
                               posts=1, confirms=1,
                               expect=["ACTION fix result state=unknown code=unknown-outcome", "ACTION fix dialog mode=resend warn=resend-wait",
                                       "VDIALOG … primary=off …", "ACTION fix copy chars={N} sha={S8}"]),
    "send-long": dict(cfg={"items": 45}, expect=["ACTION fix begin … form=compact", "ACTION fix dialog mode=send warn=compact"]),
    "send-over": dict(cfg={"items": 400}, posts=0, closes=True,
                      expect=["ACTION fix begin … form=over", "ACTION fix dialog mode=copy-only code=too-long …"]),
    "send-unsafe": dict(cfg={"branch": "feat/it's", "anchor1": "excl:app|register:on Submit:createUser:500"},
                        expect=["ACTION fix dialog mode=send warn=hidden"]),
    "send-noactions": dict(args=["--no-actions"], posts=0, closes=True, expect=["ACTION fix dialog mode=copy-only code=no-actions …"]),
    "send-outside": dict(cfg={"outside": True}, posts=0, closes=True, expect=["ACTION fix dialog mode=copy-only code=outside-sandbox …"]),
    "send-stale-tip": dict(posts=0, closes=True, expect=["ACTION fix refused reason=stale-tip tip=* now=*", "VDIALOG … mode=blocked …"]),
    "send-uncommitted": dict(cfg={"uncommitted": True}, expect=["ACTION fix begin … kind=uncommitted …",
                                                                  "ACTION fix dialog mode=send warn=-"]),
    "send-unpushed": dict(cfg={"unpushed": True}, expect=["ACTION fix begin … kind=unpushed …"]),
    "send-restart": dict(restart=True),
    "request-merge": dict(cfg={"verb": "merge-request"}, pr_flow=True,
                          expect=["ACTION merge-request begin … items=0 …", 'VDIALOG verb=merge-request mode=send title="マージを依頼する" …']),
}

SEND_OK_LINES = [
    "ACTION fix begin change=chg-test-0001 kind=branch items=2 chars={N} sha={S8} form=full",
    "ACTION fix viz server=ok port=*",
    "ACTION fix target session={SID} by=author status=idle take=yes",
    "ACTION fix dialog mode=send warn=-",
    'VDIALOG verb=fix mode=send title="AI エージェントに修正を指示する" fields=3 lines=0 warn=- bad=- chars={N} sha={S8} '
    'buttons=copy,cancel,primary labels="指示文をコピー|キャンセル|送信する" focus=cancel primary=on executing=false shown=true '
    'moved=false status="" frame=*x*',
    "ACTION fix confirm id={ID} attempt=1",
    "ACTION fix post try=1 status=200 fail=none state=sent ms=*",
    "ACTION fix result state=sent code=ok",
    "ACTION fix arrival state=arrived after=*s",
    "VSTATUS 指示が届いた（*:*）",
]

MERGE_OK_LINES = [
    "VFLOW local",
    "ACTION merge begin change=chg-test-0001 kind=branch",
    "ACTION merge check on-target ok branch=main",
    "ACTION merge check no-operation ok found=-",
    "ACTION merge check pinned ok target={T} tip={B}",
    "ACTION merge check ahead ok ahead=2 behind=0",
    "ACTION merge check worktree-clean ok worktree=yes entries=0",
    "ACTION merge check main-checkout ok staged=0 dirty=0 overlap=0",
    "ACTION merge check upstream skip reason=no-upstream",
    "ACTION merge check no-conflict ok tree=* conflicts=0",
    "ACTION merge dialog mode=run warn=held",
    'VDIALOG verb=merge mode=run title="マージする" fields=4 lines=1 warn=held bad=- chars=* sha=* '
    'buttons=copy,cancel,primary labels="コマンドをコピー|キャンセル|マージする" focus=cancel primary=on executing=false '
    'shown=true moved=false status="" frame=*x*',
    "ACTION merge confirm target={T} tip={B}",
    "ACTION merge recheck ok",
    'ACTION merge exec argv=["merge","--no-ff","-m","Merge branch \'feat/register-409\'","{B}"]',
    "ACTION merge exit status=0 timedOut=false ms=*",
    "ACTION merge state head=* mergeHead=no lock=no",
    "ACTION merge verify head=* p1={T} p2={B} tree=same ok",
    "ACTION merge done commit=*",
    "VSTATUS マージした（*:*、*）。プッシュはしていない",
]

MERGE = {
    "merge-ok": dict(expect=MERGE_OK_LINES, run=True, merged=True),
    "merge-open-worktree": dict(from_page=True, run=True, merged=True, expect=[
        "VMERGE page change=* main={M} button=\"マージする\" enabled=true",
        "ACTION merge begin change=* kind=branch",
        "ACTION merge where dir={M}",
        "ACTION merge check on-target ok branch=main",
        "ACTION merge check pinned ok target={T} tip={B}",
        "ACTION merge dialog mode=run warn=-",
        "ACTION merge exec …",
        "ACTION merge done commit=*"]),
    "merge-bare": dict(from_page=True, no_merge_calls=True, expect=[
        "VMERGE page change=* main=- button=\"メインのチェックアウトが見つからない。マージできない\" enabled=false"]),
    "merge-ok-dirty-elsewhere": dict(run=True, merged=True, expect=["ACTION merge check main-checkout ok staged=0 dirty=1 overlap=0", "ACTION merge done …"]),
    "merge-behind": dict(run=True, merged=True, expect=["ACTION merge check ahead ok ahead=2 behind=1",
                                                        "ACTION merge dialog mode=run warn=tree-differs,held", "ACTION merge verify … tree=same ok"]),
    "merge-dirty-worktree": dict(expect=["ACTION merge check worktree-clean fail worktree=yes entries=1",
                                         "ACTION merge check no-conflict skip reason=worktree-clean", "ACTION merge dialog mode=blocked …",
                                         'VDIALOG verb=merge mode=blocked title="マージできない" … buttons=copy,cancel … primary=none …'],
                                 no_merge_tree=True),
    "merge-dirty-overlap": dict(expect=["ACTION merge check main-checkout fail staged=0 dirty=1 overlap=1"]),
    "merge-staged": dict(expect=["ACTION merge check main-checkout fail staged=1 dirty=1 overlap=0"]),
    "merge-conflict": dict(expect=["ACTION merge check no-conflict fail tree=* conflicts=1", "ACTION merge dialog mode=blocked …"]),
    "merge-stale-upstream": dict(expect=["ACTION merge check upstream fail upstream=yes behind=1"]),
    "merge-stale-base": dict(expect=["ACTION merge check upstream fail upstream=no behind=1"]),
    "merge-wrong-branch": dict(expect=["ACTION merge check on-target fail branch=other", "ACTION merge check no-operation ok found=-",
                                       "ACTION merge check pinned ok target={T} tip={B}", "ACTION merge check ahead ok ahead=2 behind=0",
                                       "ACTION merge check worktree-clean ok worktree=yes entries=0",
                                       "ACTION merge check main-checkout ok staged=0 dirty=0 overlap=0",
                                       "ACTION merge check upstream skip reason=no-upstream",
                                       "ACTION merge check no-conflict skip reason=on-target", "ACTION merge dialog mode=blocked …"]),
    "merge-detached": dict(expect=["ACTION merge check on-target fail branch=detached", "ACTION merge check no-operation ok found=-",
                                   "ACTION merge check pinned skip reason=on-target", "ACTION merge check ahead skip reason=on-target",
                                   "ACTION merge check worktree-clean ok worktree=yes entries=0",
                                   "ACTION merge check main-checkout skip reason=on-target", "ACTION merge check upstream skip reason=on-target",
                                   "ACTION merge check no-conflict skip reason=on-target", "ACTION merge dialog mode=blocked …"]),
    "merge-in-progress": dict(expect=["ACTION merge check no-operation fail found=MERGE_HEAD"], keep_merge_head=True),
    "merge-lock": dict(expect=["ACTION merge check no-operation fail found=index.lock"]),
    "merge-moved-tip": dict(expect=["ACTION merge check pinned fail target=* tip=*", "ACTION merge check ahead skip reason=pinned",
                                    "ACTION merge check no-conflict skip reason=pinned"]),
    "merge-nothing": dict(expect=["ACTION merge check ahead fail ahead=0 behind=*"]),
    "merge-pr-flow": dict(expect=["VFLOW pull-request", "ACTION merge refused reason=pull-request-flow"], pr_flow=True),
    "merge-cancel": dict(keys=["esc"], expect=["ACTION merge dialog mode=run …", "ACTION merge cancel"]),
    "merge-copy": dict(keys=["left", "enter", "esc"], expect=["ACTION merge dialog mode=run …", "ACTION merge copy chars=96 sha=*",
                                                              "ACTION merge cancel"]),
    "merge-enter-default": dict(keys=["enter"], expect=["ACTION merge cancel"]),
    "merge-recheck": dict(pause="recheck", expect=["ACTION merge dialog mode=run …", "PAUSE recheck", "ACTION merge confirm …",
                                                   "ACTION merge recheck changed:pinned", "ACTION merge check pinned ok target={c4} tip={B}",
                                                   "ACTION merge check no-conflict skip reason=recheck",
                                                   'VDIALOG … mode=blocked … status="確認の後に状態が変わった。もう一度ボタンを押す" …']),
    "merge-hook-fail": dict(run=True, expect=["ACTION merge exec …", "ACTION merge exit status=* …", "ACTION merge failed code=git-failed",
                                              "VSTATUS マージできなかった: …"], unchanged_after=True),
    "merge-timeout": dict(run=True, timing={"mergeSlowSec": 1, "mergeSec": 3},
                          expect=["ACTION merge slow", "ACTION merge exit status=* timedOut=true …",
                                  "ACTION merge state head={T} mergeHead=no lock=no clean=differs", "ACTION merge failed code=left-partial",
                                  # 4.4's line for merge-broken (14.7's table words it as merge-failed; reported to the designer)
                                  "VSTATUS マージが途中で止まっている。メインのチェックアウトを確かめる: git merge が 3 秒で終わらなかったので止めた。マージの途中の内容がメインのチェックアウトに残っている（* 件）。手で確かめる"]),
    "merge-noactions": dict(args=["--no-actions"], expect=["ACTION merge dialog mode=disabled code=no-actions",
                                                          "VDIALOG … mode=disabled … buttons=copy,cancel … primary=none …"], no_merge_calls=True),
    "merge-outside": dict(cfg={"outside": True}, expect=["ACTION merge dialog mode=disabled code=outside-sandbox"]),
    # 05 11: a linked worktree given as M is not a main checkout (git dir != common dir): refused, nothing runs
    "merge-linked-worktree": dict(expect=["ACTION merge dialog mode=disabled code=outside-sandbox"], no_merge_calls=True),
    # 05 10.5 2 / C: another merge started in M after the dialog's checks is never undone
    # 05 10.5 C: a MERGE_HEAD this merge did not write is never undone. PAUSE exec stops right before git merge (after
    # the last look of 10.5 2); the script starts another merge there: (a) another branch x, (b) the same B, earlier
    "merge-foreign-other": dict(pause="exec", run=True, keep_merge_head=True, expect=[
        "ACTION merge confirm …", "ACTION merge recheck ok", "PAUSE exec", "ACTION merge exec …", "ACTION merge exit status=* …",
        "ACTION merge foreign mergeHead={X7}", "ACTION merge failed code=foreign-merge"]),
    "merge-foreign-same": dict(pause="exec", run=True, keep_merge_head=True, expect=[
        "ACTION merge confirm …", "ACTION merge recheck ok", "PAUSE exec", "ACTION merge exec …", "ACTION merge exit status=* …",
        "ACTION merge foreign mergeHead={B7}", "ACTION merge failed code=foreign-merge"]),
    "merge-foreign": dict(pause="foreign", keep_merge_head=True, expect=[
        "ACTION merge dialog mode=run …", "PAUSE foreign", "ACTION merge confirm …",
        "ACTION merge recheck changed:no-operation", "ACTION merge check no-operation fail found=MERGE_HEAD"]),
}


def pattern(p: str, vals: dict) -> re.Pattern:
    for k, v in vals.items():
        p = p.replace("{" + k + "}", v)
    out = ""
    for ch in p:
        out += {"*": r"\S*", "…": r".*"}.get(ch, re.escape(ch))
    return re.compile(out.replace(re.escape("{ID}"), "[0-9a-f-]{36}"))


def match_in_order(lines: list[str], expected: list[str], vals: dict) -> list[str]:
    missing, at = [], 0
    for e in expected:
        rx = pattern(e, vals)
        for i in range(at, len(lines)):
            if rx.fullmatch(lines[i]):
                at = i + 1
                break
        else:
            missing.append(e)
    return missing


def trace_calls(path: Path) -> list[list[str]]:
    out = []
    if not path.exists():
        return out
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        try:
            j = json.loads(line)
        except ValueError:
            continue
        if j.get("event") != "start" or "/" in str(j.get("sid", "")):
            continue
        argv = list(j.get("argv") or [])[1:]
        words = []
        i = 0
        while i < len(argv):
            if argv[i] == "-c":
                i += 2; continue
            if argv[i] == "--no-optional-locks":
                i += 1; continue
            words.append(argv[i]); i += 1
        out.append(words)
    return out


READS = {"rev-parse", "rev-list", "symbolic-ref", "for-each-ref", "merge-base", "cherry", "log", "status", "diff", "ls-files",
         "ls-tree", "cat-file", "grep"}


def trace_where(path: Path, names: tuple[str, ...]) -> list[tuple[str, str]]:
    """(git command, worktree) for each start event whose command is in names: the worktree from the def_repo event
    with the same sid (the start event carries no cwd; review tests N7). "" when git defined no repository."""
    starts, repos = [], {}
    if not path.exists():
        return []
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        try:
            j = json.loads(line)
        except ValueError:
            continue
        sid = str(j.get("sid", ""))
        if j.get("event") == "def_repo":
            repos[sid] = str(j.get("worktree", ""))
        elif j.get("event") == "start" and "/" not in sid:
            argv = list(j.get("argv") or [])[1:]
            words = [w for i, w in enumerate(argv) if not w.startswith("-") and not (i > 0 and argv[i - 1] == "-c")]
            if words and words[0] in names:
                starts.append((sid, words[0]))
    return [(cmd, repos.get(sid, "")) for sid, cmd in starts]


def traced(calls: list[list[str]]) -> bool:
    """05 14.1 (d): the trace is judged only when git was traced at all (a read among the calls). Without it every
    absence check would pass on nothing (review T10)."""
    return any(w and (w[0] in READS or w[0] == "worktree") for w in calls)


def bad_calls(calls: list[list[str]]) -> list[list[str]]:
    bad = []
    for w in calls:
        if not w:
            continue
        if w[0] in READS:
            continue
        if w[0] == "worktree" and len(w) > 1 and w[1] == "list":
            continue
        if w[0] == "merge-tree" and len(w) > 1 and w[1] == "--write-tree":
            continue
        if w[0] == "merge" and (w[1:] == ["--abort"] or (len(w) == 5 and w[1:3] == ["--no-ff", "-m"] and re.fullmatch(r"[0-9a-f]{40}", w[4]))):
            continue
        bad.append(w)
    return bad


def requests(c: Ctx) -> list[dict]:
    p = c.vizhome / "requests.jsonl"
    return [json.loads(x) for x in p.read_text(encoding="utf-8").splitlines() if x.strip()] if p.exists() else []


def posts(c: Ctx) -> list[dict]:
    return [r for r in requests(c) if r.get("method") == "POST" and r.get("path") == "/api/review/send"]


# --- running ---

def start_fake(c: Ctx, mode: str, snapshot: Path) -> subprocess.Popen | None:
    p = subprocess.Popen([sys.executable, str(FAKE), "--dir", str(c.dir), "--mode", mode, "--snapshot", str(snapshot),
                          "--transcripts", str(c.dir / "transcripts"), "--deliver-after", "0.5"],
                         stdout=subprocess.PIPE, env=base_env())
    with open(ROOT / "build" / "pids.txt", "a", encoding="utf-8") as f:
        f.write(f"{p.pid}\n")
    rd = Lines(p)
    deadline = time.time() + 10                      # 05 14.1 step 4
    while True:
        line = rd.next(deadline)
        if line is None or (line == "" and rd.eof):
            break
        m = re.fullmatch(r"FAKE port=(\d+)", line.strip())
        if m:
            c.port = int(m.group(1))
            return p
    stop(p)
    raise RuntimeError("the fake viz did not start")


def stop(p: subprocess.Popen | None) -> bool:
    if p is None or p.poll() is not None:
        return True
    p.send_signal(signal.SIGTERM)
    try:
        p.wait(5)
        return True
    except subprocess.TimeoutExpired:
        p.kill(); p.wait()
        return False


def run_app(c: Ctx, scenario: str, args: list[str], on_pause=None, extra_env: dict | None = None,
            log_suffix: str = "") -> tuple[list[str], bool]:
    env = {**base_env(), "TZ": "Asia/Tokyo", "JUI_VIZ_HOME": str(c.vizhome), "GIT_CONFIG_GLOBAL": str(c.dir / "gitconfig"),
           "GIT_CONFIG_SYSTEM": "/dev/null", "GIT_TRACE2_EVENT": str(c.dir / "trace.jsonl")}
    env.update(extra_env or {})
    argv = [str(APP), "--scenario", scenario, "--scenario-config", str(c.dir / "scenario.json"), "--state-dir", str(c.dir / "state"),
            "--transcripts-dir", str(c.dir / "transcripts"), "--verify-dir", str(c.dir / "verify"), "--results-dir",
            str(c.dir / "results"), "--project", PROJECT, *args, str(c.open)]
    # a second run in the same case writes its own files, so the leak scan (V4-6) sees both runs (review tests N5)
    out = open(c.dir / f"stdout{log_suffix}.txt", "w", encoding="utf-8")
    err = open(c.dir / f"stderr{log_suffix}.txt", "w", encoding="utf-8")
    p = subprocess.Popen(argv, env=env, stdout=subprocess.PIPE, stderr=err)
    with open(ROOT / "build" / "pids.txt", "a", encoding="utf-8") as f:
        f.write(f"{p.pid}\n")
    lines = []
    rd = Lines(p)
    deadline = time.time() + 120                     # 05 14.1 step 5: READY within 120 s
    try:
        while True:
            line = rd.next(deadline)
            if line is None:
                lines.append("DRIVER TIMEOUT: no READY within 120 s")
                break
            if line == "" and rd.eof:
                break
            lines.append(line); out.write(line + "\n"); out.flush()
            if line.startswith("PAUSE ") and on_pause:
                on_pause(line[6:])
                p.send_signal(signal.SIGUSR2)
            if line.startswith("STATE "):
                time.sleep(1); p.send_signal(signal.SIGUSR2)
            if line.startswith("READY"):
                break
        # review T13: a viewer stopped while its git merge runs leaves that git (its own process group, which this
        # driver did not create and never signals). Wait for the merge's exit line first; if it never comes, say so.
        def seen(prefix): return any(x.startswith(prefix) for x in lines)
        if seen("ACTION merge exec") and not seen("ACTION merge exit"):
            until = time.time() + 150
            while not seen("ACTION merge exit"):
                line = rd.next(until)
                if line is None or (line == "" and rd.eof):
                    lines.append("DRIVER: merge left running (no ACTION merge exit before the viewer had to stop)")
                    break
                lines.append(line); out.write(line + "\n"); out.flush()
        # after READY, what the viewer still prints goes to the file too (briefly, then once more after the stop)
        drain_until = time.time() + 0.5
        while True:
            line = rd.next(drain_until)
            if line is None or (line == "" and rd.eof):
                break
            out.write(line + "\n")
    finally:
        stopped = stop(p)
        end = time.time() + 2
        while True:
            line = rd.next(end)
            if line is None or (line == "" and rd.eof):
                break
            out.write(line + "\n")
        out.close(); err.close()
    return lines, stopped


def write_snapshot(c: Ctx, sessions: list[dict]) -> Path:
    for s in sessions:
        s.setdefault("cwd", str(c.repo))
    snap = c.dir / "snapshot.json"
    snap.write_text(json.dumps({"rev": 1, "slices": {"projects": [{"id": PROJECT, "name": "cv-actions/", "displayRoot": str(c.repo),
                                                                   "jsonui": True, "order": 0}],
                                                     "sessions": sessions, "agents": []}}, ensure_ascii=False), encoding="utf-8")
    return snap


def base_change(c: Ctx) -> dict:
    return {"key": KEY, "kind": "branch", "repoDir": str(c.repo), "repoLabel": "cv-actions", "branch": "feat/register-409",
            "tip": c.vals["shaB"], "target": "main", "base": "main", "baseSha": c.vals["T"], "mergeBase": c.vals["mb"],
            "worktree": str(c.wt), "authors": [{"sessionId": SID, "viaAgent": False}]}


def prepare(c: Ctx) -> None:
    shutil.rmtree(c.dir, ignore_errors=True)
    for d in ("vizhome", "transcripts", "state", "verify", "results"):
        (c.dir / d).mkdir(parents=True)
    make_repo(c)


def facts(c: Ctx) -> None:
    c.vals.update(shaB=c.tip("feat/register-409"), T=c.tip("main"),
                  mb=c.git("merge-base", "main", "feat/register-409"))


def run_send(name: str, spec: dict) -> dict:
    c = Ctx(name)
    prepare(c)
    cfg = spec.get("cfg", {})
    if spec.get("pr_flow"):
        c.git("commit", "-q", "--allow-empty", "-m", "Merge pull request #12 from example/feat-x")
    if cfg.get("branch") == "feat/it's":
        c.git("branch", "feat/it's", "feat/register-409")
    if cfg.get("uncommitted"):
        append(c.repo / "README.md", "local note")
    facts(c)
    change = base_change(c)
    items = ITEMS2 if "items" not in cfg else item_long(cfg["items"])
    if "anchor1" in cfg:
        items = [dict(items[0], anchor=cfg["anchor1"]), items[1]]
    if cfg.get("branch"):
        change["branch"] = cfg["branch"]
    if cfg.get("viaAgent"):
        change["authors"] = [{"sessionId": SID, "viaAgent": True}]
    if cfg.get("authors2"):
        change["authors"] = [{"sessionId": SID, "viaAgent": False}, {"sessionId": SID2, "viaAgent": False}]
    if cfg.get("uncommitted"):
        change.update(kind="uncommitted", branch="", tip="", worktree=str(c.repo))
    if cfg.get("unpushed"):
        change.update(kind="unpushed", branch="main", tip=c.vals["T"], base="origin/main", baseSha=c.vals["T"],
                      mergeBase=c.vals["T"], worktree=str(c.repo))
    verb = cfg.get("verb", "fix")
    keys = list(spec.get("keys", ["right", "enter"]))
    if spec.get("closes"):
        keys.append("esc")
    sandbox = str(c.dir) if not cfg.get("outside") else str(c.dir / "elsewhere")   # a folder without vizhome or the repo
    (c.dir / "elsewhere").mkdir(exist_ok=True)
    vsend = {"sandbox": sandbox, "verb": verb, "change": change,
             "counts": {"total": 5, "approved": 4 if verb == "merge-request" else 2, "held": 1},
             "items": [] if verb == "merge-request" else items, "keys": keys, "pick": cfg.get("pick", 0), **({"pickKeys": cfg["pickKeys"]} if "pickKeys" in cfg else {}), "repeat": cfg.get("repeat", 1),
             "timing": {"replyTimeoutSec": 2, "retryDelaySec": 0.2, "pollFastSec": 0.5,
                        "notArrivedSec": cfg.get("notArrivedSec", 4), "quietSec": 2, "giveUpSec": 20}}
    for k in ("keys2", "noGuardWait"):
        if k in cfg:
            vsend[k] = cfg[k]
    if spec.get("restart"):
        vsend["stopAfterResult"] = True
    (c.dir / "scenario.json").write_text(json.dumps({"project": PROJECT, "VSEND": vsend}, ensure_ascii=False), encoding="utf-8")
    if name == "send-stale-tip":
        commit_main(c, lambda d: append(d / "README.md", "later"), "later", cwd=c.wt)
    sessions = spec.get("sessions", [session()])
    snap = write_snapshot(c, [dict(s) for s in sessions])
    mode = spec.get("mode", "ok")
    if spec.get("restart"):
        mode = "no-arrive"
    if KEEP:   # 05 14.1 --keep: the repository, its per-case set-up and the config only; nothing is started
        return {"case": name, "ok": True, "missing": [], "posts": 0, "trace": []}
    fake = None
    if mode == "malformed":
        (c.vizhome / "server.json").write_text("{", encoding="utf-8")
    elif mode is not None:
        fake = start_fake(c, mode, snap)
    # the text the viewer must send
    tmpl = (FIX / ("merge-request.txt" if verb == "merge-request" else "fix-2.txt")).read_text(encoding="utf-8")
    text = fill(tmpl, c)
    vals = {"SID": SID, "SID2": SID2, "N": str(len(text)), "S8": hashlib.sha256(text.encode()).hexdigest()[:8]}
    try:
        lines, stopped = run_app(c, "VSEND", list(spec.get("args", [])))
        missing = []
        if spec.get("restart"):
            missing += match_in_order(lines, ["ACTION fix result state=sent code=ok", "VSTATUS 指示を送った（*:*）。届いたかを確かめている…"], vals)
            try:   # 05 14.6: after the first run, review.json holds the one action, sent (review T9)
                acts1 = json.loads((c.dir / "state" / "review.json").read_text(encoding="utf-8"))["projects"][PROJECT][KEY]["actions"]
            except (OSError, ValueError, KeyError):
                acts1 = None
            if not acts1 or len(acts1) != 1 or acts1[0].get("state") != "sent":
                missing.append(f"review.json after the first run: {acts1 and [a.get('state') for a in acts1]}")
            ids = [m.group(1) for line in lines for m in [re.search(r"ACTION fix confirm id=([0-9a-f-]{36})", line)] if m]
            if ids:
                rec = f'<channel source="plugin:jui-viz:jui-viz" sender="jui_viz_page">\nInstruction from the user, sent from CodeView\'s review screen by the user\'s action (id: {ids[0]}).\n\n{text}\n</channel>'
                tdir = c.dir / "transcripts" / transcript_dir_name(str(c.repo))
                tdir.mkdir(parents=True, exist_ok=True)
                append(tdir / f"{SID}.jsonl", json.dumps({"type": "user", "isMeta": True, "timestamp": "2026-01-15T00:00:00Z",
                                                          "origin": {"kind": "channel", "server": "plugin:jui-viz:jui-viz"},
                                                          "message": {"role": "user", "content": rec}}, ensure_ascii=False))
            stopped = stop(fake) and stopped            # 05 14.1 step 6: a fake that needed SIGKILL fails the case
            first_port = c.port
            vsend.pop("stopAfterResult", None); vsend["restartCheck"] = True
            (c.dir / "scenario.json").write_text(json.dumps({"project": PROJECT, "VSEND": vsend}, ensure_ascii=False), encoding="utf-8")
            fake = start_fake(c, "ok", snap)
            lines2, stopped2 = run_app(c, "VSEND", [], log_suffix="-2")
            missing += match_in_order(lines2, ["VSTATUS 指示が届いた（*:*）"], vals)
            stopped = stopped and stopped2
            lines += lines2
            c.port = first_port   # the one POST went to the first fake
        elif name == "send-ok" or "expect" not in spec:
            missing += match_in_order(lines, SEND_OK_LINES, vals)
        else:
            missing += match_in_order(lines, spec["expect"], vals)
        ps = posts(c)
        want = spec.get("posts", 1)
        problems = []
        if want is not None and len(ps) != want:
            problems.append(f"posts {len(ps)} != {want}")
        if "confirms" in spec:
            n = sum(1 for x in lines if re.match(r"ACTION fix confirm id=", x))
            if n != spec["confirms"]:
                problems.append(f"confirm lines {n} != {spec['confirms']}")
        if ps and want:
            body = json.loads(ps[0]["body"])
            sid = spec.get("body_sid", SID)
            # 05 14.6: {ID} is the id on the confirm line, and each POST of that confirmation carries it (review T8)
            confirm_ids = [m.group(1) for x in lines for m in [re.match(r"ACTION (?:fix|merge-request) confirm id=([0-9a-f-]{36})", x)] if m]
            post_ids = [json.loads(p["body"]).get("id") for p in ps]
            if not confirm_ids or post_ids[0] != confirm_ids[0]:
                problems.append(f"body id {post_ids[0]} is not the confirm line's {confirm_ids[:1]}")
            if spec.get("same_id") and any(i != confirm_ids[0] for i in post_ids if confirm_ids):
                problems.append("a retry carries another id than the confirm line's")
            try:   # the token is server.json's at the time of the POST (send-rotate changes it between the two)
                tok = json.loads((c.vizhome / "server.json").read_text(encoding="utf-8")).get("token", "")
            except (OSError, ValueError):
                tok = ""
            if name not in ("send-rotate", "send-restart") and tok and any(p.get("token") != tok for p in ps):
                problems.append("a POST's token is not server.json's")
            if body.get("sessionId") != sid or body.get("source") != "codeview-review" or set(body) != {"id", "sessionId", "text", "source"}:
                problems.append(f"body {sorted(body)} sid={body.get('sessionId')}")
            if ps[0].get("host") != f"127.0.0.1:{c.port}" or ps[0].get("origin") != f"http://127.0.0.1:{c.port}":
                problems.append("host / origin")
            if ps[0].get("contentType") != "application/json":
                problems.append("content type")
            sent = body.get("text", "")
            if name in ("send-ok", "request-merge", "send-ended", "send-candidate", "send-sub", "send-dup") and sent != text:
                problems.append("text differs from the fixture")
            if name == "send-long" and len(sent) > 20_000:
                problems.append(f"compact text is {len(sent)} characters (20,000)")
            if name == "send-long" and "- コード:" in sent:
                problems.append("compact text has code lines")
            if name == "send-unsafe" and (sent.count("（表示できない名前）") != 3 or "<" in sent or ">" in sent):
                problems.append(f"unsafe text: hidden={sent.count('（表示できない名前）')}")
            if name == "send-uncommitted":
                head = sent.split("\n\n")[1].split("\n")
                if len(head) != 4 or head[1:4] != ["- 未コミットの変更", f"- worktree: {c.repo}"] + [head[3]] or not head[3].startswith("- 判断:"):
                    problems.append(f"uncommitted lines {head}")
            if name == "send-unpushed":
                head = sent.split("\n\n")[1].split("\n")
                if head[1] != "- ブランチ: main（上流にまだ push していないコミット）" or head[3] != f"- 上流: origin/main（分かれた所 {c.vals['T'][:12]}）":
                    problems.append(f"unpushed lines {head}")
            if spec.get("same_id") and len({json.loads(p["body"])["id"] for p in ps}) != 1:
                problems.append("the two posts carry different ids")
            if name == "send-again" and len({json.loads(p["body"])["id"] for p in ps}) != 2:
                problems.append("the two sends carry the same id")
            if name == "send-again" and [json.loads(p["body"])["id"] for p in ps] != confirm_ids[:2]:
                problems.append("each send's id is not its own confirm line's")
            if name == "send-rotate" and [p.get("token", "")[-1:] for p in ps] != ["A", "B"]:
                problems.append("tokens")
        tfile = c.dir / "transcripts" / transcript_dir_name(str(c.repo)) / f"{spec.get('body_sid', SID)}.jsonl"
        if spec.get("one_record") and (not tfile.exists() or len(tfile.read_text().splitlines()) != 1):
            problems.append("transcript lines != 1")
        if spec.get("records") and (not tfile.exists() or len(tfile.read_text().splitlines()) != spec["records"]):
            problems.append(f"transcript lines != {spec['records']}")
        if spec.get("restart"):
            doc = json.loads((c.dir / "state" / "review.json").read_text(encoding="utf-8"))
            acts = doc["projects"][PROJECT][KEY]["actions"]
            if len(acts) != 1 or acts[0]["state"] != "arrived":
                problems.append(f"review.json actions {[a['state'] for a in acts]}")
        calls = trace_calls(c.dir / "trace.jsonl")
        if not traced(calls):
            problems.append("no trace (trace.jsonl has no git read)")
        bad = bad_calls(calls)
        if any(w and w[0] in ("merge", "merge-tree") for w in calls):
            problems.append("a send case ran merge")
        # every request besides the counted POSTs is GET /api/snapshot (review tests N4)
        other = [f"{r.get('method')} {r.get('path')}" for r in requests(c)
                 if not (r.get("method") == "POST" and r.get("path") == "/api/review/send")
                 and not (r.get("method") == "GET" and r.get("path") == "/api/snapshot")]
        if other:
            problems.append(f"unexpected requests {other[:3]}")
        if name == "send-noactions" and any(not (r.get("method") == "GET" and r.get("path") == "/api/snapshot") for r in requests(c)):
            problems.append("--no-actions sent something other than GET /api/snapshot")
        if name == "send-ok":   # 09 V4-13: the action is kept in review.json
            try:
                acts = json.loads((c.dir / "state" / "review.json").read_text(encoding="utf-8"))["projects"][PROJECT][KEY]["actions"]
            except (OSError, ValueError, KeyError):
                acts = []
            if len(acts) != 1 or acts[0].get("state") not in ("sent", "arrived") or acts[0].get("verb") != "fix":
                problems.append(f"review.json actions {[(a.get('verb'), a.get('state')) for a in acts]}")
        if not stop(fake):
            problems.append("the fake viz did not stop within 5 s")
        if any(x.startswith("DRIVER TIMEOUT") for x in lines):
            problems.append("no READY within 120 s")
        fake = None
        ok = not missing and not problems and not bad and stopped
        return {"case": name, "ok": ok, "missing": missing + problems, "posts": len(ps), "trace": bad}
    finally:
        stop(fake)


def run_merge(name: str, spec: dict) -> dict:
    c = Ctx(name)
    prepare(c)
    cfg = spec.get("cfg", {})
    other = c.dir / "other-clone"
    if name == "merge-ok-dirty-elsewhere":
        append(c.repo / "README.md", "local note")
    if name == "merge-dirty-worktree":
        append(c.wt / "web" / "src" / "RegisterViewModel.ts", "// wip")
    if name == "merge-dirty-overlap":
        append(c.repo / "web" / "src" / "RegisterViewModel.ts", "// local")
    if name == "merge-staged":
        append(c.repo / "README.md", "staged note"); c.git("add", "README.md")
    if name == "merge-conflict":
        commit_main(c, lambda d: shutil.copyfile(FIX / "repo" / "c4-conflict" / "web" / "src" / "RegisterViewModel.ts",
                                                 d / "web" / "src" / "RegisterViewModel.ts"), "c4")
    if name == "merge-behind":
        commit_main(c, readme_line3("fixture (main)"), "c4")
    if name in ("merge-stale-upstream", "merge-stale-base"):
        c.git("clone", "-q", "--bare", str(c.repo), str(c.dir / "origin.git"), cwd=c.dir)
        c.git("remote", "add", "origin", str(c.dir / "origin.git"))
        c.git("clone", "-q", str(c.dir / "origin.git"), str(other), cwd=c.dir)
        commit_main(c, lambda d: append(d / "README.md", "upstream"), "upstream", cwd=other)
        c.git("push", "-q", "origin", "main", cwd=other)
        c.git("fetch", "-q", "origin")
        if name == "merge-stale-upstream":
            c.git("branch", "-q", "--set-upstream-to=origin/main", "main")
    if name == "merge-wrong-branch":
        c.git("checkout", "-q", "-b", "other")
    if name == "merge-detached":
        c.git("checkout", "-q", "--detach")
    if name == "merge-in-progress":
        c.git("branch", "x", "main")
        c.git("worktree", "add", "-q", "../xwt", "x")
        commit_main(c, readme_line3("fixture (x)"), "x", cwd=c.dir / "xwt")
        commit_main(c, readme_line3("fixture (main)"), "c4")
        c.git("merge", "x", check=False)
    if name == "merge-lock":
        (c.repo / ".git" / "index.lock").write_text("", encoding="utf-8")
    if name == "merge-nothing":
        c.git("merge", "-q", "--no-ff", "-m", "done", "feat/register-409")
    if name == "merge-hook-fail":
        h = c.repo / ".git" / "hooks" / "pre-merge-commit"; h.write_text("#!/bin/sh\nexit 1\n"); h.chmod(0o755)
    if name == "merge-timeout":
        # the hook writes its own pid, then becomes the sleep (05 14.2): the check looks at that pid only
        h = c.repo / ".git" / "hooks" / "pre-merge-commit"
        h.write_text('#!/bin/sh\necho $$ > "$(git rev-parse --git-dir)/jui-hook.pid"; exec sleep 301\n'); h.chmod(0o755)
    if spec.get("pr_flow"):
        c.git("commit", "-q", "--allow-empty", "-m", "Merge pull request #12 from example/feat-x")
    if name == "merge-open-worktree":
        c.open = c.wt                    # O = wt (on feat/register-409); M = repo (on main)
    if name == "merge-bare":
        # a bare repository with one worktree: there is no main checkout M (05 1.1)
        c.git("clone", "-q", "--bare", str(c.repo), str(c.dir / "bare.git"), cwd=c.dir)
        c.git("worktree", "add", "-q", str(c.dir / "bwt"), "feat/register-409", cwd=c.dir / "bare.git")
        # without M there is no T to list against (04 4.3): the base comes from origin/HEAD
        c.git("config", "remote.origin.fetch", "+refs/heads/*:refs/remotes/origin/*", cwd=c.dir / "bare.git")
        c.git("fetch", "-q", "origin", cwd=c.dir / "bare.git")
        c.git("remote", "set-head", "origin", "main", cwd=c.dir / "bare.git")
        c.open = c.dir / "bwt"
    facts(c)
    if name == "merge-wrong-branch":
        c.vals["T"] = c.tip("other")
    change = base_change(c)
    if name == "merge-stale-base":
        change["base"] = "origin/main"; change["baseSha"] = c.tip("origin/main")
    if name == "merge-linked-worktree":
        change["repoDir"] = str(c.wt)
    if name in ("merge-foreign", "merge-foreign-other"):
        c.git("branch", "x", "main")
        c.git("worktree", "add", "-q", "../xwt", "x")
        commit_main(c, readme_line3("fixture (x)"), "x", cwd=c.dir / "xwt")
        c.vals["X"] = c.tip("x")
    # 05 14.3 / 14.6: right + enter on every dialog, esc after it when it cannot run, so a blocked dialog is shown to
    # keep its primary off under the key that would press it (review T4)
    keys = spec.get("keys", ["right", "enter"] if spec.get("run") or name in ("merge-ok", "merge-recheck", "merge-foreign")
                    else ["right", "enter", "esc"])
    sandbox = str(c.dir) if not cfg.get("outside") else str(c.dir / "elsewhere")
    (c.dir / "elsewhere").mkdir(exist_ok=True)
    vmerge = {"sandbox": sandbox, "change": change, "counts": {"total": 5, "approved": 4, "held": 1}, "keys": keys,
              "pause": spec.get("pause", ""), "timing": {"mergeSec": 120, **spec.get("timing", {})}}
    if spec.get("from_page"):   # 05 14.7: the merge starts from the opened review page, not from the config's change
        del vmerge["change"]
        vmerge["fromPage"] = "feat/register-409"
        vmerge["approveAll"] = True   # every item approved on the page, as a person would before merging
    wt_head = c.git("rev-parse", "HEAD", cwd=c.wt)
    bare_wt_head = c.git("rev-parse", "HEAD", cwd=c.dir / "bwt") if name == "merge-bare" else ""
    bare_main = c.git("rev-parse", "refs/heads/main", cwd=c.dir / "bare.git") if name == "merge-bare" else ""
    (c.dir / "scenario.json").write_text(json.dumps({"project": PROJECT, "VMERGE": vmerge}, ensure_ascii=False), encoding="utf-8")
    if name == "merge-moved-tip":
        commit_main(c, lambda d: append(d / "README.md", "later"), "later", cwd=c.wt)
    before_head, before_status = c.tip("HEAD") if name != "merge-detached" else c.git("rev-parse", "HEAD"), c.git("status", "--porcelain")
    before_main = c.git("rev-parse", "--verify", "-q", "refs/heads/main", check=False)
    before_remotes = c.git("for-each-ref", "refs/remotes", check=False)
    home = os.path.realpath(os.path.expanduser("~"))
    m_real = os.path.realpath(c.repo)
    vals = {"T": c.vals["T"], "B": c.vals["shaB"],
            "M": "~" + m_real[len(home):] if m_real.startswith(home + "/") else m_real}

    def on_pause(what: str):
        if what == "recheck":
            commit_main(c, lambda d: append(d / "README.md", "recheck"), "recheck")
            c.vals["c4"] = c.tip("main")
        if what == "foreign":   # someone else's merge in M, stopped before its commit (MERGE_HEAD, main unmoved)
            c.git("merge", "-q", "--no-ff", "--no-commit", "x")
        if what == "exec" and name == "merge-foreign-other":
            c.git("merge", "-q", "--no-ff", "--no-commit", "x")
        if what == "exec" and name == "merge-foreign-same":   # the same B, written before tExec
            c.git("merge", "-q", "--no-ff", "--no-commit", c.vals["shaB"])
    if KEEP:   # 05 14.1 --keep (15.2 uses it for the hook cases): set up, start nothing
        return {"case": name, "ok": True, "missing": [], "posts": 0, "trace": []}
    lines, stopped = run_app(c, "VMERGE", list(spec.get("args", [])), on_pause=on_pause,
                             extra_env={"SHOT_PROTOCOL": "1"} if spec.get("pause") else None)
    if "c4" in c.vals:
        vals["c4"] = c.vals["c4"]          # merge-recheck: main after the PAUSE commit (14.7)
    if "X" in c.vals:
        vals["X7"] = c.vals["X"][:7]
    vals["B7"] = c.vals["shaB"][:7]
    missing = match_in_order(lines, spec["expect"], vals)
    problems = []
    calls = trace_calls(c.dir / "trace.jsonl")
    if not traced(calls):
        problems.append("no trace (trace.jsonl has no git read)")
    bad = bad_calls(calls)
    merges = [w for w in calls if w and w[0] == "merge"]
    trees = [w for w in calls if w and w[0] == "merge-tree"]
    executed = any(x.startswith("ACTION merge exec") for x in lines)
    if spec.get("merged"):
        parents = c.git("rev-list", "--parents", "-n", "1", "main").split()
        if len(parents) != 3 or parents[1:] != [c.vals["T"], c.vals["shaB"]]:
            problems.append(f"parents {parents}")
        if c.git("log", "-1", "--format=%s", "main") != "Merge branch 'feat/register-409'":
            problems.append("subject")
        if name == "merge-ok" and (c.git("status", "--porcelain") or len(trees) != 1 or len(merges) != 1):
            problems.append(f"status / calls merge-tree={len(trees)} merge={len(merges)}")
        if name == "merge-ok":   # 05 14.7: the printed values are the merge commit and its tree (review T8)
            new, tree = c.tip("main"), c.git("rev-parse", "main^{tree}")
            try:   # 09 V4-13: the merge is kept in review.json with its commit (under whichever project id holds the change)
                projs = json.loads((c.dir / "state" / "review.json").read_text(encoding="utf-8"))["projects"]
                acts = [a for pr in projs.values() for a in (pr.get(KEY) or {}).get("actions", [])]
            except (OSError, ValueError, KeyError):
                acts = []
            if [(a.get("verb"), a.get("state"), a.get("commit")) for a in acts] != [("merge", "merged", new)]:
                problems.append(f"review.json actions {[(a.get('verb'), a.get('state')) for a in acts]}")
            for want in (f"ACTION merge state head={new} ", f"ACTION merge verify head={new} ", f"ACTION merge done commit={new}",
                         f"ACTION merge check no-conflict ok tree={tree} "):
                if not any((x + " ").startswith(want) for x in lines):
                    problems.append(f"no line starting {want.strip()!r}")
        if not (c.wt / ".git").exists() or not c.git("branch", "--list", "feat/register-409"):
            problems.append("the branch or the worktree was removed")
        if name == "merge-open-worktree" and c.git("rev-parse", "HEAD", cwd=c.wt) != wt_head:
            problems.append("the open worktree's HEAD moved (the merge ran in O, not in M)")
        if name == "merge-open-worktree":   # approveAll decided every item on the page, and review.json keeps them
            try:
                projs = json.loads((c.dir / "state" / "review.json").read_text(encoding="utf-8"))["projects"]
                decs = [d for pr in projs.values() for ch in pr.values() for d in (ch.get("decisions") or {}).values()]
            except (OSError, ValueError, KeyError, AttributeError):
                decs = []
            if not decs or any(d.get("d") != "approve" for d in decs):
                problems.append(f"review.json decisions {[d.get('d') for d in decs]}")
        if name == "merge-open-worktree":   # 05 14.7: merge-tree and merge ran in M (def_repo's worktree)
            where = trace_where(c.dir / "trace.jsonl", ("merge", "merge-tree"))
            m_real = os.path.realpath(c.repo)
            if not where or any(os.path.realpath(w) != m_real for _, w in where):
                problems.append(f"merge / merge-tree not in M: {where}")
        if c.git("for-each-ref", "refs/remotes", check=False) != before_remotes:
            problems.append("refs/remotes changed (the viewer never fetches or pushes)")
        if name == "merge-ok-dirty-elsewhere" and "local note" not in (c.repo / "README.md").read_text(encoding="utf-8"):
            problems.append("the README edit in M is gone")
    elif not spec.get("run"):
        # 05 14.7 "実行しない場合の確かめ": no exec line, no merge in the trace, and the repository as it was
        if executed:
            problems.append("a case that must not merge printed ACTION merge exec")
        if merges:
            problems.append("a case that must not merge ran git merge")
    if not spec.get("merged") and name == "merge-recheck" and c.tip("main") != c.vals.get("c4", c.tip("main")):
        problems.append("main moved after the recheck")
    if not spec.get("merged") and not spec.get("run") and name not in ("merge-recheck", "merge-foreign"):
        now_head = c.git("rev-parse", "HEAD")
        if now_head != before_head or c.git("status", "--porcelain") != before_status:
            problems.append("the repository changed without a merge")
        if c.git("rev-parse", "--verify", "-q", "refs/heads/main", check=False) != before_main:
            problems.append("main moved without a merge")   # 05 14.7: the target's tip is still {T}
    if name == "merge-bare":   # the page's own repository (the bare one and its worktree) is as it was
        if c.git("rev-parse", "HEAD", cwd=c.dir / "bwt") != bare_wt_head or \
                c.git("rev-parse", "refs/heads/main", cwd=c.dir / "bare.git") != bare_main:
            problems.append("the bare repository or its worktree changed")
    if spec.get("no_merge_tree") and trees:
        problems.append("merge-tree ran")
    if spec.get("no_merge_calls") and (trees or merges):
        problems.append("merge or merge-tree ran")
    if spec.get("keep_merge_head") and not (c.repo / ".git" / "MERGE_HEAD").exists():
        problems.append("MERGE_HEAD is gone")
    if name in ("merge-foreign-other", "merge-foreign-same"):
        mh = c.repo / ".git" / "MERGE_HEAD"
        first = mh.read_text().split("\n")[0] if mh.exists() else ""
        want_first = c.vals["X"] if name == "merge-foreign-other" else c.vals["shaB"]
        if first != want_first or c.tip("main") != c.vals["T"]:
            problems.append(f"the other merge was touched: MERGE_HEAD={first[:7]} main={c.tip('main')[:7]}")
        if any(x.startswith("ACTION merge abort") for x in lines):
            problems.append("merge --abort ran on another merge")
    if name == "merge-foreign":
        mh = c.repo / ".git" / "MERGE_HEAD"
        if not mh.exists() or mh.read_text().split("\n")[0] != c.vals["X"] or c.tip("main") != c.vals["T"] or executed:
            problems.append("the other merge was touched, or a merge ran")
    if name == "merge-lock" and not (c.repo / ".git" / "index.lock").exists():
        problems.append("index.lock is gone")
    # absence and count checks of 14.7 (review T9)
    if name == "merge-pr-flow" and any(x.startswith("VDIALOG") or x.startswith("ACTION merge dialog") for x in lines):
        problems.append("a pull-request flow showed a dialog")
    if name == "merge-noactions" and any(x.startswith("ACTION merge check") for x in lines):
        problems.append("--no-actions ran the merge checks")
    if name == "merge-conflict":
        early = [x for x in lines if re.match(r"ACTION merge check (on-target|no-operation|pinned|ahead|worktree-clean|main-checkout|upstream) ", x)]
        if len(early) != 7 or any(" fail " in x or " cannot " in x for x in early):
            problems.append(f"checks 1-7 are not all ok or skip: {early}")
    if name == "merge-hook-fail" and not any(x == "ACTION merge abort status=0" or x == "ACTION merge unchanged" for x in lines):
        problems.append("neither 'abort status=0' nor 'unchanged'")
    if name == "merge-timeout" and c.git("status", "--porcelain") == before_status:
        problems.append("status --porcelain is as before (the stopped merge leaves its contents, 15.2)")
    if name == "merge-hook-fail":
        if c.tip("main") != c.vals["T"] or (c.repo / ".git" / "MERGE_HEAD").exists() or c.git("status", "--porcelain") != before_status:
            problems.append("the repository was not restored")
    if name == "merge-timeout":
        if any(x.startswith("ACTION merge abort") for x in lines):
            problems.append("a time-out without MERGE_HEAD ran merge --abort")
        if sum(1 for x in lines if x.startswith("ACTION merge slow")) != 1:
            problems.append("ACTION merge slow is not printed exactly once")
        if c.tip("main") != c.vals["T"] or (c.repo / ".git" / "MERGE_HEAD").exists() or (c.repo / ".git" / "index.lock").exists():
            problems.append("state after the time-out")
        # the hook's own pid (written by the hook): it must be gone — runProc stops its process group. Nothing is
        # stopped here at all: a pid left alive only fails the case (the sleep ends by itself after 301 s, and a
        # recorded pid may meanwhile belong to another process)
        pid_file = c.repo / ".git" / "jui-hook.pid"
        try:
            pid = int(pid_file.read_text().strip())
        except (OSError, ValueError):
            pid = 0
            problems.append("the hook did not write its pid")
        if pid > 0:
            try:
                os.kill(pid, 0)
                problems.append(f"the hook's sleep (pid {pid}) is left")
            except ProcessLookupError:
                pass
    if any(x.startswith("DRIVER: merge left running") for x in lines):
        problems.append("merge left running")
    if any(x.startswith("DRIVER TIMEOUT") for x in lines):
        problems.append("no READY within 120 s")
    ok = not missing and not problems and not bad and stopped
    return {"case": name, "ok": ok, "missing": missing + problems, "posts": 0, "trace": bad}


# 05 14.3's VPRIMARY table, kept apart from the app (review tests N6): case -> (got, label, verb)
VPRIMARY_TABLE = {
    "1": ("merged", "マージ済み abc1234", "-"),
    "2": ("blocked", "進めない（変更が見つからない）", "-"),
    "3": ("pending", "残り 2 件が未判断", "-"),
    "4": ("fix", "AI エージェントに修正を指示する（3 件）", "fix"),
    "5": ("noMerge", "マージできない（未コミットの変更）", "-"),
    "6": ("reviewOnly", "マージのボタンは無い（未プッシュのコミット）", "-"),
    "7": ("fix", "AI エージェントに修正を指示する（1 件）", "fix"),
    "8": ("checking", "確かめている…", "-"),
    "9": ("mergeRequest", "マージを依頼する", "merge-request"),
    "10": ("merge", "マージする", "merge"),
    "11": ("noMainCheckout", "メインのチェックアウトが見つからない。マージできない", "-"),
    "records": ("merged", "マージ済み aaaaaaa", "-"),
}


def run_vprimary() -> dict:
    """09 V4-1: the scenario VPRIMARY, started like the other cases (--no-viz, the case's state and vizhome, no
    inherited git variables), each line compared with the table above."""
    c = Ctx("vprimary")
    prepare(c)
    (c.dir / "scenario.json").write_text(json.dumps({"project": PROJECT}), encoding="utf-8")
    if KEEP:
        return {"case": "vprimary", "ok": True, "missing": [], "posts": 0, "trace": []}
    lines, stopped = run_app(c, "VPRIMARY", ["--no-viz"])
    problems = []
    got = {}
    for x in lines:
        m = re.fullmatch(r'VPRIMARY case=(\S+) got=(\S+) label="(.*)" verb=(\S+) ok=(true|false)', x)
        if m:
            got[m.group(1)] = (m.group(2), m.group(3), m.group(4))
    for k, want in VPRIMARY_TABLE.items():
        if got.get(k) != want:
            problems.append(f"VPRIMARY case={k}: got {got.get(k)} want {want}")
    if set(got) - set(VPRIMARY_TABLE):
        problems.append(f"VPRIMARY extra cases {sorted(set(got) - set(VPRIMARY_TABLE))}")
    if requests(c):
        problems.append("VPRIMARY talked to a viz")
    if any(x.startswith("DRIVER TIMEOUT") for x in lines):
        problems.append("no READY within 120 s")
    return {"case": "vprimary", "ok": not problems and stopped, "missing": problems, "posts": 0, "trace": []}


def stills(light: bool) -> int:
    results = 0
    for kind, name in (("send", "send-queued"), ("merge", "merge-behind")):
        c = Ctx(name)
        prepare(c)
        if kind == "merge":
            commit_main(c, readme_line3("fixture (main)"), "c4")
        facts(c)
        change = base_change(c)
        if kind == "send":
            body = {"VSEND": {"sandbox": str(c.dir), "verb": "fix", "change": change, "counts": {"total": 5, "approved": 2, "held": 1},
                              "items": ITEMS2, "keys": []}}
            snap = write_snapshot(c, [session(status="busy")])
            fake = start_fake(c, "ok-queued", snap)
        else:
            body = {"VMERGE": {"sandbox": str(c.dir), "change": change, "counts": {"total": 5, "approved": 4, "held": 1}, "keys": []}}
            fake = None
        (c.dir / "scenario.json").write_text(json.dumps({"project": PROJECT, **body}, ensure_ascii=False), encoding="utf-8")
        env = {"SHOT_PROTOCOL": "1", ("VSEND_STILL" if kind == "send" else "VMERGE_STILL"): "1"}
        (ROOT / "build" / "shots").mkdir(parents=True, exist_ok=True)
        args = ["--shots", str(ROOT / "build" / "shots")]
        if light:
            env["SHOT_SUFFIX"] = "-light"; args += ["--appearance", "light"]
        try:
            lines, _ = run_app(c, "VSEND" if kind == "send" else "VMERGE", args, extra_env=env)
            print("\n".join(x for x in lines if x.startswith(("STATE", "VDIALOG"))))
        finally:
            stop(fake)
        results += 1
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("cases", nargs="*")
    ap.add_argument("--keep", action="store_true")
    ap.add_argument("--stills", action="store_true")
    ap.add_argument("--appearance")
    ap.add_argument("--repo")
    ap.add_argument("--verify-dir")
    a = ap.parse_args()
    if a.repo or a.verify_dir or any(x.startswith("e2e-") for x in a.cases):
        print("CANNOT ATTEMPT: e2e-send and e2e-merge come with the end-to-end check (09 E-10)", flush=True)
        return 2
    BUILD.mkdir(parents=True, exist_ok=True)
    if not SAFE_ABS.fullmatch(str(BUILD.resolve())):
        print("CANNOT ATTEMPT: build/actions path has characters the instruction text cannot show", flush=True)
        return 2

    if not a.keep:   # --keep starts nothing (14.1); the self-test starts a fake (review tests N3)
        try:
            st = subprocess.run([sys.executable, str(FAKE), "--self-test", str(FIX / "review_send_cases.json")],
                                capture_output=True, text=True, timeout=120, env=base_env())
        except subprocess.TimeoutExpired:
            print("CANNOT ATTEMPT: the fake viz self-test did not end within 120 s", flush=True)
            return 2
        if st.returncode != 0:
            print(st.stdout[-2000:], flush=True)
            return st.returncode
    if a.stills:
        if a.cases:
            print("--stills takes no case names", flush=True)
            return 2
        if not APP.exists():
            print("CANNOT ATTEMPT: build/CodeView.app is not built (./build.sh)", flush=True)
            return 2
        return stills(a.appearance == "light")
    if not APP.exists() and not a.keep:
        print("CANNOT ATTEMPT: build/CodeView.app is not built (./build.sh)", flush=True)
        return 2
    names = a.cases or [*SEND, *MERGE, "vprimary"]
    unknown = [n for n in names if n not in SEND and n not in MERGE and n != "vprimary"]
    if unknown:
        print(f"unknown case: {', '.join(unknown)}", flush=True)
        return 2
    if a.keep:
        global KEEP
        KEEP = True
        for n in names:
            run_send(n, SEND[n]) if n in SEND else (run_vprimary() if n == "vprimary" else run_merge(n, MERGE[n]))
            print(f"KEPT {n}: {BUILD / n}", flush=True)
        return 0
    out = BUILD / "results.jsonl"
    out.write_text("", encoding="utf-8")
    passed = failed = 0
    for n in names:
        try:
            r = run_send(n, SEND[n]) if n in SEND else (run_vprimary() if n == "vprimary" else run_merge(n, MERGE[n]))
        except Exception as e:   # a case that cannot run fails, the others go on
            r = {"case": n, "ok": False, "missing": [f"error: {e}"], "posts": 0, "trace": []}
        append(out, json.dumps(r, ensure_ascii=False))
        print(f"{'PASS' if r['ok'] else 'FAIL'} {n}" + ("" if r["ok"] else f"  {r['missing'][:3]} {r['trace'][:2]}"), flush=True)
        passed += r["ok"]; failed += not r["ok"]
    # 09 V4-6: neither the token nor the instruction text reaches the viewer's own output
    leaks = [str(f.relative_to(BUILD)) for n in names for f in sorted((BUILD / n).glob("std*.txt"))
             if f.exists() and any(w in f.read_text(encoding="utf-8", errors="replace") for w in ("fake-token-", "修正してほしい"))]
    if leaks:
        print(f"FAIL leak: {', '.join(leaks)}", flush=True)
        failed += 1
    print(f"PASS {passed} / FAIL {failed}", flush=True)
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
