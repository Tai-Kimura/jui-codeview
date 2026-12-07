# 07 `jsonui-test verify mutate`（作業単位 L2）

この章は、ライブラリ側のミューテーションテストのコマンド `jsonui-test verify mutate` を、実装できる細かさで決める。扱うのは、コマンドライン、実行の前提（`run.json` と入力のハッシュ、2 回のベースライン）、3 言語（TypeScript・Kotlin・Swift）共通の組み込みミュータター（演算子ごとの当てはめる形・書き換え・飛ばす形）、ミュータントの ID、プラットフォームごとの実行エンジン（web は読み込み時の差し替え、Android・iOS は一時コピーと実行時のスイッチ）、制限時間と結果の分類、行ごとの戦略、`rows`・`unit` への写し方、キャッシュ、予算、`mutation.json` の書き出し、安全の保証、費用の見積もり、試験である。作業単位 **L2**（jsonui-cli）のための章で、記録の形式・置き場所・ID の作り方は 01 章（R）、設定・期待するテストの一覧・プロセスの起動・結果の読み取り・マスクと範囲の探し方は 06 章（L1）に従う。L2 は L1 の後に作る（10 章の 2.7）。ビューアはこの章の出力（`mutation.json`）を読むだけである。

行番号はすべて jsonui-cli の origin/main 49841b752 のもの。例は架空の会員登録画面（`register`、`onSubmit`、`POST /members`、`createUser`、ヘルパークラス `PasswordStrength`）を使う。06 章の節は「06 §6.2」のように書く。表の中のコードでは、縦棒を `\|` と書いている（読むときは `|` 1 文字）。

---

## 1. 範囲と他の章との関係

### 1.1 この章が足すもの（jsonui-cli）

新しいファイル（すべて `test_tools/jsonui_test_cli/verify/` に置く）:

| ファイル | 中身 |
|---|---|
| `mutate.py` | 入口 `run_mutate`、対象の組の決め方、前提の確認、ベースライン、行ごとの戦略、キャッシュ（状態ファイルの読み書きを含む）、記録の組み立て、出力 |
| `mutator.py` | 範囲の決め方（`plan_scopes`）、書き換え箇所の検出、演算子、ID、スイッチ付きの書き換え、素の書き換え |
| `mutant_switch.py` | スイッチの本文（web・Kotlin・Swift）、行のマークの差し込み |
| `workdir.py` | 作業ディレクトリ、`lock.json`、一時コピー、後始末、古い作業ディレクトリの掃除 |
| `engine_web.py` / `engine_android.py` / `engine_ios.py` | プラットフォームごとの実行エンジン |

L1 のファイルに L2 が足すもの（00 章の 8.1 の I10。L1 の既存の関数の振る舞いと出力は変えない）:

| ファイル | 足すもの |
|---|---|
| `source_scan.py` | `FunctionExtent`、`masked_flags`、`function_extents`、`class_extent`、`same_file_callees`（1.2 の後半） |
| `config.py` | `load_mutate(app_dir) -> MutateConfig`（1.3） |
| `runners.py` | web の結果の読み取りで、`RawResult` に `titles: tuple[str, ...]`（`ancestorTitles` の全部 + `title`。既定は空のタプル）を入れる。06 の記録に書く値は変えない |

変更する既存の箇所:

- `jsonui-cli: test_tools/jsonui_test_cli/cli.py`: 06 §2.4 が足す `verify_subparsers` に `mutate` のパーサーを足す（2.1 のコード）。振り分けは、06 §2.4 の `elif args.command == "verify":` の節の `status` の行の次に `if getattr(args, "verify_action", None) == "mutate": return cmd_verify_mutate(args)` を足す。ハンドラー `cmd_verify_mutate` は `cmd_verify_status` の直後に置く（2.1）。
- `jsonui-cli: dev-guide/release/run-suites.sh`: 17.4 の試験の区間を 3 つ足す（17.5 の最後）。
- `jui_tools/tests/test_every_tool_launch_goes_through_tool_command.py` の `NOT_A_TOOL` は変えない。`verify/` の中でプロセスを起動するのは 06 §6.2 の `run_native` だけで、R が足した 1 行（01 §13.1。中身は 06 §6.7）で足りる。L2 は `NOT_A_TOOL` に足さない（10 章の 3 節の表）。L2 のファイルに `subprocess`・`os.system`・`os.exec*`・`os.spawn*`・`os.popen`・`asyncio.create_subprocess_*`・`pty.spawn` を書かない。

### 1.2 他の章から使うもの

名前と形は相手の章のとおりに使う（00 章の 8.1 の I1・I10）。

| 使うもの | 章・節 | 形 |
|---|---|---|
| 記録の置き場所 | 01 §1.1・§1.2 | `verify_base() -> Path`（`<base>`）、`locate_store(app_dir) -> StoreLocation`（`key`・`dir`・`repo_root`・`common_dir`・`app_rel`。失敗は `VerifyStoreError`） |
| 記録の読み書き | 01 §2.2・§8.1 | `read_record(path) -> tuple[dict \| None, str \| None]`（`(doc, None)` か `(None, 理由コード)`）、`write_record(store_dir, doc) -> Path`（`validate_record(doc, strict=True)` を通らなければ `VerifyRecordError`）、`record_name(screen, platform, kind)` |
| ハッシュと ID | 01 §4.3・§4.4・§7 | `sha256_file(path) -> str`、`combined_hash(files) -> str`、`mutant_id(path, owner_kind, owner_name, operator, before, occurrence) -> str`（40 桁） |
| プロセスの起動 | 06 §6.2 | `proc.run_native(argv, *, cwd, env, timeout_sec, stdout_path, stderr_path) -> NativeResult`（`exit`・`duration_ms`・`timed_out`。時間切れは `exit` 124、シグナル N で終わったら 128 + N。プロセスグループに SIGTERM → 10 秒 → SIGKILL）、`proc.capture(argv, *, cwd=None, timeout_sec=120) -> tuple[int, str, str]` |
| ロック | 06 §15.2 | ツリーのロック `<base>/_locks/tree-<sha256(app のディレクトリの実パス) の先頭 16 桁>-<platform>.lock`（`fcntl.flock`、1 秒おきに試し、`--lock-wait` 秒で諦める） |
| 設定 | 06 §3.1・§3.2 | `config.load(app_dir, platform) -> PlatformConfig`（`cwd`・`generated_dir`・`harness_dir`・`condition_controls`・`source_roots`・`timeout_sec`・`method_extents`・`raw`）。無ければ `VerifyNotConfigured`、誤りは `VerifyConfigError` |
| 画面とプラットフォーム | 06 §4.1・§4.2 | 画面の集合 `ALL`（`_app` を含む）と、組ごとの有効なプラットフォーム |
| 期待するテスト | 06 §5.1・§5.2・§5.4 | `bind_screen(…) -> BoundScreen`、`expected_tests(bound, platform, package) -> list[ExpectedTest]`（`method`・`branch`・`also`・`control`・`container`・`name`）、`expected_units(report, screen, platform, project_platforms) -> list[ExpectedUnit]`（`target`・`case`・`implemented`・`sites`） |
| 道具の確かめ方 | 06 §6.3〜§6.5 | node と vitest の入口の探し方（06 §6.3 の 1・2）、`gradlew` の確かめ方（06 §6.4 の 1）、`xcodebuild`・`xcrun` の確かめ方（06 §6.5 の 1）と、その文 |
| 結果の読み取り | 06 §7.1・§7.3 | 3 つの実行系の出力を `RawResult`（`file`・`container`・`name`・`status`（`passed`・`failed`・`skipped`）・`duration_ms`・`failure`）の列にする読み取り（`None` は「結果なし」）。単体テストの結果と (target, case) の合わせ方は 06 §7.3 の 2 |
| マスク・ブロック・範囲 | 06 §11.1〜§11.4 | `mask(source, language) -> str`、`blocks(code, language) -> list[Block]`（`open`・`close`・`parent`・`head_start`・`kind`・`name`）、`class_bodies(blocks, class_name, language)`、`member_functions(source, code, blocks, class_name, language) -> list[Extent]`、`find_method(members, source, code, blocks, class_name, language, name, param_count, alias) -> Extent \| None`（`Extent.via` は `function`・`expression-body`・`alias`・`callback-one-hop`・`callback-closure`・`class`） |
| 生成領域 | 06 §12.6 の 1 | `>>> GENERATED_<NAME>_START` を含む行から、同じ `<NAME>` の `>>> GENERATED_<NAME>_END` を含む行まで（`<NAME>` は `[A-Z_]+`） |
| 共有アプリ | 09 §2 | 17.4 の通しの試験の入力 |

言語の名前は 06 §11 のとおり `ts`・`kotlin`・`swift`（拡張子 `.ts`・`.kt`・`.swift`）。

**L2 が `source_scan.py` に足すもの**（00 章の 8.1 の I10）:

```python
@dataclass(frozen=True)
class FunctionExtent:
    name: str             # Block.name
    decl_start: int       # Block.head_start（宣言の先頭の文字の位置）
    body_open: int        # Block.open（本体の "{"）
    body_close: int       # Block.close（対の "}"）
    start_line: int       # decl_start の行（1 始まり）
    end_line: int         # body_close の行
    modifiers: str        # source[decl_start : 名前の最初の文字の位置]（注釈・修飾子・"fun"・"func" を含む）
    container: str | None # いちばん近い祖先の kind == "type" のブロックの name。無ければ None

def masked_flags(source: str, language: str) -> list[bool]
def function_extents(source: str, code: str, blocks: list[Block], language: str) -> list[FunctionExtent]
def class_extent(blocks: list[Block], class_name: str, language: str) -> list[tuple[int, int]]
def same_file_callees(source: str, code: str, blocks: list[Block], language: str,
                      roots: list[FunctionExtent]) -> list[tuple[FunctionExtent, int]]
```

- `masked_flags`: `source` と同じ長さの真偽の配列で、`mask` が空白にした位置が真。`kotlin`・`swift` は `class_scope._mask`（`jsonui-cli: jui_tools/jui_cli/core/class_scope.py:25`）の返り値そのもの（開きと閉じの引用符も真）。`ts` は、06 §11.1 の `_mask_ts` を「真偽の配列を返す `_mask_ts_flags`」と「それを空白に替える包み」に分けて得る（`mask` の出力は変えない）。
- `function_extents`: `kind == "func"` のブロックすべてを `open` の昇順で `FunctionExtent` にする。本体が式の関数（Kotlin の `fun f() = …`）と矢印のプロパティの式の本体は、ブロックが無いので入らない。
- `class_extent`: `class_bodies(blocks, class_name, language)` の各ブロックの `(open, close)`（Swift の `extension` を含むので複数ありうる）。
- `same_file_callees`: 同じファイルの中で、`roots` から呼ばれる関数を幅優先でたどる。
  1. 候補 = `function_extents` の全部（型の中のメソッド、ファイルの直下の関数、関数の中の関数のどれも）。名前ごとの一覧を作る（多重定義は同じ名前の全部）。
  2. 関数 `F` の呼び出しは、`code` の `F.body_open + 1` から `F.body_close` までに対する正規表現 `(?<![\w.$#])(?:(?:self|this)\??\.)?([A-Za-z_]\w*)\s*\(` の 1 つ目の組で、それが候補の名前であるもの。受け手が `self`・`this` 以外の呼び出し（`PasswordStrength.of(`、`repository.createUser(`）、後置のクロージャだけの呼び出し（`f {`）は数えない。
  3. `roots` を深さ 0 として待ち行列に入れ、たどった関数を集合で覚える（再帰・相互の呼び出しで止まる）。新しく見つけた関数の深さは、見つけた関数の深さ + 1（幅優先なので最短の深さになる）。
  4. 返すのは `roots` を除いた関数の (関数, 深さ)。順は (深さ, `body_open`) の昇順。

### 1.3 `jui.config.json` に足すキー

`test.verify.mutate` に置く（00 章の 8.1 の I9）。06 §3.2 の手順 3 は `mutate` を予約のキーとして通し（10 章の 2.7 の表）、中身はこの節の `load_mutate` が検査する。`test.verify.mutate` が無ければ、すべて既定の値。

| キー | 型 | 既定 | 意味 |
|---|---|---|---|
| `test.verify.mutate.budgetMinutes` | 0 以上の数 | 60 | 1 回の実行全体の予算（分）。0 は無制限 |
| `test.verify.mutate.screenBudgetMinutes` | `{web, android, ios}`（どれも 0 以上の数。書かなかったキーは既定） | `{ "web": 10, "android": 20, "ios": 30 }` | 画面 × プラットフォーム 1 組の予算（分）。0 は無制限 |
| `test.verify.mutate.cloneRoot` | 文字列 | `"."` | 一時コピーにするディレクトリ（app のディレクトリからの相対パス）。ビルドが外のファイルを相対パスで読むときに広げる。`..` で app の外に出てよいが、リポジトリのルートの外には出られない |
| `test.verify.mutate.cloneExclude` | 文字列の配列 | `[]` | 一時コピーから外す名前・相対パスの追加（7.2.3 の除外リストに足す） |

`load_mutate(app_dir) -> MutateConfig` の検査（06 §3.2 と同じ書き方。誤りは `VerifyConfigError(<文>)` で、`verify mutate` は何も実行せず終了コード 2、文は `verify mutate: cannot start — <文>`）:

1. `test.verify.mutate` がオブジェクトでない（`null` を書いた場合を含む。キーが無いのは「設定なし」で、既定値を使う）→ `test.verify.mutate must be an object`。06 の `config.load` も、このキーについては同じ文で断る（章によって文が違わないようにする）。
2. 上の 4 つと `_` で始まるキー（メモ）以外のキー → `test.verify.mutate.<key>: unknown key`。`screenBudgetMinutes` の中で `web`・`android`・`ios` 以外のキー → `test.verify.mutate.screenBudgetMinutes.<key>: no such platform (web, android, ios)`。
3. 型が違う（真偽値は数として受け取らない）→ `test.verify.mutate.<key>: expected <a number \| an object \| a string \| an array of strings>`。
4. 負の数 → `test.verify.mutate.<key>: must be 0 or more`（`screenBudgetMinutes` の中は `test.verify.mutate.screenBudgetMinutes.<platform>: must be 0 or more`）。
5. `cloneRoot` が空、絶対パス、または `(app のディレクトリ / cloneRoot)` の実パスがリポジトリのルート（`locate_store(app_dir).repo_root`）の外 → `test.verify.mutate.cloneRoot: <値> must be a relative path inside the repository`。存在しない → `test.verify.mutate.cloneRoot: <実パス> does not exist`。
6. `cloneExclude` の要素が空文字列か絶対パス → `test.verify.mutate.cloneExclude[<i>]: expected a relative path or a name`。

### 1.4 利用者向けの文書とリリースノート

L2 の完了の条件に入れる（10 章の G13。10 章の 2.7 の「完了の定義」）。

- コマンドのヘルプは 2.1 の argparse の `help` の文のとおり。
- ツールチェーンの利用者向けの文書（`jsonui-test` のコマンドを説明している文書。06 の `verify run` の説明を置く所と同じ文書）に、次の 3 つを足す: (1) 1.3 のキーの表（キー・型・既定・意味。英語に直す）、(2) 2.4 の終了コードの表と 2.3 の理由コードの表、(3) 「利用者の作業ツリーは書き換えない。web はプロジェクトの外の設定、Android・iOS は一時コピーで実行する」「先に `verify run` を実行する」の 2 文。
- リリースノート（そのリポジトリの変更の記録）の `<VERIFY_RELEASE>` の項目に 1 行: `jsonui-test verify mutate: built-in mutation testing for the generated branch tests and unit-contract tests on web, Android and iOS; writes <screen>.<platform>.mutation.json next to the run records.`。

---

## 2. コマンドライン

### 2.1 書式

```
jsonui-test verify mutate [SCREEN ...]
        [--platform {web,android,ios}]... [--method M]... [--target T]...
        [--budget MIN] [--screen-budget MIN] [--lock-wait SEC]
        [--rows-only] [--force] [--dry-run] [--keep-work] [--json]
```

| 引数 | argparse | 意味 |
|---|---|---|
| `SCREEN`（0 個以上） | `nargs="*"`、`dest="screens"`、`metavar="SCREEN"` | 画面 ID（spec のファイル名から `.spec.json` を除いたもの）。`_app` は app contracts spec の単体テスト（06 §2.1 と同じ）。0 個なら 2.2 |
| `--platform` | `action="append"`、`choices=["web","android","ios"]`、既定 `None` | 対象のプラットフォーム。省略時は設定の `platforms` 全部（06 §4.2。10 章の Q27） |
| `--method` | `action="append"`、`default=[]` | この契約のメソッドの行だけを実行する。画面（`_app` でないもの）をちょうど 1 つ指定したときだけ使える |
| `--target` | `action="append"`、`default=[]` | このヘルパークラスの単体テストだけを実行する。画面（`_app` を含む）をちょうど 1 つ指定したときだけ使える |
| `--budget` | `type=float`、既定 `None` | 全体の予算（分）。省略時は `test.verify.mutate.budgetMinutes`（既定 60）。0 は無制限 |
| `--screen-budget` | `type=float`、既定 `None` | 1 組の予算（分）。指定するとすべてのプラットフォームにこの値を使う。省略時は `test.verify.mutate.screenBudgetMinutes` |
| `--lock-wait` | `type=int`、既定 `600` | ツリーのロック（06 §15.2）を待つ秒数 |
| `--rows-only` | `store_true` | 行と単体テストの判定が出たら終える（10 章の B を実行しない） |
| `--force` | `store_true` | 前回の結果を引き継がない（12 章。`--method`・`--target` のときは、選んだ単位の分だけ） |
| `--dry-run` | `store_true` | 何も実行しない。作るミュータントの一覧だけを出す。作業ディレクトリもロックも作らない |
| `--keep-work` | `store_true` | 終了時に作業ディレクトリを消さず、標準エラーに `verify mutate: kept <path>` を出す（調べるため）。次の実行の掃除（7.2.2）が消す |
| `--json` | `dest="as_json"`、`store_true` | 標準出力に JSON を 1 つだけ出す（2.5）。人向けの行は標準エラーへ |

プロジェクトのルート（app のディレクトリ）は `Path.cwd()`（06 §0 と同じ）。`--config` は持たない（設定と記録の置き場所は、どちらも app のディレクトリから決まるため）。

次の誤りは、何も実行せずに終了コード 2。文は標準エラーに `verify mutate: cannot start — <理由>`（`--json` のときは 2.5 の `error` にも入れる）:

| 誤り | 理由の文 |
|---|---|
| `--method` があり、画面がちょうど 1 つでない、または `_app` | `--method needs exactly one screen (not _app)` |
| `--target` があり、画面がちょうど 1 つでない | `--target needs exactly one screen or _app` |
| `--method` の名前がその画面の `branchContracts.methods` に無い | `<screen> declares no branch contract '<M>'` |
| `--target` の名前がその画面（`_app` なら app contracts spec）の `unitContracts` に無い | `<screen> declares no unit contract target '<T>'` |
| 06 §4.1 の app 全体の `cannot_start`、画面が `ALL` に無い | 06 §4.1 の文そのまま |
| 設定に無いプラットフォームを `--platform` で名指しした | `<platform> is not in jui.config.json platforms` |
| `test.verify.mutate` の誤り（1.3） | 1.3 の文 |
| 記録の置き場所が決まらない（01 §1.5） | `VerifyStoreError` の文（`not inside a git work tree: <A>` など） |

パーサー（06 §2.4 の `verify_status_parser` の直後に足す）:

```python
verify_mutate_parser = verify_subparsers.add_parser(
    "mutate",
    help="Mutation-test the generated branch tests and unit-contract tests: insert one bug at a time "
         "in a temporary copy (web: through a config outside the project), run the tests that reach it "
         "and write <screen>.<platform>.mutation.json. Run 'verify run' first. Exit 0 pass / "
         "1 a row or case not detected / 2 cannot start / 3 unmeasured, composed 2 > 1 > 3 > 0")
verify_mutate_parser.add_argument("screens", nargs="*", metavar="SCREEN",
                                  help="Screen ids, or _app (default: every screen whose records are "
                                       "not up to date)")
verify_mutate_parser.add_argument("--platform", action="append", choices=["web", "android", "ios"],
                                  help="Platform(s) to mutate (default: jui.config.json platforms)")
verify_mutate_parser.add_argument("--method", action="append", default=[],
                                  help="Only this contracted method's rows (one screen)")
verify_mutate_parser.add_argument("--target", action="append", default=[],
                                  help="Only this unit-contract target's cases (one screen or _app)")
verify_mutate_parser.add_argument("--budget", type=float, default=None,
                                  help="Minutes for the whole run, 0 = no limit "
                                       "(default: test.verify.mutate.budgetMinutes, else 60)")
verify_mutate_parser.add_argument("--screen-budget", type=float, default=None,
                                  help="Minutes per screen and platform, 0 = no limit "
                                       "(default: test.verify.mutate.screenBudgetMinutes)")
verify_mutate_parser.add_argument("--lock-wait", type=int, default=600,
                                  help="Seconds to wait for another verify on the same tree")
verify_mutate_parser.add_argument("--rows-only", action="store_true",
                                  help="Stop once every row and case has a verdict")
verify_mutate_parser.add_argument("--force", action="store_true",
                                  help="Do not carry results over from the previous run")
verify_mutate_parser.add_argument("--dry-run", action="store_true",
                                  help="List the mutants that would be made; run nothing")
verify_mutate_parser.add_argument("--keep-work", action="store_true",
                                  help="Keep the work directory and print its path")
verify_mutate_parser.add_argument("--json", dest="as_json", action="store_true", help="Machine-readable output")
```

ハンドラー:

```python
def cmd_verify_mutate(args):
    """Handle 'verify mutate' — mutation-test the generated tests and record it."""
    from .verify.mutate import MutateOptions, run_mutate, to_json
    report = run_mutate(Path.cwd(), MutateOptions.from_args(args),
                        progress=(lambda line: print(line, file=sys.stderr)) if args.as_json else print)
    if args.as_json:
        print(json.dumps(to_json(report), indent=2, ensure_ascii=False))
    return report.exit
```

`run_mutate` は例外を外に出さない（始められない理由は `report.error` と終了コード 2 にする）。

### 2.2 対象の組の決め方

組 = (画面または `_app`, プラットフォーム)。

1. 画面を指定したとき: 指定した画面（同じ名前は 1 度）× 対象のプラットフォーム。
2. 画面を指定しないとき: 06 §4.1 の `ALL`（`_app` を含む）× 対象のプラットフォームのうち、4 章の判定が `cached` にならないもの（`cached` になる組は出力にも出さない）。
3. 画面がそのプラットフォームに無い組（06 §4.2 の 3）は `not_applicable`。合成に入れない。
4. 並べる順: プラットフォームは web → Android → iOS（費用の小さい順。予算で打ち切られても web の結果が先に残る）。その中は画面 ID の昇順、`_app` は最後。

### 2.3 人向けの出力（標準出力。`--json` のときは標準エラー）

1 組につき、次の行のうち当てはまるものをこの順で出す。行の書式は固定（試験が文字列で確かめる）。`<label>` は行なら `<method>#<branch>`（also があれば `+<status>`）、単体テストなら `<target>.<case>`。`<h7>` は入力の結合ハッシュの先頭 7 桁。`<秒>` は小数 1 桁（`f"{s:.1f}"`）。

```
verify mutate: <screen> [<platform>] not applicable — <文>
verify mutate: <screen> [<platform>] skipped — <文>
verify mutate: <screen> [<platform>] failed — <文>
verify mutate: <screen> [<platform>] cached — inputs <h7>, <R> rows, <U> unit cases
verify mutate: <screen> [<platform>] planned — <N> mutants (<E> skipped_equivalent) in <F> file(s)
verify mutate: <screen> [<platform>] <N> mutants (<E> skipped_equivalent) in <F> file(s)
verify mutate: <screen> [<platform>] <unit>: <文>
verify mutate: <screen> [<platform>] baseline ok — <r>/<R> rows, <u>/<U> unit cases, <秒> s
verify mutate: <screen> [<platform>] <label> did not pass with every mutant off — left unmeasured
verify mutate: <screen> [<platform>] closing baseline ok — <秒> s
verify mutate: <screen> [<platform>] closing baseline failed — <label>[, <label>…] did not pass; every row and unit case is unknown
verify mutate: <screen> [<platform>] <label> not detected (<n> mutants tried)
verify mutate: <screen> [<platform>] rows <y>/<R> detected, unit <y>/<U> detected — killed <a>, survived <b>, no_coverage <c>, timeout <d>, build_error <e>, skipped_equivalent <f> — <complete|incomplete: <理由コード>[, <理由コード>…]>
verify mutate: <screen> [<platform>] wrote <ファイル名>
```

- `<R>`・`<U>` は `rows`・`unit` の件数。`<r>`・`<u>` はベースラインで `eligible`（8 章）になった数。
- `not detected` の行は、閉じのベースラインの行の後に出す（閉じのベースラインが失敗した組では、行はどれも `unknown` になるので、`not detected` の行は出ない）。`did not pass with every mutant off` の行は、`baseline ok` の行の後に出す。どの行も、この節の出力の流れ（標準出力。`--json` のときは標準エラー）に出す。
- `<unit>: <文>` の行は、範囲を作れなかった単位ごとに 1 行（5.1 の文）。
- `incomplete:` の後の理由コードは、当てはまるものを次の順で: `budget`（予算で打ち切った）、`rows-only`、`selection`（`--method`・`--target` で絞り、絞った外の単位がそろっていない）、`site-cap`（5.6 の上限）。
- 最後に 1 行: `verify mutate: <P> pair(s) — <w> written, <c> cached, <s> skipped, <f> failed — exit <code>`（`<P>` は `not_applicable` を除いた組の数）。

`skipped`・`failed`・`not applicable` の理由（理由コードは 2.5 の `reason`）:

| コード | 状態 | 1 組の終了コード | 文 |
|---|---|---|---|
| `not-declared` | `not_applicable` | 合成に入れない | `the screen is not declared for <platform>` |
| `no-run-record` | `skipped` | 3 | ``no run record (run `jsonui-test verify run <screen> --platform <platform>` first)`` |
| `bad-run-record` | `skipped` | 3 | `run record cannot be read (<01 §8.2 の理由コード。場所があれば ":" と場所>)` |
| `stale-run-record` | `skipped` | 3 | `run record is stale (<n> file(s) changed: <最大 5 個の path をカンマと空白で区切る>)` |
| `baseline-red` | `skipped` | 3 | `no test passed in the run record` |
| `not-configured`（`--platform` で名指ししていない） | `skipped` | 3 | `test.verify.<platform> is not set in jui.config.json` |
| `not-configured`（名指しした） | `failed` | 2 | 同上 |
| `budget` | `skipped` | 3 | `not started — the overall budget (<B> min) was used up` |
| `inputs-changed` | `skipped` | 3 | `inputs changed during the run (<n> file(s): <最大 5 個の path>) — nothing written` |
| `locked` | `failed` | 2 | `another verify holds <ロックのファイル名> (pid <ファイルに書かれた pid>)` |
| `tool-missing` | `failed` | 2 | 06 §6.3 の 1・2、§6.4 の 1、§6.5 の 1 の文そのまま。iOS のシミュレーターを作れないときは `could not create a simulator: <simctl の標準エラーの 1 行目>` |
| `clone-failed` | `failed` | 2 | 7.2.3 の文 |
| `build-failed` | `failed` | 2 | 7.6 の文 |
| `baseline-diverged` | `failed` | 2 | 8 章の文 |
| `unsupported-config` | `failed` | 2 | 7.2.3・7.2.4・7.3.2 の文 |
| `record-rejected` | `failed` | 2 | `the record was not written (<01 §8.1 の検査の理由>)`。書こうとした記録が 01 の検査を通らなかったとき（起きたら道具の誤り）。`--json` のその組には `rows`・`unit`・`mutants` を入れず、状態ファイルも書かない（12.3）。`build-failed` は 7.6 のためのコードなので、ここには使わない |

`--dry-run` のときは、`ready` の組ごとに `planned` の行と、範囲を作れなかった単位の行だけを出す（`cached`・`skipped`・`failed`・`not applicable` の行は同じに出す）。

**実装で文を決めたもの**（章に文が無かった 4 つ。記録と終了コードは変えない）:

| いつ | 出る行 |
|---|---|
| 契約のあるメソッド自身が、5.1 で対象から外れる（inline・初期化子・生成されたコード） | `verify mutate: <screen> [<platform>] method:<M>: <M>: the method is inline, an initializer or generated — no mutation applies`。その組の `<N> mutants …` の行（`--dry-run` では `planned — …`）の直後 |
| ヘルパーの型はあるが、変えられる関数が 1 つも無い | `verify mutate: <screen> [<platform>] helper:<T>: <T>: no function of <T> can be mutated in <path>`。出る場所は上と同じ |
| `test.verify.mutate.screenBudgetMinutes.<p>` が数でない | 標準エラーに `verify mutate: cannot start — test.verify.mutate.screenBudgetMinutes.<p>: expected a number`（`--json` の `error` にも）。終了コード 2、何も流さない |
| 最初のベースラインがビルドの失敗を返し、エンジンが外し直しを持たない（Android・iOS。ビルドの失敗はふつう準備の段で出るので、来ない想定） | `verify mutate: <screen> [<platform>] failed — the switched sources did not build at the baseline`。理由は `build-failed`、その組は終了コード 2 |

### 2.4 終了コード

1 組ごとのコードを作り、`jsonui-cli: test_tools/jsonui_test_cli/contracts_coverage.py:81` の `compose_exit`（2 > 1 > 3 > 0）で合成する（定数は同 `:77`。06 §2.3 と同じ）。

| コード | 1 組での条件 |
|---|---|
| 2 | 2.3 の表で 2 のもの（始められない・続けられない） |
| 1 | `detected: "no"` の行または単体テストが 1 つ以上 |
| 3 | 上のどちらでもなく、未計測がある: 2.3 の表で 3 のもの／`detected: "unknown"` の行／`detected: "unknown"` の単体テスト／閉じのベースラインの失敗（8 章） |
| 0 | それ以外 |

- `detected: "not_applicable"` の行・単体テストは 3 の理由にしない（再実行しても変わらないため。00 章の 8.1 の I5）。件数は 2.5 の `notApplicable` に出す。
- `cached` の組は、記録の `rows`・`unit` に同じ規則を当てる（`not_applicable` は記録から見分けられる）。
- `--dry-run` は、何も実行しないので 2（始められない）か 0。
- シグナルで止めたときは、後始末（15.2）の後、128 + シグナル番号で終わる: SIGINT 130、SIGTERM 143、SIGHUP 129（00 章の 8.1 の I8）。止めたときに走っていた組の記録と状態ファイルは書かない。

