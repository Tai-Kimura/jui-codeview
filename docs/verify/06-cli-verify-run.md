# 06 jsonui-test verify run（作業単位 L1）

この章は、ライブラリ側のコマンド `jsonui-test verify run` と `jsonui-test verify status` を実装できる細かさで決める。`verify run` は、画面 × プラットフォームごとに、生成済みの分岐テストと単体テストをネイティブのテストコマンドでカバレッジ付きで実行し、検証の記録 `<screen>.<platform>.run.json`（`tests`・`expected`・`unit`・`inputs`・`scope`・`extents`・`unexecuted`・`responses`）を書く。`verify status` は記録の要約を出す。対象は作業単位 **L1**（jsonui-cli）で、記録の形式（R、章 01）を書き手として使い、`verify mutate`（L2）には実行・範囲探し・入力ハッシュの部品を渡す。

---

## 0. 前提と書き方

- 行番号は jsonui-cli の `origin/main` 49841b752（2.5.68）のもの。`jsonui-cli: test_tools/jsonui_test_cli/cli.py:3723` のように書く。以下の略記を使う: `CLI` = `test_tools/jsonui_test_cli/cli.py`、`BT` = `…/branch_tests.py`、`UC` = `…/unit_contracts.py`、`CC` = `…/contracts_coverage.py`。
- **app のディレクトリ** = `jui.config.json` のあるディレクトリ。`verify run`・`verify status` はここをカレントディレクトリにして実行する（既存の `contracts coverage` と同じで、`Path.cwd()` をプロジェクトのルートに使う）。
- **リポジトリのルート** = app のディレクトリを含む git リポジトリのルート（サブモジュールの中ならそのサブモジュール）。記録に書くパスはすべてここからの相対パス（POSIX 区切り）。
- **行** = 分岐契約の 1 行から生成されるテスト 1 本。キーは `(method, branch, also)`。`branch` は `branches[]` の中の位置（1 始まり、`note` の行も数える）、`also` は `alsoStatuses` の複製ならそのステータスの文字列、そうでなければ `null`。
- **分岐先** = コードの分岐の片側 1 つ（if の then 側、else 側、switch の case 1 つ、catch 1 つ…）。**範囲** = メソッド 1 つ、またはヘルパークラス 1 つのソース上の行の範囲。
- 例は架空の会員登録画面を使う: 画面 `register`、`RegisterViewModel` の `onSubmit`・`onEmailChanged`、`RegisterUseCase`、`UserRepository.createUser`（`POST /members`）、ヘルパークラス `PasswordStrength`。
- 表の中のコードでは、縦棒を `\|` と書いている（Markdown の表の区切りと区別するため）。読むときは `|` 1 文字。
- コマンドの出力（標準出力・標準エラー）は、既存のコマンドと同じく英語。状態の名前は `verified / ineffective / excluded / unspecified / unmeasured / broken`（検証済み / テストが効いていない / 検証対象外 / 仕様にない分岐 / 未計測 / テストなし・失敗）を使う。

---

## 1. 追加・変更するファイル

### 1.1 新しいモジュール（jsonui-cli）

すべて `test_tools/jsonui_test_cli/verify/` に置く。

| ファイル | 中身 |
|---|---|
| `__init__.py` | 空（パッケージであることを示すだけのファイル） |
| `config.py` | `test.verify` の読み込みと検査（§3） |
| `expected.py` | 期待するテストの一覧と単体テストの期待（§5） |
| `proc.py` | プロセスの起動（このパッケージでただ 1 か所）、実行ごとの一時ディレクトリ、ロック、後始末（§6.1・§6.2・§15・§16） |
| `runners.py` | プラットフォームごとの argv の組み立てと結果の読み取り（§6.3〜§6.5・§7） |
| `coverage.py` | カバレッジの読み取り（§8） |
| `source_scan.py` | マスク・ブロック・範囲探し（§11）。L2 も使う |
| `unexecuted.py` | 分岐先の一覧から `unexecuted`・`extents` を作る（§12） |
| `inputs.py` | 入力ファイルの発見と sha256（§9）。L2 も使う |
| `run.py` | `verify run` の本体（§4・§14） |
| `status.py` | `verify status` の本体（§17） |
| `record.py` | 記録の置き場所・書き込み・検査。**章 01 が決める**（01 の §13.1。名前と形は 01 のもの）。この章は §14.1 に書く関数だけを使う |
| `clean.py` | `verify clean` の本体（§2.6）。§20 の試作 P1 が不合格のときだけ作る |

### 1.2 変更する既存の関数

| 場所 | 変更 |
|---|---|
| `CLI:3365` `main()` | `verify` のパーサーを足す（§2.4）。挿入位置は `contracts` のパーサー（`CLI:3723`〜`3754`）の直後。振り分けは `CLI:3819` の `elif args.command == "contracts":` の節の直後 |
| `CLI:3503`・`3507` `--out-dir`・`--harness-dir` | `default=` を `None` にする（§3.4） |
| `CLI:2230` `_branch_dirs(args)` | フラグ → `test.verify.<platform>` → 既定、の順で決める（§3.4） |
| `CLI:2257` `_generate_one_branch_test` | `package`・`module`・`condition_controls` を、フラグが無ければ `test.verify.<platform>` から取る（§3.4） |
| `CLI:2138` `_orphans` | `package` を、フラグが無ければ `test.verify.android.package` から取る（§3.4） |
| `BT:6591` `generate_branch_tests` | 前半（`BT:6615`〜`6694`。関数の中の `from .contract_declarations import …` を含む）を新しい関数 `bind_screen` に切り出す（§5.1）。出力は 1 バイトも変えない |
| `BT:3989`〜`3993`、`BT:5212`〜`5216` | テスト名を作る 5 行を、それぞれ関数 `kotlin_test_name(row)`・`swift_test_name(row)` に切り出し、元の場所から呼ぶ（§5.2） |
| `UC:1026` の後 | `UnitContractReport` に `pair_sites` を足す。`UC:1777` `_resolve_pairs` で埋める（§5.4） |
| `CC:343` `ScreenResult` | `status_items` を足す。`CC:509` `evaluate_screen` で埋め、`CC:1306` `to_json` に `"statuses"` を足す（§13） |
| `jui_tools/tests/test_every_tool_launch_goes_through_tool_command.py` の `NOT_A_TOOL` | R が足した 1 行（01 の §13.1）をそのまま使う。L1 は足さない・変えない（§6.7） |
| `dev-guide/release/run-suites.sh` | 実行する試験の区間を 3 つ足す（§19.4） |
| `test_tools/README.md` と、リリースの手順が求める変更の記録 | `verify` の説明を足す（§19.5） |

### 1.3 モジュールの公開する関数

`verify mutate`（L2）と試験は、次の名前を使う。名前と引数はこのとおりにする（下線で始まる関数は各モジュールの中だけで使い、ここに書かない）。

```python
# verify/config.py（§3）
class VerifyConfigError(Exception): ...            # args[0] = 英語 1 行のメッセージ
class VerifyNotConfigured(Exception): ...          # args[0] = プラットフォーム名
@dataclass(frozen=True)
class BranchLayout:
    generated_dir: str; harness_dir: str; package: str | None; module: str | None; condition_controls: bool
def load(app_dir: Path, platform: str) -> PlatformConfig
def branch_layout(app_dir: Path, platform: str) -> BranchLayout
def project_platforms(app_dir: Path) -> list[str] | None   # 設定の platforms（§4.2 の 1）。無ければ None

# verify/expected.py（§5）
def bind_screen(...) -> BoundScreen                 # 本体は branch_tests.py に置き、ここから import し直す（§5.1）
def expected_tests(bound: BoundScreen, platform: str, package: str | None) -> list[ExpectedTest]
def expected_units(report, screen: str, platform: str, project_platforms: list[str]) -> list[ExpectedUnit]

# verify/proc.py（§6.1・§6.2・§15・§16）
def set_run_dir(path: Path) -> None                  # CAPTURE_DIR を入れる（01 の §13.1）
def new_run_dir(base: Path, prefix: str) -> Path   # prefix は "run" か "status"（§16.2）
def sweep_stale(base: Path, command: str) -> None  # command は標準エラーの行頭の "verify run" など（§16.2）
def run_native(argv, *, cwd, env, timeout_sec, stdout_path, stderr_path) -> NativeResult
def capture(argv, *, cwd=None, timeout_sec=120) -> tuple[int, str, str]
def child_env(extra: dict[str, str] | None = None) -> dict[str, str]   # §6.2 の環境変数の規則
@contextmanager
def lock(base: Path, name: str, wait_sec: int) -> Iterator[None]       # §15.2。取れなければ LockBusy(name, pid)
class LockBusy(Exception): ...
class Interrupted(BaseException): ...               # args[0] = シグナルの番号（§16.1）

# verify/runners.py（§6.3〜§6.5・§7.1）
def web_argv(cfg, node: str, vitest_entry: Path, files: list[str], out: Path, coverage: bool) -> list[str]
def android_argv(cfg, classes: list[str], run_dir: Path, coverage: bool, rerun: bool = True) -> list[str]
def ios_argv(cfg, udid: str, classes: list[str], derived_data: Path, out: Path, coverage: bool) -> list[str]
def read_vitest(path: Path) -> list[RawResult] | None          # None = 結果なし
def read_gradle_xml(results_dir: Path, fqcns: list[str], started_at: float) -> dict[str, list[RawResult] | None]
def read_xcresult(bundle: Path, log_path: Path, out: Path) -> list[RawResult] | None

# verify/coverage.py（§8）
def read_web(out: Path, ctx: CoverageContext) -> CoverageResult
def read_android(out: Path, ctx: CoverageContext) -> CoverageResult
def read_ios(derived_data: Path, out: Path, ctx: CoverageContext) -> CoverageResult
# CoverageContext = (repo_root, source_roots, viewmodel_candidates, has_branch_tests)

# verify/source_scan.py（§11）。L2 が same_file_callees・class_extent を足す
def mask(source: str, language: str) -> str
def blocks(code: str, language: str) -> list[Block]
def class_bodies(blocks, class_name, language) -> list[Block]
def member_functions(source, code, blocks, class_name, language) -> list[Extent]
def find_method(members, source, code, blocks, class_name, language, name, param_count, alias) -> Extent | None
def to_index(source: str, line: int, column: int, unit: str) -> int   # §12.0
def to_record(source: str, index: int) -> tuple[int, int]             # §12.0

# verify/inputs.py（§9）
def known_inputs(ctx: InputContext) -> list[tuple[Path, str]]        # §9.1。(絶対パス, role)
def stat_snapshot(source_roots: list[Path]) -> dict[str, tuple[int, int]]   # §9.4 の 1
def viewmodel_candidates(spec: dict, source_roots: list[Path], platform: str) -> list[Path]  # §9.3 の 1
def implementation_files(coverage: CoverageResult, cfg, spec: dict, platform: str) -> list[Path]   # §9.2・§9.3
def changed_during_run(before: dict[str, str], snapshot, after_files) -> list[str]   # §9.4。変わったパス（リポジトリのルートから）

# verify/unexecuted.py（§12）
def web_arms(path: str, source: str, value: dict) -> list[Arm]
def android_arms(path: str, source: str, lines: dict, extents: list[Extent]) -> list[Arm]
def ios_arms(path: str, source: str, regions: list) -> list[Arm]
def finish(arms: list[Arm], extents: list[Extent], sources: dict[str, str], language: str) -> tuple[list[dict], list[dict], list[str]]
    # (extents の記録, unexecuted.branches の記録, notes)

# verify/run.py（§4・§14）
def run_verify(app_dir: Path, *, screens, platforms, coverage, timeout, lock_wait, keep_temp, progress) -> VerifySummary
def format_text(summary: VerifySummary) -> list[str]
def to_json(summary: VerifySummary) -> dict

# verify/status.py（§17）
def read_status(app_dir: Path, *, screens, platforms) -> VerifyStatus
def excluded_count(spec: dict, declarations, platform: str, project_platforms: list[str]) -> tuple[int, int]   # (excluded, byUnit)。§17.2。画面の有効なプラットフォームは spec の metadata.platforms と project_platforms から作る
def format_text(status: VerifyStatus) -> list[str]
def to_json(status: VerifyStatus) -> dict
```

`VerifySummary`・`VerifyStatus` は §2.5・§17.3 の JSON と同じ形の dataclass（`exit: int`・`error: str | None`・`platforms: list[PlatformSummary]`、`PlatformSummary` は `platform`・`exit`・`verdict`・`screens: list[PairSummary]`、`PairSummary` は JSON の 1 画面のキーを snake_case にした欄）。`to_json` は欄を JSON のキーの名前に直すだけ。

---

## 2. コマンドライン

### 2.1 `verify run`

```
jsonui-test verify run [SCREEN ...] [--platform {web,android,ios}]... [--no-coverage]
                       [--timeout SEC] [--lock-wait SEC] [--keep-temp] [--json]
```

| 引数 | 型・既定 | 意味 |
|---|---|---|
| `SCREEN`（0 個以上） | 文字列 | 画面 ID（spec のファイル名から `.spec.json` を除いたもの）。`_app` は app contracts spec の単体テスト。省略すると §4.1 の「全部」 |
| `--platform` | `action="append"`、`choices=["web","android","ios"]`、既定 `None` | 実行するプラットフォーム。繰り返せる。省略すると設定の `platforms` 全部（§4.2） |
| `--no-coverage` | フラグ | カバレッジを取らずに実行する。`scope.measured`・`unexecuted.measured` は `false`、理由は `coverage was not requested (--no-coverage)`。終了コードは最良でも 3 |
| `--timeout` | 整数（秒）、既定 `None` | ネイティブのコマンド 1 回の制限時間。省略すると設定の `timeoutSec`（§3.1） |
| `--lock-wait` | 整数（秒）、既定 `600` | ロック（§15）を待つ長さ |
| `--keep-temp` | フラグ | 実行ごとの一時ディレクトリを消さず、その場所を標準エラーに 1 行出す（調査用） |
| `--json` | `dest="as_json"`、フラグ | §2.5 の JSON だけを標準出力に出す |

### 2.2 `verify status`

```
jsonui-test verify status [SCREEN ...] [--platform {web,android,ios}]... [--json]
```

引数の意味は `verify run` と同じ。何も実行せず、記録と今のツリーだけを読む（§17）。

### 2.3 終了コード

既存の合成規則をそのまま使う。定数と合成関数は `jsonui-cli: test_tools/jsonui_test_cli/contracts_coverage.py:77`（`EXIT_PASS, EXIT_UNCOVERED, EXIT_CANNOT_START, EXIT_UNMEASURED = 0, 1, 2, 3`）と `:81`（`compose_exit`、2 > 1 > 3 > 0）を import する。新しい定数は作らない。

(画面, プラットフォーム) の 1 組ごとに判定を 1 つ決め、プラットフォームごとに合成し、さらに全体で合成する。

| 終了コード | `verify run` の判定名と条件 | `verify status` の判定名と条件 |
|---|---|---|
| 2 | `cannot_start`: 設定が無い・誤り、画面が無い、`_app` という名前の画面がある（§4.1）、生成ファイルが最新でない（§5.3）、道具が無い（node・vitest・gradlew・xcodebuild）、ロックが取れない、シミュレーターが決まらない、記録の置き場所が決まらない・書けない、記録が書く側の検査を通らない（§18）、束縛エラー、名指しした画面・プラットフォームで実行するものが 1 つも無い | `cannot_start`: 設定が無い・誤り、画面が無い、`_app` という名前の画面がある、束縛エラー、記録の置き場所が決まらない |
| 1 | `failed`: 結果が `failed` の行がある、期待した行の結果が無い、単体テストのケースが `failed`・`missing`、ネイティブのコマンドが結果を残さなかった（ビルド失敗・時間切れ・クラッシュ） | `not_verified`: 状態が `broken` か `ineffective` の項目がある、または抑制されていない「仕様にない分岐」が 1 件以上ある |
| 3 | `unmeasured`: 1 に当たらず、次のどれかがある: 結果が `skipped` の行・単体テストのケースがある（01 の §8.4。スキップは未計測）、`scope.measured`・`unexecuted.measured` のどれかが偽、または branchContracts のある画面で `responses.measured` が偽（`_app` と branchContracts の無い画面の `responses.measured: false` は 3 の理由にしない）。既定の選択で入ったプラットフォームに `test.verify.<platform>` が無い | `unmeasured`: 状態が `unmeasured` の項目がある（記録が無い・読めない・古い、検出が `unknown`・`not_applicable`、テストが `skipped`）、または「仕様にない分岐」が分からない（`unexecuted.measured` が `false`） |
| 0 | `pass` | `pass` |

- **実行中に入力が変わった組（§9.4）は、テストの結果にかかわらず `unmeasured`（3）**。失敗した行があっても 1 にしない（結果は、どの時点の入力のものか分からないので使わず、記録も書かない。§14.3）。
- 対象でない組（画面がそのプラットフォームに無い、テストも単体テストのケースも 0 件）は判定 `not_applicable` で、合成に入れない。
- **実行するものが無いとき。** 合成に入る組が 1 つも無いと、合成の値は 0 になってしまう（0 件を緑にしない）。そこで次のとおりにする。
  - `SCREEN` か `--platform` を名指しして、選んだ組がすべて `not_applicable` → app 全体の `cannot_start`（2）。理由は `nothing to run for <画面をカンマでつないだもの、名指しが無ければ every screen> on <プラットフォームをカンマでつないだもの>` で、標準エラーの行は `verify run: cannot start — <理由>`（§2.4。`verify status` は行頭が `verify status:`）。
  - 名指しが無いとき、あるプラットフォームの組がすべて `not_applicable` → そのプラットフォームの行は `[<platform>] not applicable`（§2.5）で、そのプラットフォームは合成に入れない。全部のプラットフォームがそうなら上と同じ `cannot_start`。
- **`test.verify.<platform>` が無いとき。** 設定はプラットフォームごとに 1 度、どの画面よりも先に読む（§4.3）。
  - `--platform` で名指ししたプラットフォーム → `cannot_start`（2）。標準エラーに `verify run: [<platform>] cannot start — test.verify.<platform> is not configured`。画面ごとの行は出さない。
  - 既定の選択で入ったプラットフォーム → `unmeasured`（3）。標準出力に `[<platform>] not configured — test.verify.<platform> is missing (unmeasured)` の 1 行だけを出し、画面ごとの行・記録は無い。JSON は `{"platform": "<p>", "exit": 3, "verdict": "unmeasured", "screens": [], "note": "test.verify.<p> is missing"}`。
- 割り込み（SIGINT・SIGTERM・SIGHUP）で止まったときは、後始末（§16）のあと **128 + シグナルの番号**（SIGINT 130、SIGTERM 143、SIGHUP 129）で終わる。走っていた組の記録は書かない。

### 2.4 CLI への組み込み

`CLI:3754`（`coverage_parser.add_argument("--json", …)` の文の終わり）の直後に足す。形は `contracts` と同じ（`add_parser` → `add_subparsers(dest=…)` → ハンドラー `cmd_<name>(args) -> int`、ロジックはハンドラーの中で import する）。

```python
verify_parser = subparsers.add_parser(
    "verify",
    help="Run the generated branch tests and unit-contract tests natively and "
         "record what ran against which inputs; report the records")
verify_subparsers = verify_parser.add_subparsers(dest="verify_action", help="Verify action")

verify_run_parser = verify_subparsers.add_parser(
    "run",
    help="Run one screen's tests per platform with coverage and write "
         "<screen>.<platform>.run.json. Exit 0 pass / 1 failed / 2 cannot start / "
         "3 unmeasured, per screen and platform, composed 2 > 1 > 3 > 0")
verify_run_parser.add_argument("screens", nargs="*", metavar="SCREEN",
                               help="Screen ids, or _app (default: every screen that declares "
                                    "branchContracts or unitContracts, and _app)")
verify_run_parser.add_argument("--platform", action="append", choices=["web", "android", "ios"],
                               help="Platform(s) to run (default: jui.config.json platforms)")
verify_run_parser.add_argument("--no-coverage", action="store_true",
                               help="Run without coverage; scope and unexecuted are unmeasured")
verify_run_parser.add_argument("--timeout", type=int, default=None,
                               help="Seconds one native command may take (default: test.verify.<platform>.timeoutSec)")
verify_run_parser.add_argument("--lock-wait", type=int, default=600,
                               help="Seconds to wait for another verify on the same tree or simulator")
verify_run_parser.add_argument("--keep-temp", action="store_true",
                               help="Keep the per-run temporary directory and print its path")
verify_run_parser.add_argument("--json", dest="as_json", action="store_true", help="Machine-readable output")

verify_status_parser = verify_subparsers.add_parser(
    "status",
    help="Summarise the verify records against the current tree. Exit 0 pass / "
         "1 not verified / 2 cannot start / 3 unmeasured, composed 2 > 1 > 3 > 0")
verify_status_parser.add_argument("screens", nargs="*", metavar="SCREEN")
verify_status_parser.add_argument("--platform", action="append", choices=["web", "android", "ios"])
verify_status_parser.add_argument("--json", dest="as_json", action="store_true", help="Machine-readable output")
```

`verify mutate` のパーサーは L2 が同じ `verify_subparsers` に足す。`verify clean` のパーサーとハンドラーは、§20 の試作 P1 が不合格のときだけ足す（§2.6）。

振り分け（`CLI:3825` の `return 0`、つまり `contracts` の節の最後の行の直後）:

```python
elif args.command == "verify":
    if getattr(args, "verify_action", None) == "run":
        return cmd_verify_run(args)
    if getattr(args, "verify_action", None) == "status":
        return cmd_verify_status(args)
    verify_parser.print_help()
    return 0
```

ハンドラー（`cmd_contracts_coverage`、`CLI:1822` の直後に置く）:

```python
def cmd_verify_run(args):
    """Handle 'verify run' — run the generated tests natively and record them."""
    from .verify.run import run_verify, format_text, to_json
    summary = run_verify(Path.cwd(), screens=args.screens, platforms=args.platform,
                         coverage=not args.no_coverage, timeout=args.timeout,
                         lock_wait=args.lock_wait, keep_temp=args.keep_temp,
                         progress=None if args.as_json else print)
    if args.as_json:
        print(json.dumps(to_json(summary), indent=2, ensure_ascii=False))
    else:
        for line in format_text(summary):
            print(line)
    return summary.exit


def cmd_verify_status(args):
    """Handle 'verify status' — the records against the current tree."""
    from .verify.status import read_status, format_text, to_json
    status = read_status(Path.cwd(), screens=args.screens, platforms=args.platform)
    if args.as_json:
        print(json.dumps(to_json(status), indent=2, ensure_ascii=False))
    else:
        for line in format_text(status):
            print(line)
    return status.exit
```

`run_verify` は例外を外に出さない。始められない理由はすべて組ごとの `cannot_start` にして `summary` に入れる。app 全体が始められないとき（`jui.config.json` が無い・読めない、`spec_directory` が無い、記録の置き場所が決まらない・作れない、§2.3 の「実行するものが無い」）は、`summary.platforms` を空にし、`summary.error` に理由、`summary.exit = 2`。そのとき `run_verify` は標準エラーに `verify run: cannot start — <理由>` を 1 行出し（`--json` でも出す）、`format_text` は `verify run: exit 2` の 1 行だけを返す。

### 2.5 `verify run` の出力

**テキスト**（`--json` なし）。行の形は次のとおりで、試験はこの形を見る。どの行をだれが出すか:

- `progress`（= `print`。標準出力）: 下の 1（実行の始めに 1 度）と、組ごとの 2〜5 と注記の行（1 組終わるごとに出す）、§2.3 の `[<platform>] not configured …` の行。
- `format_text` の返り値（標準出力）: プラットフォームごとの `exit` の行（プラットフォームの順にまとめて）と、最後の `verify run: exit <n>`（下の 7）。
- 標準エラー（`--json` のときも出す）: 下の 6、`missing unit` の理由の行（下の 3 の後の段落）、§9.4 の `verify: inputs changed during the run: <path>`、§16 の掃除と `--keep-temp` の行。
- `--json` のときは `progress` が `None` で、標準出力には JSON だけが出る。

```
verify run: store <記録のディレクトリの絶対パス>
[web] register: tests 4/5 passed, 1 failed, 0 missing; unit 2/2 passed, 0 failed, 0 missing; unexecuted unmeasured (not every test passed (1 failed, 0 missing)); hash 25e9879; failed
[web] register:   failed onSubmit branch 4: AssertionError: expected 'Register' to be 'Login'
[web] register: wrote register.web.run.json
[web] exit 1 (failed)
verify run: exit 1
```

全部成功した組の行は、たとえば `[web] register: tests 5/5 passed, 0 failed, 0 missing; unit 2/2 passed, 0 failed, 0 missing; unexecuted 1 (+2 suppressed); hash 25e9879; pass`。

1. 1 行目は `verify run: store <dir>`。
2. 組ごとの行: `[<platform>] <screen>: tests <passed>/<expected> passed, <failed> failed, <missing> missing; unit <passed>/<expected> passed, <failed> failed, <missing> missing; <U>; hash <入力ハッシュの先頭 7 桁>; <判定名>`。
   - `<failed>` は結果が `failed` の件数（`skipped` は数えない）。`<missing>` は期待したのに結果が無い件数。
   - `<U>` は、計測できたとき `unexecuted <抑制されていない件数> (+<抑制された件数> suppressed)`、できなかったとき `unexecuted unmeasured (<理由>)`。
3. 結果が `passed` でない行・ケースを 1 件 1 行で続ける（行頭に空白 2 つ）:
   `failed <method> branch <n>[ also <s>]: <失敗メッセージの 1 行目、200 文字まで>` ／ `missing <method> branch <n>[ also <s>]` ／ `failed unit <target> <case>: <…>` ／ `missing unit <target> <case>`。
   `missing unit` の行を出したケースごとに、**標準エラー**に理由を 1 行: `verify run: [<platform>] <screen>: missing unit <target> <case> — <理由>`（理由は §7.3 の `why_missing` か、§7.3 の 3 の文）。記録の `unit` には理由を書かない（01 の形で `failure` は `null`）。
4. 記録を書いたら `[<platform>] <screen>: wrote <ファイル名>`。記録を書かずに終わった組（`unmeasured` で §9.4 に当たった）は 2 の行の `hash <7 桁>` を `hash -` にし、4 の行は出さない。
5. 対象でない組は `[<platform>] <screen>: not applicable (<理由>)`。プラットフォームの組が全部対象でないときは、その代わりに `[<platform>] not applicable` の 1 行（§2.3）。
6. 始められない組は**標準エラー**に `verify run: [<platform>] <screen>: cannot start — <理由>`。
7. プラットフォームごとの最後に `[<platform>] exit <n> (<判定名>)`、全体の最後に `verify run: exit <n>`。

注記（JSON の `notes` の各文）は、その組の 2〜4 の行の後に 1 件 1 行で `[<platform>] <screen>:   note <文>` と出す（行頭に空白 2 つ、`note` の後に空白 1 つ）。

**JSON**（`--json`）:

```jsonc
{
  "format": "jsonui-verify-run-summary", "version": 1,
  "store": "<記録のディレクトリの絶対パス>", "storeKey": "<16 桁>",
  "error": null,                        // app 全体が始められないときだけ文字列
  "platforms": [
    { "platform": "web", "exit": 1, "verdict": "failed",
      "screens": [
        { "screen": "register", "exit": 1, "verdict": "failed",
          "record": "<書いたファイルの絶対パス。書かなかったら null>",
          "hash": "<inputs.hash。書かなかったら null>",
          "tests": { "expected": 5, "passed": 4, "failed": 1, "skipped": 0, "missing": 0 },
          "unit":  { "expected": 2, "passed": 2, "failed": 0, "skipped": 0, "missing": 0 },
          "unexecuted": { "measured": false, "count": 0, "suppressed": 0, "reason": "not every test passed (1 failed, 0 missing)" },
          "unitMissing": [],            // missing のケースごとに {"target", "case", "reason"}（理由は §7.3）
          "scopeMeasured": true, "responsesMeasured": true,
          "durationMs": 3210,
          "notes": [ "…" ] }            // 警告・理由の文。順番は発生順
      ] }
  ],
  "exit": 1
}
```

`failed` と `skipped` は別に数える（テキストの `failed` には `skipped` を足さない。`skipped` は §2.3 の 3 の理由になる）。

### 2.6 `verify clean`（§20 の試作 P1 が不合格のときだけ足す）

P1 が合格なら、このサブコマンドは作らない（DerivedData は実行ごとの一時ディレクトリに置き、終わったら消すので、消すものが無い）。不合格のときは、iOS の DerivedData を `~/Library/Caches/jsonui-test/verify/<store key>/DerivedData` に保持する（§6.5）ので、それを消す口を足す。

```
jsonui-test verify clean [--all] [--json]
```

```python
verify_clean_parser = verify_subparsers.add_parser(
    "clean",
    help="Remove the iOS DerivedData verify run keeps for this app "
         "(~/Library/Caches/jsonui-test/verify/<store key>). Records are kept")
verify_clean_parser.add_argument("--all", action="store_true",
                                 help="Remove the kept DerivedData of every app, not only this one")
verify_clean_parser.add_argument("--json", dest="as_json", action="store_true", help="Machine-readable output")
```

振り分けに `if getattr(args, "verify_action", None) == "clean": return cmd_verify_clean(args)` を足し、本体は `verify/clean.py` の `clean(app_dir, all_apps) -> CleanResult`。

- 基点: `CACHE_BASE = Path.home() / "Library" / "Caches" / "jsonui-test" / "verify"`。環境変数 `JSONUI_TEST_VERIFY_CACHE_DIR` が絶対パスならそれ（試験はこれで一時の場所を指す）。
- 消すもの: `--all` なしは `CACHE_BASE / <store key>` の下の `DerivedData/` だけ（store key は `locate_store(Path.cwd()).key`。置き場所が決まらなければ終了コード 2、文は 01 の §1.5）。`--all` は `CACHE_BASE` の直下の 16 桁の 16 進の名前のディレクトリそれぞれの `DerivedData/`。記録（`<base>/<store key>/`）、ロック、`_ios-packages` は消さない。
- 消す前に、iOS のツリーのロック（§15.2。`--all` なら `_locks/` の `tree-*-ios.lock` の全部）を待たずに 1 度だけ試す（`LOCK_EX | LOCK_NB`）。取れなければ消さず、`verify clean: another verify holds <ファイル名> (pid <pid>)`、終了コード 2。
- 出力: 消したディレクトリごとに `verify clean: removed <絶対パス> (<MiB> MiB)`。無ければ `verify clean: nothing to remove`。最後に `verify clean: exit <n>`。`--json` は `{"format": "jsonui-verify-clean", "version": 1, "removed": [{"path", "bytes"}], "exit": n}`。
- 終了コード: 0（消した、または消すものが無い）、2（置き場所が決まらない、ロックが取れない、消せなかったディレクトリがある。消せなかったものは `verify clean: could not remove <path>: <理由>`）。

---

## 3. 設定（`jui.config.json` の `test.verify`）

### 3.1 キー

最上位の `verify` は既存の `jui verify` が読んでいる（`external`・`requireSpecPerScreen`）ので使わない。`jsonui-test` が読む最上位のキーは `mock` と `test`（`jsonui-cli: shared/core/config_keys.py` の `_TEST`）なので、**`test.verify`** の下に置く。最上位のキーは増えないので `config_keys.py` は変えない。

`test.verify` は、プラットフォーム名をキーにしたオブジェクト。パスの基準は列「基準」のとおり（**app** = app のディレクトリ、**cwd** = そのプラットフォームの作業ディレクトリ）。

**共通（3 プラットフォームとも）**

| キー | 型 | 既定 | 基準 | 意味 |
|---|---|---|---|---|
| `cwd` | 文字列 | `platforms.<p>.root`。`platforms` が配列、または `root` が無ければ `"."` | app | ネイティブのコマンドを実行するディレクトリ（web: `package.json` のある所、Android: `gradlew` のある所、iOS: プロジェクトのある所） |
| `generatedDir` | 文字列 | web `tests/unit/generated`、Android `app/src/test/java`、iOS `Tests/Generated`（既存の `_branch_dirs` の既定と同じ） | app | 生成済みの分岐テストとランタイムの置き場所。`generate branch-tests --out-dir` と同じ値 |
| `harnessDir` | 文字列 | web `tests/unit/branch-harness`、Android・iOS は `generatedDir` と同じ値 | app | ハーネスの置き場所。`--harness-dir` と同じ値 |
| `conditionControls` | 真偽 | `false` | — | `--condition-controls` を付けて生成しているなら `true` |
| `sourceRoots` | 文字列の配列 | web `["src"]`、Android `["<module>/src/main/java", "<module>/src/main/kotlin"]`（あるものだけ）、iOS `["."]` | cwd | 実装ファイルを探す・絞るディレクトリ |
| `timeoutSec` | 整数（1 以上） | web `600`、Android `1800`、iOS `3600` | — | ネイティブのコマンド 1 回の制限時間 |
| `methodExtents` | オブジェクト `{ "<screen>": { "<契約のキー>": "<メンバー関数名>" } }` | `{}` | — | 契約のキーが関数名でないとき（§11.4）の対応。Android・iOS で使う |

**web だけ**

| キー | 型 | 既定 | 基準 | 意味 |
|---|---|---|---|---|
| `vitestArgs` | 文字列の配列 | `[]` | — | vitest の追加引数。argv の最後に足す |
| `coverageInclude` | 文字列の配列 | `["src/**/*.ts", "src/**/*.tsx"]` | cwd | カバレッジに含めるソースの glob。`--coverage.include` に 1 つずつ渡す |

**Android だけ**

| キー | 型 | 既定 | 基準 | 意味 |
|---|---|---|---|---|
| `task` | 文字列。**必須** | なし | — | 単体テストの Gradle タスクのパス。例 `:app:testDevDebugUnitTest`。正規表現 `^(?::[A-Za-z0-9_.\-]+)*:test[A-Za-z0-9]*UnitTest$` |
| `package` | 文字列。**必須** | なし | — | 生成テストの Kotlin パッケージ。`--package` と同じ値 |
| `resultsDir` | 文字列 | `<module>/build/test-results/<taskName>` | cwd | `TEST-*.xml` の置き場所 |
| `jacoco.exec` | 文字列 | `<module>/build/outputs/unit_test_code_coverage/<variant>UnitTest/<taskName>.exec` | cwd | JaCoCo の実行データ |
| `jacoco.classDirs` | 文字列の配列 | `["<module>/build/tmp/kotlin-classes/<variant>", "<module>/build/intermediates/javac/<variant>/compile<Variant>JavaWithJavac/classes"]` | cwd | JaCoCo が読む class のディレクトリ（無いフォルダは読み飛ばされる）。クラスを書き換えるプラグイン（ASM の変換）を使うプロジェクトは、変換の後の場所（例 `<module>/build/intermediates/classes/<variant>/transform<Variant>ClassesWithAsm/dirs`）を書く（§6.4） |
| `jacoco.reportTask` | 文字列 | なし | — | §20 の試作 A3 が不合格のときだけ読む: プロジェクト自身の JaCoCo レポートのタスク |
| `jacoco.reportXml` | 文字列 | なし | cwd | 同上: そのタスクが書く XML |
| `gradleArgs` | 文字列の配列 | `[]` | — | `./gradlew` の直後に足す引数。`verify run` は `--no-daemon` を付けない（§6.4） |

`task` から決まる値: `:app:testDevDebugUnitTest` なら `projectPath = ":app"`、`<module> = "app"`（`projectPath` の `:` を `/` に替え、先頭の `/` を除く。空なら `"."`）、ルートのプロジェクトのタスク（`:testDebugUnitTest`）なら `projectPath = ":"`・`<module> = "."`、`<taskName> = "testDevDebugUnitTest"`、`<Variant> = "DevDebug"`（`taskName` から先頭の `test` と末尾の `UnitTest` を除く）、`<variant> = "devDebug"`（`<Variant>` の先頭 1 文字を小文字に）。

**iOS だけ**

| キー | 型 | 既定 | 基準 | 意味 |
|---|---|---|---|---|
| `project` | 文字列 | なし | cwd | `.xcodeproj`。`workspace` と同時には書けない。どちらも無ければ Swift パッケージとして `-scheme` だけで実行する |
| `workspace` | 文字列 | なし | cwd | `.xcworkspace` |
| `scheme` | 文字列。**必須** | なし | — | スキーム |
| `testTarget` | 文字列。**必須** | なし | — | 単体テストのバンドルのターゲット名（`-only-testing:` の先頭） |
| `module` | 文字列。**必須** | なし | — | `@testable import` するモジュール。`--module` と同じ値 |
| `destination` | オブジェクト。**必須** | なし | — | `{ "udid": "<UDID>" }` か `{ "name": "<シミュレーターの名前>" }` のどちらか 1 つ。環境変数 `JSONUI_TEST_VERIFY_IOS_UDID` があればそれを優先する（UDID は機械ごとに違うため） |
| `xcodebuildArgs` | 文字列の配列 | `[]` | — | xcodebuild の追加引数。argv の最後に足す |
| `clonedPackagesDir` | 文字列 | `<base>/<store key>/_ios-packages` | — | `-clonedSourcePackagesDirPath` に渡すディレクトリ（§6.5）。絶対パスか、`~` で始まるパスだけを受け付け、それ以外は設定の誤り（`test.verify.ios.clonedPackagesDir: expected an absolute path or a path starting with ~`）。`~` は `os.path.expanduser` で展開してから渡す。iOS の `cwd` からの相対にしない（プロジェクトの中にパッケージが写されてしまう） |

