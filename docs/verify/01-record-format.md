# 01 記録の形式（作業単位 R）

この章は、`jsonui-test verify run` と `jsonui-test verify mutate` が書き、ビューアが読む「検証の記録」の形式を、実装できる細かさで決める。扱うのは、置き場所と store key の計算（Python と Swift の両方）、ファイル名、書き込みと同時実行の規則、JSON Schema（draft 2020-12）、各フィールドの意味と作り方・読み方、行のキーと生成テストの名前の対応、入力ファイルの一覧と結合ハッシュ、版の規則、スキーマと共有サンプルの置き場所、壊れた記録を読んだときのビューアの振る舞いである。作業単位 R のうち、記録の形式・読み書き・共有サンプルを決める。R の残り（共有アプリ `tools/fixtures/verify-app` とその写し、`tools/verify-fixture.py`、記録の雛形）は 09 章の 1〜4 節、R の順番と完了の定義は 10 章の 2.1 にある。書く側（L1・L2）と読む側（V1）は、この章の関数と形をそのまま使う（00 章の 8.1 の I1）。ほかの章と形が食い違って見えるときは、この章が正である。

実装が済んだあとのスキーマの正本は、スキーマの正本のリポジトリの `schemas/verify-record.schema.json` である（§10）。形を変えるときは正本と写しを変える。この章の §5.2 は初版の出どころで、あとから書き換えない。

## 0. 用語と前提

| 語 | 意味 |
|---|---|
| 記録 | 1 画面 × 1 プラットフォーム × 1 種類（`run` か `mutation`）の JSON ファイル 1 つ |
| 書く側 | `jsonui-test verify run`（`run` の記録）と `jsonui-test verify mutate`（`mutation` の記録）。ビューアは記録を書かない |
| 読む側 | ビューア、`jsonui-test verify status`、`verify mutate`（`run` の記録を読む） |
| アプリのディレクトリ A | `jui.config.json` があるディレクトリ。ツールチェーンでは `jsonui-test` を実行したカレントディレクトリ（設定は `jsonui-cli: test_tools/jsonui_test_cli/cli.py:2496` の `_read_config_doc` がここから読む）。ビューアでは `Project.top + "/" + JApp.dir`（`Sources/Model.swift:396`。`dir` が空なら `Project.top`） |
| リポジトリのルート R | A を含む git の作業ツリーの最上位。A がサブモジュールの中なら、そのサブモジュールの最上位。記録の中のパスは、すべて R からの相対パス |
| 共通ディレクトリ C | そのリポジトリの git の共通ディレクトリ（`git rev-parse --git-common-dir` が指す場所）。linked worktree でも、もとのリポジトリの `.git` を指す |
| ツリー | ビューアがいま見ているチェックアウト（ディスク上のファイル） |
| 行のキー | 分岐テスト 1 本を指す 3 つ組 `(method, branch, also)`（§3） |
| 単体テストのキー | 単体テスト 1 件を指す 2 つ組 `(target, case)`（§3.5） |

実測で確かめたこと（macOS 27.2、APFS の大文字小文字を区別しないボリューム、git 2.54.0、Python 3.14.3）:

- Python の `os.path.realpath("/LIBRARY")` は `/LIBRARY` を返す（シンボリックリンクは解くが、大文字小文字は渡されたまま）。
- 同じパスに、libc の `realpath(3)` と `fcntl(fd, F_GETPATH)` は、どちらも `/Library` を返す（ディスク上のつづりに直る）。`/tmp` は 3 つとも `/private/tmp` になる。
- `git -C <大文字小文字を変えたパス> rev-parse --path-format=absolute --git-common-dir --show-toplevel` は、ディスク上のつづりの絶対パスを 2 行で返す。

## 1. 置き場所

記録はリポジトリの外に置く。場所は `<base>/<store key>/<ファイル名>`。

### 1.1 `<base>`

| | 決め方（上から順に、最初に当てはまったもの） |
|---|---|
| ツールチェーン | 1. 環境変数 `JSONUI_TEST_VERIFY_DIR` が `os.path.isabs()` で真ならその値。2. `Path.home() / ".local" / "state" / "jsonui-test" / "verify"` |
| ビューア | 1. コマンドラインの `--verify-dir DIR`（`~` を展開したあと `/` で始まるとき）。2. 環境変数 `JSONUI_TEST_VERIFY_DIR` が `/` で始まるならその値。3. `~/.local/state/jsonui-test/verify` を展開したもの |

- 既存の結果ファイルの基点と同じ作りにする（`jsonui-cli: jui_tools/jui_cli/viz/sources/test_results.py:55` の `results_base`）。相対パスや空の値は無視して既定に落ちる。XDG の変数は見ない。
- 既存の `results/` の**隣**であって、下ではない。`results/` の下は viz が起動時に掃除する（同 `:46`・`:90`）。
- `<base>` の直下の `_tmp/`・`_locks/` は 06 章（6.1）が実行ごとの一時ディレクトリとロックに使う。store key（16 桁の 16 進）とは名前が重ならない。読む側は `<base>/<store key>` しか開かない。
- ビューアに `--verify-dir` を足す理由: Finder や `open` から起動したアプリには、シェルの環境変数が届かない。環境変数で場所を変えている人は、`open … --args --verify-dir DIR` で同じ場所を渡す。試験もこのオプションでサンプルの置き場所を指す。
- 権限: ディレクトリは `0700`、ファイルは `0600`（記録にはソースの抜粋が入る）。`<base>` が無ければ書く側が `0700` で作り、`<base>/<store key>` も `0700` で作る（§2.2 の 4）。`<base>` より上の祖先（`~/.local/state/jsonui-test` など）は既定の権限のままでよい。すでにあるディレクトリの権限は変えない。

### 1.2 `<store key>`

`<store key>` = sha256( C のバイト列 + `0x0A` + rel のバイト列 ) の 16 進小文字の**先頭 16 桁**。

- C = 共通ディレクトリの絶対パスを「正しいつづり」（下の `canonical_dir`）に直したもの。
- rel = R から見た A の相対パス。区切りは `/`、前後に `/` を付けない。A と R が同じなら `.`（1 文字）。
- バイト列は、OS が返したパスの文字列をそのまま UTF-8 にしたもの。Unicode の正規化（NFC・NFD への変換）は**しない**。

手順（両方の実装で同じ）:

1. A を正しいつづりに直す: `A = canonical_dir(A)`。失敗したら「置き場所なし」（§1.5）。
2. A をカレントディレクトリにして、git を 1 回実行する: `git rev-parse --path-format=absolute --git-common-dir --show-toplevel`。
3. 標準出力を改行で分ける。ちょうど 2 行（末尾の改行のあとは空）でなければ「置き場所なし」。1 行目が共通ディレクトリ、2 行目が作業ツリーの最上位。
4. `C = canonical_dir(1 行目)`、`R = canonical_dir(2 行目)`。どちらかが失敗したら「置き場所なし」。
5. rel を作る。バイト列で比べる: A と R が等しければ `.`。A が「R + `/`」で始まれば、その後ろ。どちらでもなければ「置き場所なし」。
6. `key = sha256(C + "\n" + rel)` の先頭 16 桁。置き場所は `<base>/<key>`。

`canonical_dir`（ディレクトリのパスを、シンボリックリンクを解き、ディスク上の大文字小文字のつづりにした絶対パスに直す）:

| | 実装 |
|---|---|
| Python、`sys.platform == "darwin"` | `p = os.path.realpath(path)` → `fd = os.open(p, os.O_RDONLY)` → `raw = fcntl.fcntl(fd, fcntl.F_GETPATH, b"\0" * 1024)` → `os.close(fd)`（`finally` で）→ `os.fsdecode(raw.split(b"\0", 1)[0])` |
| Python、そのほかの OS | `os.path.realpath(path)`（大文字小文字を区別するファイルシステムを前提にする） |
| Swift | 既存の `realpathStr(_:)`（`Sources/Base.swift:351`。libc の `realpath(3)`） |

- `F_GETPATH` は通常ファイルにも使えるので、Python では 1 つの関数 `canonical_path` を作り、`canonical_dir = canonical_path` とする（§4.2 の手順 1 もこれを使う）。
- Python で `os.path.realpath` だけにしない理由: 冒頭の実測のとおり、大文字小文字が渡されたままになり、ビューア（`realpath(3)`）と違う文字列になる。ツールチェーンにある `real_case`（`jsonui-cli: shared/core/generation_manifest.py:108`）は使わない（祖先のディレクトリを全部読み、`str.lower()` で比べるので、OS の答えと一致する保証がない）。
- git の出力をもう一度 `canonical_dir` に通す理由: git はふつう正しいつづりを返すが、リポジトリを大文字小文字だけ変えて改名したあとの linked worktree は、`.git` ファイルに古いつづりが残る。

Python（`jsonui-cli: test_tools/jsonui_test_cli/verify/record.py`、新設）:

```python
BASE_ENV = "JSONUI_TEST_VERIFY_DIR"

@dataclass(frozen=True)
class StoreLocation:
    key: str          # 16 桁
    dir: Path         # <base>/<key>（まだ無くてもよい）
    repo_root: str    # R
    common_dir: str   # C
    app_rel: str      # rel

class VerifyStoreError(Exception):
    """置き場所を決められない。メッセージは英語 1 行。"""

def verify_base() -> Path:
    override = os.environ.get(BASE_ENV, "")
    if os.path.isabs(override):
        return Path(override)
    return Path.home() / ".local" / "state" / "jsonui-test" / "verify"

def store_key(common_dir: str, app_rel: str) -> str:
    data = os.fsencode(common_dir) + b"\n" + os.fsencode(app_rel)
    return hashlib.sha256(data).hexdigest()[:16]

_GIT_ENV_DROP = ("GIT_DIR", "GIT_WORK_TREE", "GIT_COMMON_DIR", "GIT_INDEX_FILE", "GIT_PREFIX", "GIT_NAMESPACE")

def locate_store(app_dir: str | os.PathLike) -> StoreLocation: ...
```

`locate_store` の中の git の呼び出し:

- プロセスの起動は `verify/proc.py` の `capture(argv, cwd=None, timeout_sec=120)`（06 章の 6.2 の形）を通す（`verify/` の中で起動の文を増やさない）。R は L1 より先に入るので、`verify/__init__.py`（空）と `verify/proc.py` は R が新設する。R が置く `proc.py` の範囲は §13.1 に書く。
- argv は `["env", "-u", "GIT_DIR", "-u", "GIT_WORK_TREE", "-u", "GIT_COMMON_DIR", "-u", "GIT_INDEX_FILE", "-u", "GIT_PREFIX", "-u", "GIT_NAMESPACE", "git", "-C", A, "-c", "core.fsmonitor=false", "--no-optional-locks", "rev-parse", "--path-format=absolute", "--git-common-dir", "--show-toplevel"]`。`env -u` を前に置くのは、git のフックの中から実行されたとき（`GIT_DIR` などが入っている）に別のリポジトリを答えないようにするため。`capture` は環境変数を受け取らないので、この形にする。
- 終了コードが 0 でなければ `VerifyStoreError("not inside a git work tree: <A>")`。行が 2 行でなければ `VerifyStoreError("unexpected git rev-parse output (git 2.31 or newer is required)")`（古い git は `--path-format=absolute` をそのまま 1 行として返すので 3 行になる）。
- `canonical_dir` が `OSError` を出したら `VerifyStoreError("cannot resolve <path>: <strerror>")`。
- パスに改行が入っているリポジトリは扱わない（手順 3 で行数が合わず「置き場所なし」になる）。

Swift（`Sources/VerifyRecord.swift`、新設。`VStore` の static 関数）:

```swift
struct VStoreLocation { let key: String; let dir: String; let repoRoot: String; let commonDir: String; let appRel: String }

extension VStore {
    static func base(_ o: Options) -> String {
        if let d = o.verifyDir, d.hasPrefix("/") { return d }
        if let e = ProcessInfo.processInfo.environment["JSONUI_TEST_VERIFY_DIR"], e.hasPrefix("/") { return e }
        return Viz.expand("~/.local/state/jsonui-test/verify")
    }
    static func key(commonDir: String, appRel: String) -> String {
        String(sha256Hex(Array(commonDir.utf8) + [0x0A] + Array(appRel.utf8)).prefix(16))
    }
    static func locate(appDir: String, base: String) -> VStoreLocation? { locateEx(appDir: appDir, base: base).loc }
    /// failure: git did not answer (a time-out, a failed start, too much output; 02 8.4.1). An exit code is an answer.
    static func locateEx(appDir: String, base: String) -> (loc: VStoreLocation?, failure: String?) {
        guard let a = realpathStr(appDir) else { return (nil, nil) }
        let args = ["rev-parse", "--path-format=absolute", "--git-common-dir", "--show-toplevel"]
        let g = gitRead(args, in: a)
        if g.status < 0 { return (nil, gitFailWhat(g, args)) }
        return (locateFrom(g.ok ? g.text : "", a: a, base: base), nil)
    }
    private static func locateFrom(_ out: String, a: String, base: String) -> VStoreLocation? {
        let lines = out.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard lines.count == 3, lines[2].isEmpty, let c = realpathStr(lines[0]), let r = realpathStr(lines[1]) else { return nil }
        let ab = Array(a.utf8), rb = Array(r.utf8)
        let rel: String
        if ab == rb { rel = "." }
        else if ab.count > rb.count + 1, ab.starts(with: rb), ab[rb.count] == 0x2F { rel = String(decoding: ab[(rb.count + 1)...], as: UTF8.self) }
        else { return nil }
        let k = key(commonDir: c, appRel: rel)
        return VStoreLocation(key: k, dir: base + "/" + k, repoRoot: r, commonDir: c, appRel: rel)
    }
}
```

- `gitRead` は、`cwd` を A にして `/usr/bin/git -c core.quotepath=false -c core.fsmonitor=false --no-optional-locks …` を実行し、終了コード（時間切れは −2、起動できないは −1、出力が大きすぎるは −3）と出力を返す。終了コードが 0 以上なら答えで、0 以外（リポジトリの外では 128）や「行が 3 つに分かれない」は置き場所なし（nil）。負の時だけ `failure` に `gitFailWhat` の文を入れる（02 の 2.2・8.4.1。覚えずに、次にモデルを作る時に聞き直す）。**`locate` が起こす git には、環境変数 `GIT_DIR`・`GIT_WORK_TREE`・`GIT_COMMON_DIR`・`GIT_INDEX_FILE`・`GIT_PREFIX`・`GIT_NAMESPACE` を渡さない**（Python の `locate_store` の `env -u …` と同じ 6 つ。これらが付いた環境から起動されると、A とは別のリポジトリを答えて store key が変わる）。`gitRead` は、この 6 つを含む決まった変数（章 04 の 3.1 の 1 の一覧）を落として起動する。一覧に無い `GIT_` の変数（`GIT_CEILING_DIRECTORIES` など）は、受け継いだまま残る。
- Swift の `String` の `==` と `hasPrefix` は Unicode の等価で比べるので使わない。上のとおり UTF-8 のバイト列で比べる。
- `locate` は git を起動する。メインスレッドの外で呼び、結果はアプリ（`JApp`）ごとに覚える（覚え方は 02 章の 2.2）。`locate` 自身はログを出さない。Python の `locate_store` と同じ値になることは、§14.3 の `tools/check-verify-locate.py` で確かめる。

### 1.3 例

`<key>` の列は、C と rel から上の式で計算した値（`printf '%s\n%s' C rel | shasum -a 256` の先頭 16 桁）。両方の実装の試験に使う（§11.6 の `vectors.json` に同じ値が入る）。

| # | 場面 | C | rel | `<key>` |
|---|---|---|---|---|
| 1 | リポジトリ `/work/shop`。アプリは最上位 | `/work/shop/.git` | `.` | `ef5f398d8a83af45` |
| 2 | 同じリポジトリ。アプリは `mobile/` | `/work/shop/.git` | `mobile` | `a9ecd40c4acffe28` |
| 3 | 同じリポジトリ。アプリは `apps/admin/` | `/work/shop/.git` | `apps/admin` | `0e7d747698a9a5d4` |
| 4 | `/work/shop` のサブモジュール `web`（アプリはその最上位） | `/work/shop/.git/modules/web` | `.` | `86025acbb9a2545f` |
| 5 | 上位リポジトリの linked worktree `fix-409` の中で初期化したサブモジュール `web` | `/work/shop/.git/worktrees/fix-409/modules/web` | `.` | `b9d53ba4e3d12f58` |
| 6 | ASCII でないパス。C = `/work/店/.git`（UTF-8: `2f 77 6f 72 6b 2f e5 ba 97 2f 2e 67 69 74`）、rel = `アプリ`（UTF-8: `e3 82 a2 e3 83 97 e3 83 aa`） | 左のとおり | 左のとおり | `12c054012adbbb36` |

例 1 の入力は 17 バイト: `2f 77 6f 72 6b 2f 73 68 6f 70 2f 2e 67 69 74 0a 2e`。sha256 の全体は `ef5f398d8a83af4549227f492a0cacc65f2739354a49763e3ae43028a42e79b0`。

同じ置き場所になる場面（どれも例 1 と同じ `<key>`）:

- `/work/shop` の linked worktree `/work/shop-wt/fix-409` の最上位にあるアプリ（共通ディレクトリは `/work/shop/.git` のまま）。
- `/link/shop` が `/work/shop` へのシンボリックリンクで、`/link/shop` から実行したとき。
- 大文字小文字を区別しないボリュームで、`/WORK/Shop` と打って入ったとき。

### 1.4 知っておく性質

- **worktree をまたいで 1 つ。** 同じリポジトリの worktree は同じ置き場所を使い、記録は「最新の 1 つ」だけである。worktree W で `verify run` を実行すると、記録は W の内容のものに置き換わる。内容の違う別の worktree を見ているビューアでは、入力のハッシュが合わなくなり「未計測」になる（誤って「最新」にはならない）。同じ内容なら、どの worktree から見ても「最新」になる。
- **サブモジュールは、そのサブモジュールのリポジトリで数える。** 上位リポジトリの worktree ごとにサブモジュールの git ディレクトリが別になる構成（例 5）では、置き場所も別になる。その worktree の中で `verify run` を実行するまで「未計測」になる。例 5 の C の形は §15 の試作で確かめた（2026-12-02、git 2.53.0: `S/web` は `S/.git/modules/web`、`wt/web` は `S/.git/worktrees/wt/modules/web`。2 つは違い、store key も違う）。
- **シンボリックリンクは先に解く。** A がリポジトリの外を指すシンボリックリンクなら、指した先のリポジトリで数える。
- **大文字小文字だけが違う画面名は区別できない**（区別しないボリュームでは同じファイル名になる）。生成テストのクラス名も同じになるので（`jsonui-cli: test_tools/jsonui_test_cli/branch_tests.py:3842` の `_pascal`）、ツールチェーンでも両立しない。
- **フォルダだけが違う同じ名前の画面も区別できない**（`settings/profile` と `account/profile` は、どちらも `profile.<platform>.run.json`）。生成テストのファイル名（web の `<screen>.branches.test.ts`、Android・iOS の `<P>BranchesTest`）も同じになるので、ツールチェーンでも両立しない。
- **サブモジュールだけを開いたプロジェクトでは、上位リポジトリのファイルを入力に持つ記録は未計測になる。** `../` で始まる入力（上位リポジトリの spec など）は、見ているプロジェクトの外を指すので `outside` になる（§8.3 の 3）。上位リポジトリを開けば判定できる。

### 1.5 置き場所を決められないとき

| 場面 | ツールチェーン | ビューア |
|---|---|---|
| A が git の作業ツリーの中にない（git が失敗する） | `VerifyStoreError`。`verify run`・`verify mutate`・`verify status` は終了コード 2（開始できない）で、標準エラーに `<コマンド>: cannot start — not inside a git work tree: <A>`（`<コマンド>` は `verify run`・`verify status`・`verify mutate`。06 章の 2.4・07 章の 2.1 の形） | `locate` が `nil`。そのアプリの記録は「記録なし」として扱う（§12） |
| A が、git の答えた作業ツリーのルート R の下にない（正規化したパスどうしで前方一致しない） | `VerifyStoreError`。終了コード 2 で、標準エラーに `<コマンド>: cannot start — <A> is not under the work tree root <R>` | `locate` が `nil`。上の行と同じ扱い |
| git が無い、または 2.31 より古い | 同じく終了コード 2。メッセージは上のとおり | 同上 |
| A が存在しない・開けない | 同じく終了コード 2 | 同上 |

git の外では記録を書かない理由: 記録の中のパスは R からの相対パスで、R が決まらないと書けない。

## 2. ファイル

### 2.1 名前

```
<screen>.<platform>.run.json         verify run が書く
<screen>.<platform>.mutation.json    verify mutate が書く
_app.<platform>.run.json             app contracts spec の単体テスト（verify run）
_app.<platform>.mutation.json        同（verify mutate）
```

- `<platform>` は `ios`・`android`・`web`。
- `<screen>` は spec のファイル名から `.spec.json` を除いたもの（`jsonui-cli: test_tools/jsonui_test_cli/branch_tests.py:356` の `_screen_of`）。親 spec と sub spec に分かれた画面は、親の名前（同 `:240`）。フォルダは含まない。ビューアの `JApp.specs` の要素は `settings/profile-edit` のようにフォルダを含むことがあるので（`Sources/Model.swift:406`）、記録を引くときは最後の `/` より後ろだけを使う。
- `_app` は予約。`_app` という名前の画面は記録できない（`verify run` はその画面を終了コード 2 で断る）。
- `<screen>` の形は §5.2 の `screen` の `pattern`: 1 文字以上、`.` で始まらない、`/`・NUL・改行を含まない。
- 名前を読むときの正規表現（Python の `re.fullmatch`・`NSRegularExpression` の完全一致。`\u0000` はどちらの正規表現でも NUL を表す）: `([^./\u0000\n][^/\u0000\n]*)\.(ios|android|web)\.(run|mutation)\.json`。画面名に `.` が入っていても、後ろの 3 つが固定なので一意に分かれる。
- 置き場所のディレクトリの中で、この正規表現に合わない名前（`.` で始まる一時ファイルを含む）は、読む側がすべて無視する。`verify mutate` は置き場所の下にサブディレクトリ `.mutate/`（状態ファイル `<screen>.<platform>.state.json`。07 の 12.3）を作る。これも名前が合わないので読む側は無視し、§2.4 の掃除（`<base>/<store key>` を丸ごと消す）で一緒に消える。
- `record_name(screen, platform, kind)` は、`screen` が上の形でない、`platform` が `ios`・`android`・`web` でない、`kind` が `run`・`mutation` でないとき `ValueError` を出す。`parse_record_name(record_name(s, p, k)) == (s, p, k)` が成り立つ（§14.1 の T15）。Swift の `recordName`・`parseRecordName` も同じ規則で、`recordName` は形に合わない引数に `nil` を返す。試験データは §11.6 の `recordNames`。
- 画面 × プラットフォーム × 種類ごとに 1 ファイルで、上書きする。履歴は持たない。

### 2.2 書き込み（`write_record`）

```python
MAX_RECORD_BYTES = 8 * 1024 * 1024

class VerifyRecordError(Exception):
    """記録を書けない・読めない。args[0] は §8.2 の理由コード。"""

def write_record(store_dir: Path, doc: dict) -> Path
```

手順:

1. `reason = validate_record(doc, strict=True)`（§8.1）。`None` でなければ `VerifyRecordError(reason)`。自分の出力がスキーマに合わないまま書くことはない。`screen` の形（`/` や `..` を含まない）もここで調べるので、置き場所の外に書くことはない。
2. `name = record_name(doc["screen"], doc["platform"], doc["kind"])`（§2.1 の形）。
3. `data = (json.dumps(doc, ensure_ascii=False, indent=2) + "\n").encode("utf-8")`。キーの順は `doc` の挿入順（書く側は §5.2 の `required` の順に組み立てる）。BOM は付けない。`len(data) > MAX_RECORD_BYTES` なら `VerifyRecordError("too-large")`。
4. `os.makedirs(store_dir.parent, mode=0o700, exist_ok=True)`、続けて `os.makedirs(store_dir, mode=0o700, exist_ok=True)`（Python の `os.makedirs` は `mode` を末端にしか使わないので、`<base>` と `<base>/<store key>` を 1 つずつ作る）。
5. 古い一時ファイルの掃除: `store_dir` の直下で、名前が `.` で始まり `.tmp` で終わり、更新時刻が 3600 秒より前のファイルを消す（失敗は無視）。
6. 一時ファイル `store_dir / f".{name}.{os.getpid()}.{secrets.token_hex(4)}.tmp"` を `os.open(…, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)` で作り、`data` を全部書き、`os.fsync(fd)`、`os.close(fd)`。
7. `os.replace(tmp, store_dir / name)`。
8. 6・7 で例外が出たら、一時ファイルを消して（失敗は無視）同じ例外を投げ直す。
9. 返り値は `store_dir / name`。

`os.replace` は同じディレクトリの中の `rename(2)` で、読む側には「古い完全なファイル」か「新しい完全なファイル」のどちらかしか見えない。ディレクトリの `fsync` はしない（電源断で記録が消えても「未計測」に戻るだけで、作り直せる）。

### 2.3 同時実行

| 場面 | 起きること | 決まり |
|---|---|---|
| 同じ名前を 2 つのプロセスが書く | それぞれ別の一時ファイルに書き、`rename` する。後から `rename` したほうが残る。混ざったファイルにはならない | ロックは取らない。どちらが残っても、内容が正しいかどうかは入力のハッシュが決める（ツリーと合わない記録は「未計測」になるだけ） |
| 書いている最中に読む | 読む側は、`rename` の前なら古いファイル、後なら新しいファイルを読む。開いたあとに `rename` されても、開いたファイルを最後まで読める | 読む側は 1 回 `open` して最後まで読む。途中で開き直さない。`mmap` しない |
| `run` は新しく、`mutation` は古い（片方だけ書き換わった瞬間） | 2 つの記録は別々に鮮度を判定する（§8.3）。古いほうは「未計測」になる | 2 つの記録の間の整合は取らない |
| 実行中に入力ファイルが書き換わる | テストが読んだ内容と、あとで取ったハッシュが食い違うおそれがある | 下の「実行の前後で同じ」の条件を、書く側が満たす |
| 一時ファイルを残してプロセスが死ぬ | `.<名前>.<pid>.<乱数>.tmp` が残る | 読む側は無視する。次に同じ置き場所へ書くプロセスが、1 時間より古いものを消す（§2.2 の 5） |

**実行の前後で同じ（書く側の条件）。** 記録に書く `inputs.files[].sha256` は、テストが実際に読んだ内容のハッシュでなければならない。実行の途中で入力が書き換わったかもしれないときは、記録を書かない（前の記録はそのまま残す）。どう確かめるか（いつ sha256 を取るか、更新時刻を見るか、やり直すか）と、利用者への知らせ方・終了コードは、`verify run` は 06 章の 9.4、`verify mutate` は 07 章の 4 章と 14 章が決める。`mutation` の記録の `inputs` は、始めに読んだ `run` の記録の `inputs` をそのまま写す（§7）。

### 2.4 大きさと掃除

- 記録 1 つは 8 MiB（8 × 1024 × 1024 バイト）まで。書く側は超えたら書かない（§2.2 の 3）。読む側は超えていたら読まない（理由コード `too-large`）。この値はビューアの既存の読み込みの上限（`Sources/Base.swift:357` の `safeRead` の `limit`）と同じ。
- 長い文字列は書く側が切る: `excerpt`・`before`・`after` は 200 文字、`failure.message` は 2000 文字（どちらも Unicode のコードポイントで数え、超えた分を捨てる。省略のマークは付けない。00 章の 8.1 の I3）。行数や件数は切らない。
- 目安: 分岐 60 行・入力 50 ファイル・実行されなかった分岐先 200 件・ミュータント 200 件の画面で、`run` が約 100 KB、`mutation` が約 100 KB。
- 画面や spec が消えたあとの記録は残る。読む側は、いまある画面の名前でしか引かないので害はない。掃除は `<base>/<store key>` を丸ごと消せばよい（記録は作り直せる）。ツールチェーンもビューアも、自分からは消さない。

## 3. 行のキーとテストの名前

### 3.1 行のキー

分岐の行に安定した ID は無い。キーは次の 3 つ。

| キー | 型 | 意味 |
|---|---|---|
| `method` | 文字列 | `branchContracts.methods` のキー（ViewModel のメソッド名か eventHandler の名前） |
| `branch` | 整数（1 以上） | そのメソッドの `branches` 配列の中の位置。1 始まりで、`{"note": …}` だけの行も数える（`jsonui-cli: test_tools/jsonui_test_cli/branch_tests.py:1485` の `Row.number`） |
| `also` | 文字列か `null` | `null` = その行そのもののテスト。`"503"` のような 3 桁 = その行の `alsoStatuses` が足した、そのステータスの写しのテスト |

- 1 つの行から、行そのもののテスト 1 本と、`alsoStatuses` のステータスごとに 1 本ができる。写しは行の番号を変えない（同 `:1882`〜`:1910`）。例: 2 行目に `"alsoStatuses": {"api.createUser": ["500", "503"]}` があれば、キーは `(onSubmit, 2, null)`・`(onSubmit, 2, "500")`・`(onSubmit, 2, "503")` の 3 つ。
- `note` だけの行、`platforms` でそのプラットフォームを外した行には、キーもテストも無い。
- 2 つのキーは、3 つの値がすべて等しいとき同じ。`also` の `null` と文字列は別。

### 3.2 キー → テストの名前

`n` = `branch` を 10 進で書いたもの（先頭に 0 を付けない）、`s` = `also` の 3 桁、`M` = `method`、`P` = 画面名を `_` で分け、各部分の先頭を大文字・残りを小文字にしてつないだもの（`_pascal`、同 `:3842`）。

| | 生成ファイル（1 画面 1 つ） | `describe` のブロック／クラス | テスト 1 本の名前 |
|---|---|---|---|
| web | `<screen>.branches.test.ts` | `describe("<screen>.<M>", …)` | `it` の題 = `branch <n>: <when の並び>`、写しは末尾に ` [+<s> via <scenario>]`（同 `:2100`・`:2260`） |
| Android | `<P>BranchesTest.kt` | `class <P>BranchesTest` | 関数名 = `<M> branch <n>`、写しは末尾に ` also <s>`（同 `:3989`） |
| iOS | `<P>BranchesTest.swift` | `nonisolated final class <P>BranchesTest: XCTestCase`（`jsonui-cli: test_tools/jsonui_test_cli/swift_isolation.py` の `xctest_class_header`。同 `:5152` が呼ぶ） | 関数名 = `test_<M>_branch_<n>`、写しは末尾に `_also_<s>`（同 `:5212`） |

実行系が出す名前（記録の `tests[].name` に入れる文字列）:

| | 出どころ | 例（キー `(onSubmit, 2, "500")`） |
|---|---|---|
| web | vitest の JSON reporter の `assertionResults[].fullName`（`ancestorTitles` と `title` を空白 1 つでつないだもの） | `register.onSubmit branch 2: api.createUser="default" [+500 via error_500]` |
| Android | Gradle の `TEST-*.xml` の `<testcase name="…">` | `onSubmit branch 2 also 500` |
| iOS | `xcresulttool get test-results tests` の Test Case の `name` | `test_onSubmit_branch_2_also_500()` |

- web の題のうち `<when の並び>` と `<scenario>` は、キーだけからは作れない（spec の `when` とモックのシナリオ名が要る）。ツールチェーンは生成器と同じコード（同 `:2260` の `_row_title`）で題を作り、**文字列の一致**で実行結果と突き合わせる。Android と iOS は、キーだけから名前の全体が決まる。
- 突き合わせの原則: キーが分かっているときは、名前を作って一致で比べる。§3.3 の正規表現で名前を分解するのは、キーがまだ無いとき（spec に無くなったテストを数える、ビューアが生成ファイルを走査する）だけ。

### 3.3 テストの名前 → キー

正規表現は Python の `re`・`NSRegularExpression` のどちらでも同じに動く書き方にしてある。名前付きグループは使わない。`\w` も使わない（Python の `\w` は `str.isalnum()` と `_`、ICU の `\w` は Alphabetic・Mark・Decimal_Number・Connector_Punctuation で、範囲が違う）。どの正規表現も完全一致で使う（Python は `re.fullmatch`。`re.match` と `$` の組み合わせは、末尾の改行 1 つを許してしまうので使わない）。

**上限**（Python と Swift で同じ。どちらも正規表現の前に調べる）: 名前（web は題）が 4,096 文字を超えるものは「分岐テストの名前ではない」とする（web の題の正規表現は、`[control: ` が何度も現れる長い題で、照合の手間が長さの 2 乗で増える）。`branch` の数が 9007199254740991（§8.1 の整数の上限）を超えるものも「分岐テストの名前ではない」とする（Swift の `Int` に入らない桁数で、2 つの実装の答えが割れないようにする）。ビューアの走査（§3.4）は、4,096 文字を超える行を飛ばす。

メソッド名の文字は `[A-Za-z_][A-Za-z0-9_]*`（ASCII の英字・数字・`_`）とする。Android・iOS の名前で、メソッド名の部分がこの形でないものは「分岐テストの名前ではない」になる（web はメソッド名を `ancestorTitles[0]` から取るので、この制限は無い）。書く側はキーから名前を作って一致で比べる（§3.2）ので、この制限で結果を取りこぼさない。ビューアの走査（§3.4）では、メソッド名がこの形でない行のテストは見つからず、その行の「テスト」は NG になる。

