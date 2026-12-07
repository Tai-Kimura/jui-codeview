# 02 ビューアのモデル（作業単位 V1）

この章は、作業単位 **V1** の実装に必要なことをすべて書く。対象は `Sources/VerifyRecord.swift` のうち記録 1 つの読み方（章 01 が決める）を除いた部分（アプリごとの置き場所、記録とハッシュのキャッシュ、入力ファイルの照合、画面テストの結果の読み込み）と、`Sources/VerifyModel.swift` の全部（画面 1 つのモデル `VScreen` を spec・テストのファイル・記録から作り、行ごとの 4 項目と状態を決める規則）である。画面は作らない。構成図・部品の詳細（章 03）と変更のレビュー（章 04）は、ここで作る `VScreen` を読んで描く。行番号は、ビューアは今の `main`、ツールチェーンは `origin/main` のもの。例はモックの会員登録の画面（`register`、`onSubmit`、`POST /members`）を使う。この章の中の参照は「n 節」、ほかの章は「章 0n」と書く（章の番号はファイル名の番号）。

受け入れ試験（11 節）が使う fixture・記録の雛形・`tools/verify-fixture.py` を作るのは作業単位 R（章 10 の 2.1）で、V1 はそれを使う。11 節は V1 が頼る中身の定義である。

## 1. 範囲と前提

### 1.1 作るファイルと、ほかの章との分担

| ファイル | この章が決めるもの | ほかの章が決めるもの |
|---|---|---|
| `Sources/VerifyRecord.swift` | `VStore.configure`、アプリごとの置き場所の覚え方、記録のキャッシュ、入力ファイルの照合（ツリーを引数に取る形）とハッシュのキャッシュ、画面テストの結果 `VResultShelf`（2 節） | 記録の型（`VRunRecord`・`VMutationRecord`・`VRowKey`・`VUnitKey` ほか）、`VStore.base`・`key`・`locate`・`recordName`・`read`・`freshness`・`sha256Hex`・`isValidRecordPath`・`parseTestName`・`parseWebTitle`・`selfTest`（章 01 の 13.2） |
| `Sources/VerifyModel.swift` | ツリー `VFiles`、モデルの型、`VStore.load`・`isStale`・`build`、spec の読み込みとマージ（親と sub spec）、テストのファイルの走査、判定、理由の文（6.12）、検証ビューの日時の整形（2.6）、デバッグ出力、シナリオ `VMODEL` | — |

章 01 が決めた名前と形はそのまま使い、この章では繰り返さない。章 03・04 が読む項目は 3 節のとおりに作る。章のあいだの名前の食い違いは章 00 の 8.1 で決着していて、この章の形はそれに合わせてある（13 節）。

### 1.2 入口

```swift
extension VStore {
    /// 見ているツリーで画面 1 つのモデルを作る。メインスレッドから呼ぶ。作るのはメインスレッドの外で、done はメインスレッドで呼ぶ。
    /// キャッシュに有効なモデルがあれば、呼び出しの中で done を呼ぶ。
    /// screen は JApp.specs の値（分割された画面の sub spec の値でもよい。親の画面に直して作る）。
    /// change があれば、その変更の「後」のツリーで作り、タグを付ける（7 節）。
    /// nil = 画面として読めない（9 節の表の「nil」の行）
    static func load(_ p: Project, app: JApp, screen: String, change: VChangeRef?, done: @escaping (VScreen?) -> Void)

    /// s を作ったときの入力が変わったか。メインスレッドから呼ぶ。stat はメインスレッドの外で、done はメインスレッドで呼ぶ。
    /// true を返すとき、s はキャッシュから外してある（次の load は作り直す）
    static func isStale(_ s: VScreen, done: @escaping (Bool) -> Void)

    /// 渡されたツリーで作る。同期で、メインスレッドの外から呼ぶ（中で VStore.queue.sync を使う。VStore.queue の中からは呼ばない）。
    /// キャッシュしない。章 04 が変更の「後」のツリーのモデルを作るのに使う
    static func build(_ p: Project, app: JApp, screen: String, files: VFiles, change: VChangeRef? = nil) -> VScreen?

    /// その画面・プラットフォームの記録（読めたもの。入力が古くても返す）。同期で、メインスレッドの外から呼ぶ。
    /// failed: 記録の置き場所を git から得られなかった時に、その文（gitFailWhat の形）で呼ばれる（8.4.1 の 8。下の recordFiles も同じ）
    static func run(_ p: Project, app: JApp, screen: String, platform: String, failed: ((String) -> Void)? = nil) -> VRunRecord?
    static func mutation(_ p: Project, app: JApp, screen: String, platform: String, failed: ((String) -> Void)? = nil) -> VMutationRecord?
    /// そのアプリの置き場所にある記録のファイル（絶対パス、名前の順）。名前が章 01 の parseRecordName で nil にならないものだけ
    /// （一時ファイルや関係のないファイルは入れない）。置き場所が無ければ空
    static func recordFiles(_ p: Project, app: JApp, failed: ((String) -> Void)? = nil) -> [String]
}
```

`run`・`mutation` の `screen` は**記録の画面名**（`VScreen.recordScreen`）で、そのまま章 01 の `recordName` に渡す。sub spec の id は親に直さないので、分割された画面では必ず `recordScreen` を渡す（`profile/profile_form` を渡すと `profile_form.<platform>.run.json` を引き、親の記録に当たらない）。アプリ全体の記録は `"_app"`。

ビューアはここで何も書かない。読むのは、ツリーのファイル、記録の置き場所、画面テストの結果の置き場所の 3 つで、起こすプロセスは章 01 の `locate` の `git rev-parse` 1 回（アプリごとに 1 度）だけである。

### 1.3 既存のコードの変更（すべて）

章 01 の 13.2 の表（`Options.verifyDir`、`--verify-dir`、`VERIFYTEST`、README）に加えて、次を変える。

| 場所 | 変更 |
|---|---|
| `Sources/App.swift:5-47`（`Options`） | `var resultsDir: String?` と `case "--results-dir": o.resultsDir = Viz.expand(v())` を足す |
| `Sources/App.swift:1391`（`applicationDidFinishLaunching` の最初の文として） | `VStore.configure(opts)` を足す（2.1） |
| `Sources/Model.swift:395-437`（`JApp`） | 項目を 4 つ足す（下） |
| `Sources/SpecModel.swift:1459-1467`（`SpecFigBuilder.screen()` の中の関数 `hasPath`） | 中身を変えずにファイルの最上位へ出し、名前を `specHasPath(_ text: String, _ p: String) -> Bool` にする。`paths`（`:1468-1472`）の中の 2 か所の呼び出しを `specHasPath` に替える。今の Flow 図の動きは変わらない |
| `Sources/Scenario.swift:86-109`（`steps()`。`func steps()` は HEAD 99ac8fd の 86 行目） | `case "VMODEL": vmodel { self.ready() }` を足す（10.2） |
| `README.md` のオプションの表 | `--results-dir DIR` / 「画面テストの結果を読む場所（既定は環境変数 `JSONUI_TEST_RESULTS_DIR`、無ければ `~/.local/state/jsonui-test/results`）」。`docs/dev/measure.md`（README の「計測」の節から移した）のシナリオの一覧に `VMODEL` |
| `scenarios.example.json` | 10.2 の塊 |
| `Sources/Base.swift:381`（`pascal`） | **変えない**（5.1）。チェーン（`Model.swift:933`）と今の図が使っている |
| `build.sh` | 変えない |

`JApp` に足す項目（`init` の `apiDir = …` の行（`:423`）の後ろで入れる。`j` は `:411` の関数、`pl` は `:417` の辞書）。

```swift
let platformNames: [String]?          // 設定の platforms。辞書ならキー、配列なら文字列の要素。無い・空なら nil
let unitTestDirs: [String: [String]]  // platform → 単体テストのフォルダ（プロジェクトの一番上からの相対パス）
let testDir: String                   // 画面テストのフォルダ: j(test.testDir、無ければ "tests")
let androidAppId: String?             // test.artifacts.android.appId
```

- `platformNames`: `(cfg["platforms"] as? [String: Any]).map { Array($0.keys) } ?? (cfg["platforms"] as? [Any])?.compactMap { $0 as? String }`。空の配列は nil にする（`jsonui-cli: test_tools/jsonui_test_cli/cli.py:2510` の `_project_platforms` と同じ読み方）。
- `unitTestDirs`: `pl` の `ios`・`android`・`web` それぞれについて、値が辞書で `unitTestsDir` が文字列か文字列の配列のとき、空でない要素 `d` ごとに `j(root.isEmpty ? d : root + "/" + d)` を入れる（`root` はその辞書の `root`、無ければ空。`jsonui-cli: test_tools/jsonui_test_cli/unit_contracts.py:1391` の `_test_roots` と同じ）。
- `testDir`・`androidAppId`: `cfg["test"] as? [String: Any]` から読む。

### 1.4 語と識別子

| 語 | 決まり |
|---|---|
| プラットフォーム | 文字列 `"ios"`・`"android"`・`"web"`。並びは常にこの順（`let vPlatforms = ["ios", "android", "web"]`）。画面に出す名前は `iOS`・`Android`・`Web`（`vPlatformName(_:)`） |
| `rel` | プロジェクトの一番上（`Project.top`）からの相対パス。モデルの中のパスはすべてこの形 |
| 画面の id | `JApp.specs` の値（spec のフォルダからの相対パスから `.spec.json` を除いたもの。例 `settings/profile`） |
| 記録の画面名 | 画面の spec（分割された画面は親の spec）のファイル名から `.spec.json` を除いたもの（章 01 の 2.1）。記録のファイル名とテストの名前に使う |
| 行のキー | 章 01 の `VRowKey`（`method`・`branch`・`also`）。`also` は写しでなければ nil |
| 記録のリポジトリのルート | 章 01 の R（`VStoreLocation.repoRoot`）。記録の中のパスはここからの相対パス |

### 1.5 ツリー（`VFiles`）

モデルは「どのツリーで評価するか」を引数に取る。記録は worktree で実行した結果を共通の置き場所に書くので、変更のレビューは変更の「後」のツリー（ブランチの先端、またはその worktree）で入力のハッシュを比べる必要がある（章 04 の 1.2）。モデルがファイルに触る所は、すべて次の関数を通す。

```swift
protocol VFiles {
    var top: String { get }                              // Project.top
    var key: String { get }                              // ツリーごとに違う文字列（キャッシュのキーに入れる）
    var listSig: String { get }                          // ファイルの一覧が変わると変わる文字列
    func read(_ rel: String, limit: Int) -> Data?        // 無い・読まない・limit を超える → nil
    func exists(_ rel: String) -> Bool
    func stamp(_ rel: String) -> String?                 // 中身が変わると変わる文字列。無ければ nil
    func sha256(_ rels: [String]) -> [String: String]    // 16 進小文字 64 桁。無い・読めないファイルは結果に入らない
    func list(under prefix: String) -> [String]          // prefix（空か、"/" で終わる）の下のファイルの rel
    func stampAt(_ rel: String) -> (stamp: String?, path: String?)
                                                         // stamp と、それがディスクのファイルの stat である時の、そのファイルの絶対パス（8.4）。コミットから読んだ時と答えが無い時、path は nil
}
```

この章が実装するのは、ディスクの上の「見ているツリー」だけである。

```swift
final class VDiskFiles: VFiles {
    let top: String, topReal: String          // topReal = realpathStr(top) ?? top
    let table: PathTable                      // 作られた後は変わらない（Sources/Model.swift:6）
    let untracked: [String]
    let indexMTime: Int                       // p.indexMTime の写し（Sources/Model.swift:692。.git/index の更新時刻）
    init?(_ p: Project)                       // メインスレッドで作る。p.table が nil なら nil。p.table・p.untracked・p.indexMTime の写しを取る
}
```

| 関数 | `VDiskFiles` の中身 |
|---|---|
| `key` | `"disk:" + top` |
| `listSig` | `"\(indexMTime).\(table.count).\(untracked.hashValue)"`。インスタンスのアドレスには頼らない（解放された表と同じアドレスに新しい表が確保されることがある）。追跡ファイルの一覧（index）が変わるか、`git status --porcelain` の `??` の一覧が変わると変わる。すでに未追跡のフォルダの中に足されたファイルは `??` の一覧を変えないので、その分は 8.4 の `deps` に入れるフォルダの stamp で拾う |
| `read` | `safeRead(root: top, rel: rel, limit: limit)`（`Sources/Base.swift:357`）が `.text(d, truncated: false)` のとき `d`。それ以外は nil（秘密らしい名前、ルートの外、バイナリ、`limit` を超える） |
| `exists` | `fileStamp(top + "/" + rel) != nil`（`Sources/SpecAttrs.swift:27`） |
| `stamp` | `fileStamp` があれば `"<sec>.<nsec>.<size>"` |
| `sha256` | 2.4 |
| `list` | `table.forEach(in: table.prefixRange(prefix))` の追跡ファイルと、5.6 の `vUntracked` のうち `prefix` で始まるもの。同じ `prefix` の結果は 1 回の作成の間だけ覚える |

章 04 の `VTree`（コミットのツリーと worktree のツリー）は、`extension VTree: VFiles` としてこれを満たす（`VTree` の `read`・`sha256`・`exists`・`stamp`・`list` は同じ形である。`key` は `VTree` の値から作った文字列）。`listSig`（一覧の署名）は、一覧にディスクから読む部分があるかどうかで分ける。

- 一覧にディスクから読む部分があるツリー（`VTree.listsFromDisk`。`repo` が空でない、または `.workdir(d)` の `d` が開いているチェックアウト。章 04 の 3.3 の 1・2）: `vListSig(key, disk)`、つまり `key + "|" + (disk?.listSig ?? "-")`。
- それ以外（一番上のリポジトリの `.commit` と、一番上のリポジトリのリンクされた worktree の `.workdir`）: `key`。リンクされた worktree の一覧（G17）の変化は、その index の stat で見る（8.4 の `gitFiles`）。

`listSig` を読むのに git を起こさない。`VTree` の `listSig` が `key` と違うのは、一覧にディスクから読む部分がある時だけである（8.4 の 1 はこれで見分け、`VTree` の型を見ない）。`extension VFiles` に既定の実装は置かない。V1 の時点では `VDiskFiles` だけがある。

メインスレッドの外から `Project` の変わる項目（`table`・`untracked`・`status`）を読まないために、`VDiskFiles` はメインスレッドで作って渡す。

## 2. 記録を読む（章 01 の関数の上に足すもの）

この章が呼ぶ章 01 のもの（形は章 01 の 13.2 が正。ここは手元の一覧）:

| 章 01 のもの | この章での使い方 |
|---|---|
| `VStore.base(_ o: Options) -> String` | 2.1 |
| `VStore.locate(appDir: String, base: String) -> VStoreLocation?`（`key`・`dir`・`repoRoot`・`commonDir`・`appRel`） | 2.2。git を 1 回起こす |
| `VStore.recordName(screen: String, platform: String, kind: String) -> String?` | 2.3。`kind` は `"run"` か `"mutation"`。形に合わない引数には nil（章 01 の 13.2） |
| `VStore.read(_ path: String, limit: Int = 8 << 20) -> Result<VRecord, VRecordError>` | 2.3。記録は全体が読めるか、全体が無効かのどちらか |
| `VStore.sha256Hex(file: String) -> String?` | 2.4 |
| `VStore.freshness(files: [VInputFile], repoRoot: String, top: String) -> VFreshness`、`VInputDiff`（`path`・`role`・`kind`: `changed`・`missing`・`outside`） | 2.4 と同じ判定の、ディスクだけを見る形。10.2 の確かめ（`VFRESHCHECK`）にだけ使う。**`VStore.hashes` を使わず、呼ぶたびに全部の sha256 を計算する**（キャッシュを持つのは 2.4 の `VDiskFiles.sha256` だけ。どのスレッドから呼んでもよい） |
| `VStore.parseWebTitle(_:) -> (branch: Int, also: String?, control: Bool)?`、`VStore.parseTestName(platform:name:) -> (key: VRowKey, control: Bool)?` | 5.3 |
| `VRunRecord`: `run.at`・`inputsHash`・`files`・`tests: [VRowKey: VTest]`・`expected: [VRowKey]`・`unit: [VUnitResult]`・`scopeMeasured`・`real`・`mocked`・`extents`・`unexecutedMeasured`・`unexecutedReason`・`unexecuted`・`responsesMeasured`・`ops`・`openapi: [VInputFile]`（下の注） | 6 節 |
| `VUnexecuted` の `tags: [String]`（下の注） | 6.9 の 3 |
| `VMutationRecord`: `run.at`・`inputsHash`・`files`・`complete`・`mutants: [String: VMutant]`・`mutantOrder`・`rows: [VRowKey: VMutationRow]`・`unit: [VUnitKey: VMutationRow]` | 6 節 |

注（章 00 の 8.2 で決まった記録の形式の変更。章 01 の 13.2 の型に足されるものとして、この章はこの形を前提にする）:

- `inputs.files[].role` に `unit-test`（単体テストのファイル）が加わる。`harness` には単体テストのファイルが入らない。
- `responses.openapi: [{path, sha256}]`（設定 `mock.swagger` の OpenAPI のファイル）を、`VRunRecord.openapi: [VInputFile]` として読む。JSON に `role` は無いので、読む側が `role = "openapi"` を入れる（2.4 の照合と `VInputDiff` をそのまま使うため）。空の配列もある（`_app` の記録、モックの設定が無いとき）。
- `unexecuted.branches[].tags` を `VUnexecuted.tags: [String]` として読む（章 06 の 12.6 のタグ: `early-exit`・`defensive`・`logging`・`marker-without-reason`）。`suppressed.rule` は `generated`・`compiler`・`logging`・`unreachable`・`marker` の 5 つ（章 06 の 12.6）。
| `VRecordError.message` | 6.1 の `problems` の文 |

### 2.1 基点のフォルダ

```swift
extension VStore {
    static var verifyBase = ""    // 検証の記録
    static var resultsBase = ""   // 画面テストの結果（既存のドライバーが書く）
    static func configure(_ o: Options) {
        verifyBase = base(o)                                   // 章 01 の 1.1
        if let d = o.resultsDir, d.hasPrefix("/") { resultsBase = d }
        else if let e = ProcessInfo.processInfo.environment["JSONUI_TEST_RESULTS_DIR"], e.hasPrefix("/") { resultsBase = e }
        else { resultsBase = Viz.expand("~/.local/state/jsonui-test/results") }
    }
    static let queue = DispatchQueue(label: "verify.model", qos: .userInitiated)   // 直列。8.1
}
```

`--results-dir` を足す理由は `--verify-dir` と同じである（Finder から起動したアプリには環境変数が届かない。シナリオが本物の置き場所を読まないためにも要る）。

### 2.2 アプリごとの置き場所と、記録のパスの直し方

```swift
struct VLocated { let loc: VStoreLocation; let topReal: String }
static func located(_ p: Project, app: JApp, failed: ((String) -> Void)? = nil) -> VLocated?     // VStore.queue の上で呼ぶ
```

1. キー `p.id + "|" + app.dir` で覚えたものがあれば返す（nil も覚える。アプリごとに git を 1 度しか起こさない）。
2. `VStore.locate(appDir: app.dir.isEmpty ? p.top : p.top + "/" + app.dir, base: verifyBase)`（章 01 の 1.2）。nil なら nil。git が答えなかった時（`GitOut.status` が負: −2 時間切れ、−1 起動できない、−3 出力が大きすぎる）は、`failed` に `gitFailWhat` の文を渡し、nil を返して**覚えない**（次にモデルを作る時に聞き直す。8.4.1）。終了コード（リポジトリの外では 128）は答えなので、nil を覚える。
3. `topReal = realpathStr(p.top) ?? p.top`。

記録の中のパス `path` を `rel` に直す関数（章 01 の 8.3 の 1 と 3 を、文字の上だけで行う）:

```swift
static func rel(of path: String, located: VLocated) -> String?
```

1. `located.loc.repoRoot` を `/` で分けた区間の並びを `segs` とする。`path` を `/` で分け、先頭から続く `..` 1 つにつき `segs` の末尾を 1 つ落とす（落とすものが無ければ nil）。残りの区間を `segs` の後ろに足す。
2. できた絶対パスが `topReal + "/"` で始まれば、その後ろを返す。そうでなければ nil（プロジェクトの外）。比べるのは UTF-8 のバイト列。

`VScope`・`VImpl`・`VUnspec`・`VMutantInfo` に入れるパスも、この関数で直す（nil になるものは入れない）。

### 2.3 記録のキャッシュ

```swift
enum VRecordRead { case missing, invalid(VRecordError), run(VRunRecord), mutation(VMutationRecord) }
static func record(_ located: VLocated?, screen: String, platform: String, kind: String) -> (read: VRecordRead, path: String?, stamp: FileStamp?)
```

1. `located` が nil → `(.missing, nil, nil)`。
2. `name = recordName(screen: screen, platform: platform, kind: kind)`（章 01 の 2.1）。`recordName` が nil なら、その記録は無いものとして `(.missing, nil, nil)` を返す。nil でないときだけ `path = located.loc.dir + "/" + name` とする。`st = fileStamp(path)`。nil → `(.missing, path, nil)`。
3. `VStore.queue` の上だけで触る辞書 `records: [String: (FileStamp, VRecordRead)]` に同じ `st` の項目があればそれを返す。
4. `VStore.read(path)`（章 01 の 8.1。8 MiB を超える記録、壊れた記録は `VRecordError` になる）の結果を `(st, …)` として覚えて返す。無効な結果も覚える（壊れたファイルを見直しのたびに読み直さない）。
5. 辞書は 24 項目まで（4 画面 × 3 プラットフォーム × 2 種類）。超えたら、最も前に使ったものから捨てる。

1.2 の `run`・`mutation`・`recordFiles` は、`VStore.queue.sync` の中で `located` とこの関数を呼ぶ。

### 2.4 入力ファイルの照合とハッシュのキャッシュ

章 01 の 8.3 と同じ判定を、ツリーを引数に取る形にしたもの。結果の型は章 01 の `VFreshness`・`VInputDiff` を使う。

```swift
static func freshness(files: [VInputFile], located: VLocated, tree: VFiles) -> VFreshness
```

1. `files` の 1 件ごとに `r = rel(of: f.path, located: located)`。nil → そのファイルは `outside`。
2. `shas = tree.sha256(nil でなかった r の全部)`。
3. `shas[r]` が無い → `missing`。記録の `sha256` と違う → `changed`。
4. 1 件でも `outside`・`missing`・`changed` があれば `.stale(違ったものを files の順に)`、無ければ `.fresh`。

`VDiskFiles.sha256(_ rels:)` は `rel` ごとに次を行う。章 01 の 8.3 の 2〜5 と同じで、**名前では断らない**（中身を画面に出さず、ハッシュを比べるだけなので、秘密らしい名前のファイルも数える。ルートの外を読まないことは 2 で守る）。

1. `real = realpathStr(top + "/" + rel)`。nil → 結果に入れない。
2. `real` が `topReal` と等しいか `topReal + "/"` で始まるのでなければ入れない（バイト列で比べる）。
3. `real` を `stat` する。失敗するか、通常のファイル（`S_IFREG`）でなければ入れない。`st` はその `stat` から作った `FileStamp`。
4. `VStore.hashes[real]` が同じ `st` を持っていればその値。無ければ `VStore.sha256Hex(file: real)`（章 01 の 4.3）で計算し、**計算の後でもう 1 度 `fileStamp(real)` を取って**、前と同じときだけ覚える。違えば（書き込みの最中）覚えずに、計算した値をそのまま返す（次の見直しで stamp が変わっているので、作り直しになる）。

`VStore.hashes: [String: (FileStamp, String)]` は `VStore.queue` の上だけで触る。4,096 項目を超えたら全部捨てる。stamp は更新時刻（ナノ秒まで）と大きさなので、同じ時刻・同じ大きさのまま中身だけが変わったファイルは見逃す。今のビューアのほかのキャッシュ（`LayoutRes`、`apiIndex`）と同じ限界である。

`VDiskFiles.sha256` は `VStore.queue` の上で呼ぶ（`hashes` をロックなしで触るため。8.3 の手順の中からしか呼ばれない）。見ているツリーについては、この関数の結果は章 01 の `VStore.freshness(files:repoRoot:top:)` と同じになる（11.3 の場合 15 で確かめる）。

同じ関数で、run の記録の `openapi`（`run.openapi`。API のレスポンスの鮮度。6.7）も照合する。

### 2.5 画面テストの結果

画面テスト（UI テスト）の結果は検証の記録には無い。既存のドライバーが `resultsBase` に書く `jsonui-test-results` 版 1 のファイル（スキーマはテストランナーのリポジトリの `schemas/results.schema.json`）を読む。結果はディスクの上にだけあるので、どのツリーのモデルでも同じ結果を使う。

```swift
struct VCaseResult { let status: String; let at: Date }     // passed | failed | skipped
final class VResultShelf {                                   // 1 つのフォルダの結果。VStore.queue の上だけで使う
    let stamp: FileStamp?                                    // フォルダの stamp（ファイルが増えると変わる）
    let rows: [(file: String, test: String, name: String, status: String, at: Date)]
}
static func resultFolders(_ p: Project, app: JApp) -> [String: [String]]   // platform → フォルダの絶対パス
static func caseResults(_ p: Project, app: JApp, testRel: String, testName: String,
                        siblings: [String]) -> [String: [String: VCaseResult]]   // platform → ケース名 → 最新の結果
```

**フォルダの決め方**（`resultFolders`）。ほかのプロジェクトの同じ名前のテストと取り違えないよう、アプリを名前で決められるときだけ使う。

| platform | フォルダ |
|---|---|
| `web` | `root = app.web ?? app.dir`。`p.top/root/package.json` を `safeRead` で読み、`name` が空でない文字列ならそれ、そうでなければ `realpathStr(p.top/root)` の最後の部分を `id` とする（ドライバーと同じ決め方）。`resultsBase/web/<vSanitize(id)>` があればそれ 1 つ |
| `android` | `app.androidAppId` があれば、`resultsBase/android/` の直下の各フォルダ `d` について `d/<vSanitize(appId)>` があるものすべて。無ければ空 |
| `ios` | `resultsBase/ios/` の直下のフォルダすべて（下の「iOS の絞り込み」で 1 つに決まったときだけ使う） |

`vSanitize(_ s: String) -> String`: `[A-Za-z0-9._-]` 以外の文字を `_` に替える。結果が空か `.` だけなら `"unknown"`（`jsonui-cli: jui_tools/jui_cli/viz/sources/test_results.py:62` の `sanitize` と同じ）。

**フォルダの読み方**（`VResultShelf`、フォルダごとに stamp で覚える。12 個まで）。12 個の上限は作成をまたいで覚える分のもので、1 回の作成の中では、読んだフォルダを `VBuild` が全部持ち、同じフォルダを 2 度読まない（画面テストのファイルごとに全部のフォルダを当たるので、フォルダが 12 を超えると、覚えた分を追い出しては読み直すことになるため）。

1. 名前が `^\d{8}T\d{6}\.\d{3}Z-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}(?:-([0-9a-f]{8}))?\.json$` に合うファイルを並べる（同 `:45`）。
2. 第 1 群（テストファイルのキー）があるものは、キーごとに名前が最も大きい 1 つだけを残す（名前の先頭が UTC の時刻なので、最も大きい名前が最新）。キーの無い名前は、名前の大きい順に 50 個まで残す。残したものが 600 個を超えたら、名前の大きい順に 600 個。
3. 残したファイルを `safeRead(root: フォルダ, rel: 名前, limit: 4 << 20)` と `JSONSerialization` で読む。`format == "jsonui-test-results"`、`version == 1`、`suites` が配列、のどれかが違えば捨てる。
4. `suites[]` のうち `file` が文字列のものについて、`results[]` の `testName`・`caseName` が文字列で `status` が `passed`・`failed`・`skipped` のものを `rows` に入れる。`at` は名前の先頭 19 文字（`yyyyMMdd'T'HHmmss.SSS`、UTC）。

