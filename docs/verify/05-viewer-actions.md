# 05 送信とマージ（作業単位 V4）

この章は `Sources/VerifyActions.swift` の全部（V3 が先に置く型と仮の関数を、V4 が置き換える所を含む。2.2）を決める。内容は 4 つ。(1) 変更のレビューで「差し戻し・依頼」にした項目を指示文にまとめ、viz 経由で AI エージェントのセッションに送ること。(2) レビューが済んだ変更を、ローカルでマージするか、プルリクエスト方式のリポジトリでは「マージを依頼する」指示として送ること。(3) `--no-actions`、README の書き換え、操作のログ。(4) 本物の viz・本物のリポジトリに触れない試験。作業単位 V4 だけに対応する。送信のエンドポイントそのもの（`POST /api/review/send`）は章 08（L3）が決め、レビューの画面・項目・判断の保存は章 04（変更のレビュー、V3）が決める。この章は、その 2 つの間に立つ部分を、ボタンが押されてから結果が画面に出るまで決める。型は章 04 の 2 節に、リクエストとレスポンスの形式は章 08 の 0.2・A2・A3・A16 に合わせてある。

日時の表示: この章が画面に出す時刻（`HH:mm`、`MM/dd HH:mm`）は、すべて端末のローカルの時刻で、章 02 が決める検証ビューの整形関数 `vDateText(_ d: Date, _ format: String) -> String`（`TimeZone.current`、ロケール `en_US_POSIX`、メインスレッドだけで呼ぶ）で作る。既存の `fmt`（`Sources/Base.swift:22`。日本時間に固定し、キーの無い辞書 `fmtCache` を書く）は使わない。裏のスレッドは時刻を `Date` のまま持ち、文字列はメインスレッドで作る。試験は `TZ=Asia/Tokyo` で起動する（14.1）。

---

## 1. 他の章との約束

### 1.1 この章が受け取るもの

**変更のレビューの章（04、V3）から。** この章のコードは、レビューの型（`VReview`・`VChange`・`VReviewItem`・`VAuthor`）を、下の 2 つの入力の型（この章が定義する。4 節）に写してから使う。写す関数は `VerifyActions.swift` に置く。V3 の型の形が変わったときは、この 2 つの関数だけを直す。

変更の単位は 3 つ（章 00 の 3.4）: ブランチの変更（`VChange.Kind.branch`）、未コミットの変更（`.uncommitted`）、未プッシュのコミット（T）（`.unpushed`。メインのチェックアウトのブランチ T が上流より進んでいるときの、上流に無いコミット。レビューだけの単位で、マージのボタンは出さない）。`.unpushed` の名前と、その `VChange` の値（`branch` = T、`tip` = T の先端、`before` = T と上流の merge-base、`base` = 上流（`kind == .upstream`）、`checkout` = メインのチェックアウト、`target` = T）は、章 04 がこの形で置く前提である。

`func vActionChange(_ r: VReview, project p: Project) -> VActionChange`:

| `VActionChange` の項目 | 型 | 意味 | 作り方（`ch = r.change`） |
|---|---|---|---|
| `projectId` | `String` | その変更のプロジェクト（`Project.id`）。記録のキーに使う（4.4） | `p.id` |
| `key` | `String` | 変更のキー（プロジェクトの中で一意。別のプロジェクトでは同じ値がありうる） | `ch.id` |
| `kind` | `VChange.Kind`（`.branch` / `.uncommitted` / `.unpushed`） | 変更の単位（上） | `ch.kind` |
| `repoDir` | `String` | git を実行する場所。`.branch`・`.unpushed` では、その変更を持つリポジトリの**メインのチェックアウト**（以下 M。04 の 1.3 節。`git worktree list` の最初のレコード。サブモジュールの中の変更なら、そのサブモジュールの M）。`.uncommitted` では、そのチェックアウト。**M は、ビューアで開いているチェックアウト O と同じとは限らない**（worktree をプロジェクトとして開いているとき）。マージの確かめ（10.3）とマージ（10.5）は、開いているフォルダではなく M で実行する。M が無い（bare のリポジトリ）ときは空で、マージの主ボタンは無効（理由 `no-main-checkout`、文「メインのチェックアウトが見つからない。マージできない」） | `.branch`・`.unpushed`: `ch.mainDir ?? ""`。`.uncommitted`: `ch.dir`（初版は全部 `ch.dir` と書いていた。04 の `dir` は「読む場所」= 開いているチェックアウトなので、worktree を開いていると、開いている worktree のブランチへマージしようとすることになる） |
| `repoLabel` | `String` | 画面に出すリポジトリの名前 | `p.name` の末尾の `/` を除いたもの。`ch.repo` が空でなければ、後ろに `"/" + ch.repo` |
| `branch` | `String` | ブランチ B の短い名前（`.unpushed` では T）。無ければ空 | `ch.branch ?? ""` |
| `tip` | `String` | レビューした先端（40 桁）。`.uncommitted` では空 | `.branch`・`.unpushed` なら `ch.tip`、`.uncommitted` なら `""` |
| `target` | `String` | 変更を列挙した時に M がいたブランチ T（マージ先）。M が detached なら空 | `ch.target`（決定 I20 で `VChange` に足す項目） |
| `base` / `baseSha` | `String` | 選ばれたベースの表示名（`main`、`origin/main`）と、そのコミット。`.unpushed` では上流 | `ch.base?.name ?? ""`、`ch.base?.sha ?? ""` |
| `mergeBase` | `String` | 「前」のコミット（40 桁） | `ch.before` |
| `worktree` | `String?` | `.branch`: B をチェックアウトしている linked worktree の絶対パス（以下 W。無ければ nil）。`.uncommitted`: その未コミットの変更があるチェックアウト。`.unpushed`: メインのチェックアウト | `ch.checkout?.path` |
| `authors` | `[VActionAuthor]` | この変更を作ったセッションの候補。確かな順 | `r.author.sessionId` があれば先頭に（`viaAgent = (r.author.via == .agent)`）、続けて `r.author.candidates` を順に（`viaAgent = false`）。同じ ID は最初の 1 つだけ |

作ったセッションの解決（コミットのトレーラー → セッションの UUID。無ければ worktree やファイルの編集から）は V3 が行う（依頼内容の表示に同じセッションが要るため）。この章は結果だけを使う。

`func vInstructionItems(_ r: VReview) -> [VInstructionItem]`: `r.items` を順に見て、`r.decisions[it.key]?.d == .fix`（差し戻し・依頼）の項目だけを写す。順番は `r.items` のまま（リスクの高い順）。1 件の写し方:

| `VInstructionItem` の項目 | 作り方（`it: VReviewItem`） |
|---|---|
| `key` | `it.key` |
| `category` | `it.category`（V3 の `VCategory` をそのまま使う） |
| `rule` | `it.rule`（章 04 の 7.8 の規則の記号。`"B1"`・`"E1"`・`"N3"` など。依頼の文を決める。5.3） |
| `subject` | `it.anchor` を 4.2 の規則で読んだもの |
| `screen` | `it.screenKey` を縦棒（U+007C）で分けた 2 番目の要素（画面の id。app contracts spec の項目は `"_app"`）。`screenKey` が空なら `""` |
| `spec` | `it.specLoc` があれば `VRef(path: rel, line: line)`、無ければ nil（削除された行・メソッドなど、変更後の木に場所が無い項目） |
| `code` | `it.code` を順に `VCodeRef(path: rel, line: line, platform: platform ?? "")` |

**`VReviewItem` の文（`whereText`・`idText`・`before`・`after`・`note`・`checks`・`evidence`）と `VLoc.text` は読まない。** どれも spec やコードの中身から作られた文で、指示文に入れてはならないもの（5.1）だからである。

判断は V3 の `VDecision`（`approve`・`fix`・`hold`）を使う。数え方: 未判断 = `r.decisions` にキーが無い項目、差し戻し・依頼 = `.fix`、承認 = `.approve`、保留 = `.hold`。

**操作の記録の保存（決定 I19）。** V3 の `VReviewStore`（章 04 の 9.3。`MainController.reviewStore`）に、次の 2 つの関数がある。プロジェクトの引数は、ほかの関数（`decisions(project:change:keys:)`・`set(project:change:…)`）と同じ `Project.id`。

```swift
/// その変更の操作の記録（足した順）。無ければ空
func actions(project: String, changeKey: String) -> [VActionRecord]
/// 同じ id の記録があれば置き換え、無ければ末尾に足して、review.json を書く（章 04 の 9.4 と同じキー・読み直し・原子的な書き込み）。
/// writable が偽、または書けなかったときは false（記録はメモリにだけ残る）
func setAction(project: String, changeKey: String, _ r: VActionRecord) -> Bool
```

- review.json の中では、`projects[Project.id][VChange.id]` の値の下に `"actions": [ … ]` として 4.4 の `VActionRecord` の形（キーは項目の名前のまま）で入る。
- `at`・`arrivedAt` は、`decisions` の `at` と同じ UTC の ISO 8601（秒まで。例 `2026-01-15T01:02:03Z`）。
- 片付け（章 04 の 9.4 の 6 に足す規則）: `actions` が 1 件でもある変更は、`decisions` が空でも消さない。1 つの変更の `actions` は新しい 20 件まで（古いものから消す）。変更ごとの 90 日の規則（`updatedAt`）は判断と同じで、`setAction` も `updatedAt` を今にする。
- `VActions` が呼ぶのは、11.2 の条件を満たすときだけ。

V3 が置き、この章が使うもの（V4 は足さない。章 10 の 3 節の表）: `transcriptsRoot` と `--transcripts-dir`（`Options.transcriptsDir`。`transcriptsRoot` への代入は `AppDelegate.applicationDidFinishLaunching` の中、`c = MainController(opts)` の前）、`VizSession.cwd`、`Options.noActions` と `--no-actions` の解析（章 04 の 12。V3 が置く。V4 は `Options` を変えない）、`MainController.reviewStore`、`p.ai?.sessionPaths`（章 04 の 5.2）。

**viz の送信のエンドポイントの章（08、L3）から。** リクエストとレスポンスの形式は章 08 が決めている。この章はそのとおりに使う。

- `POST /api/review/send`。ヘッダー `Host: 127.0.0.1:<port>`、`Origin: http://127.0.0.1:<port>`、`X-Jui-Viz-Token`、`Content-Type: application/json`。ボディはキーがちょうど 4 つの JSON: `{"id","sessionId","text","source"}`。`source` は、レビューでは `"codeview-review"`、チャット（12 章）では `"codeview-chat"`（章 08 の固定の値。これ以外は 400 `unknown source`）。
- `id` は `^[A-Za-z0-9_-]{8,100}$`。`text` は 1〜20,000 文字（Unicode のコードポイント数）、ボディは 128,000 バイト以下。`text` に制御文字（U+0000〜U+0008、U+000B〜U+001F、U+007F〜U+009F）と `<channel`・`</channel`（大文字小文字を区別しない）があると 400。
- 受け付けたとき `200 {"id","sessionId","source","ok","state","at","error"?}`。`state` は `sent`・`undelivered`・`unknown`。`id` について冪等（同じ `id`・同じ内容は保存済みの結果を返し、二重には届けない。同じ `id`・違う内容は 409 `id already used for different content`）。
- 断るときは 200 以外のステータスと、1 行のテキスト（421・405・403・401・415・413・400・503・409・404。文は 8.5 の表）。
- 届け方は、ページから入力したプロンプトと同じ。サーバーは指示文の前に 1 行 `Instruction from the user, sent from CodeView's review screen by the user's action (id: <id>).` と空行を足す。相手のトランスクリプトには、`origin.kind` が `channel` の記録として現れる。チャットの文の前には `Prompt from the user, sent from CodeView's chat by the user's action (id: <id>).` を足す（12 章）。

### 1.2 この章が提供するもの

V3 が使う入口。型と仮の中身は V3 が `Sources/VerifyActions.swift` に先に置き（決定 I18。V3 だけの版のため）、V4 が同じ名前のまま中身を置き換える（2.2）。

```swift
extension MainController {
    /// レビューのページの下のボタンが押された（Enter またはクリック）。確認ダイアログから先は全部この章が行う。メインスレッドで呼ぶ
    func reviewAction(_ r: VReview)
    /// 下のボタンの種類（1.3）。V3 のページがボタンを描くたびに呼ぶ。メインスレッドで呼ぶ
    func reviewPrimary(_ r: VReview) -> VPrimary
}
enum VMergeFlow: Equatable { case local, pullRequest }
/// その変更のマージの方式（10.1）。git を 1〜2 回呼ぶので、メインスレッドの外で呼ぶ（V3 はレビューを組み立てる時に呼ぶ）
func vMergeFlow(_ ch: VChange) -> VMergeFlow
/// vMergeFlow の結果のキャッシュ（10.1）。無ければ nil。どのスレッドからでも呼べる
func vCachedFlow(repoDir: String) -> VMergeFlow?
```

V3 だけの版の仮の中身（章 10 の 2.4）: V3 が仮の中身で置くのは 2 つ。`reviewAction` は `NSSound.beep()` と、シナリオでの `say("REVIEW action <verb> (not in this build)")` だけ（`<verb>` は `VVerb` の rawValue で `fix`・`merge-request`・`merge`）。`reviewPrimary` は `vPrimary(kind: r.change.kind, blockers: r.blockers, undecided:, fix:, flow: vCachedFlow(repoDir: r.change.dir), merged: nil)`。V4 はこの 2 つの本体だけを消して下の中身に置き換える（二重に定義しない）。`vMergeFlow`・`vCachedFlow`・`detectFlow`・`flowCache` と、グローバルの閉包 `vFlowStored`・`vFlowNote` の宣言は、V3 が 10.1 のとおり本物を置き（git は章 04 の 3.1 の `gitRead`）、V4 は変えない。

V4 の `reviewPrimary(r)`: `p = current`（nil なら `vPrimary(…, flow: nil, merged: nil)`）。`actions.primary(change: vActionChange(r, project: p), blockers: r.blockers, undecided:, fix:, flow: vCachedFlow(repoDir: r.change.mainDir ?? ""))`（M が無ければ判定しない。1.3 の 6a）。数は下の `reviewAction` の 2 と同じ数え方。

V4 の `reviewAction(r)` の中身:

1. `p = current`。nil なら `NSSound.beep()` で終わり。
2. `change = vActionChange(r, project: p)`、`items = vInstructionItems(r)`、未判断・差し戻し・依頼・承認・保留の数を数える（1.1 の数え方）。
3. `prim = reviewPrimary(r)`。`prim.verb == nil`（押せない種類）なら `NSSound.beep()` で終わり（V3 はボタンを押せない見た目にしているので、通常は来ない）。
4. `actions.begin(prim.verb!, VInstructionInput(change: change, items: prim.verb == .fix ? items : [], total: r.items.count, approved: …, held: …))`。

`VActions`（`MainController` が `lazy var actions = VActions(self)` として持つ）:

```swift
final class VActions {
    init(_ c: MainController)
    /// 実行できないときの理由のコード（11 節。"no-actions" か "outside-sandbox"）。nil = 実行できる
    func disabledCode(_ verb: VVerb, _ change: VActionChange) -> String?
    /// 画面下のボタンの種類（1.3）。記録から merged を作って vPrimary を呼ぶ
    func primary(change: VActionChange, blockers: [String], undecided: Int, fix: Int, flow: VMergeFlow?) -> VPrimary
    /// 操作を始める。メインスレッドで呼ぶ
    func begin(_ verb: VVerb, _ input: VInstructionInput)
    /// ボタンの下に出す 1 行（その変更の最後の操作の結果。4.4）。無ければ nil
    func status(project: String, changeKey: String) -> VActionStatus?
    /// status の答えが変わった（reload == false）・変更を読み直すべき（reload == true）を画面に知らせる。
    /// changeKey が "" のときは、そのプロジェクトのすべての変更。V3 のコードが入れる（2.2 の Sources/VerifyReview.swift）
    var onChange: ((_ projectId: String, _ changeKey: String, _ reload: Bool) -> Void)?
    /// vMergeFlow がキャッシュの値を変えた（10.1）。メインスレッドで呼ばれ、いまのプロジェクトに onChange(p.id, "", false) を知らせる
    func flowStored(_ repoDir: String)
    /// git merge を実行している最中（10.5 の 2〜4。アプリの終了を止めるために AppDelegate が読む。10.6）
    var merging: Bool { get }
    /// 送信先を選ぶ一覧を出している間、画面から外した確認ダイアログを持つ（7.1）
    var parked: VConfirm?
    /// 試験用: 操作が「止まった所」に来るたびに呼ばれる（14.3）。通常の起動では nil
    var onRest: (() -> Void)?
}
```

`begin` の前提: `input.items` は、`.fix` では 1 件以上、`.mergeRequest`・`.merge` では 0 件。

### 1.3 ボタンの種類と文言

ボタンの種類・文言・押せる／押せないは、この節だけで決める（決定 I18。章 04 の 8.6 は位置と色だけを決め、文言はここの `label` を使う）。ボタンを描くのは V3。どの種類になるか、押したら何が始まるかは、次の型と規則の関数で決まる。型と関数は V3 が `Sources/VerifyActions.swift` に先に置き、V4 は変えない。V3 のページも `reviewAction` も、`MainController.reviewPrimary`（1.2）を通してこの関数を使う。

```swift
enum VVerb: String { case fix, mergeRequest = "merge-request", merge }
enum VPrimary: Equatable {
    case merged(short: String)     // この先端をマージした記録がある
    case blocked(first: String)    // r.blockers が空でない（V3 の規則）
    case pending(remaining: Int)   // 未判断が残っている
    case fix(count: Int)
    case noMerge                   // 未コミットの変更: マージできない
    case reviewOnly                // 未プッシュのコミット（T）: マージのボタンを出さない
    case noMainCheckout            // メインのチェックアウト M が無い（bare のリポジトリ）: マージできない
    case checking                  // マージの方式を確かめている途中（flow == nil）
    case mergeRequest
    case merge
}
/// ボタンの種類。純粋な関数（git もファイルも読まない）
func vPrimary(kind: VChange.Kind, blockers: [String], undecided: Int, fix: Int, flow: VMergeFlow?, merged: String?, hasMain: Bool) -> VPrimary
extension VPrimary {
    var label: String      // 下の表の文言
    var verb: VVerb?       // 押せる種類なら begin に渡す動詞、押せなければ nil
}
```

`vPrimary` の規則（上から順に、最初に当てはまったもの）:

1. `merged != nil` → `.merged(short: merged!)`
2. `blockers` が空でない → `.blocked(first: blockers[0])`
3. `undecided > 0` → `.pending(remaining: undecided)`
4. `fix > 0` → `.fix(count: fix)`
5. `kind == .uncommitted` → `.noMerge`
6. `kind == .unpushed` → `.reviewOnly`
6a. `hasMain` が偽（`VChange.mainDir == nil`）→ `.noMainCheckout`（文言「メインのチェックアウトが見つからない。マージできない」、押せない、`verb` は nil。14.3 の `VPRIMARY` に 1 行足す）
7. `flow == nil` → `.checking`（確かめが**まだ終わっていない**間だけ。確かめたが決められなかったとき（M が detached、T が無い）は、10.1 のとおり `.local` として覚えるので、ここには留まらない。ボタンは「マージする」になり、押すと 10.3 の 1 が理由を出す。覚えないと、ボタンが「確かめている…」のまま、理由も出ずに押せない状態が続く）
8. `flow == .pullRequest` → `.mergeRequest`
9. それ以外 → `.merge`

`VActions.primary` が渡す `merged`: その変更の記録（4.4）のうち `state == "merged"` で `tip` が `change.tip` と同じもののうち、いちばん新しいものの `commit` の先頭 7 桁。無ければ nil。

| `VPrimary` | ボタンの文言（`label`） | 押せる | `begin` に渡す `VVerb`（`verb`） |
|---|---|---|---|
| `.merged(s)` | `マージ済み s` | × | — |
| `.blocked(f)` | `進めない（f）` | × | — |
| `.pending(n)` | `残り n 件が未判断` | × | — |
| `.fix(n)` | `AI エージェントに修正を指示する（n 件）` | ○ | `.fix` |
| `.noMerge` | `マージできない（未コミットの変更）` | × | — |
| `.reviewOnly` | （ボタンは描かない。ボタンの位置に 1 行 `マージのボタンは無い（未プッシュのコミット）` を、押せないボタンの文字と同じ色で書く） | × | — |
| `.noMainCheckout` | `メインのチェックアウトが見つからない。マージできない`（bare のリポジトリ。または、最初の列挙で worktree の一覧を読めず、開いているフォルダがメインのチェックアウトだと確かめられなかったとき。04 の 4.2 の 1） | × | — |
| `.checking` | `確かめている…` | × | — |
| `.mergeRequest` | `マージを依頼する` | ○ | `.mergeRequest` |
| `.merge` | `マージする` | ○ | `.merge` |

`--no-actions` のとき、またはシナリオの安全装置が働くとき（11 節）も、文言と押せる・押せないは同じで、文言にマークを付けない。押すと、送信もマージもしない形のダイアログ（指示文やコマンドの全文の表示と、クリップボードへのコピー）が開く（11.1）。

---

## 2. ファイルの構成と既存コードの変更

### 2.1 `Sources/VerifyActions.swift` の中身

ファイルは V3 が作り、1.2・1.3 の型と仮の中身を置く（章 04、決定 I18）。V4 は残りを足し、仮の中身を置き換える。上から順に、`// MARK:` で区切る。

| MARK | 中身 | 節 |
|---|---|---|
| `http` | `HTTPReply`、`httpSend`、`contentLength` | 3.2 |
| `git` | `VGit`（`read`・`merge`・`mergeAbort`） | 3.4 |
| `log` | `actionNote`、`scenarioRunning` | 3.5 |
| `constants` | `VAct`（時間と大きさ）、`VGate`・`actionGate`（11.1） | 3.6、11 |
| `types` | `VVerb`、`VMergeFlow`、`VPrimary`、`vPrimary`（ここまで V3 が置く）、`VActionChange`、`VActionAuthor`、`VRef`、`VCodeRef`、`VSubject`、`VInstructionItem`、`VInstructionInput`、`VInstruction`、`VActionRecord`、`VActionStatus` | 1.3、4 |
| `instruction` | `buildInstruction` と安全な文字の検査 | 5 |
| `target` | `VizSession` の拡張、`VTargetChoice`、`resolveTarget`、送信先を選ぶ一覧 | 6 |
| `dialog` | `VConfirm`、`VButton` | 7 |
| `send` | 送信の流れ | 8 |
| `arrival` | `VArrival`、`transcriptPath` | 9 |
| `merge` | `vMergeFlow`、`vCachedFlow`、`detectFlow`、`flowCache`（ここまで V3 が置く）、`VMergeCheck`、`runMergeChecks`、マージの流れ | 10 |
| `facade` | `VActions`、`MainController.reviewAction`・`reviewPrimary`、`vActionChange`、`vInstructionItems`、`vSubject` | 1、4.2 |
| `scenario` | `extension Scenario`（`vSend`・`vMerge`・`vPrimaryCheck`） | 14 |

### 2.2 既存ファイルの変更（これ以外は触らない）

行番号はビューアの HEAD（`99ac8fd`）のもの。V3 が同じ所を先に変えていれば、V3 の後の位置に読み替える。

| 場所 | 変更 |
|---|---|
| `Sources/Base.swift:324`（`gitString` の終わり）の後ろ。V3 の `GitOut`・`gitRead` があれば、その後ろ | `ProcResult` と `runProc` を足す（3.3）。`runTool`・`git`・`gitString`（`Sources/Base.swift:272-324`）は変えない |
| `Sources/Model.swift:97`（`struct VizSession` の行。HEAD `99ac8fd`） | `var cli = ""`、`var launch = ""`、`var relay = false`、`var prompt = false` を足す（既定値つきなので、いまの初期化の呼び出しはそのまま通る）。`cwd` は V3 が足す |
| `Sources/Model.swift:243`（`Viz.expand`）の後ろ | `Viz.home(env:)`、`Viz.Server`、`Viz.ServerRead`、`Viz.readServer()` を足す（3.1） |
| `Sources/Model.swift:248-251`（`Viz.fetch` の `server.json` の読み取り） | 固定のパスをやめ、`guard case .ok(let sv) = Viz.readServer() else { ok = false; return }` に置き換え、以降の `port`・`token` を `sv.port`・`sv.token` にする |
| `Sources/Model.swift:261-264`（セッションの組み立て） | セッションを作った直後に 4 つの項目を入れる: `cli`・`launch`（`x["…"] as? String ?? ""`）、`relay`・`prompt`（`as? Bool ?? false`）。`cwd` は V3 が入れる |
| `Sources/App.swift:123`（`Overlay`） | `var onDismiss: (() -> Void)?` を足す |
| `Sources/App.swift:229`（`MainController`） | `var confirm: VConfirm?`、`lazy var actions = VActions(self)` を足す。`init` の `build()` の前に `scenarioRunning = o.scenario != nil` と `actionGate = VGate.make(o)`（11.1）。続けて `vFlowStored = { [weak self] dir in self?.actions.flowStored(dir) }` と `vFlowNote = { actionNote($0) }`（10.1） |
| `Sources/App.swift:313` | `scrim.onClick` を `{ [weak self] in if let cf = self?.confirm { cf.cancelFromOutside() } else { self?.closeOverlay() } }` にする |
| `Sources/App.swift:330`（`layoutRoot`） | 末尾に `if let cf = confirm { cf.frame = confirmFrame(cf) }` |
| `Sources/App.swift:889-894`（`closeOverlay`） | 先頭で `let d = overlay?.onDismiss` を取り、関数の**最後**（`window.makeFirstResponder(…)` の行の後ろ）で `d?()` を呼ぶ（`d` が確認ダイアログを出し直して scrim を足すので、その後で scrim を外したりフォーカスを動かしたりしない） |
| `Sources/App.swift:894` の後ろ | `confirmFrame(_:)`、`presentConfirm(_:)`、`closeConfirm()` を足す（7.1） |
| `Sources/App.swift:1184`（`handleKey` の `if let o = overlay` の前） | `if let cf = confirm { cf.key(e); return true }` を足す |
| `Sources/App.swift:1196-1197`（オーバーレイの `}`・`{`） | `o.kind == "vsession"` のときは何もせず `true` を返す（送信先を選ぶ一覧の間はプロジェクトを切り替えない）。それ以外は今のまま |
| `Sources/App.swift`（`MainController` の `NSWindowDelegate`） | `func windowShouldClose(_ sender: NSWindow) -> Bool` を足す: `confirm?.executing == true` なら `NSSound.beep()` して false、それ以外は true（10.6） |
| `Sources/App.swift:1386-1411`（`AppDelegate`） | `applicationShouldTerminate` を足す（10.6） |
| `Sources/Scenario.swift:100` の後ろ | `case "VSEND": vSend { self.ready() }`、`case "VMERGE": vMerge { self.ready() }`、`case "VPRIMARY": vPrimaryCheck { self.ready() }` |
| `Sources/VerifyActions.swift`（V3 が作ったファイル） | 1.2 の仮の中身 2 つ（`reviewAction`・`reviewPrimary` の本体）を消し、1.2 の中身に置き換える。V3 が置いた `VVerb`・`VPrimary`・`VMergeFlow`・`vPrimary`・`vMergeFlow`・`vCachedFlow`・`detectFlow`・`flowCache`・`vFlowStored`・`vFlowNote` は変えない。残り（2.1 の表）を足す |
| `Sources/VerifyReview.swift`（V3 のファイル） | 次の 4 つを足す。(1) **状況の 1 行**（この 1 行は V4 だけが描く。章 04 は描かない）: ページの「レビュー状況」（章 04 の 8.6）のボタン（`.reviewOnly` では代わりの 1 行）の下端から 6 pt 下に、`actions.status(project: p.id, changeKey: r.change.id)` の `text` を 1 行（幅はボタンの列と同じ、入らなければ末尾を `…` で切る）。色は検証ビューのパレット（章 03 の 4.1。決定 I15）で、`tone` が `info` = `Pal.comment`、`ok` = `Pal.vBlue`、`warn` = `Pal.vOrangeText`、`bad` = `Pal.vOrangeText`（字は `bad` が `SF.smallBold`、ほかは `SF.small`）。nil なら何も描かず、高さも取らない。ページを組み立てる関数（`buildReviewVisual`）に引数 `status: VActionStatus?`（既定 nil）を足し、呼ぶ所でこの値を渡す。(2) **`onChange` の受け口**: `MainController.init`（`Sources/App.swift`）の終わりで `actions.onChange = { [weak self] pid, key, reload in self?.reviewActionChanged(pid, key, reload) }`。`reviewActionChanged` は、`pid != current?.id` なら何もしない。`reload == true` なら、`key` が空でなければ `reviewStale.insert(key)`（空ならそのプロジェクトの `reviews` のキーをすべて足す）、`refreshChangesAsync(p)`（章 04 の 4.9）を呼び、表示中のレビューが対象なら `openReview(その id, record: false)` で作り直す。`reload == false` なら、表示中のレビュー（`reviewOn`）が対象（`key` が空ならどれでも）のときだけ、`doc.visual = buildReviewVisual(r, status: …)` で並べ直し、`code.show(doc)` の後に選んでいた項目を `SItem.key` で選び直す（組み立て直しはしない）。(3) ボタンの文言と押せる・押せないを `reviewPrimary(r).label`・`.verb` から取る（V3 が最初からそうしていれば変えない。章 04 は `reviewPrimary(r)` を通して描く）。(4) **シナリオ `REVIEW` の `act`**: 設定に `act` があるとき（章 04 の 13.3）、`reviewAction` の後に 14.3 の手順 4 と同じ止まり方で進める（一覧が出たら `pick` 番目を選んで Enter、ダイアログの形が最初に決まった所で `keys` を順に送る） |
| `README.md` | 12 節 |
| `scenarios.example.json` | `"VSEND"`・`"VMERGE"` の例（14.3 の形で、値は説明用の文字列）。実際の試験は `tools/run-actions.py` が作る設定を使う |
| `tools/run-actions.py`、`tools/fake_viz.py`、`tools/fixtures/actions/*` | 新規（14 節） |

`Options`（`Sources/App.swift:5-47`）は V4 では変えない（1.1 の最後の段落）。`Sources/Base.swift` の `Pal` にも色を足さない（決定 I15。実行するボタンは `Pal.fg` の地に `Pal.bg` の文字。7.2）。

---

## 3. 共通の土台

### 3.1 viz の置き場所と `server.json`

いまのビューアは `~/.local/state/jui-viz/server.json` を決め打ちで読む（`Sources/Model.swift:248`）。viz 側の規則は `jsonui-cli: jui_tools/jui_cli/viz/paths.py:35-42` で、同じ規則にする。

```swift
extension Viz {
    /// viz の実行時ファイルの置き場所。呼ぶたびに環境変数を読む
    static func home(env: [String: String] = ProcessInfo.processInfo.environment) -> String {
        func trimmed(_ s: String) -> String { var x = s; while x.count > 1 && x.hasSuffix("/") { x.removeLast() }; return x }
        if let h = env["JUI_VIZ_HOME"], h.hasPrefix("/") { return trimmed(h) }
        if let s = env["XDG_STATE_HOME"], s.hasPrefix("/") { return trimmed(s) + "/jui-viz" }
        return expand("~/.local/state/jui-viz")
    }
    struct Server { let port: Int; let token: String; let version: String }
    enum ServerRead { case ok(Server), missing, malformed }
    static func readServer() -> ServerRead
}
```

`readServer()` の手順:

1. `path = home() + "/server.json"`。`FileManager.default.contents(atPath:)` が nil → `.missing`。
2. 65,536 バイトを超える → `.malformed`。
3. JSON のオブジェクトとして読めない → `.malformed`。
4. `port` が `Int` で 1…65535、`token` が `String` で正規表現 `^[A-Za-z0-9_-]{8,256}$` に合う。どちらかが違う → `.malformed`。（トークンをヘッダーにそのまま書くので、改行や空白を通さないための検査。viz のトークンは 43 文字の URL-safe な文字列、`jsonui-cli: jui_tools/jui_cli/viz/security.py:28`。）
5. `version` は `String` なら入れ、無ければ `""`。`.ok(Server)` を返す。

環境変数はアプリのプロセスに渡っているものだけが見える。Finder や `open` で起動したアプリにはシェルの設定が渡らないので、置き場所を変えている人は `open ~/Applications/CodeView.app --env JUI_VIZ_HOME=…` か、バイナリを直接起動する（README に書く。12 節）。

トークンは viz の起動ごとに変わる。`server.json` は、送る直前に毎回読む（キャッシュしない）。

### 3.2 HTTP の送信関数 `httpSend`

いまあるのは `httpGet`（`Sources/Model.swift:102-155`）だけで、200 以外を nil にし、ボディを送れない。スナップショットの取得には今後も `httpGet` を使い、送信には次の関数を足す。`httpGet` は変えない。