web。`ancestorTitles` がちょうど 1 つで、`<screen>.` で始まること。`method` はその後ろの全部。題に改行・復帰（U+000A・U+000D・U+0085・U+2028・U+2029）が 1 つでもあれば「分岐テストではない」とする（`.` が当たらない文字の範囲が 2 つの実装で違うので、正規表現の前に調べて除く）。題は次で分ける:

```
branch ([1-9][0-9]*): .*?(?: \[\+([1-5][0-9]{2}) via ([^\]]+)\])?( \[control: .*\])?
```

Android（`<testcase name>`）:

```
([A-Za-z_][A-Za-z0-9_]*) branch ([1-9][0-9]*)(?: also ([1-5][0-9]{2}))?( control)?
```

iOS（Test Case の `name`。末尾の `()` は実行系によって付く・付かないがある）:

```
test_([A-Za-z_][A-Za-z0-9_]*?)_branch_([1-9][0-9]*)(?:_also_([1-5][0-9]{2}))?(_control)?(?:\(\))?
```

| | `method` | `branch` | `also` | control の写し |
|---|---|---|---|---|
| web | `ancestorTitles[0]` から `<screen>.` を除いた残り | グループ 1 | グループ 2（無ければ `null`） | グループ 4 がある |
| Android | グループ 1 | グループ 2 | グループ 3（無ければ `null`） | グループ 4 がある |
| iOS | グループ 1 | グループ 2 | グループ 3（無ければ `null`） | グループ 4 がある |

- web の題の `when` の並びは、JSON の値（末尾は `"`・数字・`e`・`l`・`]`・`}` のどれか）か、`when` が空の行の `(empty when)` で終わる。ただし `when` の値が配列で、その最後の要素の文字列が ` [+503 via y` や ` [control: x` を含むとき（`data.tags=["x [+503 via y"]`）は、題の正規表現が写しや control と読み違える。書く側はキーが分かっていて、生成器と同じコードで作った題との一致で比べる（§3.2）ので影響しない。ビューアの走査（§3.4）では、その行のテストが写しと読まれ、行そのものの「テスト」が NG に見えることがある。
- iOS の `([A-Za-z_][A-Za-z0-9_]*?)` は最短一致。メソッド名に `_branch_2` のような並びが入っていても、完全一致の条件で正しく分かれる（例: `test_select_branch_2_branch_1()` は `method = select_branch_2`、`branch = 1`）。
- 先頭に 0 のある番号（`branch 01`）や、形に合わない名前は「分岐テストではない」として捨てる。
- 共有の試験データは §11.6 の `names`。

### 3.4 生成ファイルの行（ビューアが「テスト」の項目を判定するとき）

ビューアは実行結果ではなく、生成ファイルの行から「その行のテストがあるか」を判定する（「テスト」の項目。00 章の 3.2）。1 行ずつ（行末の `\r` を除いて）、次の正規表現に完全一致で当てる。

```
web の describe   describe\((".*"), \(\) => \{
web の it         [ ]{2}it\((".*"), async \(\) => \{
Android           [ ]{2}@Test fun `([A-Za-z_][A-Za-z0-9_]*) branch ([1-9][0-9]*)(?: also ([1-5][0-9]{2}))?( control)?`\(\) \{
iOS               [ ]{2}@MainActor func test_([A-Za-z_][A-Za-z0-9_]*?)_branch_([1-9][0-9]*)(?:_also_([1-5][0-9]{2}))?(_control)?\(\) \{
```

（`[ ]{2}` は行頭の空白 2 つ。左の列の名前は正規表現に含まない。）

- web のグループ 1 は JSON の文字列リテラル（生成器は `json.dumps(…, ensure_ascii=False)` で書く。同 `:2029`・`:2363`・`:2428`）。JSON として読んで中身を取り出し、`describe` の名前は `<screen>.<M>`、`it` の題は §3.3 の題の規則に当てる。`it` の行は、直前の `describe` の行のメソッドに属する。
- 出どころ: Android は同 `:3998`、iOS は同 `:5226`（`@MainActor` は `jsonui-cli: test_tools/jsonui_test_cli/swift_isolation.py:41`）。
- どのファイルがその画面のものかは、ファイルの 1 行目のマーク ``// @generated by `jsonui-test generate branch-tests <screen>…`` で決める（同 `:97`・`:6835`）。ファイル名の `P` から画面名は戻せない。走査のしかたは 02 章の 5 章。

### 3.5 単体テストのキー

| キー | 意味 |
|---|---|
| `target` | `unitContracts[].target`（クラス名） |
| `case` | `unitContracts[].cases[].name` |

名前との対応（`jsonui-cli: test_tools/jsonui_test_cli/unit_contracts.py:1764`・`:2542`〜`:2556`）: web は `describe("<target>")` の中の `it("<case>")`、Android は `class <target>ContractTest` の `@Test fun <case>()`、iOS は `class <target>ContractTests` の `func test_<case>()`。人が書くテストなので、別のクラスやファイルに置かれることがある。どのテストがどのキーにあたるかは、既存の `generate unit-stubs --check` と同じ解決（同 `:1777` の `_resolve_pairs`）に従う（06 章の 5.4）。記録の `unit[].name` は実行系が出した名前（web は `fullName`、Android は `<testcase name>`、iOS は Test Case の `name`）。

### 3.6 control の写し

`--condition-controls` を付けて生成したファイルには、名前の末尾が ` [control: …]`（web）・` control`（Android）・`_control`（iOS）のテストが入る（同 `:2284`）。これは行ではない（行と同じ動きを、失敗させずにもう一度実行して知らせを出すだけ）。記録の `tests`・`expected`・`rows` には**入れない**。ビューアも、生成ファイルを走査するとき数えない。

## 4. 入力ファイルとハッシュ

### 4.1 `inputs.files[].role`

| role | 入るファイル |
|---|---|
| `spec` | その画面の spec。親と sub に分かれた画面は親と全部の sub。`_app` の記録では app contracts spec |
| `generated-test` | その画面の生成済みの分岐テスト（§3.2 の生成ファイル） |
| `runtime` | 生成ファイルと同じディレクトリのランタイム（`jsonui-branch-runtime.ts`・`JsonuiBranchRuntime.kt`・`JsonuiBranchRuntime.swift`） |
| `harness` | 人が書くテスト側のファイル（単体テストのファイルを除く）: その画面のハーネス、ハーネスのディレクトリにある補助ファイル、条件フック（`branch-conditions.ts`・`BranchConditions.kt`・`BranchConditions.swift`） |
| `unit-test` | その画面（`_app` の記録では app contracts spec）の `unitContracts` を実装している単体テストのファイル（§3.5 の解決で、そのケースのテストがあると分かったファイル） |
| `mock` | その画面の生成テストのルートが使う `*.mock.json`（`generated/` のものと、重ねている手書きのもの） |
| `implementation` | 実装ファイル: その実行のカバレッジで 1 行でも実行された、プラットフォームのソースルート配下のファイル。先頭に `@generated` のある生成ファイルとテストは除く。カバレッジが取れなかった実行では、代わりに次の一覧を使う: ViewModel のファイル、spec の `dataFlow` のクラス名（`useCases`・`repositories`）と `unitContracts[].target` に一致するファイル、そのプラットフォームの `relatedFiles`（探し方は 06 章の 9.3） |

- `role` の値は上の 7 つだけ（書く側の厳しい検査の対象。§5.1 の表では、読む側にとっては開いた列挙）。
- 単体テストのファイルを `unit-test` にして入力に入れる理由: 入れないと、単体テストを書き換えても `unit` の結果が「最新」のままになる。`harness` と分けるのは、読む側（02 章）が「単体テストのファイル」を役割で見分けられるようにするため。
- 1 つのファイルが 2 つの role に当たるときは、次の順で先にあるほうを付ける: `spec` → `generated-test` → `runtime` → `harness` → `unit-test` → `mock` → `implementation`（上の表の順と同じ）。同じパスを 2 回書かない。
- OpenAPI の文書（設定 `mock.swagger` のファイル）は `inputs.files` に入れない。代わりに `responses.openapi` に path と sha256 を書く（§6.7）。API の定義を変えただけで全部の画面の記録が古くなるのを避けるためである。
- どのファイルを入力にするかの探し方は 06 章の 9 章。この章は、見つかったファイルの書き方を決める。

### 4.2 パスの書き方

記録の中のパス（`inputs.files[].path`・`scope.real[].path`・`extents[].path`・`unexecuted.branches[].path`・`mutants[].path`）は、すべて同じ形にする。

1. ファイルの絶対パスを、ファイル名まで含めて正しいつづりに直す: `canonical_path(path)`（§1.2 の `canonical_dir` と同じ作りで、ファイルにも使える。darwin では `os.path.realpath` のあとファイルを `os.open(p, os.O_RDONLY)` で開いて `F_GETPATH` を取る。ほかの OS は `os.path.realpath`）。シンボリックリンクは指す先になる。カバレッジの道具が import の書き方のままのつづり（`./registerViewModel`）を返しても、ディスク上のつづり（`RegisterViewModel.ts`）になる。
2. R（§1.2 の手順 4）からの相対パスにする（`os.path.relpath(path, R)`）。区切りは `/`。
3. できた文字列は次の形でなければならない: 空でない。`/` で始まらない・終わらない。空のセグメント（`//`）が無い。`.` だけのセグメントが無い。`..` のセグメントは**先頭にだけ**並んでよく（R の外のファイル。例: サブモジュールのアプリが上位リポジトリの spec を読む `../docs/screens/json/register.spec.json`）、ふつうのセグメントのあとには無い。ふつうのセグメントが 1 つ以上ある。NUL と改行を含まない。UTF-8 として正しい。
4. 3 に合わないパスになるファイルは入力にできない。`verify run` は開始できない（終了コード 2）。

Unicode の正規化はしない（OS が返したつづりのまま）。大文字小文字はディスク上のつづり（手順 1）。

```python
def canonical_path(path: str | os.PathLike) -> str                       # 手順 1。ファイルもディレクトリも。開けなければ OSError
def record_path(abs_path: str | os.PathLike, repo_root: str) -> str     # 手順 1〜3。合わなければ ValueError
def is_valid_record_path(path: str) -> bool                             # 手順 3 の検査だけ
```

ビューアの検査（`VStore.isValidRecordPath(_:)`）: `/` で分け、空のセグメント・`.` のセグメントが無いこと、先頭から続く `..` のあとに `..` が無いこと、`..` でないセグメントが 1 つ以上あること、NUL（U+0000）と改行（U+000A）が無いことを確かめる。正規表現にすると §5.2 の `repoPath` の `pattern` になる。

### 4.3 ファイルの sha256

ディスク上のバイト列そのままの sha256。16 進小文字 64 桁。改行の変換も BOM の除去もしない。シンボリックリンクは指す先の内容。

```python
def sha256_file(path: str | os.PathLike) -> str      # 64 KiB ずつ読む。読めなければ OSError
```

ビューア: `VStore.sha256Hex(file:) -> String?`。`CommonCrypto` の `CC_SHA256_Init`・`CC_SHA256_Update`・`CC_SHA256_Final` で 64 KiB ずつ読む（`import CommonCrypto`。libSystem に入っているので、`build.sh:33` の `swiftc` の行のリンクの指定は変えない。CryptoKit は足さない）。開けない・読めないときは `nil`。大きさの上限は設けない。

### 4.4 結合ハッシュ（`inputs.hash`）

1. `files` を `path` の **UTF-8 のバイト列の辞書順**（符号なし）で並べる。
2. 並べた順に、ファイルごとに次のバイト列をつなぐ: `path` の UTF-8 + `0x00` + `sha256`（ASCII 64 バイト）+ `0x0A`。
3. つないだ全体の sha256 を 16 進小文字 64 桁にしたもの。

`role` はハッシュに入れない。ファイルが 0 個なら、空のバイト列の sha256（`e3b0c442…7852b855`）。画面に出す「ハッシュ 25e9879」は、この値の先頭 7 桁。

```python
def combined_hash(files: Iterable[Mapping[str, str]]) -> str:
    h = hashlib.sha256()
    for f in sorted(files, key=lambda f: f["path"].encode("utf-8")):
        h.update(f["path"].encode("utf-8") + b"\0" + f["sha256"].encode("ascii") + b"\n")
    return h.hexdigest()

def build_inputs(entries: Iterable[tuple[str, str]], repo_root: str) -> dict:
    """entries = (絶対パス, role)。files を path のバイト順に並べ、{"hash": …, "files": […]} を返す。
    同じ path が 2 回あれば、§4.1 の表で上にある role の 1 つだけを残す。"""
```

```swift
static func combinedHash(_ files: [(path: String, sha256: String)]) -> String {
    let sorted = files.sorted { $0.path.utf8.lexicographicallyPrecedes($1.path.utf8) }
    var bytes = [UInt8]()
    for f in sorted { bytes += Array(f.path.utf8); bytes.append(0); bytes += Array(f.sha256.utf8); bytes.append(0x0A) }
    return sha256Hex(bytes)
}
```

Swift で `files.sorted { $0.path < $1.path }` と書かない（`String` の `<` はバイト順ではない）。書く側は、記録の `files` もこの順に並べて書く（読む側は順に頼らない）。

**例 A。** 3 つのファイル:

| path | 内容のバイト列 | sha256 |
|---|---|---|
| `a.txt` | `68 65 6c 6c 6f 0a`（`hello` と改行） | `5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03` |
| `B.txt` | 空（0 バイト） | `e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855` |
| `src/あ.ts`（`あ` は UTF-8 で `e3 81 82`） | `78`（`x` 1 文字） | `2d711642b726b04401627ca9fbac32f5c8530fb1903cc4db02258717921a4881` |

バイト順は `B.txt`（`42 …`）→ `a.txt`（`61 …`）→ `src/あ.ts`（`73 …`）。つなぐバイト列は 218 バイト:

```
B.txt<00>e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855<0a>
a.txt<00>5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03<0a>
src/あ.ts<00>2d711642b726b04401627ca9fbac32f5c8530fb1903cc4db02258717921a4881<0a>
```

（`<00>`・`<0a>` は 1 バイト。見やすさのための行の折り返しは入らない。）

結合ハッシュ = `ff1662d942cb5388fbd58d24a7fca0bb42a6bfd988b1ee584a470dcb3bca3ef9`（`printf 'B.txt\0%s\na.txt\0%s\nsrc/あ.ts\0%s\n' … | shasum -a 256` で確かめた）。

**例 B（並べ順の確認）。** 5 つのファイル、内容はどれも空（sha256 は `e3b0c442…7852b855`）。正しい順は `a-b.txt`（`2d`）→ `a.txt`（`2e`）→ `a/b.txt`（`2f`）→ `Ａ.txt`（U+FF21、UTF-8 `ef bc a1`）→ `😀.txt`（U+1F600、UTF-8 `f0 9f 98 80`）。

結合ハッシュ = `3b34cb1f47f196b34028938497335474d14e4c7ab730b9ef1c038ef0faa673b2`。

最後の 2 つを UTF-16 の符号単位の順（`😀` が先）で並べると `89542a1c51c5ac2d39a061a1fc78e1b887e32725d9f40ff937fe277918bbf837` になる。この値が出たら並べ順が違う。

### 4.5 「いまの入力」と比べる

読む側は、記録の `inputs.files` を 1 つずつ、見ているツリーの同じパスのファイルと比べる。手順は §8.3。全部が同じであることと、「記録の `files` のパスに、いまのファイルの sha256 を入れて §4.4 を計算した値が `inputs.hash` と等しい」ことは同じ意味である。`mutation` の記録も、自分の `inputs.files` で同じように比べる。`run` の記録の `responses.openapi` も同じ手順で比べるが、結果は API のレスポンスの四角にだけ効く（§6.7・§8.4）。

## 5. JSON Schema

### 5.1 方針

- スキーマは 1 つのファイルにする: `verify-record.schema.json`。`run` と `mutation` は `kind` で分かれ、共通の部品（キー、入力、位置）を `$defs` で共有する。形式名は `jsonui-verify-record`、`version` は 1。既存の `jsonui-test-results` のスキーマには手を入れない。
- **書く側は厳しく、読む側は緩く。** スキーマは書く側の約束で、どの object も `additionalProperties: false`、列挙はすべて `enum` にする。書く側は、スキーマに無いキーも値も書かない。読む側は次の 3 つだけ緩める。
  1. **知らないキーは無視する。** どの階層でも、スキーマに無いキーがあっても記録を無効にしない（そのキーを読まないだけ）。
  2. **開いた列挙の知らない値は受け取る。** 下の表の「開いた列挙」は、知らない値をそのままの文字列で持つ。「閉じた列挙」の知らない値は、記録全体を無効にする（理由コード `shape`）。
  3. **`extents[].armsTotal`・`armsUnexecuted` の `null` は受け取る。** 書く側は整数だけを書く（カバレッジが取れなかった実行では `extents` を `[]` にする。§6.6）。読む側は `null` を「その範囲の分岐先の数は未計測」として読む（下書きの形で書かれた記録を読めるようにするため。00 章の 8.1 の I7）。
- 既存の `jsonui-test-results` は、読む側が知らないキーを拒むので、キーを足すたびに書く場所を限る必要があった（`jsonui-cli: test_tools/jsonui_test_cli/report.py:33`〜`:45` のキーの一覧）。この形式では、上の 1 を読む側の義務にして、キーの追加で古い読む側が壊れないようにする。
- **検査の正は Python の定数と `validate_record`（§8.1）、Swift の `VStore.read`（§13.2）である。** スキーマのファイルを JSON Schema の検証の道具にかける試験は置かない（ツールチェーンの開発用の依存は pytest と pytest-cov だけで、正本のリポジトリにもスキーマを読む道具が無い。既存のスキーマも同じ扱い）。スキーマと定数のずれは §14.1 の T12 が止める: T12 は、キー・列挙・`const` に加えて、`pattern`・`minimum`・`minLength`・`maxLength`・`minItems`・`maxItems`・`null` を許すキーの一覧・`if`/`then`/`else` の条件の一覧を、スキーマのファイルから取り出して定数と比べる。

| 列挙 | 場所 | 読む側 |
|---|---|---|
| `kind` | 最上位 | 閉じている |
| `platform` | 最上位 | 閉じている |
| `status`（`passed`・`failed`・`skipped`） | `tests[]` | 閉じている |
| `status`（上の 3 つと `missing`） | `unit[]`（run） | 閉じている |
| `owner.kind`（`method`・`helper`） | `extents[]`・`unexecuted.branches[]`・`mutants[]` | 閉じている |
| `precision`（`arm`・`line`） | `unexecuted.branches[]` | 閉じている |
| `state` | `responses.ops[].statuses[]` | 閉じている |
| `by` | 同上 | 閉じている |
| `status` | `mutants[]` | 閉じている |
| `detected` | `rows[]`・`unit[]`（mutation） | 閉じている |
| `role` | `inputs.files[]` | 開いている（鮮度の判定は role を見ない） |
| `kind` | `unexecuted.branches[]` | 開いている（表示だけに使う） |
| `suppressed.rule` | 同上 | 開いている（`suppressed` が `null` でないことだけが判定に効く） |
| `tags[]`（`early-exit`・`defensive`・`logging`・`marker-without-reason`） | 同上 | 開いている（表示だけに使う） |
| `operator` | `mutants[]` | 開いている（表示だけに使う） |
| `method`（HTTP メソッド。`GET`・`POST` など） | `scope.mocked[]`・`responses.ops[]` | 開いている |

### 5.2 スキーマ

そのまま `verify-record.schema.json` として保存できる。

```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "https://jsonui.dev/schemas/verify-record.schema.json",
  "title": "JsonUI Verify Record",
  "description": "One record of `jsonui-test verify` for one screen on one platform. kind \"run\" is written by `verify run`, kind \"mutation\" by `verify mutate`. Stored outside the project as <base>/<store key>/<screen>.<platform>.<kind>.json; only the newest record of each name is kept. A writer emits exactly the keys defined here. A reader ignores keys it does not know, accepts unknown values of the enums marked OPEN, and reads a null armsTotal or armsUnexecuted of an extent as not measured; every other enum is closed. A key is removed, renamed or given another meaning, a required key is added, or a closed enum gains a value only with a new `version`.",
  "oneOf": [
    { "$ref": "#/$defs/runRecord" },
    { "$ref": "#/$defs/mutationRecord" }
  ],
  "$defs": {
    "runRecord": {
      "type": "object",
      "required": ["format", "version", "kind", "screen", "platform", "tool", "run", "inputs", "tests", "expected", "unit", "scope", "extents", "unexecuted", "responses"],
      "additionalProperties": false,
      "properties": {
        "format": { "const": "jsonui-verify-record" },
        "version": { "const": 1 },
        "kind": { "const": "run" },
        "screen": { "$ref": "#/$defs/screen" },
        "platform": { "$ref": "#/$defs/platform" },
        "tool": { "$ref": "#/$defs/tool" },
        "run": { "$ref": "#/$defs/run" },
        "inputs": { "$ref": "#/$defs/inputs" },
        "tests": {
          "type": "array",
          "items": { "$ref": "#/$defs/test" },
          "description": "One entry per branch test the runner reported for this screen's generated test file (condition controls excluded). Keys (method, branch, also) are unique."
        },
        "expected": {
          "type": "array",
          "items": { "$ref": "#/$defs/rowKey" },
          "description": "Every test the generator produces for this screen on this platform, in generator order. A key that is here and not in `tests` has no test result. Keys are unique."
        },
        "unit": {
          "type": "array",
          "items": { "$ref": "#/$defs/unitResult" },
          "description": "One entry per unitContracts case that applies to this platform. Keys (target, case) are unique."
        },
        "scope": { "$ref": "#/$defs/scope" },
        "extents": {
          "type": "array",
          "items": { "$ref": "#/$defs/extent" },
          "description": "Source ranges of ViewModel methods and of other classes, with the number of branch arms in each. Empty when unexecuted.measured is false."
        },
        "unexecuted": { "$ref": "#/$defs/unexecuted" },
        "responses": { "$ref": "#/$defs/responses" }
      }
    },
    "mutationRecord": {
      "type": "object",
      "required": ["format", "version", "kind", "screen", "platform", "tool", "run", "inputs", "complete", "mutants", "rows", "unit"],
      "additionalProperties": false,
      "properties": {
        "format": { "const": "jsonui-verify-record" },
        "version": { "const": 1 },
        "kind": { "const": "mutation" },
        "screen": { "$ref": "#/$defs/screen" },
        "platform": { "$ref": "#/$defs/platform" },
        "tool": { "$ref": "#/$defs/tool" },
        "run": { "$ref": "#/$defs/run" },
        "inputs": { "$ref": "#/$defs/inputs" },
        "complete": {
          "type": "boolean",
          "description": "true only when no mutant is undecided, no eligible test has untried candidates, no site was dropped at the 1,500-mutant cap of the screen and platform, and the run was neither --rows-only nor narrowed by --method/--target (unless every other unit was carried over complete). A failed closing baseline does not by itself make it false. Rows not finished are `unknown`."
        },
        "mutants": {
          "type": "array",
          "items": { "$ref": "#/$defs/mutant" },
          "description": "Every mutant that was generated and given a status. `id` is unique."
        },
        "rows": {
          "type": "array",
          "items": { "$ref": "#/$defs/mutationRow" },
          "description": "One entry per key of the run record's `expected`, the same set (a row this platform leaves out is not listed). Keys are unique."
        },
        "unit": {
          "type": "array",
          "items": { "$ref": "#/$defs/mutationUnit" },
          "description": "One entry per entry of the run record's `unit`. Keys are unique."
        }
      }
    },
    "screen": {
      "type": "string",
      "minLength": 1,
      "pattern": "^[^./\\u0000\\n][^/\\u0000\\n]*$",
      "description": "The screen id (the spec's basename without .spec.json; the parent's for a split screen), or \"_app\" for the app contracts spec. Equals the <screen> part of the file name."
    },
    "platform": {
      "type": "string",
      "enum": ["ios", "android", "web"],
      "description": "Equals the <platform> part of the file name."
    },
    "sha256": { "type": "string", "pattern": "^[0-9a-f]{64}$" },
    "sha1": { "type": "string", "pattern": "^[0-9a-f]{40}$" },
    "repoPath": {
      "type": "string",
      "pattern": "^(\\.\\./)*(?!\\.\\.?(/|$))[^/\\u0000\\n]+(/(?!\\.\\.?(/|$))[^/\\u0000\\n]+)*$",
      "description": "A file path relative to the root of the git work tree that contains the app, `/`-separated. `..` segments appear only at the front (a file outside that root)."
    },
    "methodName": {
      "type": "string",
      "minLength": 1,
      "description": "A key of branchContracts.methods."
    },
    "branchNumber": {
      "type": "integer",
      "minimum": 1,
      "description": "1-based position in the method's `branches` array; note-only entries are counted."
    },
    "alsoStatus": {
      "type": ["string", "null"],
      "pattern": "^[1-5][0-9]{2}$",
      "description": "null for the row's own test; the status for an alsoStatuses copy."
    },
    "rowKey": {
      "type": "object",
      "required": ["method", "branch", "also"],
      "additionalProperties": false,
      "properties": {
        "method": { "$ref": "#/$defs/methodName" },
        "branch": { "$ref": "#/$defs/branchNumber" },
        "also": { "$ref": "#/$defs/alsoStatus" }
      }
    },
    "unitKey": {
      "type": "object",
      "required": ["target", "case"],
      "additionalProperties": false,
      "properties": {
        "target": { "type": "string", "minLength": 1, "description": "unitContracts[].target." },
        "case": { "type": "string", "minLength": 1, "description": "unitContracts[].cases[].name." }
      }
    },
    "tool": {
      "type": "object",
      "required": ["name", "version"],
      "additionalProperties": false,
      "properties": {
        "name": { "const": "jsonui-test" },
        "version": { "type": "string", "minLength": 1, "description": "The toolchain version that wrote the record." }
      }
    },
    "run": {
      "type": "object",
      "required": ["at", "durationMs", "command", "exit"],
      "additionalProperties": false,
      "properties": {
        "at": {
          "type": "string",
          "pattern": "^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$",
          "description": "UTC, to the second. kind run: when the native test command was started. kind mutation: when the first baseline run of this screen and platform was started."
        },
        "durationMs": { "type": "integer", "minimum": 0, "description": "Elapsed real time in milliseconds. kind run: from `at` until the native commands for this record ended, builds included. kind mutation: from `at` until the last run for this screen and platform ended." },
        "command": {
          "type": "array",
          "minItems": 1,
          "items": { "type": "string" },
          "description": "kind run: argv of the native test command. kind mutation: the `jsonui-test verify mutate` command for this screen and platform, as argv."
        },
        "exit": { "type": "integer", "description": "kind run: exit code of the native test command; 124 when it timed out, 128 + N when signal N ended it. kind mutation: exit code of `verify mutate` for this screen and platform." }
      }
    },
    "inputs": {
      "type": "object",
      "required": ["hash", "files"],
      "additionalProperties": false,
      "properties": {
        "hash": {
          "$ref": "#/$defs/sha256",
          "description": "sha256 over `files` sorted by the UTF-8 bytes of `path`: for each file, path + 0x00 + sha256 + 0x0A."
        },
        "files": {
          "type": "array",
          "minItems": 1,
          "items": { "$ref": "#/$defs/inputFile" },
          "description": "Every file the result depends on. `path` is unique."
        }
      }
    },
    "inputFile": {
      "type": "object",
      "required": ["path", "role", "sha256"],
      "additionalProperties": false,
      "properties": {
        "path": { "$ref": "#/$defs/repoPath" },
        "role": {
          "type": "string",
          "enum": ["spec", "generated-test", "runtime", "harness", "unit-test", "mock", "implementation"],
          "description": "OPEN. What the file is to the run; not part of the hash."
        },
        "sha256": { "$ref": "#/$defs/sha256", "description": "sha256 of the file's bytes on disk." }
      }
    },
    "failure": {
      "type": "object",
      "required": ["message"],
      "additionalProperties": false,
      "properties": {
        "message": { "type": "string", "maxLength": 2000, "description": "The runner's first failure message, trimmed and cut at 2000 code points." }
      }
    },
    "test": {
      "type": "object",
      "required": ["method", "branch", "also", "name", "status", "durationMs", "failure"],
      "additionalProperties": false,
      "properties": {
        "method": { "$ref": "#/$defs/methodName" },
        "branch": { "$ref": "#/$defs/branchNumber" },
        "also": { "$ref": "#/$defs/alsoStatus" },
        "name": { "type": "string", "minLength": 1, "description": "The name the runner reported." },
        "status": { "type": "string", "enum": ["passed", "failed", "skipped"] },
        "durationMs": { "type": ["integer", "null"], "minimum": 0, "description": "null when the runner reported none." },
        "failure": { "oneOf": [{ "type": "null" }, { "$ref": "#/$defs/failure" }] }
      },
      "if": { "required": ["status"], "properties": { "status": { "const": "failed" } } },
      "then": { "properties": { "failure": { "$ref": "#/$defs/failure" } } },
      "else": { "properties": { "failure": { "type": "null" } } }
    },
    "unitResult": {
      "type": "object",
      "required": ["target", "case", "name", "status", "durationMs", "failure"],
      "additionalProperties": false,
      "properties": {
        "target": { "type": "string", "minLength": 1 },
        "case": { "type": "string", "minLength": 1 },
        "name": { "type": ["string", "null"], "description": "The name the runner reported; null when status is missing." },
        "status": {
          "type": "string",
          "enum": ["passed", "failed", "skipped", "missing"],
          "description": "missing: the case is declared for this platform and the runner reported no test for it."
        },
        "durationMs": { "type": ["integer", "null"], "minimum": 0 },
        "failure": { "oneOf": [{ "type": "null" }, { "$ref": "#/$defs/failure" }] }
      },
      "allOf": [
        {
          "if": { "required": ["status"], "properties": { "status": { "const": "failed" } } },
          "then": { "properties": { "failure": { "$ref": "#/$defs/failure" } } },
          "else": { "properties": { "failure": { "type": "null" } } }
        },
        {
          "if": { "required": ["status"], "properties": { "status": { "const": "missing" } } },
          "then": { "properties": { "name": { "type": "null" }, "durationMs": { "type": "null" } } },
          "else": { "properties": { "name": { "type": "string", "minLength": 1 } } }
        }
      ]
    },
    "owner": {
      "type": "object",
      "required": ["kind", "name"],
      "additionalProperties": false,
      "properties": {
        "kind": { "type": "string", "enum": ["method", "helper"], "description": "method: a ViewModel method. helper: any other class, as a whole." },
        "name": { "type": "string", "minLength": 1, "description": "The method name, or the class name." }
      }
    },
    "scope": {
      "type": "object",
      "required": ["measured", "real", "mocked"],
      "additionalProperties": false,
      "properties": {
        "measured": { "type": "boolean", "description": "true when `real` comes from this run's coverage; false when it is the fallback list." },
        "real": { "type": "array", "items": { "$ref": "#/$defs/scopeReal" } },
        "mocked": { "type": "array", "items": { "$ref": "#/$defs/scopeMocked" } }
      },
      "if": { "required": ["measured"], "properties": { "measured": { "const": false } } },
      "then": { "properties": { "real": { "items": { "properties": { "executedLines": { "type": "null" } } } } } },
      "else": { "properties": { "real": { "items": { "properties": { "executedLines": { "type": "integer" } } } } } }
    },
    "scopeReal": {
      "type": "object",
      "required": ["path", "executedLines"],
      "additionalProperties": false,
      "properties": {
        "path": { "$ref": "#/$defs/repoPath" },
        "executedLines": { "type": ["integer", "null"], "minimum": 0, "description": "Lines of the file the run executed; null when not measured." }
      }
    },
    "scopeMocked": {
      "type": "object",
      "required": ["op", "method", "path", "scenarios"],
      "additionalProperties": false,
      "properties": {
        "op": { "type": "string", "minLength": 1, "description": "The operation as rows name it after `api.`." },
        "method": { "type": "string", "enum": ["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"], "description": "OPEN." },
        "path": { "type": "string", "pattern": "^/[^\\n]*$", "description": "The endpoint path as the spec writes it." },
        "scenarios": { "type": "array", "items": { "type": "string" }, "description": "Scenario names the generated test can serve, in mock order." }
      }
    },
    "extent": {
      "type": "object",
      "required": ["path", "owner", "startLine", "endLine", "contracted", "armsTotal", "armsUnexecuted"],
      "additionalProperties": false,
      "properties": {
        "path": { "$ref": "#/$defs/repoPath" },
        "owner": { "$ref": "#/$defs/owner" },
        "startLine": { "type": "integer", "minimum": 1 },
        "endLine": { "type": "integer", "minimum": 1, "description": "Inclusive." },
        "contracted": { "type": "boolean", "description": "method: the name is a key of branchContracts.methods. helper: the name is a unitContracts target." },
        "armsTotal": { "type": "integer", "minimum": 0, "description": "Arms measured in the range, suppressed ones excluded. A reader also accepts null (not measured)." },
        "armsUnexecuted": { "type": "integer", "minimum": 0, "description": "Of those, the arms no test executed; equals the number of unsuppressed `unexecuted.branches` of this path and owner. A reader also accepts null (not measured)." }
      }
    },
    "position": {
      "type": "object",
      "required": ["line", "column"],
      "additionalProperties": false,
      "properties": {
        "line": { "type": "integer", "minimum": 1 },
        "column": { "type": ["integer", "null"], "minimum": 1, "description": "1-based, in UTF-16 code units from the start of the line; null for line precision." }
      }
    },
    "suppressed": {
      "type": "object",
      "required": ["rule", "reason"],
      "additionalProperties": false,
      "properties": {
        "rule": { "type": "string", "enum": ["generated", "compiler", "logging", "unreachable", "marker"], "description": "OPEN." },
        "reason": { "type": "string", "minLength": 1 }
      }
    },
    "unexecutedBranch": {
      "type": "object",
      "required": ["id", "path", "start", "end", "kind", "precision", "excerpt", "owner", "tags", "suppressed"],
      "additionalProperties": false,
      "properties": {
        "id": { "$ref": "#/$defs/sha1", "description": "Opaque to readers. Unique in the record." },
        "path": { "$ref": "#/$defs/repoPath" },
        "start": { "$ref": "#/$defs/position" },
        "end": { "$ref": "#/$defs/position", "description": "Exclusive (the first position after the arm). For line precision: the same line as `start`." },
        "kind": {
          "type": "string",
          "enum": ["if-then", "if-else", "if-implicit-else", "switch-case", "switch-default", "guard-else", "catch", "ternary-then", "ternary-else", "logical-rhs", "closure", "line-partial"],
          "description": "OPEN."
        },
        "precision": { "type": "string", "enum": ["arm", "line"] },
        "excerpt": { "type": "string", "maxLength": 200, "description": "The source line at start.line, trimmed, cut at 200 code points." },
        "owner": { "$ref": "#/$defs/owner" },
        "tags": { "type": "array", "items": { "type": "string", "enum": ["early-exit", "defensive", "logging", "marker-without-reason"] }, "uniqueItems": true, "description": "OPEN. Marks that do not suppress the arm, in this order; [] when none applies." },
        "suppressed": { "oneOf": [{ "type": "null" }, { "$ref": "#/$defs/suppressed" }], "description": "null: counts as a branch the spec does not have. Otherwise: noise, kept with its reason." }
      },
      "if": { "required": ["precision"], "properties": { "precision": { "const": "line" } } },
      "then": {
        "properties": {
          "kind": { "const": "line-partial" },
          "start": { "properties": { "column": { "type": "null" } } },
          "end": { "properties": { "column": { "type": "null" } } }
        }
      },
      "else": {
        "properties": {
          "start": { "properties": { "column": { "type": "integer" } } },
          "end": { "properties": { "column": { "type": "integer" } } }
        }
      }
    },
    "unexecuted": {
      "type": "object",
      "required": ["measured", "reason", "branches"],
      "additionalProperties": false,
      "properties": {
        "measured": { "type": "boolean" },
        "reason": { "type": ["string", "null"], "description": "Why nothing was measured (English, one line); null when measured." },
        "branches": { "type": "array", "items": { "$ref": "#/$defs/unexecutedBranch" } }
      },
      "if": { "required": ["measured"], "properties": { "measured": { "const": false } } },
      "then": { "properties": { "reason": { "type": "string", "minLength": 1 }, "branches": { "maxItems": 0 } } },
      "else": { "properties": { "reason": { "type": "null" } } }
    },
    "responseStatus": {
      "type": "object",
      "required": ["status", "state", "by", "reason", "branch"],
      "additionalProperties": false,
      "properties": {
        "status": { "type": "string", "pattern": "^[1-5]([0-9]{2}|XX)$", "description": "A response key of the operation in the OpenAPI document: a number or a range. `default` is not listed." },
        "state": { "type": "string", "enum": ["covered", "excluded", "uncovered", "unmeasured", "not-evaluated"] },
        "by": { "enum": ["unit", "unreachable", "unexpressible", null], "description": "excludedOutcomes `by`; null otherwise (an operation in unreachedOps is excluded with by null)." },
        "reason": { "type": ["string", "null"], "description": "excluded: the reason the spec gives. uncovered: partial, default-only or unattributed. unmeasured: no scenario. not-evaluated: why the row could not be bound. covered: null." },
        "branch": { "type": ["integer", "null"], "minimum": 1, "description": "The lowest-numbered row of viewModelMethod that covers the status; null unless covered." }
      },
      "allOf": [
        {
          "if": { "required": ["state"], "properties": { "state": { "const": "covered" } } },
          "then": { "properties": { "branch": { "type": "integer" } } },
          "else": { "properties": { "branch": { "type": "null" } } }
        },
        {
          "if": { "required": ["state"], "properties": { "state": { "const": "excluded" } } },
          "else": { "properties": { "by": { "type": "null" } } }
        }
      ]
    },
    "responseOp": {
      "type": "object",
      "required": ["op", "method", "path", "viewModelMethod", "statuses"],
      "additionalProperties": false,
      "properties": {
        "op": { "type": "string", "minLength": 1 },
        "method": { "type": "string", "enum": ["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"], "description": "OPEN." },
        "path": { "type": "string", "pattern": "^/[^\\n]*$" },
        "viewModelMethod": { "type": ["string", "null"], "description": "The contracted method that reaches the operation; null when none does." },
        "statuses": { "type": "array", "items": { "$ref": "#/$defs/responseStatus" }, "description": "Sorted by the UTF-8 bytes of `status`; `status` is unique. [] when the operation could not be measured at all (no mock, not in the OpenAPI documents, or an unbound endpoint)." }
      }
    },
    "openapiFile": {
      "type": "object",
      "required": ["path", "sha256"],
      "additionalProperties": false,
      "properties": {
        "path": { "$ref": "#/$defs/repoPath" },
        "sha256": { "$ref": "#/$defs/sha256", "description": "sha256 of the file's bytes on disk." }
      }
    },
    "responses": {
      "type": "object",
      "required": ["measured", "openapi", "ops"],
      "additionalProperties": false,
      "properties": {
        "measured": { "type": "boolean", "description": "false when contracts coverage did not evaluate this screen (it could not start, the screen has no branchContracts, or the record is _app)." },
        "openapi": {
          "type": "array",
          "items": { "$ref": "#/$defs/openapiFile" },
          "description": "The OpenAPI documents of the mock.swagger setting the result was computed from, sorted by the UTF-8 bytes of `path`; `path` is unique. Not part of `inputs`: a reader compares these alone to decide whether the API response squares are current. [] when measured is false."
        },
        "ops": { "type": "array", "items": { "$ref": "#/$defs/responseOp" } }
      },
      "if": { "required": ["measured"], "properties": { "measured": { "const": false } } },
      "then": { "properties": { "openapi": { "maxItems": 0 }, "ops": { "maxItems": 0 } } }
    },
    "killedBy": {
      "oneOf": [{ "$ref": "#/$defs/rowKey" }, { "$ref": "#/$defs/unitKey" }],
      "description": "A branch test (method, branch, also) or a unit test (target, case) that failed under the mutant."
    },
    "mutant": {
      "type": "object",
      "required": ["id", "path", "line", "column", "endLine", "endColumn", "owner", "operator", "before", "after", "status", "killedBy"],
      "additionalProperties": false,
      "properties": {
        "id": { "$ref": "#/$defs/sha1", "description": "Opaque to readers. Does not depend on line numbers." },
        "path": { "$ref": "#/$defs/repoPath" },
        "line": { "type": "integer", "minimum": 1 },
        "column": { "type": "integer", "minimum": 1, "description": "1-based, UTF-16 code units." },
        "endLine": { "type": "integer", "minimum": 1 },
        "endColumn": { "type": "integer", "minimum": 1, "description": "Exclusive." },
        "owner": { "$ref": "#/$defs/owner" },
        "operator": {
          "type": "string",
          "enum": ["guard_off", "cond_negate", "rel_swap", "logic_swap", "literal", "field_drop", "call_drop"],
          "description": "OPEN."
        },
        "before": { "type": "string", "maxLength": 200, "description": "The source text of the range, cut at 200 code points." },
        "after": { "type": "string", "maxLength": 200, "description": "What replaced it; empty when the range was removed." },
        "status": { "type": "string", "enum": ["killed", "survived", "no_coverage", "build_error", "timeout", "skipped_equivalent"] },
        "killedBy": { "type": "array", "items": { "$ref": "#/$defs/killedBy" }, "description": "Empty unless status is killed." }
      }
    },
    "mutationRow": {
      "type": "object",
      "required": ["method", "branch", "also", "detected", "killer", "mutantsTried"],
      "additionalProperties": false,
      "properties": {
        "method": { "$ref": "#/$defs/methodName" },
        "branch": { "$ref": "#/$defs/branchNumber" },
        "also": { "$ref": "#/$defs/alsoStatus" },
        "detected": { "type": "string", "enum": ["yes", "no", "unknown", "not_applicable"], "description": "not_applicable: no mutation applies to the code of this row." },
        "killer": { "oneOf": [{ "type": "null" }, { "$ref": "#/$defs/sha1" }], "description": "The id of a mutant in `mutants` whose killedBy holds this key; null unless detected is yes." },
        "mutantsTried": { "type": "integer", "minimum": 0, "description": "Mutants under which this test ran and passed or failed; mutants that did not compile, were skipped, or gave no result (timeout or crash) are not counted." }
      },
      "if": { "required": ["detected"], "properties": { "detected": { "const": "yes" } } },
      "then": { "properties": { "killer": { "$ref": "#/$defs/sha1" } } },
      "else": { "properties": { "killer": { "type": "null" } } }
    },
    "mutationUnit": {
      "type": "object",
      "required": ["target", "case", "detected", "killer", "mutantsTried"],
      "additionalProperties": false,
      "properties": {
        "target": { "type": "string", "minLength": 1 },
        "case": { "type": "string", "minLength": 1 },
        "detected": { "type": "string", "enum": ["yes", "no", "unknown", "not_applicable"] },
        "killer": { "oneOf": [{ "type": "null" }, { "$ref": "#/$defs/sha1" }] },
        "mutantsTried": { "type": "integer", "minimum": 0 }
      },
      "if": { "required": ["detected"], "properties": { "detected": { "const": "yes" } } },
      "then": { "properties": { "killer": { "$ref": "#/$defs/sha1" } } },
      "else": { "properties": { "killer": { "type": "null" } } }
    }
  }
}
```