単体テスト（unitContracts）の場所は既存のキーをそのまま使う: `platforms.<p>.root` と `platforms.<p>.unitTestsDir`（文字列か配列。`UC:1391` `_test_roots` が読む）。`platforms.android.testPackage`・`platforms.ios.testModule` は単体テストの雛形の生成（`UC:2627`）が読むキーで、`verify` は読まない。モックは `mock.mockDir`（既定 `tests/mocks`）、OpenAPI は `mock.swagger`。

**予約のキー `mutate`**: `test.verify.mutate` は `verify mutate`（L2）の設定の置き場所（章 07）。この章の読み込みは、値がオブジェクトであることだけを確かめて中身は読まない（中身の検査は L2）。

### 3.2 検査（`verify.config.load`）

```python
@dataclass(frozen=True)
class PlatformConfig:
    platform: str
    cwd: Path                 # 絶対パス
    generated_dir: str        # app からの相対（生成器に渡す値そのまま）
    harness_dir: str
    condition_controls: bool
    source_roots: tuple[Path, ...]   # 絶対パス、存在するものだけ
    timeout_sec: int
    method_extents: dict      # screen -> {契約のキー: 関数名}
    raw: dict                 # プラットフォーム固有のキー（検査済み、既定を入れた後）

def load(app_dir: Path, platform: str) -> PlatformConfig
    """Raises VerifyConfigError(message) — 呼び出し側が cannot_start にする。
    test.verify.<platform> が無いときは VerifyNotConfigured(platform)。"""
```

手順:

1. `(app_dir / "jui.config.json").is_file()` が偽なら `VerifyConfigError("no jui.config.json in <app_dir>")`。真なら、そのファイルを UTF-8 で `json.load` する。読めなければ `VerifyConfigError("jui.config.json is not valid JSON: <例外の文>")`、最上位がオブジェクトでなければ `VerifyConfigError("jui.config.json must be an object")`。`load_project_config`（`BT:63`）は使わない（壊れた JSON を `{}` にし、`jsonui-test.config.json` も読むため）。`verify` は `jsonui-test.config.json` を読まない（app のディレクトリは `jui.config.json` で決まる。§0）。この 1 の検査は app 全体の `cannot_start` で、`run_verify`・`read_status` はプラットフォームより先に 1 度だけ行う。
2. `test` がオブジェクトでない、`test.verify` がオブジェクトでない → `VerifyConfigError("test.verify must be an object")`。`test.verify` が無い、またはそのプラットフォームのキーが無い → `VerifyNotConfigured`。
3. `test.verify` のキーが `web`・`android`・`ios`・`mutate`（予約。§3.1）と `_` で始まるキー（メモ）以外 → `VerifyConfigError("test.verify.<key>: no such platform (web, android, ios)")`。`mutate` がオブジェクトでなければ `VerifyConfigError("test.verify.mutate: expected object")`。
4. プラットフォームのオブジェクトの中に、§3.1 の表に無いキー（`_` で始まるものを除く）があれば `VerifyConfigError("test.verify.<p>.<key>: unknown key")`。誤字のキーは黙って無視しない。`jacoco` の中も同じ。
5. 型を表のとおり確かめる。違えば `VerifyConfigError("test.verify.<p>.<key>: expected <型>")`。空文字列・空の必須配列も誤り。
6. 必須のキーが無ければ `VerifyConfigError("test.verify.<p>.<key> is required")`。
7. iOS: `project` と `workspace` の両方がある → 誤り。`destination` のキーが `udid`・`name` のちょうど 1 つでない → 誤り。
8. パスを解決する。`cwd` が存在しない → `VerifyConfigError("test.verify.<p>.cwd: <path> does not exist")`。`generatedDir`・`harnessDir` が絶対パス、または `..` で app の外に出る → 誤り。web では `generatedDir` が `cwd` の下に無ければ `VerifyConfigError("test.verify.web.generatedDir: <path> is not under cwd <cwd> (it is relative to the app directory, like --out-dir)")`（vitest のファイルの絞り込みは `cwd` からの相対パスで行うため。`cwd` が `"."` でない app では、既定のままでは通らないので必ず書く）。
9. `sourceRoots` は存在するものだけ残す。1 つも残らなければ `VerifyConfigError("test.verify.<p>.sourceRoots: none of <…> exists")`。

道具があるか（node、vitest、`gradlew`、xcodebuild）は実行の直前に確かめる（§6）。

### 3.3 3 プラットフォームの例（全部のキー）

```jsonc
{
  "spec_directory": "docs/screens/json",
  "platforms": {
    "web":     { "root": "web",     "unitTestsDir": "tests/unit/contracts" },
    "android": { "root": "android", "unitTestsDir": "app/src/test/java/com/example/signup/unittests",
                 "testPackage": "com.example.signup.unittests" },
    "ios":     { "root": "ios",     "unitTestsDir": "SignupTests/UnitTests", "testModule": "signup_dev" }
  },
  "mock": { "mockDir": "tests/mocks", "swagger": ["docs/api/openapi.json"] },
  "test": {
    "verify": {
      "web": {
        "cwd": "web",
        "generatedDir": "web/tests/unit/generated",
        "harnessDir": "web/tests/unit/branch-harness",
        "conditionControls": false,
        "sourceRoots": ["src"],
        "coverageInclude": ["src/**/*.ts", "src/**/*.tsx"],
        "vitestArgs": [],
        "timeoutSec": 600
      },
      "android": {
        "cwd": "android",
        "task": ":app:testDevDebugUnitTest",
        "generatedDir": "android/app/src/test/java",
        "harnessDir": "android/app/src/test/java",
        "package": "com.example.signup.branchtests",
        "conditionControls": false,
        "sourceRoots": ["app/src/main/java"],
        "resultsDir": "app/build/test-results/testDevDebugUnitTest",
        "jacoco": {
          "exec": "app/build/outputs/unit_test_code_coverage/devDebugUnitTest/testDevDebugUnitTest.exec",
          "classDirs": ["app/build/intermediates/classes/devDebug/transformDevDebugClassesWithAsm/dirs"]
        },
        "gradleArgs": [],
        "methodExtents": { "register": { "onRetryTap": "retry" } },
        "timeoutSec": 1800
      },
      "ios": {
        "cwd": "ios",
        "project": "Signup.xcodeproj",
        "scheme": "Signup-dev",
        "testTarget": "SignupTests",
        "module": "signup_dev",
        "destination": { "name": "iPhone 17 (signup verify)" },
        "generatedDir": "ios/SignupTests/BranchTests",
        "harnessDir": "ios/SignupTests/BranchTests",
        "conditionControls": false,
        "sourceRoots": ["Signup"],
        "xcodebuildArgs": [],
        "methodExtents": {},
        "timeoutSec": 3600
      }
    }
  }
}
```

### 3.4 既存の `generate branch-tests` のフラグとの関係

`generatedDir`・`harnessDir`・`package`・`module`・`conditionControls` は、いまフラグとシェルスクリプトにしかない値（`--out-dir`・`--harness-dir`・`--package`・`--module`・`--condition-controls`）と**同じ意味・同じ基準**。二重に持つとずれるので、`generate branch-tests` も設定を読むようにする。順番は **フラグ → `test.verify.<platform>` → 既定**。設定に `test.verify` が無いプロジェクトでは、いまと 1 つも変わらない。

変更は 4 か所（§1.2 の表の `CLI:3503`・`3507`、`CLI:2230`、`CLI:2257`、`CLI:2138`）。

1. `CLI:3503`・`CLI:3507`: `default="tests/unit/generated"` と `default="tests/unit/branch-harness"` を `default=None` にする。help の文は変えない。
2. `CLI:2230` `_branch_dirs(args)` を次に置き換える。既定の表は `verify/config.py` に置く（`cli.py` に置くと、`config.py` から `cli.py` を import することになり循環する）。

   ```python
   # verify/config.py
   _BRANCH_DIR_DEFAULTS = {
       "web": ("tests/unit/generated", "tests/unit/branch-harness"),
       "android": ("app/src/test/java", "app/src/test/java"),
       "ios": ("Tests/Generated", "Tests/Generated"),
   }

   # cli.py
   def _branch_dirs(args):
       from .verify.config import branch_layout
       layout = branch_layout(Path.cwd(), args.platform)       # 設定が無ければ既定だけの値
       out_dir, harness_dir = args.out_dir, args.harness_dir
       if args.platform != "web":
           # 以前の既定の文字列を明示したものは「指定なし」と同じに扱う（以前の振る舞いを保つ）
           if out_dir == "tests/unit/generated":
               out_dir = None
           if harness_dir == "tests/unit/branch-harness":
               harness_dir = None
       return out_dir or layout.generated_dir, harness_dir or layout.harness_dir
   ```

   `branch_layout(app_dir, platform)` は `BranchLayout`（§1.3。凍結した dataclass で、欄は `generated_dir`・`harness_dir`・`package`・`module`・`condition_controls` の 5 つ）を返し、例外を出さない（`verify` 用の厳しい検査は `load` の仕事）。既定に落ちる単位は値 1 つずつ: `jui.config.json` が無い・JSON として読めない・最上位がオブジェクトでない、`test`・`test.verify`・`test.verify.<platform>` がオブジェクトでない、のどれかなら 5 つとも既定。そうでなければ、キーごとに、無いか型が違う（`generatedDir`・`harnessDir`・`package`・`module` は空でない文字列、`conditionControls` は真偽）ものだけ既定。既定は `generated_dir`・`harness_dir` が `_BRANCH_DIR_DEFAULTS` の値、`package`・`module` が `None`、`condition_controls` が `False`。設定に `generatedDir` があり `harnessDir` が無いとき、Android・iOS の `harness_dir` は `generatedDir` の値、web は `tests/unit/branch-harness`。
3. `CLI:2257` `_generate_one_branch_test`: `generate_branch_tests(...)` に渡す 3 つの値を次にする。

   ```python
   layout = branch_layout(Path.cwd(), args.platform)
   package=args.package or layout.package,
   module=args.module or layout.module,
   condition_controls=getattr(args, "condition_controls", False) or layout.condition_controls,
   ```

4. `CLI:2138` `_orphans`: `orphaned_screen_tests(…)` に渡している `args.package` を `args.package or branch_layout(Path.cwd(), args.platform).package` にする。

`verify run`・`verify status` はフラグを持たず、設定だけを読む。したがって、設定の値と、プロジェクトのスクリプトが渡しているフラグが食い違うと、§5.3 の確認で「生成ファイルが無い」になり、始められない（メッセージにキーの名前を出す）。スクリプトからフラグを消して設定に寄せるのが正しい直し方で、L4（手順書）にそう書く。

---

## 4. 対象（画面とプラットフォーム）

### 4.1 画面

1. `discover_branch_screens(app_dir)`（`BT:390`）で `(declaring, scanned, problems)` を得る。`scanned` に画面 ID `_app` があれば（`_app.spec.json` という spec がある）、app 全体の `cannot_start`: `a screen named '_app' cannot be verified — the name is reserved for the app contracts records`（01 の §2.1。記録の名前が app contracts spec の記録と重なるため）。`BranchTestGenerationError` は app 全体の `cannot_start`。`problems` が空でなければ、その各行を標準エラーに出し、app 全体の `cannot_start`（読めなかった spec があるのに「全部」と言わない。`cmd_generate_branch_tests` の `CLI:1984` と同じ扱い）。
2. `check_unit_contracts(app_dir)`（`UC:1835`）で単体テストの宣言と実装の対応を得る（§5.4）。`UnitContractError` は app 全体の `cannot_start`。`report.unreadable_files` が空でなければ、app 全体の `cannot_start`: `<n> spec(s) could not be read: <パス…>`。そのほかの `report.problems` は標準エラーに 1 行ずつ出して続ける（宣言の誤りは `generate unit-stubs --check` の仕事）。
3. 画面の集合 `ALL` = `declaring` ∪ { `case.screen`（空でないもの） for `case` in `report.cases` }。app contracts spec のケース（`case.app` が空でないもの）が 1 件でもあれば `_app` を足す。
4. `ALL` が空なら app 全体の `cannot_start`: `no screen declares branchContracts or unitContracts (<n> spec(s) scanned)`。`SCREEN` を省略したら `ALL` を昇順に（`_app` は最後）。指定したら、その順（同じ名前が 2 度あれば 1 度にする）。`ALL` に無い名前は、その画面の全プラットフォームを `cannot_start` にする: 理由は、spec が無ければ `no screen '<name>' under <spec_directory>`、sub spec なら `'<name>' is a sub-spec of '<parent>' — run '<parent>'`、あるが宣言が無ければ `'<name>' declares neither branchContracts nor unitContracts`。見分け方: `f = resolve_spec_path(name, app_dir, None)`（`BT:360`）。`f.exists()` が偽なら 1 つ目。`parent = _parent_of_sub_spec(f, app_dir)`（`BT:271`）が `None` でなければ 2 つ目で、`<parent>` は `_screen_of(parent)`（`BT:356`）。どちらでもなければ 3 つ目。

### 4.2 プラットフォーム

1. 設定の `platforms`（`config.project_platforms`。`_project_platforms`、`CLI:2510` と同じ読み方: オブジェクトならキー、配列ならその要素）を `project_platforms` とする。無い（`None`）ときは、`--platform` が無ければ app 全体の `cannot_start`: `jui.config.json declares no platforms — name one with --platform`。`--platform` があれば `project_platforms = --platform の集合` として続ける。
2. 選ぶプラットフォームは、`--platform` があればその集合、無ければ `project_platforms`。順番は `ALL_PLATFORMS`（`BT:1439`）の順（web → android → ios）。設定の `platforms` があり、`--platform` で名指ししたプラットフォームがそこに無ければ、そのプラットフォームの全部の組を `not_applicable`（理由 `the project does not declare <platform>`）にする。
3. 画面ごとの有効なプラットフォームは `effective_platforms(project_platforms, declarations.platforms)`（`BT:1442`）。`declarations` は、どの画面でも `parse_declarations(_load_spec(resolve_spec_path(screen, app_dir, None)))`（`contract_declarations.py:192`、`BT:213`。設定の `test.verify` を読まずに決まるので、§4.3 の設定の読み込みより先に組の対象かどうかが分かる。`bind_screen` の中でも同じ値になる。`_load_spec` の `SpecTextsError` は、その画面の全部の組の `cannot_start`、理由は例外の文）。選んだプラットフォームがそこに無い組は `not_applicable`（理由 `the screen is not declared for <platform>`）。`_app` は `project_platforms` の全部が有効。
4. `check_unit_contracts` と `expected_units` には `project_platforms` を明示して渡す（`check_unit_contracts(app_dir, project_platforms=project_platforms)`。既定の `sorted(roots)` にしない。§4.1 の 2 の呼び出しもこの形）。

### 4.3 実行の順番

外側がプラットフォーム、内側が画面。§4.1・§4.2 で対象の組を決めた後、対象の組が 1 つ以上あるプラットフォームごとに、最初の画面より先に `config.load(app_dir, platform)` を 1 度だけ呼び（対象の組の無いプラットフォームでは呼ばない）（`VerifyNotConfigured`・`VerifyConfigError` の扱いは §2.3）、1 回だけロックを取り（§15）、iOS では DerivedData を画面の間で使い回す（§6.5）。**カバレッジは画面ごとに分けるので、ネイティブのコマンドは画面ごとに 1 回**実行する（複数の画面を 1 回にまとめると、ほかの画面のテストが通した分岐先が「実行された」になる）。

1 組の手順（`verify.run._run_one`）:

1. 期待するテストの一覧を作る（§5.1・§5.2）。束縛エラーは `cannot_start`。
2. 生成ファイルが最新か確かめる（§5.3）。最新でなければ `cannot_start`。
3. 単体テストの期待を作る（§5.4）。
4. 分岐テストも単体テストのケースも 0 件なら `not_applicable`（理由 `no test on <platform>`）。
5. 先に分かる入力ファイル（spec・生成テスト・ランタイム・ハーネス・単体テスト・モック）と OpenAPI の文書（§13.2）の sha256 を取り、ソースルートの `stat` を控える（§9.1・§9.4 の 1）。
6. ネイティブのコマンドを実行する（§6）。**実行の直前に毎回**（Android の `--rerun` を外した再実行（§6.4）の前も）、その組の出力ディレクトリ `<run>/<platform>/<screen>/` の中の、実行が書く出力を消す: `vitest.json`・`coverage/`・`jacoco.xml`・`jacoco-unavailable.txt`・`result.xcresult`・`tests.json`・`coverage.json`・`stdout.log`・`stderr.log`（`gradle-config.json` は残す）。あわせて iOS は `<DerivedData>/Build/ProfileData` を消し（§6.5 の 4）、Android は §6.4 の手順 3 の古い出力を消す。前の試みの出力を読むことは無い。
7. 結果を読む（§7）。カバレッジを読む（§8）。
8. 実装ファイルを決め（§9.2・§9.3）、入力の sha256 を取り直し、実行中に変わっていないか確かめる（§9.4）。
9. `scope`（§10）、`extents`（§11）、`unexecuted`（§12）、`responses`（§13）を作る。
10. 記録を書く（§14）。判定を決める（§2.3）。

---

## 5. 期待するテストの一覧

### 5.1 `bind_screen`（生成器と同じコードを使う）

「spec を読んで、そのプラットフォームの行の並びを作る」所までを、生成と検証で同じ関数にする。`generate_branch_tests`（`BT:6591`）の `BT:6615`〜`6616`（関数の中の `from .contract_declarations import (arranged_conditions, check_condition_uses, parse_declarations)`）と、`BT:6618`（`spec_file = resolve_spec_path(…)`）から `BT:6694`（`overlaps = […]`）までを、そのまま新しい関数 `bind_screen`（`branch_tests.py` の中、`generate_branch_tests` の直前）に移す。`generate_branch_tests` の残りの部分がその import の名前を使うなら、同じ import の文を `generate_branch_tests` にも残す。

```python
@dataclass
class BoundScreen:
    screen: str
    spec_file: Path
    spec: dict                       # 親と sub を合成した後
    declarations: object             # contract_declarations.Declarations
    applicable: bool                 # False: platform が effective_platforms に無い
    app_rules: "AppRules | None" = None
    routes: list = field(default_factory=list)     # list[Route]（side ルートを含む）
    rows: list = field(default_factory=list)       # list[Row]。conditions を入れた後、control の複製を足した後
    overlaps: list = field(default_factory=list)   # list[str]


def bind_screen(
    screen: str, project_root: Path, spec_path: str | None = None,
    mocks_dir: str = "tests/mocks", platform: str = "web",
    package: str | None = None, module: str | None = None,
    config_platforms: list | None = None, app_rules: "AppRules | None" = None,
    condition_controls: bool = False,
) -> BoundScreen:
    """Raises BranchTestGenerationError exactly where generate_branch_tests did."""
```

- 中身は `BT:6615`〜`6694` と同じ文を同じ順番で実行する。違いは 1 つ: `BT:6665`〜`6667` の `if platform not in effective_platforms(…): return _retire_excluded_platform(…)` の `return` を `return BoundScreen(screen, spec_file, spec, declarations, applicable=False)` に替える。
- `generate_branch_tests` は先頭で `bound = bind_screen(screen, project_root, spec_path, mocks_dir, platform, package, module, config_platforms, app_rules, condition_controls)` を呼び、`if not bound.applicable: return _retire_excluded_platform(screen, project_root, out_dir, platform, package, check)`。以降（`BT:6696` から）は、`spec`・`routes`・`rows`・`app_rules`・`overlaps` を `bound` から取るだけで、文は変えない。
- 既存の試験（`test_branch_tests_generator.py`・`test_branch_tests_check.py` ほか）がそのまま通ること、3 プラットフォームの生成結果が 1 バイトも変わらないことが条件。
- `verify` からの呼び出し: `bind_screen(screen, app_dir, None, <mock.mockDir か "tests/mocks">, platform, package=<test.verify.android.package>, module=<test.verify.ios.module>, config_platforms=project_platforms（§4.2）, app_rules=<下の値>, condition_controls=cfg.condition_controls)`。`app_rules` は `_app_rules_for_generation(app_dir)`（`BT:1657`）を 1 回の実行で 1 度だけ読んだもの（`BranchTestGenerationError` は app 全体の `cannot_start`）。`mock.mockDir` は `_load_mock_config(None)`（`CLI:2535`）と同じ読み方。

### 5.2 名前

名前を作る式も 1 か所にする。

```python
def kotlin_test_name(row: "Row") -> str:      # BT:3989-3993 の 5 行
    name = f"{row.method} branch {row.number}"
    if row.also is not None:
        name += f" also {row.also[0]}"
    if row.control_of:
        name += " control"
    return name

def swift_test_name(row: "Row") -> str:       # BT:5212-5216 の 5 行
    name = f"test_{row.method}_branch_{row.number}"
    if row.also is not None:
        name += f"_also_{row.also[0]}"
    if row.control_of:
        name += "_control"
    return name
```

`_render_kotlin_branch`（`BT:3971`）と `_render_swift_branch`（`BT:5193`）は、元の 5 行をこの関数の呼び出しに替える（`method_name` と `row.method` は同じ値）。web の名前は既存の `_row_title(contract, row)`（`BT:2260`）。

`verify/expected.py`:

```python
@dataclass(frozen=True)
class ExpectedTest:
    method: str
    branch: int
    also: str | None
    control: bool
    container: str     # web: "<screen>.<method>" / android: "<package>.<Pascal>BranchesTest" / ios: "<Pascal>BranchesTest"
    name: str          # web: it の題 / android: 関数名（バッククォートなし）/ ios: 関数名（"()" なし）

def expected_tests(bound: BoundScreen, platform: str, package: str | None) -> list[ExpectedTest]
```

手順:

1. `methods = bound.spec["branchContracts"]["methods"]`。`pascal = _pascal(bound.screen)`（`BT:3842`）。
2. `for method_name, contract in methods.items()`（値が辞書でないものは飛ばす）、`for item in _rows_in_order(contract, method_name, bound.rows, platform, GenerationReport(screen=bound.screen))`（`BT:2230`。数えるための `report` は捨てる）:
   - `item[0] != "row"` は飛ばす。`row = item[1]`。
   - web: `container = f"{bound.screen}.{method_name}"`、`name = _row_title(contract, row)`。
   - Android: `container = f"{package}.{pascal}BranchesTest"`、`name = kotlin_test_name(row)`。
   - iOS: `container = f"{pascal}BranchesTest"`、`name = swift_test_name(row)`。
   - `ExpectedTest(row.method, row.number, row.also[0] if row.also else None, bool(row.control_of), container, name)` を足す。
3. 返す順番は生成ファイルの中の順番と同じ。

記録の `expected` は、`control` が偽のものの `{method, branch, also}`。control の複製は失敗しないテストなので、記録の `tests`・`expected` には入れない（結果を読むときに名前で見分けて捨てる。件数だけ `notes` に `control copies not recorded: <n>` と書く）。

branchContracts を宣言していない画面（単体テストだけの画面、`_app`）では `bind_screen` を呼ばない（「宣言が無い」という例外になるため）。期待は空。

### 5.3 生成ファイルが最新であること

spec を変えたのに生成し直していないテストを実行して「最新」と記録してはいけない。実行の前に、既存の比較をそのまま使う。

1. `report = generate_branch_tests(screen, app_dir, out_dir=cfg.generated_dir, harness_dir=cfg.harness_dir, mocks_dir=<mock.mockDir か "tests/mocks">, platform=platform, package=<package>, module=<module>, check=True, config_platforms=project_platforms（§4.2）, app_rules=<1 回読んだもの>, condition_controls=cfg.condition_controls)`。`check=True` は何も書かない（`BT:739` `_Emitter`）。
2. 次のどれかなら、その組は `cannot_start`:
   - `report.drifted` か `report.absent` が空でない → `generated tests are not current (<n> drifted, <m> absent: <先頭 3 つのパス>) — run jsonui-test generate branch-tests <screen> --platform <p>; if the files live elsewhere, set test.verify.<p>.generatedDir / harnessDir / package / module`（パスは app のディレクトリからの相対。drifted を先に、それぞれ昇順）
   - `report.harness_absent` → `the harness <path> is missing`
   - `report.conditions_hook_absent` → `the harness-conditions hook <path> is missing`
3. `report.platform_applicable` が偽（行が全部ほかのプラットフォーム向け）なら分岐テストは 0 本。単体テストのケースがあればそれだけ実行する。
4. `report.test_file`・`report.runtime_file`・`report.harness_file`・`report.conditions_hook_file` を §9 で入力ファイルに使う。

branchContracts の無い画面と `_app` では、この確認をしない（`report` は無く、§9.1 の `generated-test`・`runtime` と、ハーネス・条件フック・補助ファイルは入力に入らない。単体テストのファイルは `unit-test` に入る）。

この確認が通っているので、期待する名前（§5.2）と生成ファイルの中の名前は一致している。それでも `expected` にあって `tests` に無い行が出るのは、実行系が結果を返さなかったとき（コンパイル失敗、途中のクラッシュ、時間切れ）で、ビューアはそれを「テストなし・失敗」に出す。

### 5.4 単体テストの期待

`check_unit_contracts(app_dir, project_platforms=project_platforms)`（`UC:1835`。§4.2 の 4）の結果を使う。どのテストがどの (target, case) の実装かは `_resolve_pairs`（`UC:1777`）が決めているが、いまは結果にファイルしか残らない。置き場所（ファイルと、クラス名か最も外側の describe）も残す。

**変更**: `UnitContractReport`（`UC:964`）に 1 つ足す（`pair_files`、`UC:1026` の直後）。

```python
#: platform -> (target, case) -> [(file, class or outermost describe)] of the
#: tests that implement it — the sites `_resolve_pairs` placed there
pair_sites: dict[str, dict[tuple[str, str], list[tuple[str, str | None]]]] = field(default_factory=dict)
```

`_resolve_pairs` の中で、`placed` に足している 2 か所（`UC:1805`、`UC:1809`）で、同じキーの `sites: dict[tuple[str, str], list[tuple[str, str | None]]]` に `(path, container)` も足す。関数の最後（`UC:1830` の `report.pair_files[platform] = files` の次）で `report.pair_sites[platform] = {pair: sorted(set(v), key=lambda s: (s[0], s[1] or "")) for pair, v in sites.items()}`。ほかの振る舞いは変えない。

`verify/expected.py`:

```python
@dataclass(frozen=True)
class ExpectedUnit:
    target: str
    case: str
    implemented: bool                 # pair_status == PAIR_IMPLEMENTED
    sites: tuple[tuple[str, str | None], ...]   # (絶対パス, クラス名か describe)。implemented でなければ空
    why_missing: str | None           # implemented でないときの理由

def expected_units(report: "UnitContractReport", screen: str, platform: str,
                   project_platforms: list[str]) -> list[ExpectedUnit]
```

1. 対象のケース: `screen == "_app"` なら `case.app != ""`、そうでなければ `case.screen == screen`。さらに `platform in (case.platforms or tuple(project_platforms))`。
2. `report.unscannable` にそのプラットフォームがあれば（`unitTestsDir` が無い・配列の `platforms`・ディレクトリが無い）、全ケースを `implemented=False`、`why_missing = report.unscannable[platform]`。
3. そうでなければ `status = report.pair_status[platform].get((target, case))`。`PAIR_IMPLEMENTED` なら `implemented=True`、`sites = report.pair_sites[platform][(target, case)]`。`PAIR_MISSING` なら `why_missing = "no test implements this case"`。`PAIR_UNATTRIBUTED` なら `why_missing = "tests implement this name but none can be placed in <target>"`。`report.pair_status` にそのプラットフォームが無い、または `get` が `None` なら `implemented=False`、`why_missing = "the case is not declared for <platform>"`。
4. 順番は spec の宣言の順（`report.cases` の順）。同じ (target, case) は 1 回。

---

## 6. 実行

### 6.1 実行ごとの一時ディレクトリ

- 記録の置き場所の基点 `<base>` は章 01 のとおり（`record.verify_base()`。01 の §1.1）: 環境変数 `JSONUI_TEST_VERIFY_DIR` が絶対パスならそれ、そうでなければ `~/.local/state/jsonui-test/verify`。
- 一時ディレクトリは `<base>/_tmp/run-<pid>-<6 桁の 16 進>/`（`verify status` は `status-<pid>-<6 桁の 16 進>/`。権限 0700）。`<base>/<store key>/`（16 桁の 16 進）とは名前が重ならない。ロックは `<base>/_locks/`。作ったら `proc.set_run_dir(<そのパス>)` を 1 度呼ぶ（`capture` の出力の置き場所になる）。
- ディレクトリの作り方: `<base>`・`<base>/_tmp`・`<base>/_locks`・`<base>/<store key>` は、親から 1 段ずつ `os.makedirs(<そのパス>, mode=0o700, exist_ok=True)` で作る（Python の `os.makedirs` は `mode` を末端にしか使わず、途中のディレクトリは umask の既定の権限になるため。01 の §1.1・§2.2 の 4 と同じ）。`new_run_dir` は `<base>` → `<base>/_tmp` → 実行ごとのディレクトリ、`lock`（§15.2）は `<base>` → `<base>/_locks`、§16.2 の記録の置き場所の確認は `<base>` → `<base>/<store key>` の順。すでにあるディレクトリの権限は変えない（`chmod` しない）。`<base>` より上の祖先は既定の権限のままでよい。
- 中身（すべてここに書き、プロジェクトには書かない）:

```
run-<pid>-<token>/
  owner.json                       {"pid": 4242, "startedAt": "2026-12-02T01:13:55Z", "argv": ["jsonui-test", "verify", "run", "register"]}
  capture/<n>.out, <n>.err         補助コマンド（xcrun・git）の出力
  web/<screen>/vitest.json         結果
  web/<screen>/coverage/coverage-final.json
  web/<screen>/stdout.log, stderr.log
  android/verify.init.gradle       init script（§6.4）
  android/<screen>/gradle-config.json, jacoco.xml, jacoco-unavailable.txt, stdout.log, stderr.log
  ios/DerivedData/                 画面の間で使い回す（§6.5。試作 P1 が不合格のときは、ここではなく保持する場所）
  ios/<screen>/result.xcresult, tests.json, coverage.json, stdout.log, stderr.log
```

- 作る前に掃除する（§16.2）。終わったら消す（§16.1）。

### 6.2 プロセスの起動（`verify/proc.py`）

`verify/` の中でプロセスを起動する文は **`run_native` の中の `subprocess.Popen(argv, …)` 1 つだけ**。ほかのモジュール（`record.py` を含む）は `run_native` か `capture` を呼ぶ。シェルは通さない（argv の配列のまま渡すので、空白や引用符を含む引数もそのまま届く）。

```python
@dataclass
class NativeResult:
    argv: list[str]
    exit: int              # 終了コード。時間切れは 124、シグナル N で終わったら 128 + N
    duration_ms: int
    timed_out: bool
    stdout_path: Path
    stderr_path: Path

def run_native(argv: list[str], *, cwd: Path, env: dict[str, str], timeout_sec: int,
               stdout_path: Path, stderr_path: Path) -> NativeResult

def capture(argv: list[str], *, cwd: Path | None = None, timeout_sec: int = 120) -> tuple[int, str, str]
    """run_native で <CAPTURE_DIR>/<n>.out|err（None なら呼び出しごとの一時ディレクトリ）に書かせ、UTF-8（errors="replace"）で読み戻す。"""
```

`capture` の決まり:

- `set_run_dir(path)` は `CAPTURE_DIR = path / "capture"`（0o700 で作る）を入れるだけ（01 の §13.1 の `CAPTURE_DIR`）。`CAPTURE_DIR` があれば `<CAPTURE_DIR>/<n>.out`・`<n>.err` に書かせて読む（消すのは §16 の後始末）。`CAPTURE_DIR` が `None` のとき（`record.locate_store` を単独で呼ぶ試験など）は、呼び出しごとに `tempfile.mkdtemp(prefix="jsonui-verify-capture-")` を作り、`0.out`・`0.err` に書かせて読み、`finally` でそのディレクトリを消す（R が置いた形のまま）。
- `<n>` は、このプロセスの中で `capture` を呼んだ順の通し番号（1 から）。
- 環境変数は `run_native` と同じ規則（下の「環境変数」）。`cwd` が `None` なら今のカレントディレクトリ。
- 返り値は `(終了コード, 標準出力, 標準エラー)`。時間切れは終了コード 124。

`run_native` の手順:

1. `stdout_path`・`stderr_path` をバイナリの書き込みで開く。
2. `proc = subprocess.Popen(argv, cwd=cwd, env=env, stdin=subprocess.DEVNULL, stdout=<1>, stderr=<1>, start_new_session=True)`。`proc` をモジュールの集合 `_LIVE` に入れる。
3. `proc.wait(timeout=timeout_sec)`。
4. `subprocess.TimeoutExpired` なら `_kill_group(proc)`、`timed_out = True`、`exit = 124`。
5. `finally`: `proc.poll() is None` なら `_kill_group(proc)`。`_LIVE` から外す。ファイルを閉じる。
6. `exit` は `proc.returncode`（負なら `128 - returncode`）。

`_kill_group(proc)`: `os.killpg(proc.pid, signal.SIGTERM)` → 最大 10 秒待つ → まだ生きていれば `os.killpg(proc.pid, signal.SIGKILL)` → `proc.wait()`。`ProcessLookupError` は無視する。

環境変数（`child_env(extra)`）は `os.environ` の写しに、`NO_COLOR=1` を足し、`FORCE_COLOR` を除き、`extra` を重ねたもの。プラットフォームごとの `extra` は各節に書く。

道具を探すときは、`runners.py` の先頭で `which = shutil.which` と定義し、以下この `which` を使う（試験で `runners.which` を差し替えるため。以下の `shutil.which(…)` はこの `which(…)` のこと）。

### 6.3 web（vitest）

**前提の確認**（だめなら、その組は `cannot_start`）

1. `node = shutil.which("node")`。無ければ `node is not on PATH`。
2. vitest の入口: `cwd` から親へたどり、最初に見つかる `node_modules/vitest/package.json` を読む。無ければ `vitest is not installed under <cwd> — run npm ci`。入口のファイルは、その `bin`（文字列ならその値、オブジェクトなら `bin["vitest"]`）を package のディレクトリから解決したもの。`npx` は使わない（無いときにネットワークへ取りに行くため）。
3. カバレッジのパッケージ: 同じたどり方で `node_modules/@vitest/coverage-v8/package.json`。あって、その `version` が vitest の `version` と同じなら使える。そうでなければ**カバレッジなしで実行**し、理由を `@vitest/coverage-v8 <vitest の version> is not installed under <cwd>`（version が違うときは `@vitest/coverage-v8 is <x> but vitest is <y>`）にする（`cannot_start` にはしない）。
4. 実行するファイル: 分岐テストがあれば `report.test_file`。単体テストは、実装のある `ExpectedUnit` の `sites` のファイル（重複を除く、パスの昇順）。それぞれ `cwd` からの相対パス（POSIX）にする。`..` で始まるもの（vitest のルートの外）は渡さず、そのケースは結果なしにして理由 `the test file is outside the vitest root` を付ける。

**argv**（`cwd` = `cfg.cwd`、`<out>` = `<run>/web/<screen>`）

```
node <vitest の入口> run
  <分岐テストの相対パス> [<単体テストの相対パス> …]
  --reporter=json --outputFile=<out>/vitest.json
  --coverage.enabled=true --coverage.provider=v8 --coverage.reporter=json
  --coverage.reportsDirectory=<out>/coverage
  --coverage.reportOnFailure=true
  --coverage.include=<coverageInclude[0]> [--coverage.include=<coverageInclude[1]> …]
  --coverage.thresholds.lines=0 --coverage.thresholds.statements=0
  --coverage.thresholds.branches=0 --coverage.thresholds.functions=0
  --coverage.thresholds.autoUpdate=false
  <vitestArgs …>
```

- `--coverage.*` の行は、カバレッジを取るときだけ。`--no-coverage` か、手順 3 で使えないときは付けない。
- 位置引数はファイルのパスの部分一致なので、ディレクトリを含む相対パスを渡す。実行後に、結果の `testResults[].name` の集合が渡したファイルと同じか確かめる。ほかのファイルも走っていたら、その結果は捨て、`notes` に `the file filter also matched <path>` を書き、カバレッジは信用しない（`scope.measured = false`、`unexecuted.measured = false`、理由 `other test files ran in the same process`）。
- `--reporter` を明示するので、エージェント向けの簡略レポーターにはならない。
- しきい値を 0 にするのは、1 ファイルだけの実行でプロジェクトのしきい値に落ちるのを避けるため。それでも終了コードは判定に使わない（判定は JSON の結果で行う）。`autoUpdate=false` は、プロジェクトの設定ファイルを vitest に書き換えさせないため。
- `--coverage.reportOnFailure=true` が無いと、失敗したテストがあるときにカバレッジが書かれない。
- 未確認の引数（`reportOnFailure`・`thresholds.autoUpdate`）は §20 の試作 W1 で確かめる。