**テストファイルへの対応**（`caseResults`）。ドライバーが書く `file` はプラットフォームごとに形が違う（ファイル名だけ、`tests/…`、作業フォルダからの相対パス）。`jsonui-cli: test_tools/jsonui_test_cli/test_dirs.py:60` の `match_test_file` と同じ規則で対応させる。

1. `segs(x)` = `x` を `/` で分け、空・`.`・`..` を除いたもの。`agree(a, b)` = `segs(a)` と `segs(b)` が後ろから続けて一致する数。
2. `rows` の 1 件が `testRel` のものと言えるのは、`agree(row.file, testRel) >= 1` で、かつ `siblings` のどれについても `agree(row.file, 兄弟) < agree(row.file, testRel)` のとき。さらに `row.test == testName`。
   - `testName` = そのテストのファイルの `metadata.name`（ドライバーが結果の `testName` に書く値）。文字列でない・空なら、そのファイルの結果は無いものとする。
   - `siblings` = `files.list(under: app.testDir + "/")` のうち、最後の部分が `testRel` の最後の部分と同じで、`testRel` でないもの（5.5 で候補を集めるときに一緒に集める）。
3. **iOS の絞り込み**: 2 を満たす行を 1 件以上持つフォルダが `resultsBase/ios/` にちょうど 1 つならそのフォルダを使う。0 個か 2 個以上なら iOS の結果は無いものとする（2 個以上のときは `problems` に `画面テストの結果を決められません（iOS: 同じテストの結果を持つアプリが <n> 個あります）`）。
4. ケース名ごとに `at` が最も新しい 1 件を返す。

### 2.6 検証ビューの日時の整形

検証ビュー（章 03・04・05 の画面）に出す日時は、その端末のローカルの時刻で整形する（章 00 の 7.1。試験は `TZ=Asia/Tokyo` で実行する）。既存の `fmt`（`Sources/Base.swift:22`）は日本時間に固定されていて、既存の画面のものなので変えず、検証ビューでは使わない。

```swift
/// Sources/VerifyModel.swift。メインスレッドだけから呼ぶ（書式ごとの DateFormatter をロックなしの辞書に覚えるため）
func vDateText(_ d: Date, _ format: String) -> String
```

- `DateFormatter` を書式ごとに 1 つ作って覚える: `timeZone = TimeZone.current`、`locale = Locale(identifier: "en_US_POSIX")`、`dateFormat = format`。
- 書式は呼ぶ側が渡す（章 03 の `MM/dd HH:mm` など）。モデルは日時を `Date` のまま持ち、文字列にしない（10 節のデバッグ出力も日時を出さない）。

## 3. モデルの型

章 03 の 1.2 に並んでいる項目は、名前も意味もそのとおりに作る。`// +` の付いた項目は章 03 の一覧に無い追加（章 00 の 8.1 の決着で足したものを含む）で、`// 04` は章 04 の 1.2 が頼る名前である。値はすべて作るときに決まり、`done` に渡した後は変わらない（`tag` も作る間に入れる）。

```swift
enum VState: UInt8 { case verified, ineffective, excluded, unspecified, unmeasured, broken }
    // 検証済み / テストが効いていない / 検証対象外 / 仕様にない分岐 / 未計測 / テストなし・失敗
enum VCheck: UInt8 { case ok, ng, na, unknown }             // OK / 欠けている / 対象外 / 未計測
struct VChecks { var spec = VCheck.ok, test = VCheck.unknown, detect = VCheck.unknown, fresh = VCheck.unknown }
enum VTag { case changed, new }
struct VLoc { let rel: String; let line: Int; var platform: String? = nil; var text = "" }   // 後ろの 2 つは章 04 が使う
struct VImpl { let rel: String; let startLine, endLine: Int; let armsTotal, armsUnexecuted: Int? }
struct VMutantInfo { let id, rel: String; let line: Int; let op, before, after, status, platform: String }
    // 章 03 の一覧の VMutant。記録の型（章 01 の VMutant）と名前が重なるので、モデルの側をこの名前にする
struct VUnspec { let id, rel: String; let line, column: Int; let kind, excerpt, platform, precision: String
                 let suppressed: String?; let tags: [String] }   // tags は記録の tags のまま（6.9 の 3）
struct VMock { let op, method, path: String; let apiPart: String?; let scenarios: [String] }
struct VScope { let measured: Bool; let real: [String]; let mocked: [VMock]; let appStatuses: [String] }
struct VEdge { let from, to: String; let inferred: Bool; let label: String? }

struct VRecState {
    enum Kind { case missing, unreadable, stale, fresh }
    let run: Kind, runAt: Date?, hash7: String?
    let changed: [String]                       // run == .stale のとき、違った入力（6.1）
    let mutation: Kind, mutationAt: Date?, mutationComplete: Bool
    let mutationChanged: [String]               // + mutation == .stale のとき
    let api: Kind                               // + API のレスポンスの鮮度（6.1）: run が missing・unreadable ならそれと同じ。
                                                //   読めたら run.openapi の照合の結果（stale・fresh）。画面の入力（inputs）とは別
    let apiChanged: [String]                    // + api == .stale のとき、違った OpenAPI のファイル（changed と同じ書き方）
    let testFile: String                        // + 分岐テストのファイル: "found" | "missing" | "ambiguous" | "unreadable"。
                                                //   appRecords（_app）では "missing"
    let passed, failed, total: Int              // + run が fresh のときの分岐テストの数（tests の件数とその内訳）。ほかは 0
    let scopeMeasured, unexecutedMeasured: Bool // + run が fresh のときの記録の値。ほかは false
    let responsesMeasured: Bool                 // + api が fresh のときの記録の値（run が stale でもよい）。ほかは false
    let unexecutedReason: String?               // +
}

struct VRowResult {
    let test: String?                // 記録の status。run が無い・読めない・その行が無いときは nil（古い記録の値は入れる）
    let failure: String?, runAt: Date?, hash7: String?
    let fresh: Bool                  // その platform の run が fresh
    let detected: String?            // 記録の detected。mutation が fresh でなければ nil
    let killer: VMutantInfo?, mutantsTried: Int, mutationAt: Date?
    let testLoc: VLoc?               // テストのファイルの中の、この行のテストの行
    let state: VState                // + この platform だけで見た状態（6.3）
    let why: String                  // + その状態の理由の文（6.12）
}

final class VRow {
    enum Kind { case branch, note, excluded, unitCase, uiCase, response }
    let key: String                  // 部品の中で一意。作り直しても同じ（4.7）
    let kind: Kind
    let title: String
    let method: String               // 04 branch・note・excluded = メソッド名 ／ unitCase = target ／ uiCase = テストの metadata.name ／ response = ""
    let branch: Int                  // 04 branch・note = n（alsos も親と同じ n）。ほかは 0
    let also: String?                // 04 alsos の要素だけ、そのステータス
    let caseName: String?            // 04 unitCase・uiCase のケース名
    let when: [(String, JNode)], then: [(String, JNode)]
    let notes: String?
    let descFile: (path: String, noSummary: Bool)?   // uiCase: descriptionFile を書いているが summary を使えず、description も無いとき（5.5）。path はその値。noSummary は、ファイルは読めたが summary が無いか空のとき真。ほかは nil
    let condMeaning: [String: String]
    let specRel: String, specLine: Int
    let specText: String
    let platforms: [String]
    let state: VState
    let checks: [String: VChecks]
    let results: [String: VRowResult]
    let alsos: [VRow]
    let excluded: (by: String, reason: String)?
    let ops: [(op: String, called: Bool)]
    let responseOf: (method: String, branch: Int?)?
    var tag: VTag?
    let items: VChecks               // + platform と alsos をまとめた 4 項目（6.4）
    let why: String                  // + state の理由の文（6.12）
    let at: Date?                    // + uiCase: 最も新しい結果の時刻
}

final class VPart {
    enum Kind { case screen, method, useCase, helper, repository, api, appWide }
    enum TestKind { case branch, unit, screen, response, appUnit }
    enum Verify { case tests(TestKind), byCallers([String]), none, noBranch, unmeasured }
    let id: String
    let kind: Kind
    let column: Int                  // 0 画面 / 1 ViewModel / 2 UseCase・ヘルパークラス / 3 Repository / 4 API / 5 アプリ全体
    let name: String
    let owner: String?
    let label: String?
    let specRel: String, specLine: Int   // + 主な spec と、その中の宣言の行（4.5。宣言が別の spec にあれば 0）
    let contractLine: Int?               // + specRel の中の契約（branchContracts・unitContracts）の行
    var places: [VLoc] {                 // 章 03 が読む spec の中の場所。先頭が主な場所
        guard declared else { return [] }
        var out: [VLoc] = []
        if let c = contractLine { out.append(VLoc(rel: specRel, line: c)) }
        if specLine > 0, specLine != contractLine { out.append(VLoc(rel: specRel, line: specLine)) }
        return out
    }
    let verify: Verify
    let rows: [VRow]
    let elsewhere: [VRow]            // + excludedOutcomes のうち by: "unit" のもの（4.7 の 2）。四角にせず、数にも入れない。
                                     //   章 03 の部品の詳細が「別のテストで検証（by: unit）n 件」の畳んだ一覧に出す
    let unspecified: [VUnspec]
    let suppressed: [VUnspec]
    let mutants: [VMutantInfo]
    let impl: [String: VImpl]
    let scope: VScope
    let tests: [String: VLoc]
    var tag: VTag?
    let fallback: SpecTarget?
    let missing: Bool
    let declared: Bool               // + spec に宣言がある（false = 記録だけが知っている部品）
    let calls: [String]              // + この部品の行が名前を挙げた操作（正規の名前。出た順、同じ名前は 1 度）。method だけ
    var unspecifiedCounts: [(platform: String, count: Int)] {   // + 仕様にない分岐のプラットフォームごとの数（vPlatforms の順、0 は入れない）。
        vPlatforms.compactMap { p in                            //   章 03 が「iOS 2・Android 2・Web 2」の形で出す
            let n = unspecified.filter { $0.platform == p }.count
            return n > 0 ? (p, n) : nil
        }
    }
    var col: Int { column }          // 04
    var title: String { label.map { oneLine($0, max: 60) } ?? "" }   // 04 箱の題。空なら name を使う
    var verifyLabel: String          // 04 下段の見出し（章 03 の 5.4 の表の「名前の行」と同じ文字列。6.8）
}

final class VScreen {
    let project: Project             // +
    let app: JApp, screen: String    // screen は直した後の画面の id（分割された画面は親）
    let recordScreen: String         // + 記録の画面名
    let specRel: String
    let subRels: [String]            // + sub spec（親が並べた順）
    let title: String
    let platforms: [String]
    let parts: [VPart]
    let edges: [VEdge]
    let hasDataFlow: Bool, hasBranchContracts: Bool
    let storeFound: Bool
    let storeDir: String             // + 読んだ置き場所（決められなければ空）
    let storeKey: String             // + 決められなければ空
    let records: [String: VRecState]
    let appRecords: [String: VRecState]   // + _app の記録
    let problems: [String]
    let changeLabel: String?
    let cacheKey: String             // + 8.2（build で作ったものは空）
    let filesKey: String, listSig: String   // + 作ったツリーの key と listSig
    let change: VChangeRef?          // + 作るときに渡された変更（7 節）
    let files: VFiles?               // + 見ているツリー（VDiskFiles）のときは nil（PathTable を持ち続けない）。ほかのツリーはその値
    let deps: [(path: String, stamp: String?)]       // + 作るときに stat したファイルの絶対パスと stamp（8.4）
    var subGits: [(path: String, exists: Bool)]      // + 作業ツリーから見たサブモジュールの .git の有無（8.4）
    var gitFiles: [(path: String, stamp: String?)]   // + チェックアウトの .git・index・logs/HEAD の stamp（8.4。cacheKey が空でないモデルだけ）
    var gitFailure: String?          // + 作っている間に git が失敗した時、最初の失敗の文（8.4.1。gitFailWhat の形）
    var gitFailureLong: String?      // + 同じ失敗を文の形で（8.4.1 の 1。レビューの .failed の文）
    let work: (specs: Int, hashed: Int, scanned: Int, decoded: Int, ms: Int)   // + この回に読んだ数（10.1 の VWORK）
}
```

## 4. spec から構造を作る

作るときの手順の全体は 8.3。この章は、そのうち spec だけで決まる部分（部品・行・線）を書く。ファイルはすべて 1.5 の `files` を通して読む。

### 4.1 画面の決定

入力は `(app, screen)`。`rel0 = app.specPath(screen)`。

1. `rel0` を 4.2 の `vReadJSON` で読む。読めなければ nil を返す（9 節）。
2. `type`（最上位の文字列）で分ける。

   | `type` | 扱い |
   |---|---|
   | `screen_parent_spec` | 親。`parentRel = rel0` |
   | `screen_sub_spec` | 下の「親の探し方」。見つかれば親を読み直す。見つからなければ、この spec 1 つを画面として扱い、`problems` に `親の spec が見つかりません（<rel0>）` を入れる |
   | `app_contracts_spec`、`component_spec`、名前が `.component.json` で終わる | nil を返す（画面ではない） |
   | それ以外（`screen_spec`、`type` が無い） | この spec 1 つが画面 |

3. **親の探し方**: `v = metadata.parentSpec`（文字列）があれば、`v` と `v + ".spec.json"`（`v` が `.spec.json` で終わらないとき）のそれぞれを、sub spec のフォルダ、その 1 つ上のフォルダ、`app.specDir` の順に当てる。ファイルがあり、`type` が `screen_parent_spec` で、その `subSpecs` を下の 4 で解決した中に `rel0` があるものを親にする。見つからなければ、6 の「候補の一覧」のうち `parent` のものをパスの順に読み、同じ条件で最初に合ったものを親にする。
4. **sub spec の解決**: 親の `subSpecs[]` の要素のうち `file` が文字列のものについて、`normalizedRel(親のフォルダ + "/" + file)`（`Sources/Model.swift:385`）、`normalizedRel(app.specDir + "/" + file)` の順に、`files.exists` が真の最初のものを取る。親のフォルダを先に見るのは、分岐テストの生成器（`jsonui-cli: test_tools/jsonui_test_cli/branch_tests.py:169` が `spec_dir=parent_path.parent` でマージする）と同じだからである。`app.specDir` はビューアだけの代わりの場所（`jui build` などは `spec_dir` を渡すので `jsonui-cli: jui_tools/jui_cli/core/parent_spec_merger.py:145` で spec のフォルダを先に見るが、親と sub spec が同じフォルダの下にある普通の形ではどちらも同じファイルになる）。どちらにも無ければ `problems` に `sub spec が見つかりません（<file>）` を入れて飛ばす。64 個まで。
5. `VScreen.screen` は親（1 つだけなら自分）の画面の id、`specRel` はそのパス、`recordScreen` はそのファイル名から `.spec.json` を除いたもの。同じアプリに `recordScreen` が同じ spec がほかにもあれば、`problems` に `同じ名前の spec が <n> 個あります（<rel>、<rel>、…）`（rel をパスの順にすべて、`、` でつなぐ）を入れ、**その画面の記録はすべて `missing` として扱う**（記録がどちらの spec のものか決められない。生成器もこの形を断る）。モデルは作る（spec とテストのファイルからの項目は出る）。
6. **候補の一覧**（app contracts spec と親の spec がどれか）: 同じアプリの spec（`app.specs`）それぞれについて、ディスクの上のファイル（`p.top + "/" + app.specPath(s)`）の先頭 4,096 バイトを `readHead`（`Sources/Base.swift:375`）で読み、`"app_contracts_spec"` を含めば `app`、`"screen_parent_spec"` を含めば `parent` に入れる。`p.id + "|" + app.dir` をキーに、spec ごとの `fileStamp` と結果を覚え、使うたびに stat して、stamp が変わった spec だけ読み直す。ディスクでないツリーで作るときも、この一覧（ディスクの上で見つけたもの）を使う（コミットのツリーの spec を全部読むと、1 つの画面を作るのに git を数百回起こすことになる）。その変更が新しく足した app contracts spec は、ツリーがディスクになるまで拾わない。
7. **app contracts spec**: 6 の `app` の rel を `files` から読み、`type` が `app_contracts_spec` のものをパスの順にすべて使う。

### 4.2 読み込みに使う既存の関数

| すること | 使う関数 |
|---|---|
| 表示と同じ行番号にする | `showsPretty(_:)`（`Sources/Code.swift:163`）が真なら `Data(prettyJSON(d).utf8)`（`:168`）に替える。`buildSpecVisual`（`Sources/SpecModel.swift:620-623`）と同じ条件で、Enter で着く生の JSON の行が合う |
| JSON として正しいかを確かめる | `JSONSerialization.jsonObject(with: d)`（オプションなし）が投げるか、結果が `[String: Any]` でなければ「読めない」。`JReader` は壊れた JSON を拒まない（途中で切れていると、読めた所までの木を返す。`Sources/SpecModel.swift:71-90` の `guard … else { return n }`）ので、先にこれで確かめる |
| JSON を読む | `JReader.parse(_:)`（`Sources/SpecModel.swift:48`）。キーの順と行番号を持つ `JNode` を返す |
| texts.yaml | `parseTextsYAML(_:)`（`Sources/Model.swift:465`）。spec ごとに、名前の `.spec.json` を `.texts.yaml` に替えたファイル（sub spec は自分のもの）を `files.read(rel, limit: 8 << 20)` で読む |
| 文を取り出す | `SpecSource.prose(_:)`（`Sources/SpecModel.swift:393`）。`SpecSource(p:rel:root:texts:)`（`:386`）を spec ごとに 1 つ作る |
| 値を 1 行にする | `oneLine(_:max:)`（`:291`） |
| 推定の線 | `mentions(_:_:)`（`:299`）と、1.3 で外に出す `specHasPath(_:_:)` |
| レイアウトのバインディング | `layoutTree(_:)`（`:501`）と `Lexer.binding`（`Sources/Code.swift:866`） |

```swift
func vReadJSON(_ files: VFiles, rel: String) -> JNode?
    // files.read(rel, limit: 8 << 20) → JSONSerialization で正しさを確かめる（元のバイト列で）→ 表の 1 行目の置き換え → JReader.parse。
    // どこかで失敗するか、最上位が辞書でなければ nil
final class VSpecFile { let rel: String; let root: JNode; let src: SpecSource }
```

`SpecSource` はメインスレッドの外で作ってよいが、呼ぶのは `prose`・`plain`・`compact` の 3 つだけにする。`tracked`・`layoutRel`・`findByName`・`screenSpec` は `Project.table` を読むので呼ばない。

**文の解決** `vText(_ f: VSpecFile, _ n: JNode?) -> String?`:

1. `n` が nil、または `n.present` が偽 → nil。
2. `n` が `{"md": "<パス>#<キー>"}` の形（`md` の文字列が `#` を含む）→ `#` の前を `f.rel` のフォルダからの相対パスとして `normalizedRel` し、その texts.yaml を `files` から読んで（この回の中で 1 度だけ）キーを引く。無ければ `（<パス> に <キー> がありません）`。`SpecSource.prose` はこの形を引けないので、先にここで受ける（`jsonui-cli: shared/core/spec_texts.py:321` と同じ基点）。
3. それ以外 → `f.src.prose(n)?.0`。

### 4.3 親と sub spec のマージ

分割された画面は、sub spec を親が並べた順に重ねて 1 つの画面にする（`jsonui-cli: jui_tools/jui_cli/core/parent_spec_merger.py:170` の `merge` のうち、モデルが使う節だけ）。どの要素も「どの spec のファイルから来たか」を持ち続ける（行番号と文の解決に要る）。

| 節 | キー | 規則 |
|---|---|---|
| `metadata` | — | 親のもの |
| `dataFlow.viewModel.methods[]` | 名前（文字列の要素はその文字列、辞書は `name`） | 先に出たものを残す |
| `stateManagement.eventHandlers[]` | `name` | 先に出たものを残す |
| `dataFlow.useCases[]` | `name` | 先に出たものを残す |
| `dataFlow.repositories[]` | `name` | 先に出たものを残し、後から出た同じ名前の `methods[]` は、まだ無い名前のものだけを後ろに足す |
| `dataFlow.apiEndpoints[]` | `method`（大文字）+ 空白 + `path` | 先に出たものを残す |
| `branchContracts.methods` | メソッドの名前 | 先に出たものを残す（1 つのメソッドの行は、まるごと 1 つの sub spec から来る） |
| `branchContracts.conditions`・`unreachedOps` | 名前 | 先に出たものを残す |
| `unitContracts` | `target`、その中は `cases[].name` | 辞書 1 つの形と配列の形の両方を受ける（4.7 の 5）。`target` は出た順、ケースは先に出たものを残す |

- 分割された画面では、親の spec からは `metadata` だけを使い、親自身の `dataFlow`・`stateManagement`・`branchContracts`・`unitContracts` は使わない（ツールチェーンのマージも親の `metadata` だけを写し、親がこれらの節を宣言すると断る。`parent_spec_merger.py:100` の `_reject_parent_declarations`）。
- キーの列に書いた名前を持たない要素（`name` の無い辞書、空の文字列、文字列でも辞書でもない要素）は飛ばす。

sub spec が 1 つも無い画面（`screen_spec`）は、その spec 1 つを同じ手順に通す。`hasDataFlow` = マージした `dataFlow` に ViewModel のメソッド・UseCase・Repository のどれかが 1 つ以上ある。`hasBranchContracts` = `branchContracts.methods` に 1 つ以上ある。

### 4.4 有効なプラットフォーム

```swift
func vEffective(config: [String]?, metadata: [String]?) -> [String]
```

- `metadata` = `metadata.platforms` が配列で空でないとき、その文字列の要素。それ以外は nil。
- どちらも nil → 3 つすべて。片方だけ nil → もう片方。どちらもある → 両方にあるもの。
- 結果は `vPlatforms` の順で、`ios`・`android`・`web` 以外の名前は落とす（`jsonui-cli: test_tools/jsonui_test_cli/branch_tests.py:1442` の `effective_platforms` と同じ）。

| 対象 | 見るプラットフォーム |
|---|---|
| 画面（`VScreen.platforms`）、API のレスポンス、行のない部品 | `E = vEffective(app.platformNames, metadata.platforms)` |
| 分岐の行 | 行の `platforms` が空でない配列なら `E` とその共通部分、そうでなければ `E`（同 `:828` の `_branch_active`）。ViewModel のメソッドの宣言にある `platforms` は使わない（生成器も見ない） |
| 単体テストのケース（画面の spec のもの） | ケースの `platforms` が空でない配列ならその名前と `E` の共通部分、そうでなければ `E`。画面の記録は `E` のプラットフォームにしか書かれない（章 01 の 6.4 の 2）ので、`E` の外は見ない |
| 単体テストのケース（app contracts spec のもの） | ケースの `platforms` が空でない配列ならその名前と `A` の共通部分、そうでなければ `A`。`A` = `app.platformNames` のうち `vPlatforms` にあるもの（nil なら 3 つすべて） |
| 画面テストのケース | ケースの `platform`、無ければファイルの `platform`、どちらも無ければ `"all"`（スキーマの既定）。文字列 `"all"` は 3 つすべて、ほかの文字列は 1 つ、配列はその文字列の要素。それと `E` の共通部分 |

結果が空になった行（分岐の行・単体テストのケース）の理由は 2 つに分ける（6.4 の 3）。行（ケース）の `platforms` が空でない配列で、その名前のどれも `A` に無い → (a)「このアプリにないプラットフォーム向け」。それ以外（アプリにはあるが、`metadata.platforms` でこの画面の対象から外れている。`E` が空の画面を含む）→ (b)「この画面の対象外のプラットフォーム向け」。どちらも検証対象外である。

### 4.5 部品

列は固定で、部品は下の順に作る。同じ列の中は書かれた順。同じ id が 2 度出たら先のものを残す。id の中の空白は `_` に替える。

| 列 | 種類 | 出どころ | `id` | `name` | `owner` |
|---|---|---|---|---|---|
| 0 | `screen` | 画面 1 つにつき 1 つ | `screen` | `metadata.layoutFile` に `.json` を付けたもの（すでに付いていればそのまま）。`layoutFile` が無ければ `（レイアウトなし）` | nil |
| 1 | `method` | マージした `viewModel.methods[]`、続けて `branchContracts.methods` のキーのうちまだ無いもの（キーの順） | `vm:<名前>` | 名前 | `<metadata.name>ViewModel`。`metadata.name` が無ければ `vPascal(recordScreen) + "ViewModel"` |
| 2 | `useCase` | マージした `useCases[]` | `uc:<名前>` | 名前 | nil |
| 2 | `helper` | マージした `unitContracts` の `target` のうち、UseCase・Repository の名前と同じでないもの | `helper:<target>` | target | nil |
| 3 | `repository` | マージした `repositories[]` | `repo:<名前>` | 名前 | nil |
| 4 | `api` | Repository、続けて UseCase のメソッドの `endpoint`（文字列）と `endpoints[]`（文字列の配列）。前後の空白を除き、最初の空白で 2 つに分かれるものだけ。前を大文字にしたものを `VERB`、後ろを `path` とする | `api:<VERB>:<path>` | `<VERB> <path>` | nil |
| 5 | `appWide` | app contracts spec（4.1 の 7）の `unitContracts` の `target` | `app:<target>` | target | nil |

- `target` が UseCase か Repository の名前と同じときは、ヘルパークラスの部品を作らず、その UseCase・Repository の部品にケースの行を付ける（`verify` は `.tests(.unit)` になる）。
- `specRel`・`specLine`: その部品を宣言している spec と行（`JNode.line`）。契約がある（`contractLine != nil`）ときは、契約のある spec を `specRel` にし、宣言が同じ spec にあればその行、別の spec にあれば `specLine = 0`（`places` には入らない）。部品ごとの宣言の行:
  - `screen`: `metadata.layoutFile` の行。無ければ `metadata` の行。`metadata` も無ければ 1。`specRel` は画面の spec（`VScreen.specRel`）。
  - `method`: `viewModel.methods[]` のその要素の行。契約のキーだけにある名前は `eventHandlers[]` の同じ名前の要素の行、それも無ければ宣言なし（`specRel` は契約の spec、`specLine = 0`）。
  - `useCase`・`repository`: その要素の行。ケースを持つものは、`unitContracts` のその `target` があるブロックの spec を `specRel` にする（宣言と同じ spec ならその行、違えば 0）。
  - `helper`: 宣言は無いので `specRel` は `unitContracts` の spec、`specLine = 0`。`appWide` は app contracts spec と、`specLine = 0`。
  - `api`: 最初にその endpoint を書いたメソッドの spec と行。
  - `api:?<op>`（4.7 の 3）: `unreachedOps` のその要素の spec と行。
- `contractLine`: `method` は `branchContracts.methods.<名前>` の行。`helper`・`appWide`（とケースを持つ UseCase・Repository）は `unitContracts` のその `target` の辞書の行。無ければ nil。
- `places`（3 節の計算プロパティ）: 契約の行があれば先頭、続けて `specLine > 0` なら宣言の行（どちらも `specRel` の中）。`declared == false` の部品は空。宣言が別の spec にあるときの宣言の場所は入れない（章 00 の 8.1 の I11）。
- `missing`: `screen` で、`layoutFile` があるのに `files.exists(app.layoutsDir + "/" + name)` が偽のとき真。ほかは偽。
- `fallback`: `screen` は `.file(レイアウトの rel, 0)`（`missing` なら nil）、`method` は `.binding(name)`、`useCase`・`repository`・`helper`・`appWide` は `.symbol(name)`、`api` は `.api(VERB, path)`。
- 記録だけが知っている部品（`declared = false`）は 6.9 で足す。
- 上限: 列 1 は 1,000、ほかの列は 400。超えた分は作らず、`problems` に `部品が多すぎます（<列の名前> を <上限> 個で切りました）` を入れる。`<列の名前>` は 3 節の `column` の注の語（`画面`・`ViewModel`・`UseCase・ヘルパークラス`・`Repository`・`API`・`アプリ全体`）、`<上限>` は 3 桁ごとに `,` で区切る。例: `部品が多すぎます（ViewModel を 1,000 個で切りました）`。

