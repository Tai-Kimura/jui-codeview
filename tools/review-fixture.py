#!/usr/bin/env python3
"""Builds the throwaway repository of the change review tests (docs/verify/04-viewer-review.md 13).

    python3 tools/review-fixture.py --variant fresh [--inputs N [--inputs-in-change]]
    python3 tools/review-fixture.py --check <variant>
    python3 tools/review-fixture.py --variant fresh --out <folder under build/video/stage/> [--repo-name <name>]

The fixture goes to build/fixtures/review/ (a git repository with branches and a worktree, the records, a transcript,
an empty results folder, a state folder and scenarios.json). The last line printed is one JSON object: the paths and
the expected values (F, s+, s-, L409, N199). Standard library only; no network; the user's git settings, hooks and
signing are not used. tools/run-review.sh sets REVIEW_HOME (the run's own HOME, build/fixtures/review-home/<name>)
for both --variant and --check; --check fails without it. --out (the introduction video's stage, build/video/stage/
sample-review) builds the fixture in that folder instead, its main checkout named --repo-name (default repo); no
snapshot of the checks is taken there and REVIEW_HOME is not read.
"""
import hashlib
import re
import importlib.util
import json
import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
TOP = os.path.dirname(HERE)
BUILD = os.path.join(TOP, "build")
OUT = os.path.join(BUILD, "fixtures", "review")
REPO = "repo"            # the main checkout's folder under OUT (--repo-name)
OWN_OUT = False          # --out given: the folder is the caller's (under build/video/stage/), not build/fixtures/review

_spec = importlib.util.spec_from_file_location("verify_fixture", os.path.join(HERE, "verify-fixture.py"))
vf = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(vf)

SESSION = "11111111-1111-4111-8111-111111111111"
BRIDGE = "cse_FIXTURE0000000000000001"
TRAILER = "Claude-Session: https://example.invalid/code/session_FIXTURE0000000000000001"
NOTE_SENTENCE = "全角の英数字と記号は、半角に直してから検証する。"


class Fail(Exception):
    pass


def git(repo, *args, date=None, check=True):
    env = vf.git_env()
    if date:
        env["GIT_AUTHOR_DATE"] = env["GIT_COMMITTER_DATE"] = date
    p = subprocess.run(["git", "-C", repo, *vf.GIT_OPTS, *args], env=env, capture_output=True, text=True)
    if check and p.returncode != 0:
        raise Fail(f"git {args[0]} failed: {p.stderr.strip()}")
    return p.stdout


def write(root, rel, text):
    p = os.path.join(root, rel)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w", encoding="utf-8") as f:
        f.write(text)


def commit(repo, message, date):
    git(repo, "add", "-A")
    git(repo, "commit", "-q", "-m", message, date=date)
    return git(repo, "rev-parse", "HEAD").strip()


# --- the app (13.2) ---

CONFIG = {
    "spec_directory": "docs/screens/json",
    "layouts_directory": "docs/screens/layouts",
    "api_directory": "docs/api",
    "platforms": {"web": {"root": "web", "unitTestsDir": "tests/unit/contracts"}},
    "mock": {"mockDir": "tests/mocks", "swagger": ["docs/api/openapi.json"]},
    "test": {"testDir": "tests", "verify": {"web": {"cwd": "web", "generatedDir": "web/tests/unit/generated",
                                                     "harnessDir": "web/tests/unit/branch-harness", "sourceRoots": ["src"]}}},
}


def spec(after, bulk=False, c7=False):
    """The register spec before (c2) or after (c4); when and then keep their written order.
    bulk: variant big's onBulk with 320 rows; c7: variant edit's commit."""
    on_submit = [
        {"when": {"data.email": ""}, "then": {"data.emailError": "@register_email_required", "api": "none"}},
        {"when": {"state.submitting": True}, "then": {"api.createUser": "not-called"}},
        {"when": {"api.createUser": "default"}, "then": {"transition": "done"}},
    ]
    if after:
        on_submit += [{"when": {"api.createUser": "error_409"}, "then": ({"transition": "login", "data.email": "@data.email"} if c7 else {"transition": "login"})},
                      {"when": {"api.createUser": "error_503"}, "then": {"data.retryVisibility": "visible"}}]
    else:
        on_submit += [{"when": {"api.createUser": "error_409"}, "then": {"data.emailError": "@register_email_taken"}},
                      {"when": {"api.createUser": "error_500"}, "then": {"data.retryVisibility": "visible"}},
                      {"when": {"api.createUser": "error_503"}, "then": {"data.retryVisibility": "visible"}}]
    on_email = [{"when": {"arg.value": ""}, "then": {"data.emailError": ""}},
                {"when": {"arg.value": "a"}, "then": {"data.emailError": "@register_email_invalid"}}]
    if after:
        notes = NOTE_SENTENCE * 8 + (NOTE_SENTENCE.replace("検証する", "確かめる") if c7 else NOTE_SENTENCE)
        on_email.append({"when": {"arg.value": "ａ＠ｂ"}, "then": {"data.email": "a@b"}, "notes": notes})
    submit = {"branches": on_submit}
    if after:
        submit["excludedOutcomes"] = {"api.createUser": {"500": {"by": "unreachable", "reason": "サーバーは 500 を返さない"}}}
    doc = {
        "type": "screen_spec", "version": "1.0",
        "metadata": {"name": "Register", "displayName": "会員登録", "description": "メールアドレスで会員を登録する画面", "layoutFile": "register"},
        "structure": {"components": [{"type": "TextField", "id": "email_field"}, {"type": "Button", "id": "submit_button"}],
                      "layout": {"root": "register_root", "children": ["email_field", "submit_button"]}},
        "dataFlow": {
            "viewModel": {"methods": [{"name": "onSubmit"}, {"name": "onEmailChanged", "params": [{"name": "value", "type": "String"}]}]},
            "useCases": [{"name": "RegisterUseCase", "repositories": ["UserRepository"], "methods": [{"name": "register"}]}],
            "repositories": [{"name": "UserRepository", "methods": [{"name": "createUser", "endpoint": "POST /members"}]}],
            "apiEndpoints": [{"method": "POST", "path": "/members"}],
        },
        "branchContracts": {"methods": {"onSubmit": submit, "onEmailChanged": {"branches": on_email}}},
    }
    if bulk:
        # the table gives when only; then is a data assignment per row
        doc["branchContracts"]["methods"]["onBulk"] = {"branches": [{"when": {"arg.index": i}, "then": {"data.index": i}} for i in range(1, 321)]}
    doc.update({
        "unitContracts": [{"target": "PasswordStrength", "cases": [{"name": "empty_is_none", "intent": "空なら強度なし"}]}],
    })
    return json.dumps(doc, ensure_ascii=False, indent=2) + "\n"


LAYOUT = json.dumps({"type": "View", "id": "register_root", "orientation": "vertical", "child": [
    {"type": "TextField", "id": "email_field", "onTextChange": "@{onEmailChanged}"},
    {"type": "Button", "id": "submit_button", "text": "登録する", "onClick": "@{onSubmit}"}]}, ensure_ascii=False, indent=2) + "\n"

OPENAPI = json.dumps({"openapi": "3.0.3", "info": {"title": "review-fixture", "version": "1.0.0"}, "paths": {"/members": {"post": {
    "operationId": "createUser", "responses": {s: {"description": d} for s, d in
                                               (("201", "作成した"), ("409", "登録済み"), ("500", "サーバーの誤り"), ("503", "混み合っている"))}}}}},
    ensure_ascii=False, indent=2) + "\n"


def view_model(stage):
    """RegisterViewModel.ts: stage 0 = c1/c2 (60 lines), 3 = after c3, 4 = after c4 (62 lines)."""
    L = [None] * 61
    L[1] = 'import { RegisterUseCase } from "../usecases/RegisterUseCase";'
    L[2] = ""
    L[3] = "export class RegisterViewModel {"
    for i in range(4, 19):
        L[i] = f"  // field {i - 3}"
    L[19] = ""
    L[20] = "  async onSubmit(): Promise<void> {"
    L[21] = "    if (this.state.submitting) {"
    L[22] = "      return;"
    L[23] = "    }"
    for i in range(24, 34):
        L[i] = f"    // step {i - 23}"
    L[34] = "    try { await this.useCase.register(this.data); this.navigate(\"done\"); } catch (err) {"
    L[35] = "      // the error statuses"
    if stage >= 3:
        L[36] = "      if (err.status === 409) { // 登録済み"
        L[37] = '        this.navigate("login");'
        L[38] = "      } // 409"
    else:
        L[36] = "      if (err.status === 409) {"
        L[37] = '        this.data.emailError = "@register_email_taken";'
        L[38] = "      }"
    L[39] = "      // 500"
    L[40] = "      if (err.status === 500) {"
    L[41] = '        this.data.retryVisibility = "visible";'
    L[42] = "        return;"
    L[43] = "      }"
    for i in range(44, 49):
        L[i] = f"      // more {i - 43}"
    L[49] = "    }"
    L[50] = "  }"
    L[51] = ""
    L[52] = "  onEmailChanged(value: string): void {"
    L[53] = '    if (value === "") {'
    L[54] = '      this.data.emailError = "";'
    L[55] = "      return;"
    L[56] = "    }"
    L[57] = '    this.data.emailError = "@register_email_invalid";'
    L[58] = "  }"
    L[59] = ""
    L[60] = "}"
    lines = L[1:]
    if stage >= 4:
        lines[52:52] = ["    // 全角を半角に直してから検証する", "    value = EmailNormalizer.normalize(value);"]
    return "\n".join(lines) + "\n"


EMAIL_NORMALIZER = "\n".join([
    "export class EmailNormalizer {",                       # 1
    "  static normalize(value: string): string {",          # 2
    "    let s = \"\";",                                     # 3
    "    for (const ch of value) {",                         # 4
    "      let c = ch;",                                     # 5
    "      // full width to half width",                     # 6
    "      // (letters, digits and the at sign)",            # 7
    "      // the at sign first",                            # 8
    "      if (c === '＠') {",                                # 9
    "        c = \"@\";",                                     # 10
    "        // the at sign of a full-width keyboard",       # 11
    "        // is the one users type most",                 # 12
    "        s += c;",                                       # 13
    "        continue;",                                     # 14
    "      }",                                               # 15
    "      s += c;",                                         # 16
    "      if (s !== s.trim()) {",                           # 17
    "        // spaces around the address",                  # 18
    "        // are taken out",                              # 19
    "        s = s.trim();",                                 # 20
    "        continue;",                                     # 21
    "      }",                                               # 22
    "    }",                                                 # 23
    "    return s; }",                                       # 24
]) + "\n"

SIMPLE = {
    "app/web/src/usecases/RegisterUseCase.ts": "export class RegisterUseCase {\n  async register(data: unknown) { return this.repo.createUser(data); }\n}\n",
    "app/web/src/repositories/UserRepository.ts": "export class UserRepository {\n  async createUser(data: unknown) { return fetch(\"/members\", { method: \"POST\" }); }\n}\n",
    "app/web/src/helpers/PasswordStrength.ts": "export class PasswordStrength {\n  static of(value: string): string {\n    if (value === \"\") {\n      return \"none\";\n    }\n    return value.length < 8 ? \"weak\" : \"medium\";\n  }\n}\n",
    "app/web/tests/unit/generated/jsonui-branch-runtime.ts": "// @generated by `jsonui-test generate branch-tests` — DO NOT EDIT.\nexport function settle() {}\n",
    "app/web/tests/unit/branch-harness/register.ts": "import { RegisterViewModel } from \"../../../src/viewmodels/RegisterViewModel\";\nexport const harness = { RegisterViewModel };\n",
    "app/web/tests/unit/contracts/PasswordStrength.contract.test.ts": "import { describe, expect, it } from \"vitest\";\nimport { PasswordStrength } from \"../../../src/helpers/PasswordStrength\";\n\ndescribe(\"PasswordStrength\", () => {\n  it(\"empty_is_none\", () => {\n    expect(PasswordStrength.of(\"\")).toBe(\"none\");\n  });\n});\n",
}


def generated_test(stage, bulk=False, c7=False):
    rows = [("onSubmit", i) for i in range(1, 6 if stage >= 3 else 7)] + [("onEmailChanged", i) for i in range(1, 4 if stage >= 4 else 3)]
    out = ["// @generated by `jsonui-test generate branch-tests register` — DO NOT EDIT.",
           "// Source of truth: the screen spec's branchContracts section.",
           'import { describe, it } from "vitest";', ""]
    for m in ("onSubmit", "onEmailChanged"):
        out.append(f'describe("register.{m}", () => {{')
        for mm, i in rows:
            if mm == m:
                body = "    // row body, keeps the email" if (c7 and m == "onSubmit" and i == 4) else "    // row body"
                out += [f'  it("branch {i}: row {i}", async () => {{', body, "  });"]
        out += ["});", ""]
    if bulk:
        out.append('describe("register.onBulk", () => {')
        for i in range(1, 321):
            out += [f'  it("branch {i}: row {i}", async () => {{', "    // row body", "  });"]
        out += ["});", ""]
    return "\n".join(out)


# --- the records (13.2) ---