### 6.4 Android（Gradle）

**前提の確認**

1. `<cwd>/gradlew` があり実行できること。無ければ `cannot_start`: `gradlew not found in <cwd>`。
2. 実行するクラス:
   - 分岐テストがあれば `<package>.<Pascal>BranchesTest`。
   - 単体テストは、実装のある `ExpectedUnit` の `sites` の `(file, container)` ごとに `<そのファイルの package>.<container>`。ファイルの package は、コメントを空白にした本文（`_without_comments(text, nested_blocks=True)`、`UC:645`）で最初に合う `^\s*package\s+([\w.]+)`。`container` が `None`（クラスの外のテスト）のケースは渡せないので、結果なしにして理由 `the test is not inside a class` を付ける。`container` が入れ子のクラス（`_kotlin_tests`（`UC:1684`）がいちばん近いクラスを返すので、外側のクラスの中で宣言されたクラスのこともある）かどうかは、コメントを空白にした本文で、`container` の宣言の `{` を含むブロックの外側に、さらに `class`・`object` の宣言のブロックがあるかで見る。入れ子なら JUnit のクラス名は `Outer$Inner` になり `<package>.<container>` では合わないので、`--tests` の値（argv の 1 要素）を `<package>.*$<container>` にする（Gradle の `--tests` は `*` を受け付け、入れ子のクラスは `$` でつないだ名前で照らす。これで合わない Gradle の版があることは試作 A1 の手順に入れて確かめる）。どの形でも、Gradle が `No tests found for given includes` で止まったら、その実行の結果は §6.4 の「今回の XML」の確認で、XML の無いクラスだけを「結果なし」にする（ほかのクラスの結果は読む）。
3. 古い出力を消す（ビルドの出力だけ。ソースには触らない）: 各クラスの `<resultsDir>/TEST-<fqcn>.xml`、カバレッジを取るなら `<jacoco.exec>`。
4. カバレッジを取るなら、`<run>/android/verify.init.gradle`（下の本文そのまま。1 回の `verify run` で 1 度だけ書く）と `<run>/android/<screen>/gradle-config.json` を書く。

**argv**（`cwd` = `cfg.cwd`）

```
./gradlew <gradleArgs …> --continue --no-build-cache
  --init-script <run>/android/verify.init.gradle
  <task> --rerun --tests <fqcn 1> [--tests <fqcn 2> …]
  <projectPath>:jsonuiVerifyJacocoReport
```

- `--init-script …` と最後の `…:jsonuiVerifyJacocoReport` は、カバレッジを取るときだけ。
- 環境変数に `JSONUI_VERIFY_GRADLE_CONFIG=<run>/android/<screen>/gradle-config.json` を足す。
- `--rerun` は直前のタスク（テスト）を、入力が変わっていなくても必ず実行させる。`--no-build-cache` は、キャッシュから古い結果を戻させない。`--continue` は、テストが失敗してもレポートのタスクまで進ませる。
- 標準エラーに `Unknown command-line option '--rerun'` があれば（古い Gradle）、`--rerun` を外してもう 1 度だけ実行する。手順 3 で出力を消してあるので、タスクは最新扱いにならない。
- **今回の XML であることの確認**: 実行後、各クラスの `TEST-<fqcn>.xml` が存在し、その更新時刻が「コマンドを起動した時刻 − 2 秒」以降であること。満たさないクラスは「結果なし」。
- **デーモン**: `verify run` は Gradle の既定のまま、デーモンを使う（`--no-daemon` を付けない。`gradleArgs` の既定は `[]`）。実行の後にデーモンが残ってよく、止めない（残ったデーモンは Gradle 自身の待機時間の後に終わる）。`gradlew --stop` はどんな場合も呼ばない（利用者のほかのビルドのデーモンも止めてしまう）。時間切れと割り込みで止めるのは、`run_native` が起動したクライアントのプロセスグループだけ（§6.2 の `_kill_group`）。`--no-daemon` を付けるのは `verify mutate` の一時コピーの中のビルドだけ（章 07）。
- 実行の前に消してよいのは、手順 3 のとおり、その実行が読む古いテスト結果（そのクラスの `TEST-*.xml`）と exec だけ。
- **AGP と Gradle の組み合わせで止まるとき**: Gradle の標準エラーに `jacocoCoverageOutputFile` と `is not supported` の両方を含む行があれば、その組の理由の文の後ろに ` — the project's Gradle and Android Gradle Plugin versions do not work together for unit-test coverage (seen with Gradle 8.14 and AGP 8.13); use the Gradle version that AGP pairs with` を足す（テストが 1 本も始まっていないので、プロジェクトの側の版の問題であることを伝える。`verify run` は版を変えない）。

`gradle-config.json`:

ルートのプロジェクトのタスクでは `projectPath` は `":"`（`gradle.rootProject.findProject(":")` はルートのプロジェクトを返す）で、argv の最後のタスクのパスは `:jsonuiVerifyJacocoReport`（`<projectPath>` が `":"` のときは `":" + "jsonuiVerifyJacocoReport"`、それ以外は `<projectPath> + ":jsonuiVerifyJacocoReport"`）。

```json
{
  "projectPath": ":app",
  "taskName": "testDevDebugUnitTest",
  "exec": "<jacoco.exec の絶対パス>",
  "classDirs": ["<jacoco.classDirs の絶対パス>"],
  "sourceDirs": ["<sourceRoots の絶対パス>"],
  "xml": "<run>/android/<screen>/jacoco.xml",
  "unavailable": "<run>/android/<screen>/jacoco-unavailable.txt"
}
```

`verify.init.gradle`（この本文をそのまま書く）:

```groovy
// Written by `jsonui-test verify run` into its per-run directory. Not part of the project.
import groovy.json.JsonSlurper

def cfgPath = System.getenv("JSONUI_VERIFY_GRADLE_CONFIG")
if (cfgPath != null) {
    def cfg = new JsonSlurper().parse(new File(cfgPath))
    gradle.projectsEvaluated {
        def p = gradle.rootProject.findProject(cfg.projectPath)
        if (p == null) {
            throw new GradleException("jsonui-test verify: no project " + cfg.projectPath)
        }
        if (!p.pluginManager.hasPlugin("jacoco")) {
            new File(cfg.unavailable).text = "the jacoco plugin is not applied to " + cfg.projectPath
            p.tasks.register("jsonuiVerifyJacocoReport")
            return
        }
        p.tasks.register("jsonuiVerifyJacocoReport", JacocoReport) { t ->
            t.executionData.setFrom(p.files(cfg.exec))
            t.classDirectories.setFrom(p.files(cfg.classDirs))
            t.sourceDirectories.setFrom(p.files(cfg.sourceDirs))
            t.reports.xml.required.set(true)
            t.reports.xml.outputLocation.set(new File(cfg.xml))
            t.reports.html.required.set(false)
            t.reports.csv.required.set(false)
            t.onlyIf { new File(cfg.exec).exists() }
            t.mustRunAfter(p.tasks.named(cfg.taskName))
            t.doFirst { println("jsonui-test verify: jacoco class directories: " + t.classDirectories.files.join(", ")) }
        }
    }
}
```

**class のディレクトリ**（試作 A3 の結果）: 設定の `jacoco.classDirs`（既定は §3.1 の 2 つ）をそのまま読む。選んだフォルダは、レポートのタスクが 1 行で標準出力に出す（`stdout.log` に残り、全部 0 になったときに確かめられる）。既定の 2 つは、AGP 8.13 でクラスを書き換えるプラグインが無いプロジェクトの場所である。そういうプラグインがあるプロジェクトでは、実行されるのは変換の後のクラスなので、既定のままだとバイト列が合わず全部 0 になる（§8.2 の 5 の文が出る）。そのときは `jacoco.classDirs` に変換の後の場所を書く。テストのタスクのクラスパスから自動で決める形は試したが、AGP 8.13 は本体のクラスを jar でクラスパスに渡すので、使えなかった（§20 の A3）。

init script はプロジェクトのビルドファイルを変えずに、レポートのタスクを 1 つ足すだけ。実行データを作る設定（そのバリアントの単体テストのカバレッジを有効にする、Robolectric のクラスを含める）はプロジェクト側のもので、ここでは変えない。足りないときは §8.2 の理由で「計測できなかった」になる。この init script が実プロジェクトで動くかは §20 の試作 A3 で確かめる。

### 6.5 iOS（xcodebuild）

**前提の確認**

1. `shutil.which("xcodebuild")`・`shutil.which("xcrun")`。無ければ `cannot_start`: `xcodebuild is not on PATH`。この確認は、iOS のプラットフォームの最初（実行先を選ぶ `xcrun simctl list` を起こすより前）に 1 度行う（道具の無い機械で `xcrun` を起こそうとして、例外で終わらないようにする）。`run_native`・`capture` がプロセスを起こせず `OSError` を出したときも、例外を外に出さず、その組（プラットフォームの始まりならそのプラットフォームの全部の組）を `cannot_start`（`cannot start <argv[0]>: <例外の文>`）にする。`run_verify` は例外を外に出さない。
2. 実行先を 1 つに決め、ロックを取り、起動する（§15）。
3. 実行するクラス: 分岐テストがあれば `<testTarget>/<Pascal>BranchesTest`。単体テストは、実装のある `ExpectedUnit` の `sites` の `container` ごとに `<testTarget>/<container>`（重複を除く）。`container` が `None` のケースは結果なし（理由 `the test is not inside an XCTestCase class`）。
4. `<DerivedData>/Build/ProfileData` があれば消す（前の画面のカバレッジを混ぜないため。`<DerivedData>` は `<run>/ios/DerivedData`、P1 が不合格のときは下の保持する場所）。

**argv**（`cwd` = `cfg.cwd`、`<out>` = `<run>/ios/<screen>`）

```
xcodebuild test
  -project <project>            （または -workspace <workspace>。どちらも無ければこの行なし）
  -scheme <scheme>
  -destination platform=iOS Simulator,id=<UDID>
  -derivedDataPath <DerivedData>
  -clonedSourcePackagesDirPath <clonedPackagesDir>
  -resultBundlePath <out>/result.xcresult
  -parallel-testing-enabled NO
  -enableCodeCoverage YES
  -test-timeouts-enabled YES
  -default-test-execution-time-allowance 60
  -maximum-test-execution-time-allowance 120
  -only-testing:<testTarget>/<Pascal>BranchesTest
  [-only-testing:<testTarget>/<単体テストのクラス> …]
  <xcodebuildArgs …>
```

- `-enableCodeCoverage YES` は、カバレッジを取るときだけ。
- `-only-testing:` はクラス単位（ワイルドカードは使えないのでクラスごとに 1 つ）。
- DerivedData は 1 回の `verify run` の中で画面の間で使い回す。最初の画面でビルドし、次の画面からはビルド済みのものを使う。`verify run` が終わったら消す（§16）。利用者の DerivedData は使わない。
- 1 本あたりの制限: 生成された行は呼び出しを最大 10 秒待つので、既定 60 秒・上限 120 秒。
- **パッケージの置き場所**（§20 の試作 P1 の結果。合格）: argv に `-clonedSourcePackagesDirPath <clonedPackagesDir>` を足す（`-derivedDataPath` の行の次）。`<clonedPackagesDir>` は設定の `test.verify.ios.clonedPackagesDir`、無ければ `<base>/<store key>/_ios-packages`（記録の隣。消してよい。`verify run` は消さない）。実行ごとの新しい DerivedData でも、リモートのパッケージをここから解決するので、ネットワークに出ない。その場所が無い・空のとき（最初の 1 回）は、xcodebuild がパッケージを取りに行く。その前に、標準エラーに `verify run: [ios] Swift packages are not in <clonedPackagesDir> yet — xcodebuild will fetch them once` を 1 行出す。`-disableAutomaticPackageResolution` と `-skipPackageUpdates` は足さない（前者は `Package.resolved` と食い違うプロジェクトを止めてしまう。無くても解決は通った）。Swift パッケージを使わないプロジェクトでも、この引数は害が無い（フォルダが作られるだけ）。
- **P1 が不合格のとき**（オフラインのパッケージ解決が成り立たない）: DerivedData を実行ごとの一時ディレクトリではなく `<cache>/<store key>/DerivedData` に置き、`verify run` の後も消さない（`<cache>` は §2.6 の `CACHE_BASE`。既定 `~/Library/Caches/jsonui-test/verify`）。`-derivedDataPath` にその場所を渡す。保持した DerivedData は同じ app の iOS のツリーのロック（§15.2）を持っている間だけ使う。画面ごとのカバレッジを分ける手順（手順 4 の `Build/ProfileData` の削除）はそのまま行う（保持した場所の中の `Build/ProfileData` を消す）。§16.1 の 4 はこの場所を消さない。消すのは `jsonui-test verify clean`（§2.6）だけ。

### 6.6 制限時間

- 1 回のネイティブのコマンドの制限時間は `--timeout` → `test.verify.<p>.timeoutSec` → 既定（web 600、Android 1800、iOS 3600 秒）。
- 時間切れのとき: `run.exit = 124`。それまでに書かれた結果があれば読む（Android は終わったクラスの XML、iOS は結果バンドルが読めれば読む）。結果の無い行は `tests` に入らない（= 「テストなし」）。判定は `failed`。カバレッジは使わない（`scope.measured = false`、`unexecuted.measured = false`、理由 `the test command timed out after <n>s`）。
- 補助コマンド（`xcrun`・`git`）は 120 秒。`xcrun llvm-cov export` だけ 600 秒。

### 6.7 起動箇所の一覧の更新

`jui_tools/tests/test_every_tool_launch_goes_through_tool_command.py` は、3 つの Python パッケージの中のプロセスの起動を数え、argv の先頭がリテラルでないものを `NOT_A_TOOL` に理由付きで書かせる（一覧と走査が両方向に一致しないと赤）。`NOT_A_TOOL` には、R が次の 1 行を足してある（01 の §13.1）。L1 は足し直さない。

```python
("test_tools/jsonui_test_cli/verify/proc.py", "run_native", "argv"):
    "verify's one process seam: node <vitest entry>, ./gradlew, xcodebuild, xcrun and git argv built in "
    "verify/runners.py, verify/coverage.py, verify/proc.py and verify/record.py — never bin/<tool>",
```

`verify/` のほかの場所に `subprocess`・`os.system`・`os.exec*`・`os.spawn*`・`os.popen`・`asyncio.create_subprocess_*`・`pty.spawn` を書かない。既存の起動箇所の試験は、argv の先頭がリテラルの起動（`subprocess.run(["git", …])` など）を道具の起動とみなさないので、これだけでは赤にならない。そこで、R が `test_verify_record.py` に試験を 1 つ足す: `test_tools/jsonui_test_cli/verify/*.py` を既存の試験と同じ走査（`_launch_sites`）に通し、プロセスを起こす所が `proc.py` の中だけであること（`record.py` と、L1・L2 が足すモジュールに 1 つも無いこと）を確かめる。

---

## 7. 結果の読み取り（`tests`・`unit`）

### 7.1 実行系の出力から共通の形へ

読み取った 1 件を次の形にする。

```python
@dataclass
class RawResult:
    file: str | None        # web: テストファイルの実パス。ほかは None
    container: str          # web: 最も外側の describe（無ければ ""）/ android: classname / ios: Test Suite の名前
    name: str               # 突き合わせに使う名前: web は it の題、android は name 属性から末尾の "[n]" を除いたもの、ios は末尾の "()" を除いたもの
    reported: str           # 記録の name に書く名前（01 の §3.2）: web は fullName、android は name 属性そのまま、ios は Test Case の name そのまま
    status: str             # "passed" | "failed" | "skipped"
    duration_ms: int | None # 無ければ None
    failure: str | None     # status が failed のときだけ文字列（下の「失敗メッセージ」）。ほかは None
```

**失敗メッセージ**（01 の §6.3 と同じ）: 実行系が出した最初のメッセージ 1 つ（下の各節）から ANSI の色コード（`\x1b\[[0-9;]*m`）を除き、前後の空白を除き、Unicode のコードポイントで 2000 文字を超えた分を捨てる（省略のマークは付けない）。メッセージが無ければ空文字列 `""`。

**所要時間**: 値があれば、ミリ秒にした値 `x` を `int(x + 0.5)`（四捨五入。Python の `round` の偶数への丸めは使わない）。無ければ `None`。

**web**（`<out>/vitest.json`）

1. ファイルが無い、JSON として読めない、`testResults` が配列でない → 「結果なし」。
2. `testResults[]` の各要素 `tr`: `file = os.path.realpath(tr["name"])`。
3. `tr["assertionResults"][]` の各要素 `a`: `container = (a.get("ancestorTitles") or [""])[0]`、`name = a["title"]`、`reported = a.get("fullName")`（無ければ `" ".join([*a.get("ancestorTitles", []), a["title"]])`）、`duration_ms` は `a.get("duration")`（ミリ秒）、失敗メッセージの出どころは `(a.get("failureMessages") or [""])[0]`。
4. `status`: `passed` → `passed`、`failed` → `failed`、`skipped`・`pending`・`todo` → `skipped`、それ以外 → `failed`（`failure = "unrecognised result: <値>"`。iOS と同じく、この文は切る前の失敗メッセージとして扱う。01 の §6.3 の表）。
5. `tr["status"] == "failed"` で `assertionResults` が空（ファイルの読み込みに失敗）なら、そのファイルは「結果なし」。`tr.get("message")` の 1 行目を `notes` に `<相対パス>: <1 行目>` と書く。

**Android**（クラスごとの `<resultsDir>/TEST-<fqcn>.xml`。§6.4 の確認を通ったものだけ）

1. `xml.etree.ElementTree.parse`。読めなければそのクラスは「結果なし」、`notes` に書く。
2. `testcase` 要素ごと: `container = classname 属性`、`reported = name 属性`、`name` = `name` 属性から末尾の `\[\d+\]` を除いたもの（SDK を複数指定した Robolectric が付ける）、`duration_ms` は `time` 属性（秒）× 1000（属性が無ければ `None`）。
3. `status`: 子に `failure` か `error` があれば `failed`（失敗メッセージの出どころは、最初の `failure` か `error` の子の `message` 属性、無ければその要素の本文）、`skipped` があれば `skipped`、どちらも無ければ `passed`。

**iOS**（`<out>/result.xcresult`）

1. `capture(["xcrun", "xcresulttool", "get", "test-results", "tests", "--path", "<out>/result.xcresult", "--compact"])`。標準出力を `<out>/tests.json` にも残す。
2. 終了コードが 0 で JSON として読めたら、`testNodes` を深さ優先でたどる。`nodeType == "Test Case"` の節ごとに: `container` = いちばん近い祖先の `nodeType == "Test Suite"` の `name`、`reported` = 節の `name`、`name` = 節の `name` から末尾の `()` を除いたもの、`duration_ms` = `durationInSeconds` があればその × 1000、無ければ `duration`（`^([0-9.]+)s$`）の × 1000、どちらも無ければ `None`。
3. `status`: `result` が `Passed`・`Expected Failure` → `passed`、`Failed` → `failed`、`Skipped` → `skipped`、それ以外 → `failed`（`failure = "unrecognised result: <値>"`。この文は切る前の失敗メッセージとして扱う）。`Failed` のときの失敗メッセージの出どころは、子孫のうち深さ優先で最初の `nodeType == "Failure Message"` の `name`。
4. 手順 1 が失敗したとき（古い Xcode、壊れたバンドル）は、xcodebuild の `stdout.log` を 1 行ずつ次の正規表現で読む（`jsonui-cli: .github/scripts/record_xctests.py:38` と同じ形）:
   `^Test Case '-\[(?P<module>[\w.]+?)\.(?P<cls>\w+) (?P<test>\w+)\]' (?P<verdict>passed|failed|skipped) \((?P<sec>[0-9.]+) seconds\)`
   `container = cls`、`name = test`、`reported = test`、`failure` は `failed` のとき `""`（メッセージは結果バンドルにしか無い）。`notes` に `results were read from the xcodebuild log` と書く。
5. どちらでも 1 件も読めなければ「結果なし」。

### 7.2 `tests` を作る

1. `by_name = {(e.container, e.name): e for e in expected_tests}`（control を含む）。
2. 分岐テストの入れ物に属する `RawResult` だけを見る: web は `file == realpath(report.test_file)`、Android は `container == "<package>.<Pascal>BranchesTest"`、iOS は `container == "<Pascal>BranchesTest"`。
3. `(container, name)` が `by_name` にあれば、その `ExpectedTest` の `(method, branch, also, control)` を使う。
4. 無ければ、01 の §3.3 の関数で名前からキーを読む（生成ファイルと spec がずれることは §5.3 で防いでいるので、ここに来るのは想定外の名前だけ）:
   - web: `container` が `<この画面の ID>.` で始まるとき、`method` はその後ろの全部、`record.parse_web_title(name)` で `(branch, also, control)`
   - Android・iOS: `record.parse_test_name(platform, name)` で `(method, branch, also, control)`
   `None` なら捨て、`notes` に `unrecognised test name: <name>` と書く。
5. control は記録しない（件数だけ数える）。
6. 記録の 1 件: `{"method", "branch", "also", "name", "status", "durationMs", "failure"}`。`name` は `RawResult.reported`。`durationMs` は `RawResult.duration_ms`。`failure` は `status == "failed"` のとき `{"message": RawResult.failure}`、それ以外は `null`。
7. 同じキー `(method, branch, also)` が 2 件以上あれば、1 件にまとめる（01 の §6.3）: `status` は悪いほう（`failed` > `skipped` > `passed`）、`durationMs` は合計（全部 `None` なら `null`）、`name` は最初のもの、`failure` は最初の `failed` のもの。
8. 並びは実行系が報告した順（まとめたものは最初に現れた位置）。

`missing` = `expected` にあって `tests` に無いキーの数。

### 7.3 `unit` を作る

`ExpectedUnit` ごとに 1 件。`missing` の形は 01 の §6.5 のとおり `name`・`durationMs`・`failure` がどれも `null`。理由は記録に書かず、標準エラーと `--json` の `unitMissing` に出す（§2.5）。

1. `implemented` が偽 → `{"target", "case", "name": null, "status": "missing", "durationMs": null, "failure": null}`。理由は `why_missing`。
2. `implemented` が真なら、`sites` の各 `(file, container)` に合う `RawResult` を集める。合わせ方:
   - web: `RawResult.file == realpath(file)` かつ `RawResult.container == (container or "")` かつ `_as_declared("web", RawResult.name) == case`（`UC:1482`）
   - Android: `RawResult.container` の最後の `.` より後ろ、さらに最後の `$` より後ろが `container` に等しく、`RawResult.container` の最後の `.` より前（`$` があればその前まで）がそのファイルの package に等しく、`_as_declared("android", RawResult.name) == case`
   - iOS: `RawResult.container == container` かつ `_discoverable("ios", _as_declared("ios", RawResult.name)) == case`（`UC:1665`）
3. 1 件も合わなければ 1 と同じ `missing` の形。理由は `the runner reported no result for this test (<相対パス>)`（§6.3・§6.4・§6.5 で渡せなかったケースはそこに書いた理由）。
4. 合ったものがあれば §7.2 の 7 と同じ規則で 1 件にまとめる（`name` は最初の 1 件の `RawResult.reported`、`failure` は §7.2 の 6 と同じ形）。

---

## 8. カバレッジの読み取り

`verify/coverage.py` は、プラットフォームの生の出力を読み、ファイルごとの値にする。分岐先にするのは §12。

```python
@dataclass
class FileCoverage:
    abs_path: Path
    path: str                 # リポジトリのルートからの相対パス
    executed_lines: int       # 実行された行の数
    raw: object               # web: coverage-final.json のそのファイルの値 / android: {行番号: (mi, ci, mb, cb)} / ios: [Region]

@dataclass
class CoverageResult:
    measured: bool
    reason: str | None                    # measured が偽のときの理由（英語の 1 文）
    files: dict[str, FileCoverage]        # 絶対パス（実パス）→ 値。sourceRoots の下のファイルだけ
```

共通の規則:

- リポジトリのルートの外、`sourceRoots` の外のファイルは入れない。§9.3 の「入らないディレクトリ」（`node_modules`・`build`・`.gradle`・`.kotlin`・`DerivedData`・`.build`・`Pods`・`dist`・`.next` と、名前が `.` で始まるディレクトリ）の下のファイルも入れない（外から取り込んだコードやビルドの出力で、このプロジェクトの実装ではない。§9.4 の 1 の控えも同じディレクトリを飛ばすので、ここで残すと、そのファイルは毎回「実行中に変わった」と判定され、記録が書けなくなる。iOS で `sourceRoots` が既定の `.` のとき、`Pods/` の下のファイルがカバレッジに載る）。
- 次のときは `measured = false`（`files` は空）: `--no-coverage`、道具が無い（§6.3 の 3）、時間切れ（§6.6）、ほかのテストファイルも走った（§6.3）、以下の各節の条件。
- **`unexecuted` だけ**は、さらに「分岐テストと単体テストが全部 `passed`」のときに限って計測済みにする（失敗した行は途中で止まるので、実行されなかった分岐先が増えて見える）。そうでなければ `unexecuted.measured = false`、理由 `not every test passed (<f> failed, <m> missing)`。`scope` と実装ファイルの決定には、失敗のある実行のカバレッジも使う。

### 8.1 web（`<out>/coverage/coverage-final.json`）

1. ファイルが無い → `measured = false`、理由 `vitest wrote no coverage-final.json`。JSON として読めない → 理由 `coverage-final.json is not valid JSON`。
2. 最上位は「絶対パス → 値」の辞書。値は `statementMap`・`fnMap`・`branchMap`（位置。行は 1 始まり、桁は 0 始まり）と `s`・`f`・`b`（回数）。ほかのキー（`path`・`meta` など）は読まない。
3. `executed_lines` = `s[id] > 0` の文の `statementMap[id].start.line` の種類数。
4. ViewModel のファイルの確認（3 プラットフォーム共通。§9.3 の「ViewModel のファイル」）: 分岐テストが 1 本以上あり、ViewModel のファイルの候補が 1 つ以上あるのに、どの候補も `files` に無いか `executed_lines == 0` → `measured = false`、理由 `the ViewModel file <path> has no executed statement in the coverage report`（`<path>` は候補の 1 つ目、リポジトリのルートからの相対）。候補が 0 個なら、この確認はしない（§9.3）。

### 8.2 Android（`<run>/android/<screen>/jacoco.xml`）

1. XML が無いとき: `jacoco-unavailable.txt` があればその内容。無くて `jacoco.exec` も無ければ `no JaCoCo execution data at <exec> — enable unit-test coverage for the variant or correct test.verify.android.jacoco.exec`。どちらでもなければ `the JaCoCo report was not written (see the Gradle log)`。いずれも `measured = false`。
2. `xml.etree.ElementTree.iterparse` で流し読みする（数千クラスで数十 MB になる）。`package` 要素の `name`（`com/example/signup/viewmodels`）と、その子の `sourcefile` 要素の `name`（ファイル名だけ）を取り、`line` 要素を `{nr: (mi, ci, mb, cb)}` にする。読み終えた `package` は `clear()` する。
3. `sourcefile` をファイルに結び付ける: 実行の前に 1 度、`sourceRoots` の下の `*.kt`・`*.java` を「ファイル名 → [パス]」の表にする。同じ名前が 1 つならそれ。複数なら、ファイルの `package` 宣言が JaCoCo の package（`/` を `.` に）に等しいもの。決まらなければ捨てて数える（`notes` に `jacoco: <n> source file(s) could not be resolved`）。
4. `executed_lines` = `ci > 0` の行の数。
5. どのファイルにも `ci > 0` の行が無い → `measured = false`、理由 `the JaCoCo report is all zero — Robolectric needs isIncludeNoLocationClasses = true, or jacoco.classDirs does not match the classes that ran`。
6. §8.1 の 4 と同じ ViewModel のファイルの確認をする。

### 8.3 iOS（`xcrun llvm-cov export`）

1. プロファイル: `<DerivedData>/Build/ProfileData/*/Coverage.profdata`。0 個 → `measured = false`、理由 `xcodebuild wrote no Coverage.profdata`。2 個以上なら更新時刻の新しいもの。
2. 対象のバイナリの候補（`<DerivedData>/Build/Products/*-iphonesimulator/` の下、存在するものだけ、この順）:
   - 各 `*.app` の実行ファイル（`Info.plist` の `CFBundleExecutable` を `plistlib` で読む）
   - その隣の `<実行ファイル名>.debug.dylib`
   - 各 `*.app/PlugIns/*.xctest` と、直下の `*.xctest` の実行ファイル
3. 候補を 1 つずつ確かめる: `capture(["xcrun", "llvm-cov", "export", "-summary-only", "-format=text", "-instr-profile", <profdata>, "-arch", <arch>, <候補>])` が終了コード 0 のものだけ残す。`<arch>` は `platform.machine()`（`arm64` か `x86_64`）。1 つも残らなければ `measured = false`、理由 `no built binary carries coverage data for the profile`。
4. 書き出し: `run_native(["xcrun", "llvm-cov", "export", "-format=text", "-instr-profile", <profdata>, "-arch", <arch>, <残った 1 つ目>, "-object", <2 つ目>, "-arch", <arch>, …], stdout_path=<out>/coverage.json, …)`。終了コードが 0 でない、または標準エラーに `mismatched data` を含む → `measured = false`、理由はその行。
5. `coverage.json` を読む: `data[0].files[]`（`filename`、`summary.lines.covered`）と `data[0].functions[]`（`name`、`filenames`、`regions`）。
6. `executed_lines` = `summary.lines.covered`。
7. `functions[]` の各 `regions[]` は `[lineStart, colStart, lineEnd, colEnd, count, fileId, expandedFileId, kind]`（1 始まり、end は含まない）。`kind == 0`（コード）だけを、`filenames[fileId]` のファイルの `Region(start, end, count, record_name, first_in_record)` にする（`start`・`end` は `to_index(source, line, col, "utf8-1")` で添字に直したもの。§12.0）。`first_in_record` はそのレコードの `regions[0]` かどうか。同じファイル・同じ範囲の Region が複数あれば 1 つにまとめ、`count` は最大値、`record_name` と `first_in_record` は最初のもの。
8. §8.1 の 4 と同じ ViewModel のファイルの確認をする。

候補の選び方と `-arch` の渡し方は §20 の試作 I1 で確かめる。

---

## 9. `inputs`（入力ファイルとハッシュ）

### 9.1 実行の前に分かるファイル

| role | ファイル |
|---|---|
| `spec` | `bound.spec_file`。それが `type: "screen_parent_spec"` なら、`subSpecs[].file` の各ファイルも（親のディレクトリから解決し、無ければ `spec_directory` から。合成と同じ探し方）。branchContracts の無い画面は `resolve_spec_path(screen, app_dir, None)`（`BT:360`）。`_app` は `spec_directory` の下の `type: "app_contracts_spec"` の spec すべて。branchContracts のある画面では、さらに、生成が読んだ app contracts spec（`app_rules.spec_file` と `app_rules.conditions_file` の `None` でないもの。`apiOutcomeRules`・`harnessConditions` が生成テストの中身を変えるため） |
| `generated-test` | `report.test_file` |
| `runtime` | `report.runtime_file` |
| `harness` | `report.harness_file`。`report.conditions_hook_file`（あれば）。**ハーネスのディレクトリの補助ファイル**（下の規則） |
| `unit-test` | 単体テストのファイル: 実装のある `ExpectedUnit` の `sites` のファイル（重複を除く） |
| `mock` | `mocks = index_mock_files((app_dir / <mock.mockDir か "tests/mocks">).resolve())`（`BT:575`。1 回の実行で 1 度だけ読む）として、`bound.routes` の各ルートについて `find_mock(mocks, route.method, route.path)`（`BT:656`）の `set(mock.scenario_files.values()) \| {mock.file}`。シナリオが `bodyFile` を持つなら `body_file_path(<そのシナリオのファイル>, scenario)`（`jsonui-cli: test_tools/jsonui_test_cli/mock/body_file.py:25`）も |

ハーネスのディレクトリの補助ファイル = ハーネスのディレクトリ（web は `<harnessDir>`、Android は `<harnessDir>/<package のパス>`、iOS は `<harnessDir>`）の下（再帰）の通常ファイルのうち、次を**除いた**もの: 名前が `.` で始まるもの、生成済みのテストとランタイム（1 行目から 400 文字以内に `@generated` があるもの）、ほかの画面のハーネス（web は `<ほかの画面の ID>.ts`、Android・iOS は `*BranchHarness.kt`・`*BranchHarness.swift` でこの画面のものでないもの）。「ほかの画面」は `discover_branch_screens` の `declaring`。

役割の値は 7 つ: `spec`・`generated-test`・`runtime`・`harness`・`unit-test`・`mock`・`implementation`（設計の決定 v2 の C。単体テストのファイルは `harness` と分けて `unit-test`）。条件フックと補助ファイルは、利用者が持つ分岐テスト側のファイルなので `harness`。OpenAPI の文書は入力に入れない（`responses.openapi` に書く。§13.2）。spec の中の `{"md": …}` が指す文章のファイル（`_read_spec_texts`、`BT:189`）も入力に入れない（読むのは説明の文だけで、テストの名前と中身を変えない）。

### 9.2 実装ファイル（カバレッジが取れたとき）

`role: "implementation"` = §8 の `files` のうち、`executed_lines > 0` で、次のどれでもないもの:

- テストのファイル: `generatedDir`・`harnessDir`・そのプラットフォームの `unitTestsDir` のどれかの下、または iOS で `<cwd>/<testTarget>/` の下、または web で名前が `*.test.*`・`*.spec.*`
- 生成ファイル: 先頭 400 文字以内に `@generated` がある

iOS ではホストアプリの起動で動くファイルも入る（鮮度が厳しめに出るが、誤って「最新」にはならない）。

### 9.3 実装ファイル（カバレッジが取れなかったとき）

`scope.measured = false` にして、次を `implementation` にする。探す場所は `sourceRoots` の下（`node_modules`・`build`・`.gradle`・`.kotlin`・`DerivedData`・`.build`・`Pods`・`dist`・`.next` と、名前が `.` で始まるディレクトリには入らない）。拡張子は web `.ts`・`.tsx`、Android `.kt`・`.java`、iOS `.swift`。

1. ViewModel のファイル: 名前が `<metadata.name>ViewModel.<拡張子>` のもの（複数あれば全部）。
2. `dataFlow.repositories[].name`・`dataFlow.useCases[].name`・`unitContracts[].target` の各名前 `N` について、名前が `N.<拡張子>` のもの。
3. `relatedFiles[]` のうち、`type` が `ViewModel`・`Repository`・`UseCase`・`Model`・`Service`・`Extension` で、`platform` がこのプラットフォーム、または `platform` が無くて拡張子がこのプラットフォームのもの。`path` は app のディレクトリからの相対。存在するものだけ。

**ViewModel のファイル**（§8 の確認と §11.5 で使う）は、カバレッジが取れたかどうかによらず、上の 1 の探し方で見つかったファイル（`viewmodel_candidates`）。次の順で扱う。

1. 候補が 0 個 → `notes` に `no ViewModel file named <metadata.name>ViewModel.<拡張子>` を書く。カバレッジは計測済みのまま（§8 の確認はしない）、`extents` に ViewModel の範囲は入らない。
2. 候補があり、§8 の確認に当たった → カバレッジは計測できなかった扱い（§8.1 の 4）。
3. 候補が複数 → どの候補からも範囲を探す（§11.5。見つかった範囲は全部入れる）。

別のファイルに置かれたメンバー関数（swift の `RegisterViewModel+Validation.swift` の `extension RegisterViewModel` など）は、候補のファイルに無いので範囲にならない（その分岐先は §12.5 の 1 で「どの範囲にも入らない」として捨て、数を `notes` に書く）。この限界は L4 の手順書に書く（§22）。

### 9.4 sha256 と、実行中の変更

01 の §2.3 の「実行の前後で同じ」を、次の手順で満たす。やり直しはしない。