### 4.6 人が書いた文

`label` は「人が spec に書いた文」だけで、モデルは文を作らない。

| 種類 | `label` |
|---|---|
| `screen` | `metadata.displayName`。無ければ nil |
| `method` | `viewModel.methods[]` のその要素の `description`。契約のキーだけにある名前は、同じ名前の `eventHandlers[]` の `description`。`vText` で解決する |
| `useCase`・`repository` | その要素の `description` |
| `api` | `apiEndpoints[]` のうち `method`（大文字）が同じで `normApiPath(path)`（`Sources/Model.swift:302`）が同じ最初の要素の `notes`、無ければ `description` |
| `helper`・`appWide` | nil（`unitContracts` の `target` は文を持たない） |

文が無いとき `label` は nil で、箱の題には `name` が出る（章 03 の 5.4）。`VScreen.title` は `metadata.displayName`、無ければ `metadata.name`、無ければ `screen`。

### 4.7 行

**1. 契約のあるメソッドの行**（`branchContracts.methods.<M>`、`M` の部品の `rows`）。`branches[]` の位置 `i`（0 始まり）ごとに `n = i + 1` として:

| 要素 | 行 |
|---|---|
| 辞書でない | `kind = .note`、`key = "n<n>"`、`title = "<n>"`、`notes = "（分岐として読めない行）"`。状態は未計測（6.4 の 2） |
| `note` のキーを持つ | `kind = .note`、`key = "n<n>"`、`title = "<n>"`、`notes = vText(note)` |
| それ以外 | `kind = .branch`、`key = "b<n>"`、`title = "<n>"`。`when`・`then` は辞書のキーの順のまま（辞書でなければ空）。`notes = vText(notes)`。`platforms` は 4.4 |

どの行も `method = M`、`branch = n`、`specRel`・`specLine` はその要素の spec と行。分岐の行にはさらに次を入れる。

- `alsos`: `alsoStatuses` が辞書のとき、キーの順に、`api.` で始まるキー `api.<op>` の値（配列）の要素のうち `^[1-5][0-9]{2}$` に合う文字列 `s` ごとに 1 つ。`kind = .branch`、`key = "b<n>+<s>"`、`title = s`、`also = s`、`when`・`then` は空、`platforms`・`specRel`・`specLine` は親と同じ。同じ `s` が 2 度出たら先のものだけ（テストの名前は `also <s>` で、操作の名前を含まない）。`alsos` は部品の `rows` には入れない。
- `ops`: この行が「呼ぶ」「呼ばない」と宣言した操作（`jsonui-cli: test_tools/jsonui_test_cli/branch_tests.py:1703` の `_reached_ops` と `:1719` の `_not_called_ops`）。`then` にキー `api` があれば、`when` の `api.<op>` をすべて `(op, false)`。無ければ、`when` の `api.<op>` のうち `then` に `api.<op>` も `api.<op>.request` も無いものを `(op, true)`、`then` の `api.<op>.request` と値が `"called"` の `api.<op>` を `(op, true)`、`then` の `api.<op>`（`.request` でない）で値が `"called"` でないものを `(op, false)`。同じ op は 1 度だけ（先に出たもの）。`op` はキーから先頭の `api.` と末尾の `.request` を除いた、書かれたままの名前（正規の名前に直さない）。
- `condMeaning`: `when` の `cond` の値（先頭の `!` を除く）を名前として、マージした `conditions.<名前>.meaning` を `vText` で引けたもの。
- `specText`: その要素を `vPretty`（下）で整形した文。

**2. `excludedOutcomes`**（メソッドごと）。書かれた順（操作のキーの順、その中はステータスのキーの順）で 1 件に 1 行を作る。`kind = .excluded`、`key = "x:<op>:<status>"`（`<op>` はキーから先頭の `api.` を除いたもの。正規の名前に直さない）、`title = "<status>"`、`excluded = (by, vText(reason) ?? "")`（`by` が文字列でなければ `""`）、`notes = nil`、`platforms` = その要素の `platforms` が空でない配列なら `E` との共通部分、そうでなければ `E`。`specRel`・`specLine` はその要素の spec と行、`specText` はその要素の `vPretty`。入れる先は `by` で分ける（章 00 の 3.3。`verify status` も同じ数え方）:

| `by` | 入れる先 | 状態と数 |
|---|---|---|
| `unit` | 部品の `elsewhere`（`rows` には入れない） | 状態は検証対象外、`why` は `別のテストで検証（by: unit）`。四角にせず、6.11 の数にも入れない。章 03 の部品の詳細が「別のテストで検証（by: unit）n 件」の畳んだ一覧に出す |
| それ以外（`unreachable`・`unexpressible`、知らない値、無い） | 部品の `rows`。分岐の行の後ろ | 検証対象外の四角（6.4 の 1） |

**3. `unreachedOps`**（画面ごと）。キー `api.<op>` の `<op>` を 4.8 の「操作の名前」で解決し、その endpoint の `api` の部品に付ける（6.7 の 6）。解決できない操作は、列 4 の最後に `id = "api:?<op>"`、`name = "api.<op>"`、`declared = true`、`label = nil`、`fallback = nil`、`verify = .tests(.response)` の部品を作り、6.7 の 6 の `u:<op>` の行を 1 つ付ける（`specRel`・`specLine` は 4.5）。

**4. 契約のないメソッド**は行を持たない。

**5. 単体テストのケース**（`helper`・`appWide`、ケースを持つ UseCase・Repository の `rows`）。`unitContracts` の値が辞書ならその 1 つ、配列ならその要素のうち辞書のものをブロックとする（それ以外の型は無いものとする）。ブロックの `target`（前後の空白を除いた文字列）が空、または `cases` が配列でないときは、そのブロックを飛ばして `problems` に `unitContracts を読めません（<rel>: target か cases がありません）` を入れる。`cases[]` のうち辞書で `name`（前後の空白を除く）が空でないものごとに 1 行: `kind = .unitCase`、`key = "c:<name>"`、`title = name`、`method = target`、`caseName = name`、`notes = vText(intent)`、`platforms` は 4.4、`specRel`・`specLine` はそのケースの辞書の spec と行、`specText` は `vPretty`。

**6. 画面テストのケース**（`screen` の部品の `rows`）は 5.5。**7. API のレスポンス**（`api` の部品の `rows`）は 6.7。

**値の整形**（`specText`）。

```swift
func vPretty(_ n: JNode) -> String
```

- 形は今の生の JSON の表示（`prettyJSON`、`Sources/Code.swift:168`）と同じ: 字下げは空白 2 つ、辞書のメンバーは `"キー": 値`、要素の区切りの `,` は行末、閉じかっこは自分の行。空の配列・辞書は `[]`・`{}` を 1 行に。
- `JNode` の文字列は読んだときにエスケープが戻されているので、書くときに戻す: `"` → `\"`、`\` → `\\`、改行 → `\n`、タブ → `\t`、そのほかの U+0000〜U+001F → `\u00XX`（16 進小文字 2 桁を 4 桁に）。数・真偽・`null` は `JNode.s` のまま。
- 40 行を超えたら、先頭の 39 行と `…` の 1 行（合わせて 40 行）にする。

`when`・`then` の値を 1 行に並べるのは章 03 の `vKVLine`（章 00 の 8.1 の I17）で、モデルは `JNode` のまま渡す。

### 4.8 線

`VEdge` は部品の id の組で、同じ組は 1 本だけ（先に足したものを残す。宣言の線を先に足すので、推定の線が宣言の線を上書きすることはない）。

**操作の名前**（`jsonui-cli: test_tools/jsonui_test_cli/branch_tests.py:496` の `collect_endpoint_ops` と同じ）。マージした `repositories[]`、続けて `useCases[]` の、辞書で `name` と `endpoint`（`^([A-Z]+)\s+(\S+)$` に合う文字列）を持つメソッドが操作になる。メソッドの名前を 1 つの持ち主だけが宣言していれば、正規の名前は名前そのもの。2 つ以上の持ち主が宣言していれば `<持ち主>.<名前>`。参照 `api.<x>` は、`x` が正規の名前ならそれ、`<持ち主>.<名前>` の形で正規の名前が名前そのもののときもそれに解決する。解決できない参照は線を作らない。

**宣言の線**（`inferred = false`）。この順に足す。

1. UseCase → Repository・UseCase: UseCase ごとに、`repositories[]` の文字列と、`methods[].calls[]` の文字列の最初の `.` の前を名前として、同じ名前の Repository の部品、無ければ同じ名前の（自分でない）UseCase の部品へ。
2. 持ち主 → API: Repository・UseCase のメソッドの `endpoint`・`endpoints[]` ごとに、その部品から `api` の部品へ。
3. メソッド → 操作の持ち主: 契約のあるメソッドごとに、その行（`when`・`then` の `api.<op>` と `api.<op>.request`、`alsoStatuses` のキー、`excludedOutcomes` のキー）が挙げた操作を解決し、持ち主の部品へ。解決した正規の名前を `VPart.calls` に入れる（行の順、行の中は `when`・`then`・`alsoStatuses`・`excludedOutcomes` のキーの順。同じ名前は 1 度。`by: "unit"` の除外のキーも数える）。
4. 画面 → メソッド: レイアウトのファイル（`app.layoutsDir + "/" + name`）を `vReadJSON` と `layoutTree` で読み、レイアウトの木のどれかの `LNode.binds` の値から `Lexer.binding` で取れる名前がメソッドの名前と同じなら、画面の部品からそのメソッドの部品へ。

**推定の線**（`inferred = true`）。今の Flow 図と同じ規則（`Sources/SpecModel.swift:1482-1488`）を、部品の id で作り直す。

5. 画面 → メソッド: 4 で線ができなかった列 1 の部品すべてへ（画面はその ViewModel のメソッドを呼ぶ、という構造からの推定）。
6. メソッド → UseCase・Repository・ヘルパークラス: メソッドの文（`label`。契約のキーだけにある名前は `eventHandlers[]` の `notes` も空白でつなぐ）を `text` として、`mentions(text, 名前)` が真の UseCase・Repository・ヘルパークラスの部品へ。さらに、UseCase・Repository のメソッドの名前（6 文字以上。同じ名前は UseCase を先に）について `mentions(text, メソッドの名前)` が真なら、その持ち主の部品へ。
7. メソッド → API: 3 と 6 で 1 本も線が出なかったメソッドだけ。`specHasPath(text, "<VERB> <path>")` が真の `api` の部品へ。1 つも無ければ、`path` が 6 文字以上で `specHasPath(text, path)` が真の `api` の部品へ。
8. API → アプリ全体: app contracts spec の `apiOutcomeRules[]` の要素ごとに、`verifiedBy[]` のどれかと同じ名前のケースを持つ `appWide` の部品を行き先として、列 4 のすべての `api` の部品から。`label` = `statuses[]` を `・` でつないだもの（例 `401・426`）。同じ組にもう線があれば、`label` を `・` でつなぎ足す。

**仕上げ**（1〜8 と、6.9 の 1 で足す部品への 4〜6 の当て直しがすべて済んでから）。

9. 3 で足した線 `M → R` のうち、UseCase の部品 `U` があって、`M → U` の線（宣言・推定のどちらでも）と `U → R` の宣言の線の両方があるものは外す。メソッドから Repository への道が UseCase を通る形で描けるときは、その道だけを残す（モックの `onSubmit → RegisterUseCase → UserRepository`）。`VPart.calls` は変えない。

## 5. テストのファイルを読む

「テスト」の項目は、ツリーのファイルを読んで決める。記録は見ない（章 01 の 8.4）。設定のキーにも頼らない（生成器の出力先はコマンドの引数で決まり、`jui.config.json` に無いプロジェクトがある。章 06 が足すキーも使わない）。

### 5.1 Pascal 形

生成器は Android と iOS のファイル名とクラス名に、画面名を `_` だけで分け、各部分の 1 文字目を大文字、残りを**小文字**にしたものを使う（`jsonui-cli: test_tools/jsonui_test_cli/branch_tests.py:3842` の `_pascal`）。今の `pascal()`（`Sources/Base.swift:381`）は `-` でも分け、残りの大文字を保つので、`user_ID` や `sign-up_form` で食い違う。

```swift
func vPascal(_ s: String) -> String {
    s.split(separator: "_", omittingEmptySubsequences: false)
     .map { $0.isEmpty ? "" : $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }.joined()
}
```

`register` → `Register`、`user_ID` → `UserId`、`sign-up_form` → `Sign-upForm`。検証のコードはファイル名に `pascal()` を使わない。`pascal()` 自体は変えない。名前はあくまで候補を絞るためのもので、どの画面のファイルかは 5.2 の見出しの行で決める。

### 5.2 分岐テストのファイルの探し方

```swift
struct VGenFile { let state: String      // "found" | "missing" | "ambiguous" | "unreadable"
                  let rel: String?; let candidates: [String]; let data: Data? }
func vFindGenerated(_ files: VFiles, app: JApp, recordScreen: String, platform: String, recorded: [String]) -> VGenFile
```

`recorded` は、その画面・プラットフォームの run の記録（古くてもよい）の `inputs.files` のうち `role == "generated-test"` のものを 2.2 で `rel` に直したもの（記録が無ければ空）。

1. 名前: `web` は `<recordScreen>.branches.test.ts`、`android` は `<vPascal(recordScreen)>BranchesTest.kt`、`ios` は `<vPascal(recordScreen)>BranchesTest.swift`（同 `:6798` の `_test_file_path`）。
2. 探す範囲: `app.web`・`app.android`・`app.ios`（そのプラットフォームの `root`）があればその下、無ければ `app.dir` の下。値が空文字（プロジェクトの一番上そのもの）のときは全体で、`files.list(under:)` には空文字を、そうでなければ `値 + "/"` を渡す。
3. 候補: 範囲の中で最後の部分が 1 の名前と同じファイル。1 つも無ければ、最後の部分が大文字と小文字の違いを除いて同じものを候補にする。パスに `/node_modules/`・`/build/`・`/.build/`・`/DerivedData/`・`/Pods/` を含むものは除く。これに、`recorded` のうち `files.exists` が真のものを足す（範囲の外でもよい。生成器の出力先は `generate branch-tests --out-dir` で決まり、設定 `test.verify.<p>.generatedDir`（章 06 の 3.1）もアプリのフォルダの下の任意の場所を指せるので、プラットフォームの `root` の外に置く構成がある。同じ rel は 1 度）。候補はパスの順に並べて 8 個まで（9 個目からは見ない）。
   - 範囲の外にあって、まだ 1 度も `verify run` の記録に入っていない生成済みテストは見えない（`missing` になり、行は「テストなし・失敗」）。プロジェクトの全部のファイルを毎回並べることはしない。記録が 1 度書かれれば、次の作成から見える。
4. 候補のうち `files.exists(rel)` が偽のものは外す（追跡はされているが作業ツリーから消されたファイル。「読めない」ではなく「無い」）。残りを `files.read(rel, limit: 8 << 20)` で読む（nil のものは「読めない候補」）。見出しの行で絞る（同 `:6835` の `_banner_screen` と同じ読み方）: UTF-8 として読んだ先頭 400 文字の中に ``@generated by `jsonui-test generate branch-tests`` があり、その直後が空白で、そこから次の `` ` `` までを空白で分けた最初の語が `recordScreen` と同じ。さらに、その語の並びに `--platform` があればその次の語、無ければ `web` が、探しているプラットフォームと同じ。
5. 残った候補が 1 つ → `found`（読んだ `data` を渡す）。0 で「読めない候補」も無い → `missing`。0 で「読めない候補」がある → `unreadable`。2 つ以上のとき、`recorded` に候補のうちちょうど 1 つが入っていればそれを `found` にする。そうでなければ `ambiguous`（`candidates` に全部を入れ、`problems` に `生成済みテストのファイルを決められません（<プラットフォームの名前>: <rel>、<rel>）` を入れる）。

### 5.3 分岐テストの行の形

```swift
struct VGenScan { let keys: [VRowKey: Int]    // 行のキー → 行番号
                  let starts: [String: Int]   // method → そのメソッドのテストが始まる行
                  let controls: Int }         // control の写しの数（行としては数えない）