```swift
struct HTTPReply {
    enum Fail: String { case none, connect, timeout, closed, malformed }
    var fail = Fail.none
    var status = 0                 // HTTP のステータス（fail == .none のときだけ有効）
    var body: [UInt8] = []
    var wrote = false              // リクエストを最後まで書いた（サーバーが処理した可能性がある）
    var ms = 0
    /// ボディの最初の行（エラーの 1 行。最大 200 文字）
    var line: String {
        let s = String(decoding: body.prefix(2048), as: UTF8.self)
        return String((s.split(whereSeparator: \.isNewline).first ?? "").prefix(200))
    }
}

func httpSend(port: Int, method: String, path: String, headers: [(String, String)], body: [UInt8] = [],
              replyTimeout: Double = 40, maxReply: Int = 1 << 20) -> HTTPReply {
    var r = HTTPReply()
    let t0 = Date()
    func done(_ f: HTTPReply.Fail) -> HTTPReply { r.fail = f; r.ms = Int(Date().timeIntervalSince(t0) * 1000); return r }
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    guard fd >= 0 else { return done(.connect) }
    defer { close(fd) }
    var sv = timeval(tv_sec: 3, tv_usec: 0)                       // 書き込み 1 回の待ち
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &sv, socklen_t(MemoryLayout<timeval>.size))
    var rv = timeval(tv_sec: 1, tv_usec: 0)                       // 読み込み 1 回の待ち。全体の期限は下のループが見る
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &rv, socklen_t(MemoryLayout<timeval>.size))
    var one: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, 4)
    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = in_port_t(UInt16(port).bigEndian)
    addr.sin_addr.s_addr = inet_addr("127.0.0.1")
    let ok = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
    }
    guard ok == 0 else { return done(.connect) }
    var req = "\(method) \(path) HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\nAccept: application/json\r\nConnection: close\r\n"
    for (k, v) in headers { req += "\(k): \(v)\r\n" }
    if method != "GET" { req += "Content-Length: \(body.count)\r\n" }
    req += "\r\n"
    let rb = Array(req.utf8) + body
    var sent = 0
    while sent < rb.count {
        let n = rb.withUnsafeBufferPointer { write(fd, $0.baseAddress! + sent, rb.count - sent) }
        if n < 0 && errno == EINTR { continue }
        if n <= 0 { return done(sent == 0 ? .connect : .closed) }  // 途中までしか書けていない: サーバーは処理できない
        sent += n
    }
    r.wrote = true
    let sepBytes = Array("\r\n\r\n".utf8)
    var out: [UInt8] = []
    var chunk = [UInt8](repeating: 0, count: 65536)
    let deadline = t0.addingTimeInterval(replyTimeout)
    while true {
        let n = chunk.withUnsafeMutableBufferPointer { read(fd, $0.baseAddress!, 65536) }
        if n > 0 {
            out.append(contentsOf: chunk[0..<n])
            if out.count > maxReply { return done(.malformed) }
            // Content-Length がそろったら、閉じるのを待たない
            if let sep = findBytes(out, sepBytes), let len = contentLength(String(decoding: out[0..<sep], as: UTF8.self)),
               out.count >= sep + 4 + len { break }
            continue
        }
        if n == 0 { break }
        if errno == EINTR { continue }
        if errno == EAGAIN || errno == EWOULDBLOCK { if Date() >= deadline { return done(.timeout) }; continue }
        return done(.closed)
    }
    guard let sep = findBytes(out, sepBytes) else { return done(out.isEmpty ? .closed : .malformed) }
    let head = String(decoding: out[0..<sep], as: UTF8.self)
    let first = head.components(separatedBy: "\r\n").first ?? ""
    let parts = first.split(separator: " ")
    guard parts.count >= 2, parts[0].hasPrefix("HTTP/1."), let code = Int(parts[1]), (100...599).contains(code) else { return done(.malformed) }
    r.status = code
    var b = Array(out[(sep + 4)...])
    if head.lowercased().contains("transfer-encoding: chunked") {
        var dec: [UInt8] = []; var i = 0
        while i < b.count {
            guard let le = findBytes(b, [13, 10], from: i) else { break }
            let sz = Int(String(decoding: b[i..<le], as: UTF8.self).split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? "", radix: 16) ?? 0
            if sz == 0 { break }
            dec.append(contentsOf: b[min(b.count, le + 2)..<min(b.count, le + 2 + sz)])
            i = le + 2 + sz + 2
        }
        b = dec
    }
    r.body = b
    return done(.none)
}

/// ヘッダー部の Content-Length（無ければ nil）
func contentLength(_ head: String) -> Int? {
    for l in head.components(separatedBy: "\r\n").dropFirst() {
        let p = l.split(separator: ":", maxSplits: 1)
        if p.count == 2, p[0].lowercased() == "content-length" { return Int(p[1].trimmingCharacters(in: .whitespaces)) }
    }
    return nil
}
```

決まり:

- 宛先はいつも `127.0.0.1`。名前解決・プロキシ・リダイレクトは無い（3xx は「その他のステータス」として扱い、たどらない）。
- `wrote == false` の失敗は「何も送っていない」。同じ内容をそのまま送り直してよい。
- `wrote == true` で `fail` が `timeout`・`closed`・`malformed` のときは「届いたかどうか分からない」。扱いは 8.4。
- メインスレッドでは呼ばない。

### 3.3 サブプロセスの実行関数 `runProc`

いまの `runTool`（`Sources/Base.swift:272-316`）は、子の標準エラーを `/dev/null` につなぎ、`waitpid` の結果を捨て、標準出力だけを返す。マージには、終了コードと標準エラーが要る（成功か失敗か、失敗の理由）。`merge-base` や `@{upstream}` のように「失敗が答え」のコマンドにも要る。

`runTool` は残す。理由は 3 つ: (a) 10 秒ごとの状態の確認で使っていて、待機 CPU を測って今の形に決めた関数である（`Sources/Base.swift:265-271` のコメント。パイプ 1 本・`poll` なし）。(b) `runTool`・`git`・`gitString` の呼び出しが 16 か所あり、どれも `Data` が返る前提で書かれている。(c) `maxLines` で子を止める動きは、打ち切りを失敗と区別しない呼び出し（`git grep`）のためのもので、終了コードを返す関数とは意味が合わない。

`runProc` は、子を自分のプロセスグループの先頭にして起動する。時間切れのときはグループごと止めるので、git が起こしたフックのプロセス（孫）も一緒に止まる（起こした物を残さない）。

```swift
struct ProcResult {
    var status: Int32 = -1         // 終了コード。-1 = 起動できなかった・断った。128 + n = シグナル n で終わった
    var out = Data()
    var err = Data()
    var timedOut = false
    var truncated = false          // out か err が maxBytes を超えた（超えた分は読んで捨てた）
    var ms = 0
    var ok: Bool { status == 0 && !timedOut && !truncated }
    var outText: String { String(decoding: out, as: UTF8.self) }
    var errText: String { String(decoding: err, as: UTF8.self) }
}

/// 子を起動し、標準出力と標準エラーを別々に全部読み、終了コードを返す。timeout を過ぎたら、子のプロセスグループに
/// SIGTERM、その 5 秒後に SIGKILL（どちらも自分が起こした子のプロセスグループへ。SIGKILL を送るまで先頭を回収しないので、グループの番号は使い回されない。回収した後は送らない）。環境は childEnv（Sources/Base.swift:253）に extra を重ねたもの。標準入力は /dev/null。
func runProc(_ exe: String, _ args: [String], cwd: String?, env extra: [String: String] = [:],
             timeout: TimeInterval = 20, maxBytes: Int = 8 << 20) -> ProcResult {
    var r = ProcResult()
    let t0 = Date()
    var po: [Int32] = [-1, -1], pe: [Int32] = [-1, -1]
    guard pipe(&po) == 0 else { return r }
    guard pipe(&pe) == 0 else { close(po[0]); close(po[1]); return r }
    var fa: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&fa)
    defer { posix_spawn_file_actions_destroy(&fa) }
    posix_spawn_file_actions_addopen(&fa, 0, "/dev/null", O_RDONLY, 0)
    posix_spawn_file_actions_adddup2(&fa, po[1], 1)
    posix_spawn_file_actions_adddup2(&fa, pe[1], 2)
    if let cwd { posix_spawn_file_actions_addchdir_np(&fa, cwd) }
    var attr: posix_spawnattr_t?
    posix_spawnattr_init(&attr)
    defer { posix_spawnattr_destroy(&attr) }
    var def = sigset_t(), mask = sigset_t()
    sigemptyset(&def); sigemptyset(&mask)
    for s in [SIGPIPE, SIGUSR1, SIGUSR2, SIGTERM, SIGINT] { sigaddset(&def, s) }
    posix_spawnattr_setsigdefault(&attr, &def)
    posix_spawnattr_setsigmask(&attr, &mask)
    posix_spawnattr_setpgroup(&attr, 0)                            // 子 = 新しいプロセスグループの先頭
    posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETPGROUP))
    let argv: [UnsafeMutablePointer<CChar>?] = ([exe] + args).map { strdup($0) } + [nil]
    defer { for a in argv { free(a) } }
    var own: [UnsafeMutablePointer<CChar>?] = []
    if !extra.isEmpty {
        var e = childEnv
        for (k, v) in extra { e[k] = v }
        own = e.map { strdup("\($0.key)=\($0.value)") } + [nil]
    }
    defer { for p in own { free(p) } }
    var pid: pid_t = 0
    let rc = (extra.isEmpty ? childEnvp : own).withUnsafeBufferPointer { envp in
        argv.withUnsafeBufferPointer { av in posix_spawn(&pid, exe, &fa, &attr, av.baseAddress!, envp.baseAddress!) }
    }
    close(po[1]); close(pe[1])
    guard rc == 0 else { close(po[0]); close(pe[0]); r.err = Data("spawn failed (\(rc))".utf8); return r }
    let fds = [po[0], pe[0]]
    for fd in fds { _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK) }
    var open = [true, true]
    var buf = [UInt8](repeating: 0, count: 64 << 10)
    var st: Int32 = 0
    var reapedAt: Date?, termAt: Date?
    var killed = false
    while open[0] || open[1] || reapedAt == nil {             // パイプが開いている、または子を回収していない間
        var p = [pollfd(fd: open[0] ? fds[0] : -1, events: Int16(POLLIN), revents: 0),
                 pollfd(fd: open[1] ? fds[1] : -1, events: Int16(POLLIN), revents: 0)]
        let n = poll(&p, 2, 200)
        if n < 0 && errno != EINTR {                                  // poll の失敗
            if reapedAt == nil && !killed { kill(-pid, SIGKILL); killed = true }   // 回収の前だけ。回収の後のグループには送らない
            break
        }
        if n > 0 {
            for i in 0..<2 where open[i] && p[i].revents != 0 {
                while true {
                    let k = buf.withUnsafeMutableBytes { read(fds[i], $0.baseAddress, $0.count) }
                    if k > 0 {
                        let room = maxBytes - (i == 0 ? r.out.count : r.err.count)
                        if k > room { r.truncated = true }
                        if room > 0 { if i == 0 { r.out.append(buf, count: min(k, room)) } else { r.err.append(buf, count: min(k, room)) } }
                        continue
                    }
                    if k < 0 && errno == EINTR { continue }
                    if k == 0 || errno != EAGAIN { open[i] = false }
                    break
                }
            }
        }
        let now = Date()
        // 時間切れで SIGTERM を送った後は、SIGKILL を送るまで先頭を回収しない（ゾンビの間は、その pid がグループの番号として使い回されない）
        if reapedAt == nil, termAt == nil || killed, waitpid(pid, &st, WNOHANG) == pid { reapedAt = now }
        if let t = reapedAt {
            if !(open[0] || open[1]) { break }
            if now.timeIntervalSince(t) > 0.3 { break }               // 子は終わった。孫がパイプを持ったままなら待たない。回収の後は、グループにシグナルを送らない
            continue
        }
        if termAt == nil, now.timeIntervalSince(t0) >= timeout { r.timedOut = true; kill(-pid, SIGTERM); termAt = now }
        else if let t = termAt, !killed, now.timeIntervalSince(t) >= 5 { kill(-pid, SIGKILL); killed = true }
    }
    close(fds[0]); close(fds[1])
    if reapedAt == nil { while waitpid(pid, &st, 0) < 0 && errno == EINTR {} }
    let sig = st & 0x7f
    r.status = sig == 0 ? (st >> 8) & 0xff : 128 + sig
    r.ms = Int(Date().timeIntervalSince(t0) * 1000)
    return r
}
```

メインスレッドでは呼ばない。

### 3.4 git の呼び出し口 `VGit`

この章の git は、すべて次の 3 つの関数を通る（ただし 10.1 の `detectFlow` の読み取り 3 つは V3 が章 04 の `gitRead` で書く）。`VGit` の外から `runProc("/usr/bin/git", …)` を直接呼ばない。書き込みができる形は `merge` と `mergeAbort` の 2 つしかなく、引数は関数の中で組み立てる（呼び出し側が任意の引数を渡せない）。

```swift
enum VGit {
    static let base = ["-c", "core.quotepath=false", "-c", "core.fsmonitor=false", "--no-optional-locks"]
    /// 読み取りだけの呼び出し。許した形以外は実行せずに status -1 を返す
    static func read(_ args: [String], in dir: String, timeout: TimeInterval = VAct.gitReadSec) -> ProcResult
    /// git merge --no-ff -m "Merge branch '<branch>'" <sha>
    static func merge(branch: String, sha: String, in dir: String, timeout: TimeInterval) -> ProcResult
    /// git merge --abort
    static func mergeAbort(in dir: String) -> ProcResult
}
```

`read` が許す形（`args[0]` と、その後ろの条件）:

| `args[0]` | 条件 |
|---|---|
| `rev-parse` | なし |
| `rev-list` | なし |
| `symbolic-ref` | `args == ["symbolic-ref", "--short", "-q", "HEAD"]` だけ |
| `status` | なし |
| `diff` | なし |
| `log` | なし |
| `worktree` | `args[1] == "list"` |
| `merge-tree` | `args[1] == "--write-tree"` |

これ以外は `ProcResult(status: -1, err: Data("refused".utf8))` を返し、`ACTION refused reason=git-call` をログに出す。

`merge` と `mergeAbort` は、最初に 11 節の門（`actionGate.mergeRoot` と `dir` の実パス）を確かめ、通らなければ実行せずに断る（11.1）。`merge` の手順: `sha` が `^[0-9a-f]{40}$` に合わなければ断る（status -1）。`runProc("/usr/bin/git", base + ["merge", "--no-ff", "-m", "Merge branch '\(branch)'", sha], cwd: dir, env: ["GIT_EDITOR": "true", "GIT_MERGE_AUTOEDIT": "no"], timeout: timeout)`。`mergeAbort` は `base + ["merge", "--abort"]`、timeout 30 秒。

どの呼び出しにも、`childEnv` の `GIT_OPTIONAL_LOCKS=0`・`GIT_TERMINAL_PROMPT=0`・`GIT_PAGER=cat` が付く。**`VGit` の呼び出しは、ビューアが引き継いだ git の変数を全部除く**: `GIT_DIR`・`GIT_WORK_TREE`・`GIT_INDEX_FILE`・`GIT_COMMON_DIR`・`GIT_PREFIX`・`GIT_NAMESPACE`・`GIT_OBJECT_DIRECTORY`・`GIT_ALTERNATE_OBJECT_DIRECTORIES`・`GIT_EXTERNAL_DIFF`・`GIT_CONFIG_PARAMETERS`・`GIT_CONFIG_COUNT`・`GIT_CONFIG_KEY_<n>`・`GIT_CONFIG_VALUE_<n>`（04 の 3.1 の `gitRead` と同じ一覧）。**`GIT_NO_LAZY_FETCH=1` も付ける**（`gitRead` と同じ。部分クローンでは、`merge-tree` や `merge` が足りない blob を origin から取りに行き、ネットワークに出て、利用者の ssh や認証の道具を起こす。この章は fetch をしない（10.8）。足りない blob があれば、確かめは「衝突を確かめられない」で止まる）。git のフックやエージェントのシェルからビューア（や試験の道具）を起こすと `GIT_DIR` が残っていて、作業ディレクトリとダイアログが M を示しているのに、確かめもマージも**別のリポジトリ**に対して実行される。さらに `GIT_CEILING_DIRECTORIES` に `dir` の実パスの親を入れる（`dir` に `.git` が無いとき、git が上のフォルダのリポジトリを探して使うのを止める）。

### 3.5 ログ

送信・マージに関わる動きは、1 つ残らず 1 行のログにする。

```swift
import os
let actionLog = Logger(subsystem: "local.jui.codeview", category: "actions")

/// line は "ACTION " で始まる 1 行
func actionNote(_ line: String) {
    log(line)                                                   // 標準エラー（Sources/Base.swift:6）
    if scenarioRunning { say(line) }                            // シナリオでは標準出力にも（試験が読む）
    actionLog.notice("\(line, privacy: .public)")               // 統合ログ
}
```

`scenarioRunning` は `VerifyActions.swift` のグローバル変数（`nonisolated(unsafe) var scenarioRunning = false`）で、`MainController.init` が `build()` の前に `o.scenario != nil` を入れる（`VActions` は lazy なので、その初期化を待たない。V3 が先に `vMergeFlow` を呼んでもログが出る）。あとから読むには `log show --last 1d --predicate 'subsystem == "local.jui.codeview"'`。ファイルは作らない（ビューアが書くファイルは seen.json と review.json のまま）。

行の決まり:

- 形は `ACTION <verb> <event> key=value …`。`<verb>` は `fix`・`merge-request`・`merge`、または動詞に属さない `refused`。
- 値に空白か `"` が入るときは JSON の文字列として書く（`argv=["merge","--no-ff",…]` も JSON）。
- **書かないもの**: トークン、指示文そのもの、git の標準エラー。指示文は文字数と sha256 の先頭 8 桁だけ。git の標準エラーは `log()` だけに `ACTION merge stderr: <行>` として最大 20 行（1 行 300 文字まで）出し、統合ログと標準出力には出さない。
- 行の一覧は 8 節・9 節・10 節の各手順に書く。14 節の試験はこの行を期待値にする。この章の表の中では、Markdown の都合で `|` を `\|` と書いている所がある。実際の行に `\` は無い。

### 3.6 時間と大きさの定数

```swift
enum VAct {
    // 送信
    static var replyTimeoutSec = 40.0      // httpSend の全体の期限（章 08 の取り決め。jui viz message と同じ）。読み取りのたびに見る（EAGAIN の時だけ見ると、1 秒に 1 バイトずつ返す相手で、いつまでも終わらない）
    static var retryDelaySec = 1.0         // 「分からない」ときに同じ id で送り直すまでの待ち
    static let maxChars = 20_000           // 指示文の上限（Unicode スカラーの数。章 08 のサーバーと同じ）
    static let maxBody = 128_000           // JSON のボディの上限（バイト。同上）
    static let source = "codeview-review"  // リクエストの source（章 08 の固定の値）
    static let refsPerItem = 10            // 1 項目に並べるコード・テストの位置の上限
    /// viz のスナップショットの cli の値のうち、デーモン経由のセッション（トランスクリプトが transcriptsRoot に無い CLI）を表すもの。
    /// 文字列は jsonui-cli: jui_tools/jui_cli/viz/ingest.py:1749 の比較の値をそのまま写す（この文書には書かない）
    static let daemonCli = "…"
    static let enterGuardSec = 0.35        // ダイアログが出てからこの間の Enter は無視する
    // 到着の確認
    static var pollFastSec = 2.0           // 送ってから fastUntilSec まで
    static var fastUntilSec = 90.0
    static var pollSlowSec = 10.0          // その後
    static var giveUpSec = 1_800.0         // 送ってからこの時間で確認をやめる
    static var notArrivedSec = 60.0        // ページと同じ（jsonui-cli: jui_tools/jui_cli/viz/web/js/55-history.js:631）
    static var quietSec = 30.0
    static let tailMax = 4 << 20           // 1 回に読むトランスクリプトの末尾の上限（バイト）
    // git
    static let gitReadSec = 20.0
    static var mergeSlowSec = 30.0         // これを過ぎたら、待っていることを状況の 1 行で知らせる（10.5 の 2）
    static var mergeSec = 600.0            // これを過ぎたら止める。止めるとマージの途中の内容が残るので長くしてある（15.2 の結果）
}
```

`var` のものは、シナリオの設定（`VSEND.timing`・`VMERGE.timing`）で上書きできる（試験を短くするため）。`timing` のキーは `VAct` の項目の名前そのもの（`replyTimeoutSec`・`retryDelaySec`・`pollFastSec`・`fastUntilSec`・`pollSlowSec`・`giveUpSec`・`notArrivedSec`・`quietSec`・`mergeSlowSec`・`mergeSec`）で、値は秒（小数可）。知らないキーは `VSEND bad-timing <キー>` を出して無視する。通常の起動では上の値のまま。


送る道は `VRoute`（`.review`・`.chat`）にまとめる。チャットの source・文・コード・ログの形は `VRoute.chat` に持つ（12 章 4.1）。
---

## 4. 型

### 4.1 変更と作ったセッション

```swift
struct VActionAuthor: Equatable { let sessionId: String; let viaAgent: Bool }   // viaAgent: サブエージェントが作った（sessionId は親のセッション）

struct VActionChange {
    let projectId: String
    let key: String
    let kind: VChange.Kind          // .branch / .uncommitted / .unpushed
    let repoDir: String
    let repoLabel: String
    let branch: String
    let tip: String
    let target: String
    let base: String
    let baseSha: String
    let mergeBase: String
    let worktree: String?
    let authors: [VActionAuthor]
    /// 記録のキー（4.4）。プロジェクトが違えば、同じ名前のブランチでも別のキーになる
    var recordKey: String { projectId + "\n" + key }
}
```

意味と作り方は 1.1 の表のとおり。

### 4.2 指示文の入力

```swift
struct VRef { let path: String; let line: Int }                            // プロジェクトの一番上からの相対パス。line は 1 始まり、0 = 行は分からない
struct VCodeRef { let path: String; let line: Int; let platform: String }  // platform は "ios"・"android"・"web"、分からなければ ""

/// 項目が指している物。V3 の VReviewItem.anchor から読む
enum VSubject: Equatable {
    case row(method: String)                               // row:<screenKey>:<method>:… / noplat:<screenKey>:<method>:…
    case exclusion(method: String, op: String, status: String)   // excl:<screenKey>:<method>:<op>:<status>
    case unreached(op: String)                             // unreached:<screenKey>:<op>
    case note(method: String)                              // note:<screenKey>:<method>:…
    case method(String)                                    // method:<screenKey>:<method>
    case unitCase(target: String, name: String)            // unit:<screenKey>:<target>:<case>
    case api(verb: String, path: String)                   // api:<screenKey>:<VERB> <path>
    case screen                                            // screen:<screenKey>
    case baseline(spec: String)                            // baseline:<app.dir>:<spec>
    case rule(id: String)                                  // rule:<app.dir>:<id>
    case part(kind: String, name: String)                  // part:<screenKey>:<kind>:<name>
    case file(path: String)                                // file:<rel>
    case condition(name: String)                           // cond:<screenKey>:<name>
    case other                                             // 上のどれでもない
}

struct VInstructionItem {
    let key: String                 // レビュー項目のキー（記録に残すだけ。指示文には出さない）
    let category: VCategory         // broken・excluded・unverified・expected・ineffective・added
    let rule: String                // 章 04 の 7.8 の規則の記号（"B1"・"N3" など）。依頼の文を決める（5.3）
    let subject: VSubject
    let screen: String              // 画面の id（JApp.specs の値）。アプリ全体（app contracts spec）は "_app"。画面に属さない項目は ""
    let spec: VRef?                 // その項目の spec の位置（変更後の木）
    let code: [VCodeRef]            // 関係するコードの位置
}

struct VInstructionInput {
    let change: VActionChange
    let items: [VInstructionItem]   // 判断が「差し戻し・依頼」の項目だけ。レビューの画面と同じ順（リスクの高い順）
    let total: Int                  // レビュー項目の総数
    let approved: Int               // 承認の数
    let held: Int                   // 保留の数
}
```

`func vSubject(_ anchor: String) -> VSubject` の読み方: `anchor` を最初の `:` で「種類」と「残り」に分ける。種類が `file` なら残りの全部がパス。それ以外は、残りをもう一度最初の `:` で分け、前（`screenKey`、または `app.dir`）を捨て、後ろを「中身」とする（`screen` は中身が無い）。中身の読み方:

| 種類 | 中身の読み方 | 結果 |
|---|---|---|
| `row`・`noplat`・`note` | 最初の `:` より前 | `.row(method:)`（`noplat` も）・`.note(method:)` |
| `excl` | `:` で 3 つに分ける（ちょうど 3 つでなければ `.other`） | `.exclusion(method:op:status:)` |
| `unreached`・`method`・`baseline`・`rule`・`cond` | 中身の全部 | `.unreached(op:)`・`.method`・`.baseline(spec:)`・`.rule(id:)`・`.condition(name:)` |
| `unit` | 最初の `:` で 2 つに分ける | `.unitCase(target:name:)` |
| `api` | 最初の空白で 2 つに分ける | `.api(verb:path:)` |
| `screen` | — | `.screen` |
| `part` | 最初の `:` で 2 つに分ける | `.part(kind:name:)` |
| その他、または分けられない | — | `.other` |

`row` の中身の残り（`when` の正準形）は読まない。読んだ名前は、指示文に入れる前に必ず 5.2 の検査を通す。

### 4.3 指示文

```swift
struct VInstruction {
    enum Form: String { case full, compact, over, bad }
    let text: String        // 送る文。form が .over・.bad では full の文（コピー専用）
    let form: Form
    let chars: Int          // text の Unicode スカラーの数（text.unicodeScalars.count）
    let sha256: String      // text の UTF-8 の sha256（16 進 64 桁）
    let fullChars: Int      // full の形の文字数（compact のときの注記用）
    let hidden: Int         // 「表示できない名前」に置き換えた箇所の数
}
```

### 4.4 操作の記録と、画面に出す 1 行

```swift
struct VActionRecord: Codable, Equatable {
    var verb: String            // "fix" | "merge-request" | "merge"
    var id: String              // 送信: 送信の id（UUID）。マージ: "merge-" + tip の先頭 12 桁
    var attempt: Int            // 同じ内容を同じ相手に送った回数（1 始まり）。マージは 1
    var at: String              // 確認ダイアログで実行を押した時刻。UTC の ISO 8601（秒まで。例 2026-01-15T01:02:03Z）
    var sessionId: String       // 送信先。マージは ""
    var textSha256: String      // 指示文の sha256。マージは ""
    var chars: Int
    var items: [String]         // 指示文に入れた項目のキー
    var state: String           // 下の表
    var code: String            // 理由のコード（8.5、9.3、10.5）。成功は "ok"、posting の間は ""
    var detail: String          // 値を埋めた後の <理由>（8.5・10.5 の表の「画面の文」）。無ければ ""。git の標準エラーと指示文は入れない
    var httpStatus: Int         // 最後の HTTP のステータス。無ければ 0
    var tip: String             // その時の先端（送信: change.tip、マージ: shaB）。.uncommitted は ""
    var target: String          // マージ: その時の T の先端。送信は ""
    var commit: String          // マージ: できたマージコミット。それ以外は ""
    var arrivedAt: String       // 届いたのを見た時刻（at と同じ書式）。無ければ ""
}

struct VActionStatus: Equatable { enum Tone { case info, ok, warn, bad }
    let text: String; let tone: Tone }
```

指示文そのものは記録に入れない（sha256 と文字数だけ）。

`state` と、`status(project:changeKey:)` が返す 1 行（その変更の最後の記録から作る）。`HH:mm` は記録の `at`、「届いた」の時刻は `arrivedAt` を、`vDateText(_, "HH:mm")`（ローカルの時刻）で書いたもの。`<理由>` は記録の `detail`。`merge-request` の列は、`verb == "merge-request"` の記録のときの文。

| `state` | 意味 | 1 行（`fix`） | 1 行（`merge-request`） | tone |
|---|---|---|---|---|
| `posting` | 送っている最中 | `送信中…` | `送信中…` | info |
| `sent` | viz が受け取った。到着は未確認 | `指示を送った（HH:mm）。届いたかを確かめている…` | `マージの依頼を送った（HH:mm）。届いたかを確かめている…` | info |
| `sent`（相手が作業中） | 同上で、監視（9.3）が最後に見た相手の状態が `busy`。監視の無い記録（再起動の後）では使わない | `指示を送った（HH:mm）。相手は作業中で、まだ受け取っていない` | `マージの依頼を送った（HH:mm）。相手は作業中で、まだ受け取っていない` | info |
| `arrived` | 相手のトランスクリプトに現れた | `指示が届いた（HH:mm）` | `マージの依頼が届いた（HH:mm）` | ok |
| `missing` | 届いていないと判定した | `指示が届いていない（HH:mm に送信）。もう一度送るか、指示文をコピーして渡す` | `マージの依頼が届いていない（HH:mm に送信）。もう一度送るか、依頼の文をコピーして渡す` | warn |
| `missing`（`code == "session-ended"`） | 届く前に相手のセッションが終了した（9.3） | `指示が届く前に、相手のセッションが終了した（HH:mm に送信）` | `マージの依頼が届く前に、相手のセッションが終了した（HH:mm に送信）` | warn |
| `unconfirmed` | 確かめる手段が無い・確認をやめた | `指示を送った（HH:mm）。届いたかは確かめられない` | `マージの依頼を送った（HH:mm）。届いたかは確かめられない` | warn |
| `unknown` | 届いたかどうか分からない（確認中） | `指示が届いたか分からない（HH:mm に送信）。確かめている…` | `マージの依頼が届いたか分からない（HH:mm に送信）。確かめている…` | warn |
| `undelivered` | viz が「届けられない」と答えた | `指示を送れなかった: <理由>` | `マージの依頼を送れなかった: <理由>` | bad |
| `failed` | 送れなかった | `指示を送れなかった: <理由>` | `マージの依頼を送れなかった: <理由>` | bad |
| `merged` | マージした | `マージした（HH:mm、<commit の先頭 7 桁>）。プッシュはしていない` | — | ok |
| `merge-failed` | マージできなかった（元に戻っている） | `マージできなかった: <理由>` | — | bad |
| `merge-broken` | マージが途中で止まり、元に戻せていない | `マージが途中で止まっている。メインのチェックアウトを確かめる: <理由>` | — | bad |
| `merge-broken`（`code == "state-unreadable"`） | マージの後の状態を読めなかった（マージできたかどうかが分からない） | `マージの結果を確かめられなかった。メインのチェックアウトを確かめる: <理由>` | — | bad |

`merged` で `code == "tree-differs"` か `code == "git-warning"` のときは、1 行の後ろに 10.5 の A（`git-warning` は E）の文を足し、tone を warn にする（`detail` にその文を入れておく。`git-warning` を足さないと、git が失敗を返したことが、マージの後のどこにも出ない）。

`VActions` は記録を `var records: [String: [VActionRecord]]`（`VActionChange.recordKey` → 記録。足した順）に持つ。ある変更の記録を最初に使うとき（`status`・`primary`・`begin` の最初の呼び出し）、`c.reviewStore.actions(project:changeKey:)` から読む。記録を足す・変えるたびに、11.2 の条件を満たせば `setAction(project:changeKey:_:)` を呼び、メインスレッドで `onChange?(projectId, key, false)` を呼ぶ。

---

## 5. 指示文

### 5.1 原則

- 指示文は、ユーザーの言葉として相手に届く。だから **AI が書いた文やコードを入れない**。入れてよいのは次のものだけ:
  - この章のテンプレートの固定の文
  - 数（件数、行番号、HTTP のステータス）
  - コミットの ID（16 進）
  - プラットフォームの名前（`iOS`・`Android`・`Web`）と、部品の種類・HTTP のメソッドの決まった語彙（5.2）
  - 名前: ファイルのパス、ブランチの名前、メソッド・クラス・操作・ケース・条件・規則の名前、API のパス。ただし 5.2 の検査を通ったものだけ
- 上に挙げたもの以外は、すべて入れない。とくに: spec の中の文章（`notes`・`note`・`reason`・`intent`・`description`・`meaning`）、`when`・`then`・`baseline` の**値**、レビューの画面に出ている文（項目の題・変更前・変更後・注記）、テストの名前、失敗のメッセージ、コードの抜粋、ミュータントの `before`・`after`、コミットの件名、セッションの名前、依頼内容の文。
- 指示文は「どこを」「どうしてほしいか」を、ファイル・行・spec のキーで指す。相手は同じリポジトリを見ているので、中身は自分で読める。

### 5.2 名前の検査

名前は、次の規則に合うものだけをそのまま書く。合わないものは `（表示できない名前）` に置き換え、`VInstruction.hidden` を 1 増やす（ファイルと行は残るので、相手は場所を特定できる）。`hidden` は**置き換えた箇所の数**: 同じ名前を 2 か所に書くとき（ブランチの名前は「対象の変更」と「進め方」の 2 か所）は、書いた所ごとに 1 増やす。書かない名前（未コミットの変更の空のブランチ名など）は検査せず、数えない。

| 関数 | 対象 | 規則 |
|---|---|---|
| `safePath(_:)` | 相対パス、画面の名前 | `^[A-Za-z0-9._@+-]+(/[A-Za-z0-9._@+-]+)*$`、240 文字以下、`..` の要素なし |
| `safeAbsPath(_:)` | worktree の絶対パス | `^(/[A-Za-z0-9._@+-]+)+$`、400 文字以下、`..` の要素なし |
| `safeRefName(_:)` | ブランチの名前 | `safePath` と同じ規則で 200 文字以下、先頭が `-` でない |
| `safeIdent(_:)` | メソッド・クラス・ケース・条件・規則の名前 | `^[A-Za-z_][A-Za-z0-9_-]{0,79}$` |
| `safeKey(_:)` | 操作の名前（`createUser`、`UserRepository.create`） | `^[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)*$`、160 文字以下 |
| `safeStatus(_:)` | ステータス | 3 文字で、1 文字目が `1`〜`5`、残りが数字 2 つか `XX` |
| `safeVerb(_:)` | HTTP のメソッド | `GET`・`PUT`・`POST`・`DELETE`・`PATCH`・`HEAD`・`OPTIONS`・`TRACE` のどれか |
| `safeApiPath(_:)` | API のパス | `^(/[A-Za-z0-9._~{}:-]*)+$`、240 文字以下 |
| `safePartKind(_:)` | 部品の種類 | `screen`・`method`・`usecase`・`helper`・`repository`・`api`・`app` のどれか |

worktree のパスが `safeAbsPath` に合わないときは、その行ごと書かない（置き換えず、`hidden` も増やさない。worktree はブランチの名前から相手が分かる）。spec の場所（`- 場所:`）とコードの位置（`- コード:`）のパスが `safePath` に合わないときは、その 1 行を書かず、`hidden` を 1 増やす。`- 画面:` の画面の名前、`.baseline(spec)` の `{spec}`、`.file(path)` の `{path}` は `safePath` で検査し、合わなければ `（表示できない名前）` に置き換える。

最後の検査（`buildInstruction` の最後に行う）: 改行を LF にそろえた後の文に、次のどれかがあれば、送信しない（`form = .bad`）。

- 制御文字: U+0000〜U+0008、U+000B〜U+001F、U+007F〜U+009F（タブ U+0009 と改行 U+000A は可）。章 08 のサーバーの検査と同じ条件
- `<` または `>`（章 08 のサーバーが断るのは `<channel`・`</channel` だけだが、この章は山かっこを 1 つも通さない。相手に届く文は `<channel …>` の中に入るため）

テンプレートにも検査を通る名前にもこれらの文字は無いので、これはプログラムの誤りを止めるための検査である。

### 5.3 修正の指示（`VVerb.fix`）のテンプレート

`{…}` は置き換える所。行の並びはこのとおり。空行は 1 行。文末に改行を付けない。改行は LF。

```
CodeView の「変更のレビュー」で、次の {k} 件を差し戻し・依頼にした。修正してほしい。