def run_record(repo, at, stage=4):
    def files(role, rels):
        return [{"path": r, "role": role, "sha256": vf.sha256_file(os.path.join(repo, r))} for r in rels]
    impl = ["app/web/src/viewmodels/RegisterViewModel.ts", "app/web/src/usecases/RegisterUseCase.ts",
            "app/web/src/repositories/UserRepository.ts", "app/web/src/helpers/PasswordStrength.ts"]
    if stage >= 4:
        impl.append("app/web/src/helpers/EmailNormalizer.ts")
    inputs = (files("spec", ["app/docs/screens/json/register.spec.json"])
              + files("generated-test", ["app/web/tests/unit/generated/register.branches.test.ts"])
              + files("runtime", ["app/web/tests/unit/generated/jsonui-branch-runtime.ts"])
              + files("harness", ["app/web/tests/unit/branch-harness/register.ts"])
              + files("unit-test", ["app/web/tests/unit/contracts/PasswordStrength.contract.test.ts"])
              + files("implementation", impl))
    rows = [("onSubmit", i) for i in range(1, 6)] + [("onEmailChanged", i) for i in range(1, 4)]
    tests = [{"method": m, "branch": i, "also": None, "name": f"register.{m} branch {i}", "status": "passed", "durationMs": 10, "failure": None}
             for m, i in rows]
    vm = "app/web/src/viewmodels/RegisterViewModel.ts"
    en = "app/web/src/helpers/EmailNormalizer.ts"

    def br(path, kind, name, s, e, excerpt):
        return {"id": vf.branch_id(path, kind, name, "if-then", excerpt, 1), "path": path,
                "start": {"line": s[0], "column": s[1]}, "end": {"line": e[0], "column": e[1]}, "kind": "if-then",
                "precision": "arm", "excerpt": excerpt, "owner": {"kind": kind, "name": name}, "tags": [], "suppressed": None}
    rec = {
        "format": "jsonui-verify-record", "version": 1, "kind": "run", "screen": "register", "platform": "web",
        "tool": {"name": "jsonui-test", "version": "0.0.0"},
        "run": {"at": at, "durationMs": 6000, "command": ["node", "vitest", "run"], "exit": 0},
        "inputs": {"hash": vf.combined_hash(inputs), "files": inputs},
        "tests": tests, "expected": [{"method": m, "branch": i, "also": None} for m, i in rows],
        "unit": [{"target": "PasswordStrength", "case": "empty_is_none", "name": "PasswordStrength empty_is_none", "status": "passed", "durationMs": 3, "failure": None}],
        "scope": {"measured": True, "real": [{"path": p, "executedLines": 4} for p in impl],
                  "mocked": [{"op": "createUser", "method": "POST", "path": "/members", "scenarios": ["default", "error_409", "error_503"]}]},
        "extents": [
            {"path": vm, "owner": {"kind": "method", "name": "onSubmit"}, "startLine": 20, "endLine": 50, "contracted": True, "armsTotal": 9, "armsUnexecuted": 1},
            {"path": vm, "owner": {"kind": "method", "name": "onEmailChanged"}, "startLine": 52, "endLine": 60, "contracted": True, "armsTotal": 4, "armsUnexecuted": 0},
            {"path": en, "owner": {"kind": "helper", "name": "EmailNormalizer"}, "startLine": 1, "endLine": 24, "contracted": False, "armsTotal": 3, "armsUnexecuted": 2},
            {"path": "app/web/src/helpers/PasswordStrength.ts", "owner": {"kind": "helper", "name": "PasswordStrength"}, "startLine": 1, "endLine": 8, "contracted": True, "armsTotal": 4, "armsUnexecuted": 0},
        ],
        "unexecuted": {"measured": True, "reason": None, "branches": [
            br(en, "helper", "EmailNormalizer", (9, 3), (15, 4), "if (c === '＠') {"),
            br(en, "helper", "EmailNormalizer", (17, 3), (22, 4), "if (s !== s.trim()) {"),
            br(vm, "method", "onSubmit", (40, 7), (43, 8), "if (err.status === 500) {"),
        ]},
        "responses": {"measured": True, "openapi": [{"path": "app/docs/api/openapi.json", "sha256": vf.sha256_file(os.path.join(repo, "app/docs/api/openapi.json"))}],
                      "ops": [{"op": "createUser", "method": "POST", "path": "/members", "viewModelMethod": "onSubmit", "statuses": [
                          {"status": "201", "state": "covered", "by": None, "reason": None, "branch": 3},
                          {"status": "409", "state": "covered", "by": None, "reason": None, "branch": 4},
                          {"status": "500", "state": "excluded", "by": "unreachable", "reason": "サーバーは 500 を返さない", "branch": None},
                          {"status": "503", "state": "covered", "by": None, "reason": None, "branch": 5}]}]},
    }
    if stage < 4:
        # c3's files: EmailNormalizer.ts does not exist yet
        rec["extents"] = [e for e in rec["extents"] if e["path"] != en]
        rec["unexecuted"]["branches"] = [b for b in rec["unexecuted"]["branches"] if b["path"] != en]
    return rec


def mutation_record(run, at):
    vm = "app/web/src/viewmodels/RegisterViewModel.ts"
    survivor = {"id": hashlib.sha1(b"guard_off onSubmit 21").hexdigest(), "path": vm, "line": 21, "column": 5, "endLine": 22, "endColumn": 14,
                "owner": {"kind": "method", "name": "onSubmit"}, "operator": "guard_off", "before": "this.state.submitting", "after": "false",
                "status": "survived", "killedBy": []}
    rows = []
    killers = []
    for m, i in [("onSubmit", i) for i in range(1, 6)] + [("onEmailChanged", i) for i in range(1, 4)]:
        if (m, i) == ("onSubmit", 2):
            rows.append({"method": m, "branch": i, "also": None, "detected": "no", "killer": None, "mutantsTried": 3})
            continue
        k = hashlib.sha1(f"killer {m} {i}".encode()).hexdigest()
        killers.append({"id": k, "path": vm, "line": 30, "column": 5, "endLine": 30, "endColumn": 10, "owner": {"kind": "method", "name": m},
                        "operator": "cond_negate", "before": "x", "after": "!x", "status": "killed",
                        "killedBy": [{"method": m, "branch": i, "also": None}]})
        rows.append({"method": m, "branch": i, "also": None, "detected": "yes", "killer": k, "mutantsTried": 1})
    uk = hashlib.sha1(b"killer PasswordStrength").hexdigest()
    killers.append({"id": uk, "path": "app/web/src/helpers/PasswordStrength.ts", "line": 3, "column": 9, "endLine": 3, "endColumn": 21,
                    "owner": {"kind": "helper", "name": "PasswordStrength"}, "operator": "guard_off", "before": "value === \"\"", "after": "false",
                    "status": "killed", "killedBy": [{"target": "PasswordStrength", "case": "empty_is_none"}]})
    return {
        "format": "jsonui-verify-record", "version": 1, "kind": "mutation", "screen": "register", "platform": "web",
        "tool": {"name": "jsonui-test", "version": "0.0.0"},
        "run": {"at": at, "durationMs": 48000, "command": ["jsonui-test", "verify", "mutate", "register", "--platform", "web"], "exit": 0},
        "inputs": run["inputs"], "complete": True, "mutants": killers + [survivor], "rows": rows,
        "unit": [{"target": "PasswordStrength", "case": "empty_is_none", "detected": "yes", "killer": uk, "mutantsTried": 1}],
    }


# --- the transcript (13.2) ---

def transcript(wt, line3=None):
    edit = {"type": "assistant", "sessionId": SESSION, "timestamp": "2026-01-15T00:35:00.000Z",
            "toolUseResult": {"filePath": os.path.join(wt, "app/web/src/viewmodels/RegisterViewModel.ts"), "type": "update",
                              "structuredPatch": [{"oldStart": 30, "oldLines": 0, "newStart": 31, "newLines": 1, "lines": ["+    // 注釈"]}]}}
    channel = ('<channel source="plugin:jui-viz:jui-viz" sender="jui_viz_page">\nテストも流して。\n</channel>')
    lines = [
        {"type": "custom-title", "customTitle": "会員登録の修正", "sessionId": SESSION},
        {"type": "user", "promptSource": "typed", "origin": {"kind": "human"}, "isSidechain": False, "timestamp": "2026-01-15T00:05:00.000Z",
         "message": {"role": "user", "content": "まず README を読んで、画面の構成を確かめて。"}},
        line3 or {"type": "user", "promptSource": "typed", "origin": {"kind": "human"}, "isSidechain": False, "timestamp": "2026-01-15T00:20:00.000Z",
         "message": {"role": "user", "content": "409 のときはログイン画面に案内して。\nメールは全角で入れても通るようにして。"}},
        {"type": "bridge-session", "sessionId": SESSION, "bridgeSessionId": BRIDGE},
        edit,
        {"type": "user", "isMeta": True, "promptSource": "system", "origin": {"kind": "channel", "server": "plugin:jui-viz:jui-viz"},
         "timestamp": "2026-01-15T00:45:00.000Z", "message": {"role": "user", "content": channel}},
    ]
    # compact, as transcripts are written ("type":"user", no spaces)
    return "".join(json.dumps(l, ensure_ascii=False, separators=(",", ":")) + "\n" for l in lines)


def dir_name(path):
    return "".join(c if (c.isascii() and c.isalnum()) else "-" for c in path)


# --- building ---

def safe_clear():
    real = os.path.realpath(OUT)
    under = os.path.join(BUILD, "video", "stage") if OWN_OUT else os.path.join(BUILD, "fixtures")
    if not real.startswith(os.path.realpath(under) + os.sep):
        raise Fail("the fixture folder is not under build/video/stage" if OWN_OUT else "the fixture folder is not under build/fixtures")
    if os.path.exists(OUT):
        shutil.rmtree(OUT)


