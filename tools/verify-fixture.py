#!/usr/bin/env python3
"""Builds the verify-app fixture: a throwaway repository, its verification records and screen-test results.

    python3 tools/verify-fixture.py <out> [--case all|none|failed|partial|uifail|napp|unspec3|home|outside|
                                                  fanout|sparse] [--app <folder>] [--check-with <toolchain checkout>]

<out> must be under build/ (exit 2 otherwise); it is removed and made again:

    <out>/repo            a copy of --app (default tools/fixtures/verify-app) committed once on main
    <out>/verify          the record base (--verify-dir); <out>/verify/<store key>/ holds the records
    <out>/results         the screen-test results (--results-dir)
    <out>/scenarios.json  the scenario config (--scenario-config)

The records come from the templates in tools/fixtures/verify-app-records/all/: the script puts in the sha256 of
the real files, the combined hash and the sha256 of the OpenAPI document, so the records are fresh for the repo.
The other cases are made from `all`; fanout and sparse are made as none is, with one spec of
tools/board-layout/fixtures/screens copied into the repository before its commit and VERIFY.spec set to the copy
(09 §3.2). Prints repo=, verify=, results=, scenario=, key= and, per record pair written,
hash7.<screen>.<platform>= (absolute real paths; these lines are not written into tracked files).

With --check-with, the reference record.py of that toolchain checkout then reads every written record (strict,
except home.<platform>.run.json, which must fail strict on X10 and pass the reader's check) and prints
"checked: <n> record(s)", or "INVALID <file name>: <reason code>" per mismatch (exit 1), or "CANNOT ATTEMPT: ..."
(exit 2) without a usable checkout. Without it nothing is checked.

Standard library only (the reference module is imported only from the given checkout).
Exit: 0 done, 1 a step failed or a record is invalid, 2 bad arguments or cannot attempt the check.
"""
import argparse
import copy
import hashlib
import json
import os
import re
import secrets
import shutil
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
TOP = os.path.dirname(HERE)
BUILD = os.path.join(TOP, "build")
DEFAULT_APP = os.path.join(HERE, "fixtures", "verify-app")
RECORDS = os.path.join(HERE, "fixtures", "verify-app-records", "all")
RESULTS = os.path.join(HERE, "fixtures", "verify-app-results", "all")

CASES = ("all", "none", "failed", "partial", "uifail", "napp", "unspec3", "home", "outside", "fanout", "sparse", "rest")
# 09 §3.2: the screens of the board placement test (11 5g.13): no record, no result, one spec copied in
BOARD_CASES = ("fanout", "sparse")
NO_RECORDS = ("none",) + BOARD_CASES
BOARD_SCREENS = os.path.join(HERE, "board-layout", "fixtures", "screens")
PLATFORMS = ("ios", "android", "web")

GIT_ENV = {"GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_SYSTEM": "/dev/null",
           "GIT_AUTHOR_DATE": "2026-12-02T00:00:00+0000", "GIT_COMMITTER_DATE": "2026-12-02T00:00:00+0000"}
GIT_OPTS = ["-c", "user.name=fixture", "-c", "user.email=fixture@example.invalid",
            "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null"]
GIT_ENV_DROP = ("GIT_DIR", "GIT_WORK_TREE", "GIT_COMMON_DIR", "GIT_INDEX_FILE", "GIT_PREFIX", "GIT_NAMESPACE",
                # the caller's identity would win over -c user.name / user.email (04 13.1: the identity is fixed)
                "GIT_AUTHOR_NAME", "GIT_AUTHOR_EMAIL", "GIT_COMMITTER_NAME", "GIT_COMMITTER_EMAIL", "EMAIL")

OPENAPI = "docs/api/openapi.json"
OUTSIDE_FROM = "web/tests/unit/generated/register.branches.test.ts"
OUTSIDE_TO = "e2e/register.branches.test.ts"
FAILED_MESSAGE = "expected 'complete' to be 'login'"

