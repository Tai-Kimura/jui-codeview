#!/usr/bin/env python3
"""Checks that the viewer (VStore.locate) and the toolchain (locate_store) agree on where a record lives.

    python3 tools/check-verify-locate.py <toolchain checkout>

Builds five throwaway repositories in a temporary directory (top, a subfolder, a linked worktree, a symlink,
a folder whose name has a voiced mark), asks the built viewer (VERIFYLOCATE=<dir>) and locate_store for each,
and compares the one-line answers. Standard library only; the temporary directory is removed at the end.

Exit: 0 all agree ("OK: 5 case(s) agree"), 1 a case differs, 2 cannot attempt (no build or no checkout).
"""
import os
import shutil
import subprocess
import sys
import tempfile
import unicodedata

HERE = os.path.dirname(os.path.abspath(__file__))
TOP = os.path.dirname(HERE)
VIEWER = os.path.join(TOP, "build", "CodeView.app", "Contents", "MacOS", "CodeView")

GIT_ENV = {"GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_SYSTEM": "/dev/null",
           "GIT_AUTHOR_DATE": "2026-01-01T00:00:00Z", "GIT_COMMITTER_DATE": "2026-01-01T00:00:00Z"}
GIT_OPTS = ["-c", "user.name=fixture", "-c", "user.email=fixture@example.invalid",
            "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null"]
DROP = ("GIT_DIR", "GIT_WORK_TREE", "GIT_COMMON_DIR", "GIT_INDEX_FILE", "GIT_PREFIX", "GIT_NAMESPACE")


def clean_env():
    env = {k: v for k, v in os.environ.items() if k not in DROP}
    env.update(GIT_ENV)
    return env


def git(*args, cwd):
    subprocess.run(["git", *GIT_OPTS, *args], cwd=cwd, env=clean_env(), check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def new_repo(path):
    os.makedirs(path)
    git("init", "-q", cwd=path)
    git("commit", "-q", "--allow-empty", "-m", "fixture", cwd=path)


def viewer_line(d):
    env = clean_env()
    env["VERIFYLOCATE"] = d
    p = subprocess.run([VIEWER], env=env, capture_output=True, text=True, timeout=60)
    lines = [l for l in p.stdout.splitlines() if l.startswith("VLOC")]
    return lines[0] if lines else f"(no VLOC line, exit {p.returncode})"


def main():
    if len(sys.argv) != 2:
        print("CANNOT ATTEMPT: usage: check-verify-locate.py <toolchain checkout>")
        return 2
    checkout = os.path.abspath(sys.argv[1])
    if not os.access(VIEWER, os.X_OK):
        print(f"CANNOT ATTEMPT: no build at {VIEWER} (run ./build.sh)")
        return 2
    sys.path.insert(0, os.path.join(checkout, "test_tools"))
    try:
        from jsonui_test_cli.verify.record import VerifyStoreError, locate_store
    except Exception as e:  # noqa: BLE001 - any import failure means the checkout cannot be used
        print(f"CANNOT ATTEMPT: cannot import locate_store from {checkout}: {e}")
        return 2

    def tool_line(d):
        try:
            l = locate_store(d)
        except VerifyStoreError:
            return "VLOC none"
        return f"VLOC key={l.key} root={l.repo_root} common={l.common_dir} rel={l.app_rel}"

    tmp = tempfile.mkdtemp()
    try:
        r = os.path.join(tmp, "r")
        new_repo(r)
        os.makedirs(os.path.join(r, "mobile"))
        git("worktree", "add", "-q", "../wt", cwd=r)
        os.symlink(r, os.path.join(tmp, "link"))
        voiced = os.path.join(tmp, unicodedata.normalize("NFC", "がぞう"))
        new_repo(os.path.join(voiced, "app"))
        cases = [("top", r), ("subfolder", os.path.join(r, "mobile")), ("worktree", os.path.join(tmp, "wt")),
                 ("symlink", os.path.join(tmp, "link")), ("voiced", os.path.join(voiced, "app"))]
        bad = 0
        for name, d in cases:
            a, b = viewer_line(d), tool_line(d)
            if a != b:
                bad += 1
                print(f"DIFFER {name}")
                print(f"  viewer:    {a}")
                print(f"  toolchain: {b}")
        if bad:
            return 1
        print(f"OK: {len(cases)} case(s) agree")
        return 0
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