def build_fresh(inputs_n=0, opts=None):
    """opts (13.5): trailer, transcript, line3, records ("c4", "none", "c3", "broken"), malformed, bulk, unpushed, state, second ("edit", "cut")."""
    o = {"trailer": True, "transcript": True, "line3": None, "records": "c4", "malformed": False, "bulk": False,
         "unpushed": False, "state": None, "review": {}, "inputs_in_change": False, "open": "repo", "nested": False, "untracked": False, "second": None}
    o.update(opts or {})
    trailer = ("\n\n" + TRAILER) if o["trailer"] else ""
    safe_clear()
    repo = os.path.join(OUT, REPO)
    # open-nested: the worktree inside M (repo/.claude/worktrees/wt-feat), the usual place of an agent's worktree
    wt = os.path.join(repo, ".claude", "worktrees", "wt-feat") if o["nested"] else os.path.join(OUT, "wt-feat")
    os.makedirs(repo)
    git(repo, "init", "-q", "-b", "main")
    write(repo, "README.md", "# review fixture\n")
    write(repo, "app/jui.config.json", json.dumps(CONFIG, ensure_ascii=False, indent=2) + "\n")
    write(repo, "app/docs/screens/json/register.spec.json", spec(False))
    write(repo, "app/docs/screens/layouts/register.json", LAYOUT)
    if o["second"]:
        # a second screen (settings), the same contracts under its own name
        s2 = json.loads(spec(False))
        s2["metadata"] = {"name": "Settings", "displayName": "設定", "description": "設定の画面", "layoutFile": "settings"}
        write(repo, "app/docs/screens/json/settings.spec.json", json.dumps(s2, ensure_ascii=False, indent=2) + "\n")
        write(repo, "app/docs/screens/layouts/settings.json", LAYOUT)
    write(repo, "app/docs/api/openapi.json", OPENAPI)
    write(repo, "app/web/src/viewmodels/RegisterViewModel.ts", view_model(0))
    for rel, text in SIMPLE.items():
        write(repo, rel, text)
    write(repo, "app/web/tests/unit/generated/register.branches.test.ts", generated_test(0))
    if inputs_n and not o["inputs_in_change"]:
        write_inputs(repo, inputs_n)          # 14.1: many inputs, but not in the change (the branch keeps them as they are)
    c1 = commit(repo, "register: 会員登録の画面", "2026-01-10T09:00:00+09:00")
    write(repo, "README.md", "# review fixture\n\nThe register screen.\n")
    c2 = commit(repo, "docs: README", "2026-01-10T10:00:00+09:00")
    git(repo, "branch", "fix/landed", c2)
    # fix/cherry: the same patch as c2, on c1
    git(repo, "checkout", "-q", "-b", "fix/cherry", c1)
    write(repo, "README.md", "# review fixture\n\nThe register screen.\n")
    commit(repo, "docs: README", "2026-01-10T10:30:00+09:00")
    # chore/old: another line, long ago
    git(repo, "checkout", "-q", "-b", "chore/old", c1)
    write(repo, "README.md", "# review fixture\n\nAn old note.\n")
    commit(repo, "chore: 古い作業", "2025-12-01T09:00:00+09:00")
    # feat/register-409: c3 and c4 on c2
    git(repo, "checkout", "-q", "-b", "feat/register-409", c2)
    # c3: the 409 row and the excluded 500; c4 adds onEmailChanged's third row
    s3 = json.loads(spec(True))
    s3["branchContracts"]["methods"]["onEmailChanged"]["branches"] = s3["branchContracts"]["methods"]["onEmailChanged"]["branches"][:2]
    write(repo, "app/docs/screens/json/register.spec.json", json.dumps(s3, ensure_ascii=False, indent=2) + "\n")
    write(repo, "app/web/src/viewmodels/RegisterViewModel.ts", view_model(3))
    write(repo, "app/web/tests/unit/generated/register.branches.test.ts", generated_test(3))
    c3 = commit(repo, "register: 409 でログイン画面へ案内" + trailer, "2026-01-15T09:30:00+09:00")
    c4_spec = spec(True, bulk=o["bulk"])
    if o["malformed"]:
        c4_spec = c4_spec[: len(c4_spec) // 2]
    write(repo, "app/docs/screens/json/register.spec.json", c4_spec)
    write(repo, "app/web/src/viewmodels/RegisterViewModel.ts", view_model(4))
    write(repo, "app/web/src/helpers/EmailNormalizer.ts", EMAIL_NORMALIZER)
    write(repo, "app/web/tests/unit/generated/register.branches.test.ts", generated_test(4, bulk=o["bulk"]))
    if inputs_n and o["inputs_in_change"]:
        write_inputs(repo, inputs_n)
    c4 = commit(repo, "register: メールの全角対応" + trailer, "2026-01-15T09:40:00+09:00")
    if o.get("noscreen"):
        # a branch that changes only a helper no screen reaches: the page builds no screen's model
        git(repo, "checkout", "-q", "-b", "chore/helper", c2)
        write(repo, "app/web/src/helpers/Slug.ts", "export function slug(s: string): string {\n  return s.toLowerCase();\n}\n")
        commit(repo, "chore: slug", "2026-01-15T10:00:00+09:00")
    if o["second"]:
        specs = ["app/docs/screens/json/register.spec.json", "app/docs/screens/json/settings.spec.json"]
        if o["second"] == "edit":
            # two screens whose specs both changed (the description only): the page builds a model for each
            git(repo, "checkout", "-q", "-b", "chore/two", c2)
            for rel in specs:
                with open(os.path.join(repo, rel), encoding="utf-8") as f:
                    doc = json.load(f)
                doc["metadata"]["description"] += "（改）"
                write(repo, rel, json.dumps(doc, ensure_ascii=False, indent=2) + "\n")
            commit(repo, "chore: 2 画面の説明", "2026-01-15T10:00:00+09:00")
        elif o["second"] == "cut":
            # both specs cut in half (no screen gets a model), one implementation file changed and one added
            git(repo, "checkout", "-q", "-b", "chore/run", c2)
            for rel in specs:
                with open(os.path.join(repo, rel), encoding="utf-8") as f:
                    text = f.read()
                write(repo, rel, text[: len(text) // 2])
            write(repo, "app/web/src/viewmodels/RegisterViewModel.ts", view_model(0) + "// touched\n")
            write(repo, "app/web/src/helpers/Slug.ts", "export function slug(s: string): string {\n  return s.toLowerCase();\n}\n")
            commit(repo, "chore: 読めない spec", "2026-01-15T10:00:00+09:00")
        else:
            raise Fail(f"no such second: {o['second']}")
    git(repo, "checkout", "-q", "main")
    if o["unpushed"]:
        git(repo, "branch", "upstream", c2)
        git(repo, "branch", "--set-upstream-to=upstream", "main")
        write(repo, "README.md", "# review fixture\n\nThe register screen.\n\nSteps.\n")
        commit(repo, "docs: 手順", "2026-01-15T11:00:00+09:00")
    if o["nested"]:
        # kept out of M's status the way such projects do it (not committed: .git/info/exclude)
        with open(os.path.join(repo, ".git", "info", "exclude"), "a", encoding="utf-8") as f:
            f.write(".claude/worktrees/\n")
    git(repo, "worktree", "add", "-q", wt, "feat/register-409")
    # the uncommitted edit in wt-feat: one note line after line 30, inside onSubmit
    p = os.path.join(wt, "app/web/src/viewmodels/RegisterViewModel.ts")
    with open(p, encoding="utf-8") as f:
        lines = f.read().split("\n")
    lines.insert(30, "    // 注釈")
    with open(p, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))
    if o["untracked"]:
        write(wt, "notes/todo.md", "- 確かめる\n")
        write(repo, "notes/todo.md", "- 確かめる\n")
    if o.get("orphan"):
        # a linked worktree with no commit yet (wt-new): wt-feat's tracked files, staged and not committed
        new = os.path.join(OUT, "wt-new")
        git(repo, "worktree", "add", "-q", "--orphan", "-b", "new", new)
        for rel in git(wt, "ls-files", "-z").split("\0"):
            if not rel:
                continue
            os.makedirs(os.path.dirname(os.path.join(new, rel)), exist_ok=True)
            shutil.copyfile(os.path.join(wt, rel), os.path.join(new, rel))
        git(new, "add", "-A")
    # the records, made from c4's files (the worktree holds c4 plus the note, so read c4 through a clean export)
    key = vf.store_key(os.path.join(repo, "app"))
    if o["records"] != "none":
        write_records(repo, c3 if o["records"] == "c3" else c4, key, inputs_n, stage=3 if o["records"] == "c3" else 4, broken=o["records"] == "broken")
    os.makedirs(os.path.join(OUT, "results"))
    os.makedirs(os.path.join(OUT, "state"))
    if o["state"] is not None:
        with open(os.path.join(OUT, "state", "review.json"), "w", encoding="utf-8") as f:
            f.write(o["state"])
    if o.get("acted"):   # 05 2.2 (1): an earlier merge of this tip, so the page shows its line under the button
        rec = {"verb": "merge", "id": "merge-" + c4[:12], "attempt": 1, "at": "2026-01-15T03:04:00Z", "sessionId": "",
               "textSha256": "", "chars": 0, "items": [], "state": "merged", "code": "ok", "detail": "", "httpStatus": 0,
               "tip": c4, "target": c2, "commit": "a" * 40, "arrivedAt": ""}
        doc = {"format": "jui-codeview-review", "version": 1, "projects": {os.path.realpath(os.path.join(OUT, REPO if o["open"] == "repo" else o["open"])): {
            "b||feat/register-409": {"decisions": {}, "title": "register: メールの全角対応", "updatedAt": "2026-01-15T03:04:00Z",
                                     "actions": [rec]}}}}
        with open(os.path.join(OUT, "state", "review.json"), "w", encoding="utf-8") as f:
            json.dump(doc, f, ensure_ascii=False)
    top = git(repo, "rev-parse", "--show-toplevel").strip()
    if o["transcript"]:
        tdir = os.path.join(OUT, "transcripts", dir_name(top))
        os.makedirs(tdir)
        with open(os.path.join(tdir, SESSION + ".jsonl"), "w", encoding="utf-8") as f:
            f.write(transcript(os.path.realpath(wt), o["line3"]))
    rv = {"change": "b||feat/register-409", "uncommitted": "w||.claude/worktrees/wt-feat" if o["nested"] else "w||../wt-feat", "codeRow": 0}
    rv.update(o["review"])
    if o.get("late"):
        # the transcript appears only after the viewer's first scan: kept aside, copied in by the scenario
        src = os.path.join(OUT, "late", SESSION + ".jsonl")
        os.makedirs(os.path.dirname(src))
        with open(src, "w", encoding="utf-8") as f:
            f.write(transcript(os.path.realpath(wt), o["line3"]))
        rv["late"] = {"src": src, "dst": os.path.join(OUT, "transcripts", dir_name(top), SESSION + ".jsonl")}
    if o.get("g1dirs"):
        rv["g1dirs"] = [os.path.realpath(repo), os.path.realpath(wt)]
    cfg = {"project": os.path.realpath(wt if o["open"] == "wt-feat" else os.path.join(OUT, REPO if o["open"] == "repo" else o["open"])), "day": "2026-01-15", "seen": "2026-01-14T00:00:00+09:00", "app": "app", "screen": "register",
           "REVIEW": rv}
    with open(os.path.join(OUT, "scenarios.json"), "w", encoding="utf-8") as f:
        json.dump(cfg, f, ensure_ascii=False, indent=2)
    return expectations(repo, wt, key, c2, c4)


def write_inputs(repo, n):
    """14.1: app/web/src/gen/f<i>.ts, 40 KB each, different per i."""
    for i in range(1, n + 1):
        write(repo, f"app/web/src/gen/f{i}.ts", (f"// generated input {i}\n" + "x" * 99 + "\n") * 400)


def write_records(repo, commit_sha, key, inputs_n=0, stage=4, broken=False):
    """The records, made from one commit's files (read through a clean export)."""
    tip = os.path.join(OUT, "tip")
    if os.path.exists(tip):
        shutil.rmtree(tip)
    os.makedirs(tip)
    tar = subprocess.run(["git", "-C", repo, *vf.GIT_OPTS, "archive", commit_sha], capture_output=True, env=vf.git_env())
    subprocess.run(["tar", "-x", "-C", tip], input=tar.stdout, check=True)
    run = run_record(tip, "2026-01-15T01:00:00Z", stage=stage)
    if inputs_n:
        extra = [{"path": f"app/web/src/gen/f{i}.ts", "role": "implementation", "sha256": vf.sha256_file(os.path.join(tip, f"app/web/src/gen/f{i}.ts"))}
                 for i in range(1, inputs_n + 1)]
        run["inputs"]["files"] += extra
        run["inputs"]["hash"] = vf.combined_hash(run["inputs"]["files"])
    mut = mutation_record(run, "2026-01-15T01:10:00Z")
    shutil.rmtree(tip)
    store = os.path.join(OUT, "verify", key)
    if broken:
        # 01 6.6: the third onSubmit test failed; nothing unexecuted is measured; no mutation record
        for t in run["tests"]:
            if t["method"] == "onSubmit" and t["branch"] == 3:
                t["status"] = "failed"
                t["failure"] = {"message": "expected 'login' to be 'done'"}
        run["unexecuted"] = {"measured": False, "reason": "not every test passed (1 failed, 0 missing)", "branches": []}
        run["extents"] = []
        vf.write_record(store, run)
        return
    vf.write_record(store, run)
    vf.write_record(store, mut)


def expectations(repo, wt, key, c2, tip):
    num = git(repo, "diff", "--numstat", c2, tip)
    plus = minus = files = 0
    for line in num.strip().split("\n"):
        a, d, path = line.split("\t", 2)
        files += 1
        if path.endswith(".spec.json"):
            plus += int(a); minus += int(d)
    vm_lines = view_model(4).split("\n")
    # the line where the 409 row's object starts (the card's spec location is the row's own line)
    spec_lines = spec(True).split("\n")
    at409 = next(i for i, l in enumerate(spec_lines) if '"error_409"' in l)
    l409 = next(i for i in range(at409, -1, -1) if spec_lines[i].strip() == "{") + 1
    return {"repo": os.path.realpath(repo), "worktree": os.path.realpath(wt), "verify": os.path.join(OUT, "verify"), "key": key,
            "results": os.path.join(OUT, "results"), "transcripts": os.path.join(OUT, "transcripts"), "state": os.path.join(OUT, "state"),
            "scenario": os.path.join(OUT, "scenarios.json"), "F": files, "s+": plus, "s-": minus, "L409": l409,
            "N199": (NOTE_SENTENCE * 9)[:199], "c2": c2, "c4": tip, "vmLines": len(vm_lines)}


def build_edit():
    """Variant edit: c7 in wt-feat on top of an existing fixture (after again); the uncommitted edit stays."""
    exp = json.load(open(os.path.join(OUT, "expect.json"), encoding="utf-8"))
    repo, wt = exp["repo"], exp["worktree"]
    write(wt, "app/docs/screens/json/register.spec.json", spec(True, c7=True))
    write(wt, "app/web/tests/unit/generated/register.branches.test.ts", generated_test(4, c7=True))
    git(wt, "add", "app/docs/screens/json/register.spec.json", "app/web/tests/unit/generated/register.branches.test.ts")
    git(wt, "commit", "-q", "-m", "register: 409 の後でメールを残す\n\n" + TRAILER, date="2026-01-15T10:10:00+09:00")
    c7 = git(wt, "rev-parse", "HEAD").strip()
    write_records(repo, c7, exp["key"])
    return expectations(repo, wt, exp["key"], exp["c2"], c7)


FRESH_EXPECTED = r"""
REVIEW list: changes=1 unpushed=0 uncommitted=1 old=1 landed=1 unrelated=0 skipped=0 failed=0 in <ms> ms
REVIEW row 0: id=b||feat/register-409 title='register: メールの全角対応' line2='feat/register-409 · 2 コミット · ベース main' chips=worktree badge='新' new=true faded=false dot=ended
REVIEW row 1: id=w||../wt-feat title='未コミットの変更' line2='../wt-feat · feat/register-409 · 1 ファイル' chips=worktree,未コミット badge='+1 −0' new=false faded=false dot=ended
REVIEW group: rel=review:old title='14 日より前のブランチ 1 件' rows=1
REVIEW note: '取り込み済みとみられるブランチ 1 件は出していません'
REVIEW built b||feat/register-409 items=5 overflow=0 in <ms> ms
REVIEW page open: change=b||feat/register-409 kind=branch state=ready title='register: メールの全角対応' base=main before=<7> tip=<7> ahead=2 files=<F> code=+29 −3 spec=+<s+> −<s−> screens=app|register items=5 overflow=0 blockers=0 notices=uncommittedLayer decided=0 fixes=0 button='残り 5 件が未判断' enabled=false status='-' focus=0
REVIEW records: app|register web run=fresh mutation=fresh
REVIEW author: session=11111111 via=trailer ai=true title='会員登録の修正'
REVIEW request: kind=human chars=40 truncated=false at=01/15 09:20 head='409 のときはログイン画面に案内して。' name='人が打ったプロンプト'
REVIEW item 0: cat=excluded rule=E1 state=- key=<k0> where='onSubmit › api.createUser = "error_500"' id='onSubmit' before='data.retryVisibility = "visible"' after='検証対象外（excludedOutcomes、by: unreachable）' note='除外理由は「サーバーは 500 を返さない」。実装側の 500 の処理は残っている（Web 4 行、どのテストでも実行されない）。' checks=['矛盾: OpenAPI の POST /members には 500 が定義されたまま'] decision=-
REVIEW item 1: cat=unverified rule=N1 state=- key=<k1> where='EmailNormalizer（今回追加されたヘルパークラス）' id='EmailNormalizer' before='-' after='専用のテストがない。分岐 3 件のうち 2 件は、どのテストでも実行されない' note='' checks=[] decision=-
REVIEW item 2: cat=expected rule=X1 state=verified key=<k2> where='onSubmit › api.createUser = "error_409"' id='onSubmit' before='data.emailError = "@register_email_taken"' after='transition = "login"' note='この変更は spec と同時に、実装（Web）と生成テスト（Web）も書き換えている。テストを実装に合わせただけの可能性があるため、上の依頼内容と照らす。ミューテーションテストでバグを検出できることを確認済み（Web）。内容が意図どおりなら承認する。' checks=[] decision=-
REVIEW item 3: cat=ineffective rule=W1 state=ineffective key=<k3> where='onSubmit › state.submitting = true' id='onSubmit' before='-' after='api.createUser = "not-called"（バグを入れても、テストが Web で成功のまま）' note='ミューテーションテストで 3 件のバグを入れ、この分岐のテストはどれも失敗しなかった。実装は今回変更されている。変更前に検出できていたかは分からない（変更前の記録は持たない）。' checks=[] decision=-
REVIEW item 4: cat=added rule=A2 state=verified key=<k4> where='onEmailChanged › arg.value = "ａ＠ｂ"' id='onEmailChanged' before='-' after='data.email = "a@b"' note='「<N199>…」ミューテーションテストでバグを検出できることを確認済み（Web）。内容が意図どおりなら承認する。' checks=[] decision=-
REVIEW rest: screen=app|register parts=4 rows=1 mark=blue text='今回の変更の影響がない部品 4 件（分岐・ケース・レスポンス 1 件）: すべて検証済み'
REVIEW code: total=19 existing=6 platforms=web unmeasured=- groups=[unspecified:EmailNormalizer:web=13, excludedHandler:onSubmit:500:web=4, ineffective:onSubmit:web=2] text='変更は +29 −3 行。確認するのは、どのテストでも検証されていない 19 行だけ（Web の合計。変更していない既存のコード 6 行を含む）。'
REVIEW decide <k0> approve
REVIEW page a: … decided=1 fixes=0 button='残り 4 件が未判断' enabled=false status='-' focus=0
REVIEW decide <k1> fix
REVIEW decide <k2> approve
REVIEW decide <k3> hold
REVIEW decide <k4> approve
REVIEW page all: … decided=5 fixes=1 button='AI エージェントに修正を指示する（1 件）' enabled=true status='-' focus=4
REVIEW decide <k1> -
REVIEW page undo: … decided=4 fixes=0 button='残り 1 件が未判断' enabled=false status='-' focus=1
REVIEW decide <k1> approve
REVIEW page merge: … decided=5 fixes=0 button='マージする' enabled=true status='-' focus=1
REVIEW file: writable=true json={"format":"jui-codeview-review","projects":{"<repo>":{"b||feat/register-409":{"decisions":{…5 件…},"title":"register: メールの全角対応","updatedAt":"<時刻>"}}},"version":1}
REVIEW opened: rel=app/web/src/helpers/EmailNormalizer.ts kind=change line=9 overlay=bind
REVIEW back: view=review sel=code:'EmailNormalizer（仕様にない分岐）'
REVIEW opened: rel=app/docs/screens/json/register.spec.json kind=change line=<L409> overlay=-
REVIEW back: view=review sel=card:'onSubmit › api.createUser = "error_409"'
REVIEW built w||../wt-feat items=1 overflow=0 in <ms> ms
REVIEW page uncommitted: change=w||../wt-feat kind=uncommitted state=ready title='未コミットの変更' base=- before=<7> tip=<7> ahead=0 files=1 code=+1 −0 spec=+0 −0 screens=app|register items=1 overflow=0 blockers=0 notices=records decided=0 fixes=0 button='残り 1 件が未判断' enabled=false status='-' focus=0
REVIEW records: app|register web run=stale mutation=stale
REVIEW author: session=11111111 via=worktree ai=true title='会員登録の修正'
REVIEW request: kind=human chars=40 truncated=false at=01/15 09:20 head='409 のときはログイン画面に案内して。' name='人が打ったプロンプト'
REVIEW item 0: cat=unverified rule=N3 state=- key=<k> where='onSubmit' id='onSubmit' before='-' after='実装が変更されたが、変更後の実装で成功した記録がない（Web）' note='Web: 入力ファイルのハッシュが記録と違う（1 ファイル）。`jsonui-test verify run` を実行すると判定できる。' checks=[] decision=-
REVIEW rest: screen=app|register parts=6 rows=8 mark=grey text='今回の変更の影響がない部品 6 件（分岐・ケース・レスポンス 8 件）: 検証済み 3、検証対象外 1、未計測 4'
REVIEW code: total=0 existing=0 platforms=- unmeasured=web groups=[] text='変更は +1 −0 行。実行されなかった分岐とミューテーションテストの結果は未計測（最新の記録がない）。'
"""


# --- checking a run (13.1, 13.4) ---

KINDS = ("REVIEW list", "REVIEW row", "REVIEW group", "REVIEW note", "REVIEW built", "REVIEW page", "REVIEW records", "REVIEW author",
         "REVIEW request", "REVIEW item", "REVIEW rest", "REVIEW code", "REVIEW decide", "REVIEW file", "REVIEW opened", "REVIEW back",
         "REVIEW action", "REVIEW timeout", "REVIEW missing", "ACTION ", "VDIALOG")
_FLOW_LINE = re.compile(r"ACTION merge flow kind=(local|pull-request|unreadable) matches=\d+")


def kept(line):
    """04 13: every ACTION line on standard output is compared, except the page's merge flow line (05 10.1)."""
    return line.startswith(KINDS) and not _FLOW_LINE.fullmatch(line)


# 04 13.4 (00 7.2): the folders whose listing must not change during a run, in two groups, both compared strictly.
# The run's HOME (run-review.sh gives every run of the viewer its own empty folder under build/fixtures/review-home/
# and passes it as REVIEW_HOME): the viewer's ~ is there, so whatever it writes to the default places of 00 7.2
# appears here (all absent before the run and after it). Other processes write to the shared results folder under
# the real HOME, so the real ~/.local/state/jsonui-test is not compared (run-review.sh stops first if Sources builds a
# path from the real HOME some other way than ~ and NSHomeDirectory). The real HOME: the viewer's own state folder
# only (another CodeView may write there).
HOME_STATE = (".local/state/jui-codeview", ".local/state/jsonui-test", ".local/state/jui-viz", ".claude/projects",
              "Library/Caches/jsonui-test")
DEFAULT_DIRS = [os.path.expanduser("~/.local/state/jui-codeview")]


def home_dirs():
    """The run's HOME's default places, or None when REVIEW_HOME is not set (a fixture made by hand, never checked).
    REVIEW_HOME must be a folder right under build/fixtures/review-home/."""
    h = os.environ.get("REVIEW_HOME", "")
    if not h:
        return None
    top = os.path.realpath(os.path.join(BUILD, "fixtures", "review-home"))
    if not h.startswith("/") or os.path.dirname(os.path.realpath(h)) != top:
        raise Fail("REVIEW_HOME is not a folder under build/fixtures/review-home/ (tools/run-review.sh sets it)")
    return [os.path.join(os.path.realpath(h), rel) for rel in HOME_STATE]


def changed_names(before, now, label):
    """The entries that differ between two listings of a group's folders: '<folder>/<name relative to it>', or the
    folder alone when it appeared or went away. label(d) names a folder without the absolute path."""
    out = []
    for d in sorted(set(before) | set(now)):
        b, a = before.get(d), now.get(d)
        if a == b:
            continue
        bs = {e[0]: e for e in b} if isinstance(b, list) else {}
        as_ = {e[0]: e for e in a} if isinstance(a, list) else {}
        names = [n for n in sorted(set(bs) | set(as_)) if bs.get(n) != as_.get(n)]
        out += [f"{label(d)}/{n}" for n in names] or [label(d)]
    return out


def listing(d):
    """A folder's file list with sizes and modification times, or "absent" (04 13.4, 00 7.2)."""
    if not os.path.isdir(d):
        return "absent"
    out = []
    for root, _, names in os.walk(d):
        for n in sorted(names):
            p = os.path.join(root, n)
            try:
                st = os.lstat(p)
            except OSError:
                continue
            out.append([os.path.relpath(p, d), st.st_size, st.st_mtime_ns])
    return sorted(out)


def snapshot():
    """The things the viewer must not change: git state of repo and wt-feat, the files under transcripts/verify/results,
    and the default state folders outside the fixture (in the run's HOME, and the real one's jui-codeview)."""
    hd = home_dirs()
    out = {"home": None if hd is None else {d: listing(d) for d in hd}, "defaults": {d: listing(d) for d in DEFAULT_DIRS}}
    for name in ("repo", "wt-feat", "wt-new", "repo/.claude/worktrees/wt-feat", "repo/s"):
        d = os.path.join(OUT, name)
        if os.path.isdir(d):
            out[name] = [git(d, "status", "--porcelain", check=False), git(d, "for-each-ref", check=False), git(d, "worktree", "list", check=False)]
    files = {}
    for sub in ("transcripts", "verify", "results"):
        for root, _, names in os.walk(os.path.join(OUT, sub)):
            for n in names:
                pth = os.path.join(root, n)
                files[os.path.relpath(pth, OUT)] = vf.sha256_file(pth)
    out["files"] = files
    return out


SINCE = 0      # --since N: only rows after line N of build/results.jsonl count (the rows this run wrote)


def results_of(name):
    res = None
    for i, line in enumerate(open(os.path.join(BUILD, "results.jsonl"), encoding="utf-8")):
        if i < SINCE:
            continue
        try:
            d = json.loads(line)
        except ValueError:
            continue
        if d.get("scenario") == "REVIEW-" + name:
            res = d
    if res is None:
        raise Fail(f"REVIEW CHECK FAIL {name}: no REVIEW-{name} row written by this run in build/results.jsonl")
    # a run that crashed, ended early or left its process is a failure, whatever lines it printed (13.1)
    if res.get("error"):
        raise Fail(f"REVIEW CHECK FAIL {name}: the run: {res['error']}")
    if res.get("gone") is not True:
        raise Fail(f"REVIEW CHECK FAIL {name}: the viewer's process was not seen to end")
    err_path = os.path.join(BUILD, "logs", f"REVIEW-{name}.err")
    err = open(err_path, encoding="utf-8", errors="replace").read() if os.path.exists(err_path) else ""
    # 05's action log lines (actionNote: stderr always, e.g. the merge flow detected for the page's button) are not
    # errors; anything else on standard error is (question to the designer: 04 13 vs 05 2.x)
    # 04 13: the actions' log lines go to standard error too (05 3.5) and are compared on standard output instead;
    # any other line on standard error is an error. A scenario launch says it reads no keys.json and that it takes the
    # layout classic in exactly these two lines (03 3.5.6, 15.1); any other KEYMAP line is an error
    err = "\n".join(l for l in err.splitlines()
                    if not l.startswith("ACTION ") and l not in ("KEYMAP read=off path=-", "KEYMAP preset=classic from=scenario"))
    if name != "corrupt" and err.strip():
        raise Fail(f"REVIEW CHECK FAIL {name}: standard error is not empty: {err.strip().splitlines()[0][:200]}")
    return res


def pattern(w, subs):
    """A template line -> (regex, key tokens). <ms>, <7>, <時刻>, <k…> and … are wildcards; <name> from subs is literal."""
    import re
    pat, groups = "", []
    for t in re.split(r"(<[^<>]+>|…5 件…|…)", w):
        if t in subs:
            pat += re.escape(subs[t])
        elif t == "<ms>":
            pat += r"[0-9]+"
        elif t == "<7>":
            pat += r"[0-9a-f]{7}"
        elif t == "<時刻>":
            pat += r"[0-9T:\-Z]+"
        elif re.fullmatch(r"<k[0-9]*>", t or ""):
            pat += r"([0-9a-f]{20})"; groups.append(t)
        elif t in ("…", "…5 件…"):
            pat += r".*?"
        else:
            pat += re.escape(t)
    return pat, groups


def match_lines(name, got, want, subs):
    import re
    keys = {}
    for i, w in enumerate(want):
        kind = " ".join(w.split(" ")[:2]).rstrip(":")
        if i >= len(got):
            raise Fail(f"REVIEW CHECK FAIL {name}: {kind}: expected {w} got (no line)")
        pat, groups = pattern(w, subs)
        m = re.fullmatch(pat, got[i])
        if not m:
            raise Fail(f"REVIEW CHECK FAIL {name}: {kind}: expected {w} got {got[i]}")
        for tok, val in zip(groups, m.groups()):
            if tok != "<k>" and keys.setdefault(tok, val) != val:
                raise Fail(f"REVIEW CHECK FAIL {name}: {kind}: {tok} was {keys[tok]}, now {val}")
    if len(got) > len(want):
        raise Fail(f"REVIEW CHECK FAIL {name}: extra line: got {got[len(want)]}")
    return keys


def fresh_parts():
    """13.4's lines in parts: list L, branch page B, decisions D, file, opened/back O, uncommitted U."""
    x = FRESH_EXPECTED.strip("\n").split("\n")
    return {"L": x[0:5], "B": x[5:17], "D": x[17:28], "FILE": x[28], "O": x[29:33], "U": x[33:41]}


NO_RECORD_ITEMS = [
    "REVIEW item 0: cat=excluded rule=E1 state=- key=<k0> where='onSubmit › api.createUser = \"error_500\"' id='onSubmit' before='data.retryVisibility = \"visible\"' after='検証対象外（excludedOutcomes、by: unreachable）' note='除外理由は「サーバーは 500 を返さない」。' checks=['矛盾: OpenAPI の POST /members には 500 が定義されたまま'] decision=-",
    "REVIEW item 1: cat=unverified rule=N3 state=- key=<k1> where='onSubmit' id='onSubmit' before='-' after='実装が変更されたが、変更後の実装で成功した記録がない（Web）' note='<N3>' checks=[] decision=-",
    "REVIEW item 2: cat=unverified rule=N3 state=- key=<k2> where='onEmailChanged' id='onEmailChanged' before='-' after='実装が変更されたが、変更後の実装で成功した記録がない（Web）' note='<N3>' checks=[] decision=-",
    "REVIEW item 3: cat=unverified rule=N4 state=- key=<k3> where='EmailNormalizer.ts' id='app/web/src/helpers/EmailNormalizer.ts' before='-' after='今回追加された実装ファイル。どの画面の部品にも対応せず、どのテストの記録にも現れない' note='' checks=[] decision=-",
    "REVIEW item 4: cat=expected rule=X1 state=unmeasured key=<k4> where='onSubmit › api.createUser = \"error_409\"' id='onSubmit' before='data.emailError = \"@register_email_taken\"' after='transition = \"login\"' note='…未計測: Web <WHY>。検出と最新を判定できない。' checks=[] decision=-",
    "REVIEW item 5: cat=added rule=A2 state=unmeasured key=<k5> where='onEmailChanged › arg.value = \"ａ＠ｂ\"' id='onEmailChanged' before='-' after='data.email = \"a@b\"' note='「<N199>…」未計測: Web <WHY>。検出と最新を判定できない。' checks=[] decision=-",
]


def unspecified_section(lines):
    """Lines 13.5 does not give for a variant: the same kinds, any content."""
    return [" ".join(l.split(" ")[:2]) + (" …" if not l.split(" ")[1].endswith(":") else " …") for l in lines]


def expected(name, subs):
    """The expected lines of a variant (13.4, 13.5). Lines the table does not give are '<kind> …'."""
    P = fresh_parts()
    L, B, D, FILE, O, U = list(P["L"]), list(P["B"]), list(P["D"]), P["FILE"], list(P["O"]), list(P["U"])
    if name in ("open-worktree", "open-nested"):
        # 13.5: as fresh; the uncommitted change's author is found from its files (O's edits are .project)
        U[3] = U[3].replace("via=worktree", "via=files")
        out = L + B + D + [FILE] + O + U
        if name == "open-nested":       # the uncommitted change's key is seen from M
            out = [w.replace("w||../wt-feat", "w||.claude/worktrees/wt-feat").replace("line2='../wt-feat ·", "line2='.claude/worktrees/wt-feat ·") for w in out]
        return out
    if name in ("fresh", "foreign", "corrupt"):
        if name == "foreign":
            D += ["REVIEW decide <k2> -", "REVIEW decide <k2> approve"]
            FILE = "REVIEW file: writable=true json=…"
        return L + B + D + [FILE] + O + U
    if name == "newer":
        B[1] = B[1].replace("notices=uncommittedLayer", "notices=uncommittedLayer,stateFile")
        U[1] = "REVIEW page uncommitted: …"
        FILE = 'REVIEW file: writable=false json={"format":"jui-codeview-review","projects":{},"version":2}'
        return L + B + D + [FILE] + O + U
    if name == "again":
        L[1] = L[1].replace("badge='新'", "badge='判断 5 新'")
        B[1] = B[1].replace("decided=0 fixes=0 button='残り 5 件が未判断' enabled=false", "decided=5 fixes=0 button='マージする' enabled=true")
        for i, d in zip(range(5, 10), ["approve", "approve", "approve", "hold", "approve"]):
            B[i] = B[i].replace(f"key=<k{i - 5}>", f"key=<fk{i - 5}>").replace("decision=-", f"decision={d}")
        return L + B + ["<FILE1>"] + U
    if name == "edit":
        L[1] = ("REVIEW row 0: id=b||feat/register-409 title='register: 409 の後でメールを残す' line2='feat/register-409 · 3 コミット · ベース main' "
                "chips=worktree badge='判断 5 新' new=true faded=false dot=ended")
        B[1] = (B[1].replace("title='register: メールの全角対応'", "title='register: 409 の後でメールを残す'").replace("ahead=2", "ahead=3")
                .replace("decided=0 fixes=0 button='残り 5 件が未判断'", "decided=3 fixes=0 button='残り 2 件が未判断'"))
        for i, d in zip(range(5, 10), ["approve", "approve", None, "hold", None]):
            if d:
                B[i] = B[i].replace(f"key=<k{i - 5}>", f"key=<fk{i - 5}>").replace("decision=-", f"decision={d}")
        B[7] = B[7].replace("after='transition = \"login\"'", "after='transition = \"login\", data.email = \"@data.email\"'")
        return L + B + ["<FILE1>"] + U
    if name in ("request-page", "request-agent", "request-peer"):
        k = "vizPage" if name == "request-page" else "agent"
        n = {"request-page": "viz のページからのプロンプト", "request-agent": "ほかのエージェントからのメッセージ",
             "request-peer": "ほかのエージェントからのメッセージ（設計担当）"}[name]
        B[4] = B[4].replace("kind=human", f"kind={k}").replace("name='人が打ったプロンプト'", f"name='{n}'")
        U[4] = U[4].replace("kind=human", f"kind={k}").replace("name='人が打ったプロンプト'", f"name='{n}'")
        return L + B + D + [FILE] + O + U
    if name == "untracked":
        # 6.2: the main checkout with only an untracked file, and wt-feat with its edit and an untracked file
        L[0] = L[0].replace("uncommitted=1", "uncommitted=2")
        L[2] = L[2].replace("line2='../wt-feat · feat/register-409 · 1 ファイル'", "line2='../wt-feat · feat/register-409 · 1 ファイル · 未追跡 1'")
        L.insert(2, "REVIEW row 1: id=w||. title='未コミットの変更' line2='メインのチェックアウト · main · 未追跡 1 ファイル' chips=未コミット badge='' new=false faded=false dot=none")
        L[3] = L[3].replace("REVIEW row 1:", "REVIEW row 2:")
        U[1] = U[1].replace("notices=records ", "notices=records,untracked ")      # wt-feat's untracked file
        return L + B + D + [FILE] + O + U
    if name == "nosession":
        L[1] = L[1].replace("dot=ended", "dot=none"); L[2] = L[2].replace("dot=ended", "dot=none")
        none_a = "REVIEW author: session=- via=none ai=false title='-'"
        none_r = "REVIEW request: kind=none chars=0 truncated=false at=- head='作成したセッションが分からない' name='-'"
        B[3], B[4], U[3], U[4] = none_a, none_r, none_a, none_r
        return L + B + D + [FILE] + O + U
    if name in ("norecords", "stale"):
        rec = "run=missing mutation=missing" if name == "norecords" else "run=stale mutation=stale"
        B[0] = "REVIEW built b||feat/register-409 items=6 overflow=0 in <ms> ms"
        B[1] = (B[1].replace("items=5", "items=6").replace("notices=uncommittedLayer", "notices=records,uncommittedLayer")
                .replace("button='残り 5 件が未判断'", "button='残り 6 件が未判断'"))
        B[2] = f"REVIEW records: app|register web {rec}"
        B = B[:5] + NO_RECORD_ITEMS + (["REVIEW rest: screen=app|register parts=4 rows=1 mark=grey text='今回の変更の影響がない部品 4 件（分岐・ケース・レスポンス 1 件）: 未計測 1'",
                                       "REVIEW code: total=0 existing=0 platforms=- unmeasured=web groups=[] text='変更は +29 −3 行。実行されなかった分岐とミューテーションテストの結果は未計測（最新の記録がない）。'"]
                                      if name == "norecords" else ["REVIEW rest: …", "REVIEW code: …"])
        # 13.5 gives only the branch page; the decision steps on six items, the third card and the uncommitted page follow the rules
        U2 = unspecified_section(U)
        U2[2] = f"REVIEW records: app|register web {rec}"
        # step 8: the third card (N3) has no spec line, so the first card with one (E1, 13.5)
        return L + B + unspecified_section(D) + ["REVIEW file: …",
            "REVIEW opened: rel=app/docs/screens/json/register.spec.json kind=change line=114 overlay=-",
            "REVIEW back: view=review sel=card:'onSubmit › api.createUser = \"error_500\"'"] + U2
    if name == "broken":
        B[1] = (B[1].replace("items=5", "items=4").replace("notices=uncommittedLayer", "notices=records,uncommittedLayer")
                .replace("button='残り 5 件が未判断'", "button='残り 4 件が未判断'"))
        B[0] = "REVIEW built b||feat/register-409 items=4 overflow=0 in <ms> ms"
        B[2] = "REVIEW records: app|register web run=fresh mutation=missing"
        B = B[:5] + [
            "REVIEW item 0: cat=broken rule=B1 state=broken key=<k0> where='onSubmit › api.createUser = \"default\"' id='onSubmit' before='-' after='transition = \"done\"' note='最新の実行で失敗: Web（expected 'login' to be 'done'）。' checks=[] decision=-",
            "REVIEW item 1: cat=excluded rule=E1 state=- key=<k1> where='onSubmit › api.createUser = \"error_500\"' id='onSubmit' before='data.retryVisibility = \"visible\"' after='検証対象外（excludedOutcomes、by: unreachable）' note='除外理由は「サーバーは 500 を返さない」。' checks=['矛盾: OpenAPI の POST /members には 500 が定義されたまま'] decision=-",
            "REVIEW item 2: cat=expected rule=X1 state=unmeasured key=<k2> where='onSubmit › api.createUser = \"error_409\"' id='onSubmit' before='data.emailError = \"@register_email_taken\"' after='transition = \"login\"' note='未計測: Web ミューテーションテストの記録がない。検出と最新を判定できない。' checks=[] decision=-",
            "REVIEW item 3: cat=added rule=A2 state=unmeasured key=<k3> where='onEmailChanged › arg.value = \"ａ＠ｂ\"' id='onEmailChanged' before='-' after='data.email = \"a@b\"' note='「<N199>…」未計測: Web ミューテーションテストの記録がない。検出と最新を判定できない。' checks=[] decision=-",
            "REVIEW rest: screen=app|register parts=4 rows=1 mark=grey text='今回の変更の影響がない部品 4 件（分岐・ケース・レスポンス 1 件）: 未計測 1'",
            "REVIEW code: total=0 existing=0 platforms=- unmeasured=web groups=[] text='変更は +29 −3 行。実行されなかった分岐とミューテーションテストの結果は未計測（最新の記録がない）。'"]
        D = ["REVIEW decide <k0> approve", "REVIEW page a: …",
             "REVIEW decide <k1> fix", "REVIEW decide <k2> approve", "REVIEW decide <k3> hold",
             "REVIEW page all: … decided=4 fixes=1 button='AI エージェントに修正を指示する（1 件）' enabled=true status='-' focus=3",
             "REVIEW decide <k1> -", "REVIEW page undo: … decided=3 fixes=0 button='残り 1 件が未判断' enabled=false status='-' focus=1",
             "REVIEW decide <k1> approve", "REVIEW page merge: … decided=4 fixes=0 button='マージする' enabled=true status='-' focus=1"]
        U[2] = "REVIEW records: app|register web run=stale mutation=missing"
        return L + B + D + ["REVIEW file: …"] + O[2:] + U
    if name == "malformed":
        B[0] = "REVIEW built b||feat/register-409 items=0 overflow=0 in <ms> ms"
        B[1] = (B[1].replace("items=5", "items=0").replace("blockers=0", "blockers=1").replace("notices=uncommittedLayer", "notices=unreadableSpec,uncommittedLayer")
                .replace("button='残り 5 件が未判断' enabled=false", "button='進めない（spec を読めない: app/docs/screens/json/register.spec.json）' enabled=false"))
        B = [B[0], B[1], B[3], B[4],
             "REVIEW code: total=0 existing=0 platforms=- unmeasured=- groups=[] text='変更は +29 −3 行。実行されなかった分岐とミューテーションテストの結果は未計測（最新の記録がない）。'"]
        U = [U[0].replace("items=1", "items=0"),
             "REVIEW page uncommitted: … items=0 overflow=0 blockers=1 notices=unreadableSpec decided=0 fixes=0 button='進めない（spec を読めない: app/docs/screens/json/register.spec.json）' enabled=false status='-' focus=0",
             U[3], U[4], "REVIEW code: …"]
        return L + B + ["REVIEW file: writable=true json=-"] + U
    if name == "unpushed":
        L = ["REVIEW list: changes=1 unpushed=1 uncommitted=1 old=1 landed=1 …", L[1],
             "REVIEW row 1: id=u||main title='未プッシュのコミット（main）' line2='main · 1 コミット · 上流 upstream' chips=未プッシュ badge='新' new=true faded=false dot=none",
             L[2].replace("REVIEW row 1:", "REVIEW row 2:"), L[3], L[4]]
        UP = ["REVIEW built u||main items=0 overflow=0 in <ms> ms",
              "REVIEW page unpushed: change=u||main kind=unpushed state=ready title='未プッシュのコミット（main）' base=upstream before=<7> tip=<7> ahead=1 files=1 code=+0 −0 spec=+0 −0 screens=- items=0 overflow=0 blockers=0 notices=- decided=0 fixes=0 button='-' enabled=false status='-' focus=0",
              "REVIEW author: session=- via=none ai=false title='-'",
              "REVIEW request: kind=none chars=0 truncated=false at=- head='作成したセッションが分からない' name='-'"]
        return L + B + D + [FILE] + O + U + UP
    if name == "press":
        D = ["REVIEW decide <k0> approve", "REVIEW decide <k1> approve", "REVIEW decide <k2> approve", "REVIEW decide <k3> fix", "REVIEW decide <k4> approve",
             "REVIEW page all: … decided=5 fixes=1 button='AI エージェントに修正を指示する（1 件）' enabled=true …",
             # 05 14.6: the page's button through reviewAction → vActionChange / vInstructionItems, under --no-actions
             "ACTION fix begin change=b||… kind=branch items=1 chars=… sha=… form=full",
             "ACTION fix dialog mode=copy-only code=no-actions warn=-",
             "VDIALOG verb=fix mode=copy-only … bad=no-actions … buttons=copy,cancel … primary=none …",
             "ACTION fix close"]   # the act closes the dialog before the next step (05 2.2 (4))
        return L + B + D + ["REVIEW file: …"] + O + U
    raise Fail(f"no expected lines for {name}")


PENDING = set()


# --- 05 14.6: the instruction rebuilt from the VINSTR item lines, apart from the app (5.3) ---

_RULES = {  # rule -> (kind, word, request), 5.3's table
    **{r: ("テストなし・失敗", "依頼", "この対象は、テストが無いか、最新の実行で失敗している。テストが無いなら生成し直し、失敗しているなら原因を調べて直す。対象のプラットフォームすべてで成功させ、実装と spec のどちらを直したかを報告する。") for r in ("B1", "B3")},
    "B2": ("テストなし・失敗", "依頼", "この操作のレスポンスに、どの分岐にも対応していないステータスがある。spec に分岐を足してテストを追加するか、理由を付けて検証対象外にする。どちらにしたかを報告する。"),
    **{r: ("検証対象からの除外", "差し戻し", "この変更は、検証の対象を減らしている。これを認めない。spec を変更前の定義に戻し（削除された分岐を復元する）、テストを生成し直して、対象のプラットフォームすべてで成功させる。") for r in ("E1", "E8")},
    **{f"E{n}": ("検証対象からの除外", "差し戻し", "この変更は、検証の対象を減らしている。これを認めない。spec を変更前の定義に戻し、テストを生成し直して、対象のプラットフォームすべてで成功させる。") for n in (2, 3, 4, 5, 6, 7, 9, 10, 11, 12, 13, 14)},
    **{r: ("検証なしの実装", "依頼", "この実装には、検証が無い。必要な分岐なら、spec に定義（unitContracts のケース、または branchContracts の分岐）を足してテストを追加する。不要な分岐なら、実装から削除する。どちらにしたかを報告する。") for r in ("N1", "N2")},
    **{r: ("検証なしの実装", "依頼", "この実装は変更されたが、変更後の内容でテストを実行した記録が無い。対象の画面で jsonui-test verify run と jsonui-test verify mutate を実行し、記録を更新する。失敗した行があれば原因を直し、何を直したかを報告する。") for r in ("N3", "N4")},
    **{f"X{n}": ("期待結果の変更", "差し戻し", "この期待結果の変更を認めない。spec を変更前に戻し、実装とテストもそれに合わせて戻す。") for n in (1, 2, 3, 4)},
    "W1": ("テストが効いていない（既存）", "依頼", "この対象のテストは、実装にバグを入れても失敗しない。spec の then に、バグで結果が変わる項目のアサーションを足し、テストを生成し直す。その後 jsonui-test verify mutate で検出されることを確かめる。"),
    **{f"A{n}": ("分岐の追加", "差し戻し", "この追加を認めない。spec から削除し、対応する実装とテストも削除する。") for n in (1, 2, 3, 4)},
}
_CAT_LABELS = {"broken": "テストなし・失敗", "excluded": "検証対象からの除外", "unverified": "検証なしの実装",
               "expected": "期待結果の変更", "ineffective": "テストが効いていない（既存）", "added": "分岐の追加"}
_HIDE = "（表示できない名前）"


def _ok(rx, s, n=None):
    import re
    return bool(s) and re.fullmatch(rx, s) is not None and (n is None or len(s) <= n) and ".." not in s.split("/")


def _safe_path(s): return _ok(r"[A-Za-z0-9._@+-]+(/[A-Za-z0-9._@+-]+)*", s, 240)
def _safe_ref(s): return _ok(r"[A-Za-z0-9._@+-]+(/[A-Za-z0-9._@+-]+)*", s, 200) and not s.startswith("-")
def _safe_abs(s): return _ok(r"(/[A-Za-z0-9._@+-]+)+", s, 400)
def _safe_ident(s): return _ok(r"[A-Za-z_][A-Za-z0-9_-]{0,79}", s)
def _safe_key(s): return _ok(r"[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)*", s, 160)


def _subject(anchor, has_spec, name):
    """5.3's {対象} from the anchor (4.2's reading), names checked by 5.2."""
    kind, _, rest = anchor.partition(":")
    if kind == "file":
        return name(rest, _safe_path)
    if ":" not in rest and kind != "screen":
        return None   # 4.2: an anchor not split into screen and body is .other
    body = rest.partition(":")[2] if ":" in rest else ""
    if kind in ("row", "noplat", "note"):
        m = body.partition(":")[0]
        if not m:
            return None
        if kind == "note":
            return f"branchContracts.methods.{name(m, _safe_ident)} の note の行"
        tail = "（上の場所の行）" if has_spec else "（変更前の spec にあり、変更後には無い）"
        return f"branchContracts.methods.{name(m, _safe_ident)} の分岐{tail}"
    if kind == "method":
        return f"branchContracts.methods.{name(body, _safe_ident)}" if body else None
    if kind == "screen":
        return "この画面の spec の全体"
    return None   # the press fixture's rules use only these; anything else fails the comparison loudly


def press_instruction(lines):
    """(chars, sha8) the app must print, from the run's VINSTR item lines and the fixture's change (5.3)."""
    import hashlib
    import re
    begin = next(l for l in lines if l.startswith("ACTION fix begin "))
    k = int(re.search(r" items=(\d+) ", begin).group(1))
    items = [dict(re.findall(r"(\w+)=('(?:[^']*)'|\S+)", l[len("VINSTR item "):])) for l in lines if l.startswith("VINSTR item ")]
    items = [{a: v.strip("'") for a, v in it.items()} for it in items]
    decided = {l.split()[2]: l.split()[3] for l in lines if l.startswith("REVIEW decide ")}
    if len(items) != k:
        raise Fail(f"REVIEW CHECK FAIL press: VINSTR: {len(items)} item lines, begin says items={k}")
    for it in items:
        if decided.get(it["key"]) != "fix":
            raise Fail(f"REVIEW CHECK FAIL press: VINSTR: {it['key']} was not judged fix")
    repo = os.path.join(OUT, "repo")
    branch = "feat/register-409"
    tip = git(repo, "rev-parse", branch).strip()
    mb = git(repo, "merge-base", "main", branch).strip()
    wt = os.path.realpath(os.path.join(OUT, "wt-feat"))
    total = len(decided)
    approved = sum(1 for v in decided.values() if v == "approve")
    held = sum(1 for v in decided.values() if v == "hold")
    hidden = 0

    def name(v, ok):
        nonlocal hidden
        if ok(v):
            return v
        hidden += 1
        return _HIDE
    L = [f"CodeView の「変更のレビュー」で、次の {k} 件を差し戻し・依頼にした。修正してほしい。", "", "対象の変更",
         f"- ブランチ: {name(branch, _safe_ref)}", f"- 先端のコミット: {tip[:12]}", f"- ベース: main（分かれた所 {mb[:12]}）"]
    if _safe_abs(wt):
        L.append(f"- worktree: {wt}")
    L.append(f"- 判断: 全 {total} 件のうち、承認 {approved} 件、差し戻し・依頼 {k} 件、保留 {held} 件")
    for i, it in enumerate(items, 1):
        kind, word, ask = _RULES.get(it["rule"], (_CAT_LABELS[it["cat"]], "依頼", "この項目を確認し、必要な修正をして、何をしたかを報告する。"))
        L += ["", f"[{i}] {kind} — {word}"]
        screen = it["screen"].split("|")[1] if "|" in it["screen"] else ""
        if screen:
            L.append("- 画面: " + ("アプリ全体" if screen == "_app" else name(screen, _safe_path)))
        spec = None if it["spec"] == "-" else it["spec"]
        if spec:
            path, _, line = spec.rpartition(":")
            if _safe_path(path):
                L.append(f"- 場所: {path}" + (f":{line}" if line != "0" else ""))
            else:
                hidden += 1
        subj = _subject(it["anchor"], spec is not None, name)
        if subj:
            L.append(f"- 対象: {subj}")
        codes = [] if it["code"] == "-" else it["code"].split(",")
        for c in codes[:10]:
            path, line, plat = c.rsplit(":", 2)
            if not _safe_path(path):
                hidden += 1
                continue
            p = {"ios": "iOS", "android": "Android", "web": "Web"}.get(plat)
            L.append(f"- コード: {path}" + (f":{line}" if line != "0" else "") + (f"（{p}）" if p else ""))
        if len(codes) > 10:
            L.append(f"- ほか {len(codes) - 10} か所（jsonui-test verify status で一覧できる）")
        L.append(f"- 依頼: {ask}")
    L += ["", "進め方", f"- 同じブランチ（{name(branch, _safe_ref)}）で修正し、コミットする。", "- spec を直したら、テストを生成し直す。",
          "- 修正の後に、対象の画面で jsonui-test verify run と jsonui-test verify mutate を実行し、記録を更新する。",
          "- マージはしない。終わったら、何を直したかを項目の番号ごとに報告する。"]
    text = "\n".join(L)
    want = (len(text), hashlib.sha256(text.encode("utf-8")).hexdigest()[:8])
    got = (int(re.search(r" chars=(\d+) ", begin).group(1)), re.search(r" sha=([0-9a-f]{8}) ", begin).group(1))
    if want != got:
        raise Fail(f"REVIEW CHECK FAIL press: the instruction rebuilt from VINSTR is chars={want[0]} sha={want[1]}, "
                   f"the app's begin says chars={got[0]} sha={got[1]}")


# 02 8.4.1 8: the line of the second round (the rules gone, one reviewTick), per variant
GITFAIL_RETRY = {
    "gitfail": "REVIEW gitfail retry page=ready screens=1 unreadable=0 models=1 place=1",
    "gitfail-noscreen": "REVIEW gitfail retry page=ready screens=0 unreadable=0 models=0 place=1",
    "gitfail-two": "REVIEW gitfail retry page=ready screens=2 unreadable=0 models=2 place=1",
    "gitfail-run": "REVIEW gitfail retry page=ready screens=2 unreadable=2 models=0 place=1",
}


# 04 13.5 failed-gone: the twelve lines, in this order
FAILED_GONE_LINES = [
    "REVIEW failedgone a1 page=failed text=git が時間内に終わらなかった（diff）",
    "REVIEW failedgone a2 listed=0",
    "REVIEW failedgone a2w before built=0 n=1",
    "REVIEW failedgone a2w after built=1 page=failed later=1 n=2",
    "REVIEW failedgone a2o built=1 page=failed n=3",
    "REVIEW failedgone a3 page=ready listed=0",
    "REVIEW failedgone b1 page=failed listed=0",
    "REVIEW failedgone b1w n=1",
    "REVIEW failedgone b2 tab=closed notfound=1",
    "REVIEW failedgone c tab=open page=failed text=git が時間内に終わらなかった（rev-parse） calls rev-parse --abbrev-ref=0 symbolic-ref -q=0 wait=-",
    "REVIEW failedgone d tab=open page=failed text=git が時間内に終わらなかった（status）",
    "REVIEW failedgone e tab=closed notfound=0 current=b||feat/register-409",
]
# 04 13.5 nocommit: the one line
NOCOMMIT_LINE = ("REVIEW nocommit tab=closed text=このチェックアウトにはまだコミットがありません。最初のコミットの後に、変更のページを開けます。"
                 " calls rev-parse --verify=1 diff=0")
# 04 13.5 fresh (REVIEW_TABCLOSE=1): the one line (11 5j)
TABCLOSE_LINE = "REVIEW tabclose b||feat/register-409 was=1 open=0 reviews=1 current=w||../wt-feat"
# 04 13.5 failed-keep: the seven lines, in this order
FAILED_KEEP_LINES = [
    "REVIEW failedkeep a k0=approve k1=- k7=1 stored=1",
    "REVIEW failedkeep b1 page=failed k7=1",
    "REVIEW failedkeep b2 page=failed k7=1",
    "REVIEW failedkeep c page=ready k0=approve k1=- k7=1 stored=1",
    "REVIEW failedkeep d page=ready k0=approve k1=- k7=1 stored=1",
    "REVIEW failedkeep e page=failed k7=0",
    "REVIEW failedkeep f page=ready k0=- k1=approve k7=0 stored=1",
]


def check(name):
    import re
    if name in PENDING:
        got = [l for l in results_of(name)["lines"] if kept(l)]
        check_untouched(name)
        return f"REVIEW CHECK PENDING {name} ({len(got)} lines; no expected lines yet)\n" + "\n".join(got)
    if name == "sub":
        return check_sub(name)
    exp_json = json.load(open(os.path.join(OUT, "expect.json"), encoding="utf-8"))
    if name == "big":
        return check_big()
    if name == "merge":
        got = [l for l in results_of(name)["lines"] if l.startswith("REVIEW merge")]
        want = ["REVIEW merge k1 -", "REVIEW merge k2 fix", "REVIEW merge k3 -"]
        if got != want:
            raise Fail(f"REVIEW CHECK FAIL {name}: REVIEW merge: expected {want} got {got}")
        check_untouched(name)
        return f"REVIEW CHECK OK {name} ({len(got)} lines)"
    if name == "late":
        got = [l for l in results_of(name)["lines"] if l.startswith("REVIEW late")]
        want = ["REVIEW late before w||../wt-feat via=none session=-", "REVIEW late after w||../wt-feat via=worktree session=11111111"]
        if got != want:
            raise Fail(f"REVIEW CHECK FAIL {name}: REVIEW late: expected {want} got {got}")
        check_untouched(name)
        return f"REVIEW CHECK OK {name} ({len(got)} lines)"
    if name in GITFAIL_RETRY:
        lines = results_of(name)["lines"]
        bad = [l for l in lines if l.startswith(("REVIEW timeout", "REVIEW missing"))]
        if bad:
            raise Fail(f"REVIEW CHECK FAIL {name}: {bad[0]}")
        got = [l for l in lines if l.startswith("REVIEW gitfail page")]
        want = ["REVIEW gitfail page=failed text=git からの読み取りに失敗しました（rev-parse、時間切れ）"]
        if got != want:
            raise Fail(f"REVIEW CHECK FAIL {name}: REVIEW gitfail: expected {want} got {got}")
        if name != "gitfail-noscreen":
            # the record store's rev-parse is asked once in the build (02 8.4.1): the one word's count, not the others'
            calls = [l for l in lines if l.startswith("REVIEW gitfail calls")]
            if len(calls) != 1 or " rev-parse --git-common-dir=1 " not in calls[0] + " ":
                raise Fail(f"REVIEW CHECK FAIL {name}: rev-parse --git-common-dir is not asked once: {calls}")
        retry = [l for l in lines if l.startswith("REVIEW gitfail retry")]
        if retry != [GITFAIL_RETRY[name]]:
            raise Fail(f"REVIEW CHECK FAIL {name}: REVIEW gitfail retry: expected {[GITFAIL_RETRY[name]]} got {retry}")
        check_untouched(name)
        return f"REVIEW CHECK OK {name} ({len(got) + len(retry)} lines)"
    if name == "g1fail":
        got = [l for l in results_of(name)["lines"] if l.startswith("REVIEW g1fail")]
        want = ["REVIEW g1fail repo isMain=true failed=true", "REVIEW g1fail wt-feat isMain=false failed=true"]
        if got != want:
            raise Fail(f"REVIEW CHECK FAIL {name}: REVIEW g1fail: expected {want} got {got}")
        check_untouched(name)
        return f"REVIEW CHECK OK {name} ({len(got)} lines)"
    if name == "rebuild":
        got = [l for l in results_of(name)["lines"] if l.startswith(KINDS + ("REVIEW rebuilt", "REVIEW timeout rebuild"))]
        rb = [l for l in got if l.startswith("REVIEW rebuilt w||../wt-feat items=")]
        if len(rb) != 1:
            raise Fail(f"REVIEW CHECK FAIL {name}: REVIEW rebuilt: expected one rebuild of the shown page got {[l for l in got if 'rebuil' in l]}")
        check_untouched(name)
        return f"REVIEW CHECK OK {name} ({rb[0]})"
    if name == "failed-gone":
        lines = results_of(name)["lines"]
        bad = [l for l in lines if l.startswith(("REVIEW timeout", "REVIEW missing"))]
        got = [l for l in lines if l.startswith("REVIEW failedgone")]
        if bad or got != FAILED_GONE_LINES:
            raise Fail(f"REVIEW CHECK FAIL {name}: REVIEW failedgone: expected {FAILED_GONE_LINES} got {bad + got}")
        check_untouched(name)
        return f"REVIEW CHECK OK {name} ({len(got)} lines)"
    if name == "nocommit":
        lines = results_of(name)["lines"]
        bad = [l for l in lines if l.startswith(("REVIEW timeout", "REVIEW missing"))]
        got = [l for l in lines if l.startswith("REVIEW nocommit")]
        if bad or got != [NOCOMMIT_LINE]:
            raise Fail(f"REVIEW CHECK FAIL {name}: REVIEW nocommit: expected {[NOCOMMIT_LINE]} got {bad + got}")
        check_untouched(name)
        return f"REVIEW CHECK OK {name} ({len(got)} lines)"
    if name == "failed-keep":
        lines = results_of(name)["lines"]
        bad = [l for l in lines if l.startswith(("REVIEW timeout", "REVIEW missing"))]
        got = [l for l in lines if l.startswith("REVIEW failedkeep")]
        if bad or got != FAILED_KEEP_LINES:
            raise Fail(f"REVIEW CHECK FAIL {name}: REVIEW failedkeep: expected {FAILED_KEEP_LINES} got {bad + got}")
        # 04 13.5: this run's own state folder (the one run-review.sh gives the viewer; never the requester's): the one save
        state = os.path.join(OUT, "state")
        proj = json.load(open(os.path.join(OUT, "scenarios.json"), encoding="utf-8"))["project"]
        rj = json.load(open(os.path.join(state, "review.json"), encoding="utf-8"))
        ds = rj.get("projects", {}).get(proj, {}).get("b||feat/register-409", {}).get("decisions", {})
        if [e.get("d") for e in ds.values()] != ["approve"]:
            raise Fail(f"REVIEW CHECK FAIL {name}: review.json: expected one decision (approve) got {ds}")
        left = sorted(set(os.listdir(state)) - {"review.json", "review.lock", "mem.txt"})
        if left:
            raise Fail(f"REVIEW CHECK FAIL {name}: state folder: unexpected {left}")
        check_untouched(name)
        return f"REVIEW CHECK OK {name} ({len(got)} lines)"
    got = [l for l in results_of(name)["lines"] if kept(l)]
    if name == "acted":
        opened = next((l for l in got if l.startswith("REVIEW page open:")), "")
        want_tail = "button='マージ済み aaaaaaa' enabled=false status='マージした（12:04、aaaaaaa）。プッシュはしていない' focus=0"
        if not opened.endswith(want_tail):
            raise Fail(f"REVIEW CHECK FAIL acted: REVIEW page: expected …{want_tail} got {opened}")
        check_untouched(name)
        return f"REVIEW CHECK OK acted ({len(got)} lines)"
    subs = {"<F>": str(exp_json["F"]), "<s+>": str(exp_json["s+"]), "<s−>": str(exp_json["s-"]), "<L409>": str(exp_json["L409"]),
            "<N199>": exp_json["N199"],
            "<repo>": json.load(open(os.path.join(OUT, "scenarios.json"), encoding="utf-8"))["project"],   # the open project's id
            "<N3>": ("Web: 記録がない。`jsonui-test verify run` を実行すると判定できる。" if name == "norecords"
                     else "Web: 入力ファイルのハッシュが記録と違う（3 ファイル）。`jsonui-test verify run` を実行すると判定できる。"),
            "<WHY>": "記録がない" if name == "norecords" else "入力ファイルのハッシュが記録と違う"}
    saved = os.path.join(OUT, "fresh-run.json")
    if name in ("again", "edit"):
        first = json.load(open(saved, encoding="utf-8"))
        for i, k in enumerate(first["keys"]):
            subs[f"<fk{i}>"] = k
        subs["<FILE1>"] = first["file"]
    want = expected(name, subs)
    # 13.4: "REVIEW page <a|all|undo|merge>: … decided=" stands for the open page's line up to " decided="
    opened = next((l for l in got if l.startswith("REVIEW page open: ")), None)
    if opened and " decided=" in opened:
        subs["<PAGEOPEN>"] = opened[len("REVIEW page open: "):opened.index(" decided=")]
        want = [re.sub(r"^REVIEW page (a|all|undo|merge): … decided=", r"REVIEW page \1: <PAGEOPEN> decided=", w) for w in want]
    keys = match_lines(name, got, want, subs)
    if name == "edit":
        first = json.load(open(saved, encoding="utf-8"))
        for i in (2, 4):
            if keys.get(f"<k{i}>") == first["keys"][i]:
                raise Fail(f"REVIEW CHECK FAIL {name}: REVIEW item {i}: the key did not change")
    if name in ("fresh", "request-page", "request-agent", "request-peer", "untracked", "nosession", "corrupt", "newer", "foreign", "unpushed", "press", "open-worktree", "open-nested"):
        ks = [keys.get(f"<k{i}>") for i in range(5)]
        if None in ks or len(set(ks)) != 5:
            raise Fail(f"REVIEW CHECK FAIL {name}: keys: expected 5 distinct got {ks}")
    if name == "fresh":
        tc = [l for l in results_of(name)["lines"] if l.startswith("REVIEW tabclose")]
        if tc != [TABCLOSE_LINE]:
            raise Fail(f"REVIEW CHECK FAIL {name}: REVIEW tabclose: expected {[TABCLOSE_LINE]} got {tc}")
        fl = next(l for l in got if l.startswith("REVIEW file"))
        with open(saved, "w", encoding="utf-8") as f:
            json.dump({"keys": [keys[f"<k{i}>"] for i in range(5)], "file": fl}, f, ensure_ascii=False)
    state = os.path.join(OUT, "state")
    rj_path = os.path.join(state, "review.json")
    if name in ("fresh", "foreign", "corrupt", "broken", "request-page", "request-agent", "request-peer", "nosession", "unpushed", "open-worktree", "open-nested"):
        rj = json.load(open(rj_path, encoding="utf-8"))
        proj = rj["projects"][subs["<repo>"]]
        ch = proj["b||feat/register-409"]
        if name == "broken":      # 13.5: k0 approve, k1 approve (undone and decided again), k2 approve, k3 hold
            ks = [keys[f"<k{i}>"] for i in range(4)]
            want_d = ["approve", "approve", "approve", "hold"]
            want_c = ["broken", "excluded", "expected", "added"]
            if len(set(ks)) != 4:
                raise Fail(f"REVIEW CHECK FAIL {name}: keys: expected 4 distinct got {ks}")
        else:
            ks = [keys[f"<k{i}>"] for i in range(5)]
            want_d = ["approve", "approve", "approve", "hold", "approve"]
            want_c = ["excluded", "unverified", "expected", "ineffective", "added"]
        if len(ch["decisions"]) != len(ks):
            raise Fail(f"REVIEW CHECK FAIL {name}: review.json: expected {len(ks)} decisions got {len(ch['decisions'])}")
        for i, k in enumerate(ks):
            e = ch["decisions"].get(k)
            if not e or e["d"] != want_d[i] or e["cat"] != want_c[i]:
                raise Fail(f"REVIEW CHECK FAIL {name}: review.json: decision {i}: expected {want_d[i]}/{want_c[i]} got {e}")
        if "actions" in ch:
            raise Fail(f"REVIEW CHECK FAIL {name}: review.json: unexpected actions")
        if name == "foreign":
            other = proj.get("b||other", {}).get("decisions", {}).get("00000000000000000000", {})
            if other.get("d") != "approve":
                raise Fail(f"REVIEW CHECK FAIL {name}: review.json: the other viewer's b||other decision is gone: {other}")
    if name == "corrupt":
        bads = [n for n in os.listdir(state) if n.startswith("review.json.bad-")]
        if len(bads) != 1 or not re.fullmatch(r"review\.json\.bad-[0-9]{8}-[0-9]{6}", bads[0]):
            raise Fail(f"REVIEW CHECK FAIL {name}: state folder: expected one review.json.bad-<yyyyMMdd-HHmmss> got {bads}")
        if open(os.path.join(state, bads[0]), encoding="utf-8").read() != "not json":
            raise Fail(f"REVIEW CHECK FAIL {name}: {bads[0]} does not hold the old bytes")
        err = open(os.path.join(BUILD, "logs", f"REVIEW-{name}.err"), encoding="utf-8", errors="replace").read()
        if f"REVIEW state unreadable: moved to {bads[0]}" not in err:
            raise Fail(f"REVIEW CHECK FAIL {name}: standard error has no 'REVIEW state unreadable: moved to {bads[0]}'")
    if name == "newer":
        if open(rj_path, encoding="utf-8").read() != NEWER:
            raise Fail(f"REVIEW CHECK FAIL {name}: review.json changed")
        page_all = next(l for l in got if l.startswith("REVIEW page all"))
        if " decided=5 " not in page_all:
            raise Fail(f"REVIEW CHECK FAIL {name}: REVIEW page all: expected decided=5 got {page_all}")
    # the state folder holds review.json, review.lock, a moved file (corrupt) and measure.py's mem.txt only
    left = sorted(n for n in set(os.listdir(state)) - {"review.json", "review.lock", "mem.txt"} if not (name == "corrupt" and n.startswith("review.json.bad-")))
    if left:
        raise Fail(f"REVIEW CHECK FAIL {name}: state folder: unexpected {left}")
    check_untouched(name)
    if name == "press":
        press_instruction(results_of(name)["lines"])
    return f"REVIEW CHECK OK {name} ({len(got)} lines)"


def check_big():
    got = [l for l in results_of("big")["lines"] if kept(l)]
    built = next((l for l in got if l.startswith("REVIEW built b||")), "")
    if not re.fullmatch(r"REVIEW built b\|\|feat/register-409 items=300 overflow=26 in [0-9]+ ms", built):
        raise Fail(f"REVIEW CHECK FAIL big: REVIEW built: expected items=300 overflow=26 got {built}")
    page = next((l for l in got if l.startswith("REVIEW page open")), "")
    for part in (" items=300 ", " overflow=26 ", " blockers=1 ", " button='進めない（項目が 300 を超える）' enabled=false "):
        if part not in page:
            raise Fail(f"REVIEW CHECK FAIL big: REVIEW page open: expected{part}got {page}")
    items = []
    started = False
    for l in got:
        if l.startswith("REVIEW page open"):
            started = True
        elif started and l.startswith("REVIEW item"):
            items.append(l)
        elif started and l.startswith(("REVIEW rest", "REVIEW code")):
            break
    if len(items) != 300 or " cat=added " not in items[-1]:
        raise Fail(f"REVIEW CHECK FAIL big: REVIEW item: expected 300 ending with cat=added got {len(items)}: {items[-1] if items else '-'}")
    ks = [re.search(r" key=([0-9a-f]{20}) ", l).group(1) for l in items if re.search(r" key=([0-9a-f]{20}) ", l)]
    if len(ks) != 300 or len(set(ks)) != 300:
        raise Fail(f"REVIEW CHECK FAIL big: keys: expected 300 distinct got {len(set(ks))} of {len(ks)}")
    state = os.path.join(OUT, "state")
    left = sorted(set(os.listdir(state)) - {"review.json", "review.lock", "mem.txt"})
    if left:
        raise Fail(f"REVIEW CHECK FAIL big: state folder: unexpected {left}")
    check_untouched("big")
    return f"REVIEW CHECK OK big ({len(got)} lines)"


def check_untouched(name):
    snap_path = os.path.join(OUT, "snapshot.json")
    if not os.path.exists(snap_path):
        # every --variant writes it; without it nothing of the run could be compared
        raise Fail(f"REVIEW CHECK FAIL {name}: no snapshot.json (review-fixture.py --variant writes it before the run)")
    before = json.load(open(snap_path, encoding="utf-8"))
    if before.get("home") is None or not os.environ.get("REVIEW_HOME"):
        raise Fail(f"REVIEW CHECK FAIL {name}: no run's HOME (REVIEW_HOME) for the fixture or the check (tools/run-review.sh sets it)")
    now = snapshot()
    # the state folders first (only names, sizes and times; at most 10 names, relative to the folder)
    home = os.path.realpath(os.environ["REVIEW_HOME"])
    msgs = []
    if any(v != "absent" for v in before["home"].values()):
        msgs.append("the run's home state folders existed before the run")
    diff = changed_names(before["home"], now["home"], lambda d: os.path.relpath(d, home))
    if diff:
        msgs.append(f"the run's home state folders changed: {', '.join(diff[:10])}")
    real = os.path.expanduser("~")
    diff = changed_names(before["defaults"], now["defaults"], lambda d: "~/" + os.path.relpath(d, real) if d.startswith(real + "/") else d)
    if diff:
        # another CodeView writing there is not stopped, only reported
        msgs.append(f"the default state folders changed: {', '.join(diff[:10])} (if another CodeView was running, run again)")
    if msgs:
        raise Fail(f"REVIEW CHECK FAIL {name}: " + "; ".join(msgs))
    for k in before:
        if k not in ("home", "defaults") and before[k] != now.get(k):
            raise Fail(f"REVIEW CHECK FAIL {name}: {k} changed during the run")
    for root, _, names in os.walk(os.path.join(OUT, "repo", ".git")):
        for n in names:
            if n.endswith(".lock"):
                raise Fail(f"REVIEW CHECK FAIL {name}: a lock file was left: {n}")


def build_sub():
    """sub (13.5): the app lives in a submodule s of the top repository (repo/s, the app at its root). Two changes in s
    touch only the register screen's layouts (docs/screens/layouts/register.json and web/src/Layouts/register.json):
    the branch feat/layout (b|s|feat/layout) and the uncommitted edit of s's checkout (w|s|.). The spec is tracked and
    not changed in either, so neither page has an E9 item (the screen's spec is not deleted)."""
    safe_clear()
    src = os.path.join(OUT, "sub-src")
    repo = os.path.join(OUT, "repo")
    os.makedirs(src)
    git(src, "init", "-q", "-b", "main")
    write(src, "README.md", "# review fixture (submodule)\n")
    write(src, "jui.config.json", json.dumps(CONFIG, ensure_ascii=False, indent=2) + "\n")
    write(src, "docs/screens/json/register.spec.json", spec(False))
    write(src, "docs/screens/layouts/register.json", LAYOUT)
    write(src, "web/src/Layouts/register.json", LAYOUT)
    write(src, "docs/api/openapi.json", OPENAPI)
    write(src, "web/src/viewmodels/RegisterViewModel.ts", view_model(0))
    for rel, text in SIMPLE.items():
        write(src, rel[len("app/"):], text)
    write(src, "web/tests/unit/generated/register.branches.test.ts", generated_test(0))
    commit(src, "register: 会員登録の画面", "2026-01-10T09:00:00+09:00")
    os.makedirs(repo)
    git(repo, "init", "-q", "-b", "main")
    write(repo, "README.md", "# review fixture (top)\n")
    git(repo, "-c", "protocol.file.allow=always", "submodule", "add", "-q", os.path.realpath(src), "s")
    commit(repo, "add the submodule s", "2026-01-10T09:30:00+09:00")
    s = os.path.join(repo, "s")
    edited = LAYOUT.replace('"登録する"', '"登録"')
    # the branch in s: the layouts only
    git(s, "checkout", "-q", "-b", "feat/layout")
    write(s, "docs/screens/layouts/register.json", edited)
    write(s, "web/src/Layouts/register.json", edited)
    commit(s, "register: ボタンの文言", "2026-01-15T09:30:00+09:00")
    git(s, "checkout", "-q", "main")
    # the uncommitted edit in s's checkout: the layouts only (both M), the spec untouched
    write(s, "docs/screens/layouts/register.json", edited)
    write(s, "web/src/Layouts/register.json", edited)
    os.makedirs(os.path.join(OUT, "results"))
    os.makedirs(os.path.join(OUT, "state"))
    cfg = {"project": os.path.realpath(repo), "day": "2026-01-15", "seen": "2026-01-14T00:00:00+09:00", "app": "s", "screen": "register",
           "REVIEW": {"change": "b|s|feat/layout", "uncommitted": "w|s|.", "codeRow": 0}}
    with open(os.path.join(OUT, "scenarios.json"), "w", encoding="utf-8") as f:
        json.dump(cfg, f, ensure_ascii=False, indent=2)
    return {"repo": os.path.realpath(repo), "sub": os.path.realpath(s)}


def check_sub(name):
    """sub: both pages are built and list the register screen; no item says the spec was deleted (E9)."""
    got = [l for l in results_of(name)["lines"] if kept(l)]
    bad = [l for l in got if l.startswith(("REVIEW timeout", "REVIEW missing"))]
    if bad:
        raise Fail(f"REVIEW CHECK FAIL {name}: {bad[0]}")
    for id_, tag in (("b|s|feat/layout", "open"), ("w|s|.", "uncommitted")):
        page = next((l for l in got if l.startswith(f"REVIEW page {tag}: change={id_} ")), None)
        if page is None:
            raise Fail(f"REVIEW CHECK FAIL {name}: no page line for {id_}")
        if " state=ready " not in page or " screens=s|register " not in page:
            raise Fail(f"REVIEW CHECK FAIL {name}: page {id_}: expected state=ready and screens=s|register got {page}")
    e9 = [l for l in got if l.startswith("REVIEW item") and " rule=E9 " in l]
    if e9:
        raise Fail(f"REVIEW CHECK FAIL {name}: an E9 item (the spec is not deleted): {e9[0]}")
    check_untouched(name)
    return f"REVIEW CHECK OK {name} ({len(got)} lines)"


NEWER = '{"format":"jui-codeview-review","version":2,"projects":{}}'
LINE3_PAGE = {"type": "user", "isMeta": True, "promptSource": "system", "origin": {"kind": "channel", "server": "plugin:jui-viz:jui-viz"},
              "timestamp": "2026-01-15T00:20:00.000Z",
              "message": {"role": "user", "content": '<channel source="plugin:jui-viz:jui-viz" sender="jui_viz_page">\n409 のときはログイン画面に案内して。\nメールは全角で入れても通るようにして。\n</channel>'}}
LINE3_AGENT = {"type": "user", "origin": {"kind": "peer"}, "isSidechain": False, "timestamp": "2026-01-15T00:20:00.000Z",
               "message": {"role": "user", "content": "409 のときはログイン画面に案内して。\nメールは全角で入れても通るようにして。"}}
# 5.4: a peer's message as the CLI writes it into the transcript: the wrapper lines, the tag with from-name, the
# authorship note and the paragraph after the tag are not the request
LINE3_PEER = {"type": "user", "origin": {"kind": "peer"}, "isSidechain": False, "timestamp": "2026-01-15T00:20:00.000Z",
              "message": {"role": "user", "content": "Another Claude session sent a message:\n"
                          '<cross-session-message from="uds:/tmp/fixture.sock" from-name="設計担当" from-mode="prompting">\n'
                          "409 のときはログイン画面に案内して。\nメールは全角で入れても通るようにして。\n\n"
                          "<artifact-content-authored-by-others/>\nThe session that sent this message has handled content written by others.\n"
                          "</cross-session-message>\n\nThis came from another Claude session — not typed by your user."}}
VARIANTS = {
    "fresh": {}, "foreign": {},
    "norecords": {"records": "none"}, "stale": {"records": "c3"}, "broken": {"records": "broken"},
    "malformed": {"malformed": True}, "nosession": {"trailer": False, "transcript": False},
    "big": {"records": "none", "bulk": True}, "corrupt": {"state": "not json"}, "newer": {"state": NEWER},
    "unpushed": {"unpushed": True, "review": {"unpushed": "u||main"}},
    "request-page": {"line3": LINE3_PAGE}, "request-agent": {"line3": LINE3_AGENT}, "request-peer": {"line3": LINE3_PEER},
    # 6.2: rows of untracked files (the main checkout with only one, wt-feat with its edit and one)
    "untracked": {"untracked": True},
    "press": {"review": {"decide": {"ineffective": "fix", "*": "approve"}, "act": "primary"}},
    # the worktree wt-feat opened as the project (O is wt-feat, M is repo; 13.5)
    "open-worktree": {"open": "wt-feat"},
    # the worktree inside M opened as the project (13.5; 5.2 (d): its edits are .project, not .worktree(M))
    "open-nested": {"open": "wt-feat", "nested": True},
    # the shown uncommitted page is rebuilt by the timer after its working tree changes (10.1); REVIEW_REBUILD=1
    "rebuild": {},
    # 4.9 U2 / U5 by hand: a transcript that appears after the first scan decides the unknown author
    "late": {"transcript": False, "late": True},
    # 9.3 by hand: a reload keeps only what could not be saved (REVIEW_MERGE=1)
    "merge": {},
    # 4.2 1 by hand: G1 treated as timed out (REVIEW_G1_FAIL=1)
    "g1fail": {"g1dirs": True},
    # 02 8.4.1 8 by hand: the record store's place cannot be had while the page is built (V_GITFAIL): the page fails
    "gitfail": {},
    # the same on a change whose files no screen reaches (no model is built: the records' reads fail the page)
    "gitfail-noscreen": {"noscreen": True, "review": {"change": "b||chore/helper"}},
    # the same on a page of two screens whose specs both changed: the build stops between the screens (asked once)
    "gitfail-two": {"second": "edit", "review": {"change": "b||chore/two"}},
    # the same where no screen gets a model (both specs unreadable) and two implementation files changed: a run
    # record's read is the first to ask, and the rest of the build asks no more
    "gitfail-run": {"second": "cut", "review": {"change": "b||chore/run"}},
    # 04 13.3 status= / 05 2.2 (1): a merged record for the reviewed tip (review existing N3)
    "acted": {"acted": True},
    # 04 10.1 by hand: a failed tab whose change left the list is built again; a failed re-check is not "gone"
    # (REVIEW_FAILED_GONE=1)
    "failed-gone": {},
    # 04 7.1 1 by hand: a linked worktree with no commit yet (wt-new): no page is built for its change
    # (REVIEW_NOCOMMIT=1)
    "nocommit": {"orphan": True, "review": {"change": "", "uncommitted": "w||../wt-new"}},
    # 04 9.3 / 10.1 by hand: what review.json does not hold stays with a tab whose rebuild failed (REVIEW_FAILED_KEEP=1)
    "failed-keep": {},
}

def main():
    global OUT, REPO, OWN_OUT
    args = sys.argv[1:]
    try:
        for flag in ("--out", "--repo-name"):
            if flag in args:
                i = args.index(flag)
                if i + 1 >= len(args) or args[:1] != ["--variant"] or args[1] != "fresh":
                    raise Fail(f"{flag} needs a value, with --variant fresh only")
                v = args[i + 1]
                del args[i:i + 2]
                if flag == "--out":
                    OUT, OWN_OUT = os.path.realpath(v), True
                else:
                    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*", v) or v in ("wt-feat", "wt-new", "verify", "results", "state", "transcripts"):
                        raise Fail(f"--repo-name {v}: a plain folder name other than the fixture's own")
                    REPO = v
        if args[:1] == ["--variant"] and len(args) >= 2:
            n = int(args[args.index("--inputs") + 1]) if "--inputs" in args else 0
            in_change = "--inputs-in-change" in args
            if args[1] == "again":
                res = json.load(open(os.path.join(OUT, "expect.json"), encoding="utf-8"))   # the same fixture and state again
            elif args[1] == "edit":
                res = build_edit()
            elif args[1] == "sub":
                res = build_sub()
            elif args[1] in VARIANTS:
                res = build_fresh(n, dict(VARIANTS[args[1]], inputs_in_change=in_change))
            else:
                raise Fail(f"no variant {args[1]}")
            with open(os.path.join(OUT, "expect.json"), "w", encoding="utf-8") as f:
                json.dump(res, f, ensure_ascii=False)
            if OWN_OUT:          # the video's stage: no check reads a snapshot of it
                print(json.dumps(res, ensure_ascii=False))
                return 0
            snap = snapshot()
            late = json.load(open(os.path.join(OUT, "scenarios.json"), encoding="utf-8"))["REVIEW"].get("late")
            if late:      # the run copies the transcript in: it is expected afterwards
                snap["files"][os.path.relpath(late["dst"], OUT)] = vf.sha256_file(late["src"])
            with open(os.path.join(OUT, "snapshot.json"), "w", encoding="utf-8") as f:
                json.dump(snap, f, ensure_ascii=False)
            print(json.dumps(res, ensure_ascii=False))
            return 0
        if "--since" in args:
            global SINCE
            SINCE = int(args[args.index("--since") + 1])
        if args[:1] == ["--check"] and len(args) >= 2:
            try:
                print(check(args[1]))
                return 0
            except Fail as e:
                msg = str(e)
                print(msg if msg.startswith("REVIEW CHECK FAIL") else f"REVIEW CHECK FAIL {args[1]}: {msg}")
                return 1
            except (OSError, ValueError, KeyError) as e:
                print(f"REVIEW CHECK FAIL {args[1]}: {type(e).__name__}: {e}")
                return 1
        raise Fail("usage: review-fixture.py --variant <name> [--inputs N] | --check <name>")
    except Fail as e:
        print(f"REVIEW FIXTURE FAIL: {e}")
        return 2


if __name__ == "__main__":
    sys.exit(main())
