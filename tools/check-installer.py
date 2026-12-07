#!/usr/bin/env python3
"""Checks installer/bootstrap.sh (README: install) in a made-up home under build/installer-test/: the real
~/Applications, /Applications, ~/.jui-codeview and the CodeView in use are never touched, nothing is fetched from the
network (the repositories are file:// ones), no process is stopped but those this check started (each run of the
script in its own process group), and the app is never opened.

    python3 tools/check-installer.py          all cases (two real builds: (a) with the Command Line Tools when their
                                              SDK is new enough, (b) with the selected developer folder)
    python3 tools/check-installer.py --quick  all but (a) and (b) (no real build)
    python3 tools/check-installer.py --red X  the case of check X on a copy of bootstrap.sh with X taken out
        → INSTALLER RED OK X (0) when that case fails with the failure written by hand for it below, else
          INSTALLER RED FAIL: … (1). X: d, e, lsof, putback, f, j2

Cases (expectations written by hand):
  (a)  nothing there: this checkout's branch (it must be on one) cloned (file://) and really built (ad-hoc: the
       keychain is not asked), put in the made-up ~/Applications; the signing line says ad-hoc, the version line the
       commit
  (b)  the same again: the CodeView that is not running is replaced
  (b') a made-up repository: a new commit, run again: the new program is in, the version line names the new commit
  (b'') the made-up home's git rewrites the repository's URL (url.*.insteadOf): installed, then brought up to date
  (c)  a local change in the source folder: stops; (c2) the folder is not git; (c3) its origin is another repository;
       (c4) a clone without the installer's mark; (c5) the mark only in the global git config: each stops with the
       made-up home as it was (no .git/shallow)
  (d)  another bundle id in the app folder: stops, it is left as it was
  (e)  the CodeView in the app folder is running (a throwaway program, ending itself after 300 s): stops, it keeps
       running and is not replaced; (e2) an lsof that fails, (e3) one that ends 0 saying nothing: stops ("cannot tell")
  (f)  no Command Line Tools (xcode-select fails; a git, a swiftc and an xcrun that leave a mark if called): the
       message names xcode-select --install and none is called; (f2) an xcrun that says SDK 15.5: the Command Line
       Tools are old; (f3) the same with an Xcode selected (…/X.app/Contents/Developer): the message names Xcode
  (g)  the script cut at each line end before the last line, given to bash: nothing runs, nothing is made
  (h)  another run's lock is there: stops, saying how to remove a stale one; (h2) the same in the app folder
  (i)  --app-dir /Applications, (i2) ~/Applications linked to /Applications, (i3) --app-dir /applications (only when
       it is the same folder: skipped on a case-sensitive volume), (i3b) /System/Volumes/Data/Applications, (i3c)
       $HOME/x/../…/Applications (x not there), (i3d) --src-dir /Applications (its lock would be /Applications.installing, which / does not let be made), (i4) a stat first on PATH that
       answers as GNU's does: each stops before writing. These run with a repository that cannot be cloned and an
       lsof that leaves a mark, so a broken check stops at the clone and is seen, never writing there
  (j)  the new app cannot be put in (CODEVIEW_TEST_BREAK_SWAP=1): the old one is back as it was
  (j2) the run is stopped (TERM, sent by this check to the script it started, by its pid) between moving the old app
       aside and putting the new one in, with a new commit to put in: the old one is back as it was (not the new
       one), the run says so, no temporary folder or lock is left
"""
from __future__ import annotations

import argparse
import os
import secrets
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
BOOT = HERE / "installer" / "bootstrap.sh"
BID = "local.jui.codeview"
CLT = Path("/Library/Developer/CommandLineTools")
PLIST = """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>{bid}</string>
<key>CFBundleExecutable</key><string>CodeView</string></dict></plist>
"""
FAKE_BUILD = """#!/bin/bash
# made-up build: the app's folder, its program a script saying the stamp, signed ad-hoc
set -e
cd "$(dirname "$0")"
rm -rf build/CodeView.app
mkdir -p build/CodeView.app/Contents/MacOS
cp Info.plist build/CodeView.app/Contents/Info.plist
printf '#!/bin/sh\\necho %s\\n' "$(cat stamp)" > build/CodeView.app/Contents/MacOS/CodeView
chmod +x build/CodeView.app/Contents/MacOS/CodeView
codesign -s - --force build/CodeView.app 2>/dev/null
echo built build/CodeView.app
"""
GIT_ENV = {"GIT_AUTHOR_NAME": "check", "GIT_AUTHOR_EMAIL": "check@example.invalid",
           "GIT_COMMITTER_NAME": "check", "GIT_COMMITTER_EMAIL": "check@example.invalid",
           "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_SYSTEM": "/dev/null"}