func vScanGenerated(_ data: Data, platform: String, recordScreen: String) -> VGenScan
```

行の正規表現は章 01 の 3.4、題と名前の分け方は章 01 の 3.3 のとおりで、`VStore.parseWebTitle(_:)` と `VStore.parseTestName(platform:name:)` を使う。この章が決めるのは走査のしかたである。バイト列を改行で分け、行頭のバイト列が下の接頭辞に合う行だけを文字列にする（生成ファイルはモックの本文を含み、最大で 0.5 MB ほどある）。行末の `\r` は除く。

| platform | 行頭の接頭辞 | 読み方 |
|---|---|---|
| web | `describe("` | 行の全体を章 01 の 3.4 の「web の入れ物」に当て、組 1 を `JReader.parse` に渡して文字列を得る。`recordScreen + "."` で始まれば、その後ろを「今のメソッド」にして `starts` に行番号を入れる。そうでなければ「今のメソッド」を無しにする |
| web | 空白 2 つと `it("` | 行の全体を「web のテスト」に当て、組 1 を `JReader.parse` に渡して題を得て `parseWebTitle` に渡す。control なら `controls` を増やして飛ばす。「今のメソッド」があればキー `VRowKey(今のメソッド, branch, also)` を入れる |
| android・ios | 空白 2 つと `// ===== ` | 行が `  // ===== <M> =====` の形（生成器の `:3954`・`:5176`）なら `starts[M]` に行番号を入れる |
| android | 空白 2 つと ``@Test fun ` `` | 行の全体を章 01 の 3.4 の「Android」に当て、バッククォートの中の名前を `parseTestName(platform: "android", name:)` に渡す。control なら飛ばす。キーを入れる |
| ios | 空白 2 つと `@` | 行の全体を章 01 の 3.4 の「iOS」に当て、`func` の後ろの名前（`test_…`、`()` の前まで）を `parseTestName(platform: "ios", name:)` に渡す。control なら飛ばす。キーを入れる |

web の題は `when` の値を JSON にした文を含むので、題の全体では突き合わせない。番号と `also` のステータスだけを読む。

spec に無いキーが `keys` にあるとき（spec の行を消したのにテストが残っている）は、`problems` に 1 つのファイルにつき 1 件の文を入れる。行は作らない。

- 「spec にある」= そのキーの `method`・`branch` の分岐の行が spec にあり、`also` があればその行の `alsos` にある。行の `platforms` でこのプラットフォームが外れていても「spec にある」と数える（文に出さない）。
- キーは行番号の順に、`<M> branch <n>`（写しは `<M> branch <n> also <s>`）を `、` でつなぐ。先頭 5 件まで書き、残りがあれば `、ほか <n> 件` を足す。
- 例: `生成済みテストに spec にない行のテストがあります（Web: onSave branch 9、onSave branch 9 also 502、onSave branch 10、onSave branch 11、onSave branch 12、ほか 3 件）`。

### 5.4 単体テスト

単体テストのファイルは人が書く（生成されるのは雛形だけ）ので、名前の規則と記録の入力の一覧で探し、テストの名前で突き合わせる。

**候補のファイル**（`target` = `T`、プラットフォームごと）。次の 2 つを合わせる（同じ rel は 1 度。16 個まで）。

(a) 名前の規則で見つかるファイル:

| platform | ファイル名（どれか） | 探す範囲 |
|---|---|---|
| ios | `TContractTests.swift`・`TContractTest.swift`・`TTests.swift`・`TTest.swift` | `app.unitTestDirs["ios"]` の各フォルダの下。無ければ `app.ios` の下、それも無ければ `app.dir` の下 |
| android | `TContractTest.kt`・`TContractTests.kt`・`TTest.kt`・`TTests.kt` | 同じ（`android`） |
| web | `T.contract.test.ts`・`T.test.ts`・`T.contract.test.tsx`・`T.test.tsx` | 同じ（`web`） |

先頭のものが生成器の雛形の名前である（`jsonui-cli: test_tools/jsonui_test_cli/unit_contracts.py:2551`）。5.2 の 3 と同じパスを除く。

(b) その画面・プラットフォームの run の記録（古くてもよい。アプリ全体のケースは `_app` の記録）の `inputs.files` のうち `role == "unit-test"` で、拡張子がそのプラットフォームのもの（ios は `.swift`、android は `.kt`、web は `.ts`・`.tsx`）を `rel` に直したもの（直せないもの、`files.exists` が偽のものは入れない）。単体テストのファイルは記録の入力に `unit-test` として入っている（2 節の注。`harness` とは分けてある）ので、名前の規則に合わない場所に書かれたテストも、1 度実行されていれば見つかる。ここで記録から取るのは「どのファイルを読むか」だけで、テストがあるかどうかは下の走査で決める。

**テストの名前**（`vScanUnit(_ data: Data, platform: String) -> [String: Int]`、ケース名 → 行番号）。`files.read(rel, limit: 2 << 20)`。行ごとに、先頭の空白の次が `//` の行は飛ばす。

| platform | 正規表現（1 行に当てる） | ケース名 |
|---|---|---|
| ios | `^\s*(?:@[A-Za-z]+(?:\([^)]*\))?\s+)*((?:(?:public\|internal\|open\|final\|override\|nonisolated\|private\|fileprivate\|static\|class)\s+)*)func\s+(test[A-Za-z0-9_]*)\s*\(\s*\)` | 第 1 群に `private`・`fileprivate`・`static`・`class` があれば飛ばす。第 2 群が `test_` で始まればその後ろ、そうでなければ第 2 群の全体（同 `:1665` の `_discoverable`） |
| android | `(^\|\s)@Test\b` に合う行から 4 行の間（その行を含む。コメントの行（空白を除いた先頭が `//`）は飛ばして、数にも入れない）で、最初に ``\bfun\s+(?:<[^>{}()]*>\s*)?(?:`([^`]+)`\|([A-Za-z_][A-Za-z0-9_]*))\s*\(`` に合った行 | 第 1 群か第 2 群。空白を含む名前は飛ばす（ツールチェーンの照合も空白を含む名前を読まない。同 `:527`） |
| web | `(?<![.\w$])(?:it\|test)(?:\s*\.\s*[A-Za-z_$][\w$]*)*\s*\(\s*(["'\x60])` | 合った引用符から、同じ行の次の（`\` の付いていない）同じ引用符まで。`\'`・`\"`・`\\` を戻す。`` ` `` で囲まれて `${` を含むものは飛ばす。前後の空白を除く |

表の中の `\|` は正規表現の `|`、`\x60` は `` ` `` である。正規表現は `NSRegularExpression` で、起動後に 1 度だけ作る。宣言の側のケース名も前後の空白を除いて比べる（同 `:1482` の `_as_declared`）。

**判定に渡す値**: 候補のファイルが 1 つも無い（読めたものが無い）→ 「分からない」（理由 `単体テストのファイルが見つからない`）。読めた候補のどれかにケース名がある → 「ある」（`testLoc` はそのファイルと行）。候補は読めたがケース名がどれにも無い → 「無い」。

この走査はツールチェーンの照合（クラスや `describe` の入れ子まで読む）より粗い。コメントの塊の中のテストを「ある」と読むことがあり、(a) にも (b) にも当たらないファイルに書かれたテストは見えない。粗さが出る方向は「未計測」か「テストなし」で、「最新」が OK でなければ「検証済み」にはならない。

### 5.5 画面テスト

**ファイル**: `files.list(under: app.testDir + "/")` の `*.test.json` のうち、次のどちらかに当たるものを候補にする（32 個まで）。(a) 置かれているフォルダの名前が `recordScreen` と同じ。(b) ファイル名が `recordScreen` で始まる。候補を `files.read(rel, limit: 2 << 20)` と `JSONSerialization` で読み、次をすべて満たすものを使う。

1. `type == "screen"`、`cases` が配列。
2. `source`（辞書）と `sources[]`（辞書の配列）の `layout`・`document` の文字列それぞれについて、最後の部分から `.spec.json`、続けて `.json` を除いたものをキーとする。キーが 1 つ以上あれば、そのどれかが `recordScreen` か、`metadata.layoutFile` の最後の部分と同じ。キーが 1 つも無ければ、ファイル名から `.test.json` を除いたものが `recordScreen` と同じ（`jsonui-cli: jui_tools/jui_cli/viz/sources/jsonui_project.py:775` の `_test_keys` と `:945` の `specs_for_test_file` と同じ結び方）。

`testDir` の外、または別の名前・別のフォルダにあって `source.layout` だけでこの画面を指すテストは拾わない（アプリのテストを全部読むことになるため）。

**行**: 使うファイルごと（rel の順）に、`cases[]` のうち辞書で `name` が空でない文字列のものを 1 行にする。`kind = .uiCase`、`key = "s:<ファイル名から .test.json を除いたもの>#<name>"`（同じ画面の部品の中で、すでに使った key と同じになったら、2 つ目からは末尾に `~2`、`~3`…を付ける。別のフォルダにある同じ名前のファイルや、1 つのファイルの中の同じ名前のケースで起こる。数える順は、ファイルの rel の順、ファイルの中はケースの順。`VRow.key` は部品の中で一意でなければならない。3 節）、`title = name`、`method` = ファイルの `metadata.name`（無ければ空）、`caseName = name`、`notes` は下の順で決める、`platforms` は 4.4、`specRel` = テストのファイル、`specLine` = 1、`specText` は空、`checks` は空。`skip` が真のケースも行にする（結果が無いので未実行になる）。

`notes` は次の順で決める。
- `description` は、文字列で、前後の空白を除いて空でないときだけ使う。空なら無いものとみなす。
- ケースに `descriptionFile`（文字列）があり、その `summary` を読めれば、それを先に置く。
  - `description` もあり、`summary` と違えば、改行して後に続ける。
  - パスは、テストのファイルのフォルダからの相対。空の区切りと `.` は飛ばし、`..` で 1 つ戻る。
  - `/` で始まるもの、リポジトリの一番上より上を指すものは読まない。ツールチェーンは `/` で始まるパスも受けるが、ここで読まないのは意図した違い。
  - `files.read(…, limit: 256 << 10)` と `JSONSerialization` で読み、前後の空白を除いて空でない文字列だけを使う。
  - 読むのは `summary` だけ。`expected_results` など、ほかのキーは読まない。
  - 読んだファイルは 8.4 の `deps` に入れる（`dep`）。無いファイルも入れる。
- `descriptionFile` が無いか、`summary` を使えなければ、`description`。
- `descriptionFile` を書いているのに `summary` を使えず、`description` も無ければ、`notes` は nil。`descFile` に `descriptionFile` の値と、ファイルを読めたかどうかを入れる。
- 両方を出すのは設計者の決め。ツールチェーンの文書（jsonui-cli の test_doc）は `summary` だけを出す。説明のファイルの形は、テストランナーのスキーマ `schemas/description.schema.json`。

`screen` の部品の `tests[platform]` は、最初に使ったファイルの `VLoc(rel:, line: 1)`（有効なプラットフォームすべてに同じ値）。

**走査の結果を覚えるキー**: 1 回の作成の中で、単体テストの候補のファイルと走査の結果は、(どの記録の入力から取ったか = 画面の記録か `_app` の記録か, `target`, プラットフォーム) ごとに覚える。`target` とプラットフォームだけで覚えない（同じ `target` を画面の spec と app contracts spec の両方が宣言していると、先に作った部品の候補が、もう一方の部品にも使われてしまう。5.4 の (b) のとおり、アプリ全体の行の候補は `_app` の記録の `unit-test` から取る）。

### 5.6 上限

| もの | 上限 | 超えたとき |
|---|---|---|
| spec のファイル | 8 MB | 読めない（9 節） |
| 分岐テストのファイル | 8 MB | その候補は「読めない候補」（5.2 の 5。ほかに候補が無ければ `unreadable`） |
| 分岐テストの候補 | 8 個 | 9 個目からは見ない（5.2 の 3） |
| 単体テストのファイル | 2 MB、1 つの `target`・プラットフォームにつき 16 個 | そのファイルを読まない |
| 画面テストのファイル | 2 MB、1 つの画面につき 32 個 | そのファイルを読まない |
| 画面テストの説明のファイル（`descriptionFile`） | 256 KB | 読まない（`notes` は `description`。無ければ `descFile` に名前を残し、`説明のファイル（…）を読めない` と出す） |
| 未追跡のフォルダの中 | 1 回の作成で合計 5,000 項目、深さ 10 | そこで止める |
| 1 つのメソッドの `branches[]` | 2,000 | 切って `problems` に `行が多すぎます（<M> を 2,000 行で切りました）` |

`vUntracked`（`VDiskFiles` の中）: `untracked`（`git status --porcelain` の `??` の行）のうち、`/` で終わらないものはそのまま。`/` で終わるもの（中がすべて未追跡のフォルダ）は `FileManager.enumerator` で中のファイルを並べる。名前が `.` で始まるフォルダと `node_modules`・`build`・`DerivedData`・`Pods` には入らない。`VDiskFiles` 1 つにつき 1 度だけ計算する。並べたフォルダ（`??` の行のフォルダと、その下の入ったフォルダすべて）の rel と、その中を並べる前に取った stamp を `untrackedDirs` として覚え、8.4 の `deps` にその stamp のまま入れる（すでに未追跡のフォルダの中にファイルが足されても `listSig` は変わらないので、フォルダの stamp で拾う）。

走査の結果は `VStore.queue` の上の辞書に、`files.key + "|" + rel` をキー、`(files.stamp(rel), 結果)` を値として覚える（分岐テスト 24 個、単体テスト 64 個、画面テスト 32 個まで。超えたら最も前に使ったものから捨てる）。stamp が同じなら、ファイルを読まずに覚えた結果を使う（5.2 の 4 の見出しの行の判定も一緒に覚える）。

## 6. 判定

### 6.1 プラットフォームごとの記録の状態

`VScreen.records[platform]`（画面の記録）を有効なプラットフォーム `E` ごとに、`appRecords[platform]`（`_app` の記録）を `app.platformNames`（nil なら 3 つ）ごとに作る。記録 1 つの状態は章 01 の 8.4 のとおりで、`VRecState.Kind` には次のように写す。

| `Kind` | 条件 |
|---|---|
| `missing` | 置き場所が決まらない・フォルダが無い・その名前のファイルが無い |
| `unreadable` | `VStore.read` が `VRecordError` を返した |
| `stale` | 読めたが、2.4 の `freshness` が `.stale` |
| `fresh` | 読めて、`freshness` が `.fresh` |

- `runAt`・`hash7`（`inputsHash` の先頭 7 文字）は、読めたとき（古くても）入れる。`storeFound` = 置き場所のフォルダがある。
- `api`（API のレスポンスの鮮度）: run が `missing`・`unreadable` ならそれと同じ。読めたら（`stale` でも）、`run.openapi` を 2.4 の `freshness` で照合し、`.fresh` なら `fresh`、`.stale` なら `stale`（`openapi` が空の配列なら `fresh`）。画面の `inputs` の照合とは別に決める（章 00 の 8.2: OpenAPI の文書は画面の `inputs` に入れず、この一覧だけで判定する）。`appRecords` の `api` も同じ手順で作るが、使わない（`_app` の記録は `responses.measured` が偽）。
- `changed`・`mutationChanged`・`apiChanged`: `VInputDiff` を 1 件ずつ、`rel`（直せなければ記録の `path`）に、`missing` なら `（ファイルがない）`、`outside` なら `（プロジェクトの外）` を付けた文字列にする。先頭 50 件。
- 同じアプリに `recordScreen` が同じ spec がほかにもある画面（4.1 の 5）では、読まずにすべて `missing` にする。
- `appRecords` の `testFile` は `"missing"`、`passed`・`failed`・`total` は 0。
- 読めなかった記録 1 つにつき、`problems` に `記録を読めません（<ファイル名>: <VRecordError.message>）。この記録は無いものとして扱います。` を入れる。場所のあるコードは、章 01 の 8.2 の文言のかっこの中に場所が入っている。例: `記録を読めません（register.web.run.json: 記録が JSON として読めません）。この記録は無いものとして扱います。`

### 6.2 テスト 1 本 × プラットフォーム 1 つの 4 項目

テスト 1 本は、分岐の行そのもの、その `alsos` の 1 つ、または単体テストのケース 1 つ。キーを `k`、プラットフォームを `p`、その記録を `run`・`mut` とする。

1. **仕様** = `ok`（spec から作った行なので常に OK）。
2. **テスト**（ファイルから。記録は見ない）:
   - 分岐: 5.2 が `missing` → `ng`（`noFile`）。`ambiguous` → `unknown`（`ambiguous`）。`unreadable` → `unknown`（`unreadable`）。`found` で `k` が 5.3 の `keys` にある → `ok`。無い → `ng`（`noTest`）。
   - 単体テスト: 5.4 の「ある」→ `ok`、「無い」→ `ng`（`noTest`）、「分からない」→ `unknown`（`noUnitFile`）。
3. **最新**（章 01 の 8.4 の表）:
   - `run` が `missing` → `unknown`（`noRecord`）。`unreadable` → `unknown`（`badRecord`）。`stale` → `unknown`（`stale`）。
   - `fresh` のとき、`r = run.tests[k]`（単体テストは `run.unit` の同じキーの要素）:
     - `r.status` が `passed` → `ok`。`failed` → `ng`（`failed`）。`skipped` → `unknown`（`skipped`）。`missing` → `ng`（`noResult`）。
     - `r` が無い: 分岐で `run.tests` が空かつ `run.expected` が空でない → `ng`（`runFailed`。テストが 1 本も報告されていない）。分岐で `k` が `run.expected` にある → `ng`（`noResult`）。それ以外 → `unknown`（`notInRecord`）。
4. **検出**:
   - `mut` が `missing` → `unknown`（`noMutation`）。`unreadable` → `unknown`（`badRecord`）。`stale` → `unknown`（`mutationStale`）。
   - `fresh` のとき、`d = mut.rows[k]`（単体テストは `mut.unit[k]`）: `yes` → `ok`。`no` → `ng`（`notDetected`）。`notApplicable` → `unknown`（`notApplicable`）。`unknown`、または `d` が無い → `unknown`（`mut.complete` が偽なら `incomplete`、真なら `undecided`）。
   - `not_applicable`（この行に適用できるミューテーションがない）も `unknown`（未実行）も、検出は `unknown` で、状態は未計測になる。検証済みにはしない（章 00 の 8.1 の I5。`verify status` も同じ数え方）。テストの行の検出が `na` になることは無い（`na` は検証対象外の行だけ）。

### 6.3 真理値表

テスト 1 本 × プラットフォーム 1 つの状態。行は（テスト、最新）、列は検出で、すべての組み合わせ（3 × 3 × 3 = 27。6.2 のとおり、テストの検出は `ok`・`ng`・`unknown` の 3 つ）を覆う。

| テスト | 最新 | 検出 `ok` | 検出 `ng` | 検出 `unknown` |
|---|---|---|---|---|
| `ok` | `ok` | **検証済み** | **テストが効いていない** | 未計測 |
| `ok` | `ng` | テストなし・失敗 | テストなし・失敗 | テストなし・失敗 |
| `ok` | `unknown` | 未計測 | 未計測 | 未計測 |
| `ng` | `ok` | テストなし・失敗 | テストなし・失敗 | テストなし・失敗 |
| `ng` | `ng` | テストなし・失敗 | テストなし・失敗 | テストなし・失敗 |
| `ng` | `unknown` | テストなし・失敗 | テストなし・失敗 | テストなし・失敗 |
| `unknown` | `ok` | 未計測 | 未計測 | 未計測 |
| `unknown` | `ng` | テストなし・失敗 | テストなし・失敗 | テストなし・失敗 |
| `unknown` | `unknown` | 未計測 | 未計測 | 未計測 |

同じことを順に書くと（上から最初に当てはまるもの。章 00 の 3.3 の優先順のうち、検証対象外の後の 4 つに当たる）:

1. テスト = `ng`、または最新 = `ng` → **テストなし・失敗**。
2. テスト = `ok` かつ 最新 = `ok` かつ 検出 = `ng` → **テストが効いていない**。
3. テスト = `ok` かつ 最新 = `ok` かつ 検出 = `ok` → **検証済み**。
4. それ以外 → **未計測**。

- 入力のハッシュが違うとき、最新の項目は未計測（`unknown`）で、状態も未計測である。前の実行が失敗していても未計測にする（今のファイルでの結果は分からない）。前の結果は `VRowResult.test` に残り、違ったファイルは `VRecState.changed` にある。
- 最新が `ng` になるのは、記録が今のファイルと一致していて、そのテストが失敗したか、結果が無いときだけである。
- 記録の `detected` が `not_applicable`（この行に適用できるミューテーションがない）の行は、テストが失敗できることを示せていないので、検証済みにしない（検出は `unknown`、理由は `適用できるミューテーションがない`）。

### 6.4 行の状態

`VRow.state` を次の順で決める（章 00 の 3.3 の優先順）。

1. `kind == .note`（`note` のキーを持つ行）、`kind == .excluded`（`rows` の除外の行と、`elsewhere` の行）→ **検証対象外**。`checks`・`results` は空、`items` は 4 つとも `na`。
2. 辞書でない要素から作った行 → **未計測**。`items` は 4 つとも `unknown`。
3. `platforms` が空 → **検証対象外**。`checks`・`results` は空、`items` は 4 つとも `na`。理由は 4.4 の最後の段落で 2 つに分ける:
   - (a) 行の `platforms` が空でない配列で、その名前のどれもアプリのプラットフォーム（`A`）に無い → `このアプリにないプラットフォーム向け`（章 00 の 3.3）。
   - (b) それ以外（アプリにはあるが、`metadata.platforms` でこの画面の対象から外れている。`E` が空の画面を含む）→ `この画面の対象外のプラットフォーム向け`。生成器もこの行のテストを作らない（`branch_tests.py:828` の `_branch_active`）ので、測っても分からない「未計測」ではない。
4. それ以外（分岐の行）: `platforms` の各 `p` について、行そのもののテストと `alsos` それぞれのテストを 6.2・6.3 で判定する。
   - `checks[p]`・`results[p]` は行そのもののテストのもの。`alsos[i].checks[p]`・`alsos[i].results[p]` はその写しのもの。
   - `alsos[i].state` = その写しの、プラットフォームごとの状態のうち最も強いもの。`alsos[i].items` はその写しのプラットフォームをまとめたもの（下の `items` と同じまとめ方）、`alsos[i].why` はその写しだけで 6.12 の「行の `why`」を作ったもの。
   - `state` = 行そのものと `alsos` の、すべてのプラットフォームの状態のうち最も強いもの。
   - 強さ: **テストなし・失敗 > テストが効いていない > 未計測 > 検証済み**。1 つでも失敗があればテストなし・失敗、どこかで検出が欠けていればテストが効いていない、どこかが分からなければ未計測で、すべてが検証済みのときだけ検証済みになる。
   - `items` = 4 項目それぞれについて、行そのものと `alsos` の、すべてのプラットフォームの値をまとめたもの: 1 つでも `ng` なら `ng`、そうでなく 1 つでも `unknown` なら `unknown`、そうでなく 1 つでも `ok` なら `ok`、すべて `na` なら `na`（章 03 の 6.3 のまとめ方と同じ）。
   - `VRowResult` の各項目: `test`・`failure` は記録の値（古い記録でも入れる）、`runAt`・`hash7` はその記録のもの、`fresh` = run が `fresh`、`detected`・`mutantsTried`・`mutationAt` は mutation が `fresh` のときだけ（`rows`・`unit` にそのキーが無ければ `detected` は nil、`mutantsTried` は 0）、`killer` は `VMutationRow.killer` の id を `mut.mutants` から引いて 6.9 の 4 の形にしたもの、`testLoc` は 5.3 の行番号。

### 6.5 単体テストのケース

`kind == .unitCase` の行は、キーを `VUnitKey(target, name)` として 6.2〜6.4 と同じに判定する。違いは 3 つだけである。

- 記録: 画面の spec のケースは `<recordScreen>.<platform>` の記録の `unit`、app contracts spec のケースは `_app.<platform>` の記録の `unit`（状態は `appRecords`）。
- テストの項目は 5.4。`alsos` は無い。
- `platforms` が空のときは 6.4 の 3 と同じ（(a) の `A` は app contracts spec のケースでも同じ。4.4）。

### 6.6 画面テストのケース

4 項目の対象外で、`checks` は空、`items` は 4 つとも `na`。2.5 の `caseResults` が返す、プラットフォームごとの最新の結果だけで決める。

| プラットフォームごとの最新の結果 | 状態 | 章 03 が出す語 |
|---|---|---|
| どれか 1 つでも `failed` | テストなし・失敗（`broken`） | 失敗 |
| すべての `platforms` が `passed` | 検証済み（`verified`） | 成功 |
| それ以外（結果が無い、`skipped`、一部だけ `passed`） | 未計測（`unmeasured`） | 未実行 |

`results[p]` は `test` = その結果の `status`（無ければ nil）、`runAt` = その時刻、`fresh = false`、`testLoc` = `VLoc(rel: テストのファイル, line: 1)`、`state` = `passed` → 検証済み、`failed` → テストなし・失敗、それ以外（結果が無い・`skipped`）→ 未計測、`why` = 6.12 の画面テストの文（`成功`・`失敗`・`結果がない`）、ほか（`failure`・`hash7`・`detected`・`killer`・`mutationAt`）は nil、`mutantsTried` は 0。`at` = 最も新しい `runAt`。結果にハッシュは無いので、鮮度は言わない（時刻だけを出す）。`platforms` が空の行は 6.4 の 3（理由は (b)）。

### 6.7 API のレスポンス

`api` の部品の行は、記録の `responses`（章 01 の 6.7）、今の OpenAPI の文書、spec の除外から作る。四角はステータス 1 つに 1 つで、`default` は行にしない（章 00 の 3.2）。

API のレスポンスの鮮度は、画面の `inputs` ではなく、run の記録の `responses.openapi` の一覧だけで決める（章 00 の 8.2）。実装ファイルが変わって run が `stale` になっても、OpenAPI のファイルが記録と同じなら、その記録のレスポンスの値を使う。逆に OpenAPI のファイルだけが変わったときは、API の行だけが未計測になる（11.3 の場合 16）。

1. **使える記録**: 有効なプラットフォーム `q ∈ E` ごとに、`records[q].api == .fresh` で `responsesMeasured` が真のとき、その run の `ops` のうち `method`（大文字）がこの部品の `VERB` と同じで、`path` が同じ文字列か `normApiPath`（`Sources/Model.swift:302`）が同じものを集める（`R[q]`。ops の順）。
2. **行にするステータス** `S`:
   - すべての `R[q]` の `statuses[].status` の和集合が空でなければ、それ。空のとき（記録に操作が無い、または操作はあるが `statuses` が `[]` = 計測できなかった。章 01 の 6.7）は次へ進む。
   - そうでなければ `doc = vOpenAPIStatuses(files, p, app, VERB, path)`（下）。nil でなければそれ。
   - それも nil なら、spec の除外（この endpoint の操作についての `excludedOutcomes` のステータスのキーのうち、`by` が `"unit"` でないもの。`3 桁の数` か `[1-5]XX` の形のもの）。`by: "unit"` は、OpenAPI のステータスとして定義されていることが分からないので、ここからは行にしない。
   - 並びは数の昇順で、`4XX` のような範囲のキーは最後に文字の順。
   - 1 つにつき 1 行: `kind = .response`、`key = "r:<status>"`、`title = status`、`platforms = E`、`checks` は空、`items` は 4 つとも `na`、`specRel`・`specLine` は部品のもの、`specText` は空。
3. **プラットフォームごとの値と理由**（`results[q].state`・`results[q].why`）。`R[q]` の要素のうち、そのステータスの `statuses[]` の要素を集め、下の表（上から最初に当たる行）で値にする。要素が 2 つ以上あれば（2 つのメソッドが同じ操作に届くとき）、4 の強さで最も強いもの（片方でも対応する分岐が無ければテストなし・失敗になる）。

   | 場合 | 値 | `why` |
   |---|---|---|
   | run が `missing` | 未計測 | `記録がない` |
   | run が `unreadable` | 未計測 | `記録を読めない` |
   | `api` が `stale` | 未計測 | `OpenAPI の文書が記録と違う` |
   | `responsesMeasured` が偽 | 未計測 | `レスポンスのカバレッジが計測されていない` |
   | 使える記録に、そのステータスの要素が無い | 未計測 | `記録にこのステータスがない` |
   | `covered` | 検証済み | `対応する分岐あり` |
   | `excluded`、`by` が `"unit"` | 検証対象外 | `別のテストで検証（by: unit）` |
   | `excluded`、`by` が null（`unreachedOps`） | 検証対象外 | `spec で除外（unreachedOps）` |
   | `excluded`、ほかの `by` | 検証対象外 | `spec で除外（excludedOutcomes）` |
   | `uncovered` | テストなし・失敗 | `対応する分岐がない`。`reason`（`partial`・`default-only`・`unattributed`）があれば `対応する分岐がない（<reason>）` |
   | `unmeasured`、`reason` が `no scenario` | 未計測 | `モックにこのステータスのシナリオがない` |
   | `unmeasured`、`reason` が `no mock` | 未計測 | `モックがない` |
   | `unmeasured`、ほかの `reason` | 未計測 | `レスポンスのカバレッジが計測されていない` |
   | `not-evaluated` | 未計測 | `評価できなかった（<reason>）` |

   **spec だけで分かる除外**: 値が未計測で、spec の `excludedOutcomes` がこの endpoint の操作のそのステータスを除外している（その `q` が要素の `platforms` に入る、または `platforms` が無い）ときは、検証対象外にする。`why` は `by` が `"unit"` なら `別のテストで検証（by: unit）`、そうでなければ `spec で除外（excludedOutcomes）`。`unreachedOps` は 6 で扱う。

   `results[q]` のほかの項目: `runAt`・`hash7` は run が読めたときその記録のもの、`fresh` = `api == .fresh`、`test`・`failure`・`detected`・`killer`・`mutationAt`・`testLoc` は nil、`mutantsTried` は 0。
4. `state` = プラットフォームごとの値のうち最も強いもの。強さ: **テストなし・失敗 > 未計測 > 検証対象外 > 検証済み**。`why` は 6.12 の「行の `why`」の規則で作る。`responseOf` = プラットフォームの順、`R[q]` の順で最初の `covered` の要素の `(viewModelMethod ?? "", branch)`。無ければ nil。`excluded` = 状態が検証対象外のとき、プラットフォームの順で最初に検証対象外になった値の出どころの `(by, reason)`: 記録なら `(by ?? "unreachedOps", reason ?? "")`、spec なら `(by, vText(reason) ?? "")`。`notes` = `excluded` の `reason`（空なら nil）。ほかの状態では `excluded`・`notes` は nil。
5. `E` が空のときは行の `platforms` が空で、6.4 の 3 の (b)（検証対象外）。
6. `unreachedOps` にこの endpoint の操作があるとき（その `q` が要素の `platforms` に入る、または `platforms` が無い）: 3 で未計測になったその操作のステータスは検証対象外にし、`why` は `spec で除外（unreachedOps）`、`excluded = ("unreachedOps", vText(reason) ?? "")` を入れる。2 で行が 1 つもできなかったとき（記録も文書も無い）は、`kind = .excluded`、`key = "u:<op>"`（`<op>` はキーから `api.` を除いたもの）、`title = "api.<op>"`、同じ `excluded` の行を 1 つ作る（状態は検証対象外、`why` は `spec で除外（unreachedOps）`）。
7. 行が 1 つも無い `api` の部品の `verify` は `.unmeasured`。1 つ以上あれば `.tests(.response)`。

**`vOpenAPIStatuses(_ files: VFiles, _ p: Project, _ app: JApp, _ verb: String, _ path: String) -> [String]?`**（章 04 の 7.11 の `openapiStatuses` と同じ中身。V1 に置き、章 04 はこれを呼ぶ）:

1. 文書を探す。`files.list(under: app.apiDir + "/")` のうち `.json` のもの（rel の順）。無ければ、`p.apiHits(verb, path, app: app)`（`Sources/Model.swift:1086`。今の `resolveHint` もメインスレッドの外から呼んでいる）の最初の結果の `rel`（`.json` のときだけ）。
2. 文書ごとに `files.read(rel, limit: 32 << 20)` → `JReader.parse` → `paths` のメンバーを、`normApiPath` が `path` と同じもの、無ければ後ろが一致するもの（`apiHits` と同じ規則）で探す。その下の `verb`（小文字）の `responses` のキーを返す。キーは、3 桁の数（`^[1-5][0-9]{2}$`）はそのまま、`[1-5][Xx][Xx]` は大文字にする。`default` と、どちらの形にも合わないキー（`x-…` など）は捨てる。文書が 2 つ以上あるときは、rel の順で最初にその操作が見つかった文書の結果を返す。
3. 結果は `files.key + "|" + rel` と `files.stamp(rel)` をキーに、文書ごとに「`VERB` + 空白 + `normApiPath` → ステータスの配列」の表として持つ（4 文書まで）。
4. 文書が YAML だけ、または操作が見つからなければ nil。

### 6.8 行のない部品

`VPart.verify` を決める。`inScope(P, q)` = `q` の run が `fresh` で `scopeMeasured` が真で、`real[]` のどれかの `path` が、`P` の `extents`（6.9 の対応）のどれかの `path` と同じか、その最後の部分から拡張子を除いたものが大文字と小文字を区別せずに `P.name` か `P.name + "Impl"` と同じ。`arms(P, q)` = `q` の run が `fresh` のとき、`extents[]` のうち `P` のものの `armsTotal` の和（`P` の要素が 1 つも無い、または `armsTotal` が nil の要素があれば nil）。

| 部品 | 条件（上から最初に当てはまるもの） | `verify` |
|---|---|---|
| `screen` | 画面テストのケースが 1 つ以上 | `.tests(.screen)` |
| `screen` | 無い | `.noBranch`（レイアウトに分岐はなく、専用のテストもない） |
| `method`、契約がある | — | `.tests(.branch)` |
| `method`、契約がない | どれかの `q ∈ E` で `arms > 0` | `.none` |
| | すべての `q ∈ E` で `arms == 0` | `.noBranch` |
| | それ以外（記録が無い・古い・範囲が載っていない・分岐先が計測されていない） | `.unmeasured` |
| `useCase`・`repository`・`helper`、ケースがある | — | `.tests(.unit)` |
| `useCase`・`repository`・`helper`、ケースがない | どれかの `q ∈ E` で `arms > 0` | `.none` |
| | すべての `q ∈ E` で `inScope` が真 | `.byCallers(呼び出し元)` |
| | それ以外 | `.unmeasured` |
| `api` | 6.7 の 7 | `.tests(.response)` か `.unmeasured` |
| `appWide` | — | `.tests(.appUnit)` |

- **呼び出し元**: 契約のある `method` の部品のうち、そこから線（宣言・推定の両方。4.8 の 9 の後のもの）を順にたどってこの部品に着けるものの id（`VScreen.parts` の順）。1 つも無ければ空の配列。
- 契約のないメソッドのうち `.noBranch`・`.unmeasured` のものを 1 行に畳むのは章 03 である（モデルは 1 つずつ部品にする）。
- `E` が空のとき、契約のない `method` と、ケースのない `useCase`・`repository`・`helper` は `.unmeasured`。
- 専用のテストがなく分岐のある UseCase・Repository・ヘルパークラスは、呼び出し元のテストの範囲で実行されていても `.none`（検証なし）にする（分岐の有無を先に見る。モックの凡例の「分岐のない部品」が `byCallers` の対象である）。
- この表は、記録の `extents` に、ViewModel のメソッドと `unitContracts` の `target` のほか、spec の `dataFlow` のクラス（UseCase・Repository）と、その実行の実装ファイルで宣言された spec に無いクラスも載っている（章 01 の 6.6 の (c)。`owner.kind: "helper"`、`contracted: false`。章 06 の 11.5 の決定。13 節）ことに頼る。載っていない部品は `arms` が nil で、`.byCallers` か `.unmeasured` になる（「検証なし」にはならない）。
- `verifyLabel`: `.tests(.branch)` → `分岐テスト`、`.tests(.unit)` → `単体テスト`、`.tests(.screen)` → `画面テスト`、`.tests(.response)` → `レスポンスのカバレッジ`、`.tests(.appUnit)` → `共通処理テスト`、`.byCallers` → `呼び出し元のテストで検証`、`.none` → `検証なし`、`.noBranch` → `分岐なし`、`.unmeasured` → `未計測`。

### 6.9 仕様にない分岐・実装の範囲・ミュータント

run が `fresh` のプラットフォームだけを使う（2 の `impl[q]` だけは、下に書くとおり `stale` の run も使う）。記録の `owner`（章 01 の `VOwner`）と部品の対応:

| `owner` | 部品 |
|---|---|
| `isMethod` が真 | `id == "vm:" + owner.name` |
| `isMethod` が偽（画面の記録） | `name == owner.name` の `useCase`・`repository`・`helper`。`appWide` には結び付けない |
| `isMethod` が偽（`_app` の記録） | `name == owner.name` の `appWide` だけ |

- 画面の記録の `owner` が `appWide` の部品と同じ名前で、`useCase`・`repository`・`helper` に当たらないときは、その要素を使わない（部品も足さない）。アプリ全体の部品は自分の単体テスト（`_app` の記録）で検証され、画面のテストが通らない共通処理の分岐先を全部の画面で「仕様にない分岐」にしないため。
- `_app` の記録の `owner` で `appWide` に当たらないものは使わない（部品も足さない）。

1. **記録だけが知っている部品**: 画面の記録の `extents[]`・`unexecuted[]`・`mutants` の `owner` に対応する部品が無いとき、部品を足す（その実行の実装ファイル（`inputs.files` の `implementation`）で宣言された spec に無いクラスが、ここで部品になる。章 01 の 6.6 の (c)。app contracts spec の `target` のクラス（`ApiClient` など）は画面の記録に載らないので（章 01 の 6.6 の (d)）、画面の記録から部品にはならない）。見る順は、プラットフォームの順（`vPlatforms`）、その中は `extents` → `unexecuted.branches` → `mutantOrder` の順で、初めて出た名前の順に足す。メソッドは列 1 の最後に `id = "vm:<name>"`、クラスは列 2 の最後に `id = "helper:<name>"`（`parts` は列の順のまま保つ）。`declared = false`、`label = nil`、`specRel = VScreen.specRel`、`specLine = 0`、`contractLine = nil`、`fallback` は 4.5 と同じ、`owner` は列 1 のほかの部品と同じ。`verify` は 6.8 の「契約がない」「ケースがない」の行で決まる。足した後、4.8 の 4〜6（メソッドは 4・5、クラスは 6）をその部品について当て直し、9 をやり直す。
2. **`impl[q]`**: その部品の `extents[]` を 1 つの `VImpl` にする。`rel`・`startLine`・`endLine` は最初の要素のもの（`rel` は 2.2 の直し方。直せなければ入れない）。`armsTotal`・`armsUnexecuted` は和（nil の要素があれば nil。足し算があふれるときも nil。記録の整数は 1 つが 2^53−1 まであり、要素の数に上限は無いので、`addingReportingOverflow` で足す。6.9 の `arms(P, q)` の和も同じ）。run が `stale` のときも、要素の `path` が記録の `inputs.files` にあり、その差分（3.3 の `stale` の一覧）に無いもの、つまりそのファイル自身が変わっていない要素だけで同じように作る（spec だけを変えても実装の行を失わないため。ファイルを読み直さない）。1・3・4 は `fresh` だけのまま。
3. **`unspecified`**: その部品の `unexecuted[]` のうち `suppressedRule` が nil のものを、プラットフォームの順、記録の順で並べる。`suppressedRule` があるものは `VPart.suppressed` に入れる（`VUnspec.suppressed` = `"<rule>: <reason>"`）。記録の 1 件が 1 つで、プラットフォームをまたいでまとめない（同じ分岐でも、3 つのプラットフォームのコードは別の行で、同じとみなす手掛かりは記録に無い）。`unexecutedMeasured` が偽のプラットフォームからは何も入れない。`VUnspec` の `line`・`column` は `start`（`column` が null なら 0）、`precision` は `lineOnly` なら `"line"`、そうでなければ `"arm"`、`tags` は記録の `tags` をそのまま（章 03 は `defensive` などで表示を変える）。`suppressed` の `<rule>` は章 06 の 12.6 の 5 つ（`generated`・`compiler`・`logging`・`unreachable`・`marker`）のどれか。
4. **`mutants`**: mutation が `fresh` のプラットフォームの `mut.mutants` のうち、`owner` がその部品で `status` が `survived`・`noCoverage` のもの（`mutantOrder` の順、部品 1 つ・プラットフォーム 1 つにつき 50 件まで）。`VMutantInfo` は、`path` を `rel` に直し、`op`・`before`・`after`、`status` の生の文字列、`platform` を入れたもの。
5. **`tests[q]`**: `method` は分岐テストのファイルと `VGenScan.starts[name]`（無ければ 1）。`helper`・`appWide`（とケースを持つ UseCase・Repository）は、5.4 でケース名が見つかった最初のファイルと、その中で最も小さいテストの行（無ければ、(a) の最初のファイルの 1 行目）。`screen` は 5.5。ファイルが無いプラットフォームは入れない。

### 6.10 テスト範囲

`VPart.scope` を決める。章 03 は `measured` が真のとき `real` をそのまま使い、偽のときは線から範囲を決める（章 03 の 5.6）。

| 部品 | `measured` | `real` | `mocked` |
|---|---|---|---|
| 契約のある `method` で、すべての `q ∈ E` の run が `fresh` かつ `scopeMeasured` | 真 | 自分と、自分から線をたどって着く列 2・3 の部品のうち、すべての `q ∈ E` で `inScope` が真のもの（`parts` の順） | 下の「記録から」 |
| 契約のある `method`（上以外） | 偽 | 自分だけ | 下の「spec から」 |
| `screen` | 偽 | 自分だけ | 「spec から」を、すべてのメソッドの `calls` について |
| それ以外 | 偽 | 自分だけ | 空 |

- **記録から**: `fresh` な run の `mocked[]` を `op` でまとめ（`scenarios` は和集合）、`op` がこの部品の `calls` にあるものだけ。`apiPart` = `method`・`path` が同じ `api` の部品の id。
- **spec から**: この部品の `calls` の操作ごとに `VMock(op, VERB, path, apiPart, scenarios: [])`。
- `E` が空の画面では「すべての `q ∈ E`」を偽とみなす（`measured` は偽、`real` は自分だけ）。
- `appStatuses`: `mocked` が空でないとき、app contracts spec の `apiOutcomeRules[].statuses[]` の和集合を昇順に。空なら空。

### 6.11 集計

モデルは数を項目として持たず、次の関数で数える（章 03 の 5.2 と同じ数え方）。

```swift
struct VCounts { var byState = [Int](repeating: 0, count: 6)   // VState.rawValue で引く
                 var total: Int { byState.reduce(0, +) } }
extension VPart   { func counts() -> VCounts }   // rows の state を 1 つずつ数え、unspecified の件数を .unspecified に足す。alsos・elsewhere・suppressed は数えない
extension VScreen { func counts() -> VCounts     // すべての部品（アプリ全体の帯を含む）の counts の和
                    var noneCount: Int { parts.filter { if case .none = $0.verify { return true }; return false }.count } }
```

見出しの数の意味:

| 表示 | 意味 |
|---|---|
| `部品 10` | `parts.count`。畳まれるメソッド、記録だけが知っている部品、アプリ全体の帯の部品も 1 つずつ数える |
| `うち検証なし 1` | `noneCount`。専用のテストがなく、記録の上で分岐が 1 つ以上ある部品 |
| `分岐・ケース・レスポンス 33 件` | `counts().total`。分岐の行（`note`・除外の行を含む）、単体テストと画面テストのケース、API のレスポンス、仕様にない分岐の和 |
| 状態ごとの数 | `counts().byState`。`alsoStatuses` の写しは親の行に含まれ、別には数えない |

検証対象外に数えるもの（章 00 の 3.3。`verify status` も同じ）: `note` だけの行、`excludedOutcomes` のうち `by` が `"unit"` でないもの、`unreachedOps`（API の行）、記録・spec で除外された API のレスポンス、`platforms` が空の行（6.4 の 3 の (a)・(b)）。数えないもの: `excludedOutcomes` のうち `by: "unit"`（`elsewhere`）、抑制された仕様にない分岐（`suppressed`）、`alsoStatuses` の写し。

アプリ全体の帯の部品は、同じアプリのどの画面にも同じものが出て、どの画面の数にも入る。仕様にない分岐はプラットフォームごとの記録の 1 件を 1 つと数えるので、同じ分岐が 3 つのプラットフォームで実行されていなければ 3 と数える。

### 6.12 理由の文

`VRowResult.why`（プラットフォーム 1 つ）と `VRow.why`（行）に入れる文。状態を決めた項目の理由を使う。

| 理由コード | 文 |
|---|---|
| （検証済み） | `4 項目すべて OK` |
| `noFile` | `生成済みテストのファイルがない` |
| `noTest` | `テストのファイルにこの行のテストがない` |
| `ambiguous` | `生成済みテストのファイルを決められない` |
| `unreadable` | `テストのファイルを読めない` |
| `noUnitFile` | `単体テストのファイルが見つからない` |
| `failed` | `最新の実行で失敗` |
| `noResult` | `最新の実行にこのテストの結果がない` |
| `runFailed` | `最新の実行でテストが 1 件も実行されていない` |
| `skipped` | `最新の実行でスキップされた` |
| `notInRecord` | `記録にこの行がない` |
| `noRecord` | `記録がない` |
| `badRecord` | `記録を読めない` |
| `stale` | `入力ファイルのハッシュが記録と違う` |
| `noMutation` | `ミューテーションテストの記録がない` |
| `mutationStale` | `ミューテーションテストの記録のハッシュが違う` |
| `notDetected` | `バグを入れてもテストが失敗しない` |
| `incomplete` | `未実行（ミューテーションテストが途中で打ち切られた）` |
| `undecided` | `未実行` |
| `notApplicable` | `適用できるミューテーションがない` |

- プラットフォーム 1 つの `why`: 6.3 の順の 1 に当たれば、テストの理由（`ng` のとき）、無ければ最新の理由。2 は `notDetected`。3 は `4 項目すべて OK`。4 は、テスト・最新・検出の順で最初に `ok` でない項目の理由。
- 行の `why`: 行の `state` と同じ状態を持つ（プラットフォーム、テスト）の `why` を、プラットフォームの順、行そのもの・`alsos` の順に集める。文がすべて同じで、行の `platforms` のすべてがその状態なら、その文。そうでなければ `<プラットフォームの名前>: <文>` を ` / ` でつなぐ（写しのものは `<プラットフォームの名前>（<status>）: <文>`）。同じ組は 1 度だけ。
- 行の種類で決まるもの: `note` は `note だけの行`、`excluded`（`rows` の除外）は `spec で除外（excludedOutcomes）`、`elsewhere` の行は `別のテストで検証（by: unit）`、`unreachedOps` の行は `spec で除外（unreachedOps）`、6.4 の 2 は `分岐として読めない行`、6.4 の 3 は (a) `このアプリにないプラットフォーム向け`・(b) `この画面の対象外のプラットフォーム向け`。画面テストのプラットフォームごとの `why` は `成功`・`失敗`・`結果がない`（行の `why` は上の規則で集める）。レスポンスのプラットフォームごとの `why` は 6.7 の 3 の表。
- 文言はモックと章 00 の 3 節の語に合わせてある。`未実行` は検出が `unknown` のとき（章 00 の 3.3）で、打ち切りのときだけ理由をかっこで添える。

## 7. 変更のタグ

`load`・`build` に変更を渡すと、その変更の「後」のツリーで作り、部品と行に `tag`（`.changed`・`.new`）を付け、`changeLabel` を入れる。何が変わったかを決めるのは章 04 の差分（`VSpecDiff`・`VTouch`）で、モデルはその答えを入れるだけにする（差分の規則を 2 か所に書かない）。V1 が V3 の型に頼らないよう、モデルが読むものをプロトコルにする。

```swift
protocol VChangeRef {
    var id: String { get }                              // キャッシュのキーに入れる
    var label: String { get }                           // VScreen.changeLabel
    func files(_ p: Project) -> VFiles                  // 変更の「後」のツリー。メインスレッドで呼ぶ
    func tags(_ s: VScreen) -> (tags: [String: VTag], failure: String?)
                                                        // 部品は VPart.id、行は VPart.id + "\u{1F}" + VRow.key をキーにする。
                                                        // failure: タグを調べる git が失敗した時の文（gitFailWhat の形。8.4.1）
}
```

- 章 04 の `VChange` は、`extension VChange: VChangeRef` としてこれを満たす（`files` は章 04 の 7.1 の 2 の `after`、`tags` は章 04 の 7.5〜7.7 の結果から作る）。章 03 が `VStore.load` に渡す変更は `VChangeRef?` の型で受け取る（章 00 の 8.1 の I16。`VChange` もそのまま渡せる）。
- このプロトコルを満たす型は 2 つ:
  - V3 が入るまでは、シナリオ専用の `VScenarioChange`（章 09 の 3.4。設定 `VERIFY.tags` からタグを出し、`files` は見ているツリー）だけ。通常の起動ではタグは出ない。
  - V3 の後は章 04 の `VChange`。spec から開いた構成図には、そのチェックアウトの「未コミットの変更」が渡る（無ければ nil で、タグは出ない。章 00 の 8.1 の I14）。変更のレビューの「構成図での位置を表示」から開いたときは、その変更が渡る。どの変更を渡すかは章 03・04 が決め、モデルは渡されたものを使うだけである。
- `tags` は作る手順の最後（8.3 の 7）に、`VStore.queue` の上で 1 度だけ呼ぶ。返ってきた `tags` の辞書にある id の部品・行の `tag` に入れる（`alsos` は親の行のタグと同じにする）。辞書に無いものは nil。`failure` があれば `failNotes` に足す（8.4.1 の 1。タグが欠けているかもしれないモデルになる）。**`tags` の中から 1.2 の `build`・`run`・`mutation`・`recordFiles` を呼んではならない**（`VStore.queue.sync` がデッドロックする）。
- `change` が nil のとき、タグはすべて nil、`changeLabel` は nil。

## 8. スレッド・キャッシュ・鮮度

### 8.1 どこで動くか

| 仕事 | スレッド |
|---|---|
| `load`・`isStale` の呼び出し、モデルのキャッシュ（8.2）の読み書き、`VDiskFiles` の作成、`done` | メイン |
| spec の読み込みとマージ、`locate` の git、記録の読み込み、sha256、テストのファイルの走査、結果のフォルダの読み込み、判定、`isStale` の stat | `VStore.queue`（直列） |

`VStore.queue` の上だけで触るもの: `records`（2.3）、`hashes`（2.4）、走査の結果（5.6）、`VResultShelf`、`VLocated`、4.1 の 6 の一覧、6.7 の表。ロックを掛けずに済ませるため、これらをメインスレッドから読まない。2.6 の `vDateText` も書式ごとの `DateFormatter` をロックで守られていない辞書に覚えるので、メインスレッドだけから呼ぶ（日時の表示は章 03・04 がメインスレッドで行う。モデルは `Date` のまま持つ）。検証のコードは `fmt`（`Sources/Base.swift:22`）を使わない。

### 8.2 モデルのキャッシュと世代番号

メインスレッドだけが触る。

```swift
static var models: [String: VScreen] = [:]        // キー = cacheKey
static var modelOrder: [String] = []              // 使った順。4 個まで
static var gens: [String: Int] = [:]              // キーごとの世代番号
static var waiting: [String: [(VScreen?) -> Void]] = [:]   // 作っている最中のキーと、待っている done
```

`load` の手順:

1. `files` を決める。`change` があれば `change.files(p)`、無ければ `VDiskFiles(p)`（nil なら `done(nil)` で終わり。プロジェクトの読み込み前）。
2. `cacheKey = p.id + "|" + app.dir + "|" + screen + "|" + (change?.id ?? "") + "|" + files.key`（`screen` は渡された値）。
3. `models[cacheKey]` があれば `modelOrder` の最後に移して `done` を呼び、終わり。（そのモデルが古いかは、ここでは確かめない。確かめるのは `isStale`（8.4）で、検証ページでは章 03 の `verifyTick` が呼ぶ。モデルを画面に出さない「部品が無い」ページは、ページを作ったモデルを自分で持ち、`verifyTick` のたびに、そのキーで `models` にあるモデル（無ければページを作ったモデル）について `isStale` を呼ぶ。章 03 の 2.6）
4. `waiting[cacheKey]` があれば `done` を足して終わり（同じ画面を 2 重に作らない）。
5. `waiting[cacheKey] = [done]`、`gens[cacheKey, default: 0] += 1`、`gen = gens[cacheKey]`。`VStore.queue.async` で 8.3 を行う。
6. 終わったらメインスレッドで: まず 8.4.1 の 3 のとおり、そのキーの待ちを入れ直すか、消す（世代が合っていてもいなくても。git が失敗していれば n を 1 増やして待ちが終わる時刻を入れ直し、失敗が無ければ、モデルができていてもいなくても、そのキーの待ちを消す）。次に、`gens[cacheKey] == gen` で結果が nil でなく、git の失敗が無ければ `models` に入れる（5 個目が入るときは `modelOrder` の先頭を捨てる）。世代が進んでいたら（作っている間に `isStale` が古いと言った）入れない。どちらの場合も、`waiting[cacheKey]` の `done` をすべて呼んで消す（呼び出した側が自分の世代番号で古い結果を捨てる。章 03 の 2.6）。

### 8.3 作る手順

`VStore.queue` の上で行う（`build` は `VStore.queue.sync` で同じ手順を呼び、`cacheKey` を空にして返す）。

1. 画面を決める（4.1）。nil ならここで nil を返す。
2. spec を読んでマージする（4.2・4.3）。有効なプラットフォームを決める（4.4）。
3. 部品・行・線を作る（4.5〜4.8、5.5 の画面テストのケース）。
4. 置き場所を決め（2.2）、プラットフォームごとに run・mutation を読み（2.3）、入力を照合する（2.4）。`_app` の記録も同じ。
5. テストのファイルを探して走査する（5.2〜5.4）。画面テストの結果を読む（2.5）。
6. 判定する（6 節）。記録だけが知っている部品を足し、線を仕上げる（6.9 の 1、4.8 の 9）。
7. `change` があれば `change.tags` でタグを入れる（7 節）。
8. `deps`（8.4）と `work` を入れ、`relieve()`（`Sources/Base.swift:39`）を呼んで返す。

### 8.4 鮮度の見直し

`VScreen.deps` は、作るときに stat したファイルの絶対パスと、そのときの stamp（無かったものは nil）である。ツリーの中のものは、`files.stampAt(rel)` の `path` が nil でない時だけ入れる。`VDiskFiles` は常に `top + "/" + rel`。`VTree` は `locate` の答えで決める: ディスクから読むもの（章 04 の 3.3 の 1・2）は `top + "/" + rel`、リンクされた worktree のファイル（3.3 の 3 の取り出されたサブモジュールと、4）は `d + "/" + p`。コミットから読むもの、サブモジュールのコミットのツリーから読むもの、答えが無いものは `path` が nil で、入れない。stamp は `fileStamp` を `"<sec>.<nsec>.<size>"` にしたもの。入れるもの:

- ツリーの中: 読んだ spec（親・sub・app contracts spec）とその texts.yaml、`jui.config.json`、レイアウトのファイル、`vOpenAPIStatuses` が読んだ OpenAPI の文書、web の `package.json`、見つけた分岐テストのファイル、読んだ単体テストのファイル、読んだ画面テストのファイル、照合した入力ファイル（記録の `inputs.files` と `openapi` のうち、2.2 で `rel` に直せたもの）、5.6 の `untrackedDirs`（`VDiskFiles` から作ったモデルと、`cacheKey` が空でないモデルのうち、一覧にディスクから読む部分がある `VTree`（1.5）から作ったもの。後者は、`d` が開いているチェックアウトでなければ、`repo + "/"` で始まらないものだけ）。
- ツリーの外: 記録のファイル（`<recordScreen>.<q>.run.json`・`.mutation.json` と `_app` の同じ 2 つを、3 つのプラットフォームすべてについて）、結果のフォルダ（`resultsBase/<platform>`、`resultsBase/android/` の直下の各フォルダ、2.5 で読んだフォルダ。Android の結果は `resultsBase/android/<端末>/<appId>` の 2 段なので、すでにある `<端末>` のフォルダの下に `<appId>` が後からできても `resultsBase/android` の stamp は変わらない）。
- 探して無かったものも stamp nil で入れる（後から置かれたことが分かる）: 記録のファイル、レイアウトのファイル、texts.yaml、sub spec（4.1 の 4 の 1 つ目の候補）、結果のフォルダ。生成済みテスト・単体テスト・画面テストのファイルが後から置かれたことは `listSig` と `untrackedDirs` で拾う。
- 同じものは 1 度だけ。全体で 6,000 個まで（超えた分は入れない。数えるのは入れたものだけ）。

作業ツリー（`.workdir(d)`）の `VTree` から作ったモデルは、`deps` のほかに次の 2 つを持つ。どちらも、作り始めに（8.3 の 1 より前、最初の読み取りより前に）調べる。git は使わない。

- `subGits`: `repo` が空で、`d` が開いているチェックアウトでない時、`submodules` のすべての s について、`d + "/" + s + "/.git"` があるかどうか（章 04 の 3.3 の 3 の条件）。
- `gitFiles`（`cacheKey` が空でないモデルだけ）: `d + "/.git"` がフォルダなら、その下の `index` と `logs/HEAD` の stamp。フォルダでなければ、`d + "/.git"` の stamp と、その中身が `gitdir: <パス>` の時は `<パス>`（相対なら `d` から）の下の `index` と `logs/HEAD` の stamp。無いものは nil で覚える。

`subGits` は、サブモジュールのファイルをディスクから読むかコミットのツリーから読むかが変わることを見る。`index` は、リンクされた worktree の一覧（G17）と、ステージされたファイルのタグが変わることを見る。`logs/HEAD` は、HEAD が動いたこと（コミット、reset、checkout など）を見る。タグを比べる相手と、取り出されていないサブモジュールの gitlink が変わるためである。リンクされた worktree とサブモジュールのチェックアウトの構成図は、その index が書き直されるたびに 1 回作り直す（`git add` のほか、ほかの道具の `git status` が index の stat の情報を書き直した時も入る）。中身が同じなら、表示は変わらない。`logs/HEAD` に出ない HEAD の動き（reflog を切っている時、refs の置き方が reftable の時、ほかの worktree からそのブランチを動かした時）は拾わない。その時は、ほかの変化があるまで前のモデルのままである（今回は扱わない）。開いているチェックアウトの追跡ファイルの表（`Project.table`）は、`Project.top + "/.git/index"` の更新時刻が、覚えている値（`indexMTime`）と違う時だけ読み直す。開いているのがリンクされた worktree やサブモジュールの時（`.git` がファイル）と、サブモジュールの index だけが変わった時は読み直さないので、`gitFiles` でモデルを作り直しても、一覧は古いままのことがある（今回は扱わない）。開いているチェックアウトの `VTree` が、名前の索引（`nameIndex`）を、モデルを作るたびに作り直すのも今のままである（今回は扱わない）。

`isStale(s)` の手順:

（`isStale` はツリーに聞かない。`deps` の絶対パスを stat し、`subGits` の有無と `gitFiles` の stat を見るだけで、git を起こさない。コミットから読んだファイルは `deps` に無いので、そのコミットに無くて手元にあるファイルで「古い」になることも無い。）

1. メインスレッドで一覧の署名を比べる。
   - `s.files` が nil（見ているツリー）: `VDiskFiles(s.project)`（nil なら古い）。その `listSig` が `s.listSig` と違えば古い（追跡ファイルの一覧か `??` の一覧が変わった。新しいテストのファイルが置かれた場合の多くがここに入り、すでに未追跡のフォルダの中に置かれた場合は 2 の `untrackedDirs` の stamp で拾う）。
   - `s.files` があり、`cacheKey` が空でないモデルで、`s.listSig != s.filesKey`（一覧にディスクから読む部分がある。1.5）: `vListSig(s.filesKey, VDiskFiles(s.project))` が `s.listSig` と違えば古い（`VDiskFiles(s.project)` が nil の時は `s.filesKey + "|-"` と比べる）。ツリーは作り直さない。
   - それ以外（`cacheKey` が空のモデル、一覧にディスクから読む部分が無いツリー）: 一覧の署名は比べない。
2. そうでなければ `VStore.queue.async(qos: .utility)` で、`deps` の stamp、`subGits` の有無、`gitFiles` の stamp の順に、今の値と比べる。1 つでも違えば古い。`gitFiles` は、`gitFailure` が無いモデルだけ比べる（git が失敗したときに作ったモデルは、そのキーの待ちが受け持つ。4）。`cacheKey` が空のモデルは `gitFiles` を持たない。
3. メインスレッドで: 古ければ `models` から `s` と同じインスタンスの項目を消し、そのキーの `gens` を 1 増やす。`done(古いか)`。

4. 2・3 で古くなかったモデルでも、git が失敗したときに作ったもの（`gitFailure` があり、`cacheKey` が空でないもの。8.4.1。`cacheKey` が空のモデルはレビューの `VStore.build` のもので、この枝に入らない）は、`retryDue(cacheKey)`（そのキーの待ちが終わっている、そのキーの待ちが無い、または `models[cacheKey]` にモデルがある。`models` に入るのは、git の失敗なしで作ったモデルだけ）なら古い。この枝では `forget` を呼ばない（`models` に入っていないので、`gens` を進めると作っている途中のモデルを捨てるだけになる）。待ちが終わる前は、ふつうの確かめ（1・2）だけで決まる。一覧の署名・`deps`・`subGits` が変われば、待ちが終わる前でも、すぐ古いになる。git が失敗したときに作ったモデルは `gitFiles` を比べない（2）。

コミットから来たものと、サブモジュールのコミットのツリーから読んだものは `deps` に入れない。コミットの中のファイルは変わらない。リンクされた worktree でサブモジュールが取り出されていない時に変わりうるのは、取り出されること（`subGits`）、HEAD が動くこと（`gitFiles`）、失敗した問い合わせが今度は答えること（8.4.1 の待ち）の 3 つで、どれも `isStale` を呼ぶたびに git に聞くことはしない。git が失敗したときに作ったモデルは `gitFiles` を比べない（そのキーの待ちが受け持つ）。`isStale` は、どのツリーのモデルでも git を起こさない。モデルを作れなかったページの読み直し（章 03 の 2.6）は `isStale` を通らないので、この「git を起こさない」には入らない。

#### 8.4.1 git が失敗したときに作ったモデル

変更のツリー（`VTree`）から作っている間や、記録の置き場所・変更のタグを調べる間に git が失敗すると（時間切れ、起動できない、出力が大きすぎる、0 以外の終了コード（読めないオブジェクトなど）。読み取りごとの例外は 9 と 10）、空の一覧や nil が返るので、モデルは黙って「テストのファイルが無い」「記録が無い」などになる。図がうそを言わないように、次のとおりにする。

1. 数える: `VBuild.make` の前後で、失敗の数 `failureCount` を比べる。中身は、ツリーのキャッシュ（`VTreeCache`）の `totalFailures`（サブモジュールのツリーのキャッシュ `subTrees` を、たどった先まで足したもの）と、ツリーの外の git の失敗（`failNotes`: 記録の置き場所 `located` の rev-parse、変更のタグ `vChangeTags` の rev-parse・diff・その 2 つのツリー）の合計。増えていれば、`VBuild.gitFailure` と `VScreen.gitFailure` に最初の失敗の文（`gitFailWhat` の形。`ls-tree、時間切れ` など。ツリーのもの、無ければサブモジュールのツリーのもの、無ければ `failNotes` の先頭）を入れる。`VScreen.gitFailureLong` には同じ失敗を文の形で入れる（ツリーの `anyFailureLong`、無ければ `git からの読み取りに失敗しました（<gitFailure>）`。レビューの `.failed` の文）。モデルができなかった（nil）ときも数える。
2. 入れない: `load` は、git が失敗したときに作ったモデルを `models` に入れない（呼び手には渡し、画面に出す）。タブを閉じて開き直すと、待ちが終わる前でも、すぐ作り直す（人の手での読み直し。残っているタブを選び直しても読み直さない）。同じキーのタブを新しく作る操作（先頭に注意の出ている構成図から部品のページを開く、戻る・進むで閉じたページを開き直す、など）も同じで、待ちが終わる前でも、すぐ作り直す（`load` は `retryDue` を見ない）。これらも、失敗すれば 3 の n に数え、同じキーのほかのタブの待ちも延びる。
3. 待つ: `VStore.retries[cacheKey]` に (n, 待ちが終わる時刻, 最初の失敗の文) を持つ（16 キーまで。古い順に捨てる。レビューの失敗したタブの待ちも、キー `"review"`＋U+001F＋`rkey` で同じ表に入る。8）。作った結果がメインスレッドに届いた時、世代が合っていてもいなくても: git が失敗していれば n を 1 増やし、待ちが終わる時刻を「届いた時刻 + min(30 × 2^(n−1), 600) 秒」（30・60・120・240・480・600・600…）にする。失敗が無ければ、モデルができていてもいなくても、そのキーの待ちを消す。それを作るよう頼んだ時刻（`load` が作り始める時の、メインスレッドの `now()`）が、前の待ちが終わる時刻から 600 秒以上後なら、n を 1 から数え直す（ずっと前の失敗で次の待ちを延ばさない）。失敗が届いた時刻では測らない（git が固まって、作るのに長くかかる時に、続けて失敗していても毎回 1 に戻らないように）。待ちはモデルではなくキーに持つので、作り直しの途中に届いた `isStale` の答えが、新しい待ちを飛ばして、もう一度作らせることはない。時刻（頼んだ時刻、届いた時刻、待ちが終わる時刻）は、どれも `VStore.now()` の値（秒の `Double`）である。`now()` は、`clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)` を秒に直した値に、試験だけが変える `clockSkew`（ふだんは 0）を足したもの。この時計はスリープの間も進む。システムの日付と時刻を合わせ直しても、その分だけ進んだり戻ったりしない。システムの日付と時刻（`Date`）は使わない（戻すと戻した分だけ待ちが延び、進めるとすぐ読み直してしまう）。スリープの間に待ちが終わっていれば、起きた後の最初の `verifyTick` で読み直し、その時に頼んだ時刻が、待ちが終わる時刻から 600 秒以上後なら、n は 1 から数え直す。`retries` はメモリの中だけに持ち、アプリを終えると消える。
4. 見直す: 8.4 の 4。表示中のページは、待ちが終わった後の最初の `verifyTick` で読み直す（答えが届いた時、そのタブがまだ同じ `VScreen` を出している時だけ）。git がずっと失敗する状態でも、git を起こす間隔は倍々に延びる。
5. モデルができない時（画面の spec そのものを git で読めない）: ページは spec のせいにせず git の失敗を言い（章 03 の 8.3 の下の文）、そのページ（`VerifyPage.retryKey`）は `verifyTick` で `retryDue` が真になるまで読み直さない。git が失敗したときに作ったモデルに、その部品が無い（partGone）時も同じ。git が原因でない `.failed` のうち、モデルを作れなかったもの（`retryKey` も `goneFrom` も無い）は、今までどおり `verifyTick` のたびに読み直す。git の失敗なしで作ったモデルにその部品が無いもの（`goneFrom`）は、`verifyTick` のたびには読み直さず、章 03 の 2.6 の「作れなかったページ・部品がなくなったページ」の 2 のとおり `isStale` を聞いて決める（待ちは持たない）。
6. 覚えない: プロセス全体で持つキャッシュのうち、`genScans`・`uiScans`・`openapiTables` は、読み取りの前後で失敗の数が増えたときは覚えない。`locatedCache` は、`locateEx` が失敗を返した時（`GitOut.status` が負）は覚えない。どちらも、次にモデルを作る時に聞き直す。`unitScans` は、読めなかったものをもともと覚えない。名前の索引（`nameIndex`）を残す条件は、一覧の `failureCount` が増えたときに残さないこと（11 3）。`vBlobSha` の答えは、その呼び出しが確かめた時に値ごと手元（`mine`）に取り、返す表は手元だけから作る（共有の表が途中で空にされても、答えが欠けない）。
7. 出す: 章 03 の 8.3 の先頭の注意。部品のページには注意を出さない（8.3 は構成図だけ）。
8. レビューのページ（章 04）が `VStore.build` で作るモデルは `gitFailure` を持つが、`cacheKey` が空なので、そのモデルは `models` にも `retries` にも入らず、`isStale` の 4 の枝にも入らない（ページ全体が失敗した時の待ちは、下のとおり、タブのキーで `retries` に持つ）。レビューは、両方のツリーとその下のサブモジュールのツリーのどれかで git が失敗したとき、または作ったモデルのどれかが `gitFailureLong` を持つとき（記録の置き場所の rev-parse の時間切れなど）、ページ全体を `.failed`（その文）にする。記録を読む `VStore.run`・`mutation`・`recordFiles` も置き場所の失敗を返し、画面のモデルを 1 つも作らない変更（画面に結び付かないファイルだけの変更）でも、同じ文で `.failed` にする。失敗したタブは、3 と同じ待ち（待ち時間は 30・60・120・240・480・600 秒、時計は `now()`、600 秒での数え直しも同じ）を、キー `"review"`＋U+001F＋`rkey(プロジェクトの id, 変更の id)` に持つ（`cacheKey` には U+001F が無いので重ならない。検証ページのキーと同じ `retries` に入り、16 キーまで。あふれて落ちたキーのタブは、次の U4 で作り直す）。組み立ての結果がメインスレッドに届いた時、世代が合っていてもいなくても、`.failed` なら n を 1 増やしてそのタブのキーの待ちを入れ直し、ほかの結果（`.ready`・`.gone`・`.noCommit`）なら消す。頼んだ時刻は、`openReview` が組み立てを始める時の、メインスレッドの `now()`。表示中の失敗したタブは、待ちが終わった後の最初の U4（章 04 の 10.1）で作り直す。待ちが終わる前の U4 は、そのタブのためには git を起こさない（U4 の一覧の読み直しは今のまま）。一覧から同じ変更をもう一度開いた時と、タブを閉じて開き直した時と、戻る・進む（`[` `]`、マウスのボタン 5）で、開いている失敗したタブへ戻った時は、待ちが終わる前でも、すぐ作り直す（人の手での読み直し。失敗すれば n に数える）。失敗したタブは、一覧で変更が動いても待ちを縮めない（一覧が作り直しの要るものにするのは、組み立て済みのページだけ）。失敗したタブの変更が一覧から消えても、タブが持つ変更（`CodeDoc.reviewChange`）で確かめ直す（章 04 の 8.1・10.1）。記録の置き場所の rev-parse を聞く回数は、次のとおり。モデルを 1 つ作る間は 1 度だけ（`loadRecords` の 1 回。失敗した時は、そのモデルの残りの読み取りは nil を使う）。レビューのページを 1 回組み立てる間も、失敗する rev-parse は 1 回までにする。画面のモデルは、最初のモデルが失敗したら、次の画面に進む前にやめる（章 04 の 7.1 の合間の確かめ）。レビューが自分で記録を読む所のうち `runRecord` と `indexRecords` は、置き場所の失敗を 1 度受け取ったら（`recordFailure` が nil でない）、その組み立ての間は `VStore.run`・`recordFiles` を呼ばない（`runRecord` は nil を返し、`indexRecords` は何もせずに戻る。アプリごとの繰り返しの途中でも、次のアプリを読まない）。ページはどのみち `.failed` になるので、出るものは変わらない。`recordFailure` はその組み立ての間だけ持ち、`VStore` には覚えない（6）。待ちが終わった後の組み立ては、もう一度 1 回だけ聞く。`mutationRecord` は変えていない（`VStore.mutation` に `failed:` を渡すのは今のまま）。`mutation` を読むのは、新しい記録のあるモデルを持つ画面だけで、その時は置き場所がもう分かっているので、この失敗は届かない（試験は無い）。この失敗が記録の読み取りから届くのは、画面のモデルを 1 つも作らない組み立てだけである（モデルを作れば、その `loadRecords` が先に聞く）。`recordFiles` は、どの画面の候補にもならない実装ファイルの索引を引く時。`run` は、触れた画面がどれもモデルを持たず（spec を読めない、spec が無い）、プラットフォームの決まる実装ファイルに、その候補でない画面がある時。直していない所: 同じアプリにモデルのできた画面が無く、アプリ全体の spec（`_app`）の画面が 2 つ以上ある変更では、`_app` の画面ごとにモデルを作るので、失敗する rev-parse もその数だけ起きる（`readSpecs` の `_app` の繰り返しは合間の確かめをしていない。試験も無い）。アプリが 2 つ以上の時に `indexRecords` が次のアプリを読まないことにも、試験は無い（fixture のアプリは 1 つ）。REVIEW の試験（章 04 の 13.5）: `gitfail`（画面 1 つ）と `gitfail-two`（spec の変わった画面が 2 つ）は、`rev-parse --git-common-dir` の数が 1 であることを比べる（画面の間でやめなければ 2）。`gitfail-run`（2 画面とも spec を読めず、実装ファイルが 2 つ）も 1 であることを比べる（この確かめが無ければ 4）。`gitfail-noscreen` は `.failed` になることを比べる。4 つとも、失敗のもとを外し、時計（`clockSkew`）をそのタブの待ちが終わる 1 秒後へ進めて `reviewTick` を 1 回呼ぶと、ページができ、置き場所を 1 回聞き直すこと（失敗した答えを覚えていない）も比べる。
9. 変更のタグ（`vChangeTags`）と作業ツリーの HEAD（`VTree.workHead`）の `rev-parse --verify -q HEAD^{commit}`: 終了コード 1、または 0 で何も出ない（まだコミットが無い）と、0 で 40 文字でない値（SHA-256 のリポジトリ）は答えとして扱い、タグなし・失敗なしにする。`vChangeTags` の中の `diff -U0`（G13・G20）が時間切れ・起動できない・0 以外の終了コードで終わった時は、そのファイルを丸ごと変わったものにした上で失敗に数える（タグが欠けているかもしれないので）。出力が大きすぎる（−3）時は、丸ごと変わったものにするだけで失敗に数えない（読み直しても直らない答えなので）。
10. 今回は扱わないもの: `cat-file` が「missing」と答えた blob は、失敗に数えない（章 04 の G15 の扱いのまま。部分クローンでの影響は分けて考える）。記録の置き場所の rev-parse は、終了コード（リポジトリの外では 128）を答えとして扱い、時間切れ・起動できない・出力が大きすぎる時だけを失敗に数える。git がシグナルで終わった時（終了コード 128+n）も答えとして扱い、覚える（今は直さない）。リンクされた worktree で、HEAD・gitlink・サブモジュールのツリーの問い合わせが失敗した時、`isStale` は聞き直さない（8.4）。3 の待ちが終わった後の作り直しが聞き直す。git が時間切れを続ける間、モデルを 1 つ作る間に、ファイルの数だけ時間切れを待つことがあるのは今のまま（今回は扱わない）。コミットの無いリポジトリの未コミットの変更は、構成図では答えとして扱うが、レビューのページは作らない（章 04 の 7.1 の 1。「まだコミットがありません」の文を出して、タブを閉じる）。出力が大きすぎる（−3）は読み直しても直らないが、タグの `diff -U0` のほかは分けていない。`gitRead` の締め切りと、レビューの 30 秒は、システムの日付と時刻（`Date`）で測ったままである。`gitRead` が待つのは `poll` に渡した残りのミリ秒なので、何も出さずに固まった git は、日付を動かしても決めた時間で止まる。出力を続けている git だけ、戻した分だけ締め切りが延び、進めた時は次に出力が届いた所で時間切れになる。レビューの 30 秒は、戻した分だけ延び、進めると次の確かめで時間切れの `blockers` になる。

シナリオ `VMODEL` の `retry`（最初の待ち時間の秒。`retry` だけを入れて `retrycheck` を入れなければ、最初の待ち時間だけが変わる）、`retrycheck=1`（2 回目から、待ちが終わる前と、時計を進めて待ちが終わった後の 2 回 `isStale` を呼び `VSTALE … when=before|after` を出す。モデルが無い画面は `retryDue` を同じに 2 回聞き `VRETRYDUE … when= due=` を出す。進めた時計は確かめの後に戻す。各回 `VINCOMPLETE screen= model= failed= kept= n= wait= records= tags=` と先頭のお知らせ `VNOTICE` を出す）、`change=commit`（HEAD の親から HEAD までの変更として、HEAD のコミットのツリーから作る）、`gitfail`（`"<回>|<git の語>|<引数か入力に含まれる文>|timeout・big・nostart か終了コード"`。その回だけ、合う git の呼び出しを `gitRead` が失敗として返す。シナリオの外では働かない）、`race=<回>`（その回、作り直しの途中に `isStale` を 2 回聞き、古いと言えば `load` して `VRACE screen= builds= n= wait=` を出す。`wait=` は、シナリオ自身の `load` の答えが届いた時刻から測る（その答えは、待ちを書いたのと同じ処理の中で届く。残りの 2 つの答えを待つ時間は入らない））、`waits=1`（`VWAITS waits= keys= first= last= mono=`。`mono` は、`now()` から `clockSkew` を引いた値が `CLOCK_MONOTONIC_RAW` の値と 5 秒以内で同じなら 1。1 を期待する）、`change=sub:<フォルダ>`（そのサブモジュールの HEAD の親から HEAD まで。外のファイルはディスクから）・`change=work:<パス>`（そのチェックアウトの未コミットの変更。`work:.` は開いているチェックアウト）・`change=subwork:<フォルダ>`（そのサブモジュールの開いているチェックアウトの未コミットの変更）、`gitcalls=1`（2 回目の `isStale` の間の git の呼び出しの数と、聞かれた前の回のモデルが git が失敗したときに作ったものか `VGITCALLS screen= n= failed=`。数え始める前に、変更の一覧を読んでいる途中でないこと（`p.changesBusy` が偽）を待つ。0.1 秒ごとに見て、30 秒たっても終わらなければ `VMODEL timeout list` を出し、その画面のその回は `isStale` を聞かずに進む（`VSTALE`・`VGITCALLS` は出ない）。数えるのは `gitRead` の呼び出しだけ（`git()`・`runProc` で起こす git は数えない。構成図とレビューのモデルは `gitRead` だけを使う）。n が 0 でない時は、行の終わりに ` by=<語=回数 …>` を付ける）、`keyless=1`（`VStore.load` の代わりに `VStore.build(p, app:, screen:, files:, change: nil)` で、`cacheKey` が空のモデルを作る。レビューと同じ呼び方）、`subfail=1`（サブモジュールのツリーのキャッシュに失敗を入れ、上のキャッシュの数と文 `VSUBFAIL total= own= what= long=`）、`recheck=1`（最後の回の後に、その変更を章 04 の 7.1 の 1 の確かめ直し（`VReviewBuilder.recheck()`）だけにかけ、`VRECHECK result=<continue|gone|failed|nocommit|ready> calls=<n> listed=<0|1> notice=<0|1> specnotice=<0|1>` を出す。`continue` は確かめ直しを通ったこと。`calls` は確かめ直しの間の `gitRead` の数で、数え始める前に `gitcalls` と同じに `p.changesBusy` が偽になるのを待つ。`listed` は、数え終わった後に `vListCheckouts`（章 04 の 4.2）を 1 回呼び、その変更のフォルダ（realpath）がチェックアウトの一覧にあれば 1。`notice` は、その変更のフォルダについて 9 節の `Project.untrackedRoot` が真なら 1、`specnotice` は、アプリの spec のフォルダ（`top` + `specDir`）について真なら 1。この 2 つは数え始める前に出す）で試す（V1-42〜V1-83。一覧は章 09 の 5.2）。モデルが nil で、その変更のツリーが `.git` の無いチェックアウトのフォルダなら（9 節）、`VSCREEN … none` の前に `VNOGIT screen= text='<章 03 の boardNoGit の文>' calls=<n>` を出す（文は `VText.failedText` で選ぶ。ページと同じ関数。`calls` は `recheck=1` の時だけ付き、最後の回のその画面の作り（`load` を呼ぶ直前から結果が届くまで）の間の `gitRead` の数）。`race` の順は `racefirst` で選ぶ: 既定（`stale`）は 2 回の `isStale` を作り直しより先にキューに積み、答えが結果より先に届いて作り直しの途中に加わる（`isStale` の git の枝で `forget` しないことを確かめる。V1-44）。`racefirst=load` は作り直しを先に頼み、アプリの中と同じく答えが失敗した結果の後に届いて、キーに入った新しい待ちを見る（待ちをキーに持つことを確かめる。V1-56）。`recount=1` は最後に同じキーで 5 回作り、`VRECOUNT screen= step=first|soon|late|slow|near n=` を出す（3 の数え直し。V1-57）。`near` は、`slow` の後の待ち（60 秒）が終わる時刻から 570 秒後に頼む。待ちが終わる時刻から測るので 600 秒に届かず、数え続ける（n=3）。失敗を書き留めた時刻から測ると 630 秒で、数え直してしまう（n=1）。この確かめの間、最初の待ち時間は 30 秒に固定する。`gitfail` の最後の欄は `timeout`・`big`（出力が大きすぎる）・`nostart`・終了コード。

`isStale` を呼ぶのは、章 03 の `verifyTick()`（表示中の検証ページ。おおよそ 10 秒ごとと、タブを切り替えた時、ウィンドウがキーになった時。章 03 の 2.6）と、章 04 の `reviewTick`（表示中のレビューのページの、`model` のある画面 1 つにつき 1 度。10.1 の作り直しの条件 3。同じモデルを借りた `_app` の画面の分は重ねて聞く）である。「部品が無い」ページでは、そのキーで `models` にあるモデル、無ければそのページを作ったモデル（`VerifyPage.goneFrom`）について呼ぶ（章 03 の 2.6）。モデルは自分ではタイマーを持たず、表示していない画面を見直さない。`isStale` 1 回の stat の数は、そのモデルの `deps` の数で、中くらいの画面で 50〜300、iOS の記録がホストアプリのファイルを多く持つ画面で 1,000 を超えることがある（12 節の試作 2）。`VTree` から作ったモデルでは、これに `submodules` の数の有無の確かめ（`subGits`）と、多くて 3 つの stat（`gitFiles`）が足される。`isStale` は git を起こさない（8.4）。レビューの U4 1 回では、これが画面の数だけ掛かる。

### 8.5 メモリの上限

| もの | 上限 |
|---|---|
| `VScreen` | 4 個。`JNode` は行の `when`・`then` の部分木だけを持ち続ける（spec の木の全体は作り終えたら離す）。見ているツリーのモデルは `VDiskFiles`（と `PathTable`）を持ち続けない |
| 記録 | 24 個。1 つは 8 MiB までのファイルを構造体にしたもの（章 01） |
| ハッシュ | 4,096 項目 |
| 走査の結果 | 分岐テスト 24、単体テスト 64、画面テスト 32、結果のフォルダ 12、OpenAPI の表 4 |

目標は、構成図を開いた状態で今の spec 表示 +5 MB 以内（章 09 の 7 節の P-4。12 節の試作 1 で確かめる）。

## 9. 失敗の形

| 起きること | モデルの動き |
|---|---|
| spec が無い、JSON として読めない（途中で切れたものを含む。4.2 の `JSONSerialization` の確かめ）、最上位が辞書でない、8 MB を超える、秘密らしい名前 | `load`・`build` が **nil** を返す |
| app contracts spec・コンポーネントの spec を渡された | **nil** |
| プロジェクトの読み込み前（`p.table == nil`） | `load` が **nil** |
| 変更のツリーがチェックアウトのフォルダ（`.workdir(d)`）で、`d/.git` が無い（フォルダもファイルも無い。リンクは先をたどる。worktree を削除した後に残ったフォルダなど。そこで git を起こすと上のリポジトリを読んでしまう） | `load`・`build` が **nil**。git を起こさない（`d/.git` の stat 1 つ。8.4 の `watched` の直後に見る。stamp を取った後なので、作っている間に消えても次の `isStale` が古いと言う）。git の失敗ではないので待ちは入れない。ページの文は章 03 の 8.3 の `boardNoGit`・`partNoGit`（ページの側の stat 1 つはメインスレッドで行う。`.git/index` の時刻を見るタイマーと同じ重さ）。中身の無い `.git` ファイル（gitdir の先が無い）は、git が失敗するので 8.4.1 の扱い |
| チェックアウトのフォルダに `.git` が無い場合のうち、扱わないもの | (1) そのフォルダをプロジェクトとして開いた時（`Project.load` が上のリポジトリを `top` にする）は、今までどおり上のリポジトリの中身をそのフォルダの名前で出す（上のリポジトリを読まないようにはしない）。知らせだけを出す: そのフォルダに `.git` が無く、上のリポジトリがその中のファイルを 1 つも追跡していない時（`Project.untrackedRoot`。stat 1 つと realpath と `table` だけで、git は起こさない）は、「はじめに」の文書の 1 行目の下に「このフォルダには .git がありません。表示しているのは上のリポジトリ（{top}）の内容です。worktree を削除した後に残ったフォルダかもしれません。」を出す。(2) 消えたレビューのページからファイルを開くと、`buildChangeFileDoc` は今もそのフォルダで git を起こす（ページには、`.git` が消えた後の最初の U4 で K6 と「変更が見つからない」が出ている。章 04 の 10.1 の作り直しの条件の 2）。(3) K6（`kGone`）と `notFound` の文のかっこは、ブランチの理由だけを言う。(4) 読み込んだ後に、プロジェクトのフォルダから `.git` が無くなった時は、読み込んだ時の `top` のまま上のリポジトリを読み続け、知らせは出さない（「はじめに」の 1 行は、開いた時だけ） |
| 変更のツリー・記録の置き場所・変更のタグを調べる git が失敗した（時間切れ・起動できない・出力が大きすぎる・0 以外の終了コード。読み取りごとの例外は 8.4.1 の 9 と 10） | モデルは作れたところまで（または nil）。`gitFailure` に最初の失敗の文。`models` に入れず、待ちが終わってから作り直す（8.4.1） |
| sub spec の 1 つが無い・読めない | その sub spec を飛ばして作る。`problems` に `sub spec が見つかりません（<file>）` か `sub spec を読めません（<rel>）` |
| texts.yaml が無い・キーが無い | 文は `（texts.yaml に <キー> がありません）`（今の spec 表示と同じ）。`#` の形は 4.2 |
| `branchContracts`・`unitContracts`・`dataFlow` の型が違う | その節を無いものとして作る。`unitContracts` は 4.7 の 5 の `problems` |
| `jui.config.json` に `platforms` が無い | 4.4 の「nil」の扱い |
| git のリポジトリとして読めない・置き場所が無い | 記録はすべて `missing`、`storeFound = false`。文言は出さない（章 01 の 12 の 1・2。行は未計測か、テストのファイルが無ければテストなし・失敗） |
| 記録が壊れている・版が違う・別の画面のもの・8 MiB を超える | その記録だけ `unreadable`。記録の一部だけを使うことはしない（章 01 の 8.1）。`problems` に 6.1 の文 |
| 入力ファイルが無い・変わった・プロジェクトの外 | その記録は `stale`。`VRecState.changed` に理由つきで入る |
| 入力ファイルが照合の最中に書き換わった | その回は計算した値で比べる。次の見直しで stamp が変わっているので作り直す |
| 分岐テストのファイルが無い | テスト = 欠けている → テストなし・失敗 |
| 分岐テストのファイルが 2 つ以上ある | テスト = 未計測（`ambiguous`）。`problems` に 5.2 の文 |
| テストのファイルが大きすぎる・読めない | テスト = 未計測（`unreadable`） |
| 画面テストの結果のフォルダが無い・決められない | そのプラットフォームの結果は無い（未実行） |
| OpenAPI の文書が無い・YAML だけ・操作が載っていない | 使える記録が無ければ、API の行は spec の除外だけから作る（6.7 の 2） |
| OpenAPI のファイルが記録の `responses.openapi` と違う | そのプラットフォームの API の行だけ未計測（`api = stale`。6.7 の 3）。ほかの行は変わらない |
| 同じアプリに記録の画面名が同じ spec が 2 つ以上ある | モデルは作るが、その画面の記録はすべて `missing`。`problems` に 4.1 の 5 の文 |
| 行・部品が上限を超える | 上限で切り、`problems` に入れる（4.5、5.6） |
| 作っている間にファイルが変わった | stamp は読む前に取るので、次の `isStale` が古いと言う。照合する入力ファイル（記録の `inputs.files` と `openapi`）も同じで、sha256 を計算する前に stamp を取る |
| 作っている間に `isStale` が古いと言った・同じ画面の `load` が重なった | 8.2 の世代番号と `waiting` |
| プロジェクトを切り替えた | キャッシュのキーにプロジェクトの id が入っているので混ざらない。前のプロジェクトのモデルは 4 個の上限で押し出される |

`problems` は 1 件 1 行の表示用の文で、同じ文は 1 度だけ、出た順に入れる。20 件を超えた分は `ほか <n> 件` の 1 行にまとめる。

## 10. デバッグ出力

### 10.1 形

`func vModelDump(_ s: VScreen) -> [String]` は、モデルを 1 行ずつの文にする。シナリオはこれを `say` で出し、画素を見ずに動きを確かめる。`VPART`・`VSTALE` の行は `--scenario VMODEL` の標準出力の行で、章 03 の同じ名前のシナリオ（`--scenario VPART`・`VSTALE`）とは別物である。試験は 1 回の起動ごとに 1 つのシナリオの出力を読むので取り違えない。文書でこの行を指すときは「VMODEL の `VPART` 行」と書く。値の中の `"` は `\"`、改行は `\n` にする。並びは決まっている:

- 行の種類は下の枠の順にまとめて出す（`VSCREEN`、`VSTORE`、全部の `VPLAT`、全部の `VAPP`、全部の `VPART`、`VROW` と `VALSO`、`VELSEWHERE`、`VUNSPEC`、`VEDGE`、`VPROBLEM`、`VWORK`、`VTIME`）。
- `VPART` は `parts` の順。`VROW` は部品の順、その中は `rows` の順で、`VALSO` はその親の `VROW` の直後に `alsos` の順。`VELSEWHERE` は部品の順、その中は `elsewhere` の順。`VUNSPEC` は部品の順、その中は `unspecified` の順。`VEDGE` は出発の部品の `parts` の中の位置、同じなら行き先の位置の順。`VPROBLEM` は `problems` の順。

```
VSCREEN app=<app.dir。一番上のアプリでは空文字で、app= の直後に空白が来る> screen=<screen> record=<recordScreen> spec=<specRel> subs=<n> platforms=<, 区切り。空なら -> parts=<n> none=<n> total=<n> verified=<n> ineffective=<n> excluded=<n> unspecified=<n> unmeasured=<n> broken=<n>
VSTORE key=<storeKey。空なら -> found=<0|1>
VPLAT <platform> run=<missing|unreadable|stale|fresh> hash=<hash7。無ければ -> changed=<件数> api=<同じ 4 つ> mutation=<同じ 4 つ> complete=<0|1> tests=<found|missing|ambiguous|unreadable> passed=<n> failed=<n> total=<n>
VAPP <platform> run=<…> mutation=<…>
VPART <id> col=<0…5> kind=<screen|method|useCase|helper|repository|api|appWide> verify=<下> rows=<n> v=<n> i=<n> x=<n> s=<n> u=<n> b=<n> declared=<0|1> tag=<-|changed|new> name="<name>" label="<label を oneLine(max: 48) にしたもの。無ければ空>"
VROW <部品の id> <key> kind=<branch|note|excluded|unitCase|uiCase|response> state=<状態> items=<4 文字> <platform>=<4 文字>:<状態> … tag=<-|changed|new> why="<why>"
VALSO <部品の id> <key> state=<状態> <platform>=<4 文字>:<状態> …
VELSEWHERE <部品の id> <key> by=<by> reason="<excluded.reason>"
VUNSPEC <部品の id> <platform> <rel>:<line> kind=<kind>
VEDGE <from> <to> <solid|dashed> label="<label。無ければ空>"
VPROBLEM <文>
VWORK specs=<読んだ spec の数> hashed=<sha256 を計算したファイルの数> scanned=<走査したテストのファイルの数> decoded=<VStore.read を呼んだ記録の数>
VTIME ms=<作るのにかかった時間>
```

- `verify`: `tests.branch`・`tests.unit`・`tests.screen`・`tests.response`・`tests.appUnit`・`byCallers(<id を , でつなぐ>)`・`none`・`noBranch`・`unmeasured`。
- 状態: `verified`・`ineffective`・`excluded`・`unspecified`・`unmeasured`・`broken`。`v`・`i`・`x`・`s`・`u`・`b` はこの順の数。
- 4 文字: 仕様・テスト・検出・最新の順に、`o`（OK）、`x`（欠けている）、`?`（未計測）、`-`（対象外）。`<platform>=…` は `platforms` の順で、4 項目を持たない行（`note`・除外・レスポンス）には付けない。画面テストのケースは `<platform>=<passed|failed|skipped|none>`。
- `VPLAT` は `records` のプラットフォームを `vPlatforms` の順に、`VAPP` は `appRecords` を同じ順に。
- `VWORK` はキャッシュに当たった分を数えない（同じ入力で 2 度目に作ると `hashed=0 scanned=0 decoded=0` になる）。`VTIME` は比べない。
- 章 01 の `VERIFYTEST` の出力（`VREC …`）、章 03 の `vDump()`（ページの写し）とは別のものである。

### 10.2 シナリオ `VMODEL`

`extension Scenario`（`Sources/VerifyModel.swift`）の `func vmodel(_ done: @escaping () -> Void)`。設定は `scenarios.example.json` に足す次の塊。

```json
"VMODEL": { "app": "", "screens": ["register", "settings", "profile/profile_form"], "rounds": 2 }
```

試験だけが使う値（`files`・`units`・`tree`・`refresh`・`mem`・`change`・`retry`・`retrycheck`・`gitfail`・`race`・`racefirst`・`recount`・`waits`・`gitcalls`・`keyless`・`subfail`）は 11 3 と 8.4.1 にある。`change=commit` のときは、2 の `load` に `change:` として HEAD の親から HEAD までの変更（`VChange`）を渡す（`sub:<フォルダ>` はそのサブモジュールの同じ変更、`work:<パス>` はそのチェックアウトの未コミットの変更。`work:.` は `dir` に `Project.top` をそのまま入れる。`subwork:<フォルダ>` は、`repo` をそのフォルダ、`dir` を `Project.top + "/" + フォルダ` にした未コミットの変更）。`keyless=1` で `change` がある時は、2 の `load` の代わりに、メインスレッドで `change.files(p)` を作り、別のスレッドで `VStore.build(p, app:, screen:, files:, change: nil)` を呼ぶ（`cacheKey` が空のモデル。タグは読まない）。`recount=1` のときは、最後の回の後に 8.4.1 の数え直しの確かめ（`VRECOUNT`）をしてから `done()`。

値は `cfg.str("VMODEL.app")`・`cfg.list("VMODEL.screens")`・`cfg.int("VMODEL.rounds", 1)`（`Sources/Scenario.swift:425` の `ScenarioConfig`）で読む。回は 1 から数える。

1. `app` と同じ `dir` の `JApp` を取る。無ければ `say("VMODEL none app")` を出して `done()`。
2. **1 回目**: `screens` の順に、画面ごとに `VStore.load(p, app:, screen:, change: nil)` を呼び、返ってきたら `vModelDump` の行を順に `say` し、続けて 3 を出してから次の画面に進む。nil のときは `VSCREEN app=<…> screen=<設定の値> none` の 1 行だけ（3 は出さない）。
3. **照合の確かめ**（その画面の 2 の出力の直後）: `DispatchQueue.global` の上で、`records` のプラットフォームごとに `VStore.run(p, app:, screen: s.recordScreen, platform:)`・`VStore.mutation(…)` で記録を取り、読めたものについて章 01 の `VStore.locate(appDir:base:)` と `VStore.freshness(files:repoRoot:top:)`（`hashes` を使わない。2 節の表）を直接呼ぶ。run の `inputs.files` と `openapi`、mutation の `inputs.files` のそれぞれについて `say("VFRESHCHECK <platform> run=<fresh|stale|-> api=<fresh|stale|-> mutation=<fresh|stale|->")`（読めなかったものは `-`）をメインスレッドで出す。
4. 回の終わり: 最後の回でなければ `say("STATE VMODEL-<回>")` を出し、`pendingShot` に次の回を入れて SIGUSR2 を待つ（静止画と同じ合図。`SHOT_PROTOCOL` が無ければ 0.5 秒後に進む）。外のスクリプトはこの間にファイルを書き換える。最後の回の後は `STATE` を出さずに（`recount=1` なら `VRECOUNT` の後に）`done()`（その後 `ready()` が `READY …` を出す）。`screens` が空の時も同じで、回ごとに `STATE` を出し、最後の回の後は `VRECOUNT` を出さずに `done()`（`recount=1` でも）。
5. **2 回目から**: 画面ごとに、前の回で作れた画面は `VStore.isStale(前の回の VScreen)` を呼んで `say("VSTALE screen=<設定の値> stale=<0|1>")` を出し、もう 1 度 `load` して 2・3 と同じに出す（`VSTALE` → ダンプ → `VFRESHCHECK` の順）。前の回で nil だった画面は `VSTALE` を出さずに `load` し直す。

最前面でなくても動く（`verifyTick` を通らず、`isStale` を直接呼ぶ）。静止画は撮らない。

## 11. 受け入れ試験

### 11.1 fixture に要るもの

fixture・雛形・スクリプトを作るのは R（章 10 の 2.1）で、ファイルの一覧と中身の全文は章 09 の 2・3 節にある。ここは V1 の試験が頼る点の定義である。

`tools/fixtures/verify-app` を、使い捨ての git リポジトリの中に置いて使う（`loadApps` が拾えるよう、`jui.config.json` はリポジトリの一番上から 2 段以内）。下の期待する出力の `<app>` は `JApp.dir`（一番上のアプリでは空文字。`Sources/Model.swift:795` の `loadApps` が `""` を入れる。一番上のアプリの `VSCREEN` は `app= screen=…` と、`app=` の直後に空白が来る）、`<specs>` は spec のフォルダの rel である。この章の試験に要るものは次のとおりで、`register` は章 03 の 11.1 のサンプルと同じ画面である。

| 記号 | 要るもの |
|---|---|
| F1 | `jui.config.json`: `platforms` は辞書で `ios`（`root: "ios"`、`unitTestsDir: "Tests/Unit"`）、`android`（`root: "android"`、`unitTestsDir: "app/src/test/java/com/example/unittests"`）、`web`（`root: "web"`、`unitTestsDir: "tests/unit/contracts"`）。`test.testDir = "tests"`、`test.artifacts.android.appId = "com.example.verifyapp"`、`api_directory = "docs/api"` |
| F2 | `register.spec.json`（`screen_spec`）: `metadata` は `name: "Register"`、`displayName: "会員登録"`、`layoutFile: "register"`。`viewModel.methods` は `onSubmit`（`description: "登録の送信。RegisterUseCase を呼ぶ。"`）、`onEmailChanged`（`"メール入力。EmailNormalizer で全角を半角に変換してから形式を確認する。"`）、`onPasswordChanged`（`"パスワード入力。PasswordStrength で強度を判定する。"`）。`useCases` は `RegisterUseCase`（`description: "登録処理"`、`repositories: ["UserRepository"]`）。`repositories` は `UserRepository`（`description: "会員の作成"`、メソッド `createUser`、`endpoint: "POST /members"`）。`apiEndpoints` は `POST /members`（`notes: "会員作成 API"`）。`branchContracts.methods`: `onSubmit` は下の分岐 7 行と `excludedOutcomes: {"api.createUser": {"500": {"by": "unreachable", "reason": "サーバーは 500 を返さない"}}}`、`onEmailChanged` は 4 行、`onPasswordChanged` は 3 行（どちらも `when` は `arg.value`、`then` は `data.*` で、操作の名前を挙げない。値は章 09 の 2.3.2。章 01 のサンプルのテストの名前と同じ）。`unitContracts` は配列で `PasswordStrength` の 4 ケース（`empty_is_none`・`letters_only_is_weak`・`alnum_is_medium`・`alnum_symbol_is_strong`） |
| F3 | レイアウト `register.json`: `@{onSubmit}`・`@{onEmailChanged}`・`@{onPasswordChanged}` をバインディングする部品を持つ |
| F4 | 生成済みテスト（見出しの行と、章 01 の 3.4 の形の行を持つ。中身は実行できなくてよい）: `web/tests/unit/generated/register.branches.test.ts`、`android/app/src/test/java/com/example/branchtests/RegisterBranchesTest.kt`、`ios/Tests/Generated/RegisterBranchesTest.swift`。それぞれ `onSubmit` 1〜7、`onEmailChanged` 1〜4、`onPasswordChanged` 1〜3 の 14 本 |
| F5 | 単体テスト: `PasswordStrength` の 4 ケースと `ApiClient` の 2 ケースを、3 つのプラットフォームの `unitTestsDir` に 5.4 の (a) の先頭の名前で |
| F6 | `tests/screens/register/register.test.json`: `type: "screen"`、`metadata.name: "register"`、`source.layout: "register.json"`、`cases` 5 つ（名前は `initial`・`valid_input`・`submitting`・`created`・`busy`）。`web/package.json` は `name: "verify-app-web"` |
| F7 | `app_contracts.spec.json`（`app_contracts_spec`、spec のフォルダの直下）: `unitContracts` は `ApiClient` の 2 ケース（`unauthorized_logs_out`・`upgrade_required_shows_notice`）。`apiOutcomeRules` は 1 つで `statuses: ["401", "426"]`、`verifiedBy` はその 2 ケース |
| F8 | 実装のファイル（中身は数行でよい）: 3 つのプラットフォームそれぞれに `RegisterViewModel`・`RegisterUseCase`・`UserRepository`・`EmailNormalizer`・`PasswordStrength`・`ApiClient` の名前のファイル |
| F9 | `settings.spec.json`（形の確認用）: `metadata` は `name: "Settings"`（`displayName` は書かない）、`platforms: ["ios", "web"]`、`layoutFile: "settings"`（レイアウトのファイルは**置かない**）。`viewModel.methods` は `onSave`（`description: "設定を保存する。"`）・`onAppear`・`onToggleNotifications`。`eventHandlers` に `onClose`（`description: "閉じる"`）。`repositories` は `SettingsRepository`（`saveSettings` = `PUT /settings`、`fetchSettings` = `GET /settings`）。`branchContracts.unreachedOps: {"api.fetchSettings": {"reason": "起動時に取得済みのため、この画面からは呼ばない"}}`。`methods.onSave.branches`: 1 = `{"api.saveSettings": "default"}` → `{"api.saveSettings": "called", "transition": "back"}`、2 = `{"api.saveSettings": "error_500"}` → `{"data.errorVisibility": "visible"}` で `alsoStatuses: {"api.saveSettings": ["502", "503"]}`、3 = `{"note": "オフライン時の再送は別の仕組みで扱う"}`、4 = `{"data.dirty": false}` → `{"api": "none"}` で `platforms: ["web"]`、5 = 4 と同じ `when`・`then` で `platforms: ["android"]`（アプリにはあるが、この画面の対象外）、6 = 4 と同じ `when`・`then` で `platforms: ["desktop"]`（このアプリにないプラットフォーム）。`methods.onSave.excludedOutcomes: {"api.saveSettings": {"401": {"by": "unit", "reason": "共通処理テストで確かめる"}}}`。`methods.onClose.branches`: 1 = `{}` → `{"transition": "back"}`。`unitContracts` は**辞書 1 つ**で `SettingsFormatter` の `formats_on` と `formats_off`（`platforms: ["ios"]`）。生成済みテストは **web だけ**（`web/tests/unit/generated/settings.branches.test.ts`。`onSave` の 1・2・2 の写し 2 つ・4、`onClose` の 1）。単体テストは web の `SettingsFormatter.contract.test.ts` に `formats_on` だけ |
| F10 | 分割された画面: `profile.spec.json`（`screen_parent_spec`、`subSpecs` は `profile/profile_header.spec.json`、`profile/profile_form.spec.json` の順）。`profile_header` は `viewModel.methods: [onAvatarTap]` と `branchContracts.methods.onAvatarTap`（2 行）。`profile_form` は `viewModel.methods: [onSaveProfile, onAvatarTap]`、`branchContracts.methods` に `onSaveProfile`（3 行）と `onAvatarTap`（1 行。先に出た方が残ることの確認用）、`metadata.parentSpec: "profile.spec.json"` |
| F11 | `docs/api/openapi.json`: `POST /members` の `responses` が `201`・`409`・`422`・`500`・`503`。`/settings` は**載せない** |

F2 の `onSubmit` の分岐（`when` → `then`）:

1. `{"data.email": ""}` → `{"api.createUser": "not-called", "data.emailError": "@register_email_required"}`
2. `{"data.passwordStrength": "weak"}` → `{"api.createUser": "not-called", "data.strengthTone": "danger"}`
3. `{"data.isSubmitting": true}` → `{"data.isSubmitting": true}`
4. `{"api.createUser": "default"}` → `{"api.createUser": "called", "transition": "complete"}`
5. `{"api.createUser": "error_409"}` → `{"api.createUser": "called", "transition": "login", "data.loginEmail": "@data.email"}`
6. `{"api.createUser": "error_422"}` → `{"api.createUser": "called", "data.fieldErrorsVisibility": "visible"}`
7. `{"api.createUser": "error_503"}` → `{"api.createUser": "called", "data.errorMessage": "@register_error_busy", "data.retryVisibility": "visible"}`

### 11.2 「最新」になる記録の作り方

章 01 の共有サンプルは架空のソースの sha256 を持つので、使い捨てのリポジトリの上では「古い」になる。「最新」まで確かめる試験には、置いた実ファイルから `inputs` を計算し直した記録を使う（章 01 の 11 節の最後の項）。`tools/verify-fixture.py`（R が作る。標準ライブラリだけを使う。引数・出力の全部は章 09 の 3.1）が行う。

```
python3 tools/verify-fixture.py <出力フォルダ> [--case <名前>]
```

1. `<出力フォルダ>/repo` に `tools/fixtures/verify-app` を写し、`git init -b main`、すべてを `git add`、1 つのコミットにする。git は章 09 の 3.1 の 2 の形で呼ぶ（`GIT_CONFIG_GLOBAL=/dev/null`・`GIT_CONFIG_SYSTEM=/dev/null` と、`-c` で渡すその場限りの名前・メール。利用者の設定を読まない・書かない）。case `outside` では、コミットの前に `web/tests/unit/generated/register.branches.test.ts` を `e2e/register.branches.test.ts` に移す。
2. 章 01 の 1.2 の手順で store key を計算し、`<出力フォルダ>/verify/<store key>/` を作る（`none` では `<出力フォルダ>/verify/` だけを作る）。
3. 雛形（`tools/fixtures/verify-app-records/all/`。章 01 の形の記録で、`inputs.files[].sha256`・`inputs.hash`・`responses.openapi[].sha256` が空のもの。`path` はリポジトリのルートからの相対パス）ごとに、下の表の case の変更を当て、`path` のファイルの sha256 を入れ、章 01 の 4.4 で `inputs.hash` を計算し、章 01 の 2.2 の書き方で置き場所に書く。`failed`・`partial`・`outside` の雛形のフォルダは作らない（スクリプトが `all` から作る）。
4. `tools/fixtures/verify-app-results/all/` を `<出力フォルダ>/results/` に写す（`none` では写さない）。
5. 標準出力に、`repo=<パス>`、`verify=<パス>`、`results=<パス>`、`scenario=<パス>`（章 09 の 3.3 の設定）、`key=<store key>`、プラットフォームごとの `hash7.<screen>.<platform>=<7 桁>` を 1 行ずつ出す。

雛形の `<case>` と中身:

| `<case>` | 中身 |
|---|---|
| `all` | **`register` の run**（3 つのプラットフォーム）: `tests` と `expected` は 14 本（`onSubmit` 1〜7、`onEmailChanged` 1〜4、`onPasswordChanged` 1〜3）で、`tests` はすべて `passed`。`unit` は `PasswordStrength` の 4 ケース `passed`。`inputs.files` は、spec（`spec`）、モック（`mock`）、生成済みテスト（`generated-test`）とランタイム（`runtime`）、ハーネス（`harness`）、F5 の `PasswordStrength` の単体テスト（`unit-test`）、F8 の実装のファイル（`implementation`）。`scope.measured: true` で `real` に F8 の 6 つ（`ApiClient` を含む。`inputs.files` の `implementation` と同じ集合で、章 01 の X10 の厳しい検査を通る。`ApiClient` のファイルは入力と `real` には入るが、`extents`・`unexecuted` には入らない（章 01 の 6.6 の (d)。その分岐先は `_app` の記録が持つ）。部品 `ApiClient` はアプリ全体の列 5 なので、6.10 の範囲の枠（列 2・3）の外のまま）、`mocked` に `createUser`。`extents` に `onSubmit`・`onEmailChanged`・`onPasswordChanged`（`method`）、`EmailNormalizer`（`helper`、`contracted: false`、`armsTotal` は web が 5（章 09 の 2.4.3 のソースに章 06 の 12.2 を当てた数: `if (index >= 0)` の `if-then`、`else if` の `if` の `if-then` と `if-else`、`if (out !== out.trim())` の `if-then` と `if-implicit-else`。`if (index >= 0)` の `else` は else if の規則で分岐先にしない）、iOS・Android が 3、`armsUnexecuted` は web が 2、iOS・Android が 0）、`RegisterUseCase`・`UserRepository`（`helper`、`contracted: false`、`armsTotal: 0`）、`PasswordStrength`（`helper`、`contracted: true`）。`unexecuted.measured: true`、`branches` は **web の記録にだけ** `EmailNormalizer` のものが 2 件: どちらも `path: "web/src/helpers/EmailNormalizer.ts"`、`owner: {kind: "helper", name: "EmailNormalizer"}`、`precision: "arm"`、`tags: []`、`suppressed: null`。1 件目は `kind: "if-then"`（`else if` の後ろの `if` の then 側。章 06 の 12.2 の「else if」の規則で、`else` 側の `if-else` は作らない）で `start.line` = そのファイルの `} else if (ch === "＠") {` の行、2 件目は `kind: "if-then"` で `start.line` = `if (out !== out.trim()) {` の行（章 09 の 2.4.3 のファイルで R が数えて書く）。`responses.measured: true`、`responses.openapi` は `[{"path": "docs/api/openapi.json"}]`（sha256 はスクリプトが入れる）、`ops` は `createUser`（`viewModelMethod: "onSubmit"`）の 201（`covered`、`branch: 4`）・409（5）・422（6）・500（`excluded`、`by: "unreachable"`）・503（7）。**`register` の mutation**: `complete: true`。`rows` は 14 本で、`onSubmit` の 3 だけ `detected: "no"`、ほかは `"yes"`（`killer` のミュータントを `mutants` に持つ）。`unit` は 4 ケースとも `"yes"`。**`_app` の run**: `inputs.files` は app contracts spec（`spec`）、`ApiClient` の単体テスト（`unit-test`）と実装（`implementation`）。`tests`・`expected` は空、`unit` は 2 ケース `passed`。`scope.measured: true`、`real` は `ApiClient` の実装、`mocked: []`。`extents` は `ApiClient`（`helper`、`contracted: true`、`armsTotal: 2`、`armsUnexecuted: 0`。雛形の `armsTotal` は試験のために決めた値で、数え方から導いた数ではない。章 09 の 3.2 の注）、`unexecuted.branches: []`。`responses.measured: false`、`ops: []`、`openapi: []`。**`_app` の mutation**: `complete: true`、`rows: []`、`unit` は 2 ケースとも `"yes"`。**結果**: `web/verify-app-web/`、`android/emulator-5554/com.example.verifyapp/`、`ios/com.example.verifyappUITests.xctrunner/` に、`register.test.json` の 5 ケースが `passed` のファイルを 1 つずつ。どの記録も章 01 の書く側の厳しい検査（`strict=True`）を通る |
| `none` | 記録も結果も無い（置き場所のフォルダも作らない） |
| `failed` | `all` のうち `register.web.run.json` の `onSubmit` の 5 を `failed`（`failure: {"message": "expected 'complete' to be 'login'"}`。vitest の文は「expected <実際> to be <期待>」で、期待はその行の `then` の `login`。章 09 の 3.2）にしたもの |
| `partial` | `all` のうち `register.web.mutation.json` を `complete: false`、`onPasswordChanged` の 3 行を `detected: "unknown"`・`killer: null` にしたもの |
| `outside` | `all` と同じ記録。ただし 1 の手順で web の生成済みテストを `e2e/register.branches.test.ts`（web の `root` の外）に移し、`register.web.run.json`・`.mutation.json` の `inputs.files` の同じ `path` もそれに替えてから sha256 を入れる |

case `uifail`・`napp`・`unspec3`・`home` は章 09 の 3.2 が定める（この章の場合 1〜17 は使わない。期待は章 09 の 5.2）。case `outside` は章 09 の 3.1・3.2 の `tools/verify-fixture.py` も受け付け、場合 17 は章 09 の V1-24 が流す。

章 09 の 3.2 が足す `uifail` もこの手順で作る。

### 11.3 場合と期待する出力

**起動と比べ方**（どの場合も同じ。章 09 の 3.3 の形）:

1. `python3 tools/verify-fixture.py <出力フォルダ> --case <case>` を流し、出力の `repo`・`verify`・`results`・`scenario`・`key`・`hash7.*` を取る（`<出力フォルダ>` は `build/fixtures/verify` など `build/` の下）。シナリオの設定の `VMODEL` は `{"app": "", "screens": ["register", "settings", "profile/profile_form"], "rounds": 2}`。
2. 起動する（`--no-actions` は V3 が足す（章 04 の 12、章 10 の 3 節の表）。それより前の版では、既存の `Options.parse` の `default` の枝で読み捨てられるので、V1 の時点でも同じ形でよい）:

   ```sh
   TZ=Asia/Tokyo SHOT_PROTOCOL=1 build/CodeView.app/Contents/MacOS/CodeView --scenario VMODEL --scenario-config <scenario> \
     --no-viz --no-actions --verify-dir <verify> --results-dir <results> --state-dir <出力フォルダ>/state <repo>
   ```

3. 標準出力を 1 行ずつ読む。`STATE VMODEL-1` が出たら、その場合の「書き換え」があれば行い（無ければ何もしない）、起動したプロセスに `SIGUSR2` を送る。`READY ` で始まる行が出たら `SIGTERM` を送って止め、終わるのを待つ（`READY` の後もプロセスは終わらない）。
4. 比べるのは `V` で始まる行（`VTIME` を除く）。`PROJECT`・`STATE`・`READY` の行は比べない。各場合に書いた行は、その画面のその回の出力に、そのとおりの文字列で出ること（`…` と書いた所はほかの値を比べない）。`hash=` の値はスクリプトが出した `hash7.<screen>.<platform>` と、`VSTORE key=` はスクリプトの `key` と比べる。`<L1>`・`<L2>` は、リポジトリの `web/src/helpers/EmailNormalizer.ts` の中で `} else if (ch === "＠") {`・`if (out !== out.trim()) {` がある行の番号（1 始まり）で、試験がその場で数える。
5. 特に書かない場合は 1 回目の出力を比べる（2 回目は、何も書き換えていなければ場合 12 のとおり同じ行が出る）。

**場合 1（`all`、`register`）**: モックと同じ数になる。

```
VSCREEN app=<app> screen=register record=register spec=<specs>/register.spec.json subs=0 platforms=ios,android,web parts=10 none=1 total=33 verified=28 ineffective=1 excluded=2 unspecified=2 unmeasured=0 broken=0
VSTORE key=<スクリプトの key> found=1
VPLAT ios run=fresh hash=<hash7> changed=0 api=fresh mutation=fresh complete=1 tests=found passed=14 failed=0 total=14
VPLAT android run=fresh hash=<hash7> changed=0 api=fresh mutation=fresh complete=1 tests=found passed=14 failed=0 total=14
VPLAT web run=fresh hash=<hash7> changed=0 api=fresh mutation=fresh complete=1 tests=found passed=14 failed=0 total=14
VAPP ios run=fresh mutation=fresh
VAPP android run=fresh mutation=fresh
VAPP web run=fresh mutation=fresh
VPART screen col=0 kind=screen verify=tests.screen rows=5 v=5 i=0 x=0 s=0 u=0 b=0 declared=1 tag=- name="register.json" label="会員登録"
VPART vm:onSubmit col=1 kind=method verify=tests.branch rows=8 v=6 i=1 x=1 s=0 u=0 b=0 declared=1 tag=- name="onSubmit" label="登録の送信。RegisterUseCase を呼ぶ。"
VPART vm:onEmailChanged col=1 kind=method verify=tests.branch rows=4 v=4 i=0 x=0 s=0 u=0 b=0 declared=1 tag=- name="onEmailChanged" label="メール入力。EmailNormalizer で全角を半角に変換してから形式を確認する。"
VPART vm:onPasswordChanged col=1 kind=method verify=tests.branch rows=3 v=3 i=0 x=0 s=0 u=0 b=0 declared=1 tag=- name="onPasswordChanged" label="パスワード入力。PasswordStrength で強度を判定する。"
VPART uc:RegisterUseCase col=2 kind=useCase verify=byCallers(vm:onSubmit) rows=0 v=0 i=0 x=0 s=0 u=0 b=0 declared=1 tag=- name="RegisterUseCase" label="登録処理"
VPART helper:PasswordStrength col=2 kind=helper verify=tests.unit rows=4 v=4 i=0 x=0 s=0 u=0 b=0 declared=1 tag=- name="PasswordStrength" label=""
VPART helper:EmailNormalizer col=2 kind=helper verify=none rows=0 v=0 i=0 x=0 s=2 u=0 b=0 declared=0 tag=- name="EmailNormalizer" label=""
VPART repo:UserRepository col=3 kind=repository verify=byCallers(vm:onSubmit) rows=0 v=0 i=0 x=0 s=0 u=0 b=0 declared=1 tag=- name="UserRepository" label="会員の作成"
VPART api:POST:/members col=4 kind=api verify=tests.response rows=5 v=4 i=0 x=1 s=0 u=0 b=0 declared=1 tag=- name="POST /members" label="会員作成 API"
VPART app:ApiClient col=5 kind=appWide verify=tests.appUnit rows=2 v=2 i=0 x=0 s=0 u=0 b=0 declared=1 tag=- name="ApiClient" label=""
VROW vm:onSubmit b3 kind=branch state=ineffective items=ooxo ios=ooxo:ineffective android=ooxo:ineffective web=ooxo:ineffective tag=- why="バグを入れてもテストが失敗しない"
VROW vm:onSubmit b5 kind=branch state=verified items=oooo ios=oooo:verified android=oooo:verified web=oooo:verified tag=- why="4 項目すべて OK"
VROW vm:onSubmit x:createUser:500 kind=excluded state=excluded items=---- tag=- why="spec で除外（excludedOutcomes）"
VROW api:POST:/members r:500 kind=response state=excluded items=---- tag=- why="spec で除外（excludedOutcomes）"
VUNSPEC helper:EmailNormalizer web web/src/helpers/EmailNormalizer.ts:<L1> kind=if-then
VUNSPEC helper:EmailNormalizer web web/src/helpers/EmailNormalizer.ts:<L2> kind=if-then
VEDGE screen vm:onSubmit solid label=""
VEDGE screen vm:onEmailChanged solid label=""
VEDGE screen vm:onPasswordChanged solid label=""
VEDGE vm:onSubmit uc:RegisterUseCase dashed label=""
VEDGE vm:onEmailChanged helper:EmailNormalizer dashed label=""
VEDGE vm:onPasswordChanged helper:PasswordStrength dashed label=""
VEDGE uc:RegisterUseCase repo:UserRepository solid label=""
VEDGE repo:UserRepository api:POST:/members solid label=""
VEDGE api:POST:/members app:ApiClient dashed label="401・426"
```

`VROW` はここに挙げた 4 行のほか、残りの 27 行がすべて出る（部品ごとの数が `VPART` の `rows` と一致すること）。`VEDGE` は上の 9 本だけ（`vm:onSubmit → repo:UserRepository` は 4.8 の 9 で外れる）。`VUNSPEC` は上の 2 行だけ。このほかに `VWORK`・`VTIME` が出る。`VALSO`・`VELSEWHERE`・`VPROBLEM` の行は無い。

**場合 2（`none`、`register`）**: 記録が無い。

```
VSCREEN app=<app> screen=register record=register spec=<specs>/register.spec.json subs=0 platforms=ios,android,web parts=9 none=0 total=31 verified=0 ineffective=0 excluded=2 unspecified=0 unmeasured=29 broken=0
VSTORE key=<スクリプトの key> found=0
VPLAT web run=missing hash=- changed=0 api=missing mutation=missing complete=0 tests=found passed=0 failed=0 total=0
VPART uc:RegisterUseCase col=2 kind=useCase verify=unmeasured rows=0 v=0 i=0 x=0 s=0 u=0 b=0 declared=1 tag=- name="RegisterUseCase" label="登録処理"
VPART api:POST:/members col=4 kind=api verify=tests.response rows=5 v=0 i=0 x=1 s=0 u=4 b=0 declared=1 tag=- name="POST /members" label="会員作成 API"
VROW vm:onSubmit b1 kind=branch state=unmeasured items=oo?? ios=oo??:unmeasured android=oo??:unmeasured web=oo??:unmeasured tag=- why="記録がない"
VROW screen s:register#initial kind=uiCase state=unmeasured items=---- ios=none android=none web=none tag=- why="結果がない"
VROW api:POST:/members r:201 kind=response state=unmeasured items=---- tag=- why="記録がない"
VROW api:POST:/members r:500 kind=response state=excluded items=---- tag=- why="spec で除外（excludedOutcomes）"
```

`helper:EmailNormalizer` の部品は無い（記録だけが知っている）。使える記録が無いので、API の行は今の OpenAPI の文書の 5 つで、`r:500` だけ spec の除外で検証対象外。`VPROBLEM` の行は無い。`none` の後で `docs/api/openapi.json` を消して（`STATE VMODEL-1` のときに消して 2 回目を見る）同じ画面を出すと、API の行は spec の除外の `r:500` の 1 つだけになり、`VSCREEN … total=27 verified=0 ineffective=0 excluded=2 unspecified=0 unmeasured=25 broken=0`。

**場合 3（`all`。書き換え: `web/src/viewmodels/RegisterViewModel.ts` の末尾に 1 行足す）**: web の記録だけが古くなる。2 回目の出力:

```
VSTALE screen=register stale=1
VSCREEN app=<app> screen=register record=register spec=<specs>/register.spec.json subs=0 platforms=ios,android,web parts=10 none=1 total=31 verified=11 ineffective=1 excluded=2 unspecified=0 unmeasured=17 broken=0
VPLAT web run=stale hash=<hash7> changed=1 api=fresh mutation=stale complete=1 tests=found passed=0 failed=0 total=0
VROW vm:onSubmit b1 kind=branch state=unmeasured items=oo?? ios=oooo:verified android=oooo:verified web=oo??:unmeasured tag=- why="Web: 入力ファイルのハッシュが記録と違う"
VROW vm:onSubmit b3 kind=branch state=ineffective items=oox? ios=ooxo:ineffective android=ooxo:ineffective web=oo??:unmeasured tag=- why="iOS: バグを入れてもテストが失敗しない / Android: バグを入れてもテストが失敗しない"
VPART uc:RegisterUseCase col=2 kind=useCase verify=unmeasured rows=0 v=0 i=0 x=0 s=0 u=0 b=0 declared=1 tag=- name="RegisterUseCase" label="登録処理"
VPART helper:EmailNormalizer col=2 kind=helper verify=none rows=0 v=0 i=0 x=0 s=0 u=0 b=0 declared=0 tag=- name="EmailNormalizer" label=""
VPART api:POST:/members col=4 kind=api verify=tests.response rows=5 v=4 i=0 x=1 s=0 u=0 b=0 declared=1 tag=- name="POST /members" label="会員作成 API"
VROW api:POST:/members r:201 kind=response state=verified items=---- tag=- why="対応する分岐あり"
VWORK specs=2 hashed=1 scanned=0 decoded=0
```

検証済みの 11 は、画面テストの 5、アプリ全体の 2（`_app` の記録の入力は変わっていない）、API のレスポンスの 4。API のレスポンスの鮮度は `responses.openapi` だけで決まり（6.7）、OpenAPI のファイルは変わっていないので、Web の記録が古くても 201・409・422・503 は検証済みのまま、500 は検証対象外のまま。未計測の 17 は、分岐の行の 13（`onSubmit` の 3 以外の 6、`onEmailChanged` の 4、`onPasswordChanged` の 3）と `PasswordStrength` の 4 ケース。仕様にない分岐は web の記録にだけあったので 0 になるが、`EmailNormalizer` は iOS・Android の記録で分岐が 3 つあるので検証なしのまま。`VWORK` は、spec は読み直すが（画面の spec と app contracts spec の 2 つ）、stamp の変わっていないファイルは sha256 も走査も記録の読み込みもやり直さないことを示す。

**場合 4（`failed`、`register`）**: `VROW vm:onSubmit b5 kind=branch state=broken items=ooox ios=oooo:verified android=oooo:verified web=ooox:broken tag=- why="Web: 最新の実行で失敗"`、`VPART vm:onSubmit … v=5 i=1 x=1 s=0 u=0 b=1 …`、`VPLAT web run=fresh … passed=13 failed=1 total=14`、`VSCREEN … verified=27 ineffective=1 excluded=2 unspecified=2 unmeasured=0 broken=1`。検出が OK でも、最新の実行で失敗していればテストなし・失敗になる。

**場合 5（`all` の後、起動の前に web の生成済みテストから `onEmailChanged` の 4 のテストの行を消す）**: `VPLAT web run=stale … changed=1 api=fresh mutation=stale …`、`VROW vm:onEmailChanged b4 kind=branch state=broken items=ox?? ios=oooo:verified android=oooo:verified web=ox??:broken tag=- why="Web: テストのファイルにこの行のテストがない"`。web のほかの行は未計測: `VPART vm:onPasswordChanged … u=3 b=0 …`、`VSCREEN … total=31 verified=11 ineffective=1 excluded=2 unspecified=0 unmeasured=16 broken=1`（分岐の行 14 のうち、消した 1 行が失敗、`onSubmit` の 3 は iOS・Android の「テストが効いていない」が勝ち、残り 12 が未計測。`PasswordStrength` の単体テストの 4 行も未計測。web の記録が古いので「仕様にない分岐」は数えない）。消すのはその `it` の 1 つだけで、ほかの `it` と `describe` は残す。

**場合 6（`all` の後、起動の前に `register.web.run.json` を最初の 100 バイトだけ残して切る）**: `VPLAT web run=unreadable hash=- changed=0 api=unreadable mutation=fresh …`、`VPROBLEM 記録を読めません（register.web.run.json: 記録が JSON として読めません）。この記録は無いものとして扱います。`、`VROW vm:onSubmit b1 … items=ooo? … web=ooo?:unmeasured … why="Web: 記録を読めない"`。

**場合 7（`all` の後、起動の前に同じファイルの `version` を 2 にする。`inputs.hash` はそのまま）**: `VPROBLEM 記録を読めません（register.web.run.json: この記録は version 2 です。このビューアが読めるのは version 1 だけです）。この記録は無いものとして扱います。`。ほかは場合 6 と同じ。

**場合 8（`partial`、`register`）**: `VPLAT web … mutation=fresh complete=0 …`、`VROW vm:onPasswordChanged b1 kind=branch state=unmeasured items=oo?o ios=oooo:verified android=oooo:verified web=oo?o:unmeasured tag=- why="Web: 未実行（ミューテーションテストが途中で打ち切られた）"`（2・3 も同じ）。`VPART vm:onPasswordChanged … v=0 i=0 x=0 s=0 u=3 b=0 …`。

**場合 9（`none`、`settings`）**: 形の確認。

```
VSCREEN app=<app> screen=settings record=settings spec=<specs>/settings.spec.json subs=0 platforms=ios,web parts=10 none=0 total=12 verified=0 ineffective=0 excluded=4 unspecified=0 unmeasured=5 broken=3
VPLAT ios run=missing hash=- changed=0 api=missing mutation=missing complete=0 tests=missing passed=0 failed=0 total=0
VPLAT web run=missing hash=- changed=0 api=missing mutation=missing complete=0 tests=found passed=0 failed=0 total=0
VPART screen col=0 kind=screen verify=noBranch rows=0 v=0 i=0 x=0 s=0 u=0 b=0 declared=1 tag=- name="settings.json" label=""
VPART vm:onSave col=1 kind=method verify=tests.branch rows=6 v=0 i=0 x=3 s=0 u=1 b=2 declared=1 tag=- name="onSave" label="設定を保存する。"
VPART vm:onAppear col=1 kind=method verify=unmeasured rows=0 v=0 i=0 x=0 s=0 u=0 b=0 declared=1 tag=- name="onAppear" label=""
VPART vm:onToggleNotifications col=1 kind=method verify=unmeasured rows=0 v=0 i=0 x=0 s=0 u=0 b=0 declared=1 tag=- name="onToggleNotifications" label=""
VPART vm:onClose col=1 kind=method verify=tests.branch rows=1 v=0 i=0 x=0 s=0 u=0 b=1 declared=1 tag=- name="onClose" label="閉じる"
VPART helper:SettingsFormatter col=2 kind=helper verify=tests.unit rows=2 v=0 i=0 x=0 s=0 u=2 b=0 declared=1 tag=- name="SettingsFormatter" label=""
VPART repo:SettingsRepository col=3 kind=repository verify=unmeasured rows=0 v=0 i=0 x=0 s=0 u=0 b=0 declared=1 tag=- name="SettingsRepository" label=""
VPART api:PUT:/settings col=4 kind=api verify=unmeasured rows=0 v=0 i=0 x=0 s=0 u=0 b=0 declared=1 tag=- name="PUT /settings" label=""
VPART api:GET:/settings col=4 kind=api verify=tests.response rows=1 v=0 i=0 x=1 s=0 u=0 b=0 declared=1 tag=- name="GET /settings" label=""
VPART app:ApiClient col=5 kind=appWide verify=tests.appUnit rows=2 v=0 i=0 x=0 s=0 u=2 b=0 declared=1 tag=- name="ApiClient" label=""
VROW vm:onSave b1 kind=branch state=broken items=ox?? ios=ox??:broken web=oo??:unmeasured tag=- why="iOS: 生成済みテストのファイルがない"
VROW vm:onSave b2 kind=branch state=broken items=ox?? ios=ox??:broken web=oo??:unmeasured tag=- why="iOS: 生成済みテストのファイルがない / iOS（502）: 生成済みテストのファイルがない / iOS（503）: 生成済みテストのファイルがない"
VALSO vm:onSave b2+502 state=broken ios=ox??:broken web=oo??:unmeasured
VALSO vm:onSave b2+503 state=broken ios=ox??:broken web=oo??:unmeasured
VROW vm:onSave n3 kind=note state=excluded items=---- tag=- why="note だけの行"
VROW vm:onSave b4 kind=branch state=unmeasured items=oo?? web=oo??:unmeasured tag=- why="記録がない"
VROW vm:onSave b5 kind=branch state=excluded items=---- tag=- why="この画面の対象外のプラットフォーム向け"
VROW vm:onSave b6 kind=branch state=excluded items=---- tag=- why="このアプリにないプラットフォーム向け"
VROW vm:onClose b1 kind=branch state=broken items=ox?? ios=ox??:broken web=oo??:unmeasured tag=- why="iOS: 生成済みテストのファイルがない"
VROW helper:SettingsFormatter c:formats_on kind=unitCase state=unmeasured items=o??? ios=o???:unmeasured web=oo??:unmeasured tag=- why="iOS: 単体テストのファイルが見つからない / Web: 記録がない"
VROW helper:SettingsFormatter c:formats_off kind=unitCase state=unmeasured items=o??? ios=o???:unmeasured tag=- why="単体テストのファイルが見つからない"
VROW api:GET:/settings u:fetchSettings kind=excluded state=excluded items=---- tag=- why="spec で除外（unreachedOps）"
VELSEWHERE vm:onSave x:saveSettings:401 by=unit reason="共通処理テストで確かめる"
VEDGE screen vm:onSave dashed label=""
VEDGE screen vm:onAppear dashed label=""
VEDGE screen vm:onToggleNotifications dashed label=""
VEDGE screen vm:onClose dashed label=""
VEDGE vm:onSave repo:SettingsRepository solid label=""
VEDGE repo:SettingsRepository api:PUT:/settings solid label=""
VEDGE repo:SettingsRepository api:GET:/settings solid label=""
VEDGE api:PUT:/settings app:ApiClient dashed label="401・426"
VEDGE api:GET:/settings app:ApiClient dashed label="401・426"
```

`VPART` は上の 10 行、`VEDGE` は上の 9 本、`VELSEWHERE` は上の 1 行だけ。確かめる点: `metadata.platforms` で `android` が外れる（分岐も、画面の spec の単体テストのケースも）。アプリにあるが画面の対象外のプラットフォームだけを指す行（5）と、アプリにないプラットフォームだけを指す行（6）は、どちらも検証対象外で理由が違う。`by: "unit"` の除外は四角にならず（`onSave` の `rows` は 6 で、`x:saveSettings:401` は入らない）、数にも入らず、OpenAPI の文書が無くても `PUT /settings` の行にならない。辞書の形の `unitContracts` が読める。`eventHandlers` だけにある `onClose` が部品になる。`alsoStatuses` の写しは親の行に含まれ、`rows` の数に入らない。レイアウトのファイルが無いので画面からの線はすべて破線で、`screen` の部品は `missing`（`VPART` の行には出ない。章 03 の表示で確かめる）。OpenAPI の文書に `/settings` が無いので、API の行は `unreachedOps` の 1 つだけになる。UseCase を通らないので `vm:onSave → repo:SettingsRepository` の線は残る。

**場合 10（`none`、`profile/profile_form`）**: sub spec の id を渡す。`VSCREEN app=<app> screen=profile record=profile spec=<specs>/profile.spec.json subs=2 …`、`VPART vm:onAvatarTap … rows=2 …`（先に出た `profile_header` の 2 行）、`VPART vm:onSaveProfile … rows=3 …`、部品の並びは `onAvatarTap`、`onSaveProfile` の順。`VPROBLEM` は無い。

**場合 11（store key）**: 場合 1 の `VSTORE key=` の値がスクリプトの `key` と同じ。続けて、試験が `git -C <repo> worktree add <出力フォルダ>/wt`（git は章 09 の 3.1 の 2 の形）で linked worktree を作り、`<repo>` の代わりに `<出力フォルダ>/wt` を引数にして起動すると、同じ値になり、場合 1 と同じ出力になる（worktree の中身は同じなので、記録は最新のまま）。試験の後に `<出力フォルダ>` ごと消す（章 09 の V1-11）。

**場合 12（キャッシュ）**: `all`。間に何も書き換えない。2 回目は `VSTALE screen=register stale=0` で、`VWORK` の行は 1 回目と同じ行がもう 1 度出る（モデルのキャッシュから返るので作り直さない）。

**場合 13（結果のフォルダ）**: `all` の後、起動の前に、結果の `web/verify-app-web/` の名前を `web/other-app/` に替える。`VROW screen s:register#initial kind=uiCase state=unmeasured items=---- ios=passed android=passed web=none tag=- why="Web: 結果がない"`（6.12 の「行の why」の規則。行の状態と同じなのは web だけなので、プラットフォームの名前が付く）、`VPART screen … v=0 i=0 x=0 s=0 u=5 b=0 …`。

**場合 14（上限）**: `all` の後、起動の前に web の分岐テストのファイルを 9 MB にする（末尾にコメントを足す）。`VPLAT web run=stale … tests=unreadable …`、web のテストの項目は `?`。

**場合 15（照合の一致）**: 場合 1・3・5・16 で、`VFRESHCHECK` の `run`・`api`・`mutation` の値が、同じプラットフォームの `VPLAT` の値と同じ（ツリーを引数に取る 2.4 の照合と、章 01 の `VStore.freshness(files:repoRoot:top:)` が同じ答えを出す）。場合 6 の web は `VPLAT … run=unreadable … api=unreadable` と `VFRESHCHECK web run=- api=- mutation=fresh`。

**場合 16（OpenAPI のファイルだけを変える）**: `all`。書き換え: `docs/api/openapi.json` の末尾に改行を 1 つ足す（文書の中身は同じ）。2 回目の `register` の出力:

```
VSTALE screen=register stale=1
VSCREEN app=<app> screen=register record=register spec=<specs>/register.spec.json subs=0 platforms=ios,android,web parts=10 none=1 total=33 verified=24 ineffective=1 excluded=2 unspecified=2 unmeasured=4 broken=0
VPLAT ios run=fresh hash=<hash7> changed=0 api=stale mutation=fresh complete=1 tests=found passed=14 failed=0 total=14
VPLAT android run=fresh hash=<hash7> changed=0 api=stale mutation=fresh complete=1 tests=found passed=14 failed=0 total=14
VPLAT web run=fresh hash=<hash7> changed=0 api=stale mutation=fresh complete=1 tests=found passed=14 failed=0 total=14
VPART api:POST:/members col=4 kind=api verify=tests.response rows=5 v=0 i=0 x=1 s=0 u=4 b=0 declared=1 tag=- name="POST /members" label="会員作成 API"
VROW api:POST:/members r:201 kind=response state=unmeasured items=---- tag=- why="OpenAPI の文書が記録と違う"
VROW api:POST:/members r:500 kind=response state=excluded items=---- tag=- why="spec で除外（excludedOutcomes）"
```

OpenAPI のファイルは画面の `inputs` に入っていないので run と mutation は最新のままで、API の行だけが未計測になる（`r:201`・`r:409`・`r:422`・`r:503`）。使える記録が無いので、行のステータスは今の文書から取る（6.7 の 2）。`r:500` は spec の除外で検証対象外のまま。

**場合 17（`outside`、`register`）**: 生成済みテストが web の `root` の外（`e2e/`）にあっても、記録の `generated-test` から見つかる（5.2 の 3）。`VPLAT web run=fresh hash=<hash7> changed=0 api=fresh mutation=fresh complete=1 tests=found passed=14 failed=0 total=14`。`VSCREEN`・`VPART`・`VROW` の行は場合 1 と同じ。

## 12. 要試作

**試作 1: メモリ**。問い: 最も大きい spec（分岐 540 行）の `VScreen` を作って持ったとき、今の spec 表示より何 MB 増えるか。試し方: その大きさの spec を fixture の形で作り（行は生成でよい）、3 つのプラットフォームに 600 本ずつの `tests` と 1,000 件の `mutants` を持つ記録を置いて `VMODEL` で開いた状態と、同じ spec を今の `SPEC1` で開いた状態を `tools/measure.py` で測る。合否: 差が 5 MB 以内。超えたとき: (1) `specText` を持たずに `specRel`・`specLine` から表示のときに作る、(2) 記録のキャッシュを 12 項目にする、(3) `models` の上限を 2 にする、の順に当てて測り直す。

**試作 2: 見直しの負荷**。問い: 入力ファイルが 1,500 個ある記録（iOS でホストアプリのファイルが入る場合）を持つ画面を表示したまま、待機の CPU が今と同じ水準（最前面で 0.1 % 以下）に収まるか。試し方: `inputs.files` を 1,500 個にした記録で `--assume-frontmost` を付けて 30 秒測る。合否: 今の同じ計測との差が 0.03 ポイント以内。超えたとき: 1 回の見直しで入力ファイルを 500 個ずつ順に回す（3 回で一巡。spec・テストのファイル・記録のファイルは毎回見る）。

## 13. ほかの章との食い違いと、この章で決めたこと

**名前と形の食い違い**（章 00 の 8.1 の I12 などで決着済み。どの章もこの右の列の形で作る）

| 所 | 食い違い | 決まった形（決着の番号） |
|---|---|---|
| 章 01 の `VMutant`（記録）と章 03 の `VMutant`（モデル） | 同じ名前で中身が違う | 記録は章 01 のまま。モデルは `VMutantInfo`（項目は章 03 のとおり）（I12） |
| 章 03 の `VLoc`（`rel`・`line`）と章 04 の `VLoc`（`rel`・`line`・`platform`・`text`） | 同じ名前で項目が違う | 4 つを持つ 1 つの型（後ろの 2 つは既定値つき）（I12） |
| 章 04 の `buildVScreen(_:app:screen:tree:store:)` | ツリーの型と、`store` の引数 | `VStore.build(_:app:screen:files:change:)`。`VTree` は `VFiles` を満たす。`VStore` は実体を持たない（章 01）（I12） |
| 章 04 の `VStore.run(app:screen:platform:)`・`runFiles(app:)` | 引数 | 1.2 の `run(_:app:screen:platform:)`・`mutation(…)`・`recordFiles(_:app:)`（I12） |
| 章 04 の `VPart.kind` の `usecase`・`app`、`VRecState` の `VFresh`・`mismatched`、`VChecks` の値 | 名前と値の数 | `useCase`・`appWide`、`VRecState.Kind`（`missing`・`unreadable`・`stale`・`fresh`）・`changed`。`VChecks` の各項目は 4 値（I12） |
| 章 03 の `places` と章 02 の `specRel`・`specLine`・`contractLine` | `VPart` の spec の場所 | 3 つを持ち、`places` は計算プロパティ（3 節、4.5）。宣言が別の spec にあるときの宣言の場所は入れない（I11） |
| 章 04 の 3.3 の 1（`VTree.sha256` は秘密らしい名前を「無い」と返す）と章 01 の 8.3（照合は名前で断らない） | 規則 | 秘密らしい名前の入力ファイルもハッシュは取る（中身は出さない）。`VDiskFiles` は 2.4、章 04 の `VTree.sha256` も同じにする（I22） |
| 章 04 の `openapiStatuses` | 置き場所 | `vOpenAPIStatuses`（6.7）として V1 に置く |
| 章 03 の 8.3 の例の文（`JSON が壊れています`） | 文言 | 章 01 の 8.2 の文言を入れる（6.1）（I12） |
| 設計の骨子 8.2（ハッシュが違えば「最新」は NG） | 項目の値 | 項目も状態も未計測（`unknown`）。違ったファイルは `VRecState.changed`（I23） |
| 章 03 の `VStore.load(…change: VChange?)` | 変更の型 | `VChangeRef?`（7 節）（I16） |

**章 01（R）に置いた前提**（章 00 の 8.2 の記録の形式の変更を、章 01 の型と `read` に入れること）:

- `inputs.files[].role` に `unit-test` がある。結果を `tests`・`unit` に持つテストのファイルは `inputs.files` に入っている（生成済みテストは `generated-test`、単体テストは `unit-test`）。
- `responses.openapi: [{path, sha256}]` を `VRunRecord.openapi: [VInputFile]`（`role = "openapi"`）として読む（2 節の注）。
- `VUnexecuted` に `tags: [String]` がある。`suppressed.rule` の値は章 06 の 12.6 の 5 つ。
- `VStore.read` は章 01 の 13.2 の厳しい読み手 `VJSON` で読む（`JReader`・`JSONSerialization` は使わない）。途中で切れた JSON は章 01 の 8.1 の 3 のとおり `not-json` になる。
- `VStore.freshness(files:repoRoot:top:)` は sha256 をキャッシュしない（章 01 の 8.3 の 5 の「覚え方」は、この章の 2.4 の `VDiskFiles.sha256` だけが持つ）。
- `extents` の `owner` は、ViewModel のメソッドなら名前、それ以外のクラスならクラス名。

**章 01 の 6.6 (c)(d) と章 06（L1）の 11.5 の決定を読む**（前提として置くのではなく、両章の決定をそのまま読む）: `extents` には、ViewModel のメンバー関数、spec が名前を挙げるクラス（`unitContracts[].target`、`dataFlow.useCases[].name`・`dataFlow.repositories[].name`）、その実行の実装ファイル（`inputs.files` の `implementation`）で宣言されたそれ以外のクラス（`owner.kind: "helper"`、`contracted: false`）が、クラス全体の範囲で書かれる。ただし app contracts spec の `unitContracts[].target` のクラスを宣言するファイルの範囲と分岐先は画面の記録に無い（`_app` の記録にある）。これが無いと、UseCase・Repository・spec に無いヘルパークラスの分岐先がどの範囲にも入らず捨てられ（章 06 の 12.5 の 1）、6.8 の「検証なし」と 6.9 の「仕様にない分岐」が出ない。

**章 03 との取り決め**: 型と入口は章 03 の 1.2 のとおりで、違いは上の表と 3 節の `// +` の項目だけ。`verifyTick()`、畳み方、数の表示、`elsewhere` の畳んだ一覧、`unspecifiedCounts` の「iOS 2・Android 2・Web 2」の文字列は章 03 が持つ。`VStore.load` は sub spec の id を受けて親の画面を返す。検証ビューの日時は `vDateText`（2.6）で整形し、`fmt` は使わない。

**章 04 に置いた前提**: `VTree` は `VFiles` を、`VChange` は `VChangeRef` を満たす（1.5、7 節）。`VTree` の `listSig` は、一覧にディスクから読む部分があれば `vListSig(key, disk)`、無ければ `key`（1.5）。作業ツリーの変化のうち一覧の署名に出ないものは、`subGits` と `gitFiles` で見る（8.4）。タグの中身は章 04 の差分が決める。

**試験の章（章 09）に置いた前提**: 11.1 の fixture（F2 の `arg.value`、F9 の 6 番目の行と `by: "unit"` の除外を含む）、11.2 の雛形とスクリプト（`unit-test` の役割、`responses.openapi`、case `outside`）、`VMODEL` の合図に合わせてファイルを書き換える手順（11.3 の起動と比べ方）。

**この章で決めたこと（設計の骨子に無かったもの、章 00 の決定を形にしたもの）**

| 決めたこと | 理由 |
|---|---|
| モデルはツリー（`VFiles`）を引数に取る | 記録は worktree の内容で書かれるので、変更のレビューは変更の「後」のツリーで照合する必要がある |
| 入力のハッシュが違う記録の「失敗」は、状態では未計測にする | 今のファイルでの結果は分からない（章 00 の 3.3、I23） |
| 検出が `not_applicable`・`unknown` の行は未計測。理由は「適用できるミューテーションがない」・「未実行」（打ち切りのときは「未実行（ミューテーションテストが途中で打ち切られた）」） | テストが失敗できることを示せていない（章 00 の 8.1 の I5） |
| `platforms` が空になった行は検証対象外。理由は、アプリにないプラットフォームだけを指す行が「このアプリにないプラットフォーム向け」、アプリにはあるが画面の対象外のものが「この画面の対象外のプラットフォーム向け」 | どちらも生成器がテストを作らない行で、未計測（測れば分かる）ではない。前者の文は章 00 の 3.3 |
| 画面の spec の単体テストのケースは、画面の有効なプラットフォームの中だけで見る | 画面の記録はそのプラットフォームにしか書かれない（章 01 の 6.4 の 2） |
| 仕様にない分岐は、プラットフォームごとの 1 件を 1 つと数え、抑制されたものは数えない | プラットフォームをまたいで同じ分岐とみなす手掛かりは記録に無い（章 00 の 3.3） |
| `excludedOutcomes` のうち `by: "unit"` は `rows` に入れず `elsewhere` に入れ、数えない。ほかの `by` は 1 件 1 行の検証対象外 | 章 00 の 3.3。別のテストで検証されているもので、検証の外に出したものではない |
| 専用のテストがなく分岐のある UseCase・Repository・ヘルパークラスは、範囲内で実行されていても検証なし | モックの凡例の「分岐のない部品」が「呼び出し元のテストで検証」の対象 |
| 画面からメソッドへの線は、レイアウトがその名前をバインディングしていれば実線 | spec の宣言ではないが、レイアウトのファイルに書かれた事実である |
| メソッドから Repository への宣言の線は、UseCase を通る道があれば外す | モックの構成図と同じ形にする。行が挙げた操作は `VPart.calls` に残る |
| API のレスポンスの鮮度は `responses.openapi` だけで決め、画面の `inputs` が古くても OpenAPI のファイルが同じなら記録の値を使う。行のステータスは使える記録から、無ければ今の文書から、それも無ければ spec の除外から | 章 00 の 8.2。API 定義の変更で全画面の記録が古くならないようにした決定の裏返しで、実装ファイルの変更では API の四角は変わらない。spec の行だけが変わったときも、OpenAPI のファイルが同じなら前のレスポンスの値が残る（同じ spec の分岐の行は未計測になるので、変更のレビューでは分かる） |
| 単体テストのファイルは、名前の規則に加えて記録の入力の一覧（`unit-test`）からも探す。生成済みテストも、プラットフォームの `root` の下に加えて記録の `generated-test` から探す | 名前の規則や既定の場所に合わない所に置かれることがある。記録から取るのは読むファイルだけで、テストの有無はファイルの中身で決める |
| 記録の画面名が同じ spec が 2 つ以上あるとき、その画面の記録は読まない | どちらの spec の記録か決められない |
| 画面テストの結果は、アプリを名前で決められるフォルダだけから読む（iOS は 1 つに絞れたときだけ） | 同じ機械のほかのプロジェクトの、同じ名前のテストの結果と取り違えない |
| 検証ビューの日時はローカルの時刻（`vDateText`） | 章 00 の 7.1。既存の `fmt` は日本時間に固定されている |
| `--results-dir` | Finder から起動したアプリは環境変数を受け取らない。シナリオが本物の置き場所を読まないためにも要る |