### 5.3 スキーマで表せない規則

JSON Schema に書けないもの。「書く側」は必ず満たし、`validate_record(doc, strict=True)` が検査する。「読む側」の列が「検査する」のものは、破れていたら記録全体を無効にする（理由コードは括弧の中）。「検査しない」のものは、破れていても読む側は無効にしない（値をそのまま使うか、表示しないだけ）。

| # | 規則 | 読む側 |
|---|---|---|
| X1 | `kind`・`screen`・`platform` がファイル名の 3 つの部分と等しい | 検査する（`name`） |
| X2 | `inputs.files[].path` が §4.2 の形で、重複が無い | 検査する（`inputs`） |
| X3 | `inputs.hash` が、`files` から §4.4 で計算した値と等しい | 検査する（`inputs-hash`） |
| X4 | run: `tests`・`expected`・`unit` の中でキーが重複しない。`responses.openapi[].path` が重複しない。mutation: `mutants[].id`・`rows`・`unit` の中で重複しない | 検査する（`keys`） |
| X5 | mutation: `detected` が `yes` の `rows[]`・`unit[]` は、`killer` が `mutants` の中の id。`yes` でないものは `killer` が `null` | 検査する（`refs`） |
| X6 | どの object にも同じキーが 2 回無い（JSON の文法としては許されるが、読む実装によって先のものと後のものに割れる） | 検査する（`shape`。§8.1 の 4） |
| X7 | 整数の値は小数点も指数も無い 10 進で書き、絶対値が 2<sup>53</sup> − 1（9007199254740991）以下（`12`。`12.0`・`1e3`・`9007199254740992` ではない） | 検査する（`shape`） |
| X8 | スキーマの `if`・`then`・`else` の条件（`failed` のときだけ `failure` がある、`missing` のとき `name` が `null`、`measured` が偽のとき `reason` がある、`precision` が `line` のとき列が `null`、`covered` のときだけ `branch` がある、`excluded` でなければ `by` が `null`、`yes` のときだけ `killer` がある、`responses.measured` が偽のとき `openapi`・`ops` が空）のうち、X5 以外 | 検査しない |
| X9 | `maxLength`（`excerpt`・`before`・`after`・`failure.message`）、`tags` の値と順と重複、`run.command` が 1 つ以上 | 検査しない |
| X10 | `scope.measured` が真のとき、`scope.real` のパスの集合が `inputs.files` の `implementation` のパスの集合と等しい。`extents[].path`・`unexecuted.branches[].path`・`mutants[].path` は `inputs.files` にある | 検査しない |
| X11 | `extents[].startLine <= endLine`。`armsUnexecuted <= armsTotal`。同じ `path`・`owner` の `extents` の `armsUnexecuted` の合計は、同じ `path`・`owner` で `suppressed` が `null` の `unexecuted.branches` の数に等しい（1 つの owner が同じファイルの中で 2 つ以上の範囲に分かれることがあるので、範囲ごとではなく合計で比べる）。`unexecuted.measured` が偽なら `extents` は `[]` | 検査しない |
| X12 | `killer` のミュータントは `status` が `killed` で、その `killedBy` にこのキーがある。`killedBy` は `status` が `killed` のときだけ空でない（両方向: `killed` でなければ空、`killed` なら 1 つ以上。strict はどちらも調べる） | 検査しない |
| X13 | mutation の `rows` のキーの集合は、始めに読んだ `run` の記録の `expected` のキーの集合と等しい。`unit` も同じ | 検査しない（別のファイルとの関係） |
| X14 | 並べ順: `inputs.files`・`responses.openapi` は `path` のバイト順、`statuses` は `status` のバイト順で重複なし（§6.7）、`extents`・`unexecuted.branches`・`mutants` は §6.6・§7 の順 | 検査しない（読む側は順に頼らない） |
| X15 | `extents[].armsTotal`・`armsUnexecuted` が整数（`null` でない） | 検査しない（§5.1 の 3） |

## 6. `run` の記録の各フィールド

共通のキー（`format`・`version`・`kind`・`screen`・`platform`）は §2.1 と §9。

### 6.1 `tool`・`run`

| キー | 書く側 | 読む側 |
|---|---|---|
| `tool.name` | 常に `"jsonui-test"` | 使わない |
| `tool.version` | `jsonui_test_cli.__version__`（`jsonui-cli: test_tools/jsonui_test_cli/__init__.py:24`）。§11 のサンプルは固定の `"0.0.0"` で、リリース番号（`<VERIFY_RELEASE>`）とは関係ない | 表示だけ |
| `run.at` | ネイティブのテストコマンドを起動した時刻。UTC、秒まで、末尾 `Z`（`datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")`） | 表示（「12/02 10:14 に実行」のように、その端末の時間帯に直す。試験は `TZ=Asia/Tokyo`）。日時として正しいことは §8.1 の 9 で調べる。鮮度の判定には使わない |
| `run.durationMs` | `at` から、この記録のためのネイティブのコマンドがすべて終わるまでの経過時間（実時間。ビルドを含む）。整数のミリ秒 | 表示だけ |
| `run.command` | テストを実行したネイティブのコマンドの argv（シェルの引用はしない。配列のまま）。ビルドとテストが別のコマンドなら、テストのほう | 表示だけ |
| `run.exit` | そのコマンドの終了コード。時間切れは 124、シグナル N で終わったら 128 + N（06 章の 6.2） | 表示だけ。成功・失敗は `tests` で決める |

### 6.2 `inputs`

§4。読む側の使い方は §8.3。

### 6.3 `tests`

実行系が報告したテストのうち、この画面の生成ファイル（web）・クラス（Android・iOS）のもので、名前が §3 の形に合い、control の写しでないもの 1 本につき 1 つ。

| キー | 書く側 | 読む側 |
|---|---|---|
| `method`・`branch`・`also` | 行のキー（§3.1）。生成器と同じコードで作った名前との一致で決める（§3.2） | 行と結び付けるキー |
| `name` | 実行系が出した名前（§3.2 の 2 つ目の表） | 表示・コピー用。キーを `name` から作り直さない |
| `status` | 下の表 | `passed` だけが「最新」の OK の材料（§8.4） |
| `durationMs` | web: `duration`（ミリ秒）を `x` として `int(x + 0.5)`。Android: `time` 属性（秒）× 1000 を `x` として同じ式。iOS: `durationInSeconds` × 1000 を `x` として同じ式（0.5 は切り上げ。Python の `round()` は偶数への丸めなので使わない）。値が無い・負なら `null` | 表示だけ |
| `failure` | `status` が `failed` のときだけ `{"message": …}`。ほかは `null`。`message` は: web = `failureMessages[0]`、Android = 最初の `<failure>` か `<error>` の `message` 属性（無ければ要素の中身）、iOS = そのテストの節点の子孫を深さ優先でたどり、最初に当たる `nodeType == "Failure Message"` の節点の `name`（06 の 7.1 の iOS の 3 と同じ）。前後の空白を除き、2000 文字で切る。何も無ければ空文字列 | 部品の詳細の「最新の実行」に出す |

`status` の決め方:

| 実行系の値 | `status` |
|---|---|
| vitest の `assertionResults[].status` が `passed` | `passed` |
| 同 `failed` | `failed` |
| 同 `skipped`・`pending`・`todo` | `skipped` |
| Gradle の `<testcase>` に `<failure>`・`<error>`・`<skipped>` のどれも無い（`<system-out>` などほかの子はあってよい） | `passed` |
| 同 `<failure>` か `<error>` の子がある | `failed` |
| 同 `<skipped>` の子がある | `skipped` |
| xcresulttool の `result` が `Passed`・`Expected Failure` | `passed` |
| 同 `Failed` | `failed` |
| 同 `Skipped` | `skipped` |
| 上のどれでもない値 | `failed`（`failure.message` は `unrecognised result: <値>`） |

- 同じキーのテストが 2 回報告されたら 1 つにまとめる: `status` は悪いほう（`failed` > `skipped` > `passed`）、`durationMs` は合計（全部 `null` なら `null`）、`name` は最初のもの、`failure` は最初の `failed` のもの。
- `expected` に無いキーのテスト（spec から消えた行のテストが生成ファイルに残っている）も、報告されたなら入れる。読む側は、いまの spec に無いキーを使わない。
- 並べ順は実行系が報告した順。読む側は順に頼らない。
- コンパイルできなかった・時間切れで何も報告されなかったときは `[]`（`expected` の全部が「テストなし」になる）。

### 6.4 `expected`（作り方）

その画面のそのプラットフォームに、生成器が作るはずのテストのキーの一覧。生成器と同じコードで作る。

1. 画面の spec を読む（親と sub は合わせる。`jsonui-cli: test_tools/jsonui_test_cli/branch_tests.py:213` の `_load_spec`）。`branchContracts.methods` が無い・空なら `expected = []` で終わり。
2. `declarations = parse_declarations(spec)`（`jsonui-cli: test_tools/jsonui_test_cli/contract_declarations.py:192`）。そのプラットフォームが `effective_platforms(config_platforms, declarations.platforms)`（`branch_tests.py:1442`）に無ければ、この画面のこのプラットフォームの記録は**書かない**。
3. `bindings = collect_bindings(…)` を、生成器が呼ぶのと同じ引数で呼ぶ（`branch_tests.py:1842`。呼び出しは同 `:6683`）。
4. `bindings.errors` が空でなければ、期待の一覧を作れない。記録は書かない（生成器も同じ所で止まる。同 `:6688`）。終了コードは 06 章の 2.3。
5. `expected = [{"method": r.method, "branch": r.number, "also": (r.also[0] if r.also else None)} for r in bindings.rows]`。

- `bindings.rows` は、spec のメソッドの順 → `branches` の順 → 行そのもの → その行の `alsoStatuses` の写し、の順に並ぶ（同 `:1874`〜`:1910`）。`expected` はこの順のまま書く。読む側は順に頼らない。
- `note` だけの行と、`platforms` でこのプラットフォームを外した行は、`bindings.rows` に入らない（同 `:1878`〜`:1881`）。
- control の写しは `bindings.rows` に無い（あとで `with_condition_controls` が足す。同 `:6693`）ので、`expected` にも無い。

読む側: `expected` にあって `tests` に無いキーは「テスト結果が無い」（§8.4）。

### 6.5 `unit`

その画面の（合わせたあとの）spec の `unitContracts` のうち、このプラットフォームに当てはまるケース 1 件につき 1 つ（ケースの `platforms` が無いか、このプラットフォームを含む）。`_app` の記録では app contracts spec の `unitContracts`。宣言の順。

| キー | 書く側 | 読む側 |
|---|---|---|
| `target`・`case` | 単体テストのキー（§3.5） | ケースと結び付けるキー |
| `name` | 実行系が出した名前。`missing` のとき `null`（期待した名前は書かない） | 表示だけ |
| `status` | `tests` と同じ表。そのケースのテストが解決できない・実行系が報告しなかったときは `missing` | `passed` だけが「最新」の OK の材料。`missing` は「テスト結果が無い」 |
| `durationMs`・`failure` | `tests` と同じ。`missing` のとき `durationMs`・`failure` はどちらも `null` | `tests` と同じ |

- `missing` の理由（テストが見つからない、実行系が報告しなかった）は記録に書かない。`verify run` の標準エラーと `--json` に出す（06 章の 2.5。00 章の 8.1 の I2）。
- 宣言に無いテスト（実行はされたが、どのケースでもない）は入れない。

### 6.6 `scope`・`extents`・`unexecuted`

`scope`:

| キー | 書く側 | 読む側 |
|---|---|---|
| `measured` | この実行のカバレッジを読めて、`real` をそこから決めたとき `true` | `false` のとき、テスト範囲を示す所に「生成の仕様では HTTP だけがモック」と書く（03 章の 5.6・6.5） |
| `real[].path` | `measured` が真: カバレッジで 1 行でも実行された実装ファイル（`inputs.files` の `implementation` と同じ集合）。偽: §4.1 の `implementation` の行の代わりの一覧（これも `implementation` と同じ集合。`[]` にはしない） | 「範囲内: 実コードで動く」ファイル。部品との対応づけは 02 章の 6 章 |
| `real[].executedLines` | そのファイルで実行された行の数。web: `statementMap` の `start.line` のうち、`s` が 1 以上の文があるものの種類の数。Android: `<sourcefile>` の `<line>` で `ci` が 1 以上のものの数。iOS: `llvm-cov export` の `files[].summary.lines.covered`。`measured` が偽なら `null` | 表示だけ |
| `mocked[]` | 生成テストのルート 1 つにつき 1 つ（`jsonui-cli: test_tools/jsonui_test_cli/branch_tests.py:668` の `Route`）: `op` = `route.op`、`method` = `route.method`、`path` = `route.path`、`scenarios` = `list(route.scenarios)`。アプリ全体の side route も入れる。`_app` の記録では `[]` | 「モック」に出す操作とシナリオ |

`extents[]`（ソースの範囲と、その中の分岐先の数）:

| キー | 書く側 | 読む側 |
|---|---|---|
| `path` | その範囲があるファイル | ジャンプ先 |
| `owner` | `{"kind": "method", "name": <メソッド名>}` = ViewModel のメソッド 1 つ。`{"kind": "helper", "name": <クラス名>}` = ViewModel 以外のクラス 1 つ（UseCase・Repository・ヘルパークラス）の全体 | 部品と結び付ける（メソッドは名前、クラスはクラス名） |
| `startLine`・`endLine` | 宣言の行から閉じる行まで。1 始まり、両端を含む | 行数の表示、ジャンプ |
| `contracted` | `method`: その名前が `branchContracts.methods` のキー。`helper`: その名前がこの記録の `unitContracts` の `target` | 契約のない範囲の見分け（「分岐なし」か「検証なし」。00 章の 3.2） |
| `armsTotal` | その範囲で計測できた分岐先の数（整数）。`suppressed` の付いた分岐先は数えない | 0 なら「分岐なし」。`null`（§5.1 の 3）なら未計測 |
| `armsUnexecuted` | そのうち、どのテストも実行しなかった分岐先の数（整数。= 同じ `path`・`owner` で `suppressed` が `null` の `unexecuted.branches` の数） | 1 以上で、契約のない範囲なら「検証なし」。`null` なら未計測 |

- **`unexecuted.measured` が偽のとき、書く側は `extents` を `[]` にする**（範囲だけを載せて分岐先の数を `null` にする形は書かない。00 章の 8.1 の I7）。読む側は、`extents` が空のアプリの部品を「未計測」にする。
- 並べ順は `path` のバイト順、同じファイルの中は `startLine` の小さい順。読む側は順に頼らない。
- 載せるもの: (a) ViewModel のファイルにあるメソッドの全部（契約のあるものも無いものも）。(b) spec が名前を挙げるクラス（`dataFlow.useCases[].name`・`dataFlow.repositories[].name`・`unitContracts[].target`）でソースが見つかったもの。(c) その実行の実装ファイル（`inputs.files` の `implementation`）で宣言された、(a)(b) 以外のクラスの全体（`owner.kind: "helper"`、`contracted: false`）。spec に無いヘルパークラスの分岐先を「仕様にない分岐」として数えるため。(d) ただし、app contracts spec の `unitContracts[].target` のクラスを宣言するファイルの範囲と分岐先は、画面の記録（`_app` 以外）には載せない（`_app` の記録が持つ）。そのファイルも `inputs.files`（`implementation`）と `scope.real` には入る。範囲の探し方と分岐先の数え方（Android の行単位を含む）は 06 章の 11 章・12 章。
- 同じ `owner` が 2 つのファイルや 2 つの範囲に分かれていれば、範囲ごとに 1 つ書く。読む側は足し合わせる。
- 記録に無い `owner` は「未計測」。

`unexecuted`:

| キー | 書く側 | 読む側 |
|---|---|---|
| `measured` | カバレッジから分岐先の一覧を作れたとき `true` | `false` のとき、「仕様にない分岐」は未計測（0 件ではない） |
| `reason` | `measured` が偽の理由。英語 1 行（例: `@vitest/coverage-v8 is not installed`）。真なら `null` | 注記にそのまま出す |
| `branches[]` | 範囲（`extents`）の中にあって、どのテストも実行しなかった分岐先 1 つにつき 1 つ。雑音も消さずに `suppressed` を付けて入れる | `suppressed` が `null` のもの 1 件が「仕様にない分岐」の丸 1 つ。`suppressed` のあるものは丸にしない（件数だけ注記に出せる） |

`branches[]` の並べ順は `path` のバイト順、同じファイルの中は `(start.line, start.column)` の小さい順（列が `null` のものは 0 として扱う）。読む側は順に頼らない。

`branches[]` の中:

| キー | 意味 |
|---|---|
| `id` | 記録の中で一意な 40 桁。読む側は中身を解釈しない（比べるだけ）。作り方: sha1( `path` + `\n` + `owner.kind` + `\n` + `owner.name` + `\n` + `kind` + `\n` + `excerpt` + `\n` + 出現順 ) を UTF-8 で。出現順は、この 5 つが同じ分岐先の中で `(start.line, start.column)` の小さい順に 0 から振った番号を 10 進で書いたもの。行番号を含めないので、上の行が増減しても変わらない |
| `path` | ファイル |
| `start`・`end` | 分岐先の範囲。行は 1 始まり。列は 1 始まりで、**行頭からの UTF-16 の符号単位**で数える。`end` はその分岐先の最後の文字の次の位置（含まない）。計測の道具が返す範囲をこの数え方に直して書く（web の `if-then` は `if` 文の全体になる）。`precision` が `line` のときは、`start.line` と `end.line` が同じ行で、列はどちらも `null`（その行のどこかの分岐先、という意味） |
| `kind` | 分岐先の種類。`if-then`・`if-else`・`if-implicit-else`（`else` を書いていない `if` の、条件が偽の側）・`switch-case`・`switch-default`・`guard-else`・`catch`・`ternary-then`・`ternary-else`・`logical-rhs`（`&&`・`\|\|`・`??` の右側）・`closure`・`line-partial`（行単位の計測で、その行の分岐先の一部が実行されていない） |
| `precision` | `arm` = 分岐先 1 つを指している。`line` = 行までしか分からない（Android） |
| `excerpt` | `start.line` の行の、前後の空白を除いた文字列。200 文字で切る |
| `owner` | その分岐先が属する範囲（`extents` の `owner` と同じ形） |
| `tags` | 分岐先に付けるマーク。抑制はしない。値は次の 4 つで、当てはまるものをこの順に書く（当てはまらなければ `[]`。重複なし）: `early-exit`（本体の文がすべて `return`・`break`・`continue`）・`defensive`（本体の最初の文が `throw`、または規則 `unreachable` の呼び出し）・`logging`（規則 `logging` に合う）・`marker-without-reason`（理由の無い `jsonui-verify: ignore` のマークがある）。条件の細部は 06 章の 12.6。読む側は表示だけに使う（開いた列挙）。読む側は `tags` の形を検査しない（X9）: 配列でなければ `[]` として読み、文字列でない要素は無いものとして読む。`tags` のキーそのものが無いときは、必須のキーの欠けなので `shape` |
| `suppressed` | `null` = 雑音ではない。`{"rule": …, "reason": …}` = 雑音として抑えた。`rule` は次の 5 つで、上から順に当てはめた最初の 1 つ（条件の細部は 06 章の 12.6）: `generated`（生成コード）・`compiler`（コンパイラが作る分岐）・`logging`（ログだけの分岐先）・`unreachable`（到達しない前提の分岐先。`fatalError(…)`・`error(…)`・`assertNever(…)` など）・`marker`（ソースの `jsonui-verify: ignore <理由>` のマーク）。`reason` は英語 1 行。**早期 return、guard の else、再スロー（`throw`）の分岐先は抑制しない**（`tags` に `early-exit`・`defensive` を付けるだけで、`suppressed` は `null`。00 章の 8.1 の I4） |

列の数え方の例。次の行（行頭に空白 4 つ）の `if` 文が丸ごと 1 つの分岐先のとき:

```
    if (name === "山田") return;
```

`i` は 5 列目（`start.column` は 5）。`山`・`田` は UTF-16 で 1 単位ずつなので、`;` は 30 列目、`end.column` は 31。UTF-8 のバイトで数えると（`山`・`田` は 3 バイトずつ）`;` は 34 になるが、その数え方はしない。UTF-16 で 2 単位になる文字（絵文字など）は 2 と数える。

### 6.7 `responses`

既存の `contracts coverage`（`jsonui-cli: test_tools/jsonui_test_cli/contracts_coverage.py:509` の `evaluate_screen`）が、その画面・そのプラットフォームについて操作 × ステータスを 1 つずつ区分けしたものを、ステータス 1 つずつ残して写したもの。今の `evaluate_screen` の結果（`ScreenResult`）は区分ごとの件数と `uncovered` の一覧しか持たないので、06 章の 13.1 が区分けを 1 件ずつ残す `status_items` を足し、13.2 がそれをこの形に写す。

| キー | 書く側 | 読む側 |
|---|---|---|
| `measured` | `contracts coverage` がその画面を評価できたとき `true`。評価しなかったとき `false` で、`openapi` と `ops` は `[]`。評価しないのは: 開始できなかった（`mock.swagger` が無い など、終了コード 2 にあたる）、その画面に `branchContracts` が無い、`_app` の記録 | `false` なら API の部品の四角は未計測 |
| `openapi[]` | 評価に使った OpenAPI の文書（設定 `mock.swagger` が指すファイル）1 つにつき `{"path", "sha256"}`。`path` は §4.2 の形、`sha256` は §4.3。`path` のバイト順、重複なし | API のレスポンスの鮮度の判定だけに使う（下の「鮮度」） |
| `ops[]` | 「契約のあるメソッド × それが届く操作」1 組につき 1 つ。どのメソッドも届かない操作は `viewModelMethod` を `null` にして 1 つ | — |
| `ops[].op` | 操作の名前。行が `api.` のあとに書く名前（一意なら裸のメソッド名、そうでなければ `<Owner>.<method>`。`branch_tests.py:496`） | 表示 |
| `ops[].method`・`ops[].path` | エンドポイントの HTTP メソッド（大文字）とパス（spec の `endpoint` に書いたまま） | API の部品（`VERB /path`）と結び付ける |
| `ops[].viewModelMethod` | その操作に届く契約のあるメソッド。無ければ `null` | 「対応する分岐あり（onSubmit）」の括弧の中 |
| `statuses[]` | OpenAPI の文書がその操作に定義する応答のキー（`contracts_coverage.py:96` の `status_keys`）のうち、`default` 以外の全部。番号（`500`）か範囲（`5XX`）。`status` の UTF-8 のバイト順、重複なし。操作そのものを測れなかったとき（モックが無い、OpenAPI の文書に無い、どのメソッドにも結び付かないエンドポイント）は `[]` | 四角 1 つ = ステータス 1 つ。`[]` の操作は、API の部品の四角を未計測として出す |

`statuses[]` の `state` と、ほかのキー。1 つのステータスは、既存の `evaluate_screen` と同じ順（上の行から）で最初に当たった区分になる:

| 順 | `state` | 元の区分（`contracts_coverage.py`） | `by` | `reason` | `branch` |
|---|---|---|---|---|---|
| 0 | （載せない） | `default` の応答（`outside_required["na_default_response"]`） | — | — | — |
| 1 | `unmeasured` | モックにそのステータスを返すシナリオが無い（`outside_required["na_no_scenario"]`） | `null` | `no scenario` | `null` |
| 2 | `covered` | 行か `alsoStatuses` の写しが答えている（`breakdown["row"]`） | `null` | `null` | そのメソッドで、このステータスに答えている行のうち番号がいちばん小さいもの |
| 3 | `excluded` | `excludedOutcomes` の項目がある（`breakdown` の `unit`・`unreachable`・`unexpressible`） | その項目の `by` | その項目の `reason` | `null` |
| 4 | `not-evaluated` | その操作の行を束縛できなかった（`breakdown["not_evaluated"]`） | `null` | 理由の英語 1 行 | `null` |
| 5 | `uncovered` | どれにも当たらない（`breakdown["uncovered"]`） | `null` | そのメソッドの行がこの操作のほかのステータスに 1 つでも答えていれば `partial`、1 つも答えていなければ `default-only`（`uncovered[].kind`）。どのメソッドも届かない操作では `unattributed` | `null` |

どのメソッドも届かない操作（`viewModelMethod` が `null`）:

- 操作が `unreachedOps` にある（`outside_required["unreached_op"]`）: `default` 以外の各ステータスを `state: "excluded"`、`by: null`、`reason` = `unreachedOps` のその項目の `reason`、`branch: null` で書く。**`by` に `"unreachedOps"` のような値は書かない**（`by` は閉じた列挙）。読む側は「`excluded` で `by` が `null`」を unreachedOps の除外として扱う。
- そうでなければ、上の表の 1 か 5（`unattributed`）。

載せないもの:

- `default` の応答（既存の計算でも要求の外）。ビューアも、API の部品で `default` を四角にしない。
- そのプラットフォームでは呼ばれないエンドポイント（`outside_required["na_platform_excluded"]`。そのプラットフォームに無い画面は、そもそも記録を書かない）と、HTTP でないエンドポイント（`na_endpoints["non_http"]`）は、`ops` に載せない。
- `contracts baseline` のファイルとの突き合わせ（記録済みの課題かどうか）。

**鮮度。** OpenAPI の文書は `inputs.files` に入れない（§4.1）。文書だけを変えても、`run` の記録は古くならない。代わりに読む側は、`responses.openapi` の各ファイルを §8.3 と同じ手順でいまのツリーと比べ、1 つでも `changed`・`missing`・`outside` があれば、その画面のそのプラットフォームの **API の部品のレスポンスの四角だけ** を未計測にする（ほかの部品と行の「最新」には効かない）。全部同じなら、`statuses` をそのまま使う。API のレスポンスの鮮度はこの一覧**だけ**で決める: `run` の記録の `inputs` が合わない（記録が古い）ことは、API の四角には効かない（00 章の 3.2 の「最新」、8.2）。記録が読めない・無いときは、API の四角も未計測である（§8.4）。

同じ `(method, path)` の `ops` が複数あるとき（2 つのメソッドが同じ操作に届く）の四角のまとめ方は 02 章の 6.7。

## 7. `mutation` の記録の各フィールド

`tool`・`inputs` は `run` の記録と同じ（`inputs` は、始めに読んだ `run` の記録のものをそのまま写す。§2.3）。`run` の 4 つのキーは、ネイティブのコマンドではなく `verify mutate` そのものを表す（ネイティブの実行は何回もあり、1 つの argv にならない。00 章の 8.1 の I6、07 章の 14 章）:

- `run.at`: この画面・プラットフォームの最初のベースラインの実行を始めた時刻（UTC、§6.1 と同じ書き方）。
- `run.durationMs`: そこから、この画面・プラットフォームの最後の実行（閉じのベースライン）が終わるまでの経過時間（実時間。整数のミリ秒）。
- ミュータントの範囲が 1 つも作れなかった組（07 章の 14 章。ベースラインを行わずに書く）では、`run.at` はその組の前提の確認（07 章の 4 章）を終えた時刻（書き方は同じ）、`run.durationMs` は `0`。
- `run.command`: `["jsonui-test", "verify", "mutate", "<screen>", "--platform", "<platform>"]` に、指定された `--method`・`--target`・`--rows-only` を足したもの。`_app` の記録では `"<screen>"` が `"_app"`（07 の 2.1。`verify mutate` は `_app` を位置引数の画面 ID として受ける。`--app` という引数は無い）。
- `run.exit`: その画面・プラットフォームの組の終了コード（07 章の 2.4。シグナル N で終わったら 128 + N）。

| キー | 書く側 | 読む側 |
|---|---|---|
| `complete` | 次のすべてを満たすときだけ `true`（07 章の 13 章）: 未確定のミュータントが無い／試していない候補が残っている `eligible` なテストが無い／1,500 個の上限（07 章の 5.6）で落とした箇所が無い／`--rows-only` でない／`--method`・`--target` で絞っていない（絞ったときは、絞った外の単位が前回の完全な結果からすべて引き継がれていれば `true`）。閉じのベースラインの失敗だけでは `false` にしない | `false` のとき「途中で打ち切った」と注記する。行ごとの判定は `rows` のとおりに使う |
| `mutants[]` | 作って、結果を決めたミュータントの全部。打ち切りで試していないものは入れない | 表示用（どこにどんなバグを入れたか）。**検出の判定には使わない**（判定は `rows`・`unit` だけを読む） |
| `rows[]` | 始めに読んだ `run` の記録の `expected` のキー 1 つにつき 1 つ、同じ順。**`rows` のキーの集合は `expected` と同じ**で、このプラットフォームで `platforms` から外れた行・`note` だけの行・control の写しは書かない（`expected` に無いので。00 章の 8.1 の I5） | 行の「検出」の材料（§8.4） |
| `unit[]` | 同じく `run` の記録の `unit` 1 つにつき 1 つ、同じ順 | 単体テストのケースの「検出」の材料 |

`mutants[]` の並べ順は `path` のバイト順、同じファイルの中は `(line, column, operator)` の小さい順（`operator` は名前の文字列の順。4 つとも同じなら `id` の順）。書く側の検査（strict）は、この 4 つの組が逆順でないことを見る（同じ組が続くのは通す）。読む側は順に頼らない。

`mutants[]` の中:

| キー | 意味 |
|---|---|
| `id` | 記録の中で一意な 40 桁。読む側は解釈しない。作り方: sha1( `path` + `\n` + `owner.kind` + `\n` + `owner.name` + `\n` + `operator` + `\n` + `before` + `\n` + 出現順 ) を UTF-8 で。出現順は、この 5 つが同じミュータントの中で `(line, column)` の小さい順に 0 から振った番号を 10 進で書いたもの。行番号を含めない |
| `path`・`line`・`column`・`endLine`・`endColumn` | 書き換えた範囲。もとのファイル（`inputs` のハッシュの内容）での位置。行と列は 1 始まり、列は UTF-16 の符号単位、終わりは含まない（§6.6 と同じ数え方） |
| `owner` | 範囲が属するメソッドかクラス（`extents` と同じ形） |
| `operator` | `guard_off`（早期 return が効かない）・`cond_negate`（条件の反転、三項の分岐先の入れ替え）・`rel_swap`（`==`↔`!=`、`<`↔`<=`、`>`↔`>=`）・`logic_swap`（`&&`↔`\|\|`）・`literal`（`true`↔`false`、`"visible"`↔`"gone"`、ステータス N→N+1）・`field_drop`（状態の書き込みを 1 つ落とす）・`call_drop`（画面遷移や戻り値のない呼び出しを落とす） |
| `before`・`after` | 範囲のもとの文字列と、置き換えたあとの文字列。それぞれ 200 文字で切る。落としたときの `after` は空文字列 |
| `status` | `killed` = このミュータントで 1 本以上のテストが失敗した。`survived` = 届くテストを実行して、どれも失敗しなかった。`no_coverage` = その場所に届くテストが無い（実行していない）。`build_error` = コンパイルできなかった（検出に数えない）。`timeout` = 実行が制限時間を超えた（検出に数えない）。`skipped_equivalent` = 既知の等価パターンなので飛ばした |
| `killedBy[]` | このミュータントで失敗したテストのキー。分岐テストは `{"method", "branch", "also"}`、単体テストは `{"target", "case"}`。その行で最初に失敗した時点で次へ進むので、失敗するテストの全部とは限らない。`status` が `killed` のときだけ空でない。**読む側の見分け方**: 要素に `method` のキーがあれば行のキー（`branch`・`also` が要る。無ければ形の誤り）、`method` が無ければ単体テストのキー（`target`・`case` が要る）。読む側は知らないキーを無視してからこの規則で決める（§5.1）。書く側の検査（strict）は、スキーマのとおり、どちらかの形にちょうど合うものだけを通す |

`rows[]` の中:

| キー | 意味 |
|---|---|
| `method`・`branch`・`also` | 行のキー |
| `detected` | 下の表 |
| `killer` | `detected` が `yes` のとき、この行のテストを失敗させたミュータントの `id`（`mutants` の中にある）。ほかは `null` |
| `mutantsTried` | この行（単体テスト）の検出を決めるために、このテストを実行して成功か失敗の結果が出たミュータントの数（コンパイルできなかったもの・飛ばしたもの・時間切れや異常終了で結果が出なかったものは数えない。行の検出が決まった後に、`mutants` の `status`・`killedBy` を埋めるために行う追加の実行（07 章の 10.4）も数えない） |

| `detected` | 書く条件 |
|---|---|
| `yes` | 最初と最後のベースラインでこのテストが成功し、範囲内のミュータントのどれかで失敗した |
| `no` | 最初と最後のベースラインで成功し、**この行の範囲のミュータントを全部試して**、どれでも失敗しなかった（`mutantsTried` は 1 以上）。打ち切りで全部試せなかった行に `no` は書かない |
| `unknown` | 判定できない（読む側の理由は「未実行」）: ベースラインで成功していない（失敗・スキップ・結果なし）、全部試す前に予算が尽きた、作れたミュータントはあるが試せたものが無い（全部がコンパイルできない・時間切れ・既知の等価パターン・届くテストが無い） |
| `not_applicable` | この行に適用できるミューテーションがない（読む側の理由は「適用できるミューテーションがない」）: この行の範囲に、演算子が当てはまる箇所が 1 つも無く、作れたミュータントが 0 件。`mutantsTried` は 0 |

- **ベースラインは、その画面・プラットフォームの最初と最後の 2 回走らせる**（10 章の 5 節の Q27。手順は 07 章の 8 章）。どちらかで、それまで成功していたテストが成功しなかったら、その画面・プラットフォームの `rows` と `unit` は全部 `unknown`（`killer` は `null`、`mutantsTried` は実際に試した数のまま）にする。`complete` は上の表の条件（07 章の 13 章）だけで決め（閉じのベースラインの失敗だけでは `false` にしない）、`mutants` は結果を決めたものをそのまま残す（表示用。検出の判定には使わない）。
- 時間切れ（`timeout`）のミュータントは、検出に数えない。

`unit[]` は `rows[]` と同じ作りで、キーが `target`・`case`。`detected` も `rows[]` と同じ 4 つ（`yes`・`no`・`unknown`・`not_applicable`）で、同じ条件で書く（そのヘルパークラスの範囲に作れたミュータントが 0 件なら `not_applicable`）。

行の範囲（どのミュータントがその行の対象か）、試す順、予算は 07 章（5.1・10 章・13 章）。

## 8. 読む側の規則

### 8.1 検査の順（`validate_record` と `VStore.read`）

1 つの記録は、全体が読めるか、全体が無効かのどちらかにする（一部だけ使うことはしない）。次の順に調べ、最初に当たった所で止める。Python と Swift は同じ入力に同じ理由コードと場所を返す（§11.7 の全部の項目で確かめる）。

1. 大きさが上限（8 MiB）を超える → `too-large`。
2. 開けない・読めない → `unreadable`。ふつうのファイルでないもの（ディレクトリ、FIFO、端末など。シンボリックリンクはたどった先で見る）も `unreadable` で、中身を読みに行かない（FIFO を開くと、書く側が現れるまで戻ってこない）。Swift は `stat` の後に `S_IFREG` を確かめ、`O_RDONLY | O_NONBLOCK` で開いてから `fstat` でもう 1 度確かめる。Python は `os.stat` の `S_ISREG` を確かめてから開く。
3. JSON として読めない → `not-json`。次のどれも `not-json` である:
   - 空のファイル。UTF-8 として正しくないバイト列。先頭の BOM（`EF BB BF`）。
   - RFC 8259 の文法に合わない: 途中で切れている（閉じ括弧の欠け、区切りのあとの欠け、閉じていない文字列）、値のあとに空白（`20`・`09`・`0A`・`0D`）以外が続く、`true`・`false`・`null` と数の文法（`-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?`）以外の語（`NaN`・`Infinity` を含む）、文字列の中の U+0020 未満の生の文字、`\"`・`\\`・`\/`・`\b`・`\f`・`\n`・`\r`・`\t`・`\uXXXX` 以外のエスケープ、対になっていないサロゲートの `\uXXXX`。
   - 入れ子が 64 段を超える（`[` と `{` を開くたびに 1 段。最上位の値の括弧が 1 段目。65 段目を開いた所で `not-json`）。
   - 数の語（符号・小数・指数を含む全体）が 64 文字を超える。知らないキーの値の中でも同じ。記録に書く数はどれも 16 桁までなので、これで困る記録は無い。決めておく理由: Python の `json.loads` は 4,300 桁を超える整数で `ValueError` を出し（3.11 以降の既定）、Swift は何桁でも読むので、決めないと同じ入力で答えが割れる。Python は `json.loads` の `parse_int`・`parse_float` に、語の長さが 64 を超えたら `ValueError` を出す関数を渡す（この関数は数に直す前に語の文字列を受け取るので、桁の上限に当たらない）。Swift は数を読む所で長さを見る。
4. 同じキーが 2 回ある object がある（X6）→ `shape`。場所は、文書を先頭からたどって（object はキーの書かれた順、配列は添字の順。同じキーの 2 回目以降の値には入らない）最初に見つかった、その object の場所（最上位なら `$`）。知らないキーの値の中も調べる。場所の書き方は 9 と同じで、キーは `.` でつなぎ、配列の要素は `[<添字>]` を付ける。`$` は最上位の値そのものにだけ使い、その中の場所の頭には付けない（最上位が配列で、その 1 つ目の要素の object にあるなら `[0]`、その中のキー `k` の値なら `[0].k`）。
5. 最上位が object でない → `shape`（場所は `$`）。
6. `format` が `"jsonui-verify-record"` でない（無い場合を含む）→ `format`。
7. `version` が整数の `1` でない（無い、文字列、`2`、`1.0`）→ `version`。
8. ファイル名が分かっているとき: ファイル名が §2.1 の正規表現に合わない → `name`。`kind`・`screen`・`platform` が文字列でない、またはファイル名の 3 つの部分と違う → `name`。
9. 形の検査 → `shape`（場所を付ける。例: `tests[3].status`）。必須のキーがあること、型、閉じた列挙の値、`pattern`（`screen`・`sha256`・`sha1`・`alsoStatus`・`run.at`・`responseStatus.status`・`path` が `/` で始まること・`repoPath`）、`minimum`、`minLength`、`inputs.files` が 1 件以上あること、整数（X7: 書き方と範囲）、`run.at` が日時として正しいこと（月 01〜12、その月にある日、時 00〜23、分 00〜59、秒 00〜59）。調べる順はスキーマの `required` の順、配列は添字の順。8 を飛ばしたとき（ファイル名が分からないとき）に `kind` が `run`・`mutation` 以外なら、`shape`（場所は `kind`）。`inputs.files[].path` の `repoPath` の形だけは、ここではなく 10 で調べる。`extents[].armsTotal`・`armsUnexecuted` の `null` はここでは通す（§5.1 の 3）。`unexecuted.branches[].tags` は、キーがあることだけを調べ、型と中身は調べない（X9。読み方は §6.6）。
10. `inputs.files[].path` が §4.2 の形でない → `inputs`（場所は `files[i]`）。同じ `path` が 2 回ある → `inputs`（2 回目の場所）。
11. `inputs.hash` が `files` から計算した値と違う → `inputs-hash`。
12. キーの重複（X4）→ `keys`（2 回目の場所。例: `tests[5]`、`responses.openapi[1]`）。
13. mutation だけ: X5 → `refs`（場所。例: `rows[2]`）。

- `pattern` はすべて完全一致で当てる（Python は `re.fullmatch`。§3.3）。
- **`validate_record` に渡された `doc` の文字列（キーを含む）に、対になっていないサロゲートがあれば、`strict` でもそうでなくても、最初に `not-json` を返す**（そのまま書くと、読む側が `not-json` と答える文になるため）。これで `write_record` は `VerifyRecordError("not-json")` を出し、`encode("utf-8")` の `UnicodeEncodeError` を外に出さない（実行系の出力を `json.loads` で読んだテストの名前に `\ud800` が入っていることがある）。
- **キーと文字列の値の比較は、コードポイントの列（= UTF-8 のバイト列）で行う**（4 の同じキー、8 のファイル名との比較、10・12 の重複）。正規化の違い（NFC と NFD）は別の文字列として扱う。Swift の `String` の `==`、`Set<String>`、`String` をキーにした辞書、`VRowKey`・`VUnitKey` の既定の `Hashable` は、正準等価で比べるので、この検査には使わない（`Array(s.utf8)` で比べる。§1.2 と同じ理由）。
- **パスを `/` で分けるのもバイトで行う**（§4.2 の形の検査、§8.3 の照合、`rel` への直し方）。Swift の `String.split(separator: "/")` は書記素で分けるので、`/` の直後に結合文字があるとそこで分かれず、空の部分や `.` の部分を見落とす（`p.utf8.split(separator: 0x2F, omittingEmptySubsequences: false)` を使う）。
- 整数は、JSON の数のうち小数点も指数も無いもので、絶対値が 9007199254740991 以下のもの。整数の場所にそれ以外の数（`12.0`・`1e3`・範囲の外）があれば `shape`。真偽値は整数として受け取らない（Python の `bool` は `int` の仲間なので、型を `type(v) is int` で調べる）。

`strict=True`（書く側の検査）は、9 のところで次も調べ、当たれば `strict`（場所を付ける）を返す: スキーマに無いキー、開いた列挙の知らない値、`armsTotal`・`armsUnexecuted` の `null`（X15）、X8・X9 の全部。X10〜X12・X14 も `strict` で調べる（13 のあと）。X13 は調べない（別のファイルが要る）。

```python
def validate_record(doc: object, *, file_name: str | None = None, strict: bool = False) -> str | None
    """None = 問題なし。そうでなければ理由コード（"shape:tests[3].status" のように、コード + ":" + 場所。
    場所の無いコード（too-large・unreadable・not-json・format・version・name・inputs-hash）は ":" を付けない）。
    file_name を渡さなければ 8 を飛ばす。1〜3 は read_record の仕事。4 は read_record が作った
    _JsonObject のマークを見る（下）。ふつうの dict（書く側が組み立てたもの）には重複が無い。"""

def read_record(path: Path, *, limit: int = MAX_RECORD_BYTES) -> tuple[dict | None, str | None]
    """(doc, None) か (None, 理由コード)。手順 1〜3 のあと validate_record(doc, file_name=path.name) を呼ぶ。"""
```

`read_record` の手順（Python）:

1. `os.stat(path).st_size > limit` なら `too-large`。`open(path, "rb")` で 1 回開き、`limit + 1` バイトまで読む。読めた量が `limit` を超えたら `too-large`（stat のあとに大きくなった場合）。`OSError` は `unreadable`。
2. `data[:3] == b"\xef\xbb\xbf"` なら `not-json`。`text = data.decode("utf-8")`（`errors` は既定の `strict`）。`UnicodeDecodeError` は `not-json`。
3. 入れ子の深さを先に数える: `text` を 1 文字ずつ見て、文字列の外の `[`・`{` で 1 増やし、`]`・`}` で 1 減らす（`"` で文字列に入り、`\` の次の 1 文字は飛ばし、次の `"` で出る）。64 を超えたら `not-json`（`json.loads` の再帰に入る前に止める）。
4. `doc = json.loads(text, object_pairs_hook=_pairs, parse_constant=_reject)`。`_reject` は `NaN`・`Infinity`・`-Infinity` で `ValueError` を出す。`_pairs(pairs)` は `_JsonObject`（`dict` の子クラス。属性 `duplicate: bool`）を作り、キーを順に入れ、すでにあるキーは入れずに `duplicate = True` にする（最初の値を残す）。`ValueError`（`json.JSONDecodeError` を含む）と `RecursionError` は `not-json`。
5. 文字列（キーを含む）に対になっていないサロゲートがあれば `not-json`（`s.encode("utf-8")` が `UnicodeEncodeError` を出すもの。`json.loads` は `"\ud800"` を受け付けるので、ここで調べる）。**4 で落とした値（同じキーの 2 回目以降の値と、そのキー）の中も調べる**: `_pairs` は、落とす前にその値を同じ歩き方で調べ、見つけたら `_JsonObject` に印を付ける（文書を歩く時に、その印も `not-json` にする）。落とした値を見ないと、`{"a":1,"a":"\ud800"}` が `shape:$` になり、読みながら断る Swift（`not-json`）と答えが割れる。§8.1 の 3 は 4 より先である。
6. `validate_record(doc, file_name=path.name)`。

Swift の `VStore.read` は、既存の `JReader`（`Sources/SpecModel.swift:42`）を使わず、`Sources/VerifyRecord.swift` に記録専用の厳密な読み取り `VJSON` を新設する（§13.2）。`JReader` は spec の表示のための緩い読み取りで、閉じ括弧が欠けても作りかけの値を返し、裸の語を数として読み、不正な UTF-8 を置き換えるので、上の 3 を守れない。`JReader` は変えない。

### 8.2 理由コードと文言

`VRecordError`（Swift）と `validate_record` の返り値（Python）は同じコードを使う。コードの後ろの `:` と場所は、ログと試験のためのもので、画面には括弧に入れて出す。

| コード | ビューアが出す文言（`VRecordError.message`） |
|---|---|
| `too-large` | 記録が大きすぎます（8 MB まで） |
| `unreadable` | 記録を開けません |
| `not-json` | 記録が JSON として読めません |
| `format` | 検証の記録ではありません |
| `version` | この記録は version {N} です。このビューアが読めるのは version 1 だけです |
| `name` | 記録の中身（画面・プラットフォーム・種類）がファイル名と合いません |
| `shape` | 記録の形が正しくありません（{場所}） |
| `inputs` | 入力ファイルの一覧が正しくありません（{場所}） |
| `inputs-hash` | 記録のハッシュが入力ファイルの一覧と合いません |
| `keys` | 記録の中で同じテスト・ミュータント・ファイルが 2 回出てきます（{場所}） |
| `refs` | ミュータントへの参照が切れています（{場所}） |

- `VRecordError` は `code`・`place` を持ち、`message` は `code` と `place` から作る計算プロパティにする（§13.2）。
- `{場所}` は `place`。`shape`・`inputs`・`keys`・`refs` は必ず場所を持つ。
- `version` のとき、`place` は記録に書いてあった `version` の値を JSON の書き方で表したもの: 数は書かれた文字列のまま（`2`・`1.0`）、文字列は引用符つき（`"1"`）、`true`・`false`・`null` はその語、object は `{…}`、配列は `[…]`。`version` のキーが無いときは `place` を空文字列にする（JSON の書き方の値は空にならないので、区別できる）。`{N}` は `place`。`place` が空なら文言は「この記録には version がありません。このビューアが読めるのは version 1 だけです」。Python の `validate_record` は `version` に場所を付けない（`"version"` だけを返す）。
- 文言をどこに出すかは 02 章の 6.1 と 03 章。

### 8.3 鮮度の判定（ビューア）

記録 1 つ（`run` でも `mutation` でも）の `inputs.files` について、見ているツリーと比べる。`run` の記録の `responses.openapi` も同じ関数で比べる（§6.7。結果は API の四角にだけ効く）。

```swift
static func freshness(files: [VInputFile], repoRoot: String, top: String) -> VFreshness
```

入力: 記録の `inputs.files`（`responses.openapi` を比べるときは、その各要素を `role: "openapi"` の `VInputFile` にしたもの）、`VStoreLocation.repoRoot`（R）、見ているプロジェクトの最上位 `Project.top`（呼ぶ側はそのまま渡す）。関数の中で `TP = realpathStr(top)` を取る。`TP` が `nil` なら、全部のファイルを `outside` にする。

ファイルごとに:

1. `abs` = R に `path` を字面でつなぐ。`path` の先頭の `..` 1 つにつき、R の末尾のセグメントを 1 つ落とす。落とすセグメントが無くなったら `outside`。
2. `real = realpathStr(abs)`。`nil` なら `missing`。
3. `real` が TP と等しいか、「TP + `/`」で始まるのでなければ `outside`（バイト列で比べる）。
4. `stat` して通常のファイルでなければ `missing`。
5. `sha = sha256Hex(file: real)`。`nil` なら `missing`。この関数は結果を覚えない（毎回ディスクを読む）。sha256 を `FileStamp`（`Sources/SpecAttrs.swift:26`）ごとに覚えるのは 02 章の 2.4 の `VDiskFiles.sha256` で、見ているツリーについては、この関数と同じ答えを出す（02 章の 11.3 の場合 15 で確かめる）。
6. `sha` が記録の `sha256` と違えば `changed`。

```swift
enum VInputDiffKind { case changed, missing, outside }
struct VInputDiff { let path: String; let role: String; let kind: VInputDiffKind }
enum VFreshness { case fresh, stale([VInputDiff]) }     // stale の配列は files の順、1 件以上
```

- 1 つでも `changed`・`missing`・`outside` があれば `stale`。全部同じなら `fresh`。
- この読み込みには `safeRead` を使わない。`safeRead` は秘密らしい名前のファイルを読まない（`Sources/Base.swift:331` の `isSecretPath`。名前に `credentials` を含む実装ファイルも当たる）が、ここでは中身を画面に出さず、ハッシュを比べるだけなので、名前では断らない。ルートの外を読まないことは 3 で守る。
- sha256 の計算はメインスレッドの外で行う（02 章の 8 章）。
- ディスクに無いツリー（worktree の無いブランチの先端）と比べる必要があるときは、R のリポジトリで `git cat-file blob <rev>:<path>` の出力を sha256 する。`..` で始まる `path` は `missing`。改行の変換やフィルターが効くリポジトリでは作業ツリーと違う値になり、「最新」は判定できない（未計測）になる（誤って OK にはならない。00 章の 8.1 の I23）。この比べ方を使うかどうかは 04 章が決める（04 章の `VTree.sha256`。秘密らしい名前のファイルもハッシュは取る。00 章の 8.1 の I22）。

### 8.4 記録の状態と、4 項目に渡すもの

記録 1 つの状態は次の 4 つに分かれる。これは説明のための表で、この名前の型は宣言しない（ビューアの型は 02 章の `VRecordRead` と `VRecState.Kind`。`invalid` は `VRecState.Kind` の `unreadable` にあたる。00 章の 8.1 の I12）。

| 状態 | 条件 |
|---|---|
| 記録なし（`missing`） | 置き場所が決まらない（§1.5）、ディレクトリが無い、その名前のファイルが無い |
| 無効（`invalid`。`VRecordError` を持つ） | §8.1 のどれかに当たった |
| 古い（`stale`。`[VInputDiff]` を持つ） | 読めたが、§8.3 で `stale` |
| 最新（`fresh`） | 読めて、§8.3 で `fresh` |

4 項目のうち記録が決める 2 つ（判定の全体と、画面テスト・単体テスト・集約のしかたは 02 章の 6 章）:

| 項目 | キー K、プラットフォーム P について OK の条件 | 計測済みで NG の条件 | それ以外（未計測） |
|---|---|---|---|
| 最新 | P の `run` の記録が `fresh` で、`tests` に K があり、`status` が `passed` | `run` の記録が `fresh` で、K が `expected` にあって `tests` に無い（テスト結果が無い）、または `status` が `failed` | 記録が `missing`・`invalid`・`stale`、`status` が `skipped`。`stale` のときは、違っていたファイル（`VInputDiff`）を表示する |
| 検出 | P の `mutation` の記録が `fresh` で、`rows` の K の `detected` が `yes` | `mutation` の記録が `fresh` で、`detected` が `no` | 記録が `missing`・`invalid`・`stale`、`rows` に K が無い、`detected` が `unknown`（理由「未実行」）、`detected` が `not_applicable`（理由「適用できるミューテーションがない」）。**`unknown` と `not_applicable` はどちらも未計測で、検証済みにはしない**（00 章の 8.1 の I5。`verify status` も同じに数える） |

- 単体テストのケース（キー `(target, case)`）も同じ表で、`tests` の代わりに `unit`、`rows` の代わりに mutation の `unit` を読む。`unit` の `status` が `missing` は「テスト結果が無い」（計測済みで NG）。
- API の部品のレスポンスの四角は、`run` の記録が読めて（`fresh` か `stale`）`responses.measured` が真で、`responses.openapi` を §8.3 で比べて `fresh` のときだけ `statuses` の `state` を使う。`responses.openapi` が `stale` なら API の四角だけを未計測にする（§6.7）。記録が `missing`・`invalid` なら未計測。

「テスト」の項目は記録を見ない（生成ファイルを読む。§3.4）。`run` の記録の「テスト結果が無い」は、生成ファイルにテストがあっても、その実行では走らなかった・報告されなかったことを表す。

## 9. 版の規則

- 記録は `"format": "jsonui-verify-record"` と `"version": 1` を必ず持つ。読む側は、`version` が 1 の記録だけを読む。それ以外は記録全体を無効にする（`version`）。一部だけ読もうとしない。
- `version` を**上げない**変更（スキーマのファイルは書き換えるが、1 のまま）:
  - 任意のキーを足す（どの階層でも）。古い読む側は無視する（§5.1）。
  - 開いた列挙に値を足す。
- `version` を**上げる**変更: キーを消す・名前を変える・意味を変える、必須のキーを足す、閉じた列挙に値を足す、行のキーの決め方（§3.1）・パスの書き方（§4.2）・結合ハッシュの計算（§4.4）・store key の計算（§1.2）を変える。
- 書く側は、自分が知っているいちばん新しい `version` だけを書く。古い形は書かない。ファイル名に版は入らないので、新しいツールチェーンが古い記録を上書きする。古いビューアは、その記録を `version` として「記録を読めない」と表示し、状態は未計測になる。
- store key の計算を変えるときは、新しいディレクトリに書くことになる（古いディレクトリは読まれなくなる）。
- 生成ファイルには、ハッシュも版も埋め込まない（既存の決まり。`jsonui-cli: test_tools/jsonui_test_cli/cli.py:2215`）。記録だけが持つ。

## 10. スキーマとサンプルの置き場所

正本は 1 か所で、ほかは 1 バイトも違わない写しにする（既存のスキーマと同じ決まり。`jsonui-cli: test_tools/tests/schema_fixtures/VENDOR.md`）。

| リポジトリ | スキーマ | 共有サンプル（§11） |
|---|---|---|
| スキーマの正本のリポジトリ（正本） | `schemas/verify-record.schema.json` | `specs/vectors/verify-record/`（`vectors.json`・`expect.json`・`valid/`・`tolerated/`・`invalid/`） |
| ツールチェーン（写し） | `test_tools/tests/schema_fixtures/verify-record.schema.json` | `test_tools/tests/fixtures/verify-record/`（同じ木） |
| ビューア（写し） | 置かない（読むコードがスキーマのファイルを使わない） | `tools/fixtures/verify-record/`（同じ木）と `tools/fixtures/verify-record/VENDOR.md` |

サンプルのファイルのバイト列は、§11 の JSON を `json.dumps(doc, ensure_ascii=False, indent=2) + "\n"`（UTF-8）で書いたもの（§2.2 の 3 と同じ形。§11 の紙面は 1 要素 1 行に詰めてあるが、空白以外は同じ）。`vectors.json` と `expect.json` も同じ書き方。`invalid/` の `not-json`・`empty`・`array`・`duplicate-object-key`・`missing-last-brace`・`truncated-array`・`bad-utf8`・`bom`・`deep-nesting` の 9 つだけは、§11.7 に書いたバイト列そのまま。

**ツールチェーンの写しを同じに保つ仕組み**（既存の仕組みに足す）:

- スキーマ: `jsonui-cli: dev-guide/ci/check-canonical-sync.py:84` の `check_schema_bytes` は、正本の `schemas/*.schema.json` の全部を `test_tools/tests/schema_fixtures/` の同じ名前と 1 バイトずつ比べる。写しを置くだけで対象になる。
- サンプル: 同じスクリプトに、ディレクトリを比べる関数を足す。

  ```python
  #: (canonical directory, local directory): the same files, byte for byte, both ways.
  VENDORED_VECTOR_DIRS = [
      ("specs/vectors/verify-record", "test_tools/tests/fixtures/verify-record"),
  ]

  def check_vector_dirs(canonical_root: Path) -> int: ...
  ```

  手順: 組ごとに、両方のディレクトリの下の通常ファイルの相対パスの集合を取る。正本のディレクトリが無ければ `problems` に `"<canonical>: not in the canonical checkout"`。片方にしか無いファイルは `"<path>: only in <canonical|local>"`。両方にあってバイト列が違えば `"<path>: not byte-identical"`。返り値は一致したファイルの数。`main`（同 `:268`）で `check_vector_bytes` のあとに呼び、最後の OK の行に `; <n> file(s) of 1 vector dir(s) byte-identical` を足す。