### 2.5 `--json` の出力

```jsonc
{
  "command": "verify mutate", "tool": "x.y.z", "exit": 1, "dryRun": false,
  "error": null,                   // 何も始められなかったときだけ文字列（2.1 の表の文）。そのとき pairs は []
  "pairs": [ {
    "screen": "register", "platform": "web",
    "state": "written",            // written | cached | skipped | failed | not_applicable | planned（--dry-run）
    "reason": null,                // skipped・failed・not_applicable の理由コード（2.3）
    "incomplete": [],              // written のときの incomplete の理由コード（2.3）。complete なら []
    "record": "<書いた・読んだ mutation.json の絶対パス。無ければ null>",
    "inputsHash": "<run.json の inputs.hash。run.json を読めなかったら null>",
    "complete": true,              // written・cached のときだけ真偽値。ほかは null
    "baselineUnstable": false,     // 閉じのベースラインが失敗した組は true（8 章）
    "rows": { "total": 14, "yes": 13, "no": 1, "unknown": 0, "notApplicable": 0 },
    "unit": { "total": 4, "yes": 4, "no": 0, "unknown": 0, "notApplicable": 0 },
    "mutants": { "total": 61, "killed": 50, "survived": 7, "no_coverage": 0, "timeout": 0,
                 "build_error": 0, "skipped_equivalent": 4, "pending": 0 },
    "carriedUnits": [],            // 12.2 で結果を引き継いだ単位（昇順）
    "runs": 38, "durationMs": 81234, "exit": 1
  } ]
}
```

- 数は形を示す例。`rows`・`unit`・`mutants` は `written`・`cached` のとき（記録の中身から数える）と `planned` のとき（`mutants` の `total`・`skipped_equivalent`・`pending` だけ。ほかは 0。`rows`・`unit` は null）にある。それ以外は null。
- `mutants.total` は 7 つの内訳の合計。`pending` は記録に載らなかった未確定のもの（9.2）の数。`runs` はミュータントを有効にした実行の回数（ベースラインを含まない）。`durationMs` はその組の経過（13 章の数え方）。
- `unit.notApplicable` は `not_applicable` の単体テストの数（11.4）。
- `--dry-run` のときは、`planned` の組に `"plan": [ { "id", "path", "line", "column", "endLine", "endColumn", "owner", "operator", "before", "after", "status" } ]`（`status` は `skipped_equivalent` か `pending`。14 章の順）を足す。

---

## 3. 全体の流れ

`run_mutate(app_dir: Path, options: MutateOptions, progress) -> MutateReport` の手順。

1. 引数を確かめ（2.1）、`verify_base()`・`locate_store(app_dir)`・`load_mutate(app_dir)` を読み、06 §4.1・§4.2 で画面とプラットフォームを決め、対象の組を並べる（2.2）。ここで失敗したら終了コード 2 で終える。
2. 組ごとに前提を確かめ、`ready` / `cached` / `skipped` に分ける（4 章）。`--dry-run` のときは `ready` の組について範囲と書き換え箇所の検出（5 章）だけを行い、出力して終える。
3. プラットフォームごと（web → Android → iOS）に、`ready` の組が 1 つ以上あれば:
   1. 古い作業ディレクトリを掃除し、ツリーのロックを取り、自分の作業ディレクトリと `lock.json` を作る（7.2）。
   2. Android・iOS は一時コピーを作り、コピーの中の入力ファイルのハッシュが `run.json` と一致することを確かめる（7.2.4）。一致しない組は `inputs-changed` で外す。
   3. そのプラットフォームの `ready` の組すべてについて、対象の範囲を決め（5.1）、書き換え箇所を検出し（5.2〜5.6）、番号を振り（6.1）、スイッチ付きのソースを作る（5.7、6 章）。
   4. エンジンを準備する（web は設定ファイルを書く。Android・iOS はコンパイルする。コンパイルできないミュータントは 7.6 で外す）。
   5. 組ごとに: 最初のベースライン（8 章）→ キャッシュの引き継ぎ（12 章）→ 戦略の A（10 章）→ 戦略の B（`--rows-only`・予算切れのときは行わない）→ 閉じのベースライン（8 章）→ 入力の確かめ直し（7.2.4）→ `mutation.json` を書く（14 章）→ 状態ファイルを書く（12.3。記録が書けたときだけ）。
   6. `finally` で後始末（15.2）。ロックを放す。
4. 集計して出力し、終了コードを返す。

---

## 4. 前提の確認

`check_preconditions(pair, store: StoreLocation, options) -> Precondition`。`Precondition` は `state`（`ready` / `cached` / `skipped` / `failed`）、`reason`、`run`（読んだ `run.json`）、`changed`（ハッシュが違ったパス）を持つ。

1. `test.verify.<platform>` を `config.load(app_dir, platform)` で読む。`VerifyNotConfigured` なら `not-configured`（2.3 の表のとおり、名指ししたときは `failed`、そうでなければ `skipped`）。`VerifyConfigError` は 2.1 の「始められない」（その文）。
2. `store.dir / record_name(screen, platform, "run")` を `read_record` で読む。ファイルが無ければ `skipped: no-run-record`。理由コードが返れば `skipped: bad-run-record`（文に理由コード。`inputs.hash` と `files` の食い違いもここで `inputs-hash` として捕まる。01 §8.1 の 11）。
3. `run.inputs.files` の各 `path` について、`store.repo_root / path` を `sha256_file` で計算し、記録の `sha256` と比べる。ファイルが無い・読めないものは不一致。1 つでも不一致なら `skipped: stale-run-record`（`changed` に不一致のパスを path のバイト順で入れる）。
4. `run.expected` の各行について、`run.tests` に同じ (method, branch, also) で `status == "passed"` のものがあれば「成功」。`run.unit` は `status == "passed"` が「成功」。成功が行にも単体テストにも 1 つも無ければ `skipped: baseline-red`。
5. `--force` が無く、`store.dir / record_name(screen, platform, "mutation")` が `read_record` で読めて、`inputs.hash == run.inputs.hash` かつ `complete == true`、かつ `tool.version` が今の版と同じなら `cached`（何も実行しない。記録も書き直さない）。`--rows-only` のときは、`complete` が false でも、12.3 の状態ファイルの `inputsHash` が同じで `rowsDone` が true なら `cached`。
6. それ以外は `ready`。

`verify mutate` は `verify run` を自分では実行しない（記録が無い・古いときは 2.3 の文で実行すべきコマンドを示して、その組を飛ばす）。古い `mutation.json` は消さない（ハッシュが合わないので、ビューアは未計測として扱う）。

成功していない行・単体テストは、ミューテーションの対象にせず `detected: "unknown"` にする（11 章）。

---

## 5. ミュータター

3 プラットフォーム共通。ソースを構文木にせず、06 §11 のマスク（文字列・コメントの位置）とブロック、括弧の対応だけで箇所を決める。規則に当てはまらない形は箇所にしない（取りこぼしは許すが、誤った書き換えは許さない）。

言語は拡張子で決める: `.ts` → `ts`、`.kt` → `kotlin`、`.swift` → `swift`。それ以外（`.tsx` を含む）のファイルは範囲にせず、そのファイルだけにある単位は範囲なし（5.1 の文を出す）。

### 5.1 対象の範囲

`plan_scopes(job: Job) -> dict[str, list[Scope]]`（キーはファイルの記録のパス。`Job` は 7.1）。

```python
@dataclass(frozen=True)
class Scope:
    unit: str          # "method:onSubmit" または "helper:PasswordStrength"
    function: str      # 関数の名前（FunctionExtent.name。コールバックの本体のときは契約のキー）
    body_open: int     # 本体の "{" の位置
    body_close: int    # 対の "}" の位置
    depth: int         # 0 = 契約のメソッド自身・ヘルパークラスの関数。1 以上 = 呼び出しの深さ
    entry: bool        # 関数の入口のマーク（5.7 の 5）を入れられるか
```

範囲は `run.extents` を使わずに、spec と `run.inputs.files` とソースから作る（`extents` はカバレッジが取れなかった記録では `[]` のため。00 章の 8.1 の I7）。対象にするファイルは、`run.inputs.files` のうち `role == "implementation"` のものだけ（記録の `mutants[].path` が `inputs.files` にあること（01 §5.3 の X10）を保つため）。

**契約のメソッド**（`branchContracts.methods` のキー `M`。`--method` があればそのキーだけ）:

1. ViewModel のファイル = 対象のファイルのうち、ファイル名が `<metadata.name>ViewModel.<拡張子>` のもの（06 §9.3 の規則。複数あれば path のバイト順で最初）。無ければ、全部の `M` が範囲なし（文 `no ViewModel file <metadata.name>ViewModel.<拡張子> among the run record's implementation files`）。
2. `language` を拡張子で決め、`code = mask(source, language)`、`bl = blocks(code, language)`、`members = member_functions(source, code, bl, "<metadata.name>ViewModel", language)`。
3. `ext = find_method(members, source, code, bl, "<metadata.name>ViewModel", language, M, len(params) か None, cfg.method_extents.get(screen, {}).get(M))`。
4. `ext` の `via` ごとに:
   - `function`・`alias`・`callback-one-hop`: `ext.start == f.decl_start` の `f ∈ function_extents(…)` を根にする。`Scope(unit="method:M", function=f.name, …, depth=0, entry=True)`。続けて `same_file_callees(…, [f])` の各 (関数, 深さ) について `Scope(unit="method:M", depth=深さ, entry=True)`。
   - `callback-closure`: クロージャのブロック `W`（`W.head_start == ext.start`）を範囲にする。`Scope(unit="method:M", function=M, body_open=W.open, body_close=W.close, depth=0, entry=False)`。呼び出し先はたどらない。
   - `expression-body`: 範囲なし（文 `M: the method has no block body — no mutation applies`）。
   - `None`: 範囲なし（文 `M: no source extent (declare test.verify.<platform>.methodExtents.<screen>.M)`）。

**ヘルパークラス**（その画面の `unitContracts[].target` の `T`。`_app` は app contracts spec の target。`--target` があればその `T` だけ）:

1. ファイル = 対象のファイルのうち、ファイル名が `<T>.<拡張子>` のもの（path のバイト順で最初）。無ければ範囲なし（文 `T: no file T.<拡張子> among the run record's implementation files`）。
2. `class_extent(bl, T, language)` の各 `(open, close)` の中に `body_open` がある `function_extents` の各関数について `Scope(unit="helper:T", depth=0, entry=True)`。型の宣言が無ければ範囲なし（文 `T: no type T in <path>`）。

**外すもの**（どちらにも当てはめる）:

- 次の関数は `Scope` を作らない: `modifiers` に単語 `inline`（Kotlin）か `@inlinable`（Swift）を含むもの／Swift の `init`・`deinit`／本体の `{` が生成領域（1.2 の表の最後から 2 つ目の行）の中にあるもの。
- `entry` を偽にする関数（入口のマークを入れない。到達は箇所のスイッチだけで分かる）: Swift で `modifiers` の後に `->` を持ち、本体の深さ 0 の文が 1 つだけの関数（暗黙の return のため、前に文を足すとコンパイルできない）。
- 本体の中でも、次の部分は範囲から除く（その中に箇所を作らない）: 生成領域の中／5.4 の E3 のブロック。

1 つの箇所が複数の単位の範囲に入ることがある。箇所は `units: dict[str, int]`（単位 → 深さの最小値）を持つ。範囲を作れなかった単位は、2.3 の `<unit>: <文>` の行に出し、その単位の行・単体テストは、適用できるミュータントが無い（11.4）。

`--method`・`--target` は、**実行するテストを絞るだけ**で、範囲とミュータントは全部の単位について作る（`--dry-run` も同じ。表示だけを絞る）。共有される箇所の `owner` と ID、5.6 の上限の数え方は、絞っても絞らなくても同じになる。こうしないと、絞った実行と全体の実行で同じ箇所の ID が変わり、12.2 の引き継ぎができない。

### 5.2 走査の土台

`mutator.py` の中の補助。すべて「マスクされていない文字」だけを構文として見る（`flags = masked_flags(source, language)`、`code = mask(source, language)`）。