RUN_LIMIT = 900        # seconds for one run of the script (the real build takes minutes)
WAIT_C = "#include <unistd.h>\nint main(void){alarm(300);for(;;)pause();}\n"
# the checks the red runs take out: [(the text in bootstrap.sh, what replaces it), …]
RESTORE = ('        /bin/mv "${t}/old/CodeView.app" "${d}" && printf', '        false && printf')
REDS = {
    "d": [('[ "$(bundle_id "${dest}")" = "${BUNDLE_ID}" ] \\\n      || fail', "true \\\n      || fail")],
    # check_dest's 0) is taken out, so none of its three runs stops; the is_running after the old app is moved aside
    # puts it back and stops, so the case fails at the source made
    "e": [('      0) fail "CodeView が動いています。CodeView を終了してから、もう一度流してください" ;;', "      0) ;;")],
    "lsof": [("    return 2      # 0 with nothing said", "    return 1      # 0 with nothing said")],
    # both ways the old app comes back: put_back, and the exit's restore
    "putback": [('    put_back\n    fail "新しい CodeView を置けませんでした', '    fail "新しい CodeView を置けませんでした'), RESTORE],
    "f": [('dev="$(xcode-select -p 2>/dev/null)" || fail "${no_clt}"', 'dev="$(xcode-select -p 2>/dev/null)" || dev=/usr')],
    "j2": [RESTORE],
}
# the failure each red run must end in, written by hand
RED_WANT = {"d": "(d) ended 0, expected 1", "e": "(e) the source was made", "lsof": "(e2) ended 0, expected 1",
            "putback": "(j) the old CodeView is not back", "f": "(f) git, swiftc or xcrun was called",
            "j2": "(j2) the old CodeView is not back"}
RED_CASE = {"d": "d", "e": "e", "lsof": "e2", "putback": "j", "f": "f", "j2": "j2"}


class Fail(Exception):
    pass


ROOT: Path = HERE / "build" / "installer-test" / secrets.token_hex(6)
EMPTY_HOME = ROOT / "home-for-git"
STARTED: list[subprocess.Popen] = []


def base_env() -> dict:
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_") and not k.startswith("CODEVIEW_")
           and k not in ("HOME", "XDG_CONFIG_HOME", "DEVELOPER_DIR", "BASH_ENV", "ENV")}
    return {**env, **GIT_ENV, "HOME": str(EMPTY_HOME), "XDG_CONFIG_HOME": str(EMPTY_HOME / ".config")}


def run(cmd, env=None, cwd=None, input_=None, check=True, timeout=120):
    p = subprocess.run(cmd, env=env if env is not None else base_env(), cwd=cwd, input=input_,
                       capture_output=True, text=True, timeout=timeout)
    if check and p.returncode != 0:
        raise Fail(f"{cmd[0]} ended {p.returncode}: {p.stderr.strip()[-400:]}")
    return p


class Done:
    def __init__(self, code: int, out: str, err: str):
        self.returncode, self.stdout, self.stderr = code, out, err