# unspec3: the lines that hold the two branch arms of EmailNormalizer on the native platforms (09 §3.2).
UNSPEC3_KEYS = {"android": ("ch == '＠'", "out != out.trim()"),
                "ios": ('ch == "＠"', "out != out.trimmingCharacters(in: .whitespacesAndNewlines)")}

# home: the extents of the four methods without a contract (09 §3.2; the file is not in the fixture).
HOME_EXTENTS = (("onAppear", 10, 12, 0), ("onScroll", 14, 16, 0), ("onPullDistanceChanged", 18, 24, 2),
                ("onDisappear", 26, 28, 0))


class Fail(Exception):
    """A step that cannot be done; the message is one English line."""


# --- the record rules (01 §1.2, §2.1, §2.2, §4) ---


def canonical_path(path):
    """The absolute path with links resolved and the case spelled as on disk (01 §1.2)."""
    p = os.path.realpath(path)
    if sys.platform != "darwin":
        return p
    import fcntl

    fd = os.open(p, os.O_RDONLY)
    try:
        raw = fcntl.fcntl(fd, fcntl.F_GETPATH, b"\0" * 1024)
    finally:
        os.close(fd)
    return os.fsdecode(raw.split(b"\0", 1)[0])


def store_key(app_dir):
    """01 §1.2: sha256(C + "\\n" + rel)[:16]."""
    a = canonical_path(app_dir)
    argv = ["git", "-C", a, *GIT_OPTS, "-c", "core.fsmonitor=false", "--no-optional-locks", "rev-parse",
            "--path-format=absolute", "--git-common-dir", "--show-toplevel"]
    p = subprocess.run(argv, capture_output=True, text=True, env=git_env())      # no user or system config (04 13.1)
    if p.returncode != 0:
        raise Fail(f"not inside a git work tree: {a}")
    lines = p.stdout.split("\n")
    if len(lines) != 3 or lines[2] != "":
        raise Fail("unexpected git rev-parse output (git 2.31 or newer is required)")
    c, r = canonical_path(lines[0]), canonical_path(lines[1])
    ab, rb = os.fsencode(a), os.fsencode(r)
    if ab == rb:
        rel = "."
    elif ab.startswith(rb + b"/") and len(ab) > len(rb) + 1:
        rel = os.fsdecode(ab[len(rb) + 1:])
    else:
        raise Fail(f"{a} is not under the work tree root {r}")
    return hashlib.sha256(os.fsencode(c) + b"\n" + os.fsencode(rel)).hexdigest()[:16]


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while True:
            chunk = f.read(64 * 1024)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def combined_hash(files):
    h = hashlib.sha256()
    for f in sorted(files, key=lambda f: f["path"].encode("utf-8")):
        h.update(f["path"].encode("utf-8") + b"\0" + f["sha256"].encode("ascii") + b"\n")
    return h.hexdigest()


def branch_id(path, owner_kind, owner_name, kind, excerpt, occurrence):
    return hashlib.sha1("\n".join((path, owner_kind, owner_name, kind, excerpt, str(occurrence)))
                        .encode("utf-8")).hexdigest()


RECORD_NAME = re.compile("([^./\u0000\n][^/\u0000\n]*)\\.(ios|android|web)\\.(run|mutation)\\.json")
MAX_RECORD_BYTES = 8 * 1024 * 1024