- `matching(code, i) -> int`: `i` にある `(`・`[`・`{` の対の閉じ括弧の位置。対が無ければ -1（その箇所は作らない）。
- `string_literals(source, flags, language) -> list[tuple[int, int]]`（範囲は引用符を含み、終わりは含まない）:
  1. 始まり = `flags[i]` が真で、`i == 0` か `flags[i-1]` が偽で、`source[i]` が引用符（`"`、`'`、`` ` ``）の位置。Swift では `#` の並びの後の `"` も始まりにする（生文字列）。
  2. 終わりは、始まりから読み直して決める: `"""`（Kotlin・Swift の複数行）は次の `"""`、Swift の `#…#"` は対応する `"#…#`、それ以外は同じ引用符で、`\` で逃がされていないもの（Kotlin の `"""` と Swift の生文字列の中では `\` を数えない）。見つからないか、終わりまでの間に `flags` が偽の位置があれば、その区間は文字列にしない。
  3. 補間を含むもの（TypeScript の `` ` `` の中の `${`、Kotlin の `$` に続く識別子か `{`、Swift の `\(` か生文字列の `\#(`）は対象にしない。
  - 例: `"gone"// c` は、マスクの上では文字列とコメントが 1 つの区間になるが、文字列は `"gone"` の 6 文字になる。
- **行に置かれた文**: ある行の最初のコードの文字から始まり、括弧の対応が閉じた行の終わりで終わる区間。範囲に末尾の `;` と行末コメントは含めない。次のどちらかなら文として扱わない: 直前のコードの行が 06 §11.2 の手順 2 の「続きの行」の末尾の記号（`,` `&&` `||` `(` `[` `=` `+` `-` `*` `/` `?` `:` `->` `?:` `??` `.`）か `=>` で終わる／その行自身が同じ手順の先頭の記号（`.` `?.` `&&` `||` `?:` `??` `?` `:` `,` `)` `]` `+` `-` `*` `/` `->` `where`）か `}` で始まる。
  - **複数行の文字列の中の改行は、行の区切りにしない**（TypeScript の `` ` `` の文字列、Kotlin・Swift の `"""`）。行の頭・行の終わりとして見るのは、マスクされていない改行だけ（この節の文の区切りにも、5.3.2 の三項の `T` にも当てはめる。文字列の中で文や `T` が切れると、記録の `before` と書き換えが壊れたソースになる）。
  - **続きの行にしない 2 つの形**（直前の行が `:` か `->` で終わっていても、次の行は文として扱う。これを入れないと、`switch` の `case` の直後の文と、引数のあるラムダの最初の文が、どれも箇所にならない）:
    1. 直前のコードの行が **`case` か `default` のラベル**: その行の最初のコードの語が `case` か `default` で、行の最後のコードの文字が `:`、かつその行が **`switch` の本体の直下**にある（06 §11.2 のブロックで、その行を含むいちばん内側のブロックの `kind` が `switch-body`・`switch-case`・`switch-default`。TypeScript・Swift）。オブジェクトのキー（`default:`（改行）値）はラベルではない。
    2. 直前のコードの行が **ラムダの引数の行**（Kotlin）: 行の最後が `->` で、その行の中に、対の `}` がその行に無い `{` があり、その `{` から `->` までが識別子・`,`・`:`・型の文字（`<` `>` `?` `.` `(` `)`）・空白だけ（例 `items.forEach { item ->`、`result.onSuccess { user: User ->`）。`when` の分岐（`1 ->` の次の行に本体）は、ここには入れない（本体が値のこともあるので、文として扱わない。限界として書く）。
  - **1 行に文が 2 つ以上あるとき**（深さ 0 の `;` の後ろに、同じ行でコードが続く。例 `this.seq = 1; const y = 2;`）: その行は、文の単位の演算子（`field_drop`・`literal` の a・`call_drop`）の箇所にしない。行の全体を 1 つの文として `if (S(k)) {} else { … }` に包むと、後ろの文の宣言（`const`・`let`・`val`）が包みの中だけのものになり、スイッチが 0 でも元と違う動きになる（TypeScript は型検査が無いので、実行時まで分からない）。`for (…; …; …)` の `;` は深さが 0 でないので当たらない。条件単位の演算子は、この行でも作る。
- **制御のブロックとクロージャのブロック**: 06 §11.2 の `Block.kind` を使う。`kind == "closure"` がクロージャ・ラムダのブロック、それ以外（`if-then`・`if-else`・`guard-else`・`switch-body`・`switch-case`・`switch-default`・`loop`・`try-body`・`catch`・`finally`・`func`・`type`・`member`）は制御のブロック。
- **条件**:
  - TypeScript・Kotlin: 予約語 `if` の直後の `(` から対の `)` までの中身。
  - Swift: 予約語 `if` または `guard` の後から、深さ 0 の `{`（`if`）または深さ 0 の ` else {`（`guard`）の手前まで。深さ 0 のカンマで clause に分ける。
  - `while`・`for`・`repeat`・`when`・`switch` の条件は対象にしない。
- **条件として扱える式**（条件単位の演算子 `guard_off`・`cond_negate`・`rel_swap`・`logic_swap` を作る条件）:

  | 言語 | 扱える | 扱わない（箇所を作らない） |
  |---|---|---|
  | TypeScript | `if (C)` の `C` | `C` が単独の `=`（代入）を含む |
  | Kotlin | `if (C)` の `C` | `C` が ` is `・`!is `・`as?`・` as ` を含む（スマートキャストが後ろで必ず使われる形）。`null` との比較は扱う（コンパイルできなければ 7.6 で外れる） |
  | Swift | 真偽式の clause | clause が `let `・`var `・`case `・`#available`・`#unavailable` で始まる（束縛・パターン）。clause が `await`・`try`・引数の `&` を含む |

- **早期 return の形**（`guard_off` を作る条件）:
  - TypeScript・Kotlin: `else` の無い `if` で、本体が (a) 波括弧なしの `return` 文 1 つ（`return;`、`return 式;`、Kotlin の `return@ラベル`）、または (b) 波括弧のブロックで、ブロックの最後のコードの行が `return` で始まる（1 行のブロック `{ return … }` では、中身が `return` で始まる）。
  - Swift: `guard … else { … }` で、ブロックの最後のコードの行が `return` で始まる（1 行の `else { return }` では、中身が `return` で始まる）。`else` の無い `if … { … }` で、同じ条件を満たすもの。
- **状態の書き込み**（`field_drop` と `literal` の a が見る形）は 5.3.5 に書く。

### 5.3 演算子

どの演算子も 3 つを決める: 置き換える範囲と `before`（元の文字列）、**素の書き換え** `after`（記録に載せ、代替設計が使う）、**スイッチ付きの書き換え**（5.7。1 回のビルドに全部を入れるための形）。`S(k)` はスイッチの呼び出し（6 章）で、web は `__jm(k)`、Kotlin・Swift は `JuiMutant_<f>.on(k)`。

#### 5.3.1 `guard_off` — 早期 return が効かない

条件は評価するが、return しない。

| 言語 | 当てはめる形 | 範囲と `before` | `after` |
|---|---|---|---|
| TypeScript | 早期 return の形の `if (C)` | `C` | `(C) && false` |
| Kotlin | 早期 return の形の `if (C)` | `C` | `(C) && false` |
| Swift | `guard` の真偽式の clause 1 つごと | clause `C` | `(C) \|\| true` |
| Swift | 早期 return の形の `if`。真偽式の clause のうち最後の 1 つ | clause `C` | `(C) && false` |

飛ばす形:

- 束縛・パターンの guard: Swift の `guard let …`・`guard case …`・`if let …`、Kotlin の `val x = y ?: return`。値が無いまま先へ進む書き換えは型が通らないので、箇所にしない（記録にも載せない）。
- 条件として扱えない式（5.2 の表）。
- 5.4 の E1・E2 に当たる条件は、ミュータントを作るが実行せず `skipped_equivalent` にする。

例（before → after）:

```ts
if (this.data.isSubmitting) return;            →  if ((this.data.isSubmitting) && false) return;
```
```kotlin
if (_data.value.isSubmitting) return           →  if ((_data.value.isSubmitting) && false) return
val id = selectedId ?: return                  →  （箇所にしない）
```
```swift
guard !data.isSubmitting else { return }       →  guard (!data.isSubmitting) || true else { return }
guard let self, isStrong() else { return }     →  guard let self, (isStrong()) || true else { return }
guard let id = selectedId else { return }      →  （箇所にしない）
```

#### 5.3.2 `cond_negate` — 条件の反転、三項の分岐先の入れ替え

| 言語 | 当てはめる形 | 範囲と `before` | `after` |
|---|---|---|---|
| TypeScript・Kotlin | 条件として扱える `if (C)`（`else if` を含む。早期 return の形にも作る） | `C` | `!(C)` |
| Swift | `if`・`guard` の真偽式の clause 1 つごと | clause `C` | `!(C)` |
| TypeScript・Swift | 両方の分岐先がリテラルの三項 `T ? A : B` | 三項の全体 | `T ? B : A` |

三項の決め方: マスクされていない ` ? `（前後が空白。`?.`・`??` は除く）の後ろが「リテラル、空白、`:`、空白、リテラル」になっているもの。リテラルは、文字列リテラル、数、`true`・`false`、`null`・`undefined`・`nil`、Swift の `.名前`（列挙の省略形）。`T` は `?` から後ろ向きに、深さ 0 の `(`・`[`・`{`・`,`・単独の `=`・`:`・`return`・`=>`・`;`・Swift のクロージャの引数の後の語 `in`（前後が空白の 1 語）・行の頭のどれかの直後まで。`T` が `await`・`try` を含むときは箇所にしない（Swift）。**行の頭で止まったときに、条件が前の行から続いているなら、箇所にしない**。「続いている」のは、(a) その行が 5.2 の先頭の記号で始まる、または (b) 前のコードの行が 5.2 の末尾の記号のうち **`T` の区切りでないもの**（`&&` `||` `+` `-` `*` `/` `?` `->` `?:` `??` `.`）で終わるとき。前の行が `T` の区切りそのもの（`(` `[` `,` 単独の `=` `:` `=>`）で終わるときは、行の頭から始まる `T` が条件の全体なので、箇所にする（`const t =`（改行）`cond ? "x" : "y";` は、整形の道具がよく作る形で、これを外すと三項の多くが箇所にならない）。条件が前の行から続いているので、`T` は条件の一部でしかない。5.7 は三項の `cond_negate` を `!(T) ? A : B` として実行するので、`T` が条件の全体でないと、記録に書く書き換え（`T ? B : A`）と実際に動く書き換えが別のものになる（`a &&`（改行）`b ? "x" : "y"` で、記録は `(a && b)` の反転、動くのは `a && !b`）。`T` が空（`?` が行の最初のコード）のときも箇所にしない。Kotlin の `if (C) A else B`（式）は 1 行目の規則で条件 `C` の箇所になる。

飛ばす形: 条件として扱えない式。ループの条件。5.4 の E1・E2 は `skipped_equivalent`。

例:

```ts
if (err instanceof ApiError && err.status === 409) {   →  if (!(err instanceof ApiError && err.status === 409)) {
tone = PasswordStrength.of(p) === "weak" ? "danger" : "ok";   →  tone = PasswordStrength.of(p) === "weak" ? "ok" : "danger";
```
```kotlin
val tone = if (PasswordStrength.of(p) == "weak") "danger" else "ok"   →  val tone = if (!(PasswordStrength.of(p) == "weak")) "danger" else "ok"
if (e is ApiError && e.status == 409) {        →  （条件単位の箇所にしない: ` is ` を含む）
```
```swift
if let e = error as? ApiError, e.status == 409 {   →  if let e = error as? ApiError, !(e.status == 409) {
```

#### 5.3.3 `rel_swap` — 比較演算子の入れ替え

条件として扱える式（`if`・`guard` の clause・リテラルの三項の `T`）の中の、波括弧のブロックの外にある比較演算子 1 つごと。

| `before` | `after` | 言語 |
|---|---|---|
| `===` / `!==` | `!==` / `===` | TypeScript |
| `==` / `!=` | `!=` / `==` | 3 言語 |
| `<` / `<=` | `<=` / `<` | 3 言語 |
| `>` / `>=` | `>=` / `>` | 3 言語（`<`↔`<=` の鏡像） |

- 字句の切り方: 長い順（`>>>=`・`<<=`・`>>=`・`<=>`・`>>>`・`!==`・`===`・`<<`・`>>`・`<=`・`>=`・`==`・`!=`・`=>`・`->`・`<`・`>`）に読み、比較の 8 つ（`===`・`!==`・`==`・`!=`・`<`・`<=`・`>`・`>=`）だけを対象にする（`<<`・`>>`・`<=>` などは比較として扱わない）。`<`・`>` は両側が空白のときだけ比較として扱う（総称型の `<T>` を避ける）。
- 範囲は演算子の字句だけ。スイッチ付きの書き換えでは「この演算子だけを入れ替えた条件全体」が別案になる（5.7）。
- 飛ばす形: 条件が論理演算子を含まない 1 個の `==`・`!=`・`===`・`!==` の比較だけのとき、その比較の `rel_swap` は作らない（`cond_negate` と同じ動作になる。5.6 の D1）。5.4 の E1・E2 は `skipped_equivalent`。

例: `if (err instanceof ApiError && err.status === 409)` → `… && err.status !== 409`。`if (password.length < 8) return "weak";` → `if (password.length <= 8) …`。

#### 5.3.4 `logic_swap` — `&&` と `||` の入れ替え

条件として扱える式の中の、波括弧のブロックの外にある `&&`・`||` 1 つごと（括弧の深さは問わない）。範囲は演算子の字句、`before`/`after` は `&&`/`||`。演算子だけを入れ替え、括弧は足さない（優先順位が変わるのも含めて 1 つのミュータント）。5.4 の E2 は `skipped_equivalent`。

例: `if (err instanceof ApiError && err.status === 409)` → `if (err instanceof ApiError || err.status === 409)`。

#### 5.3.5 状態の書き込みの形（`field_drop` と `literal` が使う）

| 記号 | 言語 | 形 | 要素 |
|---|---|---|---|
| W-TS-1 | TypeScript | 行に置かれた文 `this.updateData({ … });` | オブジェクトリテラルの深さ 0 の要素のうち `キー: 値` と省略形 `キー`（識別子）。スプレッド・メソッド・計算されたキーは要素にしない |
| W-TS-2 | TypeScript | 行に置かれた文 `this.<名前>[.<名前>…] = 式;`（`=` だけ。`+=` などは除く。例 `this.data.emailError = "…";`） | 文の全体 |
| W-KT-1 | Kotlin | `<受け手>.copy(a = x, b = y)`。受け手は `it`、または `.` でつないだ識別子の列（呼び出しを含まない。例 `current`、`_data.value`） | 名前付き引数 1 つごと |
| W-KT-2 | Kotlin | 行に置かれた文 `this.<名前>[.<名前>…] = 式`、`<名前>.<名前>[.<名前>…] = 式`（`_data.value = …`、`data.emailError = …`）、`<名前> = 式`（最後の 2 つの形は、先頭の名前が同じ関数の前方で `val`・`var`・引数・`for` の変数として宣言されていないとき） | 文の全体 |
| W-SW-1 | Swift | 行に置かれた文 `[self.]<名前>[.<名前>…] = 式`（先頭の名前が同じ関数の前方で `let`・`var`・引数・クロージャの引数・`for` の変数として宣言されていないとき） | 文の全体 |

共通の除外: 右辺が関数リテラルを含む文（TypeScript の `=>`・`function`、Kotlin・Swift の右辺の深さ 0 の `{`。例 `task = Task { … }`）は箇所にしない。

#### 5.3.6 `literal` — リテラルの入れ替え

| 記号 | 当てはめる形 | `before` → `after` |
|---|---|---|
| a | 状態の書き込み（5.3.5）の値が `true` か `false` だけのとき、その値。`return true`・`return false` の値 | `true` ↔ `false` |
| b | 範囲の中の文字列リテラルで、中身が `visible`・`gone`・`invisible` のどれか | `"visible"` → `"gone"`、`"gone"` → `"visible"`、`"invisible"` → `"visible"` |
| c | ステータスの整数（100〜599）。(1) 条件の中の比較で、整数と反対側の辺（比較演算子から、整数の無い向きに読んで、深さ 0 の `&&`・`\|\|`・Swift の clause の区切りのカンマ・対応しない閉じ括弧・条件の終わりのどれかの手前まで）の文字列が正規表現 `(?i)status\|\.code\b\|code\(\)` に当たるもの。(2) Swift の `case` パターン・`catch` パターンの括弧の直下にある整数 | `N` → `N+1`（`N` が 599 のときは 598） |

- 範囲はリテラルの字句だけ。
- 飛ばす形: 両方の分岐先がリテラルの三項（`cond_negate` の箇所がある）の分岐先にあるリテラル（5.6 の D2）。ログの呼び出しの文（5.4 の E4）の中のリテラル。Kotlin の `const val` と注釈の引数は関数の本体の外なので、もともと範囲に入らない。

例: `this.updateData({ isSubmitting: true, errorVisibility: "gone" })` から `true → false` と `"gone" → "visible"` の 2 つ。`err.status === 409` → `err.status === 410`。Swift の `if case ApiError.server(401, _) = error` → `ApiError.server(402, _)`。

#### 5.3.7 `field_drop` — 状態の書き込みを 1 つ落とす

5.3.5 の要素 1 つごと。`before` は要素の文字列、`after` は空文字列。

| 形 | 素の書き換え | 
|---|---|
| W-TS-1 | その要素と、続くカンマを消す |
| W-KT-1 | その引数と、続くカンマを消す |
| W-TS-2・W-KT-2・W-SW-1 | その文と、直後の `;` を消す |

例: `this.updateData({ isSubmitting: true, errorVisibility: "gone" })` → `this.updateData({ errorVisibility: "gone" })`。`_data.update { it.copy(emailError = "@register_email_required") }` → `_data.update { it.copy() }`。`data.emailError = "@register_email_required"` → 行を消す。

#### 5.3.8 `call_drop` — 画面遷移や戻り値のない呼び出しを落とす

行に置かれた文が、呼び出し 1 つだけからなるもの。`before` は文の文字列（末尾の `;` を含まない。5.2）、`after` は空文字列（文と直後の `;` を消す）。

- 形: `[await ][try ][try? ][try! ][try await ]<呼び出し先>(<引数>)`。呼び出し先は `[this.|self.]名前([?!]?.名前)*`。Kotlin の `名前?.invoke(…)`、Swift の `名前?(…)` を含む。
- 代入・`return`・`val`/`let`/`const` の右辺になっている呼び出しは対象にしない（結果を使っている）。
- 飛ばす形（箇所にしない）:
  - 後置のクロージャ・ラムダを持つ呼び出し（`scope.launch { … }`、`Task { … }`、`items.forEach { … }`）。TypeScript では引数に関数リテラル（`=>`・`function`）を含む呼び出し。
  - `this.updateData(…)`（`field_drop` が要素ごとに落とす）と、W-KT-1 を含む文。
  - `super.` で始まる呼び出し。
  - ログの呼び出し（E4）。
  - Kotlin・Swift で、クロージャ・ラムダのブロックの最後の文になっている呼び出し（ブロックの値になっている可能性がある）。ただしラムダを受ける呼び出し先が Kotlin の `launch`・`forEach`・`apply`・`also`・`onEach`・`collect`・`collectLatest`、Swift の `Task`・`forEach`・`async`・`asyncAfter` のときは対象にする。
  - Swift で、戻り値の型（`->`）を持つ関数の本体が文 1 つだけのとき、その文（暗黙の return）。
- E5（キャンセルの後始末）は `skipped_equivalent`。

例: `this.router.push("/complete");`、`await this.repository.createUser(email, password);`、`onNavigate?.invoke("login")`、`try await self.repository.createUser(email: e, password: p)`。

### 5.4 既知の等価パターン

テストで区別できないと分かっている形。表はこのとおりに固定し、足すときは表と試験の fixture を同時に足す。

| 規則 | 形 | 扱い |
|---|---|---|
| E1 古い応答を捨てる比較 | 条件（または clause）が `<ローカル> 比較 [this.\|self.]<メンバー>`（順は逆でもよい。比較は `==`・`!=`・`===`・`!==`）1 個だけで、その `<ローカル>` が同じ関数の前方で宣言され、初期化の式が単語として `<メンバー>` を含む | その条件の `guard_off`・`cond_negate`・`rel_swap` を `skipped_equivalent` にする |
| E2 キャンセルの確認 | Swift: clause が `Task.isCancelled` を含む。Kotlin: 条件が `coroutineContext.isActive` を含むか、条件の全体が `isActive` または `!isActive`。TypeScript: 条件が `.aborted` を含むか、`catch` の中の `if` の条件が `instanceof` または `.name` の比較を含み、かつ `(?i)abort\|cancel` に当たる | その条件の `guard_off`・`cond_negate`・`rel_swap`・`logic_swap` を `skipped_equivalent` にする |
| E3 キャンセルの再送出 | Kotlin の `catch (<名前>: …CancellationException) { … }`、Swift の `catch is CancellationError { … }`・`catch let <名前> as CancellationError { … }` のブロック | ブロックを範囲から除く（箇所を作らない） |
| E4 ログ | 行に置かれた文の先頭が `console.`・`print(`・`debugPrint(`・`NSLog(`・`os_log(`・`Log.`・`Timber.`・`logger.`・`Logger.`・`assert`・`precondition` | その文の中に箇所を作らない |
| E5 キャンセルの後始末 | 呼び出しの文で、呼び出し先の最後の名前が `cancel`・`checkCancellation`・`ensureActive`・`abort` | その `call_drop` を `skipped_equivalent` にする |

`skipped_equivalent` のミュータントは ID を持ち、記録の `mutants` に載るが、番号を振らず、実行しない。

### 5.5 ミュータントの ID

ID は 01 §7 の `mutant_id(path, owner.kind, owner.name, operator, before, occurrence)`（`record.py`。sha1 の 16 進 40 桁。01 §14.1 の T14 の値で確かめてある）。この章は引数の決め方だけを決める。

- `path`: 記録のパス（01 §4.2。`inputs.files[].path` と同じ書き方）。
- `owner`: 下の規則で決めた `{ kind, name }`。
- `before`: 記録に書く `before`（5.3 の範囲の文字列を、Unicode のコードポイントで 200 文字までに切ったもの。01 §2.4）。
- `occurrence`: 同じ組（`path`、`owner.kind`、`owner.name`、`operator`、`before`）を持つ箇所の中で、`(line, column)` の小さい順に 0 から振った番号。
- 行番号・列・`after`・番号 `k` は入れない。同じ持ち主の中で中身が同じなら、ファイルの中で動いても同じ ID になる。持ち主の中の同じ文字列の箇所の数が変わると、後ろの箇所の `occurrence` が変わる。

記録の `line`・`column`・`endLine`・`endColumn` は範囲の位置（01 §7: もとのファイルでの位置。行と列は 1 始まり、列は UTF-16 の符号単位、終わりは含まない）。`owner` は次の順で決める: (1) 箇所がヘルパークラスの範囲（`helper:<T>`）に入っていれば `{ kind: "helper", name: T }`。(2) それ以外は、その箇所を範囲に含む単位のうち深さが最小のもの `{ kind: "method", name: <契約のキー> }`。同じ深さなら `run.expected` で先に現れるメソッド。

ID と `owner` は組（画面 × プラットフォーム）ごとに決める。同じファイルが 2 つの組に入るとき（共有のヘルパークラスなど）、同じ箇所が組ごとに別の持ち主・別の ID になることがある（6.1 の番号 `k` は箇所ごとに 1 つ）。

### 5.6 順序と重複の除去

- 記録の `mutants` の順は **01 §7 が正**: `path` の UTF-8 のバイト順 → `(line, column)` → `operator` の名前の文字列の順（`call_drop` < `cond_negate` < `field_drop` < `guard_off` < `literal` < `logic_swap` < `rel_swap`）→ `id`。書く側の検査（strict）は `(path, line, column, operator)` が逆順でないことを見る。ファイルの中では、範囲の開始位置の順と `(line, column)` の順は同じ。読む側は順に頼らない。
- ミューテーターの中の順（6.1 の番号 `k`、下の D3 の「先のもの」）は、記録の順とは別で、**演算子の順位**（`guard_off`、`cond_negate`、`rel_swap`、`logic_swap`、`literal`、`field_drop`、`call_drop`）を使う: `path` のバイト順 → `(line, column)` → 演算子の順位。ID の作り方（01 §7）はどちらの順にも依らない。記録に書くときだけ、上の記録の順に並べ直す（初版はここに演算子の順位を書いていて、同じ位置に 2 つのミュータントがあると 01 と答えが割れた。L2 の実装で見つかった）。
- 重複の除去:
  - **D1**: 条件が 1 個の `==`・`!=`・`===`・`!==` の比較だけなら、その `rel_swap` を作らない（`cond_negate` と同じ）。
  - **D2**: 両方の分岐先がリテラルの三項に `cond_negate` を作ったら、その分岐先の `literal` を作らない。
  - **D3**: 範囲と `after` が同じ箇所が 2 つできたら、演算子の順で先のものだけを残す。
- 1 つの画面 × プラットフォームのミュータントは、`skipped_equivalent` を除いて最大 1,500 個（`skipped_equivalent` は実行しないので数えず、全部を記録に載せる）。超えるときは (深さの最小値, `path` のバイト順, 開始位置) の昇順で 1,500 個を残し、残りは作らない。その組は `complete: false`（理由 `site-cap`）になる。

### 5.7 スイッチ付きの書き換え

`render_schema(source, language, sites, entries, switch) -> str`。1 つのファイルに、そのファイルの全ミュータント（`skipped_equivalent` を除く）を実行時のスイッチの後ろに入れる。同時に有効になるミュータントは 1 つだけ。**改行を増やさない**（行番号を元のソースと同じに保つ。コンパイルエラーの行から箇所を引くため）。追記はファイルの末尾だけ。

書き換えは次の種類。範囲が入れ子になるときは内側から先に描き、外側はその結果を包む。

1. **字句の置き換え**（`literal`）:

   | 言語 | 形 |
   |---|---|
   | TypeScript | `(S(k) ? <after> : <before>)` |
   | Kotlin・Swift | `JuiMutant_<f>.pick(k, <before>, <after>)` |

2. **条件**（`guard_off`・`cond_negate`・`rel_swap`・`logic_swap`。1 つの条件 `C` に別案 `A1 … An` がある）。別案は元の文字列から作った素の条件（`guard_off` は `(C) && false` または `(C) || true`、`cond_negate` は `!(C)`、`rel_swap`・`logic_swap` はその演算子 1 つだけを入れ替えた `C`）。`C*` は `C` の中の字句の置き換え（1.）を済ませたもの。別案は元の文字列のままにする（内側のミュータントを重ねない）。別案が 1 つも無い条件（条件として扱えない式）は包まず、中の字句の置き換えだけを行う。

   | 言語 | 形 |
   |---|---|
   | TypeScript | `(S(k1) ? (A1) : S(k2) ? (A2) : (C*))` |
   | Kotlin | `(if (S(k1)) (A1) else if (S(k2)) (A2) else (C*))` |
   | Swift | `JuiMutant_<f>.alt(k1, A1, JuiMutant_<f>.alt(k2, A2, C*))` |

   リテラルの三項の `cond_negate` は、`T` を条件として同じ形で包む（別案は `!(T)`）。分岐先は入れ替えない（動作は同じ）。

3. **文の包み**（`call_drop` と、文の `field_drop`）。`S'` は文の中の 1.・2. を済ませたもの。範囲と `before` は末尾の `;` を含まない（5.2）。描くときは、文と、その直後に `;` があればそれもまとめて置き換え、`;` は包みの中に入れる。3 言語とも `else` を持つ完結した `if` にする（波括弧なしの `if (c) 文 else …` の中でも `else` の対応が変わらない）。

   | 言語 | 文の後に `;` があるとき | `;` が無いとき |
   |---|---|---|
   | TypeScript | `if (S(k)) {} else { S'; }` | `if (S(k)) {} else { S' }` |
   | Kotlin | `if (S(k)) {} else { S'; }` | `if (S(k)) {} else { S' }` |
   | Swift | `if S(k) {} else { S'; }` | `if S(k) {} else { S' }` |

4. **要素の包み**（W-TS-1・W-KT-1 の `field_drop`）。`v'` は値の中の 1. を済ませたもの。

   | 形 | スイッチ付き |
   |---|---|
   | W-TS-1 `キー: 値` | `...(S(k) ? {} : { キー: v' })` |
   | W-TS-1 省略形 `キー` | `...(S(k) ? {} : { キー })` |
   | W-KT-1 `名前 = 値` | `名前 = JuiMutant_<f>.pick(k, v', <受け手>.名前)` |

   W-KT-1 では、ミュータントが有効でも値の式は評価される（落ちるのは書き込みだけ）。

5. **関数の入口のマーク**: そのファイルの `function_extents` の関数のうち、5.1 の「外すもの」の 1 つ目に当たらず、`entry` を偽にする条件にも当たらないものすべて（範囲に入っていない関数も含む。12.2 の単位のハッシュに使う）の本体の `{` の直後に、同じ行で次を足す。`n` は 6.1 の入口の番号。コールバックの本体（`callback-closure`）は関数ではないのでマークを入れない。

   | 言語 | 足す文字列 |
   |---|---|
   | TypeScript | ` __jm(-n);` |
   | Kotlin | ` JuiMutant_<f>.on(-n);` |
   | Swift | ` _ = JuiMutant_<f>.on(-n);` |

6. ファイルの末尾に、6.2〜6.4 のスイッチの本文を足す。

`<f>` は、そのファイルの記録のパス（UTF-8）の sha1 の 16 進の先頭 6 桁。17.1 の fixture のパス（17.2 の試験が与える）では次のとおり:

| 記録のパス | `<f>` |
|---|---|
| `src/viewmodels/RegisterViewModel.ts` | （web は使わない） |
| `app/src/main/java/fixture/viewmodels/RegisterViewModel.kt` | `a15a31` |
| `app/src/main/java/fixture/helpers/PasswordStrength.kt` | `c0f5d6` |
| `Sources/Fixture/RegisterViewModel.swift` | `cedf17` |
| `Sources/Fixture/PasswordStrength.swift` | `6e3191` |

例の `k` は、ViewModel のファイルだけを 1 つの準備に入れて 6.1 の規則で振った番号（17.2 の 4 の試験も同じ番号を与える）。

例（TypeScript。17.1 の fixture の 11・18・22 行目）:

```ts
// 元
if (this.data.isSubmitting) return;
this.updateData({ isSubmitting: true, errorVisibility: "gone" });
this.router.push("/complete");
// スイッチ付き
if ((__jm(1) ? ((this.data.isSubmitting) && false) : __jm(2) ? (!(this.data.isSubmitting)) : (this.data.isSubmitting))) return;
this.updateData({ ...(__jm(8) ? {} : { isSubmitting: (__jm(9) ? false : true) }), ...(__jm(10) ? {} : { errorVisibility: (__jm(11) ? "visible" : "gone") }) });
if (__jm(13)) {} else { this.router.push("/complete"); }
```

22 行目の `call_drop` の `before` は `this.router.push("/complete")`（`;` を含まない）。

例（Swift。fixture の 16・24 行目）:

```swift
guard JuiMutant_cedf17.alt(1, (!data.isSubmitting) || true, JuiMutant_cedf17.alt(2, !(!data.isSubmitting), !data.isSubmitting)) else { return }
if JuiMutant_cedf17.on(8) {} else { data.isSubmitting = JuiMutant_cedf17.pick(9, true, false) }
```

例（Kotlin。fixture の 18・25 行目）:

```kotlin
if ((if (JuiMutant_a15a31.on(1)) ((_data.value.isSubmitting) && false) else if (JuiMutant_a15a31.on(2)) (!(_data.value.isSubmitting)) else (_data.value.isSubmitting))) return
_data.update { it.copy(isSubmitting = JuiMutant_a15a31.pick(8, JuiMutant_a15a31.pick(9, true, false), it.isSubmitting), errorVisibility = JuiMutant_a15a31.pick(10, JuiMutant_a15a31.pick(11, "gone", "visible"), it.errorVisibility)) }
```

`render_plain(source, site) -> str` は、その 1 か所だけを `after` で置き換えたソースを返す（要素を消すときは続くカンマも、文を消すときは直後の `;` も消す。改行は残す）。試験（17.2 の 5）と、要試作が不合格だったときの代替設計が使う（`--dry-run` は計画の一覧だけを出し、ソースは出さない）。範囲が複数の行にまたがるときも、範囲の中の改行の数だけ改行を残し、行の数を元と同じにする。

---

## 6. スイッチ

### 6.1 番号

1 回のエンジンの準備（1 プラットフォーム、複数の組）ごとに振る。

- 箇所の集め方: 準備に入る組の `plan_scopes` を合わせ、ファイルごとに 1 度だけ箇所を検出する（範囲は組の範囲の和。同じ箇所は (`path`、範囲の開始と終わり、演算子、`after`) が同じもの）。各組の `mutants` に載るのは、その組の単位の範囲に入る箇所だけ。
- ミュータントの番号 `k`: `skipped_equivalent` を除く全箇所を、(`path` のバイト順, 開始位置, 演算子の順) で並べて 1 から振る。箇所ごとに 1 つ（組をまたいで共有する）。
- 入口の番号 `n`: スイッチを入れるファイルの、入口のマークを入れる関数（5.7 の 5）を (`path` のバイト順, `decl_start`) で並べて 1 から振る。マークを入れない関数は番号を使わない。到達の記録では `-n` と書く。
- `K`（9.2）とミュータントの `status` は組ごとに持つ（その組のテストだけで決める）。
- 対応表 `numbers.json`（作業ディレクトリ）: `{ "mutants": { "<k>": { "path": "…", "start": 123, "end": 145, "operator": "…", "ids": { "<screen>": "<id>" } } }, "entries": { "<n>": { "path": "…", "function": "…" } } }`。

### 6.2 web

制御は環境変数。`JUI_MUTANT`（有効にする `k`。無い・0 は「どれも無効」）、`JUI_MUTANT_REACH`（到達の記録のファイル。無ければ記録しない）。

スイッチは仮想モジュール `virtual:jui-mutant` に 1 つだけ置く（7.3 のプラグインが返す。中身は JavaScript）。スイッチを入れた各ファイルの末尾には `import { __jm } from "virtual:jui-mutant";` を 1 行足す（import は巻き上げられるので末尾でよい）。

```js
import { expect } from "vitest";
import { appendFileSync } from "node:fs";
const ACTIVE = Number.parseInt(process.env.JUI_MUTANT ?? "0", 10) || 0;
const REACH = process.env.JUI_MUTANT_REACH || "";
const seen = new Set();
export function __jm(k) {
  if (REACH !== "") {
    let row = "";
    try { row = expect.getState().currentTestName ?? ""; } catch { row = ""; }
    const key = row + "\t" + k;
    if (!seen.has(key)) { seen.add(key); appendFileSync(REACH, key + "\n"); }
  }
  return k === ACTIVE;
}
```

`expect.getState().currentTestName` は、実行中のテストの名前（`describe` の名前とテストの題を ` > ` でつないだもの）。vitest はこの名前を、テストごとに `beforeEach` の前に入れるが、**テストが終わっても消さない**（vitest 4.1.11 の `onBeforeTryTask` で確かめた）。そのままだと、後ろの `describe` の `beforeAll`・`afterAll` など、テストの外で動いたコードが、直前に終わったテストの到達として記録される。そこで、作る設定（7.3.2）の `test.setupFiles` の最後に `<work>/web/row.setup.mjs` を足し、テストが終わるたびに名前を空に戻す:

```js
import { afterEach, expect } from "vitest";
afterEach(() => { try { expect.setState({ currentTestName: "" }); } catch {} });
```

これで、テストとその `beforeEach`・`afterEach` の中で動いたコードはそのテストに、それ以外で動いたコードは空のマーク（6.6 の 2。全テストが到達した扱い）に記録される。

**同時に走るテスト**では、`currentTestName` は 1 つしか無いので、到達をテストごとに分けられない。作る設定は `test.sequence.concurrent` を `false` にする（元の設定が `true` でも）。テストのソースが自分で `.concurrent`（`describe.concurrent`・`test.concurrent`・`it.concurrent`）を使っているファイルは、そのファイルのテストの到達を「不明」として扱う（10.2。マスクしたコードに `.concurrent` の語、または `concurrent` の後に空白を挟んで `:` と `true` が続く並び（`describe("x", { concurrent: true }, …)` の形）があるかで見分ける）。

### 6.3 Kotlin

制御はファイル。パスはスイッチの本文に文字列として焼き込む（テストの JVM へ環境変数やシステムプロパティを通す手段をビルドスクリプトに頼らないため）。制御ファイル `<work>/switch/control` は 2 行: 1 行目が有効にする `k`（0 は無効）、2 行目が到達の記録のファイルのパス（空なら記録しない）。エンジンが実行のたびに書く。

スイッチを入れた各ファイルの末尾に、そのファイル専用の `private object` を足す（`<f>` はファイルの記録のパスの sha1 の先頭 6 桁。5.7。ファイルごとに持つので、モジュールやパッケージをまたぐ参照が要らない）。使わない関数は出さない（そのファイルに `pick` の箇所が無ければ `pick` を出さない）。

```kotlin

// jui-verify-mutate: switch（一時コピーの中だけにある）
private object JuiMutant_<f> {
    private val control: List<String> =
        try { java.io.File("<work>/switch/control").readLines() } catch (e: java.io.IOException) { emptyList() }
    private val active: Int = control.getOrNull(0)?.trim()?.toIntOrNull() ?: 0
    private val reach: java.io.File? =
        control.getOrNull(1)?.trim()?.takeIf { it.isNotEmpty() }?.let { java.io.File(it) }
    private val seen: MutableSet<String> = java.util.concurrent.ConcurrentHashMap.newKeySet()
    fun on(k: Int): Boolean {
        val out = reach
        if (out != null) {
            val key = (System.getProperty("jui.mutant.row") ?: "") + "\t" + k
            if (seen.add(key)) synchronized(seen) { out.appendText(key + "\n") }
        }
        return k == active
    }
    fun <T> pick(k: Int, a: T, b: T): T = if (on(k)) b else a
}
```

気をつける点:

- `inline` の関数からは `private object` を参照できないので、`inline` の関数は範囲から外してある（5.1）。
- スマートキャスト: 条件を `if` 式で包むと、後ろのスマートキャストが効かなくなる。` is ` を含む条件は最初から外し、`null` の比較などで実際にコンパイルできなくなったものは 7.6 で外す。
- 警告をエラーにする設定のプロジェクトでは、スイッチ付きの書き換えが出す警告もビルドの失敗になる。7.6 が同じ手順で外す。
- テストの JVM は実行のたびに新しく起きるので、`control` は実行ごとに読み直される。Robolectric のクラスローダーごとに `object` が複数できても、同じ行が重ねて書かれるだけで結果は変わらない（6.6 は集合として読む）。

### 6.4 Swift

制御は Kotlin と同じ制御ファイル（シミュレーターのプロセスはホストのファイルを読める。作業ディレクトリは写真・書類などの保護されたフォルダの外に置く）。スイッチを入れた各ファイルの末尾に、そのファイル専用の `fileprivate enum` を足す。

```swift

// jui-verify-mutate: switch（一時コピーの中だけにある）
import Foundation
nonisolated fileprivate enum JuiMutant_<f> {
    private static let control: [String] =
        ((try? String(contentsOfFile: "<work>/switch/control", encoding: .utf8)) ?? "").components(separatedBy: "\n")
    private static let active: Int = Int(control.first?.trimmingCharacters(in: .whitespaces) ?? "") ?? 0
    private static let reach: String? = {
        let p = control.count > 1 ? control[1].trimmingCharacters(in: .whitespaces) : ""
        return p.isEmpty ? nil : p
    }()
    private static let lock = NSLock()
    nonisolated(unsafe) private static var seen = Set<String>()
    @discardableResult static func on(_ k: Int) -> Bool {
        if let path = reach {
            let key = (UserDefaults.standard.string(forKey: "JuiMutantRow") ?? "") + "\t" + String(k)
            lock.lock(); defer { lock.unlock() }
            if seen.insert(key).inserted, let handle = FileHandle(forWritingAtPath: path) {
                handle.seekToEndOfFile(); handle.write(Data((key + "\n").utf8)); handle.closeFile()
            }
        }
        return k == active
    }
    static func alt(_ k: Int, _ a: @autoclosure () -> Bool, _ o: @autoclosure () -> Bool) -> Bool { on(k) ? a() : o() }
    static func pick<T>(_ k: Int, _ a: T, _ b: T) -> T { on(k) ? b : a }
}
```

- `import Foundation` は、そのファイルに `import Foundation` の行が無いときだけ出す。
- 先頭の `nonisolated` は、コンパイラが 6.1 以上のときだけ出す（`xcrun swiftc --version` で判定。それより古いコンパイラには既定の隔離の設定が無いので要らない）。
- 条件の別案に `alt`（`@autoclosure`）を使うのは、三項をつないだ式より型検査が軽く、片方だけを評価できるため。`await`・`try` を含む条件は `@autoclosure` に入れられないので、最初から外してある（5.2）。

隔離について（Swift 6、既定の隔離が MainActor のターゲットを前提にする）:

1. 既定の隔離が MainActor のとき、何も書かない型は MainActor になる。スイッチは `nonisolated` の関数・`Task.detached`・`actor` の中からも呼ばれるので、型ごと `nonisolated` にする。
2. `static let` は Sendable な型（`[String]`・`Int`・`String?`・`NSLock`）だけにする。書き換わる `seen` は `nonisolated(unsafe)` にして `lock` で守る。
3. `alt` の引数は、呼び出し元の隔離の中で作られる、逃げないクロージャ。`alt` は同期の `nonisolated` 関数なので、呼び出し元のスレッドでそのまま評価される。MainActor の状態を読む条件をそのまま入れてよい。
4. `on` は同期で、どの文脈からも呼べる。到達の記録を取らない実行（ミュータントの実行）では、ファイルにも `UserDefaults` にも触れない。

### 6.5 行のマーク（Kotlin・Swift。一時コピーの中のテストだけ）

到達をテストごとに分けるため、一時コピーの中のテストのソースの、各テスト関数の本体の先頭に 1 文を足す（10 章の Q27 で認められた 1 行）。利用者のツリーのテストは変えない。web は 6.2 の `currentTestName` で足りるので、テストには何も足さない。

| 対象 | 見つけ方 | 本体の `{` の直後（同じ行）に足す文字列 |
|---|---|---|
| 生成済みの分岐テスト（Kotlin） | 行が ``  @Test fun `<名前>`() {`` に一致（`branch_tests.py:3998` の出力）。`<クラス>` はそのファイルの `<Pascal>BranchesTest` | `` System.setProperty("jui.mutant.row", "<クラス>#<名前>");`` |
| 生成済みの分岐テスト（Swift） | 行が `  @MainActor func <名前>() {` に一致（`branch_tests.py:5226` の出力） | ` UserDefaults.standard.set("<クラス>/<名前>", forKey: "JuiMutantRow");` |
| 単体テスト（Kotlin） | ファイル = その組の `ExpectedUnit.sites` のファイル。`text` を `_without_comments(text, nested_blocks=True)`（`unit_contracts.py:645`）にかけ、`_kotlin_test_funs`（`unit_contracts.py:559`）が返す各 `re.Match`（`name` の組を持つ）について、`blocks(mask(text, "kotlin"), "kotlin")` のうち `kind == "func"`・`name` が同じで、`head_start <= match.start() < open` のブロックを本体とする（`fun t() = runTest {` のように本体が呼び出しのラムダでも、06 §11.2 の表の 12 で `func` になる）。`<クラス>` は、そのブロックのいちばん近い祖先の `kind == "type"` の `name`。無ければマークを付けない | 上の Kotlin と同じ |
| 単体テスト（Swift） | `_swift_tests(text)`（`unit_contracts.py:863`）が返す各 `(クラス, 関数)` のうち、**XCTest がテストとして実行する関数だけ**（名前が `test` で始まり、戻り値の `->` が無いもの）について、`class_bodies(blocks, クラス, "swift")` の直下の `kind == "func"`・`name == 関数` のブロックを本体とする | 上の Swift と同じ |

- 文字列の中の `<クラス>`・`<名前>` は逃がしてから入れる: Kotlin は `\` → `\\`、`"` → `\"`、`$` → `\$`。Swift は `\` → `\\`、`"` → `\"`。
- **マークを足すのは、テストの関数だけ。** Swift の `_swift_tests` は、XCTestCase のクラスの、引数の無い非公開でない関数を全部返す（`makeSUT()` のような補助の関数を含む）。補助の関数にマークを足すと、(1) その中で到達した箇所が補助の関数の名前のマークで記録され、どのテストにも引き当たらずに捨てられる（6.6 の 3）、(2) 補助の関数を抜けるときにマークが空に戻る、(3) 本体が式 1 つの関数（`func makeSUT() -> VM { VM() }`）は、文を足すと暗黙の return でなくなりコンパイルできない。そこで上の表のとおり、`test` で始まり戻り値の無い関数だけにする。
- **マークは、テストが終わったら消す。** 消さないと、次のテストの `@Before`・`setUp`、テストのクラスのフィールドの初期化が、前のテストのマークのまま動き、そこで到達した箇所が前のテストだけのものとして記録される（本当に到達した次のテストの候補から外れ、10.3 がそのミュータントを試さないまま `no` と書くことがある）。
  - **Kotlin**: マークを足したテストを持つクラスごとに、クラスの本体の `{` の直後（同じ行）に、テストの後でマークを消すルールを 1 つ足す:
    `` @get:org.junit.Rule val juiMutantRowClear_<8 桁> = object : org.junit.rules.ExternalResource() { override fun after() { System.clearProperty("jui.mutant.row") } };``
    `<8 桁>` は、`<そのファイルの記録のパス>#<クラスの入れ子の名前（外側から . でつないだもの）>` の sha1 の先頭 8 桁の 16 進（パッケージが違う同じ名前のクラスが継承し合っていても、名前が重ならないように、ファイルのパスを入れる）。クラスごとに名前を変える（基底のクラスと、それを継ぐクラスの両方にテストがあると、同じ名前のプロパティが 2 つになってコンパイルできない。ルールが 2 つあっても、どちらも消すだけなので害は無い）。
    （JUnit 4 のルールは `@Before` の前と `@After` の後を包むので、`@After` はそのテストのマークのまま、次のテストの `@Before` はマークなしで動く。）クラスの本体の `{` が見つからなければ、そのクラスのテストにはマークを付けず、到達を「不明」にする。**JUnit 4 のファイルだけ**: 注釈なしの `@Test` が `org.junit.Test` を指すファイル（`org.junit.Test` か `org.junit.*` を import していて、`org.junit.jupiter.api.Test` を import していない）にだけ、ルールとマークを足す。両方が混ざるファイルと、完全修飾の `@org.junit.Test` だけのファイルには足さず、到達を「不明」にする。JUnit 5（`org.junit.jupiter.api.Test`）のクラスにはどちらも足さず、そのテストの到達を「不明」にする（JUnit 4 のルールは Jupiter では動かず、マークが消えない）。見出しと `{` が別の行にある書き方（`class X`（改行）`{`、`fun t()`（改行）`{`）は、06 §11.2 のブロックの見分けに当たらないので、マークを付けず「不明」にする（Swift の `func test_x()`（改行）`{` も同じ）。
  - **Swift**: マークの文を次の形にする（上の表の Swift の文字列を、これに替える）:
    `` UserDefaults.standard.register(defaults: ["JuiMutantRow": "<クラス>/<名前>"]); defer { UserDefaults.standard.register(defaults: ["JuiMutantRow": ""]) };``
    `set(_:forKey:)` ではなく `register(defaults:)` を使う。`set` はシミュレーターの中のファイルに残り、次のプロセスの最初の `setUp` が、前のプロセスの最後のマークのまま動く。`register(defaults:)` の値はそのプロセスの中だけのもので、読む側（6.4 のスイッチの `string(forKey:)`）は変えなくてよい。`defer` は本体を抜けるときに動くので、`tearDown` と次の `setUp` はマークなし（空）で動く。
- マークを付けられなかったテスト（見出しの行が上の表の形に一致しない、生成済みのテストを利用者が整形した、など）は、黙って飛ばさない: その組の行・単体テストのうち、マークを足せなかったものの到達は「不明」として扱う（10.2）。エンジンは、マークを足した名前と、その組の `TestRef` の名前を比べて決める。
- 本体の `{` が見つからない関数にはマークを付けられない。そのテストの到達は「不明」として扱う（10.2）。

### 6.6 到達の記録

1 行 = `<行のマーク>\t<数>`。数が正ならミュータントの番号 `k`、負なら関数の入口 `-n`。行のマークは、web が `currentTestName`（テストの `titles` を ` > ` でつないだもの。7.1）、Kotlin が `<クラス>#<名前>`、Swift が `<クラス>/<名前>`（`<クラス>` は、Kotlin ではクラスの単純名 = `TestRef.container` の最後の `.` と `$` より後ろ、Swift では `TestRef.container`。`<名前>` は `TestRef.name`）。到達を取る実行の前に、エンジンは記録のファイルを空で作っておく（Swift のスイッチは既にあるファイルにだけ追記する）。`read_reach(path, tests) -> dict[TestRef, Reach | None]` は次のように読む。

**到達の記録は、実際より多い向きにだけ外れてよい。** あるテストが実際に通った箇所が、そのテストの到達から漏れると、10.3 はそのミュータントをそのテストに試さず、ほかの候補がどれも生き残れば `no`（テストが効いていない）と書いてしまう。逆に多い分には、実行が増えるだけで結果は変わらない。6.2 と 6.5 の「テストが終わったらマークを消す」は、このための決まりである。

1. 行のマークをテストに引き当てる。同じマークのテストが複数あれば、そのすべてに当てる。
2. マークが空の行（テストの外で到達した箇所）は、その実行のすべてのテストが到達したものとして数える。
3. どのテストにも引き当たらないマークの行は捨てる。
4. `Reach` は `mutants: set[int]`、`entries: set[int]`。マークを付けられなかったテスト、または到達を取れなかったエンジン（7.3.4・7.4.4・7.5.4 の代替）では `None`（不明）。

---

## 7. 実行エンジン

### 7.1 共通の形

```python
@dataclass(frozen=True)
class TestRef:
    key: tuple                 # ("row", method, branch, also) または ("unit", target, case)
    unit: str                  # "method:<M>" または "helper:<T>"
    file: str                  # テストのファイル（記録のパス）
    titles: tuple[str, ...]    # web: 祖先の describe の題をすべて + テストの題。Android・iOS: ()
    container: str             # web: titles[0]（describe が無ければ ""）。Android: クラスの完全名。iOS: クラス名
    name: str                  # web: テストの題（titles[-1]）。Android・iOS: テスト関数の名前

@dataclass(frozen=True)
class Verdict:
    status: str                # "passed" | "failed" | "timeout" | "none"
    duration_s: float
    message: str               # 失敗の文の先頭 500 文字（無ければ ""）

@dataclass
class RunResult:
    process: str               # "ok" | "timeout" | "crash" | "build_error"
    verdicts: dict             # TestRef -> Verdict
    wall_s: float
    reach: dict | None         # 到達を記録した実行だけ（6.6）
    log_tail: str              # 標準出力・標準エラーのファイルの末尾 4,000 文字

@dataclass
class Job:
    screen: str                # 画面 ID か "_app"
    platform: str
    cfg: PlatformConfig        # 06 §3.2
    spec: dict                 # 合成した spec（branchContracts の無い画面と _app は bind_screen を呼ばずに読んだ spec）
    run: dict                  # 読んだ run.json
    rows: list[TestRef]        # 行のテスト（run.expected の順。control の写しは入れない）
    unit_sites: list           # その組の ExpectedUnit（06 §5.4）
    units: list[TestRef]       # 単体テスト。最初のベースラインの結果から作る（下）
    scopes: dict               # plan_scopes の結果
    mutants: list              # その組のミュータント（番号・ID・持ち主・状態）

class Engine(Protocol):
    platform: str
    def prepare(self, jobs: list[Job]) -> None: ...    # 作業ディレクトリ、（一時コピー、）スイッチ付きのソース、コンパイル
    def run(self, job: Job, tests: list[TestRef], mutant: int, reach: bool, timeout_s: float) -> RunResult: ...
    def close(self) -> None: ...                         # 後始末（何度呼んでもよい）
```

- `run` の `mutant` は番号 `k`（0 = どれも無効）。`tests` が「全部」のとき（ベースライン）は、ファイル・クラス単位で実行し、`tests` に無い結果は捨てる（8 章）。
- 行の `TestRef`: 06 §5.2 の `expected_tests` のうち `control` が偽のものから作る。web は `titles = (container, name)`、Android は `container` = `<package>.<Pascal>BranchesTest`、iOS は `container` = `<Pascal>BranchesTest`。
- 単体テストの `TestRef`: 最初のベースラインの結果から、06 §7.3 の 2 の合わせ方で (target, case) に合った結果 1 件ごとに 1 つ作る（web は `RawResult.titles` の全部を `titles` に入れる。Android は `RawResult.container` と `name`、iOS は `RawResult.container` と `name`）。1 つの (target, case) に複数のテストが合えば、同じ `key` の `TestRef` が複数できる。これらは 1 つの単体テストのケースとして扱い、選ぶときは全部を選び、結果は悪いほう（`failed` > `timeout` > `none` > `passed`）を、到達は和を使う。
- 子プロセスはすべて `proc.run_native`（06 §6.2）で起こし、標準出力・標準エラーは `<work>/logs/<i>.out`・`<work>/logs/<i>.err`（`i` は実行ごとの通し番号）に書かせる。`log_tail` はこの 2 つのファイルの末尾から読む。`timeout_sec` は `ceil(timeout_s)`。`NativeResult.timed_out` が真なら `process = "timeout"`。短い読み取り（`xcrun simctl`、`xcrun swiftc --version`、`ps`）は `proc.capture`。
- 環境変数は 06 §6.2 と同じ（`os.environ` の写しに `NO_COLOR=1`、`FORCE_COLOR` を除く）に、各エンジンの追加を足す。

### 7.2 作業ディレクトリ、ロック、一時コピー

#### 7.2.1 場所

作業の根 `W` = 環境変数 `JSONUI_TEST_VERIFY_WORK_DIR`（`os.path.isabs()` で真のとき）、無ければ `Path.home() / ".local" / "state" / "jsonui-test" / "verify-work"`。`JSONUI_TEST_VERIFY_DIR`（記録の `<base>`）とは別に決まる。試験は必ず `JSONUI_TEST_VERIFY_WORK_DIR` を一時の場所に向ける（00 章の 7.1 の表。`JSONUI_TEST_VERIFY_DIR` だけを向けた試験は既定の場所に書いてしまう）。

1 回の実行 × 1 プラットフォームの作業ディレクトリは `W/<store key>/<platform>-<pid>-<token>/`（`token` は 16 進 6 桁の乱数、権限 0700）。以下 `<work>` と書く。中身:

```
<work>/lock.json            持ち主の記録（7.2.2）
<work>/numbers.json         番号の対応表（6.1）
<work>/switch/control       制御ファイル（Android・iOS）
<work>/reach/<i>.tsv        到達の記録
<work>/logs/<i>.out, .err   子プロセスの標準出力・標準エラー
<work>/tmp/                 子プロセスの TMPDIR
<work>/web/…                7.3
<work>/clone/…              一時コピー（Android・iOS）
<work>/ios/DerivedData/ 、<work>/ios/results/   7.5
```

#### 7.2.2 ロックと古い作業ディレクトリの掃除

同じツリーで `verify run` と `verify mutate`、または 2 つの `verify mutate` が同時に動くのを防ぐのは、06 §15.2 のツリーのロック（`<base>/_locks/tree-<16 桁>-<platform>.lock`）である。`verify mutate` はプラットフォームごとに、そのプラットフォームの最初の組の前にこのロックを取り、そのプラットフォームが終わったら（`finally`）放す。取り方・待ち方（`--lock-wait` 秒、1 秒おき）・中身は 06 §15.2 のとおり。取れなければ、そのプラットフォームの `ready` の組すべてを `failed: locked`（2.3 の文）にする。iOS は自分で作ったシミュレーターを使うので（7.5.1）、シミュレーターのロックは取らない。同じリポジトリの別の worktree の実行は妨げない（ロックは app のディレクトリの実パスごと）。

`lock.json` は排他のためではなく、強制終了の後に次の実行が残り物を片付けるための持ち主の記録:

```json
{ "pid": 12345, "procStart": "<LC_ALL=C・TZ=UTC で取った ps -o lstart= -p pid の文字列>", "token": "a1b2c3", "platform": "ios",
  "startedAt": "2026-12-02T01:14:00Z", "tool": "x.y.z",
  "processMarker": "jui.verify.mutate.run=a1b2c3", "simulators": ["<UDID>"],
  "children": [ { "pid": 23456, "procStart": "<同じ取り方の文字列>" } ] }
```

`children` は、この実行が `run_native` で起こして、まだ終わっていない子プロセス（vitest、gradlew、xcodebuild）。子を起こした直後に足し、終わったら除く（そのたびに `lock.json` を書き直す。書き方は下の 6 と同じ）。`run_native` は子を新しいセッションの先頭として起こすので、`pid` はそのままプロセスグループの番号でもある。`procStart` が取れなかった子（`ps` の失敗）は入れない。空文字列の `procStart` は「無い」と同じに扱う（1 の持ち主の `procStart` も同じ。空のまま比べると、生きている持ち主が「死んだ」になる）。

`acquire(W, store_key, platform, lock_wait) -> Workdir` の手順:

1. **見るのは、この命令の作業ディレクトリだけ**: `W` の直下の、名前が 16 桁の 16 進（store key）のディレクトリの、その直下の、名前が `^(web|android|ios)-(\d+)-([0-9a-f]{6})$` に一致するディレクトリ。それ以外の名前のもの（利用者が `W` に置いたほかのフォルダ、`<base>/<key>/_ios-packages` など）には、読みも消しもしない。その `lock.json` を読み、次のすべてが成り立つときだけ、このロックを信じる: `pid` と `token` がディレクトリの名前のものと同じ／`processMarker` がちょうど `jui.verify.mutate.run=<その token>`。成り立たない `lock.json` は「無いもの」として 3 に回す（中の `processMarker` や `simulators` は使わない）。
   - 信じたロックの持ち主が「生きている」のは、`pid` が生きていて（`os.kill(pid, 0)`。`PermissionError` は生きている扱い）、かつ `ps -o lstart= -p <pid>` の標準出力が `procStart` と同じとき。**`ps` は、書くときも確かめるときも、環境変数 `LC_ALL=C`・`TZ=UTC` を足して起こす**（`lstart` の文字列はロケールとタイムゾーンで変わる。別のターミナルや別の道具から起こした実行が、生きている実行を「死んだ」と見て、そのプロセスを止め、シミュレーターと作業ディレクトリを消してしまう）。**`pid` が生きているのに `ps` が失敗した・空を返したときは「生きている」とする**（確かめられないものは消さない）。
2. 生きていないロックの作業ディレクトリを片付ける: (a) **その実行のプロセス**を止める（SIGTERM、10 秒後に残っていれば SIGKILL）。「その実行のプロセス」は次の 2 つだけ: (i) `capture(["ps", "-axo", "pid=,command="])` で、コマンドラインに `processMarker` の文字列（`jui.verify.mutate.run=<token>`）を含むもの（Android のビルド用の JVM。Gradle が別のセッションで起こすので、目印で探す）。(ii) `lock.json` の `children` の各 `pid` のうち、生きていて、1 と同じ取り方の開始時刻が記録の `procStart` と同じもの。これはグループごと止める（`os.killpg(pid, …)`。vitest のワーカーや xcodebuild の子は、先頭のプロセスと同じグループにいる）。SIGTERM の後の待ちは、先頭のプロセスではなく**グループが残っている間**（`os.killpg(pid, 0)` が成功する間）続け、時間が来たら、最初に確かめたそのグループへ SIGKILL を送る（先頭だけが先に終わり、SIGTERM を無視する子が残ることがある。グループが残っている間は、その番号がほかのグループに使い回されることは無い）。この SIGKILL は、先頭のプロセスがもう無くても送る（送る前の確かめに、先頭の pid から `getpgid` でグループを引く形を使わない。先頭が終わっていると引けず、何も送らないまま、SIGTERM を無視した子が残る）。グループの番号そのものについて、1 以下でないこと、自分のグループでないこと、SIGTERM のときに確かめたグループであること、いまも残っていること、だけを確かめる。どちらも、自分自身と自分のグループ、pid 0・1 は除く。
   - **止める所そのものでも確かめる**（`lock.json` を信じる条件（1）とは別に、シグナルを送る関数の中で。1 の確かめが 1 つ壊れても、止める範囲が広がらないようにする）: (i) の目印は、`jui.verify.mutate.run=` に 6 桁の 16 進が続く形に**完全に一致**すること。相手のコマンドラインを空白で区切った要素の 1 つが `-Djui.verify.mutate.run=<token>` に**等しい**こと（「それで終わる」では選ばない。Gradle のクライアントでも、`<J>` は `-Xmx…` より後ろにこの目印を置くので、空白で区切れば目印は 1 つの要素になる）。かつ、実行ファイルの名前が `java` であること（目印の文字を引数に持つシェルや `grep` を選ばない）。**実行ファイルは、コマンドラインを空白で区切った最初の要素からは取らない**（`/Applications/Android Studio.app/…/bin/java` のように、パスに空白があると最初の要素が `/Applications/Android` になり、ビルド用の JVM が 1 つも選ばれず、時間切れの後も残る）。`ps -axo pid=,comm=` の `comm`（pid の後ろの全部。実行ファイルのパス）の最後の `/` より後ろが `java` であること、で決める。その `token` は、この実行のものか、名前に同じ `token` を持つ作業ディレクトリの `lock.json` のものであること。(ii) の `pid` は、送る直前にもう一度、生きていて `procStart` が同じであること。どれかが成り立たなければ、何も送らない（`"python"`・`"java"`・空・形の違う目印では、シグナルを送る所まで届かない）。
   - **原則: コマンドラインの文字列が一致するというだけで、機械全体のプロセスから選んで止める道を、1 つも残さない。** 止めてよいのは、この命令が起こして記録したもの（pid・開始時刻・プロセスグループ）と、この実行だけの乱数の目印を持つ Android の JVM、消してよいのは、作業ディレクトリの中の物と、この命令が作ったシミュレーター（名前が `jsonui-verify-mutate-<pid>-<token>` の形に完全に一致するもの。自分の実行のものと、4 の「その pid が生きていないもの」）だけ。シミュレーターを消す関数も、消す直前に、その UDID の名前がこの形に一致し、自分の実行のものでなければ名前の中の pid が生きていないことを、もう一度確かめる。
   - **シミュレーターを止める・消す所は 1 つの関数にする**（`simctl shutdown`・`simctl delete` を呼ぶのは、作業ディレクトリの側のこの関数だけ。iOS のエンジンも、記録した UDID を消すときにここを通る）。この関数は、(1) UDID が `^[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}$` に完全に一致しなければ何もしない（`simctl` は UDID の所に `all`・`booted` を受け付ける。`simctl create` の出力をそのまま信じると、値が 1 つ誤っただけで利用者のシミュレーターを全部止める・消す）、(2) その場で一覧を取り直し、その UDID の名前が上の形で、自分の実行の名前に等しいか、名前の中の pid が生きていないときだけ実行する。`simctl create` が返した文字列も、(1) の形でなければ UDID として記録しない（そのときは名前で探す）。**作業ディレクトリのパスがコマンドラインにあることでは選ばない**（初版の次の版はそう書いていたが、`--keep-work` で残した作業ディレクトリのログを利用者が `tail -f` や `less` で見ていると、そのプロセスを止めてしまう。起こした覚えのあるものだけを止める）。(b) `simulators` の各 UDID について、名前が `jsonui-verify-mutate-<その pid>-<その token>` のままなら `xcrun simctl shutdown`・`xcrun simctl delete`。(c) ディレクトリを消す。
3. `lock.json` の無い（または 1 で信じなかった）作業ディレクトリ（名前が 1 の形のものだけ）で、名前の中の pid が生きておらず、作られてから 10 分以上たったものは消す。
4. `xcrun` があるときは、`xcrun simctl list devices -j` から名前が `^jsonui-verify-mutate-(\d+)-([0-9a-f]{6})$` に当たり、その pid が生きていないデバイスを消す（`test_tools/tests/_ios_simulators.py` の `abandoned` と同じ考え方。ほかの名前のデバイスには触れない）。
5. ツリーのロックを取る（上）。
6. 自分の作業ディレクトリを `os.mkdir`（既にあれば失敗）で作り、`lock.json` を書く。`simulators` はシミュレーターを作った直後に書き足す。

この掃除は `W` の下だけを見る。06 §16.2 の掃除は `<base>/_tmp/` の下だけを見るので、互いの作業ディレクトリに触れない。

**`W` として使えない場所**（`acquire` の最初に確かめ、当たれば何も作らず・消さずに「始められない」（終了コード 2、文: `JSONUI_TEST_VERIFY_WORK_DIR <path> cannot be used as the work directory (<理由>)`）: ファイルシステムの根／利用者のホーム／アプリのディレクトリか `cloneRoot` の中、またはそれらを含む場所（写しが自分自身を写し続ける。作業ファイルが利用者のツリーの中にできる）／`verify run` の `<base>`（06 §2.2）と同じ場所か、それを含む場所。理由は順に `the filesystem root`・`the home directory`・`inside the app or cloneRoot`・`the verify store`。

SIGINT・SIGTERM・SIGHUP は、06 §16.1 と同じ形（例外 `Interrupted` をメインスレッドで上げる）で `finally` の後始末（15.2）を通す。**後始末の間は 3 つのシグナルを保留にする**（`proc.hold_interrupts()`。無視ではなく保留で、後始末が終わってから戻すと、待っていたシグナルが届いて 128 + N で終わる）。保留にする範囲は、プラットフォームごとの `finally`（エンジンの `close()` と作業ディレクトリの `close()` の全体）と、次の短い区間: 作業ディレクトリの `os.mkdir` から `lock.json` を書き終えるまで／`xcrun simctl create` を起こしてから、返った UDID を `lock.json` の `simulators` に書き終えるまで。保留にしないと、後始末の途中で 2 回目の Ctrl-C が来たときに、シミュレーターの削除や写しの削除が途中で止まり、S2 が破れる。**`Interrupted` を上げるのは最初の 1 回だけにする**（保留の間に種類の違うシグナルが重なったときは、戻したときに Python が先に処理したもの = 番号の小さいシグナルが「最初」になる。届いた順ではない。変わるのは終了コードだけ）**。** 保留の間に種類の違うシグナルが 2 つ届く（Ctrl-C と、ターミナルを閉じた SIGHUP など）と、戻したときに 2 つ目のハンドラも動き、2 つ目の `Interrupted` が、1 つ目を受けた後の所から外へ抜ける（traceback、終了コード 1、`--json` の出力なし）。`proc` のハンドラは、1 度 `Interrupted` を上げたら、その後のシグナルでは何もしない（終了コードは最初のシグナルの 128 + N）。これは 06 の `verify run` が使う同じ `proc` にも効く（シミュレーターの終了を保留で待つ区間が同じ形）。`simctl create` が UDID を返す前に終わった（時間切れなど）ときは、後始末で、名前がこの実行の `jsonui-verify-mutate-<pid>-<token>` に等しいデバイスを一覧から探して消す。SIGKILL で消せなかった分は、次の実行の 2.〜4. が消す。

#### 7.2.3 一時コピー（Android・iOS）

`clone_tree(src: Path, dst: Path, exclude: list[str]) -> CloneStats`。`src` = `(app のディレクトリ / test.verify.mutate.cloneRoot)` の実パス（既定はアプリのディレクトリ）、`dst` = `<work>/clone/`。git の worktree は使わない（未コミットの編集と git が無視するビルド入力が入らず、`.git` にも書くため）。

除外リスト（名前で判定。どの深さでも）:

| 名前 | 扱い |
|---|---|
| `.git`（ディレクトリでもファイルでも） | 写さない |
| `.gradle`、`.kotlin`、`.idea`、`xcuserdata`、`DerivedData`、`.build`、末尾が `.xcresult` | 写さない |
| `build` | 同じディレクトリに `build.gradle`・`build.gradle.kts`・`settings.gradle`・`settings.gradle.kts` のどれかがあるときだけ写さない |
| `node_modules` | 元の絶対パスへのシンボリックリンクを置く |
| `test.verify.mutate.cloneExclude` の各項目 | 名前、または `src` からの相対パスに一致したら写さない |

手順:

1. `os.scandir` で `src` を上から歩く。除外に当たる項目は上の扱い。
2. ディレクトリは `os.mkdir` して中へ進む。シンボリックリンクは、**行き先の実パスが `src` の中にあるときは、写しの中の対応する場所を指す相対のリンクに作り直す**（絶対パスのリンクをそのまま写すと、写しの中のビルドが元のツリーのファイルを読み書きする）。行き先が `src` の外のものは、**行き先の実パス（絶対パス）を指すリンク**として作る（共有の SDK へのリンクなど。`../shared` のような相対の文字列のまま写すと、写しの場所から数えた別の場所を指してしまう。その先には書かない前提で、下の「書く前の確かめ」が守る）。行き先の無いリンク（切れたリンク）は、文字列のまま作る。
3. 通常のファイルは `clonefile(2)`（`cp -c` と同じ APFS のクローン。`ctypes.CDLL(None).clonefile(src, dst, 0)`）で写す。シンボル `clonefile` が無いとき（`AttributeError`。macOS でない機械）は、最初から全部を `shutil.copy2` で写す。`ENOTSUP`・`EXDEV`（APFS でない・別のボリューム）のときは、そのファイル以降を `shutil.copy2` に切り替える。`shutil.copy2` で写した分は `CloneStats.copied_bytes` に足す。
4. ファイルが 300,000 個を超えたら中止して `clone-failed`（文: `the copy would hold more than 300000 files — add test.verify.mutate.cloneExclude`）。
5. 作業の根のボリュームの空き（`shutil.disk_usage(W).free`）が、`copied_bytes > 0` のとき `copied_bytes + 15 GB` 未満、そうでなければ 15 GB 未満なら `clone-failed`（文: `less than <必要な GB> GB free at <W> (<空きの GB> GB) — the copy and its build need room`。GB は 10^9 バイト、小数 1 桁）。

git ignore されたビルド入力（Android の `local.properties`・フレーバーごとの設定 JSON・`assets` の下の生成物、iOS のアセットカタログの中身）は、除外リストに無いので写る。

**書く前の確かめ。** 写しの中のファイルに書く前（スイッチ付きのソース、行のマーク、制御ファイル）に、`os.path.realpath(書く先)` が `os.path.realpath(<work>/clone)` の下にあることを確かめる。外に出るとき（リンクをたどって元のツリーや `node_modules` に出る）は書かず、その組を `failed: unsupported-config`（文: `<path> resolves outside the copy (<実パス>) — it is reached through a link`）にする。

**限界（README にも書く）。** `node_modules` は元へのリンクなので、Android・iOS のビルドが `node_modules` の中のモジュールをビルドして、その中に成果物を書く構成（`node_modules/<pkg>/android` を Gradle のモジュールとして取り込む形）は対象外。この構成では `verify mutate` を使わない（S1 を保証できない）。`settings.gradle`・`settings.gradle.kts` に `node_modules` の文字列があるときは、Android の組を `failed: unsupported-config`（文: `the Gradle build includes modules under node_modules — verify mutate cannot run it without writing there`）にする。

#### 7.2.4 一時コピーの中身の確認と、パスの対応

記録のパス `p`（`inputs.files[].path`。`../` で始まってよい）の元のファイルは `A(p) = os.path.normpath(store.repo_root / p)`。一時コピーの中の対応するファイルは、`A(p)` が `src`（7.2.3）の下にあるとき `<work>/clone/` + `os.path.relpath(A(p), src)`、無いときは「一時コピーの外」。ネイティブのコマンドの `cwd` も同じ式で写す（`cfg.cwd` → 一時コピーの中）。`cfg.cwd` が `src` の外なら、その組は `failed: unsupported-config`（文: `test.verify.<platform>.cwd <path> is outside test.verify.mutate.cloneRoot (<src>) — widen cloneRoot`）。**設定のほかのパスも同じ式で写す**: Android の `resultsDir`、iOS の `project`・`workspace`（どれも `cfg.cwd` からの相対か、絶対パス）。`os.path.normpath(cfg.cwd / 値)`（絶対パスならその値）を `A` として写し、`src` の外なら同じく `failed: unsupported-config`（文: `test.verify.<platform>.<key> <path> is outside test.verify.mutate.cloneRoot (<src>) — widen cloneRoot`）。`Path(写しの cwd) / 値` と書いてはいけない（値が絶対パスだと、写しの側が捨てられて元のパスになり、元のツリーの結果ファイルを消したり、元のプロジェクトをビルドしたりする）。**比べるのは実パス**: `A` は、存在する所までを `os.path.realpath` にしてから `src`（実パス）と比べる（絶対パスの値が `/tmp`・`/var` のようなリンクの下を通っていると、実パスにしないと `src` の外と誤って断る）。**写した後も確かめる**: 写しの中の対応するパスの実パス（存在する所まで）が `<work>/clone` の実パスの下に無ければ（途中のディレクトリが、ツリーの外を指すリンク）、`failed: unsupported-config`（7.2.3 の「書く前の確かめ」の文）。結果のファイルを消す前（Android の `TEST-*.xml`）にも、消す相手の実パスが写しの下にあることを確かめる。

1. `run.inputs.files` のうち一時コピーの中にあるものは、**一時コピーの中のファイル**の sha256 を計算して記録と比べる（前提の確認とコピーの間に編集された場合を捕まえる）。
2. 一時コピーの外のものは、元のツリーで、準備の直後と、`mutation.json` を書く直前の 2 回確かめる。
3. スイッチを入れるファイル（その組のミュータントがあるファイル）が一時コピーの外にあれば、その組は `failed: unsupported-config`（文: `<path> is outside test.verify.mutate.cloneRoot (<src>) — widen cloneRoot`）。利用者のツリーには書かない。
4. 1 か 2 で 1 つでも違えば、その組は `skipped: inputs-changed`（記録も状態ファイルも書かない。終了コード 3）。

web（一時コピーを使わない）は、`run.inputs.files` の全部を元のツリーで、準備の直後と `mutation.json` を書く直前の 2 回確かめる（違えば同じく `inputs-changed`）。

スイッチ付きのソース（5.7）と行のマーク（6.5）は、1 の確認の後で一時コピーの中のファイルに上書きする。

組ごとの準備の失敗（リンクで写しの外に出る、入力が変わっていた）で一部の組を外して準備し直すとき、番号 `k` と、外した組だけの箇所のスイッチは、そのまま残す（振り直さない。外した組のミュータントは有効にしないので、残った組の結果には効かない。振り直すと、同じ実行の中で番号の対応が 2 通りになる）。

### 7.3 web

プロジェクトには何も書かない。プロジェクトの外に置いた設定で、スイッチ付きのソースを読み込み時に差し替える。1 回の vitest プロセスで有効にするミュータントは 1 つ。

#### 7.3.1 作業ディレクトリの中身

```
<work>/web/node_modules/              空のディレクトリ（設定の読み込みの一時ファイルをここに落とすため。下の注）
<work>/web/vitest.mutate.config.mjs   設定
<work>/web/map.json                   { "<元のファイルの実パス>": "<work>/web/src/<i>.ts" }
<work>/web/src/<i>.ts                 スイッチ付きのソース（5.7）
<work>/web/helper.mjs                 6.2 の本文
<work>/web/vite-cache/                cacheDir
<work>/web/out/<i>.json               vitest の JSON reporter の出力
```

- `map.json` のキーは `os.path.realpath(A(p))`（7.2.4）。vite のモジュール ID は実パスなので、シンボリックリンク越しのパス（macOS の一時ディレクトリは、シンボリックリンクを通った先が実パスになる）でキーを作ると、元のソースが読まれ、どのスイッチにも到達しない。8 章の 6 の確かめがこれを捕まえる。
- 注: 設定ファイルはバンドルされて一時ファイルに書かれ、その場所は「設定ファイルのディレクトリから上へたどって最初に見つかる `node_modules`」の下の `.vite-temp/`、無ければ設定ファイルの隣になる。上位に利用者の `node_modules` があるとそこへ書かれるので、空の `node_modules` を同じディレクトリに置く。

#### 7.3.2 設定ファイル（書く内容）

`<CWD>` は `os.path.realpath(cfg.cwd)`。`<BASE>` は、`<CWD>` にある `vitest.config.ts`・`.mts`・`.cts`・`.js`・`.mjs`・`.cjs`、次に `vite.config.` の同じ 6 つの順で最初に見つかったものの絶対パス（vitest 自身の探し方と同じ順）。1 つも無ければ `import base` の行を出さず、`const base = {};` とする。

```js
import base from "<BASE>";
import { readFileSync } from "node:fs";

const MAP = JSON.parse(readFileSync("<work>/web/map.json", "utf8"));
const HELPER = "\0jui-mutant";
const baseConfig = typeof base === "function"
  ? await base({ command: "serve", mode: "test", isSsrBuild: false, isPreview: false })
  : await base;

const plugin = {
  name: "jui-verify-mutate",
  enforce: "pre",
  resolveId: { order: "pre", handler(id) { return id === "virtual:jui-mutant" ? HELPER : null; } },
  load: { order: "pre", handler(id) {
    if (id === HELPER) return readFileSync("<work>/web/helper.mjs", "utf8");
    const served = MAP[id.split("?")[0]];
    return served ? readFileSync(served, "utf8") : null;
  } },
};

export default {
  ...baseConfig,
  root: "<CWD>",
  cacheDir: "<work>/web/vite-cache",
  plugins: [plugin, ...(baseConfig.plugins ?? [])],
  test: {
    ...(baseConfig.test ?? {}),
    watch: false,
    setupFiles: [...[baseConfig.test?.setupFiles ?? []].flat(), "<work>/web/row.setup.mjs"],
    sequence: { ...(baseConfig.test?.sequence ?? {}), concurrent: false },
    coverage: { ...(baseConfig.test?.coverage ?? {}), enabled: false },
    experimental: { ...(baseConfig.test?.experimental ?? {}), fsModuleCache: false },
  },
};
```

- `resolveId`・`load` は `{ order: "pre", handler }` の形で書く。`enforce: "pre"` だけでは、利用者のプラグインが `load: { order: "pre", … }` で同じファイルを返すと、そちらが先に呼ばれて元のソースが使われる。それでも元のソースが読み込まれたときは、8 章の 6（スイッチ付きのソースが読み込まれていない）で止まる。
- 元の設定は絶対パスの import で取り込む。設定のバンドルは、絶対パスの import をバンドルに含め、元の設定の中の `vitest/config` などの import はその設定ファイルの場所から解決し、`__dirname` も元の場所のままにする。だから別名（`@` → `src`）や `include` は元のまま働く。
- `cacheDir` を外へ向けるのは、既定では結果のキャッシュが `<root>/node_modules/.vite/vitest/<hash>/results.json` に書かれるため。
- `fsModuleCache` を切るのは、有効だと変換結果が `<root>/node_modules/.experimental-vitest-cache` に書かれるため。
- 元の設定が `test.projects`（複数のプロジェクト）を持つときは対応しない。その組は `failed: unsupported-config`（文: `the vitest config declares test.projects — verify mutate runs single-project configs only`）。

#### 7.3.3 1 回の実行

前提の確認は 06 §6.3 の 1・2 と同じ（`node` が PATH にあること、`cwd` から親へたどって最初の `node_modules/vitest/package.json` の `bin` を入口にすること。だめなら `failed: tool-missing`、文は 06 のもの）。`npx` は使わない（起動が遅く、無いときにネットワークへ出るため）。

`argv`（`cwd` は `<CWD>`）:

```
node <vitest の入口> run <テストのファイル…>
     --root <CWD> --config <work>/web/vitest.mutate.config.mjs
     --reporter=json --outputFile=<work>/web/out/<i>.json
     --coverage.enabled=false
     [-t <名前のパターン>]
     <test.verify.web.vitestArgs …>
```

- `<テストのファイル…>`: 選んだ `TestRef.file` の元のファイル（7.2.4 の `A(p)`）を `<CWD>` からの相対パスにして、重複なく並べる。
- `-t` のパターン: 選んだテストごとに `js_regex_escape(" ".join(titles))`（`\ ^ $ . * + ? ( ) [ ] { } |` の各文字の前に `\` を置く。Python の `re.escape` は使わない）を作り、`^(?:` + `|` でつないだもの + `)$`。vitest は `-t` を、祖先の describe の題とテストの題を空白 1 つでつないだ名前に当てる。`$` で止めるので、also の写し（題が元の行の題で始まる）に誤って当たらない。パターンが 100,000 文字を超えるときは、テストを半分に分けて 2 回実行する。ベースラインは `-t` を付けない（ファイルの全テストを実行し、8 章の対象の外の結果は捨てる）。
- 環境変数: `JUI_MUTANT=<k>`、`JUI_MUTANT_REACH=<work>/reach/<i>.tsv`（到達を取るときだけ）、`CI=1`（新しいスナップショットを書かせない）、`TMPDIR=<work>/tmp/`。
- 結果は `<work>/web/out/<i>.json` を 06 §7.1 の web の読み取りで読み、`RawResult` を `(realpath(file), titles)` で `TestRef` に引き当てる。`Verdict` は `passed` → `passed`、`failed` → 9.2 の規則で `failed` か `timeout`、`skipped` と無し → `none`。
- `process` の決め方: `NativeResult.timed_out` → `timeout`。JSON が無い・読めない → `crash`（全テスト `none`）。JSON の `testResults[]` に、`status == "failed"` で `assertionResults` が空のファイルがあり、そのファイルがある → `build_error`（そのファイルのテストは全部 `none`）。エラーの位置は 7.6 の「web のパス」の読み方で `message` から取る（スイッチを入れたファイルの実パスを 1 つずつ探す。どれにも当たらなければ `path` の無いエラーで、7.6 の「スイッチを入れたファイルでないエラー」として `build-failed` になる）。それ以外 → `ok`。

#### 7.3.4 要試作 W

- **問い**: プロジェクトの外の設定だけで、(a) 元の設定を取り込んで起動でき、(b) `load` がスイッチ付きのソースを返し（モジュールの変換キャッシュに元のソースが残らない）、(c) `-t` で行を選べ、(d) `currentTestName` で到達をテストごとに分けられ、(e) プロジェクトのディレクトリが 1 バイトも変わらないか。(f) vitest のテストごとの時間切れが、JSON の `failureMessages[0]` の先頭 `Error: Test timed out in ` で見分けられるか（9.2）。
- **試し方**: 2 か所で行う。どちらも元のディレクトリでは実行しない。
  1. 09 §2 の `verify-app` の写しを一時ディレクトリの使い捨ての git リポジトリに置き（`web/node_modules` は固定した vitest（`test_tools/tests/fixtures/vitest-pin`）へのリンク。06 §19.4 と同じ）、`verify run register --platform web` で `run.json` を作る。ツリーのハッシュ（15.1 の `tree_digest`）を取る → ベースライン（`JUI_MUTANT=0`、到達あり）→ `onSubmit` の `if (this.data.isSubmitting) return;` の `guard_off` を有効にして行 3 と行 4 だけを実行 → `this.data.emailError = "@register_email_required";` の `field_drop` を有効にして行 1 だけを実行 → 行 3 のテストの中で `await new Promise(() => {})` に止まるように書き換えた写しで行 3 だけを実行（(f) のため。この写しは別の一時ディレクトリに作る）→ ツリーのハッシュを取り直す。
  2. 手元の実プロジェクトの 1 画面（設定の形が実物であることを確かめるため）を、7.2.3 の `clone_tree` で一時ディレクトリに写し、写しの中で同じ順に行う（記録には書かない）。ミュータントと行は、ベースラインの到達から選ぶ: 正の数の到達を持つテスト `t` を 1 つ選び、`k` = `t` の到達の正の数の最小値。
- **合格**:
  1. 実行のたびに JSON の出力があり、ベースラインは全テスト `passed`。
  2. verify-app: 2 回目は行 3・行 4 とも `passed`（行 3 は「テストが効いていない」行、行 4 は `isSubmitting` が偽なので変わらない）、3 回目は行 1 が `failed`。実プロジェクト: `k` を有効にした `t` の結果が JSON にある（`passed`・`failed` は問わない）。
  3. 2 回目以降の JSON で、選ばなかったテストはすべて `skipped`。
  4. verify-app: 到達の記録に `register.onSubmit > branch 3: …` のマークの行があり、その正の数の集合が `onSubmit` の最初の 3 つの条件の 6 つの `k` に等しく、負の数に `onSubmit` と `constructor` の入口が含まれる。実プロジェクト: どのテストのマークの行にも負の数が 1 つ以上ある。
  5. 前後のツリーのハッシュが等しい（`node_modules/.vite`、`.vite-temp`、`.vitest-attachments` が増えていないことを含む）。
  6. (f): 止まる行の `failureMessages[0]` が `Error: Test timed out in ` で始まる。
  7. ベースラインの所要時間と、プロセスの起動からテスト開始までの時間を記録する（16 章の仮の値を置き換える）。
- **合格のとき**: 7.3 のとおり実装する。
- **不合格のとき（代替: 一時コピー）**: web の作業ディレクトリを 7.2.3 の `clone_tree` で `<work>/clone/` に写す。ただし `node_modules` は 1 本のリンクにせず、実ディレクトリ `<clone>/node_modules/` を作って、元の `node_modules` の直下の項目ごとにシンボリックリンクを置く（`.vite` が一時コピーの側にできるようにする）。スイッチ付きのソースを一時コピーの中の対象ファイルに上書きする（仮想モジュールの代わりに、6.2 の本文を `<clone>/__jui_mutant.mjs` として置き、各ファイルの末尾の import をそこへの相対パスにする）。実行は `--root <clone>`、`--config` なし、ほかは 7.3.3 と同じ。7.2.4 の確認を一時コピーとして行う。(b)(c)(d)(f) のどれかだけが不合格のときは、その項目だけを代替にする: (b) → この代替の全体、(c) → ファイル単位で実行して結果から選んだテストだけを読む、(d) → 到達を「不明」として扱う（10.2）、(f) → テストごとの時間切れを `failed` として扱い、そのことを L2 の報告に書く。
- **結果（2026-12-03、verify-app の側。vitest 4.1.11）**: (a)〜(e) は合格。(f) は、決めておいた文では不合格: 止まる行の `failureMessages[0]` は `Error: Test timed out in ` ではなく `Error: STACK_TRACE_ERROR` で始まった。上の「(f) → `failed` として扱う」は**採らない**: 時間切れを失敗にすると、ミュータントのせいで固まっただけのテストが「検出した」ことになり、web だけ検証済みが増える（Android・iOS は時間切れを検出に数えない）。代わりに、9.2 の見分け方に `Error: STACK_TRACE_ERROR` と `Error: Hook timed out in ` を足した（理由は 9.2）。測った時間: `verify run` 1.0 秒、ベースライン 0.7 秒、ミュータント 1 つ約 0.5 秒、固まる行 67.5 秒、`register` の `verify mutate` 全体で約 184 秒。**実プロジェクトの半分**は未実施（指定された見本のアプリの web の側に `package.json`・`node_modules`・vitest・`test.verify` が無く、導入にネットワークが要る）。受け取りの段で設計者が依頼者に聞いたうえで行う。

### 7.4 Android

一時コピーの中で、全ミュータントをスイッチの後ろに入れて 1 回だけコンパイルし、ミュータントごとにテストのタスクを実行する。

#### 7.4.1 準備

1. 06 §6.4 の 1 で `gradlew` を確かめる（一時コピーの中の `cfg.cwd` で）。7.2.3 の一時コピーを作り、7.2.4 の確認をする。以下 `<G>` = 一時コピーの中の `cfg.cwd`（`gradlew` のあるディレクトリ）。
2. 対象のファイル（`.kt`）にスイッチ付きのソースを上書きし、テストのファイルに行のマークを入れる（6.5）。
3. Gradle の引数の共通部分 `G` を作る:

   ```
   <G>/gradlew --no-daemon --offline --no-watch-fs --no-build-cache
       -Dorg.gradle.jvmargs=<J>
       -Pkotlin.compiler.execution.strategy=in-process
       <test.verify.android.gradleArgs から "--no-daemon" と "--daemon" を除いたもの>
   ```

   - `--no-daemon`: 一時コピーの中のビルドは、実行ごとに使い捨ての JVM で行う（10 章の Q26）。Gradle は `org.gradle.jvmargs` が自分の JVM と合わないので、単発のビルド用の JVM を 1 つ起こし、終わると止める。`gradleArgs` に `--daemon` があれば外し、標準エラーに `verify mutate: [android] --daemon in test.verify.android.gradleArgs is ignored in the copy` を 1 度出す。
   - `<J>` = `<G>/gradle.properties`（一時コピーの中の、プロジェクトのファイルだけを読む。利用者のホームの `gradle.properties` は読まない）の `org.gradle.jvmargs` の値から `-Xmx…` を除いたもの + ` -Xmx<M> -Djui.verify.mutate.run=<token>`。`<M>` は、同じファイルの `org.gradle.jvmargs` と `kotlin.daemon.jvmargs` にある `-Xmx` の大きいほう（どちらにも無ければ `2g`）。プロジェクトのほかの JVM の引数（`-XX:MaxMetaspaceSize` など）はそのまま残る。
   - `--no-build-cache`: 06 §6.4 と同じ理由。どのミュータントが有効か（制御ファイル）はタスクの入力ではないので、プロジェクトが `org.gradle.caching=true` だと、同じ `--tests` の 2 回目の実行が、前のミュータントの結果の XML をキャッシュから戻すことがある（`--rerun` の無い古い Gradle で起きる）。戻った XML は新しい時刻を持つので見分けられず、前のミュータントの失敗が次のミュータントの失敗として記録される。利用者の `~/.gradle` のビルドキャッシュにも書かない。
   - JVM の引数のマーク `-Djui.verify.mutate.run=<token>` は、強制終了の後に残ったビルド用の JVM を次の実行が見つけるため（7.2.2 の 2）。
   - Kotlin のコンパイルを Gradle のプロセスの中で行わせ、別の Kotlin のデーモンを起こさない。
   - `--offline`: ネットワークに出ない。
   - `gradlew --stop` は使わない（利用者のデーモンも止めてしまう）。
4. 制御ファイルを `0` と空行で書く。
5. 環境変数: `GIT_CEILING_DIRECTORIES=<work>`（ビルドスクリプトが git を呼んでも外のリポジトリを見つけない）、`TMPDIR=<work>/tmp/`。`cwd` は `<G>`。
6. コンパイル: `G + ["<projectPath>:compile<Variant>UnitTestKotlin"]`（`<projectPath>`・`<Variant>` は 06 §3.1 で `task` から決まる値。例 `:app:compileDevDebugUnitTestKotlin`。本体と単体テストの両方のソースをコンパイルする）。制限時間 2,700 秒。コンパイルエラーは 7.6。時間切れ・ほかの失敗は、その準備に入る組すべてを `failed: build-failed`（文: `the build of the copy failed (exit <n>): <標準エラーの最後のエラーの行>`）。この時間は全体の予算に入れ、組の予算には入れない（13 章）。

#### 7.4.2 1 回の実行

1. 制御ファイルを書く（1 行目 `k`、2 行目は到達を取るときだけ `<work>/reach/<i>.tsv`）。
2. 一時コピーの中のテスト結果のディレクトリ（`resultsDir` を 7.2.4 の式で写したもの）から、選んだクラスの `TEST-<クラスの完全名>.xml` を消す。
3. `argv` = `G` + `[<task>, "--rerun"]` + 選んだテストごとに `["--tests", "<クラスの完全名>.<テスト関数の名前>"]`。ベースラインは、クラスごとに `["--tests", "<クラスの完全名>"]`（クラスの全テストを実行し、8 章の対象の外の結果は捨てる）。標準エラーに `Unknown command-line option '--rerun'` があれば、06 §6.4 と同じく `--rerun` を外してもう 1 度だけ実行する。
   - 分岐テストの関数の名前は空白を含む（`onSubmit branch 3`、`onSubmit branch 5 also 429`）。argv の 1 要素として渡すので引用は要らない（06 §20 の A1 で確かめる）。
4. 06 §7.1 の Android の読み取りで XML を読む。今回の XML であることは 06 §6.4 の規則で確かめる（ファイルの更新時刻が「コマンドを起動した時刻 − 2 秒」以降。満たさないクラスは「結果なし」）。
5. `process` の決め方: 時間切れ → `timeout`。標準出力・標準エラーのファイルにコンパイルエラーの行（7.6）がある → `build_error`。選んだクラスの XML が 1 つも無い → `crash`。それ以外 → `ok`（テストの失敗による 0 以外の終了コードは `ok`）。
6. 時間切れのとき、`run_native` がプロセスグループ（`gradlew` の JVM、ビルド用の JVM、テストを実行する JVM）を止める。続けて 7.4.3 のマークによる掃除を 1 度行う（グループの外へ逃げたものがあっても残さない）。

#### 7.4.3 後始末

`capture(["ps", "-axo", "pid=,command="])` から、コマンドラインに `-Djui.verify.mutate.run=<token>` を含むプロセスをすべて探し、SIGTERM、10 秒後に残っていれば SIGKILL。その後で作業ディレクトリを消す。

#### 7.4.4 要試作 A

- **問い**: (A1) スイッチ付きの Kotlin が、警告をエラーにする設定のプロジェクトでコンパイルでき、Robolectric のテストから制御ファイルが読めるか。(A2) `--tests '<クラス>.<空白を含む名前>'` がそのテスト 1 つだけを選び、`--rerun` が毎回テストを再実行させ、コンパイルのタスクは準備の後 UP-TO-DATE になるか。(A3) `--no-daemon` で、実行のたびにビルド用の JVM が 1 つだけ起きて終わりに消え、時間切れのときはプロセスグループを止めるだけで残らず、その間に利用者のデーモンの PID が変わらず、Kotlin のデーモンが新しく起きないか。(A4) 除外リスト方式の一時コピーが `--offline` でビルドできるか。(A5) JUnit の時間切れが XML の失敗の文の `org.junit.runners.model.TestTimedOutException` で見分けられるか。初回のビルドと 1 回の実行にかかる時間はどれだけか。
- **試し方**: 17.4 の verify-app の Android（ツールチェーン側の実行できる部品を足したもの）と、手元の実プロジェクト 1 つ（1 画面。7.2.3 の一時コピーの中だけで行うので、元のツリーには書かない）で行う。ネットワークは 06 §20 の P1 と同じく、到達できないプロキシを指して切る（環境変数 `http_proxy`・`https_proxy`・`HTTP_PROXY`・`HTTPS_PROXY`・`ALL_PROXY` を `http://127.0.0.1:9` に、`G` に `-Dhttp.proxyHost=127.0.0.1 -Dhttp.proxyPort=9 -Dhttps.proxyHost=127.0.0.1 -Dhttps.proxyPort=9` を足す）。手順: 実行前に `ps` で Gradle・Kotlin のデーモンの PID を控える → 準備 → ベースライン（時間を測る）→ `--tests` に 1 つだけを渡した実行を、制御ファイルを 0 → `k` → 0 と変えて 3 回（時間を測る）→ 制限時間 5 秒で 1 回実行して時間切れにする → 後始末 → `ps` と元のツリーのハッシュを取り直す。テストと `k` は、verify-app では `onSubmit` の行 1 と `this.data.emailError = …` に当たる書き込みの `field_drop`、実プロジェクトでは 7.3.4 の 2 と同じ選び方（ベースラインの到達から）。(A5) は、テストに `@Test(timeout = 100)` と止まる本体を持つ 1 本を足した verify-app の写しで確かめる。
- **合格**: (A1) ベースラインが全テスト `passed`。(A2) 3 回とも XML の `testcase` がちょうど 1 つ。verify-app では結果が `passed`・`failed`・`passed`。実プロジェクトでは 1 回目と 3 回目が `passed`。2 回目・3 回目の出力でコンパイルのタスクが実行されていない。(A3) 実行中、マークを含む JVM がちょうど 1 つ、実行の後と後始末の後は 0（時間切れの後も 0）。控えた PID はすべて残っている。Kotlin のデーモンの PID の集合が前後で同じ。(A4) `--offline` のビルドが成功。元のツリーのハッシュが前後で等しい。(A5) 失敗の文に `org.junit.runners.model.TestTimedOutException` がある。時間を記録する。
- **合格のとき**: 7.4 のとおり実装する。
- **不合格のとき**:
  - A1（スイッチが成り立たない）→ **代替: 1 ミュータント 1 ビルド**。同じ一時コピーの中で、ミュータントごとに `render_plain` のソースを対象ファイルに書き、テストのタスクを実行し（差分コンパイルが走る）、元の文字列に戻す。スイッチ・制御ファイル・入口のマークは使わない。到達は取れないので全テスト「不明」（10.2）、`no_coverage` は出ない。コンパイルエラーはそのミュータントだけを `build_error` にする。12.2 の単位ごとの引き継ぎは行わない（入口のマークが無いため）。1 回の実行に差分コンパイルの時間が加わる（16 章）。
  - A1 のうち制御ファイルだけが読めない → 制御を環境変数 `JUI_MUTANT`・`JUI_MUTANT_REACH` に替え（`System.getenv`）、テストの JVM に届くことを同じ手順で確かめる。届かなければ上の代替。
  - A2（名前で選べない）→ 06 §20 の A1 の不合格のときと同じ順で、メソッド名の前方一致、だめならクラス単位で実行し、XML から選んだテストだけを読む。1 回の実行がクラスの全行の時間になる。
  - A3（時間切れの後に JVM が残る）→ 7.4.2 の 6 のマークによる掃除を、時間切れのときだけでなく毎回の実行の後に行う。それでも残るなら実装を止め、設計者に報告する（`gradlew --stop` は使わない）。
  - A4（オフラインでビルドできない）→ 足りないファイルを `test.verify.mutate.cloneRoot`・`cloneExclude` で調整して再試行する。依存の取得が要るときは、その組を `failed: build-failed`（文に不足を出す）にする。ネットワークには出ない。
  - A5（見分けられない）→ JUnit の時間切れは `failed` として扱い、そのことを L2 の報告に書く。
- **結果（2026-12-03、verify-app の側）**: A1〜A5 とも合格。ミュータントは `onSubmit` の `data.emailError = …` の `field_drop` 1 つと入口のマーク 2 つを 5.7 の形で手で書いた（ミュータターができる前のため）。A1: 警告をエラーにする設定でスイッチ付きのソースがコンパイルでき、ベースラインは全部 `passed`、制御ファイルが読めて到達の記録も書けた。A2: 0 → 1 → 0 の 3 回とも `testcase` は 1 つで、`passed`・`failed`・`passed`。2 回目・3 回目はコンパイルのタスクが `UP-TO-DATE`。A3: マークの付いた JVM は実行中に最大 1 つ、終わった後は 0。5 秒の制限時間で時間切れにした後も、プロセスグループを止めるだけで残らなかった。元からいた Gradle のデーモンは残り、新しいデーモンは 0、Kotlin のデーモンの集合は前後で同じ。A4: `--offline` のビルドが通り、元の木のハッシュは前後で同じ。A5: 失敗の文に `org.junit.runners.model.TestTimedOutException` があり、時間切れと判定できた。時間: 準備（コンパイル）16.6 秒、ベースライン（クラス全体）20.5 秒、1 テストの実行 8.9〜9.5 秒。**実プロジェクトの半分**は、ライブラリの側のテスト用のアプリ（オーケストレーターが指定する）で行う。合うものが無ければ未実施として L2 の報告に書き、受け取りの段で設計者が行う（利用者のアプリは、写しであっても実装者の側では使わない。10 章の 4 節）。7.3.4（web）と 7.5.4（iOS）の実プロジェクトの半分も同じ扱い。

### 7.5 iOS

#### 7.5.1 準備

1. 06 §6.5 の 1 で `xcodebuild`・`xcrun` を確かめる。7.2.3 の一時コピーを作り、7.2.4 の確認をする。対象のファイル（`.swift`）にスイッチ付きのソースを上書きし、テストのファイルに行のマークを入れる。以下 `<C>` = 一時コピーの中の `cfg.cwd`。
2. シミュレーターを 1 つ作る。元にする機器は 06 §15.1 の 1〜4 で決める（`JSONUI_TEST_VERIFY_IOS_UDID`、`destination.udid`、`destination.name` の順。決まらなければ、その文で `failed: tool-missing`）。その機器の `deviceTypeIdentifier` と、それが載っているランタイムのキーを `xcrun simctl list devices -j` から読み、`capture(["xcrun", "simctl", "create", "jsonui-verify-mutate-<pid>-<token>", <デバイスタイプ>, <ランタイム>], timeout_sec=120)` で作る。UDID を `lock.json` の `simulators` に書き足す。`capture(["xcrun", "simctl", "bootstatus", <UDID>, "-b"], timeout_sec=300)` で起動を待つ。どちらかが失敗したら `failed: tool-missing`（文 `could not create a simulator: <標準エラーの 1 行目>`）。利用者のシミュレーターは使わない・起動しない。
3. ビルド（1 回だけ。制限時間 2,700 秒）:

   ```
   xcodebuild build-for-testing
       [-project <C>/<project> | -workspace <C>/<workspace>]     （どちらも無ければこの行なし: Swift パッケージ）
       -scheme <scheme>
       -destination platform=iOS Simulator,id=<UDID>
       -derivedDataPath <work>/ios/DerivedData
       -only-testing:<testTarget>
       COMPILER_INDEX_STORE_ENABLE=NO
       <パッケージの解決の引数（下）>
       <test.verify.ios.xcodebuildArgs …>
   ```

   `cwd` は `<C>`。環境変数は 7.4.1 の 5 と同じ。コンパイルエラーは 7.6。時間切れ・ほかの失敗は `failed: build-failed`（文: `the build of the copy failed (exit <n>): <標準出力・標準エラーの最後の error: の行>`）。`-only-testing` は UI テストのターゲットをビルドしないために付ける（`build-for-testing` が受け付けることは要試作 I4 で確かめ、受け付けなければ外す）。

   **パッケージの解決の引数**（ネットワークに出ないため）: 06 §20 の P1 が合格して決めた引数 `-clonedSourcePackagesDirPath <clonedPackagesDir>` をそのまま使う（`<clonedPackagesDir>` は `test.verify.ios.clonedPackagesDir`、無ければ `<base>/<store key>/_ios-packages`。06 §6.5。`-disableAutomaticPackageResolution` と `-skipPackageUpdates` は付けない）。`verify mutate` はこの場所を読むだけで、作らない・消さない。その場所が無い・空のときは、ネットワークに取りに行かせずに `failed: build-failed` にする（文: ``no resolved packages at <path> — run `jsonui-test verify run <screen> --platform ios` first``。`verify mutate` は `verify run` の記録が最新であることを前提にするので、ふつうは `verify run` がこの場所を埋めている）。
4. `<work>/ios/DerivedData/Build/Products/*.xctestrun` がちょうど 1 つあることを確かめる（無い・複数なら `failed: build-failed`、文: `expected one .xctestrun in <dir>, found <n>`）。

#### 7.5.2 1 回の実行

1. 制御ファイルを書く。
2. `argv`:

   ```
   xcodebuild test-without-building
       -xctestrun <上の .xctestrun>
       -destination platform=iOS Simulator,id=<UDID>
       -parallel-testing-enabled NO
       -test-timeouts-enabled YES
       -default-test-execution-time-allowance <A> -maximum-test-execution-time-allowance <A>
       -resultBundlePath <work>/ios/results/<i>.xcresult
       -only-testing:<testTarget>/<クラス>/<テスト関数の名前>   （選んだテストごとに 1 つ）
   ```

   ベースラインは、クラスごとに `-only-testing:<testTarget>/<クラス>`（クラスの全テストを実行し、8 章の対象の外の結果は捨てる）。`<A>` は 9.1 の 1 テストの制限時間（秒）。ベースラインでは 120。
3. 06 §7.1 の iOS の読み取りで結果バンドルを読む。`Passed`・`Expected Failure` → `passed`、`Failed` → 9.2 の規則で `failed` か `timeout`、それ以外・無し → `none`。読み終えた `.xcresult` はすぐ消す（ディスクを食うため）。
4. `process`: 時間切れ → `timeout`。結果バンドルが無い・読めない → `crash`。それ以外 → `ok`。
5. 時間切れのとき、`.xctestrun` に `TestHostBundleIdentifier` があれば `capture(["xcrun", "simctl", "terminate", <UDID>, <その値>])` を 1 回呼ぶ（失敗は無視）。無いとき（Swift パッケージのテスト）は呼ばない。

#### 7.5.3 後始末

`xcrun simctl shutdown <UDID>` → `xcrun simctl delete <UDID>`（どちらも `capture`、失敗は無視）→ 作業ディレクトリを消す（DerivedData と結果バンドルは作業ディレクトリの中にある）。

#### 7.5.4 要試作 I

- **問い**: (I1) スイッチ付きの Swift（5.7 の全部の形と 6.4 の本文）が、Swift 6・既定の隔離 MainActor のターゲットで型検査を通るか。特に `case` パターンの中の `pick(…)`、ファイルの末尾の `import Foundation`、`Task { }` の中の `alt(…)`。(I2) アプリをホストにした単体テストと Swift パッケージのテストの両方で、テストのプロセスからホストの制御ファイルが読め、到達の記録に書け、テストが書いた `UserDefaults` のマークをスイッチが読めるか。(I3) 一時コピーと新しい DerivedData で、7.5.1 の 3 のパッケージの解決の引数だけで、パッケージの取得なしに `build-for-testing` が通るか。(I4) `build-for-testing` が `-only-testing:<ターゲット>` を受け付けるか。実行のたびに作るシミュレーターで `test-without-building -xctestrun … -only-testing:<ターゲット>/<クラス>/<関数>` がそのテストだけを実行するか。(I5) テストの実行時間の許容を超えたテストが、結果バンドルの失敗の文の先頭 `Test exceeded execution time allowance` で見分けられるか。初回のビルドと 1 回の実行にかかる時間はどれだけか。
- **試し方**: I1 はシミュレーターなしで確かめられる: 17.2 の fixture（Swift）のスイッチ付きのソースを `xcrun swiftc -typecheck -swift-version 6 -default-isolation MainActor` と `-default-isolation nonisolated` にかける（`test_tools/tests/test_unit_stubs_ios_typecheck.py` と同じ呼び方）。I2〜I5 は 17.4 の verify-app の iOS（ツールチェーン側の実行できる部品を足したもの。Swift パッケージ）と、手元の実プロジェクト 1 つ（ホストアプリのあるもの。1 画面。7.2.3 の一時コピーの中だけで行う）で、Android の試作と同じ手順（ベースライン → 1 つだけを 0 → `k` → 0 で 3 回 → 制限時間を 60 秒にして止まるテストを 1 回 → 後始末 → 前後の確認）を行う。ネットワークは 7.4.4 と同じ環境変数のプロキシで切る。
- **合格**: (I1) どちらの隔離でもエラー 0。(I2) ベースラインの到達の記録に、行のマークつきの行がある。verify-app では `k` を有効にした実行でその行が `failed`。(I3) ネットワークを切った状態でビルドが成功。(I4) 3 回とも結果のテストがちょうど 1 つ。verify-app では `Passed`・`Failed`・`Passed`、実プロジェクトでは 1 回目と 3 回目が `Passed`。後始末の後、名前が `jsonui-verify-mutate-` で始まるデバイスが無い。元のツリーのハッシュが前後で等しい。(I5) 失敗の文が `Test exceeded execution time allowance` で始まる。時間を記録する。
- **合格のとき**: 7.5 のとおり実装する。
- **不合格のとき**:
  - I1 の一部の形だけが通らない → その形を 5.3 の「飛ばす形」に移す（`case` パターンの中の `literal` c、末尾の `import`（そのときは `import Foundation` の無いファイルを対象から外す））。本文そのものが通らない → I2 と同じ代替。
  - I2（スイッチが成り立たない）→ まず制御を環境変数に替える: 実行ごとに `.xctestrun` を写して `EnvironmentVariables` に `JUI_MUTANT`・`JUI_MUTANT_REACH` を入れ、スイッチは `ProcessInfo.processInfo.environment` から読む。到達の記録がホストのパスに書けないときは到達を「不明」にする（10.2）。それでも成り立たなければ **代替: 1 ミュータント 1 ビルド**（Android の代替と同じ。実行は `xcodebuild test`（ビルド込み）を同じ一時コピー・同じ DerivedData で繰り返す）。
  - I3 → その組を `failed: build-failed`（文に不足を出す）にし、L2 の報告に書く。ネットワークには出ない。
  - I4（関数単位で選べない）→ クラス単位で実行し、結果から選んだテストだけを読む。実行ごとのシミュレーターが作れない → その組を `failed: tool-missing`（7.5.1 の 2 の文）にする。利用者のシミュレーターは代わりに使わない。
  - I5（見分けられない）→ 許容の超過を `failed` として扱い、そのことを L2 の報告に書く。
- **結果（2026-12-03、verify-app の側。Swift 6.4.2、iOS 27.2 の、この試作のために作ったシミュレーター 1 台）**: I1〜I5 とも合格。I1: スイッチ付きの Swift を `-swift-version 6` で、`-default-isolation MainActor` と `nonisolated` の両方で型検査してエラー 0（`Task { }` の中の書き換え、ファイルの末尾の `import Foundation`、`case` のパターンの中の `literal` を含む）。I2: ベースラインは全行 `passed`。テストのプロセスから制御ファイルが読め、到達の記録も書けた。ミュータントを有効にすると行 1 が `failed`。I3: ネットワークを切った状態で、`-clonedSourcePackagesDirPath` だけで `build-for-testing` が通った（依存の無いパッケージでも、解決の後のパッケージの置き場所には `workspace-state.json` などができるので、7.5.1 の「空なら失敗」には当たらない）。I4: 0 → 1 → 0 の 3 回とも結果のテストは 1 つで、`Passed`・`Failed`・`Passed`。終わった後、`jsonui-verify-mutate-` で始まる機器は残らず、元の木のハッシュは前後で同じ。I5: 許容 60 秒を超えたテストは、失敗の文が `Test exceeded execution time allowance of 1 minute` で、時間切れと判定できた。時間: 準備（機器の作成・起動・ビルド）22.9 秒、ベースライン 15.3 秒、1 テスト 2.7〜2.8 秒（失敗した回は 16.3 秒）。気づいたこと: テストのターゲットがコンパイルできない（試作で足したテストに `nonisolated` が無かった）と、エンジンは `the build failed outside the switched sources` で止まり、機器と一時コピーは消えていた。**実プロジェクトの半分**: Android は、指定された見本のアプリに Gradle のプロジェクトのファイルが無くビルドできないので、未実施（受け取りの段で設計者が行う）。iOS も未実施: 見本のアプリはリモートのパッケージを 1 つ持ち、`Package.resolved` が無い。パッケージの置き場所を先に埋めないまま、ネットワークを切って `build-for-testing` を流したので、`Could not resolve package dependencies`（終了コード 74）で止まった。これは設計の想定どおりの動きである（置き場所は `verify run` が最初の 1 回だけネットワークを使って埋め、`verify mutate` はそれを読むだけ。空なら `failed: build-failed` で、`verify run` を先に流すよう案内する。7.5.1 の 3）。埋める 1 回にネットワークが要るので、実プロジェクトの半分は、受け取りの段で設計者が依頼者に聞いたうえで行う。

### 7.6 コンパイルできないミュータントの外し方

スイッチ付きのソースがビルドできないとき、原因のミュータントを外して作り直す。`recover(errors, sites) -> list[Site]` は外すものを返す。外したミュータントは `build_error`（検出に数えない）。

エラーの読み方:

| プラットフォーム | 読む所 | 行の正規表現 |
|---|---|---|
| Android | 標準出力・標準エラーのファイル | `^e: (?:file://)?(?P<path>/.+?\.kt):(?P<line>\d+):(?P<col>\d+) (?P<msg>.*)$` |
| iOS | 標準出力・標準エラーのファイル | `^(?P<path>/.+?\.swift):(?P<line>\d+):(?P<col>\d+): error: (?P<msg>.*)$` |
| web | vitest の JSON の、読み込みに失敗したファイルの `message`（7.3.3 の `process` の決め方） | 正規表現 1 つでは読まない。下の「web のパス」 |

- **Android で警告をエラーにしている構成**（`allWarningsAsErrors`）: kotlinc は警告を `w: file:///…kt:<行>:<列> <文>` の行で出し、エラーは場所の無い 1 行（`e: warnings found and -Werror specified`）だけになる。出力にこの `e:` の行があるときは、`^w: (?:file://)?(?P<path>/.+?\.kt):(?P<line>\d+):(?P<col>\d+) (?P<msg>.*)$` に当たる行のうち、**`path`（実パス）がスイッチを入れたファイルであるものだけ**を、エラーとして読む（そうしないと、書き換えが警告を 1 つ生んだだけで、エラーの場所が 1 つも読めず、Android の全部の組が `build-failed` になる）。スイッチを入れていないファイルの `w:` の行は無視する（写しにはビルドの成果物が無く、`--no-build-cache` なので、全部のモジュールがコンパイルされて自分の警告を出す。それを「スイッチの外のエラー」と数えると、外せるはずのミュータントが 1 つあるだけで全部の組が `build-failed` になる）。
- **web のパス**: 表の正規表現は空白や `(` を含むパスに当たらない（フォルダの名前に空白がある `…/My App/web/…` など）。web では、スイッチを入れたファイルの実パス（7.3.2 の `map.json` のキー）を 1 つずつ、`re.escape(実パス) + r":(\d+):(\d+)"` で `message` から探す（実パスの直前が、文字列の頭・空白・`(`・`'`・`"`・`file://` のどれかであること。別のファイルの、同じ並びで終わる長いパスに当たらないようにする）。どの実パスにも当たらない読み込みの失敗は、`path` の無いエラー（スイッチを入れたファイルでないエラー）として下の規則に回す。

`path`（実パスにしたもの）がスイッチを入れたファイルでないエラーが 1 つでもあれば、外さずに `failed: build-failed`（文: `the build failed outside the switched sources: <path>:<line>: <msg>`。こちらが入れたものが原因ではない）。

手順（最大 3 回作り直す）:

1. **1 回目**: エラーごとに、その行に範囲が重なるミュータント（行番号は元のソースと同じ）を外す。エラーの行に関数の入口のマークがあれば、その関数のマークを外す（その関数の入口の到達は「不明」になり、12.2 で空にしない）。重なるものが無いとき、エラーの位置（行・列）にある識別子（`\w+`）を取り、同じ関数の中でその位置より前に始まる条件単位のミュータントのうち、`before` がその識別子を単語として含むものを外す（Kotlin で、後ろのスマートキャストが効かなくなった場合）。
2. **2 回目**: 残ったエラーごとに、その行を含む関数の中のミュータントと、その関数の入口のマークをすべて外す。
3. **3 回目**: 残ったエラーのあるファイルのミュータントをすべて外す（そのファイルは入口のマークとスイッチの本文だけになる）。
4. それでも通らなければ、そのファイルの入口のマークも外し（スイッチの本文だけ）、まだ通らなければそのファイルを元の文字列に戻し、それでも通らなければ `failed: build-failed`（文: `the switched sources could not be made to build after 3 passes: <最初のエラーの path>:<line>: <msg>`）。

外した後は 5.7 を描き直す。番号 `k`・`n` は振り直さない（外した番号は欠番にする）。web では、エラーはベースラインの実行で分かる（7.3.3）。外して描き直したら、ベースラインをやり直す。

---

## 8. ベースライン

前提（4 章）は `run.json` で確かめる。それとは別に、1 組につき**スイッチをどれも無効にした実行**を 2 回行う（10 章の Q27）: ミュータントを有効にした最初の実行の前の「最初のベースライン」と、最後の実行の後の「閉じのベースライン」。

**最初のベースライン**（`Engine.run(job, 全テスト, mutant=0, reach=True, timeout_s=…)`）。目的は 3 つ: スイッチ付きのソースが元と同じに動くことの確認、テストごとの所要時間（制限時間の基礎）、到達の記録。

1. 実行するのは、その組の行のテストのファイル・クラスと、`ExpectedUnit.sites` のファイル・クラス（7.3.3・7.4.2・7.5.2）。1 回のプロセスで実行する。制限時間は `max(300, 20 × run.json の run.durationMs / 1000)` 秒（ビルドは準備で済ませてあるので含まない）。
2. 単体テストの `TestRef` を、この実行の結果から作る（7.1）。
3. `process` が `build_error` なら 7.6 を行い、作り直してやり直す。`timeout`・`crash` なら 1 回だけやり直し、同じならその組は `failed: baseline-diverged`（文: `the baseline with every mutant off did not finish (<timeout|crash>): <log_tail の最後の 1 行>`。記録を書かない）。
4. テストごとに `eligible` を決める: `run.json` で成功（4 章の 4）、かつこの実行で `passed`。単体テストは、同じ `key` の `TestRef` がすべて `passed` のとき。`run.json` で成功していたのにここで `passed` でないものは、2.3 の行 `verify mutate: <screen> [<platform>] <label> did not pass with every mutant off — left unmeasured` を（2.3 の出力の流れに、`baseline ok` の行の後で）出し、`eligible = False`（行・単体テストは `unknown`）。`run.json` で成功していたものが 1 つ以上あるのに `eligible` が 0 個なら、その組は `failed: baseline-diverged`（文: `no test that passed in the run record passed with every mutant off`）。
5. `b[t]` = この実行でのテスト `t` の所要時間（秒。下限 0.05）。行のテストだけでなく、2 で作った単体テストの `TestRef` の分も、この実行の結果から取る（エンジンが制限時間（9.1 の `<A>` など）を自分で計算するときも、この値を使う。単体テストの分が抜けると、単体テストだけの実行がいつも最小の制限時間になり、遅くなっただけのミュータントが時間切れになる）。`S` = `max(1, wall_s − Σ b[t])`（起動などの固定の時間）。
6. 到達を読む（6.6）。到達が取れているのに、`eligible` な行のテストがあるメソッド単位について、その深さ 0 の関数（`entry` が真のもの）の入口がどのテストの到達にも無ければ、スイッチ付きのソースが読み込まれていない。その組は `failed: baseline-diverged`（文: `the switched source of <path> was not loaded (no entry was reached)`）。
7. 到達するテスト（10.2 の `reaches(m)`）が 1 つも無いミュータントは、その場で `no_coverage` にする。

**閉じのベースライン**（`Engine.run(job, eligible なテスト, mutant=0, reach=False, timeout_s=9.1 の値)`）。その組のミュータントを有効にした最後の実行の後（B の後。`--rows-only` のとき・予算で打ち切ったときは A の後）に 1 回行う。ミュータントを有効にした実行が 0 回の組（全部を引き継いだ組、候補が 1 つも無い組）でも行う。範囲が 1 つも作れなかった組（14 章の最後）は、エンジンを準備しないので、どちらのベースラインも行わない。

- 失敗 = 最初のベースラインで `eligible` になったテストのうち、この実行で `passed` でないものが 1 つでもあること（結果なし・時間切れを含む）。
- 失敗したら: その組の `rows` と `unit` をすべて `detected: "unknown"`、`killer: null` にする（`mutantsTried` は実際に試した数のまま）。`mutants` は結果を決めたものをそのまま残す（表示用）。`complete` は 13 章の条件（予算・上限・選択）だけで決める。その組の終了コードは 3（行の `no` があっても 1 にしない。結果を信用できないため）。状態ファイルは `tests` と `mutants` を空にし、`"baselineUnstable": true` を入れて書く（次の実行は引き継がず、cached にもしない。12.1）。2.5 の `baselineUnstable` も `true`。2.3 の `closing baseline failed` の行を出す。
- 13 章の予算の確かめは、閉じのベースラインの時間（最初のベースラインの `wall_s`）を残しておく。

シグナルで止めたときは閉じのベースラインを行わないので、その組の記録と状態ファイルは書かない（2.4）。

---

## 9. 制限時間と結果の分類

### 9.1 制限時間

| 対象 | 値 |
|---|---|
| 1 回の実行（選んだテストの集合 `T`） | `3 × S + Σ_{t∈T} (3 × b[t] + 70) + 30` 秒 |
| iOS の 1 テスト（`<A>`） | `ceil((3 × max_{t∈T} b[t] + 70) / 60) × 60` 秒 |
| Android・iOS の準備のビルド | 2,700 秒 |
| 1 組（画面 × プラットフォーム） | `--screen-budget`（13 章） |
| 実行全体 | `--budget`（13 章） |

テストごとの `70` 秒は、生成済みの行が自分で失敗するまでの最長の時間に余裕を足したもの。生成済みの行は 2 回待つ（ハーネスを作った後と、操作の後）。1 回の待ちの上限は、web が `SETTLE_DELAY_BUDGET_MS` = 31 秒（`branch_tests.py:2934`）、Kotlin が `SETTLE_BUDGET_MS` = 31 秒（`branch_tests.py:4178`）、Swift が `settleBudgetMs` = 31 秒（`branch_tests.py:5378`）で、web の行自身の制限時間は `ROW_TIMEOUT_MS` = 2 × 31 + 5 = 67 秒（`branch_tests.py:2939`。`:2558` で行に付ける）。呼び出しを落としたミュータントでは、期待した呼び出しを待つ 10 秒（`EXPECT_MS`、`branch_tests.py:958`）で行が失敗する。どちらもテスト自身の失敗として結果が出るので、この制限時間に届くのは本当に止まった場合だけである。

### 9.2 分類

テスト 1 つ × ミュータント 1 つの結果 `K[m][t]`:

| 起きたこと | `K[m][t]` |
|---|---|
| 実行系がそのテストを失敗と報告し、テストごとの時間切れではない（アサーションの失敗、ランタイムの待ちの失敗、テストの中の例外） | `killed` |
| 実行系がそのテストを、テストごとの時間切れとして失敗と報告した（下） | `noverdict` |
| 実行系がそのテストを成功と報告した | `alive` |
| 結果が無い（エンジンの制限時間で打ち切った、プロセスが異常終了した、XML・結果バンドルが無い） | 1 回だけ、そのテスト 1 つで実行し直す。それでも結果が無ければ `noverdict` |

テストごとの時間切れの見分け方（実行系の構造化された結果の、失敗の文の欄だけを見る。標準出力・標準エラーの文字列からは推測しない）: web は `assertionResults[].failureMessages[0]` が `Error: Test timed out in `・`Error: Hook timed out in `・`Error: STACK_TRACE_ERROR` のどれかで始まる（3 つ目は、vitest が時間切れのエラーの `stack` を、あらかじめ作っておいた仮のエラーのもので置き換え、仮の文を本当の文に替えそこなう版の形。JSON の `failureMessages` は `stack` を書くので、文の方（`Test timed out in …`）は出てこない。vitest 4.1.11 の `@vitest/runner` の `makeTimeoutError` を読んで確かめた: この仮の文が `stack` に残るのは時間切れのエラーだけで、ほかのエラーは仮の文を本当の文に替えている）。Android は 06 §7.1 の `failure`（`failure` 要素の `message` 属性と本文）に `org.junit.runners.model.TestTimedOutException` を含む。iOS は 06 §7.1 の `failure`（`Failure Message` の `name`）が `Test exceeded execution time allowance` で始まる。どれも要試作（7.3.4 の (f)、7.4.4 の A5、7.5.4 の I5）で確かめる。時間切れは検出に数えない（10 章の Q27）。

ミュータントの `status`（上の行から順に当てはめ、最初に合ったもの）:

| 条件 | `status` | 検出への数え方 |
|---|---|---|
| 5.4 の規則に当たる | `skipped_equivalent` | 数えない（実行しない） |
| コンパイルできない（7.6） | `build_error` | 数えない |
| `reaches(m)` が空（8 章の 7） | `no_coverage` | 数えない |
| どれかのテストで `killed` | `killed`（`killedBy` に `killed` のテストのキーをすべて入れる） | そのテストは検出 |
| `killed` が無く、`reaches(m)` のテストにまだ試していないものが残っている | 未確定（記録の `mutants` に載せない） | — |
| `killed` が無く、`reaches(m)` をすべて試し終え、`noverdict` がある | `timeout`（止まった・プロセスが落ちた・テストごとの時間切れ。行の結果が無い） | 数えない |
| `reaches(m)` のすべてで `alive` | `survived` | 数えない |

`timeout` を検出に数えないのは、どのテストのアサーションも最後まで評価されておらず、その行のテストが効いている証拠にならないため。

1 回の失敗で検出とする（同じミュータントで実行し直して確かめることはしない。10 章の Q27）。

---

## 10. 行ごとの戦略

### 10.1 考え方

行（と単体テスト）ごとに、その行のテストが到達する箇所のミュータントだけを、その行に固有のものから順に試し、最初に失敗した時点でその行を終える。どの行も、試すミュータントの順は自分の `order` のとおりで、ほかの行の都合では変わらない。こうすると、記録に残る `killer` は「その行だけが到達する箇所のバグ」になりやすい（17.5 の戦略の試験では、行 r2 の `killer` は書き込みを落とすミュータント m3 で、先頭の条件を反転するミュータント m2 ではない）。

1 回の実行はプロセスの起動の時間が大きい（iOS で約 20 秒）ので、次に試すミュータントが同じである行（also の写しや、到達する箇所が同じ行）は 1 回の実行にまとめる（合わせて最大 8 テスト）。

### 10.2 用語

- `scope(m)`: ミュータント `m` の `units`（5.1）。
- `reaches(m)`: `m` に到達するテスト = `eligible` なテスト `t` のうち、`unit(t) ∈ scope(m)` で、`t` の到達が「不明」であるか、`m` の番号 `k` が `t` の到達に入っているもの。分岐テストがヘルパークラスの箇所に到達しても、`unit(t)` が `scope(m)` に無いので入らない。
- `cand(t)`: テスト `t` の候補 = `t ∈ reaches(m)` で、`status` が `skipped_equivalent`・`build_error`・`no_coverage` でないミュータント `m`。
- `applicable(t)`: `unit(t) ∈ scope(m)` であるミュータント `m` の集合 = `t` の単位の範囲（5.1）に作れたミュータントすべて。`status` は問わない（`skipped_equivalent`・`build_error`・`no_coverage` も作れたものに数える）。`t` の到達にも関わらない。単体テストでは、そのヘルパークラスの範囲（`helper:<T>`）に作れたミュータントすべて。11.2 で使う（01 §7 の `not_applicable` の条件「作れたミュータントが 0 件」）。
- `families(m)`: `reaches(m)` のテストの (単位, 行番号または case) の種類の数（also の写しは元の行と同じ 1 種類）。
- `order(t)`: `cand(t)` を次のキーで昇順に並べたもの: (`m.units[unit(t)]` の深さ, `families(m)`, 演算子の順位, `path` のバイト順, 開始位置)。演算子の順位は `guard_off` 0、`field_drop` 1、`call_drop` 2、`cond_negate` 3、`literal` 4、`rel_swap` 5、`logic_swap` 6。

### 10.3 A: 行の判定を出す

```
U ← eligible なテストを run.expected の順、続いて run.unit の順に並べたもの（--method・--target があれば絞る。
    同じ key の単体テストの TestRef は 1 つの項目として扱い、実行には全部を入れる）
tried[t] ← 空（K[m][t] が alive・killed・noverdict になった m の集合。12 章で引き継いだ分を含む）
繰り返す:
  1. U から、済んだテストを取り除く（判定は 11 章）: K[m][t] が killed の m がある（引き継いだ settled の分を含む。
     killer[t] が空なら、order(t) の中で最初の、K が killed の m の ID を入れる）、または cand(t) − tried[t] が空。
  2. U が空なら終わる。
  3. r ← U の先頭。m ← order(r) の中で tried[r] に無い最初のもの。
  4. 同じ実行に入れるテスト ← U の r 以外のテストのうち、「order(t) の中で tried[t] に無い最初のもの」が m であるもの。U の順に最大 7 個。
  5. T ← [r] + 同じ実行に入れるテスト。
  6. 予算を確かめる（13 章。9.1 の T の制限時間を使う）。足りなければ「打ち切り」で終わる。
  7. Engine.run(job, T, mutant=m.number, reach=False, timeout_s=9.1 の値) を実行する。
  8. 9.2 で K[m][t] を決める（結果の無いテストは 1 つずつ再実行）。tried[t] に m を足す。
  9. killed になったテストを U から取り除き、killer[t] ← m の ID（最初の 1 つだけ）。
```

### 10.4 B: 残りのミュータントの生死を確定する（A の後に続けて行う処理）

A が終わったら、同じプロセスの中で続けて行う。別プロセスやデーモンにはしない。`--rows-only` のとき、および A が予算で打ち切られたときは行わない（残りは次の実行が 12 章の引き継ぎで続ける）。

```
P ← status が未確定のミュータント。次の順に並べる:
      (1) detected が "no" になった行・単体テストの cand に入っていたもの（見逃されたバグの説明になる）。5.6 の順
      (2) それ以外。5.6 の順
P の各 m について:
  1. R ← reaches(m) のうち、K[m][t] が未定のもの。
  2. R を 8 個ずつに分け、それぞれ:
     a. 予算を確かめる（13 章）。足りなければ B を終わる。
     b. Engine.run を実行し、K[m][t] を決める。
     c. どれかが killed になったら、その m の残りは実行しない。
  3. 9.2 で status を確定する。
```

B で新しく `killed` になったテストがあっても、`rows`・`unit` の `detected` が `"no"` から `"yes"` に変わることはない（`"no"` は候補をすべて試した後にだけ付くため）。`killedBy` には足す。

---

## 11. `rows`・`unit` への写し方

### 11.1 `rows`

1. `run.expected` の各行（method, branch, also）について 1 件、同じ順で出す（`rows` のキーの集合は `run.expected` と同じ。01 §5.3 の X13）。
2. このプラットフォームに無い行（spec の行の `platforms` に含まれない行）は `run.expected` に無いので、`rows` にも書かない（00 章の 8.1 の I5）。`note` だけの行も同じ。
3. 条件の control の行（`--condition-controls` で生成された写し）は `run.expected` に無いので、実行せず、`rows` にも出さない。

### 11.2 `detected` の決め方（行・単体テスト共通）

上から順に当てはめ、最初に合ったもの:

| 条件 | 行の `detected` | 単体テストの `detected` | `killer` |
|---|---|---|---|
| `eligible` でない（`run.json` で成功していない、または最初のベースラインで成功しなかった） | `unknown` | `unknown` | `null` |
| 閉じのベースラインが失敗した（8 章） | `unknown` | `unknown` | `null` |
| どれかのミュータントで `killed` | `yes` | `yes` | 最初に失敗させたミュータントの ID |
| `applicable(t)` が空（その行・単体テストの単位の範囲に、作れたミュータントが 1 つも無い） | `not_applicable` | `not_applicable`（11.4） | `null` |
| `killed` が無く、`cand(t)` をすべて試し終え、`alive` が 1 つ以上 | `no` | `no` | `null` |
| `killed` が無く、試していない候補が残っている（予算・`--method`・`--target` の外） | `unknown` | `unknown` | `null` |
| `cand(t)` が空（`applicable(t)` はあるが、どれも `skipped_equivalent`・`build_error`・`no_coverage` か、`t` の到達の外）、または試した結果が `noverdict` だけ | `unknown` | `unknown` | `null` |

`mutantsTried` = **`tried[t]`（10.3 の A が、その行・単体テストの判定のために試したミュータント。12 章で引き継いだ分を含む）のうち、`K[m][t]` が `alive` か `killed` のものの数**。`not_applicable` のときは 0。10.4 の B が後から決めた `K[m][t]`（`mutants` の `status` と `killedBy` を埋めるための実行）は数えない。こうすると、`rows`・`unit` は B を実行してもしなくても同じになる（`--rows-only` の記録と比べられる。17.5 の r2 は 1、r2a は 2）。`no` の行は A で候補を全部試し終えているので、B で数が変わることは元から無い（初版のこの式は B の分も数える書き方で、17.5 の期待と食い違っていた。L2 の実装で見つかった）。

### 11.3 共有されるコード、also、単体テスト

- 同じファイルの中で複数の契約のメソッドから呼ばれる関数のミュータントは、`scope(m)` にそれらの単位がすべて入り、どの単位の行の候補にもなる。A では各行が自分の順で試し、B ではそのミュータントに到達する残りのテストをメソッドをまたいで 1 回の実行に入れる。`killedBy` には、失敗した行がメソッドをまたいで入る。
- also の写しは、元の行とは別の `rows` の 1 件（キーは `also` のステータス）。候補は同じ単位のミュータントで、判定はそれぞれ独立。`families` の数え方でだけ元の行と 1 つにまとめる。ステータスの `literal`（N→N+1）が、写しごとの検出を分ける。
- ヘルパークラスのミュータント（`scope(m)` = { `helper:<T>` }）の候補になるのは、その `target` の単体テストだけ。分岐テストがヘルパークラスの箇所に到達しても候補にしない。契約のメソッドのミュータントは、単体テストの候補にしない。
- `unit` は `run.unit` の各件（target, case）について 1 件、同じ順（01 §7）。`detected` は `yes`・`no`・`unknown`・`not_applicable`。
- `mutants[].killedBy` の要素は、行なら `{ "method", "branch", "also" }`、単体テストなら `{ "target", "case" }`（01 §7 の 2 つの形）。同じキーは 1 度だけ、`run.expected`・`run.unit` の順。
- `_app.<platform>.mutation.json` は `rows: []`（`_app` の `run.expected` は空）で、app contracts spec の `unitContracts` の単体テストとヘルパークラスだけを扱う。

### 11.4 適用できるミュータントが無い行と単体テスト

範囲を作れなかった単位（5.1）や、範囲はあっても演算子の当てはまる箇所が 1 つも無い単位（例: 本体が束縛の guard（Swift の `guard let`、Kotlin の `?: return`）での早期 return と、演算子の当てはまらない文だけからなるメソッド。束縛の guard には型の通るミュータントを作れない）は、作れたミュータントが 0 件になる。判定は単位ごとで、行のテストの到達には関わらない（01 §7）。

- 行は `detected: "not_applicable"`、`mutantsTried: 0`（01 §7 の意味「この行に適用できるミューテーションがない」。00 章の 8.1 の I5）。再実行しても変わらないので、終了コード 3 の理由にはしない（2.4）。ビューアも `verify status` も、`not_applicable` を未計測として数え、理由「適用できるミューテーションがない」（`verify status` は `no applicable mutation`）を出す（02 章・06 §17 が決める）。
- 単体テストも、そのヘルパークラスの範囲（`helper:<T>`）に作れたミュータントが 0 件なら `detected: "not_applicable"`、`mutantsTried: 0`（01 §7）。終了コード 3 の理由にしない（2.4）。ビューアと `verify status` は未計測（理由「適用できるミューテーションがない」／`no applicable mutation`）。件数は 2.5 の `unit.notApplicable` に出す。
- 単位の範囲に作れたミュータントが 1 つ以上あれば、それが全部 `skipped_equivalent`・`build_error`・`no_coverage` であっても、その行・単体テストのテストに届くものが 1 つも無くても、`not_applicable` にはしない。`detected: "unknown"`（理由「未実行」。01 §7）で、終了コード 3 の理由になる（2.4）。

---

## 12. キャッシュ

### 12.1 入力のハッシュが同じとき

- `mutation.json` があり `inputs.hash` が同じで `complete: true`、かつ状態ファイルの `baselineUnstable` が真でない → 4 章の `cached`。何も実行しない。`baselineUnstable` が真なら、`complete: false` と同じく続きから（ベースラインを 2 回ともやり直す）。
- `complete: false` → 続きから実行する。12.3 の状態ファイルの `inputsHash` が同じなら、`K`・`tried`・`killer`・確定済みの `status` を全部、ミュータントの ID で引いて引き継ぐ。ベースライン（8 章）は 2 回ともやり直し、Android・iOS はコンパイルもやり直す（番号 `k` は 6.1 の規則で同じソースから同じ順に振られるが、対応は ID で引く）。最初のベースラインで `eligible` でなくなったテストの分は捨てる。

### 12.2 入力のハッシュが変わったとき（単位ごとの引き継ぎ）

変わったファイルが、ある単位のテストが実行するコードに触れていなければ、その単位の結果を引き継ぐ。判断は**単位のハッシュ**で行う。最初のベースライン（8 章）は必ず新しく実行し、その到達を使って計算する。

`unit_hash(job, unit, reach) -> str` = 次の行（`<ラベル>\t<sha256>\n`）をこの順に連結したものの sha256。

1. `tool\t` + sha256(ツールの版 + `"\n"` + `OPERATOR_SET_VERSION`)。`OPERATOR_SET_VERSION` は `mutator.py` の整数の定数（5 章の規則を変えたら 1 増やす。初版は 1）。
2. `run.inputs.files` のうち `role` が `runtime`・`harness`・`mock` のものを path のバイト順に: `<role>:<path>\t<その sha256>`。
3. テストの本文:
   - 単位が契約のメソッドのとき: `test-preamble\t` + sha256(生成済みテストのファイル（`role` が `generated-test`）から、すべてのメソッドの塊を除いた残り)、`test-block\t` + sha256(そのメソッドの塊)。塊は、web では `describe("<screen>.<M>", () => {` の行から対の `});` の行まで、Android・iOS では `  // ===== <M> =====` の行から、次の `  // ===== ` の行の手前（無ければクラスの閉じ括弧の手前）まで。
   - 単位がヘルパークラスのとき: その `target` の単体テストのファイル（その組の `ExpectedUnit.sites` のファイルで、記録では `role` が `unit-test` のもの。00 章の 8.2）ごとに `test-file:<path>\t<sha256>`（path のバイト順）。
   - `role` が `spec` のもの、`generated-test` のもの（上で塊として入れる）、ほかの `target` の `unit-test` のファイルは入れない。
4. `role` が `implementation` のファイルを path のバイト順に:
   - スイッチを入れたファイル: `impl:<path>\t` + sha256(そのファイルの文字列から、「この単位の `eligible` なテストが 1 つも入口に到達しなかった関数」の本体（`{` と `}` の間）を空にしたもの)。入口のマークが無い関数（5.7 の 5 で入れなかったもの、7.6 で外したもの）は空にしない。この単位に到達が「不明」のテストが 1 つでもあれば、どの関数も空にしない。
   - それ以外のファイル: `impl:<path>\t<その sha256>`。

spec のファイルは入れない（テストに影響するのは生成済みテストの本文を通してだけで、それは 3. に入っている）。

引き継ぎの規則（単位 `u` の前回の `unit_hash` が今回と同じとき）:

1. `u` のテストの `tried`・`K`・`killer` を、ミュータントの ID で引いて引き継ぐ。今回の一覧に無い ID の分は捨てる。**今回そのテストの候補でないミュータントの分も捨てる**: 今回の `status` が先に決まっているもの（`build_error`・`no_coverage`・`skipped_equivalent`。下の 3）、または今回の到達でそのテストが `reaches(m)` に入らないもの。`killer` も、そのミュータントの分を捨てたら捨てる（そのテストは、残りの候補で判定をやり直す）。捨てないと、行が `yes` なのに `killer` のミュータントが `killed` でない記録になり、01 の X5・X12 の検査で書けなくなる。12.1（入力が同じで続きから）の引き継ぎにも、この規則を当てる。
2. ミュータントの `status` は引き継がず、`K` から 9.2 で決め直す（`killed` は、引き継いだ `K` に `killed` が残っていれば `killed` のまま。`survived`・`timeout` は、`reaches(m)` のすべての `K` がそろっているときだけ確定する）。
3. `no_coverage`・`build_error`・`skipped_equivalent` は毎回、今回の到達・ビルド・規則から決める。
4. 引き継いだ単位は 2.5 の `carriedUnits` に入れる。

`--force` のときは引き継がない。`--method`・`--target` と一緒のときは、選んだ単位の分だけを捨て、ほかの単位は上の規則で引き継ぐ（絞った外の単位が前回の完全な結果を持っていれば、記録は `complete: true` のままになる。13 章）。

### 12.3 状態ファイル

`<store.dir>/.mutate/<screen>.<platform>.state.json`（`verify mutate` だけが読み書きする。ビューアは読まない。01 §2.1 の名前の規則に合わないので、記録を読む側は無視する）。

```jsonc
{
  "format": "jsonui-verify-mutate-state", "version": 1,
  "tool": "x.y.z", "operatorSetVersion": 1, "inputsHash": "<64 桁>",
  "rowsDone": true,                                // すべての eligible なテストで A が済んでいる（下）
  "units": { "method:onSubmit": { "unitHash": "<64 桁>" }, "helper:PasswordStrength": { "unitHash": "<64 桁>" } },
  "tests": [ { "key": ["row", "onSubmit", 3, null], "eligible": true,
               "reach": ["<mutant id>"],          // 不明のときは null
               "tried": { "<mutant id>": "alive" },   // alive | killed | noverdict
               "settled": { "<mutant id>": "killed" }, // B が決めた K[m][t]（alive | killed | noverdict）。tried とは分ける
               "killer": null } ],
  "mutants": { "<mutant id>": "killed" },          // 確定した status だけ
  "baselineUnstable": false                       // 閉じのベースラインが失敗した組だけ true（8 章）
}
```

- `tried` は A が決めた分（`mutantsTried` に数える。11.2）、`settled` は B が決めた分（数えない）。引き継ぐとき（12.1・12.2）は、どちらも `K[m][t]` に戻し、`tried[t]` には `tried` の分だけを戻す。同じミュータントが両方にあることは無い（A が試したものを B は試さない）。
- `rowsDone` は、**`eligible` なテストの全部**について「`killed` がある、または `cand(t)` を全部試した」（10.3 の 1 の条件そのもの。同じ関数で決める）が成り立つときだけ `true`。引き継いだ `settled`（前の実行の B）の `killed` も「`killed` がある」に数える（A はそのテストをやり直さない。`mutantsTried` は `tried` の分だけなので 0 のこともある）。予算で打ち切ったときだけでなく、`--method`・`--target` で絞って、絞った外の単位のテストが済んでいないときも `false`（初版は「予算で打ち切られずに終わった」とだけ書いていて、絞った実行の後の `--rows-only` が、何も測っていない行を残したまま `cached` になった）。
- 書く時点: 各組の `mutation.json` を**書き終えた直後**に 1 回（14 章。記録が 01 の検査で書けなかったときは、状態ファイルも書かない。先に書くと、書けない記録のもとになった状態が残り、`--force` を付けるまで同じ失敗を繰り返す）。`mutation.json` を書かない場合（`skipped`・`failed`・`inputs-changed`・シグナル）は書かない。
- 書き方: `mutate.py` の `_write_state(path, doc)`。01 §2.2 の手順 4〜8 と同じ（ディレクトリを `0o700` で作る、同じディレクトリの一時ファイル `.<名前>.<pid>.<乱数>.tmp` を `O_EXCL`・`0o600` で作って全部書き `fsync`、`os.replace`、失敗したら一時ファイルを消して投げ直す）。`write_record` はスキーマで検査するので使わない。
- 読めない・`format`/`version`/`tool` が違うときは、無いものとして扱う（消さない。次の書き込みで置き換わる）。

---

## 13. 予算

- 全体の予算 `B`（分）と 1 組の予算 `b`（分）。0 は無制限。時計は実時間（`time.monotonic()`）。
- 確かめるのは、ミュータントを有効にした実行を始める前だけ（10.3 の 6、10.4 の 2a）: 「これまでの経過 + これから始める実行の制限時間の 3 分の 1 + 閉じのベースラインの見込み（最初のベースラインの `wall_s`）」が予算を超えるなら始めない。始めた実行は予算では止めない（止めるのは 9.1 の制限時間だけ）。
- 1 組の経過は、その組の最初のベースラインの開始から数える。準備（一時コピー、Android・iOS のコンパイル）の時間は 1 組の予算に入れず、全体の予算に入れる。
- 予算が尽きたとき: その組の A・B をそこで止め、閉じのベースラインを行い、その時点の結果で状態ファイルと `mutation.json`（`complete: false`、理由 `budget`）を書く。試していない候補が残った行は `unknown`。全体の予算が尽きたときは、まだ始めていない組を `skipped: budget`（終了コード 3）にする。**プラットフォームの準備（ロック、作業ディレクトリ、一時コピー、コンパイル、シミュレーター）を始める前にも全体の予算を確かめ**、尽きていれば、準備をせずに、そのプラットフォームの `ready` の組をすべて `skipped: budget` にする（準備の後で確かめると、予算を使い切った後に、Android・iOS の写しとビルドだけを最後まで行ってから全部を飛ばすことになる）。`--budget`・`--screen-budget` と設定の値は、負の数と有限でない数（NaN・無限大）を「始められない」（終了コード 2）で断る。
- `complete` は、次のすべてを満たすときだけ `true`: 未確定のミュータントが無い／試していない候補が残っている `eligible` なテストが無い／5.6 の上限で落とした箇所が無い／`--rows-only` でない／`--method`・`--target` で絞っていない（絞ったときは、絞った外の単位が 12.2 の引き継ぎですべてそろっていれば `true`）。

---

## 14. `mutation.json` の書き出し

置き場所・名前・書き方は 01 §2.1・§2.2 の `write_record(store.dir, doc)`（厳しい検査を通らなければ書かない）。この章が決めるのは中身の作り方。キーの順は 01 §5.2 の `required` の順。

| キー | 値 |
|---|---|
| `format`・`version`・`kind` | `"jsonui-verify-record"`・`1`・`"mutation"` |
| `screen`・`platform` | その組。`_app` のときは `screen: "_app"` |
| `tool` | `{ "name": "jsonui-test", "version": __version__ }` |
| `run.at` | その組の最初のベースラインを始めた時刻（範囲が 1 つも作れなかった組は、この章の最後）。UTC、秒まで、末尾 `Z`（`datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")`。01 §6.1） |
| `run.durationMs` | その組の最初のベースラインの開始から、閉じのベースラインの終わりまで（整数のミリ秒。範囲が 1 つも作れなかった組は `0`） |
| `run.command` | `["jsonui-test", "verify", "mutate", "<screen>", "--platform", "<platform>"]` に、指定された `--method <M>`・`--target <T>`・`--rows-only` を足したもの（00 章の 8.1 の I6）。`_app` の組では `<screen>` が `_app`（2.1。`--app` という引数は無い） |
| `run.exit` | その組の終了コード（2.4。00 章の 8.1 の I6） |
| `inputs` | `run.json` の `inputs` をそのまま写す（4 章・7.2.4 で、実行したソースと一致することを確かめてある） |
| `complete` | 13 章 |
| `mutants` | `status` が確定したミュータントだけ。順は 5.6。キーは 01 §7 のとおり（`id`、`path`、`line`、`column`、`endLine`、`endColumn`、`owner`、`operator`、`before`、`after`、`status`、`killedBy`）。`before`・`after` は Unicode のコードポイントで 200 文字までに切る（省略のマークは付けない）。列は UTF-16 の符号単位。`path` は必ず `inputs.files` にある（5.1 で対象のファイルを限っている。01 §5.3 の X10）。`killedBy` は `killed` 以外では空の配列 |
| `rows`・`unit` | 11 章 |

書く時点: 各組の最後に 1 回だけ。閉じのベースライン（8 章）→ 7.2.4 の 2 回目の確認 → `mutation.json` → 状態ファイル（12.3）の順（記録が 01 の検査で書けなかったときは、状態ファイルも書かない）。7.2.4 の確認で違っていれば、どちらも書かない（`inputs-changed`）。

書かない場合: `skipped`・`cached`・`failed`・`not_applicable`・`inputs-changed`・`--dry-run`・シグナルで止めた組。このとき前の `mutation.json` には触れない。

範囲が 1 つも作れなかった組（5.1 の文が全部の単位に出た組）も、エンジンを準備せず、ベースラインも行わずに書く: `mutants: []`、`rows` は `run.json` で成功していた行が `not_applicable`、それ以外が `unknown`、`unit` は `run.json` で成功していたものが `not_applicable`、それ以外が `unknown`、`complete: true`。ベースラインが無いので、`run.at` はその組の前提の確認（4 章）を終えた時刻（書式は上の表と同じ）、`run.durationMs` は `0`。

---

## 15. 安全の保証

### 15.1 不変条件（どれも試験で確かめる）

| 番号 | 不変条件 | 確かめ方 |
|---|---|---|
| S1 | 利用者の作業ツリーは、実行の前後で 1 バイトも変わらない。追跡していないファイル・git が無視するファイル・`.git` の中身・`node_modules` を含む | `tree_digest(root) -> str`: `root` の下の全項目（シンボリックリンクはたどらず、リンク先の文字列を見る）について (相対パス, 種類, サイズ, `st_mtime_ns`, 内容の sha256) を相対パス順に並べた列の sha256。実行の前後で等しいことを確かめる。fixture では `.git` を含めて全部。対象: web・Android・iOS の通し試験、打ち切り（SIGINT）、失敗（ビルドエラー、ベースライン不一致）の各場合 |
| S2 | 終了後に、自分が起こしたプロセス・シミュレーター・作業ディレクトリが残らない | 終了後に: `ps -axo command=` に実行の `token` を含む行が無い／`xcrun simctl list devices -j` に `jsonui-verify-mutate-<pid>-` で始まる名前が無い／`<work>` が無い（`--keep-work` を除く） |
| S3 | `gradlew --stop` を使わない | `verify/` の全ソースを `ast` で読み、文字列リテラルに `--stop` が無いことを確かめる |
| S4 | 子プロセスの `cwd` と、argv に入る書き込み先は作業ディレクトリの中。Gradle は必ず `--no-daemon` と `--offline` | `proc.run_native` を記録するだけの偽物に差し替え、全呼び出しを確かめる: Android・iOS は `cwd` が `<work>` の下で、argv に元のアプリのディレクトリで始まる要素が無い。web は `--config`・`--outputFile` が `<work>` の下、`TMPDIR` が `<work>/tmp/`、`cwd` は元の web の作業ディレクトリ（読むだけ）。Gradle の argv にはすべて `--no-daemon` と `--offline` があり、`--daemon` が無い。`stdout_path`・`stderr_path` が `<work>/logs/` の下 |
| S5 | 強制終了の後、次の実行が残り物を片付ける | 実行中に自分のプロセスを SIGKILL で止め、もう一度実行する。2 回目の開始時に、前回の作業ディレクトリ・マークのついたプロセス・前回のシミュレーターが無くなる。偽の `lock.json`（死んだ pid）でも同じことを単体で確かめる |
| S6 | 実行系の「失敗」の報告が無ければ `detected: "yes"` にしない | 9.2・11.2 の関数に、`timeout`（エンジンの時間切れとテストごとの時間切れ）・`crash`・`build_error`・`none` だけの結果を与え、`yes` が 1 つも出ないことを確かめる |
| S7 | 記録の `inputs.hash` は、実行したソースのハッシュと同じ | 通し試験で `mutation.json` の `inputs` が `run.json` の `inputs` と等しい。実行中に対象ファイルを書き換える試験で、記録が書かれず `inputs-changed` になる |
| S8 | 同じツリーの同じプラットフォームを 2 つの実行が同時に扱わない | ツリーのロックのファイルを別のプロセスが `flock` で持っている状態で `--lock-wait 1` で実行し、終了コード 2 と `locked`・文 `another verify holds tree-<16 桁>-<platform>.lock` を確かめる |

作業ディレクトリの外で、子プロセスが書くことがある場所（S4 の対象の外。利用者のツリーではない）:

| 場所 | 書くもの | 終わりに消すか |
|---|---|---|
| Gradle のユーザーホーム（`~/.gradle`） | ログ、`--offline` でも更新されるキャッシュの索引 | 消さない（利用者のものと共有） |
| シミュレーターのデータ（`~/Library/Developer/CoreSimulator/Devices/<UDID>`） | 自分で作った機器の中身 | `simctl delete` で消す（7.5.3） |
| Swift パッケージのキャッシュ（`~/Library/Caches/org.swift.swiftpm`） | パッケージの解決が読むキャッシュ | 消さない |
| iOS のパッケージの置き場所 `<base>/<store key>/_ios-packages`（06 §6.5。`verify run` が埋める） | 読むだけ（7.5.1 の 3） | 触らない |

### 15.2 後始末の順

`Workdir.close()`（`finally` とシグナルから呼ぶ。何度呼んでもよい）:

1. 動いている子プロセスのプロセスグループを止める（06 §6.2 の `_kill_group`: SIGTERM、10 秒後に SIGKILL）。
2. Android: マークのついた JVM を止める（7.4.3）。
3. iOS: シミュレーターを止めて消す（7.5.3）。
4. ツリーのロックを放す。
5. `--keep-work` でなければ、作業ディレクトリを消す。消せなかった項目があれば、標準エラーに `verify mutate: could not remove <path> — the next run removes it` を出す（終了コードは変えない）。

利用者のツリーに「元に戻す」処理は無い（書かないので、戻すものが無い）。

### 15.3 してはいけないこと

- 利用者のツリーのファイルを書く・消す・時刻を変える。
- `git` のコマンドを作業ツリーに対して実行する（記録の置き場所の計算は 01 の `locate_store` が読み取りだけで行う。この章からは呼ばない）。
- 利用者のシミュレーター・デーモンを使う・止める。`gradlew --stop`、`killall`、`pkill`、`simctl shutdown all`、`simctl erase`。試験の中でも同じ（名前のパターンでプロセスを止めない。15.4）。
- ネットワークに出る（依存の取得、`npx` の取得）。
- 別プロセスを残して終える。

### 15.4 止める・消すコードの試験の決まり

作業ディレクトリの掃除（7.2.2）は、プロセスにシグナルを送り、シミュレーターとディレクトリを消す。その試験が本物の相手に当たると、試験を流した機械のプロセスが止まる。2026-12-03 に、掃除の安全確認（`lock.json` を信じる条件）を外した状態でこの試験が流れ、fixture の `processMarker` が `"python"` だったために、その機械の Python のプロセスが全部止まった。試験は次を守る。

1. **fixture の目印・名前に、実在のプロセスやデバイスに当たり得る文字列を使わない。** `processMarker` は、試験ごとに作る乱数を含む値（例 `jui.verify.mutate.run=never-<uuid>`）。`token`・シミュレーターの名前も、試験ごとの乱数。固定の値（`abcdef` など）は、並べて流した別の試験の子に当たる。
2. **`sweep`・`close`・`acquire` を呼ぶ試験は、止める・消す関数を必ず差し替える**（`kill_marked`・シグナルを送る関数・`_delete_simulator`・`_simulator_names`。差し替えは `conftest.py` の、名前に `verify`・`mutate`・`cli` を含む試験の全部に効く自動の fixture にする。試験のモジュールが import して初めて効く形（付け忘れられる）にしない。本物の道具を流す通しの試験だけが、明示の印で外す。通しの試験が外してよいのは、シグナルを送る所と消す所が、上の「止める所そのものでの確かめ」を通るからである）。試験は、呼ばれた引数の記録を比べる。安全確認が壊れたときに起きるのが「試験が赤になる」ことで、「機械のプロセスが止まる」ことではないようにする。
3. **本物のシグナルを送る試験**（目印で探して止める所そのものの試験）は、その試験が自分で起こした子プロセスだけを相手にし、送る前に、相手の pid が自分の子であることを確かめる。
4. 直しを外して試験が赤になるかを確かめる作業（レビュー）は、2 の差し替えが入っている試験にだけ行う。

---

### 15.5 止める・消す所の一覧（実装の時点: jsonui-cli `feat/verify-l2b` f32fdf2fd）

`verify mutate` が足したコードで、プロセスにシグナルを送る所、シミュレーターを消す所、ファイルを消す所は、次で全部である。足すとき・変えるときは、この表と 7.2.2・15.4 を一緒に直す。

| 所（`jsonui_test_cli/verify/`） | 何をする | 相手 | 守り |
|---|---|---|---|
| `workdir._send`（シグナルを送る唯一の出口） | `os.killpg`・`os.kill` | `lock.json` の `children` に記録した子のグループ（pid と起動時刻を、送る直前に確かめ直す）と、目印の付いた JVM | pid が整数で 1 より大きい・自分でない・自分のグループでない。グループへの SIGKILL は、その回に SIGTERM を送って確かめた集合（`verified`）にあり、待っている間に 1 度も消えなかったものだけ |
| `workdir._marker_pids` | 送る相手の JVM を選ぶ（送らない） | `ps` の `command=` に `-Djui.verify.mutate.run=<token>` と**等しい**要素があり、`comm=` の最後の部分が `java` のもの | 目印は 6 桁の 16 進の乱数。文字列を含むかではなく、要素が等しいかで選ぶ。作業ディレクトリのパスでは選ばない |
| `workdir._delete_simulator`（`delete_simulator_guarded` からだけ呼ぶ） | `xcrun simctl shutdown`・`delete` | 自分が作ったシミュレーター | UDID の形（8-4-4-4-12 の 16 進）、一覧を読み直して名前が `jsonui-verify-mutate-<pid>-<token>`（自分の名前か、その pid が生きていないもの）であること |
| `workdir._remove`・`_remove_work`・`sweep` | `shutil.rmtree` | 作業の置き場所の下の、`<platform>-<pid>-<token>` という名前のディレクトリ | 16 桁の 16 進のキーのディレクトリの下にあり、`lock.json` が信頼できる（pid と token が名前と合う）ものだけ。使えない置き場所（アプリやクローンの元の中など）は、始める前に断る |
| `Workdir.remove_inside` | `os.unlink`・`shutil.rmtree` | 自分の作業ディレクトリの直下の名前 1 つ | リンクでない・ディレクトリである・名前の形・実パスが `acquire` の時と同じ |
| `engine_android`・`engine_ios`・`engine_web` の `unlink`・`rmtree` | 1 回ごとの結果のファイルを消す | 自分の作業ディレクトリの中（web の `out/<n>.json`、iOS の結果の束と `ios/results/<n>`）と、写し（クローン）の中の Android の `TEST-*.xml` | 作業ディレクトリは自分が作ったもの。Android は、消す前に実パスが写しの下にあることを確かめる |
| `engine_ios`（時間切れのとき） | `xcrun simctl terminate <UDID> <試験のホストのアプリ>` | 自分が作ったシミュレーターの中のアプリ | UDID の形を確かめた、自分の UDID だけ |
| `proc._kill_group`（`run_native` の時間切れ。L1 と共通） | 子のグループに SIGTERM、10 秒後に SIGKILL | 自分が起こした子のグループ | `start_new_session=True` で起こした自分の子の pid をグループの番号に使う |

試験では、`_send`・シミュレーターの削除・シミュレーターの一覧が、`tests/conftest.py` の autouse の fixture で記録係に差し替わる（15.4）。差し替えを外すのは、`real_processes` の印を付けた通しの試験だけである。

## 16. 費用の見積もり

### 16.1 計測済みの数

| 項目 | 値 |
|---|---|
| 1 メソッドの行の数 | 中央値 5、90 パーセンタイル 12（also の写しを含むテストの数は 6・14） |
| 1 メソッドの書き換え箇所（メソッド自身） | web 10・27、Android 7・18、iOS 9・24（中央値・90 パーセンタイル） |
| 同（同じファイルの呼び出し先を含む） | web 149・879、Android 31・209、iOS 39・195 |
| web のテスト | 1 ファイル 0.6 秒（中央値）、1 行 約 15 ミリ秒 |
| Android のテスト | 1 行 0.82 秒（中央値）、クラスの最初の行 3.4 秒 |
| iOS のテスト | 1 行 0.81 秒、`xcodebuild` 1 回の固定の時間 約 20 秒 |
| 呼び出しを落としたミュータントでの 1 行 | 10 秒（`EXPECT_MS`） |
| Android のビルド出力（既存の 1 例） | 5.0 GB |

未計測（要試作 W・A・I で測って、下の仮の値を置き換える）: vitest の起動（仮に 2 秒）、Gradle の 1 回の起動と設定（`--no-daemon` で JVM を毎回起こすので、仮に 15 秒）、Android の初回ビルド（仮に 5 分）、iOS の初回ビルド（仮に 8 分）。

### 16.2 1 画面の見積もり（仮の値を含む）

前提: Android・iOS の 1 画面は契約のメソッド 2.7 個・テスト 28 個（計測値の平均）、web は 5.8 個・49 個。also の写しは元の行と同じ実行にまとまるので、A の実行の単位は行の種類（テストの数の約 6 分の 5: web 41、Android・iOS 23）。1 種類あたりの実行は 1.5 回（1〜3 回の範囲の仮の値）。B の 1 回の実行には、その箇所に到達するテストを平均 4 つ入れる。ベースラインは 1 組に 2 回（最初と閉じ）で、それぞれ 1 回の実行の時間と同じ程度。

| | A の実行回数 | A の 1 回の時間 | A の合計 | B（残りを全部）の回数と合計 |
|---|---|---|---|---|
| web | 41 × 1.5 ≈ 62 | 2 + 0.02 ≈ 2 秒 | 約 2 分 | 約 400 回 × 2.1 秒 ≈ 14 分 |
| Android | 23 × 1.5 ≈ 35 | 15 + 3.4 ≈ 18 秒 | 約 11 分 | 約 75 回 × 20 秒 ≈ 25 分 |
| iOS | 23 × 1.5 ≈ 35 | 20 + 0.8 ≈ 21 秒 | 約 12 分 | 約 75 回 × 23 秒 ≈ 29 分 |

- 呼び出しを落としたミュータントが当たる実行は、当たった行の数 × 10 秒が加わる。
- 既定の 1 組の予算（web 10 分、Android 20 分、iOS 30 分）では、A は収まり、B は途中で打ち切りになることが多い（`complete: false`。行の判定は出ている）。B を最後まで行うには予算を上げる。
- Android・iOS は、1 回の実行（コマンド 1 回）につき初回ビルドが 1 度かかる。画面をまとめて指定すると、ビルドは 1 プラットフォームにつき 1 回で済む。
- 全画面（40 画面級）を実行すると、A だけで Android は約 7 時間、iOS は約 8 時間になる。全体の予算（既定 60 分）で止まり、残りは次の実行が続ける。
- 要試作が不合格で「1 ミュータント 1 ビルド」になった場合、1 回の実行に差分コンパイル（未計測。仮に Android 40 秒、iOS 60 秒）が加わり、1 画面の A が Android で約 34 分、iOS で約 47 分になる。

### 16.3 ディスクとメモリ

- 一時コピーは APFS のクローンなので、写すだけならほとんど増えない。ビルドの出力が Android で数 GB（既存の例で 5.0 GB）、iOS の DerivedData が同程度以上（未計測）。開始時に空き 15 GB を要求する（7.2.3）。終了時にすべて消す。
- Gradle のビルド用の JVM は `-Xmx` の値（プロジェクトの設定の大きいほう）まで使い、実行のたびに起きて終わる。シミュレーター 1 台分のメモリが加わる。
- 到達の記録は 1 組あたり「テストの数 × 到達した箇所の数」行（数百 KB 以下）。

---

## 17. 試験

jsonui-cli の `test_tools/tests/` に足す。ミュータターの fixture は `test_tools/tests/fixtures/verify-mutate/` に置く（09 §1 の表の 6）。通しの試験は共有アプリ `verify-app` の写し（`test_tools/tests/fixtures/verify-app/`。09 §1 の表の 2）を使う。どの試験も、`JSONUI_TEST_VERIFY_DIR` と `JSONUI_TEST_VERIFY_WORK_DIR` の両方を pytest の `tmp_path` の中に向ける（7.2.1）。`clonefile(2)` を使う試験（7.2.3 の 3 のクローンの分岐、Android・iOS の通しの試験）は macOS でだけ動かし、ほかの機械では理由つきで skip する。

### 17.1 fixture のソース（3 言語）

ミュータター・範囲・スイッチの試験（17.2・17.3）の入力。試験は次の記録のパスを与える（`<f>` は 5.7 の表）:

| fixture のファイル | 試験が与える記録のパス |
|---|---|
| `sources/RegisterViewModel.ts` | `src/viewmodels/RegisterViewModel.ts` |
| `sources/PasswordStrength.ts` | `src/helpers/PasswordStrength.ts` |
| `sources/RegisterViewModel.kt` | `app/src/main/java/fixture/viewmodels/RegisterViewModel.kt` |
| `sources/PasswordStrength.kt` | `app/src/main/java/fixture/helpers/PasswordStrength.kt` |
| `sources/RegisterViewModel.swift` | `Sources/Fixture/RegisterViewModel.swift` |
| `sources/PasswordStrength.swift` | `Sources/Fixture/PasswordStrength.swift` |

`sources/RegisterViewModel.ts`（行番号は 1 から。この文字列のとおりに置く）:

```ts
import { ApiError, UserRepository } from "../repositories/UserRepository";
import { PasswordStrength } from "../helpers/PasswordStrength";

export class RegisterViewModel {
  data = { email: "", password: "", isSubmitting: false, emailError: "", strengthTone: "", errorVisibility: "gone" };
  seq = 0;
  constructor(private repository: UserRepository, private router: { push(path: string): void }) {}
  updateData(patch: Partial<RegisterViewModel["data"]>): void { this.data = { ...this.data, ...patch }; }

  async onSubmit(): Promise<void> {
    if (this.data.isSubmitting) return;
    if (this.data.email === "") {
      this.updateData({ emailError: "@register_email_required" });
      return;
    }
    if (!this.isStrong()) return;
    const seq = ++this.seq;
    this.updateData({ isSubmitting: true, errorVisibility: "gone" });
    try {
      await this.repository.createUser(this.data.email, this.data.password);
      if (seq !== this.seq) return;
      this.router.push("/complete");
    } catch (err) {
      if (err instanceof ApiError && err.status === 409) {
        this.router.push("/login");
      } else {
        this.updateData({ errorVisibility: "visible" });
      }
    }
    this.updateData({ isSubmitting: false });
  }

  private isStrong(): boolean {
    const tone = PasswordStrength.of(this.data.password) === "weak" ? "danger" : "ok";
    this.updateData({ strengthTone: tone });
    return tone === "ok";
  }

  reset(): void {
    this.updateData({ emailError: "" });
  }
}
```

`sources/PasswordStrength.ts`:

```ts
export class PasswordStrength {
  static of(password: string): "weak" | "ok" {
    if (password.length < 8) return "weak";
    return "ok";
  }
}
```

`sources/RegisterViewModel.kt`:

```kotlin
package fixture.viewmodels

import fixture.helpers.PasswordStrength
import fixture.repositories.ApiError
import fixture.repositories.UserRepository
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

class RegisterViewModel(private val repository: UserRepository, private val scope: CoroutineScope) {
    val _data = MutableStateFlow(RegisterData())
    var onNavigate: ((String) -> Unit)? = null
    private var seq = 0

    fun onSubmit() {
        if (_data.value.isSubmitting) return
        if (_data.value.email == "") {
            _data.update { it.copy(emailError = "@register_email_required") }
            return
        }
        if (!isStrong()) return
        val current = ++seq
        _data.update { it.copy(isSubmitting = true, errorVisibility = "gone") }
        scope.launch {
            try {
                repository.createUser(_data.value.email, _data.value.password)
                if (current != seq) return@launch
                onNavigate?.invoke("complete")
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (e is ApiError && e.status == 409) {
                    onNavigate?.invoke("login")
                } else {
                    _data.update { it.copy(errorVisibility = "visible") }
                }
            }
            _data.update { it.copy(isSubmitting = false) }
        }
    }

    private fun isStrong(): Boolean {
        val tone = if (PasswordStrength.of(_data.value.password) == "weak") "danger" else "ok"
        _data.update { it.copy(strengthTone = tone) }
        return tone == "ok"
    }

    fun reset() {
        _data.update { it.copy(emailError = "") }
    }
}
```

`sources/RegisterViewModel.swift`:

```swift
import Foundation

@MainActor
final class RegisterViewModel {
    var data = RegisterData()
    var navigateTo: String? = nil
    private var seq = 0
    private let repository: UserRepository
    private var task: Task<Void, Never>? = nil

    init(repository: UserRepository) {
        self.repository = repository
    }

    func onSubmit() {
        guard !data.isSubmitting else { return }
        if data.email == "" {
            data.emailError = "@register_email_required"
            return
        }
        guard isStrong() else { return }
        seq += 1
        let current = seq
        data.isSubmitting = true
        data.errorVisibility = "gone"
        task = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.repository.createUser(email: self.data.email, password: self.data.password)
                guard current == self.seq, !Task.isCancelled else { return }
                self.navigateTo = "complete"
            } catch {
                if let e = error as? ApiError, e.status == 409 {
                    self.navigateTo = "login"
                } else {
                    self.data.errorVisibility = "visible"
                }
            }
            self.data.isSubmitting = false
        }
    }

    private func isStrong() -> Bool {
        let tone = PasswordStrength.of(data.password) == "weak" ? "danger" : "ok"
        data.strengthTone = tone
        return tone == "ok"
    }

    func reset() {
        data.emailError = ""
    }
}
```

`reset` は、どの契約のメソッドからも呼ばれず、どのテストも到達しない関数（範囲に入らない）。

`sources/PasswordStrength.kt`:

```kotlin
package fixture.helpers

object PasswordStrength {
    fun of(password: String): String {
        if (password.length < 8) return "weak"
        return "ok"
    }
}
```

`sources/PasswordStrength.swift`:

```swift
enum PasswordStrength {
    static func of(_ password: String) -> String {
        if password.count < 8 { return "weak" }
        return "ok"
    }
}
```

型だけの相手（17.3 のコンパイル・型検査と、web の 1 本の実行で使う。ミュータントは作らない）:

`sources/types/UserRepository.ts`（17.3 の web では `src/repositories/UserRepository.ts` に置く）:

```ts
export class ApiError extends Error {
  constructor(readonly status: number) {
    super("HTTP " + status);
  }
}

export interface UserRepository {
  createUser(email: string, password: string): Promise<void>;
}
```

`sources/types/register.test.ts`（17.3 の web では `tests/register.test.ts` に置く）:

```ts
import { describe, expect, it } from "vitest";
import { RegisterViewModel } from "../src/viewmodels/RegisterViewModel";

describe("register.onSubmit", () => {
  it("branch 2: data.email=\"\"", async () => {
    const pushed: string[] = [];
    const vm = new RegisterViewModel({ async createUser() {} }, { push: (path: string) => { pushed.push(path); } });
    await vm.onSubmit();
    expect(vm.data.emailError).toBe("@register_email_required");
    expect(pushed).toEqual([]);
  });
});
```

`sources/types/Repositories.kt`:

```kotlin
package fixture.repositories

class ApiError(val status: Int) : Exception("HTTP $status")

interface UserRepository {
    suspend fun createUser(email: String, password: String)
}
```

`sources/types/RegisterData.kt`:

```kotlin
package fixture.viewmodels

data class RegisterData(
    val email: String = "",
    val password: String = "",
    val isSubmitting: Boolean = false,
    val emailError: String = "",
    val strengthTone: String = "",
    val errorVisibility: String = "gone",
)
```

`sources/types/Types.swift`:

```swift
struct RegisterData {
    var email = ""
    var password = ""
    var isSubmitting = false
    var emailError = ""
    var strengthTone = ""
    var errorVisibility = "gone"
}

enum ApiError: Error {
    case server(Int, String)
    var status: Int {
        switch self {
        case .server(let code, _): return code
        }
    }
}

protocol UserRepository: Sendable {
    func createUser(email: String, password: String) async throws
}
```

### 17.2 ミュータターの単体試験

`test_verify_mutator_typescript.py`・`…_kotlin.py`・`…_swift.py`。範囲は `plan_scopes`（5.1）で作る。入力は、spec `{"metadata": {"name": "Register"}, "branchContracts": {"methods": {"onSubmit": {"branches": []}}}, "unitContracts": [{"target": "PasswordStrength", "cases": []}]}`、`run.inputs.files` = 17.1 の 2 つのパス（`role: "implementation"`）、`method_extents` は空。期待する範囲: 単位 `method:onSubmit` に `onSubmit`（深さ 0）と `isStrong`（深さ 1。TypeScript では `updateData` も深さ 1）、単位 `helper:PasswordStrength` に `of`（深さ 0）。`reset` と `constructor`・`init` はどの単位にも無い。ミュータントの期待値は次の表の (行番号, 演算子) の列と、順番を含めて**完全に一致**すること（順は 5.6。表は左から右、上から下にその順で書いてある）。`[E]` は `skipped_equivalent`。

**TypeScript（`RegisterViewModel.ts`、26 個、うち `[E]` 2）**

| 行 | ミュータント |
|---|---|
| 11 | `guard_off`、`cond_negate` |
| 12 | `guard_off`、`cond_negate`（D1 により `rel_swap` なし） |
| 13 | `field_drop`（`emailError`） |
| 16 | `guard_off`、`cond_negate` |
| 18 | `field_drop`（`isSubmitting`）、`literal`（`true`）、`field_drop`（`errorVisibility`）、`literal`（`"gone"`） |
| 20 | `call_drop` |
| 21 | `guard_off` [E]、`cond_negate` [E]（E1。D1 により `rel_swap` なし） |
| 22 | `call_drop` |
| 24 | `cond_negate`、`logic_swap`（`&&`）、`rel_swap`（`===`）、`literal`（`409`） |
| 25 | `call_drop` |
| 27 | `field_drop`、`literal`（`"visible"`） |
| 30 | `field_drop`、`literal`（`false`） |
| 34 | `cond_negate`（三項。D2 により分岐先の `literal` なし、D1 により `rel_swap` なし） |
| 35 | `field_drop` |

8 行目（`updateData` の本体）は範囲に入っているが、文が行の頭から始まっていないので箇所にならない。17 行目・36 行目は箇所なし。40 行目（`reset` の中）は範囲の外。

**TypeScript（`PasswordStrength.ts`、3 個）**: 3 行目に `guard_off`、`cond_negate`、`rel_swap`（`<` → `<=`）。

**Kotlin（`RegisterViewModel.kt`、23 個、うち `[E]` 2）**

| 行 | ミュータント |
|---|---|
| 18 | `guard_off`、`cond_negate` |
| 19 | `guard_off`、`cond_negate` |
| 20 | `field_drop`（`emailError`） |
| 23 | `guard_off`、`cond_negate` |
| 25 | `field_drop`（`isSubmitting`）、`literal`（`true`）、`field_drop`（`errorVisibility`）、`literal`（`"gone"`） |
| 28 | `call_drop` |
| 29 | `guard_off` [E]、`cond_negate` [E]（E1） |
| 30 | `call_drop` |
| 34 | `literal`（`409`）だけ（` is ` を含むので条件単位の箇所なし） |
| 35 | `call_drop` |
| 37 | `field_drop`、`literal`（`"visible"`） |
| 40 | `field_drop`、`literal`（`false`） |
| 45 | `cond_negate` |
| 46 | `field_drop` |

26 行目（`scope.launch { … }`）は後置のラムダを持つので箇所にならない。31〜32 行目は E3 で範囲の外。51 行目（`reset` の中）は範囲の外。

**Swift（`RegisterViewModel.swift`、26 個、うち `[E]` 4）**

| 行 | ミュータント |
|---|---|
| 16 | `guard_off`、`cond_negate` |
| 17 | `guard_off`、`cond_negate` |
| 18 | `field_drop` |
| 21 | `guard_off`、`cond_negate` |
| 24 | `field_drop`、`literal`（`true`） |
| 25 | `field_drop`、`literal`（`"gone"`） |
| 29 | `call_drop` |
| 30 | `guard_off` [E]・`cond_negate` [E]（1 つ目の clause、E1）、`guard_off` [E]・`cond_negate` [E]（2 つ目の clause、E2） |
| 31 | `field_drop` |
| 33 | `cond_negate`（2 つ目の clause）、`literal`（`409`） |
| 34 | `field_drop` |
| 36 | `field_drop`、`literal`（`"visible"`） |
| 39 | `field_drop`、`literal`（`false`） |
| 44 | `cond_negate`（三項） |
| 45 | `field_drop` |

22 行目（`+=`）、26 行目（右辺が後置のクロージャ）、27 行目（束縛の guard）は箇所にならない。`init` と 50 行目（`reset` の中）は範囲の外。

**Kotlin・Swift（`PasswordStrength.kt`・`PasswordStrength.swift`、3 個ずつ）**: 5 行目（Kotlin）・3 行目（Swift）に `guard_off`、`cond_negate`、`rel_swap`（`<` → `<=`）。

同じ試験ファイルで確かめること:

1. `before`・`after` が 5.3 の表のとおり（例: TypeScript 11 行目の `guard_off` は `before == "this.data.isSubmitting"`、`after == "(this.data.isSubmitting) && false"`。13 行目の `field_drop` は `before == 'emailError: "@register_email_required"'`、`after == ""`。22 行目の `call_drop` は `before == 'this.router.push("/complete")'`（`;` を含まない）、`after == ""`）。
2. ID が 5.5 のとおり（例: TypeScript 11 行目の `guard_off` の ID は `mutant_id("src/viewmodels/RegisterViewModel.ts", "method", "onSubmit", "guard_off", "this.data.isSubmitting", 0)` = `b95dff483afe4b5aa2826b80442452d3fa2bfed8`。`owner` は `{kind: "method", name: "onSubmit"}`）。`isStrong` の中の箇所の `owner` も `onSubmit`（5.5 の (2)）。
3. ファイルの先頭に空行を 5 行足しても、全ミュータントの ID が変わらず、`line` だけが 5 増える。11 行目の条件 `this.data.isSubmitting` を `this.data.isBusy` に変えると、11 行目の 2 つの ID だけが変わる（同じ持ち主・同じ演算子で `before` が `this.data.isBusy` の箇所はほかに無いので、ほかの `occurrence` は変わらない）。
4. `render_schema` の出力の行数が「元の行数 + スイッチの本文の行数」に等しい。ViewModel のファイルだけを 1 つの準備に入れて 6.1 の規則で番号を振ったとき、11 行目・18 行目・22 行目（Kotlin は 18・25 行目、Swift は 16・24 行目）の出力が 5.7 の例と文字列で一致する。
5. `render_plain` を全ミュータントに 1 つずつ当てた出力が、その 1 か所（と、消した要素に続くカンマ・消した文に続く `;`）以外は元と同じ。
6. 形ごとの小さな入力（表にして 1 行 1 件）で、5.3 の「飛ばす形」がそれぞれ箇所にならないこと: 束縛の guard（Swift 3 形、Kotlin の `?: return`）、ループの条件、代入を含む条件、`await`・`try` を含む Swift の clause、後置のクロージャを持つ呼び出し、`super.` の呼び出し、ログの文、右辺に関数リテラルを持つ代入、`inline` の関数、生成領域（`// >>> GENERATED_CODE_START`〜`END` と `// >>> GENERATED_DISPLAY_LOGIC_START`〜`END` の両方）の中、補間を含む文字列（`` `${a}` ``、Kotlin の `"$a"`・`"${a}"`、Swift の `"\(a)"`）、文字列やコメントの中の `if (…) return`。
7. 5.4 の E1〜E5 のそれぞれに、当たる入力 1 つと、似ているが当たらない入力 1 つ。
8. 5.6 の上限: `skipped_equivalent` でない箇所が 1,501 個できる入力で 1,500 個になり、深さの小さいものが残る。`skipped_equivalent` は数に入らず全部残る。
9. 入口のマーク: Swift の `func isValid() -> Bool { x == 1 }` を足した入力で、その関数に入口のマークが入らず（5.1 の `entry` が偽）、出力が `xcrun swiftc -parse` を通る（17.3 の Swift の区間）。`reset` にはマークが入る（範囲の外でも 12.2 のために入れる）。
10. `string_literals`: `"gone"// c` から `"gone"` の 1 つ、Kotlin の `"""visible"""`、Swift の `#"gone"#` がそれぞれ 1 つの文字列になる。`"a\"b"` は 1 つ。
11. `same_file_callees`（`source_scan.py`）: 自分を呼ぶ関数（再帰）と、互いに呼ぶ 2 つの関数で止まる。同じ名前の 2 つの多重定義が両方入る。`PasswordStrength.of(`・`repository.createUser(` はたどらない。2 つの道で届く関数の深さは短いほう。返す順は (深さ, `body_open`)。
12. `plan_scopes` の範囲なしの場合: ViewModel のファイルが `inputs.files` に無い、`find_method` が `None`、`via == "expression-body"`（Kotlin の `fun onTap() = …`）、`via == "callback-closure"`（`entry` が偽の `Scope` が 1 つ）。それぞれ 5.1 の文が出る。

### 17.3 スイッチ付きのソースがコンパイルできること

| ファイル | 方法 | 区間 |
|---|---|---|
| `test_verify_mutate_schema_web.py` | `tmp_path` に `src/viewmodels/RegisterViewModel.ts`・`src/helpers/PasswordStrength.ts`・`src/repositories/UserRepository.ts`・`tests/register.test.ts`（17.1）を置き、`node_modules` を固定した vitest（`fixtures/vitest-pin`）へのリンクにして、7.3 の設定を通して `tests/register.test.ts` を実行する。ベースライン（`JUI_MUTANT=0`）が成功し、到達の記録に `register.onSubmit > branch 2: data.email=""` のマークの行があること | 既存の vitest の区間（`test_branch_notices_reach_agent_runs.py` と同じ前提） |
| `test_verify_mutate_schema_kotlin.py` | `tests/_android_runtime.py` と同じ Kotlin コンパイラの呼び方（`classpath()`。コルーチンは `PINNED` に入っている）で、スイッチ付きの `RegisterViewModel.kt`・`PasswordStrength.kt` と、型だけの相手（`Repositories.kt`・`RegisterData.kt`）をコンパイルする。`-Werror` を付ける | `JSONUI_REQUIRE_ANDROID_JARS=1` の区間 |
| `test_verify_mutate_schema_swift.py` | `xcrun swiftc -typecheck -swift-version 6 -default-isolation MainActor` と `nonisolated` の両方で、スイッチ付きの `RegisterViewModel.swift`・`PasswordStrength.swift` と `Types.swift` を型検査し、エラー 0。`case` パターンの中の `literal`（`if case ApiError.server(401, _) = error { … }` を含む 1 関数を足した入力）と、17.2 の 9 の関数を足した入力も同じに通ること | `JSONUI_REQUIRE_DEFAULT_ISOLATION=1` の区間 |

### 17.4 通しの試験（共有アプリ `verify-app`）

共有の試験用アプリは 1 つ（10 章の Q8、00 章の 8.1 の I24）。入力は 09 §2 の `verify-app` の写し（`test_tools/tests/fixtures/verify-app/`）の `register`（14 行: `onSubmit` 1〜7、`onEmailChanged` 1〜4、`onPasswordChanged` 1〜3。単体テストは `PasswordStrength` の 4 ケース）。web は写しのまま実行できる。Android・iOS の実行できる部品（Gradle のプロジェクトのファイルと、Swift パッケージの `Package.swift`）は、ツールチェーンの既存の実行つきの試験の置き方（`tests/_android_runtime.py`・`tests/_ios_simulators.py` の流儀）に従ってツールチェーンの側に置き、試験が写しに足す。部品は 06 §19.3 の `test_tools/tests/_verify_native.py` の `copy_app`・`android_project`・`ios_package` を使う（`ios/Package.swift` は Swift tools 6.2、2 つのターゲットとも既定の隔離 MainActor。7.5.4 の I1 の前提）。

各試験の手順:

1. 写しを `tmp_path` の使い捨ての git リポジトリに置き、コミットする。`JSONUI_TEST_VERIFY_DIR`・`JSONUI_TEST_VERIFY_WORK_DIR` を `tmp_path` の中に向ける。web は `web/node_modules` を固定した vitest へのリンクにする（06 §19.4 と同じ）。Android・iOS は実行できる部品を足す（`android_project(app)`・`ios_package(app)`）。iOS の元にする機器は `tests/_ios_simulators.py` の作り方でこの試験が作り、その UDID を `JSONUI_TEST_VERIFY_IOS_UDID` で渡す（試験の機器は試験が消す）。
2. `jsonui-test verify run register --platform <p>` を実行し、終了コード 0 を確かめる（`run.json` は本物の `verify run` が書く）。
3. `jsonui-test verify mutate register --platform <p> --budget 0 --screen-budget 0` を実行する。

| ファイル | 区間 |
|---|---|
| `test_verify_mutate_e2e_web.py` | vitest の区間 |
| `test_verify_mutate_e2e_android.py` | `JSONUI_REQUIRE_ANDROID_GRADLE=1` の区間（Gradle とその依存がキャッシュに無ければ、この変数があるときは失敗、無いときは理由つきで skip。06 §19.4 と同じ） |
| `test_verify_mutate_e2e_ios.py` | `JSONUI_REQUIRE_IOS_SIMULATORS=1` の区間（`test_branch_harness_release_ios.py` と同じ実行の形） |

3 つに共通の期待（`<p>` はそのプラットフォーム。Android・iOS の実装は 09 §2.4.5 のとおり web と同じ文を同じ順で写したものなので、期待も同じ）:

1. `verify mutate` の終了コードは 1。標準出力の ` not detected ` を含む行はちょうど 1 つで、`verify mutate: register [<p>] onSubmit#3 not detected (6 mutants tried)`。6 は、行 3 のテストが到達する `onSubmit` の最初の 3 つの条件（`email === ""`、`passwordStrength === "weak"`、`isSubmitting`）の `guard_off` と `cond_negate`（前の 2 つは D1 で `rel_swap` なし）。どれを有効にしても、行 3 の `then`（`data.isSubmitting` が真）は変わらない（09 §2.4.1 の「設計の要点」）。
2. `mutation.json` が書かれ、01 §8.1 の `validate_record(doc, strict=True)` が `None`。`inputs` が `run.json` の `inputs` と等しい。`complete == true`。`rows` のキーの並びが `run.json` の `expected` と同じ（14 件）、`unit` のキーの並びが `run.json` の `unit` と同じ（4 件）。
3. `rows`: `onSubmit` の 3 は `detected: "no"`、`killer: null`、`mutantsTried: 6`。ほかの 13 行は `detected: "yes"`、`mutantsTried` が 1 以上で、`killer` は `mutants` の中の `status: "killed"` のミュータントの ID で、その `killedBy` にその行のキーがある。
4. `unit`: 4 件とも `detected: "yes"`。`killer` のミュータントの `owner` は `{kind: "helper", name: "PasswordStrength"}`。
5. `mutants`: `status` が `build_error`・`timeout`・`no_coverage` のものは 0 個。`if (this.data.isSubmitting) return;`（Kotlin・Swift は同じ役の行）の `guard_off` は `survived`。同じ条件の `cond_negate` は `killed` で、`killedBy` は `onSubmit` の 4〜7 のキーだけからなり、1 件以上。`killed` のミュータントは `killedBy` が 1 件以上、それ以外は空。
6. 15.1 の S1・S2・S7 が成り立つ。
7. もう一度 3 と同じコマンドを実行する: 標準出力に `verify mutate: register [<p>] cached — inputs <h7>, 14 rows, 4 unit cases`。`proc.run_native` を数える包みで、呼ばれたのは `locate_store` の git の 1 回だけ（`Engine.prepare`・`Engine.run` は 0 回）。
8. `web/src/viewmodels/RegisterViewModel.ts`（Android・iOS は同じ役のファイル）の `onPasswordChanged` の本体の最初の行の前に、コメントの行（`    // unchanged behaviour`）を 1 行足してコミットし、2 をやり直してから、3 に `--json` を付けて実行する。`pairs[0].carriedUnits == ["helper:PasswordStrength", "method:onEmailChanged", "method:onSubmit"]`。`rows`・`unit` の `detected`・`killer`・`mutantsTried` が 3・4 と同じ（ID は行番号を含まないので `killer` も同じ）。終了コード 1。
9. 続けて 3 に `--force --method onSubmit --json` を付けて実行する。`carriedUnits == ["helper:PasswordStrength", "method:onEmailChanged", "method:onPasswordChanged"]`、`complete == true`、`rows`・`unit` の `detected` が 3・4 と同じ。

### 17.5 そのほかの試験

| ファイル | 確かめること |
|---|---|
| `test_verify_mutate_strategy.py` | 10 章を純粋な関数として（偽の `Engine` で）。下の「戦略の試験の入力」と、その変形: 単位の範囲に作れたミュータントが 0 件で `not_applicable`（単体テストも、ヘルパークラスの範囲が 0 件で `not_applicable`）／作れたミュータントが全部 `build_error`・全部 `skipped_equivalent`・全部 `no_coverage`・どれもそのテストの到達の外、のそれぞれで `unknown`（`not_applicable` にしない）／到達が「不明」のテスト／同じ次の候補を持つテストが 9 個（8 個と 1 個に分かれる）／結果なしの再実行で `noverdict`／閉じのベースラインの失敗 |
| `test_verify_mutate_classify.py` | 9.2 の表の各行と S6。テストごとの時間切れ（3 つの実行系の失敗の文のサンプル）が `noverdict` になり、ほかの失敗の文は `killed` |
| `test_verify_mutate_engine_web.py`・`…_android.py`・`…_ios.py` | 偽の `proc.run_native` で argv・環境変数・`cwd`・`stdout_path` が 7.3.3・7.4.1・7.4.2・7.5.1・7.5.2 のとおりであること（S4 を含む。iOS は `-project`・`-workspace`・どちらも無い Swift パッケージの 3 形、`xcodebuildArgs` が最後、パッケージの解決の引数の 2 つの場合）。実行系の出力のサンプル（成功・失敗・一部だけ・無し・古い XML・テストごとの時間切れ）から `RunResult` が正しく作られること。7.6 の外し方（エラーのサンプル → 外れるミュータントの ID と入口のマークの集合。web の読み込みの失敗の `message` を含む） |
| `test_verify_mutate_preconditions.py` | 4 章の各場合（記録なし、読めない（理由コードが文に入る）、1 ファイルだけ違う、ファイルが無い、成功 0、`cached`、`--force`、`not-configured` の 2 つの状態）と、2.3 の表の文の完全一致 |
| `test_verify_mutate_cache.py` | 12 章: 同じハッシュでの続き、単位のハッシュの計算（入口に到達しない関数の本体だけを変えても同じ／到達する関数を変えると変わる／到達が「不明」なら空にしない／`unit-test` のファイルはその `target` の単位にだけ効く）、`OPERATOR_SET_VERSION` を変えると引き継がない、`--force --method` が選んだ単位だけを捨てる、壊れた状態ファイル、状態ファイルの書き込み（一時ファイルが残らない、権限 `0o600`） |
| `test_verify_mutate_record.py` | 14 章: キーと順、未確定のミュータントが載らない、`rows` のキーの集合が `run.expected` と同じ（このプラットフォームに無い行を書かない）、`not_applicable` の行、`_app`、範囲を作れなかった組、`before`・`after` の 200 文字の切り方、列が UTF-16 の符号単位（`"あ😀"` を含む行で）。書いた記録を 01 の `validate_record(strict=True)` に通して `None`。01 の共有サンプル（`valid/register.web.mutation.json`）を読んで、2.5 の数え方が合う |
| `test_verify_mutate_workdir.py` | 7.2: 除外リスト（`build` は Gradle のファイルの隣だけ、`.git` のファイル、`node_modules` のリンク、シンボリックリンクの写し方）、`clonefile` のシンボルが無いときの `shutil.copy2`（`ctypes` を差し替えて。macOS でなくても動く）、30 万個の上限、空きの文、死んだ pid の掃除、`lock.json` の無い古いディレクトリ、7.2.4 のパスの対応（`../` で始まる記録のパス、`cloneRoot` の外のファイル）、S5・S8 |
| `test_verify_mutate_config.py` | 1.3 の `load_mutate` の各検査の文（知らないキー、型、負の数、`cloneRoot` の絶対パス・リポジトリの外、`cloneExclude` の空文字列）と既定の値 |
| `test_verify_mutate_invariants.py` | S3（`--stop` が無い）、`verify/` の L2 のファイルに `subprocess` などのプロセスの起動が無いこと（06 §6.7 の試験と同じ走査） |
| `test_cli.py`（追記） | `verify mutate --help` が通る。2.1 の表の引数の誤り（`--method` と画面 2 つ、`--method` と `_app`、未知の画面、設定に無いプラットフォーム、宣言の無い `--method`・`--target`）が終了コード 2 で、その文。`--dry-run` が何も書かず 2.5 の `plan` を出す。`--json` の形（`error` を含む） |

**戦略の試験の入力**（`test_verify_mutate_strategy.py`）。単位は `method:onSubmit` 1 つ。テストは `run.expected` の順に r1 =（onSubmit, 1, null）、r2 =（onSubmit, 2, null）、r2a =（onSubmit, 2, "429"）、r3 =（onSubmit, 3, null）。全部 `eligible`。ミュータントはすべて深さ 0 で、同じファイルにある。偽の `Engine` はベースラインでは全テストを `passed` にする。

| ミュータント | 演算子 | 開始位置 | 到達するテスト | 失敗するテスト |
|---|---|---|---|---|
| m1 | `guard_off` | 10 | r1、r2、r2a、r3 | なし |
| m2 | `cond_negate` | 10 | r1、r2、r2a、r3 | r2、r2a、r3 |
| m3 | `field_drop` | 20 | r2、r2a | r2 |
| m4 | `literal` | 30 | r2a | r2a |
| m5 | `call_drop` | 40 | r3 | r3 |

期待（`families` は m1・m2 が 3、m3・m4・m5 が 1。`order` は r1: m1, m2／r2: m3, m1, m2／r2a: m3, m4, m1, m2／r3: m5, m1, m2）。実行の番号はミュータントを有効にした実行だけを数える（ベースラインの 2 回は数えない）:

| 実行 | 段 | ミュータント | テスト | 結果 |
|---|---|---|---|---|
| 1 | A | m1 | r1 | r1 成功 |
| 2 | A | m2 | r1 | r1 成功 |
| 3 | A | m3 | r2、r2a | r2 失敗、r2a 成功 |
| 4 | A | m4 | r2a | r2a 失敗 |
| 5 | A | m5 | r3 | r3 失敗 |
| 6 | B | m1 | r2、r2a、r3 | 全部成功 |
| 7 | B | m2 | r2、r2a、r3 | 全部失敗 |

- 最終の `rows`: r1 は `no`（`mutantsTried` 2、`killer` null）、r2 は `yes`（1、m3）、r2a は `yes`（2、m4）、r3 は `yes`（1、m5）。
- 最終の `mutants`: m1 `survived`、m2 `killed`（`killedBy` は r2、r2a、r3）、m3 `killed`（r2）、m4 `killed`（r2a）、m5 `killed`（r3）。`complete: true`。ベースラインは実行 1 の前と実行 7 の後の 2 回。
- `--rows-only` のとき: 実行は 5 回で終わり、閉じのベースラインは実行 5 の後。`mutants` に載るのは m3・m4・m5 だけ。`complete: false`（`rows-only`）。`rows` は上と同じ。
- 実行 2 の後で予算が尽きたとき: 閉じのベースラインは実行 2 の後。r1 は `no`、r2・r2a・r3 は `unknown`（`mutantsTried` 0）。`mutants` は空。`complete: false`（`budget`）。
- 閉じのベースラインで r3 が失敗にされたとき: r1〜r3 すべて `unknown`（`killer` null、`mutantsTried` は試した数）、`mutants` は確定したものが残る、`complete: true`（予算で打ち切っていない）、`--json` の `baselineUnstable: true`、その組の終了コード 3、もう一度実行すると cached にならない。

`dev-guide/release/run-suites.sh` に、17.4 の 3 本を区間として足す。06 §19.4 の区間と同じ書き方で、名前は `verify mutate (web)`・`verify mutate (Android)`・`verify mutate (iOS)`。それぞれ「実行した数・skip した数」を出し、Android・iOS は `JSONUI_REQUIRE_ANDROID_GRADLE=1`・`JSONUI_REQUIRE_IOS_SIMULATORS=1` を付けて動かす（変数があるのに実行できなければ失敗）。web は pin の `npm ci` の後。

---

## 18. 他の章への前提と、決まったこと

### 18.1 前提（相手の章と合っていなければ直す所）

1. 01 章: `mutants[].killedBy` の要素は行の形と単体テストの形の両方（01 §7 のとおり）。`mutants` には確定したミュータントだけが載り、`complete: false` のときは一部である。`run.command`・`run.exit` は `verify mutate` のコマンドとその終了コード（00 章の 8.1 の I6。01 §7 の文は直す）。`run.at`・`run.durationMs` は 14 章の意味（最初のベースラインの開始から閉じのベースラインの終わりまで。範囲が 1 つも作れなかった組は、`run.at` が前提の確認（4 章）を終えた時刻、`run.durationMs` が `0`）。`not_applicable` は単位の範囲に作れたミュータントが 0 件のときだけで、作れたものがあって試せたものが無ければ `unknown`（11.2・11.4）。入力の役割に `unit-test` がある（00 章の 8.2）。記録のディレクトリに、この章の `.mutate/`（状態ファイル）があってよい（名前の規則に合わないので読む側は無視する）。
2. 06 章: 1.2 の関数と値が取れる。`run.json` の `expected` に control の写しと、このプラットフォームに無い行は入らない。§3.2 の手順 3 が `test.verify` の `mutate` を予約のキーとして通す。§15.2 のツリーのロックを L2 も使う（シミュレーターのロックは使わない）。§7.1 の web の読み取りが `RawResult.titles` を埋める。単体テストのファイルの役割は `unit-test`。§20 の P1 の結果（と Q26 の代替の DerivedData の場所、`verify clean`）を 7.5.1 の 3 が使う。
3. 02 章と 06 §17（読む側）: `detected` の `not_applicable` と `unknown` は、どちらも未計測として数え、検証済みにしない。理由は `not_applicable` が「適用できるミューテーションがない」（`verify status` は `no applicable mutation`）、`unknown` が「未実行」（`mutation not run`）。検出が有効なのは `mutation.json` の `inputs.hash` が今の入力と一致するときだけ。
4. 09 章: 共有アプリ `verify-app` の `register` の web が、09 §2.4 の「設計の要点」のとおり（行 3 だけが検出されない）になる。Android・iOS の実行できる部品（ビルドのファイル）を、`verify run` と共通でツールチェーンの側に用意する（10 章の Q8）。
5. viz が「テストの実行」と数えるコマンドの判定（`jui_tools/tests/test_viz_which_commands_are_tests.py`）は変えない（10 章の Q25）。

### 18.2 決まったこと（以前の未決）

| 項目 | 決定 | 反映した所 |
|---|---|---|
| ミュータントを作れない行の値と見せ方 | 行は `not_applicable`（この行に適用できるミューテーションがない）。このプラットフォームに無い行は `rows` に書かない。ビューアと `verify status` は未計測に数える（00 章の 8.1 の I5） | 2.4、2.5、11.1、11.2、11.4、18.1 の 3 |
| `rel_swap` の `>`↔`>=` | 入れる（10 章の Q27） | 5.3.3 |
| `timeout` を検出に数えるか | 数えない。テストごとの時間切れも同じ（10 章の Q27） | 9.2 |
| 既定の対象プラットフォーム | 設定にある全部（10 章の Q27） | 2.1 |
| 偶然の失敗への備え | 1 回の失敗で検出とし、確かめ直さない。代わりにベースラインを最初と最後の 2 回走らせ、どちらかが失敗したらその組の結果は `unknown`（10 章の Q27） | 8 章、9.2、13 章 |
| 一時コピーの中のテストへのマーク | 1 行入れてよい（10 章の Q27） | 6.5 |
| 一時コピーの中の Gradle | `--no-daemon`（10 章の Q26） | 7.4.1 |
| viz がテストの実行と数えるか | 変えない（10 章の Q25） | 18.1 の 5 |