1. **実行の前**（§4.3 の 5）: §9.1 のファイルと、branchContracts のある画面では `mock.swagger` の OpenAPI の文書（§13.2 の 0）の sha256 を `record.sha256_file` で取る。あわせて `stat_snapshot(cfg.source_roots)` で、ソースルートの下（§9.3 と同じ、入らないディレクトリを除く）の通常ファイルすべての `(st_size, st_mtime_ns)` を控える（`stat` だけ。中身は読まない）。§9.3 の 3 の `relatedFiles` のファイルは `sourceRoots` の外にあることがあるので、存在するものを 1 つずつ `stat` して同じ控えに足す（足さないと、カバレッジが取れなかった実行で、そのファイルが必ず「控えに無い」＝「実行中に変わった」になる）。
2. **実行の後**: 実装ファイル（§9.2・§9.3）を決め、1 のファイル（OpenAPI の文書は 3 の最後の文のとおり）と実装ファイルの全部の sha256 を取る。
3. 次のどれかがあれば「実行中に変わった」: 1 と 2 で sha256 が違うファイル、消えたファイル、実装ファイルのうち `(st_size, st_mtime_ns)` が 1 の控えと違う・控えに無いもの。OpenAPI の文書は、`responses` を作った後（§4.3 の 9）に、`measured` が真で `openapi` に載せたものだけを 1 の値と比べる（偽のときは `openapi: []` なので比べない）。
4. 変わっていたら**記録を書かない**（前の記録はそのまま残る）。判定は `unmeasured`。標準エラーに `verify: inputs changed during the run: <path>` を 1 ファイル 1 行（01 の §2.3 の文。`<path>` はリポジトリのルートからの相対）、その組の `notes` に `inputs changed during the run: <パスをカンマでつないだもの>`。
5. `inputs` は `record.build_inputs(entries, repo_root)`（01 の §4.4）で作る。`entries` は `(絶対パス, role)` の並び。`build_inputs` が `path` を `record.record_path` で書き（ルートの外のファイルは `../` で始まる）、同じ `path` が 2 つの役割に出たら表の上の役割を残し（順は `spec` → `generated-test` → `runtime` → `harness` → `unit-test` → `mock` → `implementation`）、`path` の UTF-8 のバイト順に並べ、`hash` を `combined_hash` で計算する。`record_path` が `ValueError` を出したら（01 の §4.2 の 4）、その組は `cannot_start`: `cannot record <絶対パス> as an input: <例外の文>`。
6. sha256 は 1 回の `verify run` の中で、同じファイル・同じ `(st_size, st_mtime_ns)` なら 1 度だけ計算する（`verify status` の §17.1 の 2 も同じ）。

---

## 10. `scope`

```jsonc
"scope": {
  "measured": true,
  "real": [ { "path": "web/src/viewmodels/RegisterViewModel.ts", "executedLines": 41 } ],
  "mocked": [ { "op": "createUser", "method": "POST", "path": "/members", "scenarios": ["default", "error_409", "error_422", "error_500", "error_503"] } ]
}
```

- `measured`: §8 の `CoverageResult.measured`。
- `real`: `implementation` の入力と同じ集合（01 の §6.6）。`measured` が真なら §9.2 のファイルで、`executedLines` は `FileCoverage.executed_lines`。`measured` が偽なら §9.3 のファイルで、`executedLines` は `null`。`path` のバイト順。
- `mocked`: `bound.routes` の順（生成ファイルの `ROUTES` と同じ順、side ルートを含む）。`op`・`method`・`path` は `route.op`・`route.method`・`route.path`、`scenarios` は `list(route.scenarios)`（`Route.scenarios`（`BT:668`）は辞書なので、そのキー = そのルートのモックが持つシナリオの名前の全部を、辞書の順で。01 の §6.6）。
- branchContracts の無い画面と `_app` は `mocked: []`。

---

## 11. `extents`（範囲の探し方）

実装は `verify/source_scan.py`。カバレッジに頼らずソースだけで動く（L2 がカバレッジなしで使うため）。言語はプラットフォームで決まる: web = `ts`、Android = `kotlin`、iOS = `swift`。

### 11.1 マスク

```python
def mask(source: str, language: str) -> str
    """source と同じ長さ。文字列リテラルとコメントの中の文字を空白にした文字列（改行は残す）。"""
```