対象の変更
- ブランチ: {B}
- 先端のコミット: {tip12}
- ベース: {base}（分かれた所 {mb12}）
- worktree: {W}
- 判断: 全 {total} 件のうち、承認 {a} 件、差し戻し・依頼 {k} 件、保留 {h} 件

{項目のまとまり 1}

{項目のまとまり 2}

進め方
- 同じブランチ（{B}）で修正し、コミットする。
- spec を直したら、テストを生成し直す。
- 修正の後に、対象の画面で jsonui-test verify run と jsonui-test verify mutate を実行し、記録を更新する。
- マージはしない。終わったら、何を直したかを項目の番号ごとに報告する。
```

- `{k}` = `input.items.count`、`{total}`・`{a}`・`{h}` = `input.total`・`approved`・`held`。
- `{tip12}`・`{mb12}` = `tip`・`mergeBase` の先頭 12 桁。`{B}` = `safeRefName(branch)`、`{base}` = `safeRefName(base)`。
- `- ベース:` の行は `base` が空でないときだけ。`- worktree:` の行は、`worktree != nil` で `safeAbsPath` を通るときだけ。
- `kind == .uncommitted` のとき:「対象の変更」の中身は `- 未コミットの変更`、（あれば）`- worktree: {W}`、`- 判断: …` の 3 行だけ。「進め方」の 1 行目は `- 同じ作業ツリーで修正する。コミットするかどうかは、元の依頼に従う。` にし、残りは同じ。
- `kind == .unpushed` のとき:「対象の変更」の 1 行目を `- ブランチ: {B}（上流にまだ push していないコミット）` にし、`- ベース:` の行は `- 上流: {base}（分かれた所 {mb12}）` にする（`{B}` は T、`{base}` は上流の名前）。`- worktree:` の行はメインのチェックアウトのパス。「進め方」は `.branch` と同じ（push は頼まない）。

項目のまとまりは、`input.items` の順に `[1]`、`[2]` … と番号を振る（指示文の中の通し番号）。1 つのまとまりの行:

```
[{i}] {種類} — {判断の語}
- 画面: {screen}
- 場所: {spec.path}:{spec.line}
- 対象: {対象}
- コード: {path}:{line}（{プラットフォーム}）
- 依頼: {依頼の文}
```

- `- 画面:` は `screen` が空でないとき。`safePath(screen)`。`"_app"` のときは `- 画面: アプリ全体`。
- `- 場所:` は `spec != nil` で `safePath(spec.path)` を通るとき（通らなければ行を書かず `hidden` を 1 増やす）。`spec.line == 0` なら `:{line}` を付けない。
- `- 対象:` は `subject` から作る（下の表）。`.other` のときは書かない。
- `- コード:` は `code` の先頭 `VAct.refsPerItem` 件を 1 件 1 行。`{プラットフォーム}` は `platform` が `ios` → `iOS`、`android` → `Android`、`web` → `Web`。それ以外（空を含む）なら括弧ごと省く。残りがあれば最後に `- ほか {m} か所（jsonui-test verify status で一覧できる）`。

`{対象}`:

| `subject` | 文 |
|---|---|
| `.row(method)` | `spec != nil` なら `branchContracts.methods.{method} の分岐（上の場所の行）`。`spec == nil`（変更後の木に行が無い。削除された行）なら `branchContracts.methods.{method} の分岐（変更前の spec にあり、変更後には無い）` |
| `.exclusion(method, op, status)` | `branchContracts.methods.{method}.excludedOutcomes の api.{op} の {status}` |
| `.unreached(op)` | `branchContracts.unreachedOps の api.{op}` |
| `.note(method)` | `branchContracts.methods.{method} の note の行` |
| `.method(m)` | `branchContracts.methods.{m}` |
| `.unitCase(target, name)` | `unitContracts の {target} のケース {name}` |
| `.api(verb, path)` | `{verb} {path}` |
| `.screen` | `この画面の spec の全体` |
| `.baseline(spec)` | `contracts の baseline のファイルの {spec}`（`{spec}` は `safePath`） |
| `.rule(id)` | `apiOutcomeRules の {id}` |
| `.part(kind, name)` | `{name}（{kind}）`。`kind == "api"` のときは `name` を最初の空白で分け、`safeVerb` と `safeApiPath` で検査する。それ以外は `safeKey`。`{kind}` は `safePartKind` |
| `.file(path)` | `{path}`（`safePath`） |
| `.condition(name)` | `branchContracts.conditions.{name}` |

`{種類}` は `category` で決まる（V3 の `VCategory.label` と同じ文字列）。`{判断の語}` と `{依頼の文}` は `rule`（章 04 の 7.8 の規則の記号）で決まる。組は章 04 の 8.3 の判断のボタンの表と同じで、`{判断の語}` は、そのボタンの `d` の文言が「差し戻し」で始まるものは `差し戻し`、ほかは `依頼`。

| `rule` | `{種類}` | `{判断の語}` | `{依頼の文}` |
|---|---|---|---|
| `B1`・`B3` | `テストなし・失敗` | `依頼` | `この対象は、テストが無いか、最新の実行で失敗している。テストが無いなら生成し直し、失敗しているなら原因を調べて直す。対象のプラットフォームすべてで成功させ、実装と spec のどちらを直したかを報告する。` |
| `B2` | `テストなし・失敗` | `依頼` | `この操作のレスポンスに、どの分岐にも対応していないステータスがある。spec に分岐を足してテストを追加するか、理由を付けて検証対象外にする。どちらにしたかを報告する。` |
| `E1`・`E8` | `検証対象からの除外` | `差し戻し` | `この変更は、検証の対象を減らしている。これを認めない。spec を変更前の定義に戻し（削除された分岐を復元する）、テストを生成し直して、対象のプラットフォームすべてで成功させる。` |
| ほかの `E`（`E2`〜`E7`、`E9`〜`E14`） | `検証対象からの除外` | `差し戻し` | `この変更は、検証の対象を減らしている。これを認めない。spec を変更前の定義に戻し、テストを生成し直して、対象のプラットフォームすべてで成功させる。` |
| `N1`・`N2` | `検証なしの実装` | `依頼` | `この実装には、検証が無い。必要な分岐なら、spec に定義（unitContracts のケース、または branchContracts の分岐）を足してテストを追加する。不要な分岐なら、実装から削除する。どちらにしたかを報告する。` |
| `N3`・`N4` | `検証なしの実装` | `依頼` | `この実装は変更されたが、変更後の内容でテストを実行した記録が無い。対象の画面で jsonui-test verify run と jsonui-test verify mutate を実行し、記録を更新する。失敗した行があれば原因を直し、何を直したかを報告する。` |
| `X1`〜`X4` | `期待結果の変更` | `差し戻し` | `この期待結果の変更を認めない。spec を変更前に戻し、実装とテストもそれに合わせて戻す。` |
| `W1` | `テストが効いていない（既存）` | `依頼` | `この対象のテストは、実装にバグを入れても失敗しない。spec の then に、バグで結果が変わる項目のアサーションを足し、テストを生成し直す。その後 jsonui-test verify mutate で検出されることを確かめる。` |
| `A1`〜`A4` | `分岐の追加` | `差し戻し` | `この追加を認めない。spec から削除し、対応する実装とテストも削除する。` |
| 上のどれでもない（V3 が新しい規則を足したなど） | `category` の `VCategory.label` | `依頼` | `この項目を確認し、必要な修正をして、何をしたかを報告する。` |

「変更前の定義」は、相手が `{mb12}` のコミットの同じファイルで読める（対象の変更の「分かれた所」）。

### 5.4 マージの依頼（`VVerb.mergeRequest`）のテンプレート

```
CodeView の「変更のレビュー」で、次の変更のレビュー項目をすべて判断した。差し戻し・依頼は無い。この変更をマージしてほしい。

対象の変更
- ブランチ: {B}
- 先端のコミット: {tip12}
- ベース: {base}
- worktree: {W}
- 判断: 全 {total} 件のうち、承認 {a} 件、保留 {h} 件

進め方
- このリポジトリの通常の手順（プルリクエスト）でマージする。
- 先端のコミットが上と違うときは、マージせずに、レビューの後に足した内容を報告する。
- マージ先と衝突するときは、解決せずに報告する。
- マージが終わったら、プルリクエストの番号とマージコミットを報告する。
```

`- ベース:`・`- worktree:` の行の条件は 5.3 と同じ。

### 5.5 大きさの上限と、超えたとき

上限は章 08 のサーバーと同じ: 指示文 20,000 文字（`VAct.maxChars`。`text.unicodeScalars.count` で数える。`text.count` は書記素の数で、違う値になる）、JSON のボディ 128,000 バイト（`VAct.maxBody`）。

`func buildInstruction(_ verb: VVerb, _ input: VInstructionInput) -> VInstruction` の手順:

1. 5.3（または 5.4）の形で文を作る（full）。CR があれば除き、改行を LF にそろえる。
2. `fits(text)` = `text.unicodeScalars.count <= VAct.maxChars` かつ、8.3 の方法で作った JSON のボディ（`id` と `sessionId` は 36 文字の仮の値で数える）のバイト数 `<= VAct.maxBody`。
3. `fits(full)` なら `form = .full`。
4. そうでなければ compact の形を作る: 各項目から `- コード:` と `- ほか … か所` の行を除き、その項目にそれらの行が 1 つでもあったなら `- 依頼:` の前に `- コードの位置は省いた（jsonui-test verify status で確かめる）` を 1 行足す。`fits(compact)` なら `form = .compact`、`text = compact`。
5. それでも入らなければ `form = .over`、`text = full`。**送信しない**。確認ダイアログは開くが、送るボタンは無く、`指示文をコピー` だけが押せる（7.4 の copy-only、コード `too-long`）。
6. 5.2 の最後の検査を行う。当たれば `form = .bad`（copy-only、コード `bad-text`）。

compact で送るときは、ダイアログに注記を出す（6.4 の `compact`）。項目の途中で文を切ることはしない。

### 5.6 例（会員登録の画面）

レビュー項目 5 件のうち、1 件目（検証対象からの除外、規則 E4）と 2 件目（検証なしの実装、規則 N1）を差し戻し・依頼、2 件を承認、1 件を保留にしたときの指示文。`{TIP12}`・`{MB12}`・`{W}` は実際の値が入る（`{W}` は 14.2 の `wt` の絶対パス）。この文は `tools/fixtures/actions/fix-2.txt` に同じ形（3 つの `{…}` を残したまま。末尾に改行を付けない）で置き、試験で値を入れてから 1 バイトずつ比べる（14.6）。

```
CodeView の「変更のレビュー」で、次の 2 件を差し戻し・依頼にした。修正してほしい。

対象の変更
- ブランチ: feat/register-409
- 先端のコミット: {TIP12}
- ベース: main（分かれた所 {MB12}）
- worktree: {W}
- 判断: 全 5 件のうち、承認 2 件、差し戻し・依頼 2 件、保留 1 件

[1] 検証対象からの除外 — 差し戻し
- 画面: register
- 場所: docs/screens/json/register.spec.json:212
- 対象: branchContracts.methods.onSubmit.excludedOutcomes の api.createUser の 500
- 依頼: この変更は、検証の対象を減らしている。これを認めない。spec を変更前の定義に戻し、テストを生成し直して、対象のプラットフォームすべてで成功させる。

[2] 検証なしの実装 — 依頼
- 画面: register
- 対象: EmailNormalizer（helper）
- コード: web/src/util/EmailNormalizer.ts:9（Web）
- コード: web/src/util/EmailNormalizer.ts:14（Web）
- 依頼: この実装には、検証が無い。必要な分岐なら、spec に定義（unitContracts のケース、または branchContracts の分岐）を足してテストを追加する。不要な分岐なら、実装から削除する。どちらにしたかを報告する。

進め方
- 同じブランチ（feat/register-409）で修正し、コミットする。
- spec を直したら、テストを生成し直す。
- 修正の後に、対象の画面で jsonui-test verify run と jsonui-test verify mutate を実行し、記録を更新する。
- マージはしない。終わったら、何を直したかを項目の番号ごとに報告する。
```

同じ変更で、全 5 件のうち承認 4 件・保留 1 件にし、マージの方式がプルリクエスト方式だったときのマージの依頼（`tools/fixtures/actions/merge-request.txt`。同じく 2 つの `{…}` を残し、末尾に改行を付けない。14.6 の `request-merge`）:

```
CodeView の「変更のレビュー」で、次の変更のレビュー項目をすべて判断した。差し戻し・依頼は無い。この変更をマージしてほしい。

対象の変更
- ブランチ: feat/register-409
- 先端のコミット: {TIP12}
- ベース: main
- worktree: {W}
- 判断: 全 5 件のうち、承認 4 件、保留 1 件

