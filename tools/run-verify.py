#!/usr/bin/env python3
"""Runs the viewer's verification tests and compares their output with the expected files.

    python3 tools/run-verify.py model [V1-1 V1-3 …]
    python3 tools/run-verify.py ui [T1 T6 …]

For each test: builds the shared fixture with tools/verify-fixture.py under build/fixtures/verify, applies the
test's edits, starts the built viewer straight (no window, SHOT_PROTOCOL=1), answers each "STATE <name>" line with
that test's edit for the name and SIGUSR2, stops the viewer with SIGTERM one second after "READY", and checks that
the lines of tools/fixtures/verify-app-expected/<test>.txt appear in order (VTIME lines are dropped first).
Each test's whole output is kept in build/verify-out/<test>.txt. It also checks that the viewer wrote nothing: the fixture repository's git status lists only the files the test
edited, and every file under the record and result folders keeps its time stamp unless the test edited it.

In an expected line, "…" matches any text and <ms> / <n> a number; <key>, <app>, <specs>, <hash7.*> and <L1> / <L2>
(the lines of the two marks in web/src/helpers/EmailNormalizer.ts) are replaced first.

Output: "VERIFY TEST <id> OK" or "VERIFY TEST <id> FAIL: <the first expected line not found>", then
"VERIFY MODEL OK <n>" (exit 0) or "VERIFY MODEL FAIL <k>/<n>" (exit 1); ui ends with "VERIFY UI OK <n>" or
"VERIFY UI FAIL <k>/<n>". The ui tests run each scenario once (03 11.2) and compare its output with
tools/fixtures/verify-app-expected/V2-<test>.txt (see ui_compare for the "@block" / "@count" lines). "VERIFY CANNOT ATTEMPT: <why>" exits 2.
Standard library only.
"""
import hashlib
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unicodedata
from collections import Counter

HERE = os.path.dirname(os.path.abspath(__file__))
TOP = os.path.dirname(HERE)
BUILD = os.path.join(TOP, "build")
VIEWER = os.path.join(BUILD, "CodeView.app", "Contents", "MacOS", "CodeView")
OUT = os.path.join(BUILD, "fixtures", "verify")
EXPECTED = os.path.join(HERE, "fixtures", "verify-app-expected")
GIT_ENV = {"GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_SYSTEM": "/dev/null",
           "GIT_AUTHOR_DATE": "2026-12-02T00:00:00+0000", "GIT_COMMITTER_DATE": "2026-12-02T00:00:00+0000"}
GIT_OPTS = ["-c", "user.name=fixture", "-c", "user.email=fixture@example.invalid",
            "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null"]
WEB_GEN = "web/tests/unit/generated/register.branches.test.ts"


# --- edits (each returns the repo-relative or absolute paths it touched) -------------------------------------

def append_line(rel, text):
    def go(f):
        with open(os.path.join(f["repo"], rel), "a", encoding="utf-8") as h:
            h.write(text)
        return [("repo", rel)]
    return go


class EditFailed(Exception):
    pass


def drop_tail(rel, text):
    """The reverse of append_line: takes `text` off the end of the file (one truncate; the file is never empty in
    between). Uses no git."""
    def go(f):
        root = os.path.realpath(f["repo"])
        p = os.path.realpath(os.path.join(root, rel))
        if not p.startswith(root + os.sep):
            raise EditFailed("drop_tail: outside the fixture repository: " + rel)
        tail = text.encode("utf-8")
        with open(p, "rb") as h:
            data = h.read()
        if not tail or not data.endswith(tail):
            raise EditFailed(f"drop_tail: {rel} does not end with {text!r}")
        os.truncate(p, len(data) - len(tail))
        return [("repo", rel)]
    return go


def drop_web_it(method, branch):
    """Removes one `it` block of the web generated test: from its `it(` line to the first later line that starts
    with "  }" (the generator closes an it with "  }, ROW_TIMEOUT_MS);"). Removing nothing fails the test."""
    def go(f):
        p = os.path.join(f["repo"], WEB_GEN)
        lines = open(p, encoding="utf-8").read().split("\n")
        out, current, i, removed = [], None, 0, 0
        while i < len(lines):
            l = lines[i]
            m = re.fullmatch(r'describe\("register\.([^"]+)", \(\) => \{', l)
            if m:
                current = m.group(1)
            if current == method and l.startswith(f'  it("branch {branch}: ') and removed == 0:
                j = i + 1
                while j < len(lines) and not lines[j].startswith("  }"):
                    j += 1
                if j == len(lines):
                    raise EditFailed(f"no line closing the it of {method} branch {branch}")
                removed = j - i + 1
                i = j + 1
                continue
            out.append(l)
            i += 1
        if removed == 0:
            raise EditFailed(f"no it for {method} branch {branch} in {WEB_GEN}")
        open(p, "w", encoding="utf-8").write("\n".join(out))
        return [("repo", WEB_GEN)]
    return go


def truncate_record(name, n):
    def go(f):
        p = os.path.join(f["verify"], f["key"], name)
        data = open(p, "rb").read()[:n]
        open(p, "wb").write(data)
        return [("verify", p)]
    return go


def record_version(name, v):
    def go(f):
        p = os.path.join(f["verify"], f["key"], name)
        doc = json.loads(open(p, encoding="utf-8").read())
        doc["version"] = v
        open(p, "w", encoding="utf-8").write(json.dumps(doc, ensure_ascii=False, indent=2) + "\n")
        return [("verify", p)]
    return go


def rename_results(old, new):
    def go(f):
        a, b = os.path.join(f["results"], old), os.path.join(f["results"], new)
        os.rename(a, b)
        return [("results", a), ("results", b)]
    return go


def pad_to(rel, size):
    def go(f):
        p = os.path.join(f["repo"], rel)
        have = os.path.getsize(p)
        line = "// " + "x" * 1020 + "\n"
        with open(p, "a", encoding="utf-8") as h:
            while have < size:
                h.write(line)
                have += len(line)
        return [("repo", rel)]
    return go


