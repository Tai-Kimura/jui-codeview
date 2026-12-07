# 04 変更のレビュー（作業単位 V3）

この章は、ビューアの「変更のレビュー」を実装できる細かさで定める。扱うのは、(1) レビューの単位になる「変更」（ブランチの変更・未コミットの変更・未プッシュのコミット）を git から読み取りだけで列挙する方法（ベースの選び方、worktree の発見）、(2) 変更の題・作成したセッション・依頼内容の決め方と、そのために既存のトランスクリプトの走査をどう変えるか、(3) 左の一覧の「変更」モードに足す「レビュー待ちの変更」の節、(4) spec の前後の構造の差分と検証の記録からレビュー項目を作る規則（6 つの種類、並び順、文のテンプレート、整合性の確認）、(5) ページのレイアウト、(6) 判断（`a`・`d`・`u`）と `review.json`、(7) シナリオと受け入れ試験、である。作業単位は **V3**（ビューア: 変更のレビュー）。送信とマージの中身は 05 章（V4）、状態の判定は 02 章（V1）、構成図の描画の語彙とページの仕組みは 03 章（V2）が定め、この章は使う側として必要な形だけを 1.2 節に書く。

## 1. 範囲と他章との境目

### 1.1 この章が作るもの

| 物 | 置き場所 |
|---|---|
| 変更の列挙・レビューの組み立て・項目の規則・ページの組み立て・判断の保存 | `Sources/VerifyReview.swift`（新規。この章の型と関数は、下の 3 行のものを除いてすべてここ） |
| 05 の 1.3 の型と規則の関数、05 の 10.1 のマージの方式の判定とキャッシュ、仮の中身 `reviewAction`・`reviewPrimary`（8.6 節） | `Sources/VerifyActions.swift`（新規。V3 が先に置き、V4 が同じファイルに残りを足す。8.6 節） |
| 03 の 2.10 の 9 つのフックの本体 | `Sources/VerifyHooks.swift`。V2 が空の中身で置いたファイル。V3 がファイルの中身を全部差し替え、9 つのフックの本体を置く（本体は `VerifyReview.swift` の関数を呼ぶだけでよい）。V2 の空の定義は残さない（二重定義にしない） |
| 読み取り専用の git 実行関数 `gitRead` | `Sources/Base.swift` に追記 |
| トランスクリプトの走査の変更 | `Sources/Model.swift`（5.2 節） |
| 左の一覧の節、キー、タイマー | `Sources/Nav.swift`・`Sources/App.swift`（6 節、8.7 節、4.9 節） |
| 既存の画面の語「ワークツリー」を `worktree` に直す | `Sources/Nav.swift`・`Sources/Code.swift`・`Sources/Base.swift`（12 節） |
| ページを載せるための小さな足し物（`DB.custom`、下の欄、押せる部分） | `Sources/SpecModel.swift`・`Sources/SpecCanvas.swift`（12 節） |
| 変更のツリーのファイルを開く文書 | `Sources/Code.swift`（8.5.3 節） |
| シナリオ `REVIEW`、使い捨てのリポジトリを作るスクリプト | `Sources/VerifyReview.swift`（`extension Scenario`）、`tools/review-fixture.py`、`tools/run-review.sh`、`tools/measure.py` の 1 行（13.1 節）、`tools/check-excerpt-rule.py`（14.2 節） |
| 説明 | `README.md`（12 節の最後） |

既存の機能は 1 つも外さない。既存の関数の変更点は 12 節に、ファイルと行（ビューアは HEAD の行番号）でまとめる。

### 1.2 他章から使うもの（前提）

この章は次の名前と形をそのまま使う。定めているのは右から 2 番目の列の章で、名前や形が食い違ったら、その章の形が正である。

| 使う物 | 定める章 | この章が頼る中身 |
|---|---|---|
| `enum DocView { file, diff, board, part(String), review(String) }`、`CodeDoc.view`、`CodeDoc.pageKey` | 03 の 2.1 | `review(String)` の文字列は 2 節の `VChange.id`。タブのキーは `pageKey`（レビューは `"review|" + id`）。変更が違えば別のタブになる。レビューの `CodeDoc.rel` は空文字 |
| レビューの入口（呼ぶ所は 03 が足し、中身はこの章が書く） | 03 の 2.3・2.4・2.5・2.8・2.10・3.2 | 03 の 2.10 の 9 つのフックを、名前と形を変えずにこの章が実装する: `reviewKey(_ d: VDecision)`（`a`・`d`・`u`）、`reviewRail(_ d: CodeDoc)`（右の列）、`revealReviewInNav(_ d: CodeDoc)`（左の一覧で場所を示す）、`openReview(_ id: String, item: String? = nil, record: Bool = true)`（戻る・進むから開く）、`reviewAnchor(_ d: CodeDoc) -> String?`（`currentPos()` が `.review` の `anchor` に入れる。カードなら項目のキー、ほかは `"#" + 通し番号`）、`reviewToggleBoard(_ d: CodeDoc)`（選んでいる項目の画面の構成図を `openBoard(app:screen:selectPart:change:changedOnly: true)` で開く）、`reviewStatus(_ d: CodeDoc) -> NSAttributedString?`（8.8 節のステータスバーの文）、`reviewLocation() -> (rel: String, line: Int)?`（8.8 節）、`uncommittedChange(_ p: Project, rel: String) -> VChangeRef?`（`MainController` の関数。`rel` を含むチェックアウトの未コミットの変更。中で `Project.uncommittedChange(for:)` を呼んでよい。無ければ nil。00 の 8 節 Q6）。どれも `extension MainController`、メインスレッドから呼ぶ。本体は `Sources/VerifyHooks.swift`（1.1 節）。中身は 7.14・8.1・8.4・8.7・8.8 節 |
| 戻る・進む | 03 の 2.5 | `struct PagePos { let rel: String; let view: DocView; let line: Int; let anchor: String?; var change: VChangeRef? = nil }`、`currentPos()`、`openPage(_:)`。レビューのページは `PagePos(rel: "", view: .review(id), line: 0, anchor: reviewAnchor(d))` で積み、`openPage` は `openReview(id, item: anchor, record: false)` を呼ぶ。履歴はこの形だけで積む。この章は独自の履歴の形（`"review:" + id` の組など）を持たない |
| 構成図を開く | 03 の 2.4（シグネチャは 00 の 8 節 I16） | `func openBoard(app: JApp, screen: String, selectPart: String? = nil, row: String? = nil, change: VChangeRef? = nil, changedOnly: Bool? = nil, record: Bool = true)` |
| 渡されたツリーでモデルを作る | 02 の 1.2 | `VStore.build(_ p: Project, app: JApp, screen: String, files: VFiles, change: VChangeRef? = nil) -> VScreen?`（同期。メインスレッドの外から呼ぶ。nil = 画面として読めない）。`VStore.isStale(_ s: VScreen, done:)` |
| 記録を読む | 02 の 1.2 | `VStore.run(_ p: Project, app: JApp, screen: String, platform: String) -> VRunRecord?`、`VStore.mutation(…) -> VMutationRecord?`（入力が古くても返す。中のパスは記録のリポジトリのルートからの相対パスのまま）、`VStore.recordFiles(_ p: Project, app: JApp) -> [String]`（置き場所の記録のファイルの絶対パス）。記録の型の項目の名前は 01 の 13.2 |
| ツリーの約束 | 02 の 1.5 | `protocol VFiles`（`top`・`key`・`listSig`・`read(_:limit:)`・`exists`・`stamp`・`stampAt(_:)`・`sha256(_:)`・`list(under:)`）と、メインのチェックアウトの実装 `VDiskFiles`（メインスレッドで作る）。この章の `VTree` は `VFiles` を満たす（3.3 節） |
| 変更の約束 | 02 の 7 | `protocol VChangeRef`（`id`・`label`・`files(_:)`・`tags(_:)`）。この章の `VChange` が満たす（7.14 節） |
| `VScreen` | 02 の 3 | `screen`・`title`・`specRel`・`platforms`（有効なプラットフォーム、`ios`・`android`・`web` の順）・`parts`・`records: [String: VRecState]`・`appRecords`・`problems` |
| `VRecState` | 02 の 3・6.1 | `run`・`mutation`: `Kind`（`missing`・`unreadable`・`stale`・`fresh`）。`runAt`・`mutationAt`・`hash7`・`changed`（`run == .stale` のとき違った入力）・`mutationChanged`・`mutationComplete`・`unexecutedMeasured` |
| `VPart` | 02 の 3・4.5・6.8・6.9 | `id`、`kind`（`screen`・`method`・`useCase`・`helper`・`repository`・`api`・`appWide`）、`col`（0…4、アプリ全体は 5）、`name`（識別子: メソッド名、クラス名、`VERB /path`）、`title`（空のことがある。空なら `name` を出す）、`verify`（`tests(…)`・`byCallers`・`none`・`noBranch`・`unmeasured`）、`verifyLabel`、`rows`、`unspecified`、`mutants`、`impl: [String: VImpl]`（プラットフォーム → `rel`・`startLine`・`endLine`・`armsTotal`・`armsUnexecuted`。分岐先の数は nil がある）、`declared`、`specRel`・`specLine`・`contractLine`、`places`（03 の 1.2。計算プロパティ） |
| `VRow`・`VRowResult` | 02 の 3・6.2〜6.5・6.12 | `VRow`: `kind`（`branch`・`note`・`excluded`・`unitCase`・`uiCase`・`response`）、`key`、`title`、`method`（単体テストでは target）、`branch`（n）、`also`、`caseName`、`platforms`、`state`、`why`、`results[p]`、`alsos`、`excluded`（`by`・`reason`）、`specRel`・`specLine`。`VRowResult`: `test`（記録の status）、`failure`（文字列に畳んだもの）、`fresh`、`detected`、`mutantsTried`、`state`、`why`（理由の文） |
| `VState`・`VCheck`・`VChecks`・`VLoc` | 02 の 3 | `VState` の 6 つ。`VCheck` は 4 値（`ok`・`ng`・`na`・`unknown`）。`VLoc(rel:line:platform:text:)`（後ろの 2 つは既定値つき）。この章は `VLoc` を定義しない |
| 有効なプラットフォーム | 02 の 4.4 | `vEffective(config: [String]?, metadata: [String]?) -> [String]`、`JApp.platformNames` |
| spec の読み込み | 02 の 4.1・4.2 | `vReadJSON(_ files: VFiles, rel: String) -> JNode?`、`VSpecFile`、`vText(_ f: VSpecFile, _ n: JNode?) -> String?`、sub spec の解決の順（親のフォルダ → `app.specDir`。02 の 4.1 の 4） |
| OpenAPI のステータス | 02 の 6.7 | `vOpenAPIStatuses(_ files: VFiles, _ p: Project, _ app: JApp, _ verb: String, _ path: String) -> [String]?` |
| 日時の文字列 | 02 の 2.6（00 の 7.1） | `vDateText(_ d: Date, _ format: String) -> String`（ローカルの時刻、`en_US_POSIX`、メインスレッドだけ）。既存の `fmt`（日本時間に固定）は使わない |
| マーク・タグ | 03 の 4.3・4.4・4.6 | `SpecVisual.addMark(_ m: VMark, _ r: NSRect, radius: CGFloat = 2, item: Int = -1, row: Int32 = -1)`、`VMark` と `VState` の対応（03 の 4.4）、`SpecVisual.addTag(_ s: String, x:, y:, item:) -> CGFloat`（「変更」「新規」のタグ） |
| 条件・期待結果の 1 行の形 | 03 の 6.3 | `vKVLine(_ pairs: [(String, JNode)]) -> String`（`キー = 値` を `, ` でつなぐ。文字列は `"…"` で囲む。120 文字を超えたら 119 文字 ＋ `…`） |
| 色 | 03 の 4.1 | `Pal.vBlue`・`vOnBlue`・`vTier`・`vOrange`・`vOrangeText`・`vOrangeBg`・`vGrey`・`vHatch`・`vInk2`・`vInk3`・`vFadeLine`・`vOKSoft`・`vBtnLine`。この章は色を足さない（`vOKSoft`・`vBtnLine` も 03 の 4.1） |
| 送信とマージ | 05 の 1.2・1.3・4.4・10.1・11 | `MainController.reviewAction(_:)`・`reviewPrimary(_:) -> VPrimary`、`vMergeFlow(_:)`・`vCachedFlow(repoDir:)`（05 の 1.2・1.3・10.1。V3 は 8.6 節のとおり先に置く）、`VActionRecord`、`Options.noActions` |

`VStore.build` がツリーを引数に取ることは、この章の成立条件である。記録は worktree で実行した結果を共通の置き場所に書く（01 の 1 節）。メインのチェックアウトのツリーで評価すると、ブランチの変更の入力のハッシュは常に合わず、状態はすべて未計測になる。

### 1.3 用語

- **変更**: レビューの単位。3 種類ある（00 の 3.4）。
  - **ブランチの変更**: ベースに無いコミットを 1 つ以上持つローカルブランチ。前 = ベースとの merge-base、後 = ブランチの先端。
  - **未コミットの変更**: 1 つのチェックアウトの、HEAD からの追跡ファイルの編集。前 = そのチェックアウトの HEAD、後 = そのチェックアウトの作業ツリー。マージはできない。
  - **未プッシュのコミット（T）**: T が上流より進んでいるときの、上流に無いコミット。前 = T と上流の merge-base、後 = T の先端。レビューだけの単位で、マージのボタンは出さない。
- **チェックアウト**: `git worktree list` に出る作業ツリー（メインのものと、リンクされた worktree）。`bare` のレコードは作業ツリーを持たないので、チェックアウトに数えない。
- **M（メインのチェックアウト）**: そのリポジトリの `git worktree list` の最初のレコード（`bare` でないとき）。どのチェックアウトを開いても同じものを指す。`VCheckout.isMain` はこの意味。最初のレコードが `bare` のリポジトリには M が無い。
- **O（開いているチェックアウト）**: 実パスが、開いているプロジェクトのそのリポジトリの場所（`Project.top`。サブモジュール `s` は `Project.top + "/" + s`）の実パスに等しいチェックアウト。M と同じこともあり、リンクされた worktree のこともある（worktree をプロジェクトとして開いたとき）。
- **T**: **M がいるブランチ**。M が無い（`bare`）か detached なら空。ブランチの変更のマージ先（05）で、ベースの候補（4.3 節）。**U**: T の上流。
- **M と O の使い分け**（初版は両方を「メインのチェックアウト」と書いていて、worktree をプロジェクトとして開くと、行の数・ブランチ・ファイルの中身が食い違った。本文のほかの所の「メインのチェックアウト」がこの表と違って読めるときは、この表が正）:

  | こと | 使うもの |
  |---|---|
  | git を実行する場所 `R`（参照・コミット・オブジェクトを読むコマンド。リポジトリのどこで実行しても同じ答え） | O のパス |
  | チェックアウトごとに答えが違うコマンド（G2 の HEAD のブランチ、G18・G19・G20・G24 の作業ツリーの状態と差分） | そのチェックアウトのパス |
  | T（G2）、未プッシュのコミットの `checkout`、マージ（05） | M |
  | `key = "."`、一覧の「メインのチェックアウト · 」の語、札「worktree」（`!isMain`）、6.3 節の並び順 | M |
  | 未コミットの変更で git を呼ばずに `mainStatus` を使うもの（4.6 節の 1） | O だけ（`mainStatus` は開いているプロジェクトの状態）。M が O でなければ、M も G18・G19 で数える |
  | ビューアがふだん開いている作業ツリー（`VDiskFiles`、`openFile`、3.3 節の規則 1・2、8.5.3 節の 1） | O |
  | トランスクリプトの編集の場所（5.2 節）: `.project` | O の下の編集。O 以外のチェックアウト（M が O でなければ M も）の下の編集は `.worktree(path)` |
  | 作成セッションと依頼内容の「場所のキー `""`」（5.3 節の 3・4、5.4 節） | O |
  | spec から開いた構成図のタグ（7.14 節） | O の未コミットの変更 |
- **前のツリー・後のツリー**: 変更の前と後のファイルの集まり（3.3 節の `VTree`）。
- **触れた画面**: 変更のファイルが関係する画面（7.2 節）。**影響がある部品**: 触れた画面の部品のうち、spec かコードが変わったもの（7.7 節）。
- **項目**: レビュー項目。カード 1 枚。**判断**: 項目ごとの 承認・差し戻し（依頼）・保留。
- **知らせ**: ページの上に出す、判断の対象ではない箱（記号は K1〜K8。8.3 節）。項目を作る規則の記号（B1・E1・N1…。7.8 節）とは別の字にしてある。
- プラットフォームの表示名: `ios` →「iOS」、`android` →「Android」、`web` →「Web」。並べるときはこの順で、区切りは「・」。プラットフォームごとの数は「iOS 2・Android 2・Web 2」の形（0 のものは出さない）。
- **モック**: 4 つの画面の見本。この章が従うのは「変更のレビュー」の見本の語と並び。モックから変えた所は 00 の 4 節（M1〜M20）にある。

## 2. 型（`Sources/VerifyReview.swift`）

```swift
/// レビューの単位。一覧に出すための安い情報だけを持つ（ファイルの一覧や項目は VReview）
struct VChange {
    enum Kind { case branch, uncommitted, unpushed }
    let id: String            // "b|<repo>|<branch>"、"w|<repo>|<checkout.key>"、"u|<repo>|<T>"（下の規則）
    let kind: Kind
    let repo: String          // "" = プロジェクトの一番上のリポジトリ。サブモジュールはそのパス（Project.submodules の値）
    let dir: String           // git を読む場所。branch・unpushed: R（開いているチェックアウト O。1.3 節）。uncommitted: そのチェックアウト
    let mainDir: String?      // そのリポジトリのメインのチェックアウト M のパス（1.3 節）。M が無い（bare）なら nil。マージ（05）はここで実行する
    let branch: String?       // branch: そのブランチ。unpushed: T。uncommitted: チェックアウトのブランチ（detached は nil）
    let target: String        // 列挙した時に、そのリポジトリのメインのチェックアウトがいたブランチ T（4.3 節の 1）。detached なら ""
    let checkout: VCheckout?  // branch: そのブランチをチェックアウトしている worktree（無ければ nil）。uncommitted: そのチェックアウト。unpushed: メインのチェックアウト
    let base: VBase?          // branch: 選んだベース。unpushed: 上流 U（kind = .upstream、tried は空）。uncommitted: nil
    let before: String        // 前のツリーのコミット（40 桁）。branch: merge-base。unpushed: U と T の merge-base。uncommitted: HEAD
    let tip: String           // 後のコミット（40 桁）。branch・unpushed: 先端。uncommitted: HEAD（後のツリーは作業ツリー）
    let ahead: Int            // before..tip のコミット数（uncommitted は 0）
    let subject: String       // 先端のコミットの件名（uncommitted は ""）
    let tipTime: Date         // 先端のコミットのコミッター時刻（uncommitted は Date.distantPast）
    let fileCount: Int        // uncommitted: 状態のある追跡ファイルの数。branch・unpushed: -1（開くまで数えない）
    let untracked: Int        // uncommitted: 未追跡のファイルの数。ほかは 0
    let plus: Int, minus: Int // uncommitted: numstat の追加と削除の合計（4.6 節）。ほかは 0
    let old: Bool             // branch で、tipTime が「いま」より 14 日以上前（4.4 節の 8）。ほかは false
}

struct VCheckout {
    let path: String          // realpath
    let head: String          // 40 桁
    let branch: String?       // detached は nil
    let isMain: Bool
    let key: String           // id と表示に使う名前。メイン = "."。それ以外 = メインのチェックアウトから見た相対パス（下の規則）
    var shownKey: String      // 画面に出す形（下の規則）
}

struct VBase {
    enum Kind: Int { case mainBranch = 0, upstream = 1, originHead = 2 }
    let kind: Kind
    let name: String          // "main"、"origin/main"
    let sha: String
    let tried: [(name: String, ahead: Int?)]   // 候補ごとのコミット数。merge-base が無かった候補は nil
}

struct VChangeFile {
    enum Role { case spec, texts, appSpec, layout, screenTest, generatedTest, harness, unitTest, mock, openapi, baseline, implementation, other }
    let rel: String           // プロジェクトの一番上からの相対パス（サブモジュールの中はその接頭辞付き）
    let status: Character     // "A"・"M"・"D"
    let added: Int, deleted: Int   // numstat。バイナリは 0, 0
    let role: Role
    let platform: String?     // "ios"・"android"・"web"。決まらなければ nil
}

enum VCategory: Int, CaseIterable {      // rawValue がリスクの順（小さいほど高い）
    case broken = 0, excluded, unverified, expected, ineffective, added
    var id: String        // "broken"・"excluded"・"unverified"・"expected"・"ineffective"・"added"
    var label: String     // 「テストなし・失敗」「検証対象からの除外」「検証なしの実装」「期待結果の変更」「テストが効いていない（既存）」「分岐の追加」
}

enum VDecision: String { case approve, fix, hold }   // 承認 / 差し戻し・依頼 / 保留
struct VDecisionEntry { let d: VDecision; let at: Date }

struct VReviewItem {
    let key: String           // 20 桁の 16 進（7.12 節）
    let category: VCategory
    let rule: String          // 7.8 節の規則の記号（"B1"・"E1"…）。ボタンの文言が使う
    let screenKey: String     // 画面の項目は app.dir + "|" + screen、app contracts spec の項目は app.dir + "|_app|" + rel。画面に属さない項目は ""
    let anchor: String        // 項目の位置を表す文字列（7.12 節の表）。05 の指示文の組み立てが読む
    let whereText: String     // カードの題
    let idText: String        // 等幅で出す識別子
    let before: String?       // nil のとき、後の行の見出しは「内容」
    let after: String
    let note: String
    let checks: [String]      // 整合性の確認（オレンジの行）。0〜3 行
    var evidence: String      // 記録の日時とハッシュ。キーには入れない。メインスレッドで入れる（7.10 節）
    let content: String       // キーに入れる、切り詰めない中身（7.12 節）。画面には出さない
    let related: [String]     // 下の欄で太枠にする VPart.id
    let specLoc: VLoc?        // Enter の行き先（後のツリーの spec の行）
    let code: [VLoc]          // b の行き先
    let state: VState?        // 並び順に使う状態（行に結び付かない項目は nil）
    let platforms: [String]   // この項目が当てはまるプラットフォーム（vPlatforms の順）
    // 並び順の比較に使う値（7.9 節）
    let screenOrder: Int, partOrder: Int, partName: String, pos: Int, alsoStatus: String
}

final class VReview {
    let change: VChange
    let builtAt: Date
    let before: VTree, after: VTree
    let files: [VChangeFile]; let filesTruncated: Bool
    let size: VDiffSize                    // コード（プラットフォームごと）と spec の +/−
    let screens: [VReviewScreen]           // 触れた画面
    let unmapped: [VChangeFile]            // どの画面にも対応しない実装ファイル
    let skipped: [String: Int]             // screenKey → spec を読めない・モデルを組み立てられない画面に属するため判定しなかった実装ファイルの数（7.6 節）
    let otherCode: [String]                // どのアプリのソースにも当たらないコードのファイル（7.2 節。知らせ K8）
    var items: [VReviewItem]               // 並べ済み・上限まで（evidence だけを 8.1 節の手順 6 で入れる）
    let overflow: Int                      // 上限で出さなかった項目の数
    var blockers: [String]                 // 先へ進めない理由（空でなければ下のボタンは .blocked）
    var notices: [VNotice]                 // 判断の対象ではない知らせ（8.3 節 L3）
    let rest: [VRestScreen]                // 影響がない部品（画面ごと）
    let code: VCodeToCheck                 // 確認が必要なコード
    let author: VAuthor
    let request: VRequest
    let scanIncomplete: Bool               // 記録の探索を途中で打ち切った（7.6.1 節）
                                           // マージの方式は持たない。05 の 10.1 のキャッシュから vCachedFlow(repoDir: change.dir) で読む（8.6 節）
    let workSig: String                    // uncommitted だけ: 作業ツリーの署名（4.9 節）。ほかは ""
    var decisions: [String: VDecisionEntry] = [:]   // 項目のキー → 判断（メインスレッドだけが読み書きする。8.1 節の手順 6 で入れる）
    var focus = 0                          // 下の欄が位置を示す項目の番号
    var rebuilt: (at: Date, before: Int, after: Int, lost: Int)?   // 作り直した後だけ（L2 メタ 2、10.1 節）
}

enum VReviewResult { case ready(VReview), gone, failed(String), noCommit }   // 7.1 節

struct VDiffSize { var code: [String: (Int, Int)]; var codeOther: (Int, Int); var spec: (Int, Int) }   // code のキーはプラットフォーム

final class VReviewScreen {
    let app: JApp; let screen: String      // "_app" = app contracts spec（7.2 節）
    let appSpecRel: String?                // screen == "_app" のとき、その app contracts spec の rel
    let screenKey: String                  // VReviewItem.screenKey と同じ形
    let title: String                      // VScreen.title。モデルが無ければ画面 id。_app は「アプリ全体（{ファイル名}）」
    let model: VScreen?                    // 後のツリーで組み立てたモデル（組み立てられなければ nil）。_app は 7.2 節の借りたモデル
    let diff: VSpecDiff?                   // spec が変わっていなければ nil
    let touch: [String: VTouch]            // VPart.id → 変わり方
    let outside: [String: Int]             // プラットフォーム → ViewModel のファイルで、どのメソッドの範囲にも入らない変わった行の数
    let orphanHelpers: [String: VTouch]    // 記録の extents にだけ現れ、モデルに部品の無いヘルパークラスの名前 → 変わり方
    let unreadable: String?                // 後の spec を読めない理由
}
struct VTouch { var spec = false; var code: Set<String> = []; var isNew = false }   // code はプラットフォーム

struct VNotice { enum Kind { case gone, unreadableSpec, records, uncommittedLayer, untracked, truncated, otherCode, stateFile }
                 let kind: Kind; let text: String; let openChange: String? }   // openChange: Enter で開く変更の id
struct VRestScreen { let screenKey: String; let title: String; let parts: Int; let rows: Int
                     let counts: [VState: Int]; let mark: VState?; let lines: [String] }   // mark: 8.3 節 L7 のマーク（nil = 青）
struct VCodeToCheck { let groups: [VCodeGroup]; let total: Int; let existing: Int
                      let platforms: [String]; let unmeasured: [String] }
struct VCodeGroup { enum Kind { case unspecified, excludedHandler, ineffective }
                    let kind: Kind; let name: String; let status: String?; let label: String
                    let lines: Int; let linesBy: [String: Int]; let locs: [VLoc] }   // linesBy: プラットフォーム → 行数

struct VAuthor { enum Via: String { case trailer, agent, worktree, files, none }
                 var sessionId: String? = nil; var via = Via.none; var isAI = false
                 var title: String? = nil; var transcript: String? = nil; var candidates: [String] = [] }
struct VRequest {
    enum Kind: String { case human, vizPage, agent }   // 人が打ったプロンプト / viz のページからのプロンプト / ほかのエージェントからのメッセージ
    var kind: Kind? = nil       // nil = 見つからない
    var text = ""               // 本文（20,000 文字まで）
    var chars = 0               // 切る前の文字数
    var truncated = false
    var at: Date? = nil         // その指示の時刻
    var missing = ""            // kind == nil のときの理由（5.4 節）
}
```

`VChange.id` の規則:

- ブランチの変更: `"b|" + repo + "|" + branch`。例 `b||feat/register-409`、サブモジュール `ios` の中なら `b|ios|feat/register-409`。
- 未コミットの変更: `"w|" + repo + "|" + checkout.key`。例 `w||.`（メインのチェックアウト）、`w||../wt-feat`。
- 未プッシュのコミット: `"u|" + repo + "|" + T`。例 `u||main`。
- id は、この機械の上で同じ変更を指し続ければよい（`review.json` は利用者の state のフォルダの中にだけあり、ほかの機械へ持ち出さない。`review.json` のキーの 1 段目の `Project.id` も、`--roots` で開いたプロジェクトではルートの絶対パスである）。
- `checkout.key` は、メインのチェックアウトの realpath とそのチェックアウトの realpath の共通の先頭の成分を落とし、残りの上りを `..` で表した相対パス。セッションの作業用フォルダにある worktree では `../../…` のように長くなり、ホームのフォルダ名を含むことがある。
- `checkout.shownKey`（一覧・ページ・指示文に出す形）: `key` の `..` の成分が 2 つ以下ならそのまま。3 つ以上なら `…/` + 最後の 2 成分（例 `…/worktrees/agent-1`）。

`VSpecSnap`・`VSpecDiff`（spec の読み取りと差分）は 7.3 節と 7.5 節、`VTree` は 3.3 節、`VSessionTouch` は 5.2 節に書く。`VVerb`・`VPrimary`・`VMergeFlow` は 05 の 1.2・1.3 の形で、置き場所は 8.6 節。

## 3. git の読み取り

### 3.1 `gitRead`（`Sources/Base.swift`、`gitString` の後ろ）

既存の `runTool`（`Sources/Base.swift:272`）は終了コードを捨て、時間の上限も標準入力もない。変更の列挙には「失敗と空の出力の区別」「止まらない保証」「`cat-file --batch` への入力」が要るので、読み取り専用の実行関数を 1 つ足す。`runTool` と `git`（`Sources/Base.swift:318`）は変えない。05 章が終了コードと標準エラーを返す実行関数 `runProc` を別に定めるが、`gitRead` の引数と戻り値はそれに合わせて変えない。

```swift
struct GitOut {
    let status: Int32     // 終了コード。-1 = 起動できない、-2 = 時間切れで止めた、-3 = 出力の上限で止めた
    let out: Data         // 標準出力（-3 のときは上限まで）
    var ok: Bool { status == 0 }
    var text: String { String(decoding: out, as: UTF8.self) }
}
func gitRead(_ args: [String], in dir: String, stdin: Data? = nil, maxBytes: Int = 8 << 20, timeout: Double = 5) -> GitOut
func gitFailText(_ g: GitOut, _ args: [String], long: Bool = false) -> String   // 下の 7
```

1. 実行ファイルと前置きは既存の `git()`（`Sources/Base.swift:319`）と同じ: git の実行ファイルに `-c core.quotepath=false -c core.fsmonitor=false --no-optional-locks` + `args`。作業ディレクトリは `dir`。環境は既存の `childEnvp`（`GIT_OPTIONAL_LOCKS=0`・`GIT_TERMINAL_PROMPT=0`・`GIT_PAGER=cat`）から、**ビューアが引き継いだ git の変数を除いたもの**: `GIT_DIR`・`GIT_WORK_TREE`・`GIT_INDEX_FILE`・`GIT_COMMON_DIR`・`GIT_PREFIX`・`GIT_NAMESPACE`・`GIT_OBJECT_DIRECTORY`・`GIT_ALTERNATE_OBJECT_DIRECTORIES`・`GIT_EXTERNAL_DIFF`・`GIT_CONFIG_PARAMETERS`・`GIT_CONFIG_COUNT`・`GIT_CONFIG_KEY_<n>`・`GIT_CONFIG_VALUE_<n>`（git のフックやエージェントのシェルから起こすと残っていて、別のリポジトリを読む）。`GIT_NO_LAZY_FETCH=1` を足す（部分クローンで、まだ取っていない blob を読むと、git がネットワークから取ってきて、見ているリポジトリの `.git/objects` に書く。これを止める。古い git はこの変数を知らないが、害は無い）。
2. `posix_spawn` の設定は `runTool` と同じ（`POSIX_SPAWN_CLOEXEC_DEFAULT`、標準エラーは捨てる、シグナルは既定）。違いは標準入力だけ: `stdin` が nil なら `runTool` と同じ空の入力、あればパイプをもう 1 本作って 0 番に付ける。
3. `stdin` は 8,192 バイト以下でなければならない（呼び出し側が分ける。超えたら何も起動せず `status = -1`）。起動した直後に全部書いて書き込み側を閉じる。8,192 バイトはパイプの容量より小さいので、子が読む前でも書き込みは止まらない。
4. 読み取りは `poll(読み取り側, POLLIN, 残りミリ秒)` を挟む。締め切り = 起動時刻 + `timeout`。`poll` が 0 を返したら止める（下の 5）、`status = -2`。読み取った合計が `maxBytes` を超えたら止める、`status = -3`、`out` は `maxBytes` まで。
5. 止め方: `kill(pid, SIGTERM)`。その後 `waitpid(pid, WNOHANG)` を 10 ms ごとに最大 200 ms 見て、終わっていなければ `kill(pid, SIGKILL)` してから `waitpid(pid, 0)` で回収する。
6. 自分で止めていなければ `waitpid(pid, 0)` で回収し、`WIFEXITED` なら `WEXITSTATUS`、シグナルで終わっていれば `128 + シグナル番号`。
7. `gitFailText`: `args` の最初の語（`-c` とその値を除いた最初の要素。例 `for-each-ref`、`cat-file`）を w とする。短い形（一覧の知らせ。6.2 節）は、`-2` が「時間切れ（w）」、`-3` が「出力が大きすぎる（w）」、`-1` が「起動できない（w）」、それ以外が「失敗（w、終了コード n）」。長い形（`long: true`。ページの失敗。10.1 節）は、同じ順に「git が時間内に終わらなかった（w）」「git の出力が大きすぎる（w）」「git を起動できない（w）」「git が失敗した（w、終了コード n）」。
8. メインスレッドから呼ばない。呼び出しはすべて `DispatchQueue.global(qos: .utility)`（一覧）か `.userInitiated`（ページ）の上。

### 3.2 呼び出すコマンド（これで全部）

`R` は、そのリポジトリの中で git を実行する場所で、開いているチェックアウト O（一番上は `Project.top`、サブモジュール `s` は `Project.top + "/" + s`。1.3 節）。T を決める G2 は M のパスで、作業ツリーの状態を読むコマンドはそのチェックアウトのパスで実行する。どれも参照を動かさず、インデックスも書かない（`--no-optional-locks`）。fetch・checkout・gc を起こすコマンドは無い。

| 記号 | コマンド（`gitRead` の `args`） | 場所 | 上限 | 出力の読み方 |
|---|---|---|---|---|
| G1 | `worktree list --porcelain -z` | `R` | 1 MB / 5 秒 | NUL 区切り。空の要素がレコードの区切り。要素は `worktree <path>`・`HEAD <sha>`・`branch refs/heads/<name>`・`detached`・`bare`・`locked[ 理由]`・`prunable[ 理由]`。最初のレコードがメインのチェックアウト。`status != 0` で出力が空なら（`-z` を知らない git）`-z` を外して呼び直し、改行区切り・空行でレコードを分ける |
| G2 | `symbolic-ref --short -q HEAD` | **M のパス**（T を決めるとき。M が無ければ実行せず T は空）。`detectFlow`（05 の 10.1）も M で使う。各チェックアウトのブランチは G1 のレコードから取る | 5 秒 | 前後の空白を除いた 1 行 = T。空 = detached |
| G3 | `symbolic-ref -q refs/remotes/origin/HEAD` | `R` | 5 秒 | `refs/remotes/origin/<x>` → 表示名 `origin/<x>`。空 = 無い |
| G4 | `for-each-ref --sort=-committerdate --count=200 --format=%(refname:short)%00%(objectname)%00%(upstream:short)%00%(committerdate:unix)%00%(contents:subject)%00%(worktreepath) refs/heads` | `R` | 1 MB / 5 秒 | 改行でレコード、NUL で 6 要素。ちょうど 200 行なら `branchesTruncated = true` |
| G5 | `rev-parse --verify -q <ref>^{commit}` | `R`。`detectFlow`（05 の 10.1）も M（= `R`）で `refs/heads/<T>^{commit}` に使う（出力: T の先端） | 5 秒 | 40 桁。空 = 解決できない |
| G6 | `for-each-ref --no-merged <sha> --format=%(refname:short) refs/heads` | `R` | 1 MB / 5 秒 | 1 行 1 ブランチ |
| G7 | `merge-base <candSha> <tipSha>` | `R` | 5 秒 | 40 桁。空（終了コード 1）= 共通の祖先が無い |
| G8 | `rev-list --count <mb>..<tipSha>` | `R` | 5 秒 | 整数 |
| G9 | `cherry <baseSha> <tipSha>` | `R` | 256 KB / 2 秒 | 行頭が `+ ` の行が 1 つも無く、行が 1 つ以上あれば「取り込み済み」 |
| G10 | `log --no-merges -n 200 --format=%x01%H%x02%ct%x02%at%x02%s%x02%(trailers:key=Co-Authored-By,valueonly,separator=%x1f)%x02%(trailers:key=Claude-Session,valueonly,separator=%x1f) <before>..<tip>` | `R` | 1 MB / 5 秒 | `Project.loadAI`（`Sources/Model.swift:1170`）と同じ形。違いはハッシュが 40 桁なこと、作者の時刻 `%at` を足したこと、`--name-only` が無いこと |
| G11 | `diff --no-renames --name-status -z <before> <tip>` | `R` | 4 MB / 10 秒 | `<状態>` NUL `<path>` NUL の繰り返し。状態は `A`・`M`・`D`・`T`（`T` は `M` として扱う） |
| G12 | `diff --no-renames --numstat -z <before> <tip>` | `R` | 4 MB / 10 秒 | `<追加>` TAB `<削除>` TAB `<path>` NUL。バイナリは `-` TAB `-`（0, 0 として扱う） |
| G13 | `diff --no-renames --no-ext-diff --no-textconv --no-color --src-prefix=a/ --dst-prefix=b/ -U0 <before> <tip> -- <path>…`（パスは 1 回に 200 個まで。利用者の git の設定（`diff.mnemonicPrefix`・`diff.noprefix`・`diff.external`・textconv・色）で出力の形が変わると、塊の範囲が読めず、実装が変わった項目が黙って出なくなるので、形を引数で固定する。変更のあるファイルなのに `+++` の行が 1 つも読めなかったファイルは、範囲なしではなく `hunkFailed`（ファイル全体が変わった扱い）にする。ただし、そのファイルの numstat（G12・G19）の増減がどちらも 0 のとき（モードだけの変更）は、変わった行が無いので、範囲なしにする。`+++` の行の名前の後ろに git が付けるタブ（名前に空白があるとき）は、引用を外す前に 1 つ取る） | `R` | 4 MB / 10 秒 | `+++ b/<path>` の行（`core.quotepath=false` でも制御文字などを含むパスは `"b/…"` と C の形で引用されるので、引用を外す）でファイルを分け、その後の `@@ -a,b +c,d @@` の行だけ読む（`Project.gitHunks`、`Sources/Model.swift:1215` と同じ正規表現）。後の側の範囲は、d > 0 なら c…c+d−1、d = 0 なら c…c（削除だけの塊はその行に付く） |
| G14 | `ls-tree -r -z <sha> -- <path>…` | `R` | 4 MB / 10 秒 | `<mode> <type> <oid>` TAB `<path>` NUL。`type` が `blob` のものと、`commit`（mode `160000`。サブモジュールの gitlink。3.3 節の規則 3）のものを使う。パスは 1 回に 200 個まで |
| G15 | `cat-file --batch`（標準入力に `<oid>` 改行 の繰り返し） | `R` | 64 MB / 10 秒 | 1 件ごとに `<oid> blob <size>` 改行、`<size>` バイト、改行。`<oid> missing` は無いもの。標準入力は 1 回 8,192 バイト（oid 199 個）まで |
| G16 | `ls-tree -r -z --name-only <sha> -- <prefix>` | `R` | 4 MB / 10 秒 | NUL 区切りのパス |
| G17 | `ls-files -z -- <prefix>` | チェックアウト | 4 MB / 10 秒 | NUL 区切りのパス |
| G18 | `status --porcelain -z --ignore-submodules=dirty` | チェックアウト | 4 MB / 10 秒 | `Project.refreshStatus`（`Sources/Model.swift:748-762`）と同じ読み方。この章は、追跡ファイルの状態の数と、未追跡（`??`）の数と名前にだけ使う |
| G19 | `diff --no-renames --numstat -z HEAD` | チェックアウト | 4 MB / 10 秒 | G12 と同じ |
| G20 | `diff --no-renames --no-ext-diff --no-textconv --no-color --src-prefix=a/ --dst-prefix=b/ -U0 HEAD -- <path>…`（200 個まで） | チェックアウト | 4 MB / 10 秒 | G13 と同じ |
| G21 | `diff --no-renames --no-ext-diff --no-textconv --no-color --src-prefix=a/ --dst-prefix=b/ -U1000000 <before> <tip> -- <path>`（作業ツリーが後のときは `<tip>` を外す） | `R` またはチェックアウト | 16 MB / 10 秒 | 8.5.3 節 |
| G22 | `log --no-merges --reverse --format=%at <before>..<tip>` | `R` | 1 MB / 5 秒 | 1 行目が最も古いコミットの作者の時刻。`ahead > 200`（G10 が最も古いコミットまで届かない）ときだけ使う（5.4 節） |
| G23 | `rev-parse --abbrev-ref --symbolic-full-name <T>@{upstream}` | `R` | 5 秒 | U の短い名前。空・失敗 = 上流が無い。T が G4 の 200 本に入らないときだけ使う（4.3 節の 1） |
| G24 | `diff --no-renames --name-status -z HEAD` | チェックアウト | 4 MB / 10 秒 | G11 と同じ。未コミットの変更のファイルの一覧（7.1 節の 3） |
| G25 | `for-each-ref --format=%(objectname)%00%(refname) refs/remotes` | `R` | 1 MB / 5 秒 | 上流と origin/HEAD の先が動いたことを知るためだけに、出力をそのまま署名に入れる（4.9 節） |
| G26 | `log --first-parent -n 50 --format=%s <T の先端>` | `detectFlow`（05 の 10.1）。M（= `R`） | 8 MB / 5 秒（3.1 節の既定） | 件名の行。マージの方式の判定にだけ使い、画面にもログにも出さない |
| G27 | `rev-parse --absolute-git-dir` | チェックアウト | 5 秒 | そのチェックアウトの git ディレクトリ。4.2 節の 1（G1 が失敗したときに、O がメインのチェックアウトかを確かめる） |
| G28 | `rev-parse --git-common-dir` | チェックアウト | 5 秒 | リポジトリの共通の git ディレクトリ（相対のことがある）。G27 と実パスが同じなら、メインのチェックアウト |

`detectFlow`（05 の 10.1。V3 が `Sources/VerifyActions.swift` に置く。8.6 節）は、G2（T）、G5（`refs/heads/<T>^{commit}` → T の先端）、G26 の 3 つだけを、この順に `gitRead` で呼ぶ。

`--no-renames` を付けるので、名前を変えたファイルは「削除 1 つと追加 1 つ」になる。spec の名前を変えた変更は「画面の spec の削除」と「新しい画面」の項目になる（7.8 節 E9）。未コミットの変更も、ファイルの一覧は G24（`--no-renames`）から作るので同じになる（G18 は名前の変更を 1 件にまとめるので、一覧には使わない）。

サブモジュールの中のパスは、出力にそのリポジトリからの相対パスで出る。`VChangeFile.rel` にするときに `repo + "/"` を前に付ける。

### 3.3 `VTree`（評価するツリー）

```swift
struct VTree: Hashable, VFiles {
    enum Source: Hashable {
        case workdir(String)                  // チェックアウトのディレクトリ。ディスクの上のファイル
        case commit(dir: String, sha: String) // git のオブジェクト（dir = git を実行する場所）
    }
    let top: String       // Project.top
    let repo: String      // 変更のあるリポジトリ（"" またはサブモジュールのパス）
    let source: Source    // そのリポジトリの中のファイルの出どころ
    let disk: VDiskFiles? // メインのチェックアウトの作業ツリー（02 の 1.5。メインスレッドで作って渡す。nil = 読み込み前）
    let submodules: [String]   // Project.submodules の写し
    let cache: VTreeCache // 参照型。== と hash には入れない（下）
    static func == (a: VTree, b: VTree) -> Bool { a.top == b.top && a.repo == b.repo && a.source == b.source }
    func hash(into h: inout Hasher) { h.combine(top); h.combine(repo); h.combine(source) }
}
final class VTreeCache {
    let lock = NSLock()
    var oids: [String: (mode: String, oid: String)?] = [:]   // .commit: rel → G14 の結果（無い = nil を覚える）
    var hashes: [String: (FileStamp, String)] = [:]          // .workdir（リンクされた worktree）: 実パス → (stamp, sha256)。2,048 件まで
    var firstFailure: String?                                 // 最初に失敗した git の呼び出し（gitFailText の文）
}
extension VTree {
    var key: String       // .commit: "commit:" + repo + ":" + sha、.workdir: "work:" + ディレクトリ
    // listSig は、listsFromDisk（repo が空でない、または isOpen）なら vListSig(key, disk)、そうでなければ key（02 の 1.5）
    func read(_ rel: String, limit: Int = 8 << 20) -> Data?
    func sha256(_ rels: [String]) -> [String: String]  // 無いファイルは結果に入らない
    func exists(_ rel: String) -> Bool
    func stamp(_ rel: String) -> String?               // キャッシュのキー。ディスクは "<sec>.<nsec>.<size>"、コミットは blob の oid
    func list(under prefix: String) -> [String]        // prefix の下の追跡ファイル（プロジェクトからの相対パス）
}
```

`rel` はプロジェクトの一番上からの相対パス。`read` の意味は 02 の `VDiskFiles.read` と同じで、秘密らしい名前（`isSecretPath(rel)`、`Sources/Base.swift:331`）、ルートの外、バイナリ（先頭 8,192 バイトに NUL がある）、`limit` を超えるものは nil。`sha256` は名前で断らない（中身を画面に出さず、ハッシュを比べるだけなので、秘密らしい名前の入力ファイルもハッシュを取る。01 の 8.3・02 の 2.4 と同じ）。

ファイルの出どころは、上から順に最初に当てはまるもの。

1. **変更のあるリポジトリの外**（`repo` が空でなく、`rel` が `repo + "/"` で始まらない）: 開いているチェックアウト O の作業ツリー。`disk` の `read`・`exists`・`stamp`・`sha256`・`list` をそのまま使う（`disk` が nil なら「無い」）。
2. **`source` が `.workdir(d)` で、`d` が開いているチェックアウト O**（`repo` が空で `d == top`、またはサブモジュールの `top + "/" + repo`。文字列で比べる（`VTree.isOpen`。式はこの 1 か所）。`VChange.dir` は 4.2 節のチェックアウトの実パス、`Project.top` は `rev-parse --show-toplevel` の答えで、同じチェックアウトなら同じ文字列になる。シンボリックリンクを通るパスで開いたプロジェクトで、この 2 つの文字列が違う時は、開いているチェックアウトと見なさない（今回は扱わない））: `disk` を使う（サブモジュールのファイルも `disk` の追跡ファイルに入っている）。
3. **サブモジュールの中のファイルを、上のリポジトリのツリーから読む**（`repo == ""` で、`rel` が `submodules` のどれか s について `s + "/"` で始まる）: 上のツリーには gitlink しか無い。
   - `.commit(dir, sha)`: G14 を s に当てる（`160000 commit <oid>`）。その oid を、サブモジュールのリポジトリ（`top + "/" + s`）の `.commit` のツリー `VTree(top, repo: s, source: .commit(dir: top + "/" + s, sha: oid), …)` として読む（`cache` は新しく作り、同じ (s, oid) の間は `VTreeCache` を辞書で共有する）。オブジェクトがそのリポジトリに無ければ（G15 が `missing`）「無い」。
   - `.workdir(d)`（リンクされた worktree）: `d + "/" + s + "/.git"` があれば（サブモジュールがその worktree で取り出されている）ディスクから読む（下の 4 と同じ手順）。無ければ、`d` の HEAD（G5 `HEAD` を `d` で）に G14 を当てて gitlink を得て、上と同じ道で読む。`isStale` は HEAD も gitlink も聞かない。取り出しの有無は 02 の 8.4 の `subGits` で、HEAD の動きは `gitFiles` で見る。
4. **`.workdir(d)`（リンクされた worktree）**: `repo` の接頭辞を外したパスを `p` とする。
   - `read`: `safeRead(root: d, rel: p, limit:)` が `.text(data, truncated: false)` のときだけ `data`。
   - `sha256`: 02 の 2.4 の手順 1〜4 と同じ（ルートを `d` に読み替える: 実パスが `d` の実パスの中にある、通常のファイル、`VStore.sha256Hex(file:)`、計算の前後で stamp が同じときだけ覚える）。覚える場所は `cache.hashes`（`VStore.hashes` は `VStore.queue` の上だけのものなので使わない）。
   - `exists`・`stamp`: `fileStamp(d + "/" + p)`。
   - `list`: G17。
5. **`.commit(dir, sha)`**:
   - `stamp`・`exists`: G14 で oid を得る（まとめて 200 個ずつ。結果は `cache.oids` に覚える）。
   - `read`: oid を G15 で読む。`limit` を超える blob とバイナリは nil。
   - `sha256`: oid → sha256 の表（`vBlobSha`。プロセス全体で 1 つ、`NSLock` で守る、8,192 件を超えたら空にする）に無い oid だけ G15 で読み、blob のバイト列をそのままハッシュして表に入れる。
   - `list`: G16。
6. ハッシュは CryptoKit の `SHA256`。16 進の小文字 64 桁。
7. git の呼び出しが失敗した（`!ok`。G14 で指定のパスが無いだけのときは失敗ではない）ときは、そのファイルは「無い」として返し、`cache.firstFailure` が nil なら `gitFailText(…, long: true)` の文を入れる。7.1 節の組み立てが手順の合間にこれを見て、ページ全体の失敗にする（「無い」をそのまま使うと、事実でない「入力ファイルのハッシュが記録と違う」が出るため）。

`.commit` のツリーには、追跡されていないファイルは無い。記録の `inputs.files` に追跡されていないファイルがあれば、ブランチの変更では「ファイルが無い」= その記録は古い（`VRecState.run == .stale`）になり、最新と検出は未計測になる（違ったファイルは `VRecState.changed` に出る）。これは「マージされる中身はテストされた中身と同じか」という問いに対して正しい側の答えである。

## 4. 変更の列挙

### 4.1 リポジトリの単位

変更はリポジトリごとに数える。対象は、プロジェクトの一番上のリポジトリと、`Project.submodules`（初期化済みのサブモジュール）の先頭 5 つまで。それぞれについて 4.2〜4.7 を行い、結果を 1 つの配列にまとめる。`Project` に次を足す（`Sources/Model.swift:680` のクラス）。メインスレッドだけが読み書きする。

```swift
var checkouts: [String: [VCheckout]] = [:]   // repo → チェックアウト（最初がメイン）
var changes: [VChange] = []                  // 一覧の順（6.3 節）
var changesInfo = VChangesInfo()             // 数と理由（下）
var changesAt = Date.distantPast             // 最後に列挙を終えた時刻
var changesSig = ""                          // 4.9 節の速い署名
var changesSigSlow = ""                      // 4.9 節の遅い署名
var changesSlowAt = Date.distantPast         // 遅い署名を最後に取った時刻
var changesBusy = false
var changeCache: [String: VChangeCached] = [:]   // "repo|branch" → 前に調べた結果
var changeAuthors: [String: (tip: String, author: VAuthor)] = [:]   // 変更の id → 作成セッション（5.3 節）

struct VChangesInfo {
    var landed = 0            // 取り込み済みとみて出さなかったブランチの数（未プッシュのコミットを含む）
    var unrelated = 0         // どの候補とも共通の祖先が無かったブランチの数
    var skipped = 0           // 上限（40）を超えて調べなかったブランチの数
    var branchesTruncated = false
    var noBase: [String] = [] // ベースの候補が無かったリポジトリ
    var failed: [String] = [] // git が失敗したリポジトリ。1 件 1 文: "{repo または「このリポジトリ」}: {gitFailText の文}"
}
struct VChangeCached {
    enum Result { case change(base: VBase, before: String, ahead: Int), merged, unrelated, landed }   // merged = ベースに無いコミットが 0
    let sig: String           // 先端の sha + "|" + 候補ごとの "名前=sha" を候補の順に "|" でつないだもの
    let result: Result
}
```

キャッシュに持つのはベースの選び方と取り込み済みの判定の結果だけである。`VChange` の `checkout`・`target`・`subject`・`tipTime`・`old` は、キャッシュに当たったときも、毎回その回の G1・G2・G4 から付け直す（worktree を足した・消した、T が同じ sha の別のブランチに移った、を取りこぼさないため）。

列挙の本体は、`Project` を読み書きしない 1 つの関数にする。入力は、メインスレッドで取った写しで渡す。

```swift
struct VChangesInput {
    let top: String; let id: String; let submodules: [String]
    let mainStatus: [String: Character]; let mainUntracked: [String]; let mainNumstat: [String: (Int, Int)]   // Project.status・untracked・numstat の写し
    let ai: AIChanges?                          // Project.ai の写し（AIChanges は値型）
    let sessions: [VizSession]                  // viz のスナップショットの写し
    let cache: [String: VChangeCached]; let authors: [String: (tip: String, author: VAuthor)]
    let now: Date                               // 「いま」（4.4 節の 8）
}
struct VChangesResult { var checkouts: [String: [VCheckout]]; var changes: [VChange]; var info: VChangesInfo
                        var sig: String; var sigSlow: String; var cache: [String: VChangeCached]
                        var authors: [String: (tip: String, author: VAuthor)] }
func computeChanges(_ input: VChangesInput) -> VChangesResult   // メインスレッドの外で呼ぶ
extension Project {
    func changesInput(viz: Viz, now: Date) -> VChangesInput      // メインスレッドで呼ぶ（写しを取るだけ）
    func loadChanges(viz: Viz, now: Date)                        // computeChanges の結果を自分に入れる（最初の読み込み用）
}
```

`computeChanges` の手順: リポジトリごとに 4.2 節（チェックアウト）→ 4.4 節（ブランチの変更）→ 4.7 節（未プッシュのコミット）→ 4.6 節（未コミットの変更）。次に、変更ごとに作成セッションを 5.3 節の手順 1〜3 で決める（`input.authors` に同じ id・同じ `tip` の結果があれば、それを使う）。最後に 6.3 節の順に並べる。`loadChanges` は、既存の `loadAI` と同じく、プロジェクトの最初の読み込みの中（一覧を作る前、裏のスレッド）でだけ使い、その中の写しはそのスレッドで取る（その時点では一覧もタイマーも `Project` のこれらの項目を触っていない）。それ以降は `refreshChangesAsync`（4.9 節）が、メインスレッドで写しを取り、結果をメインスレッドで入れ替える。

### 4.2 worktree の発見

`loadCheckouts()`（`Project` のメソッド。列挙の中では同じ手順を `computeChanges` が行う）は、リポジトリごとに次を行い、`checkouts[repo]` に入れる。

1. G1 を実行する。失敗（`!ok`）なら、**その回は失敗として扱う**: G1 の失敗を `failed` に入れ（4.8 節。署名を覚えないので、次の回に列挙し直す）、前の回の `checkouts[repo]` があれば、それをそのまま使う。前の回が無いとき（最初の列挙）だけ、開いているチェックアウト O だけの配列にする（`path = R`、`head` は G5 の `HEAD`、`branch` は `R` で実行した G2、`key = "."`）。このとき **`isMain` は、O がメインのチェックアウトだと確かめられたときだけ真**にする: G27（`rev-parse --absolute-git-dir`）と G28（`rev-parse --git-common-dir`。相対なら `R` から解く）の実パスが同じ（リンクされた worktree では、前者が `<common>/worktrees/<名前>` になる）。どちらかが読めなければ偽。初版は「M かどうか分からないので `isMain = true`」としていた。それだと、worktree を開いていて G1 が 1 度時間切れになっただけで、O が M として扱われ、T が O のブランチになり、マージ（05）が O で実行される。偽なら M は無く、T は空で、マージのボタンは出ない（05 の 1.3 の 6a）。
2. レコードごとに `VCheckout` を作る。`bare` のレコードは捨てる。`prunable` のレコードと、`realpath` が取れないパスは捨てる。最初のレコードのほかで、`.git` の無いパスも捨てる（ロックした worktree は `.git` が消えても `prunable` にならないため。stat 1 つで、git は起こさない）。
3. 最初のレコードが `bare` でなければ、それが M: `isMain = true`、`key = "."`。ほかは 2 節の規則で `key`・`shownKey` を作る（M の実パスから見た相対パス）。**最初のレコードが `bare` のとき**（bare のリポジトリに worktree を足す使い方）は、M は無い: どのチェックアウトも `isMain = false` で、`key` は bare のリポジトリのパス（最初のレコードの `worktree` のパス）から見た相対パスにする。メインのチェックアウトを作り足さない。同じ実パスのチェックアウトを 2 度入れない（同じ id の行が 2 つできる）。
4. リンクされた worktree は、一覧の順で先頭 24 個まで。**O と M は、この数に入れず、いつも残す**（git の一覧の順はディレクトリを読んだ順で、開いているチェックアウトが 25 番目以降になることがある。落とすと、開いているプロジェクト自身の未コミットの変更の行が出ない）。

この一覧はトランスクリプトの走査にも渡す（5.2 節）。エージェントの worktree は、チェックアウトの中（`.claude/worktrees/agent-<id>`）、隣のフォルダ、セッションの作業用フォルダのどこにでもあるので、置き場所の形では決めない。git の一覧だけが正である。

### 4.3 ベースの選び方

`pickBase(repo, branch B, tipSha)`。00 の 3.4 の「ベース」の規則を手順にしたもの。

1. T ← G2。空でなければ、G4 の行から T の sha と上流の名前 U を得る。T の行が G4 に無い（200 本に入らない古いブランチ）ときは、T の sha を G5（`refs/heads/<T>`）、U を G23 で得る。
2. 候補の列を作る。この順で足す。
   1. T があれば `(mainBranch, T, sha(T))`。
   2. U が空でなく、G5（`U`）が解決できれば `(upstream, U, sha(U))`。
   3. G3 が `origin/<x>` を返し、G5 が解決できれば `(originHead, "origin/<x>", sha)`。
3. sha が同じ候補は、先に足したものだけ残す。
4. 候補が 1 つも無ければ、そのリポジトリにブランチの変更は無い。`changesInfo.noBase` に repo を足して終わる。
5. 候補 c ごとに `mb(c)` ← G7。空なら、その候補は使わない（`tried` に `nil` で残す）。あれば `n(c)` ← G8。
6. `mb` を持つ候補が 1 つも無ければ、B は変更ではない（`changesInfo.unrelated += 1`）。
7. `n(c)` が最小の候補を選ぶ。同数なら 2 の順で先のもの（つまり T が勝つ）。
8. 選んだ候補の `n` が 0 なら、B は変更ではない。
9. 結果: `VBase(kind, name, sha, tried)`、`before = mb(選んだ候補)`、`ahead = n(選んだ候補)`。

例: ローカルの `main` が古く、`origin/main` が先へ進んでいるリポジトリでは、ブランチ側のコミット数は `main` に対して 93、`origin/main` に対して 1 になる。規則は `origin/main` を選ぶ。

メインのチェックアウトがいるブランチ T 自身は、ブランチの変更に数えない（T がベースの候補だから）。T の編集は「未コミットの変更」として、T に積まれて上流に無いコミットは「未プッシュのコミット（T）」（4.7 節）として出る。

### 4.4 ブランチの変更

`enumerateBranches(repo)`:

1. G2・G3・G4 を実行する。G4 が失敗したら `changesInfo.failed` に足して、このリポジトリを終わる。
2. 4.3 節の 1〜4 で候補の列を作る。
3. 候補ごとに G6 を実行し、「どの候補にも取り込まれていないブランチ」の集合 = 各 G6 の結果の共通部分を作る。G6 が失敗した候補は、共通部分から外す（その候補では絞らない）。
4. G4 の行（コミッター時刻の新しい順）のうち、T ではなく、3 の集合に入っているものを順に調べる。調べるのは先頭 40 本まで。残りの数を `changesInfo.skipped` に足す。
5. 1 本ごとに、キャッシュのキー `repo + "|" + branch` と、4.1 節の `sig` を作る。`changeCache` に同じ署名があれば、その結果を使う（`unrelated`・`landed` は `changesInfo` の数にも足す）。無ければ 6〜7 を行って入れる。
6. 4.3 節の 5〜9 でベースを選ぶ。変更でなければ結果は nil。
7. G9（`<baseSha>` は選んだ候補の sha）を実行し、取り込み済みなら結果は nil、`changesInfo.landed += 1`（4.5 節）。
8. `VChange` を作る。`target` = T（G2。空なら ""）。`checkout` は、G4 の `worktreepath` が空でなければ、その realpath と同じ `VCheckout`。`subject` と `tipTime` は G4 から。`old` = `tipTime < いま − 14 日`。「いま」は `VChangesInput.now`: `--day` があるときはその日の終わり（その日の 0 時 + 24 時間、日本時間。既存の `--day` の扱いと同じ）、無ければ `Date()`。

### 4.5 取り込み済みの判定

ブランチを rebase や cherry-pick でベースに入れたリポジトリでは、取り込み済みのブランチが「ベースに無いコミットを持つ」ブランチとして残る。それを一覧に出すと、レビュー待ちでないものが並ぶ。G9 は、ブランチ側のコミットと同じ差分がベース側にあるかをコミットごとに答える（`- ` = ある、`+ ` = 無い）。全部が `- ` なら、一覧に出さず数だけ数える（00 の 4 節 M17）。

- G9 はコミット数によらず実行する。時間の上限は 1 回 2 秒で、結果は `changeCache` に入るので、先端が動くまで同じブランチでは 2 度実行しない。
- G9 が時間切れ・失敗なら「取り込み済みではない」として扱う（一覧に出る側に倒す）。コミットが多く 2 秒で終わらないブランチは、取り込み済みでも一覧に残る。
- 複数のコミットを 1 つにまとめて入れたブランチ（squash）は、差分が一致しないので一覧に残る。これは誤りではない。先端の時刻で古いものは「14 日より前」の群に入る。

### 4.6 未コミットの変更

`enumerateUncommitted(repo)`: 4.2 節のチェックアウトごとに（O と M は必ず。ほかのリンクされた worktree は先頭 12 個）、

1. 一番上のリポジトリの**開いているチェックアウト O** は、git を呼ばない。`VChangesInput` の `mainStatus`・`mainUntracked`・`mainNumstat`（既存の `refreshStatus` の結果の写し。開いているプロジェクトの状態）から、サブモジュールの中でないものを数える。M が O でないとき（worktree を開いている）は、M も 2 で数える。t = 状態のある追跡ファイルの数、u = 未追跡の数、plus・minus = numstat の合計。
2. それ以外は G18 を実行し、追跡ファイルの状態の数 t と、未追跡（`??`）の数 u を数える。G18 が失敗したら、そのチェックアウトは一覧に出さない。t > 0 なら G19 も実行し、plus・minus を合計する。G19 が失敗したら、plus・minus は 0 のまま一覧に出す（コミットの無いチェックアウトでは G19 は必ず 128 で終わるので、いつも 0。その変更を開いた時の扱いは 7.1 節の手順 1）。
3. t + u = 0 なら何も作らない。
4. `VChange(kind: .uncommitted, id: "w|<repo>|<key>", dir: チェックアウトのパス, branch: チェックアウトのブランチ, target: T, checkout: そのチェックアウト, base: nil, before: head, tip: head, ahead: 0, subject: "", tipTime: .distantPast, fileCount: t, untracked: u, plus: plus, minus: minus, old: false)`。

未追跡のファイルは、ビューアの既存の決まり（`git ls-files` に無いものは読まない）のとおり読まない。名前だけを知らせに出す（8.3 節 K4）。

未コミットの変更は、レビューはできるがマージはできない（00 の 3.4）。ページの下のボタンは 8.6 節のとおり。

### 4.7 未プッシュのコミット（T）

T が上流より進んでいるとき、T に積まれて上流に無いコミットを、レビューだけの単位として出す（00 の 4 節 M20）。`enumerateUnpushed(repo)`:

1. 4.3 節の 1 の T・`sha(T)`・U を使う。T が空（detached）、U が空、G5（`U`）が解決できない、のどれかなら何も作らない。
2. `mb` ← G7（`sha(U)`, `sha(T)`）。空なら何も作らない。`n` ← G8（`mb..sha(T)`）。0 なら何も作らない。
3. G9（`sha(U)`, `sha(T)`）が「取り込み済み」なら何も作らず `changesInfo.landed += 1`（上流に同じ差分のコミットがある。rebase した上流を取り込む前など）。キャッシュは 4.4 節の 5 と同じキー `repo + "|" + T` と署名（`sha(T) + "|U=" + sha(U)`）で持つ。
4. `VChange(kind: .unpushed, id: "u|<repo>|<T>", dir: R, branch: T, target: T, checkout: M, base: VBase(kind: .upstream, name: U, sha: sha(U), tried: []), before: mb, tip: sha(T), ahead: n, subject: T の G4 の件名（G4 に無ければ G10 の先頭のコミットの件名）, tipTime: 同じく G4 のコミッター時刻（無ければ G10 の先頭の %ct）, fileCount: -1, untracked: 0, plus: 0, minus: 0, old: false)`。

T の未コミットの編集は、これとは別の「未コミットの変更」の行に出る。未プッシュのコミットは、ブランチの変更と同じく前と後がコミットなので、ページの組み立て（7 節）はブランチの変更と同じ道を通る。違うのは、下のボタンでマージを出さないこと（8.6 節）だけである。

### 4.8 上限とタイムアウト

| 対象 | 上限 | 超えたとき |
|---|---|---|
| リポジトリ | 一番上 + サブモジュール 5 | 残りは列挙しない |
| ブランチ（G4） | 新しい順に 200 | `branchesTruncated`。節の最後の行に「ブランチが 200 を超えるため、新しい 200 本だけを調べました」 |
| ベースを調べるブランチ | リポジトリごとに 40 | `skipped`。「ほか N 本は調べていません（古い順に省略）」 |
| リンクされた worktree | 24（状態を見るのは 12） | 残りは無いものとして扱う |
| G9 | 1 回 2 秒 | 時間切れは「取り込み済みではない」 |
| 列挙の中の作成セッションの解決（5.3 節の 1〜3） | 全体で 3 秒（`findBridgeSession` は 1 件 1.5 秒まで） | 残りの変更は作成セッションを決めない（一覧の点を出さない。ページを開いたときに 7.1 節で決める） |
| 1 回の列挙の合計 | 20 秒（開始からの経過を、ブランチ 1 本を調べる前に見る） | そこで打ち切り、調べ終えた分だけを出す。`failed` に「{repo}: 時間切れ（列挙）」 |
| git 1 回 | 3.2 節の表 | `status` −2・−3。その 1 件を失敗として扱う |

計測値からの見積り（`git` 1 回 9〜13 ms、大きなリポジトリで 48〜98 ms）: 初回はブランチ 40 本 × 最大 7 回で 3〜4 秒（G9 を含む）、2 回目からはキャッシュに当たるので、変わったブランチの分だけになる。すべてメインスレッドの外で行う。

**git の失敗を「変更なし」と読まない。** ベースを選ぶ G7（`merge-base`）が終了コード 0・1 以外（時間切れ・起動できない）、G8（`rev-list --count`）が失敗、のときは、そのブランチを「取り込み済み」や「無関係」と決めず、`changesInfo.failed` に入れ、`changeCache` にも書かない（機械が忙しい間の時間切れ 1 回で、ブランチが一覧から消えたままになる）。7.1 節の手順 1 の確かめ直しでも、git の失敗は「無い」（`.gone`）ではなく「失敗」（`.failed`）にする。確かめ直しの中でベースを選び直す読み取りも同じである。G1 が失敗した時（4.2 節の 1 と同じ見方）、G2（M のパスで実行する）・G3・`rev-parse --verify -q …^{commit}`（T の先端、U の先端、origin/HEAD の先）が 0 でも 1 でもない終わり方をした時、G23 が負の値（起動できない・時間切れ・出力が大きすぎる）で終わった時は、`.failed` にする。候補が無いものとして `.gone` にしない。失敗した所でやめ、確かめ直しの残りの読み取りは実行しない（G1 が失敗した時に 4.2 節の 1 が続けて行う読み取りは、今までどおり行う。その結果は使わない）。G23 の終了コード（上流が無い時の 128）は答え。

### 4.9 いつ更新するか

| 記号 | きっかけ | すること |
|---|---|---|
| U1 | プロジェクトを最初に選んだとき（`selectProject`、`Sources/App.swift:384-389` の裏のブロック） | 順番を `p.loadCheckouts()` → `p.loadAI(forcedDay:viz:)` → `p.countRelated()`（既存の `SKIP_REL` の条件はそのまま残す。飛ばしたときは `app.parents` が空のまま）→ ここで既存のとおり `relieve()`・`rebuildNav`・`aiReady` を行う（`relieve()` は今までと同じ位置。列挙の後にもう 1 度呼ぶ）（既存の「変更」の一覧は、今までと同じ時点で出る。列挙を待たせない）→ `p.loadChanges(viz:now:)` → もう 1 度 `rebuildNav`。**裏のブロックを始める前に、メインスレッドで `p.changesBusy = true` にし、列挙の入力（`changesInput`）はメインスレッドで取り、列挙の結果を入れる所（`apply`）もメインスレッドで行ってから `changesBusy = false` にする**（入力を裏のスレッドで写すと、5 秒のタイマーの `refreshStatusAsync` がメインスレッドで `p.status`・`p.untracked`・`p.numstat` を入れ替えるのと競合する。裏のスレッドから `p.changes`・`p.changeCache`・`p.ai` を書くと、U2〜U4 がメインスレッドで読むのと競合する。U1 が終わる前に U2〜U4 が別の列挙を始めると、トランスクリプトの読み込みの前の入力で作成セッションを「不明」と決め、それがキャッシュに残る） |
| U2 | 「変更」モードに入ったとき（`setMode`、`Sources/App.swift:840`） | `changesAt` から 10 秒以上たっていれば `refreshChangesAsync(p)`。あわせて、下の「トランスクリプトの読み直し」 |
| U3 | ウィンドウがキーになったとき（`windowDidBecomeKey`、`Sources/App.swift:1329`） | モードが「変更」か、表示中の文書がレビューのとき、U2 と同じ条件で。表示中がレビューなら、10.1 節の作り直しの確認と、`review.json` の stamp の確認（9.3 節）も |
| U4 | 既存の 5 秒のタイマーの中で、`refreshStatusAsync(p)` を呼ぶ枝（`Sources/App.swift:1309`。最前面のときだけ、約 10 秒ごと） | モードが「変更」か、表示中の文書がレビューのとき、`refreshChangesAsync(p)`。表示中がレビューなら、10.1 節の作り直しの確認と、`review.json` の stamp の確認も |
| U5 | レビューのページを開くとき | その変更 1 件だけを確かめ直す（7.1 節の手順 1）。あわせて、下の「トランスクリプトの読み直し」 |

ツリー・画面のモードで、レビューのページも開いていないときは、何も実行しない。裏にいるときも実行しない。

**トランスクリプトの読み直し**（U2・U5）。`p.ai` は U1 で 1 度作るだけだと、ビューアを開いた後に始まったセッション・worktree・エージェントが、作成セッションの決め方（5.3 節の 2〜4）に入らない（朝から開いたままのビューアで、午後の変更の作成者が「不明」になり、依頼内容が出ない）。U2 と U5 で、`transcriptDirs` の `.jsonl` のうち最も新しい mtime が、前の走査の時刻より新しく、前の走査から 60 秒以上たっていれば、裏のスレッド（`.utility`）で `loadAI` をやり直し、メインスレッドで入れ替える。**入れ替えるのは `p.ai` だけではなく、`loadAI` が作るもの全部**（`aiFiles`・`aiScreens`・その日のコミットと、それから作る集合）で、裏のスレッドで値として作り、メインスレッドで 1 度に入れる。**走査の入力（フォルダの一覧と、チェックアウトの一覧）は、メインスレッドで取ってから裏へ渡す**（裏のスレッドで `p.checkouts` を読むと、列挙の `apply` がメインスレッドで入れ替えるのと競合する。U1 の入力と同じ）（`p.ai` だけを替えると、「変更」の一覧は新しく、ツリーの AI の印とその日のコミットは古いまま、という食い違いになる）。入れ替えたら、モードが「変更」なら `rebuildNav(keepExpansion: true)` を呼び、ツリーの印も描き直す（決め直す作成セッションが無いときも）。その後、キャッシュの作成セッションのうち `via == .none` のものを決め直す（5.3 節の 1〜3。O の未コミットの変更は 4 も）。決め直した結果は、その時に走っている列挙の `apply` で消さない（`apply` は、先端が同じで、今の値が `via != .none`、列挙の値が `.none` の変更については、今の値を残す）。決め直しで作成セッションが決まった変更のページが開いていれば、そのページを作り直しの対象にする（`reviewStale`。作り直さないと、ページの「作成」と依頼内容が「不明」のまま残る）。走査の間、ページと一覧は前の `p.ai` のまま動く。「最も新しい mtime」は、`<フォルダ>/*.jsonl` に加えて、各セッションのフォルダの `subagents` と `subagents/workflows/<run>` の mtime も見る（サブエージェントとワークフローの子のトランスクリプトはそこにあり、フォルダの直下には現れない）。

`refreshChangesAsync(p)`:

1. `p.changesBusy` が真なら何もしない。真にして、メインスレッドで `input = p.changesInput(viz:now:)` を取り、`DispatchQueue.global(qos: .utility)` へ。
2. **速い署名**（毎回）: リポジトリごとに G4 と G25 を実行し、出力のバイト列をつなぐ。これに `input.mainStatus` のキーと値、`input.mainNumstat` の値（パスの順）、**`input.mainUntracked` の名前（名前の順）**、**`input.now` のローカルの日付（`yyyyMMdd`）**を足し、sha256 した先頭 16 桁。（未追跡のファイルは `status` ではなく `untracked` に入るので、足さないと、未追跡のファイルだけの増減で行が出ない・消えない。日付は、行の `old`（14 日以上前の変更）が時間とともに変わるため。日付が変わると 1 度列挙し直すので、`old` の遅れは 1 日以内。）
3. **遅い署名**（`changesSlowAt` から 60 秒以上たったときだけ取り、取った回は `changesSlowAt` を入れ替える）: リポジトリごとの G1 の出力と、リンクされた worktree（12 個まで）の G18 の出力をつなぎ、sha256 した先頭 16 桁。取らなかった回は、前の値をそのまま使う。
4. 2 が `p.changesSig` と同じで、3 が `p.changesSigSlow` と同じ（取らなかった回は同じとみなす）なら、`changesAt` だけ更新して終わる（ふだんはリポジトリごとに git 2 回）。**失敗のあった回は、署名を覚えない**: 列挙の結果の `failed` が空でない、20 秒で打ち切った、G2・G3・G5 のどれかが失敗か時間切れだった（終了コードが 0・1 以外）回は、`changesSig`・`changesSigSlow` を空で入れる。次の回は必ず列挙し直す（覚えると、時間切れ 1 回の後、リポジトリが動くまで、失敗の行や欠けた一覧が残り続ける。4.8 節）。G2・G3・G5 の失敗は「無い」と読まず、`failed` に入れる（G23 は別: 上流が無いときの終了コードは 128 で、それがふつうの答えなので、`failed` に入れるのは時間切れ・途中切れ（負の値）だけ）（G2 が 1 度時間切れになると T が空になり、M のブランチがブランチの変更として出て、未プッシュの行が消える）。20 秒で打ち切った回は、残りのリポジトリの未プッシュの確認と、作成セッションの決め直しもしない。
5. 違えば、4.2〜4.7 を全部やり直す（`changeCache` に当たる分はベースを選び直さない）。作成セッション（5.3 節の 1〜3）は、新しく現れた変更と、先端が動いた変更だけ決め直す。
6. メインスレッドで `p.changes`・`p.changesInfo`・`p.changesSig`・`p.changesSigSlow`・`p.changeCache`・`p.changeAuthors`・`p.checkouts`・`p.changesAt` を入れ替え、`changesBusy` を偽にする。モードが「変更」なら `rebuildNav(keepExpansion: true)`。開いているレビューのページの変更の `before`・`tip` が変わっていたら、そのページを作り直す（10.1 節）。**一覧から消えた変更のページ**（マージされた、ブランチを消した、未コミットの編集を全部コミットした）も作り直しの対象にする（`reviews` にあって新しい `changes` に無い id を `reviewStale` に入れる。作り直すと 7.1 節の手順 1 が「無い」を返し、知らせ K6 とボタンの無効が出る。入れないと、もう無い変更のページに「マージする」が出たままになる）。一覧を描き直すかどうかは、**行に描くもの全部**が前と同じかで決める（id・先端・前・ファイルの数・未追跡・増減・件名だけでなく、`checkout` のパスと `shownKey`・ブランチ・`ahead`・`tipTime`・ベースの名前・作成セッション。札「worktree」や状態の点が、ほかの値が変わるまで出ない、ということが無いようにする）。

待機 CPU の目標: 「変更」モードで最前面のとき、既存の「変更」モードの値 + 0.03 ポイント以内（git が 10 秒にリポジトリごと 2 回、60 秒に 1 + worktree の数だけ増える分）。ほかのモードでは増えない。受け入れは 13.6 節（計測のばらつきを見て、条件は 3 組の中央値で 0.05 ポイント、どの組も 0.10 ポイント）。

## 5. タイトル・作成セッション・依頼内容

### 5.1 タイトル

| 変更 | 題（1 行目） | 2 行目 |
|---|---|---|
| ブランチ | 先端のコミットの件名。空ならブランチ名 | `<ブランチ名> · <ahead> コミット · ベース <base.name>` |
| 未プッシュのコミット | 「未プッシュのコミット（<T>）」 | `<T> · <ahead> コミット · 上流 <U>` |
| 未コミット | 「未コミットの変更」 | `<ブランチ名または「HEAD（ブランチなし）」> · <ファイルの数>`。`<ファイルの数>` は、追跡ファイルの変更 t と未追跡 u から: t > 0・u = 0 →「t ファイル」、t > 0・u > 0 →「t ファイル · 未追跡 u」、t = 0・u > 0 →「未追跡 u ファイル」（「0 ファイル」と書かない。新しいファイルを足しただけの worktree が「0 ファイル」「+0 −0」と出て、何も無いように見える）。t = 0 のときは、右の欄の増減（`+0 −0`）も出さない。メインのチェックアウトは先頭に「メインのチェックアウト · 」、それ以外は `<checkout.shownKey> · ` |

プルリクエストの題は git からは読めないので使わない。

### 5.2 トランスクリプトの走査の変更（`Sources/Model.swift`）

いまの `scanTranscripts`（`Sources/Model.swift:564-674`）には、変更の作成セッションを決めるのに足りない所が 5 つある。

| いま | 足りない所 |
|---|---|
| フォルダは 1 つ: `~/.claude/projects/<プロジェクトのルートを符号化した名前>`（`:565`） | viz は**セッションの cwd** を符号化する。サブフォルダや worktree で起動したセッションは別のフォルダにあり、ビューアは見ていない |
| サブエージェントは `<session>/subagents/agent-*.jsonl` だけ（`:579-584`） | ワークフローの子は `<session>/subagents/workflows/<run>/agent-*.jsonl` にある。走査していない |
| worktree と見なすのは `<root>/.claude/worktrees/` の下だけ（`:591`、`:638-640`） | 隣のフォルダや作業用フォルダの worktree の編集は `.copy` か `.outside` になる |
| 編集は表示する日のものだけ残す（`:659`） | 作成セッションを決めるには、窓の全体（`windowStart` から今まで。`windowStart` は `--day` があればその日の 0 時、無ければ今日の 0 時の 7 日前。`:567`）が要る |
| `bridge-session` の行を読まない | コミットのトレーラーの id をセッションの UUID に結べない |

符号化の規則そのもの（英数字以外を `-` に置き換える）は viz と同じで、変えない（`transcriptDirName`、`Sources/Model.swift:560`）。違うのは、何を符号化するかである。窓の決め方（`windowStart`）と候補の上限 128 は変えない。

変更点:

**(a) フォルダ。** トランスクリプトの置き場所の根を変数にする。

```swift
nonisolated(unsafe) var transcriptsRoot = Viz.expand("~/.claude/projects")   // --transcripts-dir で差し替える（試験用）。05 の 2.2 と同じ 1 つの変数
func transcriptFolders(top: String, checkouts: [VCheckout], sessions: [VizSession], projectId: String) -> [String]
```

`transcriptsRoot` の既定値が「トランスクリプトの既定の場所」である（00 の 7.2）。`transcriptFolders` は次を順に集め、重複を除き、実在するディレクトリだけを残し、先頭 16 個を返す。

1. `transcriptsRoot + "/" + transcriptDirName(top)`（いまと同じもの）
2. O 以外のチェックアウトごとに `transcriptsRoot + "/" + transcriptDirName(c.path)`（リンクされた worktree。M が O でないときは M も: worktree を開いているとき、その worktree を作ったセッションは M で起動していることが多い。サブモジュールのチェックアウトも）
3. viz のセッションのうち `projectId` が同じものの cwd ごとに `transcriptsRoot + "/" + transcriptDirName(Viz.expand(cwd))`

3 のために `VizSession`（`Sources/Model.swift:97`）に `var cwd = ""` を足し、`Viz.fetch` の組み立て（`:261-264`）で `x["cwd"] as? String ?? ""` を入れる（05 の 2.2 も同じ項目を足す。1 つだけ置く）。

**(b) 関数の形。** `scanTranscripts(root:table:forcedDay:now:)` を `scanTranscripts(root:table:forcedDay:now:dirs:worktrees:)` にする。`dirs` は (a) の結果、`worktrees` は `[(path: String, prefix: String)]`（**O 以外のチェックアウト**の realpath と、そのリポジトリの接頭辞。リンクされた worktree と、M が O でないときの M。O は入れない: 開いているチェックアウトの下の編集は、今までどおり下の (d) の 3 で `.project` になる。O を入れると、worktree をプロジェクトとして開いたときに、その中の編集が全部 `.worktree` になり、既存の「変更」の表示と AI の印が変わる。一番上は `""`、サブモジュール `s` は `s + "/"`）で、パスの長い順に並べて渡す。呼び出し元は `Project.loadAI`（`:1156`）の 1 か所。`loadAI(forcedDay:)` を `loadAI(forcedDay:viz:)` にして `dirs` と `worktrees` を作る（`checkouts` は U1 の順で先に読んである。viz のセッションは、`loadAI` を呼ぶ前にメインスレッドで写しを取って渡す）。

**(c) 候補の集め方（`:574-586`）。** `base` 1 つの走査を `dirs` の各フォルダの走査にする。セッションのフォルダ（`.jsonl` でない要素）では:

- いまの `subagents/agent-*.jsonl` は、いまと同じく `subagents` の mtime が窓の中のときだけ見る。
- `subagents/workflows` があれば、`subagents` の mtime に依らず、その下の各ディレクトリ `w` を `w` 自身の mtime で通し（窓の中のときだけ）、`subagents/workflows/<w>/agent-*.jsonl` を候補にする（深い所のファイルを書いても、更新されるのはそのファイルのあるディレクトリの mtime だけなので、`subagents` や `workflows` の mtime では門を通せない）。

候補の上限 128 と窓は、今までの候補（**(a) の 1 のフォルダ**の、各セッションの本体と `subagents/agent-*.jsonl`）については変えない。**(a) の 2・3 のフォルダの候補には、別の上限 128** を置く（同じ 128 の中で mtime の順に競わせると、M やほかの worktree でセッションが多い日に、開いているプロジェクト自身のフォルダの候補が落ち、既存の「変更」の表示からその編集が消える）。シナリオの `scanned=` は、今までどおり 1 のフォルダの候補の数。`subagents/workflows/` の下の候補には、**別の上限 128** を置く（同じ 128 の中で mtime の順に競わせると、ワークフローを流した日は、ワークフローのエージェントのトランスクリプトが枠を埋め、その日の本体のセッションが落ちて、既存の「変更」の表示から消える）。セッションの id → トランスクリプトのパスの表 `sessionPath` を作る（`agent == "main"` の候補から）。

**(d) 編集の場所の決め方（`:636-645`）。** 順番を次にする。

1. 場所の候補は、`worktrees` の各チェックアウトと **O（`root`）**。`fp` が `パス + "/"` で始まる候補のうち、**パスがいちばん長いもの**を選ぶ。O を候補に入れないと、O が M の中にあるとき（`<M>/.claude/worktrees/<名前>` をプロジェクトとして開いている。エージェントの worktree のふつうの置き場所）、O の下の編集が全部 M に合って `.worktree(M)` になり、既存の「変更」の表示と AI の印が変わる。
   - 選んだものが `worktrees` のチェックアウトなら、`rel = prefix + 残り`、`place = .worktree(path)`。
   - 選んだものが O なら、2・3 へ。
   - 合う候補が無ければ、4 へ。
2. `fp` が `root + "/.claude/worktrees/"` で始まれば（一覧に無い、すでに消えた worktree）、いまと同じに `rel` を作り、`place = .worktree(root + "/.claude/worktrees/" + 名前)`。
3. そうでなければ `.project`（1 で O を選んだので、`fp` は `root + "/"` で始まっている）。
4. `table?.longestSuffixMatch(fp)` があれば `.copy`。
5. どれでもなければ `.outside`。

`Place.worktree(String)`（`:515`）の文字列は、これまで worktree の名前だった。これからは **worktree の絶対パス**である。既存の使い手（`Sources/Nav.swift:508, 546, 665`）は中身を見ず、種類だけを見るので、変更は要らない。

**(e) `bridge-session` の行。** 行ごとの処理（`:609-647`）の、`structuredPatch` を含む行だけを通す条件（`:618`）より前に足す: `agent == "main"` で、行の長さが 2,048 バイト未満で、`"bridge-session"` を含む行なら、`JS.members(…, want: ["bridgeSessionId"])` で値を取り、`bridge[値] = sess` にして次の行へ。末尾 512 KB の読み取りが先頭から始まっていない（読み始めの位置 `off > 0`）メインのトランスクリプトで、そこに 1 つも無かったものだけ、先頭 64 KB をもう 1 回 `pread` して、**`bridge-session` の行だけ**を探す（題と編集の行は二重に数えない）。

**(f) 窓の全体の要約。** 日で絞る行（`:659`）の前に、編集をセッションごとに要約する。

```swift
struct VSessionTouch {
    var places: [String: Int] = [:]   // worktree の絶対パス（.project は ""）→ 編集の数
    var rels: [String: Int] = [:]     // プロジェクトからの相対パス → 編集の数（1 セッション 2,000 件まで）
    var relFirst: [String: Date] = [:]   // rels と同じキー → そのファイルを最初に編集した時刻
    var placeFirst: [String: Date] = [:] // places と同じキー → その場所で最初に編集した時刻
    var first = Date.distantFuture, last = Date.distantPast
}
```

`.outside` の編集は数えない。`.copy` は `rels` と `relFirst` にだけ数える。

**(g) 題とメタ（`:662-672`）。** `transcriptHeadTitle(base + "/" + sid + ".jsonl")` を `transcriptHeadTitle(sessionPath[sid] ?? "")` にする。`sessionPath` に無いセッションは、今までどおり `<フォルダ>/<sid>.jsonl` から読む。**既存の `sessionTitles`（その日の編集があるセッションの題）は変えない**（既存の「変更」の表示と、シナリオの `titles=` の数が変わらない。00 の 7.2）。変更の作成セッションのための題は、別の表 `authorTitles`（(f) の要約にキーがあるセッションの題。表示する日に依らない）に入れ、5.1・5.3 節はこちらを読む。サブエージェントのメタは、そのエージェントの `.jsonl` と同じフォルダの `agent-<id>.meta.json` を読む。読むのは編集のあったエージェントだけでなく、候補に入った全部のサブエージェント。`description` に加えて `worktreePath`・`worktreeBranch` を読む。

**(h) `AIChanges`（`:533`）に足すフィールド。**

```swift
var bridgeSessions: [String: String] = [:]    // "cse_…" → セッションの UUID
var sessionPaths: [String: String] = [:]      // セッションの UUID → トランスクリプトのパス
var touch: [String: VSessionTouch] = [:]      // セッションの UUID → 窓の全体の要約
var agentWorktrees: [(agent: String, session: String, path: String, branch: String)] = []
var transcriptDirs: [String] = []             // 走査したフォルダ（既存の transcriptDir は先頭の 1 つのまま残す）
```

既存の表示（その日の編集、セッションとエージェントの題）は変わらない。変わるのは、いままで見えなかったフォルダの編集が加わることと、隣のフォルダの worktree の編集にも `worktree` の札が付くことである（札の語は 12 節で「ワークツリー」から `worktree` に直す）。**シナリオの数字への影響**: (a) の 2・3 のフォルダ（ほかのチェックアウトや viz のセッションの cwd）か、ワークフローの子のトランスクリプトが実在するプロジェクトでは、`PROJECT ai=`、`S4 edits=`・`sessions=`・`agentTitles=` が、加わった編集の分だけ増える。`scanned=` と `titles=` は変わらない。そういうフォルダの無いプロジェクト（試験の fixture）では、どの数字も変わらない（00 の 7.2 にも同じことを書く）。

### 5.3 作成セッションの決め方

`resolveAuthor(_ ch: VChange, files: Set<String>?, ai: AIChanges?, sessions: [VizSession]) -> VAuthor`。メインスレッドの外で行う。上から順に試し、決まった所で終わる。`files` は変更のファイルの `rel` の集合で、列挙の時（4.1 節）は nil（まだ数えていない）、ページの組み立て（7.1 節の手順 10）では G11 か G24 の結果である。

1. **トレーラー**（ブランチの変更と未プッシュのコミット）。G10 の結果から、`Claude-Session` の値を持つコミットを集める。値の最後の `session_` より後ろを X とし、`"cse_" + X` を bridge の id とする。id ごとにコミットを数え、いちばん多い id を選ぶ（同数なら、いちばん新しいコミットの id）。
   1. `ai?.bridgeSessions[id]` があれば、それがセッションの UUID。`via = .trailer`。
   2. 無ければ `findBridgeSession(id, dirs:)`: `ai?.transcriptDirs` の各フォルダの `*.jsonl` のうち、mtime が 30 日以内のものを新しい順に 400 個まで、先頭 64 KB と末尾 64 KB を読み、バイト列 `"bridgeSessionId":"<id>"` を `memmem` で探す。見つかったファイルの名前（`.jsonl` を除く）が UUID。1 回で 1.5 秒を超えたらやめる。`via = .trailer`。
   3. id はあるが UUID が見つからなければ、`isAI = true` のまま 2 以降へ進む。
2. **サブエージェントの worktree。** `ai?.agentWorktrees` に、`branch == ch.branch`、または `path` の realpath が `ch.checkout?.path` と同じものがあれば、その `session`（親のセッション）。`via = .agent`、`isAI = true`。
3. **worktree の編集。** `ch.checkout` があり、開いているチェックアウト O でなければ、`ai?.touch` のうち `places[ch.checkout.path] > 0` のセッションを候補にする。編集の数が最多のもの（同数なら `last` が新しいもの）。`via = .worktree`、`isAI = true`。
4. **ファイルの編集**（`files` が nil でないときだけ。O の未コミットの変更、worktree の無いブランチ、未プッシュのコミット。**一覧（`computeChanges`）でも、O の未コミットの変更にはこの 4 を当てる**: `files` は `mainStatus` の、状態のある追跡ファイルの一覧（git を呼ばずに分かる）。サブモジュールの O（`top/<s>`）の未コミットの変更にも当てる: `files` は `mainStatus` のうち `<s>/` で始まるキー（`touch` の `rels` も同じ接頭辞を持つ）。当てないと、開いているチェックアウトの未コミットの変更だけ、一覧では作成セッションの点が出ず、ページを開くと作成セッションが出る、という食い違いになる）。`touch[s].rels` のキーと `files` の共通部分の編集の数を数える。コミットを持つ変更では `touch[s].last >= 最初のコミットの作者の時刻 − 24 時間` のセッションだけを数える。最多のもの。`via = .files`、`isAI = true`。
5. どれでも決まらなければ `sessionId = nil`、`via = .none`。`isAI` は、G10 のどれかのコミットが既存の判定（`Sources/Model.swift:1179-1180`: `Co-Authored-By` か `Claude-Session`）に当たれば真。

列挙の時は 1〜3 までを行い、結果を `changeAuthors[id] = (tip, author)` に入れる（4.8 節の 3 秒の上限の中で）。7.1 節の手順 10 は、`changeAuthors` に同じ `tip` の結果があり `via != .none` ならそれを使い、そうでなければ（`via == .none`、または先端が動いた）`files` を渡して 1〜5 を行い直す。

`candidates` には、3 と 4 で候補になったセッションを数の多い順に 5 つまで入れる（05 が送信先を人に選ばせるときに使う）。`title` は `ai?.sessionTitles[sessionId]`、無ければ viz のセッションの `title`。`transcript` は `ai?.sessionPaths[sessionId]`、無ければ 1.2 で見つけたパス。

1 つのセッションは多くの変更を作る。セッションが決まっても、それは「この変更を作ったセッション」であって「この変更だけのセッション」ではない。

### 5.4 依頼内容

依頼内容は、**その変更の最初のコミットより前に、作成セッションが受け取った最後の指示**の全文である（00 の 3.4）。指示は 3 種類（人が打ったプロンプト、viz のページからのプロンプト、ほかのエージェントからのメッセージ）で、種類と時刻を添えて出す。自動で要約も番号付けもしない。

**基準の時刻** `t0`（この時刻より前の指示を探す）:

| 変更 | `t0` |
|---|---|
| ブランチの変更・未プッシュのコミット | 最も古いコミット（`before..tip` の中で、マージを除く）の**作者の時刻**（`%at`）。`ahead <= 200` なら G10 の最後の行、それより多ければ G22 の 1 行目。作者の時刻を使うのは、rebase でコミッターの時刻が書き換わっても、コミットを書いた時刻が残るから |
| 未コミットの変更 | 作成セッションの `touch` の `relFirst` のうち、この変更のファイル（G24 の rel）の最も早い時刻。どれも無ければ、`ch.checkout` の `placeFirst`（O は `""` のキー）。それも無ければ `touch.first` |

`readRequest(_ transcript: String?, before t0: Date?) -> VRequest`:

1. `transcript` が nil → `missing = "作成したセッションが分からない"`。`t0` が nil → `missing = "基準の時刻が分からない"`。ファイルが開けない → `missing = "トランスクリプトがない"`。
2. ファイルを**末尾から** 256 KB ずつさかのぼって読む。各回で読んだ塊を、前の回の先頭に残った切れた行の前につなぎ、改行で分け、塊の先頭の切れた行は次の回へ残す。行は後ろから順に見る。読んだ合計が 32 MB を超えたら、そこでやめて `missing = "トランスクリプトの末尾から 32 MB を読んだが、見つからない"`。8 MB を超える 1 行は読まずに飛ばす。
3. 行の素早い絞り込み: バイト列に `"type":"user"` も `"queued_command"` も無い行は飛ばす。
4. 残った行を `JSONSerialization` で読み、`timestamp`（ISO 8601。`parseISO`）が `t0` 以上なら飛ばす。`t0` より前で、下の表で「採る」になる最初の行（= 末尾から見て最初 = ファイルの順で最後）を採る。
5. 何も採れずにファイルの先頭まで読んだら `missing = "最初のコミットより前の指示がない"`（未コミットの変更は「最初の編集より前の指示がない」）。

記録の種類と扱い（00 の 3.4 と、トランスクリプトの実際の値。`origin.kind` は `human`・`channel`・`peer`・`task-notification` の 4 種類が現れる）:

| 記録 | 本文 | 種類 |
|---|---|---|
| `type == "user"`、`origin.kind == "human"`（`promptSource` は `typed` か `queued`） | `message.content` | `human`（人が打ったプロンプト） |
| `type == "user"`、`origin` が無く、`isMeta != true`（古い版のトランスクリプト） | 同上 | `human` |
| `type == "user"`、`origin.kind == "channel"` | `message.content` から、最初の行（`<channel ` で始まる行）と最後の行（`</channel>`）を外した中身 | 中身の 1 行目が `Message from another agent (not a user instruction).` なら `agent`、そうでなければ `vizPage`（viz のページからのプロンプト。CodeView のレビュー画面から送った指示もここに入る） |
| `type == "user"`、`origin.kind == "peer"` | `message.content` のうち、最初の `<cross-session-message …>` の開始タグの次の行から、`</cross-session-message>` の前までの中身。その中に `<artifact-content-authored-by-others/>` だけの行があれば、その行から後ろを捨てる（CLI が足す注意書き）。前後の空白を除く。タグが無ければ `message.content` 全体（先頭の 1 行「Another Claude session sent a message:」と、末尾の「This came from another Claude session — …」の段落は、CLI が足す包みで、相手の書いた依頼ではない。そのまま出すと、依頼内容の先頭が包みの行になる） | `agent`（ほかのエージェントからのメッセージ）。開始タグに `from-name="…"` があれば、種類の名前の後ろに「（{from-name}）」を足す |
| `type == "attachment"`、`attachment.type == "queued_command"`、`attachment.commandMode == "prompt"` | `attachment.prompt`（`channel` なら上と同じく外側の 2 行を外す） | `attachment.origin.kind` で上の行と同じに決める（作業中のセッションに届いた指示はこの形で書かれる） |
| `origin.kind == "task-notification"`、`attachment.commandMode == "task-notification"` | — | 採らない（通知） |

どの種類でも、次のどれかに当たる行は採らない: `isSidechain == true`、`isCompactSummary == true`、`message.content` が配列で `type == "text"` の要素を 1 つも持たない（`tool_result` だけの行）、本文（前後の空白を除いたもの）が空、本文が `<command-name>`・`<command-message>`・`<local-command-stdout>`・`<system-reminder>`・`<task-notification>`・`Caveat:` のどれかで始まる。配列の `content` は `text` の要素を改行でつなぐ。

viz が自分で送る知らせ（許可の結果、止まったサブエージェントの知らせなど）も、ほかのエージェントのマークの無い `channel` として届く。この章はそれを viz のページからのプロンプトと見分けない（見分ける手掛かりが記録に無い）。

採った行から: `kind`、`text`（本文。20,000 文字（Swift の `Character` の数）を超えたら 20,000 文字で切り、`truncated = true`）、`chars`（切る前の数）、`at`（その行の `timestamp`）。

画面の形は 8.3 節 L4。種類の名前は `human` →「人が打ったプロンプト」、`vizPage` →「viz のページからのプロンプト」、`agent` →「ほかのエージェントからのメッセージ」。見つからないときは「依頼内容は見つからない（{missing}）」。

## 6. 左の一覧「レビュー待ちの変更」

### 6.1 置き場所

「変更」モードの一覧（`changesRoots`、`Sources/Nav.swift:469`）の**先頭**に節を足す。既存の行（その日の変更の要約、セッション、git）はその下に、いまのまま続く。`changesRoots(_:viz:seen:)` に引数 `review: VListInfo` を足し、最初（`var out: [NavItem] = []` の直後、`p.ai` の guard より前）で `out += reviewRoots(p, viz: viz, seen: seen, info: review)` を呼ぶ。`p.ai` が nil の間も、列挙が済んでいれば節は出る（guard の中の「読み込み中…」の行は、節の行の後ろに付ける）。`VListInfo` は、`rebuildNav` が作って渡す: `struct VListInfo { var built: [String: (done: Int, total: Int, plus: Int, minus: Int)]; var stored: [String: Int] }`（`built` = このプロセスで組み立てた変更の id → 判断済みの数・項目の数・+／−。`stored` = `reviewStore.count` で数えた、保存済みの判断の数）。

`NavItem.K`（`Sources/Nav.swift:6`）に `review` を足す。`NavItem` に `var changeId: String?` を足す。

### 6.2 行

| 行 | 種類 | 高さ | 中身 |
|---|---|---|---|
| 節の見出し | `.header` | 22 | 「レビュー待ちの変更 」（`Pal.fg`、`Fonts.uiBold`）+ 件数（`Pal.vBlue`、`Fonts.uiBold`）+「 件」（`Pal.comment`、`Fonts.ui`）。件数 = ブランチの変更（`old` を除く）+ 未プッシュのコミット + 未コミットの変更 |
| 変更 | `.review` | 38 | 2 行。下の表 |
| 「ほか N 件」の群 | `.group`（`rel = "review:more"`） | 22 | 「ほか N 件」（`Pal.comment`、`Fonts.ui`）。はじめは畳んである。6.3 節 |
| 古いものの群 | `.group`（`rel = "review:old"`） | 22 | 「14 日より前のブランチ N 件」（`Pal.comment`、`Fonts.ui`）。はじめは畳んである。子は変更の行 |
| 知らせ | `.message` | 18 | `Pal.comment`、`Fonts.uiSmall`。下の一覧。選べるが、Enter は何もしない |
| 区切り | `.rule` | 8 | 空の行（節と既存の行の間）。選べない（既存の `.rule` の扱い、`Sources/Nav.swift:169`） |

変更の行（`.review`）:

- 1 行目: 状態の点 + 題（`nameRun`、`Pal.fg`、`Fonts.uiBold`）。**題は、行の幅から右の欄（`badge`）の幅と間（8 pt）を引いた残りの幅いっぱいに出し、入りきらないときだけ末尾を「…」で切る**（途中を切る既存の規則は、拡張子を残したいファイル名のためのもので、文である題には合わない。V3 の最初の実装は、空きがあるのに題を「r...応」まで縮めていた）。題に使える幅が 60 pt を下回るとき（列が狭い）は、右の欄の `plusMinus` を先に落とし、それでも足りなければ進み具合も落として、題を優先する。
  - 点は既存のセッションの行（`Sources/Nav.swift:521-523`）と同じ記号と色: 作成セッションが viz で作業中 `● `（`Pal.mAdd`）、待機 `○ `（`Pal.comment`）、終了または viz に無い `● `（`Pal.comment`）。作成セッションが決まっていなければ、点の代わりに半角の空白 2 つ（`"  "`。題の左端をそろえる）。
- 2 行目（`Pal.comment`、`Fonts.uiSmall`、先頭に空白 4 つ）: 5.1 節の 2 行目。サブモジュールの変更（`repo` が空でない）は、先頭に `<repo> · ` を足す（一番上のリポジトリとサブモジュールの両方に未コミットの変更があると、同じ文の行が 2 つ並んで見分けられない）。その後ろに札（既存の `chipRun`）を、この順に: `checkout != nil && !checkout.isMain` なら「worktree」、未プッシュのコミットの行は「未プッシュ」、未コミットの変更の行は「未コミット」。
- 右の欄（`badge`）: 判断の進み具合 + 空白 + 既存の `plusMinus(_:_:isNew:)`。
  - 進み具合: このプロセスでページを作ったことがあれば `<判断済み>/<項目の数>`（全部判断済みなら「判断済み」、`Pal.vBlue`、`Fonts.uiBold`）。作ったことが無く、`review.json` にこの変更の判断が n 件あれば「判断 n」（`Pal.comment`、`Fonts.uiSmall`）。どちらでもなければ出さない。
  - `plusMinus`: 未コミットの変更は `VChange.plus`・`minus`。ブランチの変更と未プッシュのコミットは、ページを作ったことがあれば `VReview.size` の合計、無ければ出さない（一覧のために diff を実行しない）。
  - `isNew`（「新」）: ブランチの変更と未プッシュのコミットで `tipTime >= 前回見た所`（`seenDate(p)`。無ければ常に偽）。数を出さない行では、「新」（`Pal.mMod`、`Fonts.uiBold`）だけを出す。
  - 次に見る所へ（`attention.next`、`attentionNext`。11 の 5m）も、この行を新しい変更とみなす決まりに同じもの（未コミットの変更でなく、`tipTime >= 前回見た所`）を使う。違いは前回見た所が無い時だけで、`attentionNext` はどの行も新しいとみなす（「新」の印は出さないまま）。
- `faded`（薄く出す）: `old` のもの。
- `rel = "review:" + id`、`changeId = id`。

知らせの行（当てはまるものを、この順に、変更の行と群の後ろに出す）:

| 条件 | 文 |
|---|---|
| 列挙がまだ（`changesAt == .distantPast`） | 「読み込み中…」 |
| 変更が 1 つも無い | 「レビュー待ちの変更はありません」 |
| `changesInfo.landed > 0` | 「取り込み済みとみられるブランチ N 件は出していません」 |
| `changesInfo.skipped > 0` | 「ほか N 本は調べていません（古い順に省略）」 |
| `changesInfo.branchesTruncated` | 「ブランチが 200 を超えるため、新しい 200 本だけを調べました」 |
| `changesInfo.noBase` が空でない | リポジトリごとに 1 行:「ベースが決まりません（{repo または「このリポジトリ」}: メインのチェックアウトがブランチ上になく、origin/HEAD も無い）」 |
| `changesInfo.failed` が空でない | 1 件 1 行:「git が応答しません（{failed の文}）」。例「git が応答しません（このリポジトリ: 時間切れ（for-each-ref））」。色は `Pal.wait` |

### 6.3 並び順

1. ブランチの変更（`old` でないもの）: `tipTime` の新しい順。同じなら id の辞書順。
2. 未プッシュのコミット: 一番上のリポジトリ、続けてサブモジュール（`repo` の辞書順）。
3. 未コミットの変更: 一番上のリポジトリのメインのチェックアウト、ほかのチェックアウト（`repo`、`checkout.key` の辞書順）。
4. 1〜3 を合わせて 12 行を超えた分は、「ほか N 件」の群（`.group`、`rel = "review:more"`、畳んである）に入れ、3 の後ろに置く。
5. 「14 日より前のブランチ」の群（中は `tipTime` の新しい順）。
6. 知らせの行。
7. 区切り。

### 6.4 キーとマウス

- `j`・`k`・`↑`・`↓`: 既存のまま。
- `Enter`、クリック、ダブルクリック: 変更の行でレビューのページを開き（`openReview(id)`、8.1 節）、フォーカスをページへ移す。`handleKey` の Enter の行（`Sources/App.swift:1236`）の条件 `it.k == .file || it.k == .change` に `|| it.k == .review` を足す。
- 選んだだけ（`activate == false`）では開かない。レビューの組み立ては重いので、既存の `.change` の行（選ぶだけで差分を開く）とは違える。
- `Space`、`→`・`←`: 群の開閉（既存のまま）。
- `navSelected`（`Sources/App.swift:657`）に足す枝: `case .review: if activate, let id = it.changeId { openReview(id) }`。
- `rebuildNav` の「変更」の枝（`Sources/App.swift:561-574`）は、節の群（`review:old`・`review:more`）を開かない。選択の復元は既存の `selectRel(sel, expand: false)` が一番上の行（`rel = "review:<id>"`）で働く。既存の `selectRel`（`Sources/App.swift:594-606`）は一番上の行と `.dir` の子しかたどらないので、群の中の行は、`selectRel` が見つけられなかったときに続けて `selectReviewRow(sel)` を呼ぶ: 一番上の行のうち `rel` が `review:old`・`review:more` で、開いている群の子から `rel == sel` の行を探して選ぶ（閉じている群は開かない。見つからなければ何も選ばない）。
- `revealReviewInNav(_ d: CodeDoc)`（03 の 2.3 が `revealInNav`（`Sources/App.swift:608`）の先頭に呼ぶ枝を足す。`rel` が空なら戻る guard（`:609`）より前に置く。レビューの文書は `rel` が空なので、guard の後ろでは呼ばれない）: 文書が `.review(id)` で、モードが「変更」なら、`rel == "review:" + id` の行を `nav.center` する（群の中にあれば、群を開いてから）。ほかのモードでは何もしない。

## 7. レビューの組み立て

### 7.1 手順

```swift
struct VReviewInput {            // メインスレッドで取る写し（8.1 節の手順 4）
    let change: VChange
    let disk: VDiskFiles?        // 02 の VDiskFiles(p)。メインのチェックアウトのツリー
    let ai: AIChanges?
    let sessions: [VizSession]
    let author: (tip: String, author: VAuthor)?   // p.changeAuthors[change.id]
    let now: Date
}
func buildReview(_ p: Project, _ input: VReviewInput) -> VReviewResult
```

`DispatchQueue.global(qos: .userInitiated)` の上で行う。`p` から読むのは、読み込みの後に変わらない項目（`top`・`id`・`apps`・`submodules`・`manifestGenerated`）と、それだけを読む既存の関数（`app(for:)`・`screen(for:)`・`isGenerated(_:checkBanner: false)`）、それに 02 の 6.7 がメインスレッドの外から呼んでいる `apiHits` だけである。`table`・`status`・`untracked`・`ai` は読まない（入力の写しを使う）。

1. **確かめ直し。**
   - どの種類でも、まず `ch.dir` がディレクトリとして在り、その中に `.git`（フォルダかファイル。リンクは先をたどる）が在ることを確かめる。どちらかが無ければ `.gone`（`.git` の無いフォルダで git を起こすと、上にあるリポジトリを読み、別の変更のページができてしまう。worktree を削除した後に残ったフォルダがこれに当たる）。この確かめは git を起こさない。
   - ブランチの変更: G5（`refs/heads/<branch>`）。解決できなければ `.gone` を返す。その 1 本について 4.3 節をやり直す（**先端が `ch.tip` と同じでも**やり直す。ブランチがよそで取り込まれると、先端は同じままベースが進み、変更でなくなる）。変更でなくなっていれば `.gone`。先端かベースが変わっていれば、新しい `VChange` で続ける。
   - 未プッシュのコミット: G5（`refs/heads/<T>`）と G5（`U`）。どちらかが解決できなければ `.gone`。4.7 節の 2〜4 をやり直し、何も作られなければ `.gone`。
   - 未コミットの変更: G5（`HEAD`）で `before`・`tip` を読み直す。終了コード 1、または 0 で何も出さない時（まだコミットが無い。HEAD を解決できない時も同じ答えになる）は、ページを作らず `.noCommit` を返す（8.1 節の手順 5。git はこの G5 の 1 回だけ）。手順 3 の G24 と G18 で、状態のある追跡ファイルも未追跡のファイルも 1 つも無ければ `.gone`（編集を全部コミットした・捨てた。フォルダは残っているので、ここで見ないと 0 ファイルのページができる）。G18 が失敗していて、追跡ファイルの変更が 1 つも無い時は、`.gone` ではなく `.failed`（G18 の失敗の文）。
   - G5 が時間切れ・失敗（解決できない、ではない）なら `.failed(gitFailText(…, long: true))`。確かめ直しの中でベースを選び直す読み取り（4.8 節）の失敗も同じ。
2. **ツリー。** `before = VTree(top: p.top, repo: ch.repo, source: .commit(dir: ch.dir, sha: ch.before), disk: input.disk, …)`。`after` は、ブランチの変更と未プッシュのコミットなら `.commit(dir: ch.dir, sha: ch.tip)`、未コミットの変更なら `.workdir(ch.dir)`。
3. **ファイル。** ブランチの変更と未プッシュのコミットは G11 と G12。未コミットの変更は G24 と G19（名前の一覧は G24。G18 は未追跡のファイルの名前を知らせ K4 に出すためにだけ実行する）。7.2 節で役割を付ける。20,000 件を超えたら先頭 20,000 件で切り、`filesTruncated = true`。G11・G12・G24・G19 が失敗したら `.failed`。
4. **触れた画面**（7.2 節）。
5. 触れた画面ごとに、**spec の前後**を読み（7.3 節）、**差分**を取る（7.5 節）。
6. 触れた画面ごとに、**モデル** `VStore.build(p, app: app, screen: screen, files: after, change: nil)`（02 の 1.2）を作る。nil なら `model = nil`（spec は読めるがモデルを組み立てられない画面。知らせ K2 に出る）。タグは渡さない（レビューは自分の差分 `touch` を使う）。app contracts spec の扱いは 7.2 節。
7. **記録の逆引き表**（7.6.1 節）、**コード → 部品**（7.6 節）、**影響がある部品**（7.7 節）。
8. **項目**（7.8 節）、**整合性の確認**（7.11 節）、**キー**（7.12 節）、**並べ替え**（7.9 節）、**上限**（7.13 節）。
9. **影響がない部品**（8.3 節 L7）、**確認が必要なコード**（8.5 節）、**知らせ**（8.3 節 L3）。
10. **作成セッション**（5.3 節。`input.author` が同じ `tip` で `via != .none` ならそれを使い、そうでなければ手順 3 のファイルの一覧を渡して決め直す）と**依頼内容**（5.4 節）。
11. **マージの方式**: ブランチの変更だけ `vMergeFlow(ch)`（05 の 10.1。`detectFlow` が git を 3 回まで呼ぶ。3.2 節の表）を 1 回呼ぶ。結果は 05 の 10.1 のキャッシュ `flowCache` に入り、ページは `vCachedFlow(repoDir: ch.dir)` で読む（8.6 節）。`VReview` には持たない。ほかの種類では呼ばない。
12. **作業ツリーの署名**: 未コミットの変更だけ、手順 3 の G24 と G19 の出力と、変更ファイルの stamp（`after.stamp(rel)` を rel の順に）をつないだものの sha256 の先頭 16 桁を `workSig` に入れる。
13. `VReview` を作って `.ready(r)` を返す。`decisions` はここでは入れない（メインスレッドで入れる。8.1 節の手順 6）。最後に `relieve()`。

手順の合間に、次の 2 つを見る。見る所は、これで全部である。両方を見る所: `readSpecs` の、spec の前後を読む繰り返しと、画面のモデルを作る繰り返しの、画面 1 つごと。`mapCode` の最後の繰り返し（実装ファイルを部品に結び付ける所）の、ファイル 1 つごと。時間（下の 2 つ目）だけを見る所: `buildItems` の、画面 1 つごと。失敗（下の 1 つ目）だけを見る所: `readFiles` の後、`readSpecs` の後、`mapCode` の後、`buildCodeToCheck`・`buildItems`・`fileItems` の後、`buildRest`・`buildNotices` の後。どちらも見ない所: `readHunks`（G13・G20 を 200 個ずつ呼ぶ間）、`touchedScreens`、`readSpecs` の `_app` の繰り返し、`mapCode` の最初の繰り返し（実装ファイルごとに、候補でない画面の実行記録を読む所）と、記録の逆引き表から画面を足してモデルを作る繰り返し、`affected`、`buildCodeToCheck`、`fileItems`、`buildRest`、`buildNotices`、手順 10 と 11。`runRecord` と `indexRecords` が見るのは、記録の置き場所の失敗（`recordFailure`）だけである（下の 1 つ目）。30 秒を超えた後も、見ない所は最後まで動く。「ファイル 200 個ごと」の確かめは無い（200 は、G13・G20 に 1 回で渡すファイルの数）。

- `before.cache.anyFailureLong`・`after.cache.anyFailureLong`（サブモジュールのツリーのキャッシュ `subTrees` まで見る）、無ければ手順 6 で作ったモデルの `gitFailureLong`（ここで新しく出るのは、記録の置き場所の rev-parse の失敗だけ。ツリーの失敗は前の 2 つが先に拾う。レビューは `change: nil` でモデルを作るので、変更のタグは読まず、その失敗はここに来ない。02 の 8.4.1 の 8）、無ければ記録を読む間（`VStore.run`・`mutation`・`recordFiles`）の置き場所の失敗（`recordFailure`）。どれかが nil でなければ、そこでやめて `.failed(その文)` を返す。記録を読む間に置き場所の失敗を受け取ったら、その組み立ての残りの記録の読み取りは git を起こさない（`runRecord` は nil を返し、`indexRecords` は何もせずに戻る。`mutationRecord` は変えていない。02 の 8.4.1 の 8）。手順 7 の最初の繰り返し（実装ファイルごとに、候補でない画面の実行記録を読む）は合間の確かめをしないので、これで失敗する問い合わせを 1 回にする。
- 開始から 30 秒を超えていれば、そこでやめ、できた所までで `VReview` を作り、`blockers` に「時間切れ（{手順の名前}）」を足す（7.13 節）。

git の失敗の扱い:

| 失敗した呼び出し | 扱い |
|---|---|
| G5 と、確かめ直しの中でベースを選び直す読み取り（手順 1。4.8 節）、G11・G12・G24・G19（手順 3）、G14・G15・G16（ツリーの読み取り。3.3 節の規則 7。サブモジュールのツリーを含む）、手順 6 でモデルを作る間と、手順 7〜9 で記録を読む間の、記録の置き場所の rev-parse（02 の 8.4.1 の 8） | ページ全体の失敗（`.failed`） |
| G13・G20（変わった行） | そのファイルだけ、全部の行が変わったものとして扱う（項目が増える側に倒す）。ページは続ける |
| G10・G22（トレーラーと最も古いコミットの時刻） | 作成セッションのトレーラーの手順と依頼内容の基準の時刻だけが無くなる（5.3・5.4 節）。ページは続ける |
| G18（未追跡のファイルの名前） | 知らせ K4 を出さない。ページは続ける。追跡ファイルの変更が 1 つも無い時は `.failed` |

`before` と `tip` は手順 1 で決めた sha で固定し、以降のコマンドはブランチ名ではなく sha を渡す。組み立ての途中でブランチが動いても、1 つのページの中身は混ざらない。

### 7.2 変更ファイルの役割と、触れた画面

役割（`VChangeFile.Role`）は、上から順に最初に当てはまるもの。`app` は `p.app(for: rel)`（`Sources/Model.swift:895`）。`app` が nil のファイル（どのアプリにも属さない）は、順 13 の `other` になる。「先頭に `@generated`」は、後のツリー（削除されたファイルは前のツリー）の先頭 1,024 バイトの最初の 8 行に `@generated` があること。

| 順 | 条件 | 役割 |
|---|---|---|
| 1 | 名前が `contracts_coverage_baseline.json` で、`app.specDir` の直下 | `baseline` |
| 2 | `.spec.json` で終わり `app.specDir` の下。中身の `type` が `app_contracts_spec` | `appSpec` |
| 3 | `.spec.json` で終わり `app.specDir` の下 | `spec` |
| 4 | `.texts.yaml` で終わり `app.specDir` の下 | `texts` |
| 5 | `app.layoutsDir` か `app.stylesDir` の下 | `layout` |
| 6 | `.test.json` で終わる | `screenTest` |
| 7 | `.mock.json` で終わる | `mock` |
| 8 | `isOpenAPICandidate(rel)`（`Sources/OpenAPIView.swift:16`）、または `app.apiDir` の下の `.json`・`.yaml`・`.yml` | `openapi` |
| 9 | 名前が `<screen>.branches.test.ts`・`<Pascal>BranchesTest.kt`・`<Pascal>BranchesTest.swift`・`jsonui-branch-runtime.ts`・`JsonuiBranchRuntime.kt`・`JsonuiBranchRuntime.swift` のどれかの形で、先頭に `@generated` | `generatedTest` |
| 10 | 名前が `<Pascal>BranchHarness.kt`・`<Pascal>BranchHarness.swift`・`branch-conditions.ts`・`BranchConditions.kt`・`BranchConditions.swift`、またはパスに `/branch-harness/` を含む `.ts` | `harness` |
| 11 | 名前が `.contract.test.ts`・`ContractTest.kt`・`ContractTests.swift`・`ContractTests.kt`・`ContractTest.swift` で終わる | `unitTest` |
| 12 | `app` があり、拡張子が `codeExts`（`Sources/Model.swift:381`: `swift`・`kt`・`ts`・`tsx`・`js`・`jsx`）で、先頭に `@generated` が無く、テストではなく（パスに `/tests/`・`/test/`・`Tests/`・`/androidTest/` を含まず、名前に `Test` も `.test.` も含まない）、プラットフォームのソースの下にある（下の規則） | `implementation` |
| 13 | それ以外 | `other` |

プラットフォーム（`VChangeFile.platform`）: `rel` が `app.ios + "/"` で始まれば `ios`、`app.android + "/"` なら `android`、`app.web + "/"` なら `web`。どれでもなければ、拡張子で決める（`.swift` → `ios`、`.kt` → `android`、`webScriptExts` → `web`、ほかは nil）。

「プラットフォームのソースの下」: `ios` は、そのルートの下の `.swift`。`android` は、パスに `/src/main/` を含む `.kt`。`web` は、パスに `/src/` を含む `webScriptExts` のファイル。設定ファイル（`build.gradle.kts`、`vitest.config.ts` など）は、これで `other` になる。アプリの設定でプラットフォームのルート（`app.ios`・`app.android`・`app.web`）が 3 つとも nil のときだけ、`app.dir` を 3 つのルートとみなしてこの判定を行う（役割の判定だけの扱い。有効なプラットフォームは 7.5.1 節のとおり 02 の規則で決める）。

**どのアプリのソースにも当たらないコード。** 役割 `other` で、拡張子が `codeExts` で、テストでも生成ファイル（`p.isGenerated(rel, checkBanner: false)`、`Sources/Model.swift:844`）でもないファイルを `VReview.otherCode` に入れる（知らせ K8）。どのアプリにも属さないコード、プラットフォームのルートの外の共有コード、`/src/main/` に無い `.kt` などがここに入る。項目にはならない（どの spec の部品にも対応させる手掛かりが無い）が、レビューする人が見落とさないように知らせる。

中身を読むのは、役割を決めるのに要るファイルだけにする: `.spec.json`（`type` を見る）と、順 9 と順 12 の名前の条件を満たすファイル（先頭の `@generated` を見る）。`.commit` のツリーでは G14 と G15 でまとめて読む。順 12 の候補が 2,000 を超えたら、超えた分は中身を読まず、既存の名前だけの判定 `p.isGenerated(rel, checkBanner: false)` で生成ファイルかどうかを決める。

触れた画面は、次の和集合。数は 40 まで（spec の変更がある画面を先に、次に `app.dir`・画面 id の辞書順。超えた分は知らせ K3 に数を出し、`blockers` に「触れた画面が 40 を超える」を足す）。

1. 役割 `spec`・`texts` のファイルの画面。sub spec（`type == "screen_sub_spec"`）は、親の画面にする。親の探し方は 02 の 4.1 の 3 と同じ（`metadata.parentSpec` を当て、無ければ候補の一覧の親の spec を順に読み、その `subSpecs` を 02 の 4.1 の 4 の順で解決した中に sub の `rel` があるもの）。候補の一覧には、02 の 4.1 の 6 の一覧に加えて、変更ファイルのうち後のツリーで `type == "screen_parent_spec"` のもの（この変更が足した親）を入れる。見つからなければ、その sub 自身を 1 つの画面として扱う。
2. 役割 `appSpec` のファイルごとに、app contracts spec の画面 1 つ（`screen = "_app"`、`appSpecRel = rel`、`screenKey = app.dir + "|_app|" + rel`、題「アプリ全体（{ファイル名}）」）。
3. `p.screen(for: rel)`（`Sources/Model.swift:902`）が画面を返すファイル（レイアウト、`tests/screens/<screen>/`、名前の先頭が PascalCase の画面名のファイル）。
4. 7.6 節の手順 2 で、実装ファイルから見つかった画面（1 つのファイルが 8 画面を超えて対応するときは、そのファイルからは足さない）。4 の画面は、40 の上限を決めた後に `mapCode` が足すので、40 の数に入らない（1 つのファイルにつき 8 画面まで。足してモデルを作る間は、失敗も時間も見ない）。

**app contracts spec の画面のモデル。** 02 の 4.1 では app contracts spec は画面ではなく、`VStore.build` は nil を返す。アプリ全体の部品（`kind == .appWide`）と `_app` の記録の状態（`appRecords`）は、同じアプリの画面のモデルに入っている。そこで、`_app` の画面の `model` は、次の順で最初に作れたモデルを借りる: 同じアプリの触れた画面のモデル（7.1 節の手順 6 で作ったもの）、無ければ `app.specs` を名前の順に見て、app contracts spec・親の spec・コンポーネントの spec でないものについて、順に `VStore.build` を呼び、最初に nil でなかったモデルを借りる（後のツリーから読めない spec と、JSON の辞書として読めない spec は飛ばす。数の上限は無く、モデルができるか、spec が尽きるまで続ける）。どれも nil なら `model = nil`。借りたモデルから使うのは、`appWide` の部品と `appRecords` だけである（`related` もその部品だけ。下の欄の構成図はその部品を「アプリ全体」の帯に出す）。02 は app contracts spec が複数あるとき全部の `unitContracts` を 1 つのアプリ全体の帯にまとめるので、項目の画面は app contracts spec のファイルごとに分けても、部品は共通である。

### 7.3 spec の前後を読む

`loadSpecSnap(_ tree: VTree, app: JApp, screen: String, rel: String) -> VSpecSnap`。同じ関数を前のツリーと後のツリーに 1 回ずつ使う。`rel` は `app.specPath(screen)`（`_app` は `appSpecRel`）。

```swift
struct VSpecRow {
    let method: String; let n: Int             // n = branches の中の位置（1 始まり、note の行も数える）
    let isNote: Bool; let noteText: String     // {"note": …} の行
    let when: JNode?, then: JNode?, baseline: JNode?
    let notes: String?                         // 人が書いた文（02 の vText で解決したもの）
    let platforms: [String]?                   // 行の platforms（無ければ nil）
    let also: [(op: String, statuses: [String])]   // alsoStatuses。op は "api." を除いた名前
    let rel: String; let line: Int             // その行のあるファイルと JSON の行
}
struct VSpecMethod { let name: String; let index: Int; let baseline: JNode?; let rows: [VSpecRow]
                     let excluded: [VSpecExcl]; let rel: String; let line: Int }
struct VSpecExcl { let method: String; let op: String; let status: String; let by: String; let reason: String
                   let platforms: [String]?; let rel: String; let line: Int }
struct VSpecUnreached { let op: String; let reason: String; let platforms: [String]?; let rel: String; let line: Int }
struct VSpecUnit { let target: String; let name: String; let intent: String; let platforms: [String]?; let rel: String; let line: Int }
struct VSpecSnap {
    var exists = false; var unreadable: String?        // 読めない理由（nil = 読めた）
    var type = ""; var platforms: [String]?            // metadata.platforms
    var methods: [VSpecMethod] = []; var unreached: [VSpecUnreached] = []
    var conditions: [(name: String, witness: String)] = []   // witness = canon(witness_true) + "\u{1f}" + canon(witness_false)
    var units: [VSpecUnit] = []
    var endpoints: [String: (verb: String, path: String)] = [:]   // op の名前 → エンドポイント
    var vmMethods: [String] = []; var classes: [String] = []      // dataFlow の名前（新規の判定用）
    var rules: [(id: String, canon: String, statuses: [String], verifiedBy: [String], reason: String, line: Int)] = []   // apiOutcomeRules（_app だけ）
}
```

手順:

1. `tree.read(rel)` が nil なら `exists = false` で返す（`tree.exists(rel)` が真で `read` が nil のときは、8 MB を超える・バイナリ・秘密らしい名前なので `unreadable = "読めない（8 MB を超えるか、テキストでない）"`）。
2. **厳密な確認。** `JSONSerialization.jsonObject(with:)` が失敗したら `unreadable = "JSON として読めない"`。既存の `JReader`（`Sources/SpecModel.swift:43`）は壊れた JSON でも途中までのツリーを返すので、これだけに頼ると「行が消えた」という偽の差分になる。
3. `vReadJSON(tree, rel: rel)`（02 の 4.2）で、表示と同じ行番号（`showsPretty` なら `prettyJSON` を通した行）を持つ `JNode` を得る。nil なら `unreadable = "オブジェクトではない"`。
4. `type` を読む。`screen_parent_spec` なら、`subSpecs[].file` を 02 の 4.1 の 4 の順（親のフォルダからの相対 → `app.specDir` からの相対。`tree.exists` が真の最初のもの）で解決し、それぞれ手順 1〜3 で読む。sub が読めなければ `unreadable = "<sub の rel>: <理由>"`。契約は sub にしか無いので、読む元の列 = sub の列。そうでなければ、読む元の列 = この spec 1 つ。読む元ごとに `VSpecFile`（02 の 4.2）を作る。
5. **methods。** 読む元を順に、`branchContracts.methods` のメンバーを順に見る。同じ名前が 2 度目に出たら捨てる（最初が勝つ。02 の 4.3 と同じ）。`index` は採った順の番号。`branches` の要素ごとに `VSpecRow` を作る: `note` のキーがあれば `isNote = true`。`notes` は `vText(その読む元の VSpecFile, notes の JNode)`（02 の 4.2。引けない `{"md": …}` は `（… に … がありません）` の文になる）。`alsoStatuses` はオブジェクトで、キー `api.<op>` → 文字列の配列。
6. **excluded。** メソッドの `excludedOutcomes` のメンバー `api.<op>` → メンバー `<status>` → `{by, reason, platforms}`。`by` の値は `unit`・`unreachable`・`unexpressible`。
7. **unreached。** 読む元ごとの `branchContracts.unreachedOps` のメンバー `api.<op>` → `{reason, platforms}`。
8. **conditions。** `branchContracts.conditions` のメンバー（同じ名前は最初が勝つ）。
9. **units。** `unitContracts` はオブジェクトか配列（オブジェクトは 1 要素の配列として扱う。既存の `JNode.arr` はオブジェクトに空を返すので、`k == .obj` を自分で見る）。`(target, name)` が同じものは最初が勝つ。`intent` は `notes` と同じ解決。
10. **endpoints。** `dataFlow.repositories[]`・`dataFlow.useCases[]` の `methods[]` のうち、`endpoint` が `^([A-Z]+)\s+(\S+)$` に合うもの。op の名前は、メソッド名がこの spec の中で 1 つならその名前、2 つ以上の持ち主にあれば `<持ち主>.<メソッド名>`（ツールチェーンと同じ: `jsonui-cli: test_tools/jsonui_test_cli/branch_tests.py:496`）。
11. **名前。** `vmMethods` = `dataFlow.viewModel.methods[]` の名前（文字列の要素はそのまま、オブジェクトは `name`）と `branchContracts.methods` のキーの和。`classes` = `useCases[].name`・`repositories[].name`・`unitContracts[].target`。

### 7.4 正準形と表示形

#### 7.4.1 `canon(_ n: JNode?) -> String`（比べるための形）

- nil と `null` は `"null"`。
- 文字列は、JSON の文字列として最小のエスケープ（`"`・`\`・制御文字だけ）で、引用符付き。
- 数と真偽は、元の字面（`JNode.s`）。
- 配列は `[` 要素を `,` でつなぐ `]`。順序は保つ。
- オブジェクトは、キーを Unicode の符号位置の順に並べ、`{"キー":値,…}`。空白は入れない。

`canon(when)` はキーの順に依らない。値の順（配列）には依る。

#### 7.4.2 表示形（03 の `vKVLine`）

条件・期待結果・`baseline` を画面に出すときは、03 の 6.3 の `vKVLine` を使う（00 の 8 節 I17。この章は独自の並べ方を持たない）。

- `vPairsOf(_ n: JNode?) -> String`: `n` がメンバーを 1 つ以上持つオブジェクトなら、メンバーを **spec に書いてある順**に `[(キー, 値の JNode)]` にして `vKVLine` に渡す。nil、`null`、メンバーの無いオブジェクトは `—`（03 の `vKV` の「1 組も無ければ」と同じ字）。オブジェクトでない値は `canon(n)`。
- `vKVLine` の形: `キー = 値` を `, ` でつなぐ。文字列は `"…"` で囲む（空文字列が `""` と見え、文字列の `"true"` と真偽の `true` を取り違えない）。60 文字を超える文字列は 59 文字 ＋ `…`、1 行が 120 文字を超えたら 119 文字 ＋ `…`。値の書き方の細部は 03 の 6.3 が正。

例: `{"api.createUser": "error_409"}` → `api.createUser = "error_409"`。`{"data.emailError": "", "api": "none"}` → `data.emailError = "", api = "none"`。`{"state.submitting": true}` → `state.submitting = true`。

人が書いた文（`notes`）があれば、カードの注記の先頭に「」で添える（7.10 節 H0）。無い行に文は作らない。

### 7.5 構造の差分

`diffSpec(before: VSpecSnap, after: VSpecSnap, config: [String]?) -> VSpecDiff`（`config` は `app.platformNames`）。

```swift
struct VRowChange {
    enum Kind { case added, removed, changed, platformsNarrowed, platformsWidened }
    let kind: Kind
    let method: String
    let before: VSpecRow?, after: VSpecRow?
    let platforms: [String]          // この変わり方が当てはまるプラットフォーム
    let thenChanged: Bool, baselineChanged: Bool
    let alsoAdded: [(op: String, statuses: [String])], alsoRemoved: [(op: String, statuses: [String])]
    let occurrence: Int              // 同じ (method, when) の中で何番目か（0 始まり）
    var pairedExcl: [VSpecExcl] = [] // この行の削除と組になった除外（7.5.4）
    var pairedNote: VSpecRow?        // この行の削除と組になった note の行
}
struct VNoPlatformRow {              // このアプリにないプラットフォームだけを指す行（7.5.1）
    let row: VSpecRow
    let occurrence: Int
    var formerly: VSpecRow?          // 前のツリーで同じ (method, when) の、アプリのプラットフォームを持っていた行（7.5.1 の 3）
}
struct VSpecDiff {
    var rows: [VRowChange] = []
    var moved = 0                                   // 位置だけ変わった行の数（項目にしない）
    var methodsRemoved: [VSpecMethod] = []          // 契約ごと消えたメソッド
    var methodBaseline: [(method: String, before: String, after: String, rows: Int)] = []
    var exclAdded: [VSpecExcl] = [], exclRemoved: [VSpecExcl] = []
    var exclChanged: [(before: VSpecExcl, after: VSpecExcl)] = []
    var unreachedAdded: [VSpecUnreached] = [], unreachedRemoved: [VSpecUnreached] = []
    var notesAdded: [VSpecRow] = []                 // 足された note の行（組にならなかったもの）
    var noPlatform: [VNoPlatformRow] = []           // 新しく現れた「このアプリにないプラットフォーム向け」の行
    var conditions: [(name: String, before: String, after: String)] = []
    var unitAdded: [(VSpecUnit, [String])] = [], unitRemoved: [(VSpecUnit, [String])] = []   // ケースと、当てはまるプラットフォーム
    var unitIntent: [(before: VSpecUnit, after: VSpecUnit)] = []
    var screenPlatformsDropped: [String] = [], screenPlatformsAdded: [String] = []
    var rulesAdded: [Int] = [], rulesWidened: [(Int, [String])] = []   // after.rules の添字
    var specAdded = false, specRemoved = false
    var newMethods: Set<String> = [], newClasses: Set<String> = []     // after にだけある名前
}
```

#### 7.5.1 プラットフォーム

- 画面の有効なプラットフォーム `P(X)`（X は前か後）= `vEffective(config: app.platformNames, metadata: X.platforms)`（02 の 4.4。モデルの `VScreen.platforms` と同じ関数で決める）。
- `screenPlatformsDropped = P(前) − P(後)`、`screenPlatformsAdded = P(後) − P(前)`。前と後の spec が両方あるときだけ計算する（`specAdded`・`specRemoved` のときは両方とも空。新しい spec が `metadata.platforms` を絞っていても、「検証されなくなる」ものは無い）。**行の突き合わせは共通部分 `Pc = P(前) ∩ P(後)` の上だけで行う**（画面ごと外したプラットフォームを、行の数だけ項目にしないため）。
- 行の有効なプラットフォーム `E(r)` = `Pc` ∩（`r.platforms` が空でない配列ならそれ、そうでなければ `Pc`）。
- **このアプリにないプラットフォーム向けの行**（00 の 8 節 Q18、02 の 6.4 の 3）: `r.platforms` が空でない配列で、`r.platforms ∩ P(X)` が空の行。02 のモデルはこの行を検証対象外（理由「対象のプラットフォームがない」）にする。7.5.2 の表 `L` には入らない（`E(r)` が空）ので、別に扱う:
  1. 後のツリーのこの行ごとに、キー `(method, canon(when), canon(platforms))` を作る。前のツリーにも同じキーのこの種類の行があれば（出てくる順で 1 対 1）、何もしない。
  2. 残った行を `noPlatform` に入れる（`occurrence` は後のツリーで、同じ `(method, canon(when))` の中で何番目か）。
  3. 7.5.2 の手順 4 の後で、`kind == .removed` か `.platformsNarrowed` の変化のうち、`noPlatform` の行と同じ `(method, canon(when))` の最初のものを、その行の `formerly` に入れ、`rows` から外す（プラットフォームをアプリに無いものだけに書き換えた、という 1 つの意図を 1 つの項目にする）。
  4. 前のツリーにだけあるこの種類の行（消した）は、項目にしない（もともと検証の対象ではない）。

#### 7.5.2 行の同一性

分岐の行には安定した id が無い。位置 n は、行を 1 つ足すだけでずれる。そこで同一性を次で定める。

> **同一性のキー = メソッド名 + `canon(when)` + プラットフォーム（1 つずつ）。** 同じキーの行が複数あるときは、出てくる順で対応させる。

プラットフォームを 1 つずつキーに入れるのは、同じ条件でプラットフォームごとに期待結果が違う行（`platforms` で分けた行）が普通にあるからである。行を「プラットフォームごとの行」に開いてから突き合わせる。

メソッド M（前か後のどちらかにある名前）ごとに:

1. 前と後のそれぞれで、note でない行を順に見て、`E(r)` の各プラットフォーム p について、表 `L[X][(canon(r.when), p)]` の末尾に r を足す。
2. キー `(w, p)` ごとに（`w` の辞書順、p は `ios`・`android`・`web` の順）、前の列 B と後の列 A を突き合わせる。
   1. **中身が同じものを先に。** B を順に見て、A のまだ相手の無い行のうち、`full` が等しい最初のものと組にする。`full(r) = canon(r.then) + "\u{1f}" + canon(effBaseline(r)) + "\u{1f}" + canonAlso(r)`。`effBaseline(r)` は、メソッドの `baseline` に行の `baseline` を上書きしたオブジェクト。`canonAlso(r)` は `also` を op の辞書順、ステータスの昇順に並べた `canon`。
   2. **残りを順に。** B の残りと A の残りを、出てくる順に 1 対 1 で組にする。
   3. B に残ったものは「p で削除」、A に残ったものは「p で追加」。
3. 組 `(b, a)` ごとに、組になったプラットフォームを集める。b だけ・a だけのものも、プラットフォームを集める。
4. `VRowChange` を作る。
   - 組 `(b, a)`、プラットフォーム Q: `thenChanged = canon(b.then) != canon(a.then)`、`baselineChanged = canon(effBaseline(b)) != canon(effBaseline(a))`、`alsoAdded`・`alsoRemoved` は op ごとのステータスの集合の差。4 つとも変化が無ければ、項目にしない（`b.n != a.n` なら `moved += 1`）。どれかあれば `kind = .changed`、`platforms = Q`。
   - b だけ、プラットフォーム D: `D == E(b)` なら `kind = .removed`。`D` が `E(b)` の真部分集合なら `kind = .platformsNarrowed`（`platforms = D` = 外れたプラットフォーム）。
   - a だけ、プラットフォーム G: `G == E(a)` なら `kind = .added`。真部分集合なら `kind = .platformsWidened`（`platforms = G`）。
5. `occurrence` は、同じ `(M, canon(when))` を持つ行のうち、そのツリーの中で何番目か（b があれば前のツリー、無ければ後のツリーで数える）。

これで次のようになる。

| 起きたこと | 結果 |
|---|---|
| 行を別の位置へ動かした・並べ替えた | キーは変わらないので組になる。中身が同じなら項目なし（`moved` に数える）。記録のキー（n）は変わるので、状態は 02 のモデルが後のツリーで判定し直す |
| 同じ `when`・同じ `platforms` の行が 2 つあり、順序を入れ替えた | 手順 2.1 が中身の同じもの同士を先に組にするので、項目なし |
| 行を複製した（同じキーが 1 つ増えた） | 手順 2.1・2.2 で既存の分が組になり、増えた 1 つが「追加」 |
| `then` だけ変えた | 組になり、`thenChanged` |
| `when` を変えた | キーが変わるので「削除」と「追加」。7.10 節 H1 の注記が互いを指す |
| `platforms` を `["ios","android","web"]` から `["web"]` に絞った | `web` では組になり変化なし。`ios`・`android` では b だけ → `platformsNarrowed` |
| 全プラットフォームの行を、`web` 用（期待結果を変更）とそれ以外用に分けた | `web` では b と新しい行が組になり `thenChanged`（`platforms = [web]`）。ほかでは b ともう 1 つの行が組になり変化なし |
| `alsoStatuses` にステータスを足した・外した | 組の `alsoAdded`・`alsoRemoved` |
| メソッドの契約を丸ごと消した | `methodsRemoved`（行ごとの「削除」は作らない） |
| メソッドの契約を丸ごと足した | 行ごとに「追加」、`newMethods` に名前 |

#### 7.5.3 行以外

- **メソッドの `baseline`**: `canon` が違い、かつそのメソッドに組になった行が 1 つ以上あれば `methodBaseline` に足す。このとき、そのメソッドの行の `baselineChanged` は、行自身の `baseline` の `canon` が違うときだけ真にする（メソッドの変更を行の数だけ繰り返さない）。
- **`excludedOutcomes`**: キーは `(method, op, status)`。プラットフォームは行と同じく `Pc` の上で 1 つずつ見る。後にだけある → `exclAdded`、前にだけ → `exclRemoved`、両方にあり `by` か `reason` か当てはまるプラットフォームが違う → `exclChanged`。
- **`unreachedOps`**: キーは `op`。同じ扱い。
- **note の行**: キーは `(method, noteText)`、同じものは順に対応。後にだけあるもの → `notesAdded`。前にだけあるものは項目にしない。
- **`conditions`**: キーは名前。`witness` が違うもの。
- **`unitContracts`**: キーは `(target, name, プラットフォーム)`。後にだけ → `unitAdded`、前にだけ → `unitRemoved`、両方にあり `intent` が違う → `unitIntent`。
- **`apiOutcomeRules`**（`_app`）: キーは `id`。後にだけある → `rulesAdded`。両方にあり `statuses` が増えた → `rulesWidened`（増えたステータス）。
- **spec ごと**: 前に無く後にある → `specAdded`。前にあり後に無い → `specRemoved`（このとき行ごとの差分は作らない）。
- **contracts baseline**（役割 `baseline` のファイル。画面ごとの `VSpecDiff` の外で、アプリごとに 1 回）: 前のツリーと後のツリーの `contracts_coverage_baseline.json` を `VTree.read` で読み、`entries` の各要素の `canon` の集合を比べる。後にだけある要素を、その `spec` の値ごとにまとめる（7.8 節 E12）。前に無いファイルは空の集合。後のファイルが JSON として読めないときは、知らせ K5 と同じ形（`rel` と理由）で出し、E12 は作らない。

**項目にしない変更**（差分に入れない。文言の調整で判断し直しを起こさないため）:

- ブロックの `notes`、`seedableState`、`conditions` の `meaning`。
- 除外（`excludedOutcomes`）と `unreachedOps` の `reason` だけの変更（`exclChanged` には入るが、7.8 節 E5 は `by` かプラットフォームが変わったときだけ項目にする）。
- app contracts spec の `harnessConditions`（`values`・`default`）。ハーネスの条件の値は、生成されるテストの前提を変えるが、どの行の期待結果も変えない。変わった結果は生成テストと記録の側に現れる（生成テストが変われば 7.11 節 C3、記録が古くなれば未計測）。
- そのほかの人が書いた文（`description`、`metadata.displayName` など）。行の `notes` は項目を作らないが、行が別の理由で項目になったときは、その注記に出し（H0）、キーの `content` に入る（7.12 節）。

#### 7.5.4 削除と除外の組

行を消して `excludedOutcomes` を足す、という 1 つの意図を 1 つの項目にするための後処理。メソッドごとに、`kind == .removed` の行の列 R と、`exclAdded` のうちそのメソッドのものの列 X で行う。

1. R の行 r ごとに、`r.when` のキーのうち `api.` で始まるものを op とする（複数あれば spec の順で最初のもの。無ければこの行は組にしない）。op の比べ方は、文字列が同じか、`.` で分けた最後の成分が同じ。
2. X のうち op が合うものを候補 C とする。
3. r のシナリオ名（`r.when` のそのキーの値）が `(?:^|_)([1-5][0-9]{2})$` に合えば、そのステータス s について、C の中の `status == s`（または `s` の先頭 1 桁 + `XX`）のものを r と組にする。
4. 3 の正規表現が**当たらなかった**（シナリオの名前がステータスを名指していない）行について、C がちょうど 1 つで、その op を名指す R の行もちょうど 1 つなら、組にする。3 の正規表現がステータスを取り出せたのに、そのステータスの除外が無いときは、組にしない（`error_500` の行を消して 503 の除外を足した変更で、500 の行に 503 の除外理由が付き、503 の除外の項目が消えてしまう）。
5. 組になった除外は `exclAdded` から外し、`r.pairedExcl` に入れる。
6. `notesAdded` の行 t と R の行 r が、同じメソッドで、`t.n == r.n`（前のツリーでの位置と後のツリーでの位置が同じ）なら組にする（`r.pairedNote = t`、`notesAdded` から外す）。5 で組になった r は対象外。

### 7.6 コードのファイルを部品に対応させる

役割 `implementation` のファイル f ごとに、どの画面のどの部品が変わったかを決める。結果は `VReviewScreen.touch`（`VPart.id` → `VTouch`）、`VReview.unmapped`、`VReview.skipped`。

記録を読むときの約束: 記録は `VStore.run`・`VStore.mutation`（02 の 1.2）で読み、中のパス（`inputs.files[].path`・`extents[].path`・`unexecuted.branches[].path`・`mutants[].path`）は `vRecordRel(path, app:)`（7.6.1 節）でプロジェクトからの相対パスに直してから比べる。直せないもの（プロジェクトの外）は使わない。記録が最新かどうかは、その画面のモデルの `records[q].run`（`mutation`）が `.fresh` かで決める。

1. **変わった行。** 後の側の行の範囲の列 `ranges(f)`: 状態 `A` はファイル全体（1…行数）。`M` は G13（未コミットの変更は G20。どちらも 200 ファイルずつまとめて呼ぶ）。`D` は空。
2. **候補の画面。** 次の和集合。
   1. `p.screen(for: f)` が返す画面。
   2. すでに触れた画面のうち、後の spec の `classes` に、f の名前（拡張子なし）と同じ名前があるもの。
   3. すでに触れた画面のうち、f のプラットフォームの実行の記録（最新かどうかは問わない）の `inputs.files` に、直した path が f で `role == "implementation"` の要素があるもの。
   4. 1〜3 が空のとき、記録の逆引き表（7.6.1 節）で f を使っている画面。8 画面以下なら、その画面を触れた画面に足して候補にする。
3. 候補のうち、後の spec を読めない画面（`unreadable != nil`）とモデルを組み立てられなかった画面（`model == nil`）は外す。
   - 候補がはじめから 1 つも無ければ、f を `unmapped` に入れて終わる（7.8 節 N4 が拾う）。
   - 候補はあったが全部外れたら、f は項目にしない。外れた画面ごとに `skipped[screenKey] += 1`（知らせ K5・K2 に「この画面の実装ファイル {n} 件は判定していない」と出る）。spec を読めないことは `blockers` に入っているので、判定しなかったファイルを残したまま先へは進めない。
4. 残った候補の画面 s ごとに、**持ち主の範囲**を得る。
   1. s の f のプラットフォーム q の実行の記録が最新なら、`VStore.run(p, app:, screen: s, platform: q)` の `extents` のうち、直した path が f のもの: `(owner.kind, owner.name, startLine, endLine)`。
   2. そうでなければ、後のツリーの f を読み、名前から範囲を探す（7.6.2 節）。探す名前: f の名前が `pascal(s) + "ViewModel"` で始まるなら s の `vmMethods`（種類 method）。それに加えて、s の `classes` と、s の記録（古くても）の `extents` のうち `owner.kind != "method"` の名前（種類 helper）。
5. 範囲が `ranges(f)` のどれかと交わる持ち主ごとに:
   - その名前の `VPart` がモデルにあれば（メソッドは `kind == .method` と `name`、クラスは `name` で引く）、その部品の `touch.code` に f のプラットフォームを足す。
   - 部品が無く、持ち主が記録の `extents` の `owner.kind != "method"` なら、`orphanHelpers[名前].code` に足す（02 のモデルは最新の記録のものしか部品にしないので、記録が古いときもヘルパークラスを 7.8 節 N1 が拾えるようにする）。
   - 状態 `A` のファイルで、クラスの範囲がファイル全体のときは `isNew = true`。
   - 状態 `D` のファイルは、名前（拡張子なし）と同じ `name` の部品に `touch.code` を足す。
6. ViewModel のファイルで、どの持ち主の範囲にも入らない `ranges(f)` の行があれば、その画面の `outside[q] += その行数`（7.8 節 N3 が使う）。
7. 残った候補の画面のどれでも 5 と 6 のどちらにも当たらなかった f（部品の無いクラスのファイルなど）は、`unmapped` に入れる（7.8 節 N4 が拾う）。

#### 7.6.1 記録のパスと、記録の逆引き表

**パスの直し方** `vRecordRel(_ path: String, app: JApp) -> String?`: 記録のパスは、その記録を書いたリポジトリのルート（01 の R。アプリを含む git のリポジトリの一番上）からの相対パスで、`../` で始まることがある（サブモジュールの外にある spec。00 の 8.2）。アプリのリポジトリの接頭辞 `pre` = `Project.submodules` のうち `app.dir` が `s + "/"` で始まる最も長い `s` に `"/"` を付けたもの（無ければ `""`）。`normalizedRel(pre + path)`（`Sources/Model.swift:385`。`..` を畳む）を返し、プロジェクトの一番上より上に出るものは nil。02 の `VStore.rel(of:located:)` は実パスで同じことをするが `VStore.queue` の上でしか呼べないので、この章は文字の上だけで直す（プロジェクトの中のパスについては同じ結果になる）。

**記録の逆引き表**（7.1 節の手順 7 で作る）: 調べる実装ファイルの集合 `want` は、7.6 節の手順 2 の 1〜3 で候補が無かったファイル。7.6 節の手順 7 で `unmapped` に入ったファイルのうち `want` に無かったものは、7.6 節が終わった後にもう 1 回、そのファイルだけを `want` にして同じ手順で足す（N4 の細則が使う）。`want` が空なら何もしない。空でなければ、`want` のファイルが属するアプリごとに:

1. `VStore.recordFiles(p, app:)` のうち `*.run.json` を名前の順に 600 個まで。
2. 各ファイルを読み、`want` の各ファイルについて、直す前の形のバイト列（`"` + f から `pre` を外したもの + `"`）を `memmem` で探す。`f` に ASCII でない文字があるときは（記録の書き手が `\uXXXX` で書くことがあるので）この絞り込みをせず、全部のファイルを手順 3 へ回す。
3. 当たったファイルを `JSONSerialization` で読み、`inputs.files` の要素のうち `vRecordRel(path)` が `want` にあるものについて、`index[rel] += (screen: 最上位の screen, platform: 最上位の platform, sha256: 要素の sha256)`。
4. 2 回の合計で 300 ms を超えたら打ち切り、`scanIncomplete = true`（知らせ K3 に「記録の探索を途中で打ち切った。」）。

逆引き表は 7.6 節の手順 2 の 4 と、7.8 節 N4 の細則が使う。

#### 7.6.2 名前から範囲を探す

記録が無い・古いときの代わり。構文解析はしない。既存の `crumbCode`（`Sources/Merge.swift:251`）と同じ飛ばし方（行コメント、ブロックコメント、文字列: `"`、Swift 以外の `'`、TypeScript の `` ` ``）で波括弧を数える。

`vDeclExtent(_ bytes: [UInt8], lang: Lang, name: String) -> (start: Int, end: Int)?`（行は 1 始まり）:

1. 宣言の行を探す。最初に合った行を採る。名前は正規表現としてエスケープする。
   - Swift: `\bfunc\s+NAME\s*[(<]`
   - Kotlin: `\bfun\s+(?:<[^>]*>\s*)?NAME\s*[(<]`
   - TypeScript: `^\s*(?:(?:public|private|protected|static|async|override)\s+)*NAME\s*[(<]`、無ければ `^\s*(?:(?:public|private|protected|static|readonly|override)\s+)*NAME\s*=\s*(?:async\s*)?(?:\([^)]*\)|[A-Za-z_$][\w$]*)\s*=>`、無ければ `\bfunction\s+NAME\s*[(<]`（既存の `bindingHits` の先頭 3 つ、`Sources/Model.swift:1045-1047` と同じ）
2. 宣言の行の先頭からファイルの終わりの方へ読み進め、丸括弧の深さが 0 の所で最初の `{` を探す（引数の既定値の中のクロージャの `{` を採らないため、丸括弧を数える）。40 行以内に無ければ nil。
3. Kotlin で、丸括弧の深さが 0 の所に `{` より先に `=` があれば、式の本体。終わりは、宣言の行より字下げが深い行が続く間の最後の行（空行は飛ばす）。
4. その `{` から、深さ 1 として波括弧を数え、0 に戻った行が終わり。ファイルの終わりまで戻らなければ nil。

`vClassExtent(_:lang:name:)`: 宣言の正規表現が `\b(?:class|struct|enum|object|actor|interface)\s+NAME\b` であるほかは同じ。見つからず、ファイルの名前（拡張子なし）が `NAME` と同じなら、ファイル全体。

メソッド名が関数の名前でない実装（イベントのコールバックを変数に入れる形）は見つからない。そのときの行は手順 6 の「どの持ち主にも入らない行」になり、N3 が「メソッドの外」として拾う。黙って落とすことはない。

### 7.7 影響がある部品

触れた画面 s の部品 P（`VReviewScreen.model.parts`）が**影響がある**のは、次のどれかのとき。そのとき `touch[P.id]` を作る（無ければ）。

| 条件 | 立てるもの |
|---|---|
| 差分の行・除外・`methodBaseline`・`methodsRemoved`・`noPlatform` に、P の `name` と同じメソッドのものがある（`kind == .method`） | `spec = true` |
| `unitAdded`・`unitRemoved`・`unitIntent` に、P の `name` と同じ target のものがある（`helper`・`useCase`・`repository`・`appWide`） | `spec = true` |
| 行の `when`・`then` のキー `api.<op>`、除外、`unreachedAdded` の op のエンドポイントが P の `name`（`VERB /path`）と同じ（`api`） | `spec = true` |
| 役割 `layout`・`screenTest` のファイルがこの画面のもの（`screen`） | `spec = true` |
| 役割 `unitTest` のファイルの名前の先頭が P の `name`（`helper`・`useCase`・`repository`・`appWide`） | `code` にそのプラットフォーム |
| 7.6 節で `touch.code` が立った | — |
| P の `name` が `newMethods`・`newClasses` にある、または `specAdded` | `isNew = true` |

タグ（03 の 4.6 の `addTag`）: `isNew` →「新規」、それ以外の影響がある部品 →「変更」。

### 7.8 項目を作る規則

項目は、触れた画面ごとに次の規則で作る。**1 つの行（組）からは、項目を 1 つだけ**作る。行が複数の規則に当てはまるときは、表の上のものが勝つ。「行の状態」は、後のツリーのモデルの `VRow`（`method`・`branch`・`also` が同じもの。`also` の写しは、行と写しの中でいちばん悪い状態）の `state`。状態は 02 の 6.3・6.4 で決まっていて、この章は判定し直さない。状態の悪い順は `broken` > `ineffective` > `unmeasured` > `verified`。

行に結び付く項目:

| 規則 | 条件 | 種類 |
|---|---|---|
| B1 | 後に行があり（差分の `added`・`changed`・`platformsWidened`、または影響がある部品の変わっていない行）、状態が `broken` | テストなし・失敗 |
| E1 | 差分の `removed`（`pairedExcl`・`pairedNote` の有無で文が変わる） | 検証対象からの除外 |
| E2 | 差分の `platformsNarrowed` | 検証対象からの除外 |
| E14 | `noPlatform` の行（このアプリにないプラットフォーム向けの行が新しく現れた。`formerly` があれば、アプリのプラットフォームから書き換えた） | 検証対象からの除外 |
| X1 | 差分の `changed` で `thenChanged` か `baselineChanged` | 期待結果の変更 |
| E3 | 差分の `changed` で、X1 ではなく `alsoRemoved` が空でない | 検証対象からの除外 |
| A1 | 差分の `changed` で、X1 でも E3 でもなく `alsoAdded` が空でない | 分岐の追加 |
| W1 | 影響がある部品の、差分に現れない行で、状態が `ineffective` | テストが効いていない（既存） |
| A2 | 差分の `added`・`platformsWidened` | 分岐の追加 |

行に結び付かない項目:

| 規則 | 条件 | 種類 |
|---|---|---|
| B2 | 影響がある `api` の部品で、モデルの行（`kind == .response`）のうち状態が `broken` のもの（02 の 6.7: 記録の `responses` が最新で `uncovered`）がある。操作（部品）ごとに 1 つ | テストなし・失敗 |
| B3 | 影響がある `helper`・`useCase`・`repository`・`appWide` の部品の単体テストのケースで、状態が `broken`。ケースごとに 1 つ | テストなし・失敗 |
| E4 | `exclAdded`（組にならなかったもの）。1 件ごと | 検証対象からの除外 |
| E5 | `exclChanged` で、`by` が変わった、または当てはまるプラットフォームが増えた。1 件ごと | 検証対象からの除外 |
| E6 | `unreachedAdded`。1 件ごと | 検証対象からの除外 |
| E7 | `notesAdded`。1 件ごと | 検証対象からの除外 |
| E8 | `methodsRemoved`。メソッドごと | 検証対象からの除外 |
| E9 | `specRemoved`。画面ごと | 検証対象からの除外 |
| E10 | `unitRemoved`。ケースごと | 検証対象からの除外 |
| E11 | `screenPlatformsDropped` が空でない。画面ごと | 検証対象からの除外 |
| E12 | 役割 `baseline` のファイルで、後にだけあるエントリ（エントリの `canon` の集合の差）。`spec` の値ごとに 1 つ | 検証対象からの除外 |
| E13 | `rulesAdded`・`rulesWidened`。規則ごと | 検証対象からの除外 |
| N1 | 後の spec の `unitContracts` に target が無いヘルパークラスで、影響がある `helper` の部品、または `orphanHelpers` の名前。名前ごとに 1 つ | 検証なしの実装 |
| N2 | 影響がある `method` の部品、または `unitContracts` のある `helper`・`useCase`・`repository`・`appWide` の部品で、記録が最新のプラットフォームの `unexecuted.branches` に、`owner.name` がその名前で `suppressed == null` のものがある（8.5.1 節で「検証対象外の処理」に分けたものは除く）。部品ごとに 1 つ | 検証なしの実装 |
| N3 | `touch.code` が空でない部品（N1 に当たるものは除く）で、`touch.code` のどれかのプラットフォームの実行の記録が最新でない（`records[q].run != .fresh`）。部品ごとに 1 つ。`outside` が空でない画面は、ViewModel について同じ判定で 1 つ | 検証なしの実装 |
| N4 | `unmapped` のファイルのうち、状態が `A` か `M` のもの。ファイルごと（下の細則）。状態 `D`（削除した実装ファイル）は項目にしない（L9 のファイルの一覧にだけ出る） | 検証なしの実装 |
| X2 | `methodBaseline`。メソッドごと | 期待結果の変更 |
| X3 | `conditions`。条件ごと | 期待結果の変更 |
| X4 | `unitIntent`。ケースごと | 期待結果の変更 |
| A3 | `unitAdded`。ケースごと（そのケースの状態が `broken` なら B3 が勝つ） | 分岐の追加 |
| A4 | `screenPlatformsAdded` が空でない。画面ごと | 分岐の追加 |

細則:

- **`excludedOutcomes` の `by`**（00 の 3.3、00 の 8 節 Q17）: `by` は `unit`・`unreachable`・`unexpressible` のどれか。`by: "unit"` は「別のテストで検証されている」という宣言で、検証対象外ではない。E1（除外と組）・E4・E5 の項目は、`by` によらず種類は「検証対象からの除外」のまま（その分岐テストが検証の対象から外れることには変わりなく、判断するのは人）だが、文を `by` で分ける（7.10 節）。8.5.1 節の「検証対象外の処理」に分けるのは `unreachable`・`unexpressible` の除外だけ。
- **N2 と N3 の関係。** N2 の事実（実行されなかった分岐）は、最新の記録からだけ取る。同じ部品に N2 と N3 の両方が当てはまるとき（あるプラットフォームは最新、別のプラットフォームは最新でない）は、項目は 1 つにし、文を両方並べる（7.10 節）。
- **N2 の数。** 仕様にない分岐はプラットフォームごとに数える（00 の 3.3。同じ分岐でも 3 つのプラットフォームで実行されなければ 3 件）。
- **N4。** `users` = 記録の逆引き表（7.6.1 節）の `index[f]`。
  - 空: 項目を作る（「どのテストの記録にも現れない」）。
  - 空でない: 後のツリーの f の sha256（`after.sha256([f])`。メインのチェックアウトのファイルは `VDiskFiles.sha256` を通り、02 の 2.4 の約束でそれは `VStore.queue` の上でしか呼べないので、`VStore.queue.sync { after.sha256([f]) }` で呼ぶ）と、各記録の f の `sha256` を比べる。全部同じなら項目なし（その版がテストで実行され、記録がある）。1 つでも違えば項目を作る（「変更後の実装で成功した記録がない」）。
- **状態が `unmeasured` の行**は、それだけでは項目にならない。差分に現れた行は、その項目の注記に「未計測」と理由を書く（7.10 節 S）。実装が変わった部品は N3 が項目にする。記録の状態は、ページの上の知らせ（8.9 節）にも出る。
- **影響がある部品の、変わっていない行**のうち、項目になるのは `broken`（B1）と `ineffective`（W1）だけ。
- **未コミットの変更・未プッシュのコミット**でも規則は同じ。未コミットの変更は前 = HEAD、後 = 作業ツリー。

### 7.9 並び順

項目は、比較関数 `vItemLess(_ a: VReviewItem, _ b: VReviewItem) -> Bool` で並べる。次の値を順に比べ、最初に違ったもので決める（小さいものが上）。

1. 種類のリスクの順（`category.rawValue`: テストなし・失敗 0、検証対象からの除外 1、検証なしの実装 2、期待結果の変更 3、テストが効いていない（既存）4、分岐の追加 5）。
2. 状態の順: `broken` 0、`ineffective` 1、`unmeasured` 2、`unspecified` 3、`excluded` 4、`verified` 5、nil 6。
3. `screenOrder`: 触れた画面の並び（`app.dir`、画面 id の辞書順。`_app` はそのアプリの画面の後ろ。画面に属さない項目は `Int.max`）。
4. `partOrder`: メソッドは `VSpecMethod.index`（契約に無いメソッドは 1,000,000）、`helper`・`useCase`・`repository`・`api`・`appWide` はこの順に 2,000,000・3,000,000…、ファイルだけの項目は 9,000,000。同じ値なら `partName`（名前、ファイルは `rel`）の辞書順。
5. `pos`: 行の位置（後のツリーの n、無ければ前のツリーの n。行に結び付かない項目は 0）。
6. `alsoStatus`（`also` のステータス。無ければ空文字）の辞書順。
7. `anchor` の辞書順。

### 7.10 文のテンプレート

`{part}` は部品の題（`VPart.title`、空なら `name`。部品の無いヘルパークラス `orphanHelpers` では、その名前）。`{name}` は `VPart.name`。`{when}`・`{then}`・`{baseline…}` は 7.4.2 節の `vPairsOf`。`{plats}` はプラットフォームの表示名を「・」でつないだもの。`{counts}` はプラットフォームごとの数を「iOS 2・Android 2・Web 2」の形にしたもの（0 のプラットフォームは出さない）。`{…前}`・`{…後}` は前のツリー・後のツリーの値。項目の `idText` は、行・メソッドの項目ではメソッド名、ケースの項目では target、API の項目では `VERB /path`、ファイルの項目では `rel`。

| 規則 | `whereText` | `before` | `after` | `note`（文をこの順につなぐ。H0 だけは、当てはまれば全体の先頭に付く） |
|---|---|---|---|---|
| B1 | `{part} › {when}` | 差分で `thenChanged` なら `{then前}`、ほかは nil | `{then}` | F1。差分の `added` なら「今回追加された分岐。」。`thenChanged` なら「今回、期待結果が変更された。」。H0 |
| B2 | `{part} › レスポンス {statuses}` | nil | `定義されたレスポンス {statuses} に対応する分岐がない` | 「contracts coverage の結果は uncovered（{plats}）。」 |
| B3 | `{part} › {case}` | nil | `{intent}`（空なら「（intent なし）」） | F1 |
| E1（除外と組、`by` が `unit`） | `{part} › {when}` | `{then前}` | `別のテストで検証（excludedOutcomes、by: unit）` | 「除外理由は「{reason}」。」。H0 |
| E1（除外と組、ほか） | `{part} › {when}` | `{then前}` | `検証対象外（excludedOutcomes、by: {by}）` | 「除外理由は「{reason}」。」。G1。H0 |
| E1（note と組） | `{part} › {when}` | `{then前}` | `検証対象外（note だけの行）` | 「「{noteText}」」。H0 |
| E1（組なし） | `{part} › {when}` | `{then前}` | `分岐を削除（excludedOutcomes の宣言なし）` | 「この条件を検証する分岐がなくなった。」。H1。H0 |
| E2 | `{part} › {when}` | `プラットフォーム: {plats前}` | `プラットフォーム: {plats後}（{plats外れた} は検証対象外）` | 「期待結果: {then}。」。H0 |
| E14 | `{part} › {when}` | `formerly` があれば `プラットフォーム: {plats前}`、無ければ nil | `検証対象外（このアプリにないプラットフォーム向け: {r.platforms をそのまま「・」で}）` | 「期待結果: {then}。」。H0 |
| E3 | `{part} › {when}` | `alsoStatuses: {op} {statuses前}`（変わった op が 2 つ以上あれば、op ごとに 1 行。前も後も、変わった op を全部出す。1 つ目だけを出すと、2 つ目の op のステータスが検証から外れたことが、カードのどこにも出ない） | `alsoStatuses: {op} {statuses後}（{statuses外れた} は検証対象外）`（同じく op ごとに 1 行。ステータスが全部外れた op は `alsoStatuses: {op} なし（{statuses外れた} は検証対象外）`） | 「期待結果: {then}。」。`alsoAdded` があれば「追加: {op} {statuses}。」 |
| E4（`by` が `unit`） | `{part} › {op} {status}` | nil | `別のテストで検証（excludedOutcomes、by: unit）` | 「除外理由は「{reason}」。」 |
| E4（ほか） | `{part} › {op} {status}` | nil | `検証対象外（excludedOutcomes、by: {by}）` | 「除外理由は「{reason}」。」。G1 |
| E5 | `{part} › {op} {status}` | `excludedOutcomes、by: {by前}（{plats前}）` | `excludedOutcomes、by: {by後}（{plats後}）` | 「除外理由は「{reason後}」。」 |
| E6 | `{op} › unreachedOps` | nil | `検証対象外（unreachedOps）` | 「理由は「{reason}」。」 |
| E7 | `{part} › 分岐 {n}` | nil | `検証対象外（note だけの行）` | 「「{noteText}」」 |
| E8 | `{part}` | `分岐 {n} 件` | `分岐契約を削除` | 先頭 5 行の `{when}` を「／」でつなぎ、残りがあれば「ほか {k} 件」 |
| E9 | `{画面の題}` | `メソッド {m} 件・分岐 {n} 件・ケース {k} 件` | `画面の spec を削除` | （なし） |
| E10 | `{part} › {case}` | `{intent前}` | `ケースを削除` | （なし） |
| E11 | `{画面の題} › 画面全体` | `プラットフォーム: {plats前}` | `プラットフォーム: {plats後}（{plats外れた} は検証対象外）` | 「metadata.platforms の変更。分岐 {n} 件・ケース {k} 件が {plats外れた} で検証されなくなる。」 |
| E12 | `{spec} › contracts baseline` | nil | `既知の課題として記録（contracts baseline、{n} 件）` | エントリを `{kind} {platform} {method} {op} {status または cause}` の形で先頭 8 件、「／」でつなぎ、残りは「ほか {k} 件」 |
| E13 | `アプリ全体 › apiOutcomeRules {id}` | 広がったときは `ステータス {statuses前}` | `ステータス {statuses後} を共通処理テストで検証（verifiedBy: {cases}）` | 「理由は「{reason}」。」 |
| N1 | `{part}（今回追加されたヘルパークラス）`（`isNew` でなければ `{part}（ヘルパークラス）`） | nil | 最新の記録があり分岐先の数が分かるとき: `専用のテストがない。分岐 {armsTotal} 件のうち {armsUnexecuted} 件は、どのテストでも実行されない`（`armsUnexecuted == 0` なら `専用のテストがない。分岐 {armsTotal} 件は、ほかのテストの範囲内で実行されている`）。最新の記録はあるが分岐先の数が null（カバレッジが取れなかった）: `専用のテストがない。分岐の数は未計測`。最新の記録が無いとき: `専用のテストがない（unitContracts に宣言がない）。分岐の数は未計測` | 分岐先の数が分かる記録が 2 プラットフォーム以上あれば「プラットフォームごと: {iOS a/b・Android a/b・Web a/b}。」（a = 実行されない数、b = 全部）。`after` の数は、プラットフォームの中で `armsUnexecuted` が最大のもの |
| N2 | `{part} › 仕様にない分岐 {counts}` | nil | `どのテストでも実行されない分岐がある（{counts}）` | 先頭 3 件を `{plat} {ファイル名}:{行}（{kind}）` の形で「、」でつなぎ、残りは「ほか {k} 件」。変わった行の外にあるものが m 件あれば「うち {m} 件は今回の変更より前からある。」。N3 にも当たるときは N3 の `after` と注記を文として続ける |
| N3 | `{part}`（ViewModel のメソッドの外は `{Pascal}ViewModel（メソッドの外）`） | nil | `実装が変更されたが、変更後の実装で成功した記録がない（{plats}）` | プラットフォームごとに、そのプラットフォームの記録の状態で「{plat}: 記録がない。」（`missing`）、「{plat}: 記録を読めない。」（`unreadable`）、「{plat}: 入力ファイルのハッシュが記録と違う（{k} ファイル）。」（`stale`。k = `changed` の件数）。最後に「`jsonui-test verify run` を実行すると判定できる。」 |
| N4（記録に現れない） | `{ファイル名}` | nil | 状態 `A`: `今回追加された実装ファイル。どの画面の部品にも対応せず、どのテストの記録にも現れない`。`M`: `変更された実装ファイル。どの画面の部品にも対応せず、どのテストの記録にも現れない` | 探索を打ち切っていれば「記録の探索を途中で打ち切った。」 |
| N4（記録が古い） | `{ファイル名}` | nil | `実装が変更されたが、変更後の実装で成功した記録がない（この実装を実行する {n} 画面のうち {k} 画面）` | 画面 id を先頭 5 つ「、」でつなぎ、残りは「ほか {j} 画面」 |
| X1 | `{part} › {when}` | 変わった部分（下） | 変わった部分（下） | 当てはまるプラットフォームが `E(行)` の一部なら「{plats} だけ。」。K1。S。H0 |
| X2 | `{part} › baseline（全 {n} 分岐の前提）` | `{baseline前}` | `{baseline後}` | K1 |
| X3 | `条件 {name}` | `witness: {前}` | `witness: {後}` | 「この条件を使う分岐 {n} 件。」 |
| X4 | `{part} › {case}` | `{intent前}` | `{intent後}` | S |
| W1 | `{part} › {when}` | nil | `{then}（バグを入れても、テストが {plats} で成功のまま）` | 「ミューテーションテストで {mutantsTried} 件のバグを入れ、この分岐のテストはどれも失敗しなかった。」（複数プラットフォームは最大の数）。その部品の `touch.code` が空なら「この分岐の spec と実装は、今回変更されていない。」、空でなければ「実装は今回変更されている。変更前に検出できていたかは分からない（変更前の記録は持たない）。」。H0 |
| A1 | `{part} › {when}` | `alsoStatuses: {op} {statuses前}`（op ごとに 1 行。E3 と同じ。前にステータスが 1 つも無かった op は `alsoStatuses: {op} なし`） | `alsoStatuses: {op} {statuses後}（{statuses足した} を追加）`（op ごとに 1 行） | 「期待結果: {then}。」。S |
| A2（`added`） | `{part} › {when}` | nil | `{then}` | S。H1。H0 |
| A2（`platformsWidened`） | `{part} › {when}` | `プラットフォーム: {plats前}` | `プラットフォーム: {plats後}（{plats足した} を追加）` | 「期待結果: {then}。」。S |
| A3 | `{part} › {case}` | nil | `{intent}`（空なら「（intent なし）」） | S |
| A4 | `{画面の題} › 画面全体` | `プラットフォーム: {plats前}` | `プラットフォーム: {plats後}（{plats足した} を追加）` | 「分岐 {n} 件・ケース {k} 件が {plats足した} でも検証の対象になる。」 |

E1（除外と組）で `pairedExcl` が 2 つ以上あるときは、最初のものの `by`・`reason` を使い、`after` の末尾に「（ほか {k} 件の除外）」を足す。

X1 の「変わった部分」: `thenChanged` なら `{then前}` と `{then後}`。`then` のキーが 5 つ以上あり、値が違うキーがその一部なら、違うキーだけを `vKVLine` に渡し、最後に「（ほか {k} 項目は同じ）」。`baselineChanged` もあれば、`then` の行の後ろに改行して `baseline: {…}` を並べる。`baselineChanged` だけなら `baseline: {前}` と `baseline: {後}`。`alsoAdded`・`alsoRemoved` もあれば、さらに改行して `alsoStatuses: {op} {statuses}` を並べる。

共通の文:

| 記号 | 条件 | 文 |
|---|---|---|
| F1 | B1・B3 | 状態が `broken` のプラットフォーム p ごとの `results[p].why`（02 の 6.12。例「最新の実行で失敗」「テストのファイルにこの行のテストがない」「生成済みテストのファイルがない」）を、同じ文ごとにまとめて「{why}: {plats}。」。`why` が「最新の実行で失敗」で `results[p].failure` があれば、その最初の行を 200 文字まで「（…）」で文の後ろ（句点の前）に添える（複数のプラットフォームでは最初のもの） |
| G1 | E1（除外と組、`by` が `unit` でない）・E4（同）で、8.5.1 節がこの除外の「検証対象外の処理」を見つけた | 「実装側の {status} の処理は残っている（{プラットフォームごとの行数: 例 Web 4 行}、どのテストでも実行されない）。」 |
| H0 | 行に `notes` がある | 文の**先頭**に「「{notes}」」（改行は空白にし、200 文字を超えたら 199 文字 +「…」） |
| H1 | E1（組なし）で、同じメソッドに `canon(then)` が同じ `added` の行がある。A2（`added`）で、同じメソッドに `canon(then)` が同じ `removed` の行がある | E1:「同じメソッドに、期待結果が同じ分岐の追加がある（{相手の when}）。」。A2:「同じメソッドに、期待結果が同じ分岐の削除がある（{相手の when}）。」 |
| K1 | X1・X2 | 変更ファイルに、この画面の実装（その部品の `touch.code`）と生成テスト（役割 `generatedTest`）があるかで決める。両方:「この変更は spec と同時に、実装（{plats}）と生成テスト（{plats}）も書き換えている。テストを実装に合わせただけの可能性があるため、上の依頼内容と照らす。」。実装だけ:「この変更は spec と実装（{plats}）を書き換えている。」。どちらも無い:「この変更は実装を書き換えていない（spec だけの変更）。」 |
| S | 行（またはケース）の状態 | `verified`:「ミューテーションテストでバグを検出できることを確認済み（{plats}）。内容が意図どおりなら承認する。」。`ineffective`:「テストはあるが、バグを検出できていない（{plats}）。」。`unmeasured`:「未計測: {plat ごとの理由}。検出と最新を判定できない。」（状態が `unmeasured` のプラットフォーム p ごとに「{plat} {results[p].why}」を「、」でつなぐ。理由の文は 02 の 6.12 のもの。例「Web 記録がない」「Web 入力ファイルのハッシュが記録と違う」。検出が `not_applicable`・`unknown` の理由は 00 の 8 節 I5 の「適用できるミューテーションがない」「未実行」） |

`evidence`（キーに入れない行）: 触れた画面のプラットフォームごとに、`records[q].run` が `fresh` なら「記録: {plat} {MM/dd HH:mm} ハッシュ {hash7}」、`stale` なら同じ形の後ろに「（古い）」、`unreadable` なら「記録: {plat} 読めない」、`missing` なら「記録: {plat} なし」。ミューテーションテストの記録があれば続けて「・ミューテーション {MM/dd HH:mm}」（古ければ「（古い）」、`mutationComplete` が偽なら「（途中まで）」）。「／」でつなぐ。日時は `vDateText`（ローカルの時刻。1.2 節）。`vDateText` はメインスレッドだけから呼ぶので、`evidence` は組み立て（裏のスレッド）では空のままにし、8.1 節の手順 6（メインスレッド）で記録の日時から作って入れる（`evidence` はキーに入れないので、キーは変わらない）。

`related`（下の欄で太枠にする部品）: 行の項目はそのメソッドの部品と、`when`・`then` のキー `api.<op>` のエンドポイントの API の部品。除外の項目はメソッドと API。ケースの項目はその target の部品。N1・N2・N3 はその部品。E11・A4・E9 は画面の部品。E13 は `appWide` の部品。N4・E12 は空。

`specLoc`: 行の項目は後の行（削除は前の行）の `rel`・`line`。除外は除外の宣言の行。ケースはケースの行。N・B2 は nil。

`code`（`b` の行き先）: 行・メソッドの項目は、プラットフォームごとに、そのメソッドの部品の `impl[q]`（最新の記録の範囲）があればその `rel`・`startLine`、無ければ 7.6 節の手順 4 で変更ファイルの中に見つけた範囲の最初の行、どちらも無ければそのプラットフォームは入れない。N2 は実行されなかった分岐の位置。N4 はファイルの 1 行目（`M` は最初に変わった行）。

差分に現れない行（W1、変わっていない行の B1）の `occurrence` は後のツリーで数え（同じ `(method, canon(when))` の中で何番目か）、プラットフォームはその行の `E(r)`。

### 7.11 整合性の確認

計算できるものだけを出す。「依頼内容と一致」は判断であって、データではないので出さない（00 の 4 節 M3）。どれもオレンジの行で、項目の `checks` に、この順で入れる。

| 記号 | 対象 | 条件 | 文 |
|---|---|---|---|
| C1 | E1（除外と組）・E4・E5 で `by == "unreachable"` | 後のツリーの OpenAPI の文書が、その操作にそのステータス（その番号、または先頭 1 桁 + `XX`）を定義している | `矛盾: OpenAPI の {VERB} {path} には {status} が定義されたまま` |
| C2 | E1（組なし）・E8 | 消えた行が名指していた操作の `api` の部品に、モデルの行（`kind == .response`）で状態が `broken` のものがある | `定義されたレスポンス {statuses} に対応する分岐がなくなった（{VERB} {path}）` |
| C3 | X1・X2・A2・A1 | 行の当てはまるプラットフォームのうち、変更ファイルにその画面の生成テスト（`<screen>.branches.test.ts`・`<Pascal>BranchesTest.kt`・`<Pascal>BranchesTest.swift`）が無いものがある | `生成テストが更新されていない（{plats}）` |

C1 の調べ方: `vOpenAPIStatuses(after, p, app, verb, path)`（02 の 6.7。後のツリーで呼ぶ。中の表は `VStore.queue` の上だけで触るものなので、`VStore.queue.sync { … }` で呼ぶ）の結果に、そのステータスがあれば「定義している」。nil（文書が YAML だけ、または操作が見つからない）のときは、モデルの `api` の部品の行（`kind == .response`）に `title == status` のものがあれば「定義している」とみなす（02 の 6.7 の 3 は、文書が読めないとき、記録の `responses` に出るステータスで行を作る。記録は OpenAPI が定義するステータスだけを並べる）。それも無ければ C1 は出さない。

ツールチェーンは、OpenAPI が定義しないステータスの `excludedOutcomes` を宣言の誤りとして拒む（`jsonui-cli: test_tools/jsonui_test_cli/contracts_coverage.py:734-737`）。だから、`by: unreachable` の除外には、正しい spec であるかぎり C1 が付く。「返らないと言うなら OpenAPI を直す、返るなら除外を差し戻す」のどちらかを人に選ばせるのが、この行の役目である。

### 7.12 項目のキー

判断は、項目の中身が変わったら無効にする（00 の 3.4）。中身は、**画面に出した文**と、**切り詰めない正準形**（`content`）の 2 つで定める。画面の文は切り詰めを含む（`vKVLine` の 60 文字・120 文字、H0 の 200 文字、E8 の先頭 5 行、N2 の先頭 3 件、F1 の 200 文字など）ので、文だけでは、切った先だけが変わったときにキーが同じになり、承認が残ってしまう。

```
key = sha256( ["1", category.id, anchor, whereText, idText, before ?? "", after, note, checks を "\u{1e}" でつないだもの, content]
              を "\u{1f}" でつないだ文字列の UTF-8 ) の 16 進の先頭 20 桁
```

`content`（項目ごとに次の値を `"\u{1e}"` でつないだもの。値の作り方は 7.4.1 節の `canon`。文は切らずにそのまま）:

| 項目 | `content` |
|---|---|
| 行（B1・E1・E2・E3・E14・X1・W1・A1・A2） | 前の行と後の行それぞれの `canon(then)`・`canon(effBaseline)`・`canonAlso`・`notes`（無い側は空）、組になった除外の `by`・`reason`・`platforms`、組になった note の `noteText`、各プラットフォームの `results[p].why` と `results[p].failure` |
| 除外（E4・E5） | 前と後の `by`・`reason`・`platforms` |
| E6 | `reason`・`platforms` |
| E7 | `noteText` |
| E8 | 消えた全部の行の `canon(when)`・`canon(then)` |
| E9・E11・A4 | 前と後の `P(X)`、消えた・足したメソッドと行とケースの数 |
| ケース（B3・E10・X4・A3） | 前と後の `intent`、各プラットフォームの `why`・`failure` |
| B2 | `broken` の行のステータスを並べたもの |
| E12 | 足されたエントリの `canon` を並べたもの |
| E13 | 前と後の規則の `canon` |
| X2 | 前と後の `canon(baseline)` |
| X3 | 前と後の `witness` |
| N1 | 各プラットフォームの `armsTotal`・`armsUnexecuted` |
| N2 | 実行されなかった分岐の `id` を並べ替えたもの（プラットフォームを前に付ける） |
| N3 | 各プラットフォームの記録の状態と `changed` |
| N4 | `users` の (画面, プラットフォーム, sha256) を並べ替えたもの、`scanIncomplete` |

- 先頭の `"1"` はキーの作り方の版。この版が最初の版で、これより前の形の `review.json` は無い。
- `evidence`（記録の日時とハッシュ）と判断のラベルは入れない。記録を取り直しただけでは、キーは変わらない。
- 状態が変わると（未計測 → 検証済み、検証済み → テストが効いていない、など）`note` の文が変わるので、キーが変わる。承認したときと違う検証状態になった項目は、判断し直しになる。
- 画面の文が同じでも、`content` が違えばキーは変わる（13.5 節の変種 `edit` で確かめる）。
- テンプレートの文言を変えた版では、その種類の判断は全部無効になる。承認したときに見た文と違う文を「承認済み」と表示しないための、意図した動きである。

`anchor`（同じ文になる別の項目を分ける。位置 n は入れない）:

| 項目 | `anchor` |
|---|---|
| 行（B1・E1・E2・E3・X1・W1・A1・A2） | `row:<screenKey>:<method>:<canon(when)>:<occurrence>:<プラットフォームを "," でつないだもの>` |
| E14 | `noplat:<screenKey>:<method>:<canon(when)>:<occurrence>` |
| 除外（E4・E5） | `excl:<screenKey>:<method>:<op>:<status>` |
| E6 | `unreached:<screenKey>:<op>` |
| E7 | `note:<screenKey>:<method>:<noteText の sha256 の先頭 12 桁>` |
| E8・X2 | `method:<screenKey>:<method>` |
| ケース（B3・E10・X4・A3） | `unit:<screenKey>:<target>:<case>` |
| B2 | `api:<screenKey>:<VERB> <path>` |
| E9・E11・A4 | `screen:<screenKey>` |
| E12 | `baseline:<app.dir>:<spec>` |
| E13 | `rule:<app.dir>:<id>` |
| N1・N2・N3 | `part:<screenKey>:<kind>:<name>` |
| N4 | `file:<rel>` |
| X3 | `cond:<screenKey>:<name>` |

### 7.13 上限

| 対象 | 上限 | 超えたとき |
|---|---|---|
| 変更ファイル | 20,000 | 先頭だけ。知らせ K3。`blockers` に「変更ファイルが 20,000 を超える」 |
| 触れた画面 | 40 | 7.2 節。`blockers` に足す |
| 項目 | 300（並べ替えた後の先頭 300） | `overflow` = 残りの数。`blockers` に「項目が 300 を超える」。リスクの低い側（分岐の追加）から落ちる |
| spec 1 つ | 8 MB | その画面は `unreadable` |
| 1 回の組み立て | 30 秒（手順の合間に経過を見る） | そこでやめ、`blockers` に「時間切れ（<手順の名前>）」。できた所までのページを出す |

`blockers` が空でないページは、下のボタンが `.blocked` になる（8.6 節）。項目を黙って落とした状態で「全部判断した」にしない。`blockers` の並びは起きた順ではなく、次の順に固定する（ボタンには最初の 1 つが出る）: 「変更が見つからない」「spec を読めない: {rel}」「変更ファイルが 20,000 を超える」「触れた画面が 40 を超える」「項目が 300 を超える」「時間切れ（{手順の名前}）」。

### 7.14 `VChange` と `VChangeRef`（タグ）

02 の 7 のプロトコルを、`extension VChange: VChangeRef` として満たす。構成図（03）が変更のタグ（「変更」「新規」）を出すのに使う。

- `id`: `VChange.id`。
- `label`: 5.1 節の題（1 行目）。`VScreen.changeLabel` に入る。
- `files(_ p: Project) -> VFiles`: 7.1 節の手順 2 の `after` と同じツリー（`disk` は `VDiskFiles(p)` をその場で作る。メインスレッドで呼ばれる）。
- `tags(_ s: VScreen) -> (tags: [String: VTag], failure: String?)`（`vChangeTags`。`failure` はタグを調べる git の失敗。02 の 8.4.1 の 9）: 02 の 7 の約束で `VStore.queue` の上で呼ばれ、`VStore.build`・`run`・`mutation`・`recordFiles` を呼んではならない。そこで記録は使わず、その画面 1 つについてその場で作る（組み立て済みの `VReview` は使わない。スレッドをまたいで共有しないため）。
  1. 変更ファイルの一覧（ブランチの変更と未プッシュのコミットは G11、未コミットの変更は G24）を 1 回実行し、7.2 節の役割を付ける。
  2. 前と後のツリーで 7.3 節の `loadSpecSnap`、7.5 節の `diffSpec`。
  3. 7.6 節の手順 1・4・5 を `s` についてだけ行う。範囲は記録ではなく、`s` の部品の `VPart.impl[q]`（`s` を作った時の最新の記録の範囲）を使い、無いものは 7.6.2 節の名前の探し方で探す。
  4. 7.7 節で影響がある部品を決める。
  5. 辞書のキー: 部品は `VPart.id`、行は `VPart.id + "\u{1F}" + VRow.key`。値: `touch.isNew` → `.new`、ほかの影響がある部品 → `.changed`。行は、差分の `added`・`platformsWidened` の行 → `.new`、`changed`・`noPlatform` の行 → `.changed`（`VRow` との対応は `method`・`branch`・`also`）。
- **呼ばれる所**（03 が呼ぶ）:
  - レビューのページで `g` か「構成図での位置を表示」: `openBoard(app:screen:selectPart: f.related.first, change: r.change, changedOnly: true)`（8.7 節）。
  - spec から開いた構成図（00 の 8 節 Q6）: そのチェックアウトの「未コミットの変更」のタグを付ける。03 は `uncommittedChange(p, rel: d.rel) -> VChangeRef?`（`MainController`。03 の 2.10 のフック）を呼び、V3 の中身が `p.uncommittedChange(for:)` の結果を返す。`Project.uncommittedChange(for rel: String) -> VChange?` の中身: `p.changes` のうち `kind == .uncommitted` で、**`checkout.path` の実パスが、開いているプロジェクトのそのリポジトリの場所（`Project.top`。サブモジュールなら `top/<repo>`）の実パスと同じ**で、`repo` が `rel` の属するリポジトリ（7.6.1 節の `pre` の決め方と同じ）のもの。無ければ nil（タグなし）。`checkout.isMain` では決めない: `isMain` は「そのリポジトリのメインのチェックアウト」（G1 の最初のレコード。4.2 節の手順 3）で、どの worktree から見ても同じものを指す。worktree をプロジェクトとして開いたときに付けたいのは、いま開いているその worktree の未コミットの変更のタグである（初版は `isMain` と書いていて、worktree を開くとタグが 1 つも付かなかった）。

## 8. ページ

### 8.1 ページの種類と開き方

レビューのページは、既存の spec の表示と同じ仕組み（`SpecVisual` → `SpecCanvas`）に載せる。ファイルではないページなので、文書は次の形にする（03 の 2.1）。

- `CodeDoc(rel: "")`、`view = .review(id)`（`pageKey == "review|" + p.id + "|" + id`。**プロジェクトの id を入れる**: `VChange.id` はプロジェクトの中でだけ一意で、`w||.` や `u||main` は別のプロジェクトにも同じ値がある。`VReview` は作ったときのプロジェクトの id（`projectId`）を持ち、`reviews` の辞書・判断の保存（9.4 節）・stamp の読み直し（9.3 節）・10.1 節の確かめは、`current` ではなくこの `projectId` で行う。プロジェクトを切り替えた後に残った別のプロジェクトのレビューのタブは、03 の 2.6 の「別のプロジェクトで開いたタブ」と同じ扱い: `a`・`d`・`u`・Enter・`b`・`g`・`e`・⌘ クリック・ページの操作のボタン（押せるかは押した時に `reviewAction` が決める: 始めで `reviewForeign(r)` なら断る。ボタンは押せない色で描くだけで、色は `reviewCanPress`。`selectProject` の後、レビューのタブは全部組み直す（`reviewRelayout`。出ている物だけ出し直す。6j）ので、裏にあったタブも、戻った時に押せない色のまま残らない。`reviewPrimary` は今のプロジェクトの記録やチェックアウトを見ずにレビューだけから決め、ボタンの下の 1 行もレビューのプロジェクトの記録（`actions.status(project: r.projectId, …)`）。`reviewActionChanged` が組み直すのは、出ているレビューのプロジェクトの変化だけ。12 の 2.1、6h・6i）は断る（`refuseForeign()`: 警告音と、状態の帯の知らせ。6i。別のプロジェクトのタブから、今のプロジェクトのファイルや構成図を開かない。キーは 03 の 2.6 の許す操作の一覧で決まる）、一覧での位置の表示はしない、タイマーは飛ばす、`openReview` は使い回さない）、`title = "レビュー " + 題の先頭 24 文字`（切ったら「…」）、`tag = ""`、本文は空の 1 行（`openSpecVisual`、`Sources/SpecApp.swift:19-23` と同じ作り）、`visual` にページ。
- `SpecVisual.rel` は `""`。`SItem.line` は JSON の行ではなく、**ページの上からの通し番号**（1 始まり、項目ごとに 1 ずつ増える）。既存の `select(line:)`・右の列のアウトラインは、この番号でそのまま働く。

`MainController` に足すもの（`Sources/VerifyReview.swift` の `extension MainController`。保存するプロパティは `Sources/App.swift` の本体に置く）:

```swift
var reviews: [String: VReview] = [:]        // 変更の id → 組み立てたレビュー（タブが開いている間だけ持つ。下）
var reviewGen: [String: Int] = [:]          // 変更の id → 世代番号（古い結果を捨てる）
var reviewStale: Set<String> = []           // 作り直しが要る変更
var reviewRestale: Set<String> = []         // 組み立ての途中で古くなった変更（終わった時にもう 1 回組み立てる。章 11 の 5j.6）
let reviewStore: VReviewStore               // 9 節
var reviewOn: VReview? { guard case .review(let id)? = code.current?.view else { return nil }; return reviews[id] }
func openReview(_ id: String, item: String? = nil, record: Bool = true)   // フック。03 の 2.5 が戻る・進むから呼ぶ
func reviewAnchor(_ d: CodeDoc) -> String?  // フック。選んでいる項目: カードなら項目のキー（SItem.key）、ほかは "#" + 通し番号（03 の currentPos が .review の anchor に入れる。13.3 節）
// CodeDoc（Sources/Code.swift）に足すもの:
var reviewChange: VChange?                  // レビューのタブが、最後に組み立てを始めた時の変更（下）
var reviewUnsaved: VUnsaved?                // 作り直しが失敗したタブが持つ、review.json に無い判断と知らせ K7（下）
// VReview の次（Sources/VerifyReviewDiff.swift）に足すもの:
struct VUnsaved { let decisions: [String: VDecisionEntry], unsavedSet: Set<String>, unsavedUndo: Set<String>, notices: [VNotice] }   // init(_ r: VReview): unsavedSet のキーの判断、2 つの集合、種類が stateFile の知らせ
```

`openReview`・`reviewAnchor` を含む 03 の 2.10 の 9 つのフックは、`Sources/VerifyHooks.swift` に 1 回だけ定義する（1.1 節）。手順の本体を `Sources/VerifyReview.swift` の関数に書き、フックからそれを呼んでもよい。同じ名前を `VerifyReview.swift` に定義し直さない。

`reviews` を持つのはタブが開いている間だけである。`openReview` と `docChanged` の最後と、タブを閉じた直後（`CodePane.close` の最後の `tabClosed`。表示中でないタブ・最後のタブを閉じた時も。章 11 の 5j）に、`code.docs` に `.review(id)` のタブが無い id を `reviews`・`reviewStale`・`reviewRestale` から外す（`reviewGen` は残す。組み立ての途中で閉じて開き直した時に、古い結果を捨てるため。章 11 の 5j.6。タブは 8 つまでで、古いものから閉じるので、レビューの数もそれで決まる）。開いているタブの `VReview` は捨てないので、`reviewOn` が nil になってキーが黙って効かなくなることはない。レビューのタブは、最後に組み立てを始めた時の変更を自分で持つ（`CodeDoc.reviewChange`。手順 4 で入れる）。組み立てが失敗して `reviews` に無く、変更が一覧からも消えている時に、そのタブのキーの待ちが終わった後の最初の U4 は、この変更で確かめ直す（10.1 節の「失敗」）。タブを閉じると一緒に無くなる。ディスクには書かない。作り直しが失敗したタブは、`review.json` に無いもの（保存できなかった判断と取り消し、知らせ K7）も持つ（`CodeDoc.reviewUnsaved`。手順 5 の `.failed` で入れ、次にページができた時に手順 6 で使って nil にする）。これもタブを閉じると一緒に無くなり、ディスクには書かない。最後のタブを閉じた時も同じ（その時は `docChanged` が走らないが、`close` の最後の `tabClosed` が `reviewForget` を呼ぶ）。

`openReview(id, item:, record:)`:

1. `record` なら `currentPos()`（03 の 2.5）を `back` に積み、`fwd` を空にする。
2. `pageKey == "review|" + p.id + "|" + id` のタブがあれば、それを `code.show` し、`item` があればそのキー（`SItem.key`）の項目を選ぶ。`reviewStale` に id があるか、`reviews[id]` が無い（失敗のページ。10.1 節）なら手順 4 へ進む。ただし、その id を組み立てている途中（`reviewBusy`）なら、タブを表示するだけで終わる（`item` も選ばない）。どちらでもなければ、ここで終わる。
3. `current.changes` に id が無ければ、`code.showTransient(messageDoc("変更のレビュー", ["この変更は見つかりません（ブランチが消えたか、取り込まれました）。"]))` で終わる。あれば文書を作る。`visual` は「読み込み中」のページ（L1 の題と、`Pal.comment`・`SF.body` の 1 行「読み込み中…」だけ。下の欄は無い）。`code.show(doc)`。
4. `reviewGen[id, default: 0] += 1`。その値を `gen` として持つ。メインスレッドで `VReviewInput`（7.1 節）を作る: `change`（次の順に探す: `current.changes` の同じ id のもの、`reviews[id]` の `change`、そのタブの `CodeDoc.reviewChange`。3 つとも無ければ、何もせずに終わる。見つけた変更は、そのタブの `reviewChange` に入れる）、`disk = VDiskFiles(p)`、`ai = p.ai`、`sessions`（viz のスナップショットの写し）、`author = p.changeAuthors[id]`、`now`。`DispatchQueue.global(qos: .userInitiated)` で `buildReview`。組み立てを頼んだ時刻（メインスレッドの `VStore.now()`）を控える（02 の 8.4.1 の 8）。
5. メインスレッドに戻ったら、世代が合っていてもいなくても、文書がタブに無くても、まずそのタブのキーの待ちを動かす（`.failed` なら n を 1 増やして入れ直し、ほかの結果なら消す。02 の 8.4.1 の 8）。そのうえで、`reviewGen[id] == gen` で、文書がまだタブにあるときだけ続ける。結果で分ける。
   - `.ready(r)`: 手順 6 へ。
   - `.gone`: 前のページ（`reviews[id]`）があれば、それに知らせ K6 と `blockers` の「変更が見つからない」を足して並べ直す（10.1 節の「消えた」）。無ければ文書（タブ）を閉じる。閉じる前にそのタブが表示中だった時だけ、手順 3 と同じ一時の文書を出す（表示中でなければ、閉じるだけ）。
   - `.failed(msg)`: 失敗のページ（L1 の題と、`SF.body`・`Pal.wait` の 1 行 `msg`、その下に `SF.body`・`Pal.comment` の 1 行「しばらくしてから自動で読み直します。」（`VReviewText.failedLater`））にする（10.1 節の「失敗」）。前のページは捨てる。その前に、前のページがあれば、`review.json` に無いもの（`unsavedSet` のキーの判断、`unsavedSet`、`unsavedUndo`、知らせ K7）をタブの `reviewUnsaved` に移す。前のページが無い時（失敗が続いた時）は、タブの `reviewUnsaved` をそのまま残す。失敗のページの「しばらくしてから自動で読み直します。」の行の下に、タブの `reviewUnsaved` が持つ知らせ K7 の文を 1 つ 1 行で出す（`SF.body`、`Pal.fg`）。
   - `.noCommit`（未コミットの変更のチェックアウトに、まだコミットが無い。7.1 節の手順 1）: ページは作らない。前のページ（`reviews[id]`）があっても捨て、タブを閉じる。閉じる前にそのタブが表示中だった時だけ、`code.showTransient(messageDoc("変更のレビュー", ["このチェックアウトにはまだコミットがありません。最初のコミットの後に、変更のページを開けます。"]))` を出す。タブが残らないので、U4 は何も繰り返さない。一覧からもう一度開くと、G5 を 1 回聞いて同じ文を出す。
6. 各項目の `evidence` を 7.10 節の形で作って入れる（`vDateText` はメインスレッドだけ）。`r.decisions = reviewStore.decisions(project: p.id, change: id, keys: r の項目のキーの集合)`（9.3 節。メインスレッドで呼ぶ）。前のページが無く、タブが `reviewUnsaved` を持つ時（失敗の後の作り直し）は、それを前のページの代わりにして、9.3 節の規則で判断を突き合わせ、`unsavedSet`・`unsavedUndo` を引き継ぎ、知らせ K7 を足す（同じ文がすでにあれば足さない。`focus` と `rebuilt` は引き継がない）。どちらの時も、タブの `reviewUnsaved` は nil にする。作り直しなら、前の `reviews[id]` から `focus` を引き継ぎ（同じキーの項目があればその番号、無ければ 0）、`r.rebuilt = (Date(), 前の項目数, 新しい項目数, 前に判断があったキーのうち新しいページに無いものの数)`。`reviews[id] = r`、`reviewStale.remove(id)`、`doc.visual = buildReviewVisual(r)`。表示中なら `code.show(doc)` で入れ替え、選択を戻す（順に: `item`、作り直す前に選んでいた項目の `SItem.key`、最初のカード、最初の項目）。`rebuildNav(keepExpansion: true)`（一覧の右の欄の更新）、`updateStatus()`、`code.updateCrumb()`。シナリオでは `say("REVIEW built <id> items=<n> overflow=<n> in <ms> ms")`（`ms` は手順 4 から手順 5 まで）。

戻る・進むは 03 の 2.5 の `PagePos` で積む。レビューのページの `PagePos` は `PagePos(rel: "", view: .review(id), line: 0, anchor: reviewAnchor(d))` で、戻るときは 03 の `openPage` が `openReview(id, item: anchor, record: false)` を呼ぶ。この章は独自の履歴の形を持たない。

### 8.2 配色

色は 03 の 4.1 の `Pal.v*` を使う（00 の 8 節 I15）。黒い塗り（「期待結果の変更」の札、押したボタン、進み具合の塗り、太枠）は `Pal.fg`、その上の文字は `Pal.bg`。この章は色を足さない（パレットは 03 の 4.1 だけ。00 の 8 節 I15）。この章だけが使う所の色は次の対応にする。

| 使う所 | 色 |
|---|---|
| 下の欄の帯の「呼び出し元のテストで検証」（文字を載せない） | `Pal.vOKSoft`（03 の 4.1 に定義がある） |
| 副のボタンの枠、太枠でない部品の枠、無効なボタンの枠 | `Pal.vBtnLine`（03 の 4.1 に定義がある） |
| 「影響がない部品」の破線の枠 | `Pal.vFadeLine` |
| 進み具合の空の部分、帯の「未計測」（文字を載せない） | `Pal.chromeLine` |
| 無効なボタンの塗り | `Pal.chip`（上の文字は `Pal.vInk2`） |

この章の中での使い分け（03 の色の名前で書く）:

| 使う所 | 色 |
|---|---|
| 検証済みの青、「分岐の追加」の札の塗り、「判断: …」、進み具合の数、「テストが効いていない（既存）」の札の枠と文字 | `Pal.vBlue`。塗りの上の文字は `Pal.vOnBlue` |
| オレンジ（要確認）: 知らせの枠、整合性の確認の丸、「テストなし・失敗」の札の塗り、「検証なしの実装」の札の枠 | `Pal.vOrange`。塗りの上の文字は `Pal.bg`（明 4.5 / 暗 6.6） |
| オレンジの文字、「検証対象からの除外」の札の塗り | `Pal.vOrangeText`。塗りの上の文字は `Pal.bg`（明 5.9 / 暗 7.9） |
| 帯の「検証対象外」、未計測の枠 | `Pal.vGrey` |
| 2 番目の文字（カードの注記、変更前の文、メタ 1、説明の文、副のボタン、無効なボタンの文字） | `Pal.vInk2` |

既存の色で足りるものは既存を使う: ページとカードの地 `Pal.bg`、文字 `Pal.fg`、見出しの小さい字と識別子 `Pal.comment`、カードと箱の枠 `Pal.chromeLine`、選んだカードの枠 `Pal.mMod`、記録の行 `Pal.lineNo`、`+`・`−` の数 `Pal.mAdd`・`Pal.mDel`。

文字は既存の `SF`（`Sources/SpecModel.swift:157`）と `Fonts` だけを使う（03 の 4.2）。カードの題は `SF.h3`（13.5 pt、semibold）。

### 8.3 レイアウト

モックは 1,440 pt の幅で 2 列（項目の列と、右の 380 pt の列）だが、モック自身の折り返しの規則では、幅 1,196 pt 未満で右の列は項目の下へ回る。ビューアのページの幅は、既定のウィンドウ（1,440 pt）で約 912 pt（左の一覧 320、右の列 208 を引いた残り）なので、**1 列**にする（00 の 4 節 M15）。右の列の 3 つの箱は次のように置く。

- 「構成図での位置」→ ページの下の欄（8.4 節）。選んだ項目に付いて回り、スクロールしても見えている。
- 「確認が必要なコード」→ ページの中、カードの列の後ろ（L8）。行を選んで Enter で開けるように、ページの項目にする。
- 「レビュー状況」→ ページの最後（L10）。進み具合の数は下の欄の見出しにも出す。

座標: 左端 `x0 = 28`（既存の `layoutDoc`）。内容の幅 `W = min(max(360, ページの幅 − 52), 980)`。上から順に積む。最初の y は 20。区画ごとの「後ろの間隔」は次の区画までの空き。

区画は `DB` に足す 1 つの種類 `case custom((SpecVisual, CGFloat, CGFloat, CGFloat) -> CGFloat)`（引数は ページ・x0・幅・y、戻り値は次の y）で描く（12 節）。それぞれの関数は、既存の `addText`・`addFill`・`addStroke`・`addRule` と、03 の `addMark`・`addTag` だけを使う。

| 区画 | 中身 | 文字・色 | 大きさ・間隔 |
|---|---|---|---|
| L1 題 | 変更の題（5.1 節の 1 行目） | `SF.title`、`Pal.fg`。折り返す | 後ろ 6 |
| L2 メタ 1 | 左から、間を 18 pt あけて並べる（入らなければ次の行へ、行の間 4）。(1)「作成: {作成者}（{MM/dd HH:mm}）」(2)「コード +{a} −{d} 行（{内訳}）」(3)「spec +{a} −{d} 行」(4)「レビュー項目 {n} 件」 | (1)〜(3) は `SF.body`、`Pal.vInk2`。(4) は `SF.bodyBold`、`Pal.fg` | 後ろ 4 |
| L2 メタ 2 | ブランチの変更:「ブランチ {branch} · {ahead} コミット · ベース: {base.name}（分かれた所 {before の先頭 7 桁}）· 先端 {tip の先頭 7 桁}」。候補が 2 つ以上なら続けて「 · 候補: {name} {n}・{name} {n}」（merge-base の無い候補は「—」）。未プッシュのコミット:「{T} · {ahead} コミット · 上流: {U}（分かれた所 {before の 7 桁}）· 先端 {tip の 7 桁}」。未コミットの変更:「{メインのチェックアウト または checkout.shownKey} · {branch または HEAD（ブランチなし）} · HEAD {7 桁} · {fileCount} ファイル」。作り直した後（`rebuilt` があるとき）は末尾に「 · 更新 {HH:mm:ss}（項目 {前} → {後}、無効になった判断 {lost} 件）」 | `SF.small`、`Pal.comment` | 後ろ 12 |
| L3 知らせ | 1 件 1 箱（下の表） | `SF.body`、`Pal.fg` | 枠 1 pt、角 8、内側 8 × 12。箱の間 6。後ろ 8 |
| L4 依頼内容 | 箱。1 行目: 左に「依頼内容」、右に「{種類の名前}・{セッションの題 24 文字まで}・{MM/dd HH:mm}」（5.4 節。題が無ければその部分を出さない）。2 行目から本文 | 「依頼内容」は `SF.smallBold`、`Pal.comment`。右は `SF.small`、`Pal.comment`。本文は `SF.sub`、`Pal.fg`、書いてあるとおり（Markdown として解釈しない、改行は保つ） | 幅 `min(W, 860)`。枠 1 pt `Pal.chromeLine`、角 10、内側 12 × 16。1 行目と本文の間 6。後ろ 18 |
| L5 見出し | 「レビュー項目」+ 16 pt あけて「リスクの高い順に表示。レビューでは、変更後の仕様が正しいかどうかを判断する。」（幅に入らなければ次の行） | 見出しは `SF.h2`、`Pal.fg`。文は `SF.body`、`Pal.vInk2` | 後ろ 10 |
| L6 カード | 項目ごとに 1 枚（下） | — | カードの間 12。後ろ 12 |
| L7 影響がない部品 | 触れた画面ごとに 1 行（下） | — | 後ろ 22 |
| L8 確認が必要なコード | 見出し、説明、行（8.5 節） | — | 後ろ 22 |
| L9 変更されたファイル | 見出し（畳める。はじめは畳んである）、行（下） | — | 後ろ 22 |
| L10 レビュー状況 | 見出し、進み具合、説明、ボタン（`.reviewOnly` では代わりの 1 行）。ボタンの下の状況の 1 行は V4 が足す（8.6 節） | — | 後ろ 28 |

日時は `vDateText`（ローカルの時刻。1.2 節）で文字にする。

L2 の細則:

- 作成者: 作成セッションが決まっていて題があれば「AI エージェント「{題の先頭 30 文字}」」。決まっていて題が無い、または決まっていないが `isAI` なら「AI エージェント」。どちらでもなければ「不明」（トレーラーの無いコミットは、人の変更とは限らない）。時刻は、ブランチの変更と未プッシュのコミットは先端のコミットの時刻。未コミットの変更は、作成セッションの最後の編集の時刻（`touch.last`。無ければ括弧ごと出さない）。時刻は、組み立てる時（`reviewReady`）にレビューのプロジェクトの `touch.last` を取り、`VReview.authorLast` に持つ（組み直す時に今のプロジェクトを読まない。12 の 2.1、6j）。
- コード: 役割 `implementation`・`unitTest`・`harness` のファイルの numstat の合計。内訳はプラットフォームごと「iOS +a −d・Android +a −d・Web +a −d」（0 のものは出さない。1 つだけなら名前だけ「（Web）」）。合計が 0 なら (2) を出さない。生成テストは数えない。
- spec: 役割 `spec`・`appSpec`・`texts`・`baseline` の合計。0 なら出さない。
- `overflow > 0` のとき (4) は「レビュー項目 300 件（ほか {overflow} 件は表示していない）」。

L3 の知らせ（この順）。枠の色は、K5・K2・K1・K3・K8・K7 が `Pal.vOrange`、K6・K4 が `Pal.chromeLine`。`VNotice.Kind` の名前を括弧に書く（13.3 節の `notices=` はこの名前）。

| 記号 | 条件 | 文 | Enter |
|---|---|---|---|
| K6（`gone`） | 開いているページの変更が、列挙の結果から消えた | 「この変更はもう一覧にない（ブランチが消えたか、取り込まれた）。表示は {HH:mm:ss} の時点のもの。」 | — |
| K5（`unreadableSpec`） | 触れた画面の後の spec を読めない | 「spec を読めない: {rel}（{理由}）。この画面の差分は表示していない。」。`skipped[その画面] > 0` なら続けて「この画面の実装ファイル {n} 件は判定していない。」 | — |
| K2（`records`） | 記録が足りない（8.9 節） | 8.9 節 | — |
| K1（`uncommittedLayer`。1 回のクリックは選ぶだけで、開くのは Enter かダブルクリック。クリックで読もうとしただけで別のレビューへ移らないようにする） | ブランチの変更で、その worktree（`checkout != nil` で `isMain` でない）の状態が空でない | 「この worktree（{checkout.shownKey}）に未コミットの変更が {n} ファイルある。このレビューには含まれない。Enter で「未コミットの変更」を開く。」 | `openReview("w\|<repo>\|<key>")` |
| K4（`untracked`） | 未コミットの変更で、未追跡のファイルがある | 「未追跡のファイル {n} 件は読まない（git ls-files に無い）: {先頭 3 つの名前を「、」で}{残りがあれば「 ほか {k} 件」}」 | — |
| K3（`truncated`） | 7.13 節の上限、7.6.1 節の打ち切り | 当てはまるものを 1 行ずつ:「変更ファイルが多いため、先頭 20,000 件だけを読んだ。」「触れた画面が 40 を超えるため、{n} 画面は表示していない。」「記録の探索を途中で打ち切った。」 | — |
| K8（`otherCode`） | `VReview.otherCode` が空でない（7.2 節） | 「レビュー項目にならないコードのファイル {n} 件（どのアプリのソースにも当たらない）: {先頭 3 つの rel を「、」で}{残りがあれば「 ほか {k} 件」}。変更されたファイルの一覧で確かめる。」 | — |
| K7（`stateFile`） | `review.json` を保存できない（9.5 節） | 9.3・9.4 節の文 | — |

L4 の細則:

- 本文が 600 文字を超えるときは、先頭の部分だけを出す。切る場所は、300〜600 文字の間の最後の改行。無ければ 600 文字目。その下に畳みの行「ほか {残りの文字数} 文字（Space で開く）」（`SF.small`、`Pal.mMod`）を置く。開くと残りを出し、畳みの行は「畳む（Space）」になる。
- 20,000 文字で切った本文（5.4 節）の最後に「… 以下 {chars − 20,000} 文字を省略（全文はトランスクリプトにある）」（`SF.small`、`Pal.comment`）。
- 依頼内容が無いとき（`kind == nil`）は、本文の代わりに「依頼内容は見つからない（{missing}）」（`SF.body`、`Pal.comment`）。1 行目の右は出さない。

L5 の細則: 項目が 0 件のとき、見出しの下に「レビュー項目はない。」（`SF.body`、`Pal.comment`）。触れた画面も `unmapped` も無ければ、続けて「この変更は、JsonUI の画面に関係するファイルを含まない。」。

**L6 カード。** 外形: x0 から幅 W、角 10、地 `Pal.bg`、枠 1 pt `Pal.chromeLine`。内側の余白は上下 14、左右 16（内側の幅 `Wi = W − 32`）。選ぶと既存の箱の選択の枠（2 pt、`Pal.mMod`）が付く。中は上から:

| 行 | 中身 | 文字・色 | 大きさ |
|---|---|---|---|
| A | 左: 種類の札。その右 10 pt から題（`whereText`、折り返す）。右端: 判断があれば「判断: {押したボタンの文言}」 | 題は `SF.h3`、`Pal.fg`。判断は `SF.smallBold`、`Pal.vBlue` | 札の高さ 20。題の幅 = `Wi − 札の幅 − 10 − 判断の幅 − 10` |
| A′ | `idText`（題の左端にそろえる） | `SF.monoSmall`、`Pal.comment` | A との間 2 |
| B | `before` があれば「変更前」+ 本文。次に「変更後」（`before` が無ければ「内容」）+ `after` | 見出しは `SF.smallBold`、`Pal.comment`、幅 44。`before` は `SF.body`、`Pal.vInk2`、取り消し線（1 本、`Pal.comment`）。`after` は `SF.bodyBold`、`Pal.fg` | A′ との間 10。本文は見出しの右 10 pt から、幅 `Wi − 54`。2 つの行の間 4 |
| C | `note`（空なら行ごと無い） | `SF.body`、`Pal.vInk2` | 前との間 10 |
| D | `checks` の 1 行ずつ: 丸（10 × 10、線 2 pt `Pal.vOrange`、中は `Pal.bg`、文字の 1 行目の中央の高さ）+ 18 pt 右から文 | `SF.bodyBold`、`Pal.vOrangeText` | 前との間 8。行の間 4 |
| E | `evidence` | `SF.small`、`Pal.lineNo`。1 行、入らなければ末尾を切る | 前との間 8 |
| F | ボタン 4 つ: 承認・差し戻し（依頼）・保留・「構成図での位置を表示」 | 下 | 前との間 10。高さ 26、ボタンの間 8。入らなければ次の行（行の間 6） |

札（高さ 20、角 6、文字 `SF.smallBold`）:

| 種類 | 形 | 地 | 文字 |
|---|---|---|---|
| テストなし・失敗 | 塗り、左右 8 | `Pal.vOrange` | `Pal.bg` |
| 検証対象からの除外 | 塗り、左右 8 | `Pal.vOrangeText` | `Pal.bg` |
| 検証なしの実装 | 枠 2 pt `Pal.vOrange`、左右 6 | `Pal.bg` | `Pal.vOrangeText` |
| 期待結果の変更 | 塗り、左右 8 | `Pal.fg` | `Pal.bg` |
| テストが効いていない（既存） | 枠 2 pt `Pal.vBlue`、左右 6 | `Pal.bg` | `Pal.vBlue` |
| 分岐の追加 | 塗り、左右 8 | `Pal.vBlue` | `Pal.vOnBlue` |

ボタン（角 6、左右の余白 12、文字 `SF.smallBold`。判断の 3 つは、文言の後ろに 6 pt あけてキーの字を `SF.monoSmall` で添える: 「承認 a」）:

| 状態 | 地 | 枠 | 文字 | キーの字 |
|---|---|---|---|---|
| 判断のボタン、押していない | `Pal.bg` | 1.5 pt `Pal.fg` | `Pal.fg` | `Pal.comment` |
| 判断のボタン、押している（いまの判断） | `Pal.fg` | 1.5 pt `Pal.fg` | `Pal.bg` | `Pal.bg`（不透明度 0.7） |
| 「構成図での位置を表示」 | `Pal.bg` | 1.5 pt `Pal.vBtnLine` | `Pal.vInk2` | — |

判断のボタンの文言（規則の記号で決める）:

| 規則 | `a`（承認） | `d`（差し戻し・依頼） | `u`（保留） |
|---|---|---|---|
| B1・B2・B3 | このまま承認 | テストの追加・修正を依頼 | 保留 |
| E1・E8 | 除外を承認 | 差し戻し（分岐を復元） | 保留 |
| ほかの E（E14 を含む） | 除外を承認 | 差し戻し | 保留 |
| N1・N2 | このまま承認 | テストの追加を依頼 | 保留 |
| N3・N4 | このまま承認 | テストの実行を依頼 | 保留 |
| X1〜X4 | 承認 | 差し戻し | 保留 |
| W1 | このまま承認 | テストの修正を依頼 | 保留 |
| A1〜A4 | 承認 | 差し戻し | 保留 |

**ページの項目（`SItem`）の一覧。** `j`・`k` が止まるのは「止まる」が ○ のものだけ。`w` の題は「`w` の題」の列。

| 区画 | `kind` | `title` | `detail`（`/` の検索と `w` が使う） | 止まる | そのほか | `w` の題 |
|---|---|---|---|---|---|---|
| L1・L2・L5 の見出しと文、L7 の一覧の中の行、L9 の「ほか n 件」、L10 の見出し・説明・`.reviewOnly` の 1 行・ボタンの下の 1 行（V4） | 項目にしない | — | — | — | — | — |
| L3 の知らせ 1 件 | `notice` | 知らせの文の先頭 60 文字 | 知らせの文 | ○ | `boxed` | 「知らせ」 |
| L4 の箱 | `request` | 「依頼内容」 | 本文の全文（見つからなければその文） | ○ | `boxed`。本文が 600 文字を超えるとき、畳みの行は同じ項目の中で、Space で開閉する（`toggles`） | 「依頼内容 · {種類の名前}」 |
| L6 のカード | `card` | `whereText` | 札の文言、題、識別子、変更前、変更後、注記、確認、記録を改行でつないだもの | ○ | `boxed`、`key = 項目のキー` | 「{category.label} · {whereText}」 |
| L6 のカードのボタン 4 つ | `button` | ボタンの文言 | — | × | `mouseOnly`、`parent = カードの番号`、`press` | — |
| L7 の箱 1 つ | `rest` | 箱の文 | 箱の文と、一覧の行を改行でつないだもの | ○ | `boxed`。Space と Enter で一覧を開閉（`toggles`） | 「影響がない部品」 |
| L8 の群の行 | `code` | 行の文 | 行の文と、位置を「{plat} {rel}:{行}」で改行でつないだもの | ○ | — | 行の文 |
| L9 の見出し | `section` | 「変更されたファイル {n} 件」 | — | ○ | 畳みの項目（既存の節の畳みと同じ） | — |
| L9 のファイルの行 | `file` | `rel` | `rel` と役割 | ○ | — | `rel` |
| L10 のボタン | `action` | ボタンの文言 | — | ○ | `press`（押せないときは nil） | — |

すべての項目の `section` は「変更のレビュー」（8.8 節のパンくず）。

**L7 影響がない部品。** 触れた画面のうち、影響がある部品でない部品を 1 つ以上持つ画面ごとに 1 行。数は 02 の 6.11 の `VPart.counts()` で数える（行の状態を 1 つずつ。仕様にない分岐の件数を含む。`alsos` は親の行に含める）。

- 箱: 幅 W、枠 1 pt 破線 `Pal.vFadeLine`、角 10、内側 12 × 16、地 `Pal.bg`。
- 左のマーク（10 × 10、角 2）: 影響がない部品について、上から最初に当てはまるもの。
  1. 要確認がある（行の状態に `broken`・`ineffective`・`unspecified` がある、または `verify` が `.none` の部品がある）→ `Pal.vOrange` の 2 pt の丸。
  2. 未計測がある（行の状態に `unmeasured` がある、または `verify` が `.unmeasured` の部品がある）→ `Pal.vGrey` の 1.5 pt の枠だけ。
  3. それ以外（行は検証済みと検証対象外だけ。行の無い部品は `noBranch`・`byCallers`・`tests(…)`）→ `Pal.vBlue` の塗り。
- 文（マークの右 8 pt）: 「今回の変更の影響がない部品 {parts} 件（分岐・ケース・レスポンス {rows} 件）」（`SF.bodyBold`、`Pal.fg`）+「: 」+ 要約（`SF.body`、`Pal.fg`）。触れた画面が 2 つ以上あるときは先頭に「{画面の題}: 」。
  - `parts` = 影響がない部品の数。`rows` = その部品の `counts().total` の和。
  - 要約: 行の状態が全部 `verified` で、マークが青なら「すべて検証済み」。そうでなければ、数が 0 でない状態を、この順に「、」でつなぐ: 「検証済み {n}」「テストが効いていない {n}」「検証対象外 {n}」「仕様にない分岐 {n}」「未計測 {n}」「テストなし・失敗 {n}」。行が 0 件なら、行の無い部品の `verifyLabel` を数えて「{verifyLabel} {n}」を「、」でつなぐ。
  - モックの文は「すべて検証済みのまま」だが、変更前の記録は持たない（00 の 4 節 M16）ので、「のまま」は付けない。
- 右端: 副のボタン「一覧を開く」／「一覧を閉じる」（群の開閉。箱自体が畳みの項目なので、Space でも開閉する）。
- 開いたとき、箱の下 6 pt に一覧の箱（枠 1 pt `Pal.chromeLine`、角 10、内側 12 × 16）。行は `SF.body`、`Pal.fg`、`W >= 560` なら 2 列（列の間 16）、行の間 6。1 行の形: 行のある部品は「{part}: {verifyLabel} {n} {単位}」（単位は `method` →「分岐」、`helper`・`useCase`・`repository`・`appWide`・`screen` →「ケース」、`api` →「レスポンス」）。行の無い部品は「{part}: {verifyLabel}」。

**L9 変更されたファイル。** 見出し「▸ 変更されたファイル {n} 件」（開くと「▾」。`SF.h2`、`Pal.fg`、下に 1 pt の線 `Pal.chromeLine`）。行（高さ 22）: 状態の字（`SF.monoBoldS`。`A` は `Pal.mAdd`、`M` は `Pal.mMod`、`D` は `Pal.mDel`）、18 pt 右からパス（`SF.mono`、`Pal.fg`。役割 `generatedTest`・`other` は `Pal.gen`。長ければ途中を切る）、右端に `+a −d`（`SF.small`、`Pal.mAdd`・`Pal.mDel`）。並びは役割の順（`VChangeFile.Role` の宣言の順）、次にパス。200 行まで。超えたら最後に「ほか {n} 件」（`SF.small`、`Pal.comment`、項目にしない）。

### 8.4 下の欄「構成図での位置」

既存の下の欄（`SpecInspector`、`Sources/SpecCanvas.swift:607`）を、レビューのページでは「構成図での位置」に使う。`SpecVisual` に足す:

```swift
struct VPane {
    let title: String
    let stamp: () -> String          // 中身が変わると変わる文字列（下）
    let build: (_ width: CGFloat) -> (prims: [SPrim], height: CGFloat, note: String, right: String)
}
var pane: VPane?      // nil でなければ、下の欄はいつも出ていて、この中身を描く
```

- `SpecHost.inspectorH`（`:750`）: 03 の 2.3 の `if v?.verify != nil { return 0 }` より前に、`v.pane` が nil でなければ `min(max(SpecInspector.textTop + height + 14, 60), max(60, bounds.height − 180))` を返す（`height` は `build(bounds.width)` の結果）。`build` の結果は `(幅, stamp())` をキーに 1 つだけ覚え、キーが同じ間は呼び直さない。`stamp` は `"\(ObjectIdentifier(r).hashValue)|\(r.focus)|\(r.decisions.count)|\(判断の値をキーの順につないだもの の hashValue)"`（`buildReviewVisual` が `VReview` を閉包に持って作る）。**`VReview` そのものの識別を入れる**（入れないと、判断が 1 つも無い 2 つのレビューが同じキーになり、2 つ目のページの下の欄に 1 つ目の構成図が出る。記録が変わって作り直したページでも、前の検証状態の帯が出たままになる）。`SpecHost.show(_:)` でも覚えを捨てる。
- `SpecInspector.draw`（`:661`）: 地と上の線を描いた直後、`v.pane` が nil でなければ次を描いて戻る。
  - 見出しの行（y = 10）: 左 16 pt から `title`（`SF.bodyBold`、`Pal.fg`）、12 pt あけて `note`（`SF.small`、`Pal.comment`、入らなければ末尾を切る）、右端 16 pt に `right`（`SF.smallBold`、`Pal.fg`）。
  - 本体: 原点を `(16, SpecInspector.textTop − offset)` へ移し、`prims` を `host.canvas.draw(p, v)` で順に描く。
  - 送り: 既存のホイールの送り（`offset`）は private の `textH`・`viewH` で上限を決めるので、この枝の中で `textH = height`、`viewH = 欄の高さ − SpecInspector.textTop − 8` を入れてから描く。高さが欄に入らないときに、ホイールで送れる。
  - 「高さ 自動／固定」のボタンと境目のつまみ（`inspDiv`）は出さない（`SpecHost.layout`、`Sources/SpecCanvas.swift:771` で `inspDiv.isHidden = true`）。高さはいつも自動。
- `SpecInspector.mouseDown`（`:630`）: `v.pane` が nil でなければ、キーの持ち主をページへ戻すだけ。

`buildReviewVisual` が入れる `VPane`: `title = "構成図での位置"`。`build(width)`（内側の幅 `Wp = width − 32`）:

1. 項目が 0 件: `note = "レビュー項目はない。"`、`prims = []`、`height = 0`。
2. `f = items[focus]`。`f.screenKey` の画面のモデルが無い（画面に属さない項目、またはモデルを組み立てられなかった）: 1 行の文「この項目は、どの画面の部品にも対応しない。」（`SF.body`、`Pal.comment`）、`height = 20`、`note = ""`。
3. それ以外は小さな構成図を描く。`note = "「" + f.category.label + "」に関係する部品を太枠で表示している。"`（`f.related` が空なら「この項目に対応する部品は、構成図にない。」）。
4. `right = "判断済み {done} / {N} 件"`（どの場合も）。

小さな構成図:

- 列は 5 つ（`VPart.col` 0…4: 画面、ViewModel、UseCase・ヘルパークラス、Repository、API）。列の幅 `cw = floor((Wp − 32) / 5)`、列の間 8。
- 列ごとに、部品を「`f.related` にあるもの → 影響がある部品 → それ以外」の順（それぞれモデルの順）に並べ、上から 5 個まで出す。6 個以上あれば、5 個の下に「ほか {n}」（`SF.small`、`Pal.comment`、高さ 16）。`_app` の画面の項目では、`appWide` の部品だけを出す（下の帯）。
- 部品 1 つ: 幅 `cw`、高さ 36、角 8、地 `Pal.bg`。枠は、`f.related` にあれば 2.5 pt `Pal.fg`、無ければ 1 pt `Pal.vBtnLine`。
  - 名前（`VPart.title`、空なら `name`）: 左上から (6, 4)、`SF.smallBold`、`Pal.fg`、1 行、入らなければ末尾を切る。
  - タグ: 影響がある部品に「変更」、`isNew` なら「新規」。03 の `addTag`（高さ 16、`SF.chip`、地 `Pal.fg`・文字 `Pal.bg`）で、右上の内側（右から 4、上から 4）に置く。名前の幅はタグの幅 + 4 だけ狭める。
  - 帯: 下の内側、左右 1 pt 内、下から 1 pt、高さ 6。部品の行を状態で数え、幅を数に比例させて左から並べる（端数は最後の区分へ）: 検証済み `Pal.vBlue`、要確認（`ineffective`・`unspecified`・`broken`）`Pal.vOrange`、検証対象外 `Pal.vGrey`、未計測 `Pal.chromeLine`。行の無い部品は、`verify` が `.byCallers` なら全幅 `Pal.vOKSoft`、`.none` なら全幅 `Pal.vOrange`、ほかは全幅 `Pal.chromeLine`。
  - 部品の間（縦）6。
- 「アプリ全体」（`col == 5`）の部品があれば、列の下 8 pt に 1 pt の線（`Pal.chromeLine`、幅 `Wp`）、その下 8 pt に、左に「アプリ全体」（`SF.small`、`Pal.comment`）、80 pt 右から同じ形の部品を横に 4 個まで（間 8）、5 個以上は「ほか {n}」。
- 最後に 8 pt あけて説明（`SF.small`、`Pal.comment`、幅 `Wp` で折り返す）: 「左から順に、画面 → ViewModel → UseCase・ヘルパークラス → Repository → API。各部品の下の帯は検証状態（青: 検証済み、薄い青: 呼び出し元のテストで検証、オレンジ: 要確認、灰色: 検証対象外、淡い灰色: 未計測）。」
- `height` = ここまでの高さ。

`VReview.focus` の更新: `MainController.caretChanged`（`Sources/App.swift:494`）の先頭で `reviewSelectionChanged()` を呼ぶ。表示中がレビューで、選んだ項目の種類が `card` で、その番号が `focus` と違えば、`focus` を入れ替え、`code.spec.needsLayout = true`、`code.spec.inspector.needsDisplay = true`（`stamp` が変わるので、下の欄は作り直される）。カード以外（知らせ、依頼内容、コードの行、ボタン）を選んでいる間は、最後に選んだカードの位置を出したままにする（欄の高さが項目を移るたびに変わらないように）。

カードの「構成図での位置を表示」のボタン（マウス用）と `g` は、どちらも `reviewToggleBoard(d)`（03 の 2.10 のフック。`g` は 03 の 2.4 の `toggleBoard` の `.review` の枝から呼ばれる）: `focus` の項目（ボタンのときはそのカードを選んでから）の画面の構成図を、その変更のタグ付きで開く（`openBoard(app:screen:selectPart: f.related.first, change: r.change, changedOnly: true)`。03 の 3.1）。`f.screenKey` が空か、画面のモデルが無ければ警告音。`_app` の項目は、借りたモデルの画面（7.2 節）の構成図を開き、`selectPart` は `appWide` の部品。

### 8.5 「確認が必要なコード」

#### 8.5.1 何を数えるか

数えるのは 3 種類の行で、どれも**記録が最新のプラットフォームの分だけ**。

| 種類 | 出どころ | マーク（03 の 4.4 の `VMark`。`VState` との対応は 03 のとおり） |
|---|---|---|
| 仕様にない分岐 | 実行の記録の `unexecuted.branches` | `VState.unspecified` のマーク（オレンジの丸） |
| 検証対象外の処理 | 同じ一覧のうち、除外したステータスを扱う分岐 | `VState.excluded` のマーク（斜線の四角） |
| テストが効いていない | ミューテーションテストの記録の、生き残ったミュータントの行 | `VState.ineffective` のマーク（半分の四角） |

記録は `VStore.run`・`VStore.mutation` で読み、パスは `vRecordRel` で直す（7.6 節の約束）。

`buildCodeToCheck`:

1. 触れた画面 s（モデルあり）、プラットフォーム q（`s.model.platforms`）ごとに行う。`records[q].run != .fresh`、または `records[q].unexecutedMeasured == false` なら、q を `unmeasured` に入れて次へ。そうでなければ q を `platforms` に入れる。
2. `U` = その記録の `unexecuted.branches` のうち、`suppressed` が null で、`owner.name` が s の影響がある部品の `name`（または `orphanHelpers` の名前）のもの。
3. 分岐 b の行の範囲: `lo = b.start.line`。`precision == "line"` なら `hi = lo`。そうでなければ、`b.end.column <= 1` かつ `b.end.line > lo` のとき `hi = b.end.line − 1`、ほかは `hi = b.end.line`（終わりは「その位置の手前まで」なので、行の先頭で終わる範囲は前の行まで）。
4. 分け方: b の持ち主がメソッド M のとき、後の spec の M の除外（`excludedOutcomes`）のうち、`by` が `unreachable` か `unexpressible` で、q に当てはまり、ステータスが 3 桁の数のものを順に見て、`b.excerpt` が正規表現 `(?<![0-9A-Za-z_])<status>(?![0-9A-Za-z_])` に合う最初のものがあれば、b は「検証対象外の処理（M、そのステータス）」。無ければ「仕様にない分岐（持ち主の名前）」。`by: "unit"` の除外は「別のテストで検証」なので、ここでは使わない（7.8 節の細則）。
5. `records[q].mutation == .fresh` なら、`VStore.mutation` の `mutants` のうち `status == "survived"` で、`owner.name` が「状態 `ineffective` の行を 1 つ以上持つ、影響がある部品」の名前のものを取る。範囲は `line…endLine`。種類は「テストが効いていない（持ち主の名前）」。`no_coverage` のミュータントは数えない（実行されない場所なので、2 に入っている）。
6. 群のキー = (種類, 画面, 名前[, ステータス])。群ごと・(プラットフォーム, パス) ごとに、範囲の和集合を取り（入れ子の分岐を 2 度数えない）、行数を足して `linesBy[q]` に入れる。和集合の 1 区間ごとに `VLoc(rel: rel, line: 区間の最初の行, platform: q, text: 最初の分岐の excerpt の 1 行目、80 文字まで)` を作る。
7. 既存の行 = 和集合の行のうち、そのファイルの「変わった行」（7.6 節の手順 1 の `ranges`）に入らないもの。この変更に無いファイルの行は全部既存。
8. `lines` = `linesBy` の和。`total` = 群の `lines` の合計。3 種類の行は重ならない（2 と 5 は実行されなかった場所と実行された場所、4 は 2 の分割）。
9. 群の並び: 種類（仕様にない分岐、検証対象外の処理、テストが効いていない）、行数の多い順、名前。

7.8 節 N2 は、手順 4 で「検証対象外の処理」に分けた分岐を数えない（除外の項目の注記 G1 が、その行数を言う）。

#### 8.5.2 表示と Enter

- 見出し「確認が必要なコード」（`SF.h2`、`Pal.fg`）。6 pt 下に説明（`SF.body`、`Pal.vInk2`、幅 W で折り返す）:
  - `total > 0`: 「変更は +{A} −{D} 行。確認するのは、どのテストでも検証されていない {total} 行だけ（{plats} の合計。変更していない既存のコード {existing} 行を含む）。」。`existing == 0` のときは括弧の中を「{plats} の合計」だけにする。
  - `total == 0` で `platforms` が空でない: 「変更は +{A} −{D} 行。記録の範囲では、どのテストでも検証されていない行は見つからない（{plats}）。」
  - `platforms` が空: 「変更は +{A} −{D} 行。実行されなかった分岐とミューテーションテストの結果は未計測（最新の記録がない）。」
  - `unmeasured` が空でなく `platforms` も空でないとき、末尾に「未計測: {plats}。」
  - `A`・`D` は L2 の「コード」の合計。
- 8 pt 下から群の行（高さ 24）: 左にマーク（10 × 10。03 の `addMark`。種類とマークは 8.5.1 節の表）、18 pt 右から文（`SF.body`、`Pal.fg`、入らなければ途中を切る）、右端にプラットフォームごとの行数「{plat} {n} 行」を「・」でつないだもの（例「Web 13 行」、「iOS 2 行・Web 4 行」。`SF.bodyBold`、`Pal.fg`）。
  - 文: 仕様にない分岐「{name}（仕様にない分岐）」、検証対象外の処理「{name}: {status} の処理（検証対象外）」、テストが効いていない「{name}（テストが効いていない）」。
- **Enter**（またはダブルクリック）: `reviewOpenLocs(group.locs, title: 行の文)`。
  1. 位置を、プラットフォーム（`ios`・`android`・`web`）、パス、行の順に並べる。
  2. 最初の位置を `openChangeFile`（8.5.3 節）で開く。
  3. 位置が 2 つ以上なら、既存のバインディングの選択のオーバーレイ（`openHits`、`Sources/SpecApp.swift:145`）と同じ形のオーバーレイ（種類 `bind`）を下に出す。題「{title} — {k} 箇所」、説明「↑↓ 選ぶ · Enter で開く · Esc 閉じる（いまは 1 件目を開いています）」、行は「{プラットフォームの表示名を 9 桁に}{ファイル名}:{行}   {text}」（色は `openHits` と同じ）。選ぶと、その位置を `openChangeFile` で開く。

#### 8.5.3 変更のツリーのファイルを開く

ビューアがふだん開くのは、メインのチェックアウトの作業ツリーのファイルである。ブランチの変更や別の worktree の変更では、同じパスでも中身と行が違う。レビューから開くファイルは、**その変更の後のツリー**の中身でなければならない。

`openChangeFile(_ r: VReview, _ rel: String, line: Int)`:

1. 変更が未コミットの変更で、そのチェックアウトが**開いているチェックアウト O** なら（後のツリー = ふだんの作業ツリー。一番上のリポジトリでもサブモジュールでも、実パスで比べる）、`openFile(rel, fileLine: line)`。spec はふだんどおり表示で開き、その行の項目が選ばれる。O でないチェックアウト（M が O でないときの M を含む）の未コミットの変更は、下の 2 の「変更のファイル」の文書で開く。**`e`（エディタで開く）**: 後のツリーが作業ツリーのとき（未コミットの変更。どのチェックアウトでも）は、そのチェックアウトのパスのファイルを開く（`changeDir` = チェックアウトのパス）。後のツリーがコミットのとき（ブランチの変更・未プッシュのコミット）は、そのブランチが O にチェックアウトされていて、O の HEAD が後のコミットと同じときだけ開き、それ以外は警告音（開いているチェックアウトの同じパスは、別の中身・別の行のファイルである）。カードの上の `e`（spec の行）も同じ規則。spec のファイルが 1 行に縮めて書かれていて、ページの行（整形した形の行）とファイルの行が合わないときは、行を付けずにファイルを開く。
2. それ以外は、`currentPos()` を `back` に積んで `fwd` を空にしてから、`buildChangeFileDoc(p, r, rel)` の文書を `code.show(d, displayLine: d.displayLine(forFileLine: line))` で開く。

`buildChangeFileDoc`（`Sources/Code.swift`、`buildGitDiffDoc` の隣）:

1. `CodeDoc(rel: rel)`、`diffKind = .change`（`DiffKind`、`Sources/Code.swift:25` に `change` を足す）、`wrap = true`。`changeId = r.change.id`、`changeDir`（リンクされた worktree の未コミットの変更ならそのチェックアウトのパス、ほかは nil）を `CodeDoc` に持たせる（12 節）。タブは既存の差分と同じキー（03 の `pageKey` の `diff|rel`）なので、同じファイルの差分のタブがあれば入れ替わる。
2. `isSecretPath(rel)` なら「[隠し] {名前}」「読みません（秘密らしい名前）」の 2 行で終わる。
3. 1 行目（`LK.msg`）: ブランチの変更は「{branch} の先端 {tip の 7 桁} — ベース {base.name}（{before の 7 桁}）との差分。変わっていない行も出します」。未プッシュのコミットは「{T} の先端 {tip の 7 桁} — 上流 {U}（{before の 7 桁}）との差分。変わっていない行も出します」。未コミットの変更は「{checkout.shownKey} の作業ツリー — HEAD（{7 桁}）との差分。変わっていない行も出します」。
4. spec で `showsPretty(後のツリーの中身)` が真（1 行に縮めて書かれた spec）なら、G21 は使わない。後のツリーの中身を `prettyJSON` で整形した全行を文脈の行（`LK.ctx`）として、行番号付きで足し、2 行目に「整形して表示しています（差分は出しません）」。項目の `specLoc` の行は整形した後の行（7.3 節の手順 3）なので、この形で行が合う。
5. G21 を実行する。`status == -3` なら「差分が 16 MB を超えるので表示しません」で終わる。出力に `Binary files ` で始まる行があれば、既存の表示と同じ「バイナリ — 表示しません」を `LK.msg` で足して終わる（既存の塊の読み取りは塊の外の行を捨てるので、ここで先に見る）。
6. 出力が空（このファイルは変更に無い）なら、`r.after.read(rel)` の全行を文脈の行（`LK.ctx`）として、ファイルの行番号付きで足す。2 行目に「このファイルは今回の変更で変わっていません」。読めなければ「{rel} — このツリーにファイルがありません」。
7. 出力があれば、既存の `buildGitDiffDoc` の塊の読み取り（`Sources/Code.swift:748-778`）を `appendUnifiedDiff(_ out: String, _ b: DocBuilder, _ d: CodeDoc, current: [String])` として切り出し、両方から呼ぶ。`current`（塊の上の宣言を探すための、後の側の全行）は `r.after.read(rel)` から作る。サブモジュールの指す先だけが変わったパスでは、塊の中の `-Subproject commit …`・`+Subproject commit …` の 2 行がそのまま出る。
8. `b.finish(into: d)`、`diffSpecial(d)`。

この文書の周りの小さな変更は 12 節にまとめる（ステータスバーの「変更の差分 N 塊」、git の状態を出さない、パンくず、`v` を効かせない、`e` の開き先、AI のマークを出さない）。

### 8.6 「レビュー状況」とボタン

- 見出し「レビュー状況」（`SF.h2`、`Pal.fg`）。同じ行の右端に「判断済み {done} / {N} 件」（`SF.bodyBold`、`Pal.fg`）。
- 10 pt 下に進み具合。`N <= 40`: N 個の区分（高さ 8、角 4、間 4、幅は等分）。i 番目の区分は i 番目の項目で、判断があれば `Pal.fg`、無ければ `Pal.chromeLine`。`N > 40`: 1 本の帯（幅 W、高さ 8、角 4、地 `Pal.chromeLine`）に、左から `W × done / N` を `Pal.fg` で塗る。`N == 0`: 出さない。
- 10 pt 下に説明（`SF.body`、`Pal.vInk2`）: `N > 0` は「{N} 件すべて判断すると次へ進める。差し戻しや依頼が 1 件もなければマージ、1 件でもあれば AI エージェントに修正を指示する。「保留」は判断済みに数える。」。`N == 0` は「レビュー項目はない。」。
  - 影響がある部品の行のうち状態が `unmeasured` のものが k 件あれば、次の行に「未計測の分岐・ケース {k} 件。」
  - `blockers` が空でなければ、次の行に「進めない理由: {blockers を「、」で}」（`Pal.vOrangeText`）。
- 10 pt 下にボタン（高さ 30、角 8、左右 16、`SF.bodyBold`。種類 `action` の項目で、`j`・`k` で選べる）。`.reviewOnly` のときはボタンを描かず、ボタンの位置に 1 行 `マージのボタンは無い（未プッシュのコミット）`（`SF.bodyBold`、色は押せないボタンの文字と同じ `Pal.vInk2`）を書く。項目は作らない。

**ボタンの種類・文言・押せる／押せない**は、05 の 1.2・1.3 の規則だけで決める（00 の 8 節 I18）。この章は `.blocked` を自分で判定せず、文言も持たない。

- `done` = 判断のある項目の数。`undecided = N − done`。`fixes` = 判断が `fix` の項目の数。
- ボタンは `let prim = reviewPrimary(r)`（05 の 1.2）で決める。文言は `prim.label`、押せるかは `prim.verb != nil`。`blockers` が空でないときの `.blocked(first:)`（文言 `進めない（{blockers[0]}）`）、未プッシュのコミットの `.reviewOnly` も、05 の 1.3 の規則の中で決まる。
- `--no-actions`（`Options.noActions`）でも、文言と押せる・押せないは変わらない。押すと、05 が送信もマージもしない形のダイアログ（全文の表示とクリップボードへのコピーだけ）を開く（05 の 11.1）。
- 押せるボタン: 地 `Pal.fg`、文字 `Pal.bg`。`press` は `reviewAction(r)`（05 の 1.2）。必ず確認ダイアログを挟むのは 05 の持ち分。
- 押せないボタン: 地 `Pal.chip`、枠 1.5 pt `Pal.vBtnLine`、文字 `Pal.vInk2`。`press = nil`。Enter は警告音を鳴らすだけ。

ボタンの下の状況の 1 行、`buildReviewVisual` の引数 `status: VActionStatus?`、`actions.onChange` の受け口 `reviewActionChanged` は V4 が足す（05 の 2.2）。この章は `reviews`・`reviewStale`・`openReview`・`refreshChangesAsync`・`reviewOn` をこの名前で置き、`VReviewItem.rule` は 7.8 節の記号のまま持つ（V4 が使う）。

**V3 と V4 の境目**（00 の 8 節 I18）。V3 は `Sources/VerifyActions.swift` に、05 の 1.3 の `VVerb`・`VPrimary`（`merged(short:)`・`blocked(first:)`・`pending(remaining:)`・`fix(count:)`・`noMerge`・`reviewOnly`・`checking`・`mergeRequest`・`merge` の 9 つ）・`vPrimary(kind:blockers:undecided:fix:flow:merged:)`（規則の順は merged → blockers → 未判断 → 差し戻し → 未コミット → 未プッシュ → flow nil → pullRequest → merge）・`extension VPrimary { var label: String; var verb: VVerb? }` を 05 の 1.3 の文のまま置く。05 の 10.1 の `VMergeFlow`・`vMergeFlow(_:)`・`vCachedFlow(repoDir:)`・`detectFlow(repoDir:)`・キャッシュの表 `flowCache` とその `NSLock`、グローバルの閉包 `vFlowStored`・`vFlowNote` の宣言（nil のまま）も本物を置く（git は 3.1 節の `gitRead`。読むコマンドは 3.2 節の表の G2・G5・G26）。仮の中身は 2 つだけ: `MainController.reviewAction(_ r: VReview)` は `NSSound.beep()` と、シナリオでは `say("REVIEW action <verb> (not in this build)")`（`<verb>` は `reviewPrimary(r).verb?.rawValue`、つまり `fix`・`merge-request`・`merge`）。ダイアログは無い（`--no-actions` の有無によらない）。`MainController.reviewPrimary(_ r: VReview) -> VPrimary` は `vPrimary(kind: r.change.kind, blockers: r.blockers, undecided: 未判断の数, fix: 差し戻しの数, flow: vCachedFlow(repoDir: r.change.dir), merged: nil)`。V4 はこの 2 つの本体だけを置き換える。

`N == 0` で `blockers` も空のページは、`undecided == 0` なので、ブランチの変更なら「マージする」（プルリクエスト方式なら「マージを依頼する」）が押せる。JsonUI の画面に関係しない変更（文書だけ、ほかのコードだけ）はこうなる。アプリのプラットフォームのソースの実装が変わっていれば N3・N4 が項目を作るが、どのアプリのソースにも当たらないコード（7.2 節）は項目にならない。それは知らせ K8 に出るので、項目 0 件のページでも見落とさない。

### 8.7 キーとマウス

ページにフォーカスがあるとき（`inCode` で、表示中がレビュー）。

| キー | 動き |
|---|---|
| `j` `k` `↑` `↓`（cursor.down・cursor.up） | 項目を移る（既存の `SpecHost.move`）。カードのボタンには止まらない |
| `a`（review.approve） | 選んだカードを承認にする。すでに承認なら、判断を外す |
| `d`（review.sendBack） | 選んだカードを差し戻し・依頼にする。すでにそうなら外す |
| `u`（review.hold） | 選んだカードを保留にする。すでにそうなら外す |
| `Enter`（item.open） | カード: 後のツリーの spec のその行へ（`specLoc`。8.5.3 節の開き方。無ければ警告音）。知らせ K1: 「未コミットの変更」を開く。コードの行: 8.5.2 節。ファイルの行: そのファイルを 8.5.3 節の開き方で開き、最初の塊へ。畳みの見出し・「影響がない部品」: 開閉。依頼内容: 全文（`w` と同じ）。ボタン: 8.6 節 |
| `Space`（item.fold） | 畳みの開閉（既存） |
| `b`（jump.binding、⌘クリックは pointer.jump） | カード: コードへ（`code`。1 つならそこへ、2 つ以上は 8.5.2 節の選択のオーバーレイ、無ければ警告音） |
| `w`（peek.open） | 選んだ項目の全文（既存の `peekSpecItem`。題は 8.3 節の項目の一覧の「`w` の題」。「JSON 行」は付けない） |
| `/` `n` `N`（find.open・find.next・find.prev） | 項目を探す（既存。カードは題と全文が対象） |
| `g`（board.toggle） | `reviewToggleBoard(d)`（03 の 2.4 の `toggleBoard` の `.review` の枝から呼ばれる。8.4 節） |
| `l`（legend.open） | 凡例（03 の 7） |
| `y`（location.copy） | 選んだカードの spec の場所を `rel:line` でコピー（`reviewLocation()`。03 の `copyLocation`）。カード以外・場所の無いカードは警告音 |
| `[` `]`（history.back・history.forward） | 戻る・進む（03 の 2.5） |
| `e`（editor.open） | 選んだカードの spec の場所をエディタで開く（`reviewLocation()`。03 の `openInEditor`）。無ければ警告音 |
| `m` `v`（spec.toggleView・diff.toggleView） | 何もしない（既存の guard が警告音を鳴らす） |
| `T` `f` `i` `>` `<` `H` `L` `:` ⌘L（jump.test・board.changedOnly・board.relatedOnly・tag.next・tag.prev・board.scrollStart・board.scrollEnd・goto.line） | 警告音（`App.swift` の `perform` の jump.test・board.changedOnly・board.relatedOnly・tag.next・tag.prev・board.scrollStart・board.scrollEnd は、`.review` では何もせず警告音（board.relatedOnly の `verifyToggleRelatedOnly` は `.review` では false を返す。11 の 5i.2）。goto.line（`:`・⌘L）は 03 の 3.3 の表の `:` の行のとおり、検証ページでは警告音） |

キーは既定。03 の 3.5 の表で keys.json から変えられる。

表の `Enter` は `reviewEnter(_ it: SItem)`（`SpecHost.activate` から呼ばれる。12 節）、`b` は `reviewJump()`（`specJump` から呼ばれる）に書く。

`a`・`d`・`u` はカード以外では警告音を鳴らすだけ。ページの外（左の一覧、右の列、ファイルの表示）では、これまでどおり何にも割り当てない（review scope（03 の 3.5.4）は、表示中がレビューで、ページにフォーカスがあるときだけ探す。ほかでは a・d・u は何にも割り当たらない）。

マウス: カードをクリックで選ぶ。カードのボタンをクリックすると、そのカードを選んでからボタンを押す。ダブルクリックは Enter と同じ（既存）。

`reviewKey(_ d: VDecision)`（`perform` の review.approve・review.sendBack・review.hold が呼ぶ）: `guard let r = reviewOn else { NSSound.beep(); return }`。`reviewDecide(r, d)`。

`reviewDecide(_ r: VReview, _ d: VDecision)`:

1. 選んだ項目の種類が `card` でなければ `NSSound.beep()`。
2. その `key` の判断が `d` と同じなら外す。違えば（無ければ）`VDecisionEntry(d, at: Date())` を入れる。
3. `reviewStore.set(…)` で保存する（9.4 節）。失敗したら、知らせ K7 を `r.notices` に足す（同じ文がすでにあれば足さない）。
4. ページを同じ幅で並べ直す（カードの「判断: …」とボタンの塗り、進み具合、下のボタンの文言が変わる。区画の関数は並べるたびに `r.decisions` を読む）。スクロールの位置と選択はそのまま。
5. 下の欄、ステータスバー、右の列、左の一覧のその行の右の欄を更新する。
6. シナリオでは `say("REVIEW decide <key> <approve|fix|hold|->")`。

### 8.8 ステータスバー・パンくず・右の列

- **ステータスバー**: `reviewStatus(_ d: CodeDoc) -> NSAttributedString?`（03 の 2.10 のフック。03 の 2.3 の `updateStatus` が呼び、返った文をそのまま左に出す。検証ページではファイル用の部分は出ない）が返す文。`d.view` が `.review` でなければ nil。`.review` なら、「変更のレビュー」（`Pal.fg`、`Fonts.uiMono`）、「  ·  {branch または「未コミットの変更」}」（`Pal.fg`、`Fonts.ui`）、「  ·  項目 {N}（判断済み {done}）」（`Pal.comment`、`Fonts.ui`）、「  ·  a 承認 · d 差し戻し・依頼 · u 保留」（`Pal.comment`、`Fonts.ui`）をつないだもの。右側（viz と mem）は変えない。この章は `updateStatus` を変えない。
- **場所**: `reviewLocation() -> (rel: String, line: Int)?`（03 の 2.10 のフック。03 の 2.3 の `openInEditor`・`copyLocation` が呼ぶ）: 表示中がレビューで、選んでいる項目がカードで `specLoc` があれば `(specLoc.rel, specLoc.line)`、それ以外は nil。
- **パンくず**: カードも含めて、ページの全部の項目の `section` を「変更のレビュー」にする。既存の `SpecHost.crumb`（`Sources/SpecCanvas.swift:905`）が「変更のレビュー › {選んだ項目の題}」を返す。章 03 の 2.3 が `updateCrumb` の最初の guard の前に `if let d = current, d.isVerify, let s = specOn { crumb.set(lead: d.visual?.crumbLead ?? [], segs: s.crumb); return }` を置き、レビューのページ（`isVerify`）もそこで扱う。この章は `updateCrumb` を変えない。
- **右の列**（03 の 2.8 が `updateRail` から `reviewRail(d)` を呼ぶ）: `reviewRail(_ d: CodeDoc)`: `guard case .review(let id) = d.view, let r = reviews[id] else { rail.show(title: "—", items: []); return }`。`rail.show(title: "レビュー項目", items: …)`: 最初に `sectionRow("レビュー項目", "  {done}/{N}")`。項目ごとに `NavItem(.decl, …)`（高さ 19、`line` = そのカードの通し番号、右の欄なし）: 判断のマーク + 題（`nameRun`、`Fonts.uiSmall`）。マークは、承認「✓ 」（`Pal.vBlue`）、差し戻し・依頼「↩ 」（`Pal.vOrangeText`）、保留「– 」（`Pal.comment`）、未判断「○ 」（`Pal.comment`）。行を選ぶと、既存の `.decl` の扱い（`railActivated` → `code.goTo(fileLine:)` → `spec.select(line:)`）で、ページのそのカードへ移る。
- **ヘルプ**（`openHelp`、`Sources/App.swift:1037-1046` の行の表）: 03 の 3.3 が足す 3 行の最後 `("f  >  <  H  L", …)` の次に 1 行足す: `("a  d  u", "レビュー: 承認 / 差し戻し・依頼 / 保留（もう一度で外す）")`。README の「既定のキー」の表にも同じ順で入れる。

### 8.9 記録がないとき

記録が無いものを「検証済み」と表示しない。ページは次のようになる。

1. **知らせ K2。** 触れた画面のうち、有効なプラットフォームのどれかで「実行の記録が最新」かつ「ミューテーションテストの記録が最新で完了している」でないものごとに 1 件。文:
   「{画面の題}: 検証の記録が足りない — {プラットフォームごとの文を「、」で}。この部分は未計測として扱う。`jsonui-test verify run` と `jsonui-test verify mutate` を実行すると判定できる。」
   プラットフォームごとの文（最初に当てはまるもの）:
   - 実行の記録が無い（`missing`）: 「{plat} 記録がない」
   - 実行の記録を読めない（`unreadable`）: 「{plat} 記録を読めない」
   - 実行の記録が古い（`stale`）: 「{plat} 記録が古い（入力ファイルのハッシュが記録と違う: {`changed` の先頭 2 つのファイル名}{残りがあれば「 ほか {k}」}）」
   - ミューテーションテストの記録が無い: 「{plat} ミューテーションテストの記録がない」
   - ミューテーションテストの記録を読めない: 「{plat} ミューテーションテストの記録を読めない」
   - ミューテーションテストの記録が古い: 「{plat} ミューテーションテストの記録が古い」
   - ミューテーションテストが途中で打ち切られた（`mutationComplete == false`）: 「{plat} ミューテーションテストが途中で打ち切られた」

   spec は読めるのにモデルを組み立てられなかった画面は「{画面の題}: 検証のモデルを組み立てられない。」（`skipped[その画面] > 0` なら続けて「この画面の実装ファイル {n} 件は判定していない。」）。spec を読めない画面は K5 だけを出し、K2 は出さない。
2. **項目。** spec の差分から作る項目（E・X・A）は、記録が無くても全部出る。注記の S が「未計測: …」になる。実装が変わった部品は N3、対応する部品の無い実装ファイルは N4 が項目にする。「テストが効いていない（既存）」（W1）は、検出が判定できないので出ない。「テストなし・失敗」のうち、テストが生成ファイルに無いこと（B1 の「テストのファイルにこの行のテストがない」）は、記録が無くても 02 のモデルが判定するので出る。
3. **確認が必要なコード。** 8.5.2 節の「未計測」の文になる。行は数えない。
4. **下の欄。** 部品の帯は「未計測」（`Pal.chromeLine`）。
5. **影響がない部品。** 要約は「未計測 {n}」。マークは灰色の枠。
6. **レビュー状況。** 「未計測の分岐・ケース {k} 件。」が出る。ボタンの規則は変わらない（判断するのは人）。

記録の置き場所そのものが無い（フォルダが無い）ときも、同じ扱いである。

## 9. 判断と `review.json`

### 9.1 判断

`VDecision` は 3 つ: `approve`（承認）、`fix`（差し戻し・依頼）、`hold`（保留）。キーは `a`・`d`・`u`、マウスはカードのボタン。同じものをもう一度押すと外れる。「差し戻し」と「依頼」の区別は項目の規則で決まり（8.3 節のボタンの表）、保存する値はどちらも `fix`。保留は「判断済み」に数える。

### 9.2 置き場所と形

`<state-dir>/review.json`。`seen.json` と同じフォルダ（既定 `~/.local/state/jui-codeview`、`--state-dir` で変わる）。フォルダは 0700、ファイルは 0600。判断と、05 の送信・マージの操作の記録（`"actions"`。00 の 8 節 I19・Q10）を入れる。

例（`JSONSerialization` の `[.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]` の実際の体裁。`<…>` の所は説明のための置き換え）:

```json
{
  "format" : "jui-codeview-review",
  "projects" : {
    "0123456789ab" : {
      "b||feat/register-409" : {
        "actions" : [
          {
            "arrivedAt" : "2026-01-15T03:05:40Z",
            "at" : "2026-01-15T03:05:12Z",
            "attempt" : 1,
            "chars" : 412,
            "code" : "ok",
            "commit" : "",
            "httpStatus" : 200,
            "id" : "<送信の id>",
            "items" : [
              "<項目のキー>"
            ],
            "sessionId" : "11111111-1111-4111-8111-111111111111",
            "state" : "arrived",
            "target" : "",
            "textSha256" : "<指示文の sha256>",
            "tip" : "<先端のコミット 40 桁>",
            "verb" : "fix"
          }
        ],
        "decisions" : {
          "3f2a9c0d1e4b5a6f7788" : {
            "at" : "2026-01-15T01:02:03Z",
            "cat" : "expected",
            "d" : "approve",
            "where" : "onSubmit › api.createUser = \"error_409\""
          }
        },
        "title" : "register: メールの全角対応",
        "updatedAt" : "2026-01-15T03:05:40Z"
      }
    }
  },
  "version" : 1
}
```

- `projects` のキーは `Project.id`（`seen.json` のキーと同じ）。その下のキーは `VChange.id`。`decisions` のキーは項目のキー（7.12 節）。
- `d` は `approve`・`fix`・`hold`。`at` と `updatedAt` は UTC の ISO 8601（秒まで）。`cat`（種類の id）、`where`（題）、`title` は、人がファイルを読むときのためのもので、ビューアは読み戻さない。
- `actions` は 05 の 4.4 の `VActionRecord` の配列（足した順）。項目の名前と意味は 05 が正。空のときはキーごと書かない。
- 書き出しは `JSONSerialization` の `[.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]` + 改行 1 つ（`.withoutEscapingSlashes` が無いと、id の `/` が `\/` と書かれる）。同じ中身なら同じバイト列になる。

### 9.3 読む

```swift
final class VReviewStore {
    let dir: String
    var writable: Bool            // false: 保存しない（下の 2 つの場合）
    var stamp: FileStamp?         // 最後に読んだ・書いたときのファイルの stamp
    func load()
    func decisions(project: String, change: String, keys: Set<String>) -> [String: VDecisionEntry]
    func count(project: String, change: String) -> Int
    func set(project: String, change: String, title: String, key: String, entry: VDecisionEntry?,
             cat: String, whereText: String, keep: Set<String>) -> Bool
    // 05 の 1.1 が求める 2 つ（00 の 8 節 I19）。プロジェクトは decisions・set と同じく引数で受ける
    func actions(project: String, changeKey: String) -> [VActionRecord]
    @discardableResult func setAction(project: String, changeKey: String, _ r: VActionRecord) -> Bool
}
```

**どのスレッドで呼ぶか。** `VReviewStore` の関数は全部メインスレッドだけで呼ぶ（中の辞書をキーなしで持つため）。レビューの組み立て（裏のスレッド）は `review.json` を読まず、判断は 8.1 節の手順 6 でメインスレッドが入れる。

- `load()`: ファイルを読み、`projects` を持つ。読むのは、起動時（`start`、`Sources/App.swift:359` の `loadSeen()` の隣）と、表示中がレビューのページのときの U3・U4（4.9 節）でファイルの stamp が `stamp` と違ったとき。
- ファイルが無い: 空。
- JSON として読めない、最上位がオブジェクトでない、`format` が違う、`projects` がオブジェクトでない: 空として扱う（読むだけのときは、ファイルに触らない）。
- `version` が 1 より大きい: 空として扱い、`writable = false`（新しい版の形式を壊さない）。知らせ K7:「review.json は新しい版の形式（version {n}）。この版では判断を保存しない。」
- `decisions(…, keys:)` は、`keys`（いまの項目のキー）にあるものだけを返す。キーが変わった項目の古い判断は、返らないことで無効になる。
- stamp の変化で読み直したときは、開いているレビュー全部の `decisions` を `decisions(…)` で入れ替え（**このウィンドウの中だけにある判断は残す**: 保存を断られた・書き込みに失敗した判断（知らせ K7 が出ているもの）は、ファイルに無いので、そのまま入れ替えると消える。**残すのは、保存できなかった判断だけ**: 判断を付けた時の保存が失敗した・断られたキーを `unsavedSet` に、取り消しの保存が失敗したキーを `unsavedUndo` に覚える（次に同じキーの保存が成功したら外す）。読み直しでは、ファイルの判断をもとに、`unsavedSet` のキーはメモリの判断を残し、`unsavedUndo` のキーは判断なしのままにする。**保存できた判断は、ファイルのとおりにする**（「ファイルに無いメモリの判断は全部残す」としない: 別のビューアが取り消した判断が、こちらでは消えなくなる）。10.1 節の作り直しのときの引き継ぎも同じ規則にする。作り直しが失敗した時は、保存できなかった判断と取り消しをタブが持ち、次にページができた時に同じ規則で入れる（8.1 節の手順 5・6））、表示中のページについて 8.7 節の `reviewDecide` の手順 4〜5 と同じ更新をする（もう 1 つのビューアでの判断が、10 秒以内に見える）。ページは作り直さない（10.1 節）。
- `actions(project:changeKey:)`: `projects[project][changeKey]` の `actions` を `VActionRecord` に読んで返す（読めない要素は飛ばす）。無ければ空。プロジェクトは表示中のものではなく引数で決める（送信の到着の確認は、利用者が別のプロジェクトに切り替えた後にも記録を書くため。`setAction` も同じ）。
- `writable` が偽になるもう 1 つの場合: シナリオの実行中で、`--state-dir` がコマンドラインに無いとき（既定のフォルダには書かない）。`Options` に `var stateDirGiven = false` を足し、`--state-dir` の枝（`Sources/App.swift:29`）で真にする。`writable = opts.scenario == nil || opts.stateDirGiven`。

### 9.4 書く

書くのは、判断を 1 つ変えるたびと、05 が `setAction` を呼ぶたび。その場で（メインスレッド、同期。ファイルは小さい）書く。`set` の手順（`setAction` も同じ手順で、5・6 だけが違う。返り値も `set` と同じで、書けなければ false。記録はメモリにだけ残る）:

1. `writable` が偽なら false を返す（判断はメモリにだけ残る）。
2. フォルダを作る（0700。`markSeen` と同じ）。
3. **ロックを取る。** `<state-dir>/review.lock` を `open(O_CREAT | O_RDWR, 0600)` し、`flock(fd, LOCK_EX | LOCK_NB)`。取れなければ 10 ms 待って取り直し、20 回で諦めて false（知らせ K7:「review.json を書けない（ほかの CodeView が書き込み中）。判断はこのウィンドウの中だけにある。」）。
4. **読み直す。** メモリの写しではなく、ディスクの `review.json` を読む。
   - 無い: 空から始める。
   - 壊れている（9.3 節の 3 番目の条件）: ファイルを `review.json.bad-<yyyyMMdd-HHmmss>`（ローカルの時刻）に改名し、`log("REVIEW state unreadable: moved to <名前>")`（標準エラー）。`review.json.bad-*` は新しい 3 つだけ残し、古いものを消す。空から始める。
   - `version` が 1 より大きい: `writable = false`、ロックを放して false。
5. **1 つだけ変える。** `projects[project][change]` を作り（無ければ）、`title`、`updatedAt = いま` を入れる。`set` は `decisions[key]` を入れる（`entry` が nil なら消す）。`setAction` は `projects[project][changeKey]` の `actions` のうち同じ `id` の要素を置き換え、無ければ末尾に足す。`updatedAt` を今にする。ほかのプロジェクト・ほかの変更・ほかのキーには触らない。
6. **片付け。** この変更の `decisions` のうち、キーが `keep`（いまの項目のキー）に無く、`at` が 30 日より前のものを消す（`setAction` のときは `keep` が無いので、この片付けはしない）。このプロジェクトの変更のうち、`updatedAt` が 90 日より前のものを消す（`actions` も一緒に消える）。`decisions` も `actions` も空になった変更は消す（`decisions` が空でも、`actions` が 1 件でもある変更は消さない）。1 つの変更の `actions` は新しい 20 件まで（`at` の古いものから消す）。
7. **原子的に書く。** `<state-dir>/review.json.tmp.<pid>` を `open(O_CREAT | O_WRONLY | O_TRUNC, 0600)` で作り、全部書き、`fsync`、`close`、`rename` で `review.json` に重ねる。途中で失敗したら一時ファイルを消して false（知らせ K7:「review.json を書けない（{errno の文}）。判断はこのウィンドウの中だけにある。」）。
8. ロックを放す（`close`）。`stamp` を更新する。**4 で読んだファイルが、メモリの写しと違っていた**（ほかのビューアが間に書いていた。4 で読む直前のファイルの stamp が、覚えていた `stamp` と違う）ときは、9.3 節の「stamp が変わったとき」と同じ読み直しを行う: 開いているレビューの `decisions` を、いま書いた 1 件を残して、読んだ内容で入れ替え、表示中のページを配置し直す。これをしないと、自分の書き込みで `stamp` が合ってしまい、ほかのビューアの判断がこのウィンドウに出ないままになる。true を返す。

シナリオの実行中は、05 は `setAction` を呼ばない（05 の 11.2）。呼ばれた場合も、上の 1 の `writable` に従う。

### 9.5 2 つのビューア・壊れたファイル・`seen.json`

- **2 つのビューアが動いているとき。** 書く前に必ず読み直し、変えるのは自分の 1 項目だけなので、別の項目・別の変更の判断は互いに消さない。同じ項目を両方で判断したら、後から書いた方が残る。もう片方は、次の読み直し（最大 10 秒後）でそれを表示する。
- **壊れたファイル。** 読むだけのときは空として扱い、ページは判断なしで出る。次に判断を書くときに、壊れたファイルを脇へ退けてから新しく書く（中身を黙って上書きしない）。
- **キーが変わった判断。** ファイルには 30 日残る。中身が元に戻れば（同じ文と同じ `content` になれば）、同じキーになり、判断も戻る。
- **`seen.json`。** レビューのコードは `seen.json` を開かない。`loadSeen`・`markSeen`（`Sources/App.swift:858-870`）は 1 文字も変えない。`seen.json` は `[String: String]` として厳密に読まれるので、そこへ判断を混ぜると既存の版が全体を空と読む。別のファイルにするのはそのためである。
- **ビューアが書くファイル**は、これで 2 つになる（`seen.json` と `review.json`。一時ファイル・ロックのファイル・退けたファイルは同じフォルダ）。README の「書くファイル（1 つだけ）」の節を書き換える（12 節）。

## 10. 状態と遷移

### 10.1 ページ

| 状態 | 見えるもの | 次へ |
|---|---|---|
| 読み込み中 | 題と「読み込み中…」。下の欄なし | 組み立てが終わる → 表示・消えた・失敗。前のページが無い時の `.gone` と、`.noCommit` は、タブを閉じる（8.1 節の手順 5）。世代番号が古い結果 → 捨てる |
| 表示 | 8.3 節の全部 | U3・U4 で下の「作り直しの条件」のどれかに当たる → 作り直し中。変更が一覧から消える → 消えた |
| 作り直し中 | 前のページをそのまま（操作できる） | 終わる → 表示（選択は項目のキーで戻す。L2 メタ 2 に「更新 …（項目 a → b、無効になった判断 k 件）」）。その間の判断は、新しいページに同じキーがあれば残る。失敗で終わる → 失敗（`review.json` に無い判断と知らせ K7 はタブが持つ。8.1 節の手順 5） |
| 消えた | 最後に作ったページ + 知らせ K6。`blockers` に「変更が見つからない」（ボタンは `.blocked`） | 同じ id の変更がまた現れる → 作り直し中 |
| 失敗 | 題と、理由の 1 行（`SF.body`、`Pal.wait`）と、その下の「しばらくしてから自動で読み直します。」の 1 行（`SF.body`、`Pal.comment`。`VReviewText.failedLater`。待ちの残りの秒は出さない）。タブが知らせ K7 を持つ時は、その下に知らせ K7 の文（`SF.body`、`Pal.fg`。8.1 節の手順 5）。理由の形は 2 つ。(1) 手順 1 と手順 3 の git、ツリーの読み取りの git の失敗は、`gitFailText(…, long: true)` の形（3.1 節の 7）: 「git が時間内に終わらなかった（{語}）」（`-2`）、「git の出力が大きすぎる（{語}）」（`-3`）、「git を起動できない（{語}）」（`-1`）、「git が失敗した（{語}、終了コード {n}）」（0 以外の終了コード）。(2) 手順 6 でモデルを作る間と、手順 7〜9 で記録を読む間の、記録の置き場所の rev-parse の失敗（02 の 8.4.1 の 8）は、「git からの読み取りに失敗しました（…）」の形で、かっこの中は `gitFailWhat` の「rev-parse、時間切れ」（`-2`）、「rev-parse、起動できない」（`-1`）、「rev-parse、出力が大きすぎる」（`-3`）のどれか（置き場所の rev-parse では終了コードは答えなので、「終了コード n」はここに出ない） | そのタブのキーの待ち（02 の 8.4.1 の 8。失敗が続くたびに 30・60・120・240・480・600 秒）が終わった後の最初の U4（そのタブが表示中で、ウィンドウが最前面にあり、組み立ての途中でない時だけ）で作り直す。作り直す間、理由の行は出したままで、「読み込み中…」には戻さない。変更が一覧に無くても、タブが持つ変更（`CodeDoc.reviewChange`）で確かめ直す（8.1 節の手順 4）。結果は、表示（タブが持っていた、`review.json` に無い判断と知らせ K7 を入れる。8.1 節の手順 6）、失敗（理由の行を新しい文に替える。タブが持っているものはそのまま）、確かめ直しが `.gone` ならタブを閉じる（表示中の時だけ 8.1 節の手順 3 の文書を出す）、`.noCommit` ならタブを閉じる（表示中の時だけ「まだコミットがありません」の文書を出す）。裏にあるタブは作り直さず、表示された後、待ちが終わっていれば最初の U4 で作り直す（戻る・進むで表示した時を除く）。一覧から同じ変更をもう一度開いた時と、戻る・進む（`[` `]`、マウスのボタン 5）で、開いている失敗したタブへ戻った時は、待ちが終わる前でも、タブはそのままで、すぐ作り直す。一覧で変更が動いても（新しいコミット）、待ちは縮めない。ほかのプロジェクトのタブは、そのプロジェクトに戻ってから読み直す。タブを閉じて開き直すと、読み込み中から（タブが持っていた判断も無くなる） |

**作り直しの条件**（表示中のレビューのページ 1 つについてだけ見る）:

1. 一覧を入れ替えた後（4.9 節の 6）、その変更の `before`・`tip` が変わった。
2. 未コミットの変更: G24 と G19 を実行し、変更ファイルを stat して、7.1 節の手順 12 と同じ署名を作る。`workSig` と違う（すでに変わっているファイルをさらに編集したときも、stamp が変わるので当たる）。その変更のフォルダに `.git` が無ければ、G24・G19 を実行しない（上のリポジトリを読まないため）。その時、ページに知らせ K6 がまだ無ければ、作り直しが要るものにしてすぐ作り直す。確かめ直し（7.1 節の 1）は stat だけで `.gone` を返し、git を起こさないので、ページは一覧の読み直しを待たずに「消えた」になる（K6 と送る操作の止め）。
3. 触れた画面のモデルごとに `VStore.isStale(model)`（02 の 8.4。レビューのモデルは `cacheKey` が空なので、`deps`（記録のファイル、ディスクから読んだ入力など）の stat と `subGits` だけを見直す。一覧の署名と `gitFiles` は比べない。作業ツリーの変化は条件 2 の署名が見る）が真を返した。

`review.json` の stamp が変わったときは作り直さず、判断だけを入れ替える（9.3 節）。

サブモジュールの変更のページで、サブモジュールの外にある画面の spec（3.3 節の 1。開いているチェックアウトの作業ツリーから読む）が読めずに知らせ K5 になった画面は、モデルが無いので条件 3 で聞かれず、条件 1・2 もその spec を見ないため、spec を直しても、変更が動くかタブを開き直すまで K5 のままである（今回は扱わない）。

「無効になった判断」= 作り直す前に判断のあった項目のキーのうち、新しいページに無いものの数。

裏のタブのレビューは、表示されたときに `reviewStale` を見て作り直す。U4 で変更が動いたとき、裏のタブの変更は `reviewStale` に足すだけにする。

### 10.2 項目の判断

```
未判断 ──a──▶ 承認 ──a──▶ 未判断
未判断 ──d──▶ 差し戻し・依頼 ──d──▶ 未判断
未判断 ──u──▶ 保留 ──u──▶ 未判断
承認・差し戻し・依頼・保留 ──別のキー──▶ そのキーの判断（付け替え）
どの判断 ──項目のキーが変わる（7.12 節）──▶ 未判断（前の判断は review.json に 30 日残る）
```

### 10.3 一覧の変更

| 起きたこと | 一覧 |
|---|---|
| ブランチにコミットが増えた | 同じ行のまま（id は同じ）。題・コミット数・時刻が変わる。「新」が付く |
| ブランチがベースに取り込まれた | 行が消える（`n == 0`、または G9 が「取り込み済み」） |
| ブランチが消えた | 行が消える |
| worktree ができた・消えた | `worktree` の札が付く・外れる（遅い署名が変わる。最大 60 秒後）。未コミットの変更の行が現れる・消える |
| メインのチェックアウトが別のブランチへ移った（T が変わった） | 候補が変わるので、全部のブランチを調べ直す（キャッシュの署名の候補の名前が変わる）。未プッシュのコミットの行は新しい T のものになる |
| T をプッシュした（上流が T に追いついた） | 未プッシュのコミットの行が消える（G25 の出力が変わり、速い署名が変わる） |
| ベースが進んだ | `before` が変わりうる。開いているページは作り直し |

## 11. 境界の場合

| 場合 | 動き |
|---|---|
| プロジェクトのルートが git のリポジトリでない | G4 が失敗 → 一覧に「git が応答しません（このリポジトリ: 失敗（for-each-ref、終了コード 128））」。変更は 0 件。既存の機能は変わらない |
| ブランチが T だけで、T が上流と同じ | 「レビュー待ちの変更はありません」 |
| ブランチが T だけで、T が上流より進んでいる | 未プッシュのコミット（T）の行が 1 つ |
| メインのチェックアウトが detached で、origin/HEAD も無い | 「ベースが決まりません（…）」。未コミットの変更の行は出る。未プッシュのコミットは出ない |
| 未コミットの変更のあるチェックアウトに、まだコミットが無い（例: `worktree add --orphan` で作った worktree にファイルをステージした） | 変更の行は一覧に出る（増減は 0。4.6 節の 2）。開くと、ページは作らず、「このチェックアウトにはまだコミットがありません。最初のコミットの後に、変更のページを開けます。」の文書を出して、タブを閉じる（7.1 節の手順 1、8.1 節の手順 5）。タブが残らないので、U4 は何も繰り返さない。HEAD を解決できない時も同じ |
| ベースと共通の祖先が無いブランチ | 一覧に出さない（`unrelated` に数えるだけ） |
| コミットはあるが差分が空のブランチ（打ち消し合うコミット） | 一覧に出る。ページはファイル 0 件・項目 0 件、「この変更は、JsonUI の画面に関係するファイルを含まない。」 |
| ブランチがベースを取り込むマージを含む | merge-base が取り込んだ所まで進むので、差分はブランチ自身の分だけになる |
| ブランチ名に `\|` がある | id は先頭から 2 つの `\|` だけで分ける（`split(separator: "\|", maxSplits: 2, omittingEmptySubsequences: false)`）。3 つ目の要素がブランチ名 |
| 同じ名前のブランチが一番上とサブモジュールにある | id の `repo` が違うので別の変更 |
| 新しい画面（前のツリーに spec が無い） | `specAdded`。行は全部「分岐の追加」。部品は全部「新規」 |
| spec を消した | E9 が 1 件。その画面のほかの項目は作らない |
| 後の spec が JSON として読めない | 知らせ K5、`blockers` に「spec を読めない: {rel}」。その画面の差分とモデルは無い。その画面だけに対応する実装ファイルは項目にせず、数を K5 に出す（7.6 節の手順 3） |
| 前の spec が読めない（ベースで壊れていた） | 知らせ K5（`rel` の後ろに「（変更前）」）、`blockers` に同じ文。差分は作らない |
| sub spec だけが変わった | 親の画面が触れた画面になる。親が見つからなければ、その sub を 1 つの画面として扱う |
| `texts.yaml` だけが変わった | その画面は触れた画面。`{"md": …}` で引く `intent` が変われば X4。行の `notes` と説明の文の変更は項目にしない |
| app contracts spec だけが変わった | その spec の画面（`_app`）1 つ。モデルは同じアプリの画面から借りる（7.2 節）。アプリに画面が無ければ、モデルなし（K2 に「検証のモデルを組み立てられない」）で、差分の項目（E10・E13・X4・A3）は記録なしの形で出る |
| 1 つのメソッドに 500 行を足した | 行ごとに「分岐の追加」。300 件で切り、`overflow`、ボタンは `.blocked` |
| 変更ファイルが 20,000 を超える | 先頭 20,000 件、知らせ K3、ボタンは `.blocked` |
| バイナリのファイル | numstat は 0, 0。役割 `other`。開くと「バイナリ — 表示しません」（8.5.3 節の 5） |
| サブモジュールの指す先だけが変わった（上のリポジトリの差分に gitlink） | そのパスは役割 `other` の 1 行。開くと G21 の塊の 2 行（`-Subproject commit …`・`+Subproject commit …`）が出る |
| アプリがサブモジュールの中にあり、変更が一番上のリポジトリのもの | 記録の入力のうちサブモジュールの中のファイルは、上のツリーの gitlink の指すコミットから読む（3.3 節の規則 3）。そのオブジェクトがサブモジュールのリポジトリに無ければ「無い」= 記録は古い（未計測） |
| アプリのプラットフォームのルートが 3 つとも nil | 役割の判定（7.2 節の「プラットフォームのソースの下」）だけ、`app.dir` を 3 つのルートとみなして行う。プラットフォームは拡張子で決める |
| JsonUI のアプリが無いリポジトリ | 役割は全部 `other`。項目 0 件。コードのファイルは知らせ K8 に出る |
| 記録の JSON が壊れている・`version` が違う | 02 のモデルが `unreadable` として扱う → 未計測（8.9 節） |
| 記録が別の版の実装のもの（古い） | 未計測。N3・N4 が項目にする |
| トランスクリプトのフォルダが無い | 作成セッションはトレーラーがあっても決まらない（`isAI` は真）。依頼内容は「依頼内容は見つからない（作成したセッションが分からない）」 |
| 依頼の指示がトランスクリプトの末尾から 32 MB より前にある | 「依頼内容は見つからない（トランスクリプトの末尾から 32 MB を読んだが、見つからない）」 |
| 作成セッションが、最初のコミットの前に指示を受け取っていない（ほかのセッションが作ったコミットを引き継いだ） | 「依頼内容は見つからない（最初のコミットより前の指示がない）」 |
| viz が無い | 一覧の点は灰色（作成セッションが決まっていれば）。セッションの題はトランスクリプトから |
| 開くときに、一覧の情報が古い（先端が動いていた） | 7.1 節の手順 1 が、その 1 本を調べ直してから組み立てる |
| 組み立ての途中でブランチが動いた | sha を固定しているので、ページは混ざらない。次の U4 が動いたことを見つけ、作り直す |
| 組み立ての途中で作業ツリーが変わった（未コミットの変更） | `workSig` は組み立ての最後に取るので、次の U4 の確認（10.1 節の作り直しの条件 2）で違いが分かり、作り直す |
| ブランチを rebase した（中身は同じ） | sha は変わるが、文と `content` が同じ項目のキーは同じ。判断は残る |
| ページを開いたままブランチがマージされた | 状態「消えた」（10.1 節） |
| `review.json` が壊れている・新しい版・書けない・ほかのビューアが書き込み中 | 9.3〜9.5 節 |
| 保存できなかった判断（知らせ K7）があるページの作り直しが失敗した | 失敗の間も、その判断と取り消し、知らせ K7 はタブが持つ（失敗が続いても）。失敗の間も、ページの理由の行の下に K7 の文が出る。次にページができると、新しいページに同じキーがある判断だけが戻り、K7 も出る（8.1 節の手順 5・6、9.3 節）。失敗の間にタブを閉じた時と、確かめ直しが `.gone`・`.noCommit` でタブが閉じた時は、一緒に無くなる |
| 同じ変更を 2 つのタブで開く | 起きない（`pageKey` が同じなので、同じタブへ移る） |
| ウィンドウが狭い（ページの幅 412 未満） | `W` は 360 で止まり、右が切れる（既存の表示と同じ）。カードの中は折り返す |
| シナリオ（画面外のウィンドウ） | クリックは届かないので、シナリオはキーと関数の直接の呼び出しで動かす（既存の決まり） |

## 12. 既存コードの変更点

行番号はビューアの HEAD のもの。「足す」は既存の動きを変えない追加、「変える」は既存の行の書き換え。03 の 2.3 が同じ行に足すもの（`pageKey`・`PagePos`・入口の呼び出し）は 03 が入れ、この章はその先の関数の中身を書く。同じ行を 2 つの章が変えるところは、下の表に「03 と 1 つの変更」と書いた。

| ファイル:行 | 対象 | 変更 |
|---|---|---|
| `Sources/VerifyHooks.swift` | 03 の 2.10 のフック | ファイルの中身を差し替える: V2 の空の 9 つを消し、同じ名前と形で中身を置く（1.1 節、1.2 節） |
| `Sources/Base.swift:102`・`:246` | コメント | 変える: 「ワークツリー」を `worktree` に（00 の 8 節 I21） |
| `Sources/Base.swift:324` の後 | — | 足す: `GitOut`、`gitRead`、`gitFailText`（3.1 節） |
| `Sources/Nav.swift:554`・`:665` | 札 | 変える: `chipRun("ワークツリー")` を `chipRun("worktree")` に（I21。既存の静止画のその文字が変わる。00 の 7.2） |
| `Sources/Code.swift:595` | 時系列の注記 | 変える: 「コピー・ワークツリーの編集なので、…」を「コピー・worktree の編集なので、…」に（I21） |
| `Sources/App.swift:5-47` | `Options` | 足す: `var stateDirGiven = false`、`var transcriptsDir: String?`、`var noActions = false`（`case "--no-actions": o.noActions = true`。05 の 2.2 と同じ 1 つの定義。V3 だけの版でも読む）。`--state-dir` の枝（`:29`）で `stateDirGiven = true`。枝を足す: `case "--transcripts-dir": o.transcriptsDir = Viz.expand(v())`。`AppDelegate.applicationDidFinishLaunching` の中、`c = MainController(opts)` の前で、`opts.transcriptsDir` が nil でなければ `transcriptsRoot` に入れる（1 か所だけ。10 の 3 節の表） |
| `Sources/App.swift:229-264` | `MainController` のプロパティ | 足す: 8.1 節の `reviews`・`reviewGen`・`reviewStale`・`reviewStore`。`reviewStore` は `init`（`:272`）で `VReviewStore(dir: o.stateDir, writable: o.scenario == nil \|\| o.stateDirGiven)`。`actions.onChange` の受け口は V4 が足す（05 の 2.2。8.6 節） |
| `Sources/App.swift:359` | `start` | 足す: `self.reviewStore.load()`（`loadSeen()` の次の行） |
| `Sources/App.swift:384-389` | `selectProject` | 変える: 裏のブロックの順番を `p.loadCheckouts()` → `p.loadAI(forcedDay: self.opts.day, viz: sessions)` → `SKIP_REL` の条件のまま `p.countRelated()` → `p.loadChanges(viz: self.viz, now: …)` に。`sessions` は、裏のブロックへ入る前の `DispatchQueue.main.async` の中で `self.viz.sessions` の写しを取る |
| `Sources/App.swift:442` | `updateStatus` | レビューの枝は足さない（03 の 2.3 が `reviewStatus(d)` を呼ぶ。8.8 節）。`.change` の文書（8.5.3 節）のためにだけ変える: `:463` の条件 `p.aiFiles.contains(d.rel) \|\| d.isDiff` を `p.aiFiles.contains(d.rel) \|\| (d.isDiff && d.diffKind != .change)` に変える。`:465-470` の switch に `case .change: s.add("  ·  変更の差分 \(d.hunkLines.count) 塊", Pal.comment, Fonts.ui)` を足す。`.change` の文書では git の状態（`git M` など。メインのチェックアウトの状態なので、この文書には当たらない）を出さない |
| `Sources/App.swift:494` | `caretChanged` | 足す: 先頭で `reviewSelectionChanged()`（8.4 節） |
| `Sources/App.swift:561-574` | `rebuildNav` の「変更」の枝 | 足す: `selectRel` が見つけられなかったときの `selectReviewRow(sel)`（6.4 節）。節の群は開かない |
| `Sources/App.swift:608` | `revealInNav` | 03 が足す `revealReviewInNav(d)` の呼び出しは、`rel` が空なら戻る guard（`:609`）**より前**に置く（03 と 1 つの変更。6.4 節） |
| `Sources/App.swift:657` | `navSelected` | 足す: `case .review`（6.4 節） |
| `Sources/App.swift:831` | `docChanged` | 足す: 末尾で、タブの無いレビューを `reviews` から外す（8.1 節） |
| `Sources/App.swift:840` | `setMode` | 足す: 「変更」に入るとき U2（4.9 節） |
| `Sources/App.swift:1037-1046` | `openHelp` | 足す: 03 の 3 行の後に 1 行（8.8 節） |
| `Sources/App.swift:1136` | `openInEditor` | 足す: `.change` の文書（8.5.3 節）では、リンクされた worktree の未コミットの変更ならそのチェックアウトのファイル（`changeDir + "/" + rel`。サブモジュールの接頭辞を外す）を開き、コミットのツリーの文書は警告音（ディスクにその中身のファイルが無い）。レビューのページは 03 の 2.3 の枝が `reviewLocation()` の場所を開く（8.8 節） |
| `Sources/App.swift:1147` | `copyLocation` | 変えない（03 の 2.3 が `reviewLocation()` を呼ぶ。8.7 節の `y`） |
| `Sources/App.swift:1157` | `toggleDiffView` | 変える: guard に `d.diffKind != .change` を足す |
| `Sources/App.swift:1236` | `handleKey` の Enter | 変える: `it.k == .file \|\| it.k == .change` に `\|\| it.k == .review` を足す |
| `Sources/App.swift:1309` | 5 秒のタイマー | 足す: `refreshStatusAsync(p)` を呼ぶ枝で、条件が合えば `refreshChangesAsync(p)` と、表示中のレビューの作り直しの確認（10.1 節）と `review.json` の stamp の確認（9.3 節）（U4） |
| `Sources/App.swift:1329` | `windowDidBecomeKey` | 足す: U3（4.9 節） |
| `Sources/Nav.swift:6` | `NavItem.K` | 足す: `review`。`NavItem` に `var changeId: String?` |
| `Sources/Nav.swift:469-471` | `changesRoots` | 足す: 引数 `review: VListInfo`。先頭で `reviewRoots` の行を入れる（6.1 節）。`p.ai` が nil のときも、その行は返す。呼び出し元（`Sources/App.swift:563`）は `reviewListInfo()` を渡す |
| `Sources/Model.swift:97` | `VizSession` | 足す: `var cwd = ""`。`:261-264` で読む（05 の 2.2 と同じ項目。1 つだけ） |
| `Sources/Model.swift:395` | `JApp` | 足す: `var parents: Set<String> = []` |
| `Sources/Model.swift:515` | `Place.worktree` | 意味を変える: 文字列は worktree の絶対パス（5.2 節 (d)） |
| `Sources/Model.swift:533-541` | `AIChanges` | 足す: 5 つのフィールド（5.2 節 (h)） |
| `Sources/Model.swift:560` の前 | — | 足す: `transcriptsRoot`（5.2 節 (a)。05 の 2.2 と同じ 1 つの変数） |
| `Sources/Model.swift:564-674` | `scanTranscripts` | 変える: 5.2 節 (b)〜(g) |
| `Sources/Model.swift:680-707` | `Project` | 足す: 4.1 節のプロパティ、`loadCheckouts()`、`changesInput(viz:now:)`、`loadChanges(viz:now:)`、`uncommittedChange(for:)`（7.14 節） |
| `Sources/Model.swift:815-841` | `countRelated` | 足す: `"screen_parent_spec"` を含む spec の id を `app.parents` に |
| `Sources/Model.swift:1154-1156` | `loadAI` | 変える: 引数に `viz`（セッションの写し）を足し、`scanTranscripts` に `dirs`・`worktrees` を渡す |
| `Sources/Code.swift:25` | `DiffKind` | 足す: `change` |
| `Sources/Code.swift:27` | `CodeDoc` | 足す: `var changeId: String?`、`var changeDir: String?`（8.5.3 節。`.change` の文書だけが使う） |
| `Sources/Code.swift:740-783` | `buildGitDiffDoc` | 変える: 塊の読み取り（`:748-778`）を `appendUnifiedDiff` に切り出す（動きは同じ）。足す: `buildChangeFileDoc`（8.5.3 節） |
| `Sources/Code.swift:1668-1670` | `CodePane.updateCrumb` | 変えない（03 の 2.3 の検証ページの枝がレビューのページも扱う。8.8 節） |
| `Sources/Code.swift:1683` | 同、差分の枝 | 足す: `case .change: view = "変更の差分" + （既存の git と同じ数え方）` |
| `Sources/SpecModel.swift:326-343` | `SItem` | 足す: `var key = ""`、`var press: (() -> Void)?`、`var parent = -1`、`var mouseOnly = false` |
| `Sources/SpecModel.swift:533` | `SpecVisual` | 足す: `var pane: VPane?`（8.4 節） |
| `Sources/SpecModel.swift:674-681` | `DB` | 足す: `case custom((SpecVisual, CGFloat, CGFloat, CGFloat) -> CGFloat)` |
| `Sources/SpecCanvas.swift:77-146` | `layoutDoc` | 足す: `case .custom(let f): y = f(self, x0, W, y)` |
| `Sources/SpecCanvas.swift:554-565` | `SpecCanvas.mouseDown` | 足す: `hit` の直後に `if let v, let press = v.items[i].press { host?.select(v.items[i].parent >= 0 ? v.items[i].parent : i, reveal: false); press(); return }` |
| `Sources/SpecCanvas.swift:630` | `SpecInspector.mouseDown` | 足す: 下の欄がレビューのとき（8.4 節） |
| `Sources/SpecCanvas.swift:661` | `SpecInspector.draw` | 足す: `v.pane` の枝（8.4 節。`textH`・`viewH` を入れる） |
| `Sources/SpecCanvas.swift:750` | `SpecHost.inspectorH` | 足す: `v.pane` の枝（8.4 節。03 の 2.3 の枝より前）。`layout`（`:771`）で `inspDiv` を隠す |
| `Sources/SpecCanvas.swift:825` | `SpecHost.order` | 変える: 絞り込みに `&& !v.items[$0].mouseOnly` を足す |
| `Sources/SpecCanvas.swift:880` | `SpecHost.activate` | 足す: `kind == "fold"` の行の次に、`if let press = it.press { press(); return }`、表示中がレビューなら `controller.reviewEnter(it)` で戻る |
| `Sources/SpecApp.swift:117` | `specJump` | 足す: 先頭で、表示中がレビューなら `reviewJump()` で戻る |
| `Sources/SpecApp.swift:163` | `peekSpecItem` | 変える: 表示中がレビューなら、題を 8.3 節の「`w` の題」にし、「（JSON 行 n）」を付けない |
| `Sources/Scenario.swift:86-109` | `steps` | 足す: `case "REVIEW": reviewStills { self.ready() }`、`case "REVIEW0": ready()` |
| `tools/measure.py:21` | `STATE` | 変える: `STATE = os.environ.get("MEASURE_STATE") or os.path.join(BUILD, "state")`（13.1 節。`mem.txt` をアプリの `--state-dir` と同じ場所に書くため。指定しないときの動きは変わらない） |
| `scenarios.example.json` | — | 足す: `"REVIEW": { "change": "b\|\|feat/example", "uncommitted": "w\|\|.", "codeRow": 0 }` |
| `README.md` | 起動の表 | 足す: `--transcripts-dir DIR`（トランスクリプトの置き場所。既定 `~/.claude/projects`。試験用）。`--state-dir` の説明を「seen.json と review.json を置く場所」に |
| `README.md` | キーの表 | 足す: `a` `d` `u` の行（03 の 3 行の後。8.8 節） |
| `README.md` | 「書くファイル（1 つだけ）」 | 変える: 見出しを「書くファイル」にし、`review.json`（9.2 節の形、いつ書くか、シナリオでは `--state-dir` があるときだけ）を足す |
| `docs/dev/measure.md`（README の「計測」の節から移した） | 計測 | 足す: `tools/run-review.sh`、`MEASURE_STATE`、使い捨てのリポジトリの説明（13 節） |

03 がページの種類・タブのキー・履歴・押せる項目に足す仕組みと、この章の足し物（`SItem.press`・`mouseOnly`・`parent`、`DB.custom`、`VPane`）は、どちらか先に入れた方の形に合わせて 1 つにする。この章が要るのは、(1) クリックと Enter で動く閉包を項目に付けられること、(2) `j`・`k` で止まらない項目を作れること、(3) ファイルでないページがタブと履歴に載ること、の 3 つである。

## 13. シナリオと受け入れ試験

試験は、スクリプトが作る**使い捨てのリポジトリ**の上だけで行う。本物のリポジトリ、本物のトランスクリプト、本物の viz、既定の state のフォルダ（00 の 7.2）には触れない。この章の試験の fixture は、共有の試験用アプリ（`verify-app`）とは別に、前と後の 2 つのツリーが要るのでスクリプトがコミットを積んで作る（09 の 1 節の表の 4）。

### 13.1 道具

| 物 | 役目 |
|---|---|
| `tools/review-fixture.py --variant <名前> [--inputs <N>]` | `build/fixtures/review/` に、git のリポジトリ、worktree、記録、トランスクリプト、シナリオの設定を作り、最後に、作った物のパスと期待値（`<F>`・`<s+>`・`<s−>`・`<L409>`・`<N199>`）を JSON 1 行で出す。変種 `again`・`edit` は、前の変種が作った物を消さずに足す（`again` は何もしない、`edit` は 13.5 節の c7 を足す）。ほかの変種は、`build/fixtures/review/` を消して作り直す。`--inputs N` は 14.1 節の試作だけが使う |
| `tools/review-fixture.py --check <名前>` | `build/results.jsonl` のうち `scenario == "REVIEW-<名前>"` の最後の行の `lines`（ビューアの標準出力の行）と、`build/logs/REVIEW-<名前>.err`（標準エラー）を、期待値と比べる。標準エラーのうち `ACTION ` で始まる行は、送信・マージのログ（05 の 3.5。いつも標準エラーにも出る）なので、ここでは比べない。シナリオの実行中は同じ行が標準出力にも出るので、**標準出力の `ACTION ` で始まる行は、全部を期待値と比べる**（期待しない変種に 1 行でも出れば落とす。`ACTION fix begin`・`ACTION fix dialog` だけを比べる形にしない: 押していないのに `ACTION merge exec` や `ACTION … post` が出ても通ってしまう）。例外は、ページがマージの方式を判定するたびに出る `ACTION merge flow kind=<local|pull-request|unreadable> matches=<数>` の 1 種類だけで、これは比べない。それ以外の行は、1 行でもあれば期待値と比べる。違えば `REVIEW CHECK FAIL <名前>: <行の種類>: expected <…> got <…>` を出して終了コード 1。合えば `REVIEW CHECK OK <名前> (<行数> lines)`。シナリオの起動では、keys.json を読まない知らせの 1 行（`KEYMAP read=off path=-`、03 の 3.5.6）が標準エラーに出る。これはエラーではない。ほかの KEYMAP の行は赤。既定の state のフォルダの確かめ（13.4 節）のため、`run-review.sh` は `--variant` と `--check` の両方に環境変数 `REVIEW_HOME`（その実行の HOME。下の「ビューアの呼び出し」）を渡す。`--check` は、それが無いとき（`--variant` の時に無かったときも）と、`build/fixtures/review-home/` の直下のフォルダでないときに落ちる。手で使い捨てのリポジトリを作るだけの `--variant` には要らない |
| `tools/run-review.sh [--with-actions]` | `./build.sh` の後に流す。13.5 節の変種を表の順に（`fresh`（環境変数 `REVIEW_TABCLOSE=1`）→ `again` → `edit` → 以降は作り直し。`fresh` の系列の後に、`norecords`〜`newer`、`foreign`、`unpushed`、`broken`、`request-page`、`request-agent`、`request-peer`、`untracked`、`open-worktree`、`open-nested`、`sub`、`g1fail`、`gitfail`、`gitfail-noscreen`、`gitfail-two`、`gitfail-run`、`late`、`merge`、`failed-gone`、`nocommit`、`failed-keep`、`rebuild` の順）: その実行の HOME を空にして作り直す → 作る → `tools/measure.py REVIEW …` → `--check`。`press` と `acted` は V4 の後のビルドだけで流す（引数 `--with-actions` のときだけ。最後に作り直しで流す）。全部合えば、13.6 節の計測と 13.7 節の静止画を撮り、最後に `REVIEW ALL OK` |

`tools/review-fixture.py` の安全の決まり:

- 出力先は `build/fixtures/review/` で固定（`build/` は git に入らない）。消すのは、その realpath がビューアのリポジトリの `build/fixtures/` の下にあるときだけ。
- git は、環境変数 `GIT_CONFIG_GLOBAL=/dev/null`・`GIT_CONFIG_SYSTEM=/dev/null`、引数 `-c user.name=fixture -c user.email=fixture@example.invalid -c commit.gpgsign=false -c core.hooksPath=/dev/null` で呼ぶ（利用者の設定・フック・署名を使わない。00 の 7.1）。作者とコミッターの時刻は `GIT_AUTHOR_DATE`・`GIT_COMMITTER_DATE` で同じ値に固定する。フィクスチャを作る git は、これらのほかは流す人の設定のまま（本物の HOME）で動く。
- ネットワークを使うコマンドは呼ばない。リモートは作らない（上流が要る変種は、ローカルのブランチを上流にする）。
- 記録の置き場所 `verify/<store key>/` の store key は、01 の 1.2 の式（git の共通ディレクトリの実パスと、そのリポジトリのルートから見たアプリのディレクトリ `app`）でスクリプトが計算する。

ビューアの呼び出し（`tools/run-review.sh` の中、変種ごと。`<名前>` は変種の名前。`$ROOT` はビューアのリポジトリの一番上で、スクリプトはこれをスクリプトの場所から作り、そこへ移ってから流す。パスはすべてこれを基準にする）:

```sh
HOME=$ROOT/build/fixtures/review-home/<名前> \
CFFIXED_USER_HOME=$ROOT/build/fixtures/review-home/<名前> \
GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null \
GIT_AUTHOR_NAME='CodeView Test' GIT_COMMITTER_NAME='CodeView Test' \
GIT_AUTHOR_EMAIL=test@example.invalid GIT_COMMITTER_EMAIL=test@example.invalid \
TZ=Asia/Tokyo \
SCENARIOS=$ROOT/build/fixtures/review/scenarios.json \
MEASURE_STATE=$ROOT/build/fixtures/review/state \
env -u JUI_VIZ_HOME -u XDG_STATE_HOME -u XDG_CONFIG_HOME -u JSONUI_TEST_VERIFY_DIR -u JSONUI_TEST_RESULTS_DIR \
python3 tools/measure.py REVIEW --roots $ROOT/build/fixtures/review/repo --no-viz --no-actions \
  --verify-dir $ROOT/build/fixtures/review/verify \
  --results-dir $ROOT/build/fixtures/review/results \
  --transcripts-dir $ROOT/build/fixtures/review/transcripts \
  --suffix=-<名前> --settle=1 --cpu=5
```

- `HOME`・`CFFIXED_USER_HOME`: 実行ごとの空のフォルダ `build/fixtures/review-home/<名前>`（`NSHomeDirectory` は `CFFIXED_USER_HOME` に従う）。スクリプトは変種の頭で、このフォルダを消して作り直し（基準はスクリプトの場所から作る。消す前に、`build`・`build/fixtures` がリンクでないことと、消すのが `build/fixtures/review-home/` の直下のフォルダであることを確かめる。変数は引用し、利用者のシェルの設定で分割や展開が起きないようにする）、同じパスを `REVIEW_HOME` で `review-fixture.py` の `--variant` と `--check` に渡す。ビューアの `~` がここを指すので、ビューアが既定の state のフォルダに書けば、この中に出る（13.4 節が見る）。実行ごとの空の HOME で起こすのは、ほかのプロセスが本物の HOME の下の共有の結果のフォルダ（`~/.local/state/jsonui-test/results`）に書くので、本物の場所を比べると、ビューアが何も書いていなくても落ちるため。`build/fixtures/review/`（sandbox）の中には置かない（中に置くと 05 の 11 節の門が閉じる）。13.6 節の `REVIEW0` と 13.7 節の静止画も、同じ環境で起こす。
- git の 6 つ: ビューアが自分で git を動かす変種（`--with-actions` の `press` など）のため。利用者の git の設定を読まず、作者とコミッターの名前とメールは中立の値にする。
- `CODEVIEW_BIN`・`SHOTS_DIR` は外さない（赤の見本などで、わざと別のビルドや別の静止画の置き場所を指すことがある）。設定されているときは、スクリプトが頭で `REVIEW note: CODEVIEW_BIN=<値>` のように 1 行ずつ出す。
- `env -u …`: viz のフォルダ（`JUI_VIZ_HOME`）、XDG の state と config（`XDG_CONFIG_HOME` の下には git の全体の除外・属性のファイルがある）、記録と結果の置き場所（`JSONUI_TEST_VERIFY_DIR`・`JSONUI_TEST_RESULTS_DIR`）の環境変数を外し、どれも本物の側を向かないようにする。
- `TZ=Asia/Tokyo`: 画面と行に出る日時はローカルの時刻（00 の 7.1）。期待値は日本時間で書いてある。
- `MEASURE_STATE`: `measure.py` は自分で `--state-dir <MEASURE_STATE>` を付け、静止画に入れる `mem.txt` も同じ場所に書く（12 節の `tools/measure.py` の 1 行）。ビューアの `--state-dir` を別に渡さない。
- `--results-dir`: 空のフォルダ（スクリプトが作る）。既定の画面テストの結果の置き場所を読ませない。
- `--verify-dir`: 記録の置き場所（00 の 8 節 I13。環境変数ではなくオプションで渡す）。

`scenarios.json`（スクリプトが書く）: `{"project": "<repo の絶対パス>", "day": "2026-01-15", "seen": "2026-01-14T00:00:00+09:00", "app": "app", "screen": "register", "REVIEW": {"change": "b||feat/register-409", "uncommitted": "w||../wt-feat", "codeRow": 0}}`（変種 `unpushed` は `REVIEW` に `"unpushed": "u||main"` を足す）。`day` があるので、「14 日より前」は 2026-01-16 の 0 時（日本時間）から数え、トランスクリプトの窓は 2026-01-15 の 0 時から今まで（5.2 節）。

### 13.2 使い捨てのリポジトリ（変種 `fresh`）

```
build/fixtures/review/
  repo/                                  git init（ブランチ main）
    README.md
    app/jui.config.json                  spec_directory・layouts_directory・api_directory、platforms は {"web": {"root": "web"}}
    app/docs/screens/json/register.spec.json
    app/docs/screens/layouts/register.json
    app/docs/api/openapi.json            POST /members の responses: 201・409・500・503
    app/web/src/viewmodels/RegisterViewModel.ts
    app/web/src/usecases/RegisterUseCase.ts
    app/web/src/repositories/UserRepository.ts
    app/web/src/helpers/PasswordStrength.ts
    app/web/src/helpers/EmailNormalizer.ts          （ブランチだけ）
    app/web/tests/unit/generated/register.branches.test.ts   （先頭に @generated の行）
    app/web/tests/unit/generated/jsonui-branch-runtime.ts
    app/web/tests/unit/branch-harness/register.ts
    app/web/tests/unit/contracts/PasswordStrength.contract.test.ts
  wt-feat/                               git worktree add ../wt-feat feat/register-409
  verify/<store key>/register.web.run.json、register.web.mutation.json
  results/                               空
  transcripts/<repo の絶対パスを符号化した名前>/11111111-1111-4111-8111-111111111111.jsonl
                                         （名前は `git -C repo rev-parse --show-toplevel` の出力の、英数字以外を `-` にしたもの）
  state/
  scenarios.json
```

コミットとブランチ（時刻は作者・コミッターとも同じ。日本時間）:

| ブランチ | コミット | 中身 |
|---|---|---|
| `main` | c1 `register: 会員登録の画面`（2026-01-10 09:00）、c2 `docs: README`（2026-01-10 10:00） | 下の「前」の spec と実装 |
| `fix/landed` | c2 を指す（`main` に取り込み済み） | 一覧に出ない（G6 で外れる） |
| `fix/cherry` | c1 から c6 `docs: README`（c2 と同じ差分、2026-01-10 10:30） | G9 が「取り込み済み」→ 一覧に出ない、`landed = 1` |
| `chore/old` | c1 から c5 `chore: 古い作業`（2025-12-01 09:00。`README.md` に、c2 とは別の 1 行） | 「14 日より前」の群 |
| `feat/register-409` | c2 から c3 `register: 409 でログイン画面へ案内`（2026-01-15 09:30）、c4 `register: メールの全角対応`（2026-01-15 09:40）。どちらも本文の最後に `Claude-Session: https://example.invalid/code/session_FIXTURE0000000000000001` | 下の「後」 |

`main` に上流は無い（未プッシュのコミットは出ない）。`wt-feat` には、コミットしていない編集が 1 つある: `app/web/src/viewmodels/RegisterViewModel.ts` の `onSubmit` の中（30 行目の後）に注釈を 1 行足す（+1 −0）。メインのチェックアウトはきれい。

spec の契約（画面 `register`、`metadata.platforms` は無い）。`when`・`then` は書いた順:

| | 前（c2） | 後（c4） |
|---|---|---|
| `onSubmit` の `branches` | 1: `{"data.email": ""}` → `{"data.emailError": "@register_email_required", "api": "none"}`<br>2: `{"state.submitting": true}` → `{"api.createUser": "not-called"}`<br>3: `{"api.createUser": "default"}` → `{"transition": "done"}`<br>4: `{"api.createUser": "error_409"}` → `{"data.emailError": "@register_email_taken"}`<br>5: `{"api.createUser": "error_500"}` → `{"data.retryVisibility": "visible"}`<br>6: `{"api.createUser": "error_503"}` → `{"data.retryVisibility": "visible"}` | 1〜3: 同じ<br>4: `{"api.createUser": "error_409"}` → `{"transition": "login"}`（c3）<br>5: `{"api.createUser": "error_503"}` → 同じ（位置が 6 → 5） |
| `onSubmit` の `excludedOutcomes` | 無い | `{"api.createUser": {"500": {"by": "unreachable", "reason": "サーバーは 500 を返さない"}}}`（c3） |
| `onEmailChanged` の `branches` | 1: `{"arg.value": ""}` → `{"data.emailError": ""}`<br>2: `{"arg.value": "a"}` → `{"data.emailError": "@register_email_invalid"}` | 1〜2: 同じ<br>3: `{"arg.value": "ａ＠ｂ"}` → `{"data.email": "a@b"}`、`notes` = 文「全角の英数字と記号は、半角に直してから検証する。」（24 文字）を 9 回つないだもの（216 文字）（c4） |
| `unitContracts` | `[{"target": "PasswordStrength", "cases": [{"name": "empty_is_none", "intent": "空なら強度なし"}]}]` | 同じ |
| `dataFlow` | `viewModel.methods`: `onSubmit`・`onEmailChanged`（`description` は書かない）。`useCases`: `RegisterUseCase`。`repositories`: `UserRepository`（`createUser`、`endpoint: "POST /members"`） | 同じ |

spec は 1 行に縮めずに書く（`showsPretty` が偽。行番号が G21 の行と合う）。`<N199>` は `notes` の先頭 199 文字（上の文を 8 回つないだものの後ろに「全角の英数字と」）で、画面には `「<N199>…」` と出る（H0）。

実装（Web だけ）:

| ファイル | 前 | 後 |
|---|---|---|
| `RegisterViewModel.ts` | 60 行。`onSubmit` は 20〜50 行（送信中の確認は 21〜22 行、`if (err.status === 500) {` の分岐先は 40〜43 行）。`onEmailChanged` は 52〜58 行 | c3: 36〜38 行を 3 行で置き換える（+3 −3）。c4: `onEmailChanged` に 2 行足す（+2 −0。範囲は 52〜60 行）。合計 +5 −3 |
| `EmailNormalizer.ts` | 無い | c4 で追加。24 行。クラス `EmailNormalizer`。`if (c === '＠') {` の分岐先が 9〜15 行、`if (s !== s.trim()) {` の分岐先が 17〜22 行 |
| 生成テスト `register.branches.test.ts` | 8 個の `it` | c3・c4 で書き換え（8 個の `it`: `onSubmit` 5、`onEmailChanged` 3） |

コードの合計は +29 −3（`RegisterViewModel.ts` +5 −3、`EmailNormalizer.ts` +24 −0）。spec の +／− とファイルの数はスクリプトが `git diff --numstat` で数えて期待値に入れる。

記録（スクリプトが、先端 c4 のファイルの sha256 で作る。形は 01 の 5.2 のスキーマ。パスは `repo/` からの相対パス）:

- `register.web.run.json`: `run.at` は `2026-01-15T01:00:00Z`。`inputs.files` は 10 個: `app/docs/screens/json/register.spec.json`（`spec`）、`register.branches.test.ts`（`generated-test`）、`jsonui-branch-runtime.ts`（`runtime`）、`branch-harness/register.ts`（`harness`）、`PasswordStrength.contract.test.ts`（`unit-test`）、実装 5 ファイル（`implementation`: `RegisterViewModel.ts`・`RegisterUseCase.ts`・`UserRepository.ts`・`PasswordStrength.ts`・`EmailNormalizer.ts`）。`tests` は 8 件とも `passed`（`failure: null`）、`expected` も同じ 8 件。`unit` は `PasswordStrength`・`empty_is_none` が `passed`。`scope.measured = true`、`real` は実装 5 ファイル。`extents`: `onSubmit`（method、20〜50、`contracted: true`、`armsTotal: 9`、`armsUnexecuted: 1`）、`onEmailChanged`（method、52〜60、true、4、0）、`EmailNormalizer`（helper、1〜24、**false**、3、2）、`PasswordStrength`（helper、true、4、0）。`unexecuted.measured = true`、`branches` は 3 件: `EmailNormalizer.ts` の 9:3〜15:4 と 17:3〜22:4（`if-then`、`precision: "arm"`、持ち主 helper `EmailNormalizer`）、`RegisterViewModel.ts` の 40:7〜43:8（`if-then`、`excerpt: "if (err.status === 500) {"`、持ち主 method `onSubmit`）。どれも `suppressed: null`。`responses`: `measured: true`、`openapi: [{"path": "app/docs/api/openapi.json", "sha256": <c4 の sha256>}]`、`ops`: `createUser`（`POST /members`、`viewModelMethod: "onSubmit"`）の 201・409・503 が `covered`、500 が `excluded`。
- `register.web.mutation.json`: `run.at` は `2026-01-15T01:10:00Z`。`inputs` は同じ、`complete: true`。`rows`: `onSubmit` の 1・3・4・5 と `onEmailChanged` の 1・2・3 が `detected: "yes"`、`onSubmit` の 2 が `"no"`（`mutantsTried: 3`）。`unit` は `"yes"`。`mutants` に、`RegisterViewModel.ts` の 21〜22 行・持ち主 `onSubmit`・`guard_off`・`survived` が 1 つ。

トランスクリプト（6 行。`sessionId` はどれも `11111111-1111-4111-8111-111111111111`）:

1. `{"type":"custom-title","customTitle":"会員登録の修正","sessionId":"…"}`
2. `{"type":"user","promptSource":"typed","origin":{"kind":"human"},"isSidechain":false,"timestamp":"2026-01-15T00:05:00.000Z","message":{"role":"user","content":"まず README を読んで、画面の構成を確かめて。"}}`
3. `{"type":"user","promptSource":"typed","origin":{"kind":"human"},"isSidechain":false,"timestamp":"2026-01-15T00:20:00.000Z","message":{"role":"user","content":"409 のときはログイン画面に案内して。\nメールは全角で入れても通るようにして。"}}`
4. `{"type":"bridge-session","sessionId":"…","bridgeSessionId":"cse_FIXTURE0000000000000001"}`
5. `structuredPatch` を持つ編集の行（`timestamp` は `2026-01-15T00:35:00.000Z`、`toolUseResult.filePath` は `<wt-feat の絶対パス>/app/web/src/viewmodels/RegisterViewModel.ts`）
6. viz のページからのプロンプト: `{"type":"user","isMeta":true,"promptSource":"system","origin":{"kind":"channel","server":"plugin:jui-viz:jui-viz"},"timestamp":"2026-01-15T00:45:00.000Z","message":{"role":"user","content":<3 行: channel の開始の行（source="plugin:jui-viz:jui-viz" sender="jui_viz_page"）、「テストも流して。」、channel の終わりの行>}}`

依頼内容の基準の時刻（5.4 節）は、ブランチの変更では c3 の作者の時刻（00:30Z）、未コミットの変更では行 5 の編集の時刻（00:35Z）。どちらも、それより前の最後の指示は行 3 で、行 2（それより前）と行 6（それより後）は採らない。

### 13.3 シナリオ `REVIEW` と状態の行

`reviewStills`（`Sources/VerifyReview.swift` の `extension Scenario`）の流れ:

1. `c.setMode(.changes)`。列挙が終わるのを待つ（0.1 秒ごとに `p.changesAt` を見る。20 秒で諦めて `REVIEW timeout list` を出し、手順 10 へ）。`reviewListState(ms)`（`ms` = `setMode` から列挙が終わるまで）。静止画 `REVIEW-1-list`。
2. `id = cfg.str("REVIEW.change")`。`p.changes` に無ければ `REVIEW missing <id>` を出して手順 9 へ。`c.openReview(id)`。`c.reviews[id]` ができるのを待つ（30 秒まで。過ぎたら `REVIEW timeout page <id>` を出して手順 9 へ）。`c.setFocus(.code)`。`reviewPageState("open")`。静止画 `REVIEW-2-page`。
3. 最初のカードを選ぶ。キー `a`、`reviewPageState("a")`。続けて `j` `d`、`j` `a`、`j` `u`、`j` `a`。`reviewPageState("all")`。静止画 `REVIEW-3-decided`。
4. `k` を 3 回（2 枚目のカードへ）。`d`（外す）、`reviewPageState("undo")`。`a`、`reviewPageState("merge")`。
5. 環境変数 `REVIEW_FOREIGN` があれば、ここで `review.json` に別の変更 `b||other` の判断 1 件をファイルへ直接書き足し（もう 1 つのビューアの代わり）、3 枚目のカードで `a`、`a`（外して付け直す。別のビューアの書き込みの後に 2 回書く）。
6. `reviewFileState()`。
7. 「確認が必要なコード」の `cfg.int("REVIEW.codeRow")` 番目の行を選び Enter。`REVIEW opened` の行。Esc、`[`。`REVIEW back` の行。
8. 3 枚目のカードを選び Enter。`REVIEW opened`。`[`。`REVIEW back`。
9. `cfg.str("REVIEW.uncommitted")` について手順 2 と同じに開いて待ち、`reviewPageState("uncommitted")`。静止画 `REVIEW-4-uncommitted`。`REVIEW.unpushed` があれば、同じく開いて `reviewPageState("unpushed")`。 環境変数 `REVIEW_TABCLOSE` がある時は、静止画 `REVIEW-4-uncommitted` の後で、`REVIEW.change` のタブ（裏にある）を `c.closeTab(_:)`（タブの × と同じ入口）で閉じ、`REVIEW tabclose …` の 1 行を出す（`reviewTabClose`）。閉じる前にそのタブが無ければ `REVIEW tabclose no tab <id>` を出す。
10. `done()`。

設定 `REVIEW` のキー: `change`・`uncommitted`・`codeRow`（と `unpushed`）のほかに、任意のキーを 4 つ持てる。

- `decide`: オブジェクト。キーは項目の種類 `cat`（7.8 節の種類の id。`VCategory.id`）か `"*"`、値は `approve`・`fix`・`hold`。
- `act`: `"primary"` だけ。
- `keys`: キーの名前の配列（語は 05 の 14.3 の `right`・`left`・`tab`・`enter`・`cmd-enter`・`esc`・`y`・`s`）。
- `pick`: 整数（送信先の一覧で選ぶ行。既定 0）。

`decide` があるときは、手順 3〜5 の代わりに次を行う: ページの項目を上から順に、`cat` がキーにあればその値、無ければ `"*"` の値、どちらも無ければ何もしない、で `reviewDecide` を呼び（`REVIEW decide …` の行が出る）、`reviewPageState("all")` を出す。続けて `act == "primary"` なら、下のボタンを選んで Enter（`reviewAction(r)`）。V3 だけの版では `REVIEW action <verb> (not in this build)` が出る。V4 の後は、確認ダイアログと送信先の一覧の進め方（`keys` を 1 度だけ順に送る、一覧が出たら `pick` 番目を選ぶ）は V4 が足す（05 の 2.2・14.3 の手順 4 と同じ止まり方）。その後は手順 6 から今のまま。`decide` が無ければ上の手順のまま。

手順 3〜5・7・8 は、手順 2 で開いたページに判断が 1 つも無いときだけ行う（手順 6 の `REVIEW file` の行は、いつも出す）。手順 8 は 3 枚目のカードで行う（13.4 の期待のとおり）。3 枚目のカードが `specLoc` を持たないとき（規則 N・B2 の項目。変種 `norecords`・`stale`）は、`specLoc` を持つ最初のカードで行い、1 つも無ければ飛ばす。判断が保存されているとき（変種 `again`・`edit`）は飛ばし、保存された判断をそのまま確かめる。項目が 0 件のページ（変種 `malformed`）でも手順 3〜5・8 は飛ばす（カードが無い）。確認が必要なコードの行が無いときは手順 7 を飛ばす。

`REVIEW0` は、プロジェクトを読み込んだだけ（ツリーのモード、何も開かない）で `ready()`。計測の基準に使う。

`reviewPageState(tag)` が出す行（この順）:

| tag | 出す行 |
|---|---|
| `open`・`uncommitted`・`unpushed` | `REVIEW page` 1 行 → `REVIEW records`（触れた画面のうちモデルのあるものごと、そのモデルの `platforms` ごと。`_app` の画面は `appRecords`）→ `REVIEW author` 1 行 → `REVIEW request` 1 行 → `REVIEW item`（項目ごと）→ `REVIEW rest`（L7 の箱ごと）→ `REVIEW code` 1 行（触れた画面が 1 つも無いときは出さない） |
| `a`・`all`・`undo`・`merge` | `REVIEW page` 1 行だけ |

`reviewListState(ms)` が出す行: `REVIEW list` 1 行 → 一番上の変更の行ごとに `REVIEW row`（6.3 節の 1〜3 の順。群の中の行は出さない）→ 群ごとに `REVIEW group`（`review:more`、`review:old` の順）→ 知らせの行ごとに `REVIEW note`。

状態の行（`say`。文字列は `'…'` で囲む。無い値は `-`）:

```
REVIEW list: changes=<n> unpushed=<n> uncommitted=<n> old=<n> landed=<n> unrelated=<n> skipped=<n> failed=<n> in <ms> ms
REVIEW row <i>: id=<id> title='<1 行目>' line2='<2 行目>' chips=<札を , で> badge='<右の欄>' new=<bool> faded=<bool> dot=<working|idle|ended|none>
REVIEW group: rel=<rel> title='<文>' rows=<n>
REVIEW note: '<知らせの文>'
REVIEW built <id> items=<n> overflow=<n> in <ms> ms
REVIEW page <tag>: change=<id> kind=<branch|uncommitted|unpushed> state=<loading|ready|gone|error> title='<題>' base=<名前> before=<7 桁> tip=<7 桁> ahead=<n> files=<n> code=+<a> −<d> spec=+<a> −<d> screens=<screenKey を , で> items=<n> overflow=<n> blockers=<n> notices=<VNotice.Kind の名前を , で> decided=<n> fixes=<n> button='<文言>' enabled=<bool> status='<ボタンの下の 1 行>' focus=<n>
REVIEW records: <screenKey> <platform> run=<missing|unreadable|stale|fresh> mutation=<missing|unreadable|stale|fresh>
REVIEW author: session=<UUID の先頭 8 桁> via=<trailer|agent|worktree|files|none> ai=<bool> title='<題>'
REVIEW request: kind=<human|vizPage|agent|none> chars=<n> truncated=<bool> at=<MM/dd HH:mm> head='<本文の最初の行の 40 文字まで。見つからなければ missing の文>' name='<依頼の種類の名前（ページに出す言葉）。ほかのエージェントからのメッセージで送り手の名前が分かるときは、かっこで付ける。種類が無ければ ->'
REVIEW item <i>: cat=<id> rule=<記号> state=<VState の名前> key=<20 桁> where='…' id='…' before='…' after='…' note='…' checks=['…', …] decision=<approve|fix|hold|->
REVIEW rest: screen=<screenKey> parts=<n> rows=<n> mark=<blue|orange|grey> text='<L7 の文>'
REVIEW code: total=<n> existing=<n> platforms=<…> unmeasured=<…> groups=[<種類>:<名前>[:<status>]:<plat>=<行数>[+<plat>=<行数>…], …] text='<説明の文>'
REVIEW decide <key> <approve|fix|hold|->
REVIEW action <fix|merge-request|merge> (not in this build)
REVIEW file: writable=<bool> json=<review.json を [.sortedKeys, .withoutEscapingSlashes] で 1 行に書き直したもの。無ければ ->
REVIEW opened: rel=<rel> kind=<diffKind> line=<行> overlay=<種類>
REVIEW back: view=<review|file|diff|…> sel=<SItem.kind>:'<題>'
REVIEW timeout list
REVIEW timeout page <id>
REVIEW missing <id>
REVIEW gitfail page=failed text=<文>
REVIEW gitfail page=ready
REVIEW gitfail calls <語=回数 を空白で>
REVIEW gitfail retry page=ready screens=<n> unreadable=<n> models=<n> place=<n>
REVIEW gitfail retry page=failed text=<文>
REVIEW timeout retry <id>
REVIEW failedgone a1 <結果>
REVIEW failedgone a2 listed=<0|1>
REVIEW failedgone a2w before built=<0|1> n=<n>
REVIEW failedgone a2w after built=<0|1> <結果> later=<0|1> n=<n>
REVIEW failedgone a2o built=<0|1> <結果> n=<n>
REVIEW failedgone a3 <結果> listed=<0|1>
REVIEW failedgone b1 <結果> listed=<0|1>
REVIEW failedgone b1w n=<n>
REVIEW failedgone b2 <タブと結果>
REVIEW failedgone c <タブと結果> calls rev-parse --abbrev-ref=<n> symbolic-ref -q=<n> wait=<n|->
REVIEW failedgone d <タブと結果>
REVIEW failedgone e <タブと結果> current=<id|->
REVIEW failedgone timeout <手順>
REVIEW failedgone timeout list <手順>
REVIEW nocommit tab=closed text=<表示中の文書の最初の行> calls rev-parse --verify=<n> diff=<n>
REVIEW nocommit timeout
REVIEW nocommit timeout list
REVIEW tabclose <id> was=1 open=<0|1> reviews=<c.reviews の数> current=<表示中のレビューのタブの変更の id か ->
REVIEW tabclose no tab <id>
REVIEW failedkeep a k0=<approve|fix|hold|-> k1=<approve|fix|hold|-> k7=<0|1> stored=<n>
REVIEW failedkeep a page=failed
REVIEW failedkeep a items=<n>
REVIEW failedkeep a lock=unavailable
REVIEW failedkeep b1 page=<failed k7=<0|1>|ready>
REVIEW failedkeep b2 page=<failed k7=<0|1>|ready>
REVIEW failedkeep <c|d|f> page=ready k0=<approve|fix|hold|-> k1=<approve|fix|hold|-> k7=<0|1> stored=<n>
REVIEW failedkeep <c|d|f> page=failed
REVIEW failedkeep <c|d|f> items=<n>
REVIEW failedkeep e page=<failed k7=<0|1>|ready>
REVIEW failedkeep e tabs=<n>
REVIEW failedkeep <手順> tab=closed
REVIEW failedkeep timeout [list ]<手順>
```

環境変数 `V_GITFAIL` がある時（`reviewGitFail`）: 一覧を待つ（20 秒で `REVIEW timeout list`）。`REVIEW.change` が一覧に無ければ `REVIEW missing <id>` で終わる。数え始めてページを開き、失敗したら `page=failed` と `calls` を出す（ページができてしまったら `page=ready`、30 秒で `REVIEW timeout page <id>`。この 2 つはそこで終わる）。続けて、失敗の規則を空にし、数え直し、時計（`VStore.clockSkew`）をそのタブの待ちが終わる 1 秒後へ進めて `reviewTick(force: true)` を 1 回呼び、同じ処理の中で時計を戻す。ページができたら `retry page=ready …`（`screens` は `_app` を除く画面の数、`unreadable` はそのうち spec を読めない数、`models` はモデルのある数、`place` は記録の置き場所の rev-parse の数）。また失敗したら `retry page=failed text=…`。30 秒で `REVIEW timeout retry <id>`。タイマーが `reviewTick` を呼ぶことは、この試験では比べない。

環境変数 `REVIEW_FAILED_GONE` がある時（`reviewFailedGone`。13.5 節の `failed-gone`）: 一覧を待つ（20 秒で `REVIEW timeout list`）。`REVIEW.change`（下の B）か `REVIEW.uncommitted`（下の W）が一覧に無ければ `REVIEW missing <id>` で終わる。git の失敗は、シナリオが手順ごとに入れ替える失敗の規則（`V_GITFAIL` と同じ形）だけで作り、リポジトリには何も書かない。手順は 10 で、行は全部で 12（a2w と b1 は 2 行ずつ、ほかは 1 行ずつ）。「一覧を 1 回」は、変更の一覧の読み直しを 1 回始めて、終わるまで待つこと。`reviewTick(force: true)` を呼ぶ前には、変更の一覧の読みが終わっていること（`p.changesBusy` が偽）を待ち、同じ処理の中で呼ぶ。a1: G11（`diff … --name-status`）を時間切れにして B を開く。a2: さらに G4 を時間切れにして一覧を 1 回。B が一覧にあるか（`listed`）を出す。a2w: 規則は a2 のまま。時計（`VStore.clockSkew`）を B のタブの待ちが終わる 1 秒前へ動かして `reviewTick` を 1 回呼び、同じ処理の中で時計を戻して、その呼び出しが始めた B の組み立ての数（`built`。`reviewGen` の増えた数）と、B のタブの待ちの n を出す（`before`）。続けて同じ処理の中で、時計を待ちが終わる 1 秒後へ進めて `reviewTick` を 1 回呼び、時計を戻す。結果を待ち、`built`、結果、失敗のページに「しばらくしてから自動で読み直します。」の行があるか（`later`）、n を出す（`after`）。a2o: 規則は a2 のまま。待ちが終わる前に、一覧から開くのと同じ入口（`openReview`、記録あり）で B を開き、同じ処理の中で、始まった B の組み立ての数（`built`）を見る。結果を待ち、`built`、結果、n を出す。a3: 規則を空にして `reviewTick` を 1 回。結果と、呼んだ直後の `listed` を出す。b1: a2 と同じ規則にし、B のページを作り直しが要るものにして（`markReviewStale`）、`reviewTick` を 1 回。結果を待ってから一覧を 1 回。その後、B のタブの待ちの n を出す（`b1w`）。b2: B のブランチの G5 を終了コード 1（解決できない）にして `reviewTick` を 1 回。c: 規則を空にして一覧を 1 回（B が一覧に戻る）。T の先端の G5 を時間切れにし、一覧の読み直しが終わり `p.changesBusy` が偽なのを見たのと同じ処理の中で数え始めて B を開く。結果が来たら数えるのをやめ、行の終わりに G23（`rev-parse --abbrev-ref`）と G3（`symbolic-ref -q`）の呼び出しの数を付ける。数えるのは、開いてから結果が来るまでの、プロセス全体の `gitRead` の呼び出し。その後に、B を開く前の B のタブの待ちの n（`VStore.retries` に B のキーが無ければ `-`）を `wait=` で付ける。d: G24 と G19 を「0 で出力なし」に、G18 を時間切れにして W を開く。e: G24・G19・G18 を「0 で出力なし」にして `reviewTick` を 1 回呼び、同じ処理の中で続けて B のタブを表示する。W の結果を待つ。`<結果>` は、タブが無くなっていれば `tab=closed notfound=<0|1>`（`notfound` は、表示中の文書の最初の行が「この変更は見つかりません…」の文なら 1）、失敗のページなら `page=failed`（a1 は続けて ` text=<文>`）、ページができていれば `page=ready`。`<タブと結果>` は、タブが無くなっていれば同じ `tab=closed notfound=<0|1>`、残っていれば `tab=open page=failed text=<文>` か `tab=open page=ready`。`current` は、表示中のレビューのタブの変更の id（レビューのタブでなければ `-`）。どの待ちも 30 秒までで、過ぎたらそこで終わる: `reviewTick` を呼ぶ前の待ちが終わらなければ `REVIEW failedgone timeout list <手順>`、手順の結果（一覧を 1 回、を含む）が来なければ `REVIEW failedgone timeout <手順>`。a3・b2・e の `reviewTick` は、時計をそのタブ（a3・b2 は B、e は W）の待ちが終わる 1 秒後へ進めて呼び、同じ処理の中で戻す。b1 の `reviewTick` は、ページのあるタブの作り直しなので、時計を動かさない。

環境変数 `REVIEW_NOCOMMIT` がある時（`reviewNoCommit`。13.5 節の `nocommit`）: 一覧を待つ（20 秒で `REVIEW timeout list`）。`REVIEW.uncommitted` が一覧に無ければ `REVIEW missing <id>` で終わる。変更の一覧の読みが終わる（`p.changesBusy` が偽）のを待ち（30 秒で `REVIEW nocommit timeout list`）、同じ処理の中で数え始めて、その変更を開く。タブが無くなったら、数えるのをやめて `REVIEW nocommit tab=closed …` を出す。開いてから 30 秒たってもタブがあれば `REVIEW nocommit timeout`。`text` は、その時に表示中の文書の最初の行（無ければ `-`）。`rev-parse --verify` は G5 の数、`diff` は、数えた語のうち `diff` で始まるものの合計。数えるのは、開いてからタブが無くなるまでの、プロセス全体の `gitRead` の呼び出し。追跡の表示は入れず、変更の一覧のモードにも切り替えない。

環境変数 `REVIEW_FAILED_KEEP` がある時（`reviewFailedKeep`。13.5 節の `failed-keep`）: 一覧を待つ（20 秒で `REVIEW timeout list`）。`REVIEW.change`（下の B）が一覧に無ければ `REVIEW missing <id>` で終わる。手順は 7 つで、1 つにつき 1 行を出す。a: B を開いてページを待つ。2 枚目のカードを承認にする（保存される）。続けて、シナリオが `<state-dir>/review.lock` を自分で開いて `flock(LOCK_EX | LOCK_NB)` で持つ（開けない・取れない時は `REVIEW failedkeep a lock=unavailable` を出して終わる）。1 枚目のカードを承認にし（保存は断られ、知らせ K7）、2 枚目のカードの承認を外す（取り消しの保存も断られ、ファイルには承認が残る）。b1: G11（`diff … --name-status`）を時間切れにする規則を入れ、B のページを作り直しが要るものにして（`markReviewStale`）、`reviewTick` を 1 回。b2: 規則はそのままで `reviewTick` を 1 回（失敗したタブの作り直しが、また失敗する）。c: 規則を空にして `reviewTick` を 1 回。d: B のページを作り直しが要るものにして `reviewTick` を 1 回。e: G11 を時間切れにする規則を入れ、B のタブを最後のタブとして閉じ（`close`。閉じた後にタブが残っていれば `REVIEW failedkeep e tabs=<n>` を出して終わる）、一覧から開くのと同じ入口（`openReview`、記録あり）で B を開く（組み立ては失敗する）。f: 規則を空にして `reviewTick` を 1 回。`reviewTick` を呼ぶ前には、変更の一覧の読みが終わっていること（`p.changesBusy` が偽）を待ち、同じ処理の中で呼ぶ。どの手順の `reviewTick` も、時計（`VStore.clockSkew`）を B のタブの待ちが終わる 1 秒後へ進めて呼び、同じ処理の中で戻す（待ちが無ければ時計は動かさない）。`vLastReviewFailure` が入れば失敗、`c.reviews` に前と別のページが入ればできた、とする。`k0`・`k1` はページの 1 枚目・2 枚目のカードの判断（無ければ `-`）。`k7` は、ページの知らせに「review.json を書けない（ほかの CodeView が書き込み中）。…」があれば 1。b1・b2・e で失敗した時は、失敗のページに同じ文の行があれば `k7=1`。`stored` は、ビューアが最後に読んだ・書いた `review.json` にある B の判断の数。ページはできたがカードが 2 枚より少なければ `items=<n>` を出して終わる。どの待ちも 30 秒までで、過ぎたら `REVIEW failedkeep timeout list <手順>`（一覧の待ち）か `REVIEW failedkeep timeout <手順>`（結果の待ち）で終わる。タブが無くなれば `REVIEW failedkeep <手順> tab=closed` で終わる。`a page=failed`・`items=`・`lock=unavailable`・`<c|d|f> page=failed`・`e page=ready`・`e tabs=`・`tab=closed`・`timeout` の行が出たら、13.5 節の 7 行と合わないので不合格。終わる時は、必ず規則を空にしてロックを放す。追跡の表示は入れず、変更の一覧のモードにも切り替えない。リポジトリには何も書かない。

- `REVIEW list` の数: `changes` = ブランチの変更のうち `old` でないもの、`unpushed`・`uncommitted` = その種類の変更の数、`old` = `old` のブランチの変更の数、`landed`・`unrelated`・`skipped` = `changesInfo` の値、`failed` = `changesInfo.failed` の件数。`in <ms> ms` は手順 1 の `ms`。
- `REVIEW page` の `button` はボタンの文言（05 の 1.3 の `label`。`.reviewOnly` のときは `-`）、`enabled` は押せるか（`verb != nil`）、`status` はボタンの下の 1 行（V4 の `actions.status(project:changeKey:)`。V3 だけの版と、無いときは `-`）。`files` は `VReview.files` の件数、`code`・`spec` は L2 の合計（0 でも数を出す）。
- `REVIEW item` の `state` は項目の `state`（nil は `-`）。`before` が nil なら `'-'`。
- `REVIEW back` の `sel` は、戻った後に選ばれている項目の `kind` と `title`。

戻る・進むでの選択の復元: `reviewAnchor(d)` は、カードなら項目のキー、ほかの項目なら `"#" + 通し番号` を返し、`openReview` は `item` が `#` で始まればその通し番号の項目を選ぶ（手順 7 で、コードの行に戻るため）。

### 13.4 期待する出力（変種 `fresh`）

`<…>` は実行ごとに変わる値で、`--check` は形（桁数、数字であること）だけを見る。それ以外は 1 文字ずつ比べる。`REVIEW page` の行の `…` は、その前の `REVIEW page open` の行と同じ部分（`decided` より前）を略したもの。`<F>`・`<s+>`・`<s−>`・`<L409>`・`<N199>` はスクリプトが自分で数えた値と比べる（13.1 節）。

```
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
```

数の出どころ（期待値を変えるときに確かめる所）:

- ブランチの変更の項目: E1（`onSubmit` の 5 が消え、500 の除外と組。G1 は 8.5.1 節の手順 4 が 40〜43 行を 500 の処理に分けたもの。C1 は `openapi.json` が 500 を定義しているため）、N1（`EmailNormalizer` は記録の `extents` にだけあり、`unitContracts` に無い）、X1（`onSubmit` の 4 の `then`）、W1（`onSubmit` の 2 は検出が `no`）、A2（`onEmailChanged` の 3）。`onSubmit` の 6 → 5 は位置だけの移動（`moved`）。
- 影響がない部品（ブランチ）: 画面（`noBranch`）、`RegisterUseCase`・`UserRepository`（記録の `scope.real` にあり、`byCallers`）、`PasswordStrength`（ケース 1 件、検証済み）。`onSubmit`・`onEmailChanged`・`EmailNormalizer`・`POST /members` は影響がある。
- 影響がない部品（未コミット）: `onSubmit` だけが影響がある。残りの 6 部品の行は、`onEmailChanged` の 3 と `PasswordStrength` の 1（どちらも、実装ファイルが変わって run の記録が古いので未計測）、`POST /members` の 4（OpenAPI の 201・409・500・503。201・409・503 は検証済み、500 は spec の除外で検証対象外）。API のレスポンスの鮮度は、画面の入力ではなく、記録の `responses.openapi` の一覧だけで決まる（02 の 6.7）。この変更は `RegisterViewModel.ts` だけを変え、OpenAPI のファイルは記録と同じなので、run が `stale` でも API の行は記録の値のままになる（初版はここを「記録が古いので未計測」として 7 と数えていた。02 が正）。マークは、未計測があるので灰色のまま。
- 確認が必要なコード: `EmailNormalizer.ts` の 9〜15 行と 17〜22 行（13 行。今回追加したファイルなので既存 0）、`RegisterViewModel.ts` の 40〜43 行（4 行、既存）、21〜22 行（2 行、既存）。

`--check` が、行の比較のほかに確かめること:

- `REVIEW file` の `decisions` は 5 件で、キーは `<k0>`〜`<k4>`、`d` は順に `approve`・`approve`・`approve`・`hold`・`approve`。`cat` は `excluded`・`unverified`・`expected`・`ineffective`・`added`。`actions` のキーは無い。
- 5 つのキーは 20 桁の 16 進の小文字で、互いに違う。
- `build/fixtures/review/state/` にあるのは `review.json`・`review.lock` と、`measure.py` が書く `mem.txt` だけ（`seen.json` は無い。シナリオでは `markSeen` は書かない）。
- `build/fixtures/review/repo` と `wt-feat` で、実行の前後の `git status --porcelain` と `git for-each-ref` と `git worktree list` の出力が同じ（ビューアは何も書いていない）。`repo/.git` の下に、名前が `.lock` で終わるファイルが無い。
- `build/fixtures/review/transcripts/`・`verify/`・`results/` の下のファイルの一覧と各ファイルの sha256 が、実行の前後で同じ。
- 既定の場所について、実行の前後で、あるかどうかと、あればその下のファイルの一覧と大きさと更新時刻が同じ（00 の 7.2）。前の状態は `--variant` が `snapshot.json` に残す（無ければ落とす）。見る場所は 2 組で、どちらも同じく厳しく比べる。(1) その実行の HOME（`REVIEW_HOME`。13.1 節）の、00 の 7.2 の既定の場所 `.local/state/jui-codeview`・`.local/state/jsonui-test`・`.local/state/jui-viz`・`.claude/projects`・`Library/Caches/jsonui-test`。前は 5 つとも無く（あれば `the run's home state folders existed before the run` で落とす）、後も無いこと（何かできたら落とす）。(2) 本物の HOME の `~/.local/state/jui-codeview` だけ。本物の `~/.local/state/jsonui-test` は比べない（ビューアの `~` はその実行の HOME なので、ビューアが書けば (1) に出る。本物の方には、ほかのプロセスが結果を書く）。これは、ビューアのコードがパスを `~` と `NSHomeDirectory` からだけ作る（どちらもその実行の HOME に従う）という決まりに頼っている。そのため `run-review.sh` は頭で `env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE -u GIT_COMMON_DIR -u GIT_OBJECT_DIRECTORY -u GIT_ALTERNATE_OBJECT_DIRECTORIES -u GIT_NAMESPACE -u GIT_PREFIX git -C "$ROOT" grep --untracked --no-exclude-standard -nE 'getpwuid|pw_dir|NSUserName|homeDirectory\(forUser|homeDirectoryForCurrentUser|NSHomeDirectoryForUser' -- Sources` を流し（追跡していないファイルと無視されているファイルも見る。`build.sh` は `Sources` の `.swift` を glob で全部ビルドするため。受け継いだ git の変数を外すのは、`GIT_DIR` が残っていると別のリポジトリを調べて通ってしまうため）、何か出れば、ビルドも手順も始めずに止まる。違ったときの文は組で分ける: (1) は `REVIEW CHECK FAIL <名前>: the run's home state folders changed: <項目>, …`、(2) は `… the default state folders changed: <項目>, … (if another CodeView was running, run again)`。落ちた文（前にあった・手順の HOME の組・本物の組）は、この順に `; ` でつないで 1 行にする。`<項目>` は変わった項目の、そのフォルダからの相対の名前で、組の中のどのフォルダかが分かるように、フォルダの名前を前に付ける（(1) は `.local/state/jsonui-test/x` のように HOME から、(2) は `~/.local/state/jui-codeview/…`。絶対パスは出さない）。最大 10 個。(2) は、ほかの CodeView（利用者が使っているもの）が同じ場所に書くと落ちる。それを止めてはいけない。使われていない時に流し直す（ファイルの中身は読まない）。

### 13.5 変種

| 変種 | 作り方の違い | 期待（`fresh` との違い） |
|---|---|---|
| `fresh` | 変種の流れでは環境変数 `REVIEW_TABCLOSE=1`（13.6 の計測と、13.7 の静止画（`fresh-light`・`fresh-dark`）では付けない） | 13.4 節。加えて `REVIEW tabclose b\|\|feat/register-409 was=1 open=0 reviews=1 current=w\|\|../wt-feat` の 1 行（`REVIEW tabclose` で始まる行はこれだけ。裏のレビューのタブを閉じると、組み立て結果がすぐ外れる。章 11 の 5j.6）。`tabClosed` が無いと `reviews=2`。閉じる前にタブが無ければ `REVIEW tabclose no tab <id>` で赤 |
| `again` | `fresh` を作り直さず、同じ `state/` でもう一度流す | `REVIEW row 0` の `badge='判断 5 新'`。`REVIEW page open` が `decided=5 fixes=0 button='マージする' enabled=true`。5 つのキーが 1 回目と同じ。各 `REVIEW item` の `decision` が保存した値。`REVIEW file` は 1 回目と同じ |
| `edit` | `again` の後、`wt-feat` で、未コミットの編集を残したまま c7 `register: 409 の後でメールを残す`（2026-01-15 10:10、本文の最後に c3 と同じ `Claude-Session`）をコミットする。c7 の中身: spec の `onSubmit` の 4 の `then` を `{"transition": "login", "data.email": "@data.email"}` にし、`onEmailChanged` の 3 の `notes` の 9 回目の文の「検証する」を「確かめる」にする（先頭 199 文字の外。画面の文は変わらない）。生成テストも書き換える。記録は c7 のファイルで作り直す。同じ `state/` で流す | `REVIEW row 0: … title='register: 409 の後でメールを残す' line2='feat/register-409 · 3 コミット · ベース main' … badge='判断 5 新'`。`REVIEW page open` は `title='register: 409 の後でメールを残す'`・`ahead=3`・`spec=+<s+> −<s−>`（数え直した値）・`decided=3 fixes=0 button='残り 2 件が未判断' enabled=false`。項目は 5 件のまま、同じ順。X1（`after='transition = "login", data.email = "@data.email"'`）と A2（`where`・`before`・`after`・`note` は `fresh` と 1 文字も違わない。`content` の `notes` が違う）の 2 件のキーだけが変わり、その `decision=-`。ほかの 3 件（E1・N1・W1）はキーも `decision` も同じ。`REVIEW file` は `again` と同じ（判断を書いていない） |
| `norecords` | `verify/` を作らない | 手順 8 は、3 枚目のカード（N3）に spec の位置が無いので、1 枚目（E1）で行う: `REVIEW opened: rel=app/docs/screens/json/register.spec.json kind=change line=114 overlay=-`、`REVIEW back: view=review sel=card:'onSubmit › api.createUser = "error_500"'`（スクリプトは、この 2 行を文字どおり比べる。`…` で受けない）。`REVIEW records: app\|register web run=missing mutation=missing`。`notices=records,uncommittedLayer`。項目は 6 件、この順: E1（`note='除外理由は「サーバーは 500 を返さない」。'`、`checks` は同じ 1 行）、N3 `onSubmit`、N3 `onEmailChanged`（どちらも `after='実装が変更されたが、変更後の実装で成功した記録がない（Web）'`、`note='Web: 記録がない。`jsonui-test verify run` を実行すると判定できる。'`）、N4 `EmailNormalizer.ts`（`after='今回追加された実装ファイル。どの画面の部品にも対応せず、どのテストの記録にも現れない'`）、X1（`state=unmeasured`、`note` の最後の文が `未計測: Web 記録がない。検出と最新を判定できない。`）、A2（`state=unmeasured`、`note='「<N199>…」未計測: Web 記録がない。検出と最新を判定できない。'`）。`REVIEW rest: … parts=4 rows=1 mark=grey text='今回の変更の影響がない部品 4 件（分岐・ケース・レスポンス 1 件）: 未計測 1'`。`REVIEW code: total=0 existing=0 platforms=- unmeasured=web groups=[] text='変更は +29 −3 行。実行されなかった分岐とミューテーションテストの結果は未計測（最新の記録がない）。'` |
| `stale` | 記録を c3 の時点のファイルで作る（`EmailNormalizer.ts` は入力に無い） | `run=stale mutation=stale`。項目は `norecords` と同じ 6 件。手順 8 の 2 行も `norecords` と同じ。2 つの N3 の `note='Web: 入力ファイルのハッシュが記録と違う（3 ファイル）。`jsonui-test verify run` を実行すると判定できる。'`（spec、生成テスト、`RegisterViewModel.ts`）。X1・A2 の未計測の理由は `Web 入力ファイルのハッシュが記録と違う` |
| `malformed` | c4 の spec を途中で切る（JSON として読めない） | `REVIEW page open: … items=0 blockers=1 notices=unreadableSpec,uncommittedLayer … button='進めない（spec を読めない: app/docs/screens/json/register.spec.json）' enabled=false`。`REVIEW records`・`REVIEW item`・`REVIEW rest` の行は無い（`author`・`request` は `fresh` と同じ）。`REVIEW code: total=0 existing=0 platforms=- unmeasured=- groups=[] text='変更は +29 −3 行。実行されなかった分岐とミューテーションテストの結果は未計測（最新の記録がない）。'`（触れた画面はあるがモデルが無い）。実装ファイル 2 つ（`RegisterViewModel.ts`・`EmailNormalizer.ts`）は項目にならず、K5 の文の最後が「この画面の実装ファイル 2 件は判定していない。」。カードが無いので手順 3〜5・8 は飛ばし、`REVIEW file: writable=true json=-`。未コミットの変更のページも `items=0 blockers=1 notices=unreadableSpec`、ボタンは同じ文言（K5 の最後は「この画面の実装ファイル 1 件は判定していない。」） |
| `nosession` | コミットにトレーラーを付けない。`transcripts/` を作らない | 一覧の行は両方 `dot=none`。`REVIEW author: session=- via=none ai=false title='-'`。`REVIEW request: kind=none chars=0 truncated=false at=- head='作成したセッションが分からない' name='-'`（未コミットの変更も同じ） |
| `open-worktree` | `fresh` と同じに作り、`repo` ではなく `wt-feat` をプロジェクトとして開く（`scenarios.json` の `repo` を `wt-feat` のパスにする。O = `wt-feat`、M = `repo`。1.3 節） | 一覧は `fresh` と同じ 2 行で、id・題・2 行目・札・件数・`REVIEW list` の数も同じ（T は M のブランチ `main` なので、`feat/register-409` はブランチの変更として出る。未コミットの変更の id は M から見た `w\|\|../wt-feat`）。違うのは作成セッションの決まり方だけ: 未コミットの変更の行は `dot=ended` のまま（O の編集は `.project` なので 5.3 節の 3 には当たらず、4 が `mainStatus` のファイルで決める）、そのページは `REVIEW author: session=11111111 via=files ai=true title='会員登録の修正'`（`fresh` は `via=worktree`）。ブランチの変更のページの行（`page`・`records`・`author`（`via=trailer`）・`request`・項目 5 件・`rest`・`code`）と、未コミットのページの `rest`（`検証済み 3、検証対象外 1、未計測 4`）は `fresh` と同じ |
| `open-nested` | `open-worktree` と同じだが、worktree を M の中の `repo/.claude/worktrees/wt-feat` に作って、それをプロジェクトとして開く（エージェントの worktree のふつうの置き場所。O が M の中にある。トランスクリプトの編集のパスも、この場所のもの） | `open-worktree` と同じ行。違うのは、未コミットの変更の id（M から見た `w\|\|.claude/worktrees/wt-feat`）と、一覧の 2 行目の場所（`.claude/worktrees/wt-feat · …`）だけ。**準備**: M の中に worktree を作ると、M の `git status` に `?? .claude/` が出て、M の未コミットの行が 1 つ増える。fixture では、コミットしない `repo/.git/info/exclude` に `.claude/worktrees/` を書いて外す（こういう置き方をするプロジェクトのふつうのやり方）。未コミットの変更のページは `REVIEW author: session=11111111 via=files ai=true …`（5.2 節の (d) で、O の下の編集が `.worktree(M)` ではなく `.project` になっていることの確かめ。M に合わせてしまうと、`rels` が `mainStatus` のファイルと合わず、作成セッションが決まらない） |
| `sub` | アプリがサブモジュールにある形を作る: 上のリポジトリ `repo` に、サブモジュール `s`（アプリは `s` の直下）。`s` には、register の画面のレイアウト 2 つ（`docs/screens/layouts/register.json`、`web/src/Layouts/register.json`）のボタンの文言だけを変えたブランチ `feat/layout` と、同じ編集を未コミットのまま残したメインのチェックアウトがある。spec は追跡されたままで、どちらでも変えない。`scenarios.json` は `app: "s"`、`REVIEW` は `change: "b\|s\|feat/layout"`、`uncommitted: "w\|s\|."` | `REVIEW page open: change=b\|s\|feat/layout` と `REVIEW page uncommitted: change=w\|s\|.` が、どちらも `state=ready` と `screens=s\|register`。`rule=E9`（spec の削除）の `REVIEW item` が 1 つも無い。`REVIEW timeout`、`REVIEW missing` の行が無い |
| `rebuild` | `fresh` と同じに作り、未コミットの変更のページを表示したまま、その作業ツリーのファイル 1 つの末尾に 1 行足す（環境変数 `REVIEW_REBUILD=1`。終わったら、ファイルをバイト列のまま戻す） | `REVIEW rebuilt w\|\|../wt-feat items=<数> after <秒> s` が 1 行（10.1 節: 表示中のページが作り直され、ビューアが動き続ける。作り直しが自分を呼び続けて落ちる誤りを捕まえる）。45 秒で作り直されなければ `REVIEW timeout rebuild` で落とす。作り直しのきっかけは、シナリオが `reviewTick` を直接呼ぶ（タイマーは最前面のときだけ動く。`tools/measure.py` の `--frontmost` は、ビューアに「最前面とみなす」と伝えるだけで、ウィンドウを前に出さないので、それを使ってタイマーに任せる形でもよい） |
| `g1fail`（単体の確かめ。環境変数 `REVIEW_G1_FAIL=1`） | G1 を時間切れとして扱わせ、`repo` と `wt-feat` で 4.2 節の 1 を呼ぶ | `REVIEW g1fail repo isMain=true failed=true`、`REVIEW g1fail wt-feat isMain=false failed=true`（worktree の一覧を読めないとき、リンクされた worktree をメインのチェックアウトと見なさない） |
| `gitfail`（単体の確かめ。環境変数 `V_GITFAIL=rev-parse\|--git-common-dir\|timeout`） | `fresh` と同じリポジトリで、記録の置き場所の rev-parse を時間切れとして扱わせ、ブランチの変更のページを開く（02 の 8.4.1 の 8） | `REVIEW gitfail page=failed text=git からの読み取りに失敗しました（rev-parse、時間切れ）`。続く `REVIEW gitfail calls …` は語ごとの git の数で、`rev-parse --git-common-dir=1`（記録の置き場所の問い合わせが 1 回）だけを比べる。続けて `REVIEW gitfail retry page=ready screens=1 unreadable=0 models=1 place=1`（失敗のもとを外し、時計をそのタブの待ちが終わった後へ進めて `reviewTick` を 1 回呼ぶと、ページができ、置き場所を 1 回聞き直す） |
| `gitfail-noscreen`（単体の確かめ。`gitfail` と同じ環境変数） | 画面に結び付かないファイル（`app/web/src/helpers/Slug.ts`）だけを変えたブランチ `chore/helper` のページを開く（画面のモデルを作らず、記録の読み取りだけが置き場所を聞く） | `REVIEW gitfail page=failed text=git からの読み取りに失敗しました（rev-parse、時間切れ）`。続けて `REVIEW gitfail retry page=ready screens=0 unreadable=0 models=0 place=1` |
| `gitfail-two`（単体の確かめ。`gitfail` と同じ環境変数） | 画面 `settings` を足したリポジトリで、2 つの画面の spec の説明だけを変えたブランチ `chore/two` のページを開く | `page=failed`（同じ文）、`rev-parse --git-common-dir=1`（画面の間でやめなければ 2）、`REVIEW gitfail retry page=ready screens=2 unreadable=0 models=2 place=1` |
| `gitfail-run`（単体の確かめ。`gitfail` と同じ環境変数） | 同じリポジトリで、2 つの画面の spec を読めなくし、`RegisterViewModel.ts` を変え、`helpers/Slug.ts` を足したブランチ `chore/run` のページを開く（画面のモデルを作らず、実行記録の読み取りが最初に置き場所を聞く） | `page=failed`（同じ文）、`rev-parse --git-common-dir=1`（記録の読み取りが失敗の後も聞き続ければ 4）、`REVIEW gitfail retry page=ready screens=2 unreadable=2 models=0 place=1` |
| `late`（単体の確かめ） | `fresh` と同じに作るが、トランスクリプトを `transcripts/` に置かず、`late/` に取っておく（`scenarios.json` の `REVIEW.late` に `src` と `dst`）。シナリオは、最初の一覧ができた後に `src` を `dst` へ写し、調べ直させる（4.9 節の U2、U5） | `REVIEW late before w\|\|../wt-feat via=none session=-`、`REVIEW late after w\|\|../wt-feat via=worktree session=11111111`（最初は作成者が分からず、トランスクリプトが現れた後の調べ直しで決まる） |
| `merge`（単体の確かめ。環境変数 `REVIEW_MERGE=1`） | 9.3 節の判断の突き合わせを、手で作った 3 つのキーで呼ぶ: k1 は保存済みだがファイルに無い（ほかのビューアが消した）。k2 は未保存（メモリにだけある）。k3 は取り消しを保存できていない（ファイルに残っている） | `REVIEW merge k1 -`、`REVIEW merge k2 fix`、`REVIEW merge k3 -` |
| `failed-gone`（単体の確かめ。環境変数 `REVIEW_FAILED_GONE=1`） | `fresh` と同じリポジトリ。何も書かず、何も改名しない。失敗は、シナリオが手順ごとに入れる失敗の規則だけで作る（13.3 節） | 次の 12 行がこの順（`REVIEW failedgone` で始まる行はこれだけ）: `REVIEW failedgone a1 page=failed text=git が時間内に終わらなかった（diff）`、`REVIEW failedgone a2 listed=0`、`REVIEW failedgone a2w before built=0 n=1`（待ちが終わる前の U4 は、失敗したタブを作り直さない）、`REVIEW failedgone a2w after built=1 page=failed later=1 n=2`（待ちが終わった後の U4 で 1 度だけ作り直し、また失敗すると n が増えて待ちが延びる。失敗のページには、自動で読み直すことを言う 1 行がある）、`REVIEW failedgone a2o built=1 page=failed n=3`（一覧から開き直すと、待ちが終わる前でもすぐ作り直す）、`REVIEW failedgone a3 page=ready listed=0`（失敗したタブは、変更が一覧に無くても、タブが持つ変更で作り直す。タブに変更を持たせる前は、a2w の後で何も作らず、30 秒待って `REVIEW failedgone timeout a2w`）、`REVIEW failedgone b1 page=failed listed=0`、`REVIEW failedgone b1w n=1`（ページができた時に待ちを消したので、次の失敗は 1 から数える）、`REVIEW failedgone b2 tab=closed notfound=1`（確かめ直しが「消えた」なら、表示中のタブは文を出して閉じる）、`REVIEW failedgone c tab=open page=failed text=git が時間内に終わらなかった（rev-parse） calls rev-parse --abbrev-ref=0 symbolic-ref -q=0 wait=-`（ベースを選び直す読み取りの失敗は「消えた」ではなく失敗。失敗した所でやめ、残りの G23・G3 は起こさない（4.8 節）。やめなければ 1 と 1。b2 の確かめ直しの `.gone` が B のタブの待ちを消したので `wait=-`。消さなければ `wait=1`）、`REVIEW failedgone d tab=open page=failed text=git が時間内に終わらなかった（status）`（追跡ファイルの変更が無く、G18 が失敗した時も失敗）、`REVIEW failedgone e tab=closed notfound=0 current=b\|\|feat/register-409`（表示中でないタブは、文を出さずに閉じる）。`REVIEW timeout`・`REVIEW missing` の行が無い |
| `nocommit`（単体の確かめ。環境変数 `REVIEW_NOCOMMIT=1`） | `fresh` と同じに作り、コミットの無いリンクされた worktree `wt-new`（`worktree add --orphan`）に `wt-feat` の追跡ファイルを置いてステージする（コミットしない）。`scenarios.json` は `REVIEW.change` が空、`REVIEW.uncommitted` が `w\|\|../wt-new`。その変更を開く | `REVIEW nocommit tab=closed text=このチェックアウトにはまだコミットがありません。最初のコミットの後に、変更のページを開けます。 calls rev-parse --verify=1 diff=0` の 1 行（`REVIEW nocommit` で始まる行はこれだけ）。`REVIEW timeout`・`REVIEW missing` の行が無い。ページを作らないと決める前は、タブが「git が失敗した（diff、終了コード 128）」のまま残り、`REVIEW nocommit timeout` になる |
| `failed-keep`（単体の確かめ。環境変数 `REVIEW_FAILED_KEEP=1`） | `fresh` と同じリポジトリ。リポジトリには何も書かず、何も改名しない。ビューアが state/ の `review.json` に 1 回だけ書く（2 枚目のカードの承認）。保存の失敗は、シナリオが `review.lock` を持つことで作る（同じプロセスでも、別に開いたファイルのロックはぶつかる。9.4 節の手順 3 が 20 回で諦める）。作り直しの失敗は、シナリオが入れる失敗の規則だけで作る（13.3 節） | 次の 7 行がこの順（`REVIEW failedkeep` で始まる行はこれだけ）: `REVIEW failedkeep a k0=approve k1=- k7=1 stored=1`、`REVIEW failedkeep b1 page=failed k7=1`、`REVIEW failedkeep b2 page=failed k7=1`（失敗の間も、失敗のページに K7 の文が出る。2 回続けて失敗しても）、`REVIEW failedkeep c page=ready k0=approve k1=- k7=1 stored=1`（作り直しが 2 回続けて失敗しても、保存できなかった判断と取り消し、知らせ K7 はタブが持ち、次にできたページに戻る。タブに持たせる前は `c page=ready k0=- k1=approve k7=0 stored=1`）、`REVIEW failedkeep d page=ready k0=approve k1=- k7=1 stored=1`（その次のふつうの作り直しでも残る）、`REVIEW failedkeep e page=failed k7=0`（最後のタブとして閉じると、持っていたものも無くなる。一覧から開き直して組み立てが失敗しても、失敗のページに K7 は出ない。無くさなければ `k7=1`）、`REVIEW failedkeep f page=ready k0=- k1=approve k7=0 stored=1`（次にできたページは `review.json` のとおり。無くさなければ `k0=approve k1=- k7=1`）。`REVIEW timeout`・`REVIEW missing` の行が無い。この回の state のフォルダ（依頼者のものではない）の `review.json` には、B の判断が 1 件（承認）だけあり、フォルダには `review.json`・`review.lock`・`mem.txt` のほかのファイルが無い |
| `big` | `norecords` に加えて、c4 で新しいメソッド `onBulk` の契約に 320 行を足す（`when` は `{"arg.index": 1}`〜`{"arg.index": 320}`。生成テストにも、その 320 行の `it` を足す） | `REVIEW built … items=300 overflow=26`（6 + 320 = 326 件）。`blockers=1`、`button='進めない（項目が 300 を超える）'`。最後の項目は `cat=added` |
| `corrupt` | `state/review.json` に `not json` と書いてから流す | 標準エラーに `REVIEW state unreadable: moved to review.json.bad-<日時>`（`<日時>` は `yyyyMMdd-HHmmss`）。`state/` に `review.json.bad-*` が 1 つ（中身は `not json`）。`REVIEW file` は `fresh` と同じ形 |
| `newer` | `state/review.json` に `{"format":"jui-codeview-review","version":2,"projects":{}}` を書いてから流す | `REVIEW file: writable=false json={"format":"jui-codeview-review","projects":{},"version":2}`。ファイルのバイト列が実行の前後で同じ。`notices=uncommittedLayer,stateFile`。判断はページの上では付く（`REVIEW page all` は `decided=5`） |
| `foreign` | `REVIEW_FOREIGN=1` で流す | `REVIEW file` の `projects.<repo>` に `b\|\|other` と `b\|\|feat/register-409` の両方がある。後者の `decisions` は 5 件（3 枚目は `approve` のまま） |
| `unpushed` | `fresh` に加えて、ブランチ `upstream` を c2 に作り、`git branch --set-upstream-to=upstream main`。`main` に c8 `docs: 手順`（2026-01-15 11:00、`README.md` に 1 行、トレーラーなし）を足す。`scenarios.json` の `REVIEW` に `"unpushed": "u\|\|main"` | `REVIEW list: changes=1 unpushed=1 uncommitted=1 old=1 landed=1 …`。行は 3 つ: 0 は `fresh` と同じ（ベースは `main` と `upstream` が同数で、T の `main` が勝つ）、1 は `REVIEW row 1: id=u\|\|main title='未プッシュのコミット（main）' line2='main · 1 コミット · 上流 upstream' chips=未プッシュ badge='新' new=true faded=false dot=none`、2 は `fresh` の行 1 と同じ。`REVIEW page unpushed: change=u\|\|main kind=unpushed state=ready title='未プッシュのコミット（main）' base=upstream before=<7> tip=<7> ahead=1 files=1 code=+0 −0 spec=+0 −0 screens=- items=0 overflow=0 blockers=0 notices=- decided=0 fixes=0 button='-' enabled=false status='-' focus=0`、`REVIEW author: session=- via=none ai=false title='-'`、`REVIEW request: kind=none chars=0 truncated=false at=- head='作成したセッションが分からない'`（`REVIEW code` の行は無い） |

| `broken` | `fresh` と同じに作り、記録だけを変える: `register.web.run.json` の `tests` のうち `onSubmit` の 3（`api.createUser = "default"` → `transition = "done"`）の要素を `status: "failed"`・`failure: {"message": "expected 'login' to be 'done'"}` にし、`unexecuted` を `{"measured": false, "reason": "not every test passed (1 failed, 0 missing)", "branches": []}`、`extents` を `[]` にする（01 の 6.6）。mutation の記録（`register.web.mutation.json`）は置かない | `REVIEW records: app\|register web run=fresh mutation=missing`。`REVIEW page open: … items=4 overflow=0 blockers=0 notices=records,uncommittedLayer decided=0 fixes=0 button='残り 4 件が未判断' enabled=false status='-' focus=0`。項目は 7.8 節の規則と 7.9 節の並び順でこの 4 件（全文）:<br>`REVIEW item 0: cat=broken rule=B1 state=broken key=<k0> where='onSubmit › api.createUser = "default"' id='onSubmit' before='-' after='transition = "done"' note='最新の実行で失敗: Web（expected 'login' to be 'done'）。' checks=[] decision=-`<br>`REVIEW item 1: cat=excluded rule=E1 state=- key=<k1> where='onSubmit › api.createUser = "error_500"' id='onSubmit' before='data.retryVisibility = "visible"' after='検証対象外（excludedOutcomes、by: unreachable）' note='除外理由は「サーバーは 500 を返さない」。' checks=['矛盾: OpenAPI の POST /members には 500 が定義されたまま'] decision=-`<br>`REVIEW item 2: cat=expected rule=X1 state=unmeasured key=<k2> where='onSubmit › api.createUser = "error_409"' id='onSubmit' before='data.emailError = "@register_email_taken"' after='transition = "login"' note='未計測: Web ミューテーションテストの記録がない。検出と最新を判定できない。' checks=[] decision=-`<br>`REVIEW item 3: cat=added rule=A2 state=unmeasured key=<k3> where='onEmailChanged › arg.value = "ａ＠ｂ"' id='onEmailChanged' before='-' after='data.email = "a@b"' note='「<N199>…」未計測: Web ミューテーションテストの記録がない。検出と最新を判定できない。' checks=[] decision=-`<br>導き方: B1 は影響がある部品 `onSubmit` の変わっていない行で、状態が `broken`（F1。理由は 02 の 6.12 の `failed`、失敗の文を括弧で添える）。E1 は G1 が無い（`unexecuted.measured` が偽なので 8.5.1 節が何も数えない）。X1・A2 の S は、テストと最新が OK で検出が `noMutation`（02 の 6.12）。X1 に K1 の文は無い: 記録が最新で `extents` が空なので、7.6 節の手順 4 の 1 で `onSubmit` の持ち主の範囲が無く、`touch.code` が空になる。7.10 節の K1 は「生成テストだけが変わった」場合の文を持たない。W1 は出ない（mutation の記録が無い）。N1 は出ない（`EmailNormalizer` は `extents` に無く、部品にも `orphanHelpers` にもならない）。`EmailNormalizer.ts` は 7.6 節の手順 7 で `unmapped` に入るが、記録の `inputs.files` に c4 と同じ sha256 で載っているので、7.8 節 N4 の細則で項目にならない。N3 は出ない（記録が最新）。`REVIEW rest: screen=app\|register parts=4 rows=1 mark=grey text='今回の変更の影響がない部品 4 件（分岐・ケース・レスポンス 1 件）: 未計測 1'`。`REVIEW code: total=0 existing=0 platforms=- unmeasured=web groups=[] text='変更は +29 −3 行。実行されなかった分岐とミューテーションテストの結果は未計測（最新の記録がない）。'`。`author`・`request` は `fresh` と同じ。手順 3〜5: 4 枚目の後の `j` はカードでない「影響がない部品」の箱に止まり、そこでの `a` は警告音だけなので、`REVIEW decide` は `<k0> approve`・`<k1> fix`・`<k2> approve`・`<k3> hold` の 4 行、`REVIEW page all: … decided=4 fixes=1 button='AI エージェントに修正を指示する（1 件）' enabled=true status='-' focus=3`、`REVIEW decide <k1> -`、`REVIEW page undo: … decided=3 fixes=0 button='残り 1 件が未判断' enabled=false status='-' focus=1`、`REVIEW decide <k1> approve`、`REVIEW page merge: … decided=4 fixes=0 button='マージする' enabled=true status='-' focus=1`。確認が必要なコードの行が無いので手順 7 は飛ぶ。手順 8 は `fresh` と同じ 2 行。未コミットの変更のページは `fresh` と同じで、`REVIEW records` の行だけ `run=stale mutation=missing` |
| `request-page` | `fresh` と同じに作り、13.2 節のトランスクリプトの行 3（09:20、00:20Z の人のプロンプト）を、同じ時刻・同じ文の viz のページからのプロンプトに替える: `{"type":"user","isMeta":true,"promptSource":"system","origin":{"kind":"channel","server":"plugin:jui-viz:jui-viz"},"timestamp":"2026-01-15T00:20:00.000Z","message":{"role":"user","content":<4 行: channel の開始の行（source="plugin:jui-viz:jui-viz" sender="jui_viz_page"）、「409 のときはログイン画面に案内して。」、「メールは全角で入れても通るようにして。」、channel の終わりの行>}}`（5.4 節が外側の 2 行を外し、中身の 1 行目がほかのエージェントのマークでないので `vizPage`） | `fresh` と同じ。2 つの `REVIEW request` の行（ブランチの変更と未コミットの変更）だけ `REVIEW request: kind=vizPage chars=40 truncated=false at=01/15 09:20 head='409 のときはログイン画面に案内して。' name='viz のページからのプロンプト'` |
| `request-agent` | 同じく、行 3 をほかのエージェントからのメッセージに替える: `{"type":"user","origin":{"kind":"peer"},"isSidechain":false,"timestamp":"2026-01-15T00:20:00.000Z","message":{"role":"user","content":"409 のときはログイン画面に案内して。\nメールは全角で入れても通るようにして。"}}`（5.4 節の `origin.kind == "peer"` の形。本文は `message.content` のまま） | `fresh` と同じ。2 つの `REVIEW request` の行だけ `kind=agent` と `name='ほかのエージェントからのメッセージ'`（`chars=40 truncated=false at=01/15 09:20 head='409 のときはログイン画面に案内して。'` は `fresh` と同じ）。人が打ったプロンプトの場合は `fresh` が確かめる |
| `request-peer` | 同じく、行 3 を、CLI がトランスクリプトに書く形の、ほかのセッションからのメッセージに替える（`origin.kind == "peer"`）。本文は順に: `Another Claude session sent a message:` の行、開始タグ `<cross-session-message from="uds:/tmp/fixture.sock" from-name="設計担当" from-mode="prompting">`、依頼の 2 行、空行、`<artifact-content-authored-by-others/>` から後ろの決まった文、閉じタグ（5.4 節の取り出し方） | `fresh` と同じ。2 つの `REVIEW request` の行だけ `kind=agent` と `name='ほかのエージェントからのメッセージ（設計担当）'`。`chars=40` と `head` は `fresh` と同じ（タグと決まった文は本文に入らない） |
| `untracked` | `fresh` に加えて、`repo` と `wt-feat` の両方に、未追跡のファイル `notes/todo.md` を 1 つ置く（6.2 節） | `REVIEW list` の `uncommitted=2`。行は 3 つ: 0 は `fresh` と同じ。1 は `id=w\|\|. title='未コミットの変更' line2='メインのチェックアウト · main · 未追跡 1 ファイル' chips=未コミット badge='' new=false faded=false dot=none`。2 は `fresh` の行 1 で、`line2='../wt-feat · feat/register-409 · 1 ファイル · 未追跡 1'`。`wt-feat` の未コミットの変更の `REVIEW page` は `notices=records,untracked` |
| `press` | `fresh` に加えて、`scenarios.json` の `REVIEW` に `"decide": {"ineffective": "fix", "*": "approve"}, "act": "primary"` を足す（`run-review.sh` の起動はいつもどおり `--no-actions`）。V4 の後のビルドで流す（09 の V4-16） | `REVIEW decide` が 5 行（`<k0> approve`・`<k1> approve`・`<k2> approve`・`<k3> fix`・`<k4> approve`）と `REVIEW page all: … decided=5 fixes=1 button='AI エージェントに修正を指示する（1 件）' enabled=true …`、続けて `ACTION fix begin … kind=branch …`、`ACTION fix dialog mode=copy-only code=no-actions warn=-`、`VDIALOG … bad=no-actions … primary=none …`（`…` は任意の文字列。行は 05 の 14.6 の最後の段落の形）。V3 だけのビルドでは `ACTION` と `VDIALOG` の行の代わりに `REVIEW action fix (not in this build)` |
| `acted` | `fresh` と同じに作り、`state/review.json` に、このブランチの先頭（c4）をマージした記録を 1 件入れておく（`verb: "merge"`、`state: "merged"`、`commit` は `a` が 40 文字、`at` は `2026-01-15T03:04:00Z`）。`--with-actions` のときだけ流す（05 の 2.2 の (1)） | `REVIEW page open` の行の終わりが `button='マージ済み aaaaaaa' enabled=false status='マージした（12:04、aaaaaaa）。プッシュはしていない' focus=0` |

表の中の `\|` は `|` 1 文字。

### 13.6 計測の受け入れ

`tools/run-review.sh` の最後に、`fresh` を作り直した上で `REVIEW` と `REVIEW0` を 1 回ずつ、これを 3 組測る（`--frontmost --cpu=30` を付ける。待機 CPU の窓 30 秒の中に、10 秒ごとの確認が 3 回入る。`build/results.jsonl` に残る）。`REVIEW0` も `REVIEW` と同じ環境（13.1 節の HOME・`CFFIXED_USER_HOME`、git の 6 つと `env -u …`）で起こす。HOME は組ごとに 1 つ（`build/fixtures/review-home/measure<i>`）を作り直し、組の両方で使う（組の片方だけが本物の HOME の設定を読むと、比べる条件がそろわない）。計測の組（`REVIEW`・`REVIEW0` とも）と 13.7 節の静止画には `--check` をしない。footprint の差は 3 組の中央値で見る（footprint は MB の整数で出るので、1 組だけでは 1 MB の揺れで合否が変わる）。**どの組も、`fresh` を作り直してから測る**（前の組が保存した判断が残っていると、次の組は手順 3〜5・7・8 を飛ばし、差分のタブを開かない軽い状態を測ってしまう。V3 の最初の測定は、3 組のうち 2 組がその軽い状態だった）。差は、同じ組の中の `REVIEW` と `REVIEW0` で取る（機械の状態で両方の値が一緒に上下するので、組をまたいで引かない）。

| 測るもの | 条件 |
|---|---|
| `REVIEW` の footprint − `REVIEW0` の footprint | 3 組の中央値が 9 MB 以内（レビューのページ 2 つと差分のタブ 2 つを開いた状態） |
| `REVIEW` の待機 CPU − `REVIEW0` の待機 CPU | 3 組の中央値が 0.05 ポイント以内。かつ、どの組も 0.10 ポイント以内 |
| `REVIEW built … in <ms> ms`（`fresh`、ブランチの変更） | 1,500 ms 以内 |
| `REVIEW list … in <ms> ms`（`setMode(.changes)` から列挙が終わるまで） | 3,000 ms 以内 |

待機 CPU の条件は、初版では「どの組も 0.05 ポイント以内」だった。30 秒の窓 1 つの値は、この大きさでは揺れる: 同じコードで測った差は 0.007〜0.057 ポイント（7 組の平均は 0.031 で、4.9 節の目標の 0.03 と合う）で、1 組だけが 0.05 を超える回がある。待機中に動いているものは、40 秒の `sample` で確かめた: 既存の `refreshStatusAsync`、4.9 節の速い署名（git 2 回と比較）、表示中の未コミットの変更のページの作業ツリーの署名（10.1 節。`git diff` 2 回）の 3 つだけで、どれも設計の手順そのものである。余計に動いているものは無かった。作業ツリーの署名を間引く案は採らない（表示中のページが、作業ツリーの今の中身を映さなくなる）。そこで、footprint と同じく 3 組の中央値で見て、値は 0.05 のままにする。大きく悪くなったときに気づけるよう、どの組も 0.10 以内、を足す。

footprint の条件は、初版では 6 MB、次に 7 MB だった。**7 MB にした時の実測（7・7・6 MB）は、測り方が誤っていた**: 3 組のうち 2 組は、前の組が保存した判断が残っていて、差分のタブを開かない軽い状態を測っていた（V3 のレビューで見つかった）。どの組も `fresh` を作り直して測ると、差は 7・8・8・8 MB（ほかに、`REVIEW0` の値が組ごとに 27〜31 MB の間で動くことによる外れが 3 と 12）で、条件にした状態（ページ 2 つと差分のタブ 2 つ）の値は 7〜8 MB である。中身は 1 度だけ調べた（`heap -s`、`vmmap --summary`、呼び出し元ごとの集計）: ヒープの差は 5.9 MB で、CoreGraphics の Path 約 1.4 MB とグリフの絵 約 1.6 MB（描画の覚え）、ページ 2 つの描画の部品 約 1.2 MB、差分のタブ 2 つ 約 0.5 MB、組み立てが残したもの 約 0.5 MB（うち 0.3 MB はページが使う画面のモデル）。ヒープの外に、描画の面（IOSurface）が約 3 MB。組み立ての後は要らないのに持ち続けているもの（git の出力、前後のツリーのファイルの中身、`VTree` の覚え）は無かった。これ以上減らすには、既存のページと共有している描画の作りを変えることになるので、変えない。そこで条件を、実測の 7〜8 MB に、footprint が MB の整数で出ることと `REVIEW0` の揺れの分の 1 MB を足した **9 MB（3 組の中央値）**にする。閉じたレビューのページのモデルは持ち続けない（8.1）ので、この増え方はレビューのページを開いている間だけのものである。

### 13.7 静止画で確かめること

`tools/run-review.sh` は、13.6 節の後で `fresh` を作り直して `--appearance light --suffix=-fresh-light`、もう一度作り直して `--appearance dark --suffix=-fresh-dark` で流し、`REVIEW-2-page`・`REVIEW-3-decided` を 2 つの見た目で 1 枚ずつ撮る。どちらも 13.1 節と同じ環境で、それぞれの名前の HOME（`build/fixtures/review-home/fresh-light`・`fresh-dark`）で起こす。設計者が目で見る。

- カード 5 枚が 13.4 節の順に並び、札の色と形が 8.3 節の表のとおり。
- 1 枚目のカードにオレンジの丸の行がある。
- 下の欄に小さな構成図があり、1 枚目のカードを選んだ状態では `onSubmit` と `POST /members` の部品が太枠、`onSubmit`・`onEmailChanged`・`POST /members` に「変更」、`EmailNormalizer` に「新規」のタグ。
- `REVIEW-3-decided`: 押したボタンが塗られ、カードの右上に「判断: …」、「レビュー状況」の区分が 5 つとも塗られている。
- 暗い見た目で、文字と地の組がどれも読める（塗りの上の文字は 8.2 節の組）。

## 14. 要試作

### 14.1 コミットのツリーのハッシュの速さ

- **問い。** ブランチの変更では、記録の `inputs.files` を `.commit` のツリーでハッシュする（G14 + G15）。入力が多い画面（3 プラットフォームで合計 450 ファイル、1 ファイル 40 KB）で、これがページの組み立ての時間の中に収まるか。
- **試し方。** `tools/review-fixture.py --variant fresh --inputs 450` で使い捨てのリポジトリを作る。`--inputs N` は、`app/web/src/gen/f<i>.ts`（i = 1…N、1 つ 40 KB、中身は i ごとに違う、追跡する）を **c1（`main` の最初のコミット）で足し**、`register.web.run.json` の `inputs.files` に役割 `implementation` で入れる（sha256 はその中身のもの。ブランチでは変えないので、c4 のツリーでも同じ中身）。**入力は多いが、変更に含まれるファイルは `fresh` と同じ**、という形にする（初版は c4 で足すと書いていて、450 ファイルの全部が「今回の変更のファイル」になった。その形では、役割を決めるための読み取りと、確認が必要なコードの対応づけも 450 ファイル分かかり、ハッシュの速さだけを測れない）。`REVIEW built … in <ms> ms` を 5 回読む（1 回目 = 表が空、2 回目以降 = `vBlobSha` に当たる。同じプロセスで、ページを閉じて開き直す）。
- **合否。** 1 回目 800 ms 以内。2 回目以降（2〜5 回目）は、**同じ測り方で `--inputs` を付けない `fresh` を測った 2〜5 回目の中央値との差が、中央値で 100 ms 以内**なら合格（2 回目以降で見たいのは、入力のハッシュをやり直していないこと。初版は「200 ms 以内」と絶対の値で書いていたが、入力を足さない `fresh` でも 2 回目以降に 162〜169 ms かかるので、入力の分として残るのが 30 ms ほどしか無く、問いと合っていなかった）。
- **V3 の実測**（c1 で 450 ファイルを足す形）: 338・277・233・238・225 ms（別の回: 342・226・244）。`fresh` は 1 回目 201、2 回目以降 162〜169 ms。2 回目以降の差は中央値で約 70 ms（ハッシュをやり直すと、1 回目の差の約 137 ms かそれ以上になる）で、合格。途中で見つかった遅さ: 記録の入力ファイルごとに `files.stamp(rel)` を呼ぶ所（02 の `readPlat`）が、コミットのツリーでは 1 ファイルごとの G14 になっていた（450 回で約 3.9 秒）。入力の全部を先に 1 回の G14（200 件ずつ）で聞く形（`VTree.prefetchStamps`）にした。
- **あわせて測るもの（変更のファイルが多いとき）。** `--inputs 450 --inputs-in-change`（上のファイルを c4 で足す。450 ファイルの全部が変更に含まれる）でも 5 回読み、どの回も 13.6 節の 1,500 ms 以内であること。V3 の実測（コミットのツリーの中身を G15 で 199 件ずつまとめて読む形にした後）: 644・544・528・563・584 ms。2 回目以降の内訳は、役割を決めるための読み取り 143 ms、モデルの組み立て（記録の入力のハッシュを含む）124 ms、確認が必要なコードの対応づけ 147 ms、知らせ 44 ms。1 ファイルずつ `cat-file` を起こす形では約 8 秒かかった（G15 のとおり、まとめて読むこと）。
- **合格のとき。** 3.3 節のとおり。
- **不合格のとき。** `VTree.sha256` に近道を足す: 変更のブランチが worktree にチェックアウトされ、その `head == tip` で、G18 の出力が空（きれい）なら、G14 で「そのツリーにあるパス」だけを確かめ、中身は worktree のファイルから読む（stamp でキャッシュ）。それ以外の場合は 3.3 節のまま。判定の結果は変わらない（きれいな worktree の追跡ファイルは、先端のコミットと同じ中身）。

### 14.2 「検証対象外の処理」を抜き書きから見分ける規則

- **問い。** 8.5.1 節の手順 4 は、実行されなかった分岐の `excerpt` に除外したステータスの数が現れるかで、その分岐を「検証対象外の処理」に分ける。実際のコードで、どれだけ当たり、どれだけ外すか。
- **誰が、どこで。** 設計者が段 5（L1 の後）に行う。V3 の実装者は手順と、読み取りだけのスクリプト `tools/check-excerpt-rule.py <記録のフォルダ> <アプリのフォルダ>`（Python の標準ライブラリだけ。8.5.1 節の手順 2〜4 を写したもの）を渡す。出力は、除外のあるメソッドの中の実行されなかった分岐 1 件ごとに `<path>:<line> <method> rule=<当たったステータス、無ければ -> excerpt=<抜粋の 1 行目>` の 1 行。設計者は各行に人の判定を付けて合否を出す。対象は設計者が指定するプロジェクト（`excludedOutcomes` を `by: unreachable`・`unexpressible` で持つ画面が 10 以上あるもの）。共有の試験用アプリは除外の数が足りないので使わない。
- **試し方。** 指定された画面で `jsonui-test verify run` を実行し、その記録で `tools/check-excerpt-rule.py` を流し、除外のあるメソッドの中のもの 30 件以上を人が読んで「除外したステータスの処理か」を判定し、規則の結果（`rule=`）と比べる。
- **残すもの。** 結果は数だけ（判定した件数、規則が当てた件数、規則が誤って当てた件数）を作業の報告に書く。画面名・ファイル名・抜き書きは、追跡されるファイルにも報告にも書かない。
- **合否。** 人が「処理だ」としたもののうち規則が当てた割合が 80 % 以上、かつ、人が「違う」としたものを規則が当てた件数が 0 なら合格。
- **合格のとき。** 8.5.1 節のとおり。
- **不合格のとき。** 手順 4 をやめ、実行されなかった分岐は全部「仕様にない分岐」に数える。注記 G1 は出さない。「確認が必要なコード」の 2 番目の種類（斜線の四角）は無くなる。除外したステータスの処理は、N2 の項目（そのメソッドの「仕様にない分岐」）として現れる。行の合計は変わらない。

## 15. 他章への前提と、この章で決めたこと

この章が当てにしていること（1.2 節の表のほか）:

1. 02 の `VStore.build` は渡されたツリー（`VFiles`）で、記録との照合（sha256）と生成テストの走査を行う。
2. 02 のモデルは、記録が最新のとき、記録の `extents` にだけ現れる契約の無いヘルパークラス（`owner.kind == "helper"`、`contracted == false`）を部品にする（02 の 6.9 の 1）。記録が古いときは部品にしないので、この章は `orphanHelpers` で N1 を作る。
3. 02 のモデルは、API の部品のレスポンスのうち、`responses.openapi` が今のファイルと合う最新の記録で `uncovered` のものを `broken` にし、合わなければその四角だけを未計測にする（00 の 8.2）。B2・C2 はこの状態を読む。
4. 02 の 6.12 の理由の文は、検出が `not_applicable` のとき「適用できるミューテーションがない」、`unknown`（未実行）のとき「未実行」（00 の 8 節 I5）。7.10 節 S はこの文をそのまま出す。
5. 02 のモデルは、`by: "unit"` の除外を四角にせず、状態の数に入れない（00 の 3.3）。L7 の数と 7.8 節の「行の状態」は、そのモデルの値に従う。
6. 03 の `revealInNav` の変更は、`revealReviewInNav` の呼び出しを `rel` が空なら戻る guard より前に置く（6.4 節）。`openBoard` の引数のラベルは `selectPart:`、`change:` の型は `VChangeRef?`（00 の 8 節 I16）。`toggleBoard` の `.review` の枝は `reviewToggleBoard(d)` を呼ぶ。spec から開いた構成図のタグは `uncommittedChange(p, rel:)`（03 の 2.10。中身は `p.uncommittedChange(for:)`、7.14 節）から取る。
7. 05 の `VActionChange.kind` は `.unpushed` を受け、`target` は `ch.target` から作る（00 の 8 節 I20）。`VPrimary` の `.reviewOnly` と規則 6「`kind == .unpushed` → `.reviewOnly`」は 05 の 1.3 にある。05 の 1.3 の型と規則の関数、05 の 10.1 の `VMergeFlow`・`vMergeFlow`・`vCachedFlow`・`detectFlow`・`flowCache` は V3 が 05 の文のまま先に `Sources/VerifyActions.swift` に置き、V4 は `reviewAction`・`reviewPrimary` の本体だけを置き換える（8.6 節）。
8. 01 の記録は、入力の役割に `unit-test` を持ち、`responses.openapi` を持ち、`tests[].failure` は `{message}`（ビューアの型は文字列に畳む）。

この章で決めたこと（00 の決定のうち、この章が形にしたもの）:

| 決めたこと | 所 |
|---|---|
| 変更は 3 単位（ブランチの変更・未コミットの変更・未プッシュのコミット（T））。取り込み済みのブランチは出さない | 4 節 |
| 依頼内容は、最初のコミット（未コミットの変更は作成セッションの最初の編集）より前に作成セッションが受け取った最後の指示。末尾から 32 MB までさかのぼる | 5.4 節 |
| 「すべて検証済みのまま」は「すべて検証済み」（変更前の記録は持たない。00 の M16） | 8.3 節 L7 |
| 変更のレビューは 1 列にし、「構成図での位置」は下の欄（00 の M15） | 8.3 節 |
| 6 つの種類に収まらない変化の入れ先: `when` だけの変更は「削除 + 追加の 2 件（注記で結ぶ）」、`baseline`・`conditions` の変更は「期待結果の変更」、単体テストのケースの追加・削除は「分岐の追加」「検証対象からの除外」、`uncovered` のレスポンスは「テストなし・失敗」、記録の無い実装は「検証なしの実装」、このアプリにないプラットフォーム向けの行は「検証対象からの除外」 | 7.8 節 |
| 未コミットの変更の中の未追跡のファイルは読まない（既存の決まり）。名前だけ知らせる | 4.6 節、知らせ K4 |
| 項目のキーは、画面の文と切り詰めない正準形（`content`）の両方で作る | 7.12 節 |

未決の点は無い。14 節の 2 つの試作の結果で、3.3 節と 8.5.1 節の扱いが決まる。