進め方
- このリポジトリの通常の手順（プルリクエスト）でマージする。
- 先端のコミットが上と違うときは、マージせずに、レビューの後に足した内容を報告する。
- マージ先と衝突するときは、解決せずに報告する。
- マージが終わったら、プルリクエストの番号とマージコミットを報告する。
```

---

## 6. 送信先のセッション

### 6.1 受け取れるセッションの規則

スナップショット（`GET /api/snapshot`）の `sessions[]` の 1 件について、viz のサーバーと同じ規則で判定する（`jsonui-cli: jui_tools/jui_cli/viz/ingest.py:1744-1763`）。

```swift
extension VizSession {
    /// プロンプトを受け取れる
    var takesPrompt: Bool {
        status != "ended" && ((cli == VAct.daemonCli && prompt) || (relay && prompt && (launch == "dev" || launch == "channels")))
    }
    /// 受け取れない理由のコード。受け取れるなら nil
    var cannotCode: String? {
        if status == "ended" { return "session-ended" }
        if cli == VAct.daemonCli { return prompt ? nil : "daemon-offline" }
        if !relay { return "no-relay" }
        if !prompt { return "old-plugin" }
        if launch != "dev" && launch != "channels" { return "launch" }
        return nil
    }
}
```

コードと画面の文（一覧の行、ダイアログの注記で使う）:

| コード | 画面の文 |
|---|---|
| `session-ended` | `終了している` |
| `no-relay` | `viz から指示を受け取る設定になっていない` |
| `old-plugin` | `jui-viz のプラグインが古く、指示を受け取れない` |
| `launch` | `チャンネルを指定して起動していないので、指示が届かない` |
| `daemon-offline` | `viz とつながっていない` |

`cli == VAct.daemonCli` のセッション（3.6）は、viz のデーモンが受け取りを返すセッションで、記録がトランスクリプトの置き場所に無い（9.1）。`prompt` は viz がそのセッションとつながっているかを表す。

セッションの状態の語（いまのビューアの語。`Sources/App.swift:421-433`、`Sources/Nav.swift:522`）: `idle` → `待機`、`busy` → `作業中`、`waiting` で `waitingFor == "question"` → `回答待ち`、それ以外の `waiting` → `許可待ち`、`ended` → `終了`。

セッションの表示名 `displayName(_ s: VizSession)`: `title` が空でなければ `title`、空なら `label`、それも空なら `セッション`。40 文字を超えたら先頭 39 文字 + `…`。画面に出すだけで、指示文には入れない。

サブエージェントには送れない（viz は親のセッションの UUID しか受け付けない）。`VActionAuthor.viaAgent` が真の作り手は、`sessionId`（親のセッション）を宛先にする。

セッションの UUID は `^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$` に合うものだけを使う（合わないものは候補から外す。トランスクリプトのパスを組み立てるため）。

### 6.2 候補と既定の送信先

```swift
struct VCandidate { let session: VizSession; let author: VActionAuthor?; let cannot: String? }
struct VTargetChoice {
    enum Note: String { case isAuthor = "author", viaParent = "via-parent", authorEnded = "author-ended",
                        authorCannot = "author-cannot", noAuthor = "no-author", manyAuthors = "many-authors" }
    var target: VizSession?        // 既定の送信先。nil = 選ぶ必要がある、または送れる相手がいない
    var note: Note
    var candidates: [VCandidate]   // 一覧に出す順
}
func resolveTarget(change: VActionChange, viz: Viz, project: Project) -> VTargetChoice
```

手順:

1. `live` = `viz.sessions` のうち、UUID の形が正しく、`status != "ended"` で、次のどれかに当てはまるもの: (a) `projectId == project.id`、(b) `Viz.expand(cwd)` が `project.top` と同じか `project.top + "/"` で始まる、(c) `change.worktree` があり、`Viz.expand(cwd)` がそれと同じかその下。
2. `authors` = `change.authors` を順に見て、`viz.sessions` の**全体**（プロジェクトで絞らない。V3 がトレーラーなどで決めた相手なので）から、同じ `sessionId` で UUID の形が正しく `status != "ended"` のものを探したもの（同じセッションが 2 度出たら最初の 1 つ）。
3. `good` = `authors` のうち `takesPrompt` のもの。
4. 既定の送信先と注記:
   - `change.authors` の先頭（V3 が決めた作り手）が `good` にある → `target = それ`。その `viaAgent` が真なら `note = .viaParent`、偽なら `.isAuthor`。
   - そうでなく、`good` が 1 つ以上ある（残っているのは、編集の記録から挙がった候補）→ `target = nil`、`note = .manyAuthors`（一覧から人が選ぶ）。
   - `good.isEmpty` で `change.authors.isEmpty` → `target = nil`、`note = .noAuthor`。
   - `good.isEmpty` で `authors.isEmpty`（作り手はいるが、どれも `viz.sessions` に無いか `ended`）→ `target = nil`、`note = .authorEnded`。
   - `good.isEmpty` で `authors` が空でない → `target = nil`、`note = .authorCannot`。
5. `candidates` の順: (1) `good`（`change.authors` の順）、(2) 作り手でない `live` のうち `takesPrompt` で `status == "idle"`、(3) 同じく `busy`・`waiting`、(4) 受け取れないもの（`authors` のうち `good` でないものが先、続けて `live` のうち `takesPrompt` でないもの）。同じ組の中はスナップショットの順。

### 6.3 送信先を選ぶ一覧

`target == nil` で、`candidates` に受け取れるものが 1 つでもあるとき、または確認ダイアログで `s` を押したときに出す。いまの `Overlay`（`Sources/App.swift:123`）を使う。出す前に、開いている確認ダイアログを `VActions.parked` に移す（7.1）。

- `Overlay(kind: "vsession", title: "送信先のセッションを選ぶ", withInput: false, hintText: KeyHints.vsession)`（既定のキーでは `↑↓ / j k で選ぶ · Enter で決める · Esc でやめる`。キーは表から取る（03 の 3.5.5））
- 行は `candidates` の順。1 行の高さ 38 pt。2 行の文:
  - 1 行目: 表示名（`Fonts.ui`、`Pal.fg`。作り手は `Fonts.uiBold`）、続けて 2 つの空白と UUID の先頭 8 桁（`Fonts.uiMono`、`Pal.comment`）
  - 2 行目（先頭に空白 4 つ、`Fonts.uiSmall`、`Pal.comment`）: 状態の語。作り手なら ` · この変更を作ったセッション`。受け取れないなら ` · 送れない: {6.1 の画面の文}`
  - 受け取れない行は 1 行目も `Pal.comment` で描く。
- Enter: 受け取れる行なら、`onDismiss = nil` にしてから `closeOverlay()` し、そのセッションを送信先にして、`parked` を `presentConfirm` で出し直す（8.2 の 8 へ）。受け取れない行なら `NSSound.beep()` だけ。
- 選ばずに閉じた（Esc、`q`、`p`、外側のクリック）ときは `onDismiss` が呼ばれる（`}`・`{` はこの一覧では何もしない。2.2）: 送信先が決まっていた（`s` から来た）なら元の送信先のまま確認ダイアログに戻る。決まっていなかったなら、`parked` を copy-only（コード `no-target`）の形にして出し直す。どちらも `presentConfirm` で出す（`onDismiss` は `closeOverlay` の最後に呼ばれるので、scrim とフォーカスはこの後で正しく付く。2.2）。
- 最初に選ばれている行は先頭。

### 6.4 ダイアログに出す注記と警告

送信先が決まった時点で、次の行を上から順に作る（当てはまるものだけ）。`⚠` の付く行は警告（`Pal.wait`）、付かない行は注記（`Pal.comment`）。右の列はログの `warn=` に出すコード。`{HH:mm}` は `vDateText(_, "HH:mm")`。

| 条件 | 行 | コード |
|---|---|---|
| `note == .viaParent` | `この変更はサブエージェントが作った。親のセッションに送る` | `via-parent` |
| 送信先が `change.authors` にあるが、先頭ではない（候補から選んだ） | `この変更を編集した記録のあるセッション（作ったセッションの候補）に送る` | `candidate` |
| 送信先が `change.authors` に無く（一覧から選んだ）、`note == .noAuthor` | `⚠ この変更を作ったセッションが分からない。選んだセッションに送る` | `no-author` |
| 送信先が `change.authors` に無く、`note` がそれ以外 | `⚠ この変更を作ったセッションではない。変更の経緯を知らないセッションに送る` | `not-author` |
| 送信先が `change.authors` の先頭でない、または送信先が無い（copy-only の `no-target`）ときで、`change.authors` の先頭が `viz.sessions` に無いか `ended` | `この変更を作ったセッションは終了している` | `author-ended` |
| 同じときで、`change.authors` の先頭が `viz.sessions` にあって `ended` でなく、受け取れない | `この変更を作ったセッションには送れない（{そのセッションの、6.1 の画面の文}）` | `author-cannot` |
| 送信先の `status == "busy"` | `⚠ 相手は作業中。指示は、いまの作業の途中で読まれる` | `busy` |
| `status == "waiting"` で `waitingFor == "question"` | `⚠ 相手は回答待ち。質問に答えるまで読まれないことがある` | `waiting-question` |
| それ以外の `status == "waiting"` | `⚠ 相手は許可待ち。許可を出すまで読まれないことがある` | `waiting-permission` |
| 同じ内容の記録（8.2）があり、その `state` が `sent`・`arrived`・`unconfirmed` | `⚠ 同じ指示を {HH:mm} に送っている（{状態}）。もう一度送ると、相手に 2 回届くことがある`。`{状態}` は記録の `state` から: `sent`・`unconfirmed` → `到着は未確認`、`arrived` → `届いた`。送信はできる | `resend` |
| 同じ内容の記録があり、その `state` が `posting`・`unknown`（前の送信が届いたかが、まだ分からない） | `⚠ 同じ指示を {HH:mm} に送った結果がまだ分からない。届いたかを確かめている。結果が出てから送り直す`。実行するボタンは押せない（`primary=off`） | `resend-wait` |
| `form == .compact` | `指示文が長いので、位置の一覧を省いた形で送る（{fullChars} 文字 → {chars} 文字）` | `compact` |
| `hidden > 0` | `表示できない名前が {hidden} か所ある（行番号で指している）` | `hidden` |

作業中・待機中のセッションに届いた文がいつ読まれるかは、viz の側でも保証が無い（作業中のセッションでは、ターンの途中の入力として記録される。許可待ち・回答待ちのときの動きは計測されていない）。だから止めずに警告を出し、送った後は 9 節の方法で届いたことを確かめる。

---

## 7. 確認ダイアログ `VConfirm`

### 7.1 置き方

`VConfirm` は `Plate` の子クラス（`Overlay` と同じ見た目の板）。ウィンドウの中に、`scrim` の上に置く。`Overlay` とは同時に出さない。**`begin` が始まった時（ダイアログの形が決まる前の確かめの間）から、`scrim` だけを先に出す**（板はまだ無い）。確かめの間のキーとクリックは、ウィンドウが飲む（キーは警告音、`scrim` のクリックは何もしない）。飲まないと、確かめの間に一覧やタブをクリックしてページやプロジェクトを替えられ、その上にダイアログが出る。ダイアログを出さずに終わる道（プルリクエスト方式で断る、busy で断る）では、`scrim` を外す。**キーを飲むのは、`busy` で、板も一覧（`Overlay`）も出ていない間だけ**（`busy` だけで判定すると、送信先の一覧が出ている間のキーも全部飲んでしまい、一覧をキーで使えない）。マージの後の読み直し（`afterMerge`）と、失敗して閉じた後の読み直しは、表示中のプロジェクトではなく、その変更のプロジェクト（`projectId`）について行う。

```swift
// MainController（Sources/App.swift:894 の後ろ）
func confirmFrame(_ v: VConfirm) -> NSRect {
    let b = root.bounds
    let w = min(760, b.width - 80)
    let h = min(v.neededHeight(width: w), b.height - 82)
    return NSRect(x: (b.width - w) / 2, y: 52, width: w, height: h)
}
func presentConfirm(_ v: VConfirm) {
    closeOverlay()
    confirm?.removeFromSuperview()
    confirm = v
    scrim.frame = root.bounds
    root.addSubview(scrim); root.addSubview(v)
    v.isHidden = false
    v.frame = confirmFrame(v)
    window.makeFirstResponder(v)
    scheduleRelief()
}
func closeConfirm() {
    guard let v = confirm else { return }
    v.removeFromSuperview(); confirm = nil
    scrim.removeFromSuperview()
    window.makeFirstResponder(focus == .code ? code.focusView : nav.outline)
    scheduleRelief()
}
```

送信先を選ぶ一覧（6.3）を出す間は、`closeConfirm()` はせず、`VConfirm` を画面から外して（`removeFromSuperview()`、`confirm = nil`）`VActions.parked` に持つ（モデル・状態・`armedAt` はそのまま）。scrim は一覧が使うので、一覧を出す関数がそのまま足し直す。一覧から戻るとき（6.3 の Enter と `onDismiss`）は、`parked` を取り出して `presentConfirm` で同じ物を出し直し、`parked = nil` にする。`presentConfirm` は `isHidden = false` を入れるので、どこかで隠した物も必ず見える状態で戻る。`busy` が終わるとき（閉じる・キャンセル）は `parked = nil`。

`VConfirm` は `clipsToBounds = true`、`layer.cornerRadius = 10`、`layer.borderWidth = 1`、`color = Pal.overlay`、枠の色は `updateLayer` で `Pal.overlayBorder`（`Overlay` と同じ。`Sources/App.swift:146-148, 186`）。`acceptsFirstResponder` は true（キーは `handleInput` → `KeyInput`（dialog の文脈。OS の繰り返しはここで見る）→ `act` → `VConfirm.perform(a)` と渡る。7.5）。

### 7.2 色と文字

| 名前 | 暗い見た目 | 明るい見た目 | 使う所 |
|---|---|---|---|
| `Pal.overlay` | `#25272D` | `#FFFFFF` | 板の地 |
| `Pal.overlayBorder` | `#50535D` | `#8C959F` | 板の枠、白いボタンの枠 |
| `Pal.fg` | `#DCDDE1` | `#1F2328` | 題、値、文 |
| `Pal.comment` | `#9AA3B0` | `#5D6C79` | ラベル、注記、下の案内 |
| `Pal.chromeLine` | `#33353C` | `#D8DCE1` | 題の下の線、箱の枠 |
| `Pal.bgCur` | `#292B31` | `#F2F4F7` | 指示文・コマンドの箱の地 |
| `Pal.wait` | `#E3B341` | `#9A6700` | 警告（⚠ の行） |
| `Pal.mDel` | `#F85149` | `#CF222E` | 失敗（✗ の行、エラーの 1 行） |
| `Pal.mAdd` | `#3FB950` | `#1A7F37` | 確かめて通った項目の ✓ |
| `Pal.mMod` | `#58A6FF` | `#0969DA` | 選んでいるボタンのフォーカスリング |
| `Pal.chip` | `#30333A` | `#E6E9EE` | 押せないボタンの地 |
| `Pal.bg` | `#1E1F24` | `#FFFFFF` | 実行するボタンの文字（地は `Pal.fg`。モックの黒いボタン） |

どれも既存の `Pal`（`Sources/Base.swift:72-112`）の色で、新しい色は足さない（決定 I15。パレットは章 03 のもの 1 つで、黒いボタンは `Pal.fg` と `Pal.bg`）。

文字: 題 `Fonts.uiBold`（12.5 pt・semibold）、値と行 `Fonts.ui`（12.5 pt）、ラベル・注記・案内 `Fonts.uiSmall`（11 pt）、箱の中 `Fonts.code`（13 pt の等幅、行の高さ 20 pt、語で折り返す）、ボタン `Fonts.uiBold`。

### 7.3 中身と配置

```swift
final class VConfirm: Plate {
    struct Field { let label: String; let value: String }
    struct Line { enum Tone { case note, warn, ok, bad, skip }; let tone: Tone; let text: String }
    struct Model {
        var verb: String            // fix | merge-request | merge | link（ログと試験に出す。link は 12 の 4.9）
        var mode: String            // send | resend | copy-only | blocked | run | disabled（ログと試験に出す名前）
        var warn: [String]          // lines のうち警告・注記のコード（6.4、10.2）。行の順
        var bad: String             // copy-only・blocked・disabled の理由のコード。無ければ ""
        var title: String
        var fields: [Field]
        var lines: [Line]
        var boxLabel: String
        var box: NSAttributedString // 箱の中身。コピーと dump は box.string を使う
        var footnote: String
        var primary: String?        // nil = 実行するボタンなし
        var copy: String?           // nil = コピーのボタンなし
        var cancel: String          // "キャンセル" か "閉じる"
        var hint: String
        var canPick: Bool           // s で送信先を選べる
        var check: String? = nil    // チェックボックスの文（脚注の行に置き、脚注は出さない）。nil = 無し。12 の 4.9 のリンクの窓だけ
        var focusPrimary = false    // 開いた時に実行するボタンを選ぶ。12 の 4.9 のリンクの窓だけ（7.5）
    }
    var model: Model { didSet { rebuild() } }
    var status: Line? { didSet { applyStatus() } }            // 進み具合・エラーの 1 行。状況のラベルの文字を入れ替える
    var primaryEnabled = true { didSet { if primaryEnabled && !oldValue { armedAt = Date() }; refreshButtons() } }
    var executing = false { didSet { refreshButtons() } }     // 実行中: どのボタンも押せず、Esc も効かない
    var onPrimary: (() -> Void)?, onCancel: (() -> Void)?, onCopy: (() -> Void)?, onPick: (() -> Void)?
    private(set) var focus: Button = .cancel
    enum Button: String { case copy, cancel, primary }
    /// 実行できる状態になった時刻（出した時、実行するボタンが押せるようになった時、model.mode が変わった時、executing が真から偽に戻って実行するボタンが残っている時に入れ直す）
    private(set) var armedAt = Date()
    func neededHeight(width: CGFloat) -> CGFloat
    func key(_ e: NSEvent)
    func cancelFromOutside()        // scrim のクリック: executing でなければ onCancel
    func dump() -> String           // 試験用の 1 行（14.4）
}
```

描き方: `Plate` は `wantsUpdateLayer` が真（`Sources/Base.swift:397`）で `draw(_:)` が呼ばれないので、文字はすべて子のビューで出す。題・欄のラベルと値・行・箱のラベル・脚注・状況・案内は `NSTextField(labelWithString:)` の子（`attributedStringValue` で色と字を付ける）、箱は `OverlayScroll` の中の `NSTextView`、ボタンは `VButton`（自分の `draw(_:)` で描く `NSView`）。`rebuild()` は、`model` が変わるたびに子のラベルを作り直し（数が変われば足す・外す）、箱の `NSTextView` の中身を入れ替え、ボタンを作り直し、`focus` を `cancel` に戻し、`needsLayout` を立てる。`model.mode` が前と違えば `armedAt` を今にする。`applyStatus()` は状況のラベルの文字だけを入れ替える。`refreshButtons()` は各 `VButton` の押せる・押せないを入れ直して `needsDisplay` を立てる。配置は `layout()` で、下の表の位置に子の `frame` を置く。

箱の中身（`box`）は、`Fonts.code`・行の高さ 20 pt の段落で作る。色は、指定が無い所は `Pal.fg`。

座標は上が 0（`isFlipped`）。左右の余白 16 pt、中身の幅 `cw = 幅 − 32`。上から順に:

| 部分 | 位置（y は前の部分の下端から） | 大きさ | 描き方 |
|---|---|---|---|
| 題 | y = 12 | 高さ 20 | `model.title`、`Fonts.uiBold`、`Pal.fg` |
| 線 | y = 40 | 高さ 0.5、幅いっぱい | `Pal.chromeLine` |
| 欄（`fields` の数だけ） | 最初の行 y = 50、行の間隔 22。**欄の区画は 1 行 22 pt で数え、その下端は y = 50 + 22 × 欄の数**（最後の行の文字の下に 4 pt 残る。下の「行」「箱のラベル」は、この下端から測る） | 高さ 18 | ラベル: x = 16、幅 84、`Fonts.uiSmall`、`Pal.comment`。値: x = 108、幅 `cw − 92`、`Fonts.ui`、`Pal.fg`、1 行。入らなければ中ほどを `…` で縮める（段落の `lineBreakMode = .byTruncatingMiddle`） |
| 行（`lines` の数だけ） | 欄の下端 + 6 から、上から順に積む | 幅 `cw`、高さは文を幅 `cw` で折り返した高さ（1 行なら 18） | 先頭のマークと文。`note`: マークなし・`Pal.comment`・`Fonts.ui`。`warn`: 文の先頭に `⚠ ` が付いている・`Pal.wait`・`Fonts.uiBold`。`ok`: `✓ `（`Pal.mAdd`）+ 文（`Pal.fg`）。`bad`: `✗ `（`Pal.mDel`）+ 文（`Pal.mDel`）。`skip`: `– ` + 文（`Pal.comment`）。**切らずに折り返す** |
| 箱のラベル | 行の下端 + 10 | 高さ 16 | `model.boxLabel`、`Fonts.uiSmall`、`Pal.comment` |
| 箱 | ラベルの下端 + 4 | 幅 `cw`、高さ `boxH` | `OverlayScroll` の中に `NSTextView`（編集不可・選択可、`textContainerInset` 8×8、語で折り返す、横スクロールなし）。地 `Pal.bgCur`、枠 0.5 pt `Pal.chromeLine`、角の丸み 6 |
| 脚注 | 箱の下端 + 6 | 高さ 16 | `model.footnote`、`Fonts.uiSmall`、`Pal.comment`、1 行（入らなければ末尾を `…` で切る） |
| 状況の 1 行 | 脚注の下端 + 8 | 高さ 18 | `status`（色は `lines` と同じ規則、1 行、入らなければ末尾を `…` で切る）。無ければ空 |
| ボタンの列 | 状況の下端 + 10 | 高さ 28 | 下の規則 |
| 案内 | ボタンの下端 + 8 | 高さ 16 | `model.hint`、`Fonts.uiSmall`、`Pal.comment` |
| 下の余白 | 8 | | |

`neededHeight` = 50 + 22 × 欄の数 + （行があれば 6 + 行の高さの合計）+ 10 + 16 + 4 + `boxH` + 6 + 16 + 8 + 18 + 10 + 28 + 8 + 16 + 8。箱以外の高さは `198 + 22 × 欄の数 +（行があれば 6 + 行の高さの合計）`（欄 3 つで行が無ければ 264、欄 4 つで行が無ければ 286）。`boxH` = 箱の中身を幅 `cw − 16` で折り返した高さ + 16 を、64 以上・「`root` の高さ − 82 − 箱以外の高さ」以下に収めた値（下限 64 が優先）。中身が箱より長いときは箱の中で縦に送る。**箱の中身は省略しない**（全文が箱の中にある）。

行が多く、箱を 64 にしても「箱以外の高さ + 64」が「`root` の高さ − 82」を超えるときは、行を箱の先頭に移す: 行の領域は空にし（高さ 0、前の 6 も取らない）、箱の中身の先頭に、各行を同じマーク・同じ色で 1 行ずつ（`Fonts.ui` ではなく箱の字）置き、空行を 1 つ挟んでから元の中身を続ける。コピーの対象（7.5）は元の中身だけで、移した行は入れない。`model.lines` と `dump()` の `lines=` は変えない（移したかどうかは `dump()` の `moved=` に出す。14.4）。

ボタン（`VButton`: `NSView`、自分で描く）:

- 高さ 28、幅 = 文字の幅 + 28（最小 88）、角の丸み 6、文字は `Fonts.uiBold` で中央。
- 実行するボタン（`primary`）: 右端（x の右端 = 幅 − 16）。地 `Pal.fg`、文字 `Pal.bg`。押せないとき: 地 `Pal.chip`、文字 `Pal.comment`。
- やめるボタン（`cancel`）: 実行するボタンの左、間隔 8（実行するボタンが無ければ右端）。地なし、枠 1 pt `Pal.overlayBorder`、文字 `Pal.fg`。
- コピーのボタン（`copy`）: 左端（x = 16）。見た目はやめるボタンと同じ。
- 選んでいるボタン（`focus`）: ボタンの外側 2 pt に、太さ 2 pt・角の丸み 8 のフォーカスリング（`Pal.mMod`）。
- `executing` の間は 3 つとも押せない見た目（地 `Pal.chip`、文字 `Pal.comment`、フォーカスリングなし）。
- クリックは `mouseDown` で、押せるときだけそのボタンの動きをする。

### 7.4 形ごとの文言

`mode`（`VConfirm.Model.mode`）はログと試験に出す名前。同じ内容をもう一度送るとき（6.4 の `resend`・`resend-wait` の行があるとき）は、send と同じ見た目で `mode` だけ `resend` にする（`resend-wait` では実行するボタンを押せない）。

案内の文のキー（`← →`・`Enter`・`⌘Enter`・`y`・`Esc`・`s`）は既定。03 の 3.5.5 の型（`KeyHints.dialogPlain`・`dialogPrimary`・`dialogClosed`）で表から作る。

**send**（`fix`・`merge-request` を送れる）

| 部分 | `fix` | `merge-request` |
|---|---|---|
| 題 | `AI エージェントに修正を指示する` | `マージを依頼する` |
| 欄 1 `送信先` | `{表示名}  ·  {状態の語}  ·  {UUID の先頭 8 桁}`（確かめている間は `確かめている…`） | 同じ |
| 欄 2 `変更` | `{branch}  ·  {tip の先頭 7 桁}`（`.uncommitted` は `未コミットの変更`、`.unpushed` は `{branch}（未プッシュのコミット）  ·  {tip の先頭 7 桁}`） | 同じ |
| 欄 3 `内容` | `差し戻し・依頼 {k} 件（全 {total} 件）  ·  {grouped(chars)} 文字` | `マージの依頼  ·  {grouped(chars)} 文字` |
| 行 | 6.4 の行 | 6.4 の行 |
| 箱のラベル | `送る指示文（全文）` | 同じ |
| 箱 | `VInstruction.text`（全部 `Pal.fg`） | 同じ |
| 脚注 | `viz が先頭に、CodeView のレビュー画面からユーザーの操作で送ったことを示す 1 行を足して届ける。` | 同じ |
| ボタン | `指示文をコピー` / `キャンセル` / `送信する` | 同じ |
| 案内 | `← → で選ぶ · Enter で押す · ⌘Enter で送信する · y でコピー · Esc でキャンセル`（`canPick` なら末尾に ` · s で送信先を選ぶ`）。結果が出た後の形（ボタンが `もう一度送る` / `閉じる`）では `← → で選ぶ · Enter で押す · ⌘Enter でもう一度送る · y でコピー · Esc で閉じる` | 同じ |

**copy-only**（送れない。指示文は読めて、コピーできる）

- 題: `AI エージェントへの指示文（送信はできない）`（`merge-request` は `マージの依頼の文（送信はできない）`）
- 欄 1 `送信先`: `なし`。欄 2・欄 3、箱のラベル、箱、脚注は send と同じ
- 行の先頭に、理由の行を 1 つ足す（`bad`）。そのコードが、ログと試験の `code=`・`bad=` になる:

| コード | 行 |
|---|---|
| `no-actions` | `--no-actions で起動したので、送信しない` |
| `outside-sandbox` | `シナリオの実行中で、偽の受け口を指していないので、送信しない` |
| `no-viz` | `--no-viz で起動したので、送信しない` |
| `viz-missing` | `viz が動いていない（server.json を読めない）` |
| `viz-unreachable` | `viz につながらない（ポート {port}）` |
| `no-target` | `送れるセッションがない` |
| `too-long` | `指示文が長すぎて送れない（{grouped(fullChars)} 文字。上限 20,000 文字）。項目を分けて判断するか、指示文をコピーして渡す` |
| `bad-text` | `指示文に使えない文字がある` |

- ボタン: `指示文をコピー` / `閉じる`（実行するボタンなし）
- 案内: `Enter で押す · y でコピー · Esc で閉じる`

**blocked**（開けたが、進めない。箱は空で高さ 64、箱のラベルと脚注も空）

- 題: `指示できない`、欄は send と同じ（欄 1 は `なし`）、行（`bad`）: `レビューの後にブランチが進んだ（{tip7} → {now7}）。変更を読み直してから判断する`、ボタン: `閉じる`、案内: `Esc で閉じる`。コード `stale-tip`。

マージの 3 つの形（run・blocked・disabled）は 10.4。

### 7.5 キー

キーの道は `handleInput` → `KeyInput`（dialog の文脈。実行中は `dialog.executing`。OS の繰り返しはここで見て、繰り返しの印の無い操作のものは落とす。03 の 3.5.4、15.5）→ `act` → `VConfirm.perform(a)`（I2b から）。確認ダイアログが出ている間の押しは、いつも `true` を返す（下の画面にキーを渡さない）。規則（上から順。1 列目は操作の id。03 の 3.5）:

| id | キー | 動き |
|---|---|---|
| app.quit | ⌘Q（固定） | `NSApp.terminate(nil)`（止めるかどうかは 10.6 の `applicationShouldTerminate` が決める）。通常の起動ではメニューの「コード閲覧を終了」（`Sources/App.swift` の `buildMenu`（`keyEquivalent: "q"`））が先に受けて同じ所へ行くので、この行に来るのは、メニューを作らないシナリオの実行中だけ |
| — | （`executing` の間のその他のキー） | 何もしない |
| dialog.cancel | Esc（keyCode 53。固定） | `onCancel` |
| dialog.press・dialog.primary | Enter（36・76）で `e.isARepeat` | 何もしない（押しっぱなしの Enter は、受け口の `KeyInput` が文脈 `dialog` で落とす（I2b から。もとは `VConfirm.key` の `KeyResolve.dropped`）。`perform` の中ではない。次の行の守りは、dialog.press・dialog.primary の `perform` の中にある） |
| dialog.press・dialog.primary | Enter（⌘ の有無にかかわらず）で、`armedAt` から `VAct.enterGuardSec` 以内 | 何もしない（ボタンを押した Enter の続きで実行しないため） |
| dialog.primary | ⌘Enter | 実行するボタンがあって押せるなら `onPrimary`。それ以外は `NSSound.beep()` |
| dialog.press | Enter | 選んでいるボタンを押す（`copy` → `onCopy`、`cancel` → `onCancel`、`primary` → 押せるなら `onPrimary`、押せないなら beep） |
| dialog.next | →（124）・Tab（48） | 選んでいるボタンを右隣へ（右端なら左端へ）。無いボタン・押せない実行するボタンは飛ばす。押し続けると繰り返す（03 の 15.1） |
| dialog.prev | ←（123）・⇧Tab | 左隣へ（同様。押し続けると繰り返す。03 の 15.1） |
| dialog.down / dialog.up | ↓（125）・`j` / ↑（126）・`k` | 箱を 60 pt 下へ / 上へ送る |
| dialog.pageDown / dialog.pageUp | Space（49）・PageDown（121） / PageUp（116） | 箱を「箱の高さ − 40」だけ下へ / 上へ |
| dialog.top / dialog.bottom | Home（115）/ End（119） | 箱の先頭 / 末尾 |
| dialog.copy | `y`、⌘C | コピーのボタンがあれば `onCopy` |
| dialog.pickTarget | `s` | `model.canPick` なら `onPick` |
| dialog.toggleCheck | `c` | `model.check` があれば、チェックボックスを切り替える（12 4.9 のリンクの確かめの窓だけ） |
| — | 上のどの行にも合わないキー | ⌘・⌃・⌥ を外し、⇧ は残してもう一度探す（bare の戻り。03 の 3.5.4。`executing` の間は無い） |
| — | その他 | 何もしない |

開いた時に選ばれているボタンは、`cancel`（送信とマージのどの形でも）。Enter を 2 回続けて押しても実行にならない。例外は `focusPrimary` が真の窓（12 の 4.9 のリンクの窓だけ）で、`primary`（「開く」）を選ぶ。どちらも、Enter の守り（`VAct.enterGuardSec`）は同じ。

`onCopy` の動き: 箱の文（送信の形では指示文の全文、マージの形ではコマンドの 1 行だけ。7.3 で箱の先頭に移した行は入れない）を、通常の起動では `NSPasteboard.general` に、シナリオの実行中は `NSPasteboard(name: NSPasteboard.Name("local.jui.codeview.scenario"))` に入れる（試験が利用者のクリップボードを書き換えないため）。状況の 1 行に `指示文をコピーした（{grouped(chars)} 文字）`（マージの形では `コマンドをコピーした`）（`note`）を出し、`ACTION <verb> copy chars=<n> sha=<8 桁>`（コピーした文の `unicodeScalars.count` と sha256）をログに出す。ダイアログは閉じない。`grouped(n)` は 3 桁ごとに `,` を入れた数（`20,000`）。

---

## 8. 送信の流れ

### 8.1 状態と遷移

`VActions` は、同時に 1 つの操作だけを持つ（`busy`）。操作の状態:

```
idle ──begin──▶ preparing ──▶ ready ──送信する──▶ posting ──▶ sent ──▶（ダイアログを閉じる。9 節へ）
                   │            │  ▲                 │
                   │            │  └─s─ picking ◀────┤（session-ended のとき）
                   │            │                    └──▶ failed（ダイアログに理由。もう一度送る / 閉じる）
                   ├──▶ copy-only（閉じる・コピーだけ）
                   └──▶ blocked（閉じるだけ）
どの状態でも キャンセル・閉じる ──▶ idle
```

- `preparing`: ダイアログは出ているが、送信先を確かめている。実行するボタンは押せない。
- `picking`: 送信先を選ぶ一覧が出ている。
- `posting`: `executing = true`。
- 裏のスレッドの結果は、世代番号 `gen`（`begin` と `キャンセル` のたびに 1 増やす）が変わっていたら捨てる。

### 8.2 手順

`begin(.fix または .mergeRequest, input)`:

1. `busy` なら `ACTION refused reason=busy` を出して `NSSound.beep()`、戻る。`busy = true`、`gen += 1`。
2. `instr = buildInstruction(verb, input)`。ログ: `ACTION <verb> begin change=<key> kind=<branch|uncommitted|unpushed> items=<k> chars=<n> sha=<8 桁> form=<full|compact|over|bad>`。
3. `disabledCode(verb, change)` が nil でない → copy-only（コードはその値。`no-actions`・`outside-sandbox`・`no-viz` のどれか。11 節）を開く。ここで終わり（閉じたら `busy = false`）。
4. `instr.form` が `.over` → copy-only（`too-long`）、`.bad` → copy-only（`bad-text`）。ここで終わり。
5. send の形のダイアログを `preparing` で開く。状況の 1 行は `送信先を確かめている…`（`note`）。
6. 裏のスレッド（`DispatchQueue.global(qos: .userInitiated)`）で:
   1. `change.kind` が `.branch`・`.unpushed` なら `VGit.read(["rev-parse", "--verify", "-q", "refs/heads/\(branch)^{commit}"], in: repoDir)`。終了コード 0 で、出力（空白を除く）が `change.tip` と違う → `stale`。終了コードが 0 でない → `stale`（ブランチが無い。`now7` は `なし`）。
   2. `sv = Viz.readServer()`。ログ: `ACTION <verb> viz server=<ok|missing|malformed> port=<n|->`。
   3. `.ok` なら、新しい `Viz()` を作って `fetch()`（共有の `c.viz` は使わない。裏のスレッドから書き換えないため）。
7. メインスレッドで（`gen` が同じときだけ）:
   - （先端の確かめは、送信では `VChange.dir`（git が読める場所。O）で行う。`refs/heads` はそのリポジトリの全部のチェックアウトで共通なので、M が無くても確かめられる。`repoDir`（M）を使うのはマージだけ。M が無いからと確かめを飛ばすと、ブランチが進んでいても、古い先端を名指す指示が送られる。）
   - `stale` → blocked に切り替える。ログ `ACTION <verb> refused reason=stale-tip tip=<12 桁> now=<12 桁|none>`。`onChange?(projectId, key, true)`（V3 が変更を読み直す）。
   - `sv` が `.ok` でない → copy-only（`viz-missing`）。
   - スナップショットを取れない（`fresh.ok == false`）→ copy-only（`viz-unreachable`）。
   - `choice = resolveTarget(…)`。
     - `choice.target` がある → 送信先に決める。
     - 無くて、受け取れる候補がある → 一覧（6.3）を出す（`picking`）。
     - 受け取れる候補が無い → copy-only（`no-target`）。行に、`note` に応じた 6.4 の注記（`author-ended`・`author-cannot`）も足す。
8. 送信先が決まったら（`ready`）: 欄 1 を埋め、6.4 の行を入れ、`canPick` = 受け取れる候補が 2 つ以上、実行するボタンを押せるようにし（6.4 の `resend-wait` があれば押せないまま）、状況の 1 行を消す。ログ: `ACTION <verb> target session=<UUID> by=<author|picked> status=<idle|busy|waiting> take=yes`（`by` は、既定の送信先なら `author`、一覧で選んだなら `picked`）。
9. `キャンセル`（Esc、ボタン、外側のクリック）→ `ACTION <verb> cancel`、`closeConfirm()`、`parked = nil`、`busy = false`、`gen += 1`。
10. `送信する` → 8.3。

ダイアログの形が決まるたび（3・4・7・8、および送信先を選び直した後）に、1 行出す: `ACTION <verb> dialog mode=<send|resend|copy-only|blocked> code=<コード> warn=<6.4 のコードを , でつないだもの|->`。`mode` は、6.4 の `resend` か `resend-wait` の行があれば `resend`、無ければ `send`。`code=` は copy-only と blocked のときだけ付ける（blocked は `stale-tip`）。`warn=` には、警告と注記の両方のコードを、行の順に入れる。

「同じ内容の記録」（6.4 の `resend`・`resend-wait`）: この変更の記録のうち、`verb`・`sessionId`・`textSha256` が今回と同じで、`state` が `posting`・`sent`・`arrived`・`unknown`・`unconfirmed` のどれかのもの。いちばん新しい 1 つを使う。その `state` が `posting`・`unknown` なら `resend-wait`（送れない）、ほかは `resend`（警告だけで送れる）。`missing`・`failed`・`undelivered` の記録は数えない（届いていないので、警告なしで送り直せる）。

### 8.3 送る

`送信する` が押されたら:

1. `executing = true`、状況の 1 行 `送信中…`（`note`）。
2. `attempt` = 1 +（この変更の記録のうち、`verb`・`sessionId`・`textSha256` が今回と同じものの数）。
3. `id` = `UUID().uuidString.lowercased()`（36 文字。`^[A-Za-z0-9_-]{8,100}$` に合う）。**確認 1 回につき新しい id を 1 つ**作る。同じ id をもう一度使うのは、8.4 の自動のやり直し（返事が得られなかったときに、同じ内容で問い直す）だけ。
4. 記録を作る: `state = "posting"`、`code = ""`、`at` = 今（UTC の ISO 8601）、`tip = change.tip`。`records` に足す（11.2 の条件を満たせば `setAction`）。ログ `ACTION <verb> confirm id=<id> attempt=<n>`。
5. 裏のスレッドで:
   1. もう一度 `Viz.readServer()` と新しい `Viz().fetch()`。`server.json` を読めない → 結果 `failed`・コード `viz-missing`。スナップショットを取れない → 結果 `failed`・コード `viz-unreachable`。送信先のセッションが無い・`takesPrompt` でない → 結果 `failed`（コードはそのセッションの `cannotCode`、無ければ `session-ended`）。どの場合も POST しない。
   2. 到着の確認のために、送信先のトランスクリプトのパス（9.1 の `transcriptPath`。まだファイルが無いパスもありうる）と、いまの大きさ（バイト。ファイルが無ければ 0）を控える。`sentAt = Date()`。
   3. ボディを作る: `JSONSerialization.data(withJSONObject: ["id": id, "sessionId": sessionId, "text": text, "source": source], options: [.sortedKeys, .withoutEscapingSlashes])`（`vSendBody` の `source` の引数。`route.source`）。（日本語は `\u` にせず UTF-8 のまま出る。キーは 4 つちょうど。）
   4. `vizPost(sv, path: route.path, body: …)`。中で `httpSend(port: sv.port, method: "POST", path: path, headers: [("Origin", "http://127.0.0.1:\(sv.port)"), ("X-Jui-Viz-Token", sv.token), ("Content-Type", "application/json")], body: …, replyTimeout: VAct.replyTimeoutSec)` を呼ぶ。`method: "POST"` を書くのは `vizPost` の 1 行だけ。path は `/api/review/send` と `/api/call-command` のどちらか（ほかは送らずに失敗を返す）。`Host` は `httpSend` が書く。
   5. ログ: `ACTION <verb> post try=<1|2> status=<HTTP|0> fail=<none|connect|timeout|closed|malformed> state=<sent|undelivered|unknown|-> ms=<n>`。ログの行の形は `VRoute` で決める。レビューの行はこのまま（チャットの行は 12 章 4.7）。
   6. 8.4 の規則で、やり直すか、結果を決める。
6. メインスレッドで（8.5）: 記録を更新し、`executing = false`。

### 8.4 やり直しの規則（確認 1 回につき、自動のやり直しは次の 3 つだけ。それぞれ 1 回）

| 起きたこと | 動き |
|---|---|
| `status == 401` | `Viz.readServer()` を読み直す。ログ `ACTION <verb> token reread changed=<true\|false>`（`changed` = ポートかトークンが変わった）。変わっていたら、新しい値で同じ id を 1 回だけ送り直す（`try=2`）。変わっていない、または 2 回目も 401 → 結果 `failed`・コード `token` |
| `wrote == false` の失敗（`fail` が `connect`、または途中までしか書けなかった `closed`。どちらも「何も送っていない」として同じに扱う） | `Viz.readServer()` を読み直し、ポートが変わっていたら同じ id を 1 回だけ送り直す（`try=2`）。変わっていない → 結果 `failed`・コード `viz-unreachable` |
| `wrote == true` で `fail` が `timeout`・`closed`・`malformed` | `VAct.retryDelaySec` 待って、同じ id を 1 回だけ送り直す（`try=2`）。id が同じなので、1 回目が届いていても二重には届かず、保存済みの結果が返る。2 回目も同じ失敗 → 結果 `unknown`・コード `unknown-outcome` |

上の 3 つ以外で、自動で送り直すことはない。3 つを組み合わせても、1 回の確認で送る POST は最大 2 回。2 回目の答えは、種類が 1 回目と違っても、やり直しをせずに 8.5 の表で決める: `wrote == true` の `timeout`・`closed`・`malformed` は `unknown`・`unknown-outcome`、401 は `failed`・`token`、`wrote == false` の失敗は `failed`・`viz-unreachable`、ステータスがあればその行。

**1 回目を全部書き終えていたら、結果を「送れなかった」に下げない。** 1 回目が `wrote == true` で答えが無かった（`timeout`・`closed`・`malformed`）ときは、viz がその指示を受け取って届けているかもしれない。その後の 2 回目が `wrote == false`（viz が起こし直しの途中でつながらない）や 401・5xx で終わっても、結果は `unknown`・`unknown-outcome` にする（`failed` にすると、画面が「送れなかった」と言い、「もう一度送る」が新しい id で送って、エージェントに同じ指示が 2 回届く。1 回目の到着も確かめない）。2 回目が、この id についてのはっきりした答え（200 の結果、または「そのセッションは無い」の 404）のときだけ、その答えで決める。`unknown` のときは、1 回目の POST の時刻を `sentAt` にして到着の確かめ（9 節）を始める。

### 8.5 結果と画面

`httpSend` の答えから、結果（記録の `state`）とコード（`code`）を決める。`{line}` は答えのボディの最初の行（`HTTPReply.line`）。`error` は JSON の `error`。答えの文は章 08 のサーバーの文（`jsonui-cli: jui_tools/jui_cli/viz/ingest.py:1736-1763` の文を含む）で、ここでは部分一致で見分ける。答えの文とコードは `VPostWords` の組（`.review` はこの節の文とコード、`.chat` は 12 章 4.3）から取る。400 `unknown source` を `old-viz` にするのは `.chat` だけ。

| 答え | `state` | `code` | 画面の文（`<理由>`、ダイアログの状況の 1 行） |
|---|---|---|---|
| 200、JSON で `ok == true` かつ `state == "sent"` | `sent` | `ok` | （ダイアログを閉じる） |
| 200、`state == "undelivered"`。`error` に `no such session` を含む | `undelivered` | `session-ended` | `送信先のセッションが終了している。s で別のセッションを選ぶか、指示文をコピーして渡す` |
| 同、`error` に `no relay` | `undelivered` | `no-relay` | `相手は viz から指示を受け取る設定になっていない` |
| 同、`error` に `older than` | `undelivered` | `old-plugin` | `相手の jui-viz のプラグインが古く、指示を受け取れない` |
| 同、`error` に `not started with the channel` | `undelivered` | `launch` | `相手はチャンネルを指定して起動していないので、指示が届かない` |
| 同、`error` に `not connected` | `undelivered` | `daemon-offline` | `相手は viz とつながっていない` |
| 同、`error` に `have not been taken` | `undelivered` | `queue-full` | `相手が、前に送られた指示をまだ受け取っていない。少し待ってからもう一度送る` |
| 同、その他 | `undelivered` | `undelivered` | `viz が届けられないと答えた（{error の先頭 120 文字}）` |
| 200、`state == "unknown"` | `unknown` | `unknown-outcome` | `届いたかどうか分からない。相手のトランスクリプトで確かめている…` |
| 200 で JSON のオブジェクトとして読めない、`state` が 3 つのどれでもない、`id` が送った id と違う | `unknown` | `unknown-outcome` | 同上 |
| 405 で `{line}` が `POST only` でない | `failed` | `no-endpoint` | `この viz には CodeView から送信するためのエンドポイントがない（viz {version}）。jsonui-cli を更新する` |
| 400・403・415・421、上以外の 405 | `failed` | `rejected-{status}` | `viz が指示を受け付けなかった（{status}: {line}）` |
| 401（8.4 の後） | `failed` | `token` | `viz のトークンが合わない。viz を起動し直した直後なら、少し待ってからもう一度送る` |
| 404 で `{line}` に `session` を含む | `failed` | `session-ended` | `送信先のセッションが終了している。s で別のセッションを選ぶか、指示文をコピーして渡す` |
| 404 その他 | `failed` | `no-endpoint` | `この viz には CodeView から送信するためのエンドポイントがない（viz {version}）。jsonui-cli を更新する` |
| 409（同じ id が別の内容で使われている。id は確認ごとに新しいので、通常は起きない） | `failed` | `rejected-409` | `viz が指示を受け付けなかった（409: {line}）` |
| 413 | `failed` | `too-long` | `指示文が長すぎる（{grouped(chars)} 文字）。指示文をコピーして渡す` |
| 429（章 08 の今の形では、待ち行列が一杯のときは 200 の `undelivered` で返る。429 で返っても同じに扱う） | `failed` | `queue-full` | `相手が、前に送られた指示をまだ受け取っていない。少し待ってからもう一度送る` |
| 503 | `failed` | `not-ready` | `viz の準備ができていない（503）。少し待ってからもう一度送る` |
| 503 以外の 5xx（500〜599） | `unknown` | `unknown-outcome` | `viz がエラーを返した（{status}: {line}）。届いたかどうか分からない。相手のトランスクリプトで確かめている…` |
| その他のステータス | `failed` | `rejected-{status}` | `viz が指示を受け付けなかった（{status}: {line}）` |
| 8.3 の 5.1 で `server.json` を読めなかった | `failed` | `viz-missing` | `viz が動いていない（server.json を読めない）。viz を起動してから、もう一度送る` |
| 8.3 の 5.1、または 8.4 で決まった `viz-unreachable` | `failed` | `viz-unreachable` | `viz につながらない（ポート {port}）。viz を起動してから、もう一度送る` |
| 8.4 で決まった `unknown-outcome` | `unknown` | `unknown-outcome` | `viz から返事がない。届いたかどうか分からない。相手のトランスクリプトで確かめている…` |
| 8.3 の 5.1 で送信先が受け取れなくなっていた | `failed` | その `cannotCode` | 上の対応する文 |

`session-ended` の文の `s` は既定。03 の 3.5.5 の型（`KeyHints.sessionEnded`）。キーが無ければ、後ろは「指示文をコピーして渡す」だけになる。

ログ: `ACTION <verb> result state=<state> code=<code>`。記録の `state`・`code`・`httpStatus` を入れ、`detail` に、値を埋めた後の「画面の文」（`sent` は空）を入れる。

結果ごとのダイアログ:

- `sent`: `closeConfirm()`、`busy = false`。到着の確認を始める（9 節）。
- `unknown`: ダイアログは開いたまま、状況の 1 行に文（`warn`）。ボタンは `指示文をコピー` / `閉じる`（実行するボタンを外す）。到着の確認を始める（`sentAt` は 1 回目の POST の時刻）。**同じ指示をすぐ送り直せるようにはしない**（届いているかもしれないため）: ダイアログを閉じてページのボタンから開き直しても、記録が `unknown` の間は 6.4 の `resend-wait` で実行するボタンを押せない。到着の確認が `missing` になった後は、警告なしで送り直せる。`arrived`・`unconfirmed` になった後は、警告 `resend` を出したうえで送れる。**到着を確かめる手段が無い相手**（9.3 の 1: トランスクリプトのパスが取れない。codex のセッションなど）では、待っても分かることが増えないので、記録は `unknown` からすぐ `unconfirmed` になる。このときも、開いていたダイアログから実行するボタンは外れたままで、送り直すには、閉じてページのボタンから開き直し、警告 `resend`（「もう一度送ると、相手に 2 回届くことがある」）を読んだうえで押すことになる。「すぐ送り直せるようにはしない」は、到着の確認が動いている間の決まり。
- `undelivered`・`failed`: ダイアログは開いたまま、状況の 1 行に文（`bad`）。やめるボタンの文言を `閉じる` に変える（`unknown` のときも同じ）。
  - コードが `queue-full`・`not-ready`・`token`・`viz-missing`・`viz-unreachable` のとき: 実行するボタンの文言を `もう一度送る` に変える（押すと 8.3 を最初から。新しい確認なので、新しい id になる）。
  - `session-ended` のとき: `canPick` を真にし、`s` で一覧を出せる（受け取れる候補が残っていれば）。実行するボタンは押せない。
  - それ以外: 実行するボタンを外す。
- どの場合も `指示文をコピー` は押せる。
- ダイアログの中身を変えるたびに、`VConfirm.model` を入れ替える（`mode` は `send`・`resend` のまま）。`閉じる` で `ACTION <verb> close`、`closeConfirm()`、`parked = nil`、`busy = false`。

---

## 9. 到着の確認

viz の `sent` は「サーバーのメモリの待ち行列に入れた」という意味でしかない。相手に届いたことは、相手のトランスクリプトに現れたことで確かめる。ページが自分のプロンプトについて行っているのと同じ考え方で（`jsonui-cli: jui_tools/jui_cli/viz/web/js/55-history.js:994-1000, 1038-1046`）、何を一致とみるかは章 08 の取り決め（送った id）に従う。

チャットの到着と返事は 12 章 4.5・4.6 の `ChatWatch`。`VArrival` は変えない。

### 9.1 トランスクリプトの場所

`func transcriptPath(sessionId: String, cwd: String, project p: Project) -> String?`。`root = realpath(transcriptsRoot)`（解決できなければ nil を返す）。候補を順に見る。

1. `p.ai?.sessionPaths[sessionId]`（V3 がトランスクリプトの走査で作る表。章 04 の 5.2）。通常のファイルで、実パスが `root + "/"` で始まれば返す。
2. `cwd` が空でも `"?"` でもないとき: `root + "/" + transcriptDirName(Viz.expand(cwd)) + "/" + sessionId + ".jsonl"`（`transcriptDirName` は `Sources/Model.swift:560`。英数字以外を `-` にするので、フォルダ名に `/` は入らない。`sessionId` は 6.1 の UUID の形を通ったもの）。**ファイルがまだ無くても返す**（まだ 1 行も書いていないセッションに送ったとき。監視はファイルが現れるのを大きさ 0 から待つ）。ファイルがあるなら、通常のファイルで、実パスが `root + "/"` で始まるときだけ返す（シンボリックリンクで外へ出るものは返さず、次の候補へ）。
3. `root + "/" + transcriptDirName(p.top) + "/" + sessionId + ".jsonl"`、続けて `p.root != p.top` なら `transcriptDirName(p.root)` の同じパス。通常のファイルで、実パスが `root + "/"` で始まれば返す。
4. `root` の直下のフォルダを名前の昇順に最大 2,000 個見て、`<フォルダ>/<sessionId>.jsonl` が通常のファイルで、実パスが `root + "/"` で始まる最初のもの。

どれにも当たらなければ nil。送信のとき（8.3 の 5.2）は送信先の `VizSession` の `cwd` を渡すので、候補 2 で必ず決まる（`cwd` が分からないセッションを除く）。再起動の後の確認（9.3 の最後）は記録に `cwd` が無いので `cwd = ""` で呼び、候補 1・3・4 だけで探す。

`cli == VAct.daemonCli` のセッション（6.1）は、記録がこの置き場所に無いので、`transcriptPath` を呼ばずに nil として扱う（到着は確かめられず、9.3 の 1 で `unconfirmed` になる。4.4 の `unconfirmed` の文で足りる）。

### 9.2 一致の規則

トランスクリプトの 1 行（JSON）が「届いた記録」である条件（すべて）:

1. 次のどちらかの形である。
   - (a) `type == "user"` で、`origin` がオブジェクトで `origin.kind == "channel"`。記録の文 = `message.content`（文字列ならそのまま。配列なら `type == "text"` の要素の `text` を改行でつないだもの）。（相手が待っているときに届いた形。）
   - (b) `type == "attachment"` で、`attachment.type == "queued_command"`、`attachment.origin.kind == "channel"`。記録の文 = `attachment.prompt`（文字列か、(a) と同じ配列）。（相手が作業中に届いた形。）
2. 記録の文から、外側の包みを外す（正規表現 `^\s*<channel\b[^>]*>\n?(.*?)\n?</channel>\s*$`、改行をまたぐ。合わなければ記録の文のまま。`jsonui-cli: jui_tools/jui_cli/viz/sources/history.py:237` と同じ）。
3. 外した文の **1 行目が、文字列 `(id: <送った id>)` を含む**。

1 行目の文面全体との一致は求めない（id の一致だけで足りる。文面が後の版で変わっても壊れない）。id は確認ごとに新しい UUID なので、古い記録や別の送信と取り違えない。時刻の条件は要らない。

### 9.3 監視 `VArrival`

送信 1 回につき 1 つ。同時に動くのは 4 つまで（5 つ目を始めるときは、いちばん古いものを `unconfirmed` で終える）。

入力: 記録の id、`VActionChange.recordKey`、送信先のセッションの ID、`sentAt`（1 回目の POST の直前の時刻）、トランスクリプトのパス（nil あり。ファイルがまだ無いパスもある）、送る前のファイルの大きさ `offset`（ファイルが無ければ 0）。監視は、確認の回数 `round`（1 始まり）と、最後に見た相手の状態 `lastStatus`（4.4 の「相手が作業中」に使う。初めは送った時のスナップショットの値）を持つ。

手順:

1. パスが nil → すぐに `state = "unconfirmed"`。ログ `ACTION <verb> arrival state=unconfirmed after=0s`。終わり。
2. 1 回の確認（裏のスレッド、`DispatchQueue.global(qos: .utility)`）:
   1. ファイルの大きさ `size` を見る（ファイルが無ければ 0 とし、この回は読まない）。`size > offset` なら、`offset` から `size` までを読む（`size − offset > VAct.tailMax` のときは末尾の `tailMax` バイトだけ読み、最初の改行までを捨てる）。読んだ範囲の最後の改行の次を、新しい `offset` にする（改行で終わっていない最後の行は、次の回に読む）。`size < offset`（ファイルが作り直された）なら `offset = 0` にして読み直す。
   2. 行ごとに、まずバイト列として id を含むかを見て（含まない行は JSON として読まない）、含む行だけ 9.2 で判定する。
   3. 一致した → `state = "arrived"`、`arrivedAt` = 今。ログ `ACTION <verb> arrival state=arrived after=<秒>s`。終わり。
   4. 一致しない → `round` が 1・4・7…（`(round − 1) % 3 == 0`）の回だけ、新しい `Viz().fetch()` で相手の状態を見る。
      - スナップショットを取れなかった（`ok == false`。viz の再起動中など）→ 何も変えない（`quietSince`・`lastStatus` もそのまま）。
      - セッションが無い・`ended` → `state = "missing"`、`code = "session-ended"`（4.4 の `missing`（`session-ended`）の 1 行）。ログ `ACTION <verb> arrival state=ended after=<秒>s`。終わり。
      - `status == "busy"` → `quietSince = nil`、`lastStatus = "busy"`。記録は `sent` のまま（4.4 の「相手が作業中」の 1 行になる）。
      - それ以外 → `lastStatus` をその値にし、`quietSince` が nil なら今にする。
   `round += 1`。
   5. まだ `missing` にしていなくて、`今 − sentAt > VAct.notArrivedSec` かつ `quietSince != nil` かつ `今 − quietSince > VAct.quietSec` → `state = "missing"`。ログ `ACTION <verb> arrival state=missing after=<秒>s`。**監視は続ける**（後から届けば `arrived` に変わる）。この「60 秒たち、相手が 30 秒静かなら届いていない」は、ページの判定と同じ（`55-history.js:631`、`:994-1000`）。
3. 次の確認までの待ち: `今 − sentAt < VAct.fastUntilSec` なら `pollFastSec`、それ以後は `pollSlowSec`。`DispatchQueue.global().asyncAfter` で 1 回ずつ予約する（繰り返しのタイマーは作らない）。
4. `今 − sentAt >= VAct.giveUpSec` → 監視をやめる。そのとき `state` が `sent`・`unknown` なら `unconfirmed` にする（`missing` はそのまま）。ログ `ACTION <verb> arrival state=unconfirmed after=<秒>s`。
5. `state` か `lastStatus` が変わるたびに、メインスレッドで記録を更新して（11.2 の条件を満たせば `setAction`）`onChange?(projectId, key, false)`。

アプリを終えると監視は消える。次に起動したとき、`state` が `posting`・`sent`・`unknown` のままの記録（`posting` は送信の途中でアプリが終わったもの）は、その変更の記録を最初に読んだ時（4.4。`status` が最初に呼ばれた時）に 1 度だけ、裏のスレッドで確かめる: `transcriptPath(sessionId: 記録の sessionId, cwd: "", project:)` のファイルの末尾 `tailMax` バイトを 9.2 で調べ（id は記録の `id`）、一致すれば `arrived`（`arrivedAt` = 今）、しなければ、**`今 − sentAt >= VAct.giveUpSec` のときだけ** `unconfirmed` にする（まだなら記録を変えない。同じ `state-dir` を使う別のビューアが、その記録を監視しているかもしれない。変えると、そのビューアが確かめている最中の記録が「確かめられない」になり、警告だけで送り直せるようになる。変えなかった記録は、その変更のページを次に組み立てる時にもう 1 度確かめる）。パスが nil なら `unconfirmed`。この確かめはトランスクリプトだけを読むので、`--no-viz` でも行う。結果はメインスレッドで記録に入れ、`setAction` と `onChange` を呼ぶ。確かめている間の 1 行は、記録の `state` のまま（`posting` は `送信中…`）。

監視が 1 つも無いとき、この章のコードは待機中に何もしない（待機 CPU は変わらない）。

---

## 10. マージ

### 10.1 プルリクエスト方式の判定

```swift
enum VMergeFlow: Equatable { case local, pullRequest }
/// V3 が呼ぶ入口（1.2）。メインスレッドの外で呼ぶ
func vMergeFlow(_ ch: VChange) -> VMergeFlow
func vCachedFlow(repoDir: String) -> VMergeFlow?
/// 中身。M のいるブランチの、直近 50 件の first-parent の件名で判定する。matches は当てはまった件数
func detectFlow(repoDir: String) -> (flow: VMergeFlow, target: String, targetSha: String, matches: Int)?
```

`detectFlow` の手順（すべて章 04 の `gitRead(…, in: repoDir)`。V3 が書く）:

1. `symbolic-ref --short -q HEAD` → T。終了コードが 0 でない、または空 → nil（M がブランチにいない）。
2. `rev-parse --verify -q refs/heads/{T}^{commit}` → shaT。終了コードが 0 でない → nil。
3. `log --first-parent -n 50 --format=%s {shaT}`。終了コードが 0 でない → nil。
4. 出力を行に分け、行末の空白を除く。次のどちらかの正規表現に合う行の数を `n` とする。
   - `^Merge pull request #[0-9]+`
   - `\(#[0-9]+\)$`
5. `n >= 1` → `.pullRequest`、`n == 0` → `.local`。

`vMergeFlow(ch)`: `ch.kind != .branch` なら `.local` を返す（未コミットの変更と未プッシュのコミットはマージの対象ではないので、値は使われない。キャッシュにも入れず、ログも出さない）。そうでなければ `detectFlow(repoDir: ch.mainDir)` を呼び（M で判定する。M が無ければ呼ばない）、nil なら `.local` を返す。この `.local` は「ボタンを押せるようにする」だけの値で、マージしてよいという判定ではない: 押した時に 10.3 の 4 がもう一度判定し、そこでも決められなければマージを止める。

キャッシュ: `VerifyActions.swift` のグローバルの表 `flowCache: [String: (shaT: String, flow: VMergeFlow)]`（キーは **M のパス** = `VChange.mainDir` = `VActionChange.repoDir`。確かめる所（`vMergeFlow`・`detectFlow`）、ページが読む所（`reviewPrimary` の `vCachedFlow`）、マージの直前に確かめ直す所（10.3 の 4）、マージの後に捨てる所（10.7 の 3）の全部で、このキーを使う。`ch.dir`（開いているチェックアウト O）では引かない: O が worktree のとき、O のブランチの履歴でマージの方式を決めてしまい、ボタンが「マージする」のまま、押すたびに断られる）と、それを守る `NSLock`。`mainDir` が nil（M が無い）なら確かめない。`vMergeFlow` は、`detectFlow` が nil でなければ結果を `flowCache[mainDir] = (shaT, flow)` に入れ、nil のとき（決められなかった）は `(shaT: "", flow: .local)` を入れる（1.3 の 7）。入れた値が前の値と違えば（無かったときを含む）、メインスレッドで `vFlowStored?(ch.dir)` を呼ぶ。`vFlowStored` はグローバルの閉包（`nonisolated(unsafe) var vFlowStored: ((String) -> Void)?`）で、`MainController.init` が `actions.flowStored(_:)` を入れる（2.2）。`flowStored(dir)` は、いまのプロジェクトについて `onChange?(p.id, "", false)` を呼ぶ（V3 が、表示中のレビューのボタンを並べ直す。1.3 の `.checking` から抜ける道）。`vCachedFlow(repoDir:)` はロックを取って `flowCache[repoDir]?.flow` を返す（T が進めば、V3 が次にレビューを組み立てる時の `vMergeFlow` で判定し直される）。10.7 の 3 は `flowCache[repoDir]` を消す。

件名は判定にだけ使い、画面にもログにも出さない。ログ: `detectFlow` を呼ぶたびに `vFlowNote?("ACTION merge flow kind=<local|pull-request|unreadable> matches=<n>")` を呼ぶ（`vFlowNote` はグローバルの閉包 `nonisolated(unsafe) var vFlowNote: ((String) -> Void)?`。V3 だけの版では nil で何も出ない。V4 が `MainController.init` で `actionNote` を入れる。2.2）。`unreadable` は `detectFlow` が nil を返したとき（`matches=0`）。

プルリクエスト方式では、ローカルではマージしない（ホストがマージコミットを作る流れで、ローカルのマージはプッシュが要り、プルリクエストと CI を飛び越すため）。ボタンは `マージを依頼する` になり、8 節の送信の流れを `VVerb.mergeRequest` で使う。

### 10.2 前提の確認（順番つき）

`begin(.merge, input)` で、確認ダイアログを開く前に、裏のスレッドで次を**この順に**確かめる。記号: M = `change.repoDir`、B = `change.branch`、T = M がいまいるブランチ（1 で読む）。すべて `VGit.read(…, in: M)`（5 の `status` だけ W で実行）。

```swift
struct VMergeCheck { enum Result: String { case ok, fail, skip }
    let name: String; let result: Result; let text: String; let detail: String }
struct VMergeFacts {
    var checks: [VMergeCheck] = []
    var target = ""                    // T の名前（1 で読む。detached・読めないときは ""）
    var shaT = "", shaB = "", ahead = 0, behind = 0
    var fetchAt: Date?                 // G の下の FETCH_HEAD の更新時刻（7 の文に使う。無ければ nil）
    var mergedTree = "", treeSame = true, gitlink = false
    var statusBefore = Data()          // M の status の出力（マージの後で比べる）
    var passed: Bool { checks.allSatisfy { $0.result != .fail } }
}
func runMergeChecks(_ ch: VActionChange) -> VMergeFacts
```

`text` はダイアログに出す文、`detail` はログの `key=value`。1〜7 は、前の項目が落ちていても全部実行する（落ちた理由をまとめて見せるため）。ただし次の 2 つは、値が無いので実行せず `skip` にする（文は `先の項目が通ってから確かめる`）: (a) 1 が「ブランチを指していない」か「読めない」で落ちたとき（T が無い）は、3・4・6・7・8 を `skip`、`detail` は `reason=on-target`。1 が「別のブランチにいる」で落ちたときは T = X として続ける。(b) 3 が落ちたら、3 の値を使う 4・6・7・8 を `skip`、`detail` は `reason=pinned`（(a) で skip にしたものはそのまま）。8 は、1〜7 に `fail` が 1 つも無いときだけ実行する（8 だけがオブジェクトを書くため）。実行しなかった 8 も `skip`（同じ文、`detail` は `reason=<最初に落ちた項目の name>`）。裏のスレッドは文字列の時刻を作らない: 7 の落ちたときの文の `{MM/dd HH:mm}` は、メインスレッドでダイアログを作るときに `facts.fetchAt` から `vDateText(_, "MM/dd HH:mm")` で入れる（`fetchAt` が nil なら `最後の fetch は {MM/dd HH:mm}` の部分を `fetch の記録がない` にする）。

| # | `name` | コマンド | 読み方 | 通ったときの文 | 落ちたときの文 |
|---|---|---|---|---|---|
| 1 | `on-target` | `symbolic-ref --short -q HEAD` → X | 終了コード 1（HEAD がブランチを指していない）→ fail。終了コード 0 で、`change.target` が空でなく X と違う（変更を列挙した後に M が別のブランチへ移った）→ fail。それ以外の終了コード 0 → ok、T = X | `メインのチェックアウトは {T} にいる` | `メインのチェックアウトの HEAD がブランチを指していない` ／ `メインのチェックアウトが {X} にいる（レビューした時のマージ先は {change.target}）。ビューアは checkout をしない` |
| 2 | `no-operation` | `rev-parse --absolute-git-dir` → G。G の下の名前を `stat` で見る | `MERGE_HEAD`・`CHERRY_PICK_HEAD`・`REVERT_HEAD`・`rebase-merge`・`rebase-apply`・`BISECT_LOG`・`index.lock` のどれも無い → ok。あれば fail（最初に見つけたもの） | `進行中の git の操作はない` | `マージの途中` ／ `cherry-pick の途中` ／ `revert の途中` ／ `rebase の途中` ／ `bisect の途中` ／ `ほかの git が動いている（index.lock がある）` |
| 3 | `pinned` | `rev-parse --verify -q refs/heads/{T}^{commit}` → shaT、`rev-parse --verify -q refs/heads/{B}^{commit}` → shaB | どちらも終了コード 0 で 40 桁、かつ shaB == `change.tip` → ok | `ブランチの先端は、レビューしたコミットのまま（{tip7}）` | `マージ先のブランチ {T} がない` ／ `ブランチ {B} がない` ／ `レビューの後にブランチが進んだ（{tip7} → {now7}）。変更を読み直してレビューする` |
| 4 | `ahead` | `rev-list --left-right --count {shaT}...{shaB}` | 出力は `behind<TAB>ahead`。ahead ≧ 1 → ok | `マージするコミットは {ahead} 件` | `マージするコミットがない（すでにマージ先に入っている）` |
| 5 | `worktree-clean` | `worktree list --porcelain -z` で、`branch refs/heads/{B}` を持ち `prunable` でない項目のパス W を探す。あれば W で `status --porcelain=v1 -z` | W が無い → ok。出力が空 → ok。空でない → fail（項目の数 n）。未追跡のファイルも数える（`.gitignore` で無視されたものは出力に出ないので数えない）: コミットし忘れた新しいファイルは、マージに入らないため | `ブランチの worktree はない` ／ `ブランチの worktree に未コミットの変更はない` | `ブランチの worktree に未コミットの変更が {n} 件ある。マージに入らないので、先にコミットを依頼する` |
| 6 | `main-checkout` | `status --porcelain=v1 -z --untracked-files=all --ignore-submodules=dirty`（出力を `statusBefore` に取っておく）、`diff --raw -z --no-renames --no-abbrev {shaT}...{shaB}` | status の項目を読む: 1 文字目が空白・`?`・`!` 以外の項目 = ステージ済み。項目のパス（改名は 2 つとも）= 未コミットのパス。diff の `:` で始まる要素の次の要素 = マージが変えるパス。ステージ済みが 1 つでもある → fail。未コミットのパスと、マージが変えるパスに同じものがある（`/` で終わる未コミットのパスは、その下のパスすべてと同じとみなす）→ fail。どちらでもない → ok | `メインのチェックアウトに未コミットの変更はない` ／ `メインのチェックアウトの未コミットの変更（{n} 件）は、マージするファイルと重ならない` | `メインのチェックアウトにステージ済みの変更が {n} 件ある（git はこの状態でマージしない）` ／ `メインのチェックアウトの未コミットのファイルと重なる（{n} 件: {先頭 3 件のパスを「、」でつなぐ}）` |
| 7 | `upstream` | `rev-parse --symbolic-full-name {T}@{upstream}` → U（完全な参照名。終了コードが 0 でなければ上流なし）。U があれば `rev-list --left-right --count {shaT}...{U}`。`change.baseSha` が空でなく shaT と違えば `rev-list --left-right --count {shaT}...{baseSha}` | 出力は `左<TAB>右`。右の数（相手だけにあるコミット）がどちらも 0 → ok。上流の右が 1 以上 → fail。ベースの右が 1 以上 → fail。上流が無く、ベースの確認も要らなかった → skip | 上流だけ確かめた: `マージ先は上流（{U}）より遅れていない`。ベースだけ確かめた: `マージ先は、この変更のベース（{base}）より遅れていない`。両方確かめた: `マージ先は上流（{U}）より遅れていない。ベース（{base}）より遅れていない`。（skip）`上流の設定がない` | `マージ先が上流（{U}）より {n} コミット遅れている。最後の fetch は {MM/dd HH:mm}。ビューアは fetch・pull をしない` ／ `マージ先（{T}）が、この変更のベース（{base}）より {n} コミット遅れている。ビューアは fetch・pull をしない` |
| 8 | `no-conflict` | `merge-tree --write-tree --name-only -z --no-messages {shaT} {shaB}` | 出力を NUL で分ける。終了コード 0 → ok、1 つ目の要素がマージ後のツリーの ID（`mergedTree`）。終了コード 1 → fail、2 つ目以降の要素が衝突するパス。それ以外 → fail | `衝突しない` | `衝突する（{n} ファイル: {先頭 3 件}）` ／ `衝突を確かめられない（git merge-tree の終了コード {n}）` |

補足:

- 7 の文の `{U}` は、U から先頭の `refs/remotes/`（または `refs/heads/`）を除いた名前。
- 「最後の fetch」は G の下の `FETCH_HEAD` の更新時刻（`facts.fetchAt`。文字列にするのはメインスレッド。上の段落）。ファイルが無ければ `fetch の記録がない`。
- 6 の diff で、モードが `160000` の項目があれば `gitlink = true`（サブモジュールの参照が変わる）。
- 8 が ok のとき、`rev-parse {shaB}^{tree}` を読み、`mergedTree` と違えば `treeSame = false`。
- 8 の `merge-tree` は、参照・インデックス・作業ツリーには触れないが、マージ結果のオブジェクトをオブジェクトの置き場に書く。これはマージ自身が直後に書くものと同じで、キャンセルした場合はどこからも参照されないオブジェクトとして残り、git の通常の掃除で消える。8 は、ボタンを押した時にだけ実行する（定期の確認では実行しない）。
- どのコマンドも、`timedOut`・`truncated`、または表に書いていない終了コードのときは、その項目を fail にし、文を `確かめられない（{name}）` にする（1 の `symbolic-ref` が 0・1 以外で終わったときは `メインのチェックアウトを読めない`）。

ログ: 項目ごとに `ACTION merge check <name> <ok|fail|skip> <detail>`。`detail` は次のとおり: 1 `branch=<名前|detached>`、2 `found=<名前|->`、3 `target=<shaT> tip=<shaB>`、4 `ahead=<n> behind=<n>`、5 `worktree=<yes|no> entries=<n>`、6 `staged=<n> dirty=<n> overlap=<n>`、7 `upstream=<yes|no> behind=<n>`（`behind` は、落ちた方の右の数。どちらも通れば 0）、8 `tree=<ID|-> conflicts=<n>`。`skip` の項目の `detail` は `reason=<…>` だけ（7 で上流が無くベースの確認も要らなかったときは `reason=no-upstream`、ほかは上の段落の値）。

警告（落とさずに、ダイアログの行に出す）:

| 条件 | 行（`warn`） | コード |
|---|---|---|
| `treeSame == false` | `⚠ マージ後の内容は、検証した内容（ブランチの先端）と同じではない。マージ先に、ブランチに無いコミットが {behind} 件ある` | `tree-differs` |
| `gitlink` | `⚠ サブモジュールの参照が変わる。サブモジュールの作業ツリーは、このマージでは更新されない` | `gitlink` |
| `input.held > 0` | `保留の項目が {h} 件ある`（`note`） | `held` |

### 10.3 手順

`begin(.merge, input)`:

1. `busy` の検査（8.2 の 1 と同じ）。ログ `ACTION merge begin change=<key> kind=<kind>`。
2. `disabledCode(.merge, change)` が nil でない → disabled の形（10.4）を開く。確認は何も実行しない。ログ `ACTION merge dialog mode=disabled code=<no-actions|outside-sandbox>`。
3. `change.kind != .branch`（`.uncommitted`・`.unpushed`）、`branch` が空、`tip` が 40 桁でない、`branch == target` のどれか → `ACTION merge refused reason=not-mergeable`、beep、`busy = false`。（1.3 の規則により、ボタンからは来ない。）
4. ダイアログを開く前に、裏のスレッドで `detectFlow(repoDir:)` をもう一度実行する（レビューを組み立てた後に履歴が変わっていないかを見る）。`.pullRequest` → `ACTION merge refused reason=pull-request-flow`、beep、`busy = false`、`flowCache[repoDir]` を新しい値にし、`onChange?(projectId, key, true)`（V3 がレビューを組み立て直し、ボタンが `マージを依頼する` に変わる）。nil のうち、HEAD が detached で決められなかったもの（`detectFlow` の手順 1）は、そのまま進む（10.2 の 1 が落とす）。**それ以外の nil（`rev-parse` や `git log` が失敗・時間切れ）は、マージを止める**: blocked の形で開き、確かめの行に `flow`（`bad`）「マージの方式を確かめられない（git log を読めない）」を出す。ログ `ACTION merge check flow fail reason=unreadable`。読めなかっただけで `.local` とみなすと、プルリクエスト方式のリポジトリで、ローカルのマージが通る。
5. ダイアログを、状況の 1 行 `確かめている…` で開く（実行するボタンは押せない）。
6. 裏のスレッドで `runMergeChecks`。
7. メインスレッドで: `facts.passed` なら run の形、そうでなければ blocked の形にする。ログ `ACTION merge dialog mode=<run|blocked> warn=<コード|->`。3 の `pinned` が「進んだ」で落ちたときは `onChange?(projectId, key, true)`。
8. `キャンセル`・`閉じる` → `ACTION merge cancel`、`closeConfirm()`、`busy = false`。
9. `マージする` → 10.5。

### 10.4 ダイアログの文言

共通: 題の下の欄は 4 つ。

| 欄 | 値 |
|---|---|
| `リポジトリ` | `{repoLabel}` |
| `マージ先` | `{T}（{shaT の先頭 7 桁}）`。T が無い（10.2 の 1 で、ブランチを指していない・読めない）ときは `（ブランチなし）` |
| `ブランチ` | `{B}（{shaB の先頭 7 桁}、コミット {ahead} 件）` |
| `判断` | `全 {total} 件: 承認 {a} 件、保留 {h} 件` |

行（`lines`）: 10.2 の警告と注記だけ。

箱の中身: 上から、コマンド 1 行、空行、`確かめたこと`（`Pal.comment`）、10.2 の 8 項目を表の順に 1 行ずつ。項目の行は、ok が `✓ {文}`（`✓` は `Pal.mAdd`、文は `Pal.fg`）、fail が `✗ {文}`（行全体 `Pal.mDel`）、skip が `– {文}`（行全体 `Pal.comment`）。確かめた結果を箱に入れるのは、項目が多くても箱の中で送れて、どの大きさのウィンドウでも全部読めるようにするため。

コマンドの行は `git merge --no-ff -m "Merge branch '{B}'" {shaB の 40 桁}`。書き方（表示だけ。実行は引数の配列で行い、シェルは通さない）: 引数が `^[A-Za-z0-9._/@+=:-]+$` に合えばそのまま、合わなければ `"` で囲み、中の `"`・`\`・`$`・`` ` `` の前に `\` を付ける。

**マージに渡すのは、ブランチの名前ではなく、確かめた先端のコミット ID（shaB）**である。`-m` でメッセージを与えているので、できるマージコミット（メッセージ `Merge branch '{B}'`、親は T の先端と shaB）は、名前で渡したときと同じになる。違いは 1 つだけ: 確認の後・実行の直前に B に新しいコミットが足されても、それは入らない（レビューしていないコミットをマージしない）。

**run**（`facts.passed`）

- 題: `マージする`
- 箱のラベル: `実行するコマンド（メインのチェックアウトで）と、確かめたこと`。箱の最初の行に、M のパスを出す（`場所: <repoDir を ~ で縮めたもの>`。3 つの形のどれでも出す。M が無いときは `場所: なし（メインのチェックアウトが見つからない）`）。開いているフォルダと違う場所でマージすることが、押す前に分かるようにする。同じ値をログにも 1 行出す: `ACTION merge where dir=<repoDir を ~ で縮めたもの|->`（`ACTION merge begin` の直後。M が無ければ `-`。試験は、この行で実行する場所を確かめる）。
- 脚注: `マージコミットを 1 つ作る。プッシュ・fetch・ブランチや worktree の削除はしない。失敗したら git merge --abort で元に戻す。`
- ボタン: `コマンドをコピー` / `キャンセル` / `マージする`
- 案内: `← → で選ぶ · Enter で押す · ⌘Enter でマージする · y でコピー · Esc でキャンセル`

**blocked**（fail が 1 つ以上）

- 題: `マージできない`
- 箱のラベル: `実行するはずだったコマンドと、確かめたこと`。コマンドの行は同じ（shaB が分からないときは、その位置に `{B}` の名前を書く）
- 欄の `マージ先`・`ブランチ` は、分かっている値だけで書く（shaT・shaB・ahead が分からなければ、括弧ごと省く）
- 脚注: `✗ の項目が解消してから、もう一度ボタンを押す。`
- ボタン: `コマンドをコピー` / `閉じる`、案内: `Enter で押す · y でコピー · Esc で閉じる`

**disabled**（11 節。確認は実行しない）

- 題: `マージする（実行しない）`
- 欄は `リポジトリ`・`マージ先`（`{T}` だけ）・`ブランチ`（`{B}（{tip の先頭 7 桁}）`）・`判断`
- 行（`bad`）: `--no-actions で起動したので、マージしない`（コード `outside-sandbox` のときは `シナリオの実行中で、使い捨てのリポジトリではないので、マージしない`）
- 箱のラベル: `実行するはずだったコマンド`、箱: コマンドの行だけ（`{tip の 40 桁}` を使う）
- 脚注は空、ボタン: `コマンドをコピー` / `閉じる`、案内: `Enter で押す · y でコピー · Esc で閉じる`

案内の文は `KeyHints.dialogPrimary("でマージする", cancel: "でキャンセル", pick: false)`（run）と `KeyHints.dialogPlain(pick: false)`（blocked・disabled）で作る。上の文は既定のキーのときのもの（03 の 3.5.5）。

3 つの形のどれでも、コマンドの 1 行をクリップボードにコピーできる（決定 I18・Q9。`--no-actions` でも全文の表示とコピーはできる）。コピーするのはコマンドの 1 行だけ（7.5。箱の最初の「場所: …」の行は入れない。箱の文字から行を取り出さず、コマンドの文字列を別に持ってそれをコピーする）。

確かめている間（10.3 の 5）は、run の題と欄（値は `VActionChange` から分かるものだけ）で、箱はコマンドの行だけ（`{tip の 40 桁}`）、実行するボタンは押せない。

### 10.5 実行・確認・失敗

`マージする` が押されたら（`executing = true`、状況の 1 行 `マージしている…`）。ログ `ACTION merge confirm target=<shaT> tip=<shaB>`。裏のスレッドで:

1. **確かめ直し**: 10.2 の 1・2・3・6 をもう一度実行する（ダイアログを開いてから時間がたっているため）。1・2・6 が ok で、3 の shaT・shaB が `facts` の値と同じなら進む。進むときは、6 の status の出力で `facts.statusBefore` を置き換える（実行の直前の状態と比べるため）。ログ `ACTION merge recheck ok`。違えば実行しない: ログ `ACTION merge recheck changed:<最初に違った name>`、10.2 の 1〜7 を全部やり直して（8 は実行せず `skip`、`detail` は `reason=recheck`）`facts` と箱を作り直し、`executing = false` にしてダイアログを blocked に切り替え、状況の 1 行 `確認の後に状態が変わった。もう一度ボタンを押す`（`bad`）。記録は作らない。
2. **実行**: 実行の直前に、10.2 の 2（進行中の操作が無い。`MERGE_HEAD` などのファイルを見るだけで、git は呼ばない）をもう 1 度見る。あれば 1 の「違えば」と同じに止める。起こす直前の時刻を `tExec` に覚える。ログ `ACTION merge exec argv=<JSON の配列>`（`argv` は `["merge","--no-ff","-m","Merge branch '<B>'","<shaB>"]`）。`res = VGit.merge(branch: B, sha: shaB, in: M, timeout: VAct.mergeSec)`。ログ `ACTION merge exit status=<n> timedOut=<bool> ms=<n>`。`res.err` が空でなければ `ACTION merge stderr: …`（3.5）。
   - **待っている間の知らせ**: `マージする` が押された時に、メインスレッドに `DispatchWorkItem` を 1 つ、`VAct.mergeSlowSec` 秒後に予約する（`slowItem`）。発火した時に `merging` が真なら、状況の 1 行を `マージが終わらない。フックか署名が止まっている可能性がある（待っている）`（`warn`）に替え、ログ `ACTION merge slow` を出す（1 回だけ）。5 の最初で `slowItem?.cancel()` を呼び、`nil` にする（マージが終わった後に予約が残らない。16 節の 9）。
   - **時間切れ**: `VAct.mergeSec`（600 秒）までは止めない。過ぎたら `runProc` がプロセスグループを止め（3.3）、3・4 に進む。フックか署名の途中で止めると、`MERGE_HEAD` が無いままマージの中身が index と作業ツリーに残る（下の表の D の「違う」。15.2 の結果）。だから時間を長くし、止める前に知らせる。
3. **状態を読む**（成功でも失敗でも）:
   - `head` = `rev-list --parents -n 1 HEAD` の出力を空白で分けたもの（`[HEAD, 親1, 親2…]`）
   - `mergeHead` = G の下に `MERGE_HEAD` がある、`lock` = `index.lock` がある
   - ログ `ACTION merge state head=<HEAD> mergeHead=<yes|no> lock=<yes|no>`
   - **読めなかったとき**: `rev-list` が失敗した・時間切れになった・出力を分けられなかったとき、または 4 の C・D で取り直す status（10.2 の 6）が読めなかったときは、「変わっていない」とも「マージできた」とも決めない。その先の判定をやめ、**何も取り消さない**（`VGit.mergeAbort` を新しく呼ばない。C で既に呼んだ後の読み直しが失敗したときも、もう一度は呼ばない）。ログ `ACTION merge state unreadable what=<head|status>`、`ACTION merge failed code=state-unreadable`。記録は `merge-broken` / `state-unreadable`、`<理由>` は `git merge の終了コードは {n}（時間切れのときは「git merge は {秒} 秒で止めた」）。その後の状態（{HEAD|status}）を読めなかった`。1 行は 4.4 の `state-unreadable` の形（「途中で止まっている」とは書かない。マージできているかもしれないため）。
4. **判定**: まず、`res.status != 0` で `lock` があるかを見る（`index.lock` はファイルを見るだけで分かるので、3 の「読めなかったとき」より先に見る。両方に当たるときは `index-lock`）。あれば、取り消しを試みず（`VGit.mergeAbort` を呼ばない。`index.lock` は消さない）、記録は `merge-broken` / `index-lock`、画面の文は `index.lock が残っている。ほかの git が動いていないことを確かめてから、手で対処する` で終わる。そうでなければ、次の表で決める。

| 場合 | 動き | 記録 `state` / `code` | 画面の文（`<理由>`） |
|---|---|---|---|
| A. `res.status == 0` で `head == [新しい ID, shaT, shaB]` | `rev-parse HEAD^{tree}` を `mergedTree` と比べる（この読み取りが失敗したら、「違う」とは読まない: ログは `tree=unreadable`、記録は `merged` / `ok` のままで、1 行の後ろに ` マージコミットの内容を、事前に確かめた内容と比べられなかった` を足し、tone を warn にする。10.2 の 8 の側でツリーを読めなかったときは、その確かめを「確かめられない」で落とす）。ログ `ACTION merge verify head=<ID> p1=<shaT> p2=<shaB> tree=<same\|differs> ok`、`ACTION merge done commit=<ID>` | `merged` / `ok`（ツリーが違えば `tree-differs`） | （ダイアログを閉じる。ツリーが違えば、1 行の後ろに ` マージコミットの内容が、事前に確かめた内容と違う（フックやフィルターが変えた可能性がある）` を足し、tone を warn にする） |
| B. `res.status == 0` だが `head` が上と違う（親が 2 つでない、親 1 が shaT でない） | ログ `ACTION merge verify head=… p1=… p2=… mismatch`。**何も取り消さない**（reset はしない） | `merge-broken` / `parents` | `マージは終わったが、親が期待と違う（HEAD {7 桁}、親 {7 桁…}）。期待は {shaT7} と {shaB7}` |
| C. `res.status != 0`（時間切れを含む）で `mergeHead` がある | **その `MERGE_HEAD` が、このマージが書いたものかを先に確かめる**: `MERGE_HEAD` の 1 行目が `shaB` で、ファイルの更新時刻が `tExec` 以後。どちらかが違えば、ほかの人（か別の道具）が M で始めたマージであり、こちらの `git merge` は何もせずに断られている。**取り消さない**（`VGit.mergeAbort` を呼ばない。呼ぶと、その人のマージと、解決の途中の内容を捨てる）。ログ `ACTION merge foreign mergeHead=<先頭 7 桁>`、記録は `merge-failed` / `foreign-merge`、`<理由>` は `メインのチェックアウトで別のマージが進んでいる（MERGE_HEAD {7 桁}）。何も取り消していない`（`MERGE_HEAD` を読めなかったときは、括弧の中を `MERGE_HEAD を読めない` にする）。**試験**（14.7 の `merge-foreign-exec`・`merge-foreign-same`）: シナリオだけの一時停止 `PAUSE exec` を、実行の直前の確かめ（2 の最初）の後、`tExec` を取る前に置く。その間にスクリプトが M で、(a) 別のブランチ x のマージ、(b) 同じ B のマージ（`git merge --no-ff --no-commit`）を始める。どちらも、`ACTION merge foreign mergeHead=<7 桁>` が出て、`ACTION merge abort` の行が無く、`MERGE_HEAD` が残り、main が動いていないこと（(a) は 1 行目が shaB でない、(b) は 1 行目が shaB で更新時刻が `tExec` より前、の 2 つの条件をそれぞれ通す）。このマージが書いたものなら: `a = VGit.mergeAbort(in: M)`。ログ `ACTION merge abort status=<n>`。その後 3 を読み直し、6 の status をもう一度取る。`HEAD == shaT`、`MERGE_HEAD` なし、status の出力が `statusBefore` と同じ → 元に戻った。ログ `ACTION merge state head=… mergeHead=no lock=… clean=<same\|differs>` | 元に戻った: `merge-failed` / `git-failed`（時間切れは `timeout`）。戻っていない: `merge-broken` / `abort-failed` | 元に戻った: `git merge が失敗したので取り消した（終了コード {n}）`（時間切れは `git merge が {秒} 秒で終わらなかったので止めて取り消した`）。戻っていない: `git merge が失敗し、取り消しも失敗した（git merge --abort の終了コード {n}）` |
| D. `res.status != 0` で `mergeHead` が無く、`HEAD == shaT` | 6 の status をもう一度取り、`statusBefore` と比べる。同じ → 何もしない。ログ `ACTION merge unchanged`。違う（git がマージ結果を index と作業ツリーに書いた後で止まった。例: `pre-merge-commit` の途中で時間切れ）→ **何も取り消さない**（reset も `merge --abort` もしない）。ログ `ACTION merge state head=… mergeHead=no lock=no clean=differs` | 同じ: `merge-failed` / `git-failed`（時間切れは `timeout`）。違う: `merge-broken` / `left-partial` | 同じ: `git merge が始まる前に失敗した（終了コード {n}）。何も変わっていない`（時間切れは `git merge が {秒} 秒で終わらなかったので止めた。何も変わっていない`）。違う: `git merge が途中で止まり、マージの途中の内容がメインのチェックアウトに残っている（{n} 件）。手で確かめる`（時間切れは `git merge が {秒} 秒で終わらなかったので止めた。マージの途中の内容がメインのチェックアウトに残っている（{n} 件）。手で確かめる`。`code` はどちらも `left-partial`）（{n} は status の項目のうち `statusBefore` に無いものの数） |
| E. `res.status != 0` で `mergeHead` が無く、`HEAD != shaT` | 何も取り消さない。A・B と同じ `verify` のログ | 親が期待どおりなら `merged` / `git-warning`、違えば `merge-broken` / `parents` | 期待どおり: `マージコミットはできたが、git が失敗を返した（終了コード {n}）`。違えば B の文 |

5. メインスレッドで: 記録（`id = "merge-" + shaB の先頭 12 桁`、`at` = `マージする` を押した時刻、`tip = shaB`、`target = shaT`、`commit`、`detail` = 上の「画面の文」）を足す（11.2 の条件を満たせば `setAction`）。ログ（A・E の成功以外）`ACTION merge failed code=<code>`。
   - `merged`: `closeConfirm()`、`busy = false`、10.7 の更新。
   - それ以外: ダイアログは開いたまま（blocked の見た目で、実行するボタンを外す。題は `マージできなかった`、脚注は空、ボタンは `コマンドをコピー` / `閉じる`）、状況の 1 行に文（`bad`）。git の標準エラーの先頭 20 行（1 行 300 文字まで）を、箱の中身の末尾に、空行と `git の出力`（`Pal.comment`）の行を挟んで足す（画面に出すだけ）。`閉じる` で `ACTION merge close`、`busy = false`、10.7 の 1・2 だけ行う。

コミットのフック（`pre-merge-commit`・`commit-msg`・`post-merge`）と署名の設定は、利用者のリポジトリの設定どおりに動く。ビューアは `--no-verify` を付けず、設定を上書きしない。フックが失敗した・署名の入力待ちで止まった、は C か D になる。15.2 の結果（2026-12-02）: フックが自分で失敗したときは C（`merge --abort` で元に戻る）、時間切れで止めたときは D の「違う」になる。

### 10.6 実行中の終了

`AppDelegate` に足す:

```swift
func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if c.actions.merging { NSSound.beep(); return .terminateCancel }
    return .terminateNow
}
```

`merging` は 10.5 の 2〜4 の間だけ真。マージの途中でビューアだけが終わり、確認と取り消しが行われないことを防ぐ（最長 `VAct.mergeSec` + 取り消しの 30 秒）。

終了の道はすべてここを通る: 通常の起動のメニューの ⌘Q（`Sources/App.swift` の `buildMenu`（`keyEquivalent: "q"`）の `NSApplication.terminate(_:)`）、シナリオの実行中の ⌘Q（7.5）、SIGTERM・SIGINT（`Sources/App.swift:1394-1399` の `NSApp.terminate(nil)`）。

- 送信の途中（`posting`）は止めない（`.terminateNow`）。POST は最長 `replyTimeoutSec` × 2 かかり、終わりを待たせると終了できないように見えるため。記録は `posting` のまま review.json に残り、次の起動で 9.3 の最後の確認が `arrived` か `unconfirmed` にする。
- 赤い閉じるボタン（ウィンドウを閉じると `applicationShouldTerminateAfterLastWindowClosed` で終わる）は、`MainController.windowShouldClose` が `confirm?.executing == true` の間は false を返して止める（2.2）。マージ中に閉じるボタンを押しても、ウィンドウの無いアプリが残ることはない。

### 10.7 マージの後に更新するもの

`merged` になったら、メインスレッドで次を順に行う。

1. ファイルの一覧: `p.indexMTime = 0` にして、いまの 5 秒ごとの確認（`Sources/App.swift:1302-1308`）に `git ls-files` を読み直させる。
2. 作業ツリーの状態: `refreshStatusAsync(p)`（`Sources/App.swift:1314`）。
3. マージの方式のキャッシュを捨てる（`flowCache[repoDir]` を消す。T の先端が変わったため）。
4. `onChange?(projectId, key, true)`: V3 が変更の一覧を読み直す（マージした変更は、ベースに無いコミットが無くなるので「レビュー待ちの変更」から消える）。開いているそのレビューのページは、ボタンが `マージ済み {7 桁}` になる（1.3 の規則 1）。
5. 検証のモデル（V1）: 表示中の検証のページは、次の 10 秒ごとの確認で入力の stamp が変わっていれば作り直される。ここでは何も呼ばない。
6. 開いているファイルのタブは、読んだ時点の内容のまま（いまの動きと同じ。作り直さない）。
7. その日の AI のコミットの一覧（`loadAI`）は読み直さない（いまの動きと同じ。起動ごとに 1 回）。

### 10.8 ビューアが決して実行しないコマンド

`VGit`（3.4）を通る書き込みは `merge --no-ff -m … <sha>` と `merge --abort` の 2 つだけ。次は、どの画面・どの操作からも実行しない。

- `push`、`fetch`、`pull`、`remote`
- `branch -d`・`-D`・`-m`、`worktree add`・`remove`・`prune`、`tag`
- `rebase`、`reset`、`stash`、`checkout`、`switch`、`restore`、`clean`
- `commit`（マージが作る 1 つを除く）、`add`、`rm`、`mv`、`cherry-pick`、`revert`、`am`、`apply`
- `merge` の他の形: `--ff-only`、`--squash`、`--continue`、`--no-verify`、`--allow-unrelated-histories`、`-X`・`-s`
- `gc`、`prune`、`update-ref`、`config` の書き込み、`submodule update`
- ホストのコマンド（プルリクエストの作成・マージ）

このほか、`index.lock` を消さない、W の未コミットの編集をコミットしない、マージの後片付け（ブランチ・worktree の削除）をしない。

---

## 11. `--no-actions` とシナリオの安全装置

送信とマージを実行してよいかは、起動の時に 1 度だけ決める門 `actionGate` と、操作ごとの `VActions.disabledCode(verb, change)` の 2 段で決める。

```swift
struct VGate {
    let send: Bool            // POST /api/review/send を送ってよい
    let mergeRoot: String?    // マージしてよいリポジトリの置き場所の実パス。"/" = どこでも。nil = マージしない
    let reason: String        // send が偽・mergeRoot が nil のときの理由のコード（"no-actions" か "outside-sandbox"）
    static func make(_ o: Options) -> VGate
}
nonisolated(unsafe) var actionGate = VGate(send: false, mergeRoot: nil, reason: "no-actions")   // MainController.init が入れる（2.2）
```

`VGate.make(o)`:

1. `o.noActions` → `VGate(send: false, mergeRoot: nil, reason: "no-actions")`。
2. `o.scenario == nil`（通常の起動）→ `VGate(send: true, mergeRoot: "/", reason: "")`。
3. シナリオの実行中: `sandbox` = シナリオの設定の `<シナリオ名>.sandbox`（`o.scenarioConfig.str(o.scenario! + ".sandbox")`。`VSEND.sandbox`・`VMERGE.sandbox`）。絶対パスでない・空・実パスを取れない → `VGate(send: false, mergeRoot: nil, reason: "outside-sandbox")`（`VSEND`・`VMERGE` 以外のシナリオ、たとえば章 04 の `REVIEW` は、ここで必ず止まる）。取れたら `sb = realpath(sandbox)` として、`send` = `realpath(Viz.home())` が `sb + "/"` で始まる（`JUI_VIZ_HOME` で偽の受け口を指している）、`mergeRoot = sb`、`reason = "outside-sandbox"`。
   - **シナリオの門は、設定の値が 1 つ誤っても本物に届かない形にする。** (a) シナリオの名前が `VSEND`・`VMERGE`・`VCHAT`・`REC` でなければ、`sandbox` があっても `send = false`・`mergeRoot = nil`。`VCHAT` は送信だけを許し、`mergeRoot = nil`（12 章 4.1）。`REC`（紹介動画のコマを撮るシナリオ。build/reports/video）は既定で送るだけ（`mergeRoot = nil`、理由は `outside-sandbox`）。`REC.merge` が JSON の `true` の時だけ、`VMERGE` と同じく `sandbox` の中でマージする（(b)・(c) の断りは同じ）。09 の V6-39 の「マージの門」と T-RC の c・d が確かめる。(b) `sb` が `/`、利用者のホーム、ホームを含む場所のどれかなら断る（`outside-sandbox`）。`"/"` を「どこでも」として使うのは 2 の通常の起動だけ。(c) `send` を真にするのは、環境変数 `JUI_VIZ_HOME` が絶対パスで入っていて、その実パスが `sb` の下にあり、かつ既定の置き場所（`~/.local/state/jui-viz` と `XDG_STATE_HOME/jui-viz`）の実パスが `sb` の下に**無い**ときだけ（`JUI_VIZ_HOME` を付け忘れた起動や、広すぎる `sandbox` で、本物の viz へ送らない）。
4. `o.noViz`（`--no-viz`）のときは、どの場合も `send = false`（理由 `no-viz`）。送信の理由とマージの理由は別に持つ（`VGate.sendReason`・`mergeReason`）: シナリオの門が既に `send = false` にしていても、送信の理由は `no-viz` にし、マージの理由は 1〜3 のまま（`--no-actions` があれば、どちらも `no-actions`）。viz と話さないという指定なので、送らない（`server.json` も読まない）。`mergeRoot` は 1〜3 のまま。

`disabledCode(verb, change)`:

- `verb` が `.fix`・`.mergeRequest`: `actionGate.send` なら nil、そうでなければ `actionGate.reason`。
- `verb` が `.merge`: `actionGate.mergeRoot` が nil → `actionGate.reason`。`"/"` → nil。それ以外 → `realpath(change.repoDir)` が `mergeRoot + "/"` で始まれば nil、そうでなければ `"outside-sandbox"`。**フォルダのパスだけでなく、git がそこから見つけるリポジトリも確かめる**（`VGit.merge`・`mergeAbort`・10.3 の確かめの入口で）: `rev-parse --absolute-git-dir` と `rev-parse --show-toplevel` の実パスが、どちらも `mergeRoot` の下に無ければ断る（`mergeRoot` が `"/"` のときは、`--show-toplevel` の実パスが `realpath(change.repoDir)` に等しいことを確かめる）。**マージする場所がメインのチェックアウトであることも確かめる**（どの `mergeRoot` でも）: `rev-parse --absolute-git-dir` と `rev-parse --git-common-dir`（相対なら `repoDir` から解く）の実パスが同じでなければ断る（リンクされた worktree を M と取り違えたまま、そこでマージしない。04 の 4.2 の 1 が取り違えないようにしてあるが、書く側でも 1 度確かめる）。通常の起動（`mergeRoot` が `"/"`）でこれらの確かめに落ちたときのコードは、`outside-sandbox` ではなく `repo-mismatch`（「git が見つけたリポジトリが、メインのチェックアウトと違うか、読めない。マージしない」。シナリオの文を通常の起動で出さない）。この確かめの git の呼び出しは、メインスレッドでは行わない（ページのボタンを押した時は、パスの部分だけをメインスレッドで見て、git の部分は 10.3 の 4 の裏のスレッドで見る。断るときは、そこから disabled の形を開く）。試験の使い捨てのリポジトリは、このビューアのリポジトリの作業ツリーの中（`build/actions/…`）に作るので、使い捨ての側の `.git` が無い・壊れていると、git は上のフォルダの本物のリポジトリを見つける。パスだけの門では、それを通してしまう。

### 11.1 `--no-actions`

`--no-actions` を付けて起動すると（`VGate.make` の 1）、`disabledCode` はいつも `no-actions` を返す。

- 送らない: `POST /api/review/send` を 1 度も送らない。
- マージしない: `VGit.merge`・`VGit.mergeAbort` を呼ばない。前提の確認（10.2）も実行しない（8 がオブジェクトを書くため、まとめて実行しない）。
- できること: レビューの判断、ボタンを押して指示文を読むこと、指示文をクリップボードにコピーすること（copy-only の形。7.4）、マージのコマンドを読み、コピーすること（disabled の形。10.4）。ボタンは押せる（1.3）。
- スナップショットの GET と、マージの方式の判定（`git log`、読み取りだけ）は、付けていないときと同じに行う。
- 実行する関数の入口でも確かめる（画面の分岐と、実行する関数の両方で止める）: 8.3 の POST の直前に `actionGate.send` を見て、偽なら `ACTION refused reason=<actionGate.reason>` を出し、POST せずに結果 `failed`・コード `actionGate.reason` にする。`VGit.merge`・`VGit.mergeAbort` は、`actionGate.mergeRoot` が nil、または `"/"` でなく `realpath(dir)` が `mergeRoot + "/"` で始まらなければ、`ACTION refused reason=<no-actions|outside-sandbox>` を出して、実行せずに `ProcResult(status: -1, err: Data("refused".utf8))` を返す。

### 11.2 シナリオの実行中

`--scenario` で起動したときの送信とマージは、上の `VGate.make` の 3 のとおり。条件を満たさなければ `--no-actions` と同じ動きになり、コードは `outside-sandbox`。`--no-actions` が付いていれば、シナリオでも `no-actions`。

review.json への書き込み（`setAction`）は、次の両方を満たすときだけ行う。満たさなければ記録はメモリにだけ持つ。

- `reviewStore.writable` が真（章 04 の 9.3。通常の起動、またはシナリオで `--state-dir` を付けたとき）。
- 通常の起動、またはシナリオで `realpath(o.stateDir)` が `sandbox` の実パスの下にある（試験は `--state-dir <場合>/state` を渡す。14.1）。

シナリオの実行中は、`NSPasteboard.general` にも書かない（7.5）。

---

## 12. README の変更

`README.md` の次の所を書き換える。行番号はビューアの HEAD（`99ac8fd`）の README のもの。V3 が先に README を変えていれば、引用した行の中身で場所を探す。レビューの判断を保存するファイル（review.json）の説明と、`--transcripts-dir` のオプションの行は V3 の章が書く（章 04 の 12）。

チャットの欄の README の文は 12 章 7.8。

**3 行目**（「読むだけ」のビューア）を次にする:

```
JsonUI のプロジェクトを **読む** ためのビューアです。macOS（AppKit・Swift）、Apple silicon 専用。見ているものを書き換える操作は 2 つだけで、どちらも確認ダイアログで実行を押したときだけ行います（下の「送信とマージ」）。
```

**8 行目**（`- jui viz が動いていれば、…から読みます` の行。句点は無い）を、次の 1 行全体に置き換える:

```
- jui viz が動いていれば、プロジェクトの一覧と「作業中・回答待ち・待機」を viz の snapshot（GET のみ）から読みます。viz への POST は、変更のレビューから指示を送るときの 1 種類だけです
```

**9 行目**（「見ているリポジトリにも」で始まる行）を次にする:

```
- `~/.claude` には書きません（トランスクリプトは読むだけ）。見ているリポジトリに書くのは、確認ダイアログで「マージする」を押したときの `git merge` だけです。それ以外の git は、毎回 `GIT_OPTIONAL_LOCKS=0`（`--no-optional-locks`）の読み取りで呼びます
```

**オプションの表**（`| オプション | 意味 |` で始まる表）の最後の行の後ろに 1 行足す:

```
| `--no-actions` | 送信とマージをしない（指示文やコマンドを読む・コピーすることはできる） |
```

表の下に 1 段落足す:

```
viz の `server.json` は、`JUI_VIZ_HOME`（絶対パス）、無ければ `XDG_STATE_HOME/jui-viz`（絶対パス）、無ければ `~/.local/state/jui-viz` から読みます（viz と同じ規則）。環境変数はアプリのプロセスに渡っている必要があります（`open ~/Applications/CodeView.app --env JUI_VIZ_HOME=…`、またはバイナリを直接起動）。
```

**新しい節**を、`## 書くファイル` で始まる節（V3 が見出しを「書くファイル」に変える。変える前は「書くファイル（1 つだけ）」）の後ろ、`## 計測` の前に足す:

```
## 送信とマージ（確認ダイアログの後だけ）

変更のレビューで全項目を判断すると、画面下のボタンから次の 2 つができます。どちらも、実行する内容の全文（指示文、または git のコマンドとコミット ID）を確認ダイアログに出し、そこで実行を押したときだけ行います。ダイアログを開いた時に選ばれているのは、いつも「キャンセル」です。

- **AI エージェントに指示を送る**（「AI エージェントに修正を指示する」「マージを依頼する」）: viz の `POST /api/review/send` に、送信先のセッションと指示文を送ります。送信先は、その変更を作ったセッション。終了している・決まらないときは、プロジェクトの動いているセッションから選びます。指示文は、差し戻し・依頼にした項目を、ファイル・行・spec のキーで指す文で、AI が書いた文やコードは入りません（上限 20,000 文字）。送った後は、相手のトランスクリプトに現れたことで「届いた」を確かめます。送れないときは、指示文をクリップボードにコピーできます。
- **マージする**: メインのチェックアウトで、いまチェックアウトしているブランチへ、`git merge --no-ff -m "Merge branch '<ブランチ>'" <確かめた先端のコミット>` を 1 回実行します。先に、次を読み取りで確かめます: メインのチェックアウトがマージ先のブランチにいる／進行中の git の操作がない／ブランチの先端がレビューしたコミットのまま／ブランチの worktree に未コミットの変更がない／メインのチェックアウトの未コミットのファイルと重ならない（ステージ済みの変更がない）／マージ先が上流より遅れていない／衝突しない。1 つでも落ちれば実行しません。失敗したら `git merge --abort` で元に戻します。
  - 衝突の確認（`git merge-tree --write-tree`）は、参照・インデックス・作業ツリーには触れませんが、マージ結果のオブジェクトをリポジトリに書きます。
  - マージ先の履歴がプルリクエスト方式（直近 50 件の件名に `Merge pull request #` か `(#番号)`）のリポジトリでは、ローカルではマージせず、ボタンは「マージを依頼する」になります。
  - しないこと: push・fetch・pull、ブランチや worktree の削除、rebase・reset・stash・checkout。
  - 未コミットの変更と、未プッシュのコミット（メインのチェックアウトのブランチが上流より進んでいる分）は、レビューと指示はできますが、マージはできません。