def add_worktree(f):
    wt = os.path.join(OUT, "wt-v1")
    inside_out(wt)
    fx_git(f["repo"], "worktree", "add", "-q", wt, "-b", "v1", check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    f["open"] = wt
    return []


def web_named_worktree(f):
    """03 15.4: a worktree whose folder is named web, with an app at its top and one in web/ (its own config and one
    spec, committed): the two names collide"""
    wt = os.path.join(OUT, "v186", "web")
    inside_out(wt)
    os.makedirs(os.path.dirname(wt), exist_ok=True)
    fx_git(f["repo"], "worktree", "add", "-q", wt, "-b", "v186", check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    os.makedirs(os.path.join(wt, "web", "docs", "screens", "json"), exist_ok=True)
    open(os.path.join(wt, "web", "jui.config.json"), "w", encoding="utf-8").write('{"spec_directory": "docs/screens/json"}\n')
    open(os.path.join(wt, "web", "docs", "screens", "json", "start.spec.json"), "w", encoding="utf-8").write('{"type": "screen_spec"}\n')
    fx_git(wt, "add", "web/jui.config.json", "web/docs/screens/json/start.spec.json", check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    fx_git(wt, "commit", "-q", "-m", "an app in web/", check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    f["open"] = wt
    return []


def gen_files(copies=(), rename=None):
    """Copies of the web generated test at `copies` and/or the test renamed to `rename` (git mv), committed (11 3:
    finding the generated test by name; a copy under node_modules or build is tracked here on purpose)."""
    def go(f):
        repo = f["repo"]
        src = open(os.path.join(repo, WEB_GEN), encoding="utf-8").read()
        def git(*a):
            fx_git(repo, *a, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        for rel in copies:
            os.makedirs(os.path.dirname(os.path.join(repo, rel)), exist_ok=True)
            open(os.path.join(repo, rel), "w", encoding="utf-8").write(src)
        if rename:
            git("mv", "-f", WEB_GEN, rename)
        git("add", "-A", "-f")
        git("commit", "-q", "-m", "generated test copies")
        return [("repo", r) for r in [*copies, *([rename] if rename else [])]]
    return go


GEN_DIR = os.path.dirname(WEB_GEN)
# V1-26, 27, 29 and 32: the expected files assume a file system that ignores case (macOS's default): a test renamed
# only in case is still found under its recorded name
UNIT = {"ios": "ios/Tests/Unit/PasswordStrengthContractTests.swift",
        "android": "android/app/src/test/java/com/example/unittests/PasswordStrengthContractTest.kt",
        "web": "web/tests/unit/contracts/PasswordStrength.contract.test.ts"}


def unit_copies(pairs):
    """Copies of a unit test file (src rel -> new rel), committed (11 3: the unit tests found by name)."""
    def go(f):
        repo = f["repo"]
        for src, dst in pairs:
            os.makedirs(os.path.dirname(os.path.join(repo, dst)), exist_ok=True)
            shutil.copyfile(os.path.join(repo, src), os.path.join(repo, dst))
        fx_git(repo, "add", "-A", "-f", check=True, stdout=subprocess.DEVNULL)
        fx_git(repo, "commit", "-q", "-m", "unit test copies", check=True, stdout=subprocess.DEVNULL)
        return [("repo", d) for _, d in pairs]
    return go


def unit_dirs(dirs):
    """jui.config.json: more than one unit test folder per platform (overlapping on purpose)."""
    def go(f):
        p = os.path.join(f["repo"], "jui.config.json")
        cfg = json.load(open(p, encoding="utf-8"))
        for q, ds in dirs.items():
            cfg["platforms"][q]["unitTestsDir"] = ds
        open(p, "w", encoding="utf-8").write(json.dumps(cfg, indent=2) + "\n")
        fx_git(f["repo"], "commit", "-q", "-am", "unit dirs", check=True, stdout=subprocess.DEVNULL)
        return [("repo", "jui.config.json")]
    return go


def file_ops(ops, where=None, commit=True):
    """Changes to the files the generated and unit tests are found among (11 3). ops: ("copy", src, dst) tracked,
    ("new", src, dst) untracked, ("mv", a, b) git mv, ("rm", a) git rm, ("del", a) a plain delete. In `where(f)` (a
    linked worktree) or the repository; committed, or only staged (commit=False; the review's working tree)."""
    def go(f):
        top = where(f) if where else f["repo"]
        if where:
            safe_git(top)        # the checks only: the top of a checkout whose git folder is under the test's folder
        else:
            inside_out(top)
        def g(*a):
            fx_git(top, *a, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        tracked = False
        for op in ops:
            if op[0] in ("copy", "new"):
                inside_out(os.path.join(top, op[2]))
                os.makedirs(os.path.dirname(os.path.join(top, op[2])), exist_ok=True)
                shutil.copyfile(os.path.join(top, op[1]), os.path.join(top, op[2]))
                if op[0] == "copy":
                    g("add", "-f", op[2]); tracked = True
            elif op[0] == "mv":
                os.makedirs(os.path.dirname(os.path.join(top, op[2])), exist_ok=True)
                g("mv", "-f", op[1], op[2]); tracked = True
            elif op[0] == "rm":
                g("rm", "-q", op[1]); tracked = True
            elif op[0] == "del":
                os.remove(os.path.join(top, op[1]))
        if tracked and commit:
            g("commit", "-q", "-m", "files moved")
        return [("repo", op[-1]) for op in ops]
    return go


def probe_worktree(f):
    """A linked worktree for the review's working tree (VMODEL.tree work:<folder>)."""
    wt = os.path.join(OUT, "wt-probe")
    inside_out(wt)
    fx_git(f["repo"], "worktree", "add", "-q", wt, "-b", "probe", check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return []


def nested_worktree(f):
    """A linked worktree inside the repository (<repo>/.claude/worktrees/gone), kept out of its status by .git/info/exclude,
    and locked: git never marks a locked worktree prunable, so it stays in `git worktree list` after its .git is gone
    (04 4.2 2: the viewer drops it by the missing .git)."""
    wt = WT_GONE(f)
    ex = os.path.join(f["repo"], ".git", "info", "exclude")
    inside_out(wt, ex)
    os.makedirs(os.path.dirname(ex), exist_ok=True)
    with open(ex, "a", encoding="utf-8") as h:
        h.write("/.claude/\n")
    fx_git(f["repo"], "worktree", "add", "-q", wt, "-b", "gone", check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    fx_git(f["repo"], "worktree", "lock", wt, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return []


def chain_worktree(rel):
    """VCHAIN's B (09 V2-35): a linked worktree inside the repository (<repo>/.claude/worktrees/chain-b), kept out of its
    status by .git/info/exclude, whose branch removes `rel` in one commit. Made and left in the test's fixture only
    (the next run builds the fixture again)."""
    def go(f):
        wt = WT_CHAIN(f)
        ex = os.path.join(f["repo"], ".git", "info", "exclude")
        inside_out(wt, ex, os.path.join(f["repo"], rel))
        os.makedirs(os.path.dirname(ex), exist_ok=True)
        with open(ex, "a", encoding="utf-8") as h:
            h.write("/.claude/\n")
        fx_git(f["repo"], "worktree", "add", "-q", wt, "-b", "chain-b", check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        for a in (["rm", "-q", "--", rel], ["commit", "-q", "-m", "remove " + rel]):
            fx_git(wt, *a, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return []
    return go


def add_staged(rel, text):
    """A new file `rel` in the fixture repository, staged (git add): its tracked list changes and .git/index moves."""
    def go(f):
        p = os.path.join(f["repo"], rel)
        inside_out(p)
        if os.path.lexists(p):
            raise EditFailed("add_staged: already there: " + rel)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "w", encoding="utf-8") as h:
            h.write(text)
        fx_git(f["repo"], "add", "--", rel, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return [("repo", rel)]
    return go


def hide_tree(path, back=False, sub=""):
    """Moves the loose object of HEAD's tree at `path` aside (back=True: puts it back), so git cannot read that tree;
    in the test's own repository (or its submodule `sub`) only."""
    def go(f):
        top = os.path.join(f["repo"], sub) if sub else f["repo"]
        def out(*a):
            return fx_git(top, *a, check=True, capture_output=True, text=True).stdout.strip()
        git_dir = os.path.join(top, out("rev-parse", "--git-dir"))
        oid = out("rev-parse", "HEAD:" + path)
        obj = os.path.join(git_dir, "objects", oid[:2], oid[2:])
        # only an object of the test's own fixture (under OUT) is ever renamed: a broken fixture could make git name
        # another repository's .git (this checkout's own), and that one is left alone
        out_real = os.path.realpath(OUT) + os.sep
        if not os.path.realpath(obj).startswith(out_real) or not os.path.realpath(git_dir).startswith(out_real):
            raise EditFailed("hide_tree: the object is outside the test's folder: " + obj)
        if back:
            os.rename(obj + ".hidden", obj)
        else:
            os.rename(obj, obj + ".hidden")     # a loose object: the tree was written by the commit just before
        return []
    return go


def oid_of(path):
    """HEAD's object id of `path` in the fixture repository (for VMODEL.gitfail's text)."""
    return lambda f: fx_git(f["repo"], "rev-parse", "HEAD:" + path, check=True, capture_output=True, text=True).stdout.strip()


def commit_edit(rel, old, new):
    """Replaces `old` with `new` in `rel` once and commits it (a change for the branch's tags)."""
    def go(f):
        path = os.path.join(f["repo"], rel)
        text = open(path, encoding="utf-8").read()
        if text.count(old) != 1:
            raise EditFailed(f"commit_edit: {old!r} is not in {rel} once")
        with open(path, "w", encoding="utf-8") as h:
            h.write(text.replace(old, new))
        for a in (["add", rel], ["commit", "-q", "-m", "edit " + rel]):
            fx_git(f["repo"], *a, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return [("repo", rel)]
    return go


def touch_record(name):
    """Moves a record file's time (an ordinary input of the model changes; its content stays)."""
    def go(f):
        path = os.path.join(f["verify"], f["key"], name)
        t = os.path.getmtime(path) + 10
        os.utime(path, (t, t))
        return [("abs", path)]
    return go


def inside_out(*paths):
    """Raises unless every path is under the test's folder (OUT), symbolic links resolved."""
    out_real = os.path.realpath(OUT) + os.sep
    for p in paths:
        if not os.path.realpath(p).startswith(out_real):
            raise EditFailed("outside the test's folder: " + p)


def commit_remove(rel):
    """Removes `rel` from the repository and commits it (a screen whose spec the commit does not have)."""
    def go(f):
        inside_out(f["repo"], os.path.join(f["repo"], rel))
        for a in (["rm", "-q", rel], ["commit", "-q", "-m", "remove " + rel]):
            fx_git(f["repo"], *a, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return [("repo", rel)]
    return go


def checkout_submodule(folder):
    """Checks the submodule `folder` out in the linked worktree wt-probe (made without it)."""
    def go(f):
        wt = os.path.join(OUT, "wt-probe")
        inside_out(wt, os.path.join(wt, folder))
        fx_git(wt, "-c", "protocol.file.allow=always", "submodule", "update", "-q", "--init", folder,
               check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return [("abs", os.path.join(wt, folder))]
    return go


def head_move(where, rel=None):
    """Moves HEAD of the checkout at where(f) to a new commit of the same tree: the files and the index stay."""
    def go(f):
        top = where(f)
        _, git_dir = safe_git(top)
        index, log = os.path.join(git_dir, "index"), os.path.join(git_dir, "logs", "HEAD")
        def stamp(p):
            try:
                st = os.stat(p)
            except OSError:
                return None
            return (st.st_mtime_ns, st.st_size)
        i0, l0 = stamp(index), stamp(log)
        if i0 is None:
            raise EditFailed("head_move: no index in " + os.path.relpath(git_dir, OUT))
        new, _ = safe_git(top, "commit-tree", "HEAD^{tree}", "-p", "HEAD", "-m", "head moved")
        safe_git(top, "update-ref", "-m", "head moved", "HEAD", new.strip())
        i1, l1 = stamp(index), stamp(log)
        if i1 != i0:
            raise EditFailed("head_move: the index changed")
        if l1 is None or l1[1] <= (l0[1] if l0 else 0):
            raise EditFailed("head_move: logs/HEAD did not grow")
        return [("repo", rel)] if rel else []
    return go


def commit_all(where):
    """Commits every tracked change of the checkout at where(f)."""
    def go(f):
        safe_git(where(f), "commit", "-q", "-am", "edit")
        return []
    return go


def edit_file(rel, old, new):
    """Replaces `old` with `new` in `rel` once and leaves it uncommitted."""
    def go(f):
        path = os.path.join(f["repo"], rel)
        inside_out(path)
        text = open(path, encoding="utf-8").read()
        if text.count(old) != 1:
            raise EditFailed(f"edit_file: {old!r} is not in {rel} once")
        with open(path, "w", encoding="utf-8") as h:
            h.write(text.replace(old, new))
        return [("repo", rel)]
    return go


def write_file(rel, text):
    """Writes the new file `rel` (refused when it is there) and leaves it uncommitted."""
    def go(f):
        path = os.path.join(f["repo"], rel)
        inside_out(path)
        if os.path.exists(path):
            raise EditFailed(f"write_file: {rel} is there")
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as h:
            h.write(text)
        return [("repo", rel)]
    return go


def append_line_at(where, rel, text):
    """append_line in the checkout at where(f) (a linked worktree)."""
    def go(f):
        path = os.path.join(where(f), rel)
        inside_out(path)
        if not os.path.isfile(path):
            raise EditFailed("append_line_at: no file " + os.path.relpath(path, OUT))
        with open(path, "a", encoding="utf-8") as h:
            h.write(text)
        return [("abs", path)]
    return go


def hide_sub_git(folder):
    """The submodule `folder` checked out in wt-probe loses its .git (renamed beside it): not checked out any more."""
    def go(f):
        src = os.path.join(OUT, "wt-probe", folder, ".git")
        dst = os.path.join(OUT, "wt-probe", folder, ".git-away")
        inside_out(src, dst)
        if not os.path.lexists(src) or os.path.lexists(dst):
            raise EditFailed("hide_sub_git: .git is not there, or .git-away is, in wt-probe/" + folder)
        os.rename(src, dst)
        return [("abs", src)]
    return go


def drop_git(where):
    """The checkout at where(f) loses its .git file (removed): a removed worktree's leftover folder."""
    def go(f):
        p = os.path.join(where(f), ".git")
        inside_out(p)
        if os.path.islink(p) or not os.path.isfile(p):
            raise EditFailed("drop_git: .git is not a file in " + os.path.relpath(where(f), OUT))
        os.remove(p)
        return [("abs", p)]
    return go


def orphan_worktree(f):
    """A linked worktree on a branch with no commit yet, holding the fixture's files staged (VMODEL change work:)."""
    wt = os.path.join(OUT, "wt-orphan")
    inside_out(f["repo"], wt)
    fx_git(f["repo"], "worktree", "add", "-q", "--orphan", "-b", "empty", wt,
           check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    for name in os.listdir(f["repo"]):
        if name == ".git":
            continue
        src = os.path.join(f["repo"], name)
        (shutil.copytree if os.path.isdir(src) else shutil.copyfile)(src, os.path.join(wt, name))
    fx_git(wt, "add", "-A", check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return []


def make_submodule(folder):
    """The repository's `folder` becomes a submodule (its files committed in a repository of their own, beside the
    fixture, then added back at the same path); the top repository commits the change."""
    def go(f):
        repo = f["repo"]
        src = os.path.join(OUT, "sub-" + folder)
        out_real = os.path.realpath(OUT) + os.sep
        if not os.path.realpath(repo).startswith(out_real) or not os.path.realpath(src).startswith(out_real):
            raise EditFailed("make_submodule: outside the test's folder: " + repo)
        shutil.rmtree(src, ignore_errors=True)
        shutil.copytree(os.path.join(repo, folder), src)
        def g(where, *a):
            fx_git(where, *a, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        g(src, "init", "-q"); g(src, "add", "-A"); g(src, "commit", "-q", "-m", folder)
        g(repo, "rm", "-r", "-q", "--cached", folder)
        shutil.rmtree(os.path.join(repo, folder))
        g(repo, "-c", "protocol.file.allow=always", "submodule", "add", "-q", src, folder)
        g(repo, "commit", "-q", "-m", folder + " as a submodule")
        return []
    return go


WT_PROBE = lambda f: os.path.join(OUT, "wt-probe")
WORK_PROBE = lambda f: "work:" + WT_PROBE(f)
WT_GONE = lambda f: os.path.join(f["repo"], ".claude", "worktrees", "gone")
WT_CHAIN = lambda f: os.path.join(f["repo"], ".claude", "worktrees", "chain-b")
WORK_GONE = lambda f: "work:" + WT_GONE(f)
CONTRACTS = os.path.dirname(UNIT["web"])
UNIT_MORE = [(UNIT["web"], "web/tests/unit/contracts/node_modules/x/PasswordStrength.contract.test.ts"),
             (UNIT["web"], "web/tests/unit/contracts/more/PasswordStrength.test.ts"),
             (UNIT["web"], "web/tests/unit/contracts/a/PasswordStrength.contract.test.ts"),
             (UNIT["ios"], "ios/Tests/Unit/Sub/PasswordStrengthTests.swift"),
             (UNIT["ios"], "ios/Tests/Unit/build/PasswordStrengthContractTests.swift"),
             (UNIT["android"], "android/app/src/test/java/com/example/unittests/b/PasswordStrengthContractTest.kt"),
             (UNIT["android"], "android/app/src/test/java/com/example/unittests/Pods/PasswordStrengthTest.kt")]

# --- the table (09 §5.2) ------------------------------------------------------------------------------------

REG = ["register"]
MODEL = {
    "V1-1": dict(case="all", screens=REG),
    "V1-2": dict(case="none", screens=REG),
    "V1-3": dict(case="all", screens=REG, rounds=2,
                 state={"VMODEL-1": append_line("web/src/viewmodels/RegisterViewModel.ts", "// edited\n")}),
    "V1-4": dict(case="failed", screens=REG),
    "V1-5": dict(case="all", screens=REG, pre=[drop_web_it("onEmailChanged", 4)]),
    "V1-6": dict(case="all", screens=REG, pre=[truncate_record("register.web.run.json", 100)]),
    "V1-7": dict(case="all", screens=REG, pre=[record_version("register.web.run.json", 2)]),
    "V1-8": dict(case="partial", screens=REG),
    "V1-9": dict(case="none", screens=["settings"]),
    "V1-10": dict(case="none", screens=["profile/profile_form"]),
    "V1-11": dict(case="all", screens=REG, pre=[add_worktree], expect="V1-1"),
    "V1-12": dict(case="all", screens=REG, rounds=2, same_work=True),
    "V1-13": dict(case="all", screens=REG, pre=[rename_results("web/verify-app-web", "web/other-app")]),
    "V1-14": dict(case="all", screens=REG, pre=[pad_to(WEB_GEN, 9 * 1024 * 1024)]),
    "V1-16": dict(case="uifail", screens=REG),
    "V1-17": dict(case="none", screens=["register", "settings", "profile/profile_form", "home", "login"]),
    "V1-20": dict(case="unspec3", screens=REG),
    "V1-21": dict(case="napp", screens=REG),
    "V1-22": dict(case="all", screens=REG, rounds=2,
                  state={"VMODEL-1": append_line("docs/api/openapi.json", "\n")}),
    "V1-23": dict(case="home", screens=["home"]),
    "V1-24": dict(case="outside", screens=REG, expect="V1-24"),
    # 03 15.4: the top app is named by the top folder (web); web/'s app, the same name, is shown as web/web
    "V1-86": dict(case="all", screens=REG, pre=[web_named_worktree]),
    # 02 6.9 2: a stale run's extents whose own file is unchanged are used (the spec edited; then an implementation file too)
    "V1-84": dict(case="all", screens=REG, pre=[append_line("docs/screens/json/register.spec.json", "\n")]),
    "V1-85": dict(case="all", screens=REG, pre=[append_line("docs/screens/json/register.spec.json", "\n"),
                                                append_line("web/src/viewmodels/RegisterViewModel.ts", "// edited\n")]),
    # 11 3: the generated test found by name, the same as before the name was compared first
    "V1-30": dict(case="all", screens=REG, files=True, units=["PasswordStrength", "ApiClient"], pre=[unit_copies(UNIT_MORE)]),
    "V1-31": dict(case="all", screens=REG, files=True, units=["PasswordStrength", "ApiClient"],
                  pre=[unit_copies(UNIT_MORE + [(UNIT["web"], "web/tests/unit/aa/PasswordStrength.test.ts"),
                                                (UNIT["ios"], "ios/Tests/A/PasswordStrengthTests.swift")]),
                       unit_dirs({"web": ["tests/unit/contracts", "tests/unit", "tests/unit/contracts/more"],
                                  "ios": ["Tests/Unit", "Tests"],
                                  "android": ["app/src/test/java/com/example/unittests", "app/src/test/java"]})]),
    # 11 3: the lists change between two builds in one process (the name index must follow them)
    "V1-32": dict(case="all", screens=REG, files=True, units=["PasswordStrength"], rounds=2, refresh="all",
                  state={"VMODEL-1": file_ops([("mv", UNIT["ios"], "ios/Tests/Unit/X/PasswordStrengthContractTests.swift"),
                                               ("rm", UNIT["android"]),
                                               ("copy", UNIT["web"], CONTRACTS + "/new/PasswordStrength.test.ts"),
                                               ("mv", WEB_GEN, GEN_DIR + "/Register.Branches.test.ts")])}),
    "V1-33": dict(case="all", screens=REG, files=True, units=["PasswordStrength"], rounds=3, refresh="split",
                  state={"VMODEL-1": file_ops([("mv", UNIT["web"], CONTRACTS + "/moved/PasswordStrength.contract.test.ts"),
                                               ("mv", WEB_GEN, "web/tests/unit/generated2/register.branches.test.ts")])}),
    "V1-34": dict(case="all", screens=REG, files=True, units=["PasswordStrength"], rounds=2, refresh="all",
                  pre=[file_ops([("new", UNIT["web"], CONTRACTS + "/u1/PasswordStrength.test.ts")])],
                  state={"VMODEL-1": file_ops([("del", CONTRACTS + "/u1/PasswordStrength.test.ts"),
                                               ("new", UNIT["ios"], "ios/Tests/Unit/u2/PasswordStrengthTests.swift"),
                                               ("new", WEB_GEN, "web/tests/unit/genu/register.branches.test.ts")])}),
    "V1-35": dict(case="all", screens=REG, files=True, units=["PasswordStrength"], rounds=2, refresh="all", tree=WORK_PROBE,
                  pre=[probe_worktree],
                  state={"VMODEL-1": file_ops([("mv", UNIT["web"], CONTRACTS + "/w/PasswordStrength.contract.test.ts"),
                                               ("copy", UNIT["ios"], "ios/Tests/Unit/w/PasswordStrengthTests.swift"),
                                               ("rm", UNIT["android"]),
                                               ("mv", WEB_GEN, GEN_DIR + "/Register.Branches.test.ts")],
                                              where=WT_PROBE, commit=False)}),
    # the folders' own order: a file later by name and earlier by path
    "V1-36": dict(case="all", screens=REG, files=True, units=["PasswordStrength"],
                  pre=[file_ops([("copy", UNIT["web"], CONTRACTS + "/0/PasswordStrength.test.ts")])]),
    # the skipped folders' edges: like-named folders are kept, .build and DerivedData are not; paths outside ASCII
    "V1-37": dict(case="all", screens=REG, files=True, units=["PasswordStrength"],
                  pre=[file_ops([("copy", UNIT["web"], CONTRACTS + f"/{d}/PasswordStrength.test.ts")
                                 for d in ("prebuild", "build2", "node_modules_x", "Build", ".build", "DerivedData",
                                           "ü", "ü/node_modules", "x/Pods/ü", "Pods2")]
                                + [("copy", WEB_GEN, "web/node_modules/ü/register.branches.test.ts"),
                                   ("copy", WEB_GEN, "web/ü/build/register.branches.test.ts")])]),
    # sixteen at most
    "V1-38": dict(case="all", screens=REG, files=True, units=["PasswordStrength"],
                  pre=[file_ops([("copy", UNIT["web"], CONTRACTS + f"/m{i:02d}/PasswordStrength.test.ts") for i in range(18)])]),
    # a commit of the top repository (kept across builds): HEAD moves between the rounds
    "V1-39": dict(case="all", screens=REG, files=True, units=["PasswordStrength"], rounds=2, refresh="all", tree="commit",
                  state={"VMODEL-1": file_ops([("mv", UNIT["web"], CONTRACTS + "/c/PasswordStrength.contract.test.ts"),
                                               ("copy", WEB_GEN, "web/tests/unit/genc/register.branches.test.ts")])}),
    # the untracked files alone change between the rounds (the tracked table is the same object). Round 2: files only
    # inside u1/, a folder the status already shows as "u1/" (the status is the same; only the walked list changes).
    # Round 3: new untracked folders (the status changes)
    "V1-40": dict(case="all", screens=REG, files=True, units=["PasswordStrength"], rounds=3, refresh="status",
                  pre=[file_ops([("new", UNIT["web"], CONTRACTS + "/u1/PasswordStrength.test.ts")])],
                  state={"VMODEL-1": file_ops([("new", UNIT["web"], CONTRACTS + "/u1/deep/PasswordStrength.contract.test.ts"),
                                               ("new", WEB_GEN, CONTRACTS + "/u1/register.branches.test.ts")]),
                         "VMODEL-2": file_ops([("new", UNIT["ios"], "ios/Tests/Unit/u3/PasswordStrengthTests.swift"),
                                               ("new", WEB_GEN, "web/tests/unit/genu/register.branches.test.ts")])}),
    # a commit's tree git cannot read in the first round and can in the second (the same sha)
    "V1-41": dict(case="all", screens=REG, files=True, units=["PasswordStrength"], rounds=2, tree="commit",
                  pre=[file_ops([("copy", UNIT["web"], CONTRACTS + "/k/PasswordStrength.test.ts")]),
                       hide_tree("web/tests/unit")],
                  state={"VMODEL-1": hide_tree("web/tests/unit", back=True)}),
    # 02 8.4.1: a change's board built while git cannot read a tree: shown with a notice, not kept, read again after a
    # wait that doubles while git keeps failing; whole (kept, no notice) once git reads it
    # 02 8.4.1 A: two ticks ask while the screen is built again: one build, the count up by one, the next wait.
    # V1-44: the two questions are queued before the build, so their answers come before its result and join the
    # build under way (fails if isStale's git branch forgets the model). V1-56: the build first, as in the app (a tick
    # during a build queues behind it): the answers come after the failed result and see its new wait on the key
    "V1-56": dict(case="all", screens=REG, rounds=2, change="commit", retry=30, race=2, racefirst="load",
                  gitfail=[(1, "ls-tree", "--name-only", "timeout"), (2, "ls-tree", "--name-only", "timeout")]),
    # 3: the count starts again only for a build asked for 600 s or more after the last wait ended (n: 1, 2, 1, 2, 3)
    "V1-57": dict(case="all", screens=REG, retry=30, recount=True),
    # 4: the tags' diff -U0: a timeout, a git that cannot start (V1-62) and an exit code (V1-63) are failures; too much
    # output tags the files whole and is not
    "V1-58": dict(case="all", screens=REG, change="commit", retry=30,
                  pre=[commit_edit("web/src/viewmodels/RegisterViewModel.ts", "    this.data.email = email;\n",
                                   "    this.data.email = email; // edited\n")],
                  gitfail=[(1, "diff", "-U0", "timeout")]),
    "V1-59": dict(case="all", screens=REG, change="commit", retry=30,
                  pre=[commit_edit("web/src/viewmodels/RegisterViewModel.ts", "    this.data.email = email;\n",
                                   "    this.data.email = email; // edited\n")],
                  gitfail=[(1, "diff", "-U0", "big")]),
    "V1-62": dict(case="all", screens=REG, change="commit", retry=30,
                  pre=[commit_edit("web/src/viewmodels/RegisterViewModel.ts", "    this.data.email = email;\n",
                                   "    this.data.email = email; // edited\n")],
                  gitfail=[(1, "diff", "-U0", "nostart")]),
    "V1-63": dict(case="all", screens=REG, change="commit", retry=30,
                  pre=[commit_edit("web/src/viewmodels/RegisterViewModel.ts", "    this.data.email = email;\n",
                                   "    this.data.email = email; // edited\n")],
                  gitfail=[(1, "diff", "-U0", "1")]),
    # 02 10.2 4: no screen at all: the rounds still go (STATE) and the run ends without a line of a screen
    "V1-64": dict(case="all", screens=[], rounds=2, recount=True),
    # 02 8.4: the open checkout's uncommitted change: a new untracked folder changes the list's signature
    "V1-65": dict(case="all", screens=REG, rounds=2, change="work:.", gitcalls=True, refresh="status",
                  state={"VMODEL-1": file_ops([("new", "jui.config.json", "scratch/new/a.json")])}),
    # a file put into a folder that was untracked already: that folder's stat (no refresh of the list)
    "V1-66": dict(case="all", screens=REG, rounds=2, change="work:.", gitcalls=True,
                  pre=[file_ops([("new", "jui.config.json", "scratch/a.json")])],
                  state={"VMODEL-1": file_ops([("new", "jui.config.json", "scratch/b.json")])}),
    # nothing changed: not stale
    "V1-67": dict(case="all", screens=REG, rounds=2, change="work:.", gitcalls=True, refresh="status"),
    # a submodule's change reads the list outside it from the disk: a new untracked folder there
    "V1-68": dict(case="all", screens=REG, rounds=2, change="sub:ios", gitcalls=True, refresh="status",
                  pre=[make_submodule("ios")],
                  state={"VMODEL-1": file_ops([("new", "jui.config.json", "scratch/new/a.json")])}),
    # a linked worktree: a file staged there rewrites its index (HEAD stays)
    "V1-69": dict(case="all", screens=REG, rounds=2, change=WORK_PROBE, gitcalls=True, pre=[probe_worktree],
                  state={"VMODEL-1": file_ops([("copy", "jui.config.json", "scratch/a.json")], where=WT_PROBE, commit=False)}),
    # a linked worktree: HEAD moved, the index and the files as they were
    "V1-70": dict(case="all", screens=REG, rounds=2, change=WORK_PROBE, gitcalls=True, pre=[probe_worktree],
                  state={"VMODEL-1": head_move(WT_PROBE)}),
    # a linked worktree whose submodule is not checked out: nothing changed, not stale
    "V1-71": dict(case="all", screens=REG, rounds=2, change=WORK_PROBE, gitcalls=True,
                  pre=[make_submodule("ios"), probe_worktree]),
    # 02 8.4.1 10: HEAD cannot be asked in either round: isStale starts no git (the first wait is 600 s)
    "V1-72": dict(case="all", screens=REG, rounds=2, change=WORK_PROBE, gitcalls=True, wait=600,
                  pre=[make_submodule("ios"), probe_worktree],
                  gitfail=[(1, "rev-parse", "HEAD^{commit}", "timeout"), (2, "rev-parse", "HEAD^{commit}", "timeout")]),
    # HEAD answers again in round 2: not read again before the key's wait ends
    "V1-73": dict(case="all", screens=REG, rounds=2, change=WORK_PROBE, retry=30,
                  pre=[make_submodule("ios"), probe_worktree],
                  gitfail=[(1, "rev-parse", "HEAD^{commit}", "timeout")]),
    # a model git failed in does not look at the index: its key's wait reads it again
    "V1-74": dict(case="all", screens=REG, rounds=2, change=WORK_PROBE, gitcalls=True, wait=600,
                  pre=[make_submodule("ios"), probe_worktree],
                  gitfail=[(1, "rev-parse", "HEAD^{commit}", "timeout"), (2, "rev-parse", "HEAD^{commit}", "timeout")],
                  state={"VMODEL-1": file_ops([("copy", "jui.config.json", "scratch/a.json")], where=WT_PROBE, commit=False)}),
    # a submodule that was checked out in the linked worktree loses its .git: seen with no git call
    "V1-75": dict(case="all", screens=REG, rounds=2, change=WORK_PROBE, gitcalls=True,
                  pre=[make_submodule("ios"), probe_worktree, checkout_submodule("ios")],
                  state={"VMODEL-1": hide_sub_git("ios")}),
    # a model with no cache key (built as the review builds it) sees the submodule being checked out
    "V1-76": dict(case="all", screens=REG, rounds=2, change=WORK_PROBE, keyless=True,
                  pre=[make_submodule("ios"), probe_worktree], state={"VMODEL-1": checkout_submodule("ios")},
                  expect="V1-61"),
    # a model with no cache key does not look at the index
    "V1-77": dict(case="all", screens=REG, rounds=2, change=WORK_PROBE, keyless=True, pre=[probe_worktree],
                  state={"VMODEL-1": file_ops([("copy", "jui.config.json", "scratch/a.json")], where=WT_PROBE, commit=False)}),
    # the open checkout: HEAD moved, the index and the files as they were
    "V1-78": dict(case="all", screens=REG, rounds=2, change="work:.", gitcalls=True,
                  state={"VMODEL-1": head_move(lambda f: f["repo"])}),
    # the open checkout: an edit is tagged; once it is committed the model is read again and has no tag
    "V1-79": dict(case="all", screens=REG, rounds=2, change="work:.", retry=30,
                  pre=[edit_file("web/src/viewmodels/RegisterViewModel.ts", "    this.data.email = email;\n",
                                 "    this.data.email = email; // edited\n")],
                  state={"VMODEL-1": commit_all(lambda f: f["repo"])}),
    # a linked worktree's file is watched at that worktree's path, not at the open checkout's
    "V1-80": dict(case="all", screens=REG, rounds=3, change=WORK_PROBE, pre=[probe_worktree],
                  state={"VMODEL-1": append_line("jui.config.json", "\n"),
                         "VMODEL-2": append_line_at(WT_PROBE, "jui.config.json", "\n")}),
    # a submodule's own checkout in the open checkout: HEAD moved (its .git file holds a relative path)
    "V1-81": dict(case="all", screens=REG, rounds=2, change="subwork:ios", gitcalls=True, pre=[make_submodule("ios")],
                  state={"VMODEL-1": head_move(lambda f: os.path.join(f["repo"], "ios"), rel="ios")}),
    # a model with no cache key looks at neither the list nor the untracked folders
    "V1-82": dict(case="all", screens=REG, rounds=2, change="work:.", keyless=True, refresh="status",
                  pre=[file_ops([("new", "jui.config.json", "scratch/a.json")])],
                  state={"VMODEL-1": file_ops([("new", "jui.config.json", "scratch/b.json"),
                                               ("new", "jui.config.json", "other/new/c.json")])}),
    # 02 9: a linked worktree inside the repository loses its .git: no model and no git (the repository above is not read)
    "V1-83": dict(case="all", screens=REG, rounds=2, change=WORK_GONE, gitcalls=True, recheck=True, pre=[nested_worktree],
                  state={"VMODEL-1": drop_git(WT_GONE)}),
    # 2: a build with no git failure clears the key though it makes no model (the commit has no spec for the screen)
    "V1-60": dict(case="all", screens=REG, rounds=2, change="commit", retry=30,
                  pre=[commit_remove("docs/screens/json/register.spec.json")],
                  gitfail=[(1, "ls-tree", "", "timeout")]),
    # 1: a linked worktree whose submodule is not checked out reads it from the submodule's commit tree; once it is
    # checked out the files are read from the disk, and the tick sees it (stale=1)
    "V1-61": dict(case="all", screens=REG, rounds=2, change=WORK_PROBE,
                  pre=[make_submodule("ios"), probe_worktree], state={"VMODEL-1": checkout_submodule("ios")}),
    "V1-44": dict(case="all", screens=REG, rounds=2, change="commit", retry=30, race=2,
                  gitfail=[(1, "ls-tree", "--name-only", "timeout"), (2, "ls-tree", "--name-only", "timeout")]),
    # B: a test file git failed to read once is read again (not kept as unreadable)
    "V1-45": dict(case="all", screens=REG, rounds=2, change="commit", retry=30,
                  gitfail=[(1, "cat-file", oid_of(WEB_GEN), "timeout")]),
    # C: the screen's spec itself: no model; the page says git failed, waits, then reads again
    "V1-46": dict(case="all", screens=REG, rounds=2, change="commit", retry=30,
                  gitfail=[(1, "cat-file", oid_of("docs/screens/json/register.spec.json"), "timeout")]),
    # D: the change's tags (its own diff) git failed on
    "V1-47": dict(case="all", screens=REG, rounds=2, change="commit", retry=30,
                  pre=[commit_edit("web/src/viewmodels/RegisterViewModel.ts", "    this.data.email = email;\n",
                                   "    this.data.email = email; // edited\n")],
                  gitfail=[(1, "diff", "", "timeout")]),
    # E: the record store's place (rev-parse) on the disk's board: not kept, asked again
    "V1-48": dict(case="all", screens=REG, rounds=2, retry=30,
                  gitfail=[(1, "rev-parse", "--git-common-dir", "timeout")]),
    # the waits in a row and the 16 keys kept at most
    "V1-49": dict(case="all", screens=REG, waits=True),
    # A, generations: an ordinary "stale" (a record's time moved) comes during the build; the build still counts
    "V1-50": dict(case="all", screens=REG, rounds=2, change="commit", retry=30, race=2,
                  gitfail=[(1, "ls-tree", "--name-only", "timeout"), (2, "ls-tree", "--name-only", "timeout")],
                  state={"VMODEL-1": touch_record("register.web.run.json")}),
    # F, the two sides: a change in a submodule reads the files outside it from the disk, which can change (stale=1);
    # a commit's stamps are not asked again on a tick (no git call)
    "V1-51": dict(case="all", screens=REG, rounds=2, change="sub:ios", gitcalls=True,
                  pre=[make_submodule("ios")], state={"VMODEL-1": append_line("jui.config.json", "\n")}),
    "V1-52": dict(case="all", screens=REG, rounds=2, change="commit", gitcalls=True, wait=600,
                  gitfail=[(1, "ls-tree", "jui.config.json", "timeout")]),
    # 3: a checkout with no commit yet: no tags, not a failure
    "V1-53": dict(case="all", screens=REG, change=lambda f: "work:" + os.path.join(OUT, "wt-orphan"), retry=30,
                  pre=[orphan_worktree]),
    # E: an exit code is an answer (outside a repository rev-parse exits 128): no failure, no records
    "V1-54": dict(case="all", screens=REG, retry=30, gitfail=[(1, "rev-parse", "--git-common-dir", "128")]),
    # a submodule tree's failure in the top tree's totals and texts (VTreeCache only; the review's failure() reads
    # anyFailureLong, and is not run here)
    "V1-55": dict(case="all", screens=REG, subfail=True),
    "V1-42": dict(case="all", screens=REG, rounds=3, change="commit", retry=30,
                  pre=[file_ops([("copy", UNIT["web"], CONTRACTS + "/k/PasswordStrength.test.ts")]),
                       hide_tree("web/tests/unit")],
                  state={"VMODEL-2": hide_tree("web/tests/unit", back=True)}),
    # the same, the tree git cannot read being in a submodule (ios) of the commit
    "V1-43": dict(case="all", screens=REG, rounds=2, change="commit", retry=30,
                  pre=[make_submodule("ios"), hide_tree("Sources", sub="ios")],
                  state={"VMODEL-1": hide_tree("Sources", back=True, sub="ios")}),
    "V1-25": dict(case="all", screens=REG, files=True,
                  pre=[gen_files(copies=["web/node_modules/pkg/register.branches.test.ts",
                                         "web/build/gen/register.branches.test.ts"])]),
    "V1-26": dict(case="all", screens=REG, files=True, pre=[gen_files(rename=GEN_DIR + "/Register.Branches.test.ts")]),
    "V1-27": dict(case="all", screens=REG, files=True, pre=[gen_files(copies=["web/node_modules/pkg/REGISTER.branches.test.ts"],
                                                         rename=GEN_DIR + "/Register.Branches.test.ts")]),
    "V1-28": dict(case="all", screens=REG, files=True, pre=[gen_files(copies=[f"web/more/c{i}/register.branches.test.ts" for i in range(10)])]),
    "V1-29": dict(case="all", screens=REG, files=True, pre=[gen_files(copies=["web/node_modules/pkg/register.branches.test.ts"],
                                                         rename=GEN_DIR + "/Register.Branches.test.ts")]),
}
FRESHCHECK = ["V1-1", "V1-3", "V1-5", "V1-6", "V1-22"]   # V1-15 reads their output


def cannot(why):
    print(f"VERIFY CANNOT ATTEMPT: {why}")
    sys.exit(2)


def fixture(case):
    p = subprocess.run([sys.executable, os.path.join(HERE, "verify-fixture.py"), OUT, "--case", case],
                       capture_output=True, text=True, cwd=TOP)
    if p.returncode != 0:
        cannot(f"verify-fixture.py --case {case} exited {p.returncode}: {p.stderr.strip()[:300]}")
    f = {}
    for line in p.stdout.splitlines():
        if "=" in line:
            k, v = line.split("=", 1)
            f[k] = v
    for k in ("repo", "verify", "results", "scenario", "key"):
        if k not in f:
            cannot(f"verify-fixture.py printed no {k}=")
    f["open"] = f["repo"]
    return f


def snapshot(f):
    snap = {}
    for k in ("verify", "results"):
        for root, _, names in os.walk(f[k]):
            for n in names:
                p = os.path.join(root, n)
                snap[p] = os.stat(p).st_mtime_ns
    return snap


# tests N4: the same environment as verify-fixture.py (no inherited GIT_DIR and the like, no caller identity)
GIT_ENV_DROP = ("GIT_DIR", "GIT_WORK_TREE", "GIT_COMMON_DIR", "GIT_INDEX_FILE", "GIT_PREFIX", "GIT_NAMESPACE",
                "GIT_AUTHOR_NAME", "GIT_AUTHOR_EMAIL", "GIT_COMMITTER_NAME", "GIT_COMMITTER_EMAIL", "EMAIL")


def git_env():
    env = {k: v for k, v in os.environ.items() if k not in GIT_ENV_DROP}
    env.update(GIT_ENV)
    env["GIT_CEILING_DIRECTORIES"] = os.path.realpath(OUT)
    return env


def fx_git(where, *args, opts=True, **kw):
    inside_out(where)
    return subprocess.run(["git", *(GIT_OPTS if opts else []), "-C", where, *args], env=git_env(), **kw)


def safe_git(where, *args):
    real = os.path.realpath(where)
    def q(*a):
        try:
            p = fx_git(real, *a, capture_output=True, text=True)
        except OSError as e:
            raise EditFailed(f"safe_git: git could not be started: {e}")
        if p.returncode != 0:
            raise EditFailed(f"safe_git: git {a[0]} failed in {os.path.relpath(real, OUT)}: {p.stderr.strip()[:200]}")
        return p.stdout
    top = q("rev-parse", "--show-toplevel").strip()
    git_dir = q("rev-parse", "--absolute-git-dir").strip()
    if os.path.realpath(top) != real:
        raise EditFailed("safe_git: not the top of a checkout: " + where)
    if not os.path.realpath(git_dir).startswith(os.path.realpath(OUT) + os.sep):
        raise EditFailed("safe_git: the git folder is outside the test's folder: " + git_dir)
    return (q(*args) if args else ""), git_dir


def git_status(repo):
    """(the paths git status lists, None), or ([], what failed): it raises nothing."""
    rel = os.path.relpath(repo, OUT)
    try:
        p = fx_git(repo, "status", "--porcelain", "--untracked-files=all", opts=False, capture_output=True, text=True)
    except EditFailed as e:
        return [], str(e)
    except OSError as e:
        return [], f"git status failed in {rel}: {type(e).__name__}: {e}"
    if p.returncode != 0:
        return [], f"git status failed in {rel}: {p.stderr.strip()[:200]}"
    return sorted(l[3:] for l in p.stdout.splitlines() if l), None


def run_viewer(f, t):
    state = os.path.join(OUT, "state")
    os.makedirs(state, exist_ok=True)
    cfg = json.load(open(f["scenario"], encoding="utf-8"))
    tree = t.get("tree", "")
    change = t.get("change", "")
    cfg["VMODEL"] = {"app": "", "screens": t["screens"], "rounds": t.get("rounds", 1),
                     "files": 1 if t.get("files") else 0, "units": t.get("units", []),
                     "tree": tree(f) if callable(tree) else tree, "refresh": t.get("refresh", ""),
                     "mem": 1 if t.get("mem") else 0, "change": change(f) if callable(change) else change, "retry": t.get("retry", 0) or t.get("wait", 0),
                     "retrycheck": 1 if t.get("retry") else 0, "race": t.get("race", 0), "waits": 1 if t.get("waits") else 0,
                     "gitcalls": 1 if t.get("gitcalls") else 0, "keyless": 1 if t.get("keyless") else 0, "racefirst": t.get("racefirst", ""),
                     "recount": 1 if t.get("recount") else 0, "subfail": 1 if t.get("subfail") else 0, "recheck": 1 if t.get("recheck") else 0,
                     # "<round>|<git word>|<text>|timeout or <exit code>"; the text may be a function of the fixture
                     "gitfail": ["|".join(x(f) if callable(x) else str(x) for x in g) for g in t.get("gitfail", [])]}
    sc = os.path.join(OUT, "scenario-" + t["id"] + ".json")
    json.dump(cfg, open(sc, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
    argv = [VIEWER, "--scenario", "VMODEL", "--scenario-config", sc, "--no-viz", "--no-actions",
            "--verify-dir", f["verify"], "--results-dir", f["results"], "--state-dir", state, f["open"]]
    env = {**os.environ, "TZ": "Asia/Tokyo", "SHOT_PROTOCOL": "1"}
    return drive(argv, env, f, t.get("state", {}), state, 120)


def drive(argv, env, f, actions, state, limit, errfile=None):
    """Starts the viewer, answers each STATE line (the action for its name, then SIGUSR2), stops it one second
    after READY. Its stderr goes to errfile when given, else nowhere. Returns (lines, touched, error or None)."""
    err_out = open(errfile, "wb") if errfile else subprocess.DEVNULL
    proc = subprocess.Popen(argv, stdout=subprocess.PIPE, stderr=err_out, env=env, cwd=TOP)
    lines, touched = [], []
    deadline = time.time() + limit
    fd = proc.stdout.fileno()
    saw_ready = False
    buf = b""
    ready_at = None
    import select
    try:
        while True:
            now = time.time()
            if now > deadline:
                return lines, touched, f"timed out after {limit} s"
            if ready_at and now > ready_at:
                break
            r, _, _ = select.select([fd], [], [], 0.2)
            if not r:
                if proc.poll() is not None:
                    break
                continue
            chunk = os.read(fd, 65536)     # raw reads: a buffered readline would hide lines from select
            if not chunk:
                break
            buf += chunk
            while b"\n" in buf:
                raw, buf = buf.split(b"\n", 1)
                line = raw.decode("utf-8", "replace")
                lines.append(line)
                if line.startswith("STATE "):
                    act = actions.get(line[6:])
                    if act:
                        touched += act(f)
                    open(os.path.join(state, "mem.txt"), "w").write("0\n")
                    proc.send_signal(signal.SIGUSR2)
                elif line.startswith("READY") and ready_at is None:
                    ready_at = time.time() + 1
                    saw_ready = True
    finally:
        if proc.poll() is None:
            proc.send_signal(signal.SIGTERM)
            try:
                proc.wait(10)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()
        if errfile:
            err_out.close()
    if not saw_ready:
        return lines, touched, f"exited before READY (status {proc.returncode})"
    return lines, touched, None


def l_numbers(repo):
    out = {}
    p = os.path.join(repo, "web/src/helpers/EmailNormalizer.ts")
    if os.path.exists(p):
        for i, l in enumerate(open(p, encoding="utf-8").read().split("\n"), 1):
            if '} else if (ch === "＠") {' in l and "L1" not in out:
                out["L1"] = str(i)
            if "if (out !== out.trim()) {" in l and "L2" not in out:
                out["L2"] = str(i)
    return out


def compare(f, name, lines):
    path = os.path.join(EXPECTED, name + ".txt")
    if not os.path.exists(path):
        return f"no expected file {os.path.relpath(path, TOP)}"
    want = open(path, encoding="utf-8").read().split("\n")
    exact = []
    if want and want[0].startswith("# exact:"):
        exact = want[0][len("# exact:"):].split()
        want = want[1:]
    want = [w for w in want if w and not w.startswith("#")]
    subs = {"<key>": f["key"], "<app>": "", "<specs>": "docs/screens/json"}
    for k, v in f.items():
        if k.startswith("hash7."):
            subs[f"<{k}>"] = v
    for k, v in l_numbers(f["repo"]).items():
        subs[f"<{k}>"] = v
    got = [l for l in lines if not l.startswith("VTIME")]

    def pattern(w):
        out, i = "", 0
        for m in re.finditer(r"<[^<>]+>", w):
            out += re.escape(w[i:m.start()])
            tok = m.group(0)
            if tok in subs:
                out += re.escape(subs[tok])
            elif tok in ("<ms>", "<n>"):
                out += r"[0-9]+"
            else:
                out += re.escape(tok)
            i = m.end()
        out += re.escape(w[i:])
        return re.compile(out.replace(re.escape("…"), ".*?"))

    at = 0
    for w in want:
        rx = pattern(w)
        while at < len(got) and not rx.fullmatch(got[at]):
            at += 1
        if at == len(got):
            return w
        at += 1
    for kind in exact:
        n_want = sum(1 for w in want if w.startswith(kind + " ") or w == kind)
        n_got = sum(1 for g in got if g.startswith(kind + " ") or g == kind)
        if n_want != n_got:
            return f"{kind}: expected {n_want} line(s), got {n_got}"
    return None


def screen_blocks(lines):
    """The lines of each screen dump (from a VSCREEN line to the next VSCREEN or the end)."""
    blocks, cur = [], None
    for l in lines:
        if l.startswith("VSCREEN "):
            cur = [l]
            blocks.append(cur)
        elif cur is not None:
            cur.append(l)
    return blocks


def row_counts(lines):
    """09 5.2 step 4: in every screen dump, a part's VROW lines are as many as its VPART rows=."""
    for b in screen_blocks(lines):
        want = {}
        for l in b:
            if l.startswith("VPART "):
                m = re.search(r" rows=([0-9]+) ", l)
                want[l.split()[1]] = int(m.group(1)) if m else -1
        got = {}
        for l in b:
            if l.startswith("VROW "):
                got[l.split()[1]] = got.get(l.split()[1], 0) + 1
        for pid, n in want.items():
            if got.get(pid, 0) != n:
                return f"{b[0].split()[2]}: part {pid} has {got.get(pid, 0)} VROW line(s) for rows={n}"
        for pid in got:
            if pid not in want:
                return f"{b[0].split()[2]}: VROW for a part with no VPART: {pid}"
    return None


def freshcheck(lines):
    """V1-15: in every screen dump, each platform with a VPLAT has exactly one VFRESHCHECK, and its values agree."""
    blocks = screen_blocks(lines)
    if not blocks:
        return "no screen dump"
    for b in blocks:
        plat = {}
        for l in b:
            if l.startswith("VPLAT "):
                plat[l.split()[1]] = dict(x.split("=", 1) for x in l.split()[2:] if "=" in x)
        checks = {}
        for l in b:
            if l.startswith("VFRESHCHECK "):
                q = l.split()[1]
                if q in checks:
                    return "two VFRESHCHECK lines for " + q
                if q not in plat:
                    return "VFRESHCHECK with no VPLAT: " + l
                words = l.split()[2:]
                if any("=" not in x for x in words):
                    return "a VFRESHCHECK word with no '=': " + l
                checks[q] = dict(x.split("=", 1) for x in words)
        for q, p in plat.items():
            if q not in checks:
                return f"{b[0].split()[2]}: no VFRESHCHECK for {q}"
            got = checks[q]
            for k in ("run", "api", "mutation"):
                want, v = p.get(k), got.get(k)
                if want in ("fresh", "stale") and v != want:
                    return f"{q} {k}={v} for VPLAT {k}={want}"
                if want in ("missing", "unreadable") and v != "-":
                    return f"{q} {k}={v} for VPLAT {k}={want}"
    return None


def one(tid, t, store):
    f = fixture(t["case"])
    touched = []
    try:
        for act in t.get("pre", []):
            touched += act(f)
    except EditFailed as e:
        store[tid] = []
        return f"edit failed: {e}"
    before = snapshot(f)
    lines, more, err = run_viewer(f, {**t, "id": tid})
    touched += more
    store[tid] = lines
    os.makedirs(os.path.join(BUILD, "verify-out"), exist_ok=True)
    open(os.path.join(BUILD, "verify-out", tid + ".txt"), "w", encoding="utf-8").write("\n".join(lines) + "\n")
    if err:
        return err
    bad = compare(f, t.get("expect", tid), lines)
    if bad:
        return bad
    bad = row_counts(lines)
    if bad:
        return bad
    if t.get("same_work"):
        work = [l for l in lines if l.startswith("VWORK ")]
        if len(work) != 2 or work[0] != work[1]:
            return "the second VWORK differs from the first: " + " | ".join(work)
    # V1-18: the viewer wrote nothing
    edited = {rel for kind, rel in touched if kind == "repo"}
    listed, why = git_status(f["repo"])
    if why:
        return why
    changed = [p for p in listed if p not in edited]
    if changed:
        return "the fixture repository changed: " + ", ".join(changed[:5])
    if f["open"] != f["repo"]:
        changed, why = git_status(f["open"])
        if why:
            return why
        if changed:
            return "the opened worktree changed: " + ", ".join(changed[:5])
    after = snapshot(f)
    edited_abs = {p for kind, p in touched if kind != "repo"}
    for p, m in before.items():
        if p in edited_abs:
            continue
        if after.get(p) != m:
            return "a record or result file changed: " + os.path.relpath(p, OUT)
    for p in after:
        if p not in before and p not in edited_abs:
            return "a file appeared: " + os.path.relpath(p, OUT)
    return None


# --- ui (03 11.2): the scenarios VBOARD, VPART, VLEGEND, VKEYS, VSTALE, VRACE ------------------------------------

def add_survivors(name, method, n):
    """Adds n survived mutants of `method` to the record `name` of the fixture run-verify made under build/ (copies of
    the method's first survivor, each on its own line after it); refused for any record outside the test's folder."""
    def go(f):
        p = os.path.join(f["verify"], f["key"], name)
        inside_out(p)
        doc = json.load(open(p, encoding="utf-8"))
        first = next(m for m in doc["mutants"] if m["status"] == "survived" and m["owner"] == {"kind": "method", "name": method})
        for k in range(1, n + 1):
            doc["mutants"].append(dict(first, id=hashlib.sha1(f"{first['id']}:{k}".encode()).hexdigest(),
                                       line=first["line"] + k, endLine=first["line"] + k))
        with open(p, "w", encoding="utf-8") as h:
            h.write(json.dumps(doc, ensure_ascii=False, indent=2) + "\n")
        return [("abs", p)]
    return go


def overwrite_record(name, text):
    def go(f):
        p = os.path.join(f["verify"], f["key"], name)
        with open(p, "w", encoding="utf-8") as h:
            h.write(text)
        return [("abs", p)]
    return go


def drop_tags(f):
    cfg = json.load(open(f["scenario"], encoding="utf-8"))
    cfg.get("VERIFY", {}).pop("tags", None)
    json.dump(cfg, open(f["scenario"], "w", encoding="utf-8"), ensure_ascii=False, indent=2)
    return []


def set_verify(**kv):
    """Changes keys of the VERIFY block of the fixture's scenarios.json."""
    def go(f):
        cfg = json.load(open(f["scenario"], encoding="utf-8"))
        cfg.setdefault("VERIFY", {}).update(kv)
        json.dump(cfg, open(f["scenario"], "w", encoding="utf-8"), ensure_ascii=False, indent=2)
        return []
    return go


STALE_FILE = "web/src/viewmodels/RegisterViewModel.ts"
SPEC_FILE = "docs/screens/json/register.spec.json"

SETTINGS_SPEC = "docs/screens/json/settings.spec.json"
# 09 V2-27 and V2-28: settings › onSave with person-written text; edits in the made fixture only
LONG_DESC = "\n".join(["入力を確かめてから保存する。", "**保存に失敗したら**通知を出す。", "通知は次の保存で消す。",
                       "`dirty` が偽なら何もしない。", "保存中は二度送らない。", "保存の後は前の画面へ戻る。",
                       "戻る前に通知を消す。", "この行は 6 行目より後にある。"])

# 09 V2-29: a screen test's cases with a description in its five shapes; edits in the made fixture only
UI_TEST = "tests/screens/register/register.test.json"
# VCHAIN (09 V2-35): the related file B's branch removes (its layout), and the one added to A (its texts file: in the
# chain once tracked)
CHAIN_GONE = "docs/screens/layouts/register.json"
CHAIN_ADD = "docs/screens/json/register.texts.yaml"
# and the one added while the list shows settings (VCHAIN.preview) with register open
CHAIN_PREVIEW = "docs/screens/json/settings.texts.yaml"
# then a diff tab: A's layout gets a line (a hunk), and one more file is added and staged
CHAIN_EDIT = "docs/screens/layouts/register.json"
CHAIN_DIFF = "docs/screens/json/register.notes.yaml"

# 09 V2-37 (11 5m): keys.json with the fps layout, and one session's AI edits on the day 2026-12-02: two before 12:00
# (JST) and two after, the last a generated file (its row in the agent's folded group). Both are written beside the
# fixture (under OUT, made again with it), never in the repository
ATTN = os.path.join(OUT, "attn")
ATTN_KEYS = os.path.join(ATTN, "keys.json")
ATTN_TRANSCRIPTS = os.path.join(ATTN, "transcripts")
ATTN_SESSION = "0a77e000-0000-4000-8000-000000000037"
ATTN_EDITS = (("01:00", "web/src/helpers/PasswordStrength.ts"), ("02:00", SPEC_FILE), ("04:00", STALE_FILE), ("05:00", WEB_GEN))
ATTN_ARGS = ["--keys", ATTN_KEYS, "--transcripts-dir", ATTN_TRANSCRIPTS, "--day", "2026-12-02"]


def attn_files(f):
    """keys.json (fps) and the session's transcript in the folder the viewer reads for the fixture's repository; each
    edit adds the file's first line at its top"""
    folder = os.path.join(ATTN_TRANSCRIPTS, "".join(c if (c.isascii() and c.isalnum()) else "-" for c in f["repo"]))
    inside_out(ATTN, folder)
    os.makedirs(folder, exist_ok=True)
    with open(ATTN_KEYS, "w", encoding="utf-8") as h:
        h.write(json.dumps({"format": "jui-codeview-keys", "version": 1, "preset": "fps"}) + "\n")
    lines = [{"type": "custom-title", "customTitle": "fixture edits", "sessionId": ATTN_SESSION}]
    for hm, rel in ATTN_EDITS:
        path = os.path.join(f["repo"], rel)
        first = open(path, encoding="utf-8").readline().rstrip("\n")
        lines.append({"type": "assistant", "sessionId": ATTN_SESSION, "timestamp": f"2026-12-02T{hm}:00.000Z",
                      "toolUseResult": {"filePath": path, "type": "update",
                                        "structuredPatch": [{"oldStart": 1, "oldLines": 0, "newStart": 1, "newLines": 1,
                                                             "lines": ["+" + first]}]}})
    t = os.path.join(folder, ATTN_SESSION + ".jsonl")
    with open(t, "w", encoding="utf-8") as h:
        h.write("".join(json.dumps(l, ensure_ascii=False, separators=(",", ":")) + "\n" for l in lines))
    return [("abs", ATTN_KEYS), ("abs", t)]


def attn_branch(f):
    """A branch with one commit the open checkout does not have (V2-37, 11 5m): a change waiting for review in the left
    list, its tip at the fixture's commit time (2026-12-02 00:00 UTC). Made on the branch and back: the open checkout's
    files are as they were"""
    repo = f["repo"]
    def git(*a):
        return fx_git(repo, *a, check=True, capture_output=True, text=True).stdout
    head = git("rev-parse", "--abbrev-ref", "HEAD").strip()
    git("checkout", "-q", "-B", "attn-review")
    rel = "web/src/helpers/PasswordStrength.ts"
    with open(os.path.join(repo, rel), "a", encoding="utf-8") as h:
        h.write("// a change on a branch, waiting for review\n")
    git("add", rel)
    git("commit", "-q", "-m", "a change waiting for review")
    git("checkout", "-q", head)
    return []


def fail_test(name, method, branch):
    """The test of `method`'s branch (its own row, no "also") in the run record `name` of the fixture run-verify made
    under build/ fails: a second red part on the board for V2-37 (11 5m)"""
    def go(f):
        p = os.path.join(f["verify"], f["key"], name)
        inside_out(p)
        doc = json.load(open(p, encoding="utf-8"))
        t = next(t for t in doc["tests"] if t["method"] == method and t["branch"] == branch and t["also"] is None)
        t["status"], t["failure"] = "failed", {"message": "expected 'ok' to be 'error'"}
        with open(p, "w", encoding="utf-8") as h:
            h.write(json.dumps(doc, ensure_ascii=False, indent=2) + "\n")
        return [("abs", p)]
    return go

# 09 V2-36: the keys.json VMAP reads (written by ui_run before the launch; build/verify-out is the tool's own); VFREE
# (V2-42) reads the same
VMAP_KEYS = os.path.join(BUILD, "verify-out", "keys-vmap.json")
CLASSIC_KEYS = os.path.join(BUILD, "verify-out", "keys-classic.json")     # 09 V2-46: keys.json with the preset classic only
# 09 V2-46: with the preset vim, emacs or wordstar only (03 15.11, 15.12)
LAYOUT_KEYS = {p: os.path.join(BUILD, "verify-out", f"keys-{p}.json") for p in ("vim", "emacs", "wordstar")}

# 09 V2-39 (03 15.3): VFILES runs with the fps layout from this keys file (written before the run, outside the
# fixture), and three files of the made fixture edited, so the changes list has git rows
VFILES_KEYS = os.path.join(BUILD, "verify-out", "keys-vfiles", "fps.json")


def write_vfiles_keys(f):
    """the fps keys file for VFILES (build/verify-out, not the fixture: nothing for ui_run's checks)"""
    os.makedirs(os.path.dirname(VFILES_KEYS), exist_ok=True)
    with open(VFILES_KEYS, "w", encoding="utf-8") as h:
        h.write(json.dumps({"format": "jui-codeview-keys", "version": 1, "preset": "fps"}) + "\n")
    return []


# 09 V2-39 (I3e, 03 15.3): VFILES-agents, a run of VFILES's agents scene only (V_AGENTS), with one session's transcripts
# beside the fixture (under OUT, made again with it; never in the repository) on the day 2026-12-02: its own agent (main)
# and a sub-agent both write web/vitest.config.mjs, and one more file each, the file both wrote the later of each one's
# two; the sub-agent's edits the later (its part is above main's in the changes list). The run also adds a line at
# the end of web/vitest.config.mjs, not committed (I3g: that file's git row too, below the agents' parts)
AGENTS = os.path.join(OUT, "agents")
AGENTS_TRANSCRIPTS = os.path.join(AGENTS, "transcripts")
AGENTS_SESSION = "0a77e000-0000-4000-8000-000000000039"
AGENTS_SUB = "a39"
AGENTS_EDITS = {"main": (("01:00", ".gitignore"), ("02:00", "web/vitest.config.mjs")),
                AGENTS_SUB: (("03:00", "web/package.json"), ("04:00", "web/vitest.config.mjs"))}
AGENTS_ARGS = ["--keys", VFILES_KEYS, "--transcripts-dir", AGENTS_TRANSCRIPTS, "--day", "2026-12-02"]


def agents_files(f):
    """the session's transcript (main) and its sub-agent's, in the folder the viewer reads for the fixture's repository;
    each edit adds the file's first line at its top"""
    folder = os.path.join(AGENTS_TRANSCRIPTS, "".join(c if (c.isascii() and c.isalnum()) else "-" for c in f["repo"]))
    inside_out(AGENTS, folder)
    written = []
    for agent, edits in AGENTS_EDITS.items():
        lines = [{"type": "custom-title", "customTitle": "two agents", "sessionId": AGENTS_SESSION}] if agent == "main" else []
        for hm, rel in edits:
            path = os.path.join(f["repo"], rel)
            first = open(path, encoding="utf-8").readline().rstrip("\n")
            lines.append({"type": "assistant", "sessionId": AGENTS_SESSION, "timestamp": f"2026-12-02T{hm}:00.000Z",
                          "toolUseResult": {"filePath": path, "type": "update",
                                            "structuredPatch": [{"oldStart": 1, "oldLines": 0, "newStart": 1, "newLines": 1,
                                                                 "lines": ["+" + first]}]}})
        d = folder if agent == "main" else os.path.join(folder, AGENTS_SESSION, "subagents")
        os.makedirs(d, exist_ok=True)
        t = os.path.join(d, (AGENTS_SESSION if agent == "main" else "agent-" + agent) + ".jsonl")
        with open(t, "w", encoding="utf-8") as h:
            h.write("".join(json.dumps(l, ensure_ascii=False, separators=(",", ":")) + "\n" for l in lines))
        written.append(("abs", t))
    return written


# one viewer run each: (scenario, fixture case, edits before, environment, extra arguments, STATE actions)
UI_RUNS = {
    "VBOARD": ("VBOARD", "all", [], {}, [], {}),
    "VPART": ("VPART", "all", [], {}, [], {}),
    "VLEGEND": ("VLEGEND", "all", [], {}, [], {}),
    "VKEYS": ("VKEYS", "all", [], {}, [], {}),
    "VSTALE": ("VSTALE", "all", [], {}, ["--assume-frontmost"], {"VSTALE-wait": append_line(STALE_FILE, "\n")}),
    "VRACE": ("VRACE", "all", [], {}, [], {}),
    # 09 V2-33 (11 5j.10-5j.16): the tab strip scrolled sideways, one run per appearance
    "VSTRIP-dark": ("VSTRIP", "all", [], {}, ["--appearance", "dark"], {}),
    "VSTRIP-light": ("VSTRIP", "all", [], {}, ["--appearance", "light"], {}),
    # 09 V2-37 (11 5m): attention.next, one run per appearance (the stills of the band), with a branch waiting for
    # review and onPasswordChanged's first web test failed (the second red part); and the board of case none, where no
    # part is red
    "VATTN-dark": ("VATTN", "all", [attn_branch, attn_files, fail_test("register.web.run.json", "onPasswordChanged", 1)], {},
                   ["--appearance", "dark", *ATTN_ARGS], {}),
    "VATTN-light": ("VATTN", "all", [attn_branch, attn_files, fail_test("register.web.run.json", "onPasswordChanged", 1)], {},
                    ["--appearance", "light", *ATTN_ARGS], {}),
    "VATTN-none": ("VATTN", "none", [attn_files], {"V_SHORT": "1"}, ATTN_ARGS, {}),
    "VGITFAIL": ("VGITFAIL", "all", [], {}, ["--assume-frontmost"], {}),
    # 09 V2-35: A = the fixture repository (--project), B = a worktree of it with one related file removed
    "VCHAIN": ("VCHAIN", "all", [chain_worktree(CHAIN_GONE)], {}, ["--project", lambda f: f["repo"], WT_CHAIN],
               {"VCHAIN-add": add_staged(CHAIN_ADD, "{}\n"), "VCHAIN-preview": add_staged(CHAIN_PREVIEW, "{}\n"),
                "VCHAIN-edit": append_line(CHAIN_EDIT, "\n"), "VCHAIN-diff": add_staged(CHAIN_DIFF, "{}\n")}),
    "VGONE": ("VGONE", "all", [], {}, ["--assume-frontmost"], {
        "VGONE-remove": append_line(SPEC_FILE, "\n"),
        "VGONE-other": append_line(STALE_FILE, "\n"),
        "VGONE-late": append_line(STALE_FILE, "\n"),
        "VGONE-restore": drop_tail(SPEC_FILE, "\n"),
        "VGONE-break": append_line(SPEC_FILE, "{"),
        "VGONE-fix": drop_tail(SPEC_FILE, "{")}),
    "VBOARD-none": ("VBOARD", "none", [], {"V_SHORT": "1"}, [], {}),
    "VPART-none": ("VPART", "none", [], {"V_SHORT": "1"}, [], {}),
    "VBOARD-broken": ("VBOARD", "all", [overwrite_record("register.ios.run.json", "{")], {"V_SHORT": "1"}, [], {}),
    "VBOARD-notags": ("VBOARD", "all", [drop_tags], {"V_SHORT": "1"}, [], {}),
    # 09 V2-20 to V2-23
    "VBOARD-unspec3": ("VBOARD", "unspec3", [], {}, [], {}),
    "VPART-unspec3": ("VPART", "unspec3", [set_verify(method="EmailNormalizer")], {"V_SHORT": "1"}, [], {}),
    "VPART-settings": ("VPART", "none", [set_verify(spec="docs/screens/json/settings.spec.json", method="onSave")], {"V_SHORT": "1", "V_ROWS": "401"}, [], {}),
    "VPART-prose": ("VPART", "none", [set_verify(spec=SETTINGS_SPEC, method="onSave"),
                    edit_file(SETTINGS_SPEC, '"description": "設定を保存する。"', '"description": ' + json.dumps(LONG_DESC, ensure_ascii=False)),
                    edit_file(SETTINGS_SPEC, '"then": {"api.saveSettings": "called", "transition": "back"} }',
                              '"then": {"api.saveSettings": "called", "transition": "back"}, "notes": "**成功したときだけ**前の画面へ戻る（`transition` は `back`）" }'),
                    edit_file(SETTINGS_SPEC, '"note": "オフライン時の再送は別の仕組みで扱う"', '"note": "**オフライン時**の再送は別の仕組みで扱う"'),
                    edit_file(SETTINGS_SPEC, '"reason": "共通処理テストで確かめる"', '"reason": "**共通処理テスト**で`確かめる`"')],
                    {"V_SHORT": "1", "V_ROWS": "401"}, [], {}),
    "VBOARD-home": ("VBOARD", "home", [set_verify(spec="docs/screens/json/home.spec.json")], {"V_SHORT": "1"}, [], {}),
    # 09 V2-26: the two screens of the board placement test (09 §3.2)
    "VBOARD-fanout": ("VBOARD", "fanout", [], {"V_SHORT": "1"}, [], {}),
    "VBOARD-sparse": ("VBOARD", "sparse", [], {"V_SHORT": "1"}, [], {}),
    # 11 5h.1: case rest (register with onClear, a method without a contract); with VERIFY.restScreen, VBOARD only
    # selects the screen and prints VBOARD-rest-screen
    "VBOARD-rest": ("VBOARD", "rest", [set_verify(restScreen="1")], {"V_SHORT": "1"}, [], {}),
    # 11 5k.6, V2-34: VKEYS runs only the right pane's steps (vPanelSteps)
    "VKEYS-panel": ("VKEYS", "rest", [set_verify(panelSteps="1")], {"V_SHORT": "1"}, [], {}),
    "VPART-napp": ("VPART", "napp", [set_verify(method="onPasswordChanged", row="1")], {"V_SHORT": "1", "V_ROWS": "1"}, [], {}),
    "VPART-partial": ("VPART", "partial", [set_verify(method="onPasswordChanged", row="1")], {"V_SHORT": "1", "V_ROWS": "1,2,3"}, [], {}),
    # 03 11.2 T18
    "VKEYMAP": ("VKEYMAP", "all", [], {"V_SHORT": "1"}, [], {}),
    # 09 V2-39
    "VFILES": ("VFILES", "all", [write_vfiles_keys, append_line("web/src/helpers/EmailNormalizer.ts", "// a\n"),
                                 append_line("ios/Sources/VerifyApp/PasswordStrength.swift", "// b\n"),
                                 append_line("web/vitest.config.mjs", "// c\n"), write_file("draft.txt", "draft text 7\n")],
               {}, ["--keys", VFILES_KEYS], {}),
    "VFILES-agents": ("VFILES", "all", [write_vfiles_keys, agents_files, append_line("web/vitest.config.mjs", "// c\n")],
                      {"V_AGENTS": "1"}, AGENTS_ARGS, {}),
    # 09 V2-36 (11 5l): the whole figure, with keys.json's preset fps (board.map is shift+m there)
    "VMAP": ("VMAP", "all", [], {"V_SHORT": "1"}, ["--keys", VMAP_KEYS], {}),
    # 09 V2-38 (I 3.5, 3.6): the key input held, released, the mouse's buttons, ⌥ alone, fps's own repeat
    "VHOLD": ("VHOLD", "all", [], {"V_SHORT": "1"}, [], {}),
    # 09 V2-42 (11 5n): ⌥ held on the board (board.freeLook), with the same keys.json as V2-36 (preset fps only), one
    # run per appearance (the still of the part under the pointer)
    "VFREE-dark": ("VFREE", "all", [], {}, ["--appearance", "dark", "--keys", VMAP_KEYS], {}),
    "VFREE-light": ("VFREE", "all", [], {}, ["--appearance", "light", "--keys", VMAP_KEYS], {}),
    # 09 V2-44 (I10, 03 15.9): the feed of corner notifications without viz, one run per appearance (its still)
    "VFEED-dark": ("VFEED", "all", [], {}, ["--appearance", "dark"], {}),
    "VFEED-light": ("VFEED", "all", [], {}, ["--appearance", "light"], {}),
    # 09 V2-46 (later-c C3): the key list (?) in fps at 1440 x 900 and 1920 x 972, and in classic at 1440 x 900 (a still each)
    "VHELP": ("VHELP", "all", [], {}, ["--appearance", "dark", "--keys", VMAP_KEYS], {}),
    "VHELP-classic": ("VHELP", "all", [], {"VHELP_CLASSIC": "1"}, ["--appearance", "dark", "--keys", CLASSIC_KEYS], {}),
    **{"VHELP-" + p: ("VHELP", "all", [], {}, ["--appearance", "dark", "--keys", k], {}) for p, k in LAYOUT_KEYS.items()},
    "VPART-uidesc": ("VPART", "all", [set_verify(method="register.json"),
        edit_file(UI_TEST, '{ "name": "initial", "steps"', '{ "name": "initial", "description": "最初に開いたとき、メールアドレスの入力欄が見える", "steps"'),
        edit_file(UI_TEST, '{ "name": "valid_input", "steps"', '{ "name": "valid_input", "descriptionFile": "descriptions/valid_input.json", "steps"'),
        edit_file(UI_TEST, '{ "name": "submitting", "steps"', '{ "name": "submitting", "descriptionFile": "descriptions/none.json", "steps"'),
        edit_file(UI_TEST, '{ "name": "created", "steps"', '{ "name": "created", "description": "登録の後に開いたとき", "descriptionFile": "descriptions/created.json", "steps"'),
        edit_file(UI_TEST, '{ "name": "busy", "steps"', '{ "name": "busy", "descriptionFile": "descriptions/busy.json", "steps"'),
        write_file("tests/screens/register/descriptions/valid_input.json", '{ "case_name": "valid_input", "summary": "**パスワード**の`入力欄`が見える" }\n'),
        write_file("tests/screens/register/descriptions/created.json", '{ "case_name": "created", "summary": "登録が終わると、メールアドレスの入力欄が見える" }\n'),
        write_file("tests/screens/register/descriptions/busy.json", '{ "case_name": "busy", "summary": "", "expected_results": ["送信中の表示が出る"] }\n')],
        {"V_SHORT": "1", "V_WINDOW": "900x560", "V_ROWS": "initial,valid_input,submitting,created,busy"}, [], {}),
    # 09 V2-29 (4): 15 survived mutants on onSubmit (the table folds after 10), a double click on its fold line
    "VPART-fold": ("VPART", "all", [add_survivors("register.ios.mutation.json", "onSubmit", 12)], {"V_SHORT": "1", "V_FOLD": "1"}, [], {}),
}


def blocks_of(lines):
    """VDUMP blocks: from "VDUMP begin <tag>" to the next "VDUMP begin"."""
    out, cur = {}, None
    for l in lines:
        if l.startswith("VDUMP begin "):
            cur = []
            out.setdefault(l[len("VDUMP begin "):], cur)
        elif cur is not None:
            cur.append(l)
    return out


def state_fields(lines, tag):
    """The fields of the first "VERIFY <tag>: …" line as a dict (quoted values unquoted)."""
    for l in lines:
        if l.startswith(f"VERIFY {tag}: "):
            return dict((m.group(1), m.group(3) if m.group(3) is not None else m.group(2))
                        for m in re.finditer(r"(\w+)=(?:'([^']*)'|(\S+))", l[len(f"VERIFY {tag}: "):]))
    return None


def ui_subs(f):
    subs = {"<key>": f["key"]}
    for k, v in f.items():
        if k.startswith("hash7."):
            subs[f"<{k}>"] = v
    spec = open(os.path.join(f["repo"], "docs/screens/json/register.spec.json"), encoding="utf-8").read().split("\n")
    in_bc = False
    for i, l in enumerate(spec, 1):
        if '"branchContracts"' in l:
            in_bc = True
        if in_bc and l.strip().startswith('"onSubmit": {'):
            subs["<spec.onSubmit>"] = str(i)
            subs["<spec.onSubmit.4>"] = str(i + 1 + 4)
            subs["<spec.onSubmit.5>"] = str(i + 1 + 5)
            break
    mut = json.load(open(os.path.join(f["verify"], f["key"], "register.ios.mutation.json"), encoding="utf-8"))
    row = next(r for r in mut["rows"] if r.get("method") == "onSubmit" and r.get("branch") == 4)
    m = next(x for x in mut["mutants"] if x["id"] == row["killer"])
    subs["<killer.onSubmit.4>"] = f'{os.path.basename(m["path"])}:{m["line"]}'
    gen = "ios/Tests/Generated/RegisterBranchesTest.swift"
    for i, l in enumerate(open(os.path.join(f["repo"], gen), encoding="utf-8").read().split("\n"), 1):
        if "func test_onSubmit_branch_4(" in l:
            subs["<testloc.onSubmit.4>"] = f"{os.path.basename(gen)}:{i}"
            break
    return subs


def ui_pattern(w, subs):
    out, i = "", 0
    for m in re.finditer(r"<[^<>]+>", w):
        out += re.escape(w[i:m.start()])
        tok = m.group(0)
        if tok in subs:
            out += re.escape(subs[tok])
        elif tok in ("<ms>", "<n>"):
            out += r"-?[0-9]+"
        else:
            out += re.escape(tok)
        i = m.end()
    out += re.escape(w[i:])
    return re.compile(out.replace(re.escape("…"), ".*?"))


def ui_compare(name, lines, subs):
    """An expected file of the ui tests: lines matched in order (whole lines, "…" any text) in the whole output, or
    after "@block <tag>" inside that VDUMP block ("@all" goes back to the whole output, from its start);
    "@count <tag|*> <n> <line>" wants exactly n lines matching <line> in the block (or the whole output)."""
    path = os.path.join(EXPECTED, name + ".txt")
    if not os.path.exists(path):
        return f"no expected file {os.path.relpath(path, TOP)}"
    blocks = blocks_of(lines)
    scope, at, where = lines, 0, "the output"
    for w in open(path, encoding="utf-8").read().split("\n"):
        if not w or w.startswith("#"):
            continue
        if w.startswith("@block "):
            tag = w[len("@block "):]
            if tag not in blocks:
                return f"no VDUMP block {tag}"
            scope, at, where = blocks[tag], 0, "VDUMP block " + tag
            continue
        if w == "@all":
            scope, at, where = lines, 0, "the output"
            continue
        if w.startswith("@count "):
            _, tag, n, rest = w.split(" ", 3)
            within = lines if tag == "*" else blocks.get(tag)
            if within is None:
                return f"no VDUMP block {tag}"
            rx = ui_pattern(rest, subs)
            got = sum(1 for l in within if rx.fullmatch(l))
            if got != int(n):
                return f"{rest}: expected {n} line(s) in {'the output' if tag == '*' else 'VDUMP block ' + tag}, got {got}"
            continue
        rx = ui_pattern(w, subs)
        while at < len(scope) and not rx.fullmatch(scope[at]):
            at += 1
        if at == len(scope):
            return f"{w} (in {where})"
        at += 1
    return None


def wh(v):
    a, b = v.split("x")
    return int(a), int(b)


def check_t4(out):
    s = state_fields(out["VBOARD"], "VBOARD-1-default")
    if not s:
        return "no VERIFY VBOARD-1-default"
    bw, cw = wh(s["board"])[0], wh(s["canvas"])[0]
    if not 0 <= cw - bw <= 3:
        return f"board width {bw} and canvas width {cw}: the difference is not 0-3"
    if not s["offset"].startswith("0,"):
        return "offset " + s["offset"]
    return None


def check_t5(out):
    n, l, h = (state_fields(out["VBOARD"], t) for t in ("VBOARD-9-narrow", "VBOARD-9-L", "VBOARD-9-H"))
    if not (n and l and h):
        return "no VERIFY VBOARD-9-narrow / -L / -H"
    cw = wh(n["canvas"])[0]
    if n["side"] != "0" or wh(n["board"])[0] != 650 or cw >= 650:
        return f"narrow: side={n['side']} board={n['board']} canvas={n['canvas']} (want side=0, board 650 wide, canvas under 650)"
    if abs(int(l["offset"].split(",")[0]) - (650 - cw)) > 1:     # canvas and offset are rounded apart: ±1
        return f"L: offset={l['offset']} (want {650 - cw}±1,…)"
    if h["offset"].split(",")[0] != "0":
        return f"H: offset={h['offset']}"
    return None


def check_t6(out):
    blk = blocks_of(out["VKEYS"]).get("VKEYS-12")
    if blk is None:
        return "no VDUMP block VKEYS-12"
    clear = [DUMP_PART.match(l).group(1) for l in blk if l.startswith("VDUMP part ") and " faded=0 " in l]
    if clear != ["onSubmit", "POST /members"]:
        return "VKEYS-12: faded=0 parts are " + (",".join(clear) or "none")
    return None


def check_t11(out):
    lines = out["VSTALE"]
    built = [l for l in lines if l.startswith("VERIFY built board register ")]
    if len(built) != 2:
        return f"VERIFY built board register: {len(built)} line(s), want 2"
    a, b = state_fields(lines, "VSTALE-before"), state_fields(lines, "VSTALE-after")
    if not (a and b) or a["sel"] != b["sel"]:
        return "the selection changed: " + (a or {}).get("sel", "-") + " -> " + (b or {}).get("sel", "-")
    return None


def check_t12(out):
    lines = out["VRACE"]
    dropped = [i for i, l in enumerate(lines) if l.startswith("VERIFY dropped ")]
    if [lines[i] for i in dropped] != ["VERIFY dropped board|docs/screens/json/register.spec.json"]:
        return "VERIFY dropped: " + " | ".join(lines[i] for i in dropped)
    if any(l.startswith("VERIFY built board") for l in lines[:dropped[0]]):
        return "VERIFY built board before VERIFY dropped"
    return None


def check_v2_24(out):
    """02 8.4.1 on the page: the VGF lines, as tools/fixtures/verify-app-expected/V2-24.txt has them (in order, all)."""
    got = [l for l in out["VGITFAIL"] if l.startswith("VGF ")]
    path = os.path.join(EXPECTED, "V2-24.txt")
    if not os.path.isfile(path):
        return "no expected file " + path
    want = [l for l in open(path, encoding="utf-8").read().split("\n") if l.startswith("VGF ")]
    if got != want:
        for i, (g, w) in enumerate(zip(got + [""] * len(want), want + [""] * len(got))):
            if g != w:
                return f"VGF line {i + 1}: expected {w!r} got {g!r}"
    return None


def check_v2_35(out):
    """03 rail: the VCHAIN lines, as tools/fixtures/verify-app-expected/V2-35.txt has them (in order, all)."""
    got = [l for l in out["VCHAIN"] if l.startswith("VCHAIN ")]
    path = os.path.join(EXPECTED, "V2-35.txt")
    if not os.path.isfile(path):
        return "no expected file " + path
    want = [l for l in open(path, encoding="utf-8").read().split("\n") if l.startswith("VCHAIN ")]
    if got != want:
        for i, (g, w) in enumerate(zip(got + [""] * len(want), want + [""] * len(got))):
            if g != w:
                return f"VCHAIN line {i + 1}: expected {w!r} got {g!r}"
    return None


def check_v2_25(out):
    """03 2.6, the "part is missing" page: the VGONE lines as tools/fixtures/verify-app-expected/V2-25.txt has them
    (in order, all), and no VERIFY timeout. Uses no git."""
    lines = out["VGONE"]
    got = [l for l in lines if l.startswith("VGONE ")]
    path = os.path.join(EXPECTED, "V2-25.txt")
    if not os.path.isfile(path):
        return "no expected file " + path
    want = [l for l in open(path, encoding="utf-8").read().split("\n") if l.startswith("VGONE ")]
    if got != want:
        for i, (g, w) in enumerate(zip(got + [""] * len(want), want + [""] * len(got))):
            if g != w:
                return f"VGONE line {i + 1}: expected {w!r} got {g!r}"
    if any(l.startswith("VERIFY timeout") for l in lines):
        return "VERIFY timeout"
    return None

# 11 5g.13 / 09 V2-26: the board placement. The three runs and the boards and states each must dump.
V2_26_RUNS = (("VBOARD", "register:closed,home:closed,home:open,register#related:vm:onSubmit:closed,"
                         "home#related:screen:closed,home#related:vm:onAppear:open,home#related:vm:onAppear:closed"),
              ("VBOARD-fanout", "fanout:closed"),
              ("VBOARD-sparse", "sparse:closed"))
BOARD_SCREEN = {"VBOARD-fanout": "fanout", "VBOARD-sparse": "sparse"}     # the runs checked against 09 §3.2
BOARD_CHECK = os.path.join(HERE, "board-layout", "check_board_layout.py")
_board_check = []


def board_check():
    """tools/board-layout/check_board_layout.py as a module, loaded from its path once (11 5g.13: this script
    starts no process for it). Bytecode is turned off first, or Python writes the file's own into its folder."""
    if not _board_check:
        import importlib.util
        sys.dont_write_bytecode = True
        spec = importlib.util.spec_from_file_location("check_board_layout", BOARD_CHECK)
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        _board_check.append(mod)
    return _board_check[0]


DUMP_BOARD = re.compile(r"VDUMP board .*\bcolW=(-?\d+) gap=(-?\d+) boardW=(-?\d+) dense=([01])\b")
DUMP_PART = re.compile(r"VDUMP part (.+?) col=\d+ rect=(-?\d+),(-?\d+) (\d+)x(\d+) ")
DUMP_EDGE = re.compile(r"VDUMP edge (.+?) -> (.+) (?:solid|dashed) pts=(.+)")
DUMP_GROUP = re.compile(r"VDUMP group .*\bopen=([01])\b")
DUMP_BAND = re.compile(r"VDUMP band y=(-?\d+) h=(\d+) ")


def board_dumps(lines):
    """The VDUMP blocks in order, as (tag, lines): from "VDUMP begin <tag>" to the next "VDUMP begin"."""
    blocks, cur = [], None
    for l in lines:
        if l.startswith("VDUMP begin "):
            cur = (l[len("VDUMP begin "):], [])
            blocks.append(cur)
        elif cur is not None:
            cur[1].append(l)
    return blocks


def board_match_one(lines):
    """11 5g.13, "the input and the dump": one board dump's VDUMP lines against its three VLAYOUT lines. Returns
    the first difference or None."""
    vl = [l for l in lines if l.startswith("VLAYOUT ")]
    kinds = [l.split(" ", 2)[1] for l in vl]
    if kinds != ["input", "names", "layout"]:
        return "the VLAYOUT lines are " + (" ".join(kinds) or "missing") + ", not input names layout"
    first = next(k for k, l in enumerate(lines) if l.startswith("VLAYOUT "))
    if any(l.startswith("VDUMP ") for l in lines[first:]):
        return "a VDUMP line comes after the VLAYOUT lines (03 10.3: they follow the dump)"
    try:
        inp, names, lay = (json.loads(l.split(" ", 2)[2]) for l in vl)
    except (ValueError, IndexError) as e:
        return "a VLAYOUT line is not JSON: " + str(e)[:100]
    if not isinstance(names, dict) or not all(isinstance(v, str) for v in names.values()):
        return "VLAYOUT names is not an object of strings"
    ids = [p["id"] for p in inp["parts"]]
    for i in ids:
        if i not in names:
            return f"VLAYOUT names has no {i}"
    by_name = {}
    for i in ids:
        if names[i] in by_name:
            return f"two parts are named {names[i]!r}: the dump cannot be matched"
        by_name[names[i]] = i
    near = lambda a, b, d: abs(a - b) <= d + 1e-6
    board = [m for m in map(DUMP_BOARD.match, lines) if m]
    if len(board) != 1:
        return f"{len(board)} VDUMP board lines"
    colW, gap, boardW, dense = (int(x) for x in board[0].groups())
    g = lay["geom"]
    if (g["colW"], g["gap"], g["boardW"]) != (colW, gap, boardW):
        return f"geom colW/gap/boardW {g['colW']}/{g['gap']}/{g['boardW']}, the dump {colW}/{gap}/{boardW}"
    if bool(lay["dense"]) != (dense == 1):
        return f"dense {lay['dense']}, the dump dense={dense}"
    group = [m for m in map(DUMP_GROUP.match, lines) if m]
    if bool(inp["open"]) != bool(group and group[0].group(1) == "1"):
        return f"input open {inp['open']}, the dump " + (f"open={group[0].group(1)}" if group else "has no group line")
    boxes = {b["id"]: b for b in lay["boxes"]}
    heights = {p["id"]: p["h"][1 if lay["dense"] else 0] for p in inp["parts"] if "h" in p}
    seen = set()
    for m in filter(None, map(DUMP_PART.match, lines)):
        name, x, y, w, h = m.group(1), *(int(v) for v in m.groups()[1:])
        i = by_name.get(name)
        if i is None or i not in boxes:
            return f"part {name!r} is in the dump but " + ("not in the input" if i is None else "has no box")
        seen.add(i)
        b = boxes[i]
        if i in heights and not near(heights[i], h, 0.5):
            return f"part {name!r}: input height {heights[i]}, the dump {h}"
        if not all(near(b[k], v, 0.5) for k, v in (("x", x), ("y", y), ("w", w), ("h", h))):
            return f"part {name!r}: box {b['x']},{b['y']} {b['w']}x{b['h']}, the dump {x},{y} {w}x{h}"
    for i in boxes:
        if i != "c1_rest" and i not in seen:
            return f"the box {i} has no VDUMP part line"
    dumped = {}
    for l in lines:
        if l.startswith("VDUMP edge "):
            m = DUMP_EDGE.fullmatch(l)
            if not m:
                return "a VDUMP edge line without pts: " + l[:120]
            if m.group(3) == "-":
                return "pts=- on " + l[:120]
            try:
                pts = [tuple(float(v) for v in p.split(",")) for p in m.group(3).split(" ")]
            except ValueError:
                return "pts not read: " + l[:120]
            if any(len(p) != 2 for p in pts):
                return "a point in pts is not two numbers: " + l[:120]
            dumped.setdefault((m.group(1), m.group(2)), []).append(pts)
    n_dumped = sum(len(v) for v in dumped.values())
    if n_dumped != len(lay["edges"]):
        return f"{n_dumped} VDUMP edge lines, {len(lay['edges'])} edges in the layout"
    if (inp["open"] or not any(p.get("rest") for p in inp["parts"])) and n_dumped != len(inp["edges"]):
        return f"{n_dumped} VDUMP edge lines, {len(inp['edges'])} edges in the input"
    for e in lay["edges"]:
        key = (names.get(e["from"], e["from"]), names.get(e["to"], e["to"]))
        if not dumped.get(key):
            return f"the line {key[0]} -> {key[1]} is not in the dump"
        pts = dumped[key].pop(0)
        want = [tuple(p) for p in e["points"]]
        if len(pts) != len(want) or not all(near(a, b, 0.01) for p, q in zip(pts, want) for a, b in zip(p, q)):
            return f"the line {key[0]} -> {key[1]}: points {want}, the dump {pts}"
    band = [m for m in map(DUMP_BAND.match, lines) if m]
    if (lay["band"] is None) != (not band):
        return "the band is " + ("in the dump only" if band else "in the layout only")
    if band:
        y, h = (int(v) for v in band[0].groups())
        if not (near(lay["band"]["y"], y, 0.5) and near(lay["band"]["h"], h, 0.5)):
            return f"band y/h {lay['band']['y']}/{lay['band']['h']}, the dump {y}/{h}"
    return None


# 09 §3.2: the boards of the screens fanout and sparse, closed, as the viewer's model makes them (part ids; lines
# as (from, to)). V2-26 turns red when the model no longer makes them so (a skipping line or a fan of lines gone).
FANOUT_APIS = ["api:GET:/fanout/" + n for n in ("alpha", "beta", "gamma", "delta", "epsilon")]
SPARSE_VMS = ["vm:" + n for n in ("onOpen", "onSelect", "onPing", "onSort", "onShare", "onClose")]
SPARSE_APIS = ["api:GET:/sparse/list", "api:GET:/sparse/ping"]
BOARD_SHAPES = {
    "fanout": ({"screen", "vm:onLoad", "repo:FanoutRepository", *FANOUT_APIS, "app:ApiClient"},
               {("screen", "vm:onLoad"), ("vm:onLoad", "repo:FanoutRepository"),
                *(("repo:FanoutRepository", a) for a in FANOUT_APIS), *((a, "app:ApiClient") for a in FANOUT_APIS)}),
    "sparse": ({"screen", *SPARSE_VMS, "uc:SparseListUseCase", "uc:SparseShareUseCase", "repo:SparseRepository",
                *SPARSE_APIS, "app:ApiClient"},
               {*(("screen", v) for v in SPARSE_VMS), ("vm:onOpen", "uc:SparseListUseCase"),
                ("vm:onPing", "api:GET:/sparse/ping"), ("vm:onShare", "uc:SparseShareUseCase"),
                ("uc:SparseListUseCase", "repo:SparseRepository"), *(("repo:SparseRepository", a) for a in SPARSE_APIS),
                *((a, "app:ApiClient") for a in SPARSE_APIS)}),
}


def board_shape(lines, screen):
    """09 §3.2: every closed VLAYOUT input of the run has exactly the parts and the lines of the list."""
    want_parts, want_edges = BOARD_SHAPES[screen]
    for l in lines:
        if l.startswith("VLAYOUT input "):
            inp = json.loads(l[len("VLAYOUT input "):])
            if inp["open"]:
                continue
            parts = {p["id"] for p in inp["parts"]}
            edges = {(e["from"], e["to"]) for e in inp["edges"]}
            if parts != want_parts:
                return f"{screen}: parts {sorted(parts ^ want_parts)} differ from 09 3.2"
            if edges != want_edges or len(inp["edges"]) != len(want_edges):
                return f"{screen}: lines {sorted(edges ^ want_edges)} differ from 09 3.2 ({len(inp['edges'])} lines)"
    return None


def board_match(lines, screen=None):
    """Every board dump of a run (a block with a VDUMP board line) against its VLAYOUT lines: at least one, as many
    as the VLAYOUT input lines of the run; then, for fanout and sparse, the closed inputs against 09 §3.2."""
    dumps = [(tag, block) for tag, block in board_dumps(lines) if any(l.startswith("VDUMP board ") for l in block)]
    if not dumps:
        return "no board dump (no VDUMP board line)"
    n_in = sum(l.startswith("VLAYOUT input ") for l in lines)
    if n_in != len(dumps):
        return f"{len(dumps)} board dumps, {n_in} VLAYOUT input lines"
    for tag, block in dumps:
        try:
            bad = board_match_one(block)
        except (KeyError, TypeError, ValueError, IndexError) as e:
            bad = f"the VLAYOUT lines cannot be read ({type(e).__name__}: {str(e)[:80]})"
        if bad:
            return f"{tag}: {bad}"
    if screen:
        try:
            return board_shape(lines, screen)
        except (KeyError, TypeError, ValueError, IndexError) as e:
            return f"{screen}: the VLAYOUT input cannot be read ({type(e).__name__})"
    return None


def check_v2_26(out):
    """11 5g.13: each run's output through check_board_layout.from_dump with its boards and states, then the
    input and the dump matched. Starts no process."""
    mod = board_check()
    for rid, expect in V2_26_RUNS:
        path = os.path.join(BUILD, "verify-out", "ui-" + rid + ".txt")
        fails = mod.from_dump(path, expect, out=None)
        if fails:
            return f"{rid}: {fails[0]}"
        bad = board_match(out[rid], BOARD_SCREEN.get(rid))
        if bad:
            return f"{rid}: {bad}"
    return None


# 09 V2-29: the selected row's result under the row (03 6.8)
UNDER = re.compile(r"VDUMP under (.+?) kind=(\S+) top=(-?\d+) row=(\d+) block=(\d+) next=(-?\d+|-) x=(\d+) w=(\d+) text='(.*)'$")
SIDE = re.compile(r"VDUMP side text='(.*)'$")
# the heads of 6.6's numbered items (VText.mutationHead … specHead); change them together with VText
HEADS = {"ミューテーション": 2, "バグを入れた結果": 3, "ミューテーションの実行": 4, "最新の実行": 5,
         "4 項目": 6, "除外理由": 7, "alsoStatuses": 8, "spec の該当箇所": 9}
LEFT = [5, 3, 2, 6, 7, 8]   # 03 6.8 2: the order on the left; 4 and 9 are not there
NOT_ROWS = {"unspec", "mutant", "noise", "caller"}   # kinds whose under is not a row's (vrow)
ROW = re.compile(r"VDUMP row (.+?) kind=")
SELECT_PART = re.compile(r"VERIFY select part median=\d+\.\d ms max=\d+\.\d ms n=(\d+)$")
V2_29_RUNS = ["VPART", "VPART-uidesc", "VPART-settings", "VPART-partial", "VPART-napp", "VPART-unspec3", "VPART-fold", "VKEYS"]
STATE_OF = {"VPART-1": "VPART-1-method"}   # a dump whose state line has another name (03 10.2 VPART 1)
# the dumps that print a state line (STATE_OF's name, else their own): without it, red (not skipped)
NEEDS_STATE = re.compile(r"VPART-1|VPART-[4-9]c?|VPART-row-.+|VPART-click2?|VPART-fold[12]|VPART-dblhead0?|VKEYS-5|VKEYS-5[kjrn]")
TITLE = re.compile(r"VDUMP title text='(.*?)' font=")


def v2_29_items(s):
    """The strings of a dumped text: split at |, the character after a \\ taken as it is, \\n a line break."""
    if s == "":
        return []
    out, cur, i = [], [], 0
    while i < len(s):
        ch = s[i]
        if ch == "\\" and i + 1 < len(s):
            cur.append("\n" if s[i + 1] == "n" else s[i + 1])
            i += 2
        elif ch == "|":
            out.append("".join(cur))
            cur = []
            i += 1
        else:
            cur.append(ch)
            i += 1
    out.append("".join(cur))
    return out


def v2_29_parts(xs):
    """The strings cut at 6.6's heads: {number: strings (the head first)} and the numbers in order; 0 before the first head."""
    by, order, n = {0: []}, [], 0
    for x in xs:
        if x in HEADS:
            n = HEADS[x]
            order.append(n)
            by[n] = []
        by[n].append(x)
    return by, order


def v2_29_subseq(a, b):
    """a's strings are in b in the same order (others may come between)."""
    it = iter(b)
    return all(any(x == y for y in it) for x in a)


def v2_29_sel_row(blk, lines, tag):
    """The row title in the sel of the state line of `tag` (<part name>/<row title>, read up to " lit=" as both may have
    spaces; the part name, which may have a / as in POST /members, is the block's VDUMP title)."""
    m = next((re.search(r" sel=(.*?) lit=", l) for l in lines if l.startswith(f"VERIFY {tag}: ")), None)
    sel, names = m.group(1) if m else "", [m.group(1) for m in map(TITLE.match, blk) if m]
    return sel[len(names[0]) + 1:] if names and sel.startswith(names[0] + "/") else sel.partition("/")[2]


def v2_29_sel(lines, tag):
    """The whole sel of the state line of `tag` (read up to " lit=": a row's title may have spaces); None without the line."""
    return next((m.group(1) for m in (re.search(r" sel=(.*?) lit=", l) for l in lines if l.startswith(f"VERIFY {tag}: ")) if m), None)


def v2_29_under(blk):
    us = [l for l in blk if l.startswith("VDUMP under ")]
    return UNDER.match(us[0]) if len(us) == 1 else None


def v2_29_key_shown(top, row, block, off, h):
    """03 6.8 4 (A 2.6): after a key, the row and its result on the screen, or, taller than 6 tenths of it, the row's top 12 pt from the top."""
    return (top >= off - 1 and top + row + block <= off + h + 1) or (row + block > 0.6 * h and abs(top - off - 12) <= 2)


def check_v2_29(out):
    # 1: the dumps' shape, and the left against the rail item by item
    for rid in V2_29_RUNS:
        lines = out.get(rid)
        if lines is None:
            return f"{rid}: no output"
        for tag, blk in blocks_of(lines).items():
            if NEEDS_STATE.fullmatch(tag) and state_fields(lines, STATE_OF.get(tag, tag)) is None:
                return f"{rid}: {tag}: no state line VERIFY {STATE_OF.get(tag, tag)}: (the dump prints one)"
            if not any(l.startswith("VDUMP head ") for l in blk):
                continue
            us = [l for l in blk if l.startswith("VDUMP under ")]
            ss = [l for l in blk if l.startswith("VDUMP side ")]
            if len(us) != 1 or len(ss) != 1:
                return f"{rid}: {tag}: {len(us)} VDUMP under and {len(ss)} VDUMP side lines, want 1 each"
            if us[0] == "VDUMP under -":
                st = state_fields(lines, STATE_OF.get(tag, tag))
                rows = {m.group(1) for m in map(ROW.match, blk) if m}
                if st and st.get("page") == "part" and (sr := v2_29_sel_row(blk, lines, STATE_OF.get(tag, tag))) in rows:
                    return f"{rid}: {tag}: row {sr} is selected and nothing is under it"
                continue
            m, ms = UNDER.match(us[0]), SIDE.match(ss[0])
            if not m:
                return f"{rid}: {tag}: not the VDUMP under form: {us[0]}"
            if not ms:
                return f"{rid}: {tag}: not the VDUMP side form: {ss[0]}"
            title, kind, top, row, block, nxt, _, _, text = m.groups()
            top, row, block = int(top), int(row), int(block)
            if block <= 0:
                return f"{rid}: {tag}: block={block}"
            if nxt != "-" and abs(int(nxt) - (top + row + block)) > 2:
                return f"{rid}: {tag}: the next row is not below the result (top={top} row={row} block={block} next={nxt})"
            ui = v2_29_items(text)
            u, uo = v2_29_parts(ui)
            s, so = v2_29_parts(v2_29_items(ms.group(1)))
            if [n for n in uo if n] != [n for n in LEFT if n in so]:
                return f"{rid}: {tag}: the items on the left are {[n for n in uo if n]}, the rail's in the left's order {[n for n in LEFT if n in so]}"
            for n in uo:
                if n and u[n] != s.get(n):
                    return f"{rid}: {tag}: item {n} differs from the rail: {u[n]} / {s.get(n)}"
            if kind == "uiCase":
                if not (len(u[0]) == 2 and u[0][0] == "説明" and u[0][1]):
                    return f"{rid}: {tag}: the description pair is {u[0]}"
                if len(s[0]) >= 3 and u[0][1] != s[0][-1]:
                    return f"{rid}: {tag}: the description {u[0][1]!r} is not the rail's notes {s[0][-1]!r}"
            elif not v2_29_subseq(u[0], s[0][1:]):
                return f"{rid}: {tag}: the text before the first item {u[0]} is not the rail's {s[0][1:]}"
            if not ui:
                return f"{rid}: {tag}: the result has no text"
            if kind not in NOT_ROWS:
                st = state_fields(lines, STATE_OF.get(tag, tag))
                if st and st.get("page") == "part" and (sr := v2_29_sel_row(blk, lines, STATE_OF.get(tag, tag))) != title:
                    return f"{rid}: {tag}: the result is under {title}, the selected row is {sr}"
    # 2: a key: the row and its result on the screen, or the row's top 12 pt from the top
    lines, blocks = out["VKEYS"], blocks_of(out["VKEYS"])
    st, m = state_fields(lines, "VKEYS-5"), v2_29_under(blocks.get("VKEYS-5", []))
    if not st:
        return "VKEYS: VKEYS-5: no state line"
    if not m:
        return "VKEYS: VKEYS-5: nothing under the row j selected"
    top, row, block = int(m.group(3)), int(m.group(4)), int(m.group(5))
    off, h = int(st["offset"].split(",")[1]), wh(st["canvas"])[1]
    if st["selVisible"] != "1":
        return f"VKEYS: VKEYS-5: selVisible={st['selVisible']}"
    if not v2_29_key_shown(top, row, block, off, h):
        return f"VKEYS: VKEYS-5: the row and its result are not shown (top={top} row={row} block={block} offset={off} canvas height={h})"
    # 2b: k onto row 4 from row 5, row 4's top H - 80 below the top: before, the row is on the screen and its result is not
    p, st, m = state_fields(lines, "VKEYS-5kpos"), state_fields(lines, "VKEYS-5k"), v2_29_under(blocks.get("VKEYS-5k", []))
    if not p or not st or not m:
        return "VKEYS: VKEYS-5k: no VKEYS-5kpos line, no state line or nothing under the row"
    if st["sel"] != "onSubmit/4" or m.group(1) != "4":
        return f"VKEYS: VKEYS-5k: sel={st['sel']}, under {m.group(1)}; want onSubmit/4 and 4"
    before = int(p["before"])
    top, row, block = int(m.group(3)), int(m.group(4)), int(m.group(5))
    off, h = int(st["offset"].split(",")[1]), wh(st["canvas"])[1]
    if not (0 <= before and before + row <= h < before + row + block):
        return f"VKEYS: VKEYS-5k: the premise broke (before={before} row={row} block={block} canvas height={h}; the row on the screen and its result not)"
    if not v2_29_key_shown(top, row, block, off, h):
        return f"VKEYS: VKEYS-5k: the row and its result are not shown (top={top} row={row} block={block} offset={off} canvas height={h})"
    after, want = int(p["after"]), 12 if row + block > 0.6 * h else round(0.3 * h)
    if abs(after - want) > 2:
        return f"VKEYS: VKEYS-5k: after={after}, want {want} (row {row} + result {block} against 6 tenths of {h}: the top 3 tenths down, or 12 pt when taller)"
    # 2d: j on the last item (the selection stays), its row on the screen and its result not: the row alone is shown, so nothing moves
    p, st, m = state_fields(lines, "VKEYS-5jpos"), state_fields(lines, "VKEYS-5j"), v2_29_under(blocks.get("VKEYS-5j", []))
    if not p or not st or not m:
        return "VKEYS: VKEYS-5j: no VKEYS-5jpos line, no state line or nothing under the row"
    se, sj = v2_29_sel(lines, "VKEYS-5end"), v2_29_sel(lines, "VKEYS-5j")
    if se is None or se != sj:
        return f"VKEYS: VKEYS-5j: the premise broke (sel={sj}, right after End {se}; j leaves the selection where End put it)"
    before, after = int(p["before"]), int(p["after"])
    row, block, h = int(m.group(4)), int(m.group(5)), wh(st["canvas"])[1]
    if not (8 <= before and before + row <= h - 8 < before + row + block):
        return f"VKEYS: VKEYS-5j: the premise broke (before={before} row={row} block={block} canvas height={h}; the row 8 pt inside the screen and its result not)"
    if abs(after - before) > 1:
        return f"VKEYS: VKEYS-5j: the page moved (before={before} after={after}); a key that leaves the selection does not scroll while its row is on the screen"
    # 2e: n with a term only the selected row has (the selection stays): row 4 above the screen with its result on it, the
    # page does not move (5r); row 1 and its result above it, the row alone is shown, its top 3 tenths down (or 12 pt) (5n)
    for tag, title in (("VKEYS-5r", "4"), ("VKEYS-5n", "1")):
        p, st, m = state_fields(lines, tag + "pos"), state_fields(lines, tag), v2_29_under(blocks.get(tag, []))
        if not p or not st or not m:
            return f"VKEYS: {tag}: no {tag}pos line, no state line or nothing under the row"
        if st["sel"] != "onSubmit/" + title or m.group(1) != title:
            return f"VKEYS: {tag}: sel={st['sel']}, under {m.group(1)}; want onSubmit/{title} and {title}"
        before, after = int(p["before"]), int(p["after"])
        row, block, h = int(m.group(4)), int(m.group(5)), wh(st["canvas"])[1]
        if tag == "VKEYS-5r":
            if not (before + row < 0 < before + row + block):
                return f"VKEYS: {tag}: the premise broke (before={before} row={row} block={block}; the row above the screen and its result on it)"
            if abs(after - before) > 1:
                return f"VKEYS: {tag}: the page moved (before={before} after={after}); a key that leaves the selection does not scroll while its result is on the screen"
        else:
            if not before + row + block < 0:
                return f"VKEYS: {tag}: the premise broke (before={before} row={row} block={block}; the row and its result above the screen)"
            if not row <= 0.6 * h < row + block:
                return (f"VKEYS: {tag}: the premise broke (row={row} block={block} canvas height={h}; the row within 6 tenths of the "
                        f"screen and the row with its result over it, so the row alone and the whole scroll to different places)")
            want = 12 if row > 0.6 * h else round(0.3 * h)
            if abs(after - want) > 2:
                return f"VKEYS: {tag}: after={after}, want {want} (nothing of the row and its result on the screen: the row alone, its top 3 tenths down)"
    # 2c: P-23's line is there, from a part detail, with some selections timed
    sp = [l for l in lines if l.startswith("VERIFY select part")]
    m = SELECT_PART.match(sp[0]) if len(sp) == 1 else None
    if not m or int(m.group(1)) == 0:
        return f"VKEYS: the selection time is {sp}; want one VERIFY select part median=N.N ms max=M.M ms n=K line with K > 0 (P-23)"
    # 3: a click keeps the pressed row where it was, then scrolls as far as the result shows
    lines, blocks = out["VPART"], blocks_of(out["VPART"])
    # 3a: row 4 selected, row 5's top 200 below the top, row 5 pressed: row 4's result goes and row 5 stays at 200
    p, st, m, m4 = (state_fields(lines, "VPART-clickpos"), state_fields(lines, "VPART-click"),
                    v2_29_under(blocks.get("VPART-click", [])), v2_29_under(blocks.get("T7-row4", [])))
    if not p or not st or not m or not m4 or m4.group(1) != "4" or m4.group(6) == "-":
        return "VPART: VPART-click: no VPART-clickpos or state line, no result under row 5, or no result and next row under row 4 (T7-row4)"
    if st["sel"] != "onSubmit/5":
        return f"VPART: VPART-click: sel={st['sel']}, want onSubmit/5"
    before, after = int(p["before"]), int(p["after"])
    block4, next4 = int(m4.group(5)), int(m4.group(6))
    row, block, h = int(m.group(4)), int(m.group(5)), wh(st["canvas"])[1]
    if abs(before - 200) > 1 or next4 - 200 < block4 or 200 + row + block > h - 8:
        return (f"VPART: VPART-click: the premise broke (before={before}, want 200; row 5's top {next4} - 200 >= row 4's result {block4}; "
                f"200 + row {row} + result {block} <= canvas height {h} - 8)")
    if abs(after - 200) > 2:
        return f"VPART: VPART-click: the pressed row moved (after={after}, want 200)"
    for pos, tag, sel, scrolls in (("VPART-clickpos2", "VPART-click2", "onSubmit/6", True),):
        p, st, m = state_fields(lines, pos), state_fields(lines, tag), v2_29_under(blocks.get(tag, []))
        if not p or not st:
            return f"VPART: {tag}: no {pos} or state line"
        if not m:
            return f"VPART: {tag}: no result under the row"
        if st["sel"] != sel:
            return f"VPART: {tag}: sel={st['sel']}, want {sel}"
        before, after = int(p["before"]), int(p["after"])
        top, row, block = int(m.group(3)), int(m.group(4)), int(m.group(5))
        h, off, bh = wh(st["canvas"])[1], int(st["offset"].split(",")[1]), wh(st["board"])[1]
        max_off = bh - h
        y1 = top - min(max_off, max(0, top - before))
        fits = y1 + row + block <= h - 8 + 1
        if fits == scrolls:
            return f"VPART: {tag}: the premise broke (fits={fits}; choose the point or the window's height again)"
        if fits:
            if abs(after - y1) > 2:
                return f"VPART: {tag}: the pressed row moved (after={after}, want {y1})"
        else:
            want = max(8, h - 8 - row - block)
            if off >= max_off - 1:
                if not (want - 2 <= after <= y1 + 2):
                    return f"VPART: {tag}: after={after}, want {want}..{y1} (the page's end)"
            elif abs(after - want) > 2:
                return f"VPART: {tag}: not scrolled as far as the result shows (after={after}, want {want})"
    # 3b: Home after T7-mutant (V2-29.txt: VDUMP under -): the mutant row where it was, the next row right under it again
    mm, hp = v2_29_under(blocks.get("T7-mutant", [])), state_fields(lines, "T7-homepos")
    if not mm or not hp or hp.get("next", "-") == "-":
        return "VPART: T7-home: no result in T7-mutant, or no T7-homepos line with a next row"
    top, row = int(mm.group(3)), int(mm.group(4))
    if abs(int(hp["top"]) - top) > 1 or abs(int(hp["next"]) - int(hp["top"]) - row) > 1:
        return f"VPART: T7-home: top={hp['top']} next={hp['next']}, want top={top} and next = top + row {row}"
    # 3c: a double click where nothing is changes nothing (6.8 5)
    a, b = state_fields(lines, "VPART-dblnone0"), state_fields(lines, "VPART-dblnone")
    if not a or not b:
        return "VPART: no VPART-dblnone0 or VPART-dblnone line"
    for k in ("page", "sel", "offset"):
        if a.get(k) != b.get(k):
            return f"VPART: VPART-dblnone: {k}={b.get(k)}, before the clicks {a.get(k)}"
    return None


def check_t1(out):
    """11 5g: in column 1 the method boxes one under another are 14 apart; in columns 2-4 the boxes one under another
    in a column are at least 14 apart (VDUMP part is rounded to integers: 1 either way). The positions themselves are
    V2-T1's and V2-26's."""
    b = blocks_of(out["VBOARD"])
    for tag in ("VBOARD-1", "VBOARD-10"):          # the default window; dense
        parts = []
        for l in b.get(tag, []):
            m = re.match(r"VDUMP part (.+?) col=([0-9]) rect=(-?[0-9]+),(-?[0-9]+) ([0-9]+)x([0-9]+) ", l)
            if m:
                parts.append((m.group(1), int(m.group(2)), int(m.group(4)), int(m.group(6))))
        if not parts:
            return f"{tag}: no VDUMP part lines"
        for col in range(1, 5):
            boxes = sorted((p for p in parts if p[1] == col and (col != 1 or p[3] > 30)), key=lambda p: p[2])
            for up, dn in zip(boxes, boxes[1:]):
                gap = dn[2] - (up[2] + up[3])
                if (col == 1 and abs(gap - 14) > 1) or (col > 1 and gap < 14 - 1):
                    return f"{tag}: {dn[0]} starts {gap} under {up[0]} in column {col} (want {'14' if col == 1 else '14 or more'})"
    return None


def check_t14(out):
    """03 T14: opening the group adds its 4 rows; the boxes of columns 0-4 keep their rects; the band's boxes and
    the band move down by the same amount."""
    b = blocks_of(out["VBOARD"])
    def parts(tag):
        got = {}
        for l in b.get(tag, []):
            m = re.match(r"VDUMP part (.+?) col=([0-9]) rect=(-?[0-9]+),(-?[0-9]+) ([0-9]+)x([0-9]+) ", l)
            if m:
                got[m.group(1)] = (int(m.group(2)), int(m.group(3)), int(m.group(4)), int(m.group(5)), int(m.group(6)))
        return got
    def band_y(tag):
        for l in b.get(tag, []):
            m = re.match(r"VDUMP band y=(-?[0-9]+) ", l)
            if m:
                return int(m.group(1))
        return None
    p10, p11 = parts("VBOARD-10"), parts("VBOARD-11")
    if len(p11) != len(p10) + 4:
        return f"VBOARD-11 has {len(p11)} part lines, VBOARD-10 {len(p10)} (want 4 more)"
    for name, r in p10.items():
        if name not in p11:
            return f"{name} is in VBOARD-10 but not in VBOARD-11"
        if r[0] <= 4 and p11[name] != r:
            return f"{name} moved when the group opened: {r[1:]} -> {p11[name][1:]}"
    y10, y11 = band_y("VBOARD-10"), band_y("VBOARD-11")
    if any(r[0] == 5 for r in p10.values()):
        if y10 is None or y11 is None:
            return f"VDUMP band y: VBOARD-10 {y10}, VBOARD-11 {y11} (want a band line in both)"
        d = y11 - y10
        if d <= 0:
            return f"the band does not move down when the group opens: y {y10} -> {y11}"
        for name, r in p10.items():
            if r[0] == 5 and p11[name][2] - r[2] != d:
                return f"{name} moved {p11[name][2] - r[2]} down, the band {d} (want the same)"
    return None


# test → [(run, expected file)], extra check
def vwide_run(rid, phase, state, extra=(), no_state=False):
    """One launch of VWIDE (docs/verify/11 6) on the partial fixture: one phase, its own state folder."""
    f = fixture("partial")
    shots = os.path.join(BUILD, "verify-out", "shots", rid)
    os.makedirs(shots, exist_ok=True)
    os.makedirs(state, exist_ok=True)
    argv = [VIEWER, "--scenario", "VWIDE", "--scenario-config", f["scenario"], "--no-viz", "--no-actions",
            "--verify-dir", f["verify"], "--results-dir", f["results"]]
    if not no_state:
        argv += ["--state-dir", state]
    argv += ["--shots", shots, *extra, f["repo"]]
    env = {**os.environ, "TZ": "Asia/Tokyo", "SHOT_PROTOCOL": "1", "SHOT_SUFFIX": "", "SHOT_SETTLE": "0", "V_SHORT": "1",
           "V_WIDE_PHASE": phase}
    lines, _, err = drive(argv, env, f, {}, state, 300)
    os.makedirs(os.path.join(BUILD, "verify-out"), exist_ok=True)
    open(os.path.join(BUILD, "verify-out", "ui-" + rid + ".txt"), "w", encoding="utf-8").write("\n".join(lines) + "\n")
    if err:
        raise RuntimeError(f"{rid}: {err}")
    return [l[len("VWIDE "):] for l in lines if l.startswith("VWIDE ")]


def vwide_fields(line):
    return dict(m.groups() for m in re.finditer(r"(\w+)=(\S+)", line))


def vwide_find(ws, prefix):
    for w in ws:
        if w.startswith(prefix):
            return w
    raise AssertionError(f"no line starting {prefix!r} in {ws}")


def vwide_shown(w):
    """a VWIDE line without the column widths (11 1: navW= and railW= are checked on their own)"""
    return re.sub(r" (?:navW|railW)=\S+", "", w)


def vwide_near(v, want):
    """a VWIDE width within 0.5 of want; want None means the column is hidden ("-")"""
    return v == "-" if want is None else v != "-" and abs(float(v) - want) <= 0.5


def listing(d):
    if not os.path.isdir(d):
        return None
    out = {}
    for root, _, files in os.walk(d):
        for n in files:
            q = os.path.join(root, n)
            try:
                st = os.stat(q)
                out[os.path.relpath(q, d)] = (st.st_size, st.st_mtime_ns)
            except OSError:
                pass
    return out


def check_vwide(_out):
    """11 6: the columns, J K, what is remembered, prefs not ours, no --state-dir, the tiers, the band, the zoom."""
    st = os.path.join(BUILD, "verify-out", "state-vwide")
    prefs = os.path.join(st, "prefs.json")
    if os.path.isfile(prefs):
        os.remove(prefs)
    try:
        # 1, 2 and 5b
        a = vwide_run("VWIDE-a", "a", st)
        cols = [vwide_shown(w) for w in a if w.startswith(("Z ", "R "))]
        want = ["Z nav=hidden rail=hidden", "Z nav=shown rail=shown", "R nav=hidden rail=shown",
                "Z nav=hidden rail=hidden", "Z nav=hidden rail=shown"]
        assert cols == want, f"columns {cols}"
        # 11 1.1: the buttons do what R and r do (the same order as R, then r twice), the tips name the key
        btn = [vwide_shown(w.split(" tips=")[0]) for w in a if w.startswith("button ")]
        assert btn == ["button left nav=shown rail=shown", "button left nav=hidden rail=shown",
                       "button right nav=hidden rail=hidden", "button right nav=hidden rail=shown"], f"buttons {btn}"
        # 11 1 (2026-12-04): hiding or showing one column leaves the other's width; Z Z puts both back; the rail is as wide as remembered
        zs, rs = [w for w in a if w.startswith("Z ")], [w for w in a if w.startswith("R ")]
        wants = [("start", vwide_find(a, "start "), 280, 208), ("Z Z", zs[1], 280, 208),
                 ("R", rs[0], None, 208), ("R Z Z", zs[3], None, 208),
                 ("nav-220", vwide_find(a, "hold nav-220 "), 220, 208),
                 ("rail-hidden", vwide_find(a, "hold rail-hidden "), 220, None),
                 ("rail-shown", vwide_find(a, "hold rail-shown "), 220, 208),
                 ("nav-again", vwide_find(a, "hold nav-again "), 220, 208)]
        bad = []
        for t, l, n, r in wants:
            x = vwide_fields(l)
            if not (vwide_near(x["navW"], n) and vwide_near(x["railW"], r)):
                bad.append(f"{t} navW={x['navW']} railW={x['railW']}")
        assert not bad, f"column widths {bad}"
        divs = [w for w in a if w.startswith("dividers ") and not w.startswith("dividers rail-hidden ")]
        assert [(vwide_fields(w)["hide"], vwide_fields(w)["grab"]) for w in divs] == \
            [("0,0", "1,1"), ("1,0", "0,1"), ("1,1", "0,0"), ("1,0", "0,1")], f"the divider of a hidden column {divs}"
        rh = vwide_fields(vwide_find(a, "dividers rail-hidden "))
        assert (rh["hide"], rh["grab"]) == ("0,1", "1,0"), f"the divider of the hidden rail with the nav shown {rh}"
        tips = [w.split(" tips=")[1] for w in a if w.startswith("button ")]
        assert tips[0] == "'左の一覧を隠す（R）|右の列を隠す（r）' shown=true|true", f"tips {tips[0]}"
        assert tips[2] == "'左の一覧を出す（R）|右の列を出す（r）' shown=false|false", f"tips {tips[2]}"
        assert "view=board" in vwide_find(a, "g view=") and "screenView=board" in vwide_find(a, "g view="), "g did not remember the board"
        moves = [w for w in a if w.startswith("screen=")]
        assert len(moves) >= 2 and all("view=board" in m for m in moves), f"J/K did not open boards: {moves}"
        assert vwide_fields(moves[1])["screen"] == "register", f"K did not come back: {moves}"
        assert any(w.startswith("edge key=K") for w in a), "no edge at the first screen"
        for tag in ("top", "scrolled"):
            x = vwide_fields(vwide_find(a, f"action {tag} "))
            assert x["bottom"] == x["pane"] and x["visible"] == "true", f"band {tag}: {x}"
        # 5a
        z = vwide_run("VWIDE-zoom", "zoom", st)
        zf = {t: vwide_fields(vwide_find(z, f"zoom {t} ")) for t in ("plus2", "reset", "minus7", "fit", "set150")}
        assert zf["plus2"]["zoom"] == "120" and zf["reset"]["zoom"] == "100" and zf["minus7"]["zoom"] == "40", f"zoom keys {zf}"
        assert zf["fit"]["fits"] == "true", f"fit {zf['fit']}"
        assert "same=true" in vwide_find(z, "zoom click "), vwide_find(z, "zoom click ")
        # 3 and 4: started again on the same state folder
        b = vwide_run("VWIDE-b", "b", st)
        r = vwide_fields(vwide_find(b, "restart "))
        assert (r["nav"], r["rail"], r["screenView"], r["zoom"]) == ("hidden", "shown", "board", "150"), f"remembered {r}"
        assert vwide_near(r["railW"], 208), f"the rail at restart {r}"
        assert "view=board" in vwide_find(b, "enter "), vwide_find(b, "enter ")
        assert "screenView=spec" in vwide_find(b, "g view="), vwide_find(b, "g view=")
        assert "view=spec" in vwide_find(b, "screen="), vwide_find(b, "screen=")
        # 5: a file not ours stays as it is, and the defaults are used
        for name, body, read in (("corrupt", b"not json\n", "unreadable"),
                                 ("newer", b'{"format": "jui-codeview-prefs", "version": 2, "screenView": "board", "navHidden": true}\n', "newer")):
            s2 = os.path.join(BUILD, "verify-out", "state-vwide-" + name)
            os.makedirs(s2, exist_ok=True)
            p2 = os.path.join(s2, "prefs.json")
            open(p2, "wb").write(body)
            k = vwide_run("VWIDE-" + name, "keep", s2)
            assert f"prefs read={read}" in vwide_find(k, "phase="), vwide_find(k, "phase=")
            kf = vwide_fields(vwide_find(k, "keep "))
            assert (kf["nav"], kf["rail"], kf["screenView"]) == ("shown", "shown", "spec"), f"{name}: {kf}"
            assert open(p2, "rb").read() == body, f"{name}: prefs.json was changed"
        # 6: no --state-dir: nothing read, nothing written in the default folder
        home = os.path.join(os.path.expanduser("~"), ".local", "state", "jui-codeview")
        before = listing(home)
        n = vwide_run("VWIDE-nostate", "keep", os.path.join(BUILD, "verify-out", "state-vwide-scratch"), no_state=True)
        assert "prefs read=off" in vwide_find(n, "phase="), vwide_find(n, "phase=")
        assert listing(home) == before, "the default state folder changed"
        # 5e and the stills (dark and light)
        for ap in ("dark", "light"):
            c = vwide_run("VWIDE-colors-" + ap, "colors", os.path.join(BUILD, "verify-out", "state-vwide-colors"), extra=("--appearance", ap))
            t = vwide_fields(vwide_find(c, "tiers "))
            assert t == {"now": "1", "check": "2", "unmeasured": "3", "verified": "25", "excluded": "2"}, f"tiers {t}"
            assert vwide_find(c, "badges ") == "badges onSubmit=now:1|check:0 EmailNormalizer=now:0|check:2", vwide_find(c, "badges ")
            # 11 5h.3: the faint layers, read from what was drawn
            f = vwide_fields(vwide_find(c, "faint "))
            assert f == {"part": "0.30" if ap == "dark" else "0.40", "line": "0.18"}, f"faint {f}"
    except AssertionError as e:
        return f"VWIDE: {e}"
    except RuntimeError as e:
        return str(e)
    return None


# 03 3.5.8: only Sources/Keys.swift reads keyCode, characters and modifierFlags (counted by line), which mouse button
# is down (buttonNumber, pressedMouseButtons: the right click is KeyMap.pointer's, 11 5k), and whether a key is still
# down (.keyState: the repeat's, 15.5; a scenario's is KeyFake.takeKeyState; the dot leaves the chat scenario's step
# "keyState" alone)
KEY_SOURCE_BANNED = [re.compile(p) for p in (
    r"\.keyCode\b", r"\.characters\b", r"\.charactersIgnoringModifiers\b", r"\.modifierFlags\b", r"\.specialKey\b",
    r"\.contains\(\.(command|option|control|shift)\)", r"\bperformKeyEquivalent\b", r"\badd(Local|Global)MonitorForEvents\b",
    r"\binterpretKeyEvents\b", r"override func keyUp", r"\.cgEvent\b", r"\bCGEventSource\b", r"\bcharactersByApplyingModifiers\b",
    r"\.flags\b", r"\bCGEventFlags\b", r"\btapCreate\b", r"\bkeyboardEventKeycode\b", r"\bGetCurrent(Event)?KeyModifiers\b",
    r'forKey(Path)?:\s*"(modifierFlags|keyCode|characters(IgnoringModifiers)?|specialKey)"', r"\.buttonNumber\b",
    r"\bpressedMouseButtons\b", r"\.isARepeat\b", r"\.keyState\b")]
KEY_SOURCE_EQUIV = re.compile(r'keyEquivalent:\s*"[^"]+"')
# lines let through, (file, the line without its surrounding blanks), each once (03 3.5.8): the mouse's ⌘ is
# pointer.jump and pointer.zoom since K4 (3.5.7), so only the scenario's wheel events built with flags are left (T18 14:
# turn's signature and its flags). turn is inside scenarioWheel, and VSTRIP's S-wheelLine (11 5j.11) is made by the same
# function
KEY_SOURCE_ALLOWED = [
    ("KeysScenario.swift", 'func turn(_ name: String, _ flags: CGEventFlags, _ up: Int32, _ side: Int32, _ phase: CGScrollPhase? = nil,'),
    ("KeysScenario.swift", "cg.flags = flags")]
# T18 15: what KEY_SOURCE_ALLOWED must be, written out on its own, so a line added there is seen
KEY_SOURCE_ALLOWED_T18 = (
    ("KeysScenario.swift", 'func turn(_ name: String, _ flags: CGEventFlags, _ up: Int32, _ side: Int32, _ phase: CGScrollPhase? = nil,'),
    ("KeysScenario.swift", "cg.flags = flags"))


def key_source_allowed_check(allowed=None):
    """03 11.2 T18 15: None when KEY_SOURCE_ALLOWED (or allowed) holds the lines of KEY_SOURCE_ALLOWED_T18 as many
    times each (in any order), else the lines with their counts that differ"""
    have, want = Counter(KEY_SOURCE_ALLOWED if allowed is None else allowed), Counter(KEY_SOURCE_ALLOWED_T18)
    if have == want:
        return None
    more = sorted((a, have[a] - want[a]) for a in have if have[a] > want[a])
    less = sorted((a, want[a] - have[a]) for a in want if want[a] > have[a])
    return f"KEY_SOURCE_ALLOWED is not the two lines of T18 15 (more {more}, missing {less})"


def key_source_rule(files, allowed=None):
    """files: {name: text}. The lines that break 03 3.5.8, as "<file>:<line>: <line>" by file and line. allowed: the
    (file, line) pairs let through once each (KEY_SOURCE_ALLOWED when None); one not used is a break too
    ("<file>:0: allowed line not used: <line>"), so an emptied rule cannot keep a stale entry."""
    allowed = list(KEY_SOURCE_ALLOWED if allowed is None else allowed)
    out = []
    for name in sorted(files):
        if name == "Keys.swift":
            continue
        key_down = 0
        for i, raw in enumerate(files[name].split("\n"), 1):
            l = raw.strip()
            if l.startswith("//"):
                continue
            bad = any(rx.search(l) for rx in KEY_SOURCE_BANNED)
            if KEY_SOURCE_EQUIV.search(l) and "コード閲覧を終了" not in l:
                bad = True
            if "override func keyDown" in l:
                key_down += 1
                if name != "SpecCanvas.swift" or key_down > 1:
                    bad = True
            if bad and (name, l) in allowed:
                allowed.remove((name, l))
                bad = False
            if bad:
                out.append((name, i, l))
        if name == "SpecCanvas.swift" and key_down == 0:
            out.append((name, 0, "no override func keyDown"))
    out += [(n, 0, "allowed line not used: " + l) for n, l in allowed]
    return [f"{n}:{i}: {l}" for n, i, l in sorted(out)]


# the rule's own check (03 3.5.8): samples in memory, each with the lines it must give. KEY_SOURCE_SAMPLE_BANNED has one
# line per pattern of KEY_SOURCE_BANNED, in its order, and each pattern finds its own line only; the other spellings of
# the patterns with alternatives are in KEY_SOURCE_SAMPLE_MORE
KEY_SOURCE_SAMPLE_BANNED = [
    "let k = e.keyCode", "let s = e.characters", "let s = e.charactersIgnoringModifiers", "let m = e.modifierFlags",
    "let s = e.specialKey", "if f.contains(.command) {}", "override func performKeyEquivalent(with e: NSEvent) -> Bool { false }",
    "_ = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { $0 }", "interpretKeyEvents([e])", "override func keyUp(with e: NSEvent) {}",
    "let g = e.cgEvent", "let f = CGEventSource.flagsState(.combinedSessionState)",
    'let sel = NSSelectorFromString("charactersByApplyingModifiers:")', "let f = cg.flags", "let f: CGEventFlags = []",
    "let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: 0, callback: cb, userInfo: nil)",
    "let k = cg.getIntegerValueField(.keyboardEventKeycode)", "let m = GetCurrentKeyModifiers()", 'let m = e.value(forKey: "modifierFlags")',
    "let b = e.buttonNumber", "let p = NSEvent.pressedMouseButtons", "if e.isARepeat { return }", "let d = KeyInput.keyState(1)"]
KEY_SOURCE_SAMPLE_MORE = [
    "if f.contains(.option) {}", "if f.contains(.control) {}", "if f.contains(.shift) {}",
    "_ = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { _ in }",
    "let s = e.characters(byApplyingModifiers: [])", "let m = GetCurrentEventKeyModifiers()", 'let k = e.value(forKey:"keyCode")',
    'let s = e.value(forKey: "characters")', 'let k = e.value(forKeyPath: "keyCode")', 'let s = e.value(forKey: "charactersIgnoringModifiers")',
    'let s = e.value(forKeyPath:"specialKey")', 'let m = e.value(forKey:"modifierFlags")', 'let s = e.value(forKey:\t"specialKey")']
# Swift writes charactersByApplyingModifiers as characters(byApplyingModifiers:): .characters finds it (03 3.5.8)
KEY_SOURCE_SWIFT_SPELLING = "let s = e.characters(byApplyingModifiers: [])"


def key_source_self_check():
    """None when the rule finds what each sample holds, else what went wrong"""
    kd = "override func keyDown(with e: NSEvent) {}"
    ok_line = ("SpecCanvas.swift", "if e.modifierFlags.contains(.command) {")
    if len(KEY_SOURCE_SAMPLE_BANNED) != len(KEY_SOURCE_BANNED):
        return f"{len(KEY_SOURCE_SAMPLE_BANNED)} sample lines for {len(KEY_SOURCE_BANNED)} patterns"
    for i, rx in enumerate(KEY_SOURCE_BANNED):
        hits = [l for l in KEY_SOURCE_SAMPLE_BANNED + KEY_SOURCE_SAMPLE_MORE if rx.search(l)]
        if KEY_SOURCE_SAMPLE_BANNED[i] not in hits or any(l in KEY_SOURCE_SAMPLE_BANNED for l in hits if l != KEY_SOURCE_SAMPLE_BANNED[i]):
            return f"the pattern {rx.pattern!r} finds {hits}, not its own sample line only"
    found = [rx.pattern for rx in KEY_SOURCE_BANNED if rx.search(KEY_SOURCE_SWIFT_SPELLING)]
    if found != [r"\.characters\b"]:
        return f"{KEY_SOURCE_SWIFT_SPELLING!r} is found by {found}, not by \\.characters only"
    cases = [
        ("one line per banned form", {"Sample.swift": "\n".join(KEY_SOURCE_SAMPLE_BANNED) + "\n"}, [],
         [f"Sample.swift:{i}: {l}" for i, l in enumerate(KEY_SOURCE_SAMPLE_BANNED, 1)]),
        ("the other spellings", {"Sample.swift": "\n".join(KEY_SOURCE_SAMPLE_MORE) + "\n"}, [],
         [f"Sample.swift:{i}: {l}" for i, l in enumerate(KEY_SOURCE_SAMPLE_MORE, 1)]),
        ("two banned forms on one line", {"Sample.swift": "let k = e.keyCode + UInt16(e.modifierFlags.rawValue & 1)\n"}, [],
         ["Sample.swift:1: let k = e.keyCode + UInt16(e.modifierFlags.rawValue & 1)"]),
        ("no keyDown in SpecCanvas", {"SpecCanvas.swift": "let k = 1\n"}, [], ["SpecCanvas.swift:0: no override func keyDown"]),
        ("Keys.swift and comments", {"Sample.swift": "let k = 1\n// e.keyCode\n", "Keys.swift": "let k = e.keyCode\n"}, [], []),
        ("an allowed line in another file", {"SpecCanvas.swift": f"{kd}\n{ok_line[1]}\n", "Other.swift": ok_line[1] + "\n"}, [ok_line],
         [f"Other.swift:1: {ok_line[1]}"]),
        ("an allowed line twice in its file", {"SpecCanvas.swift": f"{kd}\n{ok_line[1]}\n{ok_line[1]}\n"}, [ok_line],
         [f"SpecCanvas.swift:3: {ok_line[1]}"]),
        ("a second keyDown in SpecCanvas", {"SpecCanvas.swift": f"{kd}\n{kd}\n"}, [], [f"SpecCanvas.swift:2: {kd}"]),
        ("a keyDown elsewhere", {"SpecCanvas.swift": kd + "\n", "Other.swift": kd + "\n"}, [], [f"Other.swift:1: {kd}"]),
        ("keyEquivalent", {"Sample.swift": 'm.addItem(withTitle: "コード閲覧を終了", action: nil, keyEquivalent: "q")\n'
                                          'm.addItem(withTitle: "閉じる", action: nil, keyEquivalent: "w")\n'}, [],
         ['Sample.swift:2: m.addItem(withTitle: "閉じる", action: nil, keyEquivalent: "w")']),
        ("an allowed line not used", {"SpecCanvas.swift": kd + "\n"}, [ok_line],
         [f"SpecCanvas.swift:0: allowed line not used: {ok_line[1]}"]),
    ]
    for what, files, allowed, want in cases:
        got = key_source_rule(files, allowed)
        if got != want:
            return f"{what}: expected {want}, got {got}"
    # T18 15 compares counts: the order is not a rule, a line given twice is one too many
    a, b = KEY_SOURCE_ALLOWED_T18
    why = key_source_allowed_check([b, a])
    if why:
        return f"T18 15 with the two lines the other way round: {why}"
    why = key_source_allowed_check([a, b, b])
    if not why or f"more [({b!r}, 1)], missing []" not in why:
        return f"T18 15 with a line given twice: expected it once more, got {why}"
    return None


def expected_lines(name):
    path = os.path.join(EXPECTED, name + ".txt")
    if not os.path.exists(path):
        raise AssertionError(f"no expected file {os.path.relpath(path, TOP)}")
    return [l for l in open(path, encoding="utf-8").read().split("\n") if l and not l.startswith("#")]


def exact(name, got):
    """the expected file's lines (but "#" lines) and got, line for line"""
    want = expected_lines(name)
    for i, (w, g) in enumerate(zip(want, got), 1):
        if w != g:
            raise AssertionError(f"{name} line {i}: expected {w!r}, got {g!r}")
    if len(want) != len(got):
        raise AssertionError(f"{name}: expected {len(want)} lines, got {len(got)}")


KEYGRID_SUM = re.compile(r"^KEYGRID sum (\S+) events=(\d+) bound=(\d+)$")
KEYGRID_SAME = re.compile(r"^KEYGRID (\S+) same-as (\S+)$")
KEYGRID_ROW = re.compile(r"^KEYGRID (\S+) ('.?'|\S+) (.+)$")
KEYMATCH_ROW = re.compile(r"^(\S+) ('.?'|\S+) (\S+) (\S+)$")
# the grid's names (Keys.swift's KeyGrid): 25 contexts, 114 keys, 16 sets of modifiers
KEY_CONTEXTS = ["dialog", "dialog.executing", "overlay", "overlay.typing"] + [
    f"page.{f}.{p}" for f in ("nav", "code", "rail") for p in ("none", "file", "diff", "board", "part", "review")] + [
    "page.chat.input", "page.chat.box", "canvas"]
KEY_GRID_KEYS = ["escape", "return", "kpenter", "tab", "space", "delete", "up", "down", "left", "right", "home", "end",
                 "pageup", "pagedown"] + [f"'{chr(c)}'" for c in range(0x20, 0x7F)] + ["'¥'", "'é'", "'あ'", "f1", "''"]
KEY_MODS = ["+".join(n for b, n in ((8, "cmd"), (4, "ctrl"), (2, "opt"), (1, "shift")) if m & b) or "plain" for m in range(16)]


def keygrid(lines):
    """{ctx: {(key, mods): id}}, with each "same-as" followed"""
    grid, same = {}, {}
    for l in lines:
        if l.startswith("KEYGRID error ") or KEYGRID_SUM.match(l):
            continue
        m = KEYGRID_SAME.match(l)
        if m:
            same[m.group(1)] = m.group(2)
            continue
        m = KEYGRID_ROW.match(l)
        if not m:
            raise AssertionError(f"a KEYGRID line not read: {l!r}")
        row = grid.setdefault(m.group(1), {})
        for p in m.group(3).split(" "):
            mods, _, aid = p.partition("=")
            row[(m.group(2), mods)] = aid
    for ctx, to in same.items():
        while to in same:
            to = same[to]
        grid[ctx] = grid.get(to, {})
    return grid


KEYLABEL_ROW = re.compile(r"^KEYLABEL (\S+) (.*)$")
KEYLABEL_PART = re.compile(r"(\w+)='(.*?)'(?= \w+='|$)")
KEYTEXT_MARK = re.compile(r"«([A-Za-z0-9.]+)(?::(\w+))?»")


def key_labels(lines):
    """{(id, kind): label} from the KEYLABEL lines"""
    out = {}
    for l in lines:
        m = KEYLABEL_ROW.match(l)
        if m:
            for kind, label in KEYLABEL_PART.findall(m.group(2)):
                out[(m.group(1), kind)] = label
    return out


def key_subst(s, labels):
    """the «id» and «id:kind» marks of a probe line filled with the KEYLABEL labels; a mark with no label fails"""
    def one(m):
        k = (m.group(1), m.group(2) or "first")
        if k not in labels:
            raise AssertionError(f"K-probe: no KEYLABEL for {m.group(0)}")
        return labels[k]
    return KEYTEXT_MARK.sub(one, s)


def key_texts(lines):
    """{name: text} of the KEYTEXT lines, in order"""
    out = {}
    for l in lines:
        if l.startswith("KEYTEXT "):
            name, _, text = l[len("KEYTEXT "):].partition(" ")
            out[name] = text
    return out


def key_fill_compare(t, p, labels):
    """every probe line filled with the labels is the text of the same name; a help line is its keys filled, a tab,
    then its words filled (later-c C3: the descriptions' column is a tab stop, not spaces)"""
    helps = {n: v.split(" | ", 1) for n, v in p.items() if n.startswith("help#")}
    if any(len(h) != 2 for h in helps.values()):
        raise AssertionError("K-probe: a help line without \" | \" between the keys and the words")
    for n, v in p.items():
        want = key_subst(helps[n][0], labels) + "\t" + key_subst(helps[n][1], labels) if n in helps else key_subst(v, labels)
        if want != t.get(n):
            raise AssertionError(f"K-probe: {n} filled with the labels is {want!r}, the text is {t.get(n)!r}")


def key_fill_self_check():
    """key_fill_compare on samples in memory: a filled mark that is not the text and a help line padded with spaces
    (not the tab, later-c C3) are red, the right pair is not. None when all hold"""
    labels = {("a.b", "first"): "Z"}
    for what, t, p in (("a filled mark that is not the text", {"x": "Y x"}, {"x": "«a.b» x"}),
                       ("a help line padded with spaces", {"help#01": "Z" + " " * 25 + "w"}, {"help#01": "«a.b» | w"})):
        try:
            key_fill_compare(t, p, labels)
        except AssertionError:
            continue
        return what + " is not red"
    try:
        key_fill_compare({"x": "Z x", "help#01": "Z\tw"}, {"x": "«a.b» x", "help#01": "«a.b» | w"}, labels)
    except AssertionError as e:
        return f"the right pair is red ({e})"
    return None


def key_help_rows(probe, labels):
    """the key list's rows as KeyHints.helpRows() gives them, (keys, words) with the labels: the probe's help lines
    filled with the run's KEYLABEL labels (key_fill_compare holds them to the shown help)"""
    rows = []
    for n, v in key_texts([l for l in probe if l.startswith("KEYTEXT ")]).items():
        if n.startswith("help#"):
            k, _, d = v.partition(" | ")
            rows.append((key_subst(k, labels), key_subst(d, labels)))
    return rows


# the two rows of the key list that are marks, not keys: README has them in its own table (AI の印)
KEY_MARK_ROWS = ("AI  (AI)", "● N  ……  (AI)")


# 03 15.12: the first keys of a layout's sequences as a help row writes them (the second key follows after a space, as
# the next of two keys alone does: emacs's "Ctrl-N Ctrl-P" are two, its "Ctrl-X Ctrl-F" is one)
KEY_SEQ_HEADS = {"emacs": r"(?:Ctrl-X p|Ctrl-X|Ctrl-C|Ctrl-H|⌥G) \S+|", "wordstar": r"(?:Ctrl-Q|Ctrl-K|Ctrl-O) \S+|"}


def readme_key_row(keys, words, layout=None):
    """one row of README's tables of the default keys from a help row: each key (the parts between spaces; a mouse's
    button, "マウスのボタン 3", is one key, I9b, and so is a sequence's "Space p", 15.11, 15.12) in backquotes, "—" (no key) and "–" (between the first and the last of
    the chain's slots) as they are; the words as they are"""
    k = " ".join(t if t in ("—", "–") else f"`{t}`" for t in re.findall(r"\S*マウスのボタン \d|" + KEY_SEQ_HEADS.get(layout, "") + r"Space \S+|\S+", keys))
    return f"| {k} | {words} |"


def readme_key_tables():
    """README's tables of the default keys (03 15.1): {layout: [row]} under the headings "### fps" and "### classic"
    of "## 既定のキー", the table's rows without its head"""
    text = open(os.path.join(TOP, "README.md"), encoding="utf-8").read().split("\n")
    out, sec, part = {}, None, None
    for l in text:
        if l.startswith("## "):
            sec, part = l[3:].strip(), None
            continue
        if sec != "既定のキー":
            continue
        if l.startswith("### "):
            part = l[4:].split("（")[0].strip()
            out[part] = []
            continue
        if part and l.startswith("| ") and not l.startswith("| キー |"):
            out[part].append(l)
    return out


def check_readme_keys(rows):
    """03 11.2 T18 18, 23: README's tables are the key list's rows of each layout there is in rows (but the two mark
    rows), in order"""
    tables = readme_key_tables()
    for layout in rows:
        want = [readme_key_row(k, d, layout) for k, d in rows[layout] if k not in KEY_MARK_ROWS]
        got = tables.get(layout)
        if got is None:
            raise AssertionError(f"README: no table ### {layout} under ## 既定のキー")
        for i, (w, g) in enumerate(zip(want, got), 1):
            if w != g:
                raise AssertionError(f"README {layout} row {i}: expected {w!r}, got {g!r}")
        if len(want) != len(got):
            raise AssertionError(f"README {layout}: expected {len(want)} rows, got {len(got)}")


def check_key_texts(blocks, labels):
    """03 11.2 T18 6-8: KEYTEXT against K-text and K-probe, and every probe line filled with the labels is its text"""
    for b in ("VKEYMAP-text", "VKEYMAP-probe"):
        if b not in blocks:
            raise AssertionError(f"no VDUMP block {b}")
    text = [l for l in blocks["VKEYMAP-text"] if l.startswith("KEYTEXT ")]
    probe = [l for l in blocks["VKEYMAP-probe"] if l.startswith("KEYTEXT ")]
    exact("K-text", text)
    exact("K-probe", probe)
    t, p = key_texts(text), key_texts(probe)
    if list(t) != list(p):
        raise AssertionError("K-probe: the names are not those of K-text, in the same order")
    key_fill_compare(t, p, labels)


def keymap_run(rid, phase, keys=None):
    """One launch of VKEYMAP with V_KEYMAP_PHASE (03 3.5.6, 11.2 T18 9-14), as vwide_run: the all fixture, the phase's
    own state folder (its prefs.json removed first: --state-dir reads and writes it), --keys when given. Its stderr is
    kept in build/verify-out/ui-<rid>.stderr.txt (keymap_stderr)."""
    f = fixture("all")
    state = os.path.join(BUILD, "verify-out", "state-keymap-" + phase)
    os.makedirs(state, exist_ok=True)
    prefs = os.path.join(state, "prefs.json")
    if os.path.isfile(prefs):
        os.remove(prefs)
    argv = [VIEWER, "--scenario", "VKEYMAP", "--scenario-config", f["scenario"], "--no-viz", "--no-actions",
            "--verify-dir", f["verify"], "--results-dir", f["results"], "--state-dir", state]
    if keys:
        argv += ["--keys", keys]
    argv.append(f["repo"])
    env = {**os.environ, "TZ": "Asia/Tokyo", "SHOT_PROTOCOL": "1", "SHOT_SUFFIX": "", "SHOT_SETTLE": "0", "V_SHORT": "1",
           "V_KEYMAP_PHASE": phase}
    os.makedirs(os.path.join(BUILD, "verify-out"), exist_ok=True)
    lines, _, err = drive(argv, env, f, {}, state, 300, errfile=os.path.join(BUILD, "verify-out", "ui-" + rid + ".stderr.txt"))
    open(os.path.join(BUILD, "verify-out", "ui-" + rid + ".txt"), "w", encoding="utf-8").write("\n".join(lines) + "\n")
    if err:
        raise RuntimeError(f"{rid}: {err}")
    return lines


def keymap_path_shown(path):
    """keys.json's path as stderr's KEYMAP read= line writes it (03 3.5.6): its control characters (Cc, Cf) as \\u{XX}"""
    return "".join("\\u{%02X}" % ord(c) if unicodedata.category(c) in ("Cc", "Cf") else c for c in path)


def keymap_stderr(rid, keys=None):
    """the KEYMAP lines a keymap_run launch wrote on stderr, in order; the keys file's path (as keymap_path_shown) as
    <keys>"""
    p = os.path.join(BUILD, "verify-out", "ui-" + rid + ".stderr.txt")
    out = [l for l in open(p, encoding="utf-8", errors="replace").read().split("\n") if l.startswith("KEYMAP")]
    return [l.replace(" path=" + keymap_path_shown(keys), " path=<keys>") for l in out] if keys else out


KEYMAP_PROBLEM = re.compile(r"^VERIFY keymap problem=(\S+) id=(\S+) chord=(\S+) text='(.*)'$")
KEYMAP_ERRORS_INPUT = {
    "format": "jui-codeview-keys", "version": 1, "comment": "試験用",
    "bindings": {"board.toogle": ["G"], "noise.toggle": "z", "find.open": ["ctl+f"],
                 "tab.close": ["w"], "history.back": ["cmd+q", "["], "history.forward": ["?"], "overlay.pick": ["escape", "tab"],
                 "overlay.close": ["q"], "app.help": [], "column.rail": ["i"], "column.nav": ["i"], "screen.next": ["shift+j"],
                 "file.quickOpen": ["cmd+P"], "jump.test": ["shift+1"],
                 "tag.next": ["ctrl+ a\u0001" + "b" * 19 + "\u0001c"], "tag.prev": [""], "board toggle": ["g"],
                 "board.scrollStart": ["e" + "\u0301" * 4], "board.scrollEnd": ["e" + "\u0301" * 3],
                 "pointer.jump": ["cmd+j", "cmd+wheel"], "pointer.zoom": ["opt+wheel"], "legend.open": ["cmd+click"],
                 "chat.toggle": ["escape", "cmd+c"],
                 "board.changedOnly": ["rightclick"], "pointer.panel": ["cmd+click"]}}
# the errors run's KEYTABLE lines that must appear, in order (scope= left out)
KEYMAP_ERRORS_TABLE = [
    ("overlay.close", "keys='q escape' fixed='escape'"), ("overlay.pick", "keys='tab'"), ("app.help", "keys='?' fixed='?'"),
    ("noise.toggle", "keys='z'"), ("file.quickOpen", "keys='cmd+p'"), ("jump.test", "keys='T'"), ("history.back", "keys='['"),
    ("history.forward", "keys=''"), ("find.open", "keys='/ cmd+f'"), ("peek.open", "keys=''"), ("tab.close", "keys='w'"),
    ("column.rail", "keys='i'"), ("column.nav", "keys=''"), ("screen.next", "keys='J'"), ("legend.open", "keys='l'"),
    ("board.changedOnly", "keys='f'"), ("board.relatedOnly", "keys=''"), ("tag.next", "keys='>'"),
    ("tag.prev", "keys='<'"), ("board.scrollStart", "keys='H'"), ("board.scrollEnd", "keys='e\u0301\u0301\u0301'"),
    ("chat.toggle", "keys='escape cmd+c'"), ("chat.leave", "keys=''"), ("chat.edit.copy", "keys=''"),
    ("pointer.jump", "keys='cmd+click'"), ("pointer.zoom", "keys='cmd+wheel'"), ("pointer.panel", "keys='rightclick'")]
# 9: the errors file's name, with a space and a control character (stderr's path=, 03 3.5.6)
KEYMAP_ERRORS_FILE = "errors \u0001.json"
KEYMAP_REBIND_INPUT = {
    "format": "jui-codeview-keys", "version": 1,
    "bindings": {"board.toggle": ["G"], "overlay.close": ["escape", "x"], "review.approve": ["A"], "dialog.copy": ["z"],
                 "canvas.pageDown": ["end"]}}
# 03 11.2 T18 13a: keys put elsewhere for the texts (03 3.5.5); chain.slot3 takes c from mode.changes; chat.toggle on
# ⌥C (the chat panel's mark, its close and the help's row 23 with it; 12 1.4); pointer.panel with no key (the help's
# row 21 without its ⌃-click, 11 5k.5)
KEYMAP_TEXTS_INPUT = {"format": "jui-codeview-keys", "version": 1, "bindings": {
    "overlay.up": ["shift+up", "k"], "overlay.down": ["shift+down", "j"], "overlay.prevProject": [], "find.next": ["cmd+g"], "find.prev": [],
    "focus.next": [], "file.quickOpen": ["o", "cmd+p"], "cursor.left": [], "chain.slot3": ["c"], "screen.next": [],
    "chat.toggle": ["opt+c"], "pointer.panel": []}}
# 13b: the first keys a text falls back to and the input field's rule (03 3.5.5): K2b's 1-5 and K3b's 1-3
KEYMAP_FALLBACK_INPUT = {"format": "jui-codeview-keys", "version": 1, "bindings": {
    "dialog.next": ["l"], "dialog.prev": ["h"], "overlay.close": ["q"], "overlay.up": ["left", "k", "ctrl+p"],
    "overlay.down": ["right", "j", "ctrl+n"], "overlay.pick": ["tab"], "cursor.up": ["opt+k"], "cursor.down": ["opt+j"],
    "cursor.left": ["opt+h"], "cursor.right": [], "chain.slot3": [], "find.next": ["opt+g"], "find.prev": ["opt+shift+g"],
    "screen.next": [], "screen.prev": [], "board.deselect": [], "chat.toggle": [], "chat.send": []}}
# 13c: the first keys updown falls back to (no named pair, no letter pair), find's next and previous with a pick key
# that acts in the field, the help's 09 with a history key that is neither a letter nor led by ⌘ (03 3.5.5)
KEYMAP_UPDOWN_INPUT = {"format": "jui-codeview-keys", "version": 1, "bindings": {
    "overlay.up": ["left", "ctrl+p"], "overlay.down": ["j", "ctrl+n"], "find.next": ["opt+g"], "find.prev": ["opt+shift+g"],
    "history.forward": ["opt+]"]}}
# 13d: a named pair in a list with an input field from the named keys after the first (03 3.5.5, fieldKind); ⌃ with
# the wheel (pointer-mods, 3.5.7), its only place; pointer.panel given a form that is not a right click (bad-chord: the
# default stays, and the help's row 21 has the default's ⌃クリック, 11 5k.5)
KEYMAP_FIELDNAMED_INPUT = {"format": "jui-codeview-keys", "version": 1, "bindings": {
    "overlay.up": ["left", "up"], "overlay.down": ["right", "down"], "pointer.zoom": ["cmd+ctrl+wheel"],
    "pointer.panel": ["cmd+click"]}}
# 13e (03 15.1, 15.2): fps, peek.open given fps's jump.test key B: the conflict's text names it with ⇧ (⇧B); the
# editor on its ⌘ key only (the first key, out of the brackets), chain.slot3 and find.project with no key
KEYMAP_FPS_CONFLICT_INPUT = {"format": "jui-codeview-keys", "version": 1, "preset": "fps", "bindings": {
    "peek.open": ["B"], "editor.open": ["cmd+opt+e"], "chain.slot3": [], "find.project": []}}
# 13f (03 15.1, 15.2): fps, up and down with neither named nor letter keys: the first keys, up then down (Ctrl-W
# Ctrl-S); left and right with letter keys only (a d once); chain.slot3 on ⌥3 (the slots' brackets slot by slot)
KEYMAP_FPS_UPDOWN_INPUT = {"format": "jui-codeview-keys", "version": 1, "preset": "fps", "bindings": {
    "overlay.up": ["ctrl+w"], "overlay.down": ["ctrl+s"], "cursor.up": ["ctrl+w"], "cursor.down": ["ctrl+s"],
    "cursor.left": ["a"], "cursor.right": ["d"], "chain.slot3": ["opt+3"]}}
# 13g (03 15.2): classic, left and right with letter keys only: l h in 04 and h l in 25, once each (l is
# legend.open's default, so that conflict shows too)
KEYMAP_SIDES_INPUT = {"format": "jui-codeview-keys", "version": 1, "bindings": {"cursor.left": ["h"], "cursor.right": ["l"]}}
# 14 (03 3.5.7): pointer.jump on ⌥⌘-click; pointer.zoom with ⇧ is refused (pointer-mods), so ⌘ with the wheel zooms;
# pointer.panel on ⌥-right-click (11 5k)
KEYMAP_POINTER_INPUT = {"format": "jui-codeview-keys", "version": 1, "bindings": {"pointer.jump": ["cmd+opt+click"],
                                                                                   "pointer.zoom": ["cmd+shift+wheel"],
                                                                                   "pointer.panel": ["opt+rightclick"]}}
# 14, the forms launch: ⇧ on a click is kept and ⌃ is not (pointer-mods names the second key), a click for the wheel's
# action (bad-chord), ⌃ on a right click (pointer-mods; 11 5k)
KEYMAP_POINTER_FORMS_INPUT = {"format": "jui-codeview-keys", "version": 1, "bindings": {"pointer.jump": ["cmd+shift+click", "cmd+ctrl+click"],
                                                                                         "pointer.zoom": ["cmd+click"],
                                                                                         "pointer.panel": ["ctrl+rightclick"]}}
# 21 (I 3.5): the mouse's buttons in keys.json (fps): mouseN with modifiers and in capitals, mouse5 taken from
# history.back (conflict-default), on a window's action or the canvas's or a mouse action (bad-chord), mouse2 and mouse9
# not keys, an action held on a button (board.freeLook, real since I11: no problem; chat.talk, global, keeps fps's
# mouse4 since I7: an overlap across scopes is not told, D12). No action held is reserved since I7 (I11b's reserved case was on
# chat.wheel until I12, session.board until I6 and chat.talk until I7; the reserved path is a gap of the tests, 03 15.5)
KEYMAP_MOUSE_INPUT = {"format": "jui-codeview-keys", "version": 1, "preset": "fps", "bindings": {
    "history.forward": ["]", "Mouse6"], "board.toggle": ["g", "shift+mouse8"], "tab.close": ["mouse5"],
    "overlay.close": ["escape", "mouse3"], "dialog.copy": ["mouse7"], "canvas.pageDown": ["mouse5"], "pointer.jump": ["mouse4"],
    "jump.test": ["mouse2"], "find.next": ["cmd+mouse9"], "board.freeLook": ["mouse4"]}}
# 22 (I 3.6): keys.json's "repeat", one launch each: fps with every item good; fps with bad items (out of range, a
# string, true, names not known) and the upper bound, and a misspelled id (its problem after the repeat's); fps with a
# repeat that is not an object; classic (the scenario's default) with a repeat
KEYMAP_REPEAT_FILES = [
    ("repeat-good", {"format": "jui-codeview-keys", "version": 1, "preset": "fps",
                     "repeat": {"delay": 0.3, "rate": 10, "fastRate": 50, "fastAfter": 0.5}}),
    ("repeat-bad", {"format": "jui-codeview-keys", "version": 1, "preset": "fps",
                    "repeat": {"delay": 0.01, "rate": "20", "fastRate": True, "fastAfter": 10, "speed": 1, "Delay": 0.3},
                    "bindings": {"board.toogle": ["x"]}}),
    ("repeat-notobject", {"format": "jui-codeview-keys", "version": 1, "preset": "fps", "repeat": [0.3]}),
    ("repeat-classic", {"format": "jui-codeview-keys", "version": 1, "repeat": {"delay": 0.3}})]
KEYMAP_FILES = [
    ("missing", None), ("notjson", b"not json\n"), ("notobject", b"[]\n"), ("format", b'{"format": "other", "version": 1}\n'),
    ("newer", b'{"format": "jui-codeview-keys", "version": 2}\n'), ("noversion", b'{"format": "jui-codeview-keys"}\n'),
    ("badbindings", b'{"format": "jui-codeview-keys", "version": 1, "bindings": []}\n'),
    ("ok", b'{"format": "jui-codeview-keys", "version": 1, "bindings": {"board.toggle": ["G"]}}\n')]
# 03 3.5.6: a regular file (a link followed) of at most 256 KiB; ok's body padded to the limit and one byte over it
KEYMAP_LIMIT = 256 * 1024
KEYMAP_FILES += [
    ("limit", KEYMAP_FILES[-1][1][:-1] + b" " * (KEYMAP_LIMIT - len(KEYMAP_FILES[-1][1])) + b"\n"),
    ("link", "link"), ("big", KEYMAP_FILES[-1][1][:-1] + b" " * (KEYMAP_LIMIT + 1 - len(KEYMAP_FILES[-1][1])) + b"\n"),
    ("fifo", "fifo")]


# 12: a scenario's launch with no keys.json says so, and that it takes classic, in these two lines of stderr (03 3.5.6)
KEYMAP_SCENARIO_STDERR = ["KEYMAP read=off path=-", "KEYMAP preset=classic from=scenario"]
# 18 (15.1): keys.json with the preset fps and nothing else
KEYMAP_FPS_INPUT = {"format": "jui-codeview-keys", "version": 1, "preset": "fps"}
# 23 (15.11, 15.12): the layouts with sequences, each with keys.json naming it and nothing else
KEYMAP_LAYOUTS = ("vim", "emacs", "wordstar")
# 24 (15.11): sequences in keys.json, one launch each. In classic: written beside single keys (their beginnings taken off
# what the layout has there), refused ones (a list's action, one held, Esc, a button, five keys, two spaces, cmd+q in one,
# ? first), two written that begin alike and the same one twice. In vim: a single key that begins the layout's
KEYMAP_SEQS_FILES = [
    ("seqs-classic", {"format": "jui-codeview-keys", "version": 1, "bindings": {
        "page.top": ["g g", "home"], "tab.next": ["g t"], "review.approve": ["space a"], "page.halfDown": ["ctrl+d"],
        "overlay.close": ["escape", "z z"], "chat.wheel": ["V V"], "find.prev": ["escape x"], "tab.close": ["mouse4 x"],
        "file.quickOpen": ["a b c d e"], "find.next": ["n  n"], "jump.test": ["? t", "ctrl+x cmd+q", "T"],
        "diff.toggleView": ["ctrl+x v"], "peek.open": ["ctrl+x v w"], "mode.tree": ["ctrl+x v", "t"]}}),
    ("seqs-vim", {"format": "jui-codeview-keys", "version": 1, "preset": "vim", "bindings": {
        "chat.toggle": ["g"], "item.fold": ["space"], "page.top": ["home", "g g"], "fold.open": ["z o", "z o", "z"]}}),
    # two of the file's own meet: the one that goes (board.toggle's g) takes none of the layout's g g, g d, g t with it
    ("seqs-vim-own", {"format": "jui-codeview-keys", "version": 1, "preset": "vim", "bindings": {
        "board.toggle": ["g"], "jump.test": ["g D"]}})]
# 19 (15.1, 3.5.6): the preset classic; one that is not there, with a binding put on the default (classic in a
# scenario); null
KEYMAP_PRESET_FILES = [
    ("preset-classic", {"format": "jui-codeview-keys", "version": 1, "preset": "classic"}),
    # a misspelled id too: its problem comes after the preset's, which is first (insert, not append; 3.5.6)
    ("preset-unknown", {"format": "jui-codeview-keys", "version": 1, "preset": "wasd", "bindings": {"board.toggle": ["G"], "board.toogle": ["x"]}}),
    ("preset-null", {"format": "jui-codeview-keys", "version": 1, "preset": None})]


def check_keys_json(readme_rows):
    """03 11.2 T18 9-14, 18, 19, 21, 22: keys.json's problems, the help's notice and stderr's KEYMAP lines (errors), how a file is read
    (files), keys put elsewhere (rebind), the state folder's keys.json not read in a scenario (statedir), every text with
    keys moved (texts 13a, fallback 13b, updown 13c, fieldnamed 13d, fps-conflict 13e, fps-updown 13f, sides 13g), the
    mouse (pointer), the layout fps (18, with README's tables: readme_rows has classic's rows), the preset's other values
    (19), the mouse's buttons (21, I 3.5), the repeat's speed (22, I 3.6), the layout vim (23) and sequences (24, 15.11). No input byte changes. Removed at
    the end: the input files, the link and the FIFO made here and the statedir keys.json (os.remove; the folders stay)."""
    kdir = os.path.join(BUILD, "verify-out", "keymap")
    os.makedirs(kdir, exist_ok=True)
    made = []

    def put(path, body):
        open(path, "wb").write(body)
        made.append(path)
        return path

    def same_bytes(what, path, body):
        if open(path, "rb").read() != body:
            raise AssertionError(f"{what}: {os.path.basename(path)} was changed")

    try:
        # 9 errors
        body = (json.dumps(KEYMAP_ERRORS_INPUT, ensure_ascii=False, indent=1) + "\n").encode()
        p = put(os.path.join(kdir, KEYMAP_ERRORS_FILE), body)
        lines = keymap_run("KEYMAP-errors", "errors", keys=p)
        exact("K-errors", [l for l in lines if l.startswith("VERIFY keymap")])
        exact("K-errors-stderr", keymap_stderr("KEYMAP-errors", p))
        table, at = [l for l in blocks_of(lines).get("VKEYMAP-table", []) if l.startswith("KEYTABLE ")], 0
        for id_, tail in KEYMAP_ERRORS_TABLE:
            rx = re.compile(rf"KEYTABLE {re.escape(id_)} scope=\S+ {re.escape(tail)}")
            hit = next((i for i in range(at, len(table)) if rx.fullmatch(table[i])), None)
            if hit is None:
                raise AssertionError(f"errors: no KEYTABLE {id_} … {tail} (in order)")
            at = hit + 1
        same_bytes("errors", p, body)
        # 10 files
        got, words = [], []
        for name, fbody in KEYMAP_FILES:
            p = os.path.join(kdir, name + ".json")
            if fbody in ("fifo", "link"):
                if os.path.lexists(p):            # one left by a stopped run of this step
                    os.remove(p)
                if fbody == "fifo":
                    os.mkfifo(p)
                else:
                    os.symlink(os.path.join(kdir, "limit.json"), p)
                made.append(p)
            elif fbody is None:
                if os.path.exists(p):
                    raise AssertionError(f"files: {name}.json is there")
            else:
                put(p, fbody)
            lines = keymap_run("KEYMAP-files-" + name, "files", keys=p)
            read = next((l[len("VERIFY keymap: read="):] for l in lines if l.startswith("VERIFY keymap: read=")), "?")
            probs = [m for m in (KEYMAP_PROBLEM.match(l) for l in lines) if m]
            got.append(" ".join([name, "read=" + read] + [m.group(1) for m in probs]))
            for m in probs:
                w = f"text {m.group(1)} '{m.group(4)}'"
                if w not in words:
                    words.append(w)
            if name in ("ok", "limit", "link") and "KEYTABLE board.toggle scope=global keys='G'" not in lines:
                raise AssertionError(f"files: {name} did not give KEYTABLE board.toggle scope=global keys='G'")
            if isinstance(fbody, bytes):
                same_bytes("files", p, fbody)
        exact("K-files", got + words)
        # 11 rebind
        body = (json.dumps(KEYMAP_REBIND_INPUT) + "\n").encode()
        p = put(os.path.join(kdir, "rebind.json"), body)
        lines = keymap_run("KEYMAP-rebind", "rebind", keys=p)
        bad = ui_compare("K-rebind", lines, {})
        if bad:
            raise AssertionError(f"K-rebind: {bad}")
        same_bytes("rebind", p, body)
        # 12 statedir: the same keys.json in the state folder, no --keys: not read; the default state folder only listed
        st = os.path.join(BUILD, "verify-out", "state-keymap-statedir")
        os.makedirs(st, exist_ok=True)
        p = put(os.path.join(st, "keys.json"), body)
        home = os.path.join(os.path.expanduser("~"), ".local", "state", "jui-codeview")
        before = listing(home)
        lines = keymap_run("KEYMAP-statedir", "statedir")
        bad = ui_compare("K-statedir", lines, {})
        if bad:
            raise AssertionError(f"K-statedir: {bad}")
        same_bytes("statedir", p, body)
        if keymap_stderr("KEYMAP-statedir") != KEYMAP_SCENARIO_STDERR:
            raise AssertionError(f"statedir: stderr's KEYMAP lines are {keymap_stderr('KEYMAP-statedir')}, not {KEYMAP_SCENARIO_STDERR}")
        after = listing(home)
        if after != before:
            b, a = before or {}, after or {}
            names = sorted(set(b) ^ set(a) | {n for n in b if n in a and a[n] != b[n]})
            raise AssertionError("statedir: the default state folder changed: " + ", ".join(names[:10]))
        print("KEYCHECK statedir same")
        # 13a texts, 13b fallback, 13c updown, 13d fieldnamed, 13e fps-conflict, 13f fps-updown, 13g sides: every text (KEYTEXT, flat then with marks) with keys put elsewhere, exactly; the marks
        # filled with the run's labels are its texts
        for rid, name, inp in (("KEYMAP-texts", "K-texts-rebind", KEYMAP_TEXTS_INPUT),
                               ("KEYMAP-fallback", "K-texts-fallback", KEYMAP_FALLBACK_INPUT),
                               ("KEYMAP-updown", "K-texts-updown", KEYMAP_UPDOWN_INPUT),
                               ("KEYMAP-fieldnamed", "K-texts-fieldnamed", KEYMAP_FIELDNAMED_INPUT),
                               ("KEYMAP-fpsconflict", "K-texts-fps-conflict", KEYMAP_FPS_CONFLICT_INPUT),
                               ("KEYMAP-fpsupdown", "K-texts-fps-updown", KEYMAP_FPS_UPDOWN_INPUT),
                               ("KEYMAP-sides", "K-texts-sides", KEYMAP_SIDES_INPUT)):
            body = (json.dumps(inp) + "\n").encode()
            p = put(os.path.join(kdir, rid[len("KEYMAP-"):] + ".json"), body)
            lines = keymap_run(rid, "texts", keys=p)
            exact(name, [l for l in lines if l.startswith(("VERIFY keymap", "KEYTEXT "))
                         or l in ("VDUMP begin VKEYMAP-text", "VDUMP begin VKEYMAP-probe")])
            b = blocks_of(lines)
            try:
                key_fill_compare(key_texts(b.get("VKEYMAP-text", [])), key_texts(b.get("VKEYMAP-probe", [])),
                                 key_labels(b.get("VKEYMAP-labels", [])))
            except AssertionError as e:
                raise AssertionError(f"{name}: {e}")
            same_bytes(rid, p, body)
        # 14 pointer (03 3.5.7): the forms and modifiers a mouse action takes (a files launch); then the modifiers
        # matched, ⌘-click does nothing, ⌥⌘-click is b, ⌘ with the wheel zooms the board and the wheel alone does not
        body = (json.dumps(KEYMAP_POINTER_FORMS_INPUT) + "\n").encode()
        p = put(os.path.join(kdir, "pointer-forms.json"), body)
        lines = keymap_run("KEYMAP-pointer-forms", "files", keys=p)
        exact("K-pointer-forms", [l for l in lines if l.startswith(("VERIFY keymap", "KEYTABLE pointer."))])
        same_bytes("pointer-forms", p, body)
        body = (json.dumps(KEYMAP_POINTER_INPUT) + "\n").encode()
        p = put(os.path.join(kdir, "pointer.json"), body)
        lines = keymap_run("KEYMAP-pointer", "pointer", keys=p)
        bad = ui_compare("K-pointer", lines, {})
        if bad:
            raise AssertionError(f"K-pointer: {bad}")
        if lines.count("VERIFY pointer hit=same") != 2:
            raise AssertionError("pointer: not two lines VERIFY pointer hit=same")
        f = {t: state_fields(lines, "KEYMAP-pointer-" + t) or {} for t in ("1-b", "2-back", "3-cmdclick", "4-optcmdclick")}
        for k in ("page", "sel", "tabs", "overlay"):
            if f["3-cmdclick"].get(k) != f["2-back"].get(k):
                raise AssertionError(f"pointer: the ⌘-click changed {k}: {f['2-back'].get(k)} -> {f['3-cmdclick'].get(k)}")
        for k in ("page", "doc", "overlay"):
            if f["4-optcmdclick"].get(k) != f["1-b"].get(k):
                raise AssertionError(f"pointer: the ⌥⌘-click's {k} is {f['4-optcmdclick'].get(k)}, b's is {f['1-b'].get(k)}")
        h = next((l for l in lines if l.startswith("KEYTEXT help#08 ")), "")
        if not h.endswith("（⌥⌘クリック）"):
            raise AssertionError(f"pointer: {h!r} does not end with （⌥⌘クリック）")
        # 11 5k: the help's row of pointer.panel, by its key as this input shows it, with its ⌃-click (⌃ before ⌥) and
        # board.deselect's key to go back in one bracket
        if not any(l.startswith("KEYTEXT help#") and "⌥右クリック" in l and l.endswith("（⌃⌥クリックも。Esc で戻る）") for l in lines):
            raise AssertionError("pointer: no help row of pointer.panel")
        same_bytes("pointer", p, body)
        # 18 fps (15.1): the grid, the table, every text and with marks, exactly; the marks filled are the texts; stderr
        # says fps from keys.json; g held down does nothing, g once opens the board; README's two tables
        body = (json.dumps(KEYMAP_FPS_INPUT) + "\n").encode()
        p = put(os.path.join(kdir, "fps.json"), body)
        lines = keymap_run("KEYMAP-fps", "fps", keys=p)
        b = blocks_of(lines)
        for blk in ("VKEYMAP-grid", "VKEYMAP-fulltable", "VKEYMAP-text", "VKEYMAP-probe", "VKEYMAP-held"):
            if blk not in b:
                raise AssertionError(f"fps: no VDUMP block {blk}")
        exact("K-fps-grid", [l for l in b["VKEYMAP-grid"] if l.startswith("KEYGRID ")])
        table = [l for l in b["VKEYMAP-fulltable"] if l.startswith(("KEYTABLE ", "KEYLABEL ", "KEYCHECK "))]
        exact("K-fps-table", table)
        exact("K-fps-text", [l for l in b["VKEYMAP-text"] if l.startswith("KEYTEXT ")])
        exact("K-fps-probe", [l for l in b["VKEYMAP-probe"] if l.startswith("KEYTEXT ")])
        labels = key_labels(table)
        try:
            key_fill_compare(key_texts(b["VKEYMAP-text"]), key_texts(b["VKEYMAP-probe"]), labels)
        except AssertionError as e:
            raise AssertionError(f"K-fps-probe: {e}")
        if list(key_texts(b["VKEYMAP-text"])) != list(key_texts(b["VKEYMAP-probe"])):
            raise AssertionError("K-fps-probe: the names are not those of K-fps-text, in the same order")
        want = ["KEYMAP read=ok path=<keys>", "KEYMAP preset=fps from=keys.json"]
        if keymap_stderr("KEYMAP-fps", p) != want:
            raise AssertionError(f"fps: stderr's KEYMAP lines are {keymap_stderr('KEYMAP-fps', p)}, not {want}")
        f = {t: state_fields(lines, "KEYMAP-fps-" + t) or {} for t in ("0", "1-g-held", "2-g")}
        # the spec page is page=file in VERIFY's state line
        if [f[t].get("page") for t in ("0", "1-g-held", "2-g")] != ["file", "file", "board"]:
            raise AssertionError("fps: the pages of g held down and g once are "
                                 + ", ".join(f"{t}={f[t].get('page')}" for t in ("0", "1-g-held", "2-g")) + ", not file, file, board")
        same_bytes("fps", p, body)
        readme_rows = {**readme_rows, "fps": key_help_rows(b["VKEYMAP-probe"], labels)}
        # 23 vim, emacs and wordstar (15.11, 15.12): as fps; then their sequences through the key input alone (K-<name>-seqs)
        # and the window (K-<name>-live)
        for name in KEYMAP_LAYOUTS:
            body = (json.dumps({**KEYMAP_FPS_INPUT, "preset": name}) + "\n").encode()
            p = put(os.path.join(kdir, name + ".json"), body)
            lines = keymap_run("KEYMAP-" + name, name, keys=p)
            b = blocks_of(lines)
            for blk in ("VKEYMAP-grid", "VKEYMAP-fulltable", "VKEYMAP-text", "VKEYMAP-probe", "VKEYMAP-seqs", "VKEYMAP-live"):
                if blk not in b:
                    raise AssertionError(f"{name}: no VDUMP block {blk}")
            exact(f"K-{name}-grid", [l for l in b["VKEYMAP-grid"] if l.startswith("KEYGRID ")])
            table = [l for l in b["VKEYMAP-fulltable"] if l.startswith(("KEYTABLE ", "KEYLABEL ", "KEYCHECK "))]
            exact(f"K-{name}-table", table)
            exact(f"K-{name}-text", [l for l in b["VKEYMAP-text"] if l.startswith("KEYTEXT ")])
            exact(f"K-{name}-probe", [l for l in b["VKEYMAP-probe"] if l.startswith("KEYTEXT ")])
            labels = key_labels(table)
            try:
                key_fill_compare(key_texts(b["VKEYMAP-text"]), key_texts(b["VKEYMAP-probe"]), labels)
            except AssertionError as e:
                raise AssertionError(f"K-{name}-probe: {e}")
            exact(f"K-{name}-seqs", [l for l in b["VKEYMAP-seqs"] if l.startswith("KEYSEQ ")])
            exact(f"K-{name}-live", [l for l in b["VKEYMAP-live"] if l.startswith(("KEYLIVE ", "SEQ "))])
            want = ["KEYMAP read=ok path=<keys>", f"KEYMAP preset={name} from=keys.json"]
            if keymap_stderr("KEYMAP-" + name, p) != want:
                raise AssertionError(f"{name}: stderr's KEYMAP lines are {keymap_stderr('KEYMAP-' + name, p)}, not {want}")
            same_bytes(name, p, body)
            readme_rows[name] = key_help_rows(b["VKEYMAP-probe"], labels)
        check_readme_keys(readme_rows)
        # 24 sequences in keys.json (15.11): the problems, the table's lines with sequences or of the ids named
        got = []
        for name, inp in KEYMAP_SEQS_FILES:
            body = (json.dumps(inp) + "\n").encode()
            p = put(os.path.join(kdir, name + ".json"), body)
            lines = keymap_run("KEYMAP-" + name, "files", keys=p)
            ids = set(inp["bindings"]) | {"board.toggle", "item.fold", "noise.toggle", "page.top", "jump.binding"}
            got.append(name)
            got += [l for l in lines if l.startswith("VERIFY keymap") or l.startswith("KEYTABLE ") and l.split(" ")[1] in ids]
            same_bytes(name, p, body)
        exact("K-seqs", got)
        # 19 the preset's other values (15.1, 3.5.6): what was read, the problems, the layout and its source on stderr
        got = []
        for name, inp in KEYMAP_PRESET_FILES:
            body = (json.dumps(inp) + "\n").encode()
            p = put(os.path.join(kdir, name + ".json"), body)
            lines = keymap_run("KEYMAP-" + name, "files", keys=p)
            got.append(name)
            got += [l for l in lines if l.startswith(("VERIFY keymap", "KEYTABLE board.toggle "))]
            got += keymap_stderr("KEYMAP-" + name, p)
            same_bytes(name, p, body)
        exact("K-preset-files", got)
        # 21 the mouse's buttons (I 3.5): what was read, the problems, the table's lines of the ids written and of
        # history.back (the default a button was taken from) and chat.talk (the default kept across the scopes)
        body = (json.dumps(KEYMAP_MOUSE_INPUT) + "\n").encode()
        p = put(os.path.join(kdir, "mouse.json"), body)
        lines = keymap_run("KEYMAP-mouse", "files", keys=p)
        ids = set(KEYMAP_MOUSE_INPUT["bindings"]) | {"history.back", "chat.talk"}
        exact("K-mouse", [l for l in lines if l.startswith("VERIFY keymap")
                          or (l.startswith("KEYTABLE ") and l.split(" ")[1] in ids)])
        same_bytes("mouse", p, body)
        # 22 keys.json's repeat (I 3.6): per launch its name, what was read, the problems, the speed in effect, stderr's
        # KEYMAP lines
        got = []
        for name, inp in KEYMAP_REPEAT_FILES:
            body = (json.dumps(inp) + "\n").encode()
            p = put(os.path.join(kdir, name + ".json"), body)
            lines = keymap_run("KEYMAP-" + name, "repeat", keys=p)
            got.append(name)
            got += [l for l in lines if l.startswith(("VERIFY keymap", "KEYTIMING "))]
            got += keymap_stderr("KEYMAP-" + name, p)
            same_bytes(name, p, body)
        exact("K-repeat-fps", got)
    finally:
        for p in made:
            if os.path.lexists(p) and not os.path.isdir(p):
                os.remove(p)


def check_keymap(out):
    """03 11.2 T18: the key routing as a grid (K-grid), the cases of K-match, the action table (K-table, 03 3.5.2),
    the texts with keys (K-text, K-probe, 03 3.5.5), the source rule (03 3.5.8, with T18 15), keys.json (9-14), the
    wheel's way (K-wheel, 16)."""
    try:
        why = key_source_self_check()
        if why:
            raise AssertionError(f"the source rule's self-check does not pass ({why})")
        why = key_fill_self_check()
        if why:
            raise AssertionError(f"the fill comparison's self-check does not pass ({why})")
        lines = out["VKEYMAP"]
        blocks = blocks_of(lines)
        if "VKEYMAP-grid" not in blocks:
            raise AssertionError("no VDUMP block VKEYMAP-grid")
        got = [l for l in blocks["VKEYMAP-grid"] if l.startswith("KEYGRID ")]
        exact("K-grid", got)
        grid = keygrid(got)
        for w in expected_lines("K-match"):
            m = KEYMATCH_ROW.match(w)
            if not m:
                raise AssertionError(f"K-match: a line not read: {w!r}")
            ctx, key, mods, want = m.groups()
            if ctx not in KEY_CONTEXTS or key not in KEY_GRID_KEYS or mods not in KEY_MODS:
                raise AssertionError(f"K-match: {w!r} names a context, key or modifiers that the grid does not have")
            have = grid.get(ctx, {}).get((key, mods), "-")
            if have != want:
                raise AssertionError(f"K-match: {ctx} {key} {mods}: expected {want}, the grid has {have}")
        if "VKEYMAP-table" not in blocks:
            raise AssertionError("no VDUMP block VKEYMAP-table")
        table = [l for l in blocks["VKEYMAP-table"] if l.startswith(("KEYTABLE ", "KEYLABEL ", "KEYCHECK "))]
        exact("K-table", table)
        if "VKEYMAP-wheel" not in blocks:
            raise AssertionError("no VDUMP block VKEYMAP-wheel")
        exact("K-wheel", [l for l in blocks["VKEYMAP-wheel"] if l.startswith("KEYWHEEL ")])
        check_key_texts(blocks, key_labels(table))
        # 17: the layout a launch takes (KeyPreset.choose), the repeat mark, Caps Lock (15.1)
        # 20: the actions held (I 3.6)
        for b, name, head in (("VKEYMAP-preset", "K-preset", "KEYPRESET "), ("VKEYMAP-repeat", "K-repeat", "KEYREPEAT "),
                              ("VKEYMAP-caps", "K-caps", "KEYCAPS "), ("VKEYMAP-hold", "K-hold", "KEYHOLD ")):
            if b not in blocks:
                raise AssertionError(f"no VDUMP block {b}")
            exact(name, [l for l in blocks[b] if l.startswith(head)])
        readme_rows = {"classic": key_help_rows(blocks.get("VKEYMAP-probe", []), key_labels(table))}
        files = {os.path.basename(p): open(p, encoding="utf-8").read()
                 for p in sorted(os.path.join(TOP, "Sources", n) for n in os.listdir(os.path.join(TOP, "Sources")) if n.endswith(".swift"))}
        bad = key_source_rule(files)
        if bad:
            raise AssertionError(f"the source rule (03 3.5.8): {len(bad)} line(s): " + " | ".join(bad[:5]))
        why = key_source_allowed_check()
        if why:
            raise AssertionError(f"T18 15: {why}")
        check_keys_json(readme_rows)
    except AssertionError as e:
        return f"T18: {e}"
    except RuntimeError as e:
        return str(e)
    return None


def check_v2_42(out):
    """09 V2-42 (11 5n, I11): board.freeLook. Each appearance's VFREE lines (each step's right pane, part under the
    pointer, selection, the pane's heading and the band's notice, and what the key input decided), line for line; the
    still of the part under the pointer in each"""
    try:
        for rid in ("VFREE-dark", "VFREE-light"):
            try:
                exact("V2-42", [l for l in out.get(rid) or [] if l.startswith("VFREE ")])
            except AssertionError as e:
                raise AssertionError(f"{rid}: {e}")
            still = os.path.join(BUILD, "verify-out", "shots", rid, "VFREE-peek.png")
            if "STATE VFREE-peek" not in (out.get(rid) or []) or not os.path.isfile(still):
                raise AssertionError(f"{rid}: no still {os.path.relpath(still, TOP)}")
    except AssertionError as e:
        return f"V2-42: {e}"
    return None


def check_v2_44(out):
    """09 V2-44 (I10, 03 15.9): the feed of corner notifications without viz. Each appearance's VFEED lines (the rows
    and their opacity, where it is and the corner remembered, the status bar's line, the squares flashing, 「通知」), line
    for line; the still of 4 rows in each; prefs.json as the run left it (its state folder): feedCorner top-left,
    feedHidden true"""
    try:
        for rid in ("VFEED-dark", "VFEED-light"):
            try:
                exact("V2-44", [l for l in out.get(rid) or [] if l.startswith("VFEED ")])
            except AssertionError as e:
                raise AssertionError(f"{rid}: {e}")
            still = os.path.join(BUILD, "verify-out", "shots", rid, "VFEED-rows.png")
            if "STATE VFEED-rows" not in (out.get(rid) or []) or not os.path.isfile(still):
                raise AssertionError(f"{rid}: no still {os.path.relpath(still, TOP)}")
            p = os.path.join(BUILD, "verify-out", "prefs-" + rid + ".json")
            got = json.load(open(p, encoding="utf-8")) if os.path.isfile(p) else None
            if not got or (got.get("feedCorner"), got.get("feedHidden")) != ("top-left", True):
                raise AssertionError(f"{rid}: prefs.json {got}")
    except AssertionError as e:
        return f"V2-44: {e}"
    return None


# 09 V2-46: what each VHELP line must say, written by hand: the key rows (fps's default 43, classic's 31: K-fps-text
# and K-text's help lines) and the body's width (the overlay's 820 less 32, at both window sizes); vim's 46
# (K-vim-text), emacs's 49, wordstar's 48 and the still of a sequence waiting, with its line's beginning
VHELP_WANT = {"VHELP": {"1440x900": (43, 788), "1920x972": (43, 788)}, "VHELP-classic": {"classic-1440x900": (31, 788)},
              "VHELP-vim": {"1440x900": (46, 788), "1920x972": (46, 788), "waiting": "fits=true review=true band=0,0 whole=true early=false Space …"},
              "VHELP-emacs": {"1440x900": (49, 1048), "1920x972": (49, 1048), "waiting": "fits=false review=false band=2,2 whole=true early=false Ctrl-C …"},
              "VHELP-wordstar": {"1440x900": (48, 1048), "1920x972": (48, 1048), "waiting": "fits=false review=false band=2,2 whole=true early=false Ctrl-O …"}}


def check_v2_46(out):
    """09 V2-46 (later-c C3; the completion's V6-40): the key list's descriptions start at one column in every row and
    wrap under it. Each VHELP line: the rows and the width as written above; every row is a paragraph whose one tab stop
    and hanging indent are the column; its keys, measured in the font the body sets on them, end before it; the column
    leaves the descriptions more than half of the body's width; a still each"""
    try:
        for rid, sizes in VHELP_WANT.items():
            lines = out.get(rid) or []
            for size, want in sizes.items():
                still = os.path.join(BUILD, "verify-out", "shots", rid, f"VHELP-{size}.png")
                if isinstance(want, str):
                    if not os.path.isfile(still):
                        raise AssertionError(f"{rid}: no still {os.path.relpath(still, TOP)}")
                    got = next((x for x in lines if x.startswith("VHELP waiting ")), "no line")
                    if not got.startswith("VHELP waiting " + want):
                        raise AssertionError(f"{rid}: the waiting sequence's keys at 1440: {got}, not {want}")
                    if "VHELP given up band=false" not in lines:
                        raise AssertionError(f"{rid}: the band is there after the sequence")
                    # 03 15.12: the window 1100 x 620: the key list inside it, scrolled to its end and back
                    low = next((x for x in lines if x.startswith("VHELP low ")), "no line")
                    if not low.startswith("VHELP low over=true inside=true end=true top=true ↑↓ ") or "で送る" not in low:
                        raise AssertionError(f"{rid}: the key list in a low window: {low}")
                    # the window's size changed under the list: its height, what is over and its hint as if opened there
                    size = next((x for x in lines if x.startswith("VHELP resized ")), "no line")
                    if size != "VHELP resized narrow=true wide=true other=true":
                        raise AssertionError(f"{rid}: the key list in a window whose size changed: {size}")
                    continue
                rows, width = want
                l = next((x for x in lines if x.startswith(f"VHELP {size} ")), None)
                if l is None:
                    raise AssertionError(f"no VHELP {size} line")
                v = dict(kv.split("=", 1) for kv in l.split()[2:])
                if int(v["rows"]) != rows or int(v["width"]) != width:
                    raise AssertionError(f"{size}: rows={v['rows']} width={v['width']}, not {rows} and {width} ({l})")
                for k in ("tab", "indent", "fits"):
                    if int(v[k]) != rows:
                        raise AssertionError(f"{size}: {k}={v[k]} of {rows} rows ({l})")
                if not int(v["keysMax"]) < int(v["col"]) or not int(v["col"]) * 2 < width:
                    raise AssertionError(f"{size}: the column ({l})")
                if f"STATE VHELP-{size}" not in lines or not os.path.isfile(still):
                    raise AssertionError(f"no still {os.path.relpath(still, TOP)}")
    except (AssertionError, KeyError, ValueError) as e:
        return f"V2-46: {e}"
    return None


# the lines of VHOLD's blocks: the events and the scenes, then what the key input decided (KeyOut.line)
VHOLD_HEADS = ("VHOLD ", "HOLD ", "TAP ", "LONG ", "REPEAT ")


def check_v2_38(out):
    """09 V2-38 (I 3.5, 3.6; 03 15.5): VHOLD's blocks VHOLD-pure and VHOLD-window, line for line. The key input's pure
    part with events made in the scenario and its own clock (press and release, the releases that do not come, ⇧
    added, the Tab pair, ⌥ alone, fps's own repeat and its stops, the mouse's buttons, a window up, busy); then the
    window's entry and the connecting part with the scenario's clock (the canvas, presses and buttons done, going away
    by the notifications, the timer's repeat, the help's last line)"""
    b = blocks_of(out.get("VHOLD") or [])
    for name in ("VHOLD-pure", "VHOLD-window"):
        if name not in b:
            return f"V2-38: no VDUMP block {name}"
    try:
        exact("V2-38", [l for l in b["VHOLD-pure"] + b["VHOLD-window"] if l.startswith(VHOLD_HEADS) or l == "BUSY"])
    except AssertionError as e:
        return f"V2-38: {e}"
    return None


LOOK = re.compile(r"^VLOOK (\S+): sel=(.*?) faint=(.*?) lines=(\d+/\d+/\d+)$")
LOOK_DRAWN = re.compile(r"^VLOOK (\S+) drawn: faint=(.*?) boxes=(\d+) alpha=([-0-9.]+) lines=(\d+/\d+/\d+)$")


def look_drawn_mismatch(lines):
    """11 5h.9 (V2-30's 1, V2-34's 14): every VLOOK line (the model) has its drawn line (what was drawn) with the same
    faint parts and line tiers; a layer only when something is faint; something drawn. None when they agree."""
    drawn = {}
    for l in lines:
        m = LOOK_DRAWN.match(l)
        if m:
            drawn[m.group(1)] = m.groups()[1:]
    for l in lines:
        m = LOOK.match(l)
        if not m:
            continue
        tag, _, faint, tiers = m.groups()
        if tag not in drawn:
            return f"no drawn line for {tag}"
        dfaint, boxes, alpha, dtiers = drawn[tag]
        if dfaint != faint or dtiers != tiers:
            return f"{tag} drawn faint/lines differ"
        if (alpha == "-") != (faint == "-") or int(boxes) < 1:
            return f"{tag} alpha"
    return None


def check_v2_30(out):
    """11 5h.9: every VLOOK line (the model) has its drawn line (what was drawn) with the same faint parts and line tiers;
    a layer only when something is faint; something drawn."""
    for rid in ("VBOARD", "VKEYS", "VBOARD-rest"):
        bad = look_drawn_mismatch(out.get(rid) or [])
        if bad:
            return "V2-30: " + bad
    # a step that found no point to click would pass without clicking
    for l in out.get("VKEYS") or []:
        if l.startswith(("VERIFY V2-30 no ", "VERIFY no screen box")):
            return "V2-30: " + l
    # 2: clearing the selection (Esc, and a click on nothing) moves nothing, and something was faint before it
    states, whole = {}, {}
    for l in out.get("VKEYS") or []:
        m = re.match(r"VERIFY (V2-30-sel|V2-30-esc|V2-30-esc-none|V2-30-clear-1): .*? board=(\S+) .*? offset=(\S+) ", l)
        if m:
            states[m.group(1)] = m.groups()[1:]
            whole[m.group(1)] = l.split(": ", 1)[1]
    blocks = blocks_of(out.get("VKEYS") or [])
    # Esc with nothing selected: no pick, no scroll, no rebuilt board (its state line and its VDUMP lines as after the
    # first Esc; a block runs to the next "VDUMP begin", so the lines of the steps after it are left out)
    for tag in ("V2-30-esc", "V2-30-esc-none"):
        if tag not in whole:
            return "V2-30: no state line " + tag
        if tag not in blocks:
            return "V2-30: no VDUMP block " + tag
    if whole["V2-30-esc"] != whole["V2-30-esc-none"]:
        return "V2-30: Esc with nothing selected changed the state"
    if [l for l in blocks["V2-30-esc"] if l.startswith("VDUMP ")] != [l for l in blocks["V2-30-esc-none"] if l.startswith("VDUMP ")]:
        return "V2-30: Esc with nothing selected changed the board"

    def placed(blk):
        rects = {DUMP_PART.match(l).group(1): DUMP_PART.match(l).groups()[1:] for l in blk if DUMP_PART.match(l)}
        return ([l for l in blk if l.startswith(("VDUMP board ", "VDUMP edge ", "VDUMP band"))], rects)
    for tag, how in (("V2-30-esc", "Esc"), ("V2-30-clear-1", "clearing")):
        if "V2-30-sel" not in states or tag not in states:
            return "V2-30: no state line " + ("V2-30-sel" if "V2-30-sel" not in states else tag)
        if states["V2-30-sel"] != states[tag]:
            return f"V2-30: {how} changed the board size or the offset"
        sel, clear = blocks.get("V2-30-sel"), blocks.get(tag)
        if sel is None or clear is None:
            return "V2-30: no VDUMP block " + ("V2-30-sel" if sel is None else tag)
        a, b = placed(sel), placed(clear)
        for what, x, y in (("board, lines or band", a[0], b[0]), ("parts", a[1], b[1])):
            if x != y:
                return f"V2-30: {how} moved {what}"
    if not any(" faded=1 " in l for l in blocks["V2-30-sel"] if l.startswith("VDUMP part ")):
        return "V2-30: nothing faint before clearing"
    return None


DUMP_RELATED = re.compile(r"VDUMP related of='(.*)' shown=(\d+) total=(\d+)$")


def check_v2_31(out):
    """11 5i, V2-31: the parts shown are the ones not faint when the part was selected, fixed while it is on; the
    input is the whole input's share of them; the heading's dump keeps the whole screen's values; off gives back the
    same board; clearing the selection moves nothing; i with nothing to start from only beeps. Reads VBOARD only;
    starts no process."""
    lines = out.get("VBOARD") or []
    # 1
    for l in lines:
        if l.startswith("VERIFY V2-31 no "):
            return "V2-31: " + l
    blocks = blocks_of(lines)
    for t in ("0", "1", "2", "3", "sel", "clear", "reload", "5", "hfull", "h1", "h2", "h3"):
        if "V2-31-" + t not in blocks:
            return f"V2-31: no VDUMP block V2-31-{t}"
    b = {t: blocks["V2-31-" + t] for t in ("0", "1", "2", "3", "sel", "clear", "reload", "5", "hfull", "h1", "h2", "h3")}

    def parts(blk):
        return [(m, l) for l in blk for m in [DUMP_PART.match(l)] if m]

    def related(blk):
        rs = [m for m in map(DUMP_RELATED.match, blk) if m]
        return rs[0] if len(rs) == 1 else None

    def starting(blk, *heads):
        return [l for l in blk if l.startswith(heads)]

    # 2: the parts shown are the ones not faint with the part selected
    st0 = state_fields(lines, "V2-31-0")
    if st0 is None:
        return "V2-31: no state line V2-31-0"
    shown = {m.group(1) for m, _ in parts(b["1"])}
    calm = {m.group(1) for m, l in parts(b["0"]) if " faded=0 " in l}
    if shown != calm:
        return f"V2-31: V2-31-1 shows {sorted(shown)}, not the parts not faint in V2-31-0 {sorted(calm)}"
    r1 = related(b["1"])
    if r1 is None:
        return "V2-31: V2-31-1 has not one VDUMP related line"
    if r1.group(1) != st0.get("sel") or int(r1.group(2)) != len(shown) or int(r1.group(3)) != len(parts(b["0"])):
        return f"V2-31: V2-31-1 related of='{r1.group(1)}' shown={r1.group(2)} total={r1.group(3)}, wanted of='{st0.get('sel')}' shown={len(shown)} total={len(parts(b['0']))}"
    # 3: fixed while on: the same parts, rects and lines when another part is selected and when built again
    placed1 = ([m.groups() for m, _ in parts(b["1"])], starting(b["1"], "VDUMP edge "))
    for t in ("2", "3", "reload"):
        if ([m.groups() for m, _ in parts(b[t])], starting(b[t], "VDUMP edge ")) != placed1:
            return f"V2-31: V2-31-{t}: the parts, their rects or the lines differ from V2-31-1"
    # 4: the input is the whole input's share of S
    def inp(blk):
        vl = [l for l in blk if l.startswith("VLAYOUT input ")]
        return json.loads(vl[0][len("VLAYOUT input "):]) if len(vl) == 1 else None

    def names(blk):
        vl = [l for l in blk if l.startswith("VLAYOUT names ")]
        return json.loads(vl[0][len("VLAYOUT names "):]) if len(vl) == 1 else None

    def colw(blk):
        m = [m for m in map(DUMP_BOARD.match, blk) if m]
        return m[0].group(1) if m else None

    for whole, part in (("0", "1"), ("hfull", "h1"), ("hfull", "h2")):
        a, s, nm = inp(b[whole]), inp(b[part]), names(b[whole])
        if a is None or s is None or nm is None:
            return f"V2-31: V2-31-{whole} or V2-31-{part} has not one VLAYOUT input and names line"
        r = related(b[part])
        if r is None:
            return f"V2-31: V2-31-{part} has not one VDUMP related line"
        pid = [i for i, n in nm.items() if n == r.group(1)]
        if len(pid) != 1:
            return f"V2-31: V2-31-{part}: the part '{r.group(1)}' is not one id in V2-31-{whole}'s names"
        if s.get("name") != (a.get("name") or "") + "#related:" + pid[0]:
            return f"V2-31: V2-31-{part}: input name {s.get('name')!r}, not {a.get('name')!r} + '#related:' + {pid[0]!r}"
        ids = {p["id"] for p in s["parts"]}
        if len(ids) != int(r.group(2)):
            return f"V2-31: V2-31-{part}: {len(ids)} parts in the input, shown={r.group(2)}"
        keys = ("id", "col", "rest") + (("h",) if colw(b[whole]) == colw(b[part]) else ())
        want = [{k: p.get(k) for k in keys} for p in a["parts"] if p["id"] in ids]
        if [{k: p.get(k) for k in keys} for p in s["parts"]] != want:
            return f"V2-31: V2-31-{part}: the input's parts are not V2-31-{whole}'s parts of S in their order"
        if s["edges"] != [e for e in a["edges"] if e["from"] in ids and e["to"] in ids]:
            return f"V2-31: V2-31-{part}: the input's lines are not V2-31-{whole}'s lines with both ends in S"
        if s["open"] != (a["open"] and any(p.get("rest") for p in s["parts"])):
            return f"V2-31: V2-31-{part}: input open {s['open']}"
        for k in ("page", "titleW", "v", "group"):
            if s.get(k) != a.get(k):
                return f"V2-31: V2-31-{part}: input {k} differs from V2-31-{whole}"
    # 5
    for tag, blk in blocks.items():
        if tag.startswith("V2-31-"):
            for l in blk:
                if l.startswith("VDUMP edge ") and l.endswith(" pts=-"):
                    return f"V2-31: {tag}: a line not placed: {l[:120]}"
    # 6: the heading's dump: the whole screen's
    for whole, part in (("0", "1"), ("hfull", "h1")):
        if starting(b[whole], "VDUMP boardhead ", "VDUMP notice ") != starting(b[part], "VDUMP boardhead ", "VDUMP notice "):
            return f"V2-31: V2-31-{part}: the heading's dump differs from V2-31-{whole}"
    # 7: off gives back the same board
    if starting(b["5"], "VDUMP ", "VLAYOUT ") != starting(b["0"], "VDUMP ", "VLAYOUT "):
        return "V2-31: V2-31-5 differs from V2-31-0"
    # 8: clearing the selection moves nothing and keeps it on
    s_sel, s_clear = state_fields(lines, "V2-31-sel"), state_fields(lines, "V2-31-clear")
    if s_sel is None or s_clear is None:
        return "V2-31: no state line V2-31-sel or V2-31-clear"
    if (s_sel.get("board"), s_sel.get("offset")) != (s_clear.get("board"), s_clear.get("offset")):
        return "V2-31: clearing changed the board size or the offset"

    def placed(blk):
        return ([l for l in blk if l.startswith(("VDUMP board ", "VDUMP edge ", "VDUMP band", "VDUMP related "))],
                {m.group(1): m.groups()[1:] for m, _ in parts(blk)})
    if placed(b["sel"]) != placed(b["clear"]):
        return "V2-31: clearing moved the board, the parts, the lines, the band or the filter"
    # 9: nothing to start from: a beep only
    for x, y in (("V2-31-none0", "V2-31-none"), ("V2-31-h0pre", "V2-31-h0")):
        sx, sy = state_fields(lines, x), state_fields(lines, y)
        if sx is None or sy is None:
            return f"V2-31: no state line {x if sx is None else y}"
        if sx.get("status") != sy.get("status"):
            return f"V2-31: {y}: the status differs from {x}"
        if "関連する部品のみ" in (sy.get("status") or ""):
            return f"V2-31: {y}: the status says the filter"
    # 10: the button's double click: the first press moved the button away from the pointer, the second pressed it
    # again (on, off and on), the selection stays and no part detail is opened
    m = [re.fullmatch(r"VERIFY V2-31-dbl first relatedOnly=(\d) under=(\d)", l) for l in lines]
    m = [x for x in m if x]
    if len(m) != 1:
        return "V2-31: no line VERIFY V2-31-dbl first"
    if m[0].groups() != ("0", "0"):
        return f"V2-31: the first press of the double click: relatedOnly={m[0].group(1)} under={m[0].group(2)} (wanted 0 0)"
    d0, d1 = state_fields(lines, "V2-31-dbl0"), state_fields(lines, "V2-31-dbl")
    if d0 is None or d1 is None:
        return f"V2-31: no state line {'V2-31-dbl0' if d0 is None else 'V2-31-dbl'}"
    for k in ("relatedOnly", "sel", "tabs", "page"):
        if d0.get(k) != d1.get(k):
            return f"V2-31: after the double click {k}={d1.get(k)}, before {d0.get(k)}"
    # a second click later than the interval is hit-tested: the button is not under it, so the filter stays off
    t0, t1 = state_fields(lines, "V2-31-dbltime0"), state_fields(lines, "V2-31-dbltime")
    if t0 is None or t1 is None:
        return f"V2-31: no state line {'V2-31-dbltime0' if t0 is None else 'V2-31-dbltime'}"
    if (t0.get("relatedOnly"), t1.get("relatedOnly")) != ("1", "0"):
        return f"V2-31: the click after the interval: relatedOnly {t0.get('relatedOnly')} -> {t1.get('relatedOnly')} (wanted 1 -> 0)"
    for k in ("sel", "tabs", "page"):
        if t0.get(k) != t1.get(k):
            return f"V2-31: after the click after the interval {k}={t1.get(k)}, before {t0.get(k)}"
    # 11 (E12): no tag among the parts shown: f does not turn on
    f0, f1 = state_fields(lines, "V2-31-ftag0"), state_fields(lines, "V2-31-ftag")
    if f0 is None or f1 is None:
        return f"V2-31: no state line {'V2-31-ftag0' if f0 is None else 'V2-31-ftag'}"
    if (f0.get("relatedOnly"), f1.get("relatedOnly"), f1.get("changedOnly")) != ("1", "1", "0"):
        return f"V2-31: V2-31-ftag: relatedOnly={f1.get('relatedOnly')} changedOnly={f1.get('changedOnly')} (wanted 1 0)"
    # f on first, then that part and i: both on; f turns it off (the buttons' looks are in the expected file)
    g1, g2 = state_fields(lines, "V2-31-fon"), state_fields(lines, "V2-31-foff")
    if g1 is None or g2 is None:
        return f"V2-31: no state line {'V2-31-fon' if g1 is None else 'V2-31-foff'}"
    if g1.get("sel") != f0.get("sel") or (g1.get("changedOnly"), g1.get("relatedOnly")) != ("1", "1"):
        return f"V2-31: V2-31-fon: sel={g1.get('sel')} changedOnly={g1.get('changedOnly')} relatedOnly={g1.get('relatedOnly')} (wanted {f0.get('sel')} 1 1)"
    if (g2.get("changedOnly"), g2.get("relatedOnly")) != ("0", "1"):
        return f"V2-31: V2-31-foff: changedOnly={g2.get('changedOnly')} relatedOnly={g2.get('relatedOnly')} (wanted 0 1)"
    # 12: built again with the group closed: the selection went to the method, whose box is drawn and in view
    h4, r2 = state_fields(lines, "V2-31-h4"), related(b["h2"])
    if h4 is None:
        return "V2-31: no state line V2-31-h4"
    if (h4.get("sel"), h4.get("relatedOnly"), h4.get("selVisible")) != (r2.group(1), "1", "1"):
        return f"V2-31: V2-31-h4: sel={h4.get('sel')} relatedOnly={h4.get('relatedOnly')} selVisible={h4.get('selVisible')} (wanted {r2.group(1)} 1 1)"
    return None


LOOK_PANEL = re.compile(r"^VLOOK (\S+) panel: part=(.*?) ring=([01]) faint=([01])$")
PANEL_LINE = re.compile(r"^VERIFY panel (\S+): part=(.*?) head='(.*?)' sub='(.*?)' footer='(.*)'$")
V2_34_WANT = re.compile(r"^VERIFY V2-34 (b|T|T0|loc|g) want=(\S+)(?: sel=(\S+))?$")
# what a right click must leave as it was (11 5k.6, V2-34's 2)
V2_34_STEADY = ("sel", "lit", "scope", "strong", "tone", "caption", "crumb", "changedOnly", "board", "offset")


def check_v2_34(out):
    """11 5k.6: a right click shows its part in the right pane and moves nothing else; the pane's lines, the hint, what
    the keys open, what ends it and what keeps it, the outline, scene by scene (the expected file holds the lines)."""
    lines = out.get("VKEYS-panel") or []
    # 1: a step that could not press or wait
    for l in lines:
        if l.startswith(("VERIFY V2-34 no ", "VERIFY no screen box", "VERIFY no part ", "VERIFY no group", "VERIFY no row",
                         "VERIFY timeout")):
            return "V2-34: " + l
    st = {}

    def state(tag):
        if tag not in st:
            st[tag] = state_fields(lines, tag)
        if st[tag] is None:
            raise LookupError(tag)
        return st[tag]
    try:
        s0 = state("V2-34-0")
        # 2: the selection and the figure stay
        for tag in ("V2-34-1", "V2-34-3", "V2-34-2-closed", "V2-34-7-ctrl", "V2-34-7-ctrlcmd", "V2-34-12-pane", "V2-34-14-y"):
            s = state(tag)
            for k in V2_34_STEADY:
                if tag not in ("V2-34-1", "V2-34-3") and k in ("board", "offset"):
                    continue
                if s.get(k) != s0.get(k):
                    return f"V2-34: {tag} changed {k}: {s0.get(k)!r} -> {s.get(k)!r}"
        # 2 (step 6): the buttons press nothing: the board's size and its scroll are near's, and the related-only
        # filter is as it was (canvas= does not change with the zoom; the right-clicked zoom button is the fit one,
        # which scrolls; + and - zoom on the next turn, after the state line)
        for tag, keys in (("V2-34-6-buttons", ("board", "offset")), ("V2-34-6-related", ("board", "offset", "relatedOnly"))):
            for k in keys:
                if state(tag).get(k) != state("V2-34-6-near").get(k):
                    return f"V2-34: {tag}'s {k} is {state(tag).get(k)}, near's is {state('V2-34-6-near').get(k)}"
        # 2b (B3): the pane's scroll as it was set, after a rebuild of the same part
        scroll = {m.group(1): m.group(2) for m in (re.match(r"VERIFY (V2-34-16-(?:set|scroll)) panelScroll=(\S+)$", l) for l in lines) if m}
        if len(scroll) != 2 or scroll["V2-34-16-set"] != scroll["V2-34-16-scroll"]:
            return f"V2-34: the pane's scroll after the rebuild is {scroll.get('V2-34-16-scroll')}, set {scroll.get('V2-34-16-set')}"
        # 3: the figure's dump
        blocks = blocks_of(lines)

        def dump(tag):
            if tag not in blocks:
                raise LookupError("VDUMP block " + tag)
            return [l for l in blocks[tag] if l.startswith("VDUMP ")]
        for tag in ("V2-34-1", "V2-34-3"):
            if dump(tag) != dump("V2-34-0"):
                return f"V2-34: {tag}'s VDUMP block differs from V2-34-0's"
        # 4: what is faint
        looks = {m.group(1): m.groups()[1:] for m in (LOOK.match(l) for l in lines) if m}
        for tag in ("V2-34-0", "V2-34-1", "V2-34-3"):
            if tag not in looks:
                raise LookupError("VLOOK " + tag)
        for tag in ("V2-34-1", "V2-34-3"):
            if looks[tag][1:] != looks["V2-34-0"][1:]:
                return f"V2-34: {tag}'s faint parts or lines differ from V2-34-0's"
        # 5: the outline, on the part the pane shows only
        rings = {m.group(1): m.groups()[1:] for m in (LOOK_PANEL.match(l) for l in lines) if m}
        for tag, want in (("V2-34-1", "0"), ("V2-34-3", "1")):
            if tag not in rings:
                return f"V2-34: no VLOOK {tag} panel line"
            if rings[tag][2] != want:
                return f"V2-34: {tag}'s outlined part is faint={rings[tag][2]}, not {want}"
        for tag, (part, ring, _) in rings.items():
            panel = state(tag).get("panel")
            if panel == "-":
                return f"V2-34: {tag} has a VLOOK panel line with nothing in the right pane"
            if part != panel or ring != "1":
                return f"V2-34: {tag}'s outline is part={part} ring={ring}, the pane shows {panel}"
        # 6: the right pane's lines and the state of the same scene
        for m in (PANEL_LINE.match(l) for l in lines):
            if not m:
                continue
            tag, part, head, sub, _ = m.groups()
            s = state(tag)
            if s.get("panel") != "-":
                sel = s.get("sel")
                if part != s.get("panel") or head != "右クリックした部品" or not sub.startswith("選択中: " + ("なし" if sel == "-" else sel)):
                    return f"V2-34: VERIFY panel {tag} is part={part} head={head!r} sub={sub!r}; the scene: panel={s.get('panel')} sel={sel}"
            elif head == "選択中の部品":
                if part != s.get("sel"):
                    return f"V2-34: VERIFY panel {tag} shows {part}, the selection is {s.get('sel')}"
            elif head == "-":
                if part != "-" or s.get("sel") not in ("-", "契約のないメソッド"):
                    return f"V2-34: VERIFY panel {tag} is empty with part={part}, the selection {s.get('sel')}"
            else:
                return f"V2-34: VERIFY panel {tag}'s head is {head!r} with nothing right-clicked"
        # 10's wants (b, T, T0, loc, g)
        wants = {}
        for m in (V2_34_WANT.match(l) for l in lines):
            if m:
                wants[m.group(1)] = (m.group(2), m.group(3))
        for k in ("b", "T", "T0", "loc", "g"):
            if k not in wants:
                return f"V2-34: no VERIFY V2-34 {k} want line"
        # 7: the hint
        for tag in ("V2-34-1", "V2-34-13-none", "V2-34-14-hint"):
            s = state(tag)
            if f"Enter → {s.get('panel')} の詳細" not in (s.get("status") or ""):
                return f"V2-34: {tag}'s status has no Enter → {s.get('panel')} の詳細"
        if f"b → {wants['b'][0]}" not in (state("V2-34-14-hint").get("status") or ""):
            return f"V2-34: V2-34-14-hint's status has no b → {wants['b'][0]}"
        # 8: Enter and the pane's button open the part the pane showed
        for tag, before in (("V2-34-4-enter", "V2-34-3"), ("V2-34-12-button", "V2-34-12-pick"), ("V2-34-13-enter", "V2-34-13-none"),
                            ("V2-34-17-enter", "V2-34-17-rest")):
            s, b = state(tag), state(before)
            if s.get("page") != "part" or not (s.get("sel") or "").startswith(f"{b.get('panel')}/"):
                return f"V2-34: {tag} is page={s.get('page')} sel={s.get('sel')}, not the part of {before} ({b.get('panel')})"
        # 9: an id the model has no more is not carried
        try:
            if lines.index("VERIFY V2-34 carried before=v2-34-gone") > lines.index("VERIFY V2-34 carried after=-"):
                return "V2-34: carried after=- comes before carried before=v2-34-gone"
        except ValueError:
            return "V2-34: no carried before=v2-34-gone, then after=-"
        # 10: the keys on the part (案 2)
        for tag, k in (("V2-34-14-b", "b"), ("V2-34-14-T", "T"), ("V2-34-13-T", "T0"), ("V2-34-21-g", "g")):
            if state(tag).get("doc") != wants[k][0]:
                return f"V2-34: {tag}'s doc is {state(tag).get('doc')}, {k}'s want is {wants[k][0]}"
        if state("V2-34-21-g").get("view") != "raw":
            return f"V2-34: V2-34-21-g's view is {state('V2-34-21-g').get('view')}, not raw"
        at = next(i for i, l in enumerate(lines) if V2_34_WANT.match(l) and V2_34_WANT.match(l).group(1) == "loc")
        if f"VERIFY pasteboard '{wants['loc'][0]}'" not in lines[at:]:
            return f"V2-34: no VERIFY pasteboard '{wants['loc'][0]}' after the loc want"
        for k in ("b", "T", "loc", "g"):
            if wants[k][1] is None or wants[k][0] == wants[k][1]:
                return f"V2-34: {k}'s want and sel are the same ({wants[k][0]}): the pane's part and the selection cannot be told apart"
        # 11: the focus goes to the board
        if state("V2-34-12-nav").get("focus") != "other":
            return "V2-34: V2-34-12-nav's focus is not other"
        s = state("V2-34-12-focus")
        if s.get("focus") != "page" or s.get("panel") != state("V2-34-3").get("panel"):
            return f"V2-34: V2-34-12-focus is focus={s.get('focus')} panel={s.get('panel')}"
        s = state("V2-34-12-focus-esc")
        if s.get("panel") != "-" or s.get("sel") != s0.get("sel"):
            return f"V2-34: V2-34-12-focus-esc is panel={s.get('panel')} sel={s.get('sel')} (Esc did not reach the board)"
        # 12: a mark picks its row
        mw = next((re.match(r"^VERIFY V2-34 mark want=(\S+) before=(\S+)$", l) for l in lines if l.startswith("VERIFY V2-34 mark want=")), None)
        mp = next((l[len("VERIFY V2-34 mark pick="):] for l in lines if l.startswith("VERIFY V2-34 mark pick=")), None)
        if not mw or mp is None:
            return "V2-34: no mark want and pick lines"
        if mp != mw.group(1) or mw.group(1) == mw.group(2):
            return f"V2-34: the mark's row: want={mw.group(1)} before={mw.group(2)} pick={mp}"
        # 13: a ⌃-click on a page that is not the board is a click
        cw = next((l[len("VERIFY V2-34 ctrl-part want="):] for l in lines if l.startswith("VERIFY V2-34 ctrl-part want=")), None)
        if cw is None:
            return "V2-34: no ctrl-part want line"
        if state("V2-34-19-ctrl").get("sel") != cw or state("V2-34-19-part").get("sel") == cw:
            return f"V2-34: V2-34-19-ctrl's sel is {state('V2-34-19-ctrl').get('sel')}, want {cw} (V2-34-19-part {state('V2-34-19-part').get('sel')})"
    except LookupError as e:
        return f"V2-34: no {e.args[0]}" if str(e.args[0]).startswith(("VDUMP", "VLOOK")) else f"V2-34: no state line {e.args[0]}"
    # 14: what is faint in the model is what was drawn faint
    bad = look_drawn_mismatch(lines)
    if bad:
        return "V2-34: " + bad
    return None


# V2-40 (I4, 03 15.4): the pages of the three projects VPLACES opens (repository-relative; the scenario config's PLACES)
PLACES_CFG = {"fileA": "ios/Sources/VerifyApp/RegisterViewModel.swift", "fileB": "web/src/viewmodels/RegisterViewModel.ts",
              "fileC": "ios/Sources/VerifyApp/ApiClient.swift", "note": "second/notes.txt", "untracked": "local-note.txt"}


def places_setup():
    """The all fixture with a second app (second/: jui.config.json, one spec, a plain file) committed on main, a worktree
    of the commit before it (one app), the scenario config with PLACES, and keys.json with the fps layout. Returns the
    fixture, the three roots (the repository, the worktree, the second app's folder) and the two files."""
    f = fixture("all")
    repo = f["repo"]
    for rel, text in (("second/jui.config.json", '{ "spec_directory": "docs/screens/json" }\n'),
                      ("second/docs/screens/json/start.spec.json",
                       open(os.path.join(repo, "docs/screens/json/login.spec.json"), encoding="utf-8").read()),
                      ("second/notes.txt", "".join(f"note {i}\n" for i in range(1, 11)))):
        p = os.path.join(repo, rel)
        inside_out(p)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        open(p, "w", encoding="utf-8").write(text)
    fx_git(repo, "add", "-f", "second", check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    fx_git(repo, "commit", "-q", "-m", "second app", check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    # I4b: a file git does not track (its row opens a message page, which is not kept)
    u = os.path.join(repo, PLACES_CFG["untracked"])
    inside_out(u)
    open(u, "w", encoding="utf-8").write("".join(f"local {i}\n" for i in range(1, 6)))
    wt = os.path.join(OUT, "wt-places")
    inside_out(wt)
    fx_git(repo, "worktree", "add", "-q", wt, "-b", "places", "HEAD~1", check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    cfg = json.load(open(f["scenario"], encoding="utf-8"))
    cfg["PLACES"] = PLACES_CFG
    sc = os.path.join(OUT, "scenario-places.json")
    json.dump(cfg, open(sc, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
    kdir = os.path.join(BUILD, "verify-out", "places")
    os.makedirs(kdir, exist_ok=True)
    keys = os.path.join(kdir, "keys.json")
    open(keys, "w", encoding="utf-8").write(json.dumps(KEYMAP_FPS_INPUT) + "\n")
    roots = [os.path.realpath(repo), os.path.realpath(wt), os.path.realpath(os.path.join(repo, "second"))]
    return f, roots, sc, keys


def places_run(rid, phase, f, roots, sc, keys, state):
    """One launch of VPLACES (V_PLACES_PHASE) on the three roots, in the state folder given (--state-dir)."""
    argv = [VIEWER, "--scenario", "VPLACES", "--scenario-config", sc, "--no-viz", "--no-actions",
            "--verify-dir", f["verify"], "--results-dir", f["results"], "--state-dir", state, "--keys", keys, *roots]
    env = {**os.environ, "TZ": "Asia/Tokyo", "SHOT_PROTOCOL": "1", "SHOT_SUFFIX": "", "SHOT_SETTLE": "0", "V_SHORT": "1",
           "V_PLACES_PHASE": phase}
    os.makedirs(os.path.join(BUILD, "verify-out"), exist_ok=True)
    lines, _, err = drive(argv, env, f, {}, state, 300, errfile=os.path.join(BUILD, "verify-out", "ui-" + rid + ".stderr.txt"))
    open(os.path.join(BUILD, "verify-out", "ui-" + rid + ".txt"), "w", encoding="utf-8").write("\n".join(lines) + "\n")
    if err:
        raise RuntimeError(f"{rid}: {err}")
    return lines


def places_lines(rid, lines, name, subs=None):
    """the PLACES lines of a run, all of them in order, as tools/fixtures/verify-app-expected/<name>.txt has them"""
    path = os.path.join(EXPECTED, name + ".txt")
    want = [l for l in open(path, encoding="utf-8").read().split("\n") if l.startswith("PLACES ")]
    for k, v in (subs or {}).items():
        want = [w.replace(k, v) for w in want]
    got = [l for l in lines if l.startswith("PLACES ")]
    for i, (g, w) in enumerate(zip(got + [""] * len(want), want + [""] * len(got))):
        if g != w:
            raise AssertionError(f"{rid}: PLACES line {i + 1}: expected {w!r} got {g!r}")
    if any(l.startswith("VERIFY timeout") for l in lines):
        raise AssertionError(f"{rid}: VERIFY timeout")


def places_file(rid, state, name, roots):
    """places.json against tools/fixtures/verify-app-expected/<name>.json, its project ids <repo>, <wt> and <second>
    put in (the roots: with no viz a project's id is its folder); the file is the owner's only (0600)"""
    p = os.path.join(state, "places.json")
    if not os.path.isfile(p):
        raise AssertionError(f"{rid}: no places.json")
    if os.stat(p).st_mode & 0o777 != 0o600:
        raise AssertionError(f"{rid}: places.json mode {oct(os.stat(p).st_mode & 0o777)}, not 0o600")
    got = json.load(open(p, encoding="utf-8"))
    want = json.load(open(os.path.join(EXPECTED, name + ".json"), encoding="utf-8"))
    ids = dict(zip(("<repo>", "<wt>", "<second>"), roots))
    want["projects"] = {ids[k]: v for k, v in want["projects"].items()}
    if got != want:
        raise AssertionError(f"{rid}: places.json is {json.dumps(got, ensure_ascii=False, sort_keys=True)}")


def check_v2_40(_out):
    """03 15.4 (I4), VPLACES in its own state folder: a (from none: the last page and line of each project, the
    histories, the keys pressed in a row, the apps), places.json; b (the same folder again: the last file at start, a
    file gone); the read (entries not ours dropped, the rest read); a broken and a newer places.json (not read, not
    written over). The default state folder is not looked at (no run here goes without --state-dir)."""
    state = os.path.join(BUILD, "verify-out", "state-places")
    os.makedirs(state, exist_ok=True)

    def clean():
        """the test's own state folder: places.json, prefs.json, the decoy and any temp file or link left at its name"""
        for n in os.listdir(state):
            if n in ("places.json", "prefs.json", "decoy.txt") or n.startswith("places.json.tmp."):
                os.remove(os.path.join(state, n))
    try:
        clean()
        f, roots, sc, keys = places_setup()
        lines = places_run("V2-40-a", "a", f, roots, sc, keys, state)
        places_lines("V2-40-a", lines, "V2-40-a")
        places_file("V2-40-a", state, "V2-40-places-a", roots)
        # b: the worktree's last file is gone
        os.remove(os.path.join(roots[1], PLACES_CFG["fileB"]))
        lines = places_run("V2-40-b", "b", f, roots, sc, keys, state)
        places_lines("V2-40-b", lines, "V2-40-b")
        places_file("V2-40-b", state, "V2-40-places-b", roots)
        if os.path.exists(os.path.join(state, "decoy.txt")):
            os.remove(os.path.join(state, "decoy.txt"))
        # the read: a path outside the repository and an app slot holding a review are dropped (the repository's
        # slots are not switched to in the run: kept, they would be written back), a project not an object is
        # dropped; a file page git does not track is read but does not open (a beep, the welcome page, forgotten)
        p = os.path.join(state, "places.json")
        partial = {"format": "jui-codeview-places", "version": 1, "projects": {
            roots[0]: {"page": {"view": "file", "path": PLACES_CFG["untracked"], "line": 2},
                       "apps": {".": {"view": "file", "path": "../repo/" + PLACES_CFG["fileA"], "line": 3},
                                "second": {"view": "review", "change": "b||main"}}},
            roots[1]: {"page": {"view": "file", "path": "web/src/helpers/EmailNormalizer.ts", "line": 7},
                       "apps": {".": {"view": "review", "change": "b||main"}}},
            roots[2]: "not an object"}}
        open(p, "w", encoding="utf-8").write(json.dumps(partial) + "\n")
        lines = places_run("V2-40-read", "read", f, roots, sc, keys, state)
        places_lines("V2-40-read", lines, "V2-40-read")
        places_file("V2-40-read", state, "V2-40-places-read", roots)
        # a file not ours: not read, and not written over though a file was opened before the switch
        for name, body, read in (("corrupt", b"not json\n", "unreadable"),
                                 ("newer", (json.dumps({"format": "jui-codeview-places", "version": 2, "projects": {
                                     roots[0]: {"page": {"view": "file", "path": PLACES_CFG["fileA"], "line": 3}}}}) + "\n").encode(), "newer")):
            open(p, "wb").write(body)
            lines = places_run("V2-40-" + name, "locked", f, roots, sc, keys, state)
            places_lines("V2-40-" + name, lines, "V2-40-locked", {"<read>": read})
            if open(p, "rb").read() != body:
                raise AssertionError(f"V2-40-{name}: places.json was changed")
        clean()
    except AssertionError as e:
        return f"V2-40: {e}"
    except RuntimeError as e:
        return str(e)
    return None


# V2-41 (I5, 03 15.6): the sessions' numbers without viz (VSLOTS): the ⌥ numbers' texts, slots.json, the second press's clock
SLOTS_S1, SLOTS_S2 = "11111111-1111-4111-8111-111111111111", "22222222-2222-4222-8222-222222222222"


def slots_run(rid, phase, f, root, keys, state):
    """One launch of VSLOTS (V_SLOTS_PHASE) on the repository, in the state folder given (--state-dir)."""
    argv = [VIEWER, "--scenario", "VSLOTS", "--scenario-config", f["scenario"], "--no-viz", "--no-actions",
            "--verify-dir", f["verify"], "--results-dir", f["results"], "--state-dir", state, "--keys", keys, root]
    env = {**os.environ, "TZ": "Asia/Tokyo", "SHOT_PROTOCOL": "1", "SHOT_SUFFIX": "", "SHOT_SETTLE": "0", "V_SHORT": "1",
           "V_SLOTS_PHASE": phase}
    lines, _, err = drive(argv, env, f, {}, state, 120, errfile=os.path.join(BUILD, "verify-out", "ui-" + rid + ".stderr.txt"))
    open(os.path.join(BUILD, "verify-out", "ui-" + rid + ".txt"), "w", encoding="utf-8").write("\n".join(lines) + "\n")
    if err:
        raise RuntimeError(f"{rid}: {err}")
    return lines


def slots_lines(rid, lines, name, subs=None):
    """the SLOTS lines of a run, all of them in order, as tools/fixtures/verify-app-expected/<name>.txt has them"""
    want = [l for l in open(os.path.join(EXPECTED, name + ".txt"), encoding="utf-8").read().split("\n") if l.startswith("SLOTS ")]
    for k, v in (subs or {}).items():
        want = [w.replace(k, v) for w in want]
    got = [l for l in lines if l.startswith("SLOTS ")]
    for i, (g, w) in enumerate(zip(got + [""] * len(want), want + [""] * len(got))):
        if g != w:
            raise AssertionError(f"{rid}: SLOTS line {i + 1}: expected {w!r} got {g!r}")
    if any(l.startswith("VERIFY timeout") for l in lines):
        raise AssertionError(f"{rid}: VERIFY timeout")


def check_v2_41(_out):
    """03 15.6 (I5), VSLOTS in its own state folder: a (from none: the ⌥ numbers' texts and refusals, the second press
    within 0.4 s, slots.json as written: 0600, the numbers, sessions, projects and names, at in UTC), b (read back), read
    (items not ours dropped), a broken and a newer slots.json (not read, not written over). The default state folder is
    not looked at (every run here has --state-dir)."""
    state = os.path.join(BUILD, "verify-out", "state-slots")
    shutil.rmtree(state, ignore_errors=True)
    os.makedirs(state)
    f = fixture("all")
    root = os.path.realpath(f["repo"])
    keys = os.path.join(BUILD, "verify-out", "slots-keys.json")
    open(keys, "w", encoding="utf-8").write(json.dumps(KEYMAP_FPS_INPUT) + "\n")
    p = os.path.join(state, "slots.json")
    try:
        slots_lines("V2-41-a", slots_run("V2-41-a", "a", f, root, keys, state), "V2-41-a")
        if not os.path.isfile(p):
            raise AssertionError("V2-41-a: no slots.json")
        if os.stat(p).st_mode & 0o777 != 0o600:
            raise AssertionError(f"V2-41-a: slots.json mode {oct(os.stat(p).st_mode & 0o777)}, not 0o600")
        got = json.load(open(p, encoding="utf-8"))
        for v in got.get("slots", {}).values():
            if not re.fullmatch(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ", str(v.pop("at", ""))):
                raise AssertionError(f"V2-41-a: an at not in UTC: {got}")
        want = json.loads(open(os.path.join(EXPECTED, "V2-41-slots-a.json"), encoding="utf-8").read().replace("<repo>", root))
        if got != want:
            raise AssertionError(f"V2-41-a: slots.json is {json.dumps(got, ensure_ascii=False, sort_keys=True)}")
        slots_lines("V2-41-b", slots_run("V2-41-b", "b", f, root, keys, state), "V2-41-b")
        one = {"session": SLOTS_S1, "project": root, "name": "会員登録の修正", "at": "2026-12-06T00:00:00Z"}
        open(p, "w", encoding="utf-8").write(json.dumps({"version": 1, "slots": {
            "1": one, "2": {**one, "session": "not-a-uuid"}, "3": one, "4": "x", "11": {**one, "session": SLOTS_S2}}}) + "\n")
        slots_lines("V2-41-read", slots_run("V2-41-read", "read", f, root, keys, state), "V2-41-read")
        for name, body, read in (("corrupt", b"not json\n", "unreadable"),
                                 ("newer", (json.dumps({"version": 2, "slots": {}}) + "\n").encode(), "newer")):
            open(p, "wb").write(body)
            slots_lines("V2-41-" + name, slots_run("V2-41-" + name, "locked", f, root, keys, state), "V2-41-locked", {"<read>": read})
            if open(p, "rb").read() != body:
                raise AssertionError(f"V2-41-{name}: slots.json was changed")
        shutil.rmtree(state, ignore_errors=True)
    except AssertionError as e:
        return f"V2-41: {e}"
    except RuntimeError as e:
        return str(e)
    return None


# V2-43 (I6, 03 15.8): the session list with viz never read (VSBOARD): its own state folder with a slots.json written
# here (numbers 1, 3 and 10), keys.json with the preset fps; one run per appearance, a still of the list up
SBOARD_SLOTS = {"1": (SLOTS_S1, "会員登録の修正"), "3": (SLOTS_S2, "別の作業"), "10": ("aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa", "設定の画面")}


def check_v2_43(_out):
    """09 V2-43 (03 15.8, I6): VSBOARD's lines (its own and the list's BOARD lines), line for line, for each appearance,
    and the still of the list up. The default state folder is not looked at (--state-dir)."""
    state = os.path.join(BUILD, "verify-out", "state-sboard")
    f = fixture("all")
    root = os.path.realpath(f["repo"])
    keys = os.path.join(BUILD, "verify-out", "sboard-keys.json")
    open(keys, "w", encoding="utf-8").write(json.dumps({"format": "jui-codeview-keys", "version": 1, "preset": "fps"}) + "\n")
    try:
        for look in ("dark", "light"):
            rid = "VSBOARD-" + look
            shutil.rmtree(state, ignore_errors=True)
            os.makedirs(state)
            open(os.path.join(state, "slots.json"), "w", encoding="utf-8").write(json.dumps({"version": 1, "slots": {
                n: {"session": sid, "project": root, "name": name, "at": "2026-12-06T00:00:00Z"} for n, (sid, name) in SBOARD_SLOTS.items()}},
                ensure_ascii=False) + "\n")
            shots = os.path.join(BUILD, "verify-out", "shots", rid)
            os.makedirs(shots, exist_ok=True)
            argv = [VIEWER, "--scenario", "VSBOARD", "--scenario-config", f["scenario"], "--no-viz", "--no-actions",
                    "--verify-dir", f["verify"], "--results-dir", f["results"], "--state-dir", state, "--keys", keys,
                    "--shots", shots, "--appearance", look, root]
            env = {**os.environ, "TZ": "Asia/Tokyo", "SHOT_PROTOCOL": "1", "SHOT_SUFFIX": "", "SHOT_SETTLE": "0", "V_SHORT": "1"}
            lines, _, err = drive(argv, env, f, {}, state, 120, errfile=os.path.join(BUILD, "verify-out", "ui-" + rid + ".stderr.txt"))
            open(os.path.join(BUILD, "verify-out", "ui-" + rid + ".txt"), "w", encoding="utf-8").write("\n".join(lines) + "\n")
            if err:
                raise RuntimeError(f"{rid}: {err}")
            try:
                exact("V2-43", [l for l in lines if l.startswith(("VSBOARD ", "BOARD "))])
            except AssertionError as e:
                raise AssertionError(f"{rid}: {e}")
            still = os.path.join(shots, "VSBOARD-open.png")
            if "STATE VSBOARD-open" not in lines or not os.path.isfile(still):
                raise AssertionError(f"{rid}: no still {os.path.relpath(still, TOP)}")
        shutil.rmtree(state, ignore_errors=True)
    except AssertionError as e:
        return f"V2-43: {e}"
    except RuntimeError as e:
        return str(e)
    return None


def check_v2_45(_out):
    """09 V6-41 (later-d D2): VSCHEMA's lines, line for line, on the fixture's docs/api/openapi.json as it is written
    (V2-45-shared: the Schemas line also opens CreateUserRequest) and on the same JSON written one key per line
    (V2-45-split; the file put back byte for byte after), and the still after the page's ⌘-click."""
    f = fixture("all")
    root = os.path.realpath(f["repo"])
    api = os.path.join(root, "docs", "api", "openapi.json")
    raw = open(api, "rb").read()
    try:
        for form in ("shared", "split"):
            rid = "VSCHEMA-" + form
            if form == "split":
                open(api, "w", encoding="utf-8").write(json.dumps(json.loads(raw), ensure_ascii=False, indent=2) + "\n")
            shots = os.path.join(BUILD, "verify-out", "shots", rid)
            os.makedirs(shots, exist_ok=True)
            state = os.path.join(BUILD, "verify-out", "state-schema")
            shutil.rmtree(state, ignore_errors=True)
            os.makedirs(state)
            argv = [VIEWER, "--scenario", "VSCHEMA", "--scenario-config", f["scenario"], "--no-viz", "--no-actions",
                    "--verify-dir", f["verify"], "--results-dir", f["results"], "--state-dir", state,
                    "--shots", shots, "--appearance", "light", root]
            env = {**os.environ, "TZ": "Asia/Tokyo", "SHOT_PROTOCOL": "1", "SHOT_SUFFIX": "", "SHOT_SETTLE": "0", "V_SHORT": "1"}
            lines, _, err = drive(argv, env, f, {}, state, 120, errfile=os.path.join(BUILD, "verify-out", "ui-" + rid + ".stderr.txt"))
            open(os.path.join(BUILD, "verify-out", "ui-" + rid + ".txt"), "w", encoding="utf-8").write("\n".join(lines) + "\n")
            shutil.rmtree(state, ignore_errors=True)
            if err:
                raise RuntimeError(f"{rid}: {err}")
            try:
                exact("V2-45-" + form, [l for l in lines if l.startswith("VSCHEMA ")])
            except AssertionError as e:
                raise AssertionError(f"{rid}: {e}")
            still = os.path.join(shots, "VSCHEMA-page.png")
            if "STATE VSCHEMA-page" not in lines or not os.path.isfile(still):
                raise AssertionError(f"{rid}: no still {os.path.relpath(still, TOP)}")
    except AssertionError as e:
        return f"V2-45: {e}"
    except RuntimeError as e:
        return str(e)
    finally:
        open(api, "wb").write(raw)
    return None


def check_v2_47(_out):
    """09 V6-41 (later-d D3): VSCREENSTEP's lines, line for line: ⇧K / ⇧J with the board as the screens' view pass over
    profile's sub specs, and the tab's title and the list's row name the screen shown."""
    f = fixture("all")
    root = os.path.realpath(f["repo"])
    state = os.path.join(BUILD, "verify-out", "state-screenstep")
    shutil.rmtree(state, ignore_errors=True)
    os.makedirs(state)
    argv = [VIEWER, "--scenario", "VSCREENSTEP", "--scenario-config", f["scenario"], "--no-viz", "--no-actions",
            "--verify-dir", f["verify"], "--results-dir", f["results"], "--state-dir", state, "--appearance", "light", root]
    env = {**os.environ, "TZ": "Asia/Tokyo", "V_SHORT": "1"}
    lines, _, err = drive(argv, env, f, {}, state, 120, errfile=os.path.join(BUILD, "verify-out", "ui-VSCREENSTEP.stderr.txt"))
    open(os.path.join(BUILD, "verify-out", "ui-VSCREENSTEP.txt"), "w", encoding="utf-8").write("\n".join(lines) + "\n")
    shutil.rmtree(state, ignore_errors=True)
    if err:
        return f"VSCREENSTEP: {err}"
    try:
        exact("V2-47", [l for l in lines if l.startswith("VSTEP ")])
    except AssertionError as e:
        return f"V2-47: {e}"
    return None


UI = {
    "T1": ([("VBOARD", "V2-T1")], check_t1),
    "T2": ([("VBOARD", "V2-T2")], None),
    "T3": ([("VBOARD", "V2-T3")], None),
    "T4": ([("VBOARD", "V2-T4")], check_t4),
    "T5": ([], check_t5),
    "VWIDE": ([], check_vwide),
    "T6": ([("VKEYS", "V2-T6")], check_t6),
    "T7": ([("VPART", "V2-T7")], None),
    "T8": ([("VPART", "V2-T8")], None),
    "T9": ([("VBOARD-none", "V2-T9-board"), ("VPART-none", "V2-T9-part")], None),
    "T10": ([("VBOARD-broken", "V2-T10")], None),
    "T11": ([("VSTALE", "V2-T11")], check_t11),
    "T12": ([("VRACE", "V2-T12")], check_t12),
    "V2-24": ([], check_v2_24),
    "V2-25": ([], check_v2_25),
    "V2-26": ([], check_v2_26),
    "V2-35": ([], check_v2_35),
    "V2-30": ([("VBOARD", "V2-30-look"), ("VKEYS", "V2-30-clear"), ("VBOARD-rest", "V2-30-rest")], check_v2_30),
    "V2-31": ([("VBOARD", "V2-31")], check_v2_31),
    "T13": ([("VKEYS", "V2-T13"), ("VBOARD-notags", "V2-T13-notags")], None),
    # 11 5j: closing tabs after T13, and the shown tab's × held under a still pointer (VSTRIP's last steps)
    "V2-32": ([("VKEYS", "V2-32"), ("VSTRIP-dark", "V2-32-held"), ("VSTRIP-light", "V2-32-held")], None),
    "V2-33": ([("VSTRIP-dark", "V2-33"), ("VSTRIP-light", "V2-33")], None),
    # 11 5m: attention.next on the board, the part detail and the left list of 変更
    "V2-37": ([("VATTN-dark", "V2-37"), ("VATTN-light", "V2-37"), ("VATTN-none", "V2-37-none")], None),
    "T14": ([("VBOARD", "V2-T14")], check_t14),
    "T15": ([("VLEGEND", "V2-T15")], None),
    "V2-20": ([("VBOARD-unspec3", "V2-20-board"), ("VPART-unspec3", "V2-20-part")], None),
    "V2-21": ([("VPART-settings", "V2-21")], None),
    "V2-22": ([("VBOARD-home", "V2-22")], None),
    "V2-23": ([("VPART-napp", "V2-23-napp"), ("VPART-partial", "V2-23-partial")], None),
    "T18": ([("VKEYMAP", "K-ctx")], check_keymap),
    "V2-38": ([], check_v2_38),
    "V2-39": ([("VFILES", "V2-39"), ("VFILES-agents", "V2-39-agents")], None),
    "V2-27": ([("VPART-prose", "V2-27")], None),
    "V2-28": ([("VPART-prose", "V2-28")], None),
    "V2-36": ([("VMAP", "V2-36")], None),
    "V2-29": ([("VPART", "V2-29"), ("VPART-uidesc", "V2-29-uidesc"), ("VPART-settings", "V2-29-byunit"), ("VPART-fold", "V2-29-fold")], check_v2_29),
    "V2-34": ([("VKEYS-panel", "V2-34-panel")], check_v2_34),
    "V2-40": ([], check_v2_40),
    "V2-41": ([], check_v2_41),
    "V2-42": ([], check_v2_42),
    "V2-43": ([], check_v2_43),
    "V2-44": ([], check_v2_44),
    "V2-45": ([], check_v2_45),
    "V2-46": ([], check_v2_46),
    "V2-47": ([], check_v2_47),
}
UI_NEEDS = {"T5": ["VBOARD"], "V2-24": ["VGITFAIL"], "V2-35": ["VCHAIN"], "V2-25": ["VGONE"], "V2-26": [r for r, _ in V2_26_RUNS],
            "V2-29": ["VKEYS", "VPART-partial", "VPART-napp", "VPART-unspec3"], "V2-38": ["VHOLD"],
            "V2-42": ["VFREE-dark", "VFREE-light"], "V2-44": ["VFEED-dark", "VFEED-light"],
            "V2-46": ["VHELP", "VHELP-classic", *("VHELP-" + p for p in LAYOUT_KEYS)]}


def ui_run(rid, out, subs_of):
    """Runs one scenario once (kept in out); returns an error or None."""
    if rid in out:
        return out[rid + "#err"]
    scenario, case, pre, env_more, extra, actions = UI_RUNS[rid]
    f = fixture(case)
    touched = []
    for act in pre:
        touched += act(f)
    before = snapshot(f)
    state = os.path.join(OUT, "state")
    shots = os.path.join(BUILD, "verify-out", "shots", rid)
    os.makedirs(state, exist_ok=True)
    # 11 3.1: every run starts from the default prefs (a run's g or r would otherwise carry over to the next), and
    # from no places.json (03 15.4: a run that switched projects would open its last page at the next start)
    for n in ("prefs.json", "places.json"):
        if os.path.isfile(os.path.join(state, n)):
            os.remove(os.path.join(state, n))
    os.makedirs(shots, exist_ok=True)
    argv = [VIEWER, "--scenario", scenario, "--scenario-config", f["scenario"], "--no-viz", "--no-actions",
            "--verify-dir", f["verify"], "--results-dir", f["results"], "--state-dir", state, "--shots", shots,
            *[x(f) if callable(x) else x for x in extra], f["repo"]]
    env = {**os.environ, "TZ": "Asia/Tokyo", "SHOT_PROTOCOL": "1", "SHOT_SUFFIX": "", "SHOT_SETTLE": "0", **env_more}
    if VMAP_KEYS in extra and extra[extra.index(VMAP_KEYS) - 1] == "--keys":   # 09 V2-36, V2-42: keys.json with the preset fps only
        os.makedirs(os.path.dirname(VMAP_KEYS), exist_ok=True)
        open(VMAP_KEYS, "w", encoding="utf-8").write('{"format": "jui-codeview-keys", "version": 1, "preset": "fps"}\n')
    if CLASSIC_KEYS in extra:
        os.makedirs(os.path.dirname(CLASSIC_KEYS), exist_ok=True)
        open(CLASSIC_KEYS, "w", encoding="utf-8").write('{"format": "jui-codeview-keys", "version": 1, "preset": "classic"}\n')
    for p, k in LAYOUT_KEYS.items():
        if k in extra:
            os.makedirs(os.path.dirname(k), exist_ok=True)
            open(k, "w", encoding="utf-8").write('{"format": "jui-codeview-keys", "version": 1, "preset": "%s"}\n' % p)
    lines, more, err = drive(argv, env, f, actions, state, 300)
    if scenario == "VFEED":                  # 09 V2-44: prefs.json as the run left it (removed before the next run)
        pf, keep = os.path.join(state, "prefs.json"), os.path.join(BUILD, "verify-out", "prefs-" + rid + ".json")
        if os.path.isfile(keep):
            os.remove(keep)
        if os.path.isfile(pf):
            shutil.copyfile(pf, keep)
    touched += more
    out[rid] = lines
    subs_of[rid] = ui_subs(f) if os.path.exists(os.path.join(f["verify"], f["key"], "register.ios.mutation.json")) else {"<key>": f["key"]}
    os.makedirs(os.path.join(BUILD, "verify-out"), exist_ok=True)
    open(os.path.join(BUILD, "verify-out", "ui-" + rid + ".txt"), "w", encoding="utf-8").write("\n".join(lines) + "\n")
    if not err:
        edited = {rel for kind, rel in touched if kind == "repo"}
        listed, why = git_status(f["repo"])
        changed = [p for p in listed if p not in edited]
        if why:
            err = why
        elif changed:
            err = "the fixture repository changed: " + ", ".join(changed[:5])
    if not err:
        after = snapshot(f)
        edited_abs = {p for kind, p in touched if kind != "repo"}
        for p, m in before.items():
            if p not in edited_abs and after.get(p) != m:
                err = "a record or result file changed: " + os.path.relpath(p, OUT)
                break
        for p in after:
            if not err and p not in before and p not in edited_abs:
                err = "a file appeared: " + os.path.relpath(p, OUT)
    out[rid + "#err"] = err
    return err


def ui_test(tid, out, subs_of):
    runs, extra = UI[tid]
    for rid in [r for r, _ in runs] + UI_NEEDS.get(tid, []):
        err = ui_run(rid, out, subs_of)
        if err:
            return f"{rid}: {err}"
    for rid, name in runs:
        bad = ui_compare(name, out[rid], subs_of[rid])
        if bad:
            return f"{rid}: {bad}"
    return extra(out) if extra else None


def main():
    src = open(os.path.abspath(__file__), encoding="utf-8").read()
    absent = ["subprocess." + "call(", "subprocess." + "check_call(", "subprocess." + "check_output(",
              "subprocess." + "getoutput(", "subprocess." + "getstatusoutput(", "os." + "system(", "os." + "popen(",
              "os." + "spawn", "os." + "exec", "os." + "posix_spawn"]
    if (src.count("subprocess." + "run(") != 2 or src.count("subprocess." + "Popen(") != 1
            or any(a in src for a in absent)):
        cannot("tools/run-verify.py starts a process outside fx_git, fixture() and drive()")
    if len(sys.argv) < 2 or sys.argv[1] not in ("model", "ui"):
        cannot("usage: run-verify.py model|ui [test …]")
    mode = sys.argv[1]
    if not os.access(VIEWER, os.X_OK):
        cannot(f"no build at {os.path.relpath(VIEWER, TOP)} (run ./build.sh)")
    if not os.path.exists(os.path.join(HERE, "verify-fixture.py")):
        cannot("tools/verify-fixture.py is not here")
    real_build = os.path.realpath(BUILD)
    if not os.path.realpath(OUT).startswith(real_build + os.sep):
        cannot("the fixture folder is not under build/")
    try:
        os.makedirs(OUT, exist_ok=True)
        probe = tempfile.mkdtemp(prefix="ceiling-", dir=OUT)
    except OSError as e:
        cannot(f"the fixture folder cannot be made: {type(e).__name__}: {e}")
    try:
        p = fx_git(probe, "rev-parse", "--show-toplevel", opts=False, capture_output=True, text=True)
    except (EditFailed, OSError) as e:
        cannot(f"git cannot be started in the fixture folder: {type(e).__name__}: {e}")
    finally:
        os.rmdir(probe)
    if p.returncode == 0:
        cannot(f"git reaches a repository above the fixture folder ({p.stdout.strip()}); start the script from the path as spelled on disk")
    if mode == "ui":
        return main_ui(sys.argv[2:] or list(UI))
    ids = sys.argv[2:] or list(MODEL) + ["V1-15", "V1-87"]
    store, fails, n = {}, 0, 0
    failed_runs = {}
    for tid in ids:
        if tid not in ("V1-15", "V1-87") and tid not in MODEL:
            cannot(f"no such test {tid}")
    try:
        for tid in ids:
            n += 1
            try:
                bad = run_test(tid, store, failed_runs)
            except Exception as e:  # one test's error is that test's FAIL line, not the end of the run
                bad = f"{type(e).__name__}: {e}"
            if bad:
                fails += 1
                print(f"VERIFY TEST {tid} FAIL: {bad}", flush=True)
            else:
                print(f"VERIFY TEST {tid} OK", flush=True)
    finally:
        for name in ("wt-v1", "wt-probe", "sub-ios", "wt-orphan"):
            wt = os.path.join(OUT, name)
            if os.path.isdir(wt):
                shutil.rmtree(wt, ignore_errors=True)
    if fails:
        print(f"VERIFY MODEL FAIL {fails}/{n}")
        return 1
    print(f"VERIFY MODEL OK {n}")
    return 0


# later-c C1 (V1-87): the session's name from a transcript's head; a prompt that came through the relay does not name it.
# The transcripts and the names are written here by hand
RELAY_WRAP = '<channel source="plugin:jui-viz:jui-viz" chat_id="c1" user="viz">\n{}\n</channel>'
HEAD_TITLES = [
    ("a-relay-first.jsonl", [{"type": "user", "origin": {"kind": "channel"},
                              "message": {"role": "user", "content": RELAY_WRAP.format("この分岐を調べて")}},
                             {"type": "user", "message": {"role": "user", "content": "登録画面のテストを直す"}}],
     "'登録画面のテストを直す'"),
    ("b-relay-only.jsonl", [{"type": "user", "message": {"role": "user", "content": RELAY_WRAP.format("中継だけ")}},
                            {"type": "user", "origin": {"kind": "channel"},
                             "message": {"role": "user", "content": [{"type": "text", "text": "包みの無い中継"}]}}],
     "-"),
    ("c-custom-title.jsonl", [{"type": "user", "origin": {"kind": "channel"},
                               "message": {"role": "user", "content": RELAY_WRAP.format("頼み")}},
                              {"type": "custom-title", "customTitle": "会員登録の直し", "sessionId": "s3"}],
     "'会員登録の直し'"),
    ("d-origin-then-text.jsonl", [{"type": "user", "origin": {"kind": "channel"},
                                   "message": {"role": "user", "content": "包みの無い中継"}},
                                  {"type": "user", "message": {"role": "user",
                                                               "content": [{"type": "text", "text": "二つ目の頼み"}]}}],
     "'二つ目の頼み'"),
    ("e-plain.jsonl", [{"type": "user", "message": {"role": "user", "content": "ふつうの頼み\n二行目"}}],
     "'ふつうの頼み 二行目'"),
    # (review) after the relay: a tool result alone, an isMeta line, a peer's and a skipped head do not name it
    ("f-relay-then-others.jsonl", [{"type": "user", "origin": {"kind": "channel"},
                                    "message": {"role": "user", "content": RELAY_WRAP.format("中継の頼み")}},
                                   {"type": "user", "message": {"role": "user", "content": [
                                       {"type": "tool_result", "tool_use_id": "t1", "content": "結果"}]}},
                                   {"type": "user", "isMeta": True, "message": {"role": "user", "content": "メタの文"}},
                                   {"type": "user", "origin": {"kind": "peer"},
                                    "message": {"role": "user", "content": "ほかのセッションの文"}},
                                   {"type": "user", "message": {"role": "user", "content": "<system-reminder>注</system-reminder>"}},
                                   {"type": "user", "message": {"role": "user", "content": "打った頼み"}}],
     "'打った頼み'"),
    ("g-relay-then-meta.jsonl", [{"type": "user", "origin": {"kind": "channel"},
                                  "message": {"role": "user", "content": RELAY_WRAP.format("中継の頼み")}},
                                 {"type": "user", "isMeta": True, "message": {"role": "user", "content": "メタの文だけ"}}],
     "-"),
    # (review) with no relay, the first user line names it as before, an isMeta 「Caveat:」 line too (the rules after a
    # relay do not reach an ordinary session)
    ("h-no-relay-meta-first.jsonl", [{"type": "user", "isMeta": True,
                                      "message": {"role": "user", "content": "Caveat: 前置きの文"}},
                                     {"type": "user", "message": {"role": "user", "content": "あとの頼み"}}],
     "'Caveat: 前置きの文'"),
]


def head_title_test():
    d = os.path.join(OUT, "head-title")
    shutil.rmtree(d, ignore_errors=True)
    os.makedirs(d)
    for name, lines, _ in HEAD_TITLES:
        with open(os.path.join(d, name), "w", encoding="utf-8") as h:
            h.write("".join(json.dumps(l, ensure_ascii=False) + "\n" for l in lines))
    env = {k: v for k, v in os.environ.items() if k not in ("VERIFYTEST", "VERIFYLOCATE", "VERIFYLAYOUT", "LEXTEST")}
    env["HEADTITLETEST"] = d
    lines, _, err = drive([VIEWER], env, None, {}, d, 30)
    os.makedirs(os.path.join(BUILD, "verify-out"), exist_ok=True)
    open(os.path.join(BUILD, "verify-out", "V1-87.txt"), "w", encoding="utf-8").write("\n".join(lines) + "\n")
    if err:
        return err
    want = [f"HEADTITLE {name} {title}" for name, _, title in HEAD_TITLES]
    got = [l for l in lines if l.startswith("HEADTITLE ")]
    for w in want:
        if w not in got:
            return f"not found: {w}"
    if len(got) != len(want):
        return f"{len(got)} HEADTITLE lines, {len(want)} expected"
    shutil.rmtree(d, ignore_errors=True)
    return None


def run_test(tid, store, failed_runs):
    bad = None
    if tid == "V1-87":
        bad = head_title_test()
    elif tid == "V1-15":
        for src in FRESHCHECK:
            if src not in store or src in failed_runs:
                err = one(src, MODEL[src], store) if src not in store else failed_runs[src]
                if err:
                    bad = f"{src} failed: {err}"
                    break
            bad = freshcheck(store.get(src, []))
            if bad:
                bad = f"{src}: {bad}"
                break
    else:
        bad = one(tid, MODEL[tid], store)
        if bad:
            failed_runs[tid] = bad
    return bad


def main_ui(ids):
    for tid in ids:
        if tid not in UI:
            cannot(f"no such test {tid}")
    out, subs_of, fails = {}, {}, 0
    for tid in ids:
        try:
            bad = ui_test(tid, out, subs_of)
        except Exception as e:  # one test's error is that test's FAIL line
            bad = f"{type(e).__name__}: {e}"
        if bad:
            fails += 1
            print(f"VERIFY TEST {tid} FAIL: {bad}", flush=True)
        else:
            print(f"VERIFY TEST {tid} OK", flush=True)
    if fails:
        print(f"VERIFY UI FAIL {fails}/{len(ids)}")
        return 1
    print(f"VERIFY UI OK {len(ids)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