- `VENDOR.md` に、スキーマとサンプルを写した正本のコミットを 1 行ずつ足す。写し直しの手順の `for s in …` に `verify-record` を足し、`cp -R "$TR/specs/vectors/verify-record/." test_tools/tests/fixtures/verify-record/` を足す。
- `jsonui-cli: test_tools/tests/test_schema_drift.py` に、スキーマと Python の定数が同じであることの試験を足す（§14.1 の T12）。スキーマのファイルを読むコードは実行時には無い（既存の決まり: 検査は Python の定数で行う。§5.1）ので、この試験がずれを止める。

**入れる順**（CI の `Canonical sync` が赤にならない順）:

1. 正本のリポジトリに `specs/vectors/verify-record/` だけを入れる。
2. ツールチェーンに、スキーマの写し・サンプルの写し・`check_vector_dirs`・試験・`verify/record.py` を入れる。
3. 正本のリポジトリに `schemas/verify-record.schema.json` を入れる（2 の写しと同じバイト列）。README のスキーマの一覧に 1 行足す。

2 より先に 3 を入れると、正本にあって写しの無いスキーマになり、ツールチェーンの CI が赤になる。1 より先に 2 を入れると、正本のディレクトリが無くて赤になる。

**ビューアの写しを同じに保つ仕組み**: ビューアには CI が無い。`tools/check-verify-fixtures.py <スキーマの正本のリポジトリのチェックアウト>` を新設する。`<チェックアウト>/specs/vectors/verify-record` と `tools/fixtures/verify-record`（`VENDOR.md` を除く）を上と同じ規則で比べ、同じなら `OK: <n> file(s) byte-identical` で終了コード 0、違えば違いを 1 行ずつ出して 1、チェックアウトやディレクトリが無ければ `CANNOT ATTEMPT: …` で 2。サンプルを写し直したとき、ビューアの記録を読むコードを変えたときに実行する。`VENDOR.md` には写した正本のコミットを書く。

## 11. サンプル

モックの会員登録画面（`register`）を web で検証した記録。数はモックに合わせてある: `onSubmit` は分岐 8 件（`branches` の行が 7 つ + `excludedOutcomes` で除外した 500 が 1 つ）、テストは 7 本、そのうち 3 行目（送信中にもう一度押す）だけ検出できていない。`onEmailChanged` は 4 行、`onPasswordChanged` は 3 行。ヘルパークラス `PasswordStrength` の単体テストが 4 件。`EmailNormalizer` には専用のテストが無く、実行されない分岐先が 2 つ（仕様にない分岐 2 件）。`EmailNormalizer` は spec に無いヘルパークラスで、§6.6 の「載せるもの」の (c) の例（`contracted: false`）。`POST /members` の応答は 201・409・422・500・503 の 5 種で、500 だけ検証対象外。結合ハッシュの先頭 7 桁は `25e9879`（モックの画面に出ている `7c1e9a4` とは違う。各章の画面の文言の例は、この値に合わせてある）。

- パス・行番号・sha256 は架空のソースのもので、ファイルそのものはサンプルに含めない。`inputs.hash` は `files` から §4.4 で計算した本物の値である。
- `branches` の行の番号は 1〜7 で、503 の行は 7。モックの一覧の 7 番目（500 が返る）は行ではなく、`responses` の `excluded` のステータスである。
- `tool.version` はどのサンプルも固定の `"0.0.0"` で、リリース番号とは関係ない。
- web の `run` の記録の `run.command` は 06 章の 6.3 の argv の形（`npx` は使わない）。`<run>` は 06 章の実行用ディレクトリを表す置き換えの文字列で、実際の記録ではそこに実行時のパスが入る。
- `responses.openapi` の sha256 も架空の値である（`inputs.hash` には入らない）。
- ビューアの画面の試験で「最新」まで再現する記録は、このサンプルではなく `tools/verify-fixture.py`（09 章の 3.1）が共有アプリの実ファイルから作る。この章の固定サンプルの `25e9879` は、形式とハッシュの計算の確認用で、画面の試験の期待値には使わない（画面の試験は、スクリプトが出す `hash7.<screen>.<platform>` と比べる。00 章の 8.1 の I25）。

### 11.1 `valid/register.web.run.json`

```json
{
  "format": "jsonui-verify-record",
  "version": 1,
  "kind": "run",
  "screen": "register",
  "platform": "web",
  "tool": {"name": "jsonui-test", "version": "0.0.0"},
  "run": {
    "at": "2026-12-02T01:14:00Z",
    "durationMs": 6240,
    "command": [
      "node",
      "node_modules/vitest/vitest.mjs",
      "run",
      "tests/unit/generated/register.branches.test.ts",
      "tests/unit/contracts/PasswordStrength.contract.test.ts",
      "--reporter=json",
      "--outputFile=<run>/web/register/vitest.json",
      "--coverage.enabled=true",
      "--coverage.provider=v8",
      "--coverage.reporter=json",
      "--coverage.reportsDirectory=<run>/web/register/coverage",
      "--coverage.reportOnFailure=true",
      "--coverage.include=src/**/*.ts",
      "--coverage.include=src/**/*.tsx",
      "--coverage.thresholds.lines=0",
      "--coverage.thresholds.statements=0",
      "--coverage.thresholds.branches=0",
      "--coverage.thresholds.functions=0",
      "--coverage.thresholds.autoUpdate=false"
    ],
    "exit": 0
  },
  "inputs": {
    "hash": "25e9879e7879dda533f64d3581405427641aa2ffbd9e53dfb9335d94aaa8f171",
    "files": [
      {"path": "docs/screens/json/register.spec.json", "role": "spec", "sha256": "65f8a63bf8ef2241b3b55cac70e1e6648b8c7e1948583a89b0bab134d7c4511e"},
      {"path": "tests/mocks/generated/members/createUser.mock.json", "role": "mock", "sha256": "38e7bda89671e09542d29f2ed3363e4f1a0eb62608ca34793bd3229c360cf26b"},
      {"path": "web/src/api/client.ts", "role": "implementation", "sha256": "b41edea0506294b40710cc7607325dd2ebec5f7a3f90ea32ca33d99ccf44899c"},
      {"path": "web/src/helpers/EmailNormalizer.ts", "role": "implementation", "sha256": "636c6f44e865e6fe9d63b8d88c5cd025f40715f691662713f36cf3a283a23ca6"},
      {"path": "web/src/helpers/PasswordStrength.ts", "role": "implementation", "sha256": "07afa396b08e450ce373a53abc90dd6d158946155ea13523a2132d9c195c3510"},
      {"path": "web/src/repositories/UserRepository.ts", "role": "implementation", "sha256": "90727202b18bbb35d4715cea929a2bda450a04fa201ec3b3b60ed265604b949f"},
      {"path": "web/src/usecases/RegisterUseCase.ts", "role": "implementation", "sha256": "51035d2146b03884de866935089a03e3a41992f343b17d46746dac5a0aa4ac4c"},
      {"path": "web/src/viewmodels/RegisterViewModel.ts", "role": "implementation", "sha256": "846efeb892c4ab47b3bd257db149a0520413cdc961d4e1b3e2863afc5f0270b4"},
      {"path": "web/tests/unit/branch-harness/register.ts", "role": "harness", "sha256": "2cd7e9d1c109ae2d001f83cf30e128e2f10d4bfab16c988e50211ec0c660f6ac"},
      {"path": "web/tests/unit/contracts/PasswordStrength.contract.test.ts", "role": "unit-test", "sha256": "45b8491aabf454921433675574c09153bcfd73b7f4d007836b472688a7cd8eb2"},
      {"path": "web/tests/unit/generated/jsonui-branch-runtime.ts", "role": "runtime", "sha256": "1173786d45a8b5547de3f05091825d6b9c4eebb900c52ee31b32bfe89a4a5640"},
      {"path": "web/tests/unit/generated/register.branches.test.ts", "role": "generated-test", "sha256": "170bfdefa41a36ee4b61ba27ec7803cd19e22f43769615ca11e206a81edd434b"}
    ]
  },
  "tests": [
    {"method": "onSubmit", "branch": 1, "also": null, "name": "register.onSubmit branch 1: data.email=\"\"", "status": "passed", "durationMs": 14, "failure": null},
    {"method": "onSubmit", "branch": 2, "also": null, "name": "register.onSubmit branch 2: data.passwordStrength=\"weak\"", "status": "passed", "durationMs": 12, "failure": null},
    {"method": "onSubmit", "branch": 3, "also": null, "name": "register.onSubmit branch 3: data.isSubmitting=true", "status": "passed", "durationMs": 11, "failure": null},
    {"method": "onSubmit", "branch": 4, "also": null, "name": "register.onSubmit branch 4: api.createUser=\"default\"", "status": "passed", "durationMs": 23, "failure": null},
    {"method": "onSubmit", "branch": 5, "also": null, "name": "register.onSubmit branch 5: api.createUser=\"error_409\"", "status": "passed", "durationMs": 21, "failure": null},
    {"method": "onSubmit", "branch": 6, "also": null, "name": "register.onSubmit branch 6: api.createUser=\"error_422\"", "status": "passed", "durationMs": 19, "failure": null},
    {"method": "onSubmit", "branch": 7, "also": null, "name": "register.onSubmit branch 7: api.createUser=\"error_503\"", "status": "passed", "durationMs": 20, "failure": null},
    {"method": "onEmailChanged", "branch": 1, "also": null, "name": "register.onEmailChanged branch 1: arg.value=\"\"", "status": "passed", "durationMs": 9, "failure": null},
    {"method": "onEmailChanged", "branch": 2, "also": null, "name": "register.onEmailChanged branch 2: arg.value=\"abc\"", "status": "passed", "durationMs": 10, "failure": null},
    {"method": "onEmailChanged", "branch": 3, "also": null, "name": "register.onEmailChanged branch 3: arg.value=\"abc@example.com\"", "status": "passed", "durationMs": 10, "failure": null},
    {"method": "onEmailChanged", "branch": 4, "also": null, "name": "register.onEmailChanged branch 4: arg.value=\"ａｂｃ@example.com\"", "status": "passed", "durationMs": 11, "failure": null},
    {"method": "onPasswordChanged", "branch": 1, "also": null, "name": "register.onPasswordChanged branch 1: arg.value=\"abc\"", "status": "passed", "durationMs": 9, "failure": null},
    {"method": "onPasswordChanged", "branch": 2, "also": null, "name": "register.onPasswordChanged branch 2: arg.value=\"abcdefgh\"", "status": "passed", "durationMs": 10, "failure": null},
    {"method": "onPasswordChanged", "branch": 3, "also": null, "name": "register.onPasswordChanged branch 3: arg.value=\"abc123!?wxyz\"", "status": "passed", "durationMs": 10, "failure": null}
  ],
  "expected": [
    {"method": "onSubmit", "branch": 1, "also": null},
    {"method": "onSubmit", "branch": 2, "also": null},
    {"method": "onSubmit", "branch": 3, "also": null},
    {"method": "onSubmit", "branch": 4, "also": null},
    {"method": "onSubmit", "branch": 5, "also": null},
    {"method": "onSubmit", "branch": 6, "also": null},
    {"method": "onSubmit", "branch": 7, "also": null},
    {"method": "onEmailChanged", "branch": 1, "also": null},
    {"method": "onEmailChanged", "branch": 2, "also": null},
    {"method": "onEmailChanged", "branch": 3, "also": null},
    {"method": "onEmailChanged", "branch": 4, "also": null},
    {"method": "onPasswordChanged", "branch": 1, "also": null},
    {"method": "onPasswordChanged", "branch": 2, "also": null},
    {"method": "onPasswordChanged", "branch": 3, "also": null}
  ],
  "unit": [
    {"target": "PasswordStrength", "case": "empty_is_none", "name": "PasswordStrength empty_is_none", "status": "passed", "durationMs": 3, "failure": null},
    {"target": "PasswordStrength", "case": "letters_only_is_weak", "name": "PasswordStrength letters_only_is_weak", "status": "passed", "durationMs": 2, "failure": null},
    {"target": "PasswordStrength", "case": "letters_and_digits_is_medium", "name": "PasswordStrength letters_and_digits_is_medium", "status": "passed", "durationMs": 2, "failure": null},
    {"target": "PasswordStrength", "case": "with_symbol_is_strong", "name": "PasswordStrength with_symbol_is_strong", "status": "passed", "durationMs": 2, "failure": null}
  ],
  "scope": {
    "measured": true,
    "real": [
      {"path": "web/src/api/client.ts", "executedLines": 18},
      {"path": "web/src/helpers/EmailNormalizer.ts", "executedLines": 9},
      {"path": "web/src/helpers/PasswordStrength.ts", "executedLines": 7},
      {"path": "web/src/repositories/UserRepository.ts", "executedLines": 3},
      {"path": "web/src/usecases/RegisterUseCase.ts", "executedLines": 3},
      {"path": "web/src/viewmodels/RegisterViewModel.ts", "executedLines": 41}
    ],
    "mocked": [
      {"op": "createUser", "method": "POST", "path": "/members", "scenarios": ["default", "error_409", "error_422", "error_500", "error_503"]}
    ]
  },
  "extents": [
    {"path": "web/src/helpers/EmailNormalizer.ts", "owner": {"kind": "helper", "name": "EmailNormalizer"}, "startLine": 1, "endLine": 19, "contracted": false, "armsTotal": 6, "armsUnexecuted": 2},
    {"path": "web/src/helpers/PasswordStrength.ts", "owner": {"kind": "helper", "name": "PasswordStrength"}, "startLine": 1, "endLine": 10, "contracted": true, "armsTotal": 9, "armsUnexecuted": 0},
    {"path": "web/src/repositories/UserRepository.ts", "owner": {"kind": "helper", "name": "UserRepository"}, "startLine": 1, "endLine": 6, "contracted": false, "armsTotal": 0, "armsUnexecuted": 0},
    {"path": "web/src/usecases/RegisterUseCase.ts", "owner": {"kind": "helper", "name": "RegisterUseCase"}, "startLine": 1, "endLine": 6, "contracted": false, "armsTotal": 0, "armsUnexecuted": 0},
    {"path": "web/src/viewmodels/RegisterViewModel.ts", "owner": {"kind": "method", "name": "onSubmit"}, "startLine": 51, "endLine": 78, "contracted": true, "armsTotal": 12, "armsUnexecuted": 0},
    {"path": "web/src/viewmodels/RegisterViewModel.ts", "owner": {"kind": "method", "name": "onEmailChanged"}, "startLine": 80, "endLine": 91, "contracted": true, "armsTotal": 4, "armsUnexecuted": 0},
    {"path": "web/src/viewmodels/RegisterViewModel.ts", "owner": {"kind": "method", "name": "onPasswordChanged"}, "startLine": 93, "endLine": 99, "contracted": true, "armsTotal": 2, "armsUnexecuted": 0}
  ],
  "unexecuted": {
    "measured": true,
    "reason": null,
    "branches": [
      {"id": "abae5a2ae965756f2a82acae1e327b1fc7e162a4", "path": "web/src/helpers/EmailNormalizer.ts", "start": {"line": 8, "column": 14}, "end": {"line": 12, "column": 8}, "kind": "if-then", "precision": "arm", "excerpt": "} else if (ch === \"＠\") {", "owner": {"kind": "helper", "name": "EmailNormalizer"}, "tags": [], "suppressed": null},
      {"id": "1d0af8d2c9edcb1f1b914f855541cb2916592720", "path": "web/src/helpers/EmailNormalizer.ts", "start": {"line": 14, "column": 5}, "end": {"line": 16, "column": 6}, "kind": "if-then", "precision": "arm", "excerpt": "if (out !== out.trim()) {", "owner": {"kind": "helper", "name": "EmailNormalizer"}, "tags": [], "suppressed": null},
      {
        "id": "254c1b16e37433e83d1239bf1e418890dd5cf2ee",
        "path": "web/src/viewmodels/RegisterViewModel.ts",
        "start": {"line": 68, "column": 7},
        "end": {"line": 68, "column": 69},
        "kind": "if-then",
        "precision": "arm",
        "excerpt": "if (import.meta.env.DEV) console.warn(\"submit failed\", error);",
        "owner": {"kind": "method", "name": "onSubmit"},
        "tags": ["logging"],
        "suppressed": {"rule": "logging", "reason": "the arm only logs"}
      }
    ]
  },
  "responses": {
    "measured": true,
    "openapi": [
      {"path": "docs/api/openapi.yaml", "sha256": "6e8f41e20dedc6fbb3912f68e77ed960144064634a0d0f26102d737f4642fd31"}
    ],
    "ops": [
      {
        "op": "createUser",
        "method": "POST",
        "path": "/members",
        "viewModelMethod": "onSubmit",
        "statuses": [
          {"status": "201", "state": "covered", "by": null, "reason": null, "branch": 4},
          {"status": "409", "state": "covered", "by": null, "reason": null, "branch": 5},
          {"status": "422", "state": "covered", "by": null, "reason": null, "branch": 6},
          {"status": "500", "state": "excluded", "by": "unreachable", "reason": "サーバーは 500 を返さない", "branch": null},
          {"status": "503", "state": "covered", "by": null, "reason": null, "branch": 7}
        ]
      }
    ]
  }
}
```

### 11.2 `valid/register.web.mutation.json`

`inputs` は 11.1 と同じ。`run.command` は `verify mutate` のコマンド（§7）。ミュータント 20 件のうち、`onSubmit` の 60 行目の早期 return を効かなくしたもの（`guard_off`）だけが `survived` で、3 行目の `detected` が `no` になる。

```json
{
  "format": "jsonui-verify-record",
  "version": 1,
  "kind": "mutation",
  "screen": "register",
  "platform": "web",
  "tool": {"name": "jsonui-test", "version": "0.0.0"},
  "run": {
    "at": "2026-12-02T01:16:30Z",
    "durationMs": 48210,
    "command": ["jsonui-test", "verify", "mutate", "register", "--platform", "web"],
    "exit": 1
  },
  "inputs": {
    "hash": "25e9879e7879dda533f64d3581405427641aa2ffbd9e53dfb9335d94aaa8f171",
    "files": [
      {"path": "docs/screens/json/register.spec.json", "role": "spec", "sha256": "65f8a63bf8ef2241b3b55cac70e1e6648b8c7e1948583a89b0bab134d7c4511e"},
      {"path": "tests/mocks/generated/members/createUser.mock.json", "role": "mock", "sha256": "38e7bda89671e09542d29f2ed3363e4f1a0eb62608ca34793bd3229c360cf26b"},
      {"path": "web/src/api/client.ts", "role": "implementation", "sha256": "b41edea0506294b40710cc7607325dd2ebec5f7a3f90ea32ca33d99ccf44899c"},
      {"path": "web/src/helpers/EmailNormalizer.ts", "role": "implementation", "sha256": "636c6f44e865e6fe9d63b8d88c5cd025f40715f691662713f36cf3a283a23ca6"},
      {"path": "web/src/helpers/PasswordStrength.ts", "role": "implementation", "sha256": "07afa396b08e450ce373a53abc90dd6d158946155ea13523a2132d9c195c3510"},
      {"path": "web/src/repositories/UserRepository.ts", "role": "implementation", "sha256": "90727202b18bbb35d4715cea929a2bda450a04fa201ec3b3b60ed265604b949f"},
      {"path": "web/src/usecases/RegisterUseCase.ts", "role": "implementation", "sha256": "51035d2146b03884de866935089a03e3a41992f343b17d46746dac5a0aa4ac4c"},
      {"path": "web/src/viewmodels/RegisterViewModel.ts", "role": "implementation", "sha256": "846efeb892c4ab47b3bd257db149a0520413cdc961d4e1b3e2863afc5f0270b4"},
      {"path": "web/tests/unit/branch-harness/register.ts", "role": "harness", "sha256": "2cd7e9d1c109ae2d001f83cf30e128e2f10d4bfab16c988e50211ec0c660f6ac"},
      {"path": "web/tests/unit/contracts/PasswordStrength.contract.test.ts", "role": "unit-test", "sha256": "45b8491aabf454921433675574c09153bcfd73b7f4d007836b472688a7cd8eb2"},
      {"path": "web/tests/unit/generated/jsonui-branch-runtime.ts", "role": "runtime", "sha256": "1173786d45a8b5547de3f05091825d6b9c4eebb900c52ee31b32bfe89a4a5640"},
      {"path": "web/tests/unit/generated/register.branches.test.ts", "role": "generated-test", "sha256": "170bfdefa41a36ee4b61ba27ec7803cd19e22f43769615ca11e206a81edd434b"}
    ]
  },
  "complete": true,
  "mutants": [
    {"id": "6288dbdc098275f873939e1c4824e4f97785cf7e", "path": "web/src/helpers/EmailNormalizer.ts", "line": 6, "column": 11, "endLine": 6, "endColumn": 33, "owner": {"kind": "helper", "name": "EmailNormalizer"}, "operator": "cond_negate", "before": "/[０-９Ａ-Ｚａ-ｚ]/.test(ch)", "after": "!(/[０-９Ａ-Ｚａ-ｚ]/.test(ch))", "status": "killed", "killedBy": [{"method": "onEmailChanged", "branch": 4, "also": null}]},
    {"id": "b103c6831aff28faf7cb56e2c7cdaad78f95f675", "path": "web/src/helpers/PasswordStrength.ts", "line": 3, "column": 9, "endLine": 3, "endColumn": 21, "owner": {"kind": "helper", "name": "PasswordStrength"}, "operator": "guard_off", "before": "value === \"\"", "after": "false", "status": "killed", "killedBy": [{"target": "PasswordStrength", "case": "empty_is_none"}]},
    {"id": "f58e1235e6c4eb0089482b62b7bd17505cca0ed3", "path": "web/src/helpers/PasswordStrength.ts", "line": 6, "column": 9, "endLine": 6, "endColumn": 32, "owner": {"kind": "helper", "name": "PasswordStrength"}, "operator": "cond_negate", "before": "!hasDigit && !hasSymbol", "after": "!(!hasDigit && !hasSymbol)", "status": "killed", "killedBy": [{"target": "PasswordStrength", "case": "letters_only_is_weak"}]},
    {"id": "51dfa1b2f9bffe9f8d37095dc7d508e0ccea1310", "path": "web/src/helpers/PasswordStrength.ts", "line": 6, "column": 19, "endLine": 6, "endColumn": 21, "owner": {"kind": "helper", "name": "PasswordStrength"}, "operator": "logic_swap", "before": "&&", "after": "||", "status": "killed", "killedBy": [{"target": "PasswordStrength", "case": "letters_and_digits_is_medium"}]},
    {
      "id": "f3a58adcb5215a80ffd0b07f685b90a0c32bc4bb",
      "path": "web/src/helpers/PasswordStrength.ts",
      "line": 7,
      "column": 9,
      "endLine": 7,
      "endColumn": 52,
      "owner": {"kind": "helper", "name": "PasswordStrength"},
      "operator": "cond_negate",
      "before": "hasDigit && hasSymbol && value.length >= 12",
      "after": "!(hasDigit && hasSymbol && value.length >= 12)",
      "status": "killed",
      "killedBy": [{"target": "PasswordStrength", "case": "with_symbol_is_strong"}]
    },
    {"id": "3bf8a2267cbab8361f4074dbbe31e7bc88fccd0e", "path": "web/src/repositories/UserRepository.ts", "line": 4, "column": 5, "endLine": 4, "endColumn": 44, "owner": {"kind": "helper", "name": "UserRepository"}, "operator": "call_drop", "before": "await this.api.post(\"/members\", input);", "after": "", "status": "killed", "killedBy": [{"method": "onSubmit", "branch": 4, "also": null}]},
    {"id": "0811de56c8229fa2cb174797ec2e5d9e22c02bb5", "path": "web/src/usecases/RegisterUseCase.ts", "line": 4, "column": 5, "endLine": 4, "endColumn": 59, "owner": {"kind": "helper", "name": "RegisterUseCase"}, "operator": "call_drop", "before": "await this.userRepository.create({ email, password });", "after": "", "status": "killed", "killedBy": [{"method": "onSubmit", "branch": 4, "also": null}]},
    {"id": "4d7a31b10439420a97f866a4a4150ea78d175e2f", "path": "web/src/viewmodels/RegisterViewModel.ts", "line": 52, "column": 9, "endLine": 52, "endColumn": 31, "owner": {"kind": "method", "name": "onSubmit"}, "operator": "guard_off", "before": "this.data.email === \"\"", "after": "false", "status": "killed", "killedBy": [{"method": "onSubmit", "branch": 1, "also": null}]},
    {"id": "ce136c939458bd22cfc14fd933befdde3fb4ad99", "path": "web/src/viewmodels/RegisterViewModel.ts", "line": 56, "column": 9, "endLine": 56, "endColumn": 46, "owner": {"kind": "method", "name": "onSubmit"}, "operator": "guard_off", "before": "this.data.passwordStrength === \"weak\"", "after": "false", "status": "killed", "killedBy": [{"method": "onSubmit", "branch": 2, "also": null}]},
    {"id": "3cce9fb58a58f59a2478e4f40c2f83ae996314dc", "path": "web/src/viewmodels/RegisterViewModel.ts", "line": 60, "column": 9, "endLine": 60, "endColumn": 31, "owner": {"kind": "method", "name": "onSubmit"}, "operator": "cond_negate", "before": "this.data.isSubmitting", "after": "!(this.data.isSubmitting)", "status": "killed", "killedBy": [{"method": "onSubmit", "branch": 4, "also": null}]},
    {"id": "c233773f19389eca4caab2bb3035b6f35b9bb343", "path": "web/src/viewmodels/RegisterViewModel.ts", "line": 60, "column": 9, "endLine": 60, "endColumn": 31, "owner": {"kind": "method", "name": "onSubmit"}, "operator": "guard_off", "before": "this.data.isSubmitting", "after": "false", "status": "survived", "killedBy": []},
    {"id": "557207fdf56cb9b7c81bf8ab8ebbc59aa98a524c", "path": "web/src/viewmodels/RegisterViewModel.ts", "line": 65, "column": 7, "endLine": 65, "endColumn": 37, "owner": {"kind": "method", "name": "onSubmit"}, "operator": "call_drop", "before": "this.router.push(\"/complete\");", "after": "", "status": "killed", "killedBy": [{"method": "onSubmit", "branch": 4, "also": null}]},
    {"id": "e26a2fc151e9f5dc15acdaffefbfce254ec6c8aa", "path": "web/src/viewmodels/RegisterViewModel.ts", "line": 71, "column": 9, "endLine": 71, "endColumn": 36, "owner": {"kind": "method", "name": "onSubmit"}, "operator": "call_drop", "before": "this.router.push(\"/login\");", "after": "", "status": "killed", "killedBy": [{"method": "onSubmit", "branch": 5, "also": null}]},
    {"id": "21545a0578d6ff2bee0c2736ae0e8f0d52787287", "path": "web/src/viewmodels/RegisterViewModel.ts", "line": 73, "column": 27, "endLine": 73, "endColumn": 59, "owner": {"kind": "method", "name": "onSubmit"}, "operator": "field_drop", "before": "fieldErrorsVisibility: \"visible\"", "after": "", "status": "killed", "killedBy": [{"method": "onSubmit", "branch": 6, "also": null}]},
    {"id": "eecc5a0f26355ff764fc014d93406cfc5cdeb7c4", "path": "web/src/viewmodels/RegisterViewModel.ts", "line": 75, "column": 75, "endLine": 75, "endColumn": 101, "owner": {"kind": "method", "name": "onSubmit"}, "operator": "field_drop", "before": "retryVisibility: \"visible\"", "after": "", "status": "killed", "killedBy": [{"method": "onSubmit", "branch": 7, "also": null}]},
    {"id": "4e220f1cc2a2a61a48274163526e502d1ba28f9a", "path": "web/src/viewmodels/RegisterViewModel.ts", "line": 82, "column": 9, "endLine": 82, "endColumn": 21, "owner": {"kind": "method", "name": "onEmailChanged"}, "operator": "guard_off", "before": "email === \"\"", "after": "false", "status": "killed", "killedBy": [{"method": "onEmailChanged", "branch": 1, "also": null}]},
    {"id": "b0b584f615dc4841147c189bd4c8ab03a4bf0ebe", "path": "web/src/viewmodels/RegisterViewModel.ts", "line": 86, "column": 9, "endLine": 86, "endColumn": 35, "owner": {"kind": "method", "name": "onEmailChanged"}, "operator": "cond_negate", "before": "!EMAIL_PATTERN.test(email)", "after": "!(!EMAIL_PATTERN.test(email))", "status": "killed", "killedBy": [{"method": "onEmailChanged", "branch": 3, "also": null}]},
    {"id": "e5a791af9a60c16f68318f8dda12efa08d0d1c72", "path": "web/src/viewmodels/RegisterViewModel.ts", "line": 86, "column": 9, "endLine": 86, "endColumn": 35, "owner": {"kind": "method", "name": "onEmailChanged"}, "operator": "guard_off", "before": "!EMAIL_PATTERN.test(email)", "after": "false", "status": "killed", "killedBy": [{"method": "onEmailChanged", "branch": 2, "also": null}]},
    {"id": "87b4c6de5f4fa861dd1d129a3bbbb7c4455557c1", "path": "web/src/viewmodels/RegisterViewModel.ts", "line": 94, "column": 9, "endLine": 94, "endColumn": 26, "owner": {"kind": "method", "name": "onPasswordChanged"}, "operator": "guard_off", "before": "value.length <= 7", "after": "false", "status": "killed", "killedBy": [{"method": "onPasswordChanged", "branch": 1, "also": null}]},
    {
      "id": "d12d9623feabba36c6de255e3d65f087dfd18eb7",
      "path": "web/src/viewmodels/RegisterViewModel.ts",
      "line": 98,
      "column": 40,
      "endLine": 98,
      "endColumn": 91,
      "owner": {"kind": "method", "name": "onPasswordChanged"},
      "operator": "field_drop",
      "before": "passwordStrength: this.passwordStrength.rate(value)",
      "after": "",
      "status": "killed",
      "killedBy": [{"method": "onPasswordChanged", "branch": 2, "also": null}, {"method": "onPasswordChanged", "branch": 3, "also": null}]
    }
  ],
  "rows": [
    {"method": "onSubmit", "branch": 1, "also": null, "detected": "yes", "killer": "4d7a31b10439420a97f866a4a4150ea78d175e2f", "mutantsTried": 1},
    {"method": "onSubmit", "branch": 2, "also": null, "detected": "yes", "killer": "ce136c939458bd22cfc14fd933befdde3fb4ad99", "mutantsTried": 2},
    {"method": "onSubmit", "branch": 3, "also": null, "detected": "no", "killer": null, "mutantsTried": 4},
    {"method": "onSubmit", "branch": 4, "also": null, "detected": "yes", "killer": "557207fdf56cb9b7c81bf8ab8ebbc59aa98a524c", "mutantsTried": 3},
    {"method": "onSubmit", "branch": 5, "also": null, "detected": "yes", "killer": "e26a2fc151e9f5dc15acdaffefbfce254ec6c8aa", "mutantsTried": 4},
    {"method": "onSubmit", "branch": 6, "also": null, "detected": "yes", "killer": "21545a0578d6ff2bee0c2736ae0e8f0d52787287", "mutantsTried": 4},
    {"method": "onSubmit", "branch": 7, "also": null, "detected": "yes", "killer": "eecc5a0f26355ff764fc014d93406cfc5cdeb7c4", "mutantsTried": 4},
    {"method": "onEmailChanged", "branch": 1, "also": null, "detected": "yes", "killer": "4e220f1cc2a2a61a48274163526e502d1ba28f9a", "mutantsTried": 1},
    {"method": "onEmailChanged", "branch": 2, "also": null, "detected": "yes", "killer": "e5a791af9a60c16f68318f8dda12efa08d0d1c72", "mutantsTried": 2},
    {"method": "onEmailChanged", "branch": 3, "also": null, "detected": "yes", "killer": "b0b584f615dc4841147c189bd4c8ab03a4bf0ebe", "mutantsTried": 3},
    {"method": "onEmailChanged", "branch": 4, "also": null, "detected": "yes", "killer": "6288dbdc098275f873939e1c4824e4f97785cf7e", "mutantsTried": 4},
    {"method": "onPasswordChanged", "branch": 1, "also": null, "detected": "yes", "killer": "87b4c6de5f4fa861dd1d129a3bbbb7c4455557c1", "mutantsTried": 1},
    {"method": "onPasswordChanged", "branch": 2, "also": null, "detected": "yes", "killer": "d12d9623feabba36c6de255e3d65f087dfd18eb7", "mutantsTried": 2},
    {"method": "onPasswordChanged", "branch": 3, "also": null, "detected": "yes", "killer": "d12d9623feabba36c6de255e3d65f087dfd18eb7", "mutantsTried": 2}
  ],
  "unit": [
    {"target": "PasswordStrength", "case": "empty_is_none", "detected": "yes", "killer": "b103c6831aff28faf7cb56e2c7cdaad78f95f675", "mutantsTried": 1},
    {"target": "PasswordStrength", "case": "letters_only_is_weak", "detected": "yes", "killer": "f58e1235e6c4eb0089482b62b7bd17505cca0ed3", "mutantsTried": 2},
    {"target": "PasswordStrength", "case": "letters_and_digits_is_medium", "detected": "yes", "killer": "51dfa1b2f9bffe9f8d37095dc7d508e0ccea1310", "mutantsTried": 3},
    {"target": "PasswordStrength", "case": "with_symbol_is_strong", "detected": "yes", "killer": "f3a58adcb5215a80ffd0b07f685b90a0c32bc4bb", "mutantsTried": 4}
  ]
}
```