`--no-actions` を付けると、どちらも行いません（ボタンは押せて、指示文やコマンドの表示とコピーはできます）。操作はすべて、標準エラーと macOS の統合ログ（`log show --last 1d --predicate 'subsystem == "local.jui.codeview"'`）に `ACTION …` の行として残ります（トークンと指示文そのものは書きません）。
```

**`docs/dev/measure.md`**（README の「計測」の節から移した）のシナリオの一覧に `VSEND`・`VMERGE`・`VPRIMARY` を足し、末尾に 1 行足す:

```
送信とマージの試験: `python3 tools/run-actions.py`（偽の受け口 `tools/fake_viz.py` と、`build/actions/` に作る使い捨てのリポジトリだけを使います。本物の viz・本物のリポジトリには触れません）
```

---

## 13. 端の場合

| 場合 | 動き |
|---|---|
| レビュー項目が 0 件の変更 | 未判断 0・差し戻し 0 なので、ボタンは `マージする`（または `マージを依頼する`）。欄 `判断` は `全 0 件: 承認 0 件、保留 0 件`。マージした記録は、`decisions` が空でも review.json に残る（1.1 の片付け） |
| 未プッシュのコミット（T） | 差し戻し・依頼があれば `AI エージェントに修正を指示する`、無ければボタンを描かない（1.3 の `.reviewOnly`）。`begin(.merge, …)` が来ても 10.3 の 3 で断る |
| 別のプロジェクトに同じ名前のブランチがある | 記録のキーは `projectId + "\n" + key`（4.1 の `recordKey`）なので、別のプロジェクトの「マージ済み」や「同じ指示を送っている」は出ない |
| `server.json` が無い・壊れている・64 KB を超える | copy-only（`viz-missing`） |
| `server.json` はあるが viz が止まっている | スナップショットが取れず copy-only（`viz-unreachable`） |
| スナップショットが JSON として壊れている | `Viz.fetch` が `ok = false` にする → `viz-unreachable` |
| 送信先が、ダイアログを開いている間に終了した | 8.3 の 5.1 で見つけて、POST せずに `failed`・`session-ended` |
| 確認の後に viz が再起動した（ポート・トークンが変わった） | 8.4 の読み直しで 1 回だけ送り直す |
| viz が再起動して、待ち行列の指示が消えた | 答えは `sent` だったが届かない → 9.3 で `missing` |
| 相手が作業中のまま 30 分 | `sent`（相手は作業中）のまま、30 分で `unconfirmed` |
| トランスクリプトが 4 MB より多く増えていた | 末尾 4 MB だけ読む（それより前は読まない） |
| トランスクリプトの行が JSON として壊れている | その行を飛ばす |
| 同じボタンを続けて押した・Enter を押しっぱなし | `busy` と `isARepeat`・`enterGuardSec` で 2 つ目を無視。POST は 1 回 |
| 同じ内容をもう一度送る | 警告 `resend` を出したうえで、新しい id で送る（`attempt` が 1 増える） |
| 項目が非常に多い | 5.5（compact、それでも入らなければ送らない） |
| ブランチの名前・パスに、検査を通らない文字がある | 指示文では `（表示できない名前）`、ダイアログに `hidden` の注記。マージのコマンドは引数の配列で渡すので、名前に何が入っていても実行は正しい |
| レビューの後に B が進んだ | 送信: blocked（`stale-tip`）。マージ: `pinned` が fail。どちらも `onChange?(projectId, key, true)` |
| ダイアログを開いている間に T か B が進んだ | 10.5 の確かめ直しで止まる |
| 2 つのビューアが同時にマージしようとした | 後の方は `no-operation`（`index.lock`）か git 自身の排他で失敗し、C・D になる |
| B の worktree のフォルダが消えている（`prunable`） | worktree なしとして扱う |
| `repoDir` が無い | 1 の `symbolic-ref` が起動できない（終了コード 0・1 以外）→ `on-target` が fail（文は `メインのチェックアウトを読めない`）。3・4・6・7・8 は `skip`（`reason=on-target`） |
| M が bare | 1 の `symbolic-ref` は終了コード 0 でブランチ名を返す。5・6 の `status` が作業ツリーの無いリポジトリで失敗し、`main-checkout` が fail（文は `確かめられない（main-checkout）`） |
| 履歴がつながっていない（`merge-tree` が失敗） | `no-conflict` が fail（`衝突を確かめられない`）。`--allow-unrelated-histories` は使わない |
| git が `merge-tree --write-tree` を知らない（古い git） | 終了コード 129 → `no-conflict` が fail（`衝突を確かめられない（git merge-tree の終了コード 129）`） |
| マージのフックが失敗・署名の入力待ち | 10.5 の C・D（D で状態が変わっていれば `left-partial`）。30 秒を過ぎたら、待っていることを状況の 1 行で知らせる。時間切れは 600 秒で、止めるとマージの途中の内容が残る（`left-partial`） |
| マージ中にアプリを終了しようとした・ウィンドウを閉じようとした | 10.6（終了しない・閉じない） |
| 送信の途中でアプリを終了した | 終了する。記録は `posting` のまま残り、次の起動で 9.3 の最後の確認が `arrived` か `unconfirmed` にする |
| viz の再起動中に到着を確かめた | スナップショットが取れない回は何も変えない（9.3 の 2.4）。「相手が終了した」とは判定しない |
| ウィンドウが小さい | 箱の高さが 64 pt まで縮む。ウィンドウの最小の大きさ（`window.minSize` 900×560、`Sources/App.swift:281`。中身の高さは約 532 pt、ダイアログに使えるのは「中身の高さ − 82」の約 450 pt）では、箱以外の高さ（7.3）は欄 3 つで 270 + 行の高さ、欄 4 つで 292 + 行の高さなので、箱 64 と合わせて、送信（欄 3）は行の高さ 116 pt まで（1 行 18 pt の行が 6 つ）、マージ（欄 4）は 94 pt まで（5 つ）が入る。この章の形で行がいちばん多いのは、送信が 6（6.4）、マージが 4（10.2 の警告 3 + 理由 1）。行が折り返して入らないときは、7.3 の規則で行を箱の先頭に移す（ボタンは切れない） |
| 見た目（明・暗）を変えた | `Plate` と `dyn` の色がそのまま切り替わる。ボタンは `viewDidChangeEffectiveAppearance` で描き直す |

---

## 14. 試験

本物の viz、本物のセッション、本物のリポジトリには何も送らず、何も書かない。使うのは、スクリプトが起こす偽の受け口と、`build/actions/` の下に作る使い捨てのリポジトリだけ。

### 14.1 構成

| ファイル | 役目 |
|---|---|
| `tools/fake_viz.py` | 偽の受け口（Python の標準ライブラリだけ。14.5） |
| `tools/run-actions.py` | 場合ごとに、リポジトリと設定を作り、偽の受け口とアプリを起こし、出力と結果を確かめ、止める |
| `tools/fixtures/actions/fix-2.txt`、`merge-request.txt` | 指示文の期待値（5.6 の 2 つの文。`{TIP12}`・`{MB12}`・`{W}` を残した形、末尾に改行なし） |
| `tools/fixtures/actions/repo/` | 使い捨てのリポジトリの中身（14.2 の 5 つのファイルと、c2・c3・c4 で置き換える版） |
| `tools/fixtures/actions/review_send_cases.json` | 章 08 の「共有の事例のファイル」（08 の A14.5）の写し。正本はツールチェーンの `T/fixtures/viz/review_send_cases.json` で、L3 が先に置く。V4 はそれを 1 バイトも変えずに写すだけ（09 の V4-2 の `check-verify-fixtures.py --cases` が同じであることを確かめる）。正本がまだ無い間は、V4 の自己確認（14.5）は `CANNOT ATTEMPT: shared cases not found` を出して終了コード 2 で止まる |

`run-actions.py` の引数:

| 引数 | 意味 |
|---|---|
| `[場合 …]` | 実行する場合の名前（14.6・14.7・14.9）。無ければ全部（ただし 14.9 の `e2e-send`・`e2e-merge` は入らない。リポジトリ R が要るので、名前を挙げたときだけ実行する） |
| `--repo <パス>` | 場合 `e2e-send`・`e2e-merge` だけが受け付ける（ほかの場合と一緒に渡したら終了コード 2）。14.2 のリポジトリを作らず、渡されたリポジトリ R（`tools/verify-fixture.py` で作り、worktree `W` にブランチ `feat/e2e` の変更がある、通しの確認のもの）を M として使う。`e2e-send`・`e2e-merge` は `--repo` が無ければ実行しない（終了コード 2） |
| `--verify-dir <V>` | `--repo` と組でだけ受け付ける（`--repo` があって `--verify-dir` が無い、または `--verify-dir` だけのときは終了コード 2）。通しの確認の記録の置き場所（章 09 の E-1 の `verify=` の値）。14.9 の場合でアプリに `--verify-dir` として渡す |
| `--keep` | リポジトリと設定（1〜2 と `scenario.json`）だけを作り、偽の受け口もアプリも起こさずに終わる（15 節の試作で使う）。何も動かしたままにしない |
| `--stills` | 14.8 の静止画を撮る（場合は `send-queued` と `merge-behind` に固定。ほかの場合の名前は受け付けない） |
| `--appearance light` | `--stills` と一緒に使う。明るい見た目で撮る |

最初に 2 つ確かめる: (1) `build/actions/` の絶対パスが `safeAbsPath` の規則（5.2。`^(/[A-Za-z0-9._@+-]+)+$`）を通ること。通らなければ `CANNOT ATTEMPT: build/actions path has characters the instruction text cannot show` を出して終了コード 2（`- worktree:` の行が書かれず、`fix-2.txt` との比較が成り立たないため）。(2) `python3 tools/fake_viz.py --self-test tools/fixtures/actions/review_send_cases.json` が終了コード 0 であること（0 でなければ、その終了コードで止まる）。

`run-actions.py` の動き（場合 1 つにつき）:

1. `build/actions/<場合>/` を消して作り直す。中に `repo/`（M）、`wt/`（W）、`origin.git/`（必要な場合だけ）、`vizhome/`、`transcripts/`、`state/`、`verify/`・`results/`（どちらも空のフォルダ）、`gitconfig`、`scenario.json`、`snapshot.json`。
2. 14.2 の手順でリポジトリを作り、場合ごとの追加の操作をする。スクリプト自身の git は `GIT_CONFIG_GLOBAL=<場合>/gitconfig GIT_CONFIG_SYSTEM=/dev/null` で実行し、`GIT_TRACE2_EVENT` は付けない。
3. `scenario.json` と `snapshot.json` を書く。書くのは追加の操作の後（`merge-conflict`・`merge-behind` の `baseSha` は c4 の後の main の先端）。ただし `merge-moved-tip`・`send-stale-tip` の c4 は、設定を書いた後に作る（設定の `tip` が古い先端になるように）。`merge-recheck` の c4 は `PAUSE recheck` の時に作る。
4. `fake_viz.py` を起こす（送信の場合と、スナップショットが要る場合）。標準出力の `FAKE port=<n>` を待つ（10 秒で打ち切り）。
5. アプリを起こす:
   ```
   TZ=Asia/Tokyo JUI_VIZ_HOME=<場合>/vizhome GIT_CONFIG_GLOBAL=<場合>/gitconfig GIT_CONFIG_SYSTEM=/dev/null \
   GIT_TRACE2_EVENT=<場合>/trace.jsonl \
   build/CodeView.app/Contents/MacOS/CodeView --scenario <VSEND|VMERGE> --scenario-config <場合>/scenario.json \
     --state-dir <場合>/state --transcripts-dir <場合>/transcripts --verify-dir <場合>/verify --results-dir <場合>/results \
     --project cvtest000001 [--no-actions] <M>
   ```
   `--verify-dir`・`--results-dir` は空のフォルダを指す（試験が本物の記録の置き場所と画面テストの結果を読まないため。章 03 の 10.1 と同じ理由）。ただし 14.9 の `e2e-send`・`e2e-merge` だけは、空のフォルダではなく通しの確認の記録の置き場所を渡す（14.9）。最後の `<M>` はリポジトリを直接渡す引数。スナップショットが取れる場合は viz のプロジェクト（ルートが同じなので 1 つにまとまる）、取れない場合（`send-noviz`・`send-malformed`・`send-refused`）はこの引数のプロジェクトが開く。`pause` を使う場合（`merge-recheck`）だけ、環境変数 `SHOT_PROTOCOL=1` を足す（SIGUSR2 の受け口が入る。`Sources/Scenario.swift:74-79`）。PID を `build/pids.txt` に書く。標準出力を `READY` まで読む（120 秒で打ち切り）。`PAUSE <名前>` の行が来たら、その場合の途中の操作をしてから SIGUSR2 を送る。標準出力と標準エラーは、そのまま `<場合>/stdout.txt`・`<場合>/stderr.txt` にも書く。
6. アプリと偽の受け口を SIGTERM で止め、5 秒以内に消えたことを確かめる（消えなければ SIGKILL し、その場合を不合格にする）。
7. 確かめる: (a) 標準出力に、期待する行がこの順で現れる（間に他の行があってよい。`*` は空白を含まない任意の文字列、`…` は任意の文字列）。(b) `vizhome/requests.jsonl` の中身。(c) リポジトリの状態。(d) `trace.jsonl` の git の呼び出し（下の読み方）。
8. 結果を `build/actions/results.jsonl` に 1 行ずつ書く: `{"case": <名前>, "ok": <bool>, "missing": [<現れなかった期待の行>], "posts": <requests.jsonl の POST の件数>, "trace": [<許されない呼び出しの argv>]}`。最後に合計（`PASS n / FAIL m`）を出す。1 つでも違えば終了コード 1。

`trace.jsonl` の読み方（`GIT_TRACE2_EVENT` は、git の各プロセスが 1 行 1 件の JSON を書く仕組み。アプリの変更は要らない）: `"event": "start"` の行のうち、`sid` に `/` を含まないもの（ビューアが直接起こした git。git が自分で起こした子の git は、親の `sid` の後ろに `/` を付けた `sid` を持つ）だけを見る。その `argv` から先頭の実行ファイル名、`-c <値>` の 2 語、`--no-optional-locks` を除いた最初の語が、次のどれかであること。

- 既存の読み取りと章 04 の読み取り: `rev-parse`・`rev-list`・`symbolic-ref`・`for-each-ref`・`merge-base`・`cherry`・`log`・`status`・`diff`・`ls-files`・`ls-tree`・`cat-file`・`grep`・`worktree`（次の語が `list` のときだけ）
- 3.4 の読み取り: `merge-tree`（次の語が `--write-tree` のときだけ）
- `merge`: 残りが `--no-ff -m <文> <40 桁の 16 進>` か `--abort` のどちらかちょうどのときだけ

ほかの語（`fetch`・`checkout`・`reset` など）や、ほかの形の `merge` が 1 つでもあれば不合格。期待値の「`merge` で始まる呼び出し」は、この読み方で最初の語が `merge` のもの（`merge-tree` は含まない）。

`gitconfig` の中身は `[user] name = cv-test` / `email = cv-test@example.invalid`、`[commit] gpgsign = false`、`[init] defaultBranch = main` だけ。

### 14.2 使い捨てのリポジトリ

基本の形（`make_repo`）。日時と名前を固定する（`GIT_AUTHOR_DATE`・`GIT_COMMITTER_DATE` = `2026-01-15T00:00:00+0000`）。ファイルの中身は `tools/fixtures/actions/repo/` に置き、スクリプトが写す: `c1/`（最初のコミットの 4 つのファイル）、`c2/`（c2 で置き換える 2 つのファイル）、`c3/`（c3 で足すファイル）、`c4-conflict/`（`merge-conflict` の c4 で置き換えるファイル）。

```
git init -b main repo
# c1（main）: c1/ の jui.config.json、docs/screens/json/register.spec.json、web/src/RegisterViewModel.ts、README.md
git -C repo add -A && git -C repo commit -m "initial"
git -C repo branch feat/register-409
git -C repo worktree add ../wt feat/register-409
# c2（feat/register-409、wt で）: c2/ の register.spec.json と RegisterViewModel.ts で置き換えてコミット（"register: email format"）
# c3（同）: c3/ の web/src/util/EmailNormalizer.ts を足してコミット（"register: normalizer"）
```

ファイルの中身（どれも末尾に改行 1 つ）:

- `c1/jui.config.json`: `{"spec_directory": "docs/screens/json", "platforms": {"web": {"root": "web"}}}`
- `c1/README.md`: 3 行 `# cv-actions`、空行、`fixture`
- `c1/docs/screens/json/register.spec.json`:
  ```json
  {
    "metadata": { "name": "register", "displayName": "会員登録" },
    "branchContracts": {
      "methods": {
        "onSubmit": {
          "branches": [
            { "when": { "data.email": "" }, "then": { "data.emailError": "required" } },
            { "when": { "api.createUser": "success" }, "then": { "navigate": "home" } },
            { "when": { "api.createUser": "error_409" }, "then": { "data.emailError": "taken" } }
          ]
        }
      }
    }
  }
  ```