def stop_group(proc: subprocess.Popen) -> None:
    """our own run of the script and what it started (its own process group), while its head is not reaped"""
    if proc.poll() is None:
        try:
            os.killpg(proc.pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
        try:
            proc.wait(10)
        except subprocess.TimeoutExpired:
            try:
                os.killpg(proc.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            proc.wait()


class Home:
    """a made-up home under ROOT; every run of the script gets HOME and the folders from here"""

    def __init__(self, name: str):
        self.dir = ROOT / name
        self.dir.mkdir(parents=True)
        self.src = self.dir / ".jui-codeview"
        self.apps = self.dir / "Applications"
        self.app = self.apps / "CodeView.app"

    def env(self, repo: str, extra=None, path=None) -> dict:
        e = {**base_env(), "HOME": str(self.dir), "XDG_CONFIG_HOME": str(self.dir / ".config"), "CODEVIEW_REPO": repo,
             "SIGN_IDENTITIES": "", "SIGN_IDENTITIES_ALL": ""}
        e.update(extra or {})
        if path is not None:
            e["PATH"] = path
        return e

    def start(self, boot: Path | None, repo: str, args=(), extra=None, path=None, text=None) -> subprocess.Popen:
        """the script (or, with boot None, bash reading text) in its own process group"""
        argv = ["/bin/bash", str(boot), *args] if boot is not None else ["/bin/bash"]
        proc = subprocess.Popen(argv, env=self.env(repo, extra, path), stdin=subprocess.PIPE if text is not None else subprocess.DEVNULL,
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, start_new_session=True)
        proc.text_in = text
        STARTED.append(proc)
        return proc

    def finish(self, proc: subprocess.Popen) -> Done:
        try:
            out, err = proc.communicate(input=getattr(proc, "text_in", None), timeout=RUN_LIMIT)
        except subprocess.TimeoutExpired:
            stop_group(proc)
            raise Fail(f"a run of the script went past {RUN_LIMIT} s")
        return Done(proc.returncode, out, err)

    def boot(self, boot: Path, repo: str, args=(), extra=None, path=None) -> Done:
        return self.finish(self.start(boot, repo, args, extra, path))


def fake_repo(stamp: str) -> Path:
    r = ROOT / "fake-repo"
    if not r.exists():
        r.mkdir(parents=True)
        run(["git", "init", "-q", "-b", "main", str(r)])
        (r / "build.sh").write_text(FAKE_BUILD)
        (r / "build.sh").chmod(0o755)
        (r / "Info.plist").write_text(PLIST.format(bid=BID))
        (r / ".gitignore").write_text("build/\n")
    (r / "stamp").write_text(stamp + "\n")
    run(["git", "-C", str(r), "add", "-A"])
    run(["git", "-C", str(r), "commit", "-q", "-m", stamp])
    return r


def expect(case: str, p: Done, code: int, text: str | None):
    out = p.stdout + p.stderr
    if p.returncode != code:
        raise Fail(f"({case}) ended {p.returncode}, expected {code}: {out.strip()[-600:]}")
    if text is not None and text not in out:
        raise Fail(f"({case}) the output does not say '{text}': {out.strip()[-600:]}")


def tree(p: Path) -> list:
    """the folder's files, links and contents, to see that it was left as it was"""
    if not p.exists() and not p.is_symlink():
        return []
    if p.is_symlink():
        return [("", b"->" + os.readlink(p).encode())]
    if p.is_file():
        return [("", p.read_bytes())]
    return sorted((str(f.relative_to(p)), b"->" + os.readlink(f).encode() if f.is_symlink() else f.read_bytes() if f.is_file() else b"/")
                  for f in p.rglob("*"))


def no_temp(case: str, h: Home):
    left = [x.name for x in h.apps.glob(".codeview-install.*")] if h.apps.exists() else []
    lock = [x.name for x in h.dir.glob(".*.installing")]
    if left or lock:
        raise Fail(f"({case}) left behind: {left + lock}")


def bid_of(app: Path) -> str:
    return run(["/usr/bin/plutil", "-extract", "CFBundleIdentifier", "raw", "-o", "-", str(app / "Contents/Info.plist")], check=False).stdout.strip()


def tool(path: Path, body: str) -> Path:
    path.write_text("#!/bin/sh\n" + body)
    path.chmod(0o755)
    return path


def main() -> int:
    ap = argparse.ArgumentParser(description="checks installer/bootstrap.sh in a made-up home")
    ap.add_argument("--quick", action="store_true")
    ap.add_argument("--red")
    a = ap.parse_args()                            # anything else: argparse's message, ending 2
    quick, red = a.quick, a.red
    if red is not None and red not in REDS:
        print(f"INSTALLER RED FAIL: --red {red}: not one of {', '.join(REDS)}")
        return 1
    ROOT.mkdir(parents=True)
    (EMPTY_HOME / ".config").mkdir(parents=True)
    boot = BOOT
    if red:
        quick = True
        src = BOOT.read_text()
        for old, new in REDS[red]:
            if src.count(old) != 1:
                print(f"INSTALLER RED FAIL: --red {red}: its check is not found once in bootstrap.sh")
                shutil.rmtree(ROOT)
                return 1
            src = src.replace(old, new)
        boot = ROOT / "bootstrap-red.sh"
        boot.write_text(src)
    only = RED_CASE.get(red) if red else None
    want = lambda case: only is None or case == only          # noqa: E731
    n = 0
    throwaway: list[subprocess.Popen] = []

    def stop_ours(*_):
        raise SystemExit(1)                        # the finally below stops only what this check started
    signal.signal(signal.SIGTERM, stop_ours)
    signal.signal(signal.SIGHUP, stop_ours)

    def install_once(h: Home, repo: str):
        expect(f"{h.dir.name}-setup", h.boot(boot, repo), 0, "入れました")

    def fake_app(h: Home, bid=BID):
        (h.app / "Contents/MacOS").mkdir(parents=True, exist_ok=True)
        (h.app / "Contents/Info.plist").write_text(PLIST.format(bid=bid))
        (h.app / "Contents/MacOS/CodeView").write_text("#!/bin/sh\n")

    try:
        fake = fake_repo("one")
        frepo = "file://" + str(fake)
        nowhere = "file://" + str(ROOT / "no-such-repo")
        mark = ROOT / "lsof-called"
        lsof_mark = tool(ROOT / "lsof-mark", f"echo \"$*\" >> '{mark}'\nexit 1\n")

        if not quick:
            # (a) with the Command Line Tools when their SDK is new enough; (b) with the selected developer folder
            branch = run(["git", "-C", str(HERE), "rev-parse", "--abbrev-ref", "HEAD"]).stdout.strip()
            if branch == "HEAD":
                raise Fail("(a) this checkout is not on a branch (detached HEAD): check out a branch first")
            common = run(["git", "-C", str(HERE), "rev-parse", "--path-format=absolute", "--git-common-dir"]).stdout.strip()
            repo = "file://" + common
            clt = ""
            if (CLT / "usr/bin/swiftc").exists():
                v = run(["xcrun", "--sdk", "macosx", "--show-sdk-version"], env={**base_env(), "DEVELOPER_DIR": str(CLT)}, check=False).stdout.strip()
                if v.split(".")[0].isdigit() and int(v.split(".")[0]) >= 26:
                    clt = str(CLT)
            h = Home("ab")
            p = h.boot(boot, repo, ["--ref", branch], extra={"DEVELOPER_DIR": clt} if clt else None)
            expect("a", p, 0, f"入れました: {h.app}")
            if "signed ad-hoc" not in p.stdout:
                raise Fail(f"(a) no ad-hoc signing line: {p.stdout.strip()[-300:]}")
            if bid_of(h.app) != BID or not (h.app / "Contents/MacOS/CodeView").is_file():
                raise Fail("(a) the app put in is not CodeView")
            head = run(["git", "-C", str(h.src), "rev-parse", "--short", "HEAD"]).stdout.strip()
            if f"（{head}）" not in p.stdout:
                raise Fail(f"(a) the version line does not name {head}: {p.stdout.strip()}")
            no_temp("a", h)
            print(f"(a) built with {'the Command Line Tools (' + clt + ')' if clt else 'the selected developer folder'}")
            n += 1
            ino = (h.app / "Contents/MacOS/CodeView").stat().st_ino
            p = h.boot(boot, repo, ["--ref", branch])
            expect("b", p, 0, "ソースを最新にします")
            if (h.app / "Contents/MacOS/CodeView").stat().st_ino == ino:
                raise Fail("(b) the app was not replaced")
            no_temp("b", h)
            print("(b) built with the selected developer folder")
            n += 1

        if want("b'"):
            h = Home("b2")
            install_once(h, frepo)
            fake_repo("two")
            new = run(["git", "-C", str(fake), "rev-parse", "--short", "HEAD"]).stdout.strip()
            p = h.boot(boot, frepo)
            expect("b'", p, 0, f"（{new}）")
            if (h.app / "Contents/MacOS/CodeView").read_text() != "#!/bin/sh\necho two\n":
                raise Fail("(b') the program put in is not the new one")
            no_temp("b'", h)
            n += 1

        if want("b''"):
            # the URL as given is one nothing answers; the made-up home's git rewrites it to the made-up repository
            h = Home("b3")
            alias = "https://example.invalid/codeview.git"
            cfg = h.dir / "gitconfig"
            cfg.write_text(f'[url "{frepo}"]\n\tinsteadOf = {alias}\n')
            ex = {"GIT_CONFIG_GLOBAL": str(cfg)}
            expect("b''-setup", h.boot(boot, alias, extra=ex), 0, "入れました")
            fake_repo("insteadof")
            new = run(["git", "-C", str(fake), "rev-parse", "--short", "HEAD"]).stdout.strip()
            expect("b''", h.boot(boot, alias, extra=ex), 0, f"（{new}）")
            no_temp("b''", h)
            n += 1

        def stops_as_was(case: str, h: Home, text: str, extra=None):
            fake_repo(f"more-{case}")                 # a commit the run must not fetch
            before = tree(h.dir)
            p = h.boot(boot, frepo, extra=extra)
            expect(case, p, 1, text)
            if tree(h.dir) != before:
                raise Fail(f"({case}) the made-up home changed")
            if (h.src / ".git/shallow").exists() and case != "c":
                raise Fail(f"({case}) the clone was made shallow")

        if want("c"):
            h = Home("c")
            install_once(h, frepo)
            (h.src / "stamp").write_text("changed here\n")
            stops_as_was("c", h, "手元の変更があります")
            n += 1
            h = Home("c2")
            h.src.mkdir()
            (h.src / "mine.txt").write_text("someone's\n")
            stops_as_was("c2", h, "CodeView のリポジトリではない物があります")
            n += 1
            h = Home("c3")
            run(["git", "clone", "-q", frepo, str(h.src)])
            run(["git", "-C", str(h.src), "remote", "set-url", "origin", "file:///elsewhere/other.git"])
            stops_as_was("c3", h, "別のリポジトリです")
            n += 1
            h = Home("c4")
            run(["git", "clone", "-q", frepo, str(h.src)])
            stops_as_was("c4", h, "このインストーラーが作った置き場所ではありません")
            n += 1
            h = Home("c5")
            run(["git", "clone", "-q", frepo, str(h.src)])
            gcfg = h.dir / "gitconfig"
            gcfg.write_text("[codeview]\n\tinstaller = 1\n")
            stops_as_was("c5", h, "このインストーラーが作った置き場所ではありません", extra={"GIT_CONFIG_GLOBAL": str(gcfg)})
            n += 1

        if want("d"):
            h = Home("d")
            fake_app(h, "example.other.app")
            (h.app / "Contents/keep").write_text("someone's\n")
            before = tree(h.dir)
            p = h.boot(boot, frepo)
            expect("d", p, 1, "CodeView ではない物があります")
            if tree(h.dir) != before:
                raise Fail("(d) the other app was changed, or something was made")
            n += 1

        if want("e"):
            h = Home("e")
            (h.app / "Contents/MacOS").mkdir(parents=True)
            (h.app / "Contents/Info.plist").write_text(PLIST.format(bid=BID))
            c = ROOT / "wait.c"
            c.write_text(WAIT_C)
            exe = h.app / "Contents/MacOS/CodeView"
            run(["cc", "-o", str(exe), str(c)])
            proc = subprocess.Popen([str(exe)], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            throwaway.append(proc)
            for _ in range(100):                   # until lsof sees it (its own check, not a fixed wait)
                if str(proc.pid) in run(["/usr/sbin/lsof", "-t", "--", str(exe)], check=False).stdout.split():
                    break
                time.sleep(0.05)
            else:
                raise Fail("(e) lsof never saw the running program")
            before = tree(h.app)
            p = h.boot(boot, frepo)
            expect("e", p, 1, "CodeView を終了してから")
            if proc.poll() is not None:
                raise Fail("(e) the running CodeView stopped")
            if tree(h.app) != before:
                raise Fail("(e) the running CodeView was replaced")
            if h.src.exists():
                raise Fail("(e) the source was made")
            n += 1

        if want("e2"):
            h = Home("e2")
            fake_app(h)
            bad = tool(ROOT / "lsof-fails", "exit 2\n")
            before = tree(h.dir)
            p = h.boot(boot, frepo, extra={"CODEVIEW_LSOF": str(bad)})
            expect("e2", p, 1, "動いているかを確かめられません")
            if tree(h.dir) != before:
                raise Fail("(e2) something was changed")
            n += 1
            h = Home("e3")
            fake_app(h)
            quiet = tool(ROOT / "lsof-quiet", "exit 0\n")
            before = tree(h.dir)
            p = h.boot(boot, frepo, extra={"CODEVIEW_LSOF": str(quiet)})
            expect("e3", p, 1, "動いているかを確かめられません")
            if tree(h.dir) != before:
                raise Fail("(e3) something was changed")
            n += 1

        if want("f"):
            h = Home("f")
            fb = ROOT / "path-f"
            fb.mkdir()
            fmark = ROOT / "f-called"
            tool(fb / "xcode-select", "exit 2\n")
            for t in ("git", "swiftc", "xcrun"):
                tool(fb / t, f"echo {t} >> '{fmark}'\nexit 1\n")
            p = h.boot(boot, frepo, path=f"{fb}:/usr/bin:/bin:/usr/sbin")
            if fmark.exists():
                raise Fail(f"(f) git, swiftc or xcrun was called: {fmark.read_text().split()}")
            expect("f", p, 1, "xcode-select --install で入れてから")
            if h.src.exists() or h.apps.exists():
                raise Fail("(f) something was made")
            n += 1
        if want("f2"):
            h = Home("f2")
            fb = ROOT / "path-f2"
            dev = ROOT / "dev-f2"
            dev.mkdir()
            fb.mkdir()
            tool(fb / "xcode-select", f"echo '{dev}'\n")
            tool(fb / "xcrun", 'case "$*" in *--show-sdk-version*) echo 15.5 ;; *) echo /usr/bin/true ;; esac\n')
            p = h.boot(boot, frepo, path=f"{fb}:/usr/bin:/bin:/usr/sbin")
            expect("f2", p, 1, "Command Line Tools が古いです（macOS 26 の SDK が要ります。今は 15.5）")
            if h.src.exists() or h.apps.exists():
                raise Fail("(f2) something was made")
            n += 1
            h = Home("f3")
            fb = ROOT / "path-f3"
            dev = ROOT / "X.app" / "Contents" / "Developer"
            dev.mkdir(parents=True)
            fb.mkdir()
            tool(fb / "xcode-select", f"echo '{dev}'\n")
            tool(fb / "xcrun", 'case "$*" in *--show-sdk-version*) echo 15.5 ;; *) echo /usr/bin/true ;; esac\n')
            p = h.boot(boot, frepo, path=f"{fb}:/usr/bin:/bin:/usr/sbin")
            expect("f3", p, 1, f"選ばれている Xcode（{dev}）の SDK は 15.5 です")
            if h.src.exists() or h.apps.exists():
                raise Fail("(f3) something was made")
            n += 1

        if want("g"):
            h = Home("g")
            lines = boot.read_text().splitlines(keepends=True)
            for k in range(1, len(lines)):         # every cut before the last line, each in its own group
                p = h.finish(h.start(None, frepo, text="".join(lines[:k])))
                if "codeview-install:" in p.stdout + p.stderr or h.src.exists() or h.apps.exists():
                    raise Fail(f"(g) cut after line {k}, something ran: {(p.stdout + p.stderr).strip()[-300:]}")
            n += 1

        if want("h"):
            h = Home("h")
            lock = h.dir / ".jui-codeview.installing"
            lock.mkdir()
            p = h.boot(boot, frepo)
            expect("h", p, 1, f"rmdir \"{lock}\" で消してから")
            if not lock.is_dir() or h.src.exists():
                raise Fail("(h) the other run's lock was removed, or the source was made")
            n += 1
            h = Home("h2")
            lock = h.apps / ".codeview-install.lock"
            lock.mkdir(parents=True)
            p = h.boot(boot, frepo)
            expect("h2", p, 1, f"rmdir \"{lock}\" で消してから")
            if not lock.is_dir() or h.app.exists() or (h.src / "build").exists():
                raise Fail("(h2) the other run's lock was removed, or something was built or put in")
            n += 1

        if want("i"):
            # a repository that cannot be cloned and an lsof that leaves a mark: a broken check stops at the clone
            safe = {"CODEVIEW_LSOF": str(lsof_mark)}
            same = os.path.exists("/applications") and os.path.samefile("/applications", "/Applications")   # dev and inode
            gnu = ROOT / "path-i4"
            gnu.mkdir()
            tool(gnu / "stat", "echo \"stat: cannot read file system information for '$3'\" >&2\nexit 1\n")
            for case, home, argv, text, path in (
                    ("i", "i", ["--app-dir", "/Applications"], "/Applications には入れません", None),
                    ("i2", "i2", [], "/Applications を指しています", None),
                    ("i3", "i3", ["--app-dir", "/applications"], "/Applications と同じフォルダか、その中です", None),
                    ("i3b", "i3b", ["--app-dir", "/System/Volumes/Data/Applications"], "/Applications と同じフォルダか、その中です", None),
                    ("i3c", "i3c", None, ". や .. を含まない絶対パスで指定してください", None),
                    ("i3d", "i3d", ["--src-dir", "/Applications"], "/Applications にはソースを置けません", None),
                    ("i4", "i4", ["--app-dir", "/System/Volumes/Data/Applications"], "/Applications と同じフォルダか、その中です",
                     f"{gnu}:/usr/bin:/bin:/usr/sbin")):
                if case == "i3" and not same:
                    print("(i3) skipped: case-sensitive volume")
                    continue
                h = Home(home)
                if case == "i2":
                    h.apps.symlink_to("/Applications")
                if case == "i3c":                  # $HOME/x/../…/../Applications, x not there: up to / and down
                    argv = ["--app-dir", str(h.dir) + "/x" + "/.." * len(h.dir.parts) + "/Applications"]
                p = h.boot(boot, nowhere, argv, extra=safe, path=path)
                if mark.exists():
                    raise Fail(f"({case}) lsof was called: {mark.read_text().strip()}")
                expect(case, p, 1, text)
                if h.src.exists() or (h.dir / "x").exists() or any(x.name.endswith(".installing") for x in h.dir.iterdir()):
                    raise Fail(f"({case}) something was made")
                n += 1

        if want("j"):
            h = Home("j")
            install_once(h, frepo)
            before = tree(h.app)
            p = h.boot(boot, frepo, extra={"CODEVIEW_TEST_BREAK_SWAP": "1"})
            expect("j", p, 1, "新しい CodeView を置けませんでした")
            if tree(h.app) != before:
                raise Fail("(j) the old CodeView is not back as it was")
            no_temp("j", h)
            n += 1

        if want("j2"):
            # an lsof that, asked about the old app moved aside, sends TERM to the run this check started (its pid,
            # from a file this check writes) and says "not running"
            h = Home("j2")
            install_once(h, frepo)
            before = tree(h.app)
            fake_repo("j2-new")                        # the app it would put in differs from the old one
            pidf = ROOT / "j2.pid"
            stopper = tool(ROOT / "lsof-stop", f'case "$*" in */.codeview-install.??????/old/CodeView.app/*) kill -TERM "$(cat \'{pidf}\')" ;; esac\nexit 1\n')
            proc = h.start(boot, frepo, extra={"CODEVIEW_LSOF": str(stopper)})
            pidf.write_text(str(proc.pid))
            p = h.finish(proc)
            if p.returncode != 143:
                raise Fail(f"(j2) ended {p.returncode}, expected 143 (stopped): {(p.stdout + p.stderr).strip()[-400:]}")
            if tree(h.app) != before:
                raise Fail("(j2) the old CodeView is not back as it was")
            if "前の CodeView を戻しました" not in p.stderr:
                raise Fail(f"(j2) the run does not say it put the old one back: {p.stderr.strip()[-300:]}")
            no_temp("j2", h)
            if (h.apps / ".codeview-install.lock").exists():
                raise Fail("(j2) the app folder's lock was left")
            n += 1
    except Fail as e:
        if red:
            ok = str(e).startswith(RED_WANT[red])
            print(f"INSTALLER RED OK {red}" if ok else f"INSTALLER RED FAIL: --red {red} failed otherwise: {e}")
            return 0 if ok else 1
        print(f"INSTALLER CHECK FAIL: {e}")
        return 1
    finally:
        for sig in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):   # a second signal does not cut the clean-up short
            signal.signal(sig, signal.SIG_IGN)
        for proc in STARTED:
            stop_group(proc)
        for proc in throwaway:
            if proc.poll() is None:
                proc.kill()
                proc.wait()
        if ROOT.parent.name == "installer-test" and ROOT.parent.parent == HERE / "build":
            shutil.rmtree(ROOT)
    if red:
        print(f"INSTALLER RED FAIL: --red {red}: case ({RED_CASE[red]}) passed without its check")
        return 1
    print(f"INSTALLER CHECK OK {n}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