### 11.3 `valid/_app.web.run.json`

app contracts spec の単体テスト（通信の共通処理 2 ケース）。`tests`・`expected` は空、`responses.measured` は `false`（`openapi`・`ops` は `[]`）。単体テストのファイルの `role` は `unit-test`。

```json
{
  "format": "jsonui-verify-record",
  "version": 1,
  "kind": "run",
  "screen": "_app",
  "platform": "web",
  "tool": {"name": "jsonui-test", "version": "0.0.0"},
  "run": {
    "at": "2026-12-02T01:14:08Z",
    "durationMs": 1830,
    "command": ["node", "node_modules/vitest/vitest.mjs", "run", "tests/unit/contracts/ApiClient.contract.test.ts", "--reporter=json", "--outputFile=<run>/web/_app/vitest.json", "--coverage.enabled=true", "--coverage.provider=v8", "--coverage.reporter=json", "--coverage.reportsDirectory=<run>/web/_app/coverage", "--coverage.reportOnFailure=true", "--coverage.include=src/**/*.ts", "--coverage.include=src/**/*.tsx", "--coverage.thresholds.lines=0", "--coverage.thresholds.statements=0", "--coverage.thresholds.branches=0", "--coverage.thresholds.functions=0", "--coverage.thresholds.autoUpdate=false"],
    "exit": 0
  },
  "inputs": {
    "hash": "95c7b708eae3d73067036a3a83c4ae41f333d304522ee021c71901f53f403f62",
    "files": [
      {"path": "docs/screens/json/app_contracts.spec.json", "role": "spec", "sha256": "e76f5f173111161294c1f2510627dc9f7638c929167b81c96c5ac15abe6063fe"},
      {"path": "web/src/api/client.ts", "role": "implementation", "sha256": "b41edea0506294b40710cc7607325dd2ebec5f7a3f90ea32ca33d99ccf44899c"},
      {"path": "web/tests/unit/contracts/ApiClient.contract.test.ts", "role": "unit-test", "sha256": "205b8a328c7d8da3f0a80d2ab5a41033d03e384a683cea6d5dc48d156db31653"}
    ]
  },
  "tests": [],
  "expected": [],
  "unit": [
    {"target": "ApiClient", "case": "unauthorized_logs_out", "name": "ApiClient unauthorized_logs_out", "status": "passed", "durationMs": 9, "failure": null},
    {"target": "ApiClient", "case": "upgrade_required_shows_notice", "name": "ApiClient upgrade_required_shows_notice", "status": "passed", "durationMs": 6, "failure": null}
  ],
  "scope": {"measured": true, "real": [{"path": "web/src/api/client.ts", "executedLines": 31}], "mocked": []},
  "extents": [
    {"path": "web/src/api/client.ts", "owner": {"kind": "helper", "name": "ApiClient"}, "startLine": 1, "endLine": 72, "contracted": true, "armsTotal": 8, "armsUnexecuted": 0}
  ],
  "unexecuted": {"measured": true, "reason": null, "branches": []},
  "responses": {"measured": false, "openapi": [], "ops": []}
}
```

### 11.4 `valid/all_values.android.run.json` と `valid/all_values.ios.mutation.json`

スキーマの列挙の値を（`role` の 7 つ、`tags` の 4 つと `suppressed.rule` の 5 つは android の run で、`detected` の 4 つは ios の mutation の `rows` と `unit` のそれぞれで）、`null` になれるキーの両方の形を、少なくとも 1 回ずつ含む人工の記録。ただし HTTP のメソッドは `GET`・`POST`・`DELETE` の 3 つだけを含む（読む側は知らないメソッドも文字列のまま受け取る開いた列挙なので、残りの `PUT`・`PATCH`・`HEAD`・`OPTIONS` を入れなくても、読む側の取りこぼしは起きない。書く側の一覧は T12 がスキーマと照らす）。`executedLines` の `null` と `unexecuted.reason` の文字列の形は `min.web.run.json` の側にある。読むコードが値を 1 つでも取りこぼすと、ここで無効になる。内容に意味は無いが、§6〜§7 の定義（`before` の長さと列の幅、`armsUnexecuted` の数、分岐先の `id` の作り方、`run.command` の形）には合わせてある。ios の mutation の `onLoad` の 4 行目は、`platforms` で ios だけに置いた行（android の run の `expected` に無いのはそのため）。`statuses: []` の `refreshItems` は、操作そのものを測れなかった例。

```json
{
  "format": "jsonui-verify-record",
  "version": 1,
  "kind": "run",
  "screen": "all_values",
  "platform": "android",
  "tool": {"name": "jsonui-test", "version": "0.0.0"},
  "run": {
    "at": "2026-12-02T02:00:00Z",
    "durationMs": 95000,
    "command": ["./gradlew", "--continue", ":app:testDevDebugUnitTest", "--tests", "com.example.app.branchtests.AllValuesBranchesTest", "--tests", "com.example.app.unittests.MoneyContractTest"],
    "exit": 1
  },
  "inputs": {
    "hash": "235a926dc917af6d80f0d7f8ffdc56bcaa7283def4bfe5a95555108b0fe00fac",
    "files": [
      {"path": "../shared/Money.kt", "role": "implementation", "sha256": "cf8de4f555a49f0587510da7f2e1fcae565b9736ce1cfded882bfd7ea8bc5ff1"},
      {"path": "android/app/src/main/java/com/example/app/viewmodels/AllValuesViewModel.kt", "role": "implementation", "sha256": "73340d85eb855d76ee2d1e30a82d6a3eda2c49bb8a975f13bcfa228fa905b09b"},
      {"path": "android/app/src/test/java/com/example/app/branchtests/AllValuesBranchHarness.kt", "role": "harness", "sha256": "567a18a98f53f2dc4e81625a3e09c84e7d764d8a7e7d9aa93e1c79d19cc8df01"},
      {"path": "android/app/src/test/java/com/example/app/branchtests/AllValuesBranchesTest.kt", "role": "generated-test", "sha256": "1900b9ea8270b457dface70edd8d2b9e026d826f839c445b08fa9800eaabdf27"},
      {"path": "android/app/src/test/java/com/example/app/branchtests/JsonuiBranchRuntime.kt", "role": "runtime", "sha256": "97cdbbe556ee52d02e2912a757aff2adbd7ecbc4bd1cb11157035cf206320c89"},
      {"path": "android/app/src/test/java/com/example/app/unittests/MoneyContractTest.kt", "role": "unit-test", "sha256": "fdf9be057cee0a0b7601cafed170009e9ac93994b5ee4b48a570332b42aaee82"},
      {"path": "docs/screens/json/all_values.spec.json", "role": "spec", "sha256": "6c9fc135254485683badfe6bc66ae14f8d1553026ce97b0650d0b10ea8ef0dc0"},
      {"path": "tests/mocks/generated/items/listItems.mock.json", "role": "mock", "sha256": "4451412001ababdd3e7f7f40dd817e1575eb28f9404f50fc3f3055ae8221fe47"}
    ]
  },
  "tests": [
    {"method": "onLoad", "branch": 1, "also": null, "name": "onLoad branch 1", "status": "passed", "durationMs": 823, "failure": null},
    {"method": "onLoad", "branch": 2, "also": null, "name": "onLoad branch 2", "status": "failed", "durationMs": 1204, "failure": {"message": "expected:<visible> but was:<gone>"}},
    {"method": "onLoad", "branch": 2, "also": "503", "name": "onLoad branch 2 also 503", "status": "skipped", "durationMs": null, "failure": null}
  ],
  "expected": [
    {"method": "onLoad", "branch": 1, "also": null},
    {"method": "onLoad", "branch": 2, "also": null},
    {"method": "onLoad", "branch": 2, "also": "503"},
    {"method": "onLoad", "branch": 3, "also": null}
  ],
  "unit": [
    {"target": "Money", "case": "formats_yen", "name": "formats_yen", "status": "passed", "durationMs": 12, "failure": null},
    {"target": "Money", "case": "rejects_negative", "name": "rejects_negative", "status": "failed", "durationMs": 8, "failure": {"message": "java.lang.AssertionError"}},
    {"target": "Money", "case": "rounds_half_up", "name": "rounds_half_up", "status": "skipped", "durationMs": null, "failure": null},
    {"target": "Money", "case": "parses_comma", "name": null, "status": "missing", "durationMs": null, "failure": null}
  ],
  "scope": {
    "measured": true,
    "real": [
      {"path": "../shared/Money.kt", "executedLines": 5},
      {"path": "android/app/src/main/java/com/example/app/viewmodels/AllValuesViewModel.kt", "executedLines": 37}
    ],
    "mocked": [
      {"op": "listItems", "method": "GET", "path": "/items", "scenarios": ["default", "error_503"]},
      {"op": "ItemRepository.deleteItem", "method": "DELETE", "path": "/items/{id}", "scenarios": ["default"]}
    ]
  },
  "extents": [
    {"path": "../shared/Money.kt", "owner": {"kind": "helper", "name": "Money"}, "startLine": 1, "endLine": 40, "contracted": true, "armsTotal": 6, "armsUnexecuted": 1},
    {"path": "android/app/src/main/java/com/example/app/viewmodels/AllValuesViewModel.kt", "owner": {"kind": "method", "name": "onLoad"}, "startLine": 20, "endLine": 64, "contracted": true, "armsTotal": 16, "armsUnexecuted": 11},
    {"path": "android/app/src/main/java/com/example/app/viewmodels/AllValuesViewModel.kt", "owner": {"kind": "method", "name": "onRetry"}, "startLine": 66, "endLine": 70, "contracted": false, "armsTotal": 0, "armsUnexecuted": 0}
  ],
  "unexecuted": {
    "measured": true,
    "reason": null,
    "branches": [
      {"id": "38ca8a98f76071a65d967484539ac4c187bb353a", "path": "../shared/Money.kt", "start": {"line": 12, "column": 5}, "end": {"line": 12, "column": 39}, "kind": "if-then", "precision": "arm", "excerpt": "if (amount < 0) return \"-\" + abs()", "owner": {"kind": "helper", "name": "Money"}, "tags": [], "suppressed": {"rule": "generated", "reason": "inside a GENERATED_CODE marker region"}},
      {"id": "86a6bd2fe622bd2c3aaa2d0a28a6c9452feb7cc7", "path": "../shared/Money.kt", "start": {"line": 18, "column": 5}, "end": {"line": 20, "column": 6}, "kind": "if-then", "precision": "arm", "excerpt": "if (scale > 2) {", "owner": {"kind": "helper", "name": "Money"}, "tags": [], "suppressed": null},
      {"id": "7f5f738d573259c690289eff70c5dc9c6adc5e20", "path": "android/app/src/main/java/com/example/app/viewmodels/AllValuesViewModel.kt", "start": {"line": 22, "column": 9}, "end": {"line": 24, "column": 10}, "kind": "if-then", "precision": "arm", "excerpt": "if (items.isEmpty()) {", "owner": {"kind": "method", "name": "onLoad"}, "tags": ["early-exit"], "suppressed": null},
      {"id": "6fd6e8a67ff7df8ade4b60247129a4a8d3ce9d7d", "path": "android/app/src/main/java/com/example/app/viewmodels/AllValuesViewModel.kt", "start": {"line": 26, "column": 16}, "end": {"line": 28, "column": 10}, "kind": "if-else", "precision": "arm", "excerpt": "} else {", "owner": {"kind": "method", "name": "onLoad"}, "tags": ["marker-without-reason"], "suppressed": null},
      {"id": "4ee47c1148b98b81d6287a96adff604cf8f040d7", "path": "android/app/src/main/java/com/example/app/viewmodels/AllValuesViewModel.kt", "start": {"line": 30, "column": 9}, "end": {"line": 30, "column": 40}, "kind": "if-implicit-else", "precision": "arm", "excerpt": "if (page > 1) appendPage(items)", "owner": {"kind": "method", "name": "onLoad"}, "tags": [], "suppressed": null},
      {"id": "bc3f9f0ce8d6d22fe58d721da225cdcbf21d9301", "path": "android/app/src/main/java/com/example/app/viewmodels/AllValuesViewModel.kt", "start": {"line": 34, "column": 13}, "end": {"line": 34, "column": 52}, "kind": "switch-case", "precision": "arm", "excerpt": "is HttpException -> showError(e.code())", "owner": {"kind": "method", "name": "onLoad"}, "tags": [], "suppressed": null},
      {"id": "8c1238c253944971826da8235686106fa822cb4e", "path": "android/app/src/main/java/com/example/app/viewmodels/AllValuesViewModel.kt", "start": {"line": 35, "column": 13}, "end": {"line": 35, "column": 34}, "kind": "switch-default", "precision": "arm", "excerpt": "else -> showUnknown()", "owner": {"kind": "method", "name": "onLoad"}, "tags": [], "suppressed": null},
      {
        "id": "5876d5dff22aae66a0dfcb9bde9320f954908ca5",
        "path": "android/app/src/main/java/com/example/app/viewmodels/AllValuesViewModel.kt",
        "start": {"line": 38, "column": 31},
        "end": {"line": 38, "column": 37},
        "kind": "guard-else",
        "precision": "arm",
        "excerpt": "val id = selectedId ?: return",
        "owner": {"kind": "method", "name": "onLoad"},
        "tags": ["early-exit"],
        "suppressed": null
      },
      {
        "id": "1305eb7fa6efdb07d25af1e8b3cd9b2990b75f07",
        "path": "android/app/src/main/java/com/example/app/viewmodels/AllValuesViewModel.kt",
        "start": {"line": 39, "column": null},
        "end": {"line": 39, "column": null},
        "kind": "line-partial",
        "precision": "line",
        "excerpt": "val n = items?.size",
        "owner": {"kind": "method", "name": "onLoad"},
        "tags": [],
        "suppressed": {"rule": "compiler", "reason": "safe-call or cast nil arm"}
      },
      {
        "id": "203c8ec1a8d6bacb4ef0694085f38b64859020fa",
        "path": "android/app/src/main/java/com/example/app/viewmodels/AllValuesViewModel.kt",
        "start": {"line": 41, "column": 11},
        "end": {"line": 43, "column": 10},
        "kind": "catch",
        "precision": "arm",
        "excerpt": "} catch (e: CancellationException) {",
        "owner": {"kind": "method", "name": "onLoad"},
        "tags": ["defensive"],
        "suppressed": null
      },
      {"id": "390f6c8bb966e708644375d23e62641584249a9d", "path": "android/app/src/main/java/com/example/app/viewmodels/AllValuesViewModel.kt", "start": {"line": 46, "column": 34}, "end": {"line": 46, "column": 43}, "kind": "ternary-then", "precision": "arm", "excerpt": "val tone = if (ok) \"success\" else \"danger\"", "owner": {"kind": "method", "name": "onLoad"}, "tags": [], "suppressed": null},
      {"id": "ed5ee3377272929a60c3b8ad6f4e59f8bdc1baee", "path": "android/app/src/main/java/com/example/app/viewmodels/AllValuesViewModel.kt", "start": {"line": 46, "column": 49}, "end": {"line": 46, "column": 57}, "kind": "ternary-else", "precision": "arm", "excerpt": "val tone = if (ok) \"success\" else \"danger\"", "owner": {"kind": "method", "name": "onLoad"}, "tags": [], "suppressed": null},
      {"id": "f564ca4516d613001aa3bb2cd8e441953517ebde", "path": "android/app/src/main/java/com/example/app/viewmodels/AllValuesViewModel.kt", "start": {"line": 49, "column": 27}, "end": {"line": 49, "column": 45}, "kind": "logical-rhs", "precision": "arm", "excerpt": "if (loading || items.isNotEmpty()) return", "owner": {"kind": "method", "name": "onLoad"}, "tags": [], "suppressed": null},
      {
        "id": "17d54678bd99ce6d1e18280833a4fadd28d7004c",
        "path": "android/app/src/main/java/com/example/app/viewmodels/AllValuesViewModel.kt",
        "start": {"line": 52, "column": 31},
        "end": {"line": 54, "column": 10},
        "kind": "closure",
        "precision": "arm",
        "excerpt": "viewModelScope.launch { log(\"読み込み\") }",
        "owner": {"kind": "method", "name": "onLoad"},
        "tags": ["logging"],
        "suppressed": {"rule": "logging", "reason": "the arm only logs"}
      },
      {"id": "d770b8a2139bd59d25aaac6cf373fa42e72352bc", "path": "android/app/src/main/java/com/example/app/viewmodels/AllValuesViewModel.kt", "start": {"line": 57, "column": null}, "end": {"line": 57, "column": null}, "kind": "line-partial", "precision": "line", "excerpt": "val label = name?.trim() ?: fallback", "owner": {"kind": "method", "name": "onLoad"}, "tags": [], "suppressed": null},
      {
        "id": "c3ce321d9da4df6f4cdc09a6243d0a837d14bf42",
        "path": "android/app/src/main/java/com/example/app/viewmodels/AllValuesViewModel.kt",
        "start": {"line": 60, "column": 9},
        "end": {"line": 60, "column": 53},
        "kind": "if-then",
        "precision": "arm",
        "excerpt": "if (state == null) error(\"unexpected state\")",
        "owner": {"kind": "method", "name": "onLoad"},
        "tags": ["defensive"],
        "suppressed": {"rule": "unreachable", "reason": "the arm cannot be reached by construction (error)"}
      },
      {
        "id": "82ed40054571797bea7a63cede7950a01dc8c90e",
        "path": "android/app/src/main/java/com/example/app/viewmodels/AllValuesViewModel.kt",
        "start": {"line": 62, "column": 16},
        "end": {"line": 64, "column": 10},
        "kind": "if-else",
        "precision": "arm",
        "excerpt": "} else { // jsonui-verify: ignore covered by the screen test",
        "owner": {"kind": "method", "name": "onLoad"},
        "tags": [],
        "suppressed": {"rule": "marker", "reason": "covered by the screen test"}
      }
    ]
  },
  "responses": {
    "measured": true,
    "openapi": [
      {"path": "docs/api/common.yaml", "sha256": "083945876d883fd1888b41d8d48722f32779be33adbdb87616f6040ed29954ce"},
      {"path": "docs/api/items.yaml", "sha256": "614066627e2e05a93d9d732d1e73ae2f7f13dbe412c218fd7ac9be0ccad6b159"}
    ],
    "ops": [
      {
        "op": "listItems",
        "method": "GET",
        "path": "/items",
        "viewModelMethod": "onLoad",
        "statuses": [
          {"status": "200", "state": "covered", "by": null, "reason": null, "branch": 1},
          {"status": "401", "state": "excluded", "by": "unit", "reason": "handled by the app-wide rule", "branch": null},
          {"status": "403", "state": "excluded", "by": "unreachable", "reason": "this screen is never shown to a guest", "branch": null},
          {"status": "404", "state": "excluded", "by": "unexpressible", "reason": "depends on the server clock", "branch": null},
          {"status": "429", "state": "unmeasured", "by": null, "reason": "no scenario", "branch": null},
          {"status": "500", "state": "uncovered", "by": null, "reason": "partial", "branch": null},
          {"status": "503", "state": "covered", "by": null, "reason": null, "branch": 2},
          {"status": "5XX", "state": "not-evaluated", "by": null, "reason": "row 3 does not bind", "branch": null}
        ]
      },
      {"op": "ItemRepository.deleteItem", "method": "DELETE", "path": "/items/{id}", "viewModelMethod": null, "statuses": [{"status": "204", "state": "excluded", "by": null, "reason": "deletion moved to another screen", "branch": null}, {"status": "404", "state": "excluded", "by": null, "reason": "deletion moved to another screen", "branch": null}]},
      {"op": "refreshItems", "method": "POST", "path": "/items/refresh", "viewModelMethod": null, "statuses": []}
    ]
  }
}
```

```json
{
  "format": "jsonui-verify-record",
  "version": 1,
  "kind": "mutation",
  "screen": "all_values",
  "platform": "ios",
  "tool": {"name": "jsonui-test", "version": "0.0.0"},
  "run": {
    "at": "2026-12-02T02:10:00Z",
    "durationMs": 600000,
    "command": ["jsonui-test", "verify", "mutate", "all_values", "--platform", "ios"],
    "exit": 1
  },
  "inputs": {
    "hash": "61d67909539a37e6891116833e1e95bfb65928227143754c0c57a5e7cfbcac64",
    "files": [
      {"path": "docs/screens/json/all_values.spec.json", "role": "spec", "sha256": "6c9fc135254485683badfe6bc66ae14f8d1553026ce97b0650d0b10ea8ef0dc0"},
      {"path": "ios/App/Helpers/Money.swift", "role": "implementation", "sha256": "abe3d08f3acf0a3c31644c964e0e67c9e6c2077ad791214e50c8f9f7762464b1"},
      {"path": "ios/App/ViewModels/AllValuesViewModel.swift", "role": "implementation", "sha256": "31c0666536f6cac7503472f1e31b074c24b09c81580388138d376a5619f4add9"},
      {"path": "ios/AppTests/BranchTests/AllValuesBranchHarness.swift", "role": "harness", "sha256": "d2738d301fe7acd997049f18097981dbc7d604fec7663671a323d917f51b6179"},
      {"path": "ios/AppTests/BranchTests/AllValuesBranchesTest.swift", "role": "generated-test", "sha256": "c836af39435d2118641b4c21e22ce1c68bb99b69f24c9c519e2e5e5503525d69"},
      {"path": "ios/AppTests/BranchTests/JsonuiBranchRuntime.swift", "role": "runtime", "sha256": "826464d68cd5cf72da2e86866ff8be9dcb08434882973021834df58404f12c78"},
      {"path": "ios/AppTests/ContractTests/MoneyContractTests.swift", "role": "unit-test", "sha256": "146b194d35f4c652c4d6d020f52ecbf62e71ccde81b7409dde5f03945d543180"}
    ]
  },
  "complete": false,
  "mutants": [
    {"id": "23d55a477e4755e51763b821292a4b125312730f", "path": "ios/App/Helpers/Money.swift", "line": 9, "column": 22, "endLine": 9, "endColumn": 26, "owner": {"kind": "helper", "name": "Money"}, "operator": "literal", "before": "true", "after": "false", "status": "build_error", "killedBy": []},
    {"id": "555e90082abc0a8681a0363c9c2849f9adb0a1b3", "path": "ios/App/ViewModels/AllValuesViewModel.swift", "line": 21, "column": 15, "endLine": 21, "endColumn": 33, "owner": {"kind": "method", "name": "onLoad"}, "operator": "guard_off", "before": "data.items.isEmpty", "after": "false", "status": "killed", "killedBy": [{"method": "onLoad", "branch": 1, "also": null}]},
    {"id": "25b1ca7ab332e6231a86eac3aa4f286557490183", "path": "ios/App/ViewModels/AllValuesViewModel.swift", "line": 24, "column": 12, "endLine": 24, "endColumn": 20, "owner": {"kind": "method", "name": "onLoad"}, "operator": "cond_negate", "before": "page > 1", "after": "!(page > 1)", "status": "killed", "killedBy": [{"method": "onLoad", "branch": 2, "also": "503"}, {"target": "Money", "case": "formats_yen"}]},
    {"id": "d563e8d8e4613b8b3cf38017d9dc54f9e2011c9a", "path": "ios/App/ViewModels/AllValuesViewModel.swift", "line": 27, "column": 20, "endLine": 27, "endColumn": 22, "owner": {"kind": "method", "name": "onLoad"}, "operator": "rel_swap", "before": "==", "after": "!=", "status": "survived", "killedBy": []},
    {"id": "55613f8b3b85bb634a6fb60a84289229df43de12", "path": "ios/App/ViewModels/AllValuesViewModel.swift", "line": 30, "column": 24, "endLine": 30, "endColumn": 26, "owner": {"kind": "method", "name": "onLoad"}, "operator": "logic_swap", "before": "||", "after": "&&", "status": "no_coverage", "killedBy": []},
    {"id": "003fefb04bc9de220a3006604de322ad9dddc0d9", "path": "ios/App/ViewModels/AllValuesViewModel.swift", "line": 33, "column": 9, "endLine": 33, "endColumn": 41, "owner": {"kind": "method", "name": "onLoad"}, "operator": "field_drop", "before": "data.errorVisibility = \"visible\"", "after": "", "status": "timeout", "killedBy": []},
    {"id": "bb291ca4b68bb3430f7e506ae9c7be01998318a6", "path": "ios/App/ViewModels/AllValuesViewModel.swift", "line": 36, "column": 9, "endLine": 36, "endColumn": 27, "owner": {"kind": "method", "name": "onLoad"}, "operator": "call_drop", "before": "navigateToDetail()", "after": "", "status": "skipped_equivalent", "killedBy": []}
  ],
  "rows": [
    {"method": "onLoad", "branch": 1, "also": null, "detected": "yes", "killer": "555e90082abc0a8681a0363c9c2849f9adb0a1b3", "mutantsTried": 1},
    {"method": "onLoad", "branch": 2, "also": null, "detected": "no", "killer": null, "mutantsTried": 2},
    {"method": "onLoad", "branch": 2, "also": "503", "detected": "yes", "killer": "25b1ca7ab332e6231a86eac3aa4f286557490183", "mutantsTried": 2},
    {"method": "onLoad", "branch": 3, "also": null, "detected": "unknown", "killer": null, "mutantsTried": 0},
    {"method": "onLoad", "branch": 4, "also": null, "detected": "not_applicable", "killer": null, "mutantsTried": 0}
  ],
  "unit": [
    {"target": "Money", "case": "formats_yen", "detected": "yes", "killer": "25b1ca7ab332e6231a86eac3aa4f286557490183", "mutantsTried": 1},
    {"target": "Money", "case": "rejects_negative", "detected": "no", "killer": null, "mutantsTried": 1},
    {"target": "Money", "case": "rounds_half_up", "detected": "unknown", "killer": null, "mutantsTried": 0},
    {"target": "Money", "case": "parses_comma", "detected": "not_applicable", "killer": null, "mutantsTried": 0}
  ]
}
```

### 11.5 `valid/min.web.run.json` と `valid/min.web.mutation.json`

いちばん小さい記録。`inputs` は §4.4 の例 A の 3 ファイル。カバレッジが取れなかった実行の形（`scope.measured`・`unexecuted.measured` が偽、`scope.real` は代わりの一覧で `executedLines` が `null`、`extents` は `[]`、`responses.measured` が偽）になっている。§11.7 の壊れた記録の多くは、この 2 つを 1 か所だけ変えて作る。

```json
{
  "format": "jsonui-verify-record",
  "version": 1,
  "kind": "run",
  "screen": "min",
  "platform": "web",
  "tool": {"name": "jsonui-test", "version": "0.0.0"},
  "run": {"at": "2026-12-02T01:14:00Z", "durationMs": 10, "command": ["node", "node_modules/vitest/vitest.mjs", "run", "tests/unit/generated/min.branches.test.ts", "--reporter=json", "--outputFile=<run>/web/min/vitest.json"], "exit": 0},
  "inputs": {
    "hash": "ff1662d942cb5388fbd58d24a7fca0bb42a6bfd988b1ee584a470dcb3bca3ef9",
    "files": [
      {"path": "B.txt", "role": "harness", "sha256": "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"},
      {"path": "a.txt", "role": "spec", "sha256": "5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03"},
      {"path": "src/あ.ts", "role": "implementation", "sha256": "2d711642b726b04401627ca9fbac32f5c8530fb1903cc4db02258717921a4881"}
    ]
  },
  "tests": [
    {"method": "onTap", "branch": 1, "also": null, "name": "min.onTap branch 1: (empty when)", "status": "passed", "durationMs": 1, "failure": null}
  ],
  "expected": [{"method": "onTap", "branch": 1, "also": null}],
  "unit": [],
  "scope": {"measured": false, "real": [{"path": "src/あ.ts", "executedLines": null}], "mocked": []},
  "extents": [],
  "unexecuted": {"measured": false, "reason": "@vitest/coverage-v8 is not installed", "branches": []},
  "responses": {"measured": false, "openapi": [], "ops": []}
}
```

```json
{
  "format": "jsonui-verify-record",
  "version": 1,
  "kind": "mutation",
  "screen": "min",
  "platform": "web",
  "tool": {"name": "jsonui-test", "version": "0.0.0"},
  "run": {"at": "2026-12-02T01:16:30Z", "durationMs": 20, "command": ["jsonui-test", "verify", "mutate", "min", "--platform", "web"], "exit": 0},
  "inputs": {
    "hash": "ff1662d942cb5388fbd58d24a7fca0bb42a6bfd988b1ee584a470dcb3bca3ef9",
    "files": [
      {"path": "B.txt", "role": "harness", "sha256": "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"},
      {"path": "a.txt", "role": "spec", "sha256": "5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03"},
      {"path": "src/あ.ts", "role": "implementation", "sha256": "2d711642b726b04401627ca9fbac32f5c8530fb1903cc4db02258717921a4881"}
    ]
  },
  "complete": true,
  "mutants": [
    {"id": "486ccd45b98fdb8d6cba4dfcd243873210b16f8d", "path": "src/あ.ts", "line": 1, "column": 1, "endLine": 1, "endColumn": 2, "owner": {"kind": "method", "name": "onTap"}, "operator": "cond_negate", "before": "x", "after": "!(x)", "status": "killed", "killedBy": [{"method": "onTap", "branch": 1, "also": null}]}
  ],
  "rows": [
    {"method": "onTap", "branch": 1, "also": null, "detected": "yes", "killer": "486ccd45b98fdb8d6cba4dfcd243873210b16f8d", "mutantsTried": 1}
  ],
  "unit": []
}
```

### 11.6 `vectors.json`

store key（§1.3）、結合ハッシュ（§4.4）、テストの名前（§3.3）、パスの形（§4.2）、記録のファイル名（§2.1）の試験データ。`names` の `key` が `null` のものは「分岐テストの名前ではない」。`control` が真のものは、キーは取り出せるが記録には入れない。`recordNames` の `parts` は `parse_record_name` の答え（`null` は「記録の名前ではない」）で、`parts` が `null` でないものは `record_name(*parts)` が `name` に戻る。