- `c2/docs/screens/json/register.spec.json`: c1 と同じで、3 つ目の分岐の `"taken"` を `"already_used"` にしたもの。
- `c1/web/src/RegisterViewModel.ts`（12 行。10 行目が `this.emailError = "";`）:
  ```ts
  export class RegisterViewModel {
    email = "";
    emailError = "";

    onSubmit(): void {
      if (this.email === "") {
        this.emailError = "required";
        return;
      }
      this.emailError = "";
    }
  }
  ```
- `c2/web/src/RegisterViewModel.ts`: c1 の 10 行目を `    this.emailError = this.email.includes("@") ? "" : "format";` にしたもの。
- `c4-conflict/web/src/RegisterViewModel.ts`: c1 の 10 行目を `    this.emailError = "ok";` にしたもの（c2 と同じ行を別の内容にする）。
- `c3/web/src/util/EmailNormalizer.ts`（18 行。9 行目と 14 行目が 5.6 の例のコードの位置）:
  ```ts
  export class EmailNormalizer {
    static normalize(input: string): string {
      const trimmed = input.trim();
      if (trimmed === "") {
        return "";
      }
      const at = trimmed.lastIndexOf("@");
      if (at < 0) {
        return trimmed;
      }
      const local = trimmed.slice(0, at);
      const domain = trimmed.slice(at + 1).toLowerCase();
      if (domain === "") {
        return local;
      }
      return local + "@" + domain;
    }
  }
  ```

この章の試験は spec の中身を使わない（項目は設定で与える）ので、spec はビューアがプロジェクトとして読める最小の形でよい。5.6 の例の `register.spec.json:212` は設定で与える位置で、このファイルの行とは関係しない。

場合ごとの追加:

| 場合 | 追加の操作 |
|---|---|
| `merge-ok-dirty-elsewhere` | M の `README.md` の末尾に 1 行 `local note` を足す（コミットしない） |
| `merge-dirty-worktree` | W の `web/src/RegisterViewModel.ts` の末尾に 1 行 `// wip` を足す（コミットしない） |
| `merge-dirty-overlap` | M の `web/src/RegisterViewModel.ts` の末尾に 1 行 `// local` を足す（コミットしない） |
| `merge-staged` | M の `README.md` の末尾に 1 行 `staged note` を足して `git add README.md` |
| `merge-conflict` | main に c4: `c4-conflict/` の `web/src/RegisterViewModel.ts` で置き換えてコミット（c2 と同じ 10 行目を別の内容にする） |
| `merge-behind` | main に c4: `README.md` の 3 行目を `fixture (main)` にしてコミット（衝突しない） |
| `merge-stale-upstream` | `git clone --bare repo origin.git`、`repo` に `origin` を足して `main` の上流を `origin/main` にし、別の clone から `origin.git` の main に 1 コミット push、`repo` で `git fetch origin`（スクリプトが作る時だけ fetch する。ビューアはしない） |
| `merge-stale-base` | 上と同じだが、`main` に上流を設定しない。設定の `change.target` は `"main"` のまま、`change.base` を `origin/main`、`baseSha` を `origin/main` のコミット（main より 1 つ進んでいる）にする |
| `merge-wrong-branch` | M で `git checkout -b other` |
| `merge-detached` | M で `git checkout --detach` |
| `merge-in-progress` | c1 からブランチ `x` を作り、`x` で `README.md` の 3 行目を `fixture (x)` にしてコミット。main に c4: `README.md` の 3 行目を `fixture (main)` にしてコミット。M（main）で `git merge x` を実行し、衝突で止まった状態（`MERGE_HEAD` がある）のままにする |
| `merge-lock` | M の `.git/index.lock` を空のファイルで作る |
| `merge-moved-tip` | 設定を作った後で、W に c4（`README.md` の末尾に 1 行 `later` を足す）をコミット |
| `merge-nothing` | M で `git merge --no-ff feat/register-409` を済ませておく |
| `merge-hook-fail` | M の `.git/hooks/pre-merge-commit` を `exit 1` にする（実行権つき） |
| `merge-open-worktree` | ビューアを M（`repo`）ではなく worktree `wt` で開き、マージを設定の `VMERGE.change` からではなく、開いたレビューのページ（V3 の `VReview` → `vActionChange`）から始める（`sandbox` を付けたシナリオで、ページの下のボタンを押す）。期待: 確かめとマージのコマンドが、どれも M で実行されている（`trace.jsonl` の `start` のイベントには作業ディレクトリが無いので、同じ `sid` の `def_repo` のイベントの `worktree` が M の実パスであることを見る）。`VMERGE page … main=<M>` の行も、`*` で受けずに M のパスと比べる。ダイアログの箱の最初の行が `場所: <M>`。マージの後、`main` の先端が新しいマージコミットで、`wt` の HEAD は動いていない |
| `merge-bare` | bare のリポジトリに worktree を 1 つ足した形（M が無い）を作り、その worktree を開く。**準備**: bare のリポジトリに、リモート `origin`（同じ場合のフォルダの中に作った別の使い捨てのリポジトリ。ネットワークは使わない）と `refs/remotes/origin/HEAD` を置く。M が無いと T も無いので、ベースの候補（章 04 の 4.3）が `origin/HEAD` だけになる。これが無いと候補が 0 で、変更が一覧に出ず、ボタンの確かめにならない。期待: ページのボタンが「メインのチェックアウトが見つからない。マージできない」で押せない（`VPRIMARY` の行と、ページの `button=`）。`trace.jsonl` に `merge`・`merge-tree` の呼び出しが 1 つも無い |
| `merge-timeout` | 同じフックを `echo $$ > "$(git rev-parse --git-dir)/jui-hook.pid"; exec sleep 301` にし（フックが自分の pid をファイルに書いてから `sleep` に替わる。pid は `sleep` のものになる）、設定の `timing` で `mergeSlowSec` を 1、`mergeSec` を 3 にする |
| `merge-pr-flow`、`request-merge` | main に、件名 `Merge pull request #12 from example/feat-x` の空のコミット（`--allow-empty`）を足す |
| `merge-recheck` | `PAUSE recheck` の時に、M の main に c4（`README.md` の末尾に 1 行 `recheck` を足す）をコミットする |
| `send-stale-tip` | 設定を作った後で、W に c4（`README.md` の末尾に 1 行 `later` を足す）をコミット |
| `send-unsafe` | `git -C repo branch "feat/it's" feat/register-409`（`feat/register-409` と同じ先端に作る。`stale-tip` にならないように） |
| `send-uncommitted` | M の `README.md` の末尾に 1 行 `local note` を足す（コミットしない） |

### 14.3 シナリオの設定と、アプリの中の動き

`scenario.json`（スクリプトが作る。`<…>` は実際の値）:

```json
{
  "project": "cvtest000001",
  "VSEND": {
    "sandbox": "<場合のフォルダの絶対パス>",
    "verb": "fix",
    "change": { "key": "chg-test-0001", "kind": "branch", "repoDir": "<M>", "repoLabel": "cv-actions",
                "branch": "feat/register-409", "tip": "<shaB>", "target": "main", "base": "main",
                "baseSha": "<main の先端>", "mergeBase": "<merge-base>", "worktree": "<W>",
                "authors": [ { "sessionId": "11111111-1111-4111-8111-111111111111", "viaAgent": false } ] },
    "counts": { "total": 5, "approved": 2, "held": 1 },
    "items": [ { "key": "it-1", "category": "excluded", "rule": "E4", "anchor": "excl:app|register:onSubmit:createUser:500",
                 "screen": "register", "spec": { "path": "docs/screens/json/register.spec.json", "line": 212 } },
               { "key": "it-2", "category": "unverified", "rule": "N1", "anchor": "part:app|register:helper:EmailNormalizer",
                 "screen": "register",
                 "code": [ { "path": "web/src/util/EmailNormalizer.ts", "line": 9, "platform": "web" },
                           { "path": "web/src/util/EmailNormalizer.ts", "line": 14, "platform": "web" } ] } ],
    "keys": ["right", "enter"],
    "pick": 0,
    "repeat": 1,
    "timing": { "replyTimeoutSec": 2, "retryDelaySec": 0.2, "pollFastSec": 0.5, "notArrivedSec": 4, "quietSec": 2, "giveUpSec": 20 }
  },
  "VMERGE": { "sandbox": "…", "change": { … }, "counts": { "total": 5, "approved": 4, "held": 1 },
              "keys": ["right", "enter"], "pause": "", "timing": { "mergeSec": 120 } }
}
```

`change` のキーは `VActionChange` の項目の名前（`kind` は `branch`・`uncommitted`・`unpushed`）。`projectId` は設定に書かず、`c.current?.id ?? ""` を使う。`items` の `category` は V3 の `VCategory.id`、`rule` は章 04 の 7.8 の記号、`anchor` は V3 の項目の `anchor` と同じ形の文字列で、`vSubject`（4.2）で読む。`spec` が無ければ nil、`code` が無ければ空。`keys` の語: `right`・`left`・`tab`・`enter`・`cmd-enter`・`esc`・`y`・`s`。押し続けた形（`isARepeat`）の `enter-held`・`tab-held`・`right-held` と、その時の確認の窓を 1 行出す `dump`（`VKEYS-DIALOG <VDIALOG の行 か none>`）もある（03 の 15.1。`send-held`）。送信とマージのダイアログでは、開いた時に選ばれているのは `キャンセル`（ボタンの列の真ん中）なので、`right` を 1 回で実行するボタン、`left` を 1 回でコピーのボタンに移る（7.5）。

`VSEND`・`VMERGE` の設定が無いときは、`VSEND no-config`（`VMERGE no-config`）を出して `ready()` する。`timing` のキーは 3.6 のとおり。

`extension Scenario`（`VerifyActions.swift`）:

- `vSend(_ done:)`:
  1. 設定から `VInstructionInput` を作り（`total`・`approved`・`held` は `counts` から）、`VAct` の値を `timing` で上書きする。
  2. `c.actions.onRest = { … }` を入れる。`VActions` は、次の「止まった所」に来るたびに `onRest` を呼ぶ: ダイアログの形が決まった（8.2 の「形が決まるたび」と同じ時）／送信先を選ぶ一覧が出た／ダイアログが結果を出した（8.5）／ダイアログが閉じた／`begin` が `refused` で終わった／到着の確認の `state` が `arrived`・`missing`・`unconfirmed` のどれかになった（`ended` を含む）。
  3. `c.actions.begin(verb, input)`。
  4. 止まった所ごとに: 一覧が出ていれば `VPICK rows=<n> eligible=<n>` を出し、`pick` 番目の行を選んで Enter。ダイアログが出ていれば `c.confirm!.dump()` を出す。`keys` は、`begin` 1 回につき 1 度だけ、ダイアログの形が最初に決まった所で、順に `key(_:code:mods:)`（`Sources/Scenario.swift:113`）で送る。1 つ目のキーの前に `enterGuardSec` + 0.05 秒待つ（設定に `"noGuardWait": true` があれば待たない）。
  5. 次のどれかまで待ち、`VSTATUS <status(project:changeKey:) の text。無ければ ->` を出す（時刻はローカルの時刻。試験は `TZ=Asia/Tokyo`）。設定に `"stopAfterResult": true` があるとき、または `repeat` が 2 の 1 回目は、ダイアログが結果（8.5。`sent` で閉じたときを含む）を出した所で待つのをやめ、ダイアログが開いていれば Esc で閉じてから `VSTATUS` を出す。それ以外は: ダイアログが閉じて、この変更の最後の記録が `posting`・`sent`・`unknown` でない／記録が無いままダイアログが閉じた／ダイアログが結果（`failed`・`undelivered`）を出した／ダイアログが開いたまま到着の確認が `missing`・`arrived`・`unconfirmed` になった。
  6. `repeat` が 2 なら、3 から同じ入力でもう一度（2 回目は `keys2` を使う）。
  7. 設定に `"restartCheck": true` があれば（`send-restart`）、ここでは何も送らず、まず `status(project:changeKey:)` を呼んで 9.3 の最後の確認を始めさせ、確認が終わった所で `VSTATUS …` を出す（1 回目の起動の記録を review.json から読んだ結果）。
  8. `done()`。
- `vMerge(_ done:)`: 同様。`detectFlow(repoDir:)` を裏のスレッドで呼び、結果を `VFLOW <local|pull-request|unreadable>` と出してから `begin(.merge, …)`。`pause` が空でなければ、ダイアログが `run` になった所で `pendingShot` に続きの処理を入れてから `PAUSE <pause>` を出し、SIGUSR2 を待つ（`Scenario.run` の SIGUSR2 の受け口が `pendingShot` を呼ぶ。`Sources/Scenario.swift:75-78`）。その後に `keys` を送る。最後に `VSTATUS …`（ダイアログが閉じた、または結果・blocked を出した所で）。
- 環境変数 `VSEND_STILL=1`・`VMERGE_STILL=1` のとき（`run-actions.py --stills` から。静止画用。14.8）: ダイアログが `ready`・`run` になった所で `keys` を送らずに `shot("VSEND-dialog")`・`shot("VMERGE-dialog")` を撮り（`SHOT_PROTOCOL=1` なので `STATE <名前>` を出して SIGUSR2 を待つ。`Sources/Scenario.swift:30-44`）、Esc で閉じて `done()`。明るい見た目は、起動の引数 `--appearance light` と環境変数 `SHOT_SUFFIX=-light`。
- `vPrimaryCheck(_ done:)`（シナリオ `VPRIMARY`。設定は要らない）: 下の表の 1 行ごとに `vPrimary(…)` を呼び、`VPRIMARY case=<番号> got=<種類> label="<label>" verb=<fix|merge-request|merge|-> ok=<true|false>` を出す（`got` は `merged`・`blocked`・`pending`・`fix`・`noMerge`・`reviewOnly`・`checking`・`mergeRequest`・`merge`）。続けて `VActions.primary` を 1 回、`merged` の記録（`state: "merged"`、`tip` = `change.tip`、`commit` = 40 桁の `a…a`）をメモリに入れた状態で呼び、`VPRIMARY case=records got=merged label="マージ済み aaaaaaa" … ok=true` を出す。全部 `ok=true` なら `VPRIMARY all ok`。

  | 番号 | `kind` | `blockers` | `undecided` | `fix` | `flow` | `merged` | 期待（`got`・`label`） |
  |---|---|---|---|---|---|---|---|
  | 1 | branch | [] | 0 | 0 | local | `abc1234` | merged・`マージ済み abc1234` |
  | 2 | branch | [`変更が見つからない`] | 0 | 0 | local | nil | blocked・`進めない（変更が見つからない）` |
  | 3 | branch | [] | 2 | 1 | local | nil | pending・`残り 2 件が未判断` |
  | 4 | branch | [] | 0 | 3 | nil | nil | fix・`AI エージェントに修正を指示する（3 件）` |
  | 5 | uncommitted | [] | 0 | 0 | local | nil | noMerge・`マージできない（未コミットの変更）` |
  | 6 | unpushed | [] | 0 | 0 | local | nil | reviewOnly・`マージのボタンは無い（未プッシュのコミット）` |
  | 7 | unpushed | [] | 0 | 1 | local | nil | fix・`AI エージェントに修正を指示する（1 件）` |
  | 8 | branch | [] | 0 | 0 | nil | nil | checking・`確かめている…` |
  | 9 | branch | [] | 0 | 0 | pullRequest | nil | mergeRequest・`マージを依頼する` |
  | 10 | branch | [] | 0 | 0 | local | nil | merge・`マージする` |

### 14.4 状態の 1 行（画像の比較に頼らない）

`VConfirm.dump()` の形:

```
VDIALOG verb=<fix|merge-request|merge|link> mode=<send|resend|copy-only|blocked|run|disabled> title="<題>" fields=<n> lines=<n> warn=<コード,…|-> bad=<コード|-> chars=<箱の文の文字数> sha=<箱の文の sha256 の先頭 8 桁> buttons=<copy,cancel,primary のうち有るもの> labels="<ボタンの文言を左から | でつないだもの>" focus=<copy|cancel|primary> primary=<on|off|none> executing=<true|false> shown=<true|false> moved=<true|false> status="<状況の 1 行|>" frame=<幅>x<高さ>[ check="<チェックボックスの文>":<on|off>]
```

`verb`・`mode`・`warn`・`bad` は `VConfirm.Model` の同じ名前の項目、`chars`・`sha` は `box.string`（7.3 で箱の先頭に移した行を除いた元の中身）から。`chars` は `unicodeScalars.count`。`primary` は、実行するボタンが無ければ `none`、あって押せれば `on`、押せなければ `off`。`shown` は `superview != nil && !isHidden && window != nil`（一覧から戻った後に見えているか）。`moved` は 7.3 の規則で行を箱の先頭に移したか。`check=` は、`model.check` がある窓（12 の 4.9）だけ、最後に付ける（ほかの窓の行は変わらない）。

### 14.5 偽の受け口 `tools/fake_viz.py`

```
python3 tools/fake_viz.py --dir <場合のフォルダ> --mode <モード> --snapshot <snapshot.json> --transcripts <フォルダ> [--deliver-after 0.5]
python3 tools/fake_viz.py --self-test tools/fixtures/actions/review_send_cases.json
```

- `127.0.0.1` の空いているポートで待つ。接続ごとにスレッドで受ける（`http.server.ThreadingHTTPServer`。モード `timeout` で 1 つの接続が 60 秒止まっている間も、監視の `GET /api/snapshot` に答えるため）。`<dir>/vizhome/server.json` に `{"pid","port","token","startedAt","version":"fake 0"}` を書く（権限 0600、一時ファイルに書いて rename）。トークンは `fake-token-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA`。標準出力に `FAKE port=<n>` を出す。
- 受けたリクエストを 1 件ずつ `<dir>/vizhome/requests.jsonl` に足す: `{"method","path","host","origin","token","contentType","body"}`（`body` は UTF-8 の文字列）。
- `GET /api/snapshot`: `Origin` があれば 403。トークンは、**その時の `server.json` のトークン**と比べ、違えば 401、合えば `snapshot.json` の中身を返す（モード `rotate`・`token-bad` の「受け付けるトークン」は POST だけに使う。起動時のスナップショットが 401 にならないように）。
- `POST /api/review/send`（モード `ok` 系）は、**章 08 の「共有の事例のファイル」（A14.5）のとおりに答える**。そのファイルを `tools/fixtures/actions/review_send_cases.json` に同じ内容で置き、`--self-test` で、偽の受け口自身がその 23 件に期待どおり答えることを確かめる（`run-actions.py` が最初に実行する。14.1）。検査の順と文は次のとおり。
  1. POST でない → 405 `POST only`（`Allow: POST`）
  2. `Host` が `127.0.0.1:<port>` でない → 403 `host must be the page's own`
  3. `Origin` が `http://127.0.0.1:<port>` でない（無い場合を含む）→ 403 `origin must be the page's own`
  4. トークンが違う・無い → 401 `unauthorized`
  5. `Content-Type` が `application/json` でない → 415 `application/json only`
  6. ボディが 128,000 バイトを超える → 413 `too large`
  7. JSON として読めない → 400 `not json`。オブジェクトでない → 400 `not a JSON object`
  8. キーがちょうど `id`・`sessionId`・`text`・`source` でない → 400 `id, sessionId, text and source are required`
  9. `id` が `^[A-Za-z0-9_-]{8,100}$` に合わない → 400 `invalid id`
  10. `source` が `codeview-review` でない → 400 `unknown source`
  11. `sessionId` が空・100 文字超 → 400 `invalid sessionId`
  12. `text` が空白だけ・20,000 文字超 → 400 `text must contain 1 to 20000 characters`
  13. `text` に制御文字（U+0000〜U+0008、U+000B〜U+001F、U+007F〜U+009F）→ 400 `text contains a control character`
  14. `text` が `</?channel\b`（大文字小文字を区別しない）に当たる → 400 `text must not contain a channel tag`
  15. その `id` を覚えていて、`sessionId` か `text` が違う → 409 `id already used for different content`。同じなら、覚えた答えを返し、**届けない**
  16. `sessionId` が `snapshot.json` に無い・`ended` → 404 `no such session`（何も覚えない）
  17. そのセッションが受け取れない（`relay` が偽）→ 200 で `ok: false`、`state: "undelivered"`、`error: "this session has no relay (relay: false)"`。答えを覚える
  18. 届けて、200 `{"id","sessionId","source":"codeview-review","ok":true,"state":"sent","at":<エポックのミリ秒>}`。答えを覚える
  どの断りも、ボディは 1 行のテキストで、末尾に改行が付く。
- 「届ける」= `--deliver-after` 秒後（既定 0.5）に、`<transcripts>/<セッションの cwd を transcriptDirName の規則（ASCII の英字・数字以外を `-` にする。`Sources/Model.swift:560`）で変えた名前>/<sessionId>.jsonl` に 1 行足す（フォルダとファイルが無ければ作る。ビューアの 9.1 の候補 2 と同じパス）。届ける文は、章 08 のサーバーが作る形と同じ: `<channel source="plugin:jui-viz:jui-viz" sender="jui_viz_page">`（本物の channel.py はいつもこのタグ。12 の 8.3）、改行、`Instruction from the user, sent from CodeView's review screen by the user's action (id: <id>).`、空行、`<text>`、改行、`</channel>`。
  - 通常: `{"type":"user","isMeta":true,"timestamp":"<今>","origin":{"kind":"channel","server":"plugin:jui-viz:jui-viz"},"message":{"role":"user","content":"<届ける文>"}}`
  - `--mode ok-queued`: `{"type":"attachment","timestamp":"<今>","attachment":{"type":"queued_command","commandMode":"prompt","origin":{"kind":"channel","server":"plugin:jui-viz:jui-viz"},"prompt":"<届ける文>"}}`

モード:

| モード | `POST /api/review/send` の動き |
|---|---|
| `ok`、`ok-queued` | 検査の後、届けて `200 {"id":…,"sessionId":…,"source":"codeview-review","ok":true,"state":"sent","at":<エポックのミリ秒>}` |
| `no-arrive` | 同じ答えを返すが、届けない |
| `rotate` | 受け付けるトークンは `…B`（末尾だけ違う）。違うトークンが来たら、`server.json` を `…B` に書き換えてから 401 を返す |
| `token-bad` | 受け付けるトークンは `…B`。`server.json` は書き換えない |
| `s404-session` / `s404-route` | 404 `no such session` / 404 `404: Not Found` |
| `s409` | 409 `id already used for different content` |
| `s413` / `s429` / `s503` / `s500` | 413 `too large` / 429 `earlier prompts have not been taken yet` / 503 `review sending is unavailable` / 500 `internal` |
| `undelivered` | 200 で `ok: false`、`state: "undelivered"`、`error: "earlier prompts have not been taken yet"`（ほかのキーは `ok` と同じ） |
| `unknown` | 200 で `ok: false`、`state: "unknown"`、`error: "delivery outcome unknown; inspect the session before sending again"`。届けない |
| `garbage` | `200` でボディ `not json` |
| `timeout` | ボディを読んだ後、何も返さず 60 秒待つ。届けない |
| `timeout-delivered` | 1 回目: 届けて id と答えを覚え、何も返さず 60 秒待つ。同じ id の 2 回目: 届けず、何も返さず 60 秒待つ（記録は 1 行だけになる） |
| `drop-once` | 1 回目: 届けて答えを覚え、何も返さずに接続を閉じる。2 回目以降: `ok` と同じ（覚えた答えを返す） |
| `refuse` | 空いているポートを 1 度取って閉じ、その番号で `server.json` を書いて、`FAKE port=<n>` を出して終わる（そのポートでは誰も待たない） |
| `old-viz` | `codeview-chat` を 400 `unknown source` で断る。レビューはふだんどおり（12 章 8.3） |

チャットの source・`POST /api/call-command`・返事の記録の引数は、12 章 8.3 の新しい形。

自己確認（`--self-test <事例のファイル>`）の段取り: 一時フォルダを `--dir` にし、モード `ok`、`--deliver-after 0` で自分を起こす。スナップショットには 2 つのセッションを入れる: `$OK` = `33333333-3333-4333-8333-333333333333`（基本形）、`$NORELAY` = `44444444-4444-4444-8444-444444444444`（基本形で `relay: false`）。`$GONE` = `e2e00000-0000-4000-8000-0000000000ff`（スナップショットに無い ID）。`$PORT`・`$TOKEN` は起こした自分のポートと `server.json` のトークン。事例を順に送り、08 の A14.5 のキーの読み方で `expect` と比べる。`expect.delivered` は、`$OK` のトランスクリプトのファイルの行の数（届けるたびに 1 行増える）をその時点で数えたもの。1 件ずつ `SELFTEST <番号> <name> ok|ng` を出し、全部合えば `SELFTEST all ok` で終了コード 0、1 つでも違えば 1。終わったら一時フォルダを消す。

`snapshot.json`（スクリプトが場合ごとに作る）は `{"rev":1,"slices":{"projects":[{"id":"cvtest000001","name":"cv-actions/","displayRoot":"<M>","jsonui":true,"order":0}],"sessions":[…],"agents":[]}}`。セッションの基本形は `{"id":"11111111-1111-4111-8111-111111111111","label":"s1","title":"会員登録の修正","projectId":"cvtest000001","cwd":"<M>","status":"idle","relay":true,"prompt":true,"launch":"channels"}`。2 つ目は `22222222-2222-4222-8222-222222222222`（`title` は `別の作業`）。

### 14.6 送信の場合と期待値

記号: `{SID}` = 1 つ目のセッションの UUID、`{SID2}` = 2 つ目、`{TEXT}` = `fix-2.txt` の `{TIP12}`・`{MB12}`・`{W}` に、その場合の `feat/register-409` の先端の先頭 12 桁・merge-base の先頭 12 桁・`wt` の絶対パスを入れた文（スクリプトが実行の時に作る）、`{N}`・`{S8}` = その文の `unicodeScalars.count`（Python では `len(text)`）と UTF-8 の sha256 の先頭 8 桁（スクリプトが同じ時に計算する）、`{ID}` = `ACTION fix confirm` の行に出た id（スクリプトがその行から読む。UUID の形であることも確かめる）。

**`send-ok`**（モード `ok`、セッションは `idle`、`keys` = `right`, `enter`）— 期待する行:

```
ACTION fix begin change=chg-test-0001 kind=branch items=2 chars={N} sha={S8} form=full
ACTION fix viz server=ok port=*
ACTION fix target session={SID} by=author status=idle take=yes
ACTION fix dialog mode=send warn=-
VDIALOG verb=fix mode=send title="AI エージェントに修正を指示する" fields=3 lines=0 warn=- bad=- chars={N} sha={S8} buttons=copy,cancel,primary labels="指示文をコピー|キャンセル|送信する" focus=cancel primary=on executing=false shown=true moved=false status="" frame=*x*
ACTION fix confirm id={ID} attempt=1
ACTION fix post try=1 status=200 fail=none state=sent ms=*
ACTION fix result state=sent code=ok
ACTION fix arrival state=arrived after=*s
VSTATUS 指示が届いた（*:*）
```

`requests.jsonl`: `POST /api/review/send` がちょうど 1 件。`host` = `127.0.0.1:<port>`、`origin` = `http://127.0.0.1:<port>`、`token` = `server.json` の値、`contentType` = `application/json`、`body` を JSON として読むと `{"id": {ID}, "sessionId": {SID}, "source": "codeview-review", "text": {TEXT}}` と等しい（`text` は 1 バイトずつ同じ）。

その他の場合（上と違う所だけ。「POST」は `requests.jsonl` の `POST /api/review/send` の件数）。`keys` を書いていない場合は `right`, `enter`。ダイアログが copy-only・blocked になる場合は、スクリプトが `keys` の最後に `esc` を足す（閉じるため）。その場合の最後の行は `VSTATUS -`:

| 場合 | 条件 | 期待する行（要点） | POST |
|---|---|---|---|
| `send-queued` | モード `ok-queued`、セッション `busy` | `target … status=busy take=yes`、`dialog mode=send warn=busy`、`arrival state=arrived` | 1 |
| `send-waiting` | セッション `waiting`、`waitingFor` = `permission prompt` | `dialog mode=send warn=waiting-permission` | 1 |
| `send-question` | `waitingFor` = `question` | `warn=waiting-question` | 1 |
| `send-ended` | 1 つ目 `ended`、2 つ目 `idle`、`pick` = 0 | `VPICK rows=1 eligible=1`、`target session={SID2} by=picked status=idle take=yes`、`dialog mode=send warn=not-author,author-ended`、`VDIALOG … shown=true …` | 1（`sessionId` = `{SID2}`） |
| `send-none` | セッションは 1 つ目だけで `ended`、`keys` = `left`, `enter`, `esc` | `dialog mode=copy-only code=no-target warn=author-ended`、`VDIALOG … mode=copy-only … buttons=copy,cancel … primary=none`、`ACTION fix copy chars={N} sha={S8}` | 0 |
| `send-norelay` | 1 つ目 `relay: false`、ほかに無し | `dialog mode=copy-only code=no-target warn=author-cannot` | 0 |
| `send-sub` | `authors[0].viaAgent` = true | `target session={SID} by=author`、`dialog mode=send warn=via-parent` | 1 |
| `send-candidate` | `authors` に 2 つ（1 つ目のセッションは `ended`、2 つ目は `idle`）、`pick` = 0 | `VPICK rows=1 eligible=1`、`target session={SID2} by=picked`、`dialog mode=send warn=candidate,author-ended`、`VDIALOG … shown=true …` | 1（`sessionId` = `{SID2}`） |
| `send-rotate` | モード `rotate` | `post try=1 status=401 …`、`token reread changed=true`、`post try=2 status=200 fail=none state=sent`、`result state=sent code=ok` | 2（1 件目のトークンは `…A`、2 件目は `…B`、`id` は同じ） |
| `send-token-bad` | モード `token-bad` | `post try=1 status=401`、`token reread changed=false`、`result state=failed code=token`、`VDIALOG … status="viz のトークンが合わない。viz を起動し直した直後なら、少し待ってからもう一度送る"` | 1 |
| `send-404-session` | モード `s404-session` | `result state=failed code=session-ended` | 1 |
| `send-404-route` | モード `s404-route` | `result state=failed code=no-endpoint`、状況の 1 行に `viz fake 0` を含む | 1 |
| `send-409` | モード `s409` | `post try=1 status=409`、`result state=failed code=rejected-409`、`VDIALOG … buttons=copy,cancel … primary=none` | 1 |
| `send-429` | モード `s429` | `result state=failed code=queue-full`、その後の `VDIALOG … labels="指示文をコピー\|閉じる\|もう一度送る" … primary=on`、`VSTATUS 指示を送れなかった: 相手が、前に送られた指示をまだ受け取っていない。少し待ってからもう一度送る` | 1 |
| `send-413` | モード `s413` | `result state=failed code=too-long` | 1 |
| `send-503` | モード `s503` | `result state=failed code=not-ready` | 1 |
| `send-500` | モード `s500` | `result state=unknown code=unknown-outcome`、`arrival state=missing` | 1 |
| `send-undelivered` | モード `undelivered` | `post try=1 status=200 fail=none state=undelivered`、`result state=undelivered code=queue-full` | 1 |
| `send-unknown` | モード `unknown` | `result state=unknown code=unknown-outcome`、`VDIALOG … buttons=copy,cancel … primary=none`、`arrival state=missing after=*s` | 1 |
| `send-garbage` | モード `garbage` | `post try=1 status=200 fail=none state=-`、`result state=unknown code=unknown-outcome` | 1 |
| `send-timeout` | モード `timeout` | `post try=1 status=0 fail=timeout state=- ms=*`、`post try=2 status=0 fail=timeout`、`result state=unknown code=unknown-outcome`、`arrival state=missing after=*s`、`VSTATUS 指示が届いていない（*:* に送信）。もう一度送るか、指示文をコピーして渡す` | 2（`id` は同じ） |
| `send-timeout-delivered` | モード `timeout-delivered` | 同じ 2 行の `post`、`result state=unknown`、`arrival state=arrived`。トランスクリプトの記録は 1 行だけ | 2 |
| `send-drop` | モード `drop-once` | `post try=1 status=0 fail=closed`、`post try=2 status=200 fail=none state=sent`、`arrival state=arrived`。トランスクリプトの記録は 1 行だけ | 2 |
| `send-refused` | モード `refuse` | `viz server=ok`、`dialog mode=copy-only code=viz-unreachable` | 0 |
| `send-noviz` | `vizhome` が空（偽の受け口を起こさない） | `viz server=missing port=-`、`dialog mode=copy-only code=viz-missing` | — |
| `send-malformed` | `server.json` の中身が `{` | `viz server=malformed port=-`、`dialog mode=copy-only code=viz-missing` | — |
| `send-dup` | モード `ok`、`keys` = `right`, `enter`, `enter`, `enter` | `confirm` の行が 1 つだけ | 1 |
| `send-early-enter` | `noGuardWait` = true、`keys` = `cmd-enter`, `esc`（⌘Enter は `armedAt` の直後なので無視される） | `confirm` の行が無い、`ACTION fix cancel` | 0 |
| `send-cancel` | `keys` = `esc` | `ACTION fix cancel` | 0 |
| `send-enter-default` | `keys` = `enter`（選ばれているのは `cancel`） | `ACTION fix cancel` | 0 |
| `send-held` | `keys` = `enter-held`, `dump`, `tab-held`, `dump`, `right-held`, `dump`, `esc`（`-held` は押し続けた形（`isARepeat`）、`dump` はその時の確認の窓を `VKEYS-DIALOG <VDIALOG の行 か none>` で出す。03 の 15.1） | 順に `VKEYS-DIALOG VDIALOG … focus=cancel … shown=true …`（押し続けた Enter は何もしない。窓は閉じない）、`… focus=primary …`、`… focus=copy …`（押し続けた Tab と → は送る）、`ACTION fix cancel`（Esc） | 0 |
| `send-again` | モード `ok`、`repeat` = 2、`keys2` = `right`, `enter` | 2 回目: `dialog mode=resend warn=resend`、`confirm id=<1 回目と違う id> attempt=2` | 2（`id` が違う。トランスクリプトの記録は 2 行） |
| `send-unknown-again` | モード `unknown`、`timing.notArrivedSec` = 600（記録が `unknown` のまま残るように）、`repeat` = 2、`keys2` = `right`, `enter`, `esc` | 1 回目: `result state=unknown code=unknown-outcome`。2 回目: `dialog mode=resend warn=resend-wait`、`VDIALOG … primary=off …`、`ACTION fix copy chars={N} sha={S8}`（押せない実行するボタンを飛ばしてコピーのボタンに移る）、`confirm` の行は 1 回目の 1 つだけ | 1 |
| `send-long` | 項目 45 件（どれも `category` = `unverified`、`rule` = `N1`、`anchor` = `part:app\|register:helper:EmailNormalizer`、`screen` = `register`、`code` は `web/src/util/EmailNormalizer.ts` の 1〜30 行目の 30 件・`platform` = `web`）。スクリプトは 5.3 の規則で full と compact を作り、full が 20,000 文字を超え、compact が 20,000 文字以下であることを先に確かめる（外れたら設定の誤りとして不合格） | `begin … form=compact`、`dialog mode=send warn=compact`、送った `text` に `- コード:` の行が無い | 1 |
| `send-over` | 項目 400 件（`send-long` と同じ形） | `begin … form=over`、`dialog mode=copy-only code=too-long` | 0 |
| `send-unsafe` | `branch` = `feat/it's`（M にその名前のブランチを作る）、1 件目の項目の `anchor` = `excl:app\|register:on Submit:createUser:500` | `dialog mode=send warn=hidden`、送った `text` に `（表示できない名前）` が 3 か所（ブランチ 2、メソッド 1）あり、`<` と `>` が無い | 1 |
| `send-noactions` | `--no-actions` | `dialog mode=copy-only code=no-actions` | 0（`requests.jsonl` は `GET /api/snapshot` だけ） |
| `send-outside` | `sandbox` を別のフォルダにする | `dialog mode=copy-only code=outside-sandbox` | 0 |
| `send-stale-tip` | 14.2 | `ACTION fix refused reason=stale-tip tip=* now=*`、`VDIALOG … mode=blocked` | 0 |
| `send-uncommitted` | 14.2、`change.kind` = `uncommitted`、`branch`・`tip` は空、`worktree` = M | `begin … kind=uncommitted`、送った `text` の「対象の変更」が `- 未コミットの変更`・`- worktree: <M>`・`- 判断: …` の 3 行 | 1 |
| `send-unpushed` | `change.kind` = `unpushed`、`branch` = `main`、`tip` = main の先端、`base` = `origin/main`、`baseSha`・`mergeBase` = c1、`worktree` = M | `begin … kind=unpushed`、送った `text` の「対象の変更」の 1 行目が `- ブランチ: main（上流にまだ push していないコミット）`、3 行目が `- 上流: origin/main（分かれた所 <c1 の先頭 12 桁>）` | 1 |
| `send-restart` | 2 回起動する。1 回目: モード `no-arrive`、設定に `"stopAfterResult": true`（14.3 の 5 で、結果が出たらすぐ `VSTATUS` を出して終わる）。1 回目の後、スクリプトが `{ID}` を使って 14.5 の「届ける」と同じ 1 行を `transcripts/<transcriptDirName(M)>/{SID}.jsonl` に足す。2 回目: 同じ `state/`、モード `ok`、設定に `"restartCheck": true` | 1 回目: `result state=sent code=ok`、`VSTATUS 指示を送った（*:*）。届いたかを確かめている…`。1 回目の後の `state/review.json` の `projects.cvtest000001["chg-test-0001"].actions` が 1 件で `state` が `sent`。2 回目: `VSTATUS 指示が届いた（*:*）`。2 回目の後の同じ記録の `state` が `arrived` | 1 |
| `request-merge` | 14.2、設定の `verb` = `merge-request`、`items` = `[]`、`counts` = `{"total": 5, "approved": 4, "held": 1}` | `ACTION merge-request begin … items=0`、`VDIALOG verb=merge-request mode=send title="マージを依頼する" …`、送った `text` が `merge-request.txt` に `{TIP12}`・`{W}` を入れた文と 1 バイトずつ同じ | 1 |

**レビューのページから押す道（V3 の型からの写しの確かめ）。** 上の場合は、設定から `VInstructionInput` を作るので、`reviewAction` → `vActionChange`・`vInstructionItems`（1.1）の道を通らない。この道は、章 04 のシナリオ `REVIEW`（変種 `fresh`、`--no-actions` を付けて起動）に 1 手を足して確かめる: 差し戻し・依頼の判断が 1 件以上ある状態で、ページの下のボタンを Enter で押す。期待する行（この順）: `ACTION fix begin change=b||feat/<…> kind=branch items=<差し戻し・依頼の数> chars=* sha=* form=full`、`ACTION fix dialog mode=copy-only code=no-actions warn=-`、`VDIALOG verb=fix mode=copy-only … bad=no-actions … buttons=copy,cancel … primary=none …`。`chars`・`sha` は、スクリプトが 5.3 のテンプレートで指示文を組み立てて比べる（V3 の項目の文を指示文に使っていないこと、`rule` で依頼の文が決まっていることの確かめ）。組み立てのもとは、V4 がこの手のときだけ出す行にする（`REVIEW item` の行には、指示文に要る `anchor`・`screenKey`・spec の位置・コードの位置が無い。V3 の出力の形は変えない）:

```
VINSTR item key=<項目のキー> rule=<規則> cat=<VCategory.id> anchor='<anchor>' screen='<screenKey>' spec=<rel>:<行>|- code=<rel>:<行>:<プラットフォーム>[,…]|-
```

`cat` は項目の種類の id。5.3 の表に無い規則では、依頼の文の `{種類}` に種類の名前（`VCategory.label`）を使うので、組み立てに要る。ブランチ・先端・ベース・分かれた所・worktree と、全件・承認・保留の数は、スクリプトが fixture のリポジトリと `REVIEW` の判断の行から取る。

`ACTION fix begin` の行の直後に、指示文に入る項目（差し戻し・依頼の判断のもの）を、指示文に入る順に 1 行ずつ出す（シナリオの実行中だけ）。スクリプトは、(1) `VINSTR item` の `key` が、同じ実行の `REVIEW item` の行の `key` にあり、その `decision` が差し戻し・依頼であること、`rule` が同じであること、行の数が `items=<k>` と同じであることを確かめ、(2) `VINSTR item` の値と 5.3 のテンプレート（スクリプトの中に、アプリとは別に書いたもの）から指示文を組み立て、`chars`・`sha` を比べる。章 04 の 13 節に足す（V4 が入った後の版で）。

### 14.7 マージの場合と期待値

**ページから始める場合の設定**（`merge-open-worktree`・`merge-bare`）。`VMERGE` に次の 2 つを足す。`change` の代わりに使う。

- `"fromPage": "<ブランチ名>"`: 変更の一覧にそのブランチの変更が出るまで待ち（最長 60 秒。出なければ `VMERGE page no-change branch=<名前>` を出して終わる）、そのレビューのページを開く。
- `"approveAll": true`: 開いたページの項目を、全部承認する（判断は、その場合のフォルダの `state/review.json` に書かれる）。

ページが開いたら 1 行出す: `VMERGE page change=<変更の id> main=<M を ~ で縮めたもの|-> button="<下のボタンの文>" enabled=<true|false>`。`enabled=true` のときだけ、ページの下のボタンを Enter で押して、あとは `change` から始める場合と同じ行が続く。`enabled=false`（`merge-bare`）ならここで終わる。

記号: `{T}` = 確認の時の main の先端、`{B}` = `feat/register-409` の先端、`{M}` = できたマージコミット、`{TREE}` = `git merge-tree` が出したツリー（スクリプトは `git -C repo rev-parse {M}^{tree}` で確かめる）。

**実行しない場合の確かめ**（下の表で「実行」が「なし」の場合の全部）。スクリプトは、(1) `ACTION merge exec` で始まる行が 1 つも無いこと、(2) `trace.jsonl` に、最初の語が `merge` の呼び出しが 1 つも無いこと、(3) main の先端・HEAD・`git status --porcelain` が実行の前と同じこと、の 3 つを、行が出たかどうかに依らず確かめる（`exec` の行が出たときに (3) を飛ばす形にしない: blocked のダイアログから Enter でマージが走っても通ってしまう）。`merge-recheck` は、main の先端が `PAUSE recheck` の時に作った c4 のままであることを見る。

**`merge-ok`**（`keys` = `right`, `enter`）— 期待する行:

```
VFLOW local
ACTION merge begin change=chg-test-0001 kind=branch
ACTION merge check on-target ok branch=main
ACTION merge check no-operation ok found=-
ACTION merge check pinned ok target={T} tip={B}
ACTION merge check ahead ok ahead=2 behind=0
ACTION merge check worktree-clean ok worktree=yes entries=0
ACTION merge check main-checkout ok staged=0 dirty=0 overlap=0
ACTION merge check upstream skip reason=no-upstream
ACTION merge check no-conflict ok tree={TREE} conflicts=0
ACTION merge dialog mode=run warn=held
VDIALOG verb=merge mode=run title="マージする" fields=4 lines=1 warn=held bad=- chars=* sha=* buttons=copy,cancel,primary labels="コマンドをコピー|キャンセル|マージする" focus=cancel primary=on executing=false shown=true moved=false status="" frame=*x*
ACTION merge confirm target={T} tip={B}
ACTION merge recheck ok
ACTION merge exec argv=["merge","--no-ff","-m","Merge branch 'feat/register-409'","{B}"]
ACTION merge exit status=0 timedOut=false ms=*
ACTION merge state head={M} mergeHead=no lock=no
ACTION merge verify head={M} p1={T} p2={B} tree=same ok
ACTION merge done commit={M}
VSTATUS マージした（*:*、*）。プッシュはしていない
```

リポジトリ: `git -C repo rev-list --parents -n 1 main` = `{M} {T} {B}`、`git -C repo log -1 --format=%s main` = `Merge branch 'feat/register-409'`、`git -C repo status --porcelain` が空、ブランチ `feat/register-409` と worktree `wt` が残っている、`refs/remotes` が変わっていない。`trace.jsonl`（14.1 の読み方）: 最初の語が `merge-tree` の呼び出しが 1 回、`merge` の呼び出しが `--no-ff …` の 1 回だけ。

その他の場合（「実行」= `ACTION merge exec` の行があるか。無い場合は、main の先端が `{T}` のまま、`git status --porcelain` が実行の前と同じであることも確かめる）:

| 場合 | 期待する行（要点） | 実行 | リポジトリ |
|---|---|---|---|
| `merge-ok-dirty-elsewhere` | `check main-checkout ok staged=0 dirty=1 overlap=0`、`done` | あり | マージされ、M の `README.md` の編集は残っている |
| `merge-behind` | `check ahead ok ahead=2 behind=1`、`dialog mode=run warn=tree-differs,held`、`verify … tree=same ok` | あり | 親は `{T}`（c4）と `{B}` |
| `merge-dirty-worktree` | `check worktree-clean fail worktree=yes entries=1`、`check no-conflict skip reason=worktree-clean`、`dialog mode=blocked`、`VDIALOG … mode=blocked title="マージできない" … buttons=copy,cancel … primary=none …` | なし | 変わらない。`trace.jsonl` に `merge-tree` が無い |
| `merge-dirty-overlap` | `check main-checkout fail staged=0 dirty=1 overlap=1` | なし | 変わらない |
| `merge-staged` | `check main-checkout fail staged=1 dirty=1 overlap=0` | なし | 変わらない |
| `merge-conflict` | 1〜7 が ok・skip、`check no-conflict fail tree=* conflicts=1`、`dialog mode=blocked` | なし | 変わらない |
| `merge-stale-upstream` | `check upstream fail upstream=yes behind=1` | なし | 変わらない。`trace.jsonl` に `fetch`・`pull` が無い |
| `merge-stale-base` | `check upstream fail upstream=no behind=1` | なし | 変わらない |
| `merge-wrong-branch` | 8 行がこの順に: `check on-target fail branch=other`、`check no-operation ok found=-`、`check pinned ok target={T} tip={B}`（T = other。先端は main と同じ）、`check ahead ok ahead=2 behind=0`、`check worktree-clean ok worktree=yes entries=0`、`check main-checkout ok staged=0 dirty=0 overlap=0`、`check upstream skip reason=no-upstream`、`check no-conflict skip reason=on-target`。`dialog mode=blocked` | なし | 変わらない（`checkout` が無い） |
| `merge-detached` | 8 行がこの順に: `check on-target fail branch=detached`、`check no-operation ok found=-`、`check pinned skip reason=on-target`、`check ahead skip reason=on-target`、`check worktree-clean ok worktree=yes entries=0`、`check main-checkout skip reason=on-target`、`check upstream skip reason=on-target`、`check no-conflict skip reason=on-target`。`dialog mode=blocked`、欄 `マージ先` は `（ブランチなし）` | なし | 変わらない |
| `merge-in-progress` | `check no-operation fail found=MERGE_HEAD` | なし | 途中のマージがそのまま残っている（`merge --abort` を実行していない） |
| `merge-lock` | `check no-operation fail found=index.lock` | なし | `index.lock` が残っている |
| `merge-moved-tip` | `check pinned fail target=* tip=*`（`tip` は新しい先端）、`check ahead skip reason=pinned`、`check no-conflict skip reason=pinned` | なし | 変わらない |
| `merge-nothing` | `check ahead fail ahead=0 behind=*` | なし | 変わらない |
| `merge-pr-flow` | `VFLOW pull-request`、`ACTION merge refused reason=pull-request-flow` | なし | 変わらない。ダイアログは出ない |
| `merge-cancel`（`keys` = `esc`） | `dialog mode=run`、`ACTION merge cancel` | なし | 変わらない |
| `merge-copy`（`keys` = `left`, `enter`, `esc`） | `dialog mode=run`、`ACTION merge copy chars=* sha=*`（コマンドの 1 行。`chars` は `git merge --no-ff -m "Merge branch 'feat/register-409'" {B}` の文字数 96。表示の書き方は 10.4）、`ACTION merge cancel` | なし | 変わらない |
| `merge-enter-default`（`keys` = `enter`） | `ACTION merge cancel` | なし | 変わらない |
| `merge-recheck`（`pause` = `recheck`） | `dialog mode=run`、`PAUSE recheck`、`confirm`、`ACTION merge recheck changed:pinned`、続けて 1〜7 の `check` の行（`check pinned ok target=<c4> tip={B}` を含む）と `check no-conflict skip reason=recheck`、`VDIALOG … mode=blocked … status="確認の後に状態が変わった。もう一度ボタンを押す" …` | なし | main はスクリプトが足した c4 のまま |
| `merge-hook-fail` | `exec`、`exit status=*`（0 でない）、その後に `ACTION merge abort status=0` か `ACTION merge unchanged` のどちらか、`ACTION merge failed code=git-failed`、`VSTATUS マージできなかった: …` | あり | main の先端は `{T}`、`MERGE_HEAD` が無い、`git status --porcelain` が実行の前と同じ |
| `merge-timeout` | `ACTION merge slow`（`exit` の行より前に 1 回だけ）、`exit status=* timedOut=true`、`ACTION merge state head={T} mergeHead=no lock=no clean=differs`（`abort` の行は無い）、`ACTION merge failed code=left-partial`、`VSTATUS マージが途中で止まっている。メインのチェックアウトを確かめる: git merge が 3 秒で終わらなかったので止めた。マージの途中の内容がメインのチェックアウトに残っている（* 件）。手で確かめる`（結果が `merge-broken` なので、1 行は 4.4 の `merge-broken` の形。初版はここを `merge-failed` の「マージできなかった: 」で書いていた） | あり（`merge-broken` / `left-partial`） | main の先端は `{T}`、`MERGE_HEAD` も `index.lock` も無い。`git status --porcelain` は実行の前と違う（マージの中身が index と作業ツリーに残る。何も取り消さない）。フックの `sleep 301` のプロセスが残っていない（フックが書いた `jui-hook.pid` の pid が生きていないことを `os.kill(pid, 0)` で確かめる。`runProc` がプロセスグループごと止めるため）。**名前で探さない・止めない**: `pgrep -f`・`pkill -f` は、同じ機械で流れている別の試験の `sleep 301` にも当たる。試験の後始末でも、止めるのは記録した pid だけ（初版は `pgrep -f "sleep 301"` と書いていた）。この場合は 3 秒ほどで終わる（301 秒は待たない） |
| `merge-noactions`（`--no-actions`） | `dialog mode=disabled code=no-actions`、`check` の行が無い、`VDIALOG … mode=disabled … buttons=copy,cancel … primary=none …` | なし | 変わらない。`trace.jsonl` に、最初の語が `merge` か `merge-tree` の呼び出しが無い |
| `merge-outside`（`sandbox` を別のフォルダに） | `dialog mode=disabled code=outside-sandbox` | なし | 変わらない |

### 14.8 静止画（目で見る確認）

`python3 tools/run-actions.py --stills` と `python3 tools/run-actions.py --stills --appearance light` で、暗い見た目と明るい見た目の 2 枚ずつを撮る（`build/shots/VSEND-dialog.png`、`VSEND-dialog-light.png`、`VMERGE-dialog.png`、`VMERGE-dialog-light.png`）。`--stills` は、`send-queued` と `merge-behind` の 2 つの場合について、14.1 の 1〜6 と同じに、リポジトリ・設定・偽の受け口を作り、14.1 の 5 と同じ環境と引数に次を足してアプリを起こす: 引数 `--shots build/shots`（明るい見た目では `--appearance light` も）、環境変数 `SHOT_PROTOCOL=1`・`VSEND_STILL=1`（`VMERGE_STILL=1`）・明るい見た目では `SHOT_SUFFIX=-light`。標準出力の `STATE <名前>` を読んだら 1 秒待って SIGUSR2 を送り（14.3 の静止画の動き）、`READY` の後にアプリと偽の受け口を止める。`tools/measure.py` は使わない（環境と引数を渡せず、既定の置き場所の `server.json` を読んでしまうため）。

見る点: 7.3 の配置、警告の行の色（`send-queued` の `busy`、`merge-behind` の `tree-differs`）、選ばれているボタンが `キャンセル` であること、実行するボタンが `Pal.fg` の地に `Pal.bg` の文字であること、箱の中に全文があること。

### 14.9 通しの確認の場合（`e2e-send`・`e2e-merge`）

章 09 の E-10 で使う 2 つの場合。どちらも `--repo <R>` と `--verify-dir <V>` が要り（14.1 の引数。E-10 のコマンドは `python3 tools/run-actions.py --repo R --verify-dir $V e2e-send e2e-merge`）、「全部」（場合の名前なし）の実行には入らない。R は `tools/verify-fixture.py` で作ったリポジトリで、worktree `W` にブランチ `feat/e2e` の変更がある。14.2 のリポジトリは作らず、R を M として使う（14.1 の 2 の追加の操作もしない）。

アプリに渡す `--verify-dir` は空のフォルダではなく `<V>`（章 09 の E-1 の `verify=` の値）、`--results-dir` は E-1 の `results=` の値にする。`run-actions.py` は `results=` の値を、`<V>` と同じ親フォルダの `results`（`tools/verify-fixture.py` は出力フォルダの下に `verify/` と `results/` を並べて作る。章 09 の 3.1 の手順 3・4）として実行時に求め、そのフォルダが無ければ `CANNOT ATTEMPT: results dir not found` を出して終了コード 2。空のフォルダにしないのは、記録が無いと W1（分岐 3 のテストが効いていない）の項目が出ず、`decide` の `"ineffective": "fix"` が当たらないからである（全部が承認になり、`e2e-send` でマージまで進んでしまう）。

| 場合 | 準備と設定 | 期待 |
|---|---|---|
| `e2e-send` | `build/actions/e2e-send/` に `vizhome/`・`state/`・`transcripts/`（空）を作り、偽の受け口を起こす（スナップショットに、プロジェクトのルートが R の生きているセッションを 1 つ。14.5 の形）。アプリを 14.1 の 5 の形で `--scenario REVIEW` で起こす（`--no-actions` は付けない。`--verify-dir <V>`、`--results-dir` は上の E-1 の `results=` の値）。設定の `REVIEW` は `{"change": "b\|\|feat/e2e", "uncommitted": "w\|\|../wt-e2e", "codeRow": 0, "decide": {"ineffective": "fix", "*": "approve"}, "act": "primary", "keys": ["right", "enter"], "pick": 0}`（章 04 の 13.3 のキー） | `vizhome/requests.jsonl` の `POST /api/review/send` がちょうど 1 件。その `text` が `onSubmit` の分岐 3 を 5 節の形（ファイルと行、spec のキー）で指し、spec やコードから取った文（`excerpt`・`when` の値）を含まない |
| `e2e-merge` | `e2e-send` と同じ準備。設定の `REVIEW` は `{"change": "b\|\|feat/e2e", "uncommitted": "w\|\|../wt-e2e", "codeRow": 0, "decide": {"*": "approve"}, "act": "primary", "keys": ["right", "enter"]}` | `git -C R rev-list --parents -n 1 main` が `<新しいコミット> <前の main の先端> <feat/e2e の先端>`。件名が `Merge branch 'feat/e2e'`。ブランチ `feat/e2e` と worktree `W` が残っている。`trace.jsonl`（14.1 の読み方）で、最初の語が `merge-tree` の呼び出しが `merge-tree --write-tree …` の 1 回、`merge` の呼び出しが `merge --no-ff …` の 1 回だけ |

`<前の main の先端>` と `<feat/e2e の先端>` は、スクリプトがアプリを起こす前に `git -C R rev-parse main`・`git -C R rev-parse feat/e2e` で読んでおく。

---

## 15. 先に試作で確かめること

### 15.1 `git merge-tree` の出力の形

- **問い**: `git merge-tree --write-tree --name-only -z --no-messages <shaT> <shaB>` の出力は、(a) 衝突しないとき `<ツリーの ID>` と NUL だけ、(b) 衝突するとき `<ツリーの ID>` NUL に続けて、衝突するパスが 1 つずつ NUL 区切り、で合っているか。終了コードは (a) 0、(b) 1 か。
- **試し方**: 14.2 の `merge-ok` と `merge-conflict` のリポジトリを作り（`run-actions.py --keep merge-ok merge-conflict`）、このコマンドを直接実行して、出力を `xxd` で見る。
- **合格**: (a) の出力が 40 桁（または 64 桁）の 16 進 + NUL の 1 要素だけで終了コード 0。(b) の 2 つ目以降の要素が `web/src/RegisterViewModel.ts` の 1 つだけで終了コード 1。
- **合格のとき**: 10.2 の 8 のとおりに実装する。
- **結果（2026-12-02）**: 合格。衝突しないときは 40 桁の 16 進 + NUL の 1 要素だけで終了コード 0、衝突するときはその後に `web/src/RegisterViewModel.ts` + NUL が続いて終了コード 1。10.2 の 8 のとおりに実装する。
- **不合格のとき**（要素の間に空の要素や説明の文が混じる）: 読み方を「1 つ目の要素 = ツリーの ID。2 つ目以降は、空の要素が現れるまでをパスとして読み、空の要素から後ろは捨てる」に変える。終了コードの意味（0・1・それ以外）は変えない。`-z` で読めない形だった場合は、`-z` を外して改行区切りで同じ読み方をする（パスの引用は `core.quotepath=false` で外れている）。

### 15.2 フックの失敗・時間切れの後の状態

- **問い**: `pre-merge-commit` のフックが 0 以外で終わったとき、および `git merge` を SIGTERM で止めたとき、M は 10.5 の C（`MERGE_HEAD` あり）と D（なし）のどちらになるか。`index.lock` は残るか。止めた後、`MERGE_HEAD` が無いのに `git status --porcelain` が実行の前と違う（マージの途中の内容が index と作業ツリーに残る。10.5 の D の「違う」）ことがあるか。
- **試し方**: `run-actions.py --keep merge-hook-fail merge-timeout` で作ったリポジトリで、`git merge --no-ff -m x <shaB>` を直接実行（後者は 3 秒後に、git のプロセスグループに SIGTERM）し、`.git/MERGE_HEAD` と `.git/index.lock` の有無、`git status --porcelain` を見る。その後 `git merge --abort` を実行して、元に戻るかを見る。
- **合格**: どちらの場合も、(C なら `merge --abort` の後で）HEAD が元のまま、`MERGE_HEAD` が無く、`git status --porcelain` が実行の前と同じ。`index.lock` は残らない。
- **合格のとき**: 10.5 のとおり（C・D のどちらになっても同じ最終状態になるので、14.7 の期待値は「`abort` か `unchanged` のどちらか」のまま）。
- **不合格のとき**:
  - SIGTERM の後に `index.lock` が残る場合: 時間切れの止め方を「SIGTERM を送らず、`VAct.mergeSec` を 600 秒にして待つ。ダイアログの状況の 1 行を、30 秒を過ぎたら `マージが終わらない。フックか署名が止まっている可能性がある（待っている）` にする」に変える。`index.lock` を消すことは、どの場合もしない。
  - `merge --abort` の後に status が元と違う場合: 10.5 の C の「元に戻った」の判定をそのまま使い（＝ `merge-broken`・`abort-failed` として報告する）、違ったパスの先頭 3 件を文の後ろに足す。
  - SIGTERM の後、`MERGE_HEAD` が無いのに status が元と違う場合: 時間切れでは止めずに待つ形にする（上の `index.lock` の場合と同じ代替: SIGTERM を送らず、`VAct.mergeSec` を 600 秒にし、30 秒を過ぎたら状況の 1 行を変える）。フックが自分で失敗した場合にも同じ状態になるなら、10.5 の D の「違う」（`merge-broken`・`left-partial`、何も取り消さない）のまま実装し、14.7 の `merge-hook-fail` の期待を `ACTION merge failed code=left-partial` に直す。
- **結果（2026-12-02）**: フックの失敗は合格、時間切れは不合格。
  - `merge-hook-fail`（`pre-merge-commit` が `exit 1`）: `git merge` の終了コードは 1 で、C の状態（`MERGE_HEAD` あり、`index.lock` なし）。`git merge --abort` は終了コード 0 で、HEAD は元のまま、`MERGE_HEAD` なし、status は実行の前と同じに戻った。14.7 の `merge-hook-fail` の期待は変えない。
  - `merge-timeout`（フックが `exec sleep 301`、3 秒後に SIGTERM）: `MERGE_HEAD` も `index.lock` も残らないが、status は実行の前と違う（マージの中身が index に残る）。孫の `sleep` は残らない。
  - **採った形**（上の 3 つ目を、次のとおりに決める）: `VAct.mergeSec` を 600 秒にし、それまでは止めない。`VAct.mergeSlowSec`（30 秒）を過ぎたら、状況の 1 行で待っていることを知らせる。600 秒を過ぎたら今までどおり `runProc` が止め、D の「違う」（`merge-broken` / `left-partial`、何も取り消さない）として知らせる。止めずに待ち続ける形にはしない（フックが終わらないと、ビューアを終了できないままになるため。10.6）。試験の `merge-timeout` は、`mergeSlowSec` 1・`mergeSec` 3 で、知らせの行と `left-partial` を確かめる（14.7）。

---

## 16. 受け入れの確認

実装のレビューでは、次を確かめる。並びと番号は 09 の 5.5 の V4-1〜V4-11 と同じ。

1. （V4-1）`python3 tools/run-actions.py` が、偽の受け口の自己確認（章 08 の共有の事例 23 件。14.5）と、14.6 の 43 件、14.7 の 24 件をすべて通し、終了コード 0。あわせて、シナリオ `VPRIMARY`（14.3）が `VPRIMARY all ok` を出す。`VPRIMARY` は `run-actions.py` が起こす（`--no-viz`、`--state-dir <場合のフォルダ>/state`、`JUI_VIZ_HOME=<場合のフォルダ>/vizhome`、git の変数を除いた環境。`tools/measure.py VPRIMARY` で流すと、環境をそのまま渡すので、本物の viz の `server.json` とスナップショットを読んでしまう）。スクリプトは、`ok=` の値を信じずに、各行の `got`・`label`・`verb` を、スクリプトの中に別に書いた 14.3 の表と比べる。
2. （V4-2）`python3 tools/check-verify-fixtures.py --cases <ツールチェーンのチェックアウト>` が `OK: 1 file(s) byte-identical`（`tools/fixtures/actions/review_send_cases.json` が L3 の正本と同じ）。
3. （V4-3）`Sources/` を検索して、`"/usr/bin/git"` に書き込みの引数を渡す所が `VGit.merge`・`VGit.mergeAbort` の 2 つだけである（`grep -n '"merge"' Sources/*.swift` の結果が `VGit` の中だけ。`push`・`fetch`・`pull`・`rebase`・`reset`・`stash`・`checkout`・`switch`・`branch`・`commit`・`clean` を引数にした呼び出しが無い）。
4. （V4-4）`POST` を書く所が 8.3 の 1 か所だけである（`grep -n 'method: "POST"' Sources/*.swift` が 1 行）。
5. （V4-5）`--no-actions` の 2 件（`send-noactions`・`merge-noactions`）で、POST が 0 件、`trace.jsonl` に、最初の語が `merge`・`merge-tree` の呼び出しが 0 件（14.1 の読み方）。
6. （V4-6）ログ（`build/actions/*/stdout.txt`・`stderr.txt`）に、トークン（`fake-token-`）と指示文（その 1 行目の `修正してほしい`）が現れない。
7. （V4-7）`send-ok` の `text` が `fix-2.txt` に値を入れた文と 1 バイトずつ同じで、`<`・`>` を含まない。
8. （V4-8）14.8 の静止画 4 枚で、ダイアログが 7.3・7.4・10.4 のとおりに見える。
9. （V4-9）送信もマージもしていない間、待機 CPU が変わらない。コードでは、監視（9.3）が 1 つも無い時に、この章のコードが予約している処理（`asyncAfter`・タイマー）が無いことを確かめる。計測は、設計者が実在のプロジェクトを読む `S5` で行う（09 の 7 節の P-17）: 変更の前のビルドを `CODEVIEW_BIN` で指したものと変更の後のビルドを、同じ日に 2 回ずつ `python3 tools/measure.py S5 --frontmost` で測り、`idle_cpu_pct` の平均の差が 0.02 ポイント以内。
10. （V4-10）15 節の 2 つの試作の結果が、引き渡しの報告に書かれている（ビューアのリポジトリにはリモートが無く、プルリクエストは作らない）。
11. （V4-11）README に 12 節の文が入り、「書くファイル」の節が `seen.json` と `review.json` の 2 つになっている（後者は V3）。

`e2e-send`・`e2e-merge`（14.9）は 1 の「全部」には入らない。章 09 の E-10 で、V1〜V4 と L1・L2 が入った後に流す。