- `kotlin`・`swift`: 既存の `_mask(source, language)`（`jsonui-cli: jui_tools/jui_cli/core/class_scope.py:25`。入れ子のテンプレート・生文字列・入れ子のブロックコメントを扱う）が返す真偽の配列を使い、真の位置を空白（改行はそのまま）にする。import は `_prefer_sibling_jui_cli()`（`BT:100`）の後に `from jui_cli.core import class_scope`。
- `ts`: 新しく書く `_mask_ts`。左から 1 文字ずつ、スタックで状態を持つ。
  1. コードの中: `//` → 行末まで空白。`/*` → 次の `*/` まで空白。`'`・`"` → 対応する（`\` で逃がされていない）引用符か行末まで、引用符ごと空白。`` ` `` → 空白にしてテンプレートに入る。
  2. コードの中の `/` は、直前の空白でない文字が `( , = : [ ! & | ? { } ; + - * % < > ~ ^` のどれか、または直前の単語が `return typeof case in of delete void throw new` のどれか、または行頭のとき、正規表現リテラルの始まりとみなし、同じ行の中の対応する `/`（`\` で逃がされたもの、`[...]` の中のものは数えない）と、続く英小文字（フラグ）まで空白にする。拡張子が `.tsx` のファイルでは、直前の空白でない文字が `<` のときは正規表現の始まりとみなさない（JSX の閉じタグ `</p>` の `/`。みなすと、次の閉じタグの `/` までの `{`・`}` が消えて、ブロックの対応がずれる）。
  3. テンプレートの中: `\` と次の 1 文字 → 空白。`${` → 2 文字とも空白にして「式」に入る（深さ 1）。`` ` `` → 空白にして出る。ほかの文字 → 空白（改行は残す）。
  4. 「式」の中はコードと同じ。`{` で深さ +1、`}` で −1。0 になった `}` は空白にしてテンプレートへ戻る。

以下、マスクした文字列を `code` と呼ぶ。位置は `source` と共通。

### 11.2 ブロックとその種類

```python
@dataclass
class Block:
    open: int                # "{" の位置
    close: int               # 対応する "}" の位置
    parent: int | None       # 外側のブロックの添字
    head_start: int          # 頭（下の「論理行」）の最初の文字の位置
    kind: str                # 下の表
    name: str | None         # func・type のときの名前

def blocks(code: str, language: str) -> list[Block]
```

1. `code` を左から読み、`{` でスタックに積み、`}` で下ろして 1 つの `Block` にする。対応しない `}` は無視する。最後まで閉じない `{` は捨てる（そのファイルの範囲は「見つからない」になる）。
2. 各ブロックの**頭**（`{` の前の文）を決める。`{` の 1 つ前から後ろ向きに 1 文字ずつ読む。括弧の深さを 0 から数える: `)`・`]` で +1。`(`・`[` は、深さが 1 以上なら −1 して進み、深さが 0 なら下のとおり止まる。
   - 深さ 0 で `(` か `[` に当たったら、その次の位置で止める（`foo({ … })` の `{` の頭は空になる）。
   - 深さ 0 で `{`・`}`・`;` に当たったら、その次の位置で止める。
   - **ts の型の中のかっこ**: ts で深さ 0 の `}` に当たったとき、その `}` の次（空白を飛ばして）が `>` `)` `,` `|` `&` `[` のどれか、または今分類している `{` そのものであり、かつ、対になる `{` の前（空白を飛ばして）が `:` `<` `,` `|` `&` `(` `[` `=>` のどれか、または単語 `extends`・`keyof` なら、型の中のかっこ（型リテラル）とみなし、止めずに、対になる `{` の前から走査を続ける（`async load(): Promise<{ ok: boolean }> {`、`load(): { ok: boolean } {`、`pick<T extends { id: string }>(x: T): void {` の頭を、メソッドの宣言の全体にするため。止めると、型リテラルの `{` がメソッドの範囲になり、本物の本体の中の分岐先がどの範囲にも入らなくなる）。`=>` と `[` は、関数の型と配列・タプルの型の中の型リテラルのため（`f(): (x: number) => { ok: boolean } {`、`f(): [{ a: number }] {`）。深さ 0 で `}` に当たるのは同じ論理行の中だけなので（前の行の `}` には、改行の規則で先に止まる）、前の文の矢印関数の本体 `=> { … }` をこの規則が拾うことは無い。**対になる `{` の前が `=>` のときだけは、`}` の次の条件を狭くする**: `}` の次が `>` `|` `&` `[` のどれか、または今分類している `{` そのもののときだけ、型の中のかっことみなす（`)` と `,` は入れない）。引数に渡す矢印関数の本体（`xs.forEach((x) => { … })`、`f((x) => { … }, y)`）は、`{` の前が `=>` で `}` の次が `)` か `,` になるので、型リテラルではなく今までどおり `closure` に分類する。逆に、対になる `{` の前が `:` のときは、`}` の次が `=>` でも型の中のかっことみなす（矢印のプロパティの戻り値の型: `parse = (s: string): { ok: boolean } => { … }`）。型リテラルの `{`（この条件に合う対の開きかっこ）は、下の表に当てず `member` にする。
   - 深さ 0 で改行に当たったら、「その改行の前の行（右の空白を除く）」を `prev`、「改行の後から `{` まで（左の空白を除く）」を `rest` として: `prev` が空なら止める。`prev` の末尾が `,` `&&` `||` `(` `[` `=` `+` `-` `*` `/` `?` `:` `->` `?:` `??` `.` のどれか、または `rest` の先頭が `.` `?.` `&&` `||` `?:` `??` `?` `:` `,` `)` `]` `+` `-` `*` `/` `->` `where` のどれかなら、続きの行なのでさらに後ろへ進む。そうでなければ、改行の次の位置で止める。
   - 止めた位置から `{` までの文字列の前後の空白を除いたものが `text`。`head_start` はその最初の文字の位置。
3. `text` を上から順に当てはめ、最初に合った種類にする（`P` = 外側のブロックの種類）。

| 順 | 条件（正規表現は `re.search`、`re.DOTALL`） | `kind` |
|---|---|---|
| 1 | `^else\s+if\b` | `if-then` |
| 2 | `^else$` | `if-else` |
| 3 | swift で `^guard\b.*\belse$` | `guard-else` |
| 4 | `\belse$` | `if-else` |
| 5 | kotlin で `->$` かつ `P == "switch-body"` | `^else\s*->$` なら `switch-default`、それ以外 `switch-case` |
| 6 | `(?:^\|[=(,]\s*\|\breturn\s+\|->\s*\|\bcase\b[^:]*:\s*\|\bdefault\s*:\s*)if\b`（`->` の後は kotlin の when の枝 `1 -> if (a) {`、`case …:`・`default:` の後は swift・ts の同じ行の `if`） | `if-then` |
| 7 | kotlin で `(?:^\|[=(,]\s*\|\breturn\s+\|->\s*)when\b`（`else -> when (y) {` を含む）、ts・swift で `(?:^\|\bcase\b[^:]*:\s*\|\bdefault\s*:\s*)switch\b` | `switch-body` |
| 8 | `^(?:for\|while)\b`、swift で `^repeat$`、kotlin・ts で `^do$` | `loop` |
| 9 | `^try$`、swift で `^do$` | `try-body` |
| 10 | `^catch\b` | `catch` |
| 11 | `^finally$` | `finally` |
| 12 | 関数の宣言（下の式）。ts の「メソッド」「矢印のプロパティ」の式は `P == "type"` のときだけ | `func`（`name` = 捕まえた名前） |
| 13 | 型の宣言（下の式） | `type`（`name` = 捕まえた名前） |
| 14 | `P == "type"` | `member`（プロパティの getter など。分岐先にしない） |
| 15 | それ以外 | `closure` |

関数の宣言の式:

- kotlin: `^(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|private|protected|internal|override|open|final|suspend|inline|operator|infix|tailrec|abstract)\s+)*fun\s+(?:<[^>]+>\s*)?(?:[\w.<>?, ]+\.)?(\w+)\s*\(`
- swift: `^(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|private|fileprivate|internal|open|final|override|static|class|mutating|nonisolated)\s+)*func\s+(\w+)\s*(?:<[^>]+>)?\s*\(`。`^(?:…修飾…)*(init|deinit)\b` は `name` を `init`・`deinit` にする
- ts（メソッド）: `^(?:(?:public|private|protected|static|async|override|abstract)\s+)*(?:(?:get|set)\s+)?(#?\w+)\s*(?:<[^>]*>)?\s*\(`（捕まえた名前が `if`・`for`・`while`・`switch`・`catch`・`return`・`function` のときは合わなかったことにする）
- ts（矢印のプロパティ）: `^(?:(?:public|private|protected|static|readonly)\s+)*(\w+)\s*(?::[^=]+)?=\s*(?:async\s*)?\([^)]*\)\s*(?::[^=]+)?=>$`
- ts（function）: `\bfunction\s+(\w+)\s*\(`

型の宣言の式: kotlin `\b(?:class|object|interface)\s+(\w+)`（`companion object` で名前が無ければ `Companion`）、swift `\b(?:class|struct|enum|extension|actor|protocol)\s+(\w+)`、ts `\b(?:class|interface|enum|namespace)\s+(\w+)`。

親から先に種類が決まるよう、ブロックは `open` の昇順で分類する。

### 11.3 メンバー関数と範囲

```python
@dataclass
class Extent:
    name: str            # 範囲の持ち主にする名前（契約のキーか、関数名か、ヘルパークラス名）
    kind: str            # "method" | "helper"
    start_line: int      # 1 始まり
    end_line: int
    start: int           # 文字の位置（範囲に入るかの判定に使う）
    end: int             # 含まない
    via: str             # "function" | "expression-body" | "alias" | "callback-one-hop" | "callback-closure" | "class"

def class_bodies(blocks, class_name, language) -> list[Block]
def member_functions(source, code, blocks, class_name, language) -> list[Extent]
def find_method(members, source, code, blocks, class_name, language, name, param_count, alias) -> Extent | None
```

`class_bodies`: `kind == "type"` で `name == class_name` のブロックすべて（swift の `extension <class_name>` も同じ式で入る）。

`member_functions`:

1. `class_bodies` の各ブロック `C` について、`parent` が `C` で `kind == "func"` のブロック `B` を範囲にする: `name = B.name`、`start = B.head_start`、`end = B.close + 1`、行は位置から数える、`via = "function"`。
2. kotlin だけ、本体が式の関数（`fun name(...) = …`）を足す: `member_lines(source, class_name, "kotlin")`（`class_scope.py:188`。メンバーの宣言が始まる行の 0 始まりの添字の集合）の各行について、その行から始まる文が kotlin の関数の式に合い、引数リストの対応する `)` の後（戻り値の型 `: T` を飛ばして）最初に現れる記号が `=` であるもの。範囲は、その行から「次のメンバーの行の 1 つ前（末尾の空行を除く）」まで。次のメンバーが無ければ、クラスの本体の閉じ括弧の 1 つ前の行まで。`via = "expression-body"`。
3. 同じ `name` が複数あってよい（多重定義）。`start` の昇順で返す。

`find_method(…, name, param_count, alias)`:

1. `alias`（`methodExtents` に書かれた関数名）があれば、その名前で 2 を行い、`via = "alias"`。見つからなければ `None`。
2. `name` に等しい範囲が 1 つ → それ。複数（多重定義）→ 引数の数（引数リストの深さ 0 の `,` の数 + 1、空なら 0）が `param_count`（spec の `params` の長さ。分からなければ `None`）に等しいものが 1 つならそれ、そうでなければ最初のもの（`notes` に `<name> is overloaded; the first declaration was taken`）。
3. 無ければ §11.4。

### 11.4 契約のキーが関数名でないとき（イベントのコールバック名）

Android・iOS の行は、利用者のハーネス越しに `invoke("<M>")` で呼ばれるので、契約のキー `M` が関数名とは限らない（`data.<M> = { … self?.private関数() }` のように配線されたコールバック名）。次の順で決める。

1. 設定の `methodExtents[<screen>][M]` があれば、その名前のメンバー関数（§11.3 の 1）。
2. クラスの本体の中で、`code` に対して `(?<!\w)M\s*=\s*\{` を探す（swift の `data.onRetryTap = {`、kotlin の `copy(onRetryTap = {` のどちらにも合う。`==` には合わない）。合った `{` のブロックを `W` とする。`W` がちょうど 1 つでなければ `None`。
3. `W` の中（`W.open`〜`W.close`）の `code` から、メンバー関数の名前 `N` への呼び出し `(?<![\w.])(?:self\?\.|self\.|this\.)?N\s*\(` を集める。
   - 違う `N` がちょうど 1 つ → その関数の範囲（`via = "callback-one-hop"`）。
   - 0 個か 2 個以上 → `W` 自体を範囲にする（`start = W.head_start`、`end = W.close + 1`、`via = "callback-closure"`）。
4. どれでも決まらなければ `None`。`notes` に `no source extent for <M> on <platform> — declare test.verify.<platform>.methodExtents.<screen>.<M>` と書く。そのキーは `extents` に入らず、ビューアでは未計測になる。

web では、行が ViewModel のメソッドを名前で直接呼ぶので、1〜3 は使わない（見つからなければ `None`）。見つからなかったときは、web でも `notes` に `no source extent for <M> on web` と書く（`methodExtents` の案内は付けない。web はこの設定を使わない）。書かないと、その中の分岐先が `arms outside any extent: <n>` の数にだけ入り、どのメソッドの分が落ちたかが分からない。**web の限界**: 波括弧の無い矢印のプロパティ（`onBack = () => this.router.back();`）は、ブロックが無いので範囲にならない（その中の三項や `&&` の分岐先は数えない。ビューアでは、そのメソッドの実装の範囲が未計測と出る）。範囲に入れたいときは、本体を波括弧で書く（`onBack = () => { this.router.back(); }`）か、メソッドにする。この限界は L4 の手順書に書く（§22）。

### 11.5 `extents` に入れるもの

`unexecuted.measured` が真のときだけ作る（偽なら `extents: []`。分岐先の数が分からないため）。

**範囲にするのは、その実行の実装ファイル（§9.2 で `implementation` として入れたファイル）の中のものだけ**。下の探し方で見つけたファイルが実装ファイルに入っていなければ（実行された行が 0 のファイル。interface・protocol だけのファイル、この画面のテストが通らないクラス、ViewModel の候補のうち動かなかった方）、そのファイルからは範囲を作らない。01 の X10 が `extents[].path` を `inputs.files` の中に限るためで、作ると書く側の検査が記録を断り、その組が毎回 `cannot_start` になる。動かなかったクラスは、ビューアではテスト範囲の外として出る（02 の 6.10）。

**ViewModel**（ViewModel のファイルがあるとき。クラス名は `<metadata.name>ViewModel`）

1. `members = member_functions(…)`。
2. 契約のキー（`branchContracts.methods` のキー、spec の順）ごとに `find_method`。見つかったら `owner = {"kind": "method", "name": <契約のキー>}`、`contracted = true`。
3. `dataFlow.viewModel.methods[]` の名前（契約のキーでないもの、spec の順）ごとに `find_method`。見つかったら `contracted = false`。
4. `members` のうち、2・3 で使われなかった範囲（`start`・`end` が同じものは使われたとみなす）を、関数名を `owner.name` にして足す（`contracted = false`）。spec に書かれていないメンバー関数の中の分岐先も落とさないため。初期化と後始末は入れない（Swift の `init`・`deinit`、TypeScript の `constructor`。Kotlin の `init { }` と `constructor` は `fun` でないので、もともと `members` に入らない。3 つのプラットフォームで部品の並びをそろえるため）。

**ViewModel 以外のクラス**（01 の §6.6 の「spec が名前を挙げるクラス」。`owner.kind` は `helper`）

対象の名前 `T` と `contracted` は次の 2 つの集まりの和（同じ名前は 1 度。両方にあれば `contracted = true`）:

- `unitContracts[].target`（`_app` は app contracts spec の target）→ `contracted = true`
- `dataFlow.useCases[].name`・`dataFlow.repositories[].name`（`_app` には無い）→ `contracted = false`

名前ごとに:

1. ファイル: §8 の `files` の中で名前が `T.<拡張子>` のもの。無ければ `sourceRoots` の下で同じ名前のもの（§9.3 の探し方）。無ければ入れない（`notes` には書かない。spec にあってもソースの無いクラスはふつうにある）。
2. `class_bodies(blocks, T, language)` の各ブロックを 1 件にする: `owner = {"kind": "helper", "name": T}`、`start = head_start`、`end = close + 1`、`via = "class"`。型の宣言が見つからなければ入れない。

**spec に無いクラス**（01 の §6.6 の (c)）: その実行の実装ファイル（§9.2 で `implementation` として入れたファイル）で宣言されたクラスのうち、ViewModel と上の 2 つの集まりに無いものを足す。`class_bodies(blocks, T, language)` の各ブロックを 1 件にし、`owner = {"kind": "helper", "name": T}`、`contracted = false`、`via = "class"`。宣言の見つけ方は §11.2 のブロックのうちクラスの種類（ts は `class`、kotlin は `class`・`object`、swift は `class`・`struct`・`enum`・`actor`。swift の `extension` は宣言として数えず、同じ名前の型の宣言が実装ファイルの中にあるときだけ、その型の範囲に足す。`extension String { … }` のように、ほかで宣言された型の拡張は範囲にしない。その中の分岐先は §12.5 の 1 で捨てられ、`notes` の数に入る）。

**除くもの**（01 の §6.6 の (d)）: 画面の記録（`_app` 以外）では、app contracts spec の `unitContracts[].target` のクラスを宣言するファイルの範囲を作らず、その中の分岐先は §12.5 の 1 で捨てる（その分岐先は `_app` の記録が持つ）。そのファイルも `inputs`（`implementation`）と `scope.real` には入る。

1 件の形:

```jsonc
{ "path": "web/src/viewmodels/RegisterViewModel.ts",
  "owner": { "kind": "method", "name": "onSubmit" },
  "startLine": 51, "endLine": 96, "contracted": true,
  "armsTotal": 12, "armsUnexecuted": 1 }
```

`armsTotal`・`armsUnexecuted` は §12.5 で入れる。並びは `path` のバイト順、同じファイルの中は `startLine` の昇順（01 の §6.6）。

---

## 12. `unexecuted`（実行されなかった分岐）

### 12.0 位置の数え方

記録の位置（`unexecuted.branches[].start`・`end`）は、行が 1 始まり、列が 1 始まりで**行頭からの UTF-16 の符号単位**（01 の §6.6）。計測の道具が返す位置の単位はそれぞれ違うので、読んだらすぐ `source` の中の添字（Python の `str` の添字 = コードポイントの位置）に直し、記録に書くときだけ記録の単位に戻す。`code[…]` の参照（§12.2・§12.4・§12.6）は、すべてこの添字で行う。

```python
def to_index(source: str, line: int, column: int, unit: str) -> int
    """unit: "utf16-0"（列が 0 始まりの UTF-16 の符号単位）・"utf16-1"・"utf8-1"（列が 1 始まりの UTF-8 のバイト）。
    行の終わりを超える列はその行の改行の位置に丸める。"""
def to_record(source: str, index: int) -> tuple[int, int]
    """(行, 1 始まりの UTF-16 の列)。"""
```

| 道具 | 行 | 列 |
|---|---|---|
| vitest（`coverage-final.json`） | 1 始まり | `utf16-0`（JavaScript の文字列の位置。`end` は含まない位置。§20 の試作 W1 の (e)） |
| JaCoCo | 1 始まり | 無い（行単位） |
| `llvm-cov export` | 1 始まり | `utf8-1`（未確認。§20 の試作 I2 の (b) で確かめ、違えば表を直す。`end` は含まない位置） |

### 12.1 共通の形

```python
@dataclass
class Arm:
    path: str
    start: int                 # source の添字（§12.0）
    end: int                   # 含まない
    kind: str                  # 記録の kind の値
    precision: str             # "arm" | "line"
    count: int                 # 0 = 実行されなかった
    origin: str                # 出どころ。抑制の判定に使う（各節に書く）
    contain_end: int | None = None   # §12.5 の 5 の「含む」の判定にだけ使う終わり。None なら end
```

行単位（`precision = "line"`。Android）の分岐先は、`start` = その行の最初の空白でない文字の添字、`end` = その行の改行の添字にし（持ち主と含む関係の判定に使う）、記録には `start = {"line": <行>, "column": null}`、`end = {"line": <同じ行>, "column": null}` と書く（01 の §6.6。列は書かない）。`precision = "arm"` の分岐先は `to_record` で列まで書く。

対象のファイルは、`extents` を持つファイル（ViewModel と、§11.5 の ViewModel 以外のクラス）だけ。

### 12.2 web の分岐先（`branchMap`・`fnMap`・`statementMap`）

`v` = そのファイルの `coverage-final.json` の値。位置 `loc` から範囲へ: `R(loc) = (to_index(source, loc.start.line, loc.start.column, "utf16-0"), to_index(source, loc.end.line, loc.end.column, "utf16-0"))`。`loc.end` に行が無いときは、`end` = 開始行の改行の添字。`loc.end` に行はあるが桁が `null` のときは、`end` = その行の改行の添字（vitest 4.1 の実際の出力は、終わりの桁がどれも `null` になる。§20 の W1 の結果）。

1. `v.branchMap` の各 `id`（`bm = v.branchMap[id]`、`counts = v.b[id]`、`locs = bm.locations`）:

   | `bm.type` | 作る分岐先（`count` は `counts[i]`、`origin` は `bm.type`） |
   |---|---|
   | `if` | `locs[0]` → `if-then`（範囲 `R(locs[0])` = `if` 文の全体。01 の §6.6）。`locs[1]` に行があれば `if-else`（範囲 `R(locs[1])`）、無ければ `if-implicit-else`（範囲 = `bm.loc.start` からその行の改行まで）。下の「else if」と「then 側の終わり」も見る |
   | `cond-expr` | `locs[0]` → `ternary-then`、`locs[1]` → `ternary-else` |
   | `binary-expr` | `i ≥ 1` の `locs[i]` → `logical-rhs`（`locs[0]` は分岐先にしない） |
   | `switch` | 各 `locs[i]` → `code` のその位置が `default` で始まれば `switch-default`、そうでなければ `switch-case` |
   | `default-arg` | `locs[0]` → `logical-rhs` |
   | そのほか | 作らない |

   - **else if**: `if-else` の範囲 `R(locs[1])` が、同じファイルの別の `if` の項目の `R(locs[0])` と同じ（`else if` の後ろの `if` 文）なら、その `if-else` は作らない（後ろの `if` の分岐先がその道を表す。作ると同じ道を 2 度数える）。
   - **then 側の終わり**: `if-then` の `contain_end` = `locs[1]` に行があれば、`R(locs[1])` の開始から後ろ向きに空白を飛ばして当たる単語 `else` の開始の添字（then 側の本体の終わり）。無ければ `None`（`if` 文の終わり = then 側の終わり）。§12.5 の 5 で、実行されなかった `if-then` が else 側の分岐先を「含む」と読まないため。

2. catch: `blocks(code, "ts")` の `kind == "catch"` のブロックごとに、開始位置がブロックの中にある `statementMap` の文を集める。1 つも無ければ作らない。あれば `catch`（範囲 = ブロックの `{` から `}` の次まで、`count` = それらの `s` の最大値、`origin = "catch"`）。
3. クロージャ: `v.fnMap` のうち `name` が `^\(anonymous_\d+\)$` のものを `closure`（範囲 `R(fn.loc)`、`count = v.f[id]`、`origin = "fn"`）にする。
4. `precision` はすべて `"arm"`。

`branchMap` に無いもの（`?.`、0 回のループ、`await` が失敗した後の続き）は分岐先にしない。プロジェクトが書いた無視コメント（`istanbul|v8|c8 ignore …`）の範囲は、vitest が出力から除くので現れない。

### 12.3 Android の分岐先（JaCoCo の行 + ソースのブロック）

JaCoCo の XML は行ごとの値しか持たない（`mi`/`ci` = 実行されなかった/された命令、`mb`/`cb` = 実行されなかった/された分岐）。分岐先の範囲はソースのブロックから補う。`L[n] = (mi, ci, mb, cb)`（無い行は 4 つとも 0）。範囲 `E` ごとに:

1. **複数行のブロックの分岐先**: `E` の中のブロック（`E` 自身を除く）で、`kind` が `if-then`・`if-else`・`switch-case`・`switch-default`・`catch`・`closure` のどれかで、`{` の行より `}` の行が後のもの。
   - 本体の行 = `{` の行と `}` の行の間の行。そのうち `mi + ci > 0` の行が「実行できる行」。1 行も無ければ作らない。
   - `count` = 実行できる行のどれかが `ci > 0` なら 1、そうでなければ 0。
   - 範囲 = `{` から `}` の次まで。`precision = "arm"`、`origin = "block"`。
2. **1 行の when の枝**: `switch-body` のブロックの直下（より内側のブロックに入っていない位置）の行で、`code` のその行が `^\s*(?:else|[^{}]+?)\s*->\s*\S` に合い、行末が `{` でないもの。`mi + ci == 0` なら作らない。`kind` は `else` で始まれば `switch-default`、そうでなければ `switch-case`。`count` = `ci > 0` なら 1、そうでなければ 0。範囲 = その行。`precision = "arm"`、`origin = "entry"`。
3. **行単位**: `E` の中の行 `n` で `mb > 0` かつ `cb > 0` のもの（その行の分岐の一部だけが実行された）。
   - `k` = 1・2 の分岐先のうち `count == 0` で、**条件の行**が `n` のものの数。条件の行は、`if-then` はその頭の `if` のある行、`if-else` は同じ if 文の `if-then` の頭の `if` のある行（`else` の直前で閉じるブロック）、`switch-case`・`switch-default` はその枝の頭の行と、外側の `switch-body` の頭（`when` のある行）の 2 つ、`catch`・`closure` は無し。
   - `mb − k ≤ 0` なら作らない（1・2 の分岐先で説明がつく）。
   - それ以外は 1 件作る。`code` のその行に `&&`・`||`・`?:`・`?.` が無く、その行が else を持たない `if-then` の条件の行で、その `if-then` の `count` が 1 なら `kind = "if-implicit-else"`、そうでなければ `kind = "line-partial"`。`count = 0`、範囲 = その行、`precision = "line"`、`origin = "line"`。
4. `mb + cb > 0` で `mb == 0` の行（分岐が全部実行された行）は、数えるためだけに `count = 1` の `line-partial`（`origin = "line"`）を作る。ただし 1・2 の分岐先の条件の行であるものは作らない。

`mb > 0` かつ `cb == 0` かつ `ci > 0` の行は起こらない（条件を実行すればどちらかの分岐は通る）。`ci == 0` の行は、それを含む 1・2 の分岐先が受け持つ。

### 12.4 iOS の分岐先（region）

Swift には分岐の記録が無いので、region の `count == 0` を使う。ファイルの `Region` ごとに、`code` の `start` の位置を見て種類を決める（下の表を上から順に見て、最初に合った行）。レコード名のマーク `tag`: 名前の中の最後の `fu\d*_`・`fU\d*_`・`fA\d*_` をそれぞれ `"fu"`（暗黙のクロージャ）・`"fU"`（明示のクロージャ）・`"fA"`（既定の引数）、名前が `vpfi` で終われば `"vpfi"`（プロパティの初期値）、どれでもなければ `"body"`。

| 条件 | 作る分岐先 |
|---|---|
| `tag` が `"vpfi"` か `"fA"` で `first_in_record` | `closure`（`origin = tag`）。§12.6 の規則 2 で抑制される |
| `first_in_record` で `tag == "body"` | 作らない（関数の本体） |
| `first_in_record` で `tag == "fU"` | `closure`（`origin = "fU"`） |
| `first_in_record` で `tag == "fu"` | `start` の前（空白を飛ばして）の `code` が `&&`・`\|\|`・`??` で終わるなら `logical-rhs`、そうでなければ作らない（`@autoclosure` の引数。`fatalError("…")`・`precondition(…, "…")`・`assert(…, "…")` の文がこの形で出る。書いた人が分岐として書いたものではなく、その文が使われない限り 0 のままなので、作ると `armsTotal` と「仕様にない分岐」が増えるだけになる。§20 の I2 の結果） |
| `code[start] == "{"` | そのブロックの `kind` が `if-then`・`if-else`・`guard-else`・`catch` ならその種類。`loop`・`try-body`・`func`・`type`・`member`・`switch-body`・`finally`・`closure` なら作らない |
| `code` の `start` からが `^case\b` / `^default\b` | `switch-case` / `switch-default` |
| `start` の前（空白を飛ばして）が `?` 1 文字（`??`・`?.` でない） | `ternary-then` |
| `start` の前（空白を飛ばして）が `:` で、同じレコードの `ternary-then` の `end` がその `:` の位置以下 | `ternary-else` |
| そのほか（`try` の後の続き、条件の式など） | 作らない |

`precision = "arm"`、`count` = region の `count`、`origin` は表に書いた以外は `"region"`。

**else の無い if**: `if-then` の分岐先 `T` ごとに、同じファイルの region `C` で、`C.end ≤ T.start` かつその間の `code` が空白だけ、かつ `C.start` の前（空白を飛ばして）が単語 `if` であるものを探す（条件の region）。`C` があり、`T` のブロックの `}` の後（空白を飛ばして）が `else` でなければ、`if-implicit-else` を 1 つ作る: 範囲 = `if` の位置から `T.start` まで、`count = C.count − T.count`（負なら 0）、`origin = "region"`。`C` が見つからなければ作らない。

### 12.5 持ち主・重なり・数

1. 分岐先ごとに持ち主を決める: `start` の位置を含む範囲（§11.5）。複数あれば行数の少ないもの。どの範囲にも入らない分岐先は捨てる（`notes` に `arms outside any extent: <n>`）。`closure` の分岐先が持ち主の範囲の本体そのもの（分岐先の `end` が範囲の `end` と同じ）なら分岐先にしない（矢印のプロパティのメソッドや、§11.4 のコールバックの本体を、自分自身の分岐先にしないため）。
2. 抑制の理由を全部の分岐先について決める（§12.6）。
3. **`closure` は実行されなかったときだけ数える**（`count > 0` の `closure` は捨てる。`launch { }` や `Task { }` があるだけでは「分岐あり」にしない）。
4. `armsTotal` = その範囲の分岐先のうち抑制されていないものの数。範囲（`start`・`end`）がまったく同じ分岐先は 1 つと数える（どれを残すかは 5 と同じ選び方）。**ただし、同じ `if` から作った `if-then` と `if-implicit-else` は、範囲が同じでも別々に数える**（web の 1 行の `if`（`if (x) return;`）では、`if-then` の範囲（`if` 文の全体）と `if-implicit-else` の範囲（`if` の頭からその行の改行まで）が同じになるが、2 つは別の道である。§21.3 の `onSubmit` の 8 は、7 行目と 17 行目をそれぞれ 2 つと数えた数）。1 つと数えるのは、同じ場所が 2 つの形で現れたとき（例: 三項の then 側がそのまま無名の関数で、`ternary-then` と `closure` が同じ範囲になる）。**`precision` が違う分岐先も、範囲が同じでも別々に数える**（Android の 1 行の when の枝（`precision: "arm"`）と、その行の行単位の分岐先（`"line"`）は、どちらもその行の全体を範囲にするが、枝そのものと、枝の中の `?:` などの別の分岐である。1 つにまとめると、枝が抑制されたときに行単位の方が `armsTotal` に入らず、`armsUnexecuted` だけに入って、`armsUnexecuted > armsTotal` になる）。
5. 実行されなかった分岐先（`count == 0`）のうち、**別の実行されなかった分岐先に含まれるもの**は捨てる（外側の 1 件で足りる）。ただし、同じ `branchMap` の項目から作った分岐先どうしは、範囲が重なっていても互いを含まないとする（1 つの分岐の別々の道であって、入れ子ではない。終わりの桁が `null` の出力では、同じ行の `ternary-then` と `ternary-else` がどちらも行末まで伸び、else が then の中に入った形に見えるため）。**終わりの桁が `null` だった式の分岐先（`ternary-then`・`ternary-else`・`logical-rhs`）は、同じ行で始まるほかの分岐先を含まないとする**（本当の終わりが分からず、行末まで伸ばしてあるだけなので。`a && b ? 1 : 2` で `b` も `1` も実行されなかったとき、`b` の範囲が `1` を含む形に見えるが、2 つは入れ子ではない。次の行以降で始まる分岐先は、今までどおり含む。`if-then`・`if-else`・`switch-case`・`catch`・`closure` のようなブロックの分岐先は、終わりの行が分かっているので、今までどおり中の分岐先を含む）。分岐先 B の「含む範囲」は `[B.start, B.contain_end or B.end)`。A が B に含まれる = `B.start <= A.start` かつ `A.end <= (B.contain_end or B.end)` で、しかも 2 つの位置の組が同じではない（同じ範囲は互いを含まない）。範囲がまったく同じ実行されなかった分岐先が 2 つ以上あるときは、作った順（web は `branchMap` の id の昇順・`locations` の順、Android は §12.3 の 1 → 2 → 3、iOS は region の順）で最初のものだけを残す。
6. `armsUnexecuted` = 5 の後に残った、抑制されていない分岐先のうち、4 で `armsTotal` に数えたものの数（必ず `armsUnexecuted <= armsTotal` になる。01 の X11）。この数は「報告する件数」で、実行されなかった分岐先の総数ではない（5 で、外側の 1 件に含まれるものを落としている。1 度も通らなかった `if (x) return;` は、`armsTotal` 2・`armsUnexecuted` 1 で、`if-then` の 1 件だけが出る。複数行の `if` でも同じ）。
7. 5 の後に残った分岐先（抑制されたものも含む）が `unexecuted.branches`。並びは `path` のバイト順、同じファイルの中は記録の `(start.line, start.column)` の昇順（列が `null` のものは 0 として。01 の §6.6）。

### 12.6 抑制の規則

消さずに `suppressed` に理由を書く。上から順に当てはめ、最初に合った 1 つを書く。合わなければ `null`。

```jsonc
"suppressed": { "rule": "generated", "reason": "inside a GENERATED_CODE marker region" }
```

1. **`generated`** — 生成コード。
   - ファイルの先頭 400 文字以内に `@generated` がある → 理由 `the file is @generated`。
   - 分岐先の開始行が、手書きのファイルの中の生成領域にある: `>>> GENERATED_<NAME>_START` を含む行から、同じ `<NAME>` の `>>> GENERATED_<NAME>_END` を含む行まで（`<NAME>` は `[A-Z_]+`）→ 理由 `inside a GENERATED_<NAME> marker region`。
2. **`compiler`** — コンパイラが作る分岐。
   - web: `origin == "default-arg"` → 理由 `default argument`。
   - Android: `origin == "line"` で、`code` のその行（when の枝の行なら、先頭の `… ->` を除いた残り）に `if`・`else`・`when`・`->`・`?:`・`&&`・`||`・`while`・`for`（単語は単語境界つき）のどれも無い → 理由 `no branch syntax on the line`（その行に `?.`・`!!`・`as?` があれば理由 `safe-call or cast nil arm`。ほかの 2 プラットフォームでは見えない分岐先なので揃える）。
   - Android: 分岐先が、宣言に `inline` の付いた関数のブロックの中にある → 理由 `inline function body`（呼び出し元に展開された写しだけが実行され、宣言の行は実行されなかったと読まれるため）。
   - iOS: `origin` が `"vpfi"` → 理由 `property initializer`、`"fA"` → 理由 `default argument`。
3. **`logging`** — ログだけの分岐先。分岐先の本体（下の定義）に文が 1 つ以上あり、そのすべてが、その言語のログ・アサートの呼び出しで始まる → 理由 `the arm only logs`。（iOS の `@autoclosure` の引数は、§12.4 で分岐先にしないので、この規則の対象にならない。）
   - ts: `console\.(?:log|debug|info|warn|error|trace)\(`、`logger\.\w+\(`
   - kotlin: `Log\.[vdiwe]\(`、`Timber\.\w+\(`、`println\(`、`[Ll]ogger\.\w+\(`
   - swift: `print\(`、`debugPrint\(`、`NSLog\(`、`os_log\(`、`[Ll]ogger\.\w+\(`、`assert\(`、`assertionFailure\(`
4. **`unreachable`** — 到達しない前提の分岐先。分岐先の本体の最初の文が次で始まる → 理由 `the arm cannot be reached by construction (<呼び出し名>)`。
   - ts: `assertNever\(`、`unreachable\(`
   - kotlin: `error\(`、`TODO\(`
   - swift: `fatalError\(`、`preconditionFailure\(`
5. **`marker`** — 明示のマーク。分岐先の開始行か、その 1 つ上の行（マスクする前のソース）に `jsonui-verify: ignore <理由>` がある（`jsonui-verify:\s*ignore\s+(\S.*?)\s*(?:\*/)?\s*$`）→ 理由はその文。理由の無いマークは効かない（`tags` に `marker-without-reason` を足す）。マークは、開始行が合う分岐先の全部に当たる（`if` の上に置けば、その `if` の `if-then` と、同じ所で始まる `if-implicit-else` の両方。else なしの側は自分の行を持たないので、これが唯一のマークの付け方になる。`else { … }` の側は、その `else` の行で始まるので、`if` の上のマークは当たらない）。

**消さないもの**: 早期 return、guard の else、再スロー。これらは `tags` でマークを付けるだけで、`suppressed` は `null`。

規則ごとの試験（`test_verify_unexecuted.py`。「合う例」は抑制され、「合わない例」は `suppressed` が `null`）:

| 規則 | 合う例 | 合わない例 |
|---|---|---|
| 1 `generated` | kotlin: `// >>> GENERATED_CODE_START` の行と `// >>> GENERATED_CODE_END` の行の間にある `"email" -> copy(email = v as? String ?: email)` の行の `line-partial` | 同じ行をマークの外に置いたもの。`START` と `END` の名前が違う組（`GENERATED_CODE_START` と `GENERATED_DISPLAY_LOGIC_END`）の間 |
| 2 `compiler` | web: `default-arg` の分岐先。Android: §21.4 の 14 行目（`?.` だけ）、`val enabled = !loading` の行の `line-partial`（分岐の構文なし）、`inline fun` の中の分岐先。iOS: ヘルパークラスの `var cache = [String: Int]()` の初期値のレコード（`vpfi`）で `count` 0 | Android: `val name = input ?: return` の行（`?:` がある）。web: `binary-expr` の 2 つ目（`a ?? b` の `b`） |
| 3 `logging` | §21.3 の 20 行目（`console.warn(…)` だけの else）、§21.4 の 18 行目（`else -> Log.w(…)`）、swift の `if debug { print("x") }` の then 側、かっこの中で折り返したログの呼び出しだけの else | swift の `guard ready else { print("skip"); return }`（`return` がある。`tags` は付かない）。本体が空の `catch {}`（文が無い） |
| 4 `unreachable` | §21.4 の 20 行目（`error("unexpected")`）、§21.5 の 19 行目（`fatalError(…)`） | `throw error;`（再スロー。`tags: ["defensive"]` だけ）。`return fatalErrorCount`（呼び出しでない） |
| 5 `marker` | §21.3 の、17 行目の上に `// jsonui-verify: ignore ApiError 以外は上位で処理する` を足した例 | `// jsonui-verify: ignore`（理由なし。`tags` に `marker-without-reason`）。2 行上に置いたマーク |

分岐先の本体: `code[start] == "{"` ならそのブロックの中身。web の `if-then` は、`if` の後の対応する `)` の次が `{` ならそのブロックの中身、そうでなければ次の `;` か行末まで。`switch-case`・`switch-default` は先頭の `case …:`・`default:`・`… ->` を除いた残り（残りが、空白を除いて `{` で始まり、対の `}` で終わるなら、そのかっこの中身。`default: { console.warn("x") }` の本体を、かっこごと 1 つの文にしない）。`if-implicit-else`・`line-partial` は本体なし（規則 3・4 は当てはめない）。そのほかは範囲の文字列。文は `;` と、かっこ（`(`・`[`・`{`）の深さが 0 の所の改行で区切り、空のものと `{`・`}` だけのものを除く（かっこの中の改行では区切らない。整形で折り返した `console.warn(\n  "…",\n  error.status,\n);` を 1 つの文として読むため）。規則 3・4 では、文の先頭の `await `・`return `・`_ = ` を除いてから比べる。`tags` の `early-exit` と `defensive` の `throw` は、除く前の文で見る。

`tags`（文字列の配列、この順）:

| tag | 条件 |
|---|---|
| `early-exit` | 本体に文が 1 つ以上あり、そのすべてが `^(?:return\|break\|continue)\b` |
| `defensive` | 本体の最初の文が `^throw\b`、または規則 4 の呼び出し |
| `logging` | 規則 3 に合う |
| `marker-without-reason` | 上のとおり |

### 12.7 記録の 1 件

```jsonc
{ "id": "8a8e9aa31c292732ae987f45ab7e9e55b7b5bcad",
  "path": "web/src/viewmodels/RegisterViewModel.ts",
  "start": { "line": 17, "column": 7 }, "end": { "line": 17, "column": 53 },
  "kind": "if-then", "precision": "arm",
  "excerpt": "if (!(error instanceof ApiError)) throw error;",
  "owner": { "kind": "method", "name": "onSubmit" },
  "tags": ["defensive"], "suppressed": null }
```

- `excerpt`: 開始行のソースの前後の空白を除いたもの。Unicode のコードポイントで 200 文字を超えた分を捨てる（省略のマークは付けない。01 の §2.4・§6.6）。
- `id`: `record.branch_id(path, owner.kind, owner.name, kind, excerpt, occurrence)`（01 の §6.6・§13.1。sha1 の 16 進 40 桁）。`occurrence` = 同じ記録の中で `path`・`owner.kind`・`owner.name`・`kind`・`excerpt` の 5 つが同じ分岐先を `(start.line, start.column)` の昇順（列が `null` のものは 0 として）に並べたときの 0 始まりの位置。行番号は入らないので、上の行が増減しても変わらない。
- 例の `id` は `branch_id("web/src/viewmodels/RegisterViewModel.ts", "method", "onSubmit", "if-then", "if (!(error instanceof ApiError)) throw error;", 0)` の値。

`unexecuted` 全体:

```jsonc
"unexecuted": { "measured": true, "reason": null, "branches": [ … ] }
```

`measured` が偽のときは `reason` に理由（§8 の文）、`branches` は `[]`。

---

## 13. `responses`（レスポンスのカバレッジ）

既存の `contracts coverage` が、操作 × ステータスを 1 つずつ区分けしている（`CC:509` `evaluate_screen` の最後の「the partition」）。ただし結果には件数と、区分けの一部（`uncovered`）しか残らない。区分けを 1 件ずつ残し、それを写す。

### 13.1 `evaluate_screen` に足すもの

`ScreenResult`（`CC:343`）に 1 つ足す（`unmeasured_items`、`CC:370` の直後）。

```python
#: One entry per (ViewModel method or None, operation, status) the partition
#: placed: {"method", "op", "route_method", "route_path", "status", "state",
#: "by", "reason", "branch"}. `state` is covered | excluded | uncovered |
#: unmeasured | not-evaluated. An operation that could not be measured at all
#: has one entry with status None.
status_items: list = field(default_factory=list)
```

`evaluate_screen` の中で次を足す。既存の件数・`uncovered`・終了コードは変えない。

1. 行が答えるステータスを集めている所（`CC:778` の `covered.setdefault(…).append(kind)`）の次の行に、`covered_rows.setdefault((row.method, key, status), []).append(row.number)` を足す（`covered_rows: dict = {}` は `covered` の宣言の隣に置く）。
2. 補助関数（`evaluate_screen` の中の入れ子の関数）:

   ```python
   def item(method, key, status, state, by=None, reason=None, branch=None):
       endpoint = endpoints[key]
       res.status_items.append({
           "method": method, "op": _op_name(names_of, key, endpoint),
           "route_method": endpoint["method"], "route_path": endpoint["path"],
           "status": status, "state": state, "by": by, "reason": reason, "branch": branch})
   ```

3. 到達した操作の区分け（`CC:862`〜`CC:883` の `for status in statuses:` の各枝）で 1 件ずつ:

   | 既存の枝 | 足す呼び出し |
   |---|---|
   | `status == "default"`（`CC:864`） | 足さない（`default` はステータスではない） |
   | `_no_scenario(…)`（`CC:866`） | `item(method, key, status, "unmeasured", reason="no scenario")` |
   | `status in answered`（`CC:869`） | `item(method, key, status, "covered", branch=min(covered_rows[(method, key, status)]))` |
   | `(method, key, status) in exclusions`（`CC:874`） | `x = exclusions[(method, key, status)]`、`item(method, key, status, "excluded", by=x.by, reason=x.reason)` |
   | not evaluated（`CC:877`） | `item(method, key, status, "not-evaluated", reason="a row for this operation could not be bound")` |
   | uncovered（`CC:881`） | `item(method, key, status, "uncovered", reason="partial" if rows_answering else "default-only")`（`rows_answering` は `CC:860`。既存の `uncovered[].kind` と同じ値。01 の §6.7） |

4. どのメソッドも到達しない操作の区分け（`CC:892`〜`CC:910`）:
   - `key in unreached`（`CC:893`）: 各ステータス（`default` を除く）に `item(None, key, status, "excluded", by=None, reason=unreached[key].reason)`（01 の §6.7: `unreachedOps` による除外は `by` が `null`。`by` の列挙は `unit`・`unreachable`・`unexpressible`・`null` だけで、読む側が `by: null` の `excluded` を `unreachedOps` と読む）。
   - それ以外: `_no_scenario` の枝（`CC:905`）は `item(None, key, status, "unmeasured", reason="no scenario")`、uncovered の枝（`CC:909`）は `item(None, key, status, "uncovered", reason="unattributed")`。`default` は足さない。
5. 測れなかったエンドポイント（`CC:575`〜`CC:600` の `evaluable` を作るループ）:
   - モックが無い（`no_mock` の枝）: `item(None, key, None, "unmeasured", reason="no mock")`
   - OpenAPI に無い（`not_in_openapi` の枝）: `item(None, key, None, "unmeasured", reason="not in OpenAPI")`
   - `dataFlow` のメソッドに結び付いていないエンドポイント（`unbound` のループ、`CC:555`〜`CC:562`）は `endpoints` に無いので、`res.status_items.append({"method": None, "op": label, "route_method": endpoint["method"], "route_path": endpoint["path"], "status": None, "state": "unmeasured", "by": None, "reason": "unbound endpoint", "branch": None})`。
6. そのプラットフォームに無い画面・エンドポイント（platform-excluded）は足さない。

`to_json`（`CC:1306`）の画面ごとの辞書に `"statuses": [dict(i) for i in s.status_items]` を足す（`"unmeasured"` の行、`CC:1327` の次）。`contracts coverage --json` の出力にキーが 1 つ増えるだけで、既存のキーは変わらない。

### 13.2 記録への写し方

0. **`openapi`**: `mock.swagger`（文字列か配列）の各項目を `load_project`（`CC:228`）と同じに解決し（相対なら app のディレクトリから、`.resolve()`）、ファイルとして存在するものごとに `{"path": record.record_path(<それ>, repo_root), "sha256": record.sha256_file(<それ>)}`。`path` のバイト順。`mock.swagger` が無い・どれも存在しないなら `[]`。この一覧は `measured` が真のときだけ書く。偽のときは `openapi: []`（01 の X8。書く側の厳しい検査が求める）。sha256 は §9.4 の 1 で取り（branchContracts のある画面だけ）、`measured` が真で `openapi` に載せたものだけを §9.4 の 3 の「実行中に変わった」の確かめに入れる。**`inputs.files` には入れない**（01 の §4.1。API の文書の変更で全部の画面の記録が古くならないようにする）。ビューアは API のレスポンスの鮮度をこの一覧だけで判定する。`verify status` は `responses` を判定に使わない（§17）。
1. `report = run_coverage(app_dir, platforms=[platform], screen=screen)`（`CC:1109`）。`CannotStart`（`mock.swagger` が無い など）か `CoverageTotalsError` なら `{"measured": false, "openapi": [], "ops": []}`、`notes` に `responses: <例外の文>`。
2. `doc = to_json(report)`。`doc["platforms"][0]["screens"]` から `spec == screen` の要素 `s` を取る。無い（そのプラットフォームに無い画面）か、`s["not_evaluated_reason"]` があれば `{"measured": false, "openapi": [], "ops": []}`。

記録の `responses` は `{"measured": …, "openapi": [ … ], "ops": [ … ]}`（キーはこの順。`openapi` は `measured` が真のときだけ 0 の一覧、偽なら `[]`）。下の 1 件の例と §21.8 の形。
3. `s["statuses"]` を `(method, op)` ごとにまとめる（最初に現れた順）。1 組が `ops` の 1 件:

   ```jsonc
   { "op": "createUser", "method": "POST", "path": "/members", "viewModelMethod": "onSubmit",
     "statuses": [
       { "status": "201", "state": "covered",  "by": null, "reason": null, "branch": 3 },
       { "status": "409", "state": "covered",  "by": null, "reason": null, "branch": 4 },
       { "status": "422", "state": "covered",  "by": null, "reason": null, "branch": 5 },
       { "status": "500", "state": "excluded", "by": "unreachable", "reason": "サーバーは 500 を返さない", "branch": null },
       { "status": "503", "state": "covered",  "by": null, "reason": null, "branch": 5 }
     ] }
   ```

   - `method`・`path` は `route_method`・`route_path`。`viewModelMethod` は `method`（`None` なら `null`）。
   - `status` が `None` の要素（操作ごと測れなかった）は `statuses` に入れない。その操作は `statuses: []` になり、`notes` に `responses: <op> is unmeasured (<reason>)` と書く。ビューアは、ステータスが 0 件の操作を未計測として出す。
   - `statuses` は `status` の文字列の昇順。`default` は入らない（`evaluate_screen` が足さない。01 の §6.7）。
4. `measured` は、1・2 で偽にならなければ `true`。
5. branchContracts の無い画面と `_app` は `{"measured": false, "openapi": [], "ops": []}`（`run_coverage` は呼ばない。01 の §6.7 のとおり評価しない）。この `responses.measured: false` は §2.3 の 3 の理由にしない（単体テストだけの組がいつも 3 にならないようにするため）。

---

## 14. 記録を書く

### 14.1 章 01 から使うもの

記録の置き場所・形式・書き込みは章 01 が決める。この章は `verify/record.py` の次の関数を使う（名前と形は 01 の §13.1 のもの）。

| 関数 | 使う所 |
|---|---|
| `verify_base() -> Path` | §6.1・§16.2。git を呼ばない（一時ディレクトリを先に作るため） |
| `locate_store(app_dir) -> StoreLocation`（`key`・`dir`・`repo_root: str`・`common_dir`・`app_rel`） | §16.2 の 3 の後。`VerifyStoreError` は app 全体の `cannot_start`、文は例外の文（01 の §1.5。`not inside a git work tree: <A>` など） |
| `record_path(abs_path, repo_root) -> str` | §9.4 の 5（`build_inputs` の中）、`scope.real`・`extents`・`unexecuted` の `path`、§13.2 の 0 |
| `sha256_file(path) -> str` | §9.4、§13.2 の 0、§17.1 の 2 |
| `build_inputs(entries, repo_root) -> dict`（中で `combined_hash`） | §9.4 の 5 |
| `record_name(screen, platform, kind) -> str` | §14.2（ファイル名）、§17.1 |
| `write_record(store_dir, doc) -> Path` | §14.2。`VerifyRecordError(reason)` を出す |
| `read_record(path) -> (doc, reason)` | §17.1 |
| `validate_record(doc, strict=True) -> str \| None` | 試験（§19） |
| `parse_test_name(platform, name)`・`parse_web_title(title)` | §7.2 の 4 |
| `branch_id(path, owner_kind, owner_name, kind, excerpt, occurrence) -> str` | §12.7 |

`locate_store` の中の git は `proc.capture` を通る（01 の §1.2）。

### 14.2 組み立て

ファイル名は `record_name(screen, platform, "run")`（`<screen>.<platform>.run.json`、`_app` は `_app.<platform>.run.json`）。`write_record(store.dir, doc)` で書く（検査・一時ファイル・`os.replace` は 01 の §2.2）。画面 × プラットフォームごとに最新の 1 つだけを上書きする。キーの順は 01 の §5.2 の `required` の順（下の表の順）で組み立てる。

| キー | 値 |
|---|---|
| `format`・`version`・`kind` | `"jsonui-verify-record"`・`1`・`"run"` |
| `screen`・`platform` | 画面 ID（か `"_app"`）・プラットフォーム名 |
| `tool` | `{"name": "jsonui-test", "version": __version__}`（`jsonui_test_cli.__version__`） |
| `run.at` | テストのコマンドを起動した時刻（UTC、`YYYY-MM-DDTHH:MM:SSZ`） |
| `run.durationMs` | `run.at` から、この記録のためのネイティブのコマンドがすべて終わるまでの経過時間（実時間。ビルドと、その後のカバレッジの書き出し（`xcrun xcresulttool`・`llvm-cov export` など）を含む） |
| `run.command` | 実行した argv そのまま（Android で `--rerun` を外してやり直したら、やり直したほう） |
| `run.exit` | テストのコマンドの終了コード（§6.2 の規則） |
| `inputs` | `build_inputs(entries, repo_root)` の値（§9.4 の 5） |
| `tests`・`expected` | §7.2・§5.2 |
| `unit` | §7.3 |
| `scope` | §10 |
| `extents` | §11.5 と §12.5。`unexecuted.measured` が偽なら `[]` |
| `unexecuted` | §12.7 |
| `responses` | §13.2 |

### 14.3 書く・書かない

| 場合 | 記録 | 判定 |
|---|---|---|
| テストが全部成功、全部計測できた | 書く | `pass` |
| テストが全部成功、計測できないものがある | 書く（`measured: false` と理由） | `unmeasured` |
| 失敗・結果なしの行がある | 書く（失敗は `tests` に、結果なしは `tests` に入れない） | `failed` |
| コマンドが結果を 1 件も残さなかった（ビルド失敗・クラッシュ・時間切れ） | 書く: `tests: []`、`unit` は全部 `missing`（§7.3 の形）、`scope.measured = false`（`real` は §9.3 のファイル、`executedLines: null`）、`unexecuted.measured = false`（理由 `the test command produced no result (exit <n>)`）、`extents: []` | `failed` |
| 始められない（§2.3 の 2） | **書かない**。前の記録はそのまま残る（入力が変わっていれば、ビューアはハッシュの不一致で未計測にする） | `cannot_start` |
| 対象でない | 書かない | `not_applicable` |
| 実行中に入力が変わった（§9.4） | 書かない | `unmeasured` |
| `write_record` が `VerifyRecordError` を出した（書く側の検査に通らない、8 MiB を超える） | 書けない | `cannot_start`（§18） |
| 割り込み | 書かない | （終了コード 128 + シグナルの番号） |

`unexecuted.reason` に入れる理由が複数あるときは、次の順で最初のもの: `--no-coverage` → 道具が無い → 時間切れ → 結果なし → ほかのテストファイルも走った → カバレッジの出力の問題（§8.1〜§8.3）→ 成功していないテストがある。

画面が無くなった・プラットフォームから外れた後に残る古い記録は、`verify run` は消さない。`verify status` が数を出す（§17.4）。

---

## 15. iOS のシミュレーターとロック

### 15.1 実行先を 1 つに決める

1. 環境変数 `JSONUI_TEST_VERIFY_IOS_UDID` が空でなければ、その UDID。
2. `capture(["xcrun", "simctl", "list", "devices", "-j"])` を読む（`devices` は「ランタイム → 機器の配列」。機器は `udid`・`name`・`state`・`isAvailable` を持つ）。
3. `destination.udid`（か 1 の UDID）: その `udid` で `isAvailable` が真の機器。無ければ `cannot_start`: `no available simulator with UDID <udid>`。
4. `destination.name`: その `name` で `isAvailable` が真の機器がちょうど 1 つならそれ。0 なら `no available simulator named '<name>'`。2 つ以上なら `<n> simulators are named '<name>' — give the UDID (test.verify.ios.destination.udid or JSONUI_TEST_VERIFY_IOS_UDID)`。
5. 見つけた機器の `state == "Booted"` を `was_booted` として覚える。

シミュレーターは作らない・消さない・初期化しない。アプリも消さない。実行のたびに作る方式は取らない（実行先は 1 つに固定し、ロックで直列にする）。テストのホストアプリは xcodebuild がその機器に入れる（どのテスト実行でも起きること）。

### 15.2 ロック

ファイルロック（`fcntl.flock`）を 2 種類使う。場所は `<base>/_locks/`。

| ロック | ファイル名 | 取る時 |
|---|---|---|
| ツリー | `tree-<sha256(app のディレクトリの実パス) の先頭 16 桁>-<platform>.lock` | 3 プラットフォームとも、そのプラットフォームの最初の画面の前 |
| シミュレーター | `sim-<UDID>.lock` | iOS だけ、ツリーのロックの後 |

取り方（`proc.lock(base, name, wait_sec)`）: `<base>/_locks` を §6.1 の作り方で作り、ファイルを `a+` で開き、`fcntl.flock(fd, LOCK_EX | LOCK_NB)` を 1 秒おきに試す。`--lock-wait` 秒たっても取れなければ、そのプラットフォームの全画面を `cannot_start`: `another verify holds <ファイル名> (pid <ファイルに書かれた pid。読めなければ unknown>)`。取れたら中身を `{"pid": <pid>, "startedAt": "<UTC>"}` に書き換える。そのプラットフォームが終わったら（`finally`）閉じて放す。ファイルは残す。順番は必ず「ツリー → シミュレーター」。

同じ app を別の worktree で同時に実行するのは妨げない（ツリーのロックは実パスごと）。同じシミュレーターを使う実行だけが待つ。`verify mutate`（L2）も同じ 2 つのロックを使う。

### 15.3 起動と停止

1. ロックを取った後、`capture(["xcrun", "simctl", "bootstatus", <UDID>, "-b"], timeout_sec=300)`（止まっていれば起動し、起動し終わるまで待つ）。終了コードが 0 でなければ `cannot_start`: `the simulator <UDID> did not boot: <標準エラーの 1 行目>`。**止まっていた機器（`was_booted` が偽）を止める後始末（2）は、この `bootstatus` を呼ぶ前から効かせる**（`try` を `bootstatus` の前に開く）。`bootstatus` が時間切れで戻った時や、起動を待っている間に割り込まれた時も、機器は起動の途中なので、止めてから抜ける。
2. iOS の全画面が終わったら（`finally`）、`was_booted` が偽のときだけ `capture(["xcrun", "simctl", "shutdown", <UDID>])`。失敗は無視する。もとから起動していた機器は止めない。
3. iOS を始める前に、`<base>` のあるボリュームの空きが 5 GiB 未満なら `cannot_start`: `less than 5 GiB free at <base> (the iOS build goes there)`（`shutil.disk_usage`）。

---

## 16. 後始末

### 16.1 終わるとき（`run_verify` の `finally`）

順番:

1. `_LIVE` に残っているプロセスを `_kill_group` で止める。
2. 自分が起動したシミュレーターを止める（§15.3 の 2）。
3. ロックを放す。
4. 実行ごとの一時ディレクトリを `shutil.rmtree(…, ignore_errors=True)` で消す（iOS の DerivedData と結果バンドルを含む）。`--keep-temp` のときは消さず、標準エラーに `verify run: kept <path>` と出す。§6.5 の P1 が不合格のときの保持した DerivedData は消さない。
5. シグナルの扱いを元に戻す。

**割り込み**: `run_verify` の始めに SIGINT・SIGTERM・SIGHUP のハンドラーを入れ、受けたら例外 `Interrupted`（`BaseException` の子）をメインスレッドで上げる。`proc.wait` は割り込みで戻るので、子プロセスの実行中でも届く。後始末の間は 3 つのシグナルを無視に切り替える（後始末の途中でもう 1 度来ても、消し残しを作らない）。**無視に切り替えるのは、後始末の最初の動き（1 の前。プラットフォームの中の後始末＝自分が起動したシミュレーターを止める所を含む）より前**。プラットフォームの処理を抜ける途中の `finally` でシミュレーターを止める形にするなら、その `finally` の中で先に無視に切り替える（2 度目の Ctrl-C で `simctl shutdown` が捨てられ、機器が起動したまま残るのを防ぐ）。割り込みで抜ける時も、そのプラットフォームでそれまでに終わった組は `summary` に入れる（組を足す先を、プラットフォームの処理に入る前に `summary.platforms` につないでおく）。1 組も終わらないうちに割り込まれたプラットフォームは、`summary.platforms` から外す（組が無いのに `exit 0 (pass)` と出さない）。プラットフォームの中の後始末（シミュレーターを止める）の間は、3 つのシグナル（SIGINT・SIGTERM・SIGHUP）を無視ではなく保留にし（`pthread_sigmask` で止める）、終わったら保留を解く。無視（`SIG_IGN`）にすると、その間に来たシグナルが消えて、割り込みの無かった実行が、止めの後も残りのプラットフォームを続けてしまう。保留なら、解いた時に届いて、残りを止める。後始末の中で `BaseException` を握りつぶさない。ハンドラーを入れてから `try` に入るまでの間、プロセスを起こしてから `_LIVE` に入れるまでの間、一時ディレクトリを作ってから持ち主のファイルを書き終えるまでの間に割り込まれても、ハンドラーを戻し、子を止め、作ったディレクトリを消す（この 3 つの短い間は、3 つのシグナルを止めておく（`signal.pthread_sigmask`）か、`try` をその前に開く）。`Interrupted` は受けたシグナルの番号を持つ。`run_verify` は `Interrupted` を外に出さず、後始末の後に `summary.exit = 128 + <シグナルの番号>` を返す（SIGINT 130、SIGTERM 143、SIGHUP 129。§2.3。それまでに終わった組の結果は `summary` に残る）。

### 16.2 始めるとき（前の実行の消し残し）

SIGKILL や電源断では 16.1 が動かない。次の実行が片付ける。

1. `<base>/_tmp/` の中で、名前が `^(run|status)-(\d+)-[0-9a-f]{6}$` に合うディレクトリを並べる。
2. `<pid>` のプロセスが生きていない（`os.kill(pid, 0)` が `ProcessLookupError`。`PermissionError` は生きている扱い）ものを `shutil.rmtree` で消し、標準エラーに `<command>: removed a stale temporary directory (<名前>)` と出す。消せなければ `<command>: could not remove <path>: <理由>` と出して続ける。`<command>` は今動いているコマンド（`verify run` か `verify status`。`sweep_stale(base, command)` の引数）。
3. 自分の一時ディレクトリ（`run-…` か `status-…`）を作り、`owner.json` を書き、`proc.set_run_dir` を呼ぶ。

順番は、`verify_base()` → 1・2 の掃除 → 3 → `locate_store(app_dir)`（git の出力は `capture/` に入る）→ 最初のネイティブのコマンドより前に、`<base>` と `store.dir`（`<base>/<store key>`）を §6.1 の作り方で 1 段ずつ作る（どちらも `mode=0o700`、`exist_ok=True`。失敗は app 全体の `cannot_start`: `cannot write <dir>: <理由>`）。`verify status` も同じ順で一時ディレクトリを作り（`locate_store` の git の出力のため。`store.dir` は作らない）、終わったら消す。

### 16.3 触らないもの・触るもの

- **触らない**: ソース、spec、生成済みファイル、ハーネス、モック、プロジェクトのビルド設定・vitest の設定、利用者の DerivedData、ほかのシミュレーター、`gradlew --stop`、push・fetch などの git の書き込み（git は `rev-parse` の読み取りだけ）。
- **プロジェクトの中で変わるもの**: ネイティブの道具が普段の実行で書くものだけ。Gradle のビルド出力（`build/` の下）と、§6.4 の 3 で消す 2 種類の古い出力（そのクラスの `TEST-*.xml` と JaCoCo の実行データ）。vitest が `node_modules/.vite` に書く自分のキャッシュ。iOS は、`verify run` が `-derivedDataPath`・`-resultBundlePath` をプロジェクトの外に渡すので、DerivedData と結果はプロジェクトに書かれない。ただし xcodebuild 自身がプロジェクトの中に書くもの（Swift パッケージの `.swiftpm/`、`xcuserdata/`、`Package.resolved` など）は止めない。実際に何が書かれるかは §20 の試作 I1 で確かめ、ここに書き足す。
- **プロジェクトの外に残るもの**: 記録（`<base>/<store key>/`）とロックのファイル（`<base>/_locks/`）。Gradle のデーモン（§6.4。止めない）。iOS のパッケージの置き場所 `<base>/<store key>/_ios-packages`（§6.5。試作 P1 が合格したので、DerivedData は保持しない）。

---

## 17. `verify status`

何も実行しない。記録、spec、生成済みファイル、今のツリーの sha256 を読む。エージェントと CI が「検証が揃っているか」を終了コードで知るためのもの。判定の規則はビューアの状態の規則と同じ（設計の骨子の「分岐の状態」）で、単位だけが違う: ビューアの四角は spec の 1 行（プラットフォームと also の複製をまとめたもの）、`verify status` の 1 項目は**プラットフォームごとのテスト 1 本**（`(method, branch, also)`）。

### 17.1 読むもの

(画面, プラットフォーム) の組ごとに（対象の決め方は §4。設定は §3.2 の `load`、`VerifyNotConfigured` の扱いは §2.3 と同じ）:

1. `R, r_reason = read_record(store.dir / record_name(screen, platform, "run"))`、`M, m_reason = read_record(store.dir / record_name(screen, platform, "mutation"))`（01 の §8.1。ファイル名との一致（`kind`・`screen`・`platform`）も `read_record` が確かめる）。ファイルが無ければ「記録なし」。ファイルがあって `reason` が `None` でなければ「読めない記録」で、無いものとして扱い、理由コードを出力に出す（§17.3）。
2. 鮮度: `fresh(X)` = `X.inputs.files` のすべてについて、`store.repo_root` に `path` をつないだファイル（先頭の `..` は 01 の §8.3 の 1 と同じに解く）があり、その `sha256_file` が記録と同じ。違ったパス・無いパスの一覧を `changed` に持つ。同じパスの sha256 は 1 回の実行の中で 1 度だけ計算する。
3. 期待するテスト: `bind_screen` → `expected_tests`（§5.1・§5.2。control を除く）。束縛エラーはその組の `cannot_start`。
4. 生成ファイルにある名前: `_test_file_path(screen, app_dir, cfg.generated_dir, platform, package)`（`BT:6798`）のファイルを 1 行ずつ読み、01 の §3.4 の正規表現（ビューアと同じもの）で入れ物とテストの名前を取る。Android の入れ物は `<ファイルの package>.<Pascal>BranchesTest`（`^package ([\w.]+)$` の行から package を取る）。ファイルが無ければ空の集合。ファイルはあるが読めない（権限が無い、UTF-8 として読めない）ときは「分からない」とし、その組の行の `test` を `null`（理由 `generated test file is unreadable`）にする。項目は未計測で、「テストなし・失敗」にはしない（ビューアの 02 の 6.2 と同じ）。
5. 単体テストの期待: `expected_units`（§5.4）。
6. 検証対象外の数（§17.2 の最後）のために、画面の spec（合成後）と `parse_declarations(spec)` を使う（3 で読んだもの）。

### 17.2 項目ごとの 4 項目と状態

テスト 1 本 `e` について:

| 項目 | 値 |
|---|---|
| `spec` | 常に真（期待の一覧は spec から作っている） |
| `test` | `(e.container, e.name)` が生成ファイルにある |
| `latest` | `R` が無い・読めない、または `fresh(R)` が偽 → 分からない（`null`、理由 `no run record` ／ `run record is unreadable (<理由コード>)` ／ `run record is stale`）。`fresh(R)` が真のとき: `R.tests` の `e` のキーの `status` が `passed` → 真。`failed` → 偽（理由 `failed`）。キーが `R.expected` にあって `R.tests` に無い → 偽（理由 `no result`）。`skipped` → `null`（理由 `skipped`）。キーが `R.expected` にも `R.tests` にも無い → `null`（理由 `not in the run record`） |
| `detected` | `M` が無い・読めない、または `fresh(M)` が偽 → `null`（理由 `no mutation record` ／ `mutation record is unreadable (<理由コード>)` ／ `mutation record is stale`）。`M.rows` の `e` のキーの `detected` が `"yes"` → 真。`"no"` → 偽。`"not_applicable"` → `null`（理由 `no applicable mutation`）。`"unknown"` かキーが無い → `null`（理由 `mutation not run`） |

`not_applicable`・`unknown` は、ビューアと同じく未計測に数え、検証済みにしない（設計の決定 v2 の I5。00 の §3.3）。

状態（上から順）:

1. `test` が偽、または `latest` が偽 → `broken`（テストなし・失敗）
2. `test`・`latest` が真で `detected` が偽 → `ineffective`（テストが効いていない）
3. `latest` か `detected` が `null` → `unmeasured`（未計測）
4. それ以外 → `verified`（検証済み）

単体テストのケースも同じ。`test` = `ExpectedUnit.implemented`（偽なら理由は `why_missing`）。`latest` は `R.unit` の `(target, case)` について、`passed` → 真、`failed` → 偽（`failed`）、`missing` → 偽（`no result`）、`skipped` → `null`（`skipped`）、無い → `null`（`not in the run record`）。`detected` は `M.unit` の `detected` を上と同じ規則で（`unit` の `detected` も `yes`・`no`・`unknown`・`not_applicable` の 4 つ。`not_applicable` は `null`（理由 `no applicable mutation`）。01 の §7）。

**検証対象外（`excluded`）の数**（`excluded_count`）は、ビューアと同じ数え方（00 の §3.3、設計の決定 v2 の Q17・Q18）を基にし（違うのは API のレスポンスの扱いだけ。下の `unreachedOps` の項）、組（画面, プラットフォーム P）ごとに次を足したもの。どれも項目（テスト）ではないので、状態の判定と終了コードには入れない。

- `note` だけの行: 各メソッドの `branches[]` のうち `{"note": …}` だけのもの 1 つにつき 1。プラットフォームによらない。
- `excludedOutcomes` の項目（`declarations.exclusions` の 1 件 = 1 つのステータス）のうち `by` が `unreachable`・`unexpressible` で、`platforms` が無いか P を含むもの 1 つにつき 1。
- `unreachedOps` の項目（`declarations.unreached_ops` の 1 件 = 1 つの操作）のうち、`platforms` が無いか P を含むもの 1 つにつき 1（操作のステータスの数ではなく、操作 1 つで 1）。ビューアは API のレスポンスの四角としてステータスごとに数えるので、この数は一致しない（`verify status` は API のレスポンスを数えない。02 の 6.7 の 6、09 の E-5 の注）。
- 検証対象外のプラットフォームだけを指す単体テストのケース: `unitContracts[].cases[]` の `platforms`（空でない配列）と、その画面の有効なプラットフォームの共通部分が空のケース 1 つにつき 1（ビューアが検証対象外の行として出すもの。下の行の規則と同じ考え方）。
- 検証対象外のプラットフォームだけを指す行: 行の `platforms`（空でない配列）と、その画面の有効なプラットフォーム（設定の `platforms` と spec の `metadata.platforms` の共通部分。§4.2）の共通部分が空の行 1 つにつき 1（アプリに無いプラットフォームだけを指す行と、この画面の対象外のプラットフォームだけを指す行。02 の 6.4 の 3 の (a)・(b)、00 の 3.3）。
- `by: "unit"` の除外は数えない（別のテストで検証されている）。その数は JSON の `byUnit` に別に出す（テキストには出さない）。

**「仕様にない分岐」**: `fresh(R)` が真で `R.unexecuted.measured` が真なら、`R.unexecuted.branches` のうち `suppressed` が `null` のものの数。そうでなければ分からない（`null`）。

`responses`（API のレスポンス）は `verify status` の判定に使わない（ビューアが `responses.openapi` で鮮度を見て、API の四角に出す）。

組の判定: `broken`・`ineffective` が 1 件以上、または「仕様にない分岐」が 1 以上 → `not_verified`（1）。そうでなくて、`unmeasured` が 1 件以上、または「仕様にない分岐」が `null` → `unmeasured`（3）。どちらでもなければ `pass`（0）。期待するテストも単体テストのケースも 0 件の組は `not_applicable`。

### 17.3 出力

**テキスト**:

```
verify status: store <記録のディレクトリの絶対パス>
[web] register: run 2026-12-02T01:14:00Z hash 25e9879 fresh; mutation 2026-12-02T01:20:11Z fresh
[web] register: rows verified 3, ineffective 1, unmeasured 0, broken 1, excluded 2; unit verified 2, ineffective 0, unmeasured 0, broken 0; unspecified unmeasured
[web] register:   broken onSubmit branch 4 (failed)
[web] register:   ineffective onSubmit branch 3
[web] exit 1 (not_verified)
verify status: exit 1
```

（失敗した行がある記録では `unexecuted.measured` が偽なので、「仕様にない分岐」は `unmeasured` になる。計測できている記録では `unspecified 1` と、下の 4 の行が出る。`excluded 2` は §21.1 の spec の `note` の行と、500 の `unreachable` の除外。）

1. 組ごとの 1 行目: `run <at> hash <7 桁> fresh` ／ `run <at> hash <7 桁> stale (<n> changed: <パス 3 つまで>[, …])` ／ `run unreadable (<理由コード>)` ／ `run none`。続けて `; mutation <at> fresh` ／ `mutation <at> fresh incomplete`（`complete` が偽）／ `mutation <at> stale` ／ `mutation unreadable (<理由コード>)` ／ `mutation none`。
2. 2 行目: 数。`unspecified <n>`、分からないときは `unspecified unmeasured`。
3. `verified` でない項目を 1 件 1 行（行頭に空白 2 つ）。行は `<状態> <method> branch <n>[ also <s>]`、単体テストは `<状態> unit <target> <case>`。`broken` には理由を括弧で付ける: `no test in the generated file` ／ `no result` ／ `failed` ／ 単体テストは `ExpectedUnit.why_missing`。`unmeasured` にも理由を括弧で付ける。最初に当てはまるもの: `no run record` ／ `run record is unreadable (<理由コード>)` ／ `run record is stale` ／ `skipped` ／ `not in the run record` ／ `no mutation record` ／ `mutation record is unreadable (<理由コード>)` ／ `mutation record is stale` ／ `no applicable mutation` ／ `mutation not run`。
4. 「仕様にない分岐」を 1 件 1 行: `unspecified <path>:<開始行> <kind> in <owner.name>`。
5. `[<platform>] exit <n> (<判定名>)`、最後に `verify status: exit <n>`。

**JSON**（`--json`）:

```jsonc
{
  "format": "jsonui-verify-status", "version": 1,
  "store": "<絶対パス>", "storeKey": "<16 桁>", "error": null,
  "orphans": [ "old_screen.web.run.json" ],
  "platforms": [
    { "platform": "web", "exit": 1, "verdict": "not_verified",
      "screens": [
        { "screen": "register", "exit": 1, "verdict": "not_verified",
          "run": { "present": true, "invalid": null, "at": "2026-12-02T01:14:00Z", "hash": "25e9879…", "fresh": true, "changed": [] },
          "mutation": { "present": true, "invalid": null, "at": "2026-12-02T01:20:11Z", "fresh": true, "complete": true, "changed": [] },
          "rows": { "verified": 3, "ineffective": 1, "unmeasured": 0, "broken": 1, "excluded": 2, "byUnit": 0 },
          "unit": { "verified": 2, "ineffective": 0, "unmeasured": 0, "broken": 0 },
          "unspecified": null,
          "items": [
            { "kind": "row", "method": "onSubmit", "branch": 4, "also": null, "state": "broken",
              "checks": { "spec": true, "test": true, "detected": null, "latest": false }, "why": "failed" },
            { "kind": "unit", "target": "PasswordStrength", "case": "empty_is_none", "state": "verified",
              "checks": { "spec": true, "test": true, "detected": true, "latest": true }, "why": null }
          ] }
      ] }
  ],
  "exit": 1
}
```

`items` は全項目（`verified` も含む）。`hash` は全桁。`present` は記録が読めたとき真。`invalid` は読めなかったときの理由コード（01 の §8.2。ファイルが無いときと読めたときは `null`）。`why` は §17.3 の 3 の括弧の中の文（`verified` は `null`）。

### 17.4 残った記録

`store.dir` の中の `*.run.json`・`*.mutation.json` のうち、名前の画面が §4.1 の `ALL` に無い、またはプラットフォームがその画面の有効なプラットフォームに無いものを `orphans` に並べる。テキストでは最後から 2 行目に `verify status: <n> record file(s) belong to no current screen (not deleted)`（0 件なら出さない）。消さない。判定には入れない。

---

## 18. 端の場合

| 場合 | 振る舞い |
|---|---|
| `jui.config.json` が無い | app 全体の `cannot_start`（2）: `no jui.config.json in <app のディレクトリ>` |
| `jui.config.json` が JSON として読めない | app 全体の `cannot_start`: `jui.config.json is not valid JSON: <例外の文>`（§3.2 の 1） |
| `jui.config.json` は無く `jsonui-test.config.json` だけがある | app のディレクトリではない。`no jui.config.json in <app のディレクトリ>` |
| `test.verify` が無い | 名指ししたプラットフォームは `cannot_start`、既定の選択なら `unmeasured`（3）。出力は §2.3 |
| `test.verify.mutate` がある | 予約のキーとして通す（§3.2 の 3）。`test.verify.mutat` のような誤字は `cannot_start` |
| `_app.spec.json` という spec がある | app 全体の `cannot_start`（§4.1 の 1） |
| 選んだ組が全部対象でない | 名指ししたときは app 全体の `cannot_start`: `nothing to run for …`。名指しが無ければプラットフォームごとに `[<platform>] not applicable`（§2.3） |
| 画面が 0 個（宣言のある spec が無い） | app 全体の `cannot_start`: `no screen declares branchContracts or unitContracts (<n> spec(s) scanned)`（0 件を緑にしない） |
| spec が JSON として読めない | `check_unit_contracts` の `unreadable_files` に出る。空でなければ app 全体の `cannot_start`（読めないものがあるのに「全部」を実行しない） |
| 束縛エラー（モックにシナリオが無い など） | その組（画面, プラットフォーム）が `cannot_start`。理由は例外の文。束縛はプラットフォームごとに行うので、ほかのプラットフォームの組は続ける |
| 生成ファイルが古い・無い | `cannot_start`（§5.3） |
| ハーネスが無い | `cannot_start`（§5.3） |
| `node_modules` が無い | web は `cannot_start`: `vitest is not installed under <cwd> — run npm ci` |
| カバレッジのパッケージが無い | カバレッジなしで実行。記録は書く。判定は最良でも `unmeasured` |
| vitest の JSON が無い・壊れている | 「結果なし」（§14.3） |
| `TEST-*.xml` が古い（更新時刻が起動より前）・無い | そのクラスは「結果なし」。古いものを読まない |
| `TEST-*.xml` が壊れている | そのクラスは「結果なし」、`notes` に書く |
| JaCoCo の XML が無い・全部 0 | `scope.measured = false`・`unexecuted.measured = false`、理由つき。テストの結果は記録する |
| 結果バンドルが読めない | xcodebuild のログから読む（§7.1）。それも無ければ「結果なし」 |
| `Coverage.profdata` が無い・対象のバイナリが無い・`mismatched data` | 計測できなかった、理由つき |
| 大きい入力 | カバレッジの JSON は数十 MB を `json.load` で読む。JaCoCo の XML は流し読み。`xcrun llvm-cov export` の出力が 512 MiB を超えたら読まずに `measured = false`、理由 `the coverage export is larger than 512 MiB`。失敗メッセージは 2000 文字、`excerpt` は 200 文字（どちらもコードポイントで数え、省略のマークは付けない。01 の §2.4） |
| 生成テストが大きい（数百 KB） | 1 画面 1 ファイルだけを読む。ディレクトリ全体は読まない |
| ViewModel のファイルが見つからない（候補が 0 個） | `extents` に ViewModel の範囲は入らない。カバレッジは計測済みのまま（ViewModel 以外のクラスの分だけ出る）。`notes` に `no ViewModel file named <Name>ViewModel.<ext>`（§9.3） |
| ViewModel のファイルはあるが、カバレッジに実行された行が無い | `scope.measured = false`・`unexecuted.measured = false`、理由 `the ViewModel file <path> has no executed statement in the coverage report`（§8.1 の 4。3 プラットフォームとも） |
| クラスの宣言が見つからない・括弧が対応しない | そのファイルの範囲は作らない。`notes` に書く |
| 契約のキーが関数名でない | §11.4。決まらなければ範囲なし |
| 実行中に入力が変わった | 記録を書かない。判定 `unmeasured`、標準エラーに `verify: inputs changed during the run: <path>`（§9.4。やり直さない） |
| 同じツリーで 2 つの `verify` が同時に動く | ツリーのロックで直列にする（§15.2） |
| 同じシミュレーターを別の app の `verify` が使っている | シミュレーターのロックで待つ。`--lock-wait` を超えたら `cannot_start` |
| 前の実行が殺されて一時ディレクトリが残っている | 次の実行が消す（§16.2） |
| 記録の置き場所が決まらない（git の作業ツリーの外など） | app 全体の `cannot_start`。文は `locate_store` の `VerifyStoreError`（01 の §1.5） |
| 記録のディレクトリが作れない | app 全体の `cannot_start`: `cannot write <dir>: <理由>`。最初のネイティブのコマンドより前に確かめる（§16.2） |
| `write_record` が `VerifyRecordError(reason)` を出した（書く側の検査に通らない、8 MiB を超える） | その組は `cannot_start`: `the record was not written (<理由コード>)`。ほかの組は続ける。この章のとおりに作れば起きない（起きたら L1 の誤り） |
| 入力のパスが記録に書けない形（`record_path` の `ValueError`） | その組は `cannot_start`: `cannot record <絶対パス> as an input: <例外の文>`（§9.4 の 5） |
| 記録が壊れている（`verify status`） | 無いものとして扱い、テキストに `run unreadable (<理由コード>)`。JSON の `run.present` は偽、`run.invalid` に理由コード |
| 記録の `inputs.files` のファイルが今は無い | 鮮度は偽（stale）。`changed` に入れる |
| ミューテーションの記録だけあり、実行の記録が無い | `latest` が分からないので全項目 `unmeasured` |
| `--platform ios` を macOS 以外で実行 | `xcodebuild is not on PATH` で `cannot_start` |
| app contracts spec が 2 つ以上 | `_app` の `spec` の入力に全部入れる。単体テストの宣言は既存の読み方のまま |

**章に文が無かったもの**（L1 の土台で決めた。2026-12-03。正確な文字列は L1 の報告に書き、ここに写す）:

- プラットフォームの `test.verify.<p>` の検査（§3.2）が失敗した: 標準エラーに `verify run: [<p>] cannot start — <例外の文>` を出し、そのプラットフォームを `cannot_start`（2）にする（`test.verify.<p>` が無いときの行と同じ形。§2.3）。型の誤りの文は `expected …` の形。
- 読めなかった spec がある: `<n> spec(s) were not read`。
- ViewModel のクラスが見つからない: `notes` に `no class <Name>ViewModel in <path>`。

**§1.3 の型に足した項目**（どれも既定値つき。L1 の土台）: `PlatformConfig.app_dir`・`unit_test_dirs`（§9.2 で試験のファイルを除くのに使う）、`Extent.path`・`contracted`、`find_method` の `notes=`、`changed_during_run` の `repo_root=`。

---

## 19. 試験

### 19.1 新しい試験ファイル（`test_tools/tests/`）

| ファイル | 確かめること |
|---|---|
| `test_verify_config.py` | §3.2 の各手順。誤字のキー・型違い・必須の欠落・`project` と `workspace` の同時指定・`cwd` が無い、のそれぞれで例外の文にキーの名前が入る。`jui.config.json` が無い・壊れた JSON・`jsonui-test.config.json` だけがある、の 3 つで文が §3.2 の 1 のとおり。`test.verify.mutate`（オブジェクト）がある設定が読め、`test.verify.mutat` は誤り、`test.verify.mutate` が文字列なら誤り。既定値（`task` から `resultsDir`・`jacoco.exec`・`classDirs` を導く。ルートのプロジェクトのタスク `:testDebugUnitTest` で `projectPath = ":"`、`gradleArgs` の既定が `[]`）。`branch_layout` が `test.verify` 無し・壊れた JSON・型違いの値で、§3.4 の規則どおり既定に落ち、例外を出さない |
| `test_verify_expected.py` | §21.1。3 プラットフォームで、`expected_tests` の `(container, name)` の集合が、同じ入力から `generate_branch_tests` が書いたファイルを §17.1 の 4（01 の §3.4）の正規表現で読んだ集合に等しい（note の行・プラットフォーム限定の行・also の複製・control の複製を含む spec で）。`bind_screen` を切り出す前後で生成ファイルのバイト列が同じ |
| `test_verify_parsers.py` | §21.2。vitest の JSON（`pending`・`todo` → `skipped`、知らない値（`disabled` など）→ `failed` と `unrecognised result: <値>`）、Gradle の XML（成功・`failure`・`error`・`skipped`・`[35]` の付いた名前）、`xcresulttool` の JSON（`Passed`・`Failed` と `Failure Message`・`Skipped`・`Expected Failure`・知らない値 → `unrecognised result: <値>`）、xcodebuild のログからの読み取り。失敗メッセージが最初の 1 つだけで、2001 文字のメッセージが 2000 文字に切られマークが付かないこと、`duration` の無いテストの `durationMs` が `null`、同じキーが 2 回報告されたときのまとめ方（§7.2 の 7）。壊れた入力は「結果なし」 |
| `test_verify_source_scan.py` | `to_index`・`to_record`（§12.0。`    if (name === "山田") return;` の行で、`utf16-0` の列 4 が `i` の添字になり、`;` の後ろの添字が記録の列 31 になる（01 の §6.6 の例）。絵文字は UTF-16 で 2、`utf8-1` では `山` が 3 バイト）、`mask`（ts の文字列・テンプレートの入れ子・正規表現・コメント）、`blocks` の種類（§11.2 の表の各行に 1 例ずつ、3 言語）、`member_functions`（多重定義、本体が式の kotlin の関数、swift の extension）、`find_method`（別名、コールバックの 1 段、コールバックの本体、見つからない） |
| `test_verify_coverage_web.py` | §21.3。`branchMap` の 5 つの型、catch、無名の関数、`loc.end` の無い位置、else if（§21.3 の 2 つ目の入力）、spec に無いクラスの `helper`・`contracted: false` の範囲と、app contracts spec の target のクラスのファイルが画面の記録の `extents` に入らず `inputs`・`scope.real` には入ること（§21.3 の 3 つ目の入力） |
| `test_verify_coverage_android.py` | §21.4。複数行の分岐先、1 行の when の枝、行単位、条件の行による重複の除去、全部 0 のレポート、`sourcefile` の結び付け（同名 2 つを package で選ぶ） |
| `test_verify_coverage_ios.py` | §21.5。region の種類分け、条件の region からの else なしの if、重複する region のまとめ、レコード名のマーク |
| `test_verify_unexecuted.py` | §12.5 の数え方（実行された closure は数えない、含まれる分岐先を捨てる、同じ範囲の 2 つは 1 つだけ残す、`contain_end` があれば else 側を含まない）と、§12.6 の規則 1〜5 を 1 つずつ（規則ごとに「合う例」と「合わない例」）。早期 return・guard の else・再スロー が抑制されず `tags` だけ付くこと。`id` が `record.branch_id` の値で（§21.3〜§21.5 の値）、行番号を変えても同じで、同じ文が 2 つあると通し番号で分かれること。`precision: "line"` の分岐先の列が `null` |
| `test_verify_inputs.py` | §9.1 の役割ごとの発見（親と sub の spec、app contracts spec、補助ファイル、単体テストのファイルが `unit-test`、`bodyFile`、ほかの画面のハーネスを入れない）、§9.3 の代替と「ViewModel のファイル」の 3 つの場合、§9.4（実行中の変更で記録を書かない。sha256 の違い・消えたファイル・`stat` の控えとの違いのそれぞれで。同じパスが 2 つの役割に出たときの残り方） |
| `test_verify_responses.py` | §21.8。`status_items` の各状態（`uncovered` の `reason`、`unreachedOps` の `by: null` を含む）、`to_json` の `"statuses"`、記録への写し、`responses.openapi`。既存の件数（`breakdown`）が変わらないこと |
| `test_verify_run_cli.py` | §21.6。`proc.run_native` と `runners.which` を差し替えて、標準出力・標準エラーの行・終了コード・書かれた記録を確かめる。書かれた記録が `validate_record(strict=True)` で `None`。`--json` の形（`unitMissing` を含む）。`cannot_start`（生成ファイルが古い、設定なし、`_app.spec.json` がある、実行するものが無い）で記録を書かないこと。既定の選択で `test.verify.<p>` が無いプラットフォームの 1 行。合成（2 > 1 > 3 > 0）。Android の argv に既定で `--no-daemon` が無い |
| `test_verify_status.py` | §21.7。記録なし・最新・古い・ミューテーションの記録の有無・壊れた記録（理由コード）・残った記録・`not_applicable` と `unknown` が未計測・`skipped` が未計測・単体テストの `not_applicable` が未計測・検証対象外の数え方（`note`・`unreachable`・`unreachedOps`・検証対象外のプラットフォームだけの行（アプリに無いもの、`metadata.platforms` で外れたもの）、`by: unit` は `byUnit`） |
| `test_verify_cleanup.py` | §21.9。古い一時ディレクトリの掃除（生きている pid のものは消さない。`run-` と `status-` の両方）、正常終了・例外・割り込み（SIGINT で 130、SIGTERM で 143）のどれでも一時ディレクトリが残らないこと、`--keep-temp`、ロック（2 つ目が `--lock-wait 1` で `cannot_start`） |
| `test_verify_app_fixture.py` | R が置く（09 の §2.2・R-10）。写しを `tmp_path` に写し、`register` を 3 プラットフォームで `generate branch-tests --check` に通して終了コード 0、写しの一番上で `jsonui-test mock generate --check` も終了コード 0。L1 は置き直さず、`test.verify` を読むようになった後も緑のまま保つ（09 の L1-5） |
| `test_verify_clean.py` | §2.6。§20 の試作 P1 が不合格で `verify clean` を足したときだけ置く。`HOME` と `JSONUI_TEST_VERIFY_CACHE_DIR` を一時の場所に向け、`<cache>/<16 桁>/DerivedData` を 2 つ作って、`--all` なしでこの app の分だけ、`--all` で両方が消え、記録とロックは残る。ロックを別の開き方で持っていると終了コード 2 |

`run_native` を差し替える試験は、本物のプロセスを起動しない（git だけ本物に渡す）。記録の置き場所は、試験ごとに環境変数 `JSONUI_TEST_VERIFY_DIR` で一時ディレクトリに向ける。**本物の状態ディレクトリには書かない。**

### 19.2 既存の試験に足すケース

| ファイル | 足すケース |
|---|---|
| `test_tools/tests/test_cli.py` | `jsonui-test verify`（アクションなし）がヘルプを出して 0、`verify run --help`・`verify status --help` が通る |
| `test_tools/tests/test_branch_tests_check.py` | `test.verify.<p>` に `generatedDir`・`harnessDir`・`package`・`module` を書き、フラグなしで `generate branch-tests --check` が通る。フラグが設定に勝つ。`test.verify` の無いプロジェクトで結果が変わらない |
| `test_tools/tests/test_unit_contracts_pair_target_with_case.py` | `pair_sites` に、置かれたテストの `(file, container)` が入る（クラス名で置かれた場合、ファイル名で置かれた場合、宣言する target が 1 つだけの場合） |
| `test_tools/tests/test_contracts_coverage.py` | 既存の合成プロジェクトで `status_items` の件数が `statuses_required` と合う（`default` と「シナリオなし」を除く関係を式で書く）。`to_json` に `"statuses"` がある |
| `jui_tools/tests/test_every_tool_launch_goes_through_tool_command.py` | 足さない。R が足した `NOT_A_TOOL` の 1 行（§6.7）のまま、L1 の `verify/` で通る |
| `test_tools/tests/test_schema_drift.py` | 記録のスキーマ（章 01）の写しと、この章が書く記録のキーの集合が合う（章 01 が決める試験に、`run_verify` の出力を 1 件通す） |

### 19.3 置く fixture

**読み取りの入力**（`test_tools/tests/fixtures/verify/`。行番号まで固定した入力で、読み取りと分岐先の規則を 1 つずつ確かめる。実行はしない。09 の §1 の 6）

| ファイル | 中身 |
|---|---|
| `web/RegisterViewModel.ts`、`web/ElseIf.ts`、`web/coverage-final.json`、`web/vitest.json` | §21.2・§21.3 |
| `android/RegisterViewModel.kt`、`android/jacoco.xml`、`android/TEST-com.example.signup.branchtests.RegisterBranchesTest.xml` | §21.4 |
| `ios/RegisterViewModel.swift`、`ios/llvm-cov-export.json`、`ios/xcresult-tests.json`、`ios/xcodebuild.log` | §21.5 |

spec・モック・OpenAPI・設定は、既存の試験と同じく試験の中で一時ディレクトリに書く（§21.1）。記録のサンプル（ビューアの試験と共用）は章 01 が置く場所のものを読む。

**共有アプリの写し**（`test_tools/tests/fixtures/verify-app/`。設計の決定 v2 の Q8）: 09 の §2 の共有アプリ `verify-app` の、ツールチェーンの写し。正本はビューアのリポジトリの `tools/fixtures/verify-app/` で、R が、オーケストレーターが指すそのコミットから 1 バイトずつ同じに写して置く。L1 は変えない（同じであることは 09 の §1 の `tools/check-verify-fixtures.py --app` が確かめる）。ビルドのファイル（Gradle・`Package.swift`）は写しに入れない（正本にも無い。09 の §2.4.6）。

**ネイティブの実行の部品**（`test_tools/tests/_verify_native.py`、新設。`tests/_android_runtime.py`・`tests/_ios_simulators.py` と同じ流儀の補助モジュール。L1 と L2 が共用する）: 共有アプリの写しを一時の git リポジトリに写したものに、ビルドのファイルを書き足す。版は固定し、見つからなければ `_missing(why)`（環境変数 `CI` か、Android は `JSONUI_REQUIRE_ANDROID_GRADLE`、iOS は `JSONUI_REQUIRE_IOS_SIMULATORS` があれば fail、無ければ skip。`_android_runtime._missing` と同じ形）。

```python
#: 固定する版。run-suites.sh の区間が、この値を 1 行に出す（_android_runtime.PINNED と同じ扱い）
GRADLE = "8.13"            # ~/.gradle/wrapper/dists/gradle-8.13-bin/*/gradle-8.13/bin/gradle（無ければ gradle-8.13-all）。AGP 8.13 と組になる版（下の注）
AGP = "8.13.2"             # com.android.tools.build:gradle（Gradle のキャッシュから。--offline）
KOTLIN = "2.2.20"          # org.jetbrains.kotlin.android
SWIFT_TOOLS = "6.2"        # ios/Package.swift の swift-tools-version（.defaultIsolation を使うため 6.2 以上）
COMPILE_SDK = 36           # <Android SDK>/platforms/android-36
ROBOLECTRIC = "4.18.1"     # org.robolectric:robolectric（生成済みの Android のテストは @RunWith(RobolectricTestRunner::class)）
ROBOLECTRIC_SDK = 35       # Robolectric が動かす Android の版（compileSdk とは別。robolectric.properties の sdk）
ANDROID_ALL = "15-robolectric-14663667-2-i7"   # org.robolectric:android-all-instrumented。ROBOLECTRIC が ROBOLECTRIC_SDK に求める版（4.18.1 の DefaultSdkProvider の表の値）
TEST_LIBS = _android_runtime.PINNED   # 生成テストのランタイムが使う jar（okhttp・mockwebserver・coroutines-test・serialization・junit）

def copy_app(dst: Path) -> Path
    """fixtures/verify-app を dst に写し、git init して 1 コミット（00 の §7.1 の git の決まり: 利用者の設定・フック・署名を使わない、日時は固定）。dst を返す。"""
def android_project(app: Path) -> None
    """app/android に Gradle のファイルを書く（下の表）。Android SDK・Gradle の配布物・JDK 17・AGP・Kotlin・TEST_LIBS のどれかが無ければ _missing。
    環境変数 JSONUI_VERIFY_NATIVE_ONLINE=1 があるときだけ、gradlew に --offline を付けない（下の「キャッシュを埋める」）。"""
def ios_package(app: Path) -> None
    """app/ios に Package.swift を書く（下の表）。xcrun が無ければ _missing。"""
def commit_native(app: Path) -> None
    """android_project・ios_package が書いたファイルを、copy_app と同じ git の決まりで 1 つのコミットにする（件名 verify-app native build files）。
    .gitignore に入っているもの（local.properties、ビルドの出力）は入らない。実行する試験が git status --porcelain を空と比べられるようにするため。"""
```

| 書くファイル | 中身 |
|---|---|
| `android/settings.gradle.kts` | `pluginManagement { repositories { google(); mavenCentral() } }`、`dependencyResolutionManagement { repositories { google(); mavenCentral() } }`、`rootProject.name = "verify-app"`、`include(":app")` |
| `android/build.gradle.kts` | `plugins { id("com.android.application") version "<AGP>" apply false; id("org.jetbrains.kotlin.android") version "<KOTLIN>" apply false }` |
| `android/app/build.gradle.kts` | プラグイン `com.android.application`・`org.jetbrains.kotlin.android`・`jacoco`。`android { namespace = "com.example.verifyapp"; compileSdk = <COMPILE_SDK>; defaultConfig { minSdk = 24 }; buildTypes { debug { enableUnitTestCoverage = true } } }`。`tasks.withType<Test> { configure<JacocoTaskExtension> { isIncludeNoLocationClasses = true; excludes = listOf("jdk.internal.*") } }`。`compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }`（Kotlin の `jvmTarget` と合わせる。合わないとコンパイルが止まる）。`dependencies { implementation(<TEST_LIBS のうち okhttp・okio・coroutines-core>); testImplementation(<TEST_LIBS の各 "group:artifact:version">); testImplementation("org.jetbrains.kotlin:kotlin-reflect:<KOTLIN>"); testImplementation("org.robolectric:robolectric:<ROBOLECTRIC>") }`（本体の `ApiClient.kt` が okhttp と coroutines を使い、生成テストのハーネスが `kotlin.reflect.full` を使い、生成済みテストが Robolectric で動くため）。**Robolectric の Android の jar**: 構成 `robolectricRuntime` を作って `org.robolectric:android-all-instrumented:<ANDROID_ALL>` を入れ、`Copy` のタスク `robolectricDeps` でそれを `build/robolectric-deps/` に写す。`tasks.withType<Test>` に `dependsOn("robolectricDeps")`、`systemProperty("robolectric.offline", "true")`、`systemProperty("robolectric.dependency.dir", <build/robolectric-deps の絶対パス>)` を足す（Robolectric は、既定ではテストの実行時にこの jar を自分でネットワークから取り、`~/.m2` に書く。Gradle の `--offline` はそれを止めない。この形にすると、jar は Gradle が解決して Gradle のキャッシュに入り、Robolectric はネットワークに出ず、`~/.m2` にも書かない） |
| `android/app/src/test/resources/robolectric.properties` | `sdk=<ROBOLECTRIC_SDK>` の 1 行（生成済みテストは `@Config` を持たないので、動かす版をここで決める） |
| `android/app/src/main/AndroidManifest.xml` | `<?xml version="1.0" encoding="utf-8"?>` と `<manifest xmlns:android="http://schemas.android.com/apk/res/android" />` の 2 行（application のモジュールに要る。中身は空） |
| `android/gradle.properties` | `android.useAndroidX=true`、`org.gradle.jvmargs=-Xmx2g` |
| `android/local.properties` | `sdk.dir=<Android SDK>`（`ANDROID_HOME`、無ければ `ANDROID_SDK_ROOT`、無ければ `~/Library/Android/sdk`） |
| `android/gradlew`（実行権限つき） | `#!/bin/sh`、`export JAVA_HOME="<JDK 17>"`、`exec "<GRADLE の配布物>/bin/gradle" --offline "$@"` の 3 行（ネットワークに出ない。`verify run` は `<cwd>/gradlew` を呼ぶだけなので、これで足りる）。`<JDK 17>` の探し方: 環境変数 `JAVA_HOME` が 17 を指していればそれ、次に Homebrew の `openjdk@17`（`libexec/openjdk.jdk/Contents/Home`）、最後に `/usr/libexec/java_home -v 17`（この Gradle は、既定の JDK が 25 だと動かない）。無ければ `_missing` |
| `android/.gitignore`、`ios/.gitignore` | `build/`・`.gradle/`・`.kotlin/`・`local.properties`・`.swiftpm/`・`.build/` |
| `ios/Package.swift` | `// swift-tools-version:6.2`。`name: "VerifyApp"`、`platforms: [.iOS(.v17)]`、`products: [.library(name: "VerifyApp", targets: ["VerifyApp"])]`、`targets: [.target(name: "VerifyApp", path: "Sources/VerifyApp", swiftSettings: [.defaultIsolation(MainActor.self)]), .testTarget(name: "VerifyAppTests", dependencies: ["VerifyApp"], path: "Tests", sources: ["Generated", "Unit"], swiftSettings: [.defaultIsolation(MainActor.self)])]`（Swift 6、既定の隔離が MainActor のターゲット。07 の 7.5.4 の試作 I1 とハーネスがこれを前提にする。共有アプリの `test.verify.ios` の `scheme: "VerifyApp"`・`testTarget: "VerifyAppTests"`・`module: "VerifyApp"` に合う） |

この補助モジュール `_verify_native.py`（`copy_app`・`android_project`・`ios_package`）が、ネイティブの部品の唯一の定義である（静的なフォルダ `verify-app-native/` と `_verify_app.py` は作らない。09 の 2.4.6 もこれを指す）。`verify mutate`（L2）のネイティブの実行の試験も、同じ `copy_app`・`android_project`・`ios_package` を使う（章 07 の `verify-mutate/app` を別に作らない）。上の版と Gradle のファイルの中身は、§20 の試作 A1〜A3・I1・I2・X1 をこの部品で行った結果で直してよい（直したら L1 の報告に書く）。

**Gradle の版の注（2026-12-02 の確認）**: Gradle 8.14 と AGP 8.13.2 の組では、`enableUnitTestCoverage = true` のとき、`testDebugUnitTest` が始まる前に `Querying the mapped value of map(… property 'jacocoCoverageOutputFile' …) before task ':app:testDebugUnitTest' has completed is not supported` で止まる（`jacoco` のプラグインの行や `JacocoTaskExtension` の塊を外しても同じ。`enableUnitTestCoverage = false` なら通る）。Gradle 8.13 では、同じファイルのままで通り、`testDebugUnitTest.exec` もできる。そこで `GRADLE` を 8.13 にする。`enableUnitTestCoverage` を外して別の形で exec を作ることはしない（§3.1 の `jacoco.exec`・`jacoco.classDirs` の既定の値は、AGP のこの機能が書く場所で、試作 A3 はその既定の形を確かめるものだから）。利用者のプロジェクトで同じ文が出たときの案内は §6.4 に書く。

**表に無いライブラリが要ると分かったとき**（生成済みテスト・生成されたランタイム・ハーネス・本体のどれかが import しているのに、上の表に無いもの。例: androidx のテスト用のライブラリ）: 設計者に聞かずに足してよい。本体が使うものは `implementation`、テストだけが使うものは `testImplementation` にし、版は、その時にこの機械の Gradle のキャッシュにある最も新しいものに固定して、上の定数と同じ所に名前を付けて書く（`run-suites.sh` の区間が 1 行に出す）。足したものは L1 の報告に全部書く。設計者に聞くのは、試験が確かめる内容が変わるもの（Robolectric の sdk、`@Config` に当たる設定、JaCoCo の設定）と、共有アプリ（63 ファイル）にファイルを足す必要があるものだけ。

**キャッシュを埋める（1 度だけ、人が決めて行う）**: 上の版の組み合わせ（AGP・Kotlin と、それが引く間接の依存）が、その機械の Gradle のキャッシュにそろっているとは限らない（2026-12-02 の骨組みの確認では、AGP 8.13.2 のプラグインのマーカーと aapt2、`kotlin-stdlib-jdk8` などが無かった）。そろっている版を探して差し替えることはしない（キャッシュの中身は機械ごとに違い、版が偶然で決まるため）。代わりに、次の 1 つの手順で埋める。

- 環境変数 `JSONUI_VERIFY_NATIVE_ONLINE=1` を付けて、`test_verify_run_executes_android.py`（§19.4）を 1 回流す。この変数があるときだけ、`android_project` は `gradlew` の `--offline` を外す。試験が実行するコマンドそのもの（init script と JaCoCo のレポートを含む）が依存を解決するので、後の `--offline` の実行に要るものが全部入る。
- 試験は、この変数を自分では決して設定しない。`run-suites.sh` も設定しない。ふだんの実行は `--offline` のままで、ネットワークに出ない。
- `--offline` の実行で Gradle が `No cached version available for offline mode` を出して失敗したら、試験は `_missing("the Gradle cache lacks <最初に足りなかった group:artifact:version> — run test_verify_run_executes_android.py once with JSONUI_VERIFY_NATIVE_ONLINE=1")` にする。
- 埋める実行も、共有アプリの一時の写しの中でだけ行い、デーモンを残さず（`--no-daemon`、Kotlin は in-process）、写しは消す。取りに行く先は `google()` と `mavenCentral()` だけで、送るのは依存の座標だけである。増えたキャッシュの大きさを L1 の報告に書く。

### 19.4 実行する試験（本物のテストコマンドを動かす）

既存の「実行する試験」と同じ扱い: 道具が無い環境では skip、`CI` か専用の環境変数があるときは fail。どれも、共有アプリの写しを `copy_app(tmp_path / "app")` で一時の git リポジトリにしてから動かし、`JSONUI_TEST_VERIFY_DIR` を `tmp_path` の下に向ける。fixture のフォルダそのものでは動かさない（ビルドの出力でチェックアウトを汚さないため）。期待する件数と状態は、共有アプリの設計の値（09 の §2.6 と §6 の E-3・E-5）。

| ファイル | 準備 | 確かめること |
|---|---|---|
| `test_verify_run_executes_web.py` | `fixtures/vitest-pin/package.json` の `devDependencies` に `"@vitest/coverage-v8": "4.1.11"` を足し、lock を更新する（`npm ci --prefix test_tools/tests/fixtures/vitest-pin`、`run-suites.sh:188` と CI の同じ手順で入る）。`<app>/web/node_modules` を pin の `node_modules` へのシンボリックリンクにする（`test_branch_notices_reach_agent_runs.py:98` `_runner_files` と同じ） | `run_verify(<app>, screens=["register"], platforms=["web"], …)` が 0。記録の `tests` が 14 件とも `passed`、`unit` が 4 件 `passed`、`scope.measured` が真で `real` に `web/src/viewmodels/RegisterViewModel.ts` があり、先頭に `@generated` のあるファイルが無い、`unexecuted.measured` が真、記録が `validate_record(strict=True)` で `None`。`git status --porcelain` が `web/node_modules` のほかは空。`<base>/_tmp/` が空。写しの `web/src/viewmodels/RegisterViewModel.ts` から `navigate(` を含む行を 1 つ消して（試験の中だけの変更）もう 1 度実行すると、終了コード 1 で、`unexecuted.measured` が偽 |
| `test_verify_run_executes_android.py` | `android_project(<app>)` の後に `commit_native(<app>)`。写しの `jui.config.json` の `test.verify.android` に `"gradleArgs": ["--no-daemon", "-Pkotlin.compiler.execution.strategy=in-process"]` を足す（Gradle のデーモンも Kotlin のデーモンも残さないため。00 の §7.1、09 の L1-6、10 の 2.6。既定の `[]` は `test_verify_run_cli.py` が argv で確かめる）。`JSONUI_REQUIRE_ANDROID_GRADLE` の規則に従う | 記録の `tests` が 14 件とも `passed`、`run.command` に `--rerun` と `--tests` がある、2 回続けて実行して 2 回目の記録の `run.at` が 1 回目より後で、2 回目が読んだ `TEST-*.xml` の更新時刻が 2 回目の起動以降、`scope.real` に `android/app/src/main/java/com/example/verifyapp/RegisterViewModel.kt`、`unexecuted.measured` が真。`git status --porcelain` が空（ビルドの出力は `.gitignore` の下） |
| `test_verify_run_executes_ios.py` | `ios_package(<app>)` の後に `commit_native(<app>)`。実行先は `tests/_ios_simulators.py` の `RunDevices` がこの試験のために作る機器で、その UDID を `JSONUI_TEST_VERIFY_IOS_UDID` で渡す（試験の機器は試験が消す）。`JSONUI_REQUIRE_IOS_SIMULATORS` の規則に従う | 記録の `tests` が 14 件とも `passed`、`scope.real` に `ios/Sources/VerifyApp/RegisterViewModel.swift`、`unexecuted.measured` が真。実行後に `<base>/_tmp` が空、試験の前から起動していなかった機器が止まっている。`git status --porcelain` が、§20 の試作 I1 で記録したパス（§16.3）のほかは空 |

`dev-guide/release/run-suites.sh` に区間を 3 つ足す。既存の「branch runtime, Android EXECUTED」（`:456`〜`:470`）と「branch runtime, iOS EXECUTED」（`:480`〜`:488`）の区間と同じ書き方で、名前は `verify run (web)`・`verify run (Android)`・`verify run (iOS)`、それぞれ上の 1 ファイルを、`JSONUI_REQUIRE_ANDROID_GRADLE=1`・`JSONUI_REQUIRE_IOS_SIMULATORS=1` を付けて動かす（web は pin の `npm ci` の後）。Android の区間は `_verify_native` の `GRADLE`・`AGP`・`KOTLIN` を、iOS の区間は `SWIFT_TOOLS` を 1 行に出す（`_android_runtime.PINNED` の行と同じ形）。

### 19.5 完了の条件（文書と変更の記録）

設計の決定 v2 の E（10 の 6 節の G13）。L1 は、コードと試験に加えて次を入れて完了とする。

- `test_tools/README.md`: コマンドの表に `verify run`・`verify status`（と、P1 が不合格なら `verify clean`）を足し、`verify` の節を足す。節に入れるもの: §3.1 のキーの表、§2.3 の終了コードの表、記録の置き場所（`JSONUI_TEST_VERIFY_DIR`、`~/.local/state/jsonui-test/verify/<store key>/`、01 の §1）、`verify clean` と保持する DerivedData の場所（P1 が不合格のとき）、`generate branch-tests` のフラグと `test.verify` の関係（§3.4）。
- ツールチェーンのリリースの手順が求める変更の記録（リリースノート）に、`verify run`・`verify status` を足した版の項目を書く。版の番号は `<VERIFY_RELEASE>` のまま書き、オーケストレーターが決めた番号に置き換える（設計の決定 v2 の Q30）。

---

## 20. 要試作

調査で確かめられなかったことを、実装の最初に小さく試す。結果（合否と、採った分岐）は L1 の報告に書く。

**どこで試すか**: 利用者のチェックアウトでは決して行わない。W1 は web の、A1〜A4・I1・I2・X1 は Android・iOS の、共有アプリの写し（§19.3 の `copy_app` で一時の git リポジトリにし、`android_project`・`ios_package` でビルドのファイルを書き足したもの）で行う。P1 だけは、リモートの Swift パッケージを持つプロジェクトが要るので、オーケストレーターが指定したプロジェクトを、APFS のクローン（`cp -cR <プロジェクト> <一時ディレクトリ>`）で写した先で行う（元のチェックアウトでビルドしない）。どれも、写しの中のビルドの出力と一時ディレクトリのほかは増やさない。

### W1 vitest のカバレッジの引数

- **問い**: (a) `--coverage.reportOnFailure=true` と `--coverage.thresholds.autoUpdate=false` を vitest 4.1.11 が受け付けるか。(b) 1 ファイルだけの実行で `<out>/coverage/coverage-final.json` が書かれ、キーが絶対パスか。(c) しきい値と `autoUpdate: true` を設定したプロジェクトで、設定ファイルが書き換わらないか。(d) 失敗したテストがあっても書かれるか。(e) 位置の終わりの桁が「0 始まりで、含まない」か。(f) `else if` の `if` 項目の `locations` が §21.3 の 2 つ目の入力の表のとおり（外側の `locations[1]` と内側の `locations[0]` が同じ範囲）か。
- **手順**: 共有アプリの写しの `web/` で §6.3 の argv をそのまま実行する（`register`）。全部成功で 1 回、行を 1 本失敗させて 1 回、`coverage: { thresholds: { lines: 100, autoUpdate: true } }` を設定に足して 1 回。(f) のために、§21.3 の `ElseIf.ts` を写しの `web/src/` に足し、それを呼ぶ小さなテストを 1 つ足した回も行う。
- **合否**: (a) 「知らない引数」のエラーが出ない。(b) ファイルがあり、ViewModel の絶対パスのキーがある。(c) 設定ファイルの sha256 が前後で同じ。(d) 失敗のある回にもファイルがある。(e) 早期 return の `if` 文（`if (…) return;` の形の 1 行）の `locations[0].end.column` が `;` の次の位置（0 始まり）。(f) 表のとおり。
- **不合格のとき**: (a) 受け付けない引数は外す。`autoUpdate` を外す場合は、`cwd` の `vitest.config.*` の本文に `autoUpdate` があるプロジェクトではカバレッジなしで実行し、理由を `the vitest config sets coverage.thresholds.autoUpdate` にする。(c) 書き換わるなら (a) と同じ扱い。(d) 書かれないなら、失敗のある実行は `scope.measured = false`（§9.3 の代替を使う）。(e) 違うなら §12.0 の表の vitest の列の単位を直す（`R(loc)` の終わりを 1 つずらす）。(f) 違うなら §12.2 の「else if」の規則を、実際の形で同じ道を 2 度数えないように書き直し、§21.3 の 2 つ目の入力の値を差し替える。
- **結果（2026-12-03、vitest 4.1.11 と @vitest/coverage-v8 4.1.11）**: (a)(b)(c)(d)(f) は合格。(e) は見込みと違い、終わりの桁がどれも `null` だった（行の最後の文字の後ろの位置が source map に無いと、道具が `Infinity` を入れ、JSON では `null` になる）。始まりの桁は 0 始まりの正しい値。**採った形**: `null` の終わりの桁は「その行の終わり」と読む（§12.2）。1 行の `if`（`if (…) return;`）では、`;` の次の位置にちょうどなる。同じ行に 2 つの分岐先がある三項では、2 つとも行末まで伸びるので、§12.5 の 5 に「同じ項目から作った分岐先どうしは互いを含まない」を足した。共有アプリの `register` は 14/14 と単体 4/4 が通り、実行されなかった分岐先は `EmailNormalizer` の 2 件。`_app` は単体 2/2 が通り、`ApiClient.ts` の `if (!response.ok) {` の `if-implicit-else` が 1 件。vite は、リンク先の `node_modules` の中に空のフォルダ `.vite-temp/` を残す（09 の E-0・E-11 はこれを除いて数える）。

### A1 空白を含むメソッド名の絞り込み（Gradle）

L1 はクラス単位で実行するので、この結果に左右されない。行ごとに実行する L2 のために、起動の部品（`runners.py`）を作るここで確かめる。

- **問い**: `--tests "<package>.<Pascal>BranchesTest.<M> branch <n>[ also <s>]"`（空白を含む名前。argv の 1 要素として渡す）で、その 1 本だけが実行されるか。
- **手順**: 共有アプリの写しの `android/` で、`./gradlew :app:testDebugUnitTest --rerun --tests "com.example.branchtests.RegisterBranchesTest.onSubmit branch 1"` と、also 付きの名前で 1 回ずつ。`TEST-<fqcn>.xml` の `testcase` を数える。あわせて、入れ子のクラスの `--tests <package>.*$<クラス名>`（§6.4 の 2）が、入れ子のクラスに置いたテスト 1 つ（試験の中だけで足す）を実行するか確かめる。
- **合否**: `testcase` がちょうど 1 件で、`name` が渡した名前。入れ子のクラスのテストが実行される。
- **不合格のとき**: (1) `--tests "<fqcn>.<M>*"`（メソッド名までの前方一致）を試す。これが通れば L2 は「メソッド単位で実行し、結果を行で読む」。(2) それも通らなければクラス単位。どちらに落ちたかを L2 の担当に伝える。入れ子のクラスが合わなければ、入れ子のクラスに置かれた単体テストは渡さず、そのケースを結果なし（理由 `the test class is nested`）にする。
- **結果（2026-12-02、Gradle 8.13・AGP 8.13.2）**: 合格。空白を含む名前でも、also 付きの名前でも、実行された `testcase` はその 1 件だけ。入れ子のクラスは `--tests 'com.example.unittests.*$TrialNested'` で 1 件が実行された。L2 は行ごとの絞り込みを使える。

### A2 必ず再実行させる

- **問い**: `--rerun` で、入力が変わっていないテストのタスクが実行されるか。古い XML を読むことが無いか。
- **手順**: §6.4 の argv を 2 回続けて実行する。次に `--rerun` を外して同じことをする（§6.4 の 3 の削除だけに頼る形）。
- **合否**: どちらも、2 回目の Gradle の出力でテストのタスクが `UP-TO-DATE`・`FROM-CACHE` にならず、`TEST-*.xml` の更新時刻が 2 回目の起動以降。
- **不合格のとき**: `--rerun` だけ不合格 → `--rerun` を argv から外す。削除だけの形も不合格 → init script に `p.tasks.named(cfg.taskName).configure { it.outputs.upToDateWhen { false } }` を足す（カバレッジなしのときも init script を渡すようにする）。
- **結果（2026-12-02）**: 合格。`--rerun` ありでも、`--rerun` なしで §6.4 の 3 の削除だけでも、2 回目のテストのタスクは `UP-TO-DATE`・`FROM-CACHE` にならず、`TEST-*.xml` の更新時刻は 2 回目の起動の後だった。

### A3 init script で JaCoCo の XML を作る

- **問い**: §6.4 の init script で、プロジェクトのビルドファイルを変えずに `<run>/android/<screen>/jacoco.xml` が書かれるか。1 クラスだけの実行で、その画面の ViewModel の行が 0 でないか。
- **手順**: 共有アプリの写しの `android/`（§19.3 の `app/build.gradle.kts` は JaCoCo のプラグインと単体テストのカバレッジを有効にしている）で、§6.4 の argv を `register` の分実行する。
- **合否**: XML があり、ViewModel の `sourcefile` に `ci > 0` の `line` がある。`git status` で `build/` の外に差分が無い。
- **不合格のとき**: `jacoco.reportTask` と `jacoco.reportXml` を必須のキーにし、プロジェクト自身のレポートのタスクを使う: argv の最後を `<projectPath>:<reportTask>` にし、実行の前に `<reportXml>` を消し、実行の後に更新時刻が起動以降であることを確かめて読む。init script は書かない（A2 で必要になった場合を除く）。
- **結果（2026-12-02）**: init script の形は合格（プロジェクトのビルドファイルを変えずにレポートのタスクが動き、XML ができた）。ただし、最初に決めていた `jacoco.classDirs` の既定（`…/transform<Variant>ClassesWithAsm/dirs`）は AGP 8.13 では作られず、XML は空だった。class は `app/build/tmp/kotlin-classes/debug` にあり、そこを指すと `RegisterViewModel.kt` の `ci > 0` の行が 49 行になった。そこで既定の場所を直すことにし、まずテストのタスクのクラスパスから決める形を試した（下の「やり直しの結果」）。
- **やり直しの結果（2026-12-02）**: テストのタスクのクラスパスから決める形は不合格。Gradle は閉包を受け付けてビルドは成功したが、クラスパスのうちビルドのフォルダの下で `.jar`・`.aar` でないものは Java のリソースのフォルダ 2 つだけで、`kotlin-classes/debug` は無かった（AGP 8.13 は本体のクラスを jar で渡す）。XML に `sourcefile` は 1 つも無かった。**採った形**: `jacoco.classDirs` の既定を、固定の 2 つ（`<module>/build/tmp/kotlin-classes/<variant>` と `<module>/build/intermediates/javac/<variant>/compile<Variant>JavaWithJavac/classes`）にし、init script は `cfg.classDirs` をそのまま読む（§3.1・§6.4）。`kotlin-classes/debug` を指した形で `RegisterViewModel.kt` の `ci > 0` の行が 49 行になることは、最初の A3 で確かめてある。

### A4 デーモンを止めない

`verify run` は Gradle のデーモンを既定のまま使い、残ってよく、止めない（設計の決定 v2 の Q26。§6.4）。デーモンを残さないための試作はしない。代わりに、止めないことを確かめる。

- **問い**: `verify run` の前から動いていた Gradle のデーモン（利用者のもの）が、`verify run` の後も動いているか。
- **手順**: 共有アプリの写しの `android/` で、先に `./gradlew help` を 1 回実行してデーモンを起こし、そのプロセス ID を控える。続けて `gradleArgs` を既定（`[]`）のまま `verify run register --platform android` を実行する。最後に、試作が起こしたデーモンを、控えたプロセス ID に `kill` して止める（`gradlew --stop` は使わない）。
- **合否**: `verify run` の後、控えたプロセス ID が生きている。`verify run` の argv に `--stop` も `--no-daemon` も無い。
- **不合格のとき**: `verify run` の中で何がデーモンを止めたかを調べて直す（§6.4 の決まりは変えない）。
- **結果（2026-12-03）**: 合格。先に `./gradlew help` で起こしたデーモンは、`gradleArgs` が既定の `[]` のままの `verify run register --platform android`（終了コード 0）の後も生きていた。記録の `run.command` に `--stop` も `--no-daemon` も無い。試作が起こしたデーモン（Gradle と Kotlin）は、控えたプロセス ID に `kill` して止めた。

### I1 `xcrun llvm-cov export` の引数

- **問い**: (a) 1 クラスだけの実行の後、`Build/ProfileData/*/Coverage.profdata` があるか。(b) 対象はアプリの実行ファイルか、`.debug.dylib` か、テストのバンドルか。(c) 複数の対象を渡すときの `-object` と `-arch` の並べ方。(d) `Build/ProfileData` を消してから同じ DerivedData で 2 つ目の画面を実行すると、その画面だけのカバレッジになるか。(e) `mismatched data` の警告が出ないか。
- **手順**: 共有アプリの写しの `ios/`（`ios_package` で `Package.swift` を書いたもの）で、§6.5 を `register` と `_app`（app contracts spec の単体テストだけ。`ApiClientContractTests` を実行し、`RegisterViewModel` は動かない）で続けて実行し、それぞれの後で §8.3 の 1〜4 を行う。実行の前後で写しの `git status --porcelain --ignored` を取り、xcodebuild がプロジェクトの中に書いたパスを控える。
- **合否**: (a) ある。(b) §8.3 の 3 で 1 つ以上残る。(c) 書き出しの終了コードが 0。(d) 2 つ目の書き出しで、1 つ目の画面の ViewModel の `summary.lines.covered` が、1 つ目の書き出しより小さい（1 つ目の画面のテストの分が入っていない）。(e) 出ない。プロジェクトの中に書かれたパスは合否にしない（控えたものを §16.3 に書き足す）。
- **不合格のとき**: (b)(c) 対象を 1 つずつ書き出し、同じファイル・同じ範囲の region の `count` を足し合わせる。(d) 画面ごとに `<run>/ios/<screen>/DerivedData` を使う（画面ごとにビルドし直す。遅くなるので、その旨を `notes` に書く）。(e) 規則どおり `measured = false`（何もしない）。
- **結果（2026-12-02、iOS 26.5 のシミュレーター 1 台、共有アプリの写し）**: 合格。(a) `register` の後も `_app` の後も `Build/ProfileData/<UDID>/Coverage.profdata` が 1 つ。(b) §8.3 の 2 の候補で存在したのは `Build/Products/Debug-iphonesimulator/VerifyAppTests.xctest/VerifyAppTests` の 1 つだけ（Swift パッケージなので `.app` も `.debug.dylib` も無い）。(c) `-instr-profile` と `-arch arm64` とその 1 つで、書き出しの終了コードは 0（対象が 1 つなので、`-object` を並べる形はこの写しでは確かめていない）。(d) `RegisterViewModel.swift` の `summary.lines.covered` は `register` の後が 88、`_app` の後が 0。(e) `mismatched data` は出ない。実行の前後で写しの `git status --porcelain --ignored` は空で、§16.3 に足すパスは無い。

### I2 region の形

- **問い**: (a) §12.4 の表の前提（if の条件・then・else の region、guard の else、case ごとの region、三項の 2 つ、catch、レコード名の `fu_`・`fU_`・`fA_`・`vpfi`）が、今の Xcode の書き出しで成り立つか。(b) region の列の単位（§12.0 の表では 1 始まりの UTF-8 のバイト）。
- **手順**: 共有アプリの写しの `ios/` に §21.5 の `RegisterViewModel.swift` を別の名前（`Probe.swift`）で足し、7 行目の前に `let label = "山田"; if label.isEmpty { return }` の 1 行を足したものと、それを呼ぶテストを試作の中だけで足して実行し、書き出しを §12.4 に通す。
- **合否**: (a) §21.5 の期待どおりの分岐先が出る（足した行の分だけ行番号がずれる）。(b) 足した行の `if` の then の region の開始の列が、`山田` を 3 バイトずつ数えた値に合う。
- **不合格のとき**: 合わなかった行だけ表を書き直し、fixture の書き出しを実物に差し替える。else なしの if（条件の region からの計算）が安定しなければ、iOS では `if-implicit-else` を作らない（`notes` に `ios: if-implicit-else is not derived` と書く）。(b) が違えば §12.0 の表の `llvm-cov export` の単位を、実際に合った単位（`utf16-1` など）に直す。
- **結果（2026-12-03、iOS 26.5、共有アプリの写しに試しのファイルを足して）**: (a)・(b) とも合格。(b) 列は UTF-8 のバイトで 1 から数える（日本語の文字列を含む行で、`{` の列が UTF-8 のバイト数 + 1 だった。§12.0 の表の `utf8-1` のとおり）。(a) §21.5 の期待どおりの分岐先が出た（`guard-else`、`if-then`、`if-implicit-else`、明示のクロージャ、`catch` の 2 つ）。`do` の本体、`try` の後の続き、`if` の後の続き、関数の本体の region は分岐先にならない。プロパティの初期値は範囲の外なので捨てられる。見込みに無かったもの: `fatalError("unexpected")` の文の引数が `@autoclosure` で、別のレコード（暗黙のクロージャ）の region として出た。これは分岐先にしないことにした（§12.4 の表を直した）。§21.5 の fixture の書き出しに、この形のレコードを 1 つ足し、期待する分岐先が変わらないことを確かめる。

### P1 新しい DerivedData でのパッケージの解決

- **問い**: リモートの Swift パッケージを持つプロジェクトが、新しい DerivedData で、ネットワークなしでビルドできるか。どの引数が要るか。
- **手順**: リモートのパッケージを持つプロジェクト（オーケストレーターが指定する）を、上の「どこで試すか」のとおり一時ディレクトリにクローンで写し、その写しで行う。まずネットワークありで `-clonedSourcePackagesDirPath <dir>` を付けて 1 回ビルドして `<dir>` を埋める（このネットワークを使う 1 回は、試作をする実装者が自分の機械で行う）。次にネットワークを使えない状態（到達できないプロキシを環境変数で指す）で、§6.5 の argv に次を順に足して試す: (1) 何も足さない、(2) `-clonedSourcePackagesDirPath <dir>`、(3) (2) + `-disableAutomaticPackageResolution`、(4) (3) + `-skipPackageUpdates`。
- **合否**: ビルドが通りテストが始まる最初の組み合わせ。
- **合格のとき**: その引数を §6.5 の argv に足す。`clonedPackagesDir` の既定を `<base>/<store key>/_ios-packages` にする（記録の隣。消してよい。`verify run` は消さない）。パッケージがまだ無いときは、その 1 回だけネットワークを使うことを標準エラーに 1 行出す。
- **どれも不合格のとき**: DerivedData を保持する形にする（設計の決定 v2 の Q26）。§6.5 の「P1 が不合格のとき」のとおり、DerivedData を `~/Library/Caches/jsonui-test/verify/<store key>/DerivedData` に置いて消さず、§2.6 の `verify clean` を足す（`verify/clean.py`、§19.1 の `test_verify_clean.py`、§19.5 の README の項目）。実装を止める必要はない。
- **結果（2026-12-03）**: 合格。採ったのは (2)（`-clonedSourcePackagesDirPath` だけ）。リモートのパッケージを 2 つ持つテスト用のアプリの写しで、ネットワークを使えない形にして、毎回新しい `-derivedDataPath` で `xcodebuild build` を流した。(1) 何も足さない形も解決は通ったが、利用者の SwiftPM の共有キャッシュ（`~/Library/Caches/org.swift.swiftpm/repositories`）から取り込んでいた（直前のネットワークの 1 回で埋まっていたもの。キャッシュの無い機械ではネットワークが要る）。(2) は、渡した場所の中だけで解決した。(3)(4) も通ったが、(2) で足りる。どれも 10〜11 秒でコンパイルの段まで進んだ。注意: このアプリは、手元にあるパッケージの版とアプリのコードが合わずコンパイルが通らないので、合否は「パッケージの解決が通り、コンパイルの段に入るか」で見た（テストの開始までは確かめていない）。**§2.6 の `verify clean` は作らない**（DerivedData は実行ごとの一時ディレクトリのまま）。

### X1 失敗したテストの結果バンドル

- **問い**: 失敗したテストの `Test Case` の下に `nodeType: "Failure Message"` の節があり、`name` に文が入っているか。
- **手順**: 共有アプリの写しの `ios/` で、`RegisterViewModel.swift` を試作の中だけ変えて行を 1 本失敗させ、§7.1 の iOS の 1 を実行する。
- **合否**: ある。
- **不合格のとき**: 失敗メッセージを `""` にし（`failure` は `{"message": ""}`）、`notes` に `ios: failure messages are not in the test-results output` と書く。fixture の `xcresult-tests.json` を実物に差し替える。
- **結果（2026-12-02）**: 合格。14 件中 1 件を失敗させると（xcodebuild の終了コード 65）、`xcrun xcresulttool get test-results tests` の出力で、その `Test Case` の下に `nodeType` が `Failure Message` の節があり、`name` に `XCTAssertEqual failed: …` の文が入っていた。

---

## 21. 受け入れ試験

入力と、期待する出力（状態の値・行・ファイルの中身）。画面の見た目には依らない。

### 21.1 期待するテストの一覧

**入力**（一時ディレクトリの git リポジトリ。app はルート）

`jui.config.json`:

```json
{
  "spec_directory": "docs/screens/json",
  "platforms": { "web": { "root": ".", "unitTestsDir": "tests/unit/contracts" } },
  "mock": { "mockDir": "tests/mocks", "swagger": ["docs/api/openapi.json"] },
  "test": { "verify": { "web": {} } }
}
```

`docs/screens/json/register.spec.json`:

```json
{
  "type": "screen_spec",
  "metadata": { "name": "Register", "displayName": "会員登録", "layoutFile": "register" },
  "transitions": [ { "destination": "RegisterDone" }, { "destination": "Login" } ],
  "dataFlow": {
    "viewModel": { "methods": [ { "name": "onSubmit" }, { "name": "onEmailChanged", "params": [ { "name": "value", "type": "String" } ] } ] },
    "useCases": [ { "name": "RegisterUseCase", "repositories": ["UserRepository"], "methods": [ { "name": "register", "calls": ["UserRepository.createUser"] } ] } ],
    "repositories": [ { "name": "UserRepository", "methods": [ { "name": "createUser", "endpoint": "POST /members" } ] } ]
  },
  "branchContracts": { "methods": { "onSubmit": {
    "branches": [
      { "when": { "data.email": "" }, "then": { "data.emailError": "required", "api": "none" } },
      { "note": "画面の描画は画面テストで確かめる" },
      { "when": { "api.createUser": "default" }, "then": { "transition": "RegisterDone" } },
      { "when": { "api.createUser": "error_409" }, "then": { "transition": "Login" } },
      { "when": { "api.createUser": "error_503" }, "then": { "data.submitting": false },
        "alsoStatuses": { "api.createUser": ["422"] } }
    ],
    "excludedOutcomes": { "api.createUser": { "500": { "by": "unreachable", "reason": "サーバーは 500 を返さない" } } }
  } } },
  "unitContracts": [ { "target": "PasswordStrength", "cases": [ { "name": "empty_is_none" }, { "name": "letters_only_is_weak" } ] } ]
}
```

Android・iOS の期待（下の表）を作るときは、`platforms` に 2 つを足した設定にする（web だけの設定では `effective_platforms(["web"], None)` が `("web",)` で、Android・iOS の組は対象でなくなる）:

```json
{
  "platforms": {
    "web":     { "root": ".", "unitTestsDir": "tests/unit/contracts" },
    "android": { "root": "android", "unitTestsDir": "app/src/test/java/com/example/signup/unittests" },
    "ios":     { "root": "ios", "unitTestsDir": "Tests/Unit" }
  },
  "test": { "verify": {
    "web": {},
    "android": { "task": ":app:testDebugUnitTest", "package": "com.example.signup.branchtests" },
    "ios": { "scheme": "Signup", "testTarget": "SignupTests", "module": "signup_dev", "destination": { "name": "verify fixture" } }
  } }
}
```

（`spec_directory`・`mock` は上と同じ。`test_verify_expected.py` は `config.load` を呼ばず、`bind_screen(…, platform=<p>, package="com.example.signup.branchtests", module="signup_dev", config_platforms=["web", "android", "ios"])` と `expected_tests` を直接呼ぶので、`android/`・`ios/` のディレクトリは作らなくてよい。）

`tests/mocks/generated/createUser.mock.json`: `source` = `{"method": "POST", "path": "/members", "operationId": "createUser"}`、`activeScenario` = `"default"`、`scenarios` = `default`（201）・`error_409`・`error_422`・`error_500`・`error_503`（それぞれその番号）。`docs/api/openapi.json`: `POST /members`（`operationId: createUser`）の `responses` に `201`・`409`・`422`・`500`・`503`。

**期待**（`expected_tests` の `(container, name)`、この順）

| プラットフォーム | container | name |
|---|---|---|
| web | `register.onSubmit` | `branch 1: data.email=""` ／ `branch 3: api.createUser="default"` ／ `branch 4: api.createUser="error_409"` ／ `branch 5: api.createUser="error_503"` ／ `branch 5: api.createUser="error_503" [+422 via error_422]` |
| Android（`package` = `com.example.signup.branchtests`） | `com.example.signup.branchtests.RegisterBranchesTest` | `onSubmit branch 1` ／ `onSubmit branch 3` ／ `onSubmit branch 4` ／ `onSubmit branch 5` ／ `onSubmit branch 5 also 422` |
| iOS | `RegisterBranchesTest` | `test_onSubmit_branch_1` ／ `test_onSubmit_branch_3` ／ `test_onSubmit_branch_4` ／ `test_onSubmit_branch_5` ／ `test_onSubmit_branch_5_also_422` |

記録の `expected`: `[{"method":"onSubmit","branch":1,"also":null},{"method":"onSubmit","branch":3,"also":null},{"method":"onSubmit","branch":4,"also":null},{"method":"onSubmit","branch":5,"also":null},{"method":"onSubmit","branch":5,"also":"422"}]`。2 番（note の行）は入らない。

`expected_units(…, "register", "web", ["web"])`（`tests/unit/contracts/PasswordStrength.contract.test.ts` に `describe('PasswordStrength', …)` と 2 つの `it` があるとき）: 2 件とも `implemented = True`、`sites = ((<そのファイルの絶対パス>, "PasswordStrength"),)`。次の 2 つは別のケースとして確かめる。

- ファイルだけを消す（`tests/unit/contracts/` は残る）→ 2 件とも `implemented = False`、`why_missing = "no test implements this case"`（`PAIR_MISSING`。`check_unit_contracts` がプラットフォームを「走査できない」にするのは `unitTestsDir` のディレクトリが無いときだけ。`UC:1905`〜`1916`）。
- ディレクトリ `tests/unit/contracts` ごと消す → 2 件とも `implemented = False`、`why_missing` は `report.unscannable["web"]` の文（`unit test directory not found: <絶対パス> — declared cases for web cannot be compared against anything. …` で始まる）。

### 21.2 結果の読み取り

**入力** `vitest.json`（`<T>` = 生成テストの絶対パス、`<U>` = 単体テストの絶対パス）:

```json
{ "numTotalTests": 7, "numPassedTests": 6, "numFailedTests": 1, "success": false,
  "testResults": [
    { "name": "<T>", "status": "failed", "assertionResults": [
      { "ancestorTitles": ["register.onSubmit"], "title": "branch 1: data.email=\"\"", "status": "passed", "duration": 12.4, "failureMessages": [] },
      { "ancestorTitles": ["register.onSubmit"], "title": "branch 3: api.createUser=\"default\"", "status": "passed", "duration": 8, "failureMessages": [] },
      { "ancestorTitles": ["register.onSubmit"], "title": "branch 4: api.createUser=\"error_409\"", "status": "failed", "duration": 31, "failureMessages": ["AssertionError: expected 'Register' to be 'Login'\n    at …"] },
      { "ancestorTitles": ["register.onSubmit"], "title": "branch 5: api.createUser=\"error_503\"", "status": "passed", "duration": 9.6, "failureMessages": [] },
      { "ancestorTitles": ["register.onSubmit"], "title": "branch 5: api.createUser=\"error_503\" [+422 via error_422]", "status": "passed", "duration": 7, "failureMessages": [] } ] },
    { "name": "<U>", "status": "passed", "assertionResults": [
      { "ancestorTitles": ["PasswordStrength"], "title": "empty_is_none", "status": "passed", "duration": 1.2, "failureMessages": [] },
      { "ancestorTitles": ["PasswordStrength"], "title": "letters_only_is_weak", "status": "passed", "duration": 0.8, "failureMessages": [] } ] }
  ] }
```

**期待** `tests`:

```json
[
  { "method": "onSubmit", "branch": 1, "also": null,  "name": "register.onSubmit branch 1: data.email=\"\"", "status": "passed", "durationMs": 12, "failure": null },
  { "method": "onSubmit", "branch": 3, "also": null,  "name": "register.onSubmit branch 3: api.createUser=\"default\"", "status": "passed", "durationMs": 8, "failure": null },
  { "method": "onSubmit", "branch": 4, "also": null,  "name": "register.onSubmit branch 4: api.createUser=\"error_409\"", "status": "failed", "durationMs": 31,
    "failure": { "message": "AssertionError: expected 'Register' to be 'Login'\n    at …" } },
  { "method": "onSubmit", "branch": 5, "also": null,  "name": "register.onSubmit branch 5: api.createUser=\"error_503\"", "status": "passed", "durationMs": 10, "failure": null },
  { "method": "onSubmit", "branch": 5, "also": "422", "name": "register.onSubmit branch 5: api.createUser=\"error_503\" [+422 via error_422]", "status": "passed", "durationMs": 7, "failure": null }
]
```

**期待** `unit`:

```json
[
  { "target": "PasswordStrength", "case": "empty_is_none", "name": "PasswordStrength empty_is_none", "status": "passed", "durationMs": 1, "failure": null },
  { "target": "PasswordStrength", "case": "letters_only_is_weak", "name": "PasswordStrength letters_only_is_weak", "status": "passed", "durationMs": 1, "failure": null }
]
```

同じ内容の Android（`TEST-….xml` の `<testcase name="onSubmit branch 5 also 422" classname="com.example.signup.branchtests.RegisterBranchesTest" time="0.823"/>` など。4 番に `<failure message="expected:&lt;Login&gt; but was:&lt;Register&gt;">…</failure>`）と iOS（`Test Suite` `RegisterBranchesTest` の下の `Test Case` `test_onSubmit_branch_5_also_422()`、`result: "Passed"`、`durationInSeconds: 0.81`。4 番は `result: "Failed"` と子の `Failure Message`）からも、キー・`status` が同じ 5 件になる（`name` は実行系の名前そのまま: Android は `onSubmit branch 5 also 422`、iOS は `test_onSubmit_branch_5_also_422()`。`durationMs` は 823・810。4 番の `failure.message` は Android が `expected:<Login> but was:<Register>`（`message` 属性）、iOS が最初の `Failure Message` の `name`）。上の `vitest.json` には `fullName` が無いので、web の `name` は §7.1 の代わりの作り方（`ancestorTitles` と `title` を空白でつなぐ）で作られる。

`vitest.json` から 3 番の要素を除くと、`tests` は 4 件、`missing` は 1（`onSubmit branch 3`）。`vitest.json` が無いと `tests` は `[]`、`missing` は 5、`unit` は 2 件とも `{"target": "PasswordStrength", "case": <ケース名>, "name": null, "status": "missing", "durationMs": null, "failure": null}`（理由 `the runner reported no result for this test (tests/unit/contracts/PasswordStrength.contract.test.ts)` は標準エラーと `unitMissing` に出る）。

同じ `vitest.json` の 4 番の `failureMessages` を `["first", "second"]` にすると、`failure.message` は `"first"`。2001 文字の 1 つのメッセージなら、先頭の 2000 文字（マークなし）。

### 21.3 web のカバレッジ

**入力** `src/viewmodels/RegisterViewModel.ts`（行番号は左の数字。字下げは空白 2 つずつ）:

```
 1 import { ApiError } from "@/lib/api";
 2 import { RegisterViewModelBase } from "@/generated/viewmodels/RegisterViewModelBase";
 3 export class RegisterViewModel extends RegisterViewModelBase {
 4   submitting = false;
 5
 6   async onSubmit(): Promise<void> {
 7     if (this.submitting) return;
 8     if (this.data.email === "") {
 9       this.updateData({ emailError: "required" });
10       return;
11     }
12     this.submitting = true;
13     try {
14       await this.useCase.register(this.data.email, this.data.password);
15       this.router.push("/register/done");
16     } catch (error) {
17       if (!(error instanceof ApiError)) throw error;
18       if (error.status === 409) {
19         this.router.push("/login");
20       } else {
21         console.warn("register failed", error.status);
22       }
23     } finally {
24       this.submitting = false;
25     }
26   }
27
28   onEmailChanged(value: string): void {
29     this.updateData({ email: value, emailError: value === "" ? "required" : "" });
30   }
31 }
```

`coverage-final.json` のこのファイルの値（1・3・4 番の行だけが走ったときの回数。桁は 0 始まり）:

| `branchMap` の id | type | `locations[0]` | `locations[1]` | `b` |
|---|---|---|---|---|
| 0 | `if` | 7:4 → 7:32 | `{}` | `[0, 3]` |
| 1 | `if` | 8:4 → 11:5 | `{}` | `[1, 2]` |
| 2 | `if` | 17:6 → 17:52 | `{}` | `[0, 1]` |
| 3 | `if` | 18:6 → 22:7 | 20:13 → 22:7 | `[1, 0]` |
| 4 | `cond-expr` | 29:63 → 29:73 | 29:76 → 29:78 | `[0, 0]` |

`fnMap`: `onSubmit`（`f` = 3）、`onEmailChanged`（`f` = 0）。無名の関数は無い。`statementMap` の開始行と `s`: 7:3、8:3、9:1、10:1、12:2、14:2、15:1、17:1、18:1、19:1、21:0、24:2、29:0。

**期待**

- `executed_lines` = 11。
- `extents`（`contracted` は §21.1 の spec による）:

  | owner | startLine | endLine | contracted | armsTotal | armsUnexecuted |
  |---|---|---|---|---|---|
  | method `onSubmit` | 6 | 26 | true | 8 | 2 |
  | method `onEmailChanged` | 28 | 30 | false | 2 | 2 |

  `onSubmit` の分岐先は 9 つ（7 行目の then・else なし、8 行目の then・else なし、catch、17 行目の then・else なし、18 行目の then・else）。20 行目からの else はログだけなので抑制され、数えない。
- `unexecuted.branches`（この順）:

  | 行 | kind | start | end | owner | tags | suppressed.rule |
  |---|---|---|---|---|---|---|
  | 7 | `if-then` | 7:5 | 7:33 | `onSubmit` | `["early-exit"]` | — |
  | 17 | `if-then` | 17:7 | 17:53 | `onSubmit` | `["defensive"]` | — |
  | 20 | `if-else` | 20:14 | 22:8 | `onSubmit` | `["logging"]` | `logging` |
  | 29 | `ternary-then` | 29:64 | 29:74 | `onEmailChanged` | `[]` | — |
  | 29 | `ternary-else` | 29:77 | 29:79 | `onEmailChanged` | `[]` | — |

- 1 件目の `excerpt` は `if (this.submitting) return;`、`id` は `7e300142d79f1412d02c8c8fdda964cc4a624088`（`path` が `web/src/viewmodels/RegisterViewModel.ts` のとき。`record.branch_id("web/src/viewmodels/RegisterViewModel.ts", "method", "onSubmit", "if-then", "if (this.submitting) return;", 0)` の値）。2 件目の `id` は `8a8e9aa31c292732ae987f45ab7e9e55b7b5bcad`（`excerpt` が `if (!(error instanceof ApiError)) throw error;`）。
- ファイルの先頭に空行を 3 つ足し、`coverage-final.json` のすべての行番号（`statementMap`・`fnMap`・`branchMap` の `loc`・`locations` の `start.line`・`end.line`）も同じく 3 つずらしても、`id` は 5 件とも変わらない（`start.line` だけが 3 増える）。
- 17 行目の上に `// jsonui-verify: ignore ApiError 以外は上位で処理する` を足し、`coverage-final.json` の 17 行目以降の行番号を 1 つずらすと、2 件目の `suppressed` が `{"rule": "marker", "reason": "ApiError 以外は上位で処理する"}` になり、`onSubmit` の `armsTotal` は 6、`armsUnexecuted` は 1（マークは、その行で始まる分岐先の全部に当たる。17 行目の `if` の then 側と、同じ所で始まる else なしの側の 2 つが抑制される。§12.6 の 5）。
- テストに失敗があるときは、同じ入力でも `unexecuted` は `{"measured": false, "reason": "not every test passed (1 failed, 0 missing)", "branches": []}`、`extents` は `[]`。`scope.measured` は真のまま。

**2 つ目の入力（else if）** `src/ElseIf.ts`（字下げは空白 2 つずつ。クラス名 `ElseIf` を `unitContracts[].target` に置いた spec で、ViewModel 以外のクラスの範囲として読む）:

```
 1 export class ElseIf {
 2   pick(x: number): void {
 3     if (x > 1) {
 4       this.a();
 5     } else if (x > 0) {
 6       this.b();
 7     } else {
 8       this.c();
 9     }
10   }
11   a(): void {}
12   b(): void {}
13   c(): void {}
14 }
```

`branchMap`（`x = 2` で 1 回だけ呼んだときの値。桁は 0 始まり）:

| id | type | `locations[0]` | `locations[1]` | `b` |
|---|---|---|---|---|
| 0 | `if` | 3:4 → 9:5 | 5:11 → 9:5 | `[1, 0]` |
| 1 | `if` | 5:11 → 9:5 | 7:11 → 9:5 | `[0, 0]` |

期待:

- id 0 の `if-else`（範囲 5:11 → 9:5）は作らない（id 1 の `locations[0]` と同じ範囲。§12.2 の「else if」）。
- id 1 の `if-then` は記録の位置で 5:12 → 9:6、`contain_end` は 7 行目の `else` の位置（記録の列で 7:7）。id 1 の `if-else` は 7:12 → 9:6。
- `if-else`（7:12 から）は `if-then` の含む範囲（5:12 → 7:7）の外なので捨てない。`unexecuted.branches` は `5` 行目の `if-then` と `7` 行目の `if-else` の 2 件。
- `extents` の `helper` `ElseIf`（1〜14 行）の `armsTotal` = 3（id 0 の `if-then`、id 1 の `if-then`・`if-else`）、`armsUnexecuted` = 2。

**3 つ目の入力（spec に無いクラスと、app contracts spec の target のクラス。§11.5）** 1 つ目の入力に次の 2 ファイルを足し、試験の中で app contracts spec（`unitContracts: [{"target": "ApiClient", "cases": [{"name": "retries_once"}]}]`）を置く。`coverage-final.json` には 2 ファイルとも、`statementMap` の 3 行目の文 1 つ（`s` = 1）と、関数 1 つ（`f` = 1）を足す。

`src/lib/Formatter.ts`（spec のどこにも名前が無いクラス）:

```
 1 export class Formatter {
 2   trim(s: string): string {
 3     return s.trim();
 4   }
 5 }
```

`src/lib/ApiClient.ts`（app contracts spec の target のクラス）。`branchMap` に id 0、type `cond-expr`、`locations` は 3:19 → 3:20 と 3:23 → 3:24、`b` = `[1, 0]`:

```
 1 export class ApiClient {
 2   send(retry: boolean): number {
 3     return retry ? 2 : 1;
 4   }
 5 }
```

期待:

- 画面 `register` の記録: `extents` に `{"path": "src/lib/Formatter.ts", "owner": {"kind": "helper", "name": "Formatter"}, "startLine": 1, "endLine": 5, "contracted": false, "armsTotal": 0, "armsUnexecuted": 0}` が入る（ViewModel の 2 件の前。`path` のバイト順）。
- 同じ記録で、`src/lib/ApiClient.ts` の範囲は `extents` に無く、その分岐先（3 行目の `ternary-else`）は `unexecuted.branches` に無い（§12.5 の 1 で捨てる）。`src/lib/ApiClient.ts` は `inputs.files` に `implementation` で入り、`scope.real` にも `executedLines` 1 で入る。
- 同じ入力を `_app` の記録として組み立てると、`ApiClient` の helper（1〜5 行、`contracted: true`、`armsTotal` 2、`armsUnexecuted` 1）が入り、3 行目の `ternary-else` が `unexecuted.branches` に入る。

### 21.4 Android のカバレッジ

**入力** `RegisterViewModel.kt`（字下げは空白 4 つずつ）:

```
 1 package com.example.signup.viewmodels
 2
 3 class RegisterViewModel(private val useCase: RegisterUseCase) : ViewModel() {
 4     private fun onSubmit() {
 5         if (submitting) return
 6         val email = _data.value.email
 7         if (email.isEmpty()) {
 8             _data.update { it.copy(emailError = "required") }
 9             return
10         }
11         viewModelScope.launch {
12             try {
13                 useCase.register(email)
14                 onNavigate?.invoke(Screen.Done)
15             } catch (e: HttpException) {
16                 when (e.code()) {
17                     409 -> onNavigate?.invoke(Screen.Login)
18                     else -> Log.w("register", "failed")
19                 }
20             } catch (e: Exception) {
21                 error("unexpected")
22             }
23         }
24     }
25 }
```

`jacoco.xml` の `package name="com/example/signup/viewmodels"` の `sourcefile name="RegisterViewModel.kt"` の `line`（`nr`: `mi`, `ci`, `mb`, `cb`）: 5: 1,3,1,1 ／ 6: 0,4,0,0 ／ 7: 0,3,0,2 ／ 8: 0,6,0,0 ／ 9: 0,1,0,0 ／ 11: 0,8,0,0 ／ 13: 0,5,0,0 ／ 14: 0,6,1,1 ／ 15: 0,2,0,0 ／ 16: 0,4,1,1 ／ 17: 0,6,1,1 ／ 18: 4,0,0,0 ／ 21: 3,0,0,0 ／ 24: 0,1,0,0。

**期待**

- `executed_lines` = 12（`ci > 0` の行）。
- `extents`: method `onSubmit`、4〜24 行、`armsTotal` = 4（7 行目からの `if-then`、15 行目からの `catch`、17 行目の `switch-case`、5 行目の行単位）、`armsUnexecuted` = 1。11 行目からの `launch { }` は実行されたクロージャなので数えない。
- `unexecuted.branches`（この順）:

  | 行 | kind | precision | tags | suppressed |
  |---|---|---|---|---|
  | 5 | `line-partial` | `line` | `[]` | — |
  | 14 | `line-partial` | `line` | `[]` | `compiler`（`safe-call or cast nil arm`） |
  | 17 | `line-partial` | `line` | `[]` | `compiler`（`safe-call or cast nil arm`） |
  | 18 | `switch-default` | `arm` | `["logging"]` | `logging` |
  | 20 | `catch` | `arm` | `["defensive"]` | `unreachable`（`the arm cannot be reached by construction (error)`） |

- 16 行目（`when` の行。`mb` = 1）は出ない: 18 行目の実行されなかった枝がその 1 つを説明する。
- 5 行目の `start` は `{"line": 5, "column": null}`、`end` は `{"line": 5, "column": null}`（行単位なので列は書かない。01 の §6.6）。`id` は `21d6dcbe12b9ae16ac78cad431131b4edd06e86f`（`path` が `android/app/src/main/java/com/example/signup/viewmodels/RegisterViewModel.kt` のとき。`branch_id(<path>, "method", "onSubmit", "line-partial", "if (submitting) return", 0)`）。
- `line` の `ci` を全部 0 にした XML では `measured = false`、理由は §8.2 の 5 の文。

### 21.5 iOS のカバレッジ

**入力** `RegisterViewModel.swift`（字下げは空白 4 つずつ）:

```
 1 import Foundation
 2
 3 final class RegisterViewModel {
 4     var data = RegisterData()
 5
 6     func onSubmit() {
 7         guard !submitting else { return }
 8         if data.email.isEmpty {
 9             data.emailError = "required"
10             return
11         }
12         submitting = true
13         task = Task { @MainActor [weak self] in
14             do {
15                 try await self?.useCase.register()
16                 self?.navigateToDone = true
17             } catch ApiError.status(409) {
18                 self?.navigateToLogin = true
19             } catch {
20                 fatalError("unexpected")
21             }
22         }
23     }
24 }
```

書き出しの `functions[]`（`regions` は `行:桁 → 行:桁` と `count`。先頭がそのレコードの 1 つ目）:

| レコード名の終わり | regions |
|---|---|
| `…4datavpfi` | 4:16 → 4:30（3） |
| `…8onSubmityyF` | 6:21 → 23:6（3）、7:32 → 7:42（0）、8:12 → 8:30（3）、8:31 → 11:10（1） |
| `…8onSubmityyFyyYaYbScMYccfU_` | 13:21 → 22:10（2）、14:16 → 17:14（2）、15:51 → 17:14（1）、17:42 → 19:14（1）、19:21 → 21:14（0） |

`files[]` のこのファイルの `summary.lines.covered` = 12。

**期待**

- `executed_lines` = 12。
- `extents`: method `onSubmit`、6〜23 行、`armsTotal` = 4（7 行目の `guard-else`、8 行目の `if-then`、8 行目の `if-implicit-else`、17 行目の `catch`）、`armsUnexecuted` = 1。
- `unexecuted.branches`（この順）:

  | 行 | kind | start | end | tags | suppressed |
  |---|---|---|---|---|---|
  | 7 | `guard-else` | 7:32 | 7:42 | `["early-exit"]` | — |
  | 19 | `catch` | 19:21 | 21:14 | `["defensive"]` | `unreachable`（`the arm cannot be reached by construction (fatalError)`） |

- 8 行目の `if-implicit-else` は `count` = 3 − 1 = 2 で実行済み。13 行目からのクロージャ（`count` 2）は数えない。14 行目からの `do` の本体と 15 行目の `try` の後の続きは分岐先にしない。4 行目の初期値の region はどの範囲にも入らないので捨て、`notes` に `arms outside any extent: 1`。
- 7 行目の `id` は `46982ea68fe467a9895787bf582aedb6bffc5520`（`path` が `ios/Signup/ViewModel/RegisterViewModel.swift` のとき。`branch_id(<path>, "method", "onSubmit", "guard-else", "guard !submitting else { return }", 0)`）。
- 8:31 → 11:10 の `count` を 3 にすると、`if-implicit-else` が `count` 0 になり、8 行目の `if-implicit-else`（`start` 8:9、`end` 8:31）が 2 件の間に入る。`armsUnexecuted` は 2。

### 21.6 `verify run`（プロセスを差し替えて通しで）

**入力**: §21.1 のプロジェクトに、`tests/unit/generated/`（`generate_branch_tests` で作る）、`tests/unit/branch-harness/register.ts`、`tests/unit/contracts/PasswordStrength.contract.test.ts`、`src/viewmodels/RegisterViewModel.ts`（§21.3）、`src/lib/PasswordStrength.ts`（`export class PasswordStrength { … }`）、`src/generated/viewmodels/RegisterViewModelBase.ts`（1 行目が `// @generated`）、`node_modules/vitest/package.json`（`{"version": "4.1.11", "bin": {"vitest": "./vitest.mjs"}}`）を足す。`proc.run_native` を、`node` の argv のとき `--outputFile=` の先に §21.2 の `vitest.json` を書いて終了コード 1 を返す関数に差し替える（`git` の argv は本物の `run_native` に渡す）。`runners.which` を、`node` に対して 存在する実行ファイルのパス（`sys.executable`）を返す関数に差し替える（試験の機械に `node` が無くても同じに動くように）。

**ケース A**（`@vitest/coverage-v8` が無い）: `jsonui-test verify run register --platform web`

- 終了コード 1。標準出力（`<…>` は任意の値）:

  ```
  verify run: store <base>/<16 桁>
  [web] register: tests 4/5 passed, 1 failed, 0 missing; unit 2/2 passed, 0 failed, 0 missing; unexecuted unmeasured (@vitest/coverage-v8 4.1.11 is not installed under <cwd>); hash <7 桁>; failed
  [web] register:   failed onSubmit branch 4: AssertionError: expected 'Register' to be 'Login'
  [web] register: wrote register.web.run.json
  [web] exit 1 (failed)
  verify run: exit 1
  ```

- 差し替えた関数が受け取った argv に `--coverage.` で始まる要素が無い。位置引数は `tests/unit/generated/register.branches.test.ts` と `tests/unit/contracts/PasswordStrength.contract.test.ts`。
- `<base>/<16 桁>/register.web.run.json`: `kind` = `"run"`、`run.exit` = 1、`tests`・`unit`・`expected` は §21.1・§21.2 のとおり、`scope` = `{"measured": false, "real": [{"path": "src/lib/PasswordStrength.ts", "executedLines": null}, {"path": "src/viewmodels/RegisterViewModel.ts", "executedLines": null}], "mocked": [{"op": "createUser", "method": "POST", "path": "/members", "scenarios": ["default", "error_409", "error_422", "error_500", "error_503"]}]}`（`real` は §9.3 の代わりの一覧。`RegisterUseCase`・`UserRepository` のファイルはこのプロジェクトに無い）、`extents` = `[]`、`unexecuted.measured` = false、`responses.openapi` = `[{"path": "docs/api/openapi.json", "sha256": <そのファイルの sha256>}]`。記録は `validate_record(strict=True)` で `None`。
- `inputs.files` の `(path, role)`（この順）: `docs/screens/json/register.spec.json` spec ／ `src/lib/PasswordStrength.ts` implementation ／ `src/viewmodels/RegisterViewModel.ts` implementation ／ `tests/mocks/generated/createUser.mock.json` mock ／ `tests/unit/branch-harness/register.ts` harness ／ `tests/unit/contracts/PasswordStrength.contract.test.ts` unit-test ／ `tests/unit/generated/jsonui-branch-runtime.ts` runtime ／ `tests/unit/generated/register.branches.test.ts` generated-test。`src/generated/…Base.ts` は入らない（spec の名前に合わない）。`docs/api/openapi.json` は入らない（`responses.openapi` にだけある）。
- `<base>/_tmp/` が空。

**ケース B**（`node_modules/@vitest/coverage-v8/package.json` が `{"version": "4.1.11"}`、差し替えた関数は 5 件とも `passed` の `vitest.json` と、§21.3 の値に `src/lib/PasswordStrength.ts`（`s` が 1 以上の文 1 つ）と `src/generated/viewmodels/RegisterViewModelBase.ts`（同じ）を足した `coverage-final.json` を書き、0 を返す）

- 終了コード 0。2 行目は `[web] register: tests 5/5 passed, 0 failed, 0 missing; unit 2/2 passed, 0 failed, 0 missing; unexecuted 4 (+1 suppressed); hash <7 桁>; pass`。
- argv に `--coverage.enabled=true`、`--coverage.reportsDirectory=<run>/web/register/coverage`、`--coverage.reportOnFailure=true`、`--coverage.include=src/**/*.ts`、`--coverage.include=src/**/*.tsx` がある。
- `scope.real` = `[{"path": "src/lib/PasswordStrength.ts", "executedLines": 1}, {"path": "src/viewmodels/RegisterViewModel.ts", "executedLines": 11}]`（`@generated` の基底クラスは入らない）。`extents` は 3 件（`PasswordStrength` の helper が先、続いて §21.3 の 2 件。`RegisterUseCase`・`UserRepository` はソースが無いので入らない）。
- 同じケースで `--no-coverage` を付けると終了コード 3、`unexecuted unmeasured (coverage was not requested (--no-coverage))`。
- 同じケースで、実行の直前に `docs/screens/json/register.spec.json` の `"default"` を `"error_409"` に書き換える（生成し直さない）と、終了コード 2、標準エラーに `verify run: [web] register: cannot start — generated tests are not current (1 drifted, 0 absent: tests/unit/generated/register.branches.test.ts) — run jsonui-test generate branch-tests register --platform web; …`、記録は書かれない（前の記録があればその sha256 は変わらない）、差し替えた関数は呼ばれない。
- 差し替えた関数が、`vitest.json` を書く前に `src/viewmodels/RegisterViewModel.ts` に 1 文字足すようにすると: 差し替えた関数は 1 回だけ呼ばれ（やり直さない）、記録は書かれず（前の記録があればその sha256 は変わらない）、終了コード 3。標準エラーに `verify: inputs changed during the run: src/viewmodels/RegisterViewModel.ts`、標準出力の組の行は `… hash -; unmeasured` で、続けて `[web] register:   note inputs changed during the run: src/viewmodels/RegisterViewModel.ts`。
- `tests/unit/contracts/PasswordStrength.contract.test.ts` から `letters_only_is_weak` の `it` だけを消すと（ケース B の差し替えのまま）: 終了コード 1、`unit 1/2 passed, 0 failed, 1 missing`、`  missing unit PasswordStrength letters_only_is_weak` の行、標準エラーに `verify run: [web] register: missing unit PasswordStrength letters_only_is_weak — no test implements this case`、`--json` の `unitMissing` に `{"target": "PasswordStrength", "case": "letters_only_is_weak", "reason": "no test implements this case"}`、記録の `unit` の 2 件目は `name`・`durationMs`・`failure` が `null`。
- `jsonui-test verify run register --platform ios`（§21.1 の web だけの設定）: `ios` は設定の `platforms` に無いので組は対象でなく、名指しなので終了コード 2、標準エラーに `verify run: cannot start — nothing to run for register on ios`。
- ケース B の差し替えで、`vitest.json` の 1 番（`branch 1: data.email=""`）だけを `skipped` にし、ほかは `passed` のままにする: 終了コード 3。組の行は `[web] register: tests 4/5 passed, 0 failed, 0 missing; unit 2/2 passed, 0 failed, 0 missing; unexecuted unmeasured (<…>); hash <7 桁>; unmeasured`（`skipped` は `failed` に数えない。§2.3 の 3）、`--json` の `tests` は `{"expected": 5, "passed": 4, "failed": 0, "skipped": 1, "missing": 0}`、記録は書かれる。

**ケース C**（`_app`。ケース B のまま、試験の中で app contracts spec `docs/screens/json/app_contracts.spec.json`（`{"type": "app_contracts_spec", "unitContracts": [{"target": "ApiClient", "cases": [{"name": "retries_once"}]}]}`）と、そのテスト `tests/unit/contracts/ApiClient.contract.test.ts`（`describe('ApiClient', …)` と `it('retries_once', …)`）を足す（target を `register` の `PasswordStrength` と分けるのは、§11.5 の「除くもの」でケース B の `extents` が変わらないようにするため）。差し替えた関数は、渡された単体テストのケースを全部 `passed` にした `vitest.json` を書いて 0 を返す）: `jsonui-test verify run _app --platform web`

- 終了コード 0（3 ではない。単体テストだけが成功した組）。組の行は `[web] _app: tests 0/0 passed, 0 failed, 0 missing; unit 1/1 passed, 0 failed, 0 missing; <U>; hash <7 桁>; pass`。
- `<base>/<16 桁>/_app.web.run.json` の `responses` は `{"measured": false, "openapi": [], "ops": []}`（`mock.swagger` があっても `openapi` は空。§13.2 の 5）、`scope.mocked` は `[]`。記録は `validate_record(strict=True)` で `None`。

### 21.7 `verify status`

ケース B の記録がある状態で `jsonui-test verify status register --platform web`:

1. ミューテーションの記録なし → 終了コード 1。

   ```
   verify status: store <base>/<16 桁>
   [web] register: run <at> hash <7 桁> fresh; mutation none
   [web] register: rows verified 0, ineffective 0, unmeasured 5, broken 0, excluded 2; unit verified 0, ineffective 0, unmeasured 2, broken 0; unspecified 4
   [web] register:   unmeasured onSubmit branch 1 (no mutation record)
   [web] register:   unmeasured onSubmit branch 3 (no mutation record)
   [web] register:   unmeasured onSubmit branch 4 (no mutation record)
   [web] register:   unmeasured onSubmit branch 5 (no mutation record)
   [web] register:   unmeasured onSubmit branch 5 also 422 (no mutation record)
   [web] register:   unmeasured unit PasswordStrength empty_is_none (no mutation record)
   [web] register:   unmeasured unit PasswordStrength letters_only_is_weak (no mutation record)
   [web] register:   unspecified src/viewmodels/RegisterViewModel.ts:7 if-then in onSubmit
   [web] register:   unspecified src/viewmodels/RegisterViewModel.ts:17 if-then in onSubmit
   [web] register:   unspecified src/viewmodels/RegisterViewModel.ts:29 ternary-then in onEmailChanged
   [web] register:   unspecified src/viewmodels/RegisterViewModel.ts:29 ternary-else in onEmailChanged
   [web] exit 1 (not_verified)
   verify status: exit 1
   ```

   （`excluded 2` は `note` の行と、`excludedOutcomes` の 500（`by: "unreachable"`）。`unspecified 4` は行の数ではないので、`unmeasured` だけでなく 1 になる。）

   ミューテーションの記録の作り方（2・3・8 で使う）: 試験は次の値で `mutation` の記録を組み立て、`record.validate_record(doc, strict=True)` が `None` であることを確かめてから `record.write_record(store.dir, doc)` で置く。`format`・`version`・`screen`・`platform`・`tool` は run の記録と同じ、`kind` は `"mutation"`、`run` は `{"at": "2026-12-02T01:20:11Z", "durationMs": 1000, "command": ["jsonui-test", "verify", "mutate", "register", "--platform", "web"], "exit": 1}`、`inputs` は run の記録の `inputs` をそのまま、`complete` は `true`。`mutants` は 2 件: `m1` = `record.mutant_id("src/viewmodels/RegisterViewModel.ts", "method", "onSubmit", "guard_off", "if (this.submitting) return;", 0)` を `id` に、`status: "killed"`、`killedBy` に `detected: "yes"` にする行と単体テストのキーを全部。`m2` = 同じく `"cond_negate"` で `status: "survived"`、`killedBy: []`。そのほかのキー（`path`・位置・`owner`・`operator`・`before`・`after`）は 01 の §7 の形に合う値（`path` は `src/viewmodels/RegisterViewModel.ts`、7 行目）。`rows` は `expected` の 5 件で、`detected: "yes"` の行は `killer` = `m1` の `id`、`"no"` の行は `killer: null`、`mutantsTried` は 2。`unit` も同じ。
2. `rows` は 3 番だけ `detected: "no"`、ほかは `"yes"`、`unit` は 2 件とも `"yes"` の記録を置く → `rows verified 4, ineffective 1, unmeasured 0, broken 0, excluded 2; unit verified 2, …`、`ineffective onSubmit branch 3` の行、終了コード 1。
3. さらに、run の記録を、`unexecuted.branches` を `[]` にし、`extents` の各 `armsUnexecuted` を 0 にしたもの（`inputs` は変えないので `inputs.hash` もそのまま。`write_record` で置き直す）に差し替え、ミューテーションの記録を `rows` が全部 `"yes"` のものにする → 全部 `verified`、`unspecified 0`、終了コード 0。
4. 3 の状態で `src/viewmodels/RegisterViewModel.ts` の末尾に改行を 1 つ足す → `run <at> hash <7 桁> stale (1 changed: src/viewmodels/RegisterViewModel.ts); mutation <at> stale`、全項目 `unmeasured`（理由 `run record is stale`）、`unspecified unmeasured`、終了コード 3。
5. 3 の状態で生成テストから `it("branch 4: …` の 1 かたまりを消す（ハッシュが変わるので 4 と同じく stale になる）→ 4 番は `broken onSubmit branch 4 (no test in the generated file)`、終了コード 1。
6. 記録のファイルを `{` だけにする → `run unreadable (not-json)`、全項目 `unmeasured`（理由 `run record is unreadable (not-json)`）、終了コード 3。JSON の `run.present` は偽、`run.invalid` は `"not-json"`。
7. `store.dir` に `old_screen.web.run.json` を置く → 最後から 2 行目に `verify status: 1 record file(s) belong to no current screen (not deleted)`。ファイルは残る。
8. 3 の状態で、ミューテーションの記録の `rows` の 1 番だけを `detected: "not_applicable"`（`killer: null`）に、4 番だけを `detected: "unknown"`（`killer: null`）にする → `rows verified 3, ineffective 0, unmeasured 2, broken 0, excluded 2`、`  unmeasured onSubmit branch 1 (no applicable mutation)`・`  unmeasured onSubmit branch 4 (mutation not run)` の 2 行、終了コード 3。
9. 3 の状態で、run の記録の `tests` の 1 番の `status` を `"skipped"` にした記録を置く → 1 番は `unmeasured onSubmit branch 1 (skipped)`、終了コード 3（`broken` ではない）。
10. 検証対象外の数え方（`status.py` の `excluded_count(spec, declarations, platform, project_platforms) -> tuple[int, int]`。返り値は `(excluded, byUnit)`。§17.2 の規則をこの 1 つの関数に置く）を、spec と `Declarations` を試験の中で作って直接確かめる。§21.1 の spec（`note` 1、500 の `unreachable` 1）で `("web", ["web"])` → `(2, 0)`。`onSubmit` の `branches` に `{"when": {"data.email": "x"}, "then": {"api": "none"}, "platforms": ["ios"]}` を足す → `(3, 0)`（`project_platforms` が `["web", "ios"]` なら `(2, 0)`。さらに spec の `metadata` に `"platforms": ["web"]` を足すと、`ios` はこの画面の対象外なので `(3, 0)` に戻る）。`declarations.unreached_ops` に `UnreachedOp("deleteUser", "この画面からは呼ばない", None)` を足す → 1 増える。`platforms=("android",)` の `UnreachedOp` は web では増えない。500 の除外を `by: "unit"` にする → `excluded` が 1 減り、`byUnit` が 1。
11. 3 の状態で、ミューテーションの記録の `unit` の `empty_is_none` だけを `detected: "not_applicable"`（`killer: null`）にする → `unit verified 1, ineffective 0, unmeasured 1, broken 0`、`  unmeasured unit PasswordStrength empty_is_none (no applicable mutation)` の行、終了コード 3。

### 21.8 `responses`

§21.1 のプロジェクトで `run_coverage(app, platforms=["web"], screen="register")` → `to_json` の `screens[0]["statuses"]` が 5 件、記録の `responses`:

```json
{ "measured": true,
  "openapi": [ { "path": "docs/api/openapi.json", "sha256": "<そのファイルの sha256。試験が sha256_file で計算する>" } ],
  "ops": [
  { "op": "createUser", "method": "POST", "path": "/members", "viewModelMethod": "onSubmit", "statuses": [
    { "status": "201", "state": "covered",  "by": null, "reason": null, "branch": 3 },
    { "status": "409", "state": "covered",  "by": null, "reason": null, "branch": 4 },
    { "status": "422", "state": "covered",  "by": null, "reason": null, "branch": 5 },
    { "status": "500", "state": "excluded", "by": "unreachable", "reason": "サーバーは 500 を返さない", "branch": null },
    { "status": "503", "state": "covered",  "by": null, "reason": null, "branch": 5 } ] } ] }
```

- `excludedOutcomes` を消すと 500 は `uncovered`。
- 5 番の行を消すと 422 と 503 は `uncovered`。
- モックから `error_503` を消すと、5 番の行が束縛できないので `verify run` は `cannot_start`（記録なし）。`contracts coverage --json` の `statuses` では 503 が `unmeasured`（`no scenario`）。
- `mock.swagger` を設定から消すと `{"measured": false, "openapi": [], "ops": []}`、`verify run` の判定は最良でも `unmeasured`（branchContracts のある画面なので §2.3 の 3 に当たる）。
- branchContracts の無い画面（試験の中で、§21.1 の spec から `branchContracts` を消したもの）と `_app` の記録の `responses` は `{"measured": false, "openapi": [], "ops": []}`（`run_coverage` を呼ばない。`mock.swagger` があっても `openapi` は空）。この `false` で判定は 3 にならない（単体テストが全部成功なら 0。§21.6 のケース C）。
- `branchContracts.unreachedOps` を持つ spec（試験の中で作る）では、その操作の `statuses` の各要素が `{"state": "excluded", "by": null, "reason": <unreachedOps の reason>, "branch": null}`、`viewModelMethod` は `null`。
- `excludedOutcomes` を消して 500 が `uncovered` になるとき、その要素の `reason` は `"partial"`（ほかのステータスに答える行があるため）。
- `docs/api/openapi.json` の中身を変えても（`inputs.files` に入っていないので）`inputs.hash` は変わらず、`responses.openapi[0].sha256` だけが変わる。
- `contracts coverage register --platform web` の既存の出力（テキスト、終了コード、JSON の既存のキー）は、この変更の前後で同じ。

### 21.9 後始末とロック

1. `<base>/_tmp/run-999999-abcdef/`（生きていない pid）と `<base>/_tmp/run-<この試験の pid>-123456/` を置いて `verify run` → 前者は消え、後者は残る。標準エラーに `verify run: removed a stale temporary directory (run-999999-abcdef)`。
2. ケース B が終わった後、`<base>/_tmp/` に `run-` で始まるものが（1 の後者を除いて）無い。差し替えた関数が例外を投げても同じ。
3. 差し替えた関数の中で自分に SIGINT を送る → 終了コード 130、記録なし、一時ディレクトリなし。SIGTERM なら 143。
4. `--keep-temp` → 一時ディレクトリが残り、標準エラーに `verify run: kept <path>`。
5. ツリーのロックのファイルを、試験のプロセスが別に `open` したファイル記述子で `fcntl.flock(LOCK_EX)` して持っている状態で（`flock` は開いたファイルごとに効くので、同じプロセスの中でも `run_verify` の `open` とは競合する。別のプロセスは起こさない）`verify run register --platform web --lock-wait 1` → 終了コード 2、標準エラーに `another verify holds tree-<16 桁>-web.lock`。
6. iOS（`xcrun` の argv を差し替える）: `simctl list` が同じ名前の機器を 2 つ返す → `cannot_start`、文に `2 simulators are named`。`state` が `Shutdown` の機器で実行 → 最後に `simctl shutdown <UDID>` が呼ばれる。`Booted` の機器では呼ばれない。

### 21.10 起動箇所と既存の試験

- `jui_tools/tests/test_every_tool_launch_goes_through_tool_command.py` が通る（`NOT_A_TOOL` は R が足した 1 行のまま。`verify/` の中の起動は `run_native` の 1 か所）。
- `test_tools/tests` の既存の試験が全部通る（`bind_screen` の切り出し、名前の関数、`_branch_dirs`、`pair_sites`、`status_items` のどれも、既存の出力を変えない）。

---

## 22. ほかの章への前提

この章が、ほかの章の決めることに頼っている所。食い違ったら、00 の 8 節と 10 の 5 節の決定に従い、決定が無い所は相手の章とこの章を同じ版で直す。

| 相手 | 前提 |
|---|---|
| 01（記録の形式） | `verify/record.py` に §14.1 の関数がある（名前と形は 01 の §13.1）。`failure` は `null` か `{"message": 文字列}`（最初の 1 つ、2000 文字、マークなし、無ければ `""`）。`unit[].status` の `missing` は `name`・`durationMs`・`failure` が `null`（理由は記録に書かない）。`unexecuted.branches[].id` は `branch_id`、`excerpt` は 200 文字・マークなし、`precision: "line"` の列は `null`。`suppressed.rule` はこの章の 5 つ（`generated`・`compiler`・`logging`・`unreachable`・`marker`）、`tags` はこの章の 4 つ（§12.6）。`extents` は同じ `owner` を複数持てる（swift の extension）。`responses.ops[].statuses` は空でもよい。`inputs.files[].path` は `../` で始まってよい。**01 に足す・直すもの**: 役割 `unit-test`（7 つ目。重なったときの順は §9.4 の 5）、`responses.openapi`（`[{path, sha256}]`。`responses` のキーの順は `measured`・`openapi`・`ops`）、`uncovered` の `reason`（`partial`・`default-only`・`unattributed`）と `unreachedOps` の `by: null` はこの章が書くとおり |
| 02（モデル）・V1 | 「テスト」の項目は 01 の §3.4 の正規表現で生成ファイルから読む（この章の §17.1 の 4 も同じものを使う）。`extents` には spec に無いメンバー関数も入る（`owner.name` は関数名、`contracted: false`）。spec に無いクラス（実装ファイルで宣言されたもの）は `helper`・`contracted: false` で入り、画面の記録は app contracts spec の target のクラスの範囲を持たない（§11.5。02 の 6.8・6.9 がこの決定に頼る）。`tests` が空で `run.exit` が 0 でない記録は「コマンドが結果を残さなかった」。`unexecuted.measured` が偽のとき `extents` は空。`verify status` の数え方（§17.2）はビューアの数え方と同じ（`not_applicable`・`unknown`・`skipped` は未計測、検証対象外は `note`・`unreachable`・`unexpressible`・`unreachedOps`・検証対象外のプラットフォーム（アプリに無い、または `metadata.platforms` で外れた）だけの行、`by: unit` は数えない）。違うのは API のレスポンスだけ: `verify status` は API のレスポンスを数えず、`unreachedOps` は操作 1 つで 1（ビューアはステータスごとの四角で数えるので、`unreachedOps` のある画面では数が一致しない） |
| 07（`verify mutate`）・L2 | §1.3 の名前を使う: `verify/proc.py`（`run_native`・`capture`・`set_run_dir`・`new_run_dir`・`sweep_stale`・`lock`）、`verify/runners.py`（argv の組み立てと結果の読み取り。行ごとの絞り込みは A1 の結果による）、`verify/source_scan.py`（`mask`・`blocks`・`member_functions`・`find_method`・`to_index`・`to_record`。`same_file_callees`・`class_extent` は L2 が足す）、`verify/inputs.py`。`verify_subparsers` に `mutate` を足す。同じ 2 つのロックを使う。設定は `test.verify.mutate`（この章は予約のキーとして通すだけ）。ネイティブの実行の試験は §19.3 の `_verify_native.py` を共用する。`not_applicable` は「この行に適用できるミューテーションがない」の意味で書く（このプラットフォームに無い行は `rows` に書かない） |
| 09（試験計画） | 共有アプリ `verify-app` の写しと `test_verify_app_fixture.py` は R が `test_tools/tests/fixtures/verify-app/` に置き（09 の R-10）、L1 の実行する試験（§19.4）がそれを使う。§19.4 の期待する件数（web の 14 本・単体テスト 4 件）は 09 の §6 の E-3 の値。09 の §1 の 6 の行（`verify-android/`・`verify-ios/`）は、§19.3 の `_verify_native.py` に置き換わり、09 の §2.4.6 もそれを指す。09 の §2.4 の冒頭は、§11.5 の「spec に無いクラス」と「除くもの」の決定に頼る |
| 10（作業単位） | L1 の完了の条件に §19.5 の文書が入る。試作 A4 は「デーモンを止めない」の確かめになった（§20）。試作 P1 が不合格のときは `verify clean` が L1 に入る |
| L4（手順書、08） | プロジェクトのスクリプトの `--out-dir`・`--harness-dir`・`--package`・`--module` を `test.verify` に移す手順と、`verify run` → `verify mutate` → `verify status` の順を書く。ViewModel のメソッドは `<Name>ViewModel.<拡張子>` のファイルに置かないと範囲にならないこと（§9.3）を書く |

設計の骨子には「キーの名前は章 05 で決める」「試作の問いは章 06 に書く」とあるが、章の番号は設計の決定 v2 の A のとおりで、設定のキー（`test.verify`）はこの章（06）の §3、`verify run` の試作はこの章の §20 が正。