```json
{
  "storeKey": [
    {"commonDir": "/work/shop/.git", "appRel": ".", "key": "ef5f398d8a83af45"},
    {"commonDir": "/work/shop/.git", "appRel": "mobile", "key": "a9ecd40c4acffe28"},
    {"commonDir": "/work/shop/.git", "appRel": "apps/admin", "key": "0e7d747698a9a5d4"},
    {"commonDir": "/work/shop/.git/modules/web", "appRel": ".", "key": "86025acbb9a2545f"},
    {"commonDir": "/work/shop/.git/worktrees/fix-409/modules/web", "appRel": ".", "key": "b9d53ba4e3d12f58"},
    {"commonDir": "/work/店/.git", "appRel": "アプリ", "key": "12c054012adbbb36"}
  ],
  "combinedHash": [
    {"files": [{"path": "a.txt", "sha256": "5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03"}, {"path": "src/あ.ts", "sha256": "2d711642b726b04401627ca9fbac32f5c8530fb1903cc4db02258717921a4881"}, {"path": "B.txt", "sha256": "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"}], "hash": "ff1662d942cb5388fbd58d24a7fca0bb42a6bfd988b1ee584a470dcb3bca3ef9"},
    {
      "files": [
        {"path": "😀.txt", "sha256": "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"},
        {"path": "Ａ.txt", "sha256": "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"},
        {"path": "a/b.txt", "sha256": "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"},
        {"path": "a.txt", "sha256": "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"},
        {"path": "a-b.txt", "sha256": "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"}
      ],
      "hash": "3b34cb1f47f196b34028938497335474d14e4c7ab730b9ef1c038ef0faa673b2"
    },
    {"files": [], "hash": "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"}
  ],
  "names": [
    {"platform": "web", "screen": "register", "describe": "register.onSubmit", "title": "branch 3: data.isSubmitting=true", "key": {"method": "onSubmit", "branch": 3, "also": null}, "control": false},
    {"platform": "web", "screen": "register", "describe": "register.onSubmit", "title": "branch 7: api.createUser=\"error_503\"", "key": {"method": "onSubmit", "branch": 7, "also": null}, "control": false},
    {"platform": "web", "screen": "register", "describe": "register.onSubmit", "title": "branch 2: api.createUser=\"default\" [+500 via error_500]", "key": {"method": "onSubmit", "branch": 2, "also": "500"}, "control": false},
    {"platform": "web", "screen": "register", "describe": "register.onSubmit", "title": "branch 2: harness.session=\"absent\" [control: session=present instead of absent]", "key": {"method": "onSubmit", "branch": 2, "also": null}, "control": true},
    {"platform": "web", "screen": "register", "describe": "register.onSubmit", "title": "branch 2: api.createUser=\"default\" [+500 via error_500] [control: session=present instead of absent]", "key": {"method": "onSubmit", "branch": 2, "also": "500"}, "control": true},
    {"platform": "web", "screen": "register", "describe": "register.onSubmit", "title": "branch 12: (empty when)", "key": {"method": "onSubmit", "branch": 12, "also": null}, "control": false},
    {"platform": "web", "screen": "register", "describe": "register.onSubmit", "title": "branch 0: data.x=1", "key": null, "control": false},
    {"platform": "web", "screen": "register", "describe": "register.onSubmit", "title": "renders the form", "key": null, "control": false},
    {"platform": "web", "screen": "register", "describe": "login.onSubmit", "title": "branch 1: (empty when)", "key": null, "control": false},
    {"platform": "android", "name": "onSubmit branch 1", "key": {"method": "onSubmit", "branch": 1, "also": null}, "control": false},
    {"platform": "android", "name": "onSubmit branch 2 also 500", "key": {"method": "onSubmit", "branch": 2, "also": "500"}, "control": false},
    {"platform": "android", "name": "onSubmit branch 2 control", "key": {"method": "onSubmit", "branch": 2, "also": null}, "control": true},
    {"platform": "android", "name": "on_submit branch 10 also 503 control", "key": {"method": "on_submit", "branch": 10, "also": "503"}, "control": true},
    {"platform": "android", "name": "onSubmit branch 01", "key": null, "control": false},
    {"platform": "android", "name": "empty_is_none", "key": null, "control": false},
    {"platform": "ios", "name": "test_onSubmit_branch_1()", "key": {"method": "onSubmit", "branch": 1, "also": null}, "control": false},
    {"platform": "ios", "name": "test_onSubmit_branch_2_also_500()", "key": {"method": "onSubmit", "branch": 2, "also": "500"}, "control": false},
    {"platform": "ios", "name": "test_onSubmit_branch_2_control", "key": {"method": "onSubmit", "branch": 2, "also": null}, "control": true},
    {"platform": "ios", "name": "test_select_branch_2_branch_1()", "key": {"method": "select_branch_2", "branch": 1, "also": null}, "control": false},
    {"platform": "ios", "name": "test_a_branch_1_also_500_branch_2()", "key": {"method": "a_branch_1_also_500", "branch": 2, "also": null}, "control": false},
    {"platform": "ios", "name": "test_empty_is_none()", "key": null, "control": false},
    {"platform": "android", "name": "送信 branch 1", "key": null, "control": false},
    {"platform": "ios", "name": "test_送信_branch_1()", "key": null, "control": false},
    {"platform": "android", "name": "onSubmit branch 1\n", "key": null, "control": false},
    {"platform": "web", "screen": "register", "describe": "register.onSubmit", "title": "branch 1: data.x=1\n", "key": null, "control": false}
  ],
  "paths": [
    {"path": "a.txt", "valid": true},
    {"path": "web/src/a.ts", "valid": true},
    {"path": "../docs/x.json", "valid": true},
    {"path": "../../x", "valid": true},
    {"path": ".gitignore", "valid": true},
    {"path": "a/..b/c", "valid": true},
    {"path": "..a", "valid": true},
    {"path": "src/あ.ts", "valid": true},
    {"path": "", "valid": false},
    {"path": "/a", "valid": false},
    {"path": "a/", "valid": false},
    {"path": "a//b", "valid": false},
    {"path": "./a", "valid": false},
    {"path": "a/./b", "valid": false},
    {"path": "a/../b", "valid": false},
    {"path": "..", "valid": false},
    {"path": "../..", "valid": false},
    {"path": "a/..", "valid": false},
    {"path": "a\u0000b", "valid": false},
    {"path": "a\nb", "valid": false},
    {"path": "a.txt\n", "valid": false}
  ],
  "recordNames": [
    {"name": "register.web.run.json", "parts": ["register", "web", "run"]},
    {"name": "a.b.web.run.json", "parts": ["a.b", "web", "run"]},
    {"name": "_app.ios.mutation.json", "parts": ["_app", "ios", "mutation"]},
    {"name": "店.android.run.json", "parts": ["店", "android", "run"]},
    {"name": ".web.run.json", "parts": null},
    {"name": ".x.web.run.json", "parts": null},
    {"name": "x.tvos.run.json", "parts": null},
    {"name": ".x.web.run.json.1.ab.tmp", "parts": null},
    {"name": "x.web.run.json\n", "parts": null},
    {"name": "x.web.RUN.json", "parts": null}
  ]
}
```

### 11.7 壊れた記録と、緩く読む記録

`expect.json` は、サンプルの木の中の記録のファイルの相対パス → 期待する結果（`"ok"` か理由コード）。両方の実装の試験が、このファイルの全部の項目を読み、木の中にこのファイルに載っていない記録が無いことも確かめる。キーはパスの UTF-8 のバイト順に並べる。

```json
{
  "invalid/also-number/min.web.run.json": "shape",
  "invalid/array/min.web.run.json": "shape",
  "invalid/at-not-a-date/min.web.run.json": "shape",
  "invalid/bad-utf8/min.web.run.json": "not-json",
  "invalid/bom/min.web.run.json": "not-json",
  "invalid/branch-zero/min.web.run.json": "shape",
  "invalid/deep-nesting/min.web.run.json": "not-json",
  "invalid/duplicate-expected/min.web.run.json": "keys",
  "invalid/duplicate-object-key/min.web.run.json": "shape",
  "invalid/duplicate-test/min.web.run.json": "keys",
  "invalid/duration-float/min.web.run.json": "shape",
  "invalid/empty/min.web.run.json": "not-json",
  "invalid/extent-path/_app.web.run.json": "shape",
  "invalid/files-empty/min.web.run.json": "shape",
  "invalid/format-missing/min.web.run.json": "format",
  "invalid/format/min.web.run.json": "format",
  "invalid/hash-mismatch/min.web.run.json": "inputs-hash",
  "invalid/hash-stale-file/min.web.run.json": "inputs-hash",
  "invalid/int-too-large/min.web.run.json": "shape",
  "invalid/kind/min.web.run.json": "name",
  "invalid/missing-last-brace/min.web.run.json": "not-json",
  "invalid/missing-tests/min.web.run.json": "shape",
  "invalid/mutation-detected/min.web.mutation.json": "shape",
  "invalid/mutation-duplicate-id/min.web.mutation.json": "keys",
  "invalid/mutation-killer-dangling/min.web.mutation.json": "refs",
  "invalid/mutation-killer-extra/min.web.mutation.json": "refs",
  "invalid/mutation-killer-null/min.web.mutation.json": "refs",
  "invalid/mutation-kind/min.web.mutation.json": "name",
  "invalid/mutation-status/min.web.mutation.json": "shape",
  "invalid/not-json/min.web.run.json": "not-json",
  "invalid/openapi-duplicate/register.web.run.json": "keys",
  "invalid/openapi-path/register.web.run.json": "shape",
  "invalid/path-absolute/min.web.run.json": "inputs",
  "invalid/path-dotdot/min.web.run.json": "inputs",
  "invalid/path-duplicate/min.web.run.json": "inputs",
  "invalid/platform/min.web.run.json": "name",
  "invalid/screen/min.web.run.json": "name",
  "invalid/sha-uppercase/min.web.run.json": "shape",
  "invalid/status/min.web.run.json": "shape",
  "invalid/tests-object/min.web.run.json": "shape",
  "invalid/truncated-array/min.web.run.json": "not-json",
  "invalid/version-2/min.web.run.json": "version",
  "invalid/version-string/min.web.run.json": "version",
  "tolerated/future/min.web.mutation.json": "ok",
  "tolerated/future/min.web.run.json": "ok",
  "tolerated/null-arms/_app.web.run.json": "ok",
  "valid/_app.web.run.json": "ok",
  "valid/all_values.android.run.json": "ok",
  "valid/all_values.ios.mutation.json": "ok",
  "valid/min.web.mutation.json": "ok",
  "valid/min.web.run.json": "ok",
  "valid/register.web.mutation.json": "ok",
  "valid/register.web.run.json": "ok"
}
```

作り方（「もと」のファイルを、「変える所」だけ変える。`inputs.hash` は、表に書いていない限り計算し直さない。足すキーは、その object の最後に置く。「バイト列」と書いた行は、もとのファイルのバイト列そのものを変える）。「結果」の列は、場所まで含めた理由コードで、`expect.json` には `:` より前だけを書く:

| ケース（`invalid/<ケース>/` の下） | もと | 変える所 | 結果（コード: 場所） |
|---|---|---|---|
| `not-json` | `min.web.run.json` | バイト列: ファイルの内容を `{"format": "jsonui-verify-record",` と改行 1 つ（35 バイト）にする | `not-json` |
| `empty` | `min.web.run.json` | バイト列: ファイルを 0 バイトにする | `not-json` |
| `missing-last-brace` | `min.web.run.json` | バイト列: 最後の 2 バイト（`}` と改行）を除く | `not-json` |
| `truncated-array` | `min.web.run.json` | バイト列: `  "tests": [` の行の改行までで切る（それより後ろを除く） | `not-json` |
| `bad-utf8` | `min.web.run.json` | バイト列: 最初の `e3 81 82`（`あ`）の 3 バイトを `ff` 1 バイトにする | `not-json` |
| `bom` | `min.web.run.json` | バイト列: 先頭に `ef bb bf` を足す | `not-json` |
| `deep-nesting` | `min.web.run.json` | バイト列: ファイルの内容を `[` 65 個、`]` 65 個、改行 1 つ（131 バイト）にする | `not-json` |
| `duplicate-object-key` | `min.web.run.json` | バイト列: `  "screen": "min",` の行を、同じ行 2 つにする | `shape:$` |
| `array` | `min.web.run.json` | バイト列: ファイルの内容を `[]` と改行 1 つにする | `shape:$` |
| `format` | `min.web.run.json` | `format` を `"jsonui-test-results"` にする | `format` |
| `format-missing` | `min.web.run.json` | `format` のキーを消す | `format` |
| `version-2` | `min.web.run.json` | `version` を `2` にする | `version` |
| `version-string` | `min.web.run.json` | `version` を `"1"`（文字列）にする | `version` |
| `kind` | `min.web.run.json` | `kind` を `"mutation"` にする（ファイル名は `run` のまま） | `name` |
| `screen` | `min.web.run.json` | `screen` を `"other"` にする | `name` |
| `platform` | `min.web.run.json` | `platform` を `"ios"` にする | `name` |
| `at-not-a-date` | `min.web.run.json` | `run.at` を `"2026-13-02T01:14:00Z"` にする（形は合うが 13 月は無い） | `shape:run.at` |
| `duration-float` | `min.web.run.json` | `run.durationMs` を `10.0` にする | `shape:run.durationMs` |
| `int-too-large` | `min.web.run.json` | `run.durationMs` を `9007199254740992`（2<sup>53</sup>）にする | `shape:run.durationMs` |
| `sha-uppercase` | `min.web.run.json` | `inputs.files[0].sha256` を大文字にする | `shape:inputs.files[0].sha256` |
| `files-empty` | `min.web.run.json` | `inputs.files` を `[]` にする | `shape:inputs.files` |
| `missing-tests` | `min.web.run.json` | `tests` のキーを消す | `shape:tests` |
| `tests-object` | `min.web.run.json` | `tests` を `{}` にする | `shape:tests` |
| `status` | `min.web.run.json` | `tests[0].status` を `"ok"` にする | `shape:tests[0].status` |
| `branch-zero` | `min.web.run.json` | `tests[0].branch` を `0` にする | `shape:tests[0].branch` |
| `also-number` | `min.web.run.json` | `tests[0].also` を `503`（数）にする | `shape:tests[0].also` |
| `extent-path` | `_app.web.run.json` | `extents[0].path` を `"a/../b"` にする | `shape:extents[0].path` |
| `openapi-path` | `register.web.run.json` | `responses.openapi[0].path` を `"/docs/api/openapi.yaml"` にする | `shape:responses.openapi[0].path` |
| `path-absolute` | `min.web.run.json` | `inputs.files[0].path` を `"/B.txt"` にする | `inputs:files[0]` |
| `path-dotdot` | `min.web.run.json` | `inputs.files[0].path` を `"x/../B.txt"` にする | `inputs:files[0]` |
| `path-duplicate` | `min.web.run.json` | `inputs.files[1].path` を `"B.txt"`（`files[0]` と同じ）にする | `inputs:files[1]` |
| `hash-mismatch` | `min.web.run.json` | `inputs.hash` を `0` 64 桁にする | `inputs-hash` |
| `hash-stale-file` | `min.web.run.json` | `inputs.files[1].sha256` を `files[2]` の値にする（`inputs.hash` はそのまま） | `inputs-hash` |
| `duplicate-test` | `min.web.run.json` | `tests` を、もとの 1 件を 2 回並べた配列にする | `keys:tests[1]` |
| `duplicate-expected` | `min.web.run.json` | `expected` を、もとの 1 件を 2 回並べた配列にする | `keys:expected[1]` |
| `openapi-duplicate` | `register.web.run.json` | `responses.openapi` を、もとの 1 件を 2 回並べた配列にする | `keys:responses.openapi[1]` |
| `mutation-kind` | `min.web.mutation.json` | `kind` を `"run"` にする（ファイル名は `mutation` のまま） | `name` |
| `mutation-detected` | `min.web.mutation.json` | `rows[0].detected` を `"maybe"` にする | `shape:rows[0].detected` |
| `mutation-status` | `min.web.mutation.json` | `mutants[0].status` を `"pending"` にする | `shape:mutants[0].status` |
| `mutation-duplicate-id` | `min.web.mutation.json` | `mutants` を、もとの 1 件を 2 回並べた配列にする | `keys:mutants[1]` |
| `mutation-killer-null` | `min.web.mutation.json` | `rows[0].killer` を `null` にする（`detected` は `yes` のまま） | `refs:rows[0]` |
| `mutation-killer-dangling` | `min.web.mutation.json` | `rows[0].killer` を `0` 40 桁にする | `refs:rows[0]` |
| `mutation-killer-extra` | `min.web.mutation.json` | `rows[0].detected` を `"no"` にする（`killer` はそのまま） | `refs:rows[0]` |

`not-json` の 7 つは、`JReader` のような緩い読み取りでは通ってしまう切れ方・文字の誤りを 1 つずつ含む（`missing-last-brace` は最後の `}` だけが無い、`truncated-array` は配列の途中で終わる、`bad-utf8` は 1 バイトだけ壊れている）。どれも両方の実装で `not-json` にならなければならない（§8.1 の 3）。

| 緩く読む記録 | もと | 変える所 |
|---|---|---|
| `tolerated/future/min.web.run.json` | `min.web.run.json` | 最上位に `"generator": {"name": "x"}` を足す。`tests[0]` に `"attempts": 2` を足す。`inputs.files[1]` に `"size": 6` を足し、その `role` を `"config"` にする。`scope.mocked` を `[{"op": "search", "method": "QUERY", "path": "/search", "scenarios": ["default"], "side": false}]` にする。`unexecuted` を下の値にする |
| `tolerated/future/min.web.mutation.json` | `min.web.mutation.json` | 最上位に `"budgetSec": 600` を足す。`mutants[0].operator` を `"arith_swap"` にし、`mutants[0]` に `"reachedBy": []` を足す。`rows[0]` に `"durationMs": 5` を足す |
| `tolerated/null-arms/_app.web.run.json` | `_app.web.run.json` | `extents[0].armsTotal` と `extents[0].armsUnexecuted` を `null` にする（下書きの形。§5.1 の 3） |

`tolerated/future/min.web.run.json` の `unexecuted`（`suppressed.rule` の `policy` は 5 つの規則に無い値）:

```json
{
  "measured": true,
  "reason": null,
  "tool": "v8",
  "branches": [
    {"id": "ccc8af7adfc59f21336e2c55f95080acdc04a0e1", "path": "src/あ.ts", "start": {"line": 1, "column": 1}, "end": {"line": 1, "column": 2}, "kind": "loop-zero", "precision": "arm", "excerpt": "x", "owner": {"kind": "method", "name": "onTap"}, "tags": [], "suppressed": {"rule": "policy", "reason": "ignored by a team rule"}}
  ]
}
```

`tolerated/` の 3 つは、スキーマには合わない（知らないキー、開いた列挙の知らない値、分岐先の数の `null` がある）が、読む側は `ok` で読み、足したキーと値以外はもとの記録と同じ内容にならなければならない（`null-arms` の 2 つの数は「未計測」として持つ）。`validate_record(doc, strict=True)` は `strict:` で始まる値を返す。

## 12. 壊れた記録とビューアの振る舞い

どの場合も、ビューアは落ちない・固まらない（入れ子の深さは §8.1 の 3 で 64 段までに限るので、読み取りの再帰でスタックを使い切らない）。記録が使えないときの状態は「未計測」で、「検証済み」にも「テストなし・失敗」にもしない（記録がないものを「検証済み」と表示しない。00 章の 3.3 の「未計測」）。下の表の「記録の状態」は §8.4 の説明のための名前である。

| # | 場面 | 記録の状態 | ビューアの振る舞い |
|---|---|---|---|
| 1 | 置き場所が決まらない（git の外、git が無い） | `missing` | そのアプリの全部の画面で、記録が決める項目（検出・最新）は判定できない。文言は出さない（記録が無いのと同じ） |
| 2 | `<base>` や `<base>/<store key>` が無い、その名前のファイルが無い | `missing` | 同上 |
| 3 | ファイルを開けない（権限が無い、ディレクトリである） | `invalid(unreadable)` | 「記録を開けません」。項目は判定できない |
| 4 | 8 MiB を超える | `invalid(too-large)` | 「記録が大きすぎます（8 MB まで）」。中身は読まない（メモリに載せない） |
| 5 | 空のファイル、途中で切れた JSON、UTF-8 でない、BOM で始まる、入れ子が 64 段を超える、`NaN` のような JSON に無い語 | `invalid(not-json)` | 「記録が JSON として読めません」 |
| 6 | 最上位が配列や文字列 | `invalid(shape)` | 「記録の形が正しくありません（$）」 |
| 7 | 別の形式のファイル（`format` が違う・無い） | `invalid(format)` | 「検証の記録ではありません」 |
| 8 | `version` が 2 以上（新しいツールチェーンが書いた）、0、文字列、無い | `invalid(version)` | 「この記録は version 2 です。このビューアが読めるのは version 1 だけです」。一部も読まない |
| 9 | 中身の `screen`・`platform`・`kind` がファイル名と違う（別の画面の記録を手で写した） | `invalid(name)` | 「記録の中身（画面・プラットフォーム・種類）がファイル名と合いません」 |
| 10 | 必須のキーが無い、型が違う、閉じた列挙に知らない値、`sha256` が大文字、`branch` が 0、`also` が数、同じキーが 2 回、整数が `12.0` や 2<sup>53</sup> 以上、`run.at` が日時でない、`responses.openapi[].path` が §4.2 の形でない | `invalid(shape)` | 「記録の形が正しくありません（tests[3].status）」のように場所を付ける。配列の 1 件だけが壊れていても、記録全体を使わない |
| 11 | `inputs.files[].path` が絶対パス、途中に `..`、同じパスが 2 回 | `invalid(inputs)` | 「入力ファイルの一覧が正しくありません（files[2]）」。記録のパスでファイルを開く前に止まる |
| 12 | `inputs.hash` が `files` と合わない（手で書き換えた、書く側の不具合） | `invalid(inputs-hash)` | 「記録のハッシュが入力ファイルの一覧と合いません」 |
| 13 | `tests`・`expected`・`unit`・`rows` に同じキーが 2 回、`mutants` に同じ `id` が 2 回、`responses.openapi` に同じ `path` が 2 回 | `invalid(keys)` | 「記録の中で同じテスト・ミュータント・ファイルが 2 回出てきます（tests[5]）」 |
| 14 | `detected` が `yes` なのに `killer` が `null`、`killer` が `mutants` に無い | `invalid(refs)` | 「ミュータントへの参照が切れています（rows[2]）」 |
| 15 | 知らないキーがある（新しいツールチェーンがキーを足した） | 読める | 無視して読む。文言は出さない |
| 16 | 開いた列挙に知らない値（`role`・分岐先の `kind`・`tags`・`operator`・`suppressed.rule`・HTTP メソッド） | 読める | その文字列のまま持ち、表示するところではそのまま出す |
| 16a | `extents[].armsTotal`・`armsUnexecuted` が `null`（下書きの形の記録） | 読める | その範囲の分岐先の数は未計測（「分岐なし」にも「検証なし」にもしない） |
| 17 | 記録は読めるが、入力のファイルがいまのツリーと違う（古い記録、別の worktree で書いた記録） | `stale` | 「最新」も「検出」も判定できない（未計測）。違っていたファイルを、`changed`・`missing`・`outside` の別とともに表示する |
| 18 | 入力のファイルがツリーに無い | `stale`（`missing`） | 同上 |
| 19 | `path` が見ているプロジェクトの外を指す（R の外へ出て、さらに最上位の外） | `stale`（`outside`） | 同上。そのファイルは開かない |
| 20 | `run` は `fresh`、`mutation` は `stale`（実装を変えて `verify run` だけやり直した） | それぞれ | 「最新」は `run` で判定し、「検出」は判定できない（未計測） |
| 21 | `mutation` はあるが `run` が無い | それぞれ | 「検出」は `mutation` だけで判定する。「最新」は判定できない |
| 21a | `run` の記録は読めるが、`responses.openapi` のファイルがいまのツリーと違う・無い（API の定義だけを書き換えた） | `run` は `fresh` のまま | API の部品のレスポンスの四角だけを未計測にする。ほかの部品と行は変わらない（§6.7） |
| 21b | `detected` が `not_applicable`・`unknown` | 読める | その行の「検出」は未計測（理由「適用できるミューテーションがない」・「未実行」）。検証済みにはしない（§8.4） |
| 22 | `expected` にあって `tests` に無いキー | 読める | その行は「テスト結果が無い」（§8.4）。記録は有効 |
| 23 | `tests` にあって、いまの spec に無いキー | 読める | 使わない |
| 24 | `mutants` が数千件、`unexecuted.branches` が数千件（上限の中） | 読める | 読み込みはメインスレッドの外。読んだあとは §13.2 の構造体だけを持ち、JSON の木は捨てる |
| 25 | 読んでいる最中に書き換えられた | 読める | 開いた時点のファイルを最後まで読む（§2.3）。次の確認（表示中のページだけ、既存の 10 秒ごとの確認。02 章の 8.4）で `FileStamp` が変わっていれば読み直す |
| 26 | 置き場所に `.<名前>.<pid>.<乱数>.tmp` や関係のないファイルがある | — | 名前が §2.1 の形でないものは見ない |
| 27 | `run.at` が未来の時刻 | 読める | そのまま表示する。鮮度はハッシュだけで決める |
| 28 | スキーマの条件（X8〜X12・X14）が破れている（`passed` なのに `failure` がある、`armsUnexecuted` が `armsTotal` より大きい、並べ順が違う） | 読める | 無効にしない。`failure` は `failed` のときだけ使う。数はそのまま使う |

## 13. 実装するもの

### 13.1 ツールチェーン（`jsonui-cli`）

新設: `test_tools/jsonui_test_cli/verify/__init__.py`（空）、`test_tools/jsonui_test_cli/verify/proc.py`（下の「R が置く `proc.py`」）、`test_tools/jsonui_test_cli/verify/record.py`。`record.py` はプロセスの起動を書かない（git は `proc.py` の `capture` を通す）。`record.py` の、この章で形を決めた関数:

| 関数 | 節 |
|---|---|
| `verify_base() -> Path` | §1.1 |
| `canonical_path(path) -> str`、`canonical_dir = canonical_path` | §1.2・§4.2 |
| `store_key(common_dir: str, app_rel: str) -> str` | §1.2 |
| `locate_store(app_dir) -> StoreLocation` | §1.2 |
| `record_name(screen: str, platform: str, kind: str) -> str`、`parse_record_name(name: str) -> tuple[str, str, str] \| None` | §2.1 |
| `write_record(store_dir: Path, doc: dict) -> Path` | §2.2 |
| `read_record(path: Path, *, limit: int = MAX_RECORD_BYTES) -> tuple[dict \| None, str \| None]` | §8.1 |
| `validate_record(doc, *, file_name=None, strict=False) -> str \| None` | §8.1 |
| `record_path(abs_path, repo_root: str) -> str`、`is_valid_record_path(path: str) -> bool` | §4.2 |
| `sha256_file(path) -> str` | §4.3 |
| `combined_hash(files) -> str`、`build_inputs(entries, repo_root: str) -> dict` | §4.4 |
| `test_name(platform: str, method: str, branch: int, also: str \| None) -> str` | §3.2（Android・iOS の名前の全体。iOS は `()` を付けない。web は `ValueError`: 題は生成器が作る） |
| `parse_test_name(platform: str, name: str) -> tuple[str, int, str \| None, bool] \| None`、`parse_web_title(title: str) -> tuple[int, str \| None, bool] \| None` | §3.3（最後の真偽値は control の写しかどうか） |
| `branch_id(path, owner_kind, owner_name, kind, excerpt, occurrence: int) -> str`、`mutant_id(path, owner_kind, owner_name, operator, before, occurrence: int) -> str` | §6.6・§7 |

定数（スキーマと同じでなければならない。§14.1 の T12 が比べる）。列挙はどれもスキーマの `enum` と同じ順のタプル:

| 定数 | 値 |
|---|---|
| `FORMAT`・`VERSION` | `"jsonui-verify-record"`・`1` |
| `PLATFORMS` | `("ios", "android", "web")` |
| `KINDS` | `("run", "mutation")`（スキーマでは `runRecord`・`mutationRecord` の `kind` の `const` の 2 つ。T12 はその 2 つを `$defs` の順に並べて比べる） |
| `ROLES` | `("spec", "generated-test", "runtime", "harness", "unit-test", "mock", "implementation")`（§4.1 の優先の順と同じ） |
| `TEST_STATUSES`・`UNIT_STATUSES` | `("passed", "failed", "skipped")`・`("passed", "failed", "skipped", "missing")` |
| `OWNER_KINDS`・`PRECISIONS` | `("method", "helper")`・`("arm", "line")` |
| `BRANCH_KINDS` | §5.2 の `unexecutedBranch.kind` の 12 個 |
| `SUPPRESS_RULES` | `("generated", "compiler", "logging", "unreachable", "marker")` |
| `TAGS` | `("early-exit", "defensive", "logging", "marker-without-reason")` |
| `RESPONSE_STATES` | `("covered", "excluded", "uncovered", "unmeasured", "not-evaluated")` |
| `EXCLUSION_BY` | `("unit", "unreachable", "unexpressible", None)`（スキーマの `by` の `enum` は `null` を含むので、`None` を含めて同じ順） |
| `OPERATORS` | `("guard_off", "cond_negate", "rel_swap", "logic_swap", "literal", "field_drop", "call_drop")` |
| `MUTANT_STATUSES` | `("killed", "survived", "no_coverage", "build_error", "timeout", "skipped_equivalent")` |
| `ROW_DETECTED`・`UNIT_DETECTED` | どちらも `("yes", "no", "unknown", "not_applicable")` |
| `HTTP_METHODS` | `("GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS")` |
| `PATTERNS` | `{"screen": …, "sha256": …, "sha1": …, "repoPath": …, "alsoStatus": …, "run.at": …, "responseStatus.status": …, "scopeMocked.path": "^/[^\\n]*$", "responseOp.path": "^/[^\\n]*$"}`（スキーマの `pattern` の文字列そのまま。`re.fullmatch` で当てる。Swift は、一致の範囲が文字列の全体であることを確かめる） パスの 2 つは「`/` で始まり、LF（`\n`）を含まない」の意味で、`/a\nb`・`/a\n` はどちらの実装でも無効（`shape`）、`/a\rb`・`/a\u0085b`・`/a\u2028b` はどちらでも有効。`.` を使わないのは、Python の `.` は LF にだけ合わず、ICU の `.` は CR・U+0085・U+2028・U+2029 にも合わないので、答えが割れるため（2026-12-02 に両方の実装で確かめた）。Python は `re.fullmatch`、Swift は同じ文字列をそのまま使って一致の範囲が全体であることを確かめる。 |
| `KEYS` | `{"runRecord": […], "mutationRecord": […], "test": […], …}`（スキーマの `$defs` の object の名前 → `required` の順のキー。`responses` は `["measured", "openapi", "ops"]`） |
| `OPTIONAL_KEYS` | `{}`（あとから足した任意のキーを、同じ形で持つ。初版は空） |
| `NULLABLE` | `{"<$defs の名前>.<キー>", …}`（スキーマで `null` を許すキーの一覧。`alsoStatus`・`test.durationMs`・`test.failure`・`unitResult.name` など） |
| `LIMITS` | `{"<$defs の名前>.<キー>": {"minimum"・"maxLength"・"minLength"・"minItems"・"maxItems" の値}, …}`（スキーマにある数の制約の全部） |
| `CONDITIONS` | スキーマの `if`/`then`/`else` を `($defs の名前, if のキー, if の値, then の内容, else の内容)` のタプルにしたものの一覧（X8 の検査と同じ並び） |

新設: `test_tools/tests/test_verify_record.py`、`test_tools/tests/fixtures/verify-record/`、`test_tools/tests/schema_fixtures/verify-record.schema.json`。

変更:

| 場所 | 変えること |
|---|---|
| `dev-guide/ci/check-canonical-sync.py:227` の下 | `VENDORED_VECTOR_DIRS` と `check_vector_dirs` を足す（§10） |
| 同 `:268` の `main` | `check_vector_dirs` を呼び、OK の行に件数を足す（§10） |
| `test_tools/tests/schema_fixtures/VENDOR.md` | 出どころの行と、写し直しの手順を足す（§10） |
| `test_tools/tests/test_schema_drift.py` | T12 の試験を足す |
| `jui_tools/tests/test_every_tool_launch_goes_through_tool_command.py:42` の `NOT_A_TOOL` | 06 章の 6.7 の 1 行（`("test_tools/jsonui_test_cli/verify/proc.py", "run_native", "argv")` と、その理由の文）を、R のコミットで足す。`proc.py` に `subprocess.Popen` を書いた時点で、この試験は一覧と走査が両方向で一致することを求めるため。L1 はこの行を足し直さない |

**R が置く `proc.py`。** 06 章の 6.2 の形のうち、次だけを R が置く。L1 は同じファイルに、実行ごとの一時ディレクトリ・ロック・プラットフォームごとの環境を足す（名前と形は変えない）。

```python
@dataclass
class NativeResult:            # 06 章の 6.2 と同じ欄
    argv: list[str]; exit: int; duration_ms: int; timed_out: bool; stdout_path: Path; stderr_path: Path

def run_native(argv: list[str], *, cwd: Path, env: dict[str, str], timeout_sec: int,
               stdout_path: Path, stderr_path: Path) -> NativeResult      # 手順は 06 章の 6.2 の 1〜6 のとおり

CAPTURE_DIR: Path | None = None   # L1 が実行ごとの一時ディレクトリの capture/ を入れる。R では None
def set_run_dir(path: Path) -> None   # L1 が足す。CAPTURE_DIR = path / "capture"（0o700 で作る）を入れるだけ

def capture(argv: list[str], *, cwd: Path | None = None, timeout_sec: int = 120) -> tuple[int, str, str]
```

`capture` の手順: `CAPTURE_DIR` が `None` なら、呼び出しごとに `tempfile.mkdtemp(prefix="jsonui-verify-capture-")` を作り、そこに `0.out`・`0.err` を書かせて読み、`finally` でそのディレクトリを消す（記録の置き場所の `<base>` には何も作らない）。この形は L1 の後も、実行ごとの一時ディレクトリを作らない呼び出し（`locate_store` を単独で呼ぶ試験など）で使う。`verify run`・`verify status` は一時ディレクトリを作った直後に `set_run_dir` を呼ぶ（06 の 6.1）。`None` でなければ、`CAPTURE_DIR/<n>.out`・`<n>.err`（`n` はプロセスの中で `capture` を呼んだ順の通し番号（1 から））に書かせて読む（消すのは L1 の後始末）。環境変数は `os.environ` の写しに `NO_COLOR=1` を足し、`FORCE_COLOR` を除いたもの。読み戻しは UTF-8（`errors="replace"`）。返り値は `(exit, stdout, stderr)`。

### 13.2 ビューア

新設: `Sources/VerifyRecord.swift`。この章で形を決めるもの（`VStore` のほかのメンバー = 画面ごとの読み込みとキャッシュは 02 章）:

```swift
enum VStore {}     // case を持たない名前空間。実体は作らない。メンバーは全部 static で、この章と 02 章が extension で足す
// VStoreLocation（§1.2）と、VInputDiffKind・VInputDiff・VFreshness（§8.3）もこのファイルに置く
struct VRowKey: Hashable { let method: String; let branch: Int; let also: String? }
struct VUnitKey: Hashable { let target: String; let name: String }                 // JSON の "case" が name
struct VOwner: Hashable { let isMethod: Bool; let name: String }
struct VInputFile { let path: String; let role: String; let sha256: String }
struct VRunMeta { let at: Date; let durationMs: Int; let command: [String]; let exit: Int }
enum VTestStatus: String { case passed, failed, skipped, missing }
struct VTest { let key: VRowKey; let name: String; let status: VTestStatus; let durationMs: Int?; let failure: String? }
struct VUnitResult { let key: VUnitKey; let name: String?; let status: VTestStatus; let durationMs: Int?; let failure: String? }
struct VScopeReal { let path: String; let executedLines: Int? }
struct VScopeMocked { let op: String; let method: String; let path: String; let scenarios: [String] }
struct VExtent { let path: String; let owner: VOwner; let startLine: Int; let endLine: Int; let contracted: Bool; let armsTotal: Int?; let armsUnexecuted: Int? }
struct VPos { let line: Int; let column: Int? }
struct VUnexecuted { let id: String; let path: String; let start: VPos; let end: VPos; let kind: String; let lineOnly: Bool
                     let excerpt: String; let owner: VOwner; let tags: [String]; let suppressedRule: String?; let suppressedReason: String? }
                     // tags は記録の順。配列でなければ []、文字列でない要素は除く（§6.6）
enum VResponseState: String { case covered, excluded, uncovered, unmeasured, notEvaluated = "not-evaluated" }
struct VResponseStatus { let status: String; let state: VResponseState; let by: String?; let reason: String?; let branch: Int? }
struct VResponseOp { let op: String; let method: String; let path: String; let viewModelMethod: String?; let statuses: [VResponseStatus] }

struct VRunRecord {
    let screen: String, platform: String, toolVersion: String
    let run: VRunMeta
    let inputsHash: String; let files: [VInputFile]
    let tests: [VRowKey: VTest]; let expected: [VRowKey]            // expected は記録の順
    let unit: [VUnitResult]
    let scopeMeasured: Bool; let real: [VScopeReal]; let mocked: [VScopeMocked]
    let extents: [VExtent]
    let unexecutedMeasured: Bool; let unexecutedReason: String?; let unexecuted: [VUnexecuted]
    let responsesMeasured: Bool; let openapi: [VInputFile]; let ops: [VResponseOp]   // openapi の role は "openapi"（読むときに入れる。JSON には無い）
}

enum VDetected: String { case yes, no, unknown, notApplicable = "not_applicable" }
enum VMutantStatus: String { case killed, survived, noCoverage = "no_coverage", buildError = "build_error", timeout, skippedEquivalent = "skipped_equivalent" }
enum VKilledBy { case row(VRowKey), unit(VUnitKey) }
struct VMutant { let id: String; let path: String; let line: Int; let column: Int; let endLine: Int; let endColumn: Int
                 let owner: VOwner; let op: String; let before: String; let after: String; let status: VMutantStatus; let killedBy: [VKilledBy] }
struct VMutationRow { let detected: VDetected; let killer: String?; let mutantsTried: Int }

struct VMutationRecord {
    let screen: String, platform: String, toolVersion: String
    let run: VRunMeta
    let inputsHash: String; let files: [VInputFile]
    let complete: Bool
    let mutants: [String: VMutant]; let mutantOrder: [String]       // id → ミュータント、記録の順の id
    let rows: [VRowKey: VMutationRow]
    let unit: [VUnitKey: VMutationRow]
}

enum VRecord { case run(VRunRecord), mutation(VMutationRecord) }

struct VRecordError: Error, Equatable {
    let code: String        // §8.2 のコード
    let place: String       // 場所（無ければ空）。version のときは §8.2 の書き方の値（キーが無ければ空）
    var message: String { … }   // code と place から §8.2 の文言を作る計算プロパティ（保存しない）
}
```

`VStore` の static 関数（この章の分）:

| 関数 | 中身 |
|---|---|
| `base(_ o: Options) -> String` | §1.1（コードは §1.2） |
| `key(commonDir:appRel:) -> String`、`locate(appDir:base:) -> VStoreLocation?` | §1.2 |
| `recordName(screen:platform:kind:) -> String?`、`parseRecordName(_:) -> (screen: String, platform: String, kind: String)?` | §2.1 |
| `sha256Hex(_ bytes: [UInt8]) -> String`、`sha256Hex(file:) -> String?` | §4.3 |
| `combinedHash(_:) -> String` | §4.4 |
| `isValidRecordPath(_:) -> Bool` | §4.2 |
| `parseTestName(platform:name:) -> (key: VRowKey, control: Bool)?`、`parseWebTitle(_:) -> (branch: Int, also: String?, control: Bool)?` | §3.3 |
| `read(_ path: String, limit: Int = 8 << 20) -> Result<VRecord, VRecordError>` | §8.1 の 1〜13 |
| `freshness(files: [VInputFile], repoRoot: String, top: String) -> VFreshness` | §8.3（`responses.openapi` にも使う） |
| `selfTest(dir: String) -> Int32`、`locateCheck(dir: String) -> Int32` | §14.2・§14.3 |

`read` の作り:

1. `stat` で大きさを見る（上限を超えたら読まない）。`FileHandle` で 1 回開き、`limit + 1` バイトまで読む。超えたら `too-large`。開けない・読めないは `unreadable`。
2. JSON は、記録専用の厳密な読み取り `VJSON`（このファイルに新設）で木にする。既存の `JReader`（`Sources/SpecModel.swift:42`）は使わない（§8.1 の最後）。`JSONSerialization` も使わない（真偽値と数が同じ `NSNumber` になって型を調べられず、同じキーの重複も消え、入れ子の深さを限れない）。

   ```swift
   indirect enum VJ { case obj([(String, VJ)]), arr([VJ]), str(String), num(String), bool(Bool), null }   // obj は書かれた順。重複も残す
   struct VJSON {
       static let maxDepth = 64
       /// バイト列全体を 1 つの値として読む。§8.1 の 3 のどれかに当たれば nil（理由は not-json だけなので区別しない）
       static func parse(_ data: [UInt8]) -> VJ?
   }
   ```

   `parse` の規則: 先頭が `EF BB BF` なら `nil`。まず `String(bytes: data, encoding: .utf8)` が `nil` なら `nil`（不正な UTF-8）。そのあとバイト列の上で RFC 8259 の文法どおりに読む: 空白は `20`・`09`・`0A`・`0D` だけ、語は `true`・`false`・`null` だけ、数は §8.1 の 3 の文法に合う範囲を `num` の文字列のまま持つ、文字列は `"` から `"` まで（`0x20` 未満の生のバイトがあれば `nil`。エスケープは 8 種類と `\uXXXX`。上位サロゲートの `\uD800`〜`\uDBFF` のあとには下位サロゲートの `\uDC00`〜`\uDFFF` が続かなければ `nil`、下位サロゲートだけでも `nil`）、`[` か `{` を開くたびに深さを 1 増やして `maxDepth` を超えたら `nil`、値のあとは空白だけでバイト列が終わらなければ `nil`。再帰で書いてよい（深さを 64 に限るので、メインスレッドの外の小さいスタックでも足りる）。
3. §8.1 の 4〜13 を、`VJ` の木の上で Python と同じ順に行う。整数は、種類が `num` で、文字列が `-?(0|[1-9][0-9]*)` に合い、絶対値が 9007199254740991 以下のもの（X7）。真偽値は種類が `bool` のものだけ。同じキー（X6）は `obj` のキーの並びで見つける。
4. `run.at` は、形（`pattern`）のあと、数で確かめる: 月 1〜12、日 1〜その月の日数（2 月は、年が 4 で割り切れて、100 で割り切れないか 400 で割り切れるときに 29 日。どの年にもこの規則を当てる）、時 0〜23、分 0〜59、秒 0〜59。年は 0000〜9999 のどれでもよい。合わなければ `shape`（場所は `run.at`）。合ったものだけ `Date` にする（1970-01-01 からの日数を同じ規則で数えて秒にする）。`Calendar(identifier: .gregorian)` の `isValidDate` は使わない（1582 年より前をユリウス暦で数えるので、`0000-01-01` や `1500-02-29` で Python の検査と答えが割れる）。`ISO8601DateFormatter` も使わない（何を受け付けるかが Python の検査と揃う保証がない）。
5. 検査を通ったら上の構造体に移し、`VJ` の木は捨てる（`VRecord` は `VJ` を持たない）。`tests[].failure`・`unit[].failure` は `{"message": …}` の `message` の文字列に畳む（`null` は `nil`。00 章の 8.1 の I28）。`extents` の分岐先の数の `null` は `nil` で持つ（§5.1 の 3）。

既存のコードの変更:

| 場所 | 変えること |
|---|---|
| `Sources/App.swift:5` の `struct Options` | `var verifyDir: String?` を足す |
| `Sources/App.swift:18` の `parse()` の `switch` | `case "--verify-dir": o.verifyDir = Viz.expand(v())` を足す（`--state-dir` の行の次） |
| `Sources/main.swift:13` の `LEXTEST` の塊の次 | 環境変数 `VERIFYTEST` があれば `VStore.selfTest(dir:)` を、`VERIFYLOCATE` があれば `VStore.locateCheck(dir:)` を呼び、その返り値で `exit` する（§14.2・§14.3）。ウィンドウもアプリの本体も作らない |
| `README.md:42` の表 | `--state-dir` の行の次に 1 行: `` `--verify-dir DIR` `` / 「検証の記録を読む場所（既定は環境変数 `JSONUI_TEST_VERIFY_DIR`、無ければ `~/.local/state/jsonui-test/verify`）」 |
| `build.sh` | 変えない（`Sources/*.swift` を全部コンパイルする。`CommonCrypto` はリンクの指定が要らない） |

- `--verify-dir` は値を取るオプションなので、これを足す前のビルドに渡すと、`--verify-dir` は読み飛ばされ、値がプロジェクトのルートとして読まれる（`Sources/App.swift` の `parse()` の `default:` の節）。試験のスクリプトは、この変更の入ったビルドにだけ渡す。

新設: `tools/fixtures/verify-record/`（§10）、`tools/check-verify-fixtures.py`（§10）、`tools/check-verify-locate.py`（§14.3）。

R のほかの成果物（共有アプリ `tools/fixtures/verify-app` とツールチェーンの写し、`tools/verify-fixture.py`、記録の雛形）は 09 章の 1〜4 節が決める。

### 13.3 スキーマの正本のリポジトリ

新設: `schemas/verify-record.schema.json`（§5.2）、`specs/vectors/verify-record/`（§11）。変更: README のスキーマの一覧に `verify-record.schema.json` の行を足す。ドライバーのコードは変えない（この記録を書くのはツールチェーンだけ）。

## 14. 受け入れ試験

### 14.1 ツールチェーン（`test_tools/tests/test_verify_record.py`。T12 だけ `test_schema_drift.py`）

サンプルは `test_tools/tests/fixtures/verify-record/` を読む。一時ディレクトリは pytest の `tmp_path`。どの試験も次の前提で動かす（本物の状態ディレクトリと利用者の git の設定に触れない）:

- `monkeypatch.setenv("JSONUI_TEST_VERIFY_DIR", str(tmp_path / "state"))`。試験の前後で、`Path.home() / ".local/state/jsonui-test/verify"` の下の項目の一覧が変わっていないことを、モジュールの最後の試験で確かめる（無ければ無いまま）。
- git が要る試験（T3・T4・T17）は、`tmp_path` の中に `git init` したリポジトリを作る。git は環境変数 `GIT_CONFIG_GLOBAL=/dev/null`・`GIT_CONFIG_SYSTEM=/dev/null` を入れ、`-c user.name=fixture -c user.email=fixture@example.invalid -c commit.gpgsign=false -c core.hooksPath=/dev/null` を付けて呼ぶ（00 の 7.1 の git の決まり）。コミットは `--allow-empty` の 1 つでよい。
- `proc.CAPTURE_DIR` は `None` のまま（`capture` は呼び出しごとの一時ディレクトリを使い、消す。§13.1）。

| # | 試験 | 入力 | 期待 |
|---|---|---|---|
| T1 | `store_key` | `vectors.json` の `storeKey` の全部 | どの項目も `store_key(commonDir, appRel) == key` |
| T2 | `verify_base` | (a) 環境変数なし（`monkeypatch.delenv`） (b) `JSONUI_TEST_VERIFY_DIR=/x/y` (c) `JSONUI_TEST_VERIFY_DIR=rel/dir` (d) 空文字列 | (a) `Path.home()/".local/state/jsonui-test/verify"` (b) `Path("/x/y")` (c)(d) は (a) と同じ |
| T3 | `locate_store`: worktree・サブフォルダ・シンボリックリンク・大文字小文字 | リポジトリ `r`（1 コミット）、`r/mobile/`、`git -C r worktree add ../wt`、`r` へのシンボリックリンク `link`、大文字にしたパス `str(r).upper()` | `locate_store(r).key == locate_store(wt).key == locate_store(link).key`。`locate_store(r/"mobile").app_rel == "mobile"` で、`key` は `r` のものと違う。`repo_root` は `canonical_dir(r)`、`wt` では `canonical_dir(wt)`。`common_dir` はどれも `canonical_dir(r/".git")`。大文字のケースは、`os.path.exists(str(r).upper())` かつ `os.path.samefile(str(r).upper(), r)` が真のとき（大文字小文字を区別しないボリューム）だけ行い、`key` が同じこと。偽なら、そのケースだけ `pytest.skip` |
| T4 | `locate_store`: git の外、フックの環境 | (a) git でない `tmp_path / "plain"` (b) `monkeypatch.setenv("GIT_DIR", ".git")` をしてから `locate_store(r/"mobile")` | (a) `VerifyStoreError`、メッセージが `not inside a git work tree: ` で始まる (b) 例外なし。`key` は、`GIT_DIR` を入れないときの `locate_store(r/"mobile").key` と同じ |
| T5 | `combined_hash` | `vectors.json` の `combinedHash` の全部（`files` は並べ替えずに渡す） | どの項目も `hash` と等しい。例 B で UTF-16 の順の値（`89542a1c…`）にならない |
| T6 | `record_path`・`is_valid_record_path`・`canonical_path` | `vectors.json` の `paths` の全部。加えて、`tmp_path` の下の R に作ったファイルで `record_path(R + "/web/src/a.ts", R) == "web/src/a.ts"`、R の外のファイルで `../` が付くこと。大文字小文字を区別しないボリュームでは（T3 と同じ判定）、`R + "/WEB/SRC/A.TS"` を渡しても `"web/src/a.ts"` になること | `valid` のとおり。無効な形は `record_path` が `ValueError` |
| T7 | `parse_test_name`・`parse_web_title`・`test_name` | `vectors.json` の `names` の全部 | `key`・`control` のとおり。`key` が `null` でなく `control` が偽の Android・iOS の項目は、`test_name` が同じ名前（iOS は `()` を除いたもの）を返す |
| T8 | 記録の検査 | `expect.json` の全部の項目。`doc, reason = read_record(path)` | `"ok"` の項目は `reason is None` で、`validate_record(doc, file_name=path.name)` も `None`。そのほかは `doc is None` で、`reason` が §11.7 の表の「結果」の列と等しい（表を試験の中に写す。`reason.split(":")[0]` は `expect.json` の値と等しい）。木の中に `expect.json` に無い `*.json`（`vectors.json`・`expect.json` を除く）が無い |
| T9 | 厳しい検査 | `valid/` の全部と `tolerated/` の全部に `validate_record(doc, file_name=…, strict=True)` | `valid/` は `None`。`tolerated/` は `strict:` で始まる |
| T10 | 書き込みの往復 | `valid/` の各ファイルを `json.loads` して `write_record(tmp_path / "state" / "s", doc)` | 返ったパスの名前がもとのファイル名と同じ。バイト列がもとのファイルと同じ。ファイルの権限が `0o600`、`tmp_path / "state"` と `tmp_path / "state" / "s"` が `0o700`。ディレクトリに `.tmp` が残っていない |
| T11 | 書き込みの失敗と掃除 | (a) `tolerated/future/min.web.run.json` の内容を `write_record` (b) 2 時間前の更新時刻にした `.x.tmp` と、いまの時刻の `.y.tmp` を置いてから `valid/min.web.run.json` を書く (c) `os.replace` を例外にすり替えて書く (d) `valid/min.web.run.json` の `screen` を `"a/b"`、`"../x"`、`".x"` にしたものを書く | (a) `VerifyRecordError`、`args[0]` が `strict:` で始まる。ファイルは作られない (b) `.x.tmp` は消え、`.y.tmp` は残る (c) 例外が外へ出て、ディレクトリに `.tmp` が残らない。前からあった記録はそのまま (d) どれも `VerifyRecordError`、`args[0]` が `shape:screen`。`tmp_path` の下に新しいファイルができていない |
| T12 | スキーマと定数 | `schema_fixtures/verify-record.schema.json` | `$defs` の object ごとに `required` == `KEYS[名前]`（順も同じ）、`properties` のキー == `KEYS[名前]` + `OPTIONAL_KEYS.get(名前, [])`（順も同じ）。`additionalProperties` が全部 `false`。各 `enum` が対応する定数と同じ（順も。`EXCLUSION_BY` は `None` を含めて）。`runRecord`・`mutationRecord` の `kind` の `const` を並べたものが `KINDS`。`format` の `const` == `FORMAT`、`version` の `const` == `VERSION`。`pattern` の全部が `PATTERNS`、`minimum`・`maxLength`・`minLength`・`minItems`・`maxItems` の全部が `LIMITS`、`type` に `"null"` を含むキー（と `oneOf` の片方が `null` のキー）の全部が `NULLABLE`、`if`/`then`/`else` の全部が `CONDITIONS` と等しい（どれも両方向。スキーマにあって定数に無いもの、定数にあってスキーマに無いものの両方を落とす） |
| T13 | 上限 | `read_record(valid/min.web.run.json, limit=64)` | `(None, "too-large")` |
| T14 | id の作り方 | `branch_id("a.ts", "method", "onTap", "if-then", "if (x) return;", 0)`、`mutant_id("a.ts", "method", "onTap", "guard_off", "x", 0)` | `17aad8728a41ba1fcde723d7c02f500b0ebed2d3`、`97ffff4b9b906624d5b58a113af238a5a961cbc1`。加えて、§11 のサンプルの `unexecuted.branches[].id` と `mutants[].id` の全部が、§6.6・§7 の式で計算した値と等しい |
| T15 | 記録の名前 | `vectors.json` の `recordNames` の全部。加えて `record_name("a/b", "web", "run")`・`record_name(".x", "web", "run")`・`record_name("x", "tvos", "run")`・`record_name("x", "web", "log")` | `parse_record_name(name)` が `parts`（`null` は `None`）と等しい。`parts` が `null` でないものは `record_name(*parts) == name`。加えた 4 つはどれも `ValueError` |
| T16 | JSON の読み取りの端 | `tmp_path` に書いた次のバイト列を `x.web.run.json` として `read_record`: (a) `valid/min.web.run.json` の `durationMs` の値を `NaN` に (b) 同じく `Infinity` に (c) `tests[0].name` の値を `"\ud800"`（引用符の中はエスケープの 6 文字。対になっていないサロゲート）に (d) `[` 64 個と `]` 64 個 (e) `{"x":"` の後ろに `\"`（バックスラッシュと引用符）を 100,000 回並べ、閉じないもの (f) `{"a":1,"a":"\ud800"}` | (a)(b)(c) は `(None, "not-json")`。(d) は `(None, "shape:$")`（64 段は読める）。(e) は `(None, "not-json")` で、2 秒以内に返る（§8.1 の `read_record` の 3 の深さの数え方は、文字を 1 つずつ見る 1 回の歩きにする。正規表現で文字列を探す形は、閉じていない文字列で長さの 2 乗の時間がかかる）。(f) は `(None, "not-json")` |
| T17 | サブモジュールの置き場所 | §15 の試作と同じ構成（上位リポジトリ `S`、サブモジュール `web`、`S` の linked worktree `wt`） | `locate_store(S/"web").common_dir` が `canonical_dir(S/".git/modules/web")`。`locate_store(wt/"web")` の `common_dir` と `key` は §15 の結果に合わせる（§15 の結果は (a)。`wt/web` の `common_dir` は `canonical_dir(S/".git/worktrees/wt/modules/web")` で、`S/web` のものとも `key` とも違うことを期待にする。`pytest.skip` は付けない） |

`dev-guide/ci/check-canonical-sync.py <正本のチェックアウト>` は、最後の行が `; 3/3 vector(s) byte-identical; 55 file(s) of 1 vector dir(s) byte-identical` で終わり、終了コード 0。写しの 1 ファイルを 1 バイト変えると、`DRIFTED: valid/min.web.run.json: not byte-identical` を出して終了コード 1。

### 14.2 ビューア（`VERIFYTEST`）

ビルドしたあと、ウィンドウを出さずに確かめる。

```sh
VERIFYTEST=tools/fixtures/verify-record build/CodeView.app/Contents/MacOS/CodeView
```

`VStore.selfTest(dir:) -> Int32` の手順:

1. `vectors.json` の `storeKey` を `VStore.key` で、`combinedHash` を `VStore.combinedHash` で、`names` を `VStore.parseTestName`・`VStore.parseWebTitle` で（web は、`describe` が `<screen>.` で始まることも見る）、`paths` を `VStore.isValidRecordPath` で、`recordNames` を `VStore.parseRecordName`（と、`parts` が `null` でないものは `VStore.recordName` で名前に戻ること）で確かめ、種類ごとに `VKEY`・`VHASH`・`VNAME`・`VPATH`・`VRNAME` の 1 行を出す（`ok <合った数>/<全部>`。合わないものがあれば、その行の代わりに `VKEY FAIL <添字>` のような行を、合わなかった数だけ）。
2. `sha256Hex(file:)` と `freshness` を、一時ディレクトリ `T`（`FileManager.default.temporaryDirectory` の下に UUID の名前で作る）で確かめる。`T/repo/a.txt` に `hello` と改行（6 バイト）、`T/repo/credentials.json` に `{}` と改行、`T/x.txt` に `x` を書き、R = `realpathStr(T/repo)` として次の 7 つを調べる。合った数を `VFRESH ok <n>/7` の 1 行で出す（合わないものは `VFRESH FAIL <番号>`）。終わったら `T` を消す。
   1. `sha256Hex(file: R/a.txt)` が `5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03`。
   2. `a.txt` をその値で渡し、`top` = R → `fresh`。
   3. `a.txt` を 64 桁の `0` で渡す → `stale`、`changed` 1 件。
   4. `nope.txt`（無いファイル）→ `stale`、`missing` 1 件。
   5. `../x.txt` を `x` 1 文字の sha256（`2d711642b726b04401627ca9fbac32f5c8530fb1903cc4db02258717921a4881`）で渡し、`top` = R → `stale`、`outside` 1 件。
   6. 5 と同じものを `top` = `T` で渡す → `fresh`（`..` で始まる入力は、上位を開けば判定できる。§1.4）。
   7. `credentials.json`（秘密らしい名前）を、その内容（`{}` と改行）を `sha256Hex(_ bytes:)` で計算した値で渡す → `fresh`（名前では断らない。§8.3）。
3. `expect.json` の項目を、パスの UTF-8 のバイト順に `VStore.read` で読み、1 項目 1 行出す（`VREC <パス> …`）。読めたら `ok` と要約、無効なら `invalid <コード>`（場所は出さない）。期待と違えば、行の末尾に ` MISMATCH expected=<期待>` を付ける。木の中に `expect.json` に無い記録のファイルがあれば、`VREC <パス> UNLISTED` を出して合わなかった数に入れる。
4. `valid/min.web.run.json` を `limit: 64` で読む（1 行）。
5. `tolerated/` の 3 つで、知らない値と `null` をそのまま持っていることを 6 か所確かめる: `future` の `run` の `files[1].role` が `"config"`、`mocked[0].method` が `"QUERY"`、`unexecuted[0].kind` が `"loop-zero"`、`unexecuted[0].suppressedRule` が `"policy"`、`future` の `mutation` の `mutants` のただ 1 つの `op` が `"arith_swap"`、`null-arms` の `extents[0].armsTotal` が `nil`。`VTOL ok <合った数>/6` を 1 行出す。
6. 合わなかった行の数が 0 なら `VERIFYTEST ok` を出して 0 を返す。そうでなければ `VERIFYTEST FAILED <数>` を出して 1 を返す。

要約の形（`say()` で標準出力へ）:

```
run       kind=run screen=<s> platform=<p> hash=<先頭 7 桁> files=<n> tests=<n> passed=<n> failed=<n> skipped=<n> expected=<n> unit=<n> real=<n> mocked=<n> extents=<n> unexecuted=<suppressed が null の数> suppressed=<n> openapi=<n> ops=<n>
mutation  kind=mutation screen=<s> platform=<p> hash=<先頭 7 桁> files=<n> complete=<true|false> mutants=<n> killed=<n> rows=<n> yes=<n> no=<n> unknown=<n> na=<n> unit=<n>
```

（`na` は `rows` のうち `not_applicable` の数。`unit` は件数だけ。）

期待する出力（この順、この文字のとおり。62 行）:

```
VKEY ok 6/6
VHASH ok 3/3
VNAME ok 25/25
VPATH ok 21/21
VRNAME ok 10/10
VFRESH ok 7/7
VREC invalid/also-number/min.web.run.json invalid shape
VREC invalid/array/min.web.run.json invalid shape
VREC invalid/at-not-a-date/min.web.run.json invalid shape
VREC invalid/bad-utf8/min.web.run.json invalid not-json
VREC invalid/bom/min.web.run.json invalid not-json
VREC invalid/branch-zero/min.web.run.json invalid shape
VREC invalid/deep-nesting/min.web.run.json invalid not-json
VREC invalid/duplicate-expected/min.web.run.json invalid keys
VREC invalid/duplicate-object-key/min.web.run.json invalid shape
VREC invalid/duplicate-test/min.web.run.json invalid keys
VREC invalid/duration-float/min.web.run.json invalid shape
VREC invalid/empty/min.web.run.json invalid not-json
VREC invalid/extent-path/_app.web.run.json invalid shape
VREC invalid/files-empty/min.web.run.json invalid shape
VREC invalid/format-missing/min.web.run.json invalid format
VREC invalid/format/min.web.run.json invalid format
VREC invalid/hash-mismatch/min.web.run.json invalid inputs-hash
VREC invalid/hash-stale-file/min.web.run.json invalid inputs-hash
VREC invalid/int-too-large/min.web.run.json invalid shape
VREC invalid/kind/min.web.run.json invalid name
VREC invalid/missing-last-brace/min.web.run.json invalid not-json
VREC invalid/missing-tests/min.web.run.json invalid shape
VREC invalid/mutation-detected/min.web.mutation.json invalid shape
VREC invalid/mutation-duplicate-id/min.web.mutation.json invalid keys
VREC invalid/mutation-killer-dangling/min.web.mutation.json invalid refs
VREC invalid/mutation-killer-extra/min.web.mutation.json invalid refs
VREC invalid/mutation-killer-null/min.web.mutation.json invalid refs
VREC invalid/mutation-kind/min.web.mutation.json invalid name
VREC invalid/mutation-status/min.web.mutation.json invalid shape
VREC invalid/not-json/min.web.run.json invalid not-json
VREC invalid/openapi-duplicate/register.web.run.json invalid keys
VREC invalid/openapi-path/register.web.run.json invalid shape
VREC invalid/path-absolute/min.web.run.json invalid inputs
VREC invalid/path-dotdot/min.web.run.json invalid inputs
VREC invalid/path-duplicate/min.web.run.json invalid inputs
VREC invalid/platform/min.web.run.json invalid name
VREC invalid/screen/min.web.run.json invalid name
VREC invalid/sha-uppercase/min.web.run.json invalid shape
VREC invalid/status/min.web.run.json invalid shape
VREC invalid/tests-object/min.web.run.json invalid shape
VREC invalid/truncated-array/min.web.run.json invalid not-json
VREC invalid/version-2/min.web.run.json invalid version
VREC invalid/version-string/min.web.run.json invalid version
VREC tolerated/future/min.web.mutation.json ok kind=mutation screen=min platform=web hash=ff1662d files=3 complete=true mutants=1 killed=1 rows=1 yes=1 no=0 unknown=0 na=0 unit=0
VREC tolerated/future/min.web.run.json ok kind=run screen=min platform=web hash=ff1662d files=3 tests=1 passed=1 failed=0 skipped=0 expected=1 unit=0 real=1 mocked=1 extents=0 unexecuted=0 suppressed=1 openapi=0 ops=0
VREC tolerated/null-arms/_app.web.run.json ok kind=run screen=_app platform=web hash=95c7b70 files=3 tests=0 passed=0 failed=0 skipped=0 expected=0 unit=2 real=1 mocked=0 extents=1 unexecuted=0 suppressed=0 openapi=0 ops=0
VREC valid/_app.web.run.json ok kind=run screen=_app platform=web hash=95c7b70 files=3 tests=0 passed=0 failed=0 skipped=0 expected=0 unit=2 real=1 mocked=0 extents=1 unexecuted=0 suppressed=0 openapi=0 ops=0
VREC valid/all_values.android.run.json ok kind=run screen=all_values platform=android hash=235a926 files=8 tests=3 passed=1 failed=1 skipped=1 expected=4 unit=4 real=2 mocked=2 extents=3 unexecuted=12 suppressed=5 openapi=2 ops=3
VREC valid/all_values.ios.mutation.json ok kind=mutation screen=all_values platform=ios hash=61d6790 files=7 complete=false mutants=7 killed=2 rows=5 yes=2 no=1 unknown=1 na=1 unit=4
VREC valid/min.web.mutation.json ok kind=mutation screen=min platform=web hash=ff1662d files=3 complete=true mutants=1 killed=1 rows=1 yes=1 no=0 unknown=0 na=0 unit=0
VREC valid/min.web.run.json ok kind=run screen=min platform=web hash=ff1662d files=3 tests=1 passed=1 failed=0 skipped=0 expected=1 unit=0 real=1 mocked=0 extents=0 unexecuted=0 suppressed=0 openapi=0 ops=0
VREC valid/register.web.mutation.json ok kind=mutation screen=register platform=web hash=25e9879 files=12 complete=true mutants=20 killed=19 rows=14 yes=13 no=1 unknown=0 na=0 unit=4
VREC valid/register.web.run.json ok kind=run screen=register platform=web hash=25e9879 files=12 tests=14 passed=14 failed=0 skipped=0 expected=14 unit=4 real=6 mocked=1 extents=7 unexecuted=2 suppressed=1 openapi=1 ops=1
VREC valid/min.web.run.json limit=64 invalid too-large
VTOL ok 6/6
VERIFYTEST ok
```

`tools/check-verify-fixtures.py <正本のチェックアウト>` は `OK: 55 file(s) byte-identical` を出して終了コード 0。

### 14.3 両方をまたぐ確認

- T10（ツールチェーンが書いたバイト列 == サンプル）と §14.2（ビューアがサンプルを読める）で、「ツールチェーンが書いた記録をビューアが読める」ことが成り立つ。
- T1・T5 と §14.2 の `VKEY`・`VHASH` が同じ `vectors.json` を使うので、store key と結合ハッシュが両方の実装で同じ値になる。
- `locate`（Swift）と `locate_store`（Python）が同じ置き場所を答えることは、`tools/check-verify-locate.py <ツールチェーンのチェックアウト>`（ビューアのリポジトリに新設。標準ライブラリだけ）で確かめる:
  1. 一時ディレクトリ（`tempfile.mkdtemp()`。終わったら消す）に、T3 の前提と同じ git の設定で次の 5 つの場面を作る: (a) リポジトリの最上位、(b) その中のフォルダ `mobile`、(c) `git worktree add` した linked worktree、(d) (a) へのシンボリックリンク、(e) 名前に濁点を含むフォルダ（`がぞう`。NFC で作る）の中のリポジトリ。
  2. 場面ごとに、ビューアを `VERIFYLOCATE=<そのディレクトリ> build/CodeView.app/Contents/MacOS/CodeView` で起動する。`VStore.locateCheck(dir:)` は `locate(appDir: dir, base: "/")` を呼び、成功したら `VLOC key=<key> root=<repoRoot> common=<commonDir> rel=<appRel>` の 1 行を出して 0、`nil` なら `VLOC none` を出して 1 を返す。ウィンドウは出さない。
  3. 同じディレクトリで、`<チェックアウト>/test_tools` を `sys.path` に足して `locate_store` を呼び、同じ形の 1 行を作る。
  4. 2 と 3 の行が 5 つとも同じなら `OK: 5 case(s) agree` で終了コード 0。違えば、違った場面ごとに 2 つの行を出して 1。ビルドやチェックアウトが無ければ `CANNOT ATTEMPT: …` で 2。
- R の引き渡しには、`tools/check-verify-locate.py` の出力を入れる（09 章の 5.1 に足す）。

## 15. 要試作

**上位リポジトリの linked worktree の中のサブモジュールの共通ディレクトリ（§1.3 の例 5）。** git の資料の記憶に基づいて「`<上位の .git>/worktrees/<名前>/modules/<サブモジュール>` になる」と書いたが、この機械では確かめていない（使い捨てのリポジトリを作る操作を、この章を書く作業ではしていない）。

- 確かめる問い: 上位リポジトリ `S` にサブモジュール `web` があるとき、`git -C S worktree add ../wt` のあと `git -C ../wt -c protocol.file.allow=always submodule update --init` をして、`git -C ../wt/web rev-parse --path-format=absolute --git-common-dir` は何を返すか。
- 試し方: 一時ディレクトリに、空のコミットを 1 つ持つリポジトリ `web-src` と `S` を作り、`git -C S -c protocol.file.allow=always submodule add ../web-src web` → コミット → 上の 2 つのコマンド → `rev-parse` を、もとの `S/web` と `wt/web` の両方で実行する。
- 合否: (a) `wt/web` の答えが `S/.git/worktrees/wt/modules/web` で、`S/web` の答え（`S/.git/modules/web`）と違う → §1.4 の記述のとおり。何も変えない。(b) 2 つが同じ → 置き場所は共有される。§1.3 の例 5 の行と、§1.4 の「上位リポジトリの worktree ごとに…」の文を、「共有される」に書き換える。どちらの場合も、store key の計算（§1.2）とコードは変えない。
- この確認を、§14.1 の T17 に残す（結果に合わせて、等しい・等しくないのどちらかを期待にし、`pytest.skip` を外す）。
- **結果（2026-12-02、git 2.53.0、設定は `/dev/null`）**: (a)。`S/web` → `S/.git/modules/web`、`wt/web` → `S/.git/worktrees/wt/modules/web`。§1.3 の例 5 と §1.4 の記述のとおりで、store key の計算もコードも変えない。T17 は「2 つが違う」を期待にした。