def write_record(store_dir, doc):
    """01 §2.2 from step 2 on. Step 1 (the writer's strict check) is not copied here: --check-with runs the
    reference implementation on the written records instead (09 §3.1)."""
    name = f"{doc['screen']}.{doc['platform']}.{doc['kind']}.json"
    if RECORD_NAME.fullmatch(name) is None:
        raise Fail(f"not a record name: {name}")
    data = (json.dumps(doc, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
    if len(data) > MAX_RECORD_BYTES:
        raise Fail(f"{name}: too-large")
    os.makedirs(os.path.dirname(store_dir), mode=0o700, exist_ok=True)
    os.makedirs(store_dir, mode=0o700, exist_ok=True)
    cutoff = time.time() - 3600
    for entry in os.scandir(store_dir):
        if entry.name.startswith(".") and entry.name.endswith(".tmp"):
            try:
                if entry.is_file(follow_symlinks=False) and entry.stat(follow_symlinks=False).st_mtime < cutoff:
                    os.unlink(entry.path)
            except OSError:
                pass
    tmp = os.path.join(store_dir, f".{name}.{os.getpid()}.{secrets.token_hex(4)}.tmp")
    try:
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        try:
            view = memoryview(data)
            while view:
                view = view[os.write(fd, view):]
            os.fsync(fd)
        finally:
            os.close(fd)
        os.replace(tmp, os.path.join(store_dir, name))
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise
    return os.path.join(store_dir, name)


# --- the repository ---


def git_env():
    env = {k: v for k, v in os.environ.items() if k not in GIT_ENV_DROP}
    env.update(GIT_ENV)
    env["GIT_CEILING_DIRECTORIES"] = os.path.realpath(BUILD)
    return env


def git(repo, *args):
    p = subprocess.run(["git", "-C", repo, *GIT_OPTS, *args], env=git_env(), capture_output=True, text=True)
    if p.returncode != 0:
        raise Fail(f"git {args[0]} failed: {p.stderr.strip()}")


def make_repo(app, repo, case):
    shutil.copytree(app, repo, symlinks=True)
    if case == "outside":
        dst = os.path.join(repo, OUTSIDE_TO)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        os.replace(os.path.join(repo, OUTSIDE_FROM), dst)
    if case == "rest":
        # 11 5h.1: register's spec gains onClear, a method without a contract (no record names it), so the screen
        # with screen tests holds a method of the heading row; everything else is as in `all`
        p = os.path.join(repo, "docs/screens/json/register.spec.json")
        with open(p, encoding="utf-8") as f:
            doc = json.load(f)
        doc["dataFlow"]["viewModel"]["methods"].append({"name": "onClear"})
        with open(p, "w", encoding="utf-8") as f:
            f.write(json.dumps(doc, ensure_ascii=False, indent=2) + "\n")
    if case in BOARD_CASES:
        dst = os.path.join(repo, board_spec(case))
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        shutil.copyfile(os.path.join(BOARD_SCREENS, case + ".spec.json"), dst)
    git(repo, "init", "-q", "-b", "main")
    git(repo, "add", "-A", ".")
    git(repo, "commit", "-q", "-m", "verify-app fixture")


# --- source positions (unspec3) ---


def utf16_len(s):
    return len(s.encode("utf-16-le")) // 2


def closing_line(lines, line, skip):
    """The 1-based line of the `}` that closes the first `{` on `line` at or after character `skip`."""
    depth, started = 0, False
    for i in range(line - 1, len(lines)):
        text = lines[i][skip:] if i == line - 1 else lines[i]
        for ch in text:
            if ch == "{":
                depth, started = depth + 1, True
            elif ch == "}" and started:
                depth -= 1
                if depth == 0:
                    return i + 1
    raise Fail("unbalanced braces")


def if_then_arm(repo, rel, key):
    """The if-then arm of the `if` statement on the first line holding `key`: from that `if` to the end of
    the statement (through its else blocks), the end exclusive; columns in UTF-16 units (01 §6.6)."""
    with open(os.path.join(repo, rel), encoding="utf-8") as f:
        lines = f.read().split("\n")
    for n, text in enumerate(lines, 1):
        if key in text:
            break
    else:
        raise Fail(f"{rel}: no line holds {key!r}")
    at = text.index(key)
    start = text.rfind("if", 0, at + 1)
    if start < 0:
        raise Fail(f"{rel}:{n}: no `if` before {key!r}")
    end = closing_line(lines, n, start)
    while lines[end - 1].lstrip().startswith("} else"):
        end = closing_line(lines, end, lines[end - 1].index("}") + 1)
    last = lines[end - 1]
    return {"path": rel, "start": {"line": n, "column": utf16_len(text[:start]) + 1},
            "end": {"line": end, "column": utf16_len(last[:last.index("}") + 1]) + 1},
            "kind": "if-then", "precision": "arm", "excerpt": text.strip()[:200],
            "owner": {"kind": "helper", "name": "EmailNormalizer"}, "tags": [], "suppressed": None}


def with_ids(branches):
    """Puts the 01 §6.6 id on each branch, in (path, start) order."""
    branches.sort(key=lambda b: (b["path"].encode("utf-8"), b["start"]["line"], b["start"]["column"] or 0))
    seen = {}
    out = []
    for b in branches:
        t = (b["path"], b["owner"]["kind"], b["owner"]["name"], b["kind"], b["excerpt"])
        occurrence = seen.get(t, 0)
        seen[t] = occurrence + 1
        b = dict(b)
        b.pop("id", None)
        out.append({"id": branch_id(*t, occurrence), **b})
    return out


# --- the cases ---


def load_templates():
    docs = {}
    for name in sorted(os.listdir(RECORDS)):
        if RECORD_NAME.fullmatch(name) is None:
            continue
        with open(os.path.join(RECORDS, name), encoding="utf-8") as f:
            docs[name] = json.load(f)
    return docs


def find_row(items, method, branch):
    for r in items:
        if r["method"] == method and r["branch"] == branch and r["also"] is None:
            return r
    raise Fail(f"no row {method} {branch}")


def home_records(repo, base_runs):
    """Case `home`: home.<platform>.run.json, made from the register run of the same platform (09 §3.2)."""
    with open(os.path.join(repo, "docs/screens/json/home.spec.json"), encoding="utf-8") as f:
        spec = json.load(f)
    rows = []
    for method, body in spec["branchContracts"]["methods"].items():
        for n, br in enumerate(body["branches"], 1):
            rows.append((method, n, br.get("when", {})))
    gen = {"web": "web/tests/unit/generated/home.branches.test.ts",
           "android": "android/app/src/test/java/com/example/branchtests/HomeBranchesTest.kt",
           "ios": "ios/Tests/Generated/HomeBranchesTest.swift"}
    out = {}
    for pf in PLATFORMS:
        reg = base_runs[pf]
        vm = next(e["path"] for e in reg["extents"] if e["owner"]["kind"] == "method")
        vm = vm.replace("RegisterViewModel", "HomeViewModel")
        duration = reg["tests"][0]["durationMs"]

        def name(method, n, when):
            if pf == "web":
                title = " & ".join(f"{k}={json.dumps(v, ensure_ascii=False)}" for k, v in when.items()) or "(empty when)"
                return f"home.{method} branch {n}: {title}"
            if pf == "android":
                return f"{method} branch {n}"
            return f"test_{method}_branch_{n}()"

        run = copy.deepcopy(reg["run"])
        run["command"] = [c.replace("register", "home").replace("Register", "Home") for c in run["command"]]
        out[pf] = {
            "format": "jsonui-verify-record", "version": 1, "kind": "run", "screen": "home", "platform": pf,
            "tool": copy.deepcopy(reg["tool"]), "run": run,
            "inputs": {"hash": "", "files": [{"path": "docs/screens/json/home.spec.json", "role": "spec", "sha256": ""},
                                             {"path": gen[pf], "role": "generated-test", "sha256": ""}]},
            "tests": [{"method": m, "branch": n, "also": None, "name": name(m, n, w), "status": "passed",
                       "durationMs": duration, "failure": None} for m, n, w in rows],
            "expected": [{"method": m, "branch": n, "also": None} for m, n, _w in rows],
            "unit": [],
            "scope": {"measured": False, "real": [], "mocked": []},
            "extents": [{"path": vm, "owner": {"kind": "method", "name": m}, "startLine": s, "endLine": e,
                         "contracted": False, "armsTotal": arms, "armsUnexecuted": 0}
                        for m, s, e, arms in HOME_EXTENTS],
            "unexecuted": {"measured": True, "reason": None, "branches": []},
            "responses": {"measured": True, "openapi": [{"path": OPENAPI, "sha256": ""}], "ops": []},
        }
    return out


def apply_case(case, docs, repo):
    if case == "failed":
        t = find_row(docs["register.web.run.json"]["tests"], "onSubmit", 5)
        t["status"] = "failed"
        t["failure"] = {"message": FAILED_MESSAGE}
    elif case in ("partial", "napp"):
        m = docs["register.web.mutation.json"]
        if case == "partial":
            m["complete"] = False
            targets = [r for r in m["rows"] if r["method"] == "onPasswordChanged"]
            detected = "unknown"
        else:
            targets = [find_row(m["rows"], "onPasswordChanged", 1)]
            detected = "not_applicable"
        for r in targets:
            r["detected"], r["killer"], r["mutantsTried"] = detected, None, 0
    elif case == "unspec3":
        for pf in ("ios", "android"):
            doc = docs[f"register.{pf}.run.json"]
            ext = [e for e in doc["extents"] if e["owner"] == {"kind": "helper", "name": "EmailNormalizer"}]
            if len(ext) != 1:
                raise Fail(f"register.{pf}.run.json: expected one EmailNormalizer extent, found {len(ext)}")
            ext[0]["armsUnexecuted"] = 2
            added = [if_then_arm(repo, ext[0]["path"], key) for key in UNSPEC3_KEYS[pf]]
            doc["unexecuted"]["branches"] = with_ids(doc["unexecuted"]["branches"] + added)
    elif case == "outside":
        for kind in ("run", "mutation"):
            for f in docs[f"register.web.{kind}.json"]["inputs"]["files"]:
                if f["path"] == OUTSIDE_FROM:
                    f["path"] = OUTSIDE_TO


def fill_inputs(doc, repo):
    files = sorted(doc["inputs"]["files"], key=lambda f: f["path"].encode("utf-8"))
    for f in files:
        f["sha256"] = sha256_file(os.path.join(repo, f["path"]))
    doc["inputs"]["files"] = files
    doc["inputs"]["hash"] = combined_hash(files)
    if doc["kind"] == "run":
        for o in doc["responses"]["openapi"]:
            o["sha256"] = sha256_file(os.path.join(repo, o["path"]))


def copy_results(dst, case):
    for dirpath, _dirs, names in os.walk(RESULTS):
        for name in sorted(names):
            if not name.endswith(".json"):
                continue
            src = os.path.join(dirpath, name)
            target = os.path.join(dst, os.path.relpath(src, RESULTS))
            os.makedirs(os.path.dirname(target), exist_ok=True)
            with open(src, encoding="utf-8") as f:
                text = f.read()
            if case == "uifail" and os.path.relpath(src, RESULTS).split(os.sep)[0] == "web":
                text = uifail(text)
            with open(target, "w", encoding="utf-8") as f:
                f.write(text)


def uifail(text):
    """Web only: `busy` failed with an error, `created` skipped (09 §3.2)."""
    swaps = (('"caseName": "busy", "status": "passed", "durationMs": 1000 }',
              '"caseName": "busy", "status": "failed", "error": "assertion failed", "durationMs": 1000 }'),
             ('"caseName": "created", "status": "passed", "durationMs": 1000 }',
              '"caseName": "created", "status": "skipped", "durationMs": 1000 }'))
    for old, new in swaps:
        if text.count(old) != 1:
            raise Fail(f"results template: expected one {old!r}")
        text = text.replace(old, new)
    return text


def first_line(repo, rel, needle):
    with open(os.path.join(repo, rel), encoding="utf-8") as f:
        for n, line in enumerate(f.read().split("\n"), 1):
            if needle in line:
                return n
    raise Fail(f"{rel}: no line holds {needle!r}")


def board_spec(case):
    """09 §3.2: where the spec of case fanout or sparse is copied to in the repository."""
    return f"docs/screens/json/{case}.spec.json"


# 11 5j.17, 09 3.3: the eight files VSTRIP opens, in order (8 at most: a ninth would close the oldest tab)
TAB_FILES = ["ios/Sources/VerifyApp/RegisterViewModel.swift",
             "android/app/src/main/java/com/example/verifyapp/RegisterViewModel.kt",
             "web/src/viewmodels/RegisterViewModel.ts",
             "ios/Sources/VerifyApp/RegisterUseCase.swift",
             "android/app/src/main/java/com/example/verifyapp/RegisterUseCase.kt",
             "web/src/usecases/RegisterUseCase.ts",
             "ios/Sources/VerifyApp/UserRepository.swift",
             "android/app/src/main/java/com/example/verifyapp/UserRepository.kt"]


def scenario_config(repo, case):
    """09 §3.3 (VERIFY.spec is the copied spec for fanout and sparse)."""
    reg = "docs/screens/json/register.spec.json"
    home = "docs/screens/json/home.spec.json"
    settings = "docs/screens/json/settings.spec.json"
    a = first_line(repo, reg, '"name": "onSubmit"')
    return {
        "app": "",
        "screen": "register",
        "VMODEL": {"app": "", "screens": ["register", "settings", "profile/profile_form"], "rounds": 2},
        "VCHAIN": {"preview": "settings"},      # 09 V2-35: the screen picked in the list while register is open
        "VERIFY": {
            "spec": board_spec(case) if case in BOARD_CASES else reg,
            "method": "onSubmit", "row": "3", "excludedRow": "500",
            "helper": "PasswordStrength", "noTests": "EmailNormalizer", "passThrough": "RegisterUseCase",
            "api": "POST /members", "appWide": "ApiClient",
            "large": home,
            "stills": "short" if case in BOARD_CASES else "full",
            "noRecord": "docs/screens/json/login.spec.json",
            "tabFiles": TAB_FILES,
            "longFile": "ios/Tests/Generated/JsonuiBranchRuntime.swift",     # 03 15.11: more lines than a window shows
            "tags": {"changed": ["onSubmit", "onEmailChanged", "POST /members"], "new": ["EmailNormalizer"],
                     "rows": {"onSubmit": ["500"]}, "label": "feat/register-409"},
        },
        "S3": {"specLine": a, "layoutLine": first_line(repo, "docs/screens/layouts/register.json", "@{onSubmit}"),
               "binding": "@{onSubmit}", "checkBinding": "email"},
        "KEYS": {"quickOpen": "registervm", "find": "onSubmit", "goto": "20"},
        "SPEC": {"mid": reg, "midLine": a,
                 "large": home, "largeLine": first_line(repo, home, '"structure"'),
                 "large2Line": first_line(repo, home, '"name": "onRefresh"'),
                 "large3Line": first_line(repo, home, '"name": "onTabChanged"'),
                 "component": settings, "componentLine": first_line(repo, settings, '"name": "onSave"')},
        "ATTR": {"spec": reg, "ids": ["email_field", "password_field", "submit_button"], "more": []},
        "API": {"spec": reg, "lines": [first_line(repo, reg, '"endpoint": "POST /members"')], "follow": 1,
                "cmdPane": "", "cmdPage": ""},
    }


def build(out, case, app, name="repo"):
    if os.path.islink(out) or os.path.isfile(out):
        os.unlink(out)
    elif os.path.isdir(out):
        shutil.rmtree(out)
    os.makedirs(out)
    repo = os.path.join(out, name)          # --name: the folder's name is the app's shown name (the video's sample-app)
    make_repo(app, repo, case)
    key = store_key(repo)
    verify = os.path.join(out, "verify")
    os.makedirs(verify, mode=0o700)
    hash7 = []
    if case not in NO_RECORDS:
        docs = load_templates()
        if len(docs) != 12:
            raise Fail(f"{RECORDS}: expected 12 record templates, found {len(docs)}")
        apply_case(case, docs, repo)
        extra = {}
        if case == "home":
            runs = {pf: docs[f"register.{pf}.run.json"] for pf in PLATFORMS}
            extra = {f"home.{pf}.run.json": d for pf, d in home_records(repo, runs).items()}
        store = os.path.join(verify, key)
        for name, doc in list(docs.items()) + list(extra.items()):
            fill_inputs(doc, repo)
            write_record(store, doc)
        written = {**docs, **extra}
        for screen in ("register", "_app", "home"):
            for pf in PLATFORMS:
                doc = written.get(f"{screen}.{pf}.run.json")
                if doc is not None:
                    hash7.append(f"hash7.{screen}.{pf}={doc['inputs']['hash'][:7]}")
    results = os.path.join(out, "results")
    os.makedirs(results)
    if case not in NO_RECORDS:
        copy_results(results, case)
    scenario = os.path.join(out, "scenarios.json")
    with open(scenario, "w", encoding="utf-8") as f:
        f.write(json.dumps(scenario_config(repo, case), ensure_ascii=False, indent=2) + "\n")
    print(f"repo={canonical_path(repo)}")
    print(f"verify={canonical_path(verify)}")
    print(f"results={canonical_path(results)}")
    print(f"scenario={canonical_path(scenario)}")
    print(f"key={key}")
    for line in hash7:
        print(line)
    return os.path.join(verify, key)


def check_with(checkout, store):
    """09 §3.1: the reference record.py reads every written record; strict for all but home.<platform>.run.json,
    which must fail strict (X10) and pass the reader's check. Returns the exit code."""
    sys.path.insert(0, os.path.join(checkout, "test_tools"))
    try:
        from jsonui_test_cli.verify.record import read_record, validate_record
    except Exception as e:  # noqa: BLE001 - any import failure means the checkout cannot be used
        print(f"CANNOT ATTEMPT: cannot import record.py from {checkout}: {e}")
        return 2
    import pathlib

    names = sorted(n for n in os.listdir(store) if RECORD_NAME.fullmatch(n)) if os.path.isdir(store) else []
    bad = 0
    for name in names:
        doc, reason = read_record(pathlib.Path(store, name))
        if reason is None:
            strict = validate_record(doc, strict=True)
            if re.fullmatch(r"home\.(ios|android|web)\.run\.json", name):
                if strict is None:
                    reason = "strict check passed (X10 expected)"
                else:
                    reason = validate_record(doc, strict=False)
            else:
                reason = strict
        if reason is not None:
            bad += 1
            print(f"INVALID {name}: {reason}")
    if bad:
        return 1
    print(f"checked: {len(names)} record(s)")
    return 0


def main():
    ap = argparse.ArgumentParser(prog="verify-fixture.py")
    ap.add_argument("out")
    ap.add_argument("--case", choices=CASES, default="all")
    ap.add_argument("--app", default=DEFAULT_APP)
    ap.add_argument("--check-with", metavar="CHECKOUT")
    ap.add_argument("--name", default="repo", help="the repository's folder under OUT (default repo)")
    args = ap.parse_args()
    out = os.path.realpath(args.out)
    build_dir = os.path.realpath(BUILD)
    if not out.startswith(build_dir + os.sep):
        print(f"verify-fixture: {args.out} is not under {os.path.relpath(BUILD)}/", file=sys.stderr)
        return 2
    app = os.path.abspath(args.app)
    if not os.path.isfile(os.path.join(app, "jui.config.json")):
        print(f"verify-fixture: {args.app} is not a verify-app folder (no jui.config.json)", file=sys.stderr)
        return 2
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*", args.name) or args.name in ("verify", "results", "scenarios.json"):
        print(f"verify-fixture: --name {args.name} is not a plain folder name", file=sys.stderr)
        return 2
    checkout = None
    if args.check_with is not None:
        checkout = os.path.abspath(args.check_with)
        record_py = os.path.join(checkout, "test_tools", "jsonui_test_cli", "verify", "record.py")
        if not os.path.isfile(record_py):
            print(f"CANNOT ATTEMPT: no test_tools/jsonui_test_cli/verify/record.py under {args.check_with}")
            return 2
    try:
        store = build(out, args.case, app, args.name)
    except (Fail, OSError) as e:
        print(f"verify-fixture: {e}", file=sys.stderr)
        return 1
    if checkout is None:
        return 0
    return check_with(checkout, store)


if __name__ == "__main__":
    sys.exit(main())
